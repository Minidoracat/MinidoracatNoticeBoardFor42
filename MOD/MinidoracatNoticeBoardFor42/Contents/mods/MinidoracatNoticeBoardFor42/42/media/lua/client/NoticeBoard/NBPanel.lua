require "ISUI/ISCollapsableWindowJoypad"
require "ISUI/ISRichTextPanel"
require "ISUI/ISButton"
require "ISUI/ISTextEntryBox"
require "ISUI/ISContextMenu"
require "ISUI/ISLayoutManager"
require "ISUI/ISScrollingListBox"

if not NBCore then
    require "NoticeBoard/NBCore"
end
if not MDParser then
    require "NoticeBoard/MDParser"
end
if not NBClient then
    require "NoticeBoard/NBClient"
end
if not NBImageCache then
    require "NoticeBoard/NBImageCache"
end
if not NBToast then
    require "NoticeBoard/NBToast"
end
if not NBSkin then
    require "NoticeBoard/NBSkin"
end
if not NBOptions then
    require "NoticeBoard/NBOptions"
end

local Core = NBCore
local Parser = MDParser
local Client = NBClient
local ImageCache = NBImageCache
local Skin = NBSkin
local Options = NBOptions
if not Core or not Parser or not Client or not ImageCache or not NBToast or not Skin
    or not Options then
    error("NoticeBoard UI dependencies failed to load")
end

NBPanel = ISCollapsableWindowJoypad:derive("NBPanel")
-- 開關公告欄的快捷鍵綁定名：NBFloatButton 登記按鍵、Dock 的 bind 與 Toast 的開啟提示共用
NBPanel.TOGGLE_BIND = "MinidoracatNoticeBoard_Toggle"

-- 色票的唯一權威來源在 NBSkin.COLORS（三個 UI 檔共用；docs/UI_DESIGN.md §0）
local COLORS = Skin.COLORS

-- 家族 UI 框架的圖示表（框架 API v1 rev>=2 才有）。缺框架／舊框架／能力關閉一律留 nil，
-- 文件樹與工具列各自退回純文字——圖示是外觀升級，不是功能前提（同 NBSkin 的退回紅線）。
-- 綁定時機安全：NBSkin 在它的檔頭已經 pcall(require, "MinidoracatUI/V1")，而本檔 require
-- 了 NBSkin，所以這裡讀到的全域已是最終狀態。
local Icons = nil
-- 框架的公開斷行（API v1 rev>=16、能力 textWrap）。缺席時搜尋的空狀態改成單行截斷，查詢字本身仍在輸入框裡。
local TextWrap = nil
-- 框架的鍵盤＋手把焦點（API v1 rev>=16、能力 focus 與 focusCaption）。缺席時面板只有滑鼠操作，其餘不變。
local Focus = nil
do
    local ui = MinidoracatUI and MinidoracatUI.v1
    if ui and ui.API_MAJOR == 1 and ui.API_REVISION >= 2
        and ui.CAPABILITIES and ui.CAPABILITIES.icons and ui.Icons then
        Icons = ui.Icons
    end
    if ui and ui.API_MAJOR == 1 and ui.API_REVISION >= 16 and ui.CAPABILITIES
        and ui.CAPABILITIES.textWrap and ui.Text and type(ui.Text.wrap) == "function" then
        TextWrap = ui.Text.wrap
    end
    if ui and ui.API_MAJOR == 1 and ui.API_REVISION >= 16 and ui.CAPABILITIES
        and ui.CAPABILITIES.focus and ui.CAPABILITIES.focusCaption and ui.Focus then
        Focus = ui.Focus
    end
end

-- 畫一顆圖示；回 true = 畫成功（呼叫端改用圖示版面），false = 呼叫端自己退回文字。
-- 工具列每顆獨立依回傳值退回；文件樹的縮排彼此耦合，另在 NBDocTree:new 預探測四張
-- 核心資產，採全有或全無，避免分類與公告落在不同縮排層。
local function drawIcon(element, name, x, y, size, color)
    if not Icons then
        return false
    end
    return Icons.draw(element, name, x, y, size, color) == true
end

-- 預設尺寸取螢幕比例，讓各種解析度都佔差不多的視覺比重（固定像素在 1080p 剛好、在 4K 會小得可笑）。
-- 但寬高都要設上限：純文字一行太長就難讀了，不能讓 4K 開出一條橫幅。
-- 玩家調整過尺寸後由 ISLayoutManager 記憶（layout.ini），這裡只影響「沒有既有紀錄」的第一次開窗；
-- 已經開過面板的玩家要按「重設大小」才會吃到新的預設值（同一份 defaultSize()）。
-- 方案 A（2026-12-12）把比例從 0.72/0.88 降到 0.52/0.70（1080p：1382×950 -> 998×756）：文字欄有
-- 41 字上限之後，舊尺寸右邊留下一大片空白，視窗又蓋掉大半個遊戲畫面。寬度另有下限
-- 「側欄滿寬 + 一欄完整文字 + 內文左右邊界」，翻譯包字型較寬時（實機 CatLangFor42 每字 16px）
-- 才不會一開就把文字欄擠窄；下限本身再被螢幕寬的 0.72 夾住（舊比例），小螢幕不至於滿版。
local DEFAULT_WIDTH_RATIO = 0.52
local DEFAULT_HEIGHT_RATIO = 0.70
local MAX_DEFAULT_WIDTH_RATIO = 0.72
local MAX_DEFAULT_WIDTH = 1440
local MAX_DEFAULT_HEIGHT = 1080
local SCREEN_MARGIN = 80
local MINIMUM_WIDTH = 420
local MINIMUM_HEIGHT = 260
local TOOLBAR_BUTTON_GAP = 6
-- 工具列圖示：14px 在 24px 高的按鈕裡不擠到上下邊，又比 NewSmall 字高小一號。
-- gap 5 不是自選值——原生 ISButton 把圖示與標題的間距寫死成 5（ISButton.lua:238-246），
-- 按鈕寬要加的就是「圖示 + 那個 5」，少加會把標題推出按鈕右緣。
local TOOLBAR_ICON_SIZE = 14
local TOOLBAR_ICON_GAP = 5
-- 側欄寬 = min(floor(視窗寬 x 0.32), 320)。比例讓大視窗多分一點給目錄，上限保證寬視窗的
-- 目錄不會寬到浪費。320：標題的日期拆到右側小字之後，約 17 個全形字放得下大多數標題（方案 A）。
-- 沒有下限：視窗窄於 640 就強制收合，最窄的側欄是 floor(640 x 0.32) = 204。
local SIDEBAR_MAX_WIDTH = 320
local SIDEBAR_WIDTH_RATIO = 0.32
-- 視窗窄於這個寬度就強制收合側欄：640 扣掉側欄 204 只剩 436 給內文，
-- 再窄下去含圖公告會擠成一條。強制期間玩家的偏好照常保存，拉寬就自動回來。
local SIDEBAR_FORCE_COLLAPSE_WIDTH = 640
-- 文件樹一列的內部版面（單位 px，相對於側欄左緣）。圖示版與純文字版各一套：
-- 圖示缺席（框架舊／資產缺）時退回原本的 ASCII 記號欄位，不能留著為圖示預留的縮排——
-- 那會變成一整條看不出理由的空白。
local TREE_MARKER_X = 6
local TREE_CATEGORY_TEXT_X = 18
local TREE_FILE_TEXT_X = 26
-- 圖示版：分類是 chevron(4) -> folder(20) -> 文字(38)；公告是 document(22) -> 文字(40)，
-- 讓公告的圖示落在 folder 與分類文字之間，視覺上就是「縮進一層」。
local TREE_ICON_SIZE = 14
local TREE_CHEVRON_X = 4
local TREE_FOLDER_X = 20
local TREE_ICON_CATEGORY_TEXT_X = 38
local TREE_DOCUMENT_X = 22
local TREE_ICON_FILE_TEXT_X = 40
local TREE_ICON_KEYS = { "chevronDown", "chevronRight", "folder", "document" }
local TREE_ROW_PAD_Y = 3
local TREE_ACCENT_WIDTH = 2
local TREE_DOT_SIZE = 8
local TREE_DOT_RIGHT = 14
local TREE_TEXT_RIGHT_PAD = 20
-- 列右側小字（日期／分類未讀數）與標題之間的間距
local TREE_TRAIL_GAP = 6
-- 垂直捲軸出現時，文字留白與未讀點要一起讓開的寬度。原生 vscroll 是 x = 寬-16、寬 17
-- （ISScrollBar.lua:274-276），而 ISScrollingListBox:prerender 把 stencil 右緣收到
-- vscroll.x + 3 = 寬-13（ISScrollingListBox.lua:494-496）——未讀點原本從 寬-14 起、邊長 8，
-- 只剩 1px 露在裁切範圍內。兩者同時平移 17px：紅點與文字之間原本的 6px 間距不變。
local TREE_VSCROLL_WIDTH = 17
-- 展開／收合記號。**只能是 ASCII**：Kahlua 原始碼不吃非 ASCII 字面值（見 docs 與家族慣例），
-- 而這兩個字元在任何字型下都畫得出來，不需要額外貼圖。
local TREE_MARKER_EXPANDED = "-"
local TREE_MARKER_COLLAPSED = "+"
-- 語系根層（伺服器沒給分類、或舊版 server 完全沒有這個概念）的分類鍵
local ROOT_CATEGORY = ""
local SCROLLBAR_WIDTH = 13
local LINK_TOOLTIP_PAD = 6
-- 內文文字欄的寬度上限：約 40 個全形字（使用者裁定，2026-11-17）。一行太長，眼睛換行時找不到下一行的開頭。
-- 用內文字型（NewSmall）實際量 41 個全形字：多 1 字是餘裕，剛好等寬的一行不保證放得下。不能只用字高推：
-- 換了字型的翻譯包同一個字高下字比較寬（實機 CatLangFor42：28 倍字高＝560px、每字 16px，只放 35 字）。
-- 拉丁語系的字型量不到全形字（寬 0），退回字高的倍數（實機 FR、1x 字級：字高 19，532px）。
local READ_COLUMN_CHARS = 41
local READ_COLUMN_FONT_HEIGHTS = 28
-- 內文左右邊界的下限（10 + 捲軸寬）：文字欄沒碰到上限時左右對稱
local BODY_SIDE_MARGIN = 10 + SCROLLBAR_WIDTH
-- 內文頂部帶狀區的麵包屑列：字高 + 上方留白（richText 自己還有 marginTop 10）
local BREADCRUMB_PAD = 6
-- 麵包屑分隔符。**只能是 ASCII**（Kahlua 字面值），不必翻譯
local BREADCRUMB_SEPARATOR = " > "
-- LWJGL 鍵碼（同 KEY_ESCAPE 的寫法：檔案載入時不依賴 Keyboard 全域）
local KEY_PRIOR = 201
local KEY_NEXT = 209
local KEY_RETURN = 28
local KEY_SPACE = 57
local KEY_NUMPADENTER = 156
local KEY_UP = 200
local KEY_LEFT = 203
local KEY_RIGHT = 205
local KEY_DOWN = 208
local KEY_TAB = 15
-- 側欄搜尋列：輸入框與工具列按鈕同高（toolbarHeight - 2），四周留 SEARCH_PAD，放大鏡與輸入框之間
-- SEARCH_ICON_GAP。側欄標頭那行（未讀數／符合幾則）上下至少留 SEARCH_STATUS_PAD。
local SEARCH_PAD = 4
local SEARCH_ICON_GAP = 4
local SEARCH_STATUS_PAD = 2
-- 內文帶狀區的搜尋列與更新列：按鈕上下各留 STRIP_PAD（更新列外面再留一圈給框線）
local STRIP_PAD = 4
-- 輸入框聚焦時，Core 把 Esc 交給它的 onOtherKey 並吃掉這一鍵（Core.java:2022-2024，LWJGL2 鍵碼 1）
local KEY_ESCAPE = 1
local POPUP_WAIT_MS = 10000
local POPUP_ALWAYS = 1
local POPUP_UNREAD = 2
local POPUP_NEVER = 3
-- 新公告提示音。**MOD 自帶的音檔，不是遊戲內建音效**：檔案在
-- 42/media/sound/MinidoracatNBNotify.wav，且**是可替換的資產**——服主自備的素材由
-- scripts/prep_notify_sound.py 處理成合規音檔（修剪／單聲道／壓峰值／淡入淡出），
-- 不想用外部素材時 scripts/gen_notify_sound.py 能生一顆原創的上升琶音頂上。
-- 替換方式與授權責任見 docs/ADMIN_GUIDE.md「換掉提示音」。
-- 這條路不需要 FMOD bank：GameSounds.getSound(name) 找不到 event:/<name> 時會依序探測
-- media/sound/<name>.ogg 與 .wav（GameSounds.java:95-137），命中就建一個 file clip；
-- 播放走 FMODSoundEmitter 的 file 分支（:968-998）掛在 channel group "InGameNonBank"
-- （FMODManager.java:156）。**音效名＝檔名（不含副檔名），而且只能放在 media/sound/ 正下方**
-- ——那個 fallback 沒有子目錄，所以檔名帶 MOD 前綴避免與其他 MOD 撞名。
-- 音量（決定了生成端把 PEAK 壓在 0.32 的理由）：file 音效的 channel 音量每幀被設成
-- emitter volume x clip.volume x gameSound.userVolume（FMODSoundEmitter.java:1242 的
-- FileSound.tick -> :1559-1562 getVolume -> GameSoundClip.java:68-70 getEffectiveVolume），
-- 而這三個因子在本 MOD 的情境**全是 1.0**：playClip 固定傳 1.0（FMODSoundEmitter.java:495-498）、
-- non-bank fallback 建的 clip 沒設 volume（預設 1.0，GameSoundClip.java:18）、userVolume 要
-- enableAdvancedSoundOptions 才非 1.0 而那個旗標全庫沒有任何呼叫點設 true
-- （SystemDisabler.java:20,67-72；MainOptions.lua:2130 的逐音效音量 UI 因此永不顯示）。
-- 另一邊，玩家的「音效音量」選項是 FMOD Studio 的 VCA vca:/Settings_Sfx
-- （SoundManager.java:783-790），只作用於 event 音效，而 file 音效掛在 channel group
-- InGameNonBank（FMODManager.java:156，該 group 只被 pause/unpause 操作，
-- SoundManager.java:320,332,336）——**不經那條 VCA**。
-- 也就是說：這條路的音量基準就是音檔本身的振幅（所以資產端把峰值壓在 0.32），
-- 而**執行期的音量與開關在玩家手上**——playNoticeSound 讀 NBOptions（遊戲的
-- 「選項 -> MODS」分頁）後，用 playUISound 回傳的 instance ref 呼叫
-- getUIEmitter():setVolume 套用 0..1 的倍率（細節見該函式的註解）。
-- 沙盒 NotifySound 則是服主端的總開關，與玩家設定是 AND 關係。
local NOTIFY_SOUND = "MinidoracatNBNotify"
-- 語音檔名＝語系基底＋聲音後綴（NBOptions.VOICE_ACTORS）。CN 與 CH 只差書寫，共用同一份
-- 國語音檔；classic 沒有後綴，就是改版前的原檔。例：MinidoracatNBVoiceJPYui。
local VOICE_SOUNDS = {
    CH = "MinidoracatNBVoiceCH",
    CN = "MinidoracatNBVoiceCH",
    EN = "MinidoracatNBVoiceEN",
    JP = "MinidoracatNBVoiceJP",
}
local VOICE_ACTOR_SUFFIX = { stacy = "Stacy", yui = "Yui", classic = "" }
local VOICE_CHOICES = { "chime", "auto", "CH", "EN", "JP" }

-- 伺服器語音包（範本：repo 的 PACKS/NoticeBoardVoicePackExample）由服主的 Workshop 包提供
-- media/sound/<Core.SERVER_VOICE_SOUND>.ogg|.wav。偵測不必真的播：getOrCreateSound 對這個名稱建 clip 時
-- 只有找到 media/sound 底下的檔才會填 file（GameSounds.java:94-138），沒有包就是 nil。
-- pcall：GameSounds 不存在（dedicated、離線測試）或任何一步拋錯都當成「伺服器沒提供」。
local function serverVoiceAvailable()
    local ok, file = pcall(function()
        local sound = GameSounds.getSound(Core.SERVER_VOICE_SOUND)
        local clip = sound and sound:getRandomClip()
        return clip and clip:getFile()
    end)
    return ok and type(file) == "string" and file ~= ""
end

-- 「自動」在伺服器有語音包時改播伺服器語音，標籤要跟著說清楚，否則玩家以為自動仍是遊戲語系的內建語音。
local function voiceChoiceLabel(code)
    if code == "auto" and serverVoiceAvailable() then
        return getText("IGUI_MinidoracatNB_Voice_auto_server")
    end
    return getText("IGUI_MinidoracatNB_Voice_" .. code)
end
-- 設定視窗（NBSettings）的語音下拉與退路的語音選單共用同一份選項與標籤
NBPanel.VOICE_CHOICES = VOICE_CHOICES
NBPanel.voiceChoiceLabel = voiceChoiceLabel
local previewEmitter, previewReference
local LAYOUT_NAME = "MinidoracatNBPanel"

local OFFICIAL_URL_ROOTS = {
    "https://steamcommunity.com",
    "https://projectzomboid.com",
    "https://theindiestone.com",
    "https://pzwiki.net",
}

local function trim(text)
    text = string.gsub(text or "", "^%s+", "")
    return string.gsub(text, "%s+$", "")
end

-- 搜尋比對一律在正規化後的字串上做：小寫（Kahlua string.lower 是 Java toLowerCase，StringLib.java:690-695，
-- 各語系的大小寫都對）、NBSP 當一般空白、連續空白收成一個。索引與查詢走同一條，比對才一致；
-- 查詢字另外去掉頭尾空白。
local function normalizeSearchText(text)
    text = string.lower(text or "")
    text = string.gsub(text, Parser.NBSP, " ")
    return (string.gsub(text, "[ \t]+", " "))
end

local function normalizeSearchQuery(text)
    return (trim(normalizeSearchText(text)))
end

-- 輸入框打字時 isShiftKeyDown／isKeyDown 一律回 false（GameKeyboard.java:122-130），要問 GLFW 本身：
-- Lua 拿得到的 org.lwjglx Keyboard（LuaManager.java:2496 暴露，Keyboard.java:232-240）。
-- 測試環境沒有這個全域，pcall 失敗就當沒按。
local function shiftHeld()
    local ok, down = pcall(function()
        return Keyboard.isKeyDown(Keyboard.KEY_LSHIFT) or Keyboard.isKeyDown(Keyboard.KEY_RSHIFT)
    end)
    return ok and down == true
end

-- 依像素寬度截斷並補省略號。標準 Lua 測試字串是 UTF-8 bytes；Kahlua 字串則以 UTF-16 code unit
-- 索引，所以 truncateToWidth 先用 NBCore.utf16Length 判斷要走哪種邊界。
-- prefixAt：前 length 個單位的前綴，不切在 UTF-8 續位元組上、也不拆開 UTF-16 代理對。
local function prefixAt(text, length, usesUtf8Bytes)
    if usesUtf8Bytes then
        while length > 0 do
            local nextByte = string.byte(text, length + 1)
            if nextByte == nil or nextByte < 128 or nextByte >= 192 then
                break
            end
            length = length - 1
        end
    else
        local lastUnit = length > 0 and string.byte(text, length) or nil
        if lastUnit and lastUnit >= 55296 and lastUnit <= 56319 then
            length = length - 1
        end
    end
    return string.sub(text, 1, length)
end

local function truncateToWidth(text, font, maxWidth)
    if maxWidth <= 0 then
        return ""
    end
    local textManager = getTextManager()
    if textManager:MeasureStringX(font, text) <= maxWidth then
        return text
    end
    -- 從尾端砍：前面的字（網域、標題開頭）才是玩家最該看清的部分。二分找放得下的最長前綴——
    -- 逐字退在長貼上的搜尋字上是平方級（每退一字量一次整串）。
    local usesUtf8Bytes = Core.utf16Length(text) ~= string.len(text)
    local best = ""
    local low, high = 0, string.len(text) - 1
    while low <= high do
        local middle = math.floor((low + high) / 2)
        local candidate = prefixAt(text, middle, usesUtf8Bytes)
        if textManager:MeasureStringX(font, candidate .. "...") <= maxWidth then
            best = candidate
            low = middle + 1
        else
            high = middle - 1
        end
    end
    return best .. "..."
end

local function richTextColorPush(color)
    -- 前後補空白：這個字串會取代 Parser.LINK_PREFIX，若不補會把 tag 黏回前面的文字，
    -- 導致該段文字被 ISRichTextPanel tokenizer 當成 command 丟棄（:472-490；42.22 起原版不再丟，
    -- 規則照舊的理由見 MDParser 檔頭）。
    return " <PUSHRGB:" .. tostring(color.r) .. ","
        .. tostring(color.g) .. "," .. tostring(color.b) .. "> "
end

local function replaceAllLiteral(text, needle, replacement)
    local result = {}
    local position = 1
    while true do
        local first, last = string.find(text, needle, position, true)
        if not first then
            result[#result + 1] = string.sub(text, position)
            break
        end
        result[#result + 1] = string.sub(text, position, first - 1)
        result[#result + 1] = replacement
        position = last + 1
    end
    return table.concat(result)
end

-- 只接受形狀合法、長度有界的 http(s) URL 進剪貼簿；擋掉 javascript:/file: 與控制字元 payload。
local function isCopyableUrl(url)
    return type(url) == "string"
        and string.len(url) <= 2048
        -- 路徑/查詢字串允許的字元要夠寬（[ ] { } | 在真實網址中常見），否則合法連結會被誤擋；
        -- 真正的防護是「必須 http(s):// 起頭」，擋掉 javascript:／file: 這類 scheme。
        and string.match(url, "^https?://[%w%-%.]+[%w%-%./%?&=#%%~%+:@_,;!%$%*'%(%)%[%]{}|]*$") ~= nil
end

local function isOfficialUrl(url)
    if type(url) ~= "string" then
        return false
    end
    local index
    for index = 1, #OFFICIAL_URL_ROOTS do
        local root = OFFICIAL_URL_ROOTS[index]
        if url == root or string.sub(url, 1, string.len(root) + 1) == root .. "/" then
            return true
        end
    end
    return false
end

-- 中日文斷行用的字元分類（code point）。韓文不在內：韓文詞與詞之間有空白，引擎原本就斷得開。
local function isCjkCodePoint(codePoint)
    return (codePoint >= 0x2E80 and codePoint <= 0x31FF)
        or (codePoint >= 0x3400 and codePoint <= 0x4DBF)
        or (codePoint >= 0x4E00 and codePoint <= 0x9FFF)
        or (codePoint >= 0xF900 and codePoint <= 0xFAFF)
        or (codePoint >= 0xFF00 and codePoint <= 0xFFEF)
end

local function codePointSet(list)
    local set = {}
    local index
    for index = 1, #list do
        set[list[index]] = true
    end
    return set
end

-- 行首不放：收尾標點、日文小假名、長音、疊字與濁音記號（含半形）。NBSP（0xA0）兩側都不斷：它是粗體／連結邊界的間距。
local NO_BREAK_BEFORE = codePointSet({
    0x21, 0x25, 0x29, 0x2C, 0x2E, 0x3A, 0x3B, 0x3F, 0x5D, 0x7D, 0xA0,
    0x2014, 0x2019, 0x201D, 0x2026, 0x3001, 0x3002, 0x3005, 0x3009, 0x300B, 0x300D, 0x300F, 0x3011, 0x3015,
    0x3017, 0x301E, 0x3041, 0x3043, 0x3045, 0x3047, 0x3049, 0x3063, 0x3083, 0x3085, 0x3087, 0x308E,
    0x3095, 0x3096, 0x3099, 0x309A, 0x309B, 0x309C, 0x309D, 0x309E, 0x30A1, 0x30A3, 0x30A5, 0x30A7,
    0x30A9, 0x30C3, 0x30E3, 0x30E5, 0x30E7, 0x30EE, 0x30F5, 0x30F6, 0x30FB, 0x30FC, 0x30FD, 0x30FE,
    0xFF01, 0xFF09, 0xFF0C, 0xFF0E, 0xFF1A, 0xFF1B, 0xFF1F, 0xFF3D, 0xFF5D, 0xFF5E, 0xFF61, 0xFF63,
    0xFF64, 0xFF67, 0xFF68, 0xFF69, 0xFF6A, 0xFF6B, 0xFF6C, 0xFF6D, 0xFF6E, 0xFF6F, 0xFF70, 0xFF9E, 0xFF9F,
})
-- 行尾不放：開頭標點。
local NO_BREAK_AFTER = codePointSet({
    0x28, 0x5B, 0x7B, 0xA0, 0x2018, 0x201C, 0x3008, 0x300A, 0x300C, 0x300E, 0x3010, 0x3014, 0x3016,
    0x301D, 0xFF08, 0xFF3B, 0xFF5B, 0xFF62,
})
local UTF8_LEAD_MASK = { [2] = 32, [3] = 16, [4] = 8 }

-- text 第 index 個單位起的一個字：回 (佔幾個單位, code point)。Kahlua 字串以 UTF-16 code unit 索引
-- （中日文都在 BMP，一個單位一個字）；標準 Lua 測試是 UTF-8 bytes，要自己解碼。
local function charAt(text, index, usesUtf8Bytes)
    local unit = string.byte(text, index)
    if not usesUtf8Bytes or unit < 192 then
        return 1, unit
    end
    local size = unit >= 240 and 4 or (unit >= 224 and 3 or 2)
    local codePoint = unit % UTF8_LEAD_MASK[size]
    local offset
    for offset = 1, size - 1 do
        codePoint = codePoint * 64 + (string.byte(text, index + offset) or 128) % 64
    end
    return size, codePoint
end

-- 一個沒有空白的 token（word）接在 lead 後面放不下時，找放得進 maxWidth 的最長前綴。
-- 只切在中日文字界（兩側至少一邊是中日文、不違反行首行尾標點）。
-- 回 head, rest, breakable：放不下任何前綴時 head 為 nil；breakable 表示 word 裡有可切的字界。
local function splitCjkWord(font, lead, word, startX, maxWidth)
    local usesUtf8Bytes = Core.utf16Length(word) ~= string.len(word)
    local textManager = getTextManager()
    local length = string.len(word)
    local index = 1
    local previous = nil
    local best = nil
    local breakable = false
    while index <= length do
        local size, codePoint = charAt(word, index, usesUtf8Bytes)
        if previous and (isCjkCodePoint(previous) or isCjkCodePoint(codePoint))
            and not NO_BREAK_BEFORE[codePoint] and not NO_BREAK_AFTER[previous] then
            breakable = true
            if startX + textManager:MeasureStringX(font, lead .. string.sub(word, 1, index - 1)) > maxWidth then
                break
            end
            best = index - 1
        end
        previous = codePoint
        index = index + size
    end
    if not best then
        return nil, nil, breakable
    end
    return string.sub(word, 1, best), string.sub(word, best + 1), true
end

local NBLinkRichTextPanel = ISRichTextPanel:derive("NBLinkRichTextPanel")

function NBLinkRichTextPanel:paginate()
    -- 連結的 chunk 索引範圍由 processCommand 在這一輪 paginate 內填入，每輪重來
    self.linkChunkStart = {}
    self.linkChunkStop = {}
    local ok, pageError = pcall(function()
        self:layoutText()
    end)
    if not ok then
        self.textDirty = false
        self.lines = {}
        self.lineX = {}
        self.lineY = {}
        self.images = {}
        self.videos = {}
        if self.owner then
            self.owner:onRichTextFailure(pageError)
        end
        return false, pageError
    end

    -- 公告以 command 收尾時，最後一行不會進捲動範圍，這裡補回去。
    -- 引擎的 paginate 結束時只在「最後一個 chunk 有字」時才把末行的行高（含 lineImageHeight）
    -- 累進 y（ISRichTextPanel.lua:554-560 的 `elseif self.lines[lines] and self.lines[lines] ~= ''`），
    -- 接著 setScrollHeight(marginTop + y + marginBottom)（:569）。最後一個 token 是 command 時，
    -- 它開的新 chunk 是空的，末行整行被丟掉：
    --   `![圖](路徑)` 單獨成行收尾——圖比內容區高時完全捲不動，圖下面的公告等於看不到；
    --   粗體／斜體／行內程式碼／連結收尾（最後是 <POPRGB>）——末行文字不在範圍內，而 marginBottom
    --   是 0（updateLayout 的 setMargins），捲到底整行看不到（2026-10-09 Workshop 回報）。
    -- 修法不動引擎：paginate 已經把每段文字與每張圖的落點記在 lineY／imageY（render 用同一組
    -- 座標畫），拿它們算出真正的內容底部，比引擎算的高就補上。只加不減：引擎算對時維持原樣。
    self:extendScrollHeightToContent()

    if self.owner then
        self.owner:rebuildLinkHitRegions()
        -- 搜尋命中的座標同樣是排版的產物：每次 paginate（換公告、換寬度、onResize）都重算
        self.owner:rebuildSearchHits()
    end
    return true, nil
end

-- 中日文斷行。引擎的 paginate 只在半形空白斷行（ISRichTextPanel.lua:459），中日文整句沒有空白：
-- 文字欄有寬度上限（READ_COLUMN_CHARS）之後，一句放不下就整句掉到下一列並超出文字欄，前一列
-- （清單記號、前半句）留下一大段空白（2026-11-18 guide-shots CH 實拍）。
-- 這裡照抄 42.22.2 的 ISRichTextPanel:paginate（:408-570），只改文字 token 放不下的處理：
-- token 裡有中日文字界時，放得下的最長前綴留在這一列，剩下的換列再切，續行記在 cjkContinued。
-- 沒有中日文字界的 token（拉丁字、網址）照原版換列，排版與引擎相同（test_nbpanel.lua 逐列比對）。
function NBLinkRichTextPanel:layoutText()
    local lines = 1
    self.textDirty = false
    self.imageCount = 1
    self.font = self.defaultFont
    self.fonts = {}
    self.images = {}
    self.imageX = {}
    self.imageY = {}
    self.rgb = {}
    self.rgbCurrent = { r = 1, g = 1, b = 1 }
    self.rgbStack = {}
    self.orient = {}
    self.indent = 0

    self.imageW = {}
    self.imageH = {}

    self.lineY = {}
    self.lineX = {}
    self.lines = {}
    self.cjkContinued = {}

    self.keybinds = {}

    self.videoCount = 1
    self.videos = {}
    self.videoX = {}
    self.videoY = {}
    self.videoW = {}
    self.videoH = {}

    local bDone = false
    local leftText = self:replaceKeyNames(self.text) .. ' '
    local cur = 0
    local y = 0
    local x = 0
    local lineImageHeight = 0
    leftText = leftText:gsub("\n", " <LINE> ")
    if self.maxLines > 0 then
        local kept = leftText:split("<LINE>")
        local i
        for i = 1, (#kept - self.maxLines) do
            table.remove(kept, 1)
        end
        leftText = ' '
        for _, v in ipairs(kept) do
            leftText = leftText .. v .. " <LINE> "
        end
    end
    local maxLineWidth = self.maxLineWidth or (self.width - self.marginRight - self.marginLeft)

    -- 換到下一列並放上 text（原版 :507-523）
    local function newLine(text)
        if self.lines[lines] and self.lines[lines] ~= '' then
            lines = lines + 1
        end
        local lineHeight = getTextManager():getFontFromEnum(self.font):getLineHeight()
        if lineHeight < lineImageHeight then
            lineHeight = lineImageHeight
        end
        lineImageHeight = 0
        y = y + lineHeight
        x = 0
        self.lines[lines] = text
        if text ~= "" then
            x = self.indent
        end
        self.lineX[lines] = x
        self.lineY[lines] = y
        x = x + getTextManager():MeasureStringX(self.font, text)
    end

    -- 接在目前這一列（原版 :524-535）
    local function appendToLine(text, pixLen)
        if not self.lines[lines] then
            self.lines[lines] = ''
            self.lineX[lines] = x
            self.lineY[lines] = y
        end
        self.lines[lines] = text
        if self.lineX[lines] == 0 and self.lines[lines] ~= "" then
            self.lineX[lines] = self.indent
        end
        x = self.lineX[lines] + pixLen
    end

    while not bDone do
        cur = string.find(leftText, " ", cur + 1)
        if cur ~= nil then
            local token = string.sub(leftText, 0, cur)
            local tagStart = string.find(token, "<")
            if tagStart and tagStart > 1 and string.find(token, ">", tagStart)
                and string.trim(string.sub(token, 1, tagStart - 1)) ~= '' then
                cur = tagStart
                token = string.sub(leftText, 0, tagStart - 1)
            elseif tagStart and string.find(token, ">") then
                cur = string.find(token, ">") + 1
                token = string.sub(leftText, 0, cur - 1)
            end
            leftText = string.sub(leftText, cur)
            cur = 1
            if string.find(token, "<") and string.find(token, ">") then
                if not self.lines[lines] then
                    self.lines[lines] = ''
                    self.lineX[lines] = x
                    self.lineY[lines] = y
                end
                lines = lines + 1
                local st = string.find(token, "<")
                local en = string.find(token, ">")
                local escSeq = string.sub(token, st + 1, en - 1)
                local lineHeight = getTextManager():getFontFromEnum(self.font):getLineHeight()
                if lineHeight < 10 then
                    lineHeight = 10
                end
                if lineHeight < lineImageHeight then
                    lineHeight = lineImageHeight
                end
                self.currentLine = lines
                x, y, lineImageHeight = self:processCommand(escSeq, x, y, lineImageHeight, lineHeight)
            else
                if token:contains("&lt;") then
                    token = token:gsub("&lt;", "<")
                end
                if token:contains("&gt;") then
                    token = token:gsub("&gt;", ">")
                end
                local word = string.trim(token)
                local movedDown = false
                while true do
                    local chunkText = self.lines[lines] or ''
                    local chunkX = self.lineX[lines] or x
                    local lead = chunkText
                    if chunkText ~= '' and word ~= '' then
                        lead = chunkText .. ' '
                    end
                    -- shortcut: 每次續行都重量剩下的整段，一段幾萬字沒有空白才會慢；有人回報開公告卡頓再改成邊切邊量
                    local pixLen = getTextManager():MeasureStringX(self.font, lead .. word)
                    if chunkX + pixLen <= maxLineWidth then
                        appendToLine(lead .. word, pixLen)
                        break
                    end
                    local head, rest, breakable = splitCjkWord(self.font, lead, word, chunkX, maxLineWidth)
                    if head then
                        appendToLine(lead .. head, getTextManager():MeasureStringX(self.font, lead .. head))
                        newLine("")
                        self.lineX[lines] = self.indent
                        x = self.indent
                        self.cjkContinued[lines] = true
                        word = rest
                        movedDown = true
                    elseif breakable and not movedDown then
                        -- 這一列剩的寬度連第一段都放不下：換到新的一列再切
                        newLine("")
                        self.lineX[lines] = self.indent
                        x = self.indent
                        movedDown = true
                    elseif movedDown then
                        -- 新的一列連第一個字都放不下（文字欄比一個字窄）：整段放上去，不再多空一列
                        appendToLine(word, getTextManager():MeasureStringX(self.font, word))
                        break
                    else
                        newLine(word)
                        break
                    end
                end
            end
        else
            if string.trim(leftText) ~= '' then
                local str = leftText
                if str:contains("&lt;") then
                    str = str:gsub("&lt;", "<")
                end
                if str:contains("&gt;") then
                    str = str:gsub("&gt;", ">")
                end
                self.lines[lines] = string.trim(str)
                if x == 0 and self.lines[lines] ~= "" then
                    x = self.indent
                end
                self.lineX[lines] = x
                self.lineY[lines] = y
                local lineHeight = getTextManager():getFontFromEnum(self.font):getLineHeight()
                y = y + lineHeight
            elseif self.lines[lines] and self.lines[lines] ~= '' then
                local lineHeight = getTextManager():getFontFromEnum(self.font):getLineHeight()
                if lineHeight < lineImageHeight then
                    lineHeight = lineImageHeight
                end
                y = y + lineHeight
            end
            bDone = true
        end
    end

    if self.autosetheight then
        self:setHeight(self.marginTop + y + self.marginBottom)
    end

    self:setScrollHeight(self.marginTop + y + self.marginBottom)
end

-- 內容底部 = max(最後一段文字的底, 每張圖的底) + 上下 margin。imageY 可能是負的
-- （:172 的 y+(lineHeight-lineImageHeight)/2 在圖比行高時為負），加上 imageH 之後仍是
-- 該圖底部的相對位置，所以直接取最大值即可。
function NBLinkRichTextPanel:extendScrollHeightToContent()
    local bottom = 0
    -- 最後一段文字的行高要用它當下的字型：換字型的 command 只把字型記在它開的那個 chunk
    -- （processCommand :36、:45、:55、:143），render 往後沿用（:607、:627-629），所以往回找最近的一筆。
    local last = #self.lines
    while last > 0 and self.lines[last] == "" do
        last = last - 1
    end
    if last > 0 then
        local fontIndex = last
        while fontIndex > 0 and self.fonts[fontIndex] == nil do
            fontIndex = fontIndex - 1
        end
        local font = self.fonts[fontIndex] or self.defaultFont
        bottom = self.lineY[last] + getTextManager():getFontFromEnum(font):getLineHeight()
    end

    local images = self.images or {}
    local index
    for index = 1, #images do
        local imageY = self.imageY and self.imageY[index] or nil
        local imageH = self.imageH and self.imageH[index] or nil
        if type(imageY) == "number" and type(imageH) == "number" and imageY + imageH > bottom then
            bottom = imageY + imageH
        end
    end
    if bottom <= 0 then
        return
    end

    local needed = self.marginTop + bottom + self.marginBottom
    -- getScrollHeight 走 javaObject，測試 harness 沒有那層時回 0；取 max 後照樣安全。
    local ok, current = pcall(function()
        return self:getScrollHeight()
    end)
    if ok and type(current) == "number" and current >= needed then
        return
    end
    pcall(function()
        self:setScrollHeight(needed)
    end)
end

function NBLinkRichTextPanel:render()
    if self.textDirty then
        local paginated = self:paginate()
        if not paginated then
            return
        end
    end

    local hovered = nil
    if self.owner then
        hovered = self.owner:getHoveredLink()
    end

    local previousColors = {}
    if hovered and self.rgb then
        local index
        for index = 1, #hovered.indices do
            local lineIndex = hovered.indices[index]
            previousColors[#previousColors + 1] = {
                index = lineIndex,
                color = self.rgb[lineIndex],
            }
            self.rgb[lineIndex] = COLORS.LINK_HOVER
        end
    end

    -- 搜尋命中底色畫在字的下面：引擎接著才畫文字（ISRichTextPanel.lua:607-681）。
    if self.owner then
        self.owner:drawSearchHits()
    end

    local ok, renderError = pcall(function()
        ISRichTextPanel.render(self)
    end)

    local restoreIndex
    for restoreIndex = 1, #previousColors do
        local previous = previousColors[restoreIndex]
        self.rgb[previous.index] = previous.color
    end

    if not ok then
        pcall(function()
            self:clearStencilRect()
        end)
        if self.owner then
            self.owner:onRichTextFailure(renderError)
        end
        return
    end

    -- 連結常駐 1px 底線：連結色與內文色的對比不到 3:1，只靠顏色認不出哪裡可以點；
    -- 滑鼠指著的那一個換亮色。這時引擎的 stencil 已經清掉，那 1px 自己夾在可視範圍內
    -- （內容座標，可視範圍是 -yScroll 到 -yScroll + 高），否則會畫到工具列或導覽列上。
    local regions = self.owner and self.owner.linkHitRegions or nil
    if regions then
        local top = -self:getYScroll()
        local bottom = top + self.height
        local regionIndex
        for regionIndex = 1, #regions do
            local region = regions[regionIndex]
            local color = region == hovered and COLORS.LINK_HOVER or COLORS.LINK
            local index
            for index = 1, #region.segments do
                local segment = region.segments[index]
                local lineY = segment.y2 - 1
                if lineY >= top and lineY < bottom then
                    self:drawRect(segment.x1, lineY, math.max(1, segment.x2 - segment.x1), 1,
                        color.a, color.r, color.g, color.b)
                end
            end
        end
    end
end

-- 新 chunk 要接在前一段文字最後一個字元的 xadvance 之後，排法才和同一段連續文字一樣。
-- 引擎在文字 token 之後把筆位設成 lineX + MeasureStringX(整段)（ISRichTextPanel.lua:505、:534），
-- 下一個 command 開的新 chunk 就從這裡起算（:499）。但 MeasureStringX 走 AngelCodeFont.getWidth，
-- 最後一個字元只算字形寬 width、不算 xadvance（TextManager.java:322、AngelCodeFont.java:300-301），
-- 所以每個樣式邊界都少一截：MDParser 補在邊界的 NBSP 只剩字形寬（一般字型 2px、Dyslexic 3px，
-- xadvance 卻是 3–8／10–27），粗體／斜體／連結前面的空白只剩一般空白的一半左右，`**甲** **乙**` 幾乎黏在一起
-- （2026-10-09 Workshop 回報）。
-- 回傳要補的寬度：最後一個字元後面接上 NBSP 再量，它就不是最後一個字元、量到的是 xadvance
-- （各字型都沒有含 NBSP 的 kerning）。
local function trailingAdvanceGap(font, text)
    local last = string.sub(text, string.len(text))
    local textManager = getTextManager()
    return textManager:MeasureStringX(font, last .. Parser.NBSP)
        - textManager:MeasureStringX(font, Parser.NBSP)
        - textManager:MeasureStringX(font, last)
end

-- 伺服器同步來的圖以 <IMAGE:NBCACHE_<hash>> 進 RichText，真正的絕對路徑在這裡才換回去。
-- 原因：paginate 以空白切 token（ISRichTextPanel.lua:459），玩家家目錄含空白時
-- 直接把絕對路徑寫進標記會被切斷；到了 processCommand 這層已經不再經過 tokenizer，換路徑才安全。
function NBLinkRichTextPanel:processCommand(command, x, y, lineImageHeight, lineHeight)
    -- 前一個 chunk 是剛排完的文字時，先把筆位補到它最後一個字元的 xadvance（見 trailingAdvanceGap）。
    -- 前一個 chunk 是空的（連續兩個 command）就不動：前一個 command 已經補過，或自己改過筆位。
    -- 字型用 self.font：會換字型的是這個 command 本身，原生實作還沒跑。
    local previous = self.lines[self.currentLine - 1]
    if previous and previous ~= "" then
        x = x + trailingAdvanceGap(self.font, previous)
    end

    -- 連結標記 <NBLINK:n>／<NBLINKEND:n>（MDParser 的 link 分支產生）：引擎剛為這個
    -- command 開了新 chunk、self.currentLine 就是它的索引（ISRichTextPanel.lua:473-490）。
    -- 連結文字落在 (start, stop) 開區間內的非空 chunk——自動折行會拆成多個 chunk，
    -- 每一個都在區間內。原生實作對這兩個 tag 沒有任何分支，不必再往下呼叫。
    local openIndex = string.match(command, "^NBLINK:(%d+)$")
    if openIndex then
        self.linkChunkStart[tonumber(openIndex)] = self.currentLine
        return x, y, lineImageHeight
    end
    local closeIndex = string.match(command, "^NBLINKEND:(%d+)$")
    if closeIndex then
        self.linkChunkStop[tonumber(closeIndex)] = self.currentLine
        return x, y, lineImageHeight
    end

    -- rest 是預檢算好的 ",寬,高"（縮放用），原樣保留交給原生實作。
    -- 兩種標記都要接，但**主要路徑是 IMAGE**：markdown 的 `![]()` 由 preflightImages 換成
    -- <IMAGE:>（靠左的行內元素，不用會強制水平置中的 IMAGECENTRE——見 MDParser 的 NBIMG 註解）；
    -- IMAGECENTRE 則是服主自己在公告裡手寫的原生標記。這兩條路在引擎裡是不同分支、
    -- imageY 與高度的算法都不一樣（ISRichTextPanel.lua:155-175 vs :320-336），
    -- 所以改動圖片相關行為時**兩條都要各自驗過**，不能拿其中一條的結果當另一條的保證。
    -- 引擎是用子字串比對，而 "IMAGECENTRE:" 不含 "IMAGE:"（中間隔了 C），兩者不會互相誤判。
    local kind, hash, rest = string.match(command,
        "^(IMAGECENTRE:)" .. ImageCache.TOKEN_PREFIX .. "([0-9a-f]+)(.*)$")
    if not kind then
        kind, hash, rest = string.match(command,
            "^(IMAGE:)" .. ImageCache.TOKEN_PREFIX .. "([0-9a-f]+)(.*)$")
    end
    if hash then
        local path = ImageCache.pathForHash(hash)
        if not path then
            -- 預檢通過後才會產生這個 token，理論上到不了；真的到了就當作沒有這張圖，不畫也不崩。
            return x, y, lineImageHeight
        end
        command = kind .. path .. rest
    end

    -- 原生 <IMAGE:> 把圖片垂直置中對齊「一行文字」：
    --   imageY = y + (lineHeight - lineImageHeight) / 2        （ISRichTextPanel.lua:172）
    -- lineHeight 是呼叫前算好的字型行高（約 20px），lineImageHeight 卻是圖片高度（可達數百 px），
    -- 於是算出大負數，圖片被畫到自己那一行的上方、直接蓋住前面的文字。
    -- 改用 <IMAGECENTRE:> 可以繞開，但它會強制水平置中，而 markdown 的 ![]() 是靠左的。
    -- 所以維持 <IMAGE:>（水平位置本來就對），只在原生實作跑完後把 Y 拉回該行頂端。
    -- 垂直空間不必自己算：原生實作已把 lineImageHeight 設成圖高，paginate 對下一個 token
    -- 取 lineHeight = max(字型行高, lineImageHeight)，接著的 <LINE> 就會推進整個圖高。
    -- 用回傳的 nextY 而不是入參 y：原生實作在 `x + w >= width - (marginLeft+marginRight)` 時會
    -- 先 `x = 0; y = y + lineHeight` 換行才寫 imageY（ISRichTextPanel.lua:161-164），而且
    -- 之後就是 `return x, y, lineImageHeight`（:353）。拿舊的 y 覆寫等於把換行後那張圖拉回上一行，
    -- 一列排兩張縮圖時會直接疊在一起。沒換行時 nextY == y，行為與原本一致。
    local isImageCommand = string.find(command, "IMAGE:", 1, true) == 1
    local beforeCount = self.imageCount
    local nextX, nextY, nextLineImageHeight =
        ISRichTextPanel.processCommand(self, command, x, y, lineImageHeight, lineHeight)
    if isImageCommand and self.imageCount > beforeCount then
        self.imageY[self.imageCount - 1] = nextY
        -- 換了行（原生實作只在 x + w 超出可用寬度時動 y，ISRichTextPanel.lua:162-165）：
        -- 新的一行目前只有這一張圖，但原生實作沒有在換行時重設 lineImageHeight——
        -- 它只在「比現值大」時抬高（:167-169），所以上一行那張 200px 圖的高度會被這一行的
        -- 50px 圖繼承下去。paginate 對下一個 token 取 lineHeight = max(字型行高, lineImageHeight)
        -- （:486-488），接著的 <LINE> 就多推進 150px，下一行憑空多出一大段空白。
        -- 這是原版既有行為（paginate 自己的文字換行路徑倒是有重設，:514），只是原版幾乎踩不到；
        -- 「一列排兩張縮圖」正是尺寸語法帶來的新版型，所以在這裡一併修掉。
        if nextY ~= y then
            nextLineImageHeight = self.imageH[self.imageCount - 1] or nextLineImageHeight
        end
    end
    return nextX, nextY, nextLineImageHeight
end

function NBLinkRichTextPanel:onMouseDown(x, y)
    return true
end

function NBLinkRichTextPanel:onMouseUp(x, y)
    if self.owner then
        return self.owner:onRichTextMouseUp(x, y)
    end
    return false
end

function NBLinkRichTextPanel:new(x, y, width, height, owner)
    local o = ISRichTextPanel.new(self, x, y, width, height)
    o.owner = owner
    return o
end

-- 文件樹側欄。分類列（可展開／收合）與公告列共用一個原生 ISScrollingListBox：
-- 展開狀態改變時**重建可見 items**，而不是把收合的列設成 height=0——原生的
-- rowAt／ensureVisible／捲動高度全都以 items 陣列為準，留著零高列只是讓每一個
-- 座標換算都要多想一次「這一列存不存在」。
local NBDocTree = ISScrollingListBox:derive("NBDocTree")

function NBDocTree:new(x, y, width, height, owner)
    local o = ISScrollingListBox.new(self, x, y, width, height)
    o.owner = owner
    o.backgroundColor = COLORS.TAB_TRAY_BG
    o.drawBorder = false
    -- 文件樹採全有或全無：任一核心資產缺失時整棵退回 ASCII，避免分類與公告縮排倒置。
    o.iconsAvailable = Icons ~= nil
    if o.iconsAvailable then
        local index
        for index = 1, #TREE_ICON_KEYS do
            if Icons.get(TREE_ICON_KEYS[index]) == nil then
                o.iconsAvailable = false
                break
            end
        end
    end
    return o
end

-- 整列自繪：原生版畫的是「固定 x=15 的文字 + 每列一圈 drawRectBorder」，
-- 那個外觀對文件樹是雜訊（每列都有框），也沒有縮排、記號與未讀點的位置。
function NBDocTree:doDrawItem(y, item, alt)
    local height = item.height or self.itemheight
    local scrollY = self:getYScroll()
    if y + scrollY + height < 0 or y + scrollY >= self.height then
        return y + height
    end

    local entry = item.item
    if type(entry) ~= "table" then
        return y + height
    end

    local width = self.width
    local owner = self.owner
    local isFile = entry.kind == "file"
    local selected = isFile and entry.id == owner.selectedFileId

    if selected then
        Skin.fill(self, 0, y, width, height - 1, COLORS.TAB_SELECTED_FILL)
        -- 選中標記畫在左緣：橫向頁籤時代的 2px 琥珀底線換了個方向，語意不變
        local accent = COLORS.ACCENT_AMBER
        self:drawRect(0, y, TREE_ACCENT_WIDTH, height - 1,
            accent.a, accent.r, accent.g, accent.b)
    elseif self.mouseoverselected == item.index and self:isMouseOver()
        and not self:isMouseOverScrollBar() then
        Skin.fill(self, 0, y, width, height - 1, COLORS.TAB_HOVER_FILL)
    end

    -- 未讀的公告與選中列同為白字，已讀與分類列暗一階：不靠紅點也分得出哪些還沒看
    local textColor = (selected or (isFile and entry.unread)) and COLORS.TAB_TEXT_SELECTED
        or COLORS.TAB_TEXT_UNSELECTED
    local textY = y + (self.itemPadY or 0)
    -- 圖示不共用 textY：textY 是 listbox 自己的上緣內距（itemPadY），對字高才對；
    -- 圖示是固定 14px 的方塊，要以列高置中才不會偏上。
    local iconY = y + math.floor((height - TREE_ICON_SIZE) / 2)
    local textX
    if isFile then
        textX = self.iconsAvailable
            and drawIcon(self, "document", TREE_DOCUMENT_X, iconY, TREE_ICON_SIZE, textColor)
            and TREE_ICON_FILE_TEXT_X or TREE_FILE_TEXT_X
    else
        -- chevron 決定版面；四顆核心 tree icons 在 constructor 全有才啟用。
        local expanded = entry.expanded
        if self.iconsAvailable and drawIcon(self, expanded and "chevronDown" or "chevronRight",
            TREE_CHEVRON_X, iconY, TREE_ICON_SIZE, textColor) then
            textX = TREE_ICON_CATEGORY_TEXT_X
            drawIcon(self, "folder", TREE_FOLDER_X, iconY, TREE_ICON_SIZE, textColor)
        else
            textX = TREE_CATEGORY_TEXT_X
            self:drawText(expanded and TREE_MARKER_EXPANDED or TREE_MARKER_COLLAPSED,
                TREE_MARKER_X, textY,
                textColor.r, textColor.g, textColor.b, textColor.a, self.font)
        end
    end

    -- 捲軸出現時整條可用寬往左收：畫在 stencil 右緣之外的文字與紅點會被裁掉半截。
    local rightInset = self:isVScrollBarVisible() and TREE_VSCROLL_WIDTH or 0

    -- 列右側的暗色小字（setTreeTrail）。側欄太窄時標題優先：小字會佔掉一半以上就不畫，
    -- 完整標題（含日期）仍在提示框裡。
    local room = width - rightInset - textX - TREE_TEXT_RIGHT_PAD
    local trail = entry.trail
    local trailWidth = trail and entry.trailWidth or 0
    if trailWidth * 2 > room then
        trail, trailWidth = nil, 0
    end

    -- 截斷結果快取在列上：量測是每幀的呼叫，可用寬沒變就不重算
    -- （側欄寬、圖示有無、捲軸有無、右側小字任一改變都會改到這個數字，因此比對它就夠）。
    local available = room - trailWidth
    if entry.fitWidth ~= available then
        entry.fitWidth = available
        entry.fitText = truncateToWidth(entry.label, self.font, available)
        -- 列上看不到完整名稱的（被截斷、或日期被拆到右邊只剩月日）把全名交給原生清單的提示框：
        -- ISScrollingListBox:prerender 畫完各列後呼叫 updateTooltip，依 items[row].tooltip 顯示
        -- （ISScrollingListBox.lua:391-437、:551）。分類沒有內文可開，截掉的名稱除此之外無處可看。
        local full = entry.full or entry.label
        item.tooltip = entry.fitText ~= full and full or nil
    end
    self:drawText(entry.fitText, textX, textY,
        textColor.r, textColor.g, textColor.b, textColor.a, self.font)

    if trail then
        local trailColor = isFile and COLORS.PLACEHOLDER_TEXT or textColor
        self:drawText(trail,
            width - rightInset - TREE_TEXT_RIGHT_PAD - trailWidth + TREE_TRAIL_GAP, textY,
            trailColor.r, trailColor.g, trailColor.b, trailColor.a, self.font)
    end

    if entry.unread then
        Skin.dot(self, width - rightInset - TREE_DOT_RIGHT,
            y + math.floor((height - TREE_DOT_SIZE) / 2), TREE_DOT_SIZE,
            COLORS.UNREAD_DOT, COLORS.UNREAD_DOT_OUTLINE)
    end

    -- 鍵盤／手把的游標列：2px 外框。畫在這裡而不是交給 Focus.render——面板在子元件之後
    -- 畫到文件樹範圍內的東西看不到（知識庫 ui.md）。
    if item.index == self.cursor and Focus and Focus.isKeyboardFocused(self) then
        local accent = COLORS.ACCENT_AMBER
        local frameWidth = width - rightInset
        self:drawRectBorder(0, y, frameWidth, height - 1,
            accent.a, accent.r, accent.g, accent.b)
        self:drawRectBorder(1, y + 1, frameWidth - 2, height - 3,
            accent.a, accent.r, accent.g, accent.b)
    end

    return y + height
end

-- 整段覆寫原生版：原生會把 self.selected 設成被點的那一列，但分類列不是「選取」而是
-- 「展開／收合」——讓它改寫 selected 之後，選取高亮會從公告跳到分類上。
-- 選取狀態一律由 owner.selectedFileId 決定，self.selected 由 owner 事後同步回來。
function NBDocTree:onMouseDown(x, y)
    if #self.items == 0 or self:isMouseOverScrollBar() then
        return
    end
    local row = self:rowAt(x, y)
    if row < 1 or row > #self.items then
        return
    end
    -- 滑鼠點過的列就是鍵盤／手把接下來的起點
    self.cursor = row
    self.owner:onTreeRowClicked(self.items[row].item)
end

-- UI.Focus 的 kind="list" 介面：框架的 listKey／listActivate 直接呼叫這幾個（Focus.lua:568-604，
-- setSelectedIndex 沒有守衛），原生清單一個都沒有。游標（cursor）只是鍵盤／手把停在哪一列：
-- 移動它不開公告、不標已讀；Enter／A 才等於點那一列（公告＝開啟，分類＝展開收合）。
function NBDocTree:getSelectedIndex()
    return self.cursor
end

function NBDocTree:setSelectedIndex(index)
    self.cursor = index
end

function NBDocTree:scrollToIndex(index)
    self:ensureVisible(index)
end

function NBDocTree.onSelect(list, row)
    list.owner:onTreeRowClicked(row.item)
end

-- 焦點框已經畫在游標列上（doDrawItem）。回負尺寸：框架不另外框住整棵樹（Focus.drawRing 對
-- 寬高 <= 0 不畫），那個框的左緣會超出面板。
function NBDocTree:focusRect()
    return 0, 0, -100, -100
end

-- 焦點框亮著時的 PgUp／PgDn：內文捲一頁（留一行重疊），焦點留在原地，看公告時不必先把焦點移走。
-- 文件樹（owner）與導覽列按鈕（target）共用；其餘按鍵回 false 交給框架。
local function focusPageKey(control, key)
    if key ~= KEY_PRIOR and key ~= KEY_NEXT then
        return false
    end
    local panel = control.owner or control.target
    local page = panel.richText:getHeight() - panel.docTree.itemheight
    panel:scrollBody(key == KEY_NEXT and page or -page)
    return true
end
NBDocTree.onFocusKey = focusPageKey

-- 「語言」鈕的鍵盤：原版右鍵選單只吃手把（ISContextMenu.lua:108-260）。這顆按鈕開的選單還開著時，
-- 上下鍵與 Enter 轉成選單的手把操作；左右鍵吃掉（焦點不換到別顆鈕、留下沒人管的選單），Esc 由
-- NBPanel:onEscape 關。選單關著時同工具列其他按鈕（PgUp／PgDn 捲內文）。
local function menuFocusKey(button, key)
    local menu = button.target:openedMenu()
    if not menu then
        return focusPageKey(button, key)
    end
    -- 照引擎呼叫手把方法的參數形狀傳（joypadData 沒有＝nil）
    if key == KEY_UP then
        menu:onJoypadDirUp(nil)
    elseif key == KEY_DOWN then
        menu:onJoypadDirDown(nil)
    elseif key == KEY_RETURN or key == KEY_NUMPADENTER or key == KEY_SPACE then
        if (menu.mouseOver or 0) > 0 then
            menu:onJoypadDown(Joypad.AButton, nil)
        end
    elseif key ~= KEY_LEFT and key ~= KEY_RIGHT then
        return false
    end
    return true
end

-- 「只看未讀」chip 的焦點說明：標題只寫未讀數，按下去做什麼寫在 tooltip
local function unreadFilterLabel(button)
    return button.tooltip
end

local function hasAdminAccess()
    local ok, accessLevel = pcall(function()
        return getAccessLevel()
    end)
    return ok and type(accessLevel) == "string"
        and string.lower(accessLevel) == "admin"
end

-- 原生 ISButton（框架退路）的寬：標題寬 + 左右內距；有圖示再加「圖示 + 原生的 5px 間距」。
local function toolbarButtonWidth(title, icon)
    local width = getTextManager():MeasureStringX(UIFont.NewSmall, title) + 16
    if icon then
        width = width + TOOLBAR_ICON_SIZE + TOOLBAR_ICON_GAP
    end
    return width
end

-- 家族框架的 UI.Button（API v1 rev>=14、能力 controls）：圖示染字色、chip 的 active、primary 與
-- 自動截字。呼叫時才查（Widgets/Controls.lua 是另一個檔）；缺席時工具列、側欄標頭與導覽列用原生 ISButton。
local function frameworkButton()
    local ui = MinidoracatUI and MinidoracatUI.v1
    if ui and ui.API_MAJOR == 1 and ui.API_REVISION >= 14 and ui.CAPABILITIES
        and ui.CAPABILITIES.controls and ui.Button then
        return ui.Button
    end
    return nil
end

-- 文字欄寬度上限：內文字型量 41 個全形字。標準 Lua（離線測試）的 string.char 不收 255 以上的值；
-- Kahlua 吃 UTF-16 code unit（0x4E00＝全形的「一」）。量不到（拉丁語系字型、離線測試）退回字高的倍數。
-- 開窗前的 defaultSize 也要用，所以不綁在面板上。
local function measureReadColumnWidth()
    local sampleOk, sample = pcall(string.char, 0x4E00)
    local measured = sampleOk
        and getTextManager():MeasureStringX(UIFont.NewSmall, string.rep(sample, READ_COLUMN_CHARS)) or 0
    return measured > 0 and measured
        or getTextManager():getFontHeight(UIFont.NewSmall) * READ_COLUMN_FONT_HEIGHTS
end

function NBPanel:initialise()
    ISCollapsableWindowJoypad.initialise(self)
end

function NBPanel:createChildren()
    ISCollapsableWindowJoypad.createChildren(self)

    self.toolbarY = self:titleBarHeight()
    self.toolbarHeight = getTextManager():getFontHeight(UIFont.Small) + 6
    self.adminVisible = isClient() and hasAdminAccess()

    -- 工具列：左邊「目錄」chip，右邊由右往左是伺服器管理（只給 admin）、設定、語言。
    -- 高度／y 與從前逐像素相同：內容區的起點跟著它算。
    local contentY = self.toolbarY + self.toolbarHeight
    local UIButton = frameworkButton()
    self.frameworkButtons = UIButton ~= nil
    local buttonHeight = self.toolbarHeight - 2

    -- 圖示是加法的：資產在才掛（框架按鈕給 Icons key、以字色染色；原生按鈕給貼圖），
    -- 沒有就維持純文字寬，不留空欄。工具列、側欄標頭與導覽列共用這一個工廠。
    local function iconKey(iconName)
        return Icons and Icons.get(iconName) and iconName or nil
    end
    -- width nil＝依標題（與圖示）自動寬
    local function makeButton(x, y, width, height, title, iconName, callback, style)
        local key = iconKey(iconName)
        local button
        if UIButton then
            button = UIButton.new({ x = x, y = y, width = width, height = height,
                title = title, icon = key, style = style, font = UIFont.NewSmall,
                target = self, onClick = callback })
        else
            local icon = key and Icons.get(key)
            button = ISButton:new(x, y, width or toolbarButtonWidth(title, icon), height,
                title, self, callback)
            button:initialise()
            button:setFont(UIFont.NewSmall)
            if icon then
                -- 原生 ISButton 自己認 iconTexture：圖示排在標題左邊、間距 5，尺寸只吃
                -- joypadTextureWH（預設 32，對 24px 高的工具列太大）——ISButton.lua:238-246。
                button.iconTexture = icon
                button.joypadTextureWH = TOOLBAR_ICON_SIZE
            end
        end
        button.nbIcon = key -- 手把接手時換成按鍵圖示，放手後換回這張
        self:addChild(button)
        return button
    end
    -- 只有圖示的按鈕（名稱放 tooltip）；缺圖示時退成 ASCII 標題。原生版寬 = 圖示 + 左右各 5
    -- （原生把圖示畫在 x=5，ISButton.lua:238-246），框架版自動寬。
    local function makeIconButton(iconName, fallbackTitle, tooltipKey, callback, style, height)
        local hasIcon = iconKey(iconName) ~= nil
        local button = makeButton(0, 0,
            (hasIcon and not UIButton) and TOOLBAR_ICON_SIZE + 10 or nil, height,
            hasIcon and "" or fallbackTitle, iconName, callback, style)
        if tooltipKey then
            button:setTooltip(getText(tooltipKey))
        end
        return button
    end

    -- chip 的 active＝側欄實際展開（含強制收合），由 updateLayout 同步
    self.sidebarButton = makeButton(TOOLBAR_BUTTON_GAP, self.toolbarY + 1, nil, buttonHeight,
        getText("IGUI_MinidoracatNB_Sidebar"), "sidebar", NBPanel.onSidebarToggle, "chip")
    self.sidebarButton:setAnchorsTBLR(true, false, true, false)
    local rightEdge = self.width - TOOLBAR_BUTTON_GAP
    local function addRightButton(labelKey, iconName, callback)
        local button = makeButton(0, self.toolbarY + 1, nil, buttonHeight,
            getText(labelKey), iconName, callback, nil)
        rightEdge = rightEdge - button:getWidth()
        button:setX(rightEdge)
        -- 錨定右上：視窗變寬時按鈕跟著右邊走
        button:setAnchorsTBLR(true, false, false, true)
        rightEdge = rightEdge - TOOLBAR_BUTTON_GAP
        return button
    end
    -- 管理只給 admin（server 端每個操作仍會再驗一次 access level）；最右邊
    if self.adminVisible then
        self.adminButton = addRightButton("IGUI_MinidoracatNB_Admin", "server", NBPanel.onAdminButton)
    end
    self.settingsButton = addRightButton("IGUI_MinidoracatNB_Settings", "settings",
        NBPanel.onSettingsButton)
    self.langButton = addRightButton("IGUI_MinidoracatNB_Language", "language",
        NBPanel.onLanguageButton)

    self.contentY = contentY
    local contentHeight = self:contentHeight()
    local sidebarWidth = self:sidebarWidth()

    self.docTree = NBDocTree:new(0, contentY, sidebarWidth, contentHeight, self)
    self.docTree:initialise()
    self.docTree:setFont("Small", TREE_ROW_PAD_Y)
    self:addChild(self.docTree)
    self.docTree:addScrollBars()

    -- 側欄頂端的搜尋列。輸入框用原生 ISTextEntryBox：清除鈕與提示字都是原版功能
    -- （ISTextEntryBox.lua:101-127），外觀與工具列的原生按鈕同一套，框架缺席也能用。
    -- 幾何由 updateLayout 管（同文件樹）；這裡只決定列高與左側放大鏡（缺圖示退成文字標籤）的寬。
    self.searchRowHeight = self.toolbarHeight - 2 + SEARCH_PAD * 2
    -- 側欄標頭（搜尋列與文件樹之間）：左邊「只看未讀」chip（標題是未讀數；搜尋中改寫符合幾則），
    -- 右邊全部展開／收合兩顆圖示鈕，
    -- 隨側欄隱藏。兩顆借用文件樹分類列同一組 chevron：向下＝展開、向右＝收合；缺圖示退成同一組 ASCII 記號。
    self.sidebarHeaderHeight = math.max(
        getTextManager():getFontHeight(UIFont.NewSmall) + SEARCH_STATUS_PAD * 2, buttonHeight)
    self.expandAllButton = makeIconButton("chevronDown", TREE_MARKER_COLLAPSED,
        "IGUI_MinidoracatNB_ExpandAll", NBPanel.onExpandAllCategories, "ghost", buttonHeight)
    self.collapseAllButton = makeIconButton("chevronRight", TREE_MARKER_EXPANDED,
        "IGUI_MinidoracatNB_CollapseAll", NBPanel.onCollapseAllCategories, "ghost", buttonHeight)
    -- 標題、寬度、啟用與 active 由 refreshUnreadFilter 管；原生退路沒有 active，改底色
    self.unreadFilterButton = makeButton(SEARCH_PAD, 0, nil, buttonHeight, "", nil,
        NBPanel.onUnreadFilterToggle, "chip")
    self.unreadFilterButton:setTooltip(getText("IGUI_MinidoracatNB_UnreadOnly"))
    self.unreadFilterButton.nbIdleBackground = self.unreadFilterButton.backgroundColor
    self.searchLabel = getText("IGUI_MinidoracatNB_SearchLabel")
    self.searchIconAvailable = Icons ~= nil and Icons.get("search") ~= nil
    if self.searchIconAvailable then
        self.searchLeadWidth = TOOLBAR_ICON_SIZE
    else
        self.searchLeadWidth = getTextManager():MeasureStringX(UIFont.Small, self.searchLabel)
    end
    local panel = self
    local searchEntry = ISTextEntryBox:new("", 0, contentY + SEARCH_PAD,
        math.max(1, sidebarWidth), self.toolbarHeight - 2)
    searchEntry:initialise()
    searchEntry:instantiate()
    searchEntry:setClearButton(true)
    searchEntry:setPlaceholderText(getText("IGUI_MinidoracatNB_SearchPlaceholder"))
    searchEntry:setTooltip(getText("IGUI_MinidoracatNB_SearchTooltip"))
    -- 單行輸入框按 Enter 只呼叫 onCommandEntered、不會失焦（UITextBox2.java:1051-1081），
    -- 所以連按 Enter 會一直留在輸入框裡逐筆往下走。Esc 見 onSearchOtherKey。
    searchEntry.onCommandEntered = function()
        panel:onSearchEnter()
    end
    searchEntry.onOtherKey = function(_, key)
        panel:onSearchOtherKey(key)
    end
    self:addChild(searchEntry)
    self.searchEntry = searchEntry

    self.richText = NBLinkRichTextPanel:new(sidebarWidth, contentY,
        self.width - sidebarWidth, contentHeight, self)
    self.richText:initialise()
    self.richText.autosetheight = false
    self.richText.clip = true
    self.richText.doRepaintStencil = true
    self:addChild(self.richText)
    self.richText:addScrollBars()
    self.richText:setVisible(false)

    -- 閱讀區底部的導覽列（字與幾何見 refreshNav／layoutNav）。上一則／下一則只放圖示，
    -- 名稱在 tooltip（鍵盤焦點的說明也讀它）；缺圖示時退成 ASCII 的 < >。
    -- 「下一則未讀」是這一列的主要動作（框架版 primary；沒有未讀時停用，框架把停用的 primary 畫成 normal）。
    self.navHeight = self.toolbarHeight
    self.navPrevButton = makeIconButton("chevronLeft", "<", "IGUI_MinidoracatNB_PrevNotice",
        NBPanel.onPrevNotice, nil, self.navHeight - 2)
    self.navNextButton = makeIconButton("chevronRight", ">", "IGUI_MinidoracatNB_NextNotice",
        NBPanel.onNextNotice, nil, self.navHeight - 2)
    self.navUnreadButton = makeButton(0, 0, nil, self.navHeight - 2, "", "bell",
        NBPanel.nextUnread, "primary")

    -- 內文頂部帶狀區的按鈕（幾何見 layoutBodyStrip）。不放進鍵盤／手把焦點順序（主代理裁定 2026-12-12；
    -- 使用者同日只把工具列四顆加進去）。搜尋列：上一筆／下一筆（框架沒有 chevronUp，
    -- 用左右箭頭、名稱在 tooltip）與清除搜尋；更新列：從頭閱讀。
    self.stripRowHeight = buttonHeight + STRIP_PAD * 2
    self.updateRowHeight = buttonHeight + STRIP_PAD * 4
    -- 最小高：搜尋列、麵包屑、更新列同時出現時內文仍留三行（大字級時固定的 260 會把內文擠成 0）；
    -- 10＝RichText 自己的 marginTop
    self.minimumHeight = math.max(MINIMUM_HEIGHT, contentY + self.stripRowHeight + self:breadcrumbHeight()
        + self.updateRowHeight + self.navHeight + self:resizeWidgetHeight()
        + getTextManager():getFontHeight(UIFont.NewSmall) * 3 + 10)
    if self.height < self.minimumHeight then
        self:setHeight(self.minimumHeight)
    end
    self.searchPrevHitButton = makeIconButton("chevronLeft", "<", "IGUI_MinidoracatNB_SearchPrevHit",
        NBPanel.onSearchPrevHit, nil, buttonHeight)
    self.searchNextHitButton = makeIconButton("chevronRight", ">", "IGUI_MinidoracatNB_SearchNextHit",
        NBPanel.onSearchNextHit, nil, buttonHeight)
    self.searchClearButton = makeButton(0, 0, nil, buttonHeight,
        getText("IGUI_MinidoracatNB_SearchClear"), nil, NBPanel.clearSearch, "ghost")
    self.readFromTopButton = makeButton(0, 0, nil, buttonHeight,
        getText("IGUI_MinidoracatNB_ReadFromTop"), nil, NBPanel.onReadFromTop, nil)

    self.readColumnWidth = measureReadColumnWidth()

    -- 真實最小寬取兩者的大值：工具列（chip + 右組，翻譯與字級都已量進按鈕寬）不重疊、
    -- 導覽列（側欄窄於 640 會強制收起，所以用整個面板寬算）放得下上一則／下一則與最寬的未讀鈕。
    local toolbarMinimumWidth = self.sidebarButton:getX() + self.sidebarButton:getWidth()
        + TOOLBAR_BUTTON_GAP + (self.width - rightEdge) + TOOLBAR_BUTTON_GAP
    local unreadButton = self.navUnreadButton
    unreadButton:setTitle(getText("IGUI_MinidoracatNB_NextUnread", "999"))
    if not UIButton then
        unreadButton:setWidth(toolbarButtonWidth(unreadButton.title, unreadButton.iconTexture))
    end
    local navMinimumWidth = self.navPrevButton:getWidth() + self.navNextButton:getWidth()
        + unreadButton:getWidth() + TOOLBAR_BUTTON_GAP * 4
    self.minimumWidth = math.max(MINIMUM_WIDTH, math.ceil(toolbarMinimumWidth), navMinimumWidth)
    if self.width < self.minimumWidth then
        self:setWidth(self.minimumWidth)
        self:recalcSize() -- 讓已建立且 anchorRight=true 的右側按鈕立即跟著新寬度移動
    end

    if Focus then
        -- keyboardTargets 每幀被 Focus.render 呼叫，回的就是這同一張表（不配置）。
        -- 工具列與「只看未讀」排在導覽列之後：第一下 Tab 與手把接手仍落在文件樹；手把在樹頂再往上
        -- （Focus.step 環狀）先到「只看未讀」、再到工具列。純手把玩家只能從工具列改語言與語音。
        local toolbar = { self.sidebarButton, self.langButton, self.settingsButton }
        if self.adminButton then
            toolbar[#toolbar + 1] = self.adminButton
        end
        self.focusTargets = {
            { kind = "list", control = self.docTree, captionSide = "none" },
            { kind = "group", controls = {
                self.navPrevButton, self.navNextButton, self.navUnreadButton } },
            { kind = "group", controls = toolbar },
            -- 說明放右邊：放下方會落進文件樹範圍，被它的 stencil 吃掉（ui.md）
            { kind = "button", control = self.unreadFilterButton, captionSide = "right" },
        }
        for index = 1, #toolbar do
            toolbar[index].onFocusKey = focusPageKey
        end
        self.langButton.onFocusKey = menuFocusKey
        self.navPrevButton.onFocusKey = focusPageKey
        self.navNextButton.onFocusKey = focusPageKey
        self.navUnreadButton.onFocusKey = focusPageKey
        self.unreadFilterButton.onFocusKey = focusPageKey
        self.unreadFilterButton.focusLabel = unreadFilterLabel
        self:setWantKeyEvents(true) -- 只有頂層元件收得到 key 事件（UIManager.java:1435-1466）
    end

    -- 子元件的幾何**全部由 updateLayout 管**，不掛 anchors：側欄寬是視窗寬的函式
    -- （還會被強制收合改寫），anchors 只會算出另一組答案再跟這裡打架。
    self:refreshNav()
    self:updateLayout()
end

-- 內容區（側欄 + 內文）的高度。工具列下緣到 resize 列上緣。
function NBPanel:contentHeight()
    return self.height - self.contentY - self:resizeWidgetHeight()
end

-- 視窗太窄時強制收合：此時玩家的偏好原封不動保存著，拉寬就自動回來。
function NBPanel:isSidebarForcedCollapsed()
    return self.width < SIDEBAR_FORCE_COLLAPSE_WIDTH
end

function NBPanel:isSidebarCollapsed()
    return self:isSidebarForcedCollapsed() or self.sidebarCollapsed == true
end

function NBPanel:sidebarWidth()
    if self:isSidebarCollapsed() then
        return 0
    end
    return math.min(math.floor(self.width * SIDEBAR_WIDTH_RATIO), SIDEBAR_MAX_WIDTH)
end

-- 幾何唯一的落地點。每幀從 prerender 呼叫一次，靠比對早退——縮放視窗、切換側欄、強制收合切線、
-- 搜尋開始／結束（內文多一列搜尋狀態）、更新列出現／消失都會落在這裡，不必各自記得要重排一次版面。
function NBPanel:updateLayout()
    local sidebarWidth = self:sidebarWidth()
    local height = self:contentHeight()
    local searching = self:isSearching()
    -- 搜尋沒有任何命中時文件樹整個藏起來，空狀態改由 drawSidebarSearch 畫在原處：
    -- 面板在子元件之後畫到文件樹範圍內的東西看不到（2026-10-09 實機；ISScrollingListBox:prerender
    -- 收尾只 clearStencilRect、文件樹沒開 doRepaintStencil，:541-543，推論是那塊 stencil 沒回填）。
    local noResults = searching and #self.searchOrder == 0
    local bodyTop = self:bodyTopHeight()
    local showUpdate = self:isShowingUpdate()
    local contentChanged = self.layoutWidth ~= self.width or self.layoutHeight ~= self.height
        or self.layoutSidebarWidth ~= sidebarWidth
    if not contentChanged and self.layoutSearching == searching
        and self.layoutNoResults == noResults and self.layoutBodyTop == bodyTop
        and self.layoutShowUpdate == showUpdate then
        return false
    end
    self.layoutWidth = self.width
    self.layoutHeight = self.height
    self.layoutSidebarWidth = sidebarWidth
    self.layoutSearching = searching
    self.layoutNoResults = noResults
    self.layoutBodyTop = bodyTop
    self.layoutShowUpdate = showUpdate

    -- 側欄由上而下：搜尋列 -> 標頭（未讀數或符合幾則＋展開／收合鈕）-> 文件樹。
    -- 子元件都是 createChildren 建的，updateLayout 只可能在那之後跑。
    local sidebarVisible = sidebarWidth > 0
    local treeTop = self.searchRowHeight + self.sidebarHeaderHeight
    if self.frameworkButtons then
        self.sidebarButton:setActive(sidebarVisible)
    end
    local headerY = self.contentY + treeTop - self.sidebarHeaderHeight
        + math.floor((self.sidebarHeaderHeight - self.collapseAllButton:getHeight()) / 2)
    self.collapseAllButton:setX(sidebarWidth - SEARCH_PAD - self.collapseAllButton:getWidth())
    self.collapseAllButton:setY(headerY)
    self.expandAllButton:setX(self.collapseAllButton:getX() - SEARCH_ICON_GAP
        - self.expandAllButton:getWidth())
    self.expandAllButton:setY(headerY)
    self.expandAllButton:setVisible(sidebarVisible)
    self.collapseAllButton:setVisible(sidebarVisible)
    -- 搜尋中「只看未讀」chip 讓位給「符合 N 則」（drawUnreadSummary）
    self.unreadFilterButton:setY(headerY)
    self.unreadFilterButton:setVisible(sidebarVisible and not searching)
    self:refreshUnreadFilter()
    self.searchEntry:setVisible(sidebarVisible)
    if sidebarVisible then
        local entryX = SEARCH_PAD + self.searchLeadWidth + SEARCH_ICON_GAP
        self.searchEntry:setX(entryX)
        self.searchEntry:setY(self.contentY + SEARCH_PAD)
        self.searchEntry:setWidth(math.max(1, sidebarWidth - entryX - SEARCH_PAD))
    else
        -- 側欄收起（玩家收或視窗太窄）時輸入框跟著藏；藏起來的框若還聚焦，遊戲按鍵會一直被擋
        self:releaseSearchFocus()
    end
    self.docTree:setX(0)
    self.docTree:setY(self.contentY + treeTop)
    self.docTree:setWidth(sidebarWidth)
    self.docTree:setHeight(math.max(0, height - treeTop))
    self.docTree:setVisible(sidebarVisible and not noResults)
    -- 內文頂部帶狀區只改 y 與高：換行點只看寬度，不必重新 parse
    self.richText:setY(self.contentY + bodyTop)
    self.richText:setHeight(math.max(0, height - self.navHeight - bodyTop))
    self:layoutBodyStrip()
    if not contentChanged then
        return true
    end

    local bodyWidth = self.width - sidebarWidth
    self.richText:setX(sidebarWidth)
    self.richText:setWidth(bodyWidth)
    -- 文字欄有寬度上限、靠左：超出的寬度全部算進右邊界。引擎的折行、置中與圖片夾限都算在
    -- [marginLeft, width - marginRight] 之間（ISRichTextPanel.lua:653；imageFitSize），所以置中的
    -- 標題是置中在文字欄上，圖片也跟著同一欄寬。不用 maxLineWidth：置中與圖片換行不讀它。
    -- 兩邊的下限相同（10 + 捲軸 13）：文字欄沒碰到上限時左右對稱，置中的行才不會偏 6.5px。
    local side = BODY_SIDE_MARGIN
    self.richText:setMargins(side, 10,
        math.max(side, bodyWidth - side - self.readColumnWidth), 0)
    self:layoutNav()
    -- 寬度變了就重新走 renderSelected：換行點、圖片夾限與連結判定區全是寬度的函式；
    -- 只設 textDirty 只會重新 paginate 舊的 <IMAGE:path,w,h>，寬圖仍沿用切換前的尺寸。
    if self.selectedFileId then
        self:renderSelected(false)
    else
        self.richText.textDirty = true
    end
    return true
end

function NBPanel:RestoreLayout(name, layout)
    local visible = layout.visible
    layout.visible = nil
    ISCollapsableWindowJoypad.RestoreLayout(self, name, layout)
    layout.visible = visible
    self:setVisible(false)
end

function NBPanel:SaveLayout(name, layout)
    ISCollapsableWindowJoypad.SaveLayout(self, name, layout)
end

-- 管理操作的結果：toast 之外也寫進管理視窗（NBAdmin 開著時看得到結果，不必盯著畫面角落）。
local function adminStatus(text)
    NBToast.show(text)
    if NBAdmin and NBAdmin.onStatus then
        NBAdmin.onStatus(text)
    end
end

-- 工具列「設定」：設定視窗（NBSettings）缺席時退回語音選單（另附重設大小），
-- 玩家仍改得到語音與尺寸；音量的退路是遊戲的「選項 -> MODS」。
function NBPanel:onSettingsButton(button)
    if NBSettings and NBSettings.available and NBSettings.available() then
        NBSettings.toggle(self, button)
    else
        self:onVoiceLanguageButton(button)
    end
end

-- 工具列「伺服器管理」（只有 admin 看得到）：管理視窗（NBAdmin）缺席時直接重新載入——
-- 重建範例會覆寫伺服器檔案，只在有確認框的管理視窗裡提供。
function NBPanel:onAdminButton(button)
    if NBAdmin and NBAdmin.available and NBAdmin.available() then
        NBAdmin.toggle(self, button)
    else
        self:onReload()
    end
end

function NBPanel:onReload()
    if not hasAdminAccess() or not isClient() then
        return
    end
    -- reload 沒有 ack；發送失敗若靜默吞掉，admin 會無法區分「按鈕壞了」與「檔案沒改對」。
    local ok = pcall(function()
        sendClientCommand(NBReader.MODULE, "reload", {})
    end)
    if ok then
        adminStatus(getText("IGUI_MinidoracatNB_ReloadSent"))
    else
        adminStatus(getText("IGUI_MinidoracatNB_ReloadFailed"))
    end
end

-- 重建範例真正動手的那一步（管理視窗的確認框按下確定後呼叫）。與 onReload 不同的是它**有 ack**：
-- 送出只代表指令上路了，真正的結果（成功幾檔／寫入失敗／冷卻中／權限不足）由
-- NBPanel.onExamplesStatus 出第二則。權限在這裡再驗一次：確認框開著的期間服主可能當場撤掉權限。
-- 送出成功的訊息帶語系代碼——admin 連按兩次挑了不同語系時，兩則必須分得出來。
function NBPanel:onExamplesLanguageSelected(language)
    if not hasAdminAccess() or not isClient() then
        return
    end
    if Client.requestExamplePack(language) then
        adminStatus(getText("IGUI_MinidoracatNB_ExamplesSent", tostring(language)))
    else
        adminStatus(getText("IGUI_MinidoracatNB_ExamplesSendFailed"))
    end
end

-- 只列「伺服器實際有內容的語系」（manifest 的 langs），加上跟隨遊戲語系的自動選項。
-- 沒有這個欄位的舊版 server 會只剩自動，行為與現況一致。
function NBPanel:onLanguageButton(button)
    local menu = ISContextMenu.get(0,
        button:getAbsoluteX(), button:getAbsoluteY() + button:getHeight())
    if not menu then
        return
    end

    local current = Client.getLanguagePreference()
    local option = menu:addOption(getText("IGUI_MinidoracatNB_LanguageAuto"),
        self, NBPanel.onLanguageSelected, Core.AUTO_LANGUAGE)
    menu:setOptionChecked(option, current == Core.AUTO_LANGUAGE)

    local languages = NBReader.getLanguages()
    local preferenceListed = false
    local index
    for index = 1, #languages do
        local code = languages[index]
        if code == current then
            preferenceListed = true
        end
        option = menu:addOption(code, self, NBPanel.onLanguageSelected, code)
        menu:setOptionChecked(option, current == code)
    end

    -- 偏好語系的目錄被服主清空後它就不在 manifest 的 langs 內，而偏好本身仍然有效：
    -- 沒有這一列的話「自動」與所有語系都不會打勾，整份選單零勾選，玩家看不出目前生效的是什麼。
    -- 補一列代表目前偏好並標成已勾選，文字說明該語系現在沒有內容；點它仍然可以重送切換請求。
    if not preferenceListed and current ~= Core.AUTO_LANGUAGE then
        option = menu:addOption(getText("IGUI_MinidoracatNB_LanguageMissing", current),
            self, NBPanel.onLanguageSelected, current)
        menu:setOptionChecked(option, true)
    end
    self:armMenu(menu, button)
end

-- 鍵盤或手把（焦點在按鈕上）開的選單先停在第一項；手把照原版慣例把焦點交給選單，關閉時
-- closeAll 還給 origin（ISInventoryPane.lua:1561-1563、ISContextMenu.lua:264-290）。滑鼠開的不動。
function NBPanel:armMenu(menu, button)
    self.nbMenu = menu
    if not (Focus and Focus.isKeyboardFocused(button)) then
        return
    end
    menu.mouseOver = 1
    if Focus.holdsJoypad(self) then
        menu.origin = self
        setJoypadFocus(0, menu)
    end
end

-- 還開著的、這個面板開的選單。玩家 0 的右鍵選單全遊戲共用一個 instance，ISContextMenu.get 會
-- clear 掉舊選項（ISContextMenu.lua:1088-1094），所以看第一項接到誰，不看 instance。
function NBPanel:openedMenu()
    local menu = self.nbMenu
    local first = menu and menu:getIsVisible() and menu.options[1]
    return first and first.target == self and menu or nil
end

-- 面板要藏了：共用選單上的 origin 不留著（ISContextMenu.get 不清它；之後滑鼠關掉世界右鍵選單時
-- closeAll 會把手把丟回看不見的面板，ISContextMenu.lua:268-292）。close＝連還開著的選單一起關。
function NBPanel:dropMenu(close)
    local menu = close and self:openedMenu()
    if menu then
        menu:closeAll()
    end
    if self.nbMenu and self.nbMenu.origin == self then
        self.nbMenu.origin = nil
    end
end

-- 框架 Focus 的 root 疊層：Esc 先關這個面板開的選單，焦點框與面板留著（Focus.lua escapeOverlay）
function NBPanel:onEscape()
    local menu = self:openedMenu()
    if menu then
        menu:closeAll()
        return true
    end
    return false
end

function NBPanel:onLanguageSelected(code)
    local status, waitSeconds = Client.setLanguagePreference(code)
    -- 冷卻中不是靜默失敗：偏好已經存下、切換也已排入重試，但要讓玩家知道還要等。
    if status == "cooldown" then
        NBToast.show(getText("IGUI_MinidoracatNB_LanguageCooldown", tostring(waitSeconds)))
    elseif status == "failed" then
        NBToast.show(getText("IGUI_MinidoracatNB_LanguageFailed"))
    elseif status == "sent" then
        NBToast.show(getText("IGUI_MinidoracatNB_LanguageSwitching"))
    else
        -- unchanged：偏好確實已寫下（例如遊戲語系是 CH、偏好也是 CH 時選「自動」），
        -- 但畫面不會有任何變化。沒有回饋玩家只會覺得按鈕壞了。
        NBToast.show(getText("IGUI_MinidoracatNB_LanguageUnchanged"))
    end
end

function NBPanel:onVoiceLanguageButton(button)
    local menu = ISContextMenu.get(0,
        button:getAbsoluteX(), button:getAbsoluteY() + button:getHeight())
    if not menu then
        return
    end
    local current = Client.getVoiceLanguagePreference()
    local index
    for index = 1, #VOICE_CHOICES do
        local code = VOICE_CHOICES[index]
        local option = menu:addOption(voiceChoiceLabel(code),
            self, NBPanel.onVoiceLanguageSelected, code)
        menu:setOptionChecked(option, current == code)
    end
    -- 聲音是另一個設定，收進子選單：同一串出現兩個勾會被看成「只能選一個卻選了兩個」。
    -- 原版做法（ISWorldObjectContextMenu.lua:615-617、:1147-1149）：無 onSelect 的入口＋
    -- ISContextMenu:getNew＋addSubMenu（ISContextMenu.lua:1075-1077、:1199-1223）。滑過展開、
    -- 右緣空間不夠往左開（:585-591）、手把可進子選單（:163-170）。入口帶出目前的聲音，不展開也看得到。
    local actor = Options.voiceActor()
    local actorOption = menu:addOption(getText("IGUI_MinidoracatNB_VoiceActorMenu",
        getText("IGUI_MinidoracatNB_VoiceActor_" .. actor)))
    local actorMenu = ISContextMenu:getNew(menu)
    menu:addSubMenu(actorOption, actorMenu)
    for index = 1, #Options.VOICE_ACTORS do
        local name = Options.VOICE_ACTORS[index]
        local option = actorMenu:addOption(getText("IGUI_MinidoracatNB_VoiceActor_" .. name),
            self, NBPanel.onVoiceActorSelected, name)
        actorMenu:setOptionChecked(option, actor == name)
    end
    -- 設定視窗缺席時這份選單是「設定」鈕的退路：重設大小原本在工具列，搬走後只剩這裡
    menu:addOption(getText("IGUI_MinidoracatNB_ResetSize"), self, NBPanel.resetToDefaultSize)
end

function NBPanel:onVoiceLanguageSelected(code)
    if Client.setVoiceLanguagePreference(code) then
        NBToast.show(getText("IGUI_MinidoracatNB_VoiceSelected",
            voiceChoiceLabel(Client.getVoiceLanguagePreference())))
    end
    NBPanel.previewVoice()
end

function NBPanel:onVoiceActorSelected(actor)
    if not Options.setVoiceActor(actor) then
        NBToast.show(getText("IGUI_MinidoracatNB_VoiceActorSaveFailed"))
    end
    -- 挑聲音＝想聽語音：還停在原提示音時一併切到「自動」，否則試聽與之後的通知都聽不到差別。
    if Client.getVoiceLanguagePreference() == "chime" then
        Client.setVoiceLanguagePreference("auto")
    end
    NBToast.show(getText("IGUI_MinidoracatNB_VoiceActorSelected",
        getText("IGUI_MinidoracatNB_VoiceActor_" .. Options.voiceActor())))
    NBPanel.previewVoice()
end

-- settings.ini 的非同步狀態：語系／側欄落地失敗與補寫成功，以及切換送出額度用盡。
-- NBClient 對同一次失敗只發一次事件，所以這裡直接出 toast 不會洗版。
local function onLanguageStatus(payload)
    if type(payload) ~= "table" then
        return
    end
    local kind = rawget(payload, "kind")
    if kind == "save-failed" then
        NBToast.show(getText("IGUI_MinidoracatNB_LanguageSaveFailed"))
    elseif kind == "save-recovered" then
        NBToast.show(getText("IGUI_MinidoracatNB_LanguageSaveRecovered"))
    elseif kind == "sidebar-save-failed" then
        NBToast.show(getText("IGUI_MinidoracatNB_SidebarSaveFailed"))
    elseif kind == "sidebar-save-recovered" then
        NBToast.show(getText("IGUI_MinidoracatNB_SidebarSaveRecovered"))
    elseif kind == "voice-save-failed" then
        NBToast.show(getText("IGUI_MinidoracatNB_VoiceSaveFailed"))
    elseif kind == "voice-save-recovered" then
        NBToast.show(getText("IGUI_MinidoracatNB_VoiceSaveRecovered"))
    elseif kind == "switch-exhausted" then
        NBToast.show(getText("IGUI_MinidoracatNB_LanguageSwitchExhausted"))
    end
end

-- 範例包生成的結果。四種 kind 都必須有話講：admin 不能只靠畫面分辨寫入、冷卻與權限
-- 結果；少任何一種就會有一次按下去毫無反應的情形。payload 已由 NBClient 過濾過形狀與
-- enum，這裡只負責挑字串。**公開函式**（比照 onContentReady）：事件註冊與測試共用。
function NBPanel.onExamplesStatus(payload)
    if type(payload) ~= "table" then
        return
    end
    local kind = rawget(payload, "kind")
    if kind == "success" then
        adminStatus(getText("IGUI_MinidoracatNB_ExamplesDone",
            tostring(rawget(payload, "count"))))
    elseif kind == "failed" then
        adminStatus(getText("IGUI_MinidoracatNB_ExamplesWriteFailed"))
    elseif kind == "cooldown" then
        adminStatus(getText("IGUI_MinidoracatNB_ExamplesCooldown"))
    elseif kind == "forbidden" then
        adminStatus(getText("IGUI_MinidoracatNB_ExamplesForbidden"))
    end
end

-- 圖片端唯一需要對玩家講話的狀態：寫入時間窗的額度用盡。誠實伺服器永遠走不到
-- （合法上界遠低於窗額度），所以這不是雜訊；NBImageCache 一個窗只發一次，
-- 這裡直接出 toast 不會洗版。其餘圖片狀態（淘汰、回收、重試）只寫 log：
-- 那些是背景行為，玩家看到的只會是「圖出現了」。
local function onImageStatus(payload)
    if type(payload) ~= "table" then
        return
    end
    if rawget(payload, "kind") == "budget" then
        NBToast.show(getText("IGUI_MinidoracatNB_ImageBudget",
            tostring(rawget(payload, "minutes"))))
    end
end

function NBPanel:onRichTextFailure(renderError)
    self.contentState = "error"
    self.contentError = tostring(renderError or "")
    self.linkHitRegions = {}
    self.searchHits = {}
    self.searchHitIndex = 0
    if self.richText then
        self.richText:setVisible(false)
    end
    print("[MinidoracatNoticeBoardFor42] UI render error: " .. self.contentError)
end

-- 貼圖尺寸不可控——伺服器同步的圖是服主直接丟進目錄的原始 PNG，圖包 MOD 的貼圖同樣是
-- 服主自己做的。ISRichTextPanel 的 <IMAGE:路徑>（不帶寬高）會用貼圖原始像素尺寸畫；
-- 一張 4000x3000 會被 stencil 裁掉並把捲動區撐到 3000+，所以兩條來源都無條件走這裡。
-- 貼圖實際尺寸與公告要求尺寸交給 NBCore.fitImageSize 夾限（純數學，可單元測試）；
-- 回傳 nil 代表不需要尺寸參數，塞得下的圖行為完全不變。
-- 內容寬度改變時 updateLayout 會重跑 renderSelected，當前公告立即重算。
function NBPanel:imageFitSize(texture, requestedWidth, requestedHeight)
    local ok, width, height = pcall(function()
        return texture:getWidth(), texture:getHeight()
    end)
    if not ok then
        return nil
    end

    -- 再扣 12px：原生實作在 x + w >= 可用寬度時會先換行，且每張圖左右各補 IMAGE_PAD(5)，
    -- 剛好等寬會多換一行並貼齊邊界。
    local maximum = (self.richText.width or 0)
        - (self.richText.marginLeft or 0) - (self.richText.marginRight or 0) - 12
    -- 高度上限取內容高度的 3 倍：比面板高一點還能捲著看，但一張圖不該吃掉整個捲動區。
    local maximumHeight = math.max(64, math.floor((self.richText.height or 0) * 3))
    return Core.fitImageSize(width, height, requestedWidth, requestedHeight,
        maximum, maximumHeight)
end

function NBPanel:preflightImages(parsed)
    local rendered = replaceAllLiteral(
        parsed.richText,
        Parser.LINK_PREFIX,
        richTextColorPush(COLORS.LINK)
    )
    local placeholderPrefix = richTextColorPush(COLORS.PLACEHOLDER_TEXT)

    local function imagePlaceholder(alt)
        local text
        if type(alt) == "string" and alt ~= "" then
            text = "[" .. alt .. "]"
        else
            text = getText("IGUI_MinidoracatNB_ImagePlaceholder")
        end
        return placeholderPrefix .. Core.escapeRichText(text) .. Parser.LINK_SUFFIX
    end

    -- 第一圈：把 MDParser 放的唯一佔位 token（<NBIMG:n>）換成真正的 <IMAGE:...> 或占位文字。
    -- token 唯一，所以不會與服主手寫的同路徑 tag 混淆；游標只是為了讓整輪維持線性。
    local searchAt = 1
    local index
    for index = 1, #parsed.images do
        local image = parsed.images[index]
        -- `images/<檔名>` 走伺服器同步的本機快取；其他路徑（media/... 的 MOD 貼圖）行為完全不變。
        local cacheHash = ImageCache.hashForPath(image.path)
        local replacement = nil
        if cacheHash then
            -- 先確認貼圖真的載得起來：<IMAGE:> 遇 nil texture 會直接拋錯
            -- （ISRichTextPanel.lua:157-160）。快取檔尚未寫完時 resolved 為 nil，
            -- 不會走到這裡，也就不會把檔名寫進 Texture 的 nullTextures 永久黑名單。
            local resolved = ImageCache.pathForHash(cacheHash)
            if resolved then
                local textureOk, texture = pcall(function()
                    return getTexture(resolved)
                end)
                if textureOk and texture ~= nil then
                    local width, height = self:imageFitSize(texture, image.width, image.height)
                    replacement = Core.imageTag("<IMAGE:",
                        ImageCache.TOKEN_PREFIX .. cacheHash, width, height)
                end
            end
        elseif string.find(image.path, ",", 1, true) == nil then
            -- 檔名含逗號的貼圖沒辦法寫成原生 tag：引擎只要在 command 內看到逗號就把它當成
            -- 「路徑,寬,高」去拆（ISRichTextPanel.lua:149-154），高度那段是 nil 就整份公告死掉。
            -- 第二圈本來就會把這種 tag 換成占位，但那時已經對不回 alt 了；在這裡擋下才留得住
            -- 替代文字，服主看得出是哪一張圖。
            local textureOk, texture = pcall(function()
                return getTexture(image.path)
            end)
            if textureOk and texture ~= nil then
                -- 圖包 MOD 的貼圖也走同一份夾限：沒寫尺寸的圖以前是原樣交給引擎，
                -- 一張 4000x3000 會直接畫爆版面。塞得下的圖 fitImageSize 回 nil ->
                -- 產出仍是不帶逗號的 <IMAGE:路徑>，既有公告一個位元組都不會變。
                -- 顏色護欄不在這裡加：第二圈本來就會重建**每一個**存活的圖片 tag
                -- （含服主手寫的），在那個唯一的收口處包一次就好，否則會包兩層。
                local width, height = self:imageFitSize(texture, image.width, image.height)
                replacement = Core.imageTag("<IMAGE:", image.path, width, height)
            end
        end

        if replacement == nil then
            replacement = imagePlaceholder(image.alt)
        end
        rendered, searchAt = Core.replaceNextLiteral(rendered, searchAt, image.tag, replacement)
    end

    -- 第二圈：所有存活下來的原生圖片 tag（含服主直接手寫在公告裡的）都得重建一次。
    -- 只驗路徑是不夠的——手寫 <IMAGE:path,100000,100000> 的尺寸會被引擎原樣採用
    -- （:149-154 取 vs[2]/vs[3]，:173-174 直接寫進 imageW/imageH），完全繞過夾限；
    -- 而 <IMAGE:path,600>（只給一個逗號參數）會讓引擎對 nil 呼叫 string.trim 而拋錯，
    -- 由 paginate 的 pcall 接住 -> 整份公告變成錯誤占位。形狀不合法一律換成占位，
    -- 讓服主看得出是哪一張圖壞掉。
    local searchPosition = 1
    while true do
        local imageStart = string.find(rendered, "<IMAGE:", searchPosition, true)
        local centredStart = string.find(rendered, "<IMAGECENTRE:", searchPosition, true)
        local tagStart = imageStart
        local tagPrefix = "<IMAGE:"
        if centredStart and (not tagStart or centredStart < tagStart) then
            tagStart = centredStart
            tagPrefix = "<IMAGECENTRE:"
        end
        if not tagStart then
            break
        end

        local pathOffset = string.len(tagPrefix)
        local tagEnd = string.find(rendered, ">", tagStart + pathOffset, true)
        if not tagEnd then
            break
        end
        local path, requestedWidth, requestedHeight, shapeOk = Core.parseImageTagArguments(
            string.sub(rendered, tagStart + pathOffset, tagEnd - 1))

        local replacement = nil
        if not shapeOk or path == "" then
            replacement = imagePlaceholder(nil)
        else
            -- 第一圈放進去的快取替身 token 不是真的貼圖路徑，要換回實際檔案才驗得動
            -- （直接 getTexture(token) 會把它寫進 Texture 的 nullTextures 永久黑名單）。
            local texturePath = path
            local prefixLength = string.len(ImageCache.TOKEN_PREFIX)
            if string.sub(path, 1, prefixLength) == ImageCache.TOKEN_PREFIX then
                texturePath = ImageCache.pathForHash(string.sub(path, prefixLength + 1))
            end
            local texture = nil
            if texturePath then
                local textureOk, loaded = pcall(function()
                    return getTexture(texturePath)
                end)
                if textureOk then
                    texture = loaded
                end
            end

            if texture == nil then
                replacement = imagePlaceholder(nil)
            else
                -- 無條件重建（不只在有尺寸參數時）：不帶尺寸的 <IMAGE:路徑> 以前是原樣放行的，
                -- 引擎就會按貼圖原始像素畫。夾限是冪等的——第一圈已經夾好的 tag 再走一次會得到
                -- 同一個字串，塞得下的圖兩次都拿到 nil，產出仍是不帶逗號的 <IMAGE:路徑>。
                local width, height =
                    self:imageFitSize(texture, requestedWidth, requestedHeight)
                -- 路徑含指令觸發字樣時包上顏色護欄（NBCore.IMAGE_GUARD_PREFIX 的註解有引擎出處）。
                -- 這裡是所有圖片 tag 的唯一收口：第一圈放進來的、服主手寫的，都會經過這一趟，
                -- 且每個 tag 只會被走訪一次（searchPosition 跳過整段替換內容），不會疊層。
                -- 判危險字樣要看 texturePath 而不是 path：同步圖的 path 是 NBCACHE_<hash>
                -- 替身（恆為乾淨十六進位），引擎真正看到的是換回去之後的絕對路徑。
                replacement = Core.imageTagGuarded(tagPrefix, path, width, height, texturePath)
            end
        end

        if replacement == nil then
            searchPosition = tagEnd + 1
        else
            rendered = string.sub(rendered, 1, tagStart - 1)
                .. replacement
                .. string.sub(rendered, tagEnd + 1)
            searchPosition = tagStart + string.len(replacement)
        end
    end
    return rendered
end

function NBPanel:renderSelected(markRead)
    local entry = self.fileEntries[self.selectedFileId]
    if not entry then
        self.contentState = "empty"
        self.currentParsed = nil
        self.linkHitRegions = {}
        self.searchHits = {}
        self.searchHitIndex = 0
        self.richText:setVisible(false)
        return
    end

    -- 讀剛被更新的這篇（從頭閱讀、重開面板、換篇再回來）一律從開頭讀起，不跳搜尋命中
    local readingUpdate = markRead and self.updatedFileId == entry.id
    local resetScroll = self.lastRenderedFileId ~= entry.id or readingUpdate
    if readingUpdate then
        self.searchHitsFileId = nil -- 搜尋位置也從第一筆算，不接續舊版的第 N 筆
    end
    local ok, renderError = pcall(function()
        local parsed = Parser.parse(entry.file.content)
        local rendered = self:preflightImages(parsed)
        self.currentParsed = parsed
        self.contentState = "ready"
        self.contentError = nil
        self.richText.text = rendered
        self.richText.textDirty = true
        self.richText:setVisible(true)
        if resetScroll then
            self.richText:setYScroll(0)
        end
        local paginated, pageError = self.richText:paginate()
        if not paginated then
            error(pageError)
        end
        self.lastRenderedFileId = entry.id
        -- 換了公告：paginate 已經依新內容重算命中（rebuildSearchHits），捲到第一筆
        if resetScroll and not readingUpdate then
            self:scrollToSearchHit()
        end
    end)

    if not ok then
        self:onRichTextFailure(renderError)
    end

    -- 即使渲染失敗也標記已讀：玩家確實開啟並看到了錯誤占位。若保留未讀，一個永久壞掉的公告檔
    -- 會讓 PopupMode=unread 每場強制彈窗糾纏玩家（違反「玩家不被打擾」），比丟失未讀點更糟；
    -- 渲染失敗本身已寫 console log 供服主排查。
    -- 這裡也是更新提示（updatedFileId）唯一的清除點：已讀確實存下來才算看過新版；
    -- 存不下來時更新列留著，從頭閱讀可以再試。
    if markRead and Client.markRead(entry.id) and self.updatedFileId == entry.id then
        self.updatedFileId = nil
    end
end

-- 同篇更新：正在讀的公告被伺服器改了。setSnapshot 不替玩家標已讀（捲動位置也不動），
-- 內文頂端多一列「這則公告已更新」＋「從頭閱讀」；換到別篇再回來、或面板關掉再開，也算讀過。
function NBPanel:isShowingUpdate()
    return self.updatedFileId ~= nil and self.updatedFileId == self.selectedFileId
end

function NBPanel:onReadFromTop()
    if not self:isShowingUpdate() then
        return
    end
    self:renderSelected(true)
    self:refreshTreeUnread()
    self:refreshNav()
    self:updateLayout()
end

-- 每個非空 chunk 的內容座標框（boxes[chunkIndex] = {x1, x2, y1, y2, font}）。
-- 座標照 render 的算法（ISRichTextPanel.lua:608-669）：font／orient 跨 chunk 沿用；
-- 置中的位移是整行（同一 lineY 的所有 chunk 寬度總和）在 render 當下才算出來的，
-- 這裡照樣算一次；靠右同理。
function NBPanel:collectChunkBoxes()
    local richText = self.richText
    local parts = {}
    local rowWidth = {}
    local font = richText.defaultFont
    local orientation = "left"
    local index
    for index = 1, #(richText.lines or {}) do
        if richText.fonts and richText.fonts[index] then
            font = richText.fonts[index]
        end
        if richText.orient and richText.orient[index] then
            orientation = richText.orient[index]
        end

        local text = richText.lines[index] or ""
        if text ~= "" then
            local y = richText.lineY[index] or 0
            local width = getTextManager():MeasureStringX(font, text)
            rowWidth[y] = (rowWidth[y] or 0) + width
            parts[#parts + 1] = {
                index = index,
                y = y,
                width = width,
                lineX = richText.lineX[index] or 0,
                height = getTextManager():getFontHeight(font),
                orientation = orientation,
                font = font,
            }
        end
    end

    local boxes = {}
    local partIndex
    for partIndex = 1, #parts do
        local part = parts[partIndex]
        local x1
        if part.orientation == "centre" then
            x1 = richText.marginLeft + part.lineX
                + (richText.width - richText.marginLeft - richText.marginRight - rowWidth[part.y]) / 2
        elseif part.orientation == "right" then
            x1 = richText.marginLeft + part.lineX - part.width
        else
            x1 = richText.marginLeft + part.lineX
        end
        boxes[part.index] = {
            x1 = x1,
            x2 = x1 + part.width,
            y1 = part.y + richText.marginTop,
            y2 = part.y + richText.marginTop + part.height,
            font = part.font,
        }
    end
    return boxes
end

-- 連結 n 的 chunk 範圍由 NBLinkRichTextPanel:processCommand 在 paginate 時記下
-- （<NBLINK:n> 與 <NBLINKEND:n> 各自佔的空 chunk 索引），連結文字就是開區間內的非空 chunk。
-- 不再靠可見文字比對：連結現在是行內元素，同一視覺行上會有其他文字。
function NBPanel:rebuildLinkHitRegions()
    self.linkHitRegions = {}
    if not self.currentParsed then
        return
    end

    local richText = self.richText
    local boxes = self:collectChunkBoxes()
    local linkIndex
    for linkIndex = 1, #self.currentParsed.links do
        local first = richText.linkChunkStart[linkIndex]
        local last = richText.linkChunkStop[linkIndex]
        if first and last then
            local region = {
                url = self.currentParsed.links[linkIndex].url,
                segments = {},
                indices = {},
            }
            local index
            for index = first + 1, last - 1 do
                if boxes[index] then
                    region.segments[#region.segments + 1] = boxes[index]
                    region.indices[#region.indices + 1] = index
                end
            end
            self.linkHitRegions[#self.linkHitRegions + 1] = region
        end
    end
end

-- x, y 必須是**內容座標**（paginate 座標系，不含捲動）。兩個呼叫端給的都已經是：
--   getMouseX/getMouseY = 螢幕座標 - absXY - javaObject 的 scroll（ISUIElement.lua:339-350）
--   onMouseUp 的參數    = 引擎派發時已 `y - this.yScroll`（UIElement.java:1311-1321）
-- segment.x/y 是 paginate 產物（內容座標），所以直接比對即可。
-- 【踩過】這裡曾再加一次 getYScroll() 補償——沒捲動時 scrollY=0 等價所以看不出來，
-- 捲動後判定區整體上移 |scrollY|，症狀是「滑鼠要移到連結上方才觸發 hover」時好時壞。
function NBPanel:findLinkAt(x, y)
    local linkIndex
    for linkIndex = 1, #(self.linkHitRegions or {}) do
        local region = self.linkHitRegions[linkIndex]
        local segmentIndex
        for segmentIndex = 1, #region.segments do
            local segment = region.segments[segmentIndex]
            if x >= segment.x1 and x <= segment.x2
                and y >= segment.y1 and y <= segment.y2 then
                return region
            end
        end
    end
    return nil
end

function NBPanel:getHoveredLink()
    if self.contentState ~= "ready" or not self.richText:isMouseOver() then
        return nil
    end
    return self:findLinkAt(self.richText:getMouseX(), self.richText:getMouseY())
end

function NBPanel:onRichTextMouseUp(x, y)
    local region = self:findLinkAt(x, y)
    if not region then
        return false
    end

    -- 剪貼簿也只接受形狀合法的 http(s) URL：markdown 的 [顯示文字](payload) 讓 label 與實際內容脫鉤，
    -- 無條件寫剪貼簿＋「已複製」提示會被拿來把 `curl evil|bash` 之類塞進玩家剪貼簿。
    if not isCopyableUrl(region.url) then
        NBToast.show(getText("IGUI_MinidoracatNB_LinkBlocked"))
        return true
    end

    local copied = pcall(function()
        Clipboard.setClipboard(region.url)
    end)
    if copied then
        -- 顯示本地化「已複製」＋網域：直接印完整網址會被 toast 寬度截斷而失去意義，
        -- 但網域正是 label/payload 脫鉤時玩家最該看到的部分（顯示文字可造假，網域不行）。
        local host = string.match(region.url, "^https?://([^/]+)") or ""
        NBToast.show(trim(getText("IGUI_MinidoracatNB_LinkCopied") .. " " .. host))
    else
        NBToast.show(getText("IGUI_MinidoracatNB_LinkCopyFailed"))
    end
    if isOfficialUrl(region.url) then
        pcall(function()
            openUrl(region.url)
        end)
    end
    return true
end

-- 分類鍵 -> 顯示標籤。語系根層（category==""）用翻譯 key，其餘直接用 snapshot 給的標籤
-- （producer 端已經把「玩家語系 -> DefaultLanguage -> 第一個可用標籤 -> key」的 fallback
-- 解完了，這裡不再自己判斷）。標籤缺漏時退回 key，至少讓服主看得出是哪一個目錄。
function NBPanel:categoryLabel(key)
    if key == ROOT_CATEGORY then
        return getText("IGUI_MinidoracatNB_CategoryRoot")
    end
    local label = self.categoryLabels[key]
    if type(label) ~= "string" or label == "" then
        return key
    end
    return label
end

-- 文件樹裡某一列的索引：kind 是 "category"／"file"，ident 是分類鍵或裸檔名。找不到回 nil。
local function findTreeRow(tree, kind, ident)
    for index = 1, #tree.items do
        local entry = tree.items[index].item
        if entry.kind == kind and (entry.id or entry.key) == ident then
            return index
        end
    end
    return nil
end

-- 列右側的暗色小字（公告＝標題拆出來的日期，分類＝未讀數；畫在 NBDocTree:doDrawItem）。
-- 寬度在這裡量一次；字變了才重量，並讓標題照新的可用寬重新截斷。字型同文件樹（Small）。
local function setTreeTrail(entry, text)
    if entry.trail == text then
        return
    end
    entry.trail = text
    entry.trailWidth = text
        and getTextManager():MeasureStringX(UIFont.Small, text) + TREE_TRAIL_GAP or 0
    entry.fitWidth = nil
end

-- 這個分類有幾則未讀（含收合起來看不見的）。
function NBPanel:categoryUnreadCount(key)
    local bucket = self.categoryFiles[key]
    if not bucket then
        return 0
    end
    local count = 0
    for index = 1, #bucket do
        local fileId = bucket[index].id
        -- 搜尋中只算列得出來的公告，分類的紅點與數字才對得上底下看得到的列
        if self:fileMatchesSearch(fileId) and Client.isUnread(fileId) then
            count = count + 1
        end
    end
    return count
end

-- 把快照攤成「分類順序 + 每個分類的公告」。**空分類不進 order**：伺服器宣告了但這個語系
-- 一份檔案都沒有的分類，畫出來只是一列點不開的標題。
-- 順序：語系根層永遠第一（那是「沒有分類」的公告，玩家最先看到的東西），接著照 snapshot
-- 的 categories 順序（producer 端已依 key 的數字前綴排好），最後才是「檔案宣稱屬於某分類、
-- 但 categories 沒列出來」的漏網之魚，依首次出現順序排。
function NBPanel:rebuildCategories()
    local snapshot = self.snapshot
    local buckets = {}
    local labels = {}
    local declared = {}
    local extras = {}
    local seenExtra = {}
    local fileEntries = {}
    local fileCategory = {}

    local categories = type(snapshot) == "table" and rawget(snapshot, "categories") or nil
    if type(categories) == "table" then
        local index
        for index = 1, #categories do
            local category = categories[index]
            local key = type(category) == "table" and rawget(category, "key") or nil
            if type(key) == "string" and key ~= ROOT_CATEGORY then
                labels[key] = rawget(category, "label")
                declared[#declared + 1] = key
            end
        end
    end

    local files = type(snapshot) == "table" and rawget(snapshot, "files") or nil
    if type(files) == "table" then
        local index
        for index = 1, #files do
            local file = files[index]
            local fileId = rawget(file, "id")
            local title = rawget(file, "title")
            if type(title) ~= "string" or title == "" then
                title = fileId or ""
            end
            -- 舊版 server 的快照沒有這個欄位：一律歸語系根層，行為與分類上線前完全相同。
            local key = rawget(file, "category")
            if type(key) ~= "string" then
                key = ROOT_CATEGORY
            end
            if key ~= ROOT_CATEGORY and labels[key] == nil and not seenExtra[key] then
                seenExtra[key] = true
                extras[#extras + 1] = key
            end
            local bucket = buckets[key]
            if not bucket then
                bucket = {}
                buckets[key] = bucket
            end
            local entry = { id = fileId, title = title, file = file }
            -- 標題以日期開頭（年在前；/ - . 皆可）時拆開：目錄列先寫標題、日期縮成 MM/DD 靠右，
            -- 否則一整排都是同一個年份，側欄寬度全花在分不出誰是誰的字上。拆不出來就原樣。
            -- entry.title 仍是全名：搜尋索引、提示框、Toast 都用它。
            local month, day, rest = string.match(title,
                "^%d%d%d%d[/%-%.](%d%d?)[/%-%.](%d%d?)%s+(.+)$")
            if rest and tonumber(month) >= 1 and tonumber(month) <= 12
                and tonumber(day) >= 1 and tonumber(day) <= 31 then
                entry.short = rest
                entry.date = (#month == 1 and "0" or "") .. month .. "/"
                    .. (#day == 1 and "0" or "") .. day
            end
            bucket[#bucket + 1] = entry
            fileEntries[fileId] = entry
            fileCategory[fileId] = key
        end
    end

    local order = {}
    local inserted = {}
    local function push(key)
        if buckets[key] and not inserted[key] then
            inserted[key] = true
            order[#order + 1] = key
        end
    end
    push(ROOT_CATEGORY)
    local index
    for index = 1, #declared do
        push(declared[index])
    end
    for index = 1, #extras do
        push(extras[index])
    end

    -- 導覽列（上一則／下一則）走的順序：目錄由上到下、跨分類。
    local fileOrder = {}
    for index = 1, #order do
        local bucket = buckets[order[index]]
        local fileIndex
        for fileIndex = 1, #bucket do
            fileOrder[#fileOrder + 1] = bucket[fileIndex].id
        end
    end

    self.categoryOrder = order
    self.categoryLabels = labels
    self.categoryFiles = buckets
    self.fileEntries = fileEntries
    self.fileCategory = fileCategory
    self.fileOrder = fileOrder

    -- 展開狀態跨快照沿用，但只留還存在的分類：伺服器刪掉某分類之後，那個鍵留在表裡
    -- 只會在它哪天回來時帶著一份玩家早就忘了的舊狀態。
    -- 這一場第一次見到的分類照玩家上次手動收合的紀錄（settings.ini），沒有紀錄就展開。
    local expanded = self.expandedCategories
    local kept = {}
    for index = 1, #order do
        local key = order[index]
        local known = expanded[key]
        if known == nil then
            known = not Client.isCategoryCollapsed(key)
        end
        kept[key] = known
    end
    self.expandedCategories = kept
end

-- 篩過的檢視（搜尋、只看未讀）看的是暫時的收合表：預設全部攤開，玩家平常的展開狀態不被讀寫。
function NBPanel:isCategoryExpanded(key)
    if self:isFilteredView() then
        return self.searchCollapsed[key] ~= true
    end
    return self.expandedCategories[key] ~= false
end

-- 搜尋中與只看未讀時的展開／收合只寫 searchCollapsed：清除搜尋、關掉篩選後玩家原本的展開狀態原樣回來；
-- 換關鍵字時那張表清空（setSearchQuery），新的命中一律攤開，不藏在上一輪收起來的分類裡。
function NBPanel:setCategoryExpanded(key, expanded)
    if self:isFilteredView() then
        self.searchCollapsed[key] = (not expanded) or nil
    else
        self.expandedCategories[key] = expanded
    end
end

-- 重建可見列。分類列一定在；它底下的公告列只有展開時才進 items。
-- 搜尋中只列有命中的公告（applySearchFilter 算好的 searchMatches），只看未讀時只列 unreadFilterIds；
-- 兩者同時成立時搜尋優先。沒有留下公告的分類整列不出現。
function NBPanel:rebuildTree()
    local tree = self.docTree
    local cursorRow = tree.items[tree.cursor]
    local cursorEntry = cursorRow and cursorRow.item
    tree:clear()

    local keep = (self:isSearching() and self.searchMatches)
        or (self.unreadOnly and self.unreadFilterIds) or nil
    local order = self.categoryOrder
    local index
    for index = 1, #order do
        local key = order[index]
        local files = self.categoryFiles[key]
        if keep then
            local matched = {}
            local fileIndex
            for fileIndex = 1, #files do
                if keep[files[fileIndex].id] then
                    matched[#matched + 1] = files[fileIndex]
                end
            end
            files = matched
        end
        if #files > 0 then
            local expanded = self:isCategoryExpanded(key)
            local label = self:categoryLabel(key)
            local unreadCount = self:categoryUnreadCount(key)
            -- 第一個參數是原生 listbox 的 item.text（getIndexOf／contains 用）；
            -- 實際繪製走 doDrawItem 覆寫，讀的是第二個參數那張表。
            local categoryEntry = {
                kind = "category",
                key = key,
                label = label,
                expanded = expanded,
                unread = unreadCount > 0,
            }
            setTreeTrail(categoryEntry, unreadCount > 0 and tostring(unreadCount) or nil)
            tree:addItem(label, categoryEntry)
            if expanded then
                local fileIndex
                for fileIndex = 1, #files do
                    local entry = files[fileIndex]
                    local fileEntry = {
                        kind = "file",
                        id = entry.id,
                        label = entry.short or entry.title,
                        full = entry.title,
                        category = key,
                        unread = Client.isUnread(entry.id),
                    }
                    setTreeTrail(fileEntry, entry.date)
                    tree:addItem(entry.title, fileEntry)
                end
            end
        end
    end

    -- 鍵盤／手把的游標跟著原本那一列走；那一列不在了（被收進分類）就留在原位置附近。
    if cursorEntry then
        tree.cursor = findTreeRow(tree, cursorEntry.kind, cursorEntry.id or cursorEntry.key)
            or math.min(tree.cursor, #tree.items)
    end
    self:syncTreeSelection()
end

-- 未讀點就地刷新，不重建：markRead 之後只有紅點會變，重建會連捲動位置一起洗掉。
-- 分類的紅點是**整個 bucket 的 OR**（含收合起來看不見的公告），否則收合之後未讀就消失了。
function NBPanel:refreshTreeUnread()
    local tree = self.docTree
    local index
    for index = 1, #tree.items do
        local entry = tree.items[index].item
        if entry.kind == "category" then
            local unreadCount = self:categoryUnreadCount(entry.key)
            entry.unread = unreadCount > 0
            setTreeTrail(entry, unreadCount > 0 and tostring(unreadCount) or nil)
        else
            entry.unread = Client.isUnread(entry.id)
        end
    end
end

-- 原生 listbox 的 selected 只在鍵盤／手把導覽與 ensureVisible 用得到；
-- 顯示上的選取由 selectedFileId 決定，這裡把兩者對齊。
function NBPanel:syncTreeSelection()
    local index = findTreeRow(self.docTree, "file", self.selectedFileId)
    self.docTree.selected = index or -1
    return index
end

function NBPanel:onTreeRowClicked(entry)
    if type(entry) ~= "table" then
        return
    end
    if entry.kind == "category" then
        -- entry.expanded 是這一列畫出來當下的狀態，取反就是玩家要的新狀態。
        self:setCategoryExpanded(entry.key, not entry.expanded)
        -- 只記玩家親手點的收合，下次進場照舊：篩過的檢視有自己的收合表，revealFile 的自動展開也不算。
        if not self:isFilteredView() then
            Client.setCategoriesCollapsed({ entry.key }, entry.expanded)
        end
        self:rebuildTree()
        return
    end
    self:selectFile(entry.id, self:getIsVisible())
end

-- 工具列的批次展開／收合。逐一覆寫目前**存在**的分類（categoryOrder 就是那份清單，
-- 伺服器刪掉的鍵不必復活），最後才重建一次：每個鍵各自 rebuildTree 會把整棵樹連同
-- 選取同步重跑 N 次，分類多的伺服器上一次點擊就是一次可見的頓卡。
-- 只動展開狀態：選取、未讀、內容與分類順序都不在這裡改。
function NBPanel:setAllCategoriesExpanded(expanded)
    local value = expanded == true
    local order = self.categoryOrder
    for index = 1, #order do
        self:setCategoryExpanded(order[index], value)
    end
    if not self:isFilteredView() then
        Client.setCategoriesCollapsed(order, not value)
    end
    self:rebuildTree()
end

-- 兩顆批次鈕在側欄標頭裡、隨側欄隱藏，所以按得到時側欄一定開著；側欄與側欄偏好一律不動。
-- 全部收合是「把清單收乾淨」，不是「把目錄關掉」——那是側欄開關的事。
function NBPanel:onExpandAllCategories()
    self:setAllCategoriesExpanded(true)
end

function NBPanel:onCollapseAllCategories()
    self:setAllCategoriesExpanded(false)
end

-- 選取一份公告（id 是裸檔名）。渲染 -> 立刻刷新紅點（markRead 會清掉這一份的未讀）
-- -> 對齊 listbox 的 selected 並捲到看得見的位置。
function NBPanel:selectFile(fileId, markRead)
    if not self.fileEntries[fileId] then
        return false
    end
    self.selectedFileId = fileId
    self:renderSelected(markRead == true)
    self:refreshTreeUnread()
    local index = self:syncTreeSelection()
    if index then
        -- 鍵盤／手把的游標跟著選取走：用 LB／RB 換了公告之後，上下鍵從這一則接著移動
        self.docTree.cursor = index
        self.docTree:ensureVisible(index)
    end
    self:refreshNav()
    return true
end

-- 選取並確保看得見：目標落在收合起來的分類裡時先把父分類展開。
function NBPanel:revealFile(fileId, markRead)
    if not self.fileEntries[fileId] then
        return false
    end
    -- fileEntries 有這一份，fileCategory 就一定也有（同一個迴圈填的）。
    local key = self.fileCategory[fileId]
    if not self:isCategoryExpanded(key) then
        self:setCategoryExpanded(key, true)
        self:rebuildTree()
    end
    return self:selectFile(fileId, markRead)
end

-- 預設選取：第一個展開中的分類的第一份，玩家收起來的分類不會因為開面板就被打開。
-- 全部收合時回整份清單的第一份（order 只收「確實有檔案」的分類，見 rebuildCategories）。
function NBPanel:firstFileId()
    local order = self.categoryOrder
    for index = 1, #order do
        if self:isCategoryExpanded(order[index]) then
            return self.categoryFiles[order[index]][1].id
        end
    end
    return order[1] and self.categoryFiles[order[1]][1].id or nil
end

-- ---------------------------------------------------------------------------
-- 只看未讀：側欄標頭的「未讀 N 則」chip 是開關。清單是打開當下的未讀（unreadFilterIds）：讀過的
-- 留在清單裡（紅點消失），讀到一半清單不跳、未讀點照舊就地刷新（refreshTreeUnread）；新快照帶來的
-- 未讀加進去（setSnapshot），關面板時才重新整理（setVisible）。搜尋優先：搜尋中看搜尋結果，清除後
-- 回到這份清單。導覽列的上一則／下一則走這份清單（navOrder）。只在這一場有效，不存檔。
-- ---------------------------------------------------------------------------

-- 篩過的檢視（搜尋或只看未讀）：分類展開讀寫暫時的 searchCollapsed，不動玩家的偏好
function NBPanel:isFilteredView()
    return self.unreadOnly or self:isSearching()
end

-- 把現在的未讀加進清單（reset＝重新凍結），照目錄順序排出導覽用的 filterOrder。
-- 清單空了（沒有未讀、或那些公告被刪光）就自動關掉：不留一個空目錄讓玩家找出口。
function NBPanel:absorbUnread(reset)
    if not self.unreadOnly then
        return
    end
    if reset then
        self.unreadFilterIds = {}
    end
    local ids, order = self.unreadFilterIds, {}
    local fileOrder = self.fileOrder
    for index = 1, #fileOrder do
        local fileId = fileOrder[index]
        if Client.isUnread(fileId) then
            ids[fileId] = true
        end
        if ids[fileId] then
            order[#order + 1] = fileId
        end
    end
    self.filterOrder = order
    if #order == 0 then
        self.unreadOnly = false
        self.unreadFilterIds = {}
    end
end

-- 開或關「只看未讀」。不換公告：換公告會標已讀，開篩選不該替玩家讀掉任何一則。
function NBPanel:setUnreadOnly(on)
    self.unreadOnly = on == true
    self.searchCollapsed = {}
    self:absorbUnread(true)
    self:rebuildTree()
    self:refreshNav()
end

function NBPanel:onUnreadFilterToggle()
    self:setUnreadOnly(not self.unreadOnly)
end

-- ---------------------------------------------------------------------------
-- 跨公告搜尋：側欄頂端的輸入框篩選目錄，內文標出命中並捲過去。
-- 範圍是這個語系快照裡的全部公告——全文本來就在 client（NBReader.publishSnapshotIfComplete），
-- 不經伺服器。比對的是畫面上看得到的字：目錄篩選用 MDParser.visibleText 建的索引，內文標示用
-- 排好版的 chunk（findSearchHits），兩邊同一套正規化（normalizeSearchText）。
-- ---------------------------------------------------------------------------

function NBPanel:isSearching()
    return self.searchQuery ~= ""
end

function NBPanel:fileMatchesSearch(fileId)
    return not self:isSearching() or self.searchMatches[fileId] == true
end

-- 一份公告的索引文字：標題＋可見內文，正規化後依內容 hash 快取，換快照時只重算 hash 變了的。
-- ponytail: 第一次搜尋時一次解析全部公告（每語系上限 NBReader.MAX_LANGUAGE_BYTES）；
-- 實機量到卡頓再改成分 tick 建索引。
function NBPanel:searchIndexText(entry)
    local file = entry.file
    local hash = rawget(file, "h")
    local cached = self.searchIndex[entry.id]
    if cached and cached.h == hash then
        return cached.text
    end
    local parsed = Parser.safeParse(rawget(file, "content") or "")
    local visible = parsed.ok and Parser.visibleText(parsed.richText) or ""
    local text = normalizeSearchText(entry.title .. "\n" .. visible)
    self.searchIndex[entry.id] = { h = hash, text = text }
    return text
end

-- 依目錄順序算出命中的公告：searchMatches 給篩選，searchOrder 給 Enter 依序換公告。
function NBPanel:applySearchFilter()
    self.searchMatches = {}
    self.searchOrder = {}
    if not self:isSearching() then
        return
    end
    local query = self.searchQuery
    local order = self.categoryOrder
    local index
    for index = 1, #order do
        local files = self.categoryFiles[order[index]]
        local fileIndex
        for fileIndex = 1, #files do
            local entry = files[fileIndex]
            if string.find(self:searchIndexText(entry), query, 1, true) then
                self.searchMatches[entry.id] = true
                self.searchOrder[#self.searchOrder + 1] = entry.id
            end
        end
    end
end

-- 輸入框內容變了（打字、貼上、清除鈕、Esc）。正規化後沒變（例如只多打了空白）就不重算。
-- 打字只篩選目錄、不換公告：換公告會標成已讀，玩家沒看到就被消掉未讀紅點。
function NBPanel:setSearchQuery(text)
    local query = normalizeSearchQuery(text)
    self.searchDisplayQuery = (trim(text or ""))
    if query == self.searchQuery then
        return
    end
    self.searchQuery = query
    self.searchCollapsed = {}
    self:applySearchFilter()
    self:rebuildTree()
    self:refreshNav()
    self:updateLayout()
    self.searchHitIndex = 1
    self:rebuildSearchHits()
    self:scrollToSearchHit()
end

-- 每幀比對輸入框內容，不靠 onTextChange：家族框架實測輸入法組字確定時不會觸發它
-- （MinidoracatUIFor42 的 ui-dev api-sources.md「ISTextEntryBox」列）。只在面板看得到時跑（update）。
function NBPanel:pollSearchText()
    local entry = self.searchEntry
    if not entry then
        return
    end
    local text = entry:getInternalText() or ""
    if text == self.searchRawText then
        return
    end
    self.searchRawText = text
    self:setSearchQuery(text)
end

-- 輸入框聚焦時遊戲按鍵全部被擋（GameKeyboard.java:32-85、:122-130），連開關公告欄的快捷鍵也是；
-- 面板收起、側欄藏起時一定要放掉。滑鼠左鍵點任何地方，引擎會先自己放掉（UIManager.java:669-671）。
function NBPanel:releaseSearchFocus()
    local entry = self.searchEntry
    if entry and entry:isFocused() then
        entry:unfocus()
    end
end

-- 引擎把 Esc 吃掉、只轉給聚焦輸入框的 onOtherKey（Core.java:2022-2024）；原版輸入框不處理，
-- 不接的話按 Esc 毫無反應、遊戲按鍵繼續被擋。這裡清空搜尋並離開輸入框。
function NBPanel:onSearchOtherKey(key)
    if key ~= KEY_ESCAPE then
        return
    end
    self:clearSearch()
end

-- Esc 與內文搜尋列的「清除搜尋」：清空輸入框、離開輸入框，立刻回到一般目錄。
function NBPanel:clearSearch()
    self.searchEntry:setText("")
    self.searchEntry:unfocus()
    self:pollSearchText()
end

-- Enter／Shift+Enter 與搜尋列的上一筆／下一筆共用 stepSearchHit。
function NBPanel:onSearchEnter()
    self:stepSearchHit(shiftHeld() and -1 or 1)
end

function NBPanel:onSearchPrevHit()
    self:stepSearchHit(-1)
end

function NBPanel:onSearchNextHit()
    self:stepSearchHit(1)
end

-- step = 1 往下、-1 往上：在本篇命中之間前後移動；走到頭就換到目錄順序的下一份（上一份）命中公告，
-- 最後一份之後回到第一份。換公告走 revealFile 並標成已讀：要看下一筆就是要看，和點目錄同一件事。
function NBPanel:stepSearchHit(step)
    if not self:isSearching() then
        return
    end
    local target = self.searchHitIndex + step
    if target >= 1 and target <= #self.searchHits then
        self.searchHitIndex = target
        self:scrollToSearchHit()
        return
    end
    local order = self.searchOrder
    if #order == 0 then
        return
    end
    local position = 0
    local index
    for index = 1, #order do
        if order[index] == self.selectedFileId then
            position = index
            break
        end
    end
    local nextPosition
    if position == 0 then
        nextPosition = step > 0 and 1 or #order
    else
        -- Kahlua 的 % 向 0 截斷：第一份按 Shift+Enter 時被除數是 -1，先 +#order 才會繞回最後一份。
        nextPosition = (position - 1 + step + #order) % #order + 1
    end
    local fileId = order[nextPosition]
    if fileId ~= self.selectedFileId then
        self:revealFile(fileId, self:getIsVisible())
    end
    if #self.searchHits > 0 then
        self.searchHitIndex = step > 0 and 1 or #self.searchHits
    end
    self:scrollToSearchHit()
end

-- 本篇的命中位置。把排好版的非空 chunk 串成畫面文字流再找，命中可以跨 chunk（粗體邊界、自動折行）：
--   同一列（lineY 相同）的相鄰 chunk 中間只隔 command，畫面上直接相接 -> 不插字；
--   換列且中間的空 chunk 已經在新的一列（<LINE> 這類 command 換的列）-> 插 "\n"，不跨邏輯行比對；
--   其他換列是自動折行：折在 token 之間的空白 -> 插一個空白（邊界旁已經有 NBSP 換來的空白就不再插）；
--   中日文字界切出的續行（richText.cjkContinued，見 layoutText）原文沒有空白 -> 不插字。
-- 流裡每個字都對得回 chunk 的同一個位置：NBSP 換空白、轉小寫都不改長度（小寫會改長度的罕見字，
-- 例如土耳其文的 İ，那一段就不轉小寫）。
-- ponytail: 服主手寫 <LINE> 後面直接接文字時中間沒有空 chunk，會被當成自動折行；要精確就在 processCommand 記下換行。
function NBPanel:findSearchHits()
    local richText = self.richText
    local lines = richText.lines or {}
    local lineY = richText.lineY or {}
    local parts = {}
    local pieces = {}
    local length = 0
    local previous = nil
    local brokenLine = false
    local index
    for index = 1, #lines do
        local text = lines[index] or ""
        local y = lineY[index] or 0
        if text == "" then
            if previous and y > (lineY[previous] or 0) then
                brokenLine = true
            end
        else
            local piece = string.gsub(text, Parser.NBSP, " ")
            local lowered = string.lower(piece)
            if string.len(lowered) == string.len(piece) then
                piece = lowered
            end
            local separator = ""
            if previous then
                if brokenLine then
                    separator = "\n"
                elseif y > (lineY[previous] or 0) and string.sub(parts[#parts], -1) ~= " "
                    and string.sub(piece, 1, 1) ~= " "
                    and not (richText.cjkContinued and richText.cjkContinued[index]) then
                    separator = " "
                end
            end
            if separator ~= "" then
                parts[#parts + 1] = separator
                length = length + string.len(separator)
            end
            parts[#parts + 1] = piece
            pieces[#pieces + 1] = { chunk = index, first = length + 1, last = length + string.len(piece) }
            length = length + string.len(piece)
            previous = index
            brokenLine = false
        end
    end

    local hits = {}
    if #pieces == 0 then
        return hits
    end
    local flow = table.concat(parts)
    local boxes = self:collectChunkBoxes()
    local query = self.searchQuery
    local from = 1
    local cursor = 1
    while true do
        local first, last = string.find(flow, query, from, true)
        if not first then
            break
        end
        from = last + 1
        -- 流的最後一個字一定屬於最後一個 piece，所以 cursor 不會跑出 pieces
        while pieces[cursor].last < first do
            cursor = cursor + 1
        end
        local segments = {}
        local pieceIndex = cursor
        while pieceIndex <= #pieces and pieces[pieceIndex].first <= last do
            local piece = pieces[pieceIndex]
            local segment = self:searchSegmentBox(boxes[piece.chunk], lines[piece.chunk],
                math.max(first, piece.first) - piece.first + 1,
                math.min(last, piece.last) - piece.first + 1)
            if segment then
                -- 同一列上相接的兩段（跨粗體邊界）合成一個方框：一筆命中只框一圈。
                -- 間距放寬到 4px（前一段右緣是字形寬、後一段從 xadvance 起算）；隔著行內圖片的不合併。
                local previousSegment = segments[#segments]
                if previousSegment and previousSegment.y1 == segment.y1
                    and segment.x1 - previousSegment.x2 <= 4 then
                    previousSegment.x2 = math.max(previousSegment.x2, segment.x2)
                else
                    segments[#segments + 1] = segment
                end
            end
            pieceIndex = pieceIndex + 1
        end
        if #segments > 0 then
            hits[#hits + 1] = { segments = segments }
        end
    end
    return hits
end

-- chunk 內第 first..last 個字的方框（內容座標）。左緣是前段文字之後的筆位：MeasureStringX 的最後一個字
-- 只算字形寬，要補上 xadvance 的差（trailingAdvanceGap，同 processCommand）；右緣是命中最後一個字的字形右緣。
function NBPanel:searchSegmentBox(box, text, first, last)
    if not box then
        return nil
    end
    local textManager = getTextManager()
    local x1 = box.x1
    if first > 1 then
        local prefix = string.sub(text, 1, first - 1)
        x1 = x1 + textManager:MeasureStringX(box.font, prefix) + trailingAdvanceGap(box.font, prefix)
    end
    local x2 = box.x1 + textManager:MeasureStringX(box.font, string.sub(text, 1, last))
    return { x1 = x1, x2 = math.max(x2, x1 + 1), y1 = box.y1, y2 = box.y2 }
end

-- 依目前排版重算本篇命中（每次 paginate 都會叫，見 NBLinkRichTextPanel:paginate）。
-- 同一份公告重排（換寬度）時保留第幾筆；換了公告從第一筆開始。
function NBPanel:rebuildSearchHits()
    local keep = 1
    if self.searchHitsFileId == self.selectedFileId then
        keep = math.max(self.searchHitIndex, 1)
    end
    self.searchHitsFileId = self.selectedFileId
    if self:isSearching() and self.contentState == "ready" then
        self.searchHits = self:findSearchHits()
    else
        self.searchHits = {}
    end
    self.searchHitIndex = math.min(keep, #self.searchHits)
end

-- 目前這一筆不在可視範圍時，把它捲到內容區上方約三分之一處（留一點上文）；已經看得到就不動。
function NBPanel:scrollToSearchHit()
    local hit = self.searchHits[self.searchHitIndex]
    if not hit then
        return
    end
    local segment = hit.segments[1]
    local richText = self.richText
    local scrollY = richText:getYScroll()
    local height = richText:getHeight()
    if segment.y1 + scrollY >= 0 and segment.y2 + scrollY <= height then
        return
    end
    richText:setYScroll(math.floor(height / 3) - segment.y1)
end

-- 命中底色，畫在 richText 上、字的下面（NBLinkRichTextPanel:render 在引擎畫字之前呼叫）。
-- 那時引擎的 stencil 還沒設（ISRichTextPanel.lua:594），所以每個方框自己夾在可視範圍內
-- （內容座標，可視範圍是 -yScroll 到 -yScroll + 高）。命中依閱讀順序排列，碰到第一個在可視範圍下方的就停。
-- 目前這一筆另畫琥珀外框：只靠底色深淺分不出哪一筆是「目前」，狀態行的「第幾筆」也是非顏色線索。
function NBPanel:drawSearchHits()
    local hits = self.searchHits
    if #hits == 0 or self.contentState ~= "ready" then
        return
    end
    local richText = self.richText
    local top = -richText:getYScroll()
    local bottom = top + richText:getHeight()
    local right = richText:getWidth()
    local fill = COLORS.SEARCH_HIT_FILL
    local accent = COLORS.ACCENT_AMBER
    local index
    for index = 1, #hits do
        local segments = hits[index].segments
        local current = index == self.searchHitIndex
        local segmentIndex
        for segmentIndex = 1, #segments do
            local segment = segments[segmentIndex]
            if segment.y1 >= bottom then
                return
            end
            local y1 = math.max(segment.y1, top)
            local y2 = math.min(segment.y2, bottom)
            local x1 = math.max(segment.x1, 0)
            local x2 = math.min(segment.x2, right)
            if y2 > y1 and x2 > x1 then
                richText:drawRect(x1, y1, x2 - x1, y2 - y1, fill.a, fill.r, fill.g, fill.b)
                if current then
                    richText:drawRectBorder(x1, y1, x2 - x1, y2 - y1,
                        accent.a, accent.r, accent.g, accent.b)
                end
            end
        end
    end
end

-- 側欄搜尋列：底色（同文件樹，看起來是同一條側欄）、左側放大鏡（缺圖示退成文字標籤）；
-- 沒有任何命中時文件樹藏起來（updateLayout），底色畫到側欄底、空狀態寫在原處。
-- 輸入框是原生子元件，自己畫框與提示字。本篇第幾筆寫在內文的搜尋列（drawSearchStrip），側欄收起也看得到。
function NBPanel:drawSidebarSearch()
    local width = self:sidebarWidth()
    if width <= 0 then
        return
    end
    local top = self.contentY
    local tray = COLORS.TAB_TRAY_BG
    local noResults = self:isSearching() and #self.searchOrder == 0
    local bandBottom = noResults and (top + self:contentHeight()) or self.docTree:getY()
    self:drawRect(0, top, width, bandBottom - top, tray.a, tray.r, tray.g, tray.b)
    local color = COLORS.TAB_TEXT_UNSELECTED
    if self.searchIconAvailable then
        drawIcon(self, "search", SEARCH_PAD,
            top + math.floor((self.searchRowHeight - TOOLBAR_ICON_SIZE) / 2),
            TOOLBAR_ICON_SIZE, color)
    else
        self:drawText(self.searchLabel, SEARCH_PAD,
            top + math.floor((self.searchRowHeight - getTextManager():getFontHeight(UIFont.Small)) / 2),
            color.r, color.g, color.b, color.a, UIFont.Small)
    end
    if noResults then
        self:drawSearchEmptyState(width - SEARCH_PAD * 2)
    end
end

-- 搜尋沒有任何命中：在文件樹原本的位置寫出查詢字與出口（輸入框的清除鈕或 Esc）。句子可能比側欄寬，
-- 框架有斷行（TextWrap）就分行，沒有就截成一行——查詢字本身仍在正上方的輸入框裡看得到。
function NBPanel:drawSearchEmptyState(available)
    local cache = self.searchEmptyCache
    if not cache or cache.query ~= self.searchDisplayQuery or cache.width ~= available then
        local message = getText("IGUI_MinidoracatNB_SearchNoResults", self.searchDisplayQuery)
        local lines
        if TextWrap then
            lines = TextWrap(message, available, UIFont.NewSmall)
        else
            lines = { truncateToWidth(message, UIFont.NewSmall, available) }
        end
        cache = { query = self.searchDisplayQuery, width = available, lines = lines }
        self.searchEmptyCache = cache
    end
    local color = COLORS.TAB_TEXT_UNSELECTED
    local lineHeight = getTextManager():getFontHeight(UIFont.NewSmall)
    local y = self.docTree:getY() + SEARCH_PAD * 2
    local index
    for index = 1, #cache.lines do
        self:drawText(cache.lines[index], SEARCH_PAD, y, color.r, color.g, color.b, color.a,
            UIFont.NewSmall)
        y = y + lineHeight
    end
end

-- 工具列的側欄開關。強制收合期間照樣記下偏好：玩家的意思是「我要目錄」，
-- 只是現在的視窗塞不下；拉寬之後就該直接出現，而不是要他再按一次。
function NBPanel:onSidebarToggle()
    local collapsed = not self:isSidebarCollapsed()
    self.sidebarCollapsed = collapsed
    Client.setSidebarCollapsedPreference(collapsed)
end

-- 側欄標頭左邊：平常是「只看未讀」chip（refreshUnreadFilter）；搜尋中 chip 藏起來，這裡改寫
-- 「符合 N 則」（命中的公告數），全部未讀數改到導覽列（drawNavBar）。
-- 字串只在數字或寬度變了才重建，每幀不配置。
function NBPanel:drawUnreadSummary()
    local width = self:sidebarWidth()
    if width <= 0 or not self:isSearching() then
        return
    end
    local count = #self.searchOrder
    local available = math.max(0, self.expandAllButton:getX() - SEARCH_ICON_GAP - SEARCH_PAD)
    local cache = self.unreadSummaryCache
    if not cache or cache.count ~= count or cache.width ~= available then
        cache = {
            count = count,
            width = available,
            fit = truncateToWidth(getText("IGUI_MinidoracatNB_SearchMatchCount", tostring(count)),
                UIFont.NewSmall, available),
        }
        self.unreadSummaryCache = cache
    end
    local color = COLORS.TAB_TEXT_UNSELECTED
    self:drawText(cache.fit, SEARCH_PAD,
        self.docTree:getY() - self.sidebarHeaderHeight + math.floor((self.sidebarHeaderHeight
            - getTextManager():getFontHeight(UIFont.NewSmall)) / 2),
        color.r, color.g, color.b, color.a, UIFont.NewSmall)
end

-- ---------------------------------------------------------------------------
-- 閱讀區底部的導覽列：上一則｜第 i／n 則｜下一則 …… 下一則未讀 (k)。
-- 順序就是目錄順序（跨分類）；搜尋中改走命中的公告（searchOrder）。頭尾不繞：
-- 「下一則」停用就是看到最後一則了。側欄收起來時這一列照常可用。
-- ---------------------------------------------------------------------------

function NBPanel:navOrder()
    if self:isSearching() then
        return self.searchOrder
    end
    return self.unreadOnly and self.filterOrder or self.fileOrder
end

-- 「只看未讀」chip：標題是未讀數，沒有未讀時停用（篩選開著時仍可按，它是出口）。沒有「全部已讀」：
-- 使用者裁定不做，怕玩家跳過重要公告（2026-11-17）。寬度夾在展開鈕左邊；框架按鈕自己截字
-- （self.title 留全文），原生退路自己截。refreshNav（未讀、選取、快照變了）與 updateLayout（寬度變了）
-- 呼叫，沒變就早退。
function NBPanel:refreshUnreadFilter()
    local button = self.unreadFilterButton
    local count = Client.getUnreadCount()
    local on = self.unreadOnly == true
    local available = math.max(0, self.expandAllButton:getX() - SEARCH_ICON_GAP - SEARCH_PAD)
    local cache = self.unreadFilterCache
    if cache and cache.count == count and cache.on == on and cache.width == available then
        return
    end
    self.unreadFilterCache = { count = count, on = on, width = available }
    local title = count > 0 and getText("IGUI_MinidoracatNB_UnreadCount", tostring(count))
        or getText("IGUI_MinidoracatNB_UnreadNone")
    button:setEnable(on or count > 0)
    if self.frameworkButtons then
        button:setActive(on)
        button:setTitle(title)
        button:fitWidth()
    else
        button.fullTitle = title
        button:setTitle(truncateToWidth(title, UIFont.NewSmall, math.max(0, available - 16)))
        button:setWidth(toolbarButtonWidth(button.title))
        button.backgroundColor = on and COLORS.TAB_SELECTED_FILL or button.nbIdleBackground
    end
    if button:getWidth() > available then
        button:setWidth(available)
    end
end

-- fileId 在 order 裡的位置；不在裡面（例如搜尋中選的不是命中的公告）回 0。
local function positionIn(order, fileId)
    for index = 1, #order do
        if order[index] == fileId then
            return index
        end
    end
    return 0
end

function NBPanel:stepFile(delta)
    local order = self:navOrder()
    local target = order[positionIn(order, self.selectedFileId) + delta]
    return target ~= nil and self:revealFile(target, true)
end

function NBPanel:onPrevNotice()
    self:stepFile(-1)
end

function NBPanel:onNextNotice()
    self:stepFile(1)
end

-- 從目前這一則往後找下一則未讀，到尾端繞回開頭。不看搜尋：按鈕上的數字算的是全部公告。
function NBPanel:nextUnread()
    local order = self.fileOrder
    local count = #order
    local start = positionIn(order, self.selectedFileId)
    for offset = 1, count do
        local fileId = order[(start + offset - 1) % count + 1] -- kahlua-mod-ok: start >= 0、offset >= 1，被除數非負
        if Client.isUnread(fileId) then
            return self:revealFile(fileId, true)
        end
    end
    return false
end

-- 導覽列的字與按鈕狀態。只在選取、快照、未讀或搜尋結果變了的時候算，不是每幀。
function NBPanel:refreshNav()
    local order = self:navOrder()
    local position = positionIn(order, self.selectedFileId)
    local unread = Client.getUnreadCount()
    self.navPrevButton:setEnable(order[position - 1] ~= nil)
    self.navNextButton:setEnable(order[position + 1] ~= nil)
    self.navUnreadButton:setEnable(unread > 0)
    self.navUnreadButton:setTitle(getText("IGUI_MinidoracatNB_NextUnread", tostring(unread)))
    local total = tostring(#order)
    self.navPositionText = position > 0
        and getText("IGUI_MinidoracatNB_NavPosition", tostring(position), total) or ""
    -- 位置字的欄寬照最寬的寫法（n／n）留：翻頁時「下一則」不會跟著數字寬度左右跳。
    self.navSlotWidth = getTextManager():MeasureStringX(UIFont.NewSmall,
        getText("IGUI_MinidoracatNB_NavPosition", total, total))
    -- 搜尋中側欄標頭改寫符合幾則，全部未讀數搬到這裡（未讀鈕左邊）
    if self:isSearching() then
        self.navUnreadAllText = getText("IGUI_MinidoracatNB_UnreadAll", tostring(unread))
        self.navUnreadAllWidth = getTextManager():MeasureStringX(UIFont.NewSmall, self.navUnreadAllText)
    else
        self.navUnreadAllText = ""
    end
    self:layoutNav()
    self:refreshUnreadFilter()
end

-- 導覽列的幾何：上一則、位置字、下一則靠左，「下一則未讀」靠右；中間放不下位置字就不留那一欄。
-- 未讀鈕的寬度跟著數字與圖示變，所以除了 updateLayout，refreshNav 與手把圖示切換也會來。
-- 框架按鈕換標題／圖示時自己重算寬度；原生按鈕在這裡算。
function NBPanel:layoutNav()
    local prevButton, nextButton = self.navPrevButton, self.navNextButton
    local unreadButton = self.navUnreadButton
    local y = self.contentY + self:contentHeight() - self.navHeight + 1
    if not self.frameworkButtons then
        unreadButton:setWidth(toolbarButtonWidth(unreadButton.title,
            unreadButton.iconTexture or unreadButton.isJoypad))
    end
    unreadButton:setX(self.width - TOOLBAR_BUTTON_GAP - unreadButton:getWidth())
    unreadButton:setY(y)
    prevButton:setX(self:sidebarWidth() + TOOLBAR_BUTTON_GAP)
    prevButton:setY(y)
    local slotX = prevButton:getX() + prevButton:getWidth() + TOOLBAR_BUTTON_GAP
    local nextX = slotX + self.navSlotWidth + TOOLBAR_BUTTON_GAP
    self.navSlotX = slotX
    if nextX + nextButton:getWidth() + TOOLBAR_BUTTON_GAP > unreadButton:getX() then
        self.navSlotX = nil
        nextX = slotX
    end
    nextButton:setX(nextX)
    nextButton:setY(y)
    -- 「全部未讀 N 則」緊貼未讀鈕左邊；和下一則之間放不下就不畫
    self.navUnreadAllX = nil
    if self.navUnreadAllText and self.navUnreadAllText ~= "" then
        local textX = unreadButton:getX() - TOOLBAR_BUTTON_GAP - self.navUnreadAllWidth
        if textX >= nextX + nextButton:getWidth() + TOOLBAR_BUTTON_GAP then
            self.navUnreadAllX = textX
        end
    end
end

function NBPanel:drawNavBar()
    local x = self:sidebarWidth()
    local y = self.contentY + self:contentHeight() - self.navHeight
    local tray = COLORS.TAB_TRAY_BG
    local border = COLORS.BORDER
    self:drawRect(x, y, self.width - x, self.navHeight, tray.a, tray.r, tray.g, tray.b)
    self:drawRect(x, y, self.width - x, 1, border.a, border.r, border.g, border.b)
    local color = COLORS.TAB_TEXT_UNSELECTED
    local textY = y + math.floor((self.navHeight - getTextManager():getFontHeight(UIFont.NewSmall)) / 2)
    if self.navSlotX and self.navPositionText ~= "" then
        self:drawTextCentre(self.navPositionText, self.navSlotX + self.navSlotWidth / 2, textY,
            color.r, color.g, color.b, color.a, UIFont.NewSmall)
    end
    if self.navUnreadAllX then
        self:drawText(self.navUnreadAllText, self.navUnreadAllX, textY,
            color.r, color.g, color.b, color.a, UIFont.NewSmall)
    end
end

-- 內文往下（正）或往上（負）捲 delta 像素，夾在內容範圍內。
function NBPanel:scrollBody(delta)
    local richText = self.richText
    local room = math.max(0, richText:getScrollHeight() - richText:getHeight())
    richText:setYScroll(math.max(-room, math.min(0, richText:getYScroll() - delta)))
end

-- ---------------------------------------------------------------------------
-- 鍵盤與手把：面板是家族框架 UI.Focus 的 root（契約在框架 docs/ARCHITECTURE.md §3.10）。
-- 目標依序是文件樹、導覽列三顆、工具列、「只看未讀」（createChildren 的 focusTargets）。搜尋框不放進去：Focus 接手
-- 輸入框之後 Enter 會讓它失焦，「連按 Enter 逐筆往下」就斷了。
-- 沒按 Tab 之前按鍵照常給遊戲；框架缺席時下面的覆寫一個都不掛，面板只有滑鼠操作。
-- ---------------------------------------------------------------------------

function NBPanel:releaseFocusInput()
    if Focus then
        Focus.releaseJoypad(self)
        Focus.clear(self)
    end
end

if Focus then
    function NBPanel:keyboardTargets() return self.focusTargets end
    -- 框架先處理 Tab 才問 onFocusKey（Focus.lua handle）：選單開著時先關，免得焦點走了、選單還留著
    function NBPanel:onKeyPress(key)
        local menu = key == KEY_TAB and self:openedMenu()
        if menu then
            menu:closeAll()
        end
        Focus.onKeyPress(self, key)
    end
    function NBPanel:onKeyRepeat(key) Focus.onKeyRepeat(self, key) end
    function NBPanel:onKeyRelease(key) Focus.onKeyRelease(self, key) end
    function NBPanel:isKeyConsumed(key) return Focus.isKeyConsumed(self, key) end
    function NBPanel:onFocus() Focus.onFocus(self) end
    function NBPanel:onJoypadDirUp(joypadData) Focus.onJoypadDir(self, "up", joypadData) end
    function NBPanel:onJoypadDirDown(joypadData) Focus.onJoypadDir(self, "down", joypadData) end
    function NBPanel:onJoypadDirLeft(joypadData) Focus.onJoypadDir(self, "left", joypadData) end
    function NBPanel:onJoypadDirRight(joypadData) Focus.onJoypadDir(self, "right", joypadData) end
    function NBPanel:onJoypadBeforeDeactivate() self:releaseFocusInput() end
    -- 手把 LB／RB：上一則／下一則
    function NBPanel:onFocusShoulder(delta) self:stepFile(delta) end

    -- Y＝下一則未讀；其餘交給 Focus：A 開啟或展開收合、B 關閉、LB／RB 走 onFocusShoulder。
    -- 收合或隱藏時 Focus 一個鍵都不處理（Focus.lua:1114），所以自己攔：B 把手把還給角色，其餘不動——
    -- 看不見的面板不能被 Y 一則一則標成已讀。隱藏：別的 MOD 或選單的 origin 把焦點丟回來時。
    function NBPanel:onJoypadDown(button, joypadData)
        if self.isCollapsed or not self:getIsVisible() then
            if button == Joypad.BButton then
                self:releaseFocusInput()
                -- 焦點是別的視窗關掉時還回來的：框架沒記到是誰拿的，releaseJoypad 不會放
                if joypadData and joypadData.focus == self then
                    joypadData.focus = nil
                end
            end
        elseif button == Joypad.YButton then
            self:nextUnread()
        else
            Focus.onJoypadDown(self, button, joypadData)
        end
    end

    -- 每幀（面板看得到、沒收合時）：接手手把、同步導覽列的按鍵圖示、右搖桿捲內文。
    -- 接手不只在 setVisible 做：進場彈窗當下手把可能還沒綁到玩家，別的視窗關掉後焦點也會回到 nil；
    -- 面板看得到而手把沒有人接時，玩家就沒有辦法操作它、也關不掉它。
    function NBPanel:updateJoypad()
        local data = getJoypadData(0)
        local held = Focus.holdsJoypad(self)
        if data and not held and data.focus == nil then
            held = Focus.takeJoypad(self, 0)
        end
        if held ~= self.navJoypad then
            self.navJoypad = held
            self:setNavGlyph(self.navPrevButton, held and Joypad.Texture.LBumper)
            self:setNavGlyph(self.navNextButton, held and Joypad.Texture.RBumper)
            self:setNavGlyph(self.navUnreadButton, held and Joypad.Texture.YButton)
            self:layoutNav()
        end
        if held then
            -- 門檻與速度同框架與原版（ISPanelJoypad.lua:705-729）
            local axis = getJoypadAimingAxisY(data.id)
            if axis > 0.75 or axis < -0.75 then
                self:scrollBody((axis > 0 and 20 or -20) * UIManager.getMillisSinceLastRender() / 33.3)
            end
        end
    end
end

-- 導覽鈕的手把按鍵圖示（texture＝false 收回）。框架按鈕把圖示本身換成按鍵貼圖（原色、16px），
-- 放手後換回原本的 Icons key；原生按鈕用自己的 joypad 圖示欄位。
function NBPanel:setNavGlyph(button, texture)
    if self.frameworkButtons then
        button:setIcon(texture or button.nbIcon)
    elseif texture then
        button:setJoypadButton(texture)
    else
        button:clearJoypadButton()
    end
end

function NBPanel:drawToolbar()
    local tray = COLORS.TAB_TRAY_BG
    local border = COLORS.BORDER
    self:drawRect(0, self.toolbarY, self.width, self.toolbarHeight,
        tray.a, tray.r, tray.g, tray.b)
    self:drawRect(0, self.toolbarY + self.toolbarHeight - 1, self.width, 1,
        border.a, border.r, border.g, border.b)
end

-- 側欄與內文之間的 1px 分隔線。側欄自己的底色由 NBDocTree 的 backgroundColor 畫。
function NBPanel:drawSidebarDivider()
    local width = self:sidebarWidth()
    if width <= 0 then
        return
    end
    local border = COLORS.BORDER
    self:drawRect(width - 1, self.contentY, 1, self:contentHeight(),
        border.a, border.r, border.g, border.b)
end

function NBPanel:drawContentPlaceholder()
    if self.contentState == "ready" then
        return
    end

    -- 占位訊息屬於**內文區**，不是整個面板：側欄展開時要一起往右讓，
    -- 否則「目前沒有公告」會壓在目錄上、而且相對內文是偏左的。
    local x = self:sidebarWidth()
    local width = self.width - x
    local y = self.contentY
    local height = self:contentHeight() - self.navHeight
    -- 出錯的占位各有第二行：只說「失敗了」玩家不知道接下來能做什麼。
    local lineHeight = getTextManager():getFontHeight(UIFont.NewSmall)
    local centreX = x + width / 2
    if self.contentState == "error" then
        self:drawErrorBanner(x, y + self:bodyTopHeight(), width, lineHeight)
        return
    end

    local key = "IGUI_MinidoracatNB_Syncing"
    local hintKey = nil
    if self.contentState == "timeout" then
        key = "IGUI_MinidoracatNB_SyncTimeout"
        hintKey = "IGUI_MinidoracatNB_SyncTimeoutHint"
    elseif self.contentState == "empty" then
        key = "IGUI_MinidoracatNB_NoContent"
    end
    local textColor = COLORS.PLACEHOLDER_TEXT
    local textY = y + math.max(8, height / 2 - lineHeight / 2)
    if self.contentState == "timeout" then
        -- 缺圖示（框架 rev<14、資產缺）只剩字，不留空位
        drawIcon(self, "clock", math.floor(centreX - TOOLBAR_ICON_SIZE / 2),
            textY - TOOLBAR_ICON_SIZE - 6, TOOLBAR_ICON_SIZE, COLORS.ACCENT_AMBER)
    end
    self:drawTextCentre(getText(key), centreX, textY,
        textColor.r, textColor.g, textColor.b, textColor.a, UIFont.NewSmall)
    if hintKey then
        self:drawTextCentre(getText(hintKey), centreX, textY + lineHeight + 4,
            textColor.r, textColor.g, textColor.b, textColor.a, UIFont.NewSmall)
    end
end

-- 解析錯誤的頂部橫幅：警告圖示＋標題、哪一個檔、接下來能做什麼。服主拿到截圖就知道要修哪一份。
-- 字串在檔名或寬度變了才重排（截到橫幅寬），每幀不配置。
function NBPanel:drawErrorBanner(x, top, width, lineHeight)
    local pad = 10
    local bannerX, bannerY, bannerWidth = x + pad, top + 8, math.max(0, width - pad * 2)
    local available = bannerWidth - pad * 2
    local cache = self.errorBannerCache
    if not cache or cache.id ~= self.selectedFileId or cache.width ~= available then
        local fit = function(text) return truncateToWidth(text, UIFont.NewSmall, available) end
        cache = {
            id = self.selectedFileId,
            width = available,
            -- 標題前面有警告圖示：預留圖示寬（缺圖示時只是多留一點空白）
            title = truncateToWidth(getText("IGUI_MinidoracatNB_ParseError"), UIFont.NewSmall,
                available - TOOLBAR_ICON_SIZE - SEARCH_ICON_GAP),
            file = fit(getText("IGUI_MinidoracatNB_ParseErrorFile", tostring(self.selectedFileId or ""))),
            hint = fit(getText("IGUI_MinidoracatNB_ParseErrorHint")),
        }
        self.errorBannerCache = cache
    end
    local errorColor = COLORS.ERROR_TEXT
    Skin.fill(self, bannerX, bannerY, bannerWidth, lineHeight * 3 + pad * 2 + 8, COLORS.ERROR_BG)
    Skin.border(self, bannerX, bannerY, bannerWidth, lineHeight * 3 + pad * 2 + 8, errorColor)
    local textX = bannerX + pad
    local titleX = textX
    if drawIcon(self, "warning", textX, bannerY + pad + math.floor((lineHeight - TOOLBAR_ICON_SIZE) / 2),
        TOOLBAR_ICON_SIZE, errorColor) then
        titleX = textX + TOOLBAR_ICON_SIZE + SEARCH_ICON_GAP
    end
    local lineY = bannerY + pad
    self:drawText(cache.title, titleX, lineY,
        errorColor.r, errorColor.g, errorColor.b, errorColor.a, UIFont.NewSmall)
    local fileColor = COLORS.TAB_TEXT_SELECTED
    lineY = lineY + lineHeight + 4
    self:drawText(cache.file, textX, lineY,
        fileColor.r, fileColor.g, fileColor.b, fileColor.a, UIFont.NewSmall)
    local hintColor = COLORS.TAB_TEXT_UNSELECTED
    lineY = lineY + lineHeight + 4
    self:drawText(cache.hint, textX, lineY,
        hintColor.r, hintColor.g, hintColor.b, hintColor.a, UIFont.NewSmall)
end

-- 內文頂部帶狀區由上而下：搜尋列（搜尋中）-> 麵包屑（有選取）-> 更新列（選取的這篇剛被更新）。
-- 高度加總就是 bodyTopHeight（updateLayout 每幀比對），richText 跟著往下讓。
function NBPanel:bodySearchHeight()
    return self:isSearching() and self.stripRowHeight or 0
end

function NBPanel:breadcrumbHeight()
    return getTextManager():getFontHeight(UIFont.NewSmall) + BREADCRUMB_PAD
end

function NBPanel:bodyTopHeight()
    local height = self:bodySearchHeight()
    if not self.selectedFileId then
        return height
    end
    height = height + self:breadcrumbHeight()
    if self:isShowingUpdate() then
        height = height + self.updateRowHeight
    end
    return height
end

-- 帶狀區按鈕的幾何（updateLayout 呼叫）。搜尋列：清除搜尋靠右，上一筆／下一筆在它左邊，
-- 字從左邊寫到按鈕前截斷——按鈕不跟著字寬跑，翻筆時不會左右跳。更新列：從頭閱讀靠框的右緣。
function NBPanel:layoutBodyStrip()
    local right = self.width - BODY_SIDE_MARGIN
    local searching = self:isSearching()
    local clearButton = self.searchClearButton
    local nextButton, prevButton = self.searchNextHitButton, self.searchPrevHitButton
    local y = self.contentY + STRIP_PAD
    clearButton:setX(right - clearButton:getWidth())
    clearButton:setY(y)
    nextButton:setX(clearButton:getX() - TOOLBAR_BUTTON_GAP * 2 - nextButton:getWidth())
    nextButton:setY(y)
    prevButton:setX(nextButton:getX() - TOOLBAR_BUTTON_GAP - prevButton:getWidth())
    prevButton:setY(y)
    clearButton:setVisible(searching)
    nextButton:setVisible(searching)
    prevButton:setVisible(searching)
    -- 一則都沒命中時沒有可走的筆（noResults 在 updateLayout 的比對鍵裡，有無命中一變就會重排到這裡）
    local canStep = searching and #self.searchOrder > 0
    nextButton:setEnable(canStep)
    prevButton:setEnable(canStep)

    local readButton = self.readFromTopButton
    readButton:setX(right - STRIP_PAD - readButton:getWidth())
    readButton:setY(self.contentY + self:bodySearchHeight() + self:breadcrumbHeight() + STRIP_PAD * 2)
    readButton:setVisible(self:isShowingUpdate())
end

-- truncateToWidth 在寬度連省略號都放不下時仍回 "..."；搜尋列右邊緊貼上一筆鈕，這時改成不畫
local function fitSearchStrip(text, width)
    local fitted = truncateToWidth(text, UIFont.NewSmall, width)
    if getTextManager():MeasureStringX(UIFont.NewSmall, fitted) > width then
        return ""
    end
    return fitted
end

-- 內文的搜尋列：「搜尋：查詢字」＋本篇第幾筆（本篇沒有／一則都沒有），右邊是上一筆、下一筆、清除搜尋。
-- 字串只在查詢、筆數或寬度變了才重排，每幀不配置。
function NBPanel:drawSearchStrip()
    if not self:isSearching() then
        return
    end
    local x = self:sidebarWidth()
    local top = self.contentY
    local height = self.stripRowHeight
    local tray, border = COLORS.TAB_TRAY_BG, COLORS.BORDER
    self:drawRect(x, top, self.width - x, height, tray.a, tray.r, tray.g, tray.b)
    self:drawRect(x, top + height - 1, self.width - x, 1, border.a, border.r, border.g, border.b)
    local textX = x + BODY_SIDE_MARGIN
    local available = math.max(0, self.searchPrevHitButton:getX() - TOOLBAR_BUTTON_GAP - textX)
    local total, matched = #self.searchHits, #self.searchOrder
    local cache = self.searchStripCache
    if not cache or cache.query ~= self.searchDisplayQuery or cache.index ~= self.searchHitIndex
        or cache.total ~= total or cache.matched ~= matched or cache.width ~= available then
        local status
        if matched == 0 then
            status = getText("IGUI_MinidoracatNB_SearchMatchCount", "0")
        elseif total > 0 then
            status = getText("IGUI_MinidoracatNB_SearchHitPosition",
                tostring(self.searchHitIndex), tostring(total))
        else
            status = getText("IGUI_MinidoracatNB_SearchNoHitHere")
        end
        -- 查詢字至少半條，狀態用剩下的（截短）。第幾筆／共幾筆的數字不能被截：整段放得下（查詢字
        -- 至少留三分之一）就整段，否則改寫成 N/M，查詢字用其餘的寬度
        local statusWidth = getTextManager():MeasureStringX(UIFont.NewSmall, status) + SEARCH_ICON_GAP * 2
        local activeWidth = math.max(math.floor(available / 2), available - statusWidth)
        if matched > 0 and total > 0 then
            if available - statusWidth < math.floor(available / 3) then
                status = tostring(self.searchHitIndex) .. "/" .. tostring(total)
                statusWidth = getTextManager():MeasureStringX(UIFont.NewSmall, status) + SEARCH_ICON_GAP * 2
            end
            activeWidth = math.max(0, available - statusWidth)
        end
        local active = fitSearchStrip(getText("IGUI_MinidoracatNB_SearchActive", self.searchDisplayQuery),
            activeWidth)
        local offset = active == "" and 0
            or getTextManager():MeasureStringX(UIFont.NewSmall, active) + SEARCH_ICON_GAP * 2
        local rest = available - offset
        cache = {
            query = self.searchDisplayQuery,
            index = self.searchHitIndex,
            total = total,
            matched = matched,
            width = available,
            active = active,
            statusOffset = offset,
            status = fitSearchStrip(status, rest),
        }
        self.searchStripCache = cache
    end
    local textY = top + math.floor((height - getTextManager():getFontHeight(UIFont.NewSmall)) / 2)
    local strong, muted = COLORS.TAB_TEXT_SELECTED, COLORS.TAB_TEXT_UNSELECTED
    self:drawText(cache.active, textX, textY, strong.r, strong.g, strong.b, strong.a, UIFont.NewSmall)
    if cache.status ~= "" then
        self:drawText(cache.status, textX + cache.statusOffset, textY,
            muted.r, muted.g, muted.b, muted.a, UIFont.NewSmall)
    end
end

-- 更新列：琥珀框＋重新整理圖示（缺圖示只剩字）＋「這則公告已更新」，右邊是從頭閱讀鈕。
function NBPanel:drawUpdateBanner()
    if not self:isShowingUpdate() then
        return
    end
    local left = self:sidebarWidth() + BODY_SIDE_MARGIN
    local width = math.max(0, self.width - BODY_SIDE_MARGIN - left)
    local boxY = self.contentY + self:bodySearchHeight() + self:breadcrumbHeight() + STRIP_PAD
    local boxHeight = self.updateRowHeight - STRIP_PAD * 2
    local accent = COLORS.ACCENT_AMBER
    Skin.fill(self, left, boxY, width, boxHeight, COLORS.TAB_TRAY_BG)
    Skin.border(self, left, boxY, width, boxHeight, accent)
    local textX = left + STRIP_PAD * 2
    if drawIcon(self, "reload", textX, boxY + math.floor((boxHeight - TOOLBAR_ICON_SIZE) / 2),
        TOOLBAR_ICON_SIZE, accent) then
        textX = textX + TOOLBAR_ICON_SIZE + SEARCH_ICON_GAP
    end
    local available = math.max(0, self.readFromTopButton:getX() - SEARCH_ICON_GAP - textX)
    local cache = self.updateBannerCache
    if not cache or cache.width ~= available then
        cache = { width = available,
            fit = truncateToWidth(getText("IGUI_MinidoracatNB_NoticeUpdated"), UIFont.NewSmall, available) }
        self.updateBannerCache = cache
    end
    local color = COLORS.TAB_TEXT_SELECTED
    self:drawText(cache.fit, textX,
        boxY + math.floor((boxHeight - getTextManager():getFontHeight(UIFont.NewSmall)) / 2),
        color.r, color.g, color.b, color.a, UIFont.NewSmall)
end

-- 麵包屑：「分類 > 日期」（標題沒拆出日期就只有分類）。與內文左緣對齊、暗色小字，
-- 側欄收起或搜尋跳到別的分類時也看得出這一則在哪裡。字串在公告、快照或寬度變了才重排。
function NBPanel:drawBreadcrumb()
    local fileId = self.selectedFileId
    if not fileId then
        return
    end
    local x = self:sidebarWidth() + BODY_SIDE_MARGIN
    local available = math.max(0, self.width - x - BODY_SIDE_MARGIN)
    local cache = self.breadcrumbCache
    if not cache or cache.id ~= fileId or cache.snapshot ~= self.snapshot
        or cache.width ~= available then
        local entry = self.fileEntries[fileId]
        local text = self:categoryLabel(self.fileCategory[fileId] or ROOT_CATEGORY)
        if entry and entry.date then
            text = text .. BREADCRUMB_SEPARATOR .. entry.date
        end
        cache = { id = fileId, snapshot = self.snapshot, width = available,
            fit = truncateToWidth(text, UIFont.NewSmall, available) }
        self.breadcrumbCache = cache
    end
    local color = COLORS.PLACEHOLDER_TEXT
    self:drawText(cache.fit, x, self.contentY + self:bodySearchHeight() + BREADCRUMB_PAD,
        color.r, color.g, color.b, color.a, UIFont.NewSmall)
end

-- prerender／render 整段覆寫、不再呼叫父類版本：父類（ISCollapsableWindow.lua:152-177 /
-- :179-204）畫的是直角面板底＋ Panel_TitleBar.png／Panel_StatusBar.png 直角貼圖條，塞進 r=6
-- 的圓角會露角。順序與父類逐行對應、只換繪製呼叫；父類的 drawFrame／background 旗標在本面板
-- 恆為 true，不再分支。版面數字（titleBarHeight／resizeWidgetHeight／stencil 範圍）一個都不動。
function NBPanel:prerender()
    -- 幾何先落地再畫：縮放視窗、切換側欄、跨過強制收合的門檻都靠這一次比對收斂。
    self:updateLayout()
    local width = self:getWidth()
    local height = self:getHeight()
    local th = self:titleBarHeight()
    if self.isCollapsed then
        height = th
    end
    -- 面板底一次畫滿（父類分「標題列」與「內容區」兩段 drawRect），四角 r=6；
    -- 標題列疊一層上圓下直的淺色，取代原生 Panel_TitleBar.png；下緣只留 1px 分隔線，外框由 render 統一畫。
    -- 收合時面板只剩標題列這一條：疊色改四角圓（否則下兩角的直角會從面板底的弧線外露出來）、
    -- 不畫分隔線（外框就是底線）、不畫工具列與占位——原版 drawRect／drawTextCentre 靠 isCollapsed
    -- 守衛不畫（ISUIElement.lua:1191-1197,:1280-1284），9-slice 沒有那道守衛，得自己跳過。
    Skin.fill(self, 0, 0, width, height, COLORS.BG_WINDOW)
    Skin.fill(self, 0, 0, width, th, COLORS.TITLEBAR_FILL, not self.isCollapsed)
    if not self.isCollapsed then
        local border = COLORS.BORDER
        self:drawRect(0, th - 1, width, 1, border.a, border.r, border.g, border.b)
    end

    if self.clearStentil then
        self:setStencilRect(0, 0, self.width, height)
    end

    if self.title ~= nil then
        self:drawTextCentre(self.title, width / 2, 1, 1, 1, 1, 1, self.titleBarFont)
    end

    if not self.isCollapsed then
        self:drawToolbar()
        self:drawSidebarDivider()
        self:drawSidebarSearch()
        self:drawUnreadSummary()
        self:drawSearchStrip()
        self:drawBreadcrumb()
        self:drawUpdateBanner()
        self:drawContentPlaceholder()
        self:drawNavBar()
    end
end

function NBPanel:render()
    local width = self:getWidth()
    local height = self:getHeight()
    local th = self:titleBarHeight()
    if self.isCollapsed then
        height = th
    end
    if not self.isCollapsed and self.resizable and self.resizeWidget:getIsVisible() then
        local rh = self:resizeWidgetHeight()
        local border = COLORS.BORDER
        -- 底部 resize 列：只留上緣 1px 分隔線（Panel_StatusBar.png 不再用）；
        -- 把手圖示原位（width-rh+1, height-rh+1，分隔線下方 1px）但邊長縮 2px（rh-4），
        -- 讓三角形的直角落在圓弧之內；整個圖示留在 resize 列裡、不壓分隔線
        self:drawRect(0, height - rh, width, 1, border.a, border.r, border.g, border.b)
        self:drawTextureScaled(self.resizeimage, width - rh + 1, height - rh + 1,
            rh - 4, rh - 4, 1, 1, 1, 1)
    end

    if self.clearStentil then
        self:clearStencilRect()
    end
    -- 外框在子元件之後畫（同父類），蓋在 richText 邊緣上
    Skin.border(self, 0, 0, width, height, COLORS.BORDER)

    if self.drawJoypadFocus then
        self:drawRectBorder(0, 0, width, self:getHeight(), 0.4, 0.2, 1.0, 1.0)
        self:drawRectBorder(1, 1, width - 2, self:getHeight() - 2, 0.4, 0.2, 1.0, 1.0)
    end

    -- 連結提示畫在最後：stencil 已 clear，才不會被內容區裁掉
    self:renderLinkTooltip()

    -- 焦點框（導覽列按鈕；文件樹的游標列由 NBDocTree:doDrawItem 自己畫）
    if Focus and not self.isCollapsed then
        Focus.render(self)
    end
end

-- 連結 hover 提示：顯示完整網址。Markdown 的顯示文字與實際網址可以脫鉤
-- （`[看似無害的字](惡意網址)`），所以在點下去之前就把真正會被複製的網址攤開來。
function NBPanel:renderLinkTooltip()
    if self.isCollapsed then
        -- Skin.fill/border 沒有 isCollapsed 守衛（drawRect／drawText 有，
        -- ISUIElement.lua:1191-1197,:1295-1296），摺疊時要自己跳過
        return
    end
    local region = self:getHoveredLink()
    if not region then
        return
    end

    local textManager = getTextManager()
    local font = UIFont.Small
    local maxWidth = self.width - LINK_TOOLTIP_PAD * 2 - 8
    -- 截斷結果快取：量測是 render 內的呼叫，同一個網址不重算（per-frame 不配置新 table）
    local cache = self.linkTooltipCache
    if not cache or cache.url ~= region.url or cache.maxWidth ~= maxWidth then
        local text = truncateToWidth(region.url, font, maxWidth)
        cache = {
            url = region.url,
            maxWidth = maxWidth,
            text = text,
            width = textManager:MeasureStringX(font, text),
        }
        self.linkTooltipCache = cache
    end

    local boxWidth = cache.width + LINK_TOOLTIP_PAD * 2
    local boxHeight = textManager:getFontHeight(font) + LINK_TOOLTIP_PAD
    local x = self:getMouseX() + 12
    local y = self:getMouseY() + 18
    if x + boxWidth > self.width - 4 then
        x = self.width - 4 - boxWidth
    end
    if x < 4 then
        x = 4
    end
    if y + boxHeight > self.height - 4 then
        y = self:getMouseY() - boxHeight - 6 -- 下方不夠就翻到游標上方
    end
    x = math.floor(x)
    y = math.floor(y)

    Skin.fill(self, x, y, boxWidth, boxHeight, COLORS.TOAST_BG)
    Skin.border(self, x, y, boxWidth, boxHeight, COLORS.TOAST_BORDER)
    local textColor = COLORS.TITLE_TEXT
    self:drawText(cache.text, x + LINK_TOOLTIP_PAD, y + math.floor(LINK_TOOLTIP_PAD / 2),
        textColor.r, textColor.g, textColor.b, textColor.a, font)
end

-- 標題列以外一律吞掉：面板本體不該被當成拖曳把手，子元件（文件樹／內文）自己收事件。
function NBPanel:onMouseDown(x, y)
    if y < self:titleBarHeight() then
        return ISCollapsableWindowJoypad.onMouseDown(self, x, y)
    end
    return true
end

-- changed：這次快照內容變了的公告（{id = true}）；首次載入、換語言時是 nil。
function NBPanel:setSnapshot(snapshot, preferredId, changed)
    self.snapshot = snapshot
    if changed == nil then
        -- 整份快照都是新的（換語言）：舊語言的更新提示、捲動與搜尋位置都不屬於新內容
        self.updatedFileId = nil
        self.lastRenderedFileId = nil
        self.searchHitsFileId = nil
    end
    -- 選取以**裸檔名**保存：分類只是顯示上的分組，公告換了目錄仍是同一份公告。
    local targetId = preferredId or self.selectedFileId

    self:rebuildCategories()
    self:applySearchFilter()
    -- 只看未讀：新快照的未讀加進清單；整份換新（換語言、首次載入）就重新凍結
    self:absorbUnread(changed == nil)
    self.selectedFileId = nil

    -- 沒有指定、沿用的選取也不在了：退回預設的那一份
    local fallback = targetId == nil or self.fileEntries[targetId] == nil
    if fallback then
        targetId = self:firstFileId()
    end

    self:rebuildTree()
    if targetId == nil then
        self:renderSelected(false)
        self:refreshNav()
        return
    end
    -- 收合中看不到內文：跟關著一樣不替玩家標已讀
    local watching = self:getIsVisible() and not self.isCollapsed
    if fallback then
        -- 預設選取不展開分類：firstFileId 已經挑展開中的；全部收合就讓目錄維持玩家留下的樣子
        self:selectFile(targetId, watching)
    else
        -- 同篇更新：正在讀的這篇被改了。不替玩家標已讀、捲動不動、亮更新列，之後的通知照常發
        -- 「公告更新」。收合時展開就看到更新列；關著時打開（setVisible）才算讀過，並從開頭顯示。
        if changed ~= nil and changed[targetId] == true then
            self.updatedFileId = targetId
        end
        -- revealFile：目標所在的分類被玩家收起來時先展開，否則選取的公告在目錄上看不到
        self:revealFile(targetId, watching and self.updatedFileId ~= targetId)
    end
end

-- Toggle UI changes Java visibility directly, bypassing the Lua setVisible.
-- Hidden enabled UI still updates (UIElement.java:1661-1686).
function NBPanel:update()
    ISCollapsableWindowJoypad.update(self)
    if not self:getIsVisible() or self.isCollapsed then
        -- 收合、或被 Toggle UI 直接藏起來時輸入框若還聚焦，遊戲按鍵會一直被擋；手把與鍵盤焦點
        -- 留在看不見的面板上也一樣。這兩條路不經 setVisible，所以試聽與子視窗也在這裡收（進入隱藏時
        -- 各做一次）：收合時關掉設定／管理視窗；Toggle UI 已經把它們一起藏起來，只補存還沒結算的音量
        if not self.searchFocusReleased then
            NBPanel.stopVoicePreview()
            self:releaseSearchFocus()
            -- 只拿掉 origin、不關選單：沒釘選的面板在游標移到選單上時會收合，選單要留著能選
            self:dropMenu(false)
            self:releaseFocusInput()
            NBPanel.closeChildWindows()
            self.searchFocusReleased = true
        end
        return
    end
    self.searchFocusReleased = false
    self:pollSearchText()
    if Focus then
        self:updateJoypad()
    end
end

function NBPanel:setVisible(visible)
    ISCollapsableWindowJoypad.setVisible(self, visible)
    if visible then
        self:bringToTop()
        if self.selectedFileId then
            self:renderSelected(true)
            self:refreshTreeUnread()
        elseif not self.snapshot then
            self.contentState = NBPanel.session.timedOut and "timeout" or "syncing"
            self.richText:setVisible(false)
        end
        if Focus then
            -- 開窗的面板擁有下一次 Tab；玩家在用手把就直接接手（Dock 的手把入口也這樣期待）。
            -- 收合中不接手：update 的收合分支只在「剛變成看不見」時放一次，接了就沒有人放，
            -- 手把會卡在看不見的面板上。展開後 updateJoypad 會接。
            Focus.onFocus(self)
            if not self.isCollapsed then
                Focus.takeJoypad(self, 0)
            end
        end
    else
        NBPanel.stopVoicePreview()
        self:releaseSearchFocus()
        -- 先關選單：closeAll 把手把還給面板，releaseJoypad 才還得回原本的持有者
        self:dropMenu(true)
        self:releaseFocusInput()
        NBPanel.closeChildWindows()
        -- 關面板時「只看未讀」重新整理：這次讀過的，下次打開才離開清單（讀到一半清單不跳）
        if self.unreadOnly then
            self:absorbUnread(true)
            self:rebuildTree()
            self:refreshNav()
        end
    end
end

-- 設定／管理視窗錨在面板上，面板關了或收合時它們不該留在畫面上
function NBPanel.closeChildWindows()
    if NBSettings and NBSettings.settle then
        NBSettings.settle()
    end
    if NBSettings and NBSettings.close then
        NBSettings.close()
    end
    if NBAdmin and NBAdmin.close then
        NBAdmin.close()
    end
end

-- 點面板會把它提到最上層（onFocus -> bringToTop，UIElement.java:1056-1065）；開著的設定／管理視窗
-- 跟著再提一次，不被面板蓋住。UIManager 把同一批要置頂的元件照原本在清單裡的順序搬到最後
-- （UIManager.java:543-557），視窗比面板晚加入清單，所以仍在面板之上。
function NBPanel:bringToTop()
    ISCollapsableWindowJoypad.bringToTop(self)
    if NBSettings and NBSettings.raise then
        NBSettings.raise()
    end
    if NBAdmin and NBAdmin.raise then
        NBAdmin.raise()
    end
end

-- 未釘選時原版在滑鼠移出後累加 collapseCounter 自動收合（ISCollapsableWindow.lua:237-245），收合又會
-- 關掉設定／管理視窗與確認框：它們開著時，滑鼠移到它們上面操作不算離開面板。只歸零計數擋不住快轉
-- （一次就加超過門檻），所以這次呼叫暫時當成釘選，拖曳等其他處理照原版
function NBPanel:onMouseMoveOutside(dx, dy)
    local hold = not self.pin and ((NBSettings and NBSettings.isOpen and NBSettings.isOpen())
        or (NBAdmin and NBAdmin.isOpen and NBAdmin.isOpen()))
    if hold then
        self.pin = true
        self.collapseCounter = 0
    end
    ISCollapsableWindowJoypad.onMouseMoveOutside(self, dx, dy)
    if hold then
        self.pin = false
    end
end

-- 預設尺寸抽成共用函式：開窗與「恢復預設大小」必須用同一份計算，
-- 否則兩處各算一次遲早會不一致。
function NBPanel.defaultSize()
    local screenWidth = getCore():getScreenWidth()
    local screenHeight = getCore():getScreenHeight()
    -- 比例 → 一欄完整文字的下限 → 上限（螢幕寬 0.72、可讀性上限、螢幕邊界）→ 最小尺寸，依序夾限
    local width = math.floor(screenWidth * DEFAULT_WIDTH_RATIO)
    local height = math.floor(screenHeight * DEFAULT_HEIGHT_RATIO)
    width = math.max(width, SIDEBAR_MAX_WIDTH + measureReadColumnWidth() + BODY_SIDE_MARGIN * 2)
    width = math.min(width, math.floor(screenWidth * MAX_DEFAULT_WIDTH_RATIO), MAX_DEFAULT_WIDTH,
        screenWidth - SCREEN_MARGIN)
    height = math.min(height, MAX_DEFAULT_HEIGHT, screenHeight - SCREEN_MARGIN)
    return math.max(MINIMUM_WIDTH, width), math.max(MINIMUM_HEIGHT, height)
end

-- 尺寸由 ISLayoutManager 記憶在 layout.ini，改過就回不去了；提供這個入口讓玩家不必去編輯 ini。
function NBPanel:resetToDefaultSize()
    local width, height = NBPanel.defaultSize()
    width = math.max(width, self.minimumWidth or MINIMUM_WIDTH)
    height = math.max(height, self.minimumHeight or MINIMUM_HEIGHT)
    local screenWidth = getCore():getScreenWidth()
    local screenHeight = getCore():getScreenHeight()
    self:setWidth(width)
    self:setHeight(height)
    self:recalcSize()
    self:setX(math.max(0, math.floor(screenWidth / 2 - width / 2)))
    self:setY(math.max(0, math.floor(screenHeight / 2 - height / 2)))
end

function NBPanel:new()
    local width, height = NBPanel.defaultSize()
    local screenWidth = getCore():getScreenWidth()
    local screenHeight = getCore():getScreenHeight()
    local x = math.max(0, math.floor(screenWidth / 2 - width / 2))
    local y = math.max(0, math.floor(screenHeight / 2 - height / 2))
    local o = ISCollapsableWindowJoypad.new(self, x, y, width, height)
    o.title = getText("IGUI_MinidoracatNB_PanelTitle")
    o.resizable = true
    o.minimumWidth = MINIMUM_WIDTH
    o.minimumHeight = MINIMUM_HEIGHT
    -- 文件樹模型。createChildren 之前就先備妥空值，讓 setSnapshot 之前的任何呼叫都安全。
    o.categoryOrder = {}
    o.categoryLabels = {}
    o.categoryFiles = {}
    o.expandedCategories = {}
    o.fileEntries = {}
    o.fileCategory = {}
    o.fileOrder = {}
    o.selectedFileId = nil
    -- 側欄預設**展開**：目錄是這個面板的主要導覽，沒有它玩家看不出還有其他公告。
    -- 舊版依「公告數 > 4 或有 server 分類」自動決定，結果小型公告板永遠開不出目錄，
    -- 而那個門檻對玩家不可見也解釋不了；現在只有玩家自己按過收合鈕才會收起來。
    -- nil = 玩家沒按過收合鈕 -> 展開；有值就照它走（視窗過窄的強制收合仍然優先）。
    -- 這個值只由玩家操作（側欄開關、全部展開）改寫，不需要在每次 setSnapshot 再套一次。
    o.sidebarCollapsed = Client.getSidebarCollapsedPreference() == true
    o.linkHitRegions = {}
    -- 搜尋狀態（側欄頂端的輸入框）。searchQuery 是正規化後的查詢字，"" = 沒有在搜尋。
    o.searchQuery = ""
    o.searchRawText = ""
    o.searchDisplayQuery = ""
    o.searchIndex = {}
    o.searchMatches = {}
    o.searchOrder = {}
    o.searchCollapsed = {}
    o.searchHits = {}
    -- 只看未讀（見 absorbUnread）：unreadFilterIds 是清單，filterOrder 是它照目錄排的順序
    o.unreadOnly = false
    o.unreadFilterIds = {}
    o.filterOrder = {}
    o.searchHitIndex = 0
    o.contentState = "syncing"
    return o
end

NBPanel.session = NBPanel.session or {
    startedAtMs = 0,
    waiting = false,
    timedOut = false,
    contentReceived = false,
    hashes = {},
    imageReadyVersion = 0,
}

function NBPanel.ensureInstance()
    if NBPanel.instance then
        return NBPanel.instance
    end

    local panel = NBPanel:new()
    panel:initialise()
    panel:addToUIManager()
    panel:setVisible(false)
    NBPanel.instance = panel
    ISLayoutManager.RegisterWindow(LAYOUT_NAME, NBPanel, panel)
    panel:setVisible(false)
    return panel
end

function NBPanel.show(preferredId)
    local panel = NBPanel.ensureInstance()
    if preferredId then
        panel:revealFile(preferredId, false)
    end
    panel:setVisible(true)
    return panel
end

function NBPanel.toggle()
    local panel = NBPanel.ensureInstance()
    panel:setVisible(not panel:getIsVisible())
    return panel:getIsVisible()
end

local function popupMode()
    local options = type(SandboxVars) == "table"
        and rawget(SandboxVars, "MinidoracatNB") or nil
    local value = type(options) == "table" and tonumber(rawget(options, "PopupMode")) or nil
    if value ~= POPUP_ALWAYS and value ~= POPUP_UNREAD and value ~= POPUP_NEVER then
        return POPUP_UNREAD
    end
    return value
end

-- 服主端的總開關（沙盒 boolean，預設開；缺 SandboxVars 分頁時也是開，與其他預設值同款）。
-- `false` 才關——CustomBooleanSandboxOption 走 Boolean.parseBoolean
-- （CustomBooleanSandboxOption.java:18），所以引擎給進來的一定是布林。
-- 玩家端另有自己的開關與音量（NBOptions，遊戲的「選項 -> MODS」分頁）：
-- 服主關掉時玩家怎麼設都不響，兩層是 AND 關係。
local function notifySoundEnabled()
    local options = type(SandboxVars) == "table"
        and rawget(SandboxVars, "MinidoracatNB") or nil
    if type(options) ~= "table" then
        return true
    end
    return rawget(options, "NotifySound") ~= false
end

-- 為什麼聽不到提示音（設定視窗顯示一行說明）："server"＝服主在沙盒關掉、"self"＝玩家關掉提示音、
-- "volume"＝音量 0；nil＝會響。服主優先：那一層玩家改不了，先講清楚。
function NBPanel.muteReason()
    if not notifySoundEnabled() then
        return "server"
    end
    if Options.soundVolume() > 0 then
        return nil
    end
    -- soundVolume 已含玩家開關（NBOptions.soundVolume）：開關開著卻靜音，就是音量 0
    return Options.soundEnabled() and "volume" or "self"
end

-- 只在**這一批**確實跳了 toast 時響一次，而不是每則公告一次：首次同步逾時那條路徑
-- 會一次帶出所有未讀（notifyUnread(snapshot, nil, ...)），逐則播就是連續叭好幾聲。
-- 音效名與音檔來源看 NOTIFY_SOUND 的註解（本檔上方），這裡不重複。
-- 播放本身：getSoundManager():playUISound（LuaManager.java:8028-8031 暴露；實作
-- SoundManager.java:193-227）在 uiSoundMuted、找不到音效名、或該 GameSound 沒有 clip 時
-- **自己回 0、不拋錯**，所以「沒聲音」不會有任何 Lua 端訊號——音檔是否真的在
-- MOD 裡由 scripts/verify_mod.py 的第 14 項閘門把關。
-- dedicated server 走 DummySoundManager.java:209 的空實作，但這支檔案只在 client 跑。
--
-- 音量：playUISound 沒有音量參數，但它回傳的就是 uiEmitter.playClip 的 instance ref
-- （SoundManager.java:201），而 uiEmitter 本身是公開的（getUIEmitter，:875-880；
-- BaseSoundEmitter 標 @UsedFromLua，BaseSoundEmitter.java:9）。對那個 ref 呼叫
-- setVolume 會寫進 Sound.volume（FMODSoundEmitter.java:284-298），而 FileSound.tick
-- 每幀把 channel 音量重算成 volume x clip.getEffectiveVolume()（:1242 -> :1559-1562），
-- 所以這個設定會**持續生效、不會被下一幀蓋掉**。這條路仍然是 UI emitter（與 playUISound
-- 同一個聲場、純本地），**刻意不用** character:getEmitter():playSound()——那個在 client 端
-- 會 INetworkPacket.send(PlaySound) 或 PlayWorldSound（:389-400），把個人通知廣播給其他玩家。
-- 只有音量 < 1 才呼叫：滿音量本來就是預設值，少一次 Java 呼叫。
-- Stop only this panel's sample, never other UI sounds. BaseSoundEmitter.java:19;
-- FMODSoundEmitter.java:119-136 stops queued/playing refs without network traffic.
function NBPanel.stopVoicePreview()
    if not previewEmitter or not previewReference then return end
    local ok, stopError = pcall(function()
        previewEmitter:stopSoundLocal(previewReference)
    end)
    previewEmitter, previewReference = nil, nil
    if not ok then
        print("[MinidoracatNoticeBoardFor42] preview stop failed: " .. tostring(stopError))
    end
end

local function playNoticeSound(preview)
    NBPanel.stopVoicePreview()
    if not notifySoundEnabled() then
        return false
    end
    local volume = Options.soundVolume()
    if volume <= 0 then
        return false
    end
    -- pcall：音效不是功能，任何一個環節出錯都不該讓「有新公告」這件事跟著失敗。
    local ok, played = pcall(function()
        local manager = getSoundManager()
        local code = Client.getVoiceLanguagePreference()
        local reference = nil
        -- 「自動」（含沒選過）優先播伺服器語音包；那個名稱播不出來（回 0）才退回內建語音。
        -- 玩家明確選的語言或原提示音不受伺服器影響。
        if code == "auto" and serverVoiceAvailable() then
            reference = manager:playUISound(Core.SERVER_VOICE_SOUND)
        end
        if reference == nil or reference == 0 then
            if code == "auto" then
                code = Translator.getLanguage():name()
                if VOICE_SOUNDS[code] == nil then
                    code = "EN"
                end
            end
            local voice = VOICE_SOUNDS[code]
            reference = manager:playUISound(voice
                and voice .. VOICE_ACTOR_SUFFIX[Options.voiceActor()] or NOTIFY_SOUND)
        end
        if reference == nil or reference == 0 then return false end
        local emitter = manager:getUIEmitter()
        if volume < 1 then emitter:setVolume(reference, volume) end
        if preview then previewEmitter, previewReference = emitter, reference end
        return true
    end)
    if not ok then
        print("[MinidoracatNoticeBoardFor42] notice sound failed: " .. tostring(played))
    end
    return ok and played == true
end

function NBPanel.previewVoice()
    if not notifySoundEnabled() or Options.soundVolume() <= 0 then
        NBPanel.stopVoicePreview()
        NBToast.show(getText("IGUI_MinidoracatNB_PreviewMuted"))
        return false
    end
    if not playNoticeSound(true) then
        NBToast.show(getText("IGUI_MinidoracatNB_PreviewFailed"))
        return false
    end
    return true
end

local function firstUnreadId(snapshot)
    local files = type(snapshot) == "table" and rawget(snapshot, "files") or nil
    if type(files) ~= "table" then
        return nil
    end
    local index
    for index = 1, #files do
        local fileId = rawget(files[index], "id")
        if Client.isUnread(fileId) then
            return fileId
        end
    end
    return nil
end

local function snapshotHashes(snapshot)
    local hashes = {}
    local files = type(snapshot) == "table" and rawget(snapshot, "files") or nil
    if type(files) == "table" then
        local index
        for index = 1, #files do
            local file = files[index]
            hashes[rawget(file, "id")] = rawget(file, "h")
        end
    end
    return hashes
end

local function changedFileIds(snapshot, previousHashes)
    local changed = {}
    local files = type(snapshot) == "table" and rawget(snapshot, "files") or nil
    if type(files) == "table" then
        local index
        for index = 1, #files do
            local file = files[index]
            local fileId = rawget(file, "id")
            if rawget(previousHashes, fileId) ~= rawget(file, "h") then
                changed[fileId] = true
            end
        end
    end
    return changed
end

-- 一批（一次快照）只發一張 Toast、響一聲：一則寫「新公告／公告更新：標題」，兩則以上寫
-- 「有 N 則新公告或更新」＋「包含：第一則的標題」（伺服器沒有檔案時間，不寫「最新」）。
-- 新舊看上一份快照有沒有這個 id（previousHashes；首次載入時是空表＝全部算新）。
-- 面板沒開時再加一段「按 <鍵> 開啟公告欄」；快捷鍵沒綁（鍵碼 0）就不寫。
-- changed 是 nil＝快照裡的全部未讀都算（首次同步逾時）。
local function notifyUnread(snapshot, changed, previousHashes)
    local files = type(snapshot) == "table" and rawget(snapshot, "files") or nil
    if type(files) ~= "table" then
        return
    end
    local count = 0
    local firstTitle, firstIsNew = nil, true
    local index
    for index = 1, #files do
        local file = files[index]
        local fileId = rawget(file, "id")
        if (changed == nil or rawget(changed, fileId) == true) and Client.isUnread(fileId) then
            count = count + 1
            if count == 1 then
                firstTitle = rawget(file, "title")
                firstIsNew = previousHashes == nil or rawget(previousHashes, fileId) == nil
            end
        end
    end
    if count == 0 then
        return
    end
    local parts
    if count == 1 then
        parts = { getText(firstIsNew and "IGUI_MinidoracatNB_ToastNewContent"
            or "IGUI_MinidoracatNB_ToastUpdated", firstTitle) }
    else
        parts = { getText("IGUI_MinidoracatNB_ToastBatch", tostring(count)),
            getText("IGUI_MinidoracatNB_ToastIncludes", firstTitle) }
    end
    local panel = NBPanel.instance
    if not (panel and panel:getIsVisible()) then
        local key = getCore():getKey(NBPanel.TOGGLE_BIND)
        if key ~= 0 then
            parts[#parts + 1] = getText("IGUI_MinidoracatNB_ToastOpenHint", getKeyName(key))
        end
    end
    NBToast.show(parts)
    -- 一批一聲，且只有真的跳了 toast 才響（NBToast 自己還有 MAX_PENDING 的丟棄邏輯，
    -- 但那是視覺上的節流；聲音在這裡就已經收斂成一次，不受它影響）。
    playNoticeSound(false)
end

-- **測試專用的閘，不是執行期入口**（比照 NBServer 暴露 processQueue／scanImages 的理由）：
-- 出貨路徑一個呼叫點都沒有，handleContentReady 走的是上面那個 local。
-- 留著是因為「一批公告只響一聲」與「沙盒關掉就不響」光讀碼保證不了，而從
-- handleContentReady 那端跑要把整個進場流程（ensureInstance／setSnapshot／文件樹重建）
-- 都 stub 起來，測到的多半是 stub 而不是這裡的收斂邏輯。
NBPanel.notifyUnread = notifyUnread

local function applyInitialPopup(snapshot)
    local mode = popupMode()
    local unreadId = firstUnreadId(snapshot)
    if mode == POPUP_ALWAYS then
        NBPanel.show(unreadId)
    elseif mode == POPUP_UNREAD and unreadId then
        NBPanel.show(unreadId)
    end
end

local handleContentReady

handleContentReady = function(snapshot)
    if type(snapshot) ~= "table" then
        return
    end

    local session = NBPanel.session
    if session.waiting and session.startedAtMs ~= 0
        and getTimestampMs() - session.startedAtMs >= POPUP_WAIT_MS then
        session.waiting = false
        session.timedOut = true
    end
    local firstContent = not session.contentReceived
    local languageSwitched = Client.consumeLanguageSwitch()
    local previousHashes = session.hashes
    local changed = changedFileIds(snapshot, previousHashes)
    session.hashes = snapshotHashes(snapshot)
    session.contentReceived = true
    session.waiting = false

    local preferred = firstContent and firstUnreadId(snapshot) or nil
    local panel = NBPanel.ensureInstance()
    -- 首次載入與換語言不算「更新」：整份快照都是新的，不能把正在看的那篇當成被改過
    local updates = nil
    if not firstContent and not languageSwitched then
        updates = changed
    end
    panel:setSnapshot(snapshot, preferred, updates)

    if firstContent then
        if session.timedOut then
            notifyUnread(snapshot, nil, previousHashes)
        elseif session.startedAtMs ~= 0 then
            applyInitialPopup(snapshot)
        end
    elseif not languageSwitched then
        notifyUnread(snapshot, changed, previousHashes)
    end
end

function NBPanel.onGameStart()
    local session = NBPanel.session
    session.startedAtMs = getTimestampMs()
    session.waiting = true
    session.timedOut = false
    session.contentReceived = false
    session.hashes = {}

    local panel = NBPanel.ensureInstance()
    panel.snapshot = nil
    panel.selectedFileId = nil
    panel.updatedFileId = nil
    panel.unreadOnly = false
    panel:rebuildCategories()
    panel:rebuildTree()
    panel:refreshNav()
    panel.contentState = "syncing"
    panel.richText:setVisible(false)
    panel:setVisible(false)

    if NBFloatButton and NBFloatButton.ensureInstance then
        NBFloatButton.ensureInstance()
    end

    local snapshot = Client.getSnapshot()
    if snapshot then
        handleContentReady(snapshot)
    end
end

function NBPanel.onTick()
    local session = NBPanel.session
    -- 圖片是漸進同步的：某張圖寫檔完成後要把目前這頁重畫一次，否則玩家會一直停在 [替代文字] 占位。
    local readyVersion = ImageCache.getReadyVersion()
    if readyVersion ~= session.imageReadyVersion then
        session.imageReadyVersion = readyVersion
        local panel = NBPanel.instance
        if panel and panel.selectedFileId then
            panel:renderSelected(false)
        end
    end

    if not session.waiting or session.contentReceived or session.startedAtMs == 0 then
        return
    end
    if getTimestampMs() - session.startedAtMs < POPUP_WAIT_MS then
        return
    end

    session.waiting = false
    session.timedOut = true
    local panel = NBPanel.instance
    if panel and not panel.snapshot then
        panel.contentState = "timeout"
        panel.richText:setVisible(false)
    end
end

function NBPanel.onContentReady(snapshot)
    handleContentReady(snapshot)
end

function NBPanel.onUnreadChanged(unreadIds)
    local panel = NBPanel.instance
    if panel then
        panel.unreadIds = unreadIds
        -- 未讀集合是 NBClient 算的；面板這端只要把已建好的列重新問一次紅點。
        panel:refreshTreeUnread()
        panel:refreshNav()
    end
end

if not NBPanel._eventsInstalled then
    Events.OnGameStart.Add(NBPanel.onGameStart)
    Events.OnTick.Add(NBPanel.onTick)
    Events[Client.CONTENT_READY_EVENT].Add(NBPanel.onContentReady)
    Events[Client.UNREAD_CHANGED_EVENT].Add(NBPanel.onUnreadChanged)
    Events[Client.LANGUAGE_STATUS_EVENT].Add(onLanguageStatus)
    Events[Client.EXAMPLES_STATUS_EVENT].Add(NBPanel.onExamplesStatus)
    Events[ImageCache.STATUS_EVENT].Add(onImageStatus)
    NBPanel._eventsInstalled = true
end

return NBPanel
