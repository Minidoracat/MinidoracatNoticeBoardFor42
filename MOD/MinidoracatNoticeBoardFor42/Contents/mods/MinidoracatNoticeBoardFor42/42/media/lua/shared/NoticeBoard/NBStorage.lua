-- 相對路徑只交給本 MOD 的儲存 API。實體路徑只用於判定來源與交給 getTexture。
NBStorage = NBStorage or {}
local Storage = NBStorage
local SEP = getFileSeparator()
local PRIVATE = "mod_storage" .. SEP .. "minidoracatnoticeboardfor42" .. SEP
local LEGACY = "Lua" .. SEP

function Storage.prefix(legacy)
    if legacy then return LEGACY end
    return PRIVATE
end

function Storage.absolute(path, legacy)
    local root = getMyDocumentFolder()
    if type(root) ~= "string" or root == "" then error("cachedir unavailable") end
    return root .. SEP .. Storage.prefix(legacy) .. path
end

-- 判斷單一實體根，不能用 ModStorage.exists（它和 reader 一樣會回退）。
function Storage.present(path, legacy)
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
    local storage = getModStorage()
    local reader = storage:reader(path)
    local exists
    if not reader then exists = storage:exists(path) end
    if not reader and exists ~= false then error("existing file unreadable: " .. path) end
    return reader
end

function Storage.writer(path)
    return getModStorage():writer(path)
end

function Storage.input(path)
    return getModStorage():dataInput(path)
end

function Storage.output(path)
    return getModStorage():dataOutput(path)
end

function Storage.list(path)
    return getModStorage():list(path)
end

-- ModStorage 對路徑的每段都查保留名稱，Java 拋錯即使被 pcall 接住仍會記引擎錯誤。
function Storage.validName(name)
    if string.find(name, "..", 1, true) or string.find(name, "[/\\]") then return false end
    local stem = string.upper(string.match(name, "^[^.]*"))
    return stem ~= "CON" and stem ~= "PRN" and stem ~= "AUX" and stem ~= "NUL"
        and not string.match(stem, "^COM[1-9]$") and not string.match(stem, "^LPT[1-9]$")
end

-- private：只認新位置。merged（還沒搬完）：新檔優先、缺的讀舊檔，和引擎的回退一致。
-- pass（"new"／"old"）讓 NBReader.scanLanguage 在 merged 時把兩邊分開掃。
function Storage.published(path)
    if Storage.board == "private" then return Storage.present(path, false) end
    if Storage.board ~= "merged" then return false end
    if Storage.present(path, false) then return Storage.pass ~= "old" end
    return Storage.pass ~= "new" and Storage.present(path, true)
end

-- 聯集先列私檔；只在拼法相撞時才以不同大小寫的目錄查找，不能從分隔符推斷磁碟行為。
function Storage.listed(directory, name, aliases)
    local key = string.lower(name)
    if aliases[key] and Storage.present(string.lower(directory) .. SEP .. name, false) then
        return false
    end
    if not Storage.published(directory .. SEP .. name) then return false end
    aliases[key] = true
    return true
end

-- 私檔可能在替換期間短暫消失又重現，只查開檔前後會漏掉中途取得的舊串流。
-- 僅在管理者未封存同名舊檔時，另開一份核對。
function Storage.overlaps(path)
    return Storage.board == "private" and Storage.present(path, true)
end

return Storage
