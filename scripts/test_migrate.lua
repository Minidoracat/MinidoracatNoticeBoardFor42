-- 舊公告搬移（NBMigrate＋NBServer 的 selectBoard）的離線行為測試，標準 Lua、模擬新舊兩個根目錄的 ModStorage。
-- 每個情境在「每一次寫入或刪除」都各斷電一次、各失敗一次，再開一次服，結果都要和沒出事時相同；
-- 新位置有內容的檔與整個舊目錄逐位元組不變。selectBoard 直接切自 NBServer.lua，不另抄一份。
-- 用法（repo 根目錄）：lua scripts/test_migrate.lua
local MOD = "MOD/MinidoracatNoticeBoardFor42/Contents/mods/MinidoracatNoticeBoardFor42/42/media/lua/"
package.path = MOD .. "shared/?.lua;" .. package.path
local hits = 0
local OLD, NEW = {}, {}           -- path -> bytes
local steps, stopAt, full, failAt = 0, nil, false, nil
local onStep, onCheck, onOpen     -- the owner acting between two of our steps
local vanish                      -- a finished file that is taken away again (virus scanner)
local function mutate()           -- false once the power is gone
    steps = steps + 1
    if onStep then onStep(steps) end
    if stopAt and steps >= stopAt then error("POWER") end
    if failAt == steps then hits = hits + 1; return true end
end
local room                        -- free bytes on the disk; nil: plenty
local function take(n)            -- how many of n bytes still fit
    if not room then return n end
    n = math.min(n, room); room = room - n
    return n
end
local function giveBack(n) if room then room = room + n end end
local function norm(p) return (p:gsub("\\", "/")) end
local BASE = "C:/Z"
function getFileSeparator() return "/" end
function getMyDocumentFolder() return BASE end
function isServer() return true end
function isClient() return false end
local anyCase = false             -- Windows: a path finds a file whose name differs only in case
local function same(p) return anyCase and p:lower() or p end
local function key(tree, p)       -- the name on disk
    if tree[p] or not anyCase then return p end
    for k in pairs(tree) do if k:lower() == p:lower() then return k end end
    return p
end
local function under(tree, p)
    if tree[key(tree, p)] then return true end
    for k in pairs(tree) do if same(k:sub(1, #p + 1)) == same(p .. "/") then return true end end
    return false
end
function fileExists(abs)
    local p = norm(abs):sub(#BASE + 2)
    local rel = p:match("^mod_storage/minidoracatnoticeboardfor42/(.*)$")
    local found = under(rel and NEW or OLD, rel or p:match("^Lua/(.*)$"))
    if onCheck then onCheck() end
    return found
end
local function find(p)
    p = norm(p)
    local tree = NEW[key(NEW, p)] and NEW or OLD
    return tree[key(tree, p)], tree, key(tree, p)
end
local store = {}
function store:exists(p) return find(p) ~= nil end
function store:delete(p) p = key(NEW, norm(p)); if not NEW[p] or mutate() then return false end giveBack(#(NEW[p] or "")); NEW[p] = nil; return true end
function store:reader(p)
    local text = find(p); if not text then return nil end
    local at = 1
    return { readLine = function()
        if at > #text then return nil end
        local e = text:find("\n", at, true)
        local line = text:sub(at, (e or #text + 1) - 1); at = (e or #text) + 1
        return (line:gsub("\r$", ""))
    end, close = function() end }
end
local function sink(p)
    p = key(NEW, norm(p))
    if mutate() or full then return nil end
    giveBack(#(NEW[p] or ""))
    NEW[p] = ""
    return p
end
function store:writer(p)
    p = sink(p)
    if not p then return nil end
    return { write = function(_, s) s = s:sub(1, take(#s)); local half = math.floor(#s / 2); NEW[p] = NEW[p] .. s:sub(1, half); if mutate() then return end NEW[p] = NEW[p] .. s:sub(half + 1) end, close = function() end }
end
local brokenRead                  -- a Java exception while reading: the call returns no value at all
function store:dataInput(p)
    if onOpen then onOpen() end
    local first, tree, k = find(p); if not first then return nil end
    local at = 1
    local function text() return tree[k] or "" end -- opening the same file for writing empties it under the reader
    return { available = function() return #text() - at + 1 end, close = function() end,
        readInt = function()
            if brokenRead then return end
            local a, b, c, d = text():byte(at, at + 3); at = at + 4
            return ((a * 256 + b) * 256 + c) * 256 + d
        end,
        readUnsignedByte = function() at = at + 1; return text():byte(at - 1) end,
        transferTo = function(_, out) local all = text(); out.put(all); return #all end }
end
function store:dataOutput(p)
    p = sink(p)
    if not p then return nil end
    return { put = function(s)
        local fits = take(#s)
        local half = s:sub(1, math.floor(fits / 2))
        NEW[p] = half
        if mutate() then giveBack(fits - #half); error("disk error") end
        if NEW[p] == half then NEW[p] = s:sub(1, fits) end -- otherwise the owner has replaced the file meanwhile
        if fits < #s then error("disk full") end
        if p == vanish then NEW[p] = nil end
    end, close = function() end }
end
local unlistable                  -- an old folder the server may not list: the engine returns nothing and no error
function store:list(dir)
    dir = norm(dir) .. "/"
    local seen, out = {}, {}
    for _, tree in ipairs({ NEW, OLD }) do
        local names = {}
        for k in pairs(tree) do
            local name = same(k:sub(1, #dir)) == same(dir) and k:sub(#dir + 1)
            if name and not name:find("/") and not seen[name] and not (tree == OLD and dir == unlistable) then
                seen[name] = true; names[#names + 1] = name
            end
        end
        table.sort(names)
        for _, name in ipairs(names) do out[#out + 1] = name end
    end
    return { size = function() return #out end, get = function(_, i) return out[i + 1] end }
end
function getModStorage() return store end
LuaEventManager = { AddEvent = function() end }
Events = setmetatable({}, { __index = function() return { Add = function() end } end })
require "NoticeBoard/NBCore"
require "NoticeBoard/NBStorage"
require "NoticeBoard/NBImage"
require "NoticeBoard/NBReader"
dofile(MOD .. "server/NoticeBoard/NBMigrate.lua")
-- the real selectBoard, cut out of the server file
local src = io.open(MOD .. "server/NoticeBoard/NBServer.lua", "rb"):read("a"):gsub("\r\n", "\n")
local function piece(from, to) local a = src:find(from, 1, true); return src:sub(a, src:find(to, a, true) - 1) end
local LOG, unreadable = {}, nil
function getTimestampMs() return 0 end
local realReader = store.reader
function store:reader(p) if norm(p) == unreadable then return nil end return realReader(self, p) end
local function logged(text) return table.concat(LOG, "\n"):find(text, 1, true) ~= nil end
local selectBoard = assert(load("local Storage, Reader, Core, Image, IMAGE_DIR, SERVER_ID_FILE, LOG_VALUE_LIMIT, logLine, safeLogValue = ...\n"
    .. piece("local function summarize", "local function getSandboxOptions") .. piece("local function closeReader", "local function validServerId") .. piece("local function writeTextFile", "local function loadOrCreateServerId")
    .. piece("local BOARD_MODE", "-- 「這個路徑上確定沒有檔案」") .. "\nreturn selectBoard"))(NBStorage, NBReader, NBCore, NBImage,
    "NoticeBoard/images", "NoticeBoard/serverid.txt", 500, function(t) LOG[#LOG + 1] = t end, tostring)


local N = "NoticeBoard/"
local sidOld, sidNew = ("0123456789abcdef"):rep(2), ("fedcba9876543210"):rep(2)
local RULES = "# Rules\n"
for i = 1, 30 do RULES = RULES .. i .. ". rule number " .. i .. "\n" end
local PNG = "\137PNG" .. ("x"):rep(500)
local function tree(t) local o = {}; for k, v in pairs(t) do o[N .. k] = v or nil end return o end
local old = { ["categories.txt"] = "# mine\n10_events|EN|Events\n10_events|CH|E\n", ["serverid.txt"] = sidOld .. "\n",
    ["CH/10_welcome.txt"] = "# old\nPrice: 100\n", ["CH/20_rules.txt"] = RULES, ["CH/10_events/10_party.txt"] = "# party\n",
    ["EN/10_welcome.txt"] = "# old en\r\n", ["images/logo.png"] = PNG }
-- new tree before -> what differs from the old tree afterwards (false = not copied), then the names in both-folders.txt
local cases = {
    ["old only"] = { {}, {} },
    ["same"] = { old, {}, { "CH/10_events/10_party.txt", "CH/10_welcome.txt", "CH/20_rules.txt", "EN/10_welcome.txt", "categories.txt", "images/logo.png" } },
    ["new text always wins, also when it is a prefix"] = { { ["CH/10_welcome.txt"] = "# old\nPrice: 10\n", ["CH/20_rules.txt"] = RULES:sub(1, 100) },
        { ["CH/10_welcome.txt"] = "# old\nPrice: 10\n", ["CH/20_rules.txt"] = RULES:sub(1, 100) }, { "CH/10_welcome.txt", "CH/20_rules.txt" } },
    ["rebuilt examples"] = { { ["serverid.txt"] = sidNew .. "\n", ["categories.txt"] = "10_news|CH|N\n", ["CH/10_news/1.txt"] = "# news\n" },
        { ["serverid.txt"] = sidNew .. "\n", ["CH/10_news/1.txt"] = "# news\n", ["categories.txt"] = "10_news|CH|N\n", ["CH/10_events/10_party.txt"] = false }, { "categories.txt" } },
    ["files 0.12.0 added on 42.23"] = { { ["images/00_README.txt"] = "readme\n" }, { ["images/00_README.txt"] = "readme\n" } },
    ["empty and NUL files"] = { { ["CH/10_welcome.txt"] = "", ["CH/20_rules.txt"] = ("\0"):rep(9000), ["serverid.txt"] = "", ["categories.txt"] = " \n", ["images/logo.png"] = ("\0"):rep(9) }, {} },
    ["damaged pictures that still hold something"] = { { ["images/logo.png"] = "\137PN" }, { ["images/logo.png"] = "\137PN" }, { "images/logo.png" } },
    ["picture that only starts with NUL"] = { { ["images/logo.png"] = "\0\0\0\0data" }, { ["images/logo.png"] = "\0\0\0\0data" }, { "images/logo.png" } },
    ["owner turned every category off"] = { { ["categories.txt"] = "# none\n" }, { ["categories.txt"] = "# none\n", ["CH/10_events/10_party.txt"] = false }, { "categories.txt" } },
    ["notice moved to a category, image renamed in case"] = { { ["categories.txt"] = "10_events|EN|Events\n10_events|CH|E\n", ["CH/10_events/20_rules.txt"] = "# new rules\n", ["images/Logo.png"] = "\137PNGnew" },
        { ["categories.txt"] = "10_events|EN|Events\n10_events|CH|E\n", ["CH/10_events/20_rules.txt"] = "# new rules\n", ["CH/20_rules.txt"] = false, ["images/Logo.png"] = "\137PNGnew", ["images/logo.png"] = false },
        { "CH/20_rules.txt", "categories.txt", "images/logo.png" } },
}
local function dump(t) local k = {}; for a, b in pairs(t) do if not a:find("_upgrade/", 1, true) then k[#k + 1] = a .. "=" .. #b .. ":" .. NBCore.djb2Hex(b) end end table.sort(k); return table.concat(k, "\n") end
local checks, points, faults = 0, 0, 0
local function expect(name, got, want)
    checks = checks + 1
    if got ~= want then error(name .. "\n--- got\n" .. got .. "\n--- want\n" .. want .. "\n--- log\n" .. table.concat(LOG, "\n"), 0) end
end
local function reset(oldTree, newTree) OLD, NEW, steps, stopAt, full, failAt, unreadable, LOG = tree(oldTree), newTree, 0, nil, false, nil, nil, {}; onStep, onCheck, onOpen = nil, nil, nil end
local function boot(name, want)
    NBStorage.board = nil
    local mode = selectBoard()
    if want and mode ~= want then error(name .. " mode=" .. mode .. "\n" .. table.concat(LOG, "\n"), 0) end
    NBStorage.board = mode
    return mode
end
-- what players get: every notice the real reader publishes, by language, category, id and content
local function visible()
    local out, categories = {}, NBReader.scanCategories()
    for _, language in ipairs({ "CH", "EN" }) do
        for _, f in ipairs(NBReader.scanLanguage(language, nil, categories).files) do
            out[#out + 1] = language .. "/" .. f.category .. "/" .. f.id .. "=" .. f.h
        end
    end
    table.sort(out)
    return table.concat(out, "\n")
end
local function untouched(name, before)                        -- every new file that had content is byte for byte the same
    for k, v in pairs(before) do
        if v:find("[^%s%z]") and k ~= N .. "storage.ini" then
            checks = checks + 1
            if NEW[k] ~= v then error(name .. " changed " .. k, 0) end
        end
    end
end
-- both-folders.txt lists what was in both folders before the first copy, never the files copied since
local function both()
    local list = {}
    for line in (NEW[N .. "_upgrade/both-folders.txt"] or "missing"):gmatch("[^\n]+") do list[#list + 1] = line:gsub("^" .. N, "") end
    checks = checks + 1
    assert(table.remove(list) == "end", "both-folders.txt incomplete")
    assert(NBMigrate.keptCount() == #list, "keptCount")
    table.sort(list)
    return table.concat(list, "\n")
end
local names = {}
for name in pairs(cases) do names[#names + 1] = name end
table.sort(names)
for _, name in ipairs(names) do
    for _, marker in ipairs({ "", "conflict\n" }) do
        local case = cases[name]
        local function before() local t = tree(case[1]); if marker ~= "" then t[N .. "storage.ini"] = marker end return t end
        local want, oldDump = tree(old), dump(tree(old))
        for k, v in pairs(case[2]) do want[N .. k] = v or nil end
        want[N .. "storage.ini"] = "private\n"
        want = dump(want)
        local listed = table.concat(case[3] or {}, "\n")
        reset(old, before())
        boot(name, "private")
        local total, seen = steps, visible()
        expect(name, dump(NEW), want)
        expect(name .. " old tree", dump(OLD), oldDump)
        expect(name .. " both folders", both(), listed)
        steps = 0
        boot(name, "private")
        assert(steps == 0, name .. ": the next start still writes")
        NEW[N .. "EN/10_welcome.txt"] = nil                   -- the owner deletes a notice: it stays deleted
        boot(name, "private")
        assert(not NEW[N .. "EN/10_welcome.txt"] and not visible():find("EN//10_welcome", 1, true), name)
        for at = 1, total do                                  -- power cut at every disk change, then one more start
            points = points + 1
            reset(old, before())
            stopAt = at
            assert(not pcall(function() boot(name); if NBStorage.board == "merged" then error("cut") end end), name)
            stopAt = nil
            untouched(name .. " cut " .. at, before())
            boot(name .. " cut " .. at, "private")
            expect(name .. " cut " .. at, dump(NEW), want)
            expect(name .. " old tree " .. at, dump(OLD), oldDump)
            expect(name .. " both folders, cut " .. at, both(), listed)
        end
        for at = 1, total do                                  -- one failed disk change at any point: same notices, nothing lost
            faults = faults + 1
            hits = 0
            reset(old, before())
            failAt = at
            local mode = boot(name)
            assert(hits == 1, name .. " fault " .. at .. " not injected")
            failAt = nil
            untouched(name .. " fault " .. at, before())
            if mode ~= "private" then
                if name ~= "empty and NUL files" then
                    expect(name .. " shown during fault " .. at, visible(), seen)
                else                                           -- only the one empty file that cannot be deleted still hides its old one
                    local shown, missing = visible(), 0
                    for line in seen:gmatch("[^\n]+") do if not shown:find(line, 1, true) then missing = missing + 1 end end
                    assert(missing <= 1, name .. " fault " .. at .. " hides " .. missing)
                end
                boot(name .. " after fault " .. at, "private")
            end
            expect(name .. " after fault " .. at, dump(NEW), want)
            expect(name .. " old tree, fault " .. at, dump(OLD), oldDump)
            expect(name .. " both folders, fault " .. at, both(), listed)
        end
        reset(old, before())                                  -- full disk, two starts, then space again
        full = true
        for _ = 1, 2 do
            boot(name, "merged")
            untouched(name .. " full disk", before())
            expect(name .. " shown on a full disk", visible(), seen)
        end
        full = false
        boot(name, "private")
        expect(name .. " after full disk", dump(NEW), want)
    end
end

-- cut twice, with the owner putting his own file there in between
reset({ ["EN/post.txt"] = "abcdefgh" }, {}); boot("count", "private")
local total = steps
for a = 1, total do
    for b = 1, total + 6 do
        for _, edit in ipairs({ "MINE\n", "a longer edit\n", "abcdeXYZ", "abc" }) do
            reset({ ["EN/post.txt"] = "abcdefgh" }, {}); stopAt = a; pcall(boot, "x")
            NEW[N .. "EN/post.txt"] = edit
            stopAt = steps + b; pcall(boot, "x"); stopAt = nil
            boot("two cuts", "private")
            local kept = NEW[N .. "EN/post.txt"] == edit
            -- "abc" is exactly what a half copy looks like: the old file wins, his is kept aside
            if edit == "abc" then for k, v in pairs(NEW) do kept = kept or (k:find("_upgrade/%d+%.bak$") and v == edit) end end
            assert(kept, "edit " .. edit .. " lost, cuts at " .. a .. "," .. b)
            checks = checks + 1
        end
    end
end
-- a board that has moved, whose marker cannot be read this time: nothing comes back
reset(old, { [N .. "storage.ini"] = "private\n", [N .. "EN/c.txt"] = "# c\n" })
unreadable = N .. "storage.ini"
steps = 0
local _, _, writable = selectBoard()
assert(steps == 0 and writable == false, "wrote without knowing the mode")
-- moved by hand under the old guide, server id forgotten
reset(old, { [N .. "storage.ini"] = "Private", [N .. "EN/c.txt"] = "# c\n" })
boot("moved by hand", "private")
expect("moved by hand", dump(NEW), dump({ [N .. "storage.ini"] = "Private", [N .. "EN/c.txt"] = "# c\n", [N .. "serverid.txt"] = sidOld .. "\n" }))
-- a marker with extra lines counts by its first line: a board that has moved must not move again
for _, text in ipairs({ "private\nconflict\n", "\239\187\191  Private  \n\n", "\n\nprivate" }) do
    reset(old, { [N .. "storage.ini"] = text, [N .. "serverid.txt"] = sidNew .. "\n", [N .. "EN/c.txt"] = "# c\n" })
    boot("marker", "private")
    assert(steps == 0 and not NEW[N .. "CH/20_rules.txt"], "moved again: " .. text)
end
-- anything else in the marker is not a finished move
for _, text in ipairs({ "", "  \n", "conflict\nprivate\n", "privat" }) do
    reset(old, { [N .. "storage.ini"] = text, [N .. "EN/c.txt"] = "# c\n" })
    boot("marker", "private")
    assert(NEW[N .. "CH/20_rules.txt"] == RULES and NEW[N .. "storage.ini"] == "private\n", "not moved: " .. text)
end
-- saved by Notepad: a BOM in front of the first category, and in front of a notice's title. Both folders
-- still hold the files afterwards, so the reader also compares two openings of each.
do
    local BOM = "\239\187\191"
    reset({ ["categories.txt"] = BOM .. "10_events|EN|Events\n", ["EN/10_events/10_party.txt"] = BOM .. "# Party\n" }, {})
    boot("BOM", "private")
    assert(NEW[N .. "EN/10_events/10_party.txt"] == BOM .. "# Party\n", "the first category was not moved")
    assert(NBStorage.overlaps(N .. "categories.txt"), "both folders should hold categories.txt here")
    local file = NBReader.scanLanguage("EN", nil, NBReader.scanCategories()).files[1]
    assert(file and file.category == "10_events" and file.title == "Party", "the first category or its title is missing")
    checks = checks + 1
end
-- only the server id is old; a cut while copying it must not leave half an id
reset({ ["serverid.txt"] = sidOld .. "\n" }, { [N .. "EN/c.txt"] = "# c\n" }); boot("sid", "private")
total = steps
for at = 1, total do
    reset({ ["serverid.txt"] = sidOld .. "\n" }, { [N .. "EN/c.txt"] = "# c\n" }); stopAt = at; pcall(boot, "x"); stopAt = nil
    boot("sid", "private")
    assert(NEW[N .. "serverid.txt"] == sidOld .. "\n", "sid lost at " .. at)
    checks = checks + 1
end
-- the owner uploads a notice while the copy is running, at every disk change and after every look at the disk
do
    local first = { ["EN/a.txt"] = "first", ["EN/post.txt"] = "old text" }
    -- "old" is also what our own half copy looks like: his is then kept aside
    local function safe(edit)
        if NEW[N .. "EN/post.txt"] == edit then return true end
        for k, v in pairs(NEW) do if k:find("_upgrade/%d+%.bak$") and v == edit then return true end end
        return false
    end
    for _, edit in ipairs({ "NEW LONGER OWNER EDIT", "MINE", "old" }) do
        for _, hook in ipairs({ "step", "check", "open" }) do
            local lost, at, done = 0, 0, true
            while done do
                at, done = at + 1, false
                reset(first, {})
                local seen = 0
                local function owner()
                    seen = seen + 1
                    if seen == at then done = true; NEW[N .. "EN/post.txt"] = edit end
                end
                if hook == "step" then onStep = owner elseif hook == "check" then onCheck = owner else onOpen = owner end
                boot("upload during copy")
                onStep, onCheck, onOpen = nil, nil, nil
                boot("upload during copy, next start", "private")
                if done and not safe(edit) then lost = lost + 1 end
                checks = checks + 1
            end
            -- the engine cannot create a file only if it is absent, so the moment between the last look and the
            -- opening of the file stays: one look, and the disk change that opens it
            assert(lost == (hook == "open" and 0 or 1), hook .. ": " .. lost .. " moments lose the upload")
        end
    end
    -- the same, and the disk also fails at that very moment: what is there is his, not our half
    reset(first, {}); boot("count", "private")
    for at = 1, steps do
        for _, edit in ipairs({ "NEW LONGER OWNER EDIT", "MINE", "old" }) do
            reset(first, {})
            failAt = at
            onStep = function(n) if n == at then NEW[N .. "EN/post.txt"] = edit end end
            boot("upload during a failed write")
            failAt, onStep = nil, nil
            assert(safe(edit), "failed write " .. at .. " deleted the upload " .. edit)
            boot("upload during a failed write, next start", "private")
            assert(safe(edit), "upload gone after the failed write " .. at)
            checks = checks + 1
        end
    end
    -- the disk fills up in the middle of any write and stays full: players still get the whole old text
    reset(first, {}); boot("count", "private")
    local seen, total = visible(), steps
    local halves = 0
    for at = 1, total do
        for _, left in ipairs({ 0, 5 }) do
            reset(first, {})
            onStep = function(n) if n == at then room = left end end
            if boot("disk full from " .. at) == "merged" then
                expect("shown, disk full from " .. at, visible(), seen)
                if NEW[N .. "_upgrade/1.bak"] then halves = halves + 1 end
            end
            onStep, room = nil, nil
            boot("space again", "private")
            expect("disk full from " .. at, visible(), seen)
        end
    end
    assert(halves > 0, "no half file was put aside on a full disk")
    -- the disk fills up, and then the power goes, or one more disk change fails: once there is space again
    -- the whole text is back, never a half one taken for the real file
    local function halfWay(stage)
        return { [N .. "EN/post.txt"] = "abcd", [N .. "_upgrade/both-folders.txt"] = "end\n",
            [N .. "_upgrade/copying.txt"] = N .. "EN/post.txt\n8\nend\n", [N .. "_upgrade/copying.bin"] = stage }
    end
    for _, start in ipairs({ "copy", "resume" }) do
        for at = 1, total do for later = at, at + 12 do for _, left in ipairs({ 0, 2, 5 }) do for _, kind in ipairs({ "cut", "fault" }) do
            reset({ ["EN/post.txt"] = "abcdefgh" }, start == "copy" and {} or halfWay("abcdefgh"))
            onStep = function(n) if n == at then room = left end end
            if kind == "cut" then stopAt = later else failAt = later end
            pcall(boot, "x")
            onStep, room, stopAt, failAt = nil, nil, nil, nil
            local what = start .. ", full from " .. at .. " with " .. left .. ", " .. kind .. " " .. later
            boot(what, "private")
            assert(NEW[N .. "EN/post.txt"] == "abcdefgh", what .. ": half a notice for good")
            for k in pairs(NEW) do assert(not k:find("_upgrade/copying", 1, true) and not k:find("spare", 1, true), what .. " left " .. k) end
            checks = checks + 1
        end end end end
    end
    -- a write fails, and the owner replaces the half file at any moment while it is being put aside
    for _, edit in ipairs({ "old", "ol", "MINE" }) do
        for _, hook in ipairs({ "step", "check", "open" }) do
            for at = 1, total do
                local lost, when, done = 0, 0, true
                while done do
                    when, done = when + 1, false
                    reset(first, {})
                    failAt = at
                    local n = 0
                    local function owner()
                        n = n + 1
                        if n == when then done = true; NEW[N .. "EN/post.txt"] = edit end
                    end
                    if hook == "step" then onStep = owner elseif hook == "check" then onCheck = owner else onOpen = owner end
                    boot("upload while a half file is put aside")
                    onStep, onCheck, onOpen, failAt = nil, nil, nil, nil
                    if done and not safe(edit) then lost = lost + 1 end
                    checks = checks + 1
                end
                -- one look before the copy opens, one before the half file goes
                assert(lost <= (hook == "open" and 0 or 2), edit .. " " .. hook .. " fault " .. at .. ": " .. lost .. " moments lose the upload")
            end
        end
    end
    -- the record cannot be read back while cleaning up: nothing is deleted on a guess
    reset(first, {})
    onStep = function()
        if NEW[N .. "EN/post.txt"] == "old " then
            NEW[N .. "EN/post.txt"], unreadable, failAt = "old", N .. "_upgrade/copying.txt", steps
        end
    end
    boot("record unreadable", "merged"); onStep, failAt, unreadable = nil, nil, nil
    assert(safe("old"), "deleted without a backup")
    boot("record readable again", "private"); assert(safe("old"))
    -- a new version of the same length arrives right after the half file was saved
    -- (the last pair has the same fingerprint)
    for edit, half in pairs({ BB = "Aa", Ab = "Aa", A = "Aa", ["     ! _"] = "   !    " }) do
        local whole = half .. "123456"
        reset({ ["EN/post.txt"] = whole }, { [N .. "EN/post.txt"] = half, [N .. "_upgrade/both-folders.txt"] = "end\n",
            [N .. "_upgrade/copying.txt"] = N .. "EN/post.txt\n" .. #whole .. "\nend\n", [N .. "_upgrade/copying.bin"] = whole })
        onOpen = function()
            if NEW[N .. "_upgrade/1.bak"] == half then onOpen = nil; NEW[N .. "EN/post.txt"] = edit end
        end
        boot("same length upload", "private")
        assert(NEW[N .. "EN/post.txt"] == edit, "deleted " .. edit .. ", which was never saved")
    end
    -- the same while a half file of the last start is being put aside
    reset({ ["EN/post.txt"] = "abcdefgh" }, halfWay("abcdefgh")); boot("count", "private")
    for fault = 0, steps do for _, hook in ipairs({ "step", "check", "open" }) do -- fault 0: nothing fails
        local lost, at, done, twice = 0, 0, true, false
        while done do
            at, done = at + 1, false
            reset({ ["EN/post.txt"] = "abcdefgh" }, halfWay("abcdefgh"))
            failAt = fault
            local seen = 0
            local function owner()
                seen = seen + 1
                if seen == at then done = true; NEW[N .. "EN/post.txt"] = "MINE" end
            end
            if hook == "step" then onStep = owner elseif hook == "check" then onCheck = owner else onOpen = owner end
            boot("upload during a resume")
            onStep, onCheck, onOpen, failAt = nil, nil, nil, nil
            twice = twice or NEW[N .. "_upgrade/2.bak"] ~= nil
            boot("upload during a resume, next start", "private")
            if done and NEW[N .. "EN/post.txt"] ~= "MINE" then lost = lost + 1 end
            checks = checks + 1
        end
        -- no conditional delete either: one look before the half file goes, one before the new copy opens
        -- (a new copy that is itself cut leaves a second half file to remove)
        local most = hook == "open" and 0 or twice and 3 or 2
        assert(lost <= most and (fault > 0 or lost == most),
            hook .. " fault " .. fault .. ": " .. lost .. " moments lose the upload during a resume")
    end end
    reset({ ["EN/post.txt"] = "abcdefgh" }, halfWay("abcdefgh")); boot("resume", "private")
    assert(NEW[N .. "EN/post.txt"] == "abcdefgh" and NEW[N .. "_upgrade/1.bak"] == "abcd" and logged("was half written"))
    -- without the complete copy nothing proves that a short file is ours
    for _, stage in ipairs({ false, "abcd" }) do
        local start = halfWay(stage or nil)
        start[N .. "EN/post.txt"] = "MINE"
        reset({ ["EN/post.txt"] = "abcdefgh" }, start); boot("nothing to compare", "private")
        assert(NEW[N .. "EN/post.txt"] == "MINE" and logged("may be incomplete; kept"), "short upload taken for a half file")
    end
    -- the same notice in another category, or the same picture in another case, uploaded just before the copy opens
    for _, case in ipairs({ { "EN/post.txt", "EN/n/post.txt" }, { "images/Logo.png", "images/logo.png" } }) do
        reset({ [case[1]] = "OLD" }, { [N .. "categories.txt"] = "n|EN|N\n" })
        onStep = function() if NEW[N .. "_upgrade/copying.txt"] then NEW[N .. case[2]] = "NEW" end end
        boot("upload under another path", "private")
        assert(NEW[N .. case[2]] == "NEW" and not NEW[N .. case[1]], case[1] .. " copied over a newer one")
    end
    -- a copy that is gone when we look again is not a finished copy: the old file has the right size too
    reset({ ["EN/post.txt"] = "abcdefgh" }, {})
    vanish = N .. "EN/post.txt"; boot("file taken away", "merged"); vanish = nil
    boot("file taken away, next start", "private")
    assert(NEW[N .. "EN/post.txt"] == "abcdefgh")
end
-- still on both folders (full disk), then the owner uploads a newer notice into a category
reset({ ["EN/post.txt"] = "OLD" }, { [N .. "categories.txt"] = "n|EN|N\n" })
full = true; boot("full", "merged")
NEW[N .. "EN/n/post.txt"] = "NEW"
expect("upload while on both folders", visible(), "EN/n/post.txt=" .. NBCore.djb2Hex("NEW"))
-- cut anywhere, old folder away for one start, then back: everything still arrives
do
    local two = { ["EN/post.txt"] = "abcdefgh", ["EN/z.txt"] = "second", ["serverid.txt"] = sidOld .. "\n" }
    reset(two, {}); boot("count", "private")
    local total, want, waited = steps, dump(NEW), 0
    for a = 1, total do
        for b = 0, total do                                   -- 0: one cut only
            reset(two, {}); stopAt = a; pcall(boot, "x")
            if b > 0 then stopAt = steps + b; pcall(boot, "x") end
            stopAt = nil
            local copied = NEW[N .. "EN/post.txt"] or NEW[N .. "serverid.txt"]
            local finished = NEW[N .. "storage.ini"] == "private\n"
            local away = OLD; OLD = {}
            local mode = boot("old folder away")
            OLD = away
            if copied and not finished then
                waited = waited + 1
                assert(mode == "merged" and logged("Lua/NoticeBoard is missing"), "went on without the old folder, cuts at " .. a .. "," .. b)
                boot("old folder back", "private")
                expect("old folder back, cuts at " .. a .. "," .. b, dump(NEW), want)
            end
        end
    end
    assert(waited > 100, "no cut during the copy")
end
-- 0.12.1 had seen both folders; the old one is away for this start
reset({}, { [N .. "storage.ini"] = "conflict\n", [N .. "EN/c.txt"] = "# c\n" })
boot("conflict without the old folder", "merged")
assert(logged("Lua/NoticeBoard is missing") and NEW[N .. "storage.ini"] == "conflict\n")
-- a new server whose very first marker was cut has nothing to wait for
for _, text in ipairs({ "", "priv" }) do
    reset({}, { [N .. "storage.ini"] = text }); boot("new server", "private")
    assert(NEW[N .. "storage.ini"] == "private\n")
end
-- moved by hand and marked so, with the record of an interrupted copy left behind: nothing is written
reset({ ["EN/post.txt"] = "abcdefgh" }, { [N .. "storage.ini"] = "private\n", [N .. "EN/post.txt"] = "abc",
    [N .. "_upgrade/copying.txt"] = N .. "EN/post.txt\n8\nend\n", [N .. "_upgrade/copying.bin"] = "abcdefgh" })
boot("private with a record", "private")
assert(steps == 0 and NEW[N .. "EN/post.txt"] == "abc", "a finished board was touched")
-- a picture that cannot be read this time is not taken for a good one
reset({ ["images/logo.png"] = PNG }, { [N .. "images/logo.png"] = ("\0"):rep(9) })
brokenRead = true; boot("read error", "merged"); brokenRead = nil
assert(NEW[N .. "images/logo.png"] == ("\0"):rep(9), "picture touched after a read error")
boot("read error gone", "private")
assert(NEW[N .. "images/logo.png"] == PNG, "picture not repaired")
-- help files are not notices: the mod writes its own, the old ones stay where they are
reset({ ["README.txt"] = "r\n", ["images/00_README.txt"] = "r\n", ["EN/post.txt"] = "OK" }, {})
boot("help files", "private")
assert(NEW[N .. "EN/post.txt"] == "OK" and not NEW[N .. "README.txt"] and not NEW[N .. "images/00_README.txt"])
-- an old folder that lists nothing is named in the log
reset({ ["EN/post.txt"] = "OK" }, {})
unlistable = N .. "EN/"; boot("folder without list permission", "private"); unlistable = nil
assert(logged("these old folders had nothing more to copy") and logged(N .. "EN"), "silent")
-- also when a file of the same name in the new folder makes it look listed
reset({ ["EN/a.txt"] = "A", ["EN/b.txt"] = "B" }, { [N .. "EN/a.txt"] = "A" })
unlistable = N .. "EN/"; boot("folder without list permission, same name", "private"); unlistable = nil
assert(logged("these old folders had nothing more to copy") and logged(N .. "EN"), "silent")
-- single player moves the server id too: the same folder may host a co-op game later
reset({ ["EN/post.txt"] = "OK", ["serverid.txt"] = sidOld .. "\n" }, {})
function isServer() return false end
boot("single player", "private")
function isServer() return true end
assert(NEW[N .. "serverid.txt"] == sidOld .. "\n", "server id left behind")
-- an empty old server id is not worth copying, on this start or any later one
reset({ ["EN/post.txt"] = "OK", ["serverid.txt"] = "\n" }, {}); boot("empty server id", "private")
steps = 0; boot("empty server id", "private")
assert(steps == 0 and not NEW[N .. "serverid.txt"], "copies an empty server id")
-- Windows: names that differ only in case are the same file
anyCase = true
reset({ ["EN/news.only.txt"] = "# only", ["images/logo.png"] = PNG }, { [N .. "EN/news.ONLY.txt"] = "", [N .. "images/Logo.png"] = "\137PNGnew" })
boot("names in another case", "private")
expect("names in another case", dump(NEW), dump({ [N .. "EN/news.only.txt"] = "# only", [N .. "images/Logo.png"] = "\137PNGnew", [N .. "storage.ini"] = "private\n" }))
expect("counted once", both(), "images/Logo.png")
anyCase = false
-- a file name the board cannot publish does not block the others
reset({ ["EN/bad\nfile.txt"] = "BAD", ["EN/post.txt"] = "OK" }, {})
boot("bad name", "private")
assert(NEW[N .. "EN/post.txt"] == "OK")
-- two old notices (or pictures) with the same name: a power cut anywhere must not change the outcome
for label, old in pairs({
    ["both short"] = { ["EN/post.txt"] = "ROOT", ["EN/a/post.txt"] = "CATEGORY" },
    ["root over the size limit"] = { ["EN/post.txt"] = string.rep("x", 205 * 1024), ["EN/a/post.txt"] = "shown" },
    ["pictures"] = { ["EN/p.txt"] = "p", ["images/logo.png"] = "\137PNG-1", ["images/Logo.png"] = "\137PNG-22" },
}) do
    local start = { [N .. "categories.txt"] = "a|EN|A\n" }
    reset(old, start); boot(label, "private")
    local want, seen, total = dump(NEW), visible(), steps
    for at = 1, total do
        reset(old, start); stopAt = at; pcall(boot, "x"); stopAt = nil
        boot(label, "private")
        expect(label .. " files, cut at " .. at, dump(NEW), want)
        expect(label .. " shown, cut at " .. at, visible(), seen)
    end
end
-- an old category file the board refuses to read: the move waits, the notices are still served
reset({ ["categories.txt"] = string.rep("# x\n", 2049), ["EN/post.txt"] = "OK" }, { [N .. "EN/post.txt"] = "" }) -- an empty new file does not hide them
for _ = 1, 2 do
    boot("long category file", "merged")
    expect("long category file", visible(), "EN//post.txt=" .. NBCore.djb2Hex("OK"))
end
print("test_migrate: ok, " .. checks .. " checks, " .. points .. " power cuts, " .. faults .. " injected faults, "
    .. #names .. " cases x 2 markers")
