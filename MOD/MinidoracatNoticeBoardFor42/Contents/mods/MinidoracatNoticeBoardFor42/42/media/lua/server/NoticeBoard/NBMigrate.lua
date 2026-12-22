-- 42.23 起只寫得進 mod_storage；開服時把 42.22 公告樹（Lua/NoticeBoard）裡新位置沒有的檔補過來。
-- 新位置有內容的檔一律不動、也不移開：沒有修改時間可比，猜哪份完整會蓋掉服主的新版。
-- 舊樹不寫、不刪。先列出要補的檔，再逐檔複製；全部補完呼叫端才把 storage.ini 寫成 private。
NBMigrate = NBMigrate or {}

local Storage = NBStorage
local Reader = NBReader
local SEP = getFileSeparator()
local ROOT = Reader.NOTICE_ROOT .. SEP
local CATEGORIES = ROOT .. Reader.CATEGORY_FILE
local WORK = ROOT .. "_upgrade" .. SEP
local COPYING = WORK .. "copying.txt" -- 正在複製的檔與應有大小，斷電後只收拾這一個
local STAGE = WORK .. "copying.bin" -- 那個檔的完整內容：分得出半份檔和服主自己放的檔
local SPARE = WORK .. "spare.bin" -- 再一份，只用來佔位置：磁碟滿時刪掉它，半份檔才有地方備份
-- 第一次搬之前兩邊就都有的檔（用新的），給服主對照；有這個檔就代表搬過了
local BOTH = WORK .. "both-folders.txt"
local SERVER_ID = ROOT .. "serverid.txt"
local IMAGES = ROOT .. NBImage.IMAGE_DIR

local function close(stream)
    if stream then pcall(function() stream:close() end) end
end

local function drop(path)
    if Storage.present(path, false) then getModStorage():delete(path) end
    if Storage.present(path, false) then error("cannot delete " .. path) end
end

-- Java 例外不會變成 Lua 錯誤，只會少回一個值（MethodCaller.java），所以每個數字都要驗。
local function number(value)
    if type(value) ~= "number" then error("interrupted file read") end
    return value
end

-- 引擎先找新位置，沒有才讀舊的；fn 拿到開好的串流。
local function reading(path, fn)
    local input = Storage.input(path)
    if not input then error("cannot read " .. path) end
    local ok, result = pcall(fn, input)
    close(input)
    if not ok then error(path .. ": " .. tostring(result)) end
    return result
end

local function sizeOf(path)
    return reading(path, function(input) return number(input:available()) end)
end

-- 一次 4 bytes，剩不到 4 就一個；回傳值與剩餘長度。
local function nextBytes(input, left)
    if left >= 4 then return number(input:readInt()), left - 4 end
    return number(input:readUnsignedByte()), left - 1
end

-- 引擎的整檔複製，寫完核對大小。正式位置剛好有檔（服主這時放進來的）就不寫，回 false。
-- 失敗時只清自己的工作檔；正式位置的可能已經是服主放的，由呼叫端比對內容後才清。
local function copy(from, to)
    local working = string.sub(to, 1, #WORK) == WORK
    return reading(from, function(input)
        local size = number(input:available())
        if not working and Storage.present(to, false) then return false end
        local output = Storage.output(to)
        if not output then error("cannot write " .. to) end
        local ok, sent = pcall(function() return input:transferTo(output) end)
        close(output)
        -- 要先確認新位置真的有檔：沒有的話 sizeOf 讀到的是舊檔，大小當然一樣
        if not ok or sent ~= size or not Storage.present(to, false) or sizeOf(to) ~= size then
            if working then pcall(drop, to) end
            error("cannot write all of " .. to)
        end
        return true
    end)
end

local function readLines(path)
    local reader = Storage.reader(path)
    if not reader then error("missing " .. path) end
    local lines = {}
    local ok, err = pcall(function()
        while true do
            local line = Storage.line(reader:readLine())
            if line == nil then return end
            lines[#lines + 1] = line
        end
    end)
    close(reader)
    if not ok then error(err) end
    return lines
end

-- 工作檔以一行 end 收尾：少了就是寫到一半，回 nil。
local function readRecord(path)
    if not Storage.present(path, false) then return nil end
    local lines = readLines(path)
    if table.remove(lines) ~= "end" then return nil end
    return lines
end

local function writeRecord(path, lines)
    local writer = Storage.writer(path)
    if not writer then error("cannot write " .. path) end
    local body = table.concat(lines, "\n")
    writer:write((#lines > 0 and body .. "\n" or "") .. "end\n")
    writer:close()
    local back = readRecord(path)
    if not back or table.concat(back, "\n") ~= body then
        pcall(drop, path) -- 下次開服會讀它，不能留下缺行的
        error("write not verified " .. path)
    end
end

-- 0 bytes、整份空白或整份 NUL 都算沒有內容。
local function hasContent(path)
    if string.match(string.lower(path), "%.png$") then
        return reading(path, function(input)
            local left, value = number(input:available()), 0
            while left > 0 and value == 0 do value, left = nextBytes(input, left) end
            return value ~= 0
        end)
    end
    local reader = Storage.reader(path)
    if not reader then error("cannot read " .. path) end
    local found = false
    local ok, err = pcall(function()
        while not found do
            local line = Storage.line(reader:readLine())
            if line == nil then return end
            found = string.find(line, "[^%s%z]") ~= nil
        end
    end)
    close(reader)
    if not ok then error(err) end
    return found
end

-- 新位置沒有這個檔的內容才回 true；沒有內容的檔會遮住舊檔，順手移開。
local function vacant(path)
    if not Storage.present(path, false) then return true end
    if hasContent(path) then return false end
    drop(path)
    return true
end

local function wantedFiles(directory, wanted, visit)
    local files = Storage.list(directory)
    for i = 0, files:size() - 1 do
        local name = files:get(i)
        if Storage.validName(name) then visit(directory .. SEP .. name, name, wanted(name)) end
    end
end

-- path 比 whole 短，而且內容就是它的開頭。same：要一樣長，也就是完全相同。
local function beginsLike(whole, path, same)
    return reading(whole, function(all)
        return reading(path, function(input)
            local left, size = number(input:available()), number(all:available())
            if left > size or (left == size) ~= same then return false end
            while left > 0 do
                local want = nextBytes(all, left)
                local got
                got, left = nextBytes(input, left)
                if got ~= want then return false end
            end
            return true
        end)
    end)
end

-- 大小加內容，一次開檔讀完：分兩次開，中間可能已經換了檔。
local function fingerprint(path)
    return reading(path, function(input)
        local left, sum = number(input:available()), 0
        local size = left
        while left > 0 do
            local value
            value, left = nextBytes(input, left)
            sum = (sum * 65599 + value) % 68719476731
        end
        return size .. ":" .. sum
    end)
end

-- 列完清單之後服主才放的同一則公告（別的分類）或同名圖片（大小寫不同）：用他的，舊的不補。
local function replaced(item)
    local found = false
    local function look(path)
        found = found or (path ~= item.path and Storage.present(path, false) and not Storage.present(path, true)
            and hasContent(path))
    end
    if item.image then
        wantedFiles(IMAGES, NBImage.isValidName, function(path, name, wanted)
            if wanted and string.lower(name) == item.key then look(path) end
        end)
    else
        for d = 1, #item.directories do look(item.directories[d] .. SEP .. item.name) end
    end
    return found
end

-- 移開半份檔：先另存，再確認另存的和現檔都還是證明過的那份才刪；服主換了檔就留著他的。
local function setAside(path)
    local half = fingerprint(path)
    if not beginsLike(STAGE, path, false) then return false end
    local n = 1
    while Storage.present(WORK .. n .. ".bak", false) do n = n + 1 end
    local backup = WORK .. n .. ".bak"
    pcall(drop, SPARE) -- 磁碟滿時騰出位置。STAGE 不能先刪：再斷一次就沒得比對，半份檔會被當成正式版
    copy(path, backup)
    if fingerprint(backup) ~= half or not beginsLike(backup, path, true) then return false end
    drop(path)
    return true
end

-- 上次斷在複製途中：移開半份檔，接著的搬移會重新補上。回傳給 log 的說明。
-- 半份檔＝比 copying.bin 短，而且內容就是它的開頭。only 不是 nil 時只處理那一個檔。
function NBMigrate.resume(only)
    local record = readRecord(COPYING)
    local path, size = record and record[1], record and tonumber(record[2])
    if only and path ~= only then return nil end
    local note
    if path and size and Storage.present(path, false) and sizeOf(path) < size then
        if not Storage.present(STAGE, false) or sizeOf(STAGE) ~= size then
            note = path .. " may be incomplete; kept, there is nothing to compare it with"
        elseif setAside(path) then
            note = path .. " was half written; copied again"
        end
    end
    drop(COPYING)
    drop(STAGE)
    drop(SPARE)
    return note
end

local function fill(item)
    local path = item.path
    if not vacant(path) then return false end
    copy(path, STAGE) -- 新位置沒有，讀到的是舊檔
    copy(STAGE, SPARE)
    writeRecord(COPYING, { path, tostring(sizeOf(STAGE)) })
    local ok, copied = pcall(function() return not replaced(item) and copy(STAGE, path) end)
    if not ok then
        pcall(NBMigrate.resume, path) -- 半份檔會遮住舊檔，現在就收拾；收拾不了就留給下次開服
        error(copied)
    end
    drop(COPYING) -- 先刪紀錄：有紀錄就一定比對得到完整內容
    drop(STAGE)
    drop(SPARE)
    return copied
end

-- 只有舊位置有識別碼：搬過來，否則服主封存舊資料夾後全服已讀會重來。單人也搬，同一台可能再開合作模式。
function NBMigrate.serverId()
    local note = NBMigrate.resume(SERVER_ID)
    if Storage.present(SERVER_ID, true) and vacant(SERVER_ID) and hasContent(SERVER_ID) then
        fill({ path = SERVER_ID, directories = {} })
    end
    return note
end

-- 和 NBReader.scanDirectory 發布公告的條件相同；發布不了的檔不搬。
local function isNotice(name)
    return Reader.isNoticeFile(name) and string.len(name) <= Reader.MAX_ID_UTF16 and not string.find(name, "[%c|=]")
end

local function sameName(name)
    return name
end

-- 回傳 todo（要補的檔）、kept（兩邊都有，或新位置已有同一則公告、同名圖片，舊的不用）
-- 與 unlisted（舊資料夾存在，但沒列到「只有舊的才有」的檔；引擎列不出來時也是這樣，分不出來）。
local function plan()
    local todo, kept, unlisted, problem = {}, {}, {}, nil
    local function unmask(path)
        local ok, err = pcall(function()
            if Storage.present(path, true) then vacant(path) end
        end)
        if not ok then problem = problem or err end
    end

    -- 第一輪只移開空檔：之後就算搬不成，空檔也不會遮住舊公告。
    unmask(CATEGORIES)
    local categories = Reader.scanCategories(nil) -- 新檔優先；沒有才讀到舊檔
    problem = problem or categories.readError
    -- 公告的 ID 是裸檔名、圖片不分大小寫；舊的補進來會搶先勝出，所以同一組裡新位置有同名就不補。
    local groups = { { directories = { IMAGES }, wanted = NBImage.isValidName, key = string.lower } }
    local languages = Reader.getLanguageCodes()
    for i = 1, #languages do
        local directories = { ROOT .. languages[i] }
        for k = 1, #categories.keys do directories[k + 1] = directories[1] .. SEP .. categories.keys[k] end
        groups[i + 1] = { directories = directories, wanted = isNotice, key = sameName }
    end
    for g = 1, #groups do
        for d = 1, #groups[g].directories do
            wantedFiles(groups[g].directories[d], groups[g].wanted, function(path, _, wanted)
                if wanted then unmask(path) end
            end)
        end
    end
    if problem then error(problem) end

    if Storage.present(CATEGORIES, true) then
        if Storage.present(CATEGORIES, false) then
            kept[1] = CATEGORIES
        else
            todo[1] = { path = CATEGORIES, directories = {} }
        end
    end
    -- 第二輪重新列檔：不分大小寫的磁碟上，移開空檔後才看得到舊檔原本的拼法。
    for g = 1, #groups do
        local group, pending, taken = groups[g], {}, {}
        for d = 1, #group.directories do
            local directory, aliases, old = group.directories[d], {}, false
            wantedFiles(directory, group.wanted, function(path, name, wanted)
                local inOld = Storage.present(path, true)
                old = old or (inOld and not Storage.present(path, false))
                if not wanted or not Storage.listed(directory, name, aliases) then return end
                if not Storage.present(path, false) then
                    pending[#pending + 1] = { path = path, name = name, key = group.key(name),
                        directories = group.directories, image = group.key == string.lower }
                elseif inOld then
                    -- 舊邊也有這條路徑：可能是上次搬到一半留下的，不能因此略過另一份同名舊檔
                    kept[#kept + 1] = path
                elseif hasContent(path) then
                    taken[group.key(name)] = true
                end
            end)
            if not old and Storage.present(directory, true) then unlisted[#unlisted + 1] = directory end
        end
        NBCore.sortSafe(pending, function(a, b) return a.path < b.path end) -- 斷電重來也照同一個順序
        for i = 1, #pending do
            if taken[pending[i].key] then
                kept[#kept + 1] = pending[i].path
            else
                todo[#todo + 1] = pending[i]
            end
        end
    end
    return todo, kept, unlisted
end

-- 失敗就丟錯：呼叫端照「新檔優先、缺的讀舊檔」繼續服務，下次開服接著補。
function NBMigrate.run()
    local todo, kept, unlisted = plan()
    -- 搬過一部分之後，自己補過去的檔也會「兩邊都有」，所以只認第一次搬之前的紀錄。
    local recorded = readRecord(BOTH)
    if recorded then kept = recorded else writeRecord(BOTH, kept) end
    NBMigrate.serverId()
    local copied = 0
    for i = 1, #todo do
        if fill(todo[i]) then copied = copied + 1 end
    end
    return { copied = copied, kept = kept, unlisted = unlisted }
end

-- 搬過（不一定搬完）。舊資料夾之後不見時，用它分辨「沒搬完」和「本來就沒有舊公告」。
function NBMigrate.started()
    return Storage.present(BOTH, false)
end

-- 給管理視窗：搬之前兩邊就都有的檔數。
function NBMigrate.keptCount()
    local ok, record = pcall(readRecord, BOTH)
    return ok and record and #record or 0
end

return NBMigrate
