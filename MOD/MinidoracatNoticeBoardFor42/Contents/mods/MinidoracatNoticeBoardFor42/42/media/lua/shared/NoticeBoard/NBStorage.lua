-- 相對路徑只交給本 MOD 的儲存 API。實體路徑只用於判定來源與交給 getTexture。
NBStorage = NBStorage or {}
local Storage = NBStorage
local SEP = getFileSeparator()
local PRIVATE = "mod_storage" .. SEP .. "minidoracatnoticeboardfor42" .. SEP
local LEGACY = "Lua" .. SEP

function Storage.prefix(legacy)
    -- compat-4222: 穩定後刪 API 判斷，保留 legacy 參數以定位舊檔。
    if getModStorage ~= nil and not legacy then return PRIVATE end
    return LEGACY
end

function Storage.absolute(path, legacy)
    local root = getMyDocumentFolder()
    if type(root) ~= "string" or root == "" then error("cachedir unavailable") end
    return root .. SEP .. Storage.prefix(legacy) .. path
end

-- 判斷單一實體根，不能用 ModStorage.exists（它和 reader 一樣會回退）。
function Storage.present(path, legacy)
    -- compat-4222: 穩定後刪 cacheFileExists 分支，保留兩個實體根的 fileExists。
    if getModStorage == nil then return cacheFileExists(path) == true end
    local found = fileExists(Storage.absolute(path, legacy))
    if type(found) ~= "boolean" then error("storage probe failed") end
    return found
end

-- Java 讀取中斷可能回零個值，正常 EOF 則回一個 nil。賦值後就無法區別。
function Storage.line(...)
    if select("#", ...) ~= 1 then error("interrupted file read") end
    return (...)
end

-- 編輯器可能寫一個 BOM；只接受出現在首行之前的那一個。
-- 標準 Lua 離線測試讀 UTF-8 bytes；Kahlua 的 Java String 用一個 code unit。
local BYTE_STRINGS = type(getTimestampMs) ~= "function"
function Storage.firstLine(reader)
    local line = Storage.line(reader:readLine())
    if line and BYTE_STRINGS and string.sub(line, 1, 3) == "\239\187\191" then return string.sub(line, 4) end
    if line and string.byte(line) == 0xFEFF then return string.sub(line, 2) end
    return line
end

function Storage.reader(path)
    local reader, exists
    if getModStorage ~= nil then
        local storage = getModStorage()
        reader = storage:reader(path)
        if not reader then exists = storage:exists(path) end
    -- compat-4222: 穩定後刪舊 reader／存在性查詢，保留讀取錯誤防護。
    else
        reader = getFileReader(path, false)
        if not reader then exists = cacheFileExists(path) end
    end
    if not reader and exists ~= false then error("existing file unreadable: " .. path) end
    return reader
end

function Storage.writer(path)
    if getModStorage ~= nil then return getModStorage():writer(path) end
    -- compat-4222: 穩定後刪 getFileWriter，保留 writer。
    return getFileWriter(path, true, false)
end

function Storage.input(path)
    if getModStorage ~= nil then return getModStorage():dataInput(path) end
    -- compat-4222: 穩定後刪 getFileInput，保留 dataInput。
    return getFileInput(path)
end

function Storage.output(path)
    if getModStorage ~= nil then return getModStorage():dataOutput(path) end
    -- compat-4222: 穩定後刪 getFileOutput，保留 dataOutput。
    return getFileOutput(path)
end

function Storage.list(path)
    if getModStorage ~= nil then return getModStorage():list(path) end
    -- compat-4222: 穩定後刪舊列舉，保留 list 及來源篩選。
    return listFilesInZomboidLuaDirectory(path)
end

-- ModStorage 對路徑的每段都查保留名稱，Java 拋錯即使被 pcall 接住仍會記引擎錯誤。
function Storage.validName(name)
    -- compat-4222: 穩定後刪舊引擎放行，保留路徑與保留名檢查。
    if getModStorage == nil then return true end
    if string.find(name, "..", 1, true) or string.find(name, "[/\\]") then return false end
    local stem = string.upper(string.match(name, "^[^.]*"))
    return stem ~= "CON" and stem ~= "PRN" and stem ~= "AUX" and stem ~= "NUL"
        and not string.match(stem, "^COM[1-9]$") and not string.match(stem, "^LPT[1-9]$")
end

-- server 在啟動時選定整棵管理樹。舊樹唯讀；若有人中途放入私檔，不可讀到遮蔽它的新內容。
function Storage.published(path)
    -- compat-4222: 穩定後刪單根放行，保留舊公告與已切換樹的區分。
    if getModStorage == nil then return true end
    if Storage.board == "private" then return Storage.present(path, false) end
    if Storage.board ~= "legacy" then return false end
    if Storage.present(path, false) then
        -- 掃描與編碼各有自己的 I/O 錯誤處理，不能讓它們把混根當成單一檔案讀不到。
        Storage.board = "blocked"
        error("board storage conflict")
    end
    return Storage.present(path, true)
end

-- 聯集先列私檔；只在拼法相撞時才以不同大小寫的目錄查找，不能從分隔符推斷磁碟行為。
function Storage.listed(directory, name, aliases)
    local key = aliases and string.lower(name)
    if aliases and aliases[key] and Storage.present(string.lower(directory) .. SEP .. name, false) then
        return false
    end
    if not Storage.published(directory .. SEP .. name) then return false end
    if aliases then aliases[key] = true end
    return true
end

-- 私檔可能在替換期間短暫消失又重現，只查開檔前後會漏掉中途取得的舊串流。
-- 僅在管理者未封存同名舊檔時，另開一份核對。
function Storage.overlaps(path)
    return Storage.board == "private" and Storage.present(path, true)
end

return Storage
