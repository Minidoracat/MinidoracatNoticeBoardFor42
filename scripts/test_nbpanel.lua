-- NBPanel 的圖片預檢，跑在**原版 ISRichTextPanel.lua 之上**。
--
-- 為什麼要有這一支：test_mdparser.lua 只載 shared/ 的純模組，NBPanel.lua 一行都沒被載入過，
-- 所以「預檢兩圈到底有沒有呼叫夾限／護欄」完全沒有防線——把守衛加回第一圈、或把第二圈的
-- `else` 改回 `elseif requestedWidth ~= nil then`，整份 test_mdparser.lua 仍然全綠。
-- 這裡直接 dofile 原版引擎與 NBPanel.lua 本體，用真的 paginate/processCommand 驗結果，
-- 不移植、不重寫 paginate／processCommand（模擬器與實作一起錯的話兩邊都看不出來）。
-- **唯一的例外是 colorOf**：它手寫了 render() 的整行套色與顏色延續（:610-621），
-- 因為 render 要真的畫。改它等於改守門員，動之前先對照引擎那幾行。
--
-- 用法（在 repo 根目錄）：lua scripts/test_nbpanel.lua
-- 找不到遊戲本體時直接跳過（退出碼 0）：這支測試依賴 PZ 安裝，不是每台機器都有。
-- 退出碼 0 代表「沒跑」與「跑過且全過」看起來一樣，所以閘門那端（scripts/verify_local.py）
-- 認輸出開頭的 SKIP 字樣，把它列成 SKIP 而不是 PASS。
-- 遊戲裝在別處時用 PZ_LUA 指到 <遊戲>/media/lua。

local MEDIA_LUA = "MOD/MinidoracatNoticeBoardFor42/Contents/mods/"
    .. "MinidoracatNoticeBoardFor42/42/media/lua/"
local VANILLA_LUA = os.getenv("PZ_LUA")
    or "D:/SteamLibrary/steamapps/common/ProjectZomboid/media/lua"
local ENGINE_FILE = VANILLA_LUA .. "/client/ISUI/ISRichTextPanel.lua"
local LISTBOX_FILE = VANILLA_LUA .. "/client/ISUI/ISScrollingListBox.lua"

local probe = io.open(ENGINE_FILE, "r")
if not probe then
    print("SKIP test_nbpanel: engine source not found at " .. ENGINE_FILE)
    print("     (set PZ_LUA=<ProjectZomboid>/media/lua to run it)")
    os.exit(0)
end
probe:close()

package.path = MEDIA_LUA .. "shared/?.lua;" .. package.path

local assertionCount = 0

local function check(condition, message)
    assertionCount = assertionCount + 1
    assert(condition, message)
end

local function checkEqual(actual, expected, message)
    assertionCount = assertionCount + 1
    assert(
        actual == expected,
        (message or "values differ")
            .. "\nexpected: " .. tostring(expected)
            .. "\nactual:   " .. tostring(actual)
    )
end

local function contains(text, fragment)
    return string.find(text, fragment, 1, true) ~= nil
end

-- tag 之間的空白數量不是規格（規格是「至少一個」，見 MDParser 檔頭）；
-- 比對整串產出時把空白收斂掉，才不會被無關的排版差異卡住。
local function norm(text)
    text = string.gsub(tostring(text), "%s+", " ")
    text = string.gsub(text, "^%s+", "")
    return string.gsub(text, "%s+$", "")
end

local function checkNormEqual(actual, expected, message)
    return checkEqual(norm(actual), norm(expected), message)
end

-- ---------------------------------------------------------------------------
-- PZ 全域 stub。只補到「原版 ISRichTextPanel 與 NBPanel 載得起來、跑得動預檢」為止。
-- ---------------------------------------------------------------------------
local realRequire = require
_G.require = function() return nil end

function _G.string.trim(text)
    return (string.gsub(string.gsub(text, "^%s+", ""), "%s+$", ""))
end
function _G.string.contains(text, fragment)
    return string.find(text, fragment, 1, true) ~= nil
end
-- Java 端 StringLib.split（StringLib.java:1401-1412）就是 Java 的 String.split(regex)：
--   * 分隔符是 **regex**——本專案所有呼叫點都是 "," / "<LINE>"（無 metachar），
--     所以這裡用字面比對就夠；哪天出現 metachar 分隔符，這個 stub 會比引擎寬容。
--   * **尾端空欄會被丟掉**（limit=0）。所以 "IMAGE:a.png,0," 在引擎是 vs[3]=nil ->
--     string.trim(nil) 拋錯 -> 整份公告變錯誤占位；stub 若保留尾端空欄就會給假綠燈
--     （這正是 NBCore.parseImageTagArguments 要求逗號參數只能 0 或 2 個的理由）。
function _G.string.split(text, separator)
    local first = string.find(text, separator, 1, true)
    if not first then
        -- Java 的快速路徑：一個分隔符都沒有時原樣回傳整串
        return { text }
    end
    local parts = {}
    local position = 1
    while true do
        local from, to = string.find(text, separator, position, true)
        if not from then
            parts[#parts + 1] = string.sub(text, position)
            break
        end
        parts[#parts + 1] = string.sub(text, position, from - 1)
        position = to + 1
    end
    while #parts > 0 and parts[#parts] == "" do
        parts[#parts] = nil
    end
    return parts
end

_G.UIFont = { NewSmall = "NewSmall", Small = "Small", Medium = "Medium",
    Large = "Large", Intro = "Intro", Cred1 = "Cred1", Cred2 = "Cred2" }

-- 字型量測是假的（每字 8px、行高 18px）：像素換行點與實機不同，所以本檔只斷言
-- 顏色與圖片尺寸，不斷言「一列排幾張圖」這種需要真實字寬的結論。
local CHAR_WIDTH = 8
local LINE_HEIGHT = 18
local SCREEN_WIDTH = 1920
local SCREEN_HEIGHT = 1080
_G.getTextManager = function()
    return {
        MeasureStringX = function(_, _, text) return string.len(text or "") * CHAR_WIDTH end,
        getFontFromEnum = function() return { getLineHeight = function() return LINE_HEIGHT end } end,
        getFontHeight = function() return LINE_HEIGHT end,
    }
end

local function colorStub(r, g, b)
    return { getR = function() return r end, getG = function() return g end,
        getB = function() return b end }
end
_G.getCore = function()
    return {
        getGoodHighlitedColor = function() return colorStub(0.1, 0.9, 0.1) end,
        getBadHighlitedColor = function() return colorStub(0.9, 0.1, 0.1) end,
        getKey = function() return 1 end,
        -- 原版 ISLayoutManager 每個函式開頭都問是不是 Tutorial（是就早退，連 ini 都不讀）：
        -- 42.21 以前比 getGameMode() == "Tutorial"，42.22 起改呼叫 isTutorial()。
        -- 兩個都回「不是」才驗得到真正的讀寫路徑。
        getGameMode = function() return "Sandbox" end,
        isTutorial = function() return false end,
        getScreenWidth = function() return SCREEN_WIDTH end,
        getScreenHeight = function() return SCREEN_HEIGHT end,
        getOptionDoVideoEffects = function() return false end,
    }
end
_G.Core = { getInstance = function()
    return { getOptionDoVideoEffects = function() return false end }
end }
_G.getKeyName = function() return "K" end
_G.getMouseX = function() return 0 end
_G.getMouseY = function() return 0 end

local TEXTURE_SIZES = {}
_G.getTexture = function(path)
    local size = TEXTURE_SIZES[path]
    if not size then
        return nil
    end
    -- path 只給測試用：圖示是「一堆長得一樣的白色貼圖」，繪製呼叫裡沒有它就分不出
    -- 畫的是 chevron 還是 folder。引擎的 Texture 沒有這個欄位，實作端不得依賴它。
    return {
        path = path,
        getWidth = function() return size[1] end,
        getHeight = function() return size[2] end,
    }
end
_G.Joypad = { Texture = { fromCommand = function() return nil end } }
_G.getVideo = function() return nil end

local Base = {}
Base.__index = Base
local derivedClasses = {}
function Base:derive(name)
    local class = setmetatable({}, self)
    self.__index = self
    class.Type = name
    -- NBLinkRichTextPanel 是 NBPanel.lua 的區域變數，外面拿不到；在這裡側錄，
    -- 才驗得到它的 processCommand 覆寫（NBCACHE_ 替身換回絕對路徑那一段）。
    derivedClasses[name] = class
    return class
end
function Base:new(x, y, width, height)
    local instance = setmetatable({}, self)
    self.__index = self
    instance.x, instance.y = x, y
    instance.width, instance.height = width, height
    return instance
end
function Base:initialise() end
function Base:createChildren() end
function Base:setHeight(height) self.height = height end
-- 父層改寬時就地重排子層：只錨右的子層與右緣保持固定距離（原生在 Java 端做，
-- UIElement.resizeChildren）。這件事不能留成 no-op：工具列的動態 minimumWidth 會在
-- createChildren 當下把面板夾寬，右側按鈕的 x 若不跟著走，「左右兩組不得重疊」
-- 這類斷言就變成拿脫節的座標在比，永遠是綠的。
function Base:setWidth(width)
    local delta = width - (self.width or width)
    self.width = width
    local children = self.children
    if delta == 0 or children == nil then
        return
    end
    local index
    for index = 1, #children do
        local child = children[index]
        if child.anchorRight and not child.anchorLeft then
            child:setX(child:getX() + delta)
        end
    end
end
function Base:setScrollHeight(height) self.scrollHeight = height end
function Base:getScrollHeight() return self.scrollHeight or 0 end
function Base:noBackground() self.background = false end
-- 真實 listbox 是否需要 vscroll 的最小行為：有 vscroll 且 scrollHeight 超過 viewport。
function Base:isVScrollBarVisible()
    return self.vscroll ~= nil and self:getScrollHeight() > self.height
end
function Base:getYScroll() return 0 end
function Base:getXScroll() return 0 end
function Base:setYScroll() end
function Base:getHeight() return self.height end
function Base:getWidth() return self.width end
function Base:getX() return self.x end
function Base:setX(x) self.x = x end
function Base:setY(y) self.y = y end
function Base:getY() return self.y end
-- 頂層視窗（NBPanel／NBFloatButton／NBToast 都直接掛在 UIManager 上）：絕對座標 = 自身座標
function Base:getAbsoluteX() return self.x end
function Base:getAbsoluteY() return self.y end
function Base:getMouseX() return 0 end
function Base:getMouseY() return 0 end
function Base:isMouseOver() return false end
function Base:getIsVisible() return true end
function Base:addChild(child)
    if child == nil then
        return
    end
    self.children = self.children or {}
    self.children[#self.children + 1] = child
end
function Base:addScrollBars() end
function Base:setAnchorsTBLR(top, bottom, left, right)
    self.anchorTop, self.anchorBottom = top, bottom
    self.anchorLeft, self.anchorRight = left, right
end
function Base:setFont() end
function Base:setStencilRect() end
function Base:clearStencilRect() end
function Base:repaintStencilRect() end
function Base:drawText() end
function Base:drawTextCentre() end
function Base:drawTextRight() end
function Base:drawTextureScaled() end
function Base:recalcSize() end
function Base:drawRect() end
function Base:drawRectBorder() end
function Base:setVisible() end
function Base:updateScrollbars() end
-- 框架 widget（FloatButton/Toast）所需的最小補充面
function Base:setCapture(v) self.captured = v end
function Base:bringToTop() end
function Base:setWantKeyEvents(want) self.wantKeyEvents = want end
function Base:addToUIManager()
    if self._nativeAlwaysOnTop == nil then self._nativeAlwaysOnTop = false end
end
function Base:setAlwaysOnTop(value)
    if self._nativeAlwaysOnTop ~= nil then self._nativeAlwaysOnTop = value end
end
function Base:removeFromUIManager() end
_G.ISPanel = Base
_G.ISBaseObject = Base
_G.ISUIElement = Base
function Base:render() end
function Base:prerender() end
function Base:update() end
-- ISScrollingListBox 與 ISRichTextPanel 同樣**載原版**（不移植、不重寫）：文件樹側欄的
-- addItem／clear／rowAt／ensureVisible／捲動高度全部靠它，自己寫一份模擬器等於讓模擬器
-- 與實作一起錯時兩邊都看不出來。它 derive 自 ISPanelJoypad，本 harness 把那一層當 Base。
_G.ISPanelJoypad = Base:derive("ISPanelJoypad")

dofile(ENGINE_FILE)
dofile(LISTBOX_FILE)

local NBCore = realRequire "NoticeBoard/NBCore"
_G.NBCore = NBCore
_G.NBImage = realRequire "NoticeBoard/NBImage"
local MDParser = realRequire "NoticeBoard/MDParser"
_G.MDParser = MDParser

-- NBImageCache：只 stub 出預檢與 processCommand 覆寫會碰到的三個面。
local CACHE_HASH_OF_PATH = {}
local CACHE_PATH_OF_HASH = {}
_G.NBImageCache = {
    TOKEN_PREFIX = "NBCACHE_",
    STATUS_EVENT = "e4",
    hashForPath = function(path) return CACHE_HASH_OF_PATH[path] end,
    pathForHash = function(hash) return CACHE_PATH_OF_HASH[hash] end,
}
local UNREAD_IDS = {}
local READ_MARKS = {}
-- 側欄收合偏好：harness 端當成一顆可讀寫的記憶體格子（真模組寫 settings.ini）。
local SIDEBAR_PREFERENCE = { value = nil, writes = 0, allow = true }
-- 分類收合偏好。remember=false（預設）＝讀不到任何紀錄：既有測試各自開新面板，都假設分類
-- 一開始是展開的；驗「下次進場還是收合」的那一段才打開它。
local COLLAPSED_PREFERENCE = { keys = {}, writes = {}, remember = false }
-- 起點是「明選原提示音」的玩家；真正的預設（自動）屬於 NBClient，由 test_mdparser.lua 驗。
local VOICE_PREFERENCE = { value = "chime" }
-- 範例重建請求：harness 端記次數與**選到的語系**，並可切成「送不出去」，
-- 驗面板的兩條送出 toast 分支與「選單選了哪個語系就送哪個」。
local EXAMPLE_REQUESTS = { count = 0, allow = true, langs = {} }
_G.NBClient = { CONTENT_READY_EVENT = "e1", UNREAD_CHANGED_EVENT = "e2",
    LANGUAGE_STATUS_EVENT = "e3",
    isUnread = function(fileId) return UNREAD_IDS[fileId] == true end,
    markRead = function(fileId)
        READ_MARKS[#READ_MARKS + 1] = fileId
        UNREAD_IDS[fileId] = nil
        return true
    end,
    getVoiceLanguagePreference = function() return VOICE_PREFERENCE.value end,
    setVoiceLanguagePreference = function(value)
        VOICE_PREFERENCE.value = value
        return true
    end,
    getSidebarCollapsedPreference = function() return SIDEBAR_PREFERENCE.value end,
    setSidebarCollapsedPreference = function(collapsed)
        SIDEBAR_PREFERENCE.writes = SIDEBAR_PREFERENCE.writes + 1
        if not SIDEBAR_PREFERENCE.allow then
            return false
        end
        SIDEBAR_PREFERENCE.value = collapsed
        return true
    end,
    getUnreadIds = function() return {} end,
    getUnreadCount = function()
        local count = 0
        for _ in pairs(UNREAD_IDS) do count = count + 1 end
        return count
    end,
    -- writes 記每次呼叫的 (keys, collapsed)。
    isCategoryCollapsed = function(key)
        return COLLAPSED_PREFERENCE.remember and COLLAPSED_PREFERENCE.keys[key] == true
    end,
    setCategoriesCollapsed = function(keys, collapsed)
        COLLAPSED_PREFERENCE.writes[#COLLAPSED_PREFERENCE.writes + 1] =
            { keys = table.concat(keys, "|"), collapsed = collapsed }
        for index = 1, #keys do
            COLLAPSED_PREFERENCE.keys[keys[index]] = collapsed or nil
        end
        return true
    end,
    EXAMPLES_STATUS_EVENT = "e5",
    requestExamplePack = function(language)
        EXAMPLE_REQUESTS.count = EXAMPLE_REQUESTS.count + 1
        EXAMPLE_REQUESTS.langs[#EXAMPLE_REQUESTS.langs + 1] = language
        return EXAMPLE_REQUESTS.allow
    end }
_G.NBToast = { show = function() end }
-- 玩家端音效設定（真模組會去讀 PZAPI.ModOptions／ModOptions.ini，harness 沒有那一套）。
-- 音量預設 1 = 滿音量，這樣「不呼叫 setVolume」是可斷言的行為；下面音效那段會改它。
local SOUND_VOLUME = { value = 1, saves = 0 }
-- 語音聲音：allow=false 模擬 ModOptions.ini 寫入失敗（真模組仍保留本場的即時值）。
local VOICE_ACTOR = { value = "stacy", saves = 0, allow = true }
_G.NBOptions = {
    VOICE_ACTORS = { "stacy", "yui", "classic" },
    soundVolume = function() return SOUND_VOLUME.value end,
    volumePercent = function() return SOUND_VOLUME.value * 100 end,
    setVolumePercent = function(value, persist)
        SOUND_VOLUME.value = value / 100
        if persist then SOUND_VOLUME.saves = SOUND_VOLUME.saves + 1 end
        return true
    end,
    voiceActor = function() return VOICE_ACTOR.value end,
    soundEnabled = function() return true end,
    -- 入口顯示選項預設開；入口那段測試會換掉它模擬玩家關掉
    showButton = function() return true end,
    setVoiceActor = function(actor)
        VOICE_ACTOR.value = actor
        VOICE_ACTOR.saves = VOICE_ACTOR.saves + 1
        return VOICE_ACTOR.allow
    end,
}
_G.ISCollapsableWindowJoypad = Base:derive("ISCollapsableWindowJoypad")
-- 版面常數（原生公式 ISCollapsableWindow.lua:298-303 代入本 harness 的假字高 18）：
-- titleBarHeight = max(16, 18+1) = 19；resizeWidgetHeight = (18+6)/2 + 2 = 14。
-- 下方版面測試的期望值就是用這兩個數字手算出來的字面值。
function ISCollapsableWindowJoypad:titleBarHeight() return 19 end
function ISCollapsableWindowJoypad:resizeWidgetHeight() return 14 end
-- ISButton 的建構參數比 Base:new 多三個（title／target／onclick）。工具列按鈕的
-- 「標題取自哪個翻譯鍵、按下去呼叫誰」是可觀察契約：Base:new 把它們丟掉的話，
-- 把某顆按鈕接到錯的 callback（貼上時很容易發生）測試完全看不出來。
_G.ISButton = Base:derive("ISButton")
function ISButton:new(x, y, width, height, title, target, onclick)
    local instance = Base.new(self, x, y, width, height)
    instance.title = title
    instance.target = target
    instance.onclick = onclick
    return instance
end
function ISButton:setTooltip(tooltip) self.tooltip = tooltip end
function ISButton:setTitle(title) self.title = title end
function ISButton:setEnable(enabled) self.enable = enabled end
function ISButton:setJoypadButton(texture) self.isJoypad, self.joypadTexture = true, texture end
function ISButton:clearJoypadButton() self.isJoypad, self.joypadTexture = false, nil end
-- 鍵盤 Enter／手把 A 走的入口（ISButton.lua:70-79）：停用的按鈕不動
function ISButton:forceClick()
    if self.enable == false then return end
    self.onclick(self.target, self)
end
-- 原生輸入框（側欄搜尋列）。引擎端的 UITextBox2 不在 harness 裡：只留面板用得到的面，
-- 文字、焦點、可見度記在實例上給測試讀寫。面板靠每幀比對 getInternalText 接手文字變化
-- （NBPanel:pollSearchText），所以 setText 不必模擬任何回呼。
_G.ISTextEntryBox = Base:derive("ISTextEntryBox")
function ISTextEntryBox:new(title, x, y, width, height)
    local instance = Base.new(self, x, y, width, height)
    instance.internalText = title or ""
    instance.focused = false
    instance.visible = true
    return instance
end
function ISTextEntryBox:instantiate() end
function ISTextEntryBox:setClearButton(value) self.clearButton = value end
function ISTextEntryBox:setPlaceholderText(text) self.placeholderText = text end
function ISTextEntryBox:setTooltip(text) self.tooltip = text end
function ISTextEntryBox:getInternalText() return self.internalText end
function ISTextEntryBox:setText(text) self.internalText = text or "" end
function ISTextEntryBox:focus() self.focused = true end
function ISTextEntryBox:unfocus() self.focused = false end
function ISTextEntryBox:isFocused() return self.focused end
function ISTextEntryBox:setVisible(visible) self.visible = visible end
-- 原生 context menu。語系選單與重建範例選單都靠它，而「按下按鈕之後開出哪些選項、
-- 選項接到誰、帶什麼參數」是那兩顆按鈕唯一的可觀察契約：ISContextMenu.get 在原生端
-- 是可以回 nil 的（沒有這位玩家的 UI），所以 allow=false 那條路徑也必須驗。
local CONTEXT_MENUS = { list = {}, allow = true }
_G.ISContextMenu = Base:derive("ISContextMenu")
local function newContextMenu(playerIndex, x, y)
    local menu = { playerIndex = playerIndex, x = x, y = y, options = {} }
    menu.addOption = function(_, title, target, callback, param)
        local option = {
            title = title,
            target = target,
            callback = callback,
            param = param,
        }
        menu.options[#menu.options + 1] = option
        return option
    end
    menu.setOptionChecked = function(_, option, checked)
        option.checked = checked
    end
    -- 原生 addSubMenu 只在入口記下子選單編號（ISContextMenu.lua:1075-1077）；harness 直接掛表
    menu.addSubMenu = function(_, option, subMenu)
        option.subMenu = subMenu
    end
    -- 鍵盤／手把操作選單（NBPanel 的 menuFocusKey 借用原版的手把方法）。原版 closeAll 在手把玩家身上
    -- 把焦點還給 origin（ISContextMenu.lua:264-290）；A 執行 mouseOver 那一項（:242-260）
    menu.visible = true
    menu.getIsVisible = function(self) return self.visible end
    menu.closeAll = function(self)
        self.visible = false
        local joypadData = rawget(_G, "getJoypadData")
        if joypadData and joypadData(self.playerIndex) then
            setJoypadFocus(self.playerIndex, self.origin)
        end
    end
    menu.onJoypadDirDown = function(self) self.mouseOver = (self.mouseOver or 0) + 1 end
    menu.onJoypadDirUp = function(self) self.mouseOver = (self.mouseOver or 0) - 1 end
    menu.onJoypadDown = function(self)
        local option = self.options[self.mouseOver]
        self:closeAll()
        if option and option.callback then
            option.callback(option.target, option.param)
        end
    end
    return menu
end
function ISContextMenu.get(playerIndex, x, y)
    if not CONTEXT_MENUS.allow then
        return nil
    end
    local menu = newContextMenu(playerIndex, x, y)
    CONTEXT_MENUS.list[#CONTEXT_MENUS.list + 1] = menu
    return menu
end
-- 子選單不是新開的選單：不進 CONTEXT_MENUS.list（原生也是同一個 context 的 subInstance，:1199-1223）
function ISContextMenu:getNew(parent)
    local subMenu = newContextMenu(parent.playerIndex, 0, 0)
    subMenu.parent = parent
    return subMenu
end
_G.Events = setmetatable({}, { __index = function(events, key)
    -- handlers 只給測試用：「面板把哪個函式掛到哪個事件上」是按鈕按下去之後有沒有人接的
    -- 唯一契約，Add 什麼都不記就驗不到漏註冊（事件本身在 harness 裡不會真的觸發）。
    local event = { handlers = {} }
    event.Add = function(handler)
        event.handlers[#event.handlers + 1] = handler
    end
    event.Remove = function(handler)
        local index
        for index = 1, #event.handlers do
            if event.handlers[index] == handler then
                table.remove(event.handlers, index)
                return
            end
        end
    end
    rawset(events, key, event)
    return event
end })

-- ISLayoutManager 走**原版**，不 stub RegisterWindow：舊版把 RestoreLayout/SaveLayout
-- 掛在框架實例上，而原版呼叫的是 funcs.X(target, name, layout)
-- （ISLayoutManager.lua:99-113）——掛錯位置的回呼永遠不會被呼叫，浮鈕位置每次開遊戲
-- 都跳回預設；stub 掉 RegisterWindow 的測試對這種錯是全綠的。
-- layout.ini 用一顆記憶體字串頂替 getFileReader/getFileWriter：序列化格式本身也一起
-- 驗到（往返真的經過文字），而且絕不碰玩家真正的設定檔。
local LAYOUT_INI = { text = "" }
_G.getFileReader = function(name)
    if name ~= "layout.ini" then
        return nil
    end
    local text = LAYOUT_INI.text
    if text ~= "" and text:sub(-1) ~= "\n" then
        text = text .. "\n"
    end
    return {
        readLine = string.gmatch(text, "(.-)\r?\n"),
        close = function() end,
    }
end
_G.getFileWriter = function(name, _, append)
    if name ~= "layout.ini" then
        return nil
    end
    if not append then
        LAYOUT_INI.text = ""
    end
    return {
        write = function(_, text) LAYOUT_INI.text = LAYOUT_INI.text .. text end,
        close = function() end,
    }
end
_G.luautils = { stringStarts = function(text, prefix)
    return string.sub(text, 1, string.len(prefix)) == prefix
end }
-- 執行所選 42.23 原版 Lua；只有引擎提供的 Java 檔案物件由記憶體實作。
local function gameFile(name)
    local read, write = getFileReader, getFileWriter
    return {
        writer = function() return write(name, true, false) end,
        lines = function()
            local input = read(name, false)
            local lines = {}
            for line in function() return input:readLine() end do lines[#lines + 1] = line end
            input:close()
            function lines:size() return #self end
            function lines:get(i) return self[i + 1] end
            return lines
        end,
    }
end
_G.iter = ipairs
_G.GameFile = { LAYOUT = gameFile("layout.ini") }
dofile(VANILLA_LUA .. "/client/ISUI/ISLayoutManager.lua")
do
    -- Model visible toolbar labels, not long translation keys that inflate minimumWidth.
    local toolbarLabels = {
        IGUI_MinidoracatNB_ResetSize = "Reset size",
        IGUI_MinidoracatNB_Language = "Language",
        IGUI_MinidoracatNB_Settings = "Settings",
        IGUI_MinidoracatNB_Admin = "Server admin",
        IGUI_MinidoracatNB_Sidebar = "Contents",
        IGUI_MinidoracatNB_ExpandAll = "Expand all",
        IGUI_MinidoracatNB_CollapseAll = "Collapse all",
        IGUI_MinidoracatNB_SearchLabel = "Search",
    }
    _G.getText = function(key) return toolbarLabels[key] or "[" .. tostring(key) .. "]" end
end
_G.getTimestampMs = function() return 0 end
_G.getSpecificPlayer = function() return nil end
_G.getAccessLevel = function() return "None" end
_G.Clipboard = { setClipboard = function() end }
_G.openUrl = function() end
_G.getFileSeparator = function() return "/" end
_G.Translator = { getLanguage = function() return { name = function() return "EN" end } end }
_G.SandboxVars = {}
_G.writeLog = function() end

-- 皮膚：先載家族框架（MinidoracatUIFor42 的 V1.lua，繪製核心所在），再載 NBSkin
-- （現為框架 thin adapter）。框架 repo 預設在本 repo 同層（家族慣例，同反編譯快照），
-- 放別處用 MUI_LUA 指到 V1.lua。harness 沒有 NinePatchTexture 全域＝驗「引擎沒有
-- 9-slice／dedicated」的退回路徑；有貼圖的路徑在下方用 stub 另外驗。
local MUI_V1 = os.getenv("MUI_LUA")
    or "../MinidoracatUIFor42/MOD/MinidoracatUIFor42/Contents/mods/MinidoracatUIFor42/42/media/lua/client/MinidoracatUI/V1.lua"
do
    -- 缺框架 repo＝前置條件不滿足，走既有 SKIP 紀律（同上方引擎源檢查）——
    -- 不是 FAIL：單 repo clone／CI 沒 checkout 框架時要能誠實跳過而非 traceback。
    local fh = io.open(MUI_V1, "rb")
    if not fh then
        print("SKIP test_nbpanel: framework V1.lua not found at " .. MUI_V1)
        print("     (clone MinidoracatUIFor42 beside this repo, or set MUI_LUA=<path to V1.lua>)")
        os.exit(0)
    end
    fh:close()
end
dofile(MUI_V1)
check(MinidoracatUI ~= nil and MinidoracatUI.v1 ~= nil, "框架 facade 已發布（NBSkin 靠它綁定）")
dofile(MEDIA_LUA .. "client/NoticeBoard/NBSkin.lua")
dofile(MEDIA_LUA .. "client/NoticeBoard/NBPanel.lua")

local NBLinkRichTextPanel = derivedClasses["NBLinkRichTextPanel"]
check(NBLinkRichTextPanel ~= nil, "沒有側錄到 NBLinkRichTextPanel（NBPanel.lua 結構變了？）")

-- 事件註冊必須在**第一次**載入之後立刻驗：下面的圖示段會為了重算 Icons 綁定再 dofile
-- 一次 NBPanel.lua，那會把 NBPanel.onExamplesStatus 換成新的 closure，而註冊表裡留著的
-- 是第一次載入的那一個（_eventsInstalled 讓註冊只跑一次），比對就會誤判成沒註冊。
;(function()
    local function registeredOn(eventName, handler)
        local handlers = Events[eventName].handlers
        local index
        for index = 1, #handlers do
            if handlers[index] == handler then
                return true
            end
        end
        return false
    end
    check(registeredOn(NBClient.EXAMPLES_STATUS_EVENT, NBPanel.onExamplesStatus),
        "面板必須把 onExamplesStatus 掛上 NBClient.EXAMPLES_STATUS_EVENT，"
            .. "否則 server 的範例包結果永遠沒人接")
    check(registeredOn(NBClient.CONTENT_READY_EVENT, NBPanel.onContentReady),
        "前提檢查：既有的內容就緒事件也必須在同一份註冊表裡（證明比對方式有效）")
end)()

-- ---------------------------------------------------------------------------
-- 測試用具
-- ---------------------------------------------------------------------------
local PANEL_WIDTH = 600
local PANEL_HEIGHT = 400
-- imageFitSize 的上限：寬 = width - marginLeft - marginRight - 12、高 = height * 3
local MAX_IMAGE_WIDTH = PANEL_WIDTH - 20 - 10 - 12
local MAX_IMAGE_HEIGHT = PANEL_HEIGHT * 3

local function newRichText()
    local panel = NBLinkRichTextPanel:new(0, 0, PANEL_WIDTH, PANEL_HEIGHT, nil)
    panel:initialise()
    panel.marginLeft, panel.marginTop = 20, 10
    panel.marginRight, panel.marginBottom = 10, 10
    panel.maxLines = 0
    panel.defaultFont = UIFont.NewSmall
    panel.autosetheight = false
    panel.text = ""
    return panel
end

-- 真的跑 NBPanel:preflightImages（兩圈都跑），回傳交給引擎的 richText
local function preflight(markdown)
    local richText = newRichText()
    local owner = setmetatable({ richText = richText }, { __index = NBPanel })
    return owner:preflightImages(MDParser.parse(markdown)), richText
end

-- 真的跑 paginate（含 NBLinkRichTextPanel 的 processCommand 覆寫）
local function paginate(text)
    local panel = newRichText()
    panel.text = text
    local ok, pageError = panel:paginate()
    check(ok, "paginate 拋錯（整份公告會變成錯誤占位）：" .. tostring(pageError))
    return panel
end

-- ---------------------------------------------------------------------------
-- 純圖片行必須進得了捲動範圍。
-- 引擎的 paginate 只在「這一行有非空文字」時才把 lineImageHeight 累進 y
-- （ISRichTextPanel.lua:554-560），`![圖](路徑)` 自己一行時該行文字是空字串，整張圖的高度
-- 因此被丟棄、setScrollHeight 不含圖片 -> 圖比內容區高時完全捲不動，圖下面的公告看不到。
-- 這一段先端到端證明「引擎真的漏算」（否則修正就是無效的加工），再驗補算的算式。
-- ---------------------------------------------------------------------------
;(function()
    TEXTURE_SIZES["media/textures/pack/scroll_big.png"] = { 200, 1200 }

    local scrolls = {}
    local panel = newRichText()
    panel.getScrollHeight = function() return 0 end
    panel.setScrollHeight = function(_, h) scrolls[#scrolls + 1] = h end
    panel.text = " <IMAGECENTRE:media/textures/pack/scroll_big.png> "
    local ok = panel:paginate()
    check(ok, "純圖片內容不得讓 paginate 失敗")

    -- 引擎自己算的那一次（marginTop + y + marginBottom）不含圖高；我們補的那一次才含。
    check(#scrolls >= 2,
        "paginate 應先由引擎設一次捲動高度，再由 extendScrollHeightToContent 補一次")
    local engineHeight = scrolls[1]
    local finalHeight = scrolls[#scrolls]
    check(engineHeight < 1200,
        "前提檢查：引擎算的捲動高度本來就不含圖片高度（實際 " .. tostring(engineHeight) .. "）")
    check(finalHeight >= 1200,
        "補算後的捲動高度必須蓋過圖片底部（實際 " .. tostring(finalHeight) .. "）")

    -- **markdown 的 ![]() 走的是 <IMAGE:> 不是 <IMAGECENTRE:>**（MDParser 的註解：
    -- ![]() 是靠左的行內元素，故不用會強制置中的 IMAGECENTRE），而兩者在引擎裡是不同分支、
    -- 高度與 imageY 的算法都不同（ISRichTextPanel.lua:155-175 vs :320-336），
    -- 且 <IMAGE:> 的 imageY 還被 NBLinkRichTextPanel:processCommand 拉回該行頂端。
    -- 使用者實際踩到的就是這條路徑，所以要獨立驗一次端到端。
    TEXTURE_SIZES["media/textures/pack/scroll_md.png"] = { 200, 1500 }
    local mdScrolls = {}
    local mdPanel = newRichText()
    mdPanel.getScrollHeight = function() return 0 end
    mdPanel.setScrollHeight = function(_, h) mdScrolls[#mdScrolls + 1] = h end
    mdPanel.text = preflight("![大圖](media/textures/pack/scroll_md.png)")
    check(mdPanel:paginate(), "markdown 圖片內容不得讓 paginate 失敗")
    check(string.find(mdPanel.text, "<IMAGE:", 1, true) ~= nil,
        "前提：markdown ![]() 產生的是 <IMAGE:>（不是 IMAGECENTRE）")
    local mdBottom = (mdPanel.imageY[1] or 0) + (mdPanel.imageH[1] or 0)
    check(mdBottom > 0, "圖片底部必須算得出來（imageY 已被 processCommand 拉回行頂）")
    check(mdScrolls[1] < mdBottom,
        "前提檢查：<IMAGE:> 分支的引擎捲動高度同樣不含圖片（實際 "
            .. tostring(mdScrolls[1]) .. " < " .. tostring(mdBottom) .. "）")
    check(mdScrolls[#mdScrolls] >= mdBottom,
        "補算後必須蓋過 markdown 圖片的底部（實際 " .. tostring(mdScrolls[#mdScrolls]) .. "）")

    -- 算式：max(imageY + imageH) + 上下 margin。imageY 為負（圖比行高時 :172 的
    -- (lineHeight-lineImageHeight)/2 是負值）也要算得對。
    scrolls = {}
    panel.images = { "tex" }
    panel.imageY = { -100 }
    panel.imageH = { 900 }
    panel.marginTop, panel.marginBottom = 10, 5
    panel:extendScrollHeightToContent()
    checkEqual(scrolls[1], 815, "捲動高度 = (imageY + imageH) + marginTop + marginBottom")

    -- 只加不減：引擎算的已經夠高（文字比圖長）就不要覆蓋掉
    scrolls = {}
    panel.getScrollHeight = function() return 5000 end
    panel:extendScrollHeightToContent()
    checkEqual(#scrolls, 0, "引擎算的已經夠高時不得再設一次（文字比圖長的情形）")

    -- 沒有圖片、也沒有文字時完全不動作
    scrolls = {}
    panel.images = {}
    panel.getScrollHeight = function() return 0 end
    panel:extendScrollHeightToContent()
    checkEqual(#scrolls, 0, "沒有內容就不該碰捲動高度")
end)()

-- ---------------------------------------------------------------------------
-- 最後一行以上色行內元素收尾（richText 最後是 <POPRGB>）時，末行同樣不在引擎的捲動範圍內：
-- 引擎只在最後一個 chunk 有字時才加末行行高（ISRichTextPanel.lua:554-560），而 NBPanel 的
-- marginBottom 是 0，捲到底整行看不到（2026-10-09 Workshop 回報）。收尾格式不該改變捲動範圍。
-- ---------------------------------------------------------------------------
;(function()
    local function scrollHeights(markdown)
        local calls = {}
        local panel = newRichText()
        panel.setScrollHeight = function(self, height)
            calls[#calls + 1] = height
            self.scrollHeight = height
        end
        panel.text = preflight(markdown)
        check(panel:paginate(), "paginate 不得失敗：" .. markdown)
        return calls[1], panel:getScrollHeight()
    end
    local _, plainHeight = scrollHeights("first line\n\nthe last line ends plain")
    local engineHeight, boldHeight = scrollHeights("first line\n\nthe last line ends **bold**")
    check(engineHeight < plainHeight, "前提：粗體收尾時引擎自己算的捲動高度少了末行（"
        .. tostring(engineHeight) .. " < " .. tostring(plainHeight) .. "）")
    checkEqual(boldHeight, plainHeight, "粗體收尾的捲動高度必須和純文字收尾一樣（末行要捲得到）")
end)()

-- ---------------------------------------------------------------------------
-- 樣式邊界不得改變字的落點。引擎量 chunk 用 AngelCodeFont.getWidth：最後一個字元只算字形寬，
-- 其餘算 xadvance（AngelCodeFont.java:300-301）；command 開的新 chunk 接在這個寬度後面，
-- 邊界上的 NBSP 就只剩字形寬（2026-10-09 Workshop 回報粗體／斜體前面的空白只剩一半）。
-- 預設 stub（每字 8px）量不出差別，這裡換成照 getWidth 規則量寬的字型：每字 xadvance 8，
-- 最後一個字元只算字形寬（一般字 6、NBSP 2）。每個 chunk 的起點都必須等於前面所有字元的
-- xadvance 總和，也就是和整行連續排版時同一個位置。
-- ---------------------------------------------------------------------------
;(function()
    local ADVANCE = 8
    local realTextManager = _G.getTextManager
    _G.getTextManager = function()
        local manager = realTextManager()
        manager.MeasureStringX = function(_, _, text)
            local length = string.len(text or "")
            if length == 0 then
                return 0
            end
            local lastWidth = 6
            if string.sub(text, length) == MDParser.NBSP then
                lastWidth = 2
            end
            return (length - 1) * ADVANCE + lastWidth
        end
        return manager
    end
    local samples = {
        "alpha **beta** gamma",
        "**alpha** **beta** *gamma* [delta](https://a.example) end",
        "- list **bold** and `code` end",
    }
    for _, markdown in ipairs(samples) do
        local panel = paginate(preflight(markdown))
        local start, consumed = nil, 0
        local index
        for index = 1, #panel.lines do
            local text = panel.lines[index]
            if text ~= "" then
                start = start or panel.lineX[index]
                checkEqual(panel.lineX[index] - start, consumed * ADVANCE,
                    markdown .. "：chunk「" .. text .. "」的起點必須接在前面字元的 xadvance 之後")
                consumed = consumed + string.len(text)
            end
        end
    end
    _G.getTextManager = realTextManager
end)()

-- render 實際會用的顏色：整行套用、未被覆寫的行沿用前一行（ISRichTextPanel.lua:617-621）
local function colorOf(panel, fragment)
    local carried = nil
    local index
    for index = 1, #panel.lines do
        if panel.rgb[index] then
            carried = panel.rgb[index]
        end
        if panel.lines[index] and contains(panel.lines[index], fragment) then
            if not carried then
                return "nil"
            end
            return string.format("%s,%s,%s", tostring(carried.r), tostring(carried.g),
                tostring(carried.b))
        end
    end
    return "MISSING:" .. fragment
end

-- ---------------------------------------------------------------------------
-- D1：圖包 MOD 的貼圖（media/...）也走尺寸夾限。
-- 這幾條就是「把第一圈的 if image.width or image.height 守衛加回去」會紅的那幾條。
-- ---------------------------------------------------------------------------
TEXTURE_SIZES["media/textures/pack/huge.png"] = { 4000, 3000 }
TEXTURE_SIZES["media/textures/pack/small.png"] = { 100, 80 }
TEXTURE_SIZES["media/textures/pack/tall.png"] = { 100, 5000 }

local hugeExpectedHeight = math.floor(3000 * MAX_IMAGE_WIDTH / 4000)
checkNormEqual(
    preflight("![圖](media/textures/pack/huge.png)"),
    " <TEXT> <INDENT:0> <IMAGE:media/textures/pack/huge.png,"
        .. MAX_IMAGE_WIDTH .. "," .. hugeExpectedHeight .. "> ",
    "沒寫尺寸的 MOD 貼圖必須被夾限（第一圈的無條件夾限）"
)
checkNormEqual(
    preflight("![圖](media/textures/pack/small.png)"),
    " <TEXT> <INDENT:0> <IMAGE:media/textures/pack/small.png> ",
    "塞得下的 MOD 貼圖產出必須完全不變（不得多出逗號參數）"
)
-- 服主手寫、不帶尺寸的原生 tag：走的是第二圈的 else 分支
checkNormEqual(
    preflight("<IMAGE:media/textures/pack/huge.png>"),
    " <TEXT> <INDENT:0> <IMAGE:media/textures/pack/huge.png,"
        .. MAX_IMAGE_WIDTH .. "," .. hugeExpectedHeight .. "> ",
    "手寫且不帶尺寸的原生 tag 也必須被夾限（第二圈必須無條件重建）"
)
-- 冪等：把上一輪的產出當成手寫公告再跑一次，結果不得再變（第二圈會重跑第一圈的產物）
checkNormEqual(
    preflight("<IMAGE:media/textures/pack/huge.png," .. MAX_IMAGE_WIDTH .. ","
        .. hugeExpectedHeight .. ">"),
    " <TEXT> <INDENT:0> <IMAGE:media/textures/pack/huge.png,"
        .. MAX_IMAGE_WIDTH .. "," .. hugeExpectedHeight .. "> ",
    "夾限必須冪等（每次重畫都會再跑一次第二圈）"
)
-- 窄而極高的圖靠高度上限夾住
checkNormEqual(
    preflight("![圖](media/textures/pack/tall.png)"),
    " <TEXT> <INDENT:0> <IMAGE:media/textures/pack/tall.png,"
        .. math.floor(100 * MAX_IMAGE_HEIGHT / 5000) .. "," .. MAX_IMAGE_HEIGHT .. "> ",
    "窄而極高的圖必須受高度上限夾限"
)

-- 同一份公告出現兩次相同路徑：尺寸必須落在指定的那一張。
-- 第一圈是靠 replaceNextLiteral 帶著游標逐一消耗 <NBIMG:n>（同路徑的 token 仍不同），
-- 游標算錯就會把尺寸貼到另一張上，而兩張的路徑一樣、光看路徑看不出來。
checkNormEqual(
    preflight("![甲](media/textures/pack/small.png =60x40) ![乙](media/textures/pack/small.png)"),
    " <TEXT> <INDENT:0> <IMAGE:media/textures/pack/small.png,60,40>"
        .. " <IMAGE:media/textures/pack/small.png> ",
    "同路徑兩張圖時，尺寸必須落在寫了尺寸的那一張"
)

-- 引擎真的採用夾限後的尺寸（:158-161 只有在 w==0 時才回頭問貼圖原始尺寸）
local clampedPanel = paginate(preflight("![圖](media/textures/pack/huge.png)"))
checkEqual(clampedPanel.imageW[1], MAX_IMAGE_WIDTH, "引擎採用的寬度不是夾限後的值")
checkEqual(clampedPanel.imageH[1], hugeExpectedHeight, "引擎採用的高度不是夾限後的值")

-- 貼圖載不起來時整張換成占位，不得把壞路徑丟給引擎（:157-160 會對 nil 呼叫 getWidth）
check(contains(preflight("![替代文字](media/textures/pack/missing.png)"), "[替代文字]"),
    "載不到的貼圖必須換成替代文字占位")

-- 服主手寫的 <IMAGECENTRE:>（MDParser 的原生 tag 白名單放行，MDParser.lua:226，
-- 形狀交由這裡的預檢負責）只有第二圈這一道夾限與護欄——上面每一條都是 <IMAGE:>，
-- 把第二圈的 IMAGECENTRE 那半邊拿掉時它們照樣全綠。
checkNormEqual(
    preflight("<IMAGECENTRE:media/textures/pack/huge.png>"),
    " <TEXT> <INDENT:0> <IMAGECENTRE:media/textures/pack/huge.png,"
        .. MAX_IMAGE_WIDTH .. "," .. hugeExpectedHeight .. "> ",
    "手寫且不帶尺寸的 <IMAGECENTRE:> 同樣必須被夾限"
)
checkNormEqual(
    preflight("<IMAGECENTRE:media/textures/pack/huge.png,100000,100000>"),
    " <TEXT> <INDENT:0> <IMAGECENTRE:media/textures/pack/huge.png,"
        .. MAX_IMAGE_WIDTH .. "," .. MAX_IMAGE_WIDTH .. "> ",
    "手寫 <IMAGECENTRE:> 的離譜尺寸同樣必須被夾限"
)

-- ---------------------------------------------------------------------------
-- D2 / F1：路徑含顏色字樣的圖片 —— 圖照畫，染色抵銷掉。
-- ---------------------------------------------------------------------------
TEXTURE_SIZES["media/textures/pack/RED_banner.png"] = { 100, 80 }

local hazardPanel = paginate(preflight("前文 ![替代](media/textures/pack/RED_banner.png) 後文"))
checkEqual(colorOf(hazardPanel, "後文"), colorOf(hazardPanel, "前文"),
    "含顏色字樣的路徑不得改變圖片之後的文字顏色")
checkEqual(colorOf(hazardPanel, "後文"), "0.7,0.7,0.7", "抵銷後必須回到本文色")
-- 對照組：同樣的內容不包護欄時，後文會被染紅（證明上面兩條不是恆真）
local barePanel = paginate(" <TEXT> <INDENT:0> 前文  <IMAGE:media/textures/pack/RED_banner.png>  後文 ")
checkEqual(colorOf(barePanel, "後文"), "1,0,0", "對照組：沒有護欄時圖片之後的文字必須被染紅")

-- F1：標題行內的圖片必須還原成**標題色**（<H1>/<H2> 自己不更新 rgbCurrent，
-- 靠 MDParser.H1_PREFIX/H2_PREFIX 補的 <RGB:> 同步；把它拿掉這兩條會變成 0.7,0.7,0.7）
local h1Panel = paginate(preflight("本文\n\n# 標前 ![替代](media/textures/pack/RED_banner.png) 標後"))
checkEqual(colorOf(h1Panel, "標後"), "1,1,1", "H1 標題行內的圖片護欄必須還原成標題色")
local h2Panel = paginate(preflight("本文\n\n## 標前 ![替代](media/textures/pack/RED_banner.png) 標後"))
checkEqual(colorOf(h2Panel, "標後"), "0.8,0.8,0.8", "H2 標題行內的圖片護欄必須還原成標題色")

-- ---------------------------------------------------------------------------
-- F3：含圖片的 `#` 標題行，圖片與文字必須落在**同一套座標系**。
--
-- 這一段的斷言只有 render 驗得到：paginate 留下的是 lineX / imageX，置中位移是 render
-- 當下才加上去的——置中分支算 lineLength 時只累加 MeasureStringX（ISRichTextPanel.lua:648-652，
-- 圖片寬度恆為 0），文字畫在 lineX + self.lineX[c]（:669），圖片卻在**另一個迴圈**用
-- imageX[c] + marginLeft 畫（:599）。所以「richText 字串長得對」完全證明不了圖文不會錯開。
--
-- 期望值寫字面像素值（不引用被測模組的常數）。算法：
--   圖片 x = imageX(0 + IMAGE_PAD 5) + marginLeft 20                       = 25
--   圖後文字 x = lineX(0 + 圖寬 100 + IMAGE_PAD*2 10) + marginLeft 20      = 130
--   置中的純文字 H1 x = marginLeft + (600 - 20 - 10 - 文字寬)/2；
--     "純文字大標" 是 15 bytes、假字型每 byte 8px -> 120px -> 20 + 225      = 245
-- ---------------------------------------------------------------------------
local function renderDraws(panel)
    local texts, images = {}, {}
    -- 實例欄位會蓋掉 Base 的同名方法，所以只攔這一顆 panel
    panel.drawText = function(_, text, x, y, r, g, b, _, font)
        texts[#texts + 1] = { text = text, x = x, y = y,
            color = string.format("%s,%s,%s", tostring(r), tostring(g), tostring(b)),
            font = font }
    end
    panel.drawTextureScaled = function(_, _, x, y, w, h)
        images[#images + 1] = { x = x, y = y, w = w, h = h }
    end
    ISRichTextPanel.render(panel)
    return texts, images
end

local function drawOf(draws, fragment)
    local index
    for index = 1, #draws do
        if contains(draws[index].text, fragment) then
            return draws[index]
        end
    end
    return { text = "MISSING:" .. fragment, x = "MISSING", color = "MISSING", font = "MISSING" }
end

TEXTURE_SIZES["media/textures/pack/head.png"] = { 100, 80 }

local h1ImageTexts, h1ImageImages =
    renderDraws(paginate(preflight("# ![替代](media/textures/pack/head.png) 標題文字")))
checkEqual(h1ImageImages[1] and h1ImageImages[1].x, 25, "含圖 H1：圖片必須畫在內容區最左端")
checkEqual(drawOf(h1ImageTexts, "標題文字").x, 130,
    "含圖 H1：標題文字必須緊接在圖片右側（與圖片同一套座標系，不再被置中位移推走）")
-- 只有 orient 改變：字型與顏色必須與 <H1>（:32-36）一模一樣
checkEqual(drawOf(h1ImageTexts, "標題文字").font, "Large", "含圖 H1 的字型必須仍是 Large")
checkEqual(drawOf(h1ImageTexts, "標題文字").color, "1,1,1", "含圖 H1 的顏色必須仍是純白")

-- 對照組一：不含圖片的 H1 仍然置中，且字型不變
local plainH1Texts = renderDraws(paginate(preflight("# 純文字大標")))
checkEqual(drawOf(plainH1Texts, "純文字大標").x, 245, "不含圖片的 H1 必須維持置中")
checkEqual(drawOf(plainH1Texts, "純文字大標").font, "Large", "不含圖片的 H1 字型必須不變")

-- 對照組二：H2 本來就靠左，落點與含圖 H1 相同 —— 證明 130 確實是「靠左」那個座標
local h2ImageTexts = renderDraws(paginate(preflight("## ![替代](media/textures/pack/head.png) 副標文字")))
checkEqual(drawOf(h2ImageTexts, "副標文字").x, 130, "含圖 H2 的落點必須與含圖 H1 相同")

-- orient 跨行沿用：render 的 orient 只在 self.orient[c] 非 nil 時才更新（:608 迴圈外初值、
-- :623 迴圈內），所以前綴少了 <LEFT> 時，這一行會沿用上一行 <H1> 留下的 centre。
-- 這一條就是釘住 <LEFT> 的那一條：拿掉它，第二個標題的文字會被推回置中位置。
local carryTexts, carryImages = renderDraws(paginate(preflight(
    "# 純文字大標\n# ![替代](media/textures/pack/head.png) 含圖大標")))
checkEqual(drawOf(carryTexts, "純文字大標").x, 245, "跨行沿用：前一個純文字 H1 仍必須置中")
checkEqual(carryImages[1] and carryImages[1].x, 25, "跨行沿用：第二個 H1 的圖片位置")
checkEqual(drawOf(carryTexts, "含圖大標").x, 130,
    "跨行沿用：緊接在置中 H1 之後的含圖 H1 必須自報 <LEFT>，不得沿用上一行的 centre")

-- 服主手寫的原生 <IMAGE:>：白名單放行、走引擎同一個 IMAGE 分支（:146-177，
-- imageX = x + IMAGE_PAD，一樣不吃置中位移），所以落點必須與 markdown 的 ![]() 一致。
local nativeH1Texts, nativeH1Images =
    renderDraws(paginate(preflight("# <IMAGE:media/textures/pack/head.png> 標題文字")))
checkEqual(nativeH1Images[1] and nativeH1Images[1].x, 25,
    "含手寫 <IMAGE:> 的 H1：圖片必須畫在內容區最左端")
checkEqual(drawOf(nativeH1Texts, "標題文字").x, 130,
    "含手寫 <IMAGE:> 的 H1：標題文字落點必須與 markdown 圖片版完全相同")
checkEqual(drawOf(nativeH1Texts, "標題文字").font, "Large",
    "含手寫 <IMAGE:> 的 H1 字型必須仍是 Large")
checkEqual(drawOf(nativeH1Texts, "標題文字").color, "1,1,1",
    "含手寫 <IMAGE:> 的 H1 顏色必須仍是純白")

-- 對照組：<IMAGECENTRE:> 不在修正範圍。引擎把它強制畫在水平正中（:205-206，與 orient
-- 無關），改成 <LEFT> 只會把文字拉到 127（=107+20）而圖片仍在正中。
-- 維持 <H1> 的置中分支：圖片 tag 收尾留下 x=0+100+7=107，置中位移是
-- 20+(600-20-10-96)/2=257，文字落在 257+107=364（96 是「標題文字」的量測寬）。
local centreH1Texts, centreH1Images =
    renderDraws(paginate(preflight("# <IMAGECENTRE:media/textures/pack/head.png> 標題文字")))
checkEqual(centreH1Images[1] and centreH1Images[1].x, 255.0,
    "<IMAGECENTRE:> 的圖片由引擎強制置中，與標題前綴無關")
checkEqual(drawOf(centreH1Texts, "標題文字").x, 364.0,
    "含 <IMAGECENTRE:> 的 H1 必須維持置中前綴（改成 <LEFT> 會落在 127）")

-- 手寫 <IMAGECENTRE:> 的護欄（同樣只有第二圈那半邊在管）
checkNormEqual(
    preflight("<IMAGECENTRE:media/textures/pack/RED_banner.png>"),
    " <TEXT> <INDENT:0> <PUSHRGB:0.7,0.7,0.7>"
        .. " <IMAGECENTRE:media/textures/pack/RED_banner.png> <POPRGB> ",
    "含顏色字樣的 <IMAGECENTRE:> 同樣必須被包上護欄"
)

-- 乾淨路徑：一個 token 都不得多出來
check(not contains(preflight("![圖](media/textures/pack/small.png)"), "PUSHRGB"),
    "乾淨路徑不得被包上護欄")

-- ---------------------------------------------------------------------------
-- F2：伺服器同步圖的危險字樣在**絕對路徑**上（richText 裡是 NBCACHE_ 替身）。
-- 玩家家目錄全大寫含 RED/GREEN 時，圖必須照畫、顏色照樣被抵銷。
-- ---------------------------------------------------------------------------
local HAZARD_ABS = "C:/Users/FRED/Zomboid/Lua/NoticeBoard/cache/abcd1234.png"
local CLEAN_ABS = "C:/Users/Ann/Zomboid/Lua/NoticeBoard/cache/beef5678.png"
CACHE_HASH_OF_PATH["images/hazard.png"] = "abcd1234"
CACHE_HASH_OF_PATH["images/clean.png"] = "beef5678"
CACHE_PATH_OF_HASH["abcd1234"] = HAZARD_ABS
CACHE_PATH_OF_HASH["beef5678"] = CLEAN_ABS
TEXTURE_SIZES[HAZARD_ABS] = { 100, 80 }
TEXTURE_SIZES[CLEAN_ABS] = { 100, 80 }

-- 期望值寫字面值，不引用被測模組自己的常數（引用的話護欄顏色改壞了這條照樣綠）
local cacheHazardText = preflight("前文 ![替代](images/hazard.png) 後文")
check(contains(cacheHazardText, " <PUSHRGB:0.7,0.7,0.7> <IMAGE:NBCACHE_abcd1234> <POPRGB> "),
    "同步圖的護欄必須依換回去之後的絕對路徑判定\n實際：" .. cacheHazardText)
check(not contains(preflight("前文 ![替代](images/clean.png) 後文"), "PUSHRGB:0.7"),
    "乾淨的絕對路徑不得被包護欄")

-- 真的走一次 NBLinkRichTextPanel:processCommand（替身換回絕對路徑後才進引擎）
local cachePanel = paginate(cacheHazardText)
checkEqual(colorOf(cachePanel, "後文"), colorOf(cachePanel, "前文"),
    "同步圖的絕對路徑含顏色字樣時同樣不得改變後續文字顏色")
checkEqual(cachePanel.imageW[1], 100, "同步圖仍必須被畫出來（不是退回占位）")

-- ---------------------------------------------------------------------------
-- 護欄的形狀：前後空白與「只包一層」。
-- ---------------------------------------------------------------------------
-- 護欄自帶的前後空白**在這一層驗不到**，別在這裡加測試：進到預檢的每個圖片 tag
-- 兩邊一定已經有空白——markdown 圖片是 " <NBIMG:n> "，服主手寫的原生 tag 也被 MDParser
-- 正規化成 " <IMAGE:...> "（緊貼寫 "前文<IMAGE:x>後文" 出來的一樣有空白）。
-- 所以「把 IMAGE_GUARD_PREFIX 的開頭空白拿掉」在這支測試裡是恆綠的。
-- 那條合約是 NBCore.imageTagGuarded 的**單元**合約（保護未來沒有 MDParser 擋在前面的呼叫端），
-- 驗在 test_mdparser.lua 的 tightGuarded 那一段（拿掉前／後空白都會紅）。
--
-- 同理，「第一圈補回 if image.width or image.height 守衛」也是恆綠的：第二圈無條件重建
-- 每一個存活的 tag，第一圈算出來的尺寸一定會被它重算一次（冪等）。第一圈的夾限是
-- 縱深防禦、不是唯一來源，黑箱測不出差異——會紅的是第二圈那一半（見上方 D1 區段）。

-- 只能包一層：第一圈**不得**也呼叫 imageTagGuarded，否則第二圈會再包一次。
-- 疊層雖然仍是配對的（畫面看不出來），但每張圖多兩個 token，且往後任一層改動就會失衡。
local function countOccurrences(text, fragment)
    local total = 0
    local position = 1
    while true do
        local from, to = string.find(text, fragment, position, true)
        if not from then
            return total
        end
        total = total + 1
        position = to + 1
    end
end
local singleWrap = preflight("![替代](media/textures/pack/RED_banner.png)")
checkEqual(countOccurrences(singleWrap, "PUSHRGB"), 1, "危險路徑的護欄只能包一層")
checkEqual(countOccurrences(singleWrap, "POPRGB"), 1, "危險路徑的護欄只能包一層")

-- ---------------------------------------------------------------------------
-- F2：NBImageCache 這一端只能用 COMMAND_HAZARDS 判定「快取路徑不可用」。
-- base 來自玩家家目錄，改不動；顏色類字樣在這裡拒絕，等於帳號叫 FRED／ALFREDO／GREENxx
-- 的玩家永遠看不到任何同步圖，而那正是 NBPanel 的護欄處理得了的情形。
-- ---------------------------------------------------------------------------
local documentFolder = "C:/Users/Ann/Documents"
_G.getMyDocumentFolder = function() return documentFolder end
-- 真模組會做 `NBImageCache = NBImageCache or {}`，直接載會把上面那個 stub 表污染掉
-- （NBPanel 已經在載入時抓走 stub 的參考），所以先清掉全域、載完再把 stub 放回去。
local cacheStub = _G.NBImageCache
_G.NBImageCache = nil
_G.LuaEventManager = { AddEvent = function() end }
_G.isClient = function() return true end
_G.isServer = function() return false end
-- 快取檔名帶伺服器命名空間（跨伺服器毒化的修正，見 NBImageCache 的 sanitizeToken）。
_G.getServerIP = function() return "10.0.0.7" end
_G.getServerPort = function() return "16261" end
_G.NBStorage = realRequire "NoticeBoard/NBStorage"
_G.NBReader = realRequire "NoticeBoard/NBReader"
local RealImageCache = dofile(MEDIA_LUA .. "client/NoticeBoard/NBImageCache.lua")
_G.NBImageCache = cacheStub

local READY_HASH = "abcd1234"
local function pathForHome(home)
    documentFolder = home
    -- 真模組內部是用**全域** NBImageCache 找自己（isReady/state），呼叫期間得把全域換過去；
    -- NBPanel 在載入時就把 stub 抓進 local ImageCache（NBPanel.lua:26），不受影響。
    _G.NBImageCache = RealImageCache
    RealImageCache.state = nil
    dofile(MEDIA_LUA .. "client/NoticeBoard/NBImageCache.lua")
    local originalStorage, originalExists, originalTime = getModStorage, fileExists, getTimestampMs
    -- 私根裡圖與完成標記都在（各 8 bytes，標記內容＝hash）。
    _G.getModStorage = function()
        return {
            list = function() return { size = function() return 0 end } end,
            dataInput = function()
                local i = 0
                return { available = function() return 8 end, close = function() end,
                    read = function() i = i + 1; return READY_HASH:byte(i) end }
            end,
        }
    end
    _G.fileExists = function() return true end
    _G.getTimestampMs = function() return 20000 end
    local receiver = NBReader.getReceiverState()
    receiver.images = { { name = "logo.png", h = READY_HASH, b = 8, n = 1 } }
    receiver.imagesSignature = READY_HASH
    RealImageCache.onTick()
    local path = RealImageCache.pathForHash(READY_HASH)
    _G.getModStorage, _G.fileExists, _G.getTimestampMs = originalStorage, originalExists, originalTime
    _G.NBImageCache = cacheStub
    return path
end

checkEqual(pathForHome("C:/Users/Ann/Documents"),
    "C:/Users/Ann/Documents/mod_storage/minidoracatnoticeboardfor42/NoticeBoard/cache/10_46_0_46_0_46_7_95_16261_abcd1234.png",
    "乾淨家目錄必須算得出快取路徑（連組出來的路徑一起驗，不能只驗非 nil）")
check(pathForHome("C:/Users/FRED/Documents") ~= nil,
    "顏色類字樣不得讓整個圖片快取停用（護欄在 NBPanel 那端救得回來）")
check(pathForHome("C:/Users/ALFREDO/Documents") ~= nil, "子字串命中的顏色字樣同樣不得停用快取")
checkEqual(pathForHome("C:/Users/A,B/Documents"), nil,
    "逗號必須繼續硬性拒絕（引擎看到逗號就去拆寬高，護欄救不了）")
checkEqual(pathForHome("C:/Users/A<B/Documents"), nil, "< 必須繼續硬性拒絕（tokenizer 邊界）")
checkEqual(pathForHome("C:/Users/SETX:1/Documents"), nil, "帶冒號的指令字樣必須繼續硬性拒絕")

-- ---------------------------------------------------------------------------
-- 圓角皮膚（NBSkin）換皮：**功能零改動、版面零改動、只換視覺**。
-- 三個環境各跑一次同一份 prerender/render：
--   E0 沒有 NinePatchTexture（本 harness 原生狀態）→ 全部退回 drawRect／drawRectBorder；
--   E1 有貼圖（stub 記錄 render 落點，並模擬引擎「第一次 getSharedTexture 回 null」）；
--   E2 貼圖壞掉（永遠 nil）／render 會拋 → 退回、不拋錯、同名不重試。
-- 面板 998×756 是 NBPanel.defaultSize() 在 1920×1080 stub 下的結果（0.52／0.70 比例）。
-- ---------------------------------------------------------------------------
;(function()
    local panel = NBPanel:new()
    panel:createChildren()

    -- 版面回歸紅線：工具列與內容區的 rect／margins 逐像素釘死。
    -- 期望值全是字面數字（toolbarY 19 + toolbarHeight 18+6=24 → 43；756-43-14 → 699；
    -- 側欄 min(floor(998*0.32)=319, 320) → 319；內文寬 998-319 → 679；捲軸寬 13；
    -- 側欄頂端搜尋列 = 按鈕高 22 + 上下各 4 → 30，標頭 = max(字高 18 + 上下各 2, 按鈕高 22) → 22，
    -- 文件樹從 43+30+22=95 起、高 699-52=647；內文底部讓出導覽列 24 → 675）。
    checkEqual(panel.width, 998, "面板預設寬（1920×0.52）")
    checkEqual(panel.height, 756, "面板預設高（1080×0.70）")
    checkEqual(panel.toolbarY, 19, "工具列 y = titleBarHeight")
    checkEqual(panel.toolbarHeight, 24, "工具列高 = 字高 + 6")
    checkEqual(panel.contentY, 43, "內容區 y = toolbarY + toolbarHeight")
    checkEqual(panel:contentHeight(), 699, "內容區高 = height - contentY - resizeWidgetHeight")

    local savedScreenWidth, savedScreenHeight = SCREEN_WIDTH, SCREEN_HEIGHT
    SCREEN_WIDTH, SCREEN_HEIGHT = 800, 600
    local sizedWidth, sizedHeight = NBPanel.defaultSize()
    check(sizedWidth == 576 and sizedHeight == 420,
        "800×600：一欄文字的下限 870 被螢幕寬 72% 夾到 576、高走 70%：" .. sizedWidth .. "x" .. sizedHeight)
    SCREEN_WIDTH, SCREEN_HEIGHT = 1280, 720
    sizedWidth, sizedHeight = NBPanel.defaultSize()
    -- 高 720 x 0.70 在浮點是 503.99...，floor 成 503（2560×1440 的 1007 同理）
    check(sizedWidth == 870 and sizedHeight == 503,
        "1280×720：寬吃「側欄 320 + 文字欄 504 + 邊界 46」的下限（比例只有 665）："
            .. sizedWidth .. "x" .. sizedHeight)
    SCREEN_WIDTH, SCREEN_HEIGHT = 2560, 1440
    sizedWidth, sizedHeight = NBPanel.defaultSize()
    check(sizedWidth == 1331 and sizedHeight == 1007,
        "2560×1440：照比例 52%／70%：" .. sizedWidth .. "x" .. sizedHeight)
    SCREEN_WIDTH, SCREEN_HEIGHT = 300, 250
    sizedWidth, sizedHeight = NBPanel.defaultSize()
    check(sizedWidth == 420 and sizedHeight == 260,
        "極小畫面：仍由 420×260 最小值保底")
    SCREEN_WIDTH, SCREEN_HEIGHT = savedScreenWidth, savedScreenHeight
    checkEqual(panel:sidebarWidth(), 319, "側欄寬 floor(998*0.32)=319（上限 320 未碰到）")
    checkEqual(panel.docTree.x, 0, "文件樹貼齊內容區左緣")
    checkEqual(panel.docTree.y, 95, "文件樹 y = contentY + 搜尋列高 30 + 標頭 22")
    checkEqual(panel.docTree.width, 319, "文件樹寬 = 側欄寬")
    checkEqual(panel.docTree.height, 647, "文件樹高 = 內容區高 - 搜尋列高 - 標頭")
    -- 側欄標頭：右邊兩顆圖示鈕（此段圖示資產還沒註冊，退成 ASCII "+"／"-"，1 字 + 16 = 24 寬）
    checkEqual(panel.collapseAllButton.x, 319 - 4 - 24, "全部收合貼側欄右緣（留白 4）")
    checkEqual(panel.expandAllButton.x, 319 - 4 - 24 - 4 - 24, "全部展開在全部收合左邊（間距 4）")
    checkEqual(panel.collapseAllButton.y, 73, "標頭鈕 y = 文件樹 y - 標頭高 22")
    -- 搜尋框：左側是文字標籤 "Search"（此段圖示資產還沒註冊，6 字 x 8px = 48），
    -- x = 4 + 48 + 4 = 56；寬 = 側欄 319 - 56 - 右邊留白 4 = 259；高同工具列按鈕 22
    checkEqual(panel.searchEntry.x, 56, "搜尋框接在左側標籤之後")
    checkEqual(panel.searchEntry.y, 47, "搜尋框 y = contentY + 4")
    checkEqual(panel.searchEntry.width, 259, "搜尋框吃滿側欄剩下的寬")
    checkEqual(panel.searchEntry.height, 22, "搜尋框與工具列按鈕同高")
    checkEqual(panel.docTree.itemheight, 24, "文件樹列高 = 字高 18 + padY 3 x 2")
    checkEqual(panel.sidebarButton.x, 6, "側欄開關獨立貼齊工具列左側")
    checkEqual(panel.richText.x, 319, "richText 從側欄右緣起算")
    checkEqual(panel.richText.y, 43, "沒有選取公告時內文頂部帶狀區收起，richText y = contentY")
    checkEqual(panel.richText.width, 679, "richText 寬 = 面板寬 - 側欄寬")
    checkEqual(panel.richText.height, 675, "richText 高 = 內容區高 699 - 導覽列 24")
    checkEqual(panel.richText.marginLeft, 23, "richText marginLeft（10 + 捲軸 13）")
    checkEqual(panel.richText.marginTop, 10, "richText marginTop 不得改變")
    -- 文字欄寬度上限：標準 Lua 的 string.char 不收 0x4E00，量不到全形字，走字高的退路
    -- 18 x 28 = 504（拉丁語系的字型也走這條）、靠左：超出的寬度全進右邊界。引擎的折行、置中與
    -- 圖片夾限都算在 [marginLeft, width-marginRight] 之間（ISRichTextPanel.lua:653）。
    checkEqual(panel.richText.marginRight, 152, "寬面板：marginRight = 679 - 23 - 504")
    checkEqual(panel.richText.width - panel.richText.marginLeft - panel.richText.marginRight, 504,
        "寬面板：文字欄寬就是上限 504")
    checkEqual(panel.richText.marginBottom, 0, "richText marginBottom 不得改變")
    -- 文字欄沒碰到上限時左右必須對稱，否則置中的標題偏離內文區中心 (right-left)/2 像素。
    do
        local narrow = NBPanel:new()
        narrow:createChildren()
        narrow:setWidth(700)
        narrow:updateLayout()
        checkEqual(narrow:sidebarWidth(), 224, "700 寬：側欄 floor(700*0.32)")
        checkEqual(narrow.richText.marginRight, 23, "窄面板：內文 476 不到上限，右邊界回到 23")
        checkEqual(narrow.richText.marginLeft, narrow.richText.marginRight,
            "窄面板：左右邊界對稱，置中的標題不偏")
    end
    -- 量得到全形字時（Kahlua；這裡把 0x4E00 換成假字型量得到的字），上限是 41 個字的寬度，不看字高。
    do
        local realChar = string.char
        string.char = function(code, ...)
            if code == 0x4E00 then
                return "W"
            end
            return realChar(code, ...)
        end
        local measured = NBPanel:new()
        measured:createChildren()
        string.char = realChar
        checkEqual(measured.readColumnWidth, 41 * 8, "文字欄上限 = 內文字型量到的 41 個全形字")
    end

    -- 繪製用具：攔這一顆 panel 的 drawRect／drawRectBorder／drawTextureScaled，
    -- 以及 stub NinePatchTexture 的 render 落點。
    panel.x, panel.y = 100, 50
    panel.resizeWidget = { getIsVisible = function() return true end }
    -- 內容尚未同步（contentState="syncing"）：面板這一層只畫工具列、側欄分隔線與占位字，
    -- 側欄裡的列由 NBDocTree 這個子元件自己畫（見下方文件樹段落）。

    local rects, borders, scaled, patches = {}, {}, {}, {}
    local function record(list)
        return function(_, x, y, w, h, a, r, g, b)
            list[#list + 1] = { x = x, y = y, w = w, h = h, a = a, r = r, g = g, b = b }
        end
    end
    panel.drawRect = record(rects)
    panel.drawRectBorder = record(borders)
    panel.drawTextureScaled = function(_, texture, x, y, w, h, a, r, g, b)
        scaled[#scaled + 1] = { texture = texture, x = x, y = y, w = w, h = h,
            a = a, r = r, g = g, b = b }
    end
    local function clearDraws()
        rects, borders, scaled, patches = {}, {}, {}, {}
        panel.drawRect = record(rects)
        panel.drawRectBorder = record(borders)
    end
    local function drawFrame()
        panel:prerender()
        panel:render()
    end
    local function findRect(list, x, y, w, h)
        local index
        for index = 1, #list do
            local entry = list[index]
            if entry.x == x and entry.y == y and entry.w == w and entry.h == h then
                return entry
            end
        end
        return nil
    end
    local function describe(entry)
        if not entry then
            return "nil"
        end
        return string.format("(%s,%s,%s,%s) rgba=%s,%s,%s,%s", tostring(entry.x),
            tostring(entry.y), tostring(entry.w), tostring(entry.h), tostring(entry.r),
            tostring(entry.g), tostring(entry.b), tostring(entry.a))
    end
    local function nearly(actual, expected)
        return type(actual) == "number" and math.abs(actual - expected) < 1e-9
    end
    local function makeNinePatchStub(options)
        local shared = {}
        return {
            getSharedTexture = function(path)
                options.calls[path] = (options.calls[path] or 0) + 1
                if options.alwaysNil then
                    return nil
                end
                -- 引擎行為：第一次呼叫載入完直接回 null，第二次才命中快取（NinePatchTexture.java:56-63）
                if options.calls[path] == 1 then
                    return nil
                end
                if not shared[path] then
                    shared[path] = { render = function(_, x, y, w, h, r, g, b, a)
                        if options.throwOnRender then
                            options.renderAttempts = options.renderAttempts + 1
                            error("simulated null texture")
                        end
                        patches[#patches + 1] = { path = path, x = x, y = y, w = w, h = h,
                            r = r, g = g, b = b, a = a }
                    end }
                end
                return shared[path]
            end,
        }
    end

    -- E0：沒有 NinePatchTexture 全域 → 全部走退回，且落點與換皮前的 drawRect 版完全一致
    checkEqual(_G.NinePatchTexture, nil, "harness 原生狀態不該有 NinePatchTexture")
    drawFrame()
    local bgRect = findRect(rects, 0, 0, 998, 756)
    check(bgRect ~= nil and nearly(bgRect.a, 1) and bgRect.r == 0,
        "E0 面板底必須退回 drawRect(0,0,w,h) BG_WINDOW（不透明）：" .. describe(bgRect))
    local titleRect = findRect(rects, 0, 0, 998, 19)
    check(titleRect ~= nil and nearly(titleRect.a, 0.10) and titleRect.r == 1,
        "E0 標題列疊色必須退回 drawRect(0,0,w,th) TITLEBAR_FILL：" .. describe(titleRect))
    check(findRect(rects, 0, 18, 998, 1) ~= nil, "標題列下緣 1px 分隔線 (0, th-1, w, 1)")
    check(findRect(rects, 0, 19, 998, 24) ~= nil, "工具列底 (0, toolbarY, w, toolbarHeight)")
    check(findRect(rects, 0, 42, 998, 1) ~= nil,
        "工具列下緣分隔線 (0, toolbarY+toolbarHeight-1, w, 1) 橫貫整個面板寬")
    check(findRect(rects, 318, 43, 1, 699) ~= nil,
        "側欄與內文之間的 1px 分隔線 (sidebarWidth-1, contentY, 1, contentHeight)")
    -- 閱讀區底部的導覽列：內文區的寬、貼在 resize 列上方（y = 43 + 699 - 24 = 718），上緣 1px 線
    check(findRect(rects, 319, 718, 679, 24) ~= nil, "導覽列底 (sidebarWidth, 718, 內文寬, 24)")
    check(findRect(rects, 319, 718, 679, 1) ~= nil, "導覽列上緣 1px 分隔線")
    -- 舊的橫向頁籤（每個頁籤一塊填色＋3 邊框＋底線＋未讀點）已整批移除
    checkEqual(findRect(rects, 0, 41, 100, 2), nil, "不得再有選中頁籤的 2px 底線")
    checkEqual(findRect(borders, 0, 19, 100, 24), nil, "不得再有頁籤外框")
    check(findRect(rects, 0, 742, 998, 1) ~= nil, "resize 列上緣 1px 分隔線 (0, height-rh, w, 1)")
    check(#scaled == 1 and scaled[1].x == 985 and scaled[1].y == 743
        and scaled[1].w == 10 and scaled[1].h == 10,
        "resize 把手圖示：原位 (w-rh+1, height-rh+1)、邊長 rh-4（留在分隔線下方、直角在弧線內）")
    local frameBorder = findRect(borders, 0, 0, 998, 756)
    check(frameBorder ~= nil and nearly(frameBorder.a, 1) and nearly(frameBorder.r, 0.4),
        "E0 面板外框退回 drawRectBorder(0,0,w,H) BORDER：" .. describe(frameBorder))
    checkEqual(#patches, 0, "E0 不可能有 9-slice 落點")

    -- stencil 收支：UIElement.stencilLevel 是 static、只在 UIManager.render 開頭歸零
    -- （UIManager.java:274），元素之間不重設。set 與 clear 必須成對。
    -- 頁籤區那一層巢狀 stencil 隨著橫向頁籤一起消失了：側欄現在是**子元件**
    -- （NBDocTree），它的裁切由原版 ISScrollingListBox:prerender 自己收支。
    do
        panel.clearStentil = true -- ISCollapsableWindow:new / ISCollapsableWindowJoypad:new:43 在引擎裡恆為 true
        local level, maxLevel, repaints = 0, 0, {}
        panel.setStencilRect = function(_, x, y, w, h)
            level = level + 1
            if level > maxLevel then maxLevel = level end
        end
        panel.clearStencilRect = function()
            check(level > 0, "clearStencilRect 不得在 level 0 呼叫（會 glClear 整個 stencil）")
            level = level - 1
        end
        panel.repaintStencilRect = function(_, x, y, w, h)
            repaints[#repaints + 1] = { x = x, y = y, w = w, h = h, level = level }
        end
        drawFrame()
        checkEqual(level, 0, "一幀畫完 stencilLevel 必須回到 0（set/clear 成對）")
        checkEqual(maxLevel, 1, "面板只開一層 stencil（頁籤區那層巢狀已隨頁籤移除）")
        checkEqual(#repaints, 0, "沒有巢狀 stencil 就不該有 repaintStencilRect")
        panel.setStencilRect, panel.clearStencilRect, panel.repaintStencilRect = nil, nil, nil
        clearDraws()
    end
    -- E1：有貼圖。落點是絕對座標（panel.x/y = 100/50），尺寸與退回版一模一樣。
    local good = { calls = {} }
    _G.NinePatchTexture = makeNinePatchStub(good)
    TEXTURE_SIZES["media/ui/MinidoracatUI/mui_dot.png"] = { 16, 16 }
    NBSkin.reset()
    clearDraws()
    drawFrame()
    local function findPatch(path, x, y, w, h)
        local index
        for index = 1, #patches do
            local entry = patches[index]
            if entry.path == "media/ui/MinidoracatUI/" .. path and entry.x == x
                and entry.y == y and entry.w == w and entry.h == h then
                return entry
            end
        end
        return nil
    end
    local bgPatch = findPatch("mui_round_fill.png", 100, 50, 998, 756)
    check(bgPatch ~= nil and nearly(bgPatch.a, 1) and bgPatch.r == 0,
        "E1 面板底 mui_round_fill 落在絕對座標 (100,50,998,756) 染 BG_WINDOW")
    local titlePatch = findPatch("mui_roundtop_fill.png", 100, 50, 998, 19)
    check(titlePatch ~= nil and nearly(titlePatch.a, 0.10) and titlePatch.r == 1,
        "E1 標題列 mui_roundtop_fill (100,50,998,19) 染 TITLEBAR_FILL")
    local framePatch = findPatch("mui_round_border.png", 100, 50, 998, 756)
    check(framePatch ~= nil and nearly(framePatch.a, 1) and nearly(framePatch.r, 0.4),
        "E1 面板外框 mui_round_border (100,50,998,756) 染 BORDER")
    checkEqual(#patches, 3, "E1 一幀恰好 3 次 9-slice：底、標題、外框（頁籤那 3 次已移除）")
    check(findRect(rects, 0, 0, 998, 756) == nil and findRect(rects, 0, 0, 998, 19) == nil
        and findRect(borders, 0, 0, 998, 756) == nil,
        "E1 走了 9-slice 就不得再畫直角底／標題／外框（會疊成雙倍 alpha）")
    check(findRect(rects, 0, 42, 998, 1) ~= nil and findRect(rects, 318, 43, 1, 699) ~= nil
        and findRect(rects, 0, 742, 998, 1) ~= nil,
        "E1 工具列分隔線／側欄分隔線／resize 分隔線仍是 drawRect")
    checkEqual(#scaled, 1, "E1 drawTextureScaled 只剩 resize 把手（未讀點移到 NBDocTree）")
    -- 首呼叫回 null 的引擎行為：每張貼圖恰好呼叫兩次；第二幀不再呼叫（已快取）
    local roundFillCalls = good.calls["media/ui/MinidoracatUI/mui_round_fill.png"]
    checkEqual(roundFillCalls, 2, "E1 getSharedTexture 連呼兩次繞過首呼叫回 null")
    clearDraws()
    drawFrame()
    checkEqual(good.calls["media/ui/MinidoracatUI/mui_round_fill.png"], 2,
        "E1 第二幀不得再呼叫 getSharedTexture（框架 Skin 已快取）")
    checkEqual(#patches, 3, "E1 第二幀仍是 3 次 9-slice")

    -- 收合（釘選解除後滑鼠離開 ISCollapsableWindow.lua:237-244，或 layout.ini pin=false）：
    -- 面板只剩標題列一條。原版靠 drawRect／drawTextCentre 的 isCollapsed 守衛
    -- （ISUIElement.lua:1191-1197,:1280-1284）不畫內容；9-slice 沒有那道守衛，NBPanel 要自己跳過：
    -- 標題疊色改四角圓（下兩角不從面板底弧線外露出）、不畫分隔線、不畫頁籤／占位／resize 列。
    panel.isCollapsed = true
    panel.contentState = "error"
    clearDraws()
    drawFrame()
    check(findPatch("mui_round_fill.png", 100, 50, 998, 19) ~= nil,
        "收合：面板底 mui_round_fill 只畫標題列高 (100,50,998,19)")
    local collapsedTitleCount = 0
    local collapsedIndex
    for collapsedIndex = 1, #patches do
        local entry = patches[collapsedIndex]
        if entry.path == "media/ui/MinidoracatUI/mui_round_fill.png" and entry.h == 19
            and nearly(entry.a, 0.10) then
            collapsedTitleCount = collapsedTitleCount + 1
        end
        check(entry.path ~= "media/ui/MinidoracatUI/mui_roundtop_fill.png"
            and entry.path ~= "media/ui/MinidoracatUI/mui_roundtop_border.png",
            "收合：不得有任何上圓下直貼圖（標題疊色改四角圓、頁籤不畫）：" .. entry.path)
        check(entry.y == 50 and entry.h == 19, "收合：所有 9-slice 都只落在標題列 (y=50,h=19)："
            .. entry.path .. " y=" .. tostring(entry.y) .. " h=" .. tostring(entry.h))
    end
    checkEqual(collapsedTitleCount, 1, "收合：標題疊色 TITLEBAR_FILL 改走四角圓 mui_round_fill 一次")
    check(findPatch("mui_round_border.png", 100, 50, 998, 19) ~= nil, "收合：外框 mui_round_border (100,50,998,19)")
    checkEqual(#patches, 3, "收合：一幀恰好 3 次 9-slice（底、標題疊色、外框），頁籤／錯誤區塊不畫")
    checkEqual(#rects, 0, "收合：不畫分隔線／工具列底／側欄線／resize 線（drawRect 0 次）")
    checkEqual(#borders, 0, "收合：不畫任何 drawRectBorder")
    checkEqual(#scaled, 0, "收合：不畫 resize 把手與未讀點")
    panel.isCollapsed = false
    panel.contentState = "syncing"
    clearDraws()

    -- E2a：貼圖永遠 nil（路徑打錯／進黑名單）→ 退回、不拋錯、每張只試兩次、之後不重試
    local bad = { calls = {}, alwaysNil = true }
    _G.NinePatchTexture = makeNinePatchStub(bad)
    NBSkin.reset()
    clearDraws()
    drawFrame()
    checkEqual(#patches, 0, "E2a 貼圖 nil 時不得有 9-slice 落點")
    check(findRect(rects, 0, 0, 998, 756) ~= nil and findRect(borders, 0, 0, 998, 756) ~= nil,
        "E2a 貼圖 nil 時面板底／外框退回 drawRect／drawRectBorder")
    local badTotal = 0
    local badPath
    for badPath in pairs(bad.calls) do
        badTotal = badTotal + bad.calls[badPath]
        checkEqual(bad.calls[badPath], 2, "E2a 每張壞貼圖恰好呼叫兩次：" .. badPath)
    end
    checkEqual(badTotal, 6, "E2a 一幀碰到 3 張貼圖 × 2 次")
    clearDraws()
    drawFrame()
    local badTotalAfter = 0
    for badPath in pairs(bad.calls) do
        badTotalAfter = badTotalAfter + bad.calls[badPath]
    end
    checkEqual(badTotalAfter, 6, "E2a 第二幀不得重試同名壞貼圖")

    -- E2b：getSharedTexture 給了物件但 render 會拋（PNG 解碼失敗 → texture 為 null）
    local broken = { calls = {}, throwOnRender = true, renderAttempts = 0 }
    _G.NinePatchTexture = makeNinePatchStub(broken)
    NBSkin.reset()
    clearDraws()
    local okFrame = pcall(drawFrame)
    check(okFrame, "E2b render 拋錯不得外洩到 prerender/render")
    checkEqual(broken.renderAttempts, 3, "E2b 3 張貼圖各只嘗試 render 一次就標為壞")
    check(findRect(rects, 0, 0, 998, 756) ~= nil and findRect(borders, 0, 0, 998, 756) ~= nil,
        "E2b render 拋錯的同一幀就退回 drawRect／drawRectBorder")
    clearDraws()
    drawFrame()
    checkEqual(broken.renderAttempts, 3, "E2b 第二幀不再嘗試 render 壞掉的貼圖")

    -- 浮鈕與 Toast 已上移家族框架：dofile 真框架 widget，驗 wrapper 端到端
    -- （wrapper 業務：色票/標題/內容/位置 clamp → 框架繪製落點與舊版逐位相同）。
    -- widget 本體行為（拖曳門檻/佇列上限/動畫細節）由框架 repo harness 覆蓋。
    local MUI_DIR = MUI_V1:gsub("V1%.lua$", "")
    dofile(MUI_DIR .. "Widgets/FloatButton.lua")
    dofile(MUI_DIR .. "Widgets/Toast.lua")
    check(MinidoracatUI.v1.CAPABILITIES.floatButton == true
        and MinidoracatUI.v1.CAPABILITIES.toast == true, "框架 widget 能力已翻 true")
    -- 浮鈕候選原始碼可用 NB_FLOAT_LUA 覆寫（家族跨 repo 對照時指到暫存候選檔）；
    -- 沒有 override 就走本 repo 的 production。
    dofile(os.getenv("NB_FLOAT_LUA")
        or (MEDIA_LUA .. "client/NoticeBoard/NBFloatButton.lua"))
    dofile(MEDIA_LUA .. "client/NoticeBoard/NBToast.lua")

    _G.NinePatchTexture = makeNinePatchStub({ calls = {} })
    NBSkin.reset()

    -- 浮鈕：wrapper 經框架建立；prerender 有玩家（框架的無玩家自我隱藏另在框架 harness 驗）
    local savedGetPlayer = _G.getSpecificPlayer
    _G.getSpecificPlayer = function() return {} end
    patches = {}
    -- 建立前先在記憶體 layout.ini 放一筆本解析度的紀錄（含舊版寫過的 visible 欄）：
    -- 原版 RegisterWindow 當下就會 TryRestore → funcs.RestoreLayout(target, ...)，
    -- 所以「位置有沒有真的被套用」是建立完就看得到的結果。
    LAYOUT_INI.text = "[1920x1080]\nMinidoracatNBFloatButton x=640 y=480 visible=false\n"
    ISLayoutManager.layouts = nil
    ISLayoutManager.windows = {}
    local button = NBFloatButton.ensureInstance()
    check(button ~= nil, "wrapper 經框架 FloatButton 建立浮鈕")
    check(button:getX() == 640 and button:getY() == 480,
        "建立當下就套用 layout.ini 裡本解析度的位置（回呼掛錯位置就會留在預設槽位）")
    checkEqual(button.getTooltipText(button), "[IGUI_MinidoracatNB_PanelTitle]",
        "退回浮鈕 hover 提示 = 面板名稱（純圖示控制項要有名稱）")
    button.unread = true
    button:setPosition(10, 20)
    local buttonScaled = {}
    button.drawTextureScaled = function(_, texture, x, y, w, h, a, r, g, b)
        buttonScaled[#buttonScaled + 1] = { x = x, y = y, w = w, h = h, a = a, r = r }
    end
    button:prerender()
    checkEqual(#patches, 2, "浮窗一幀 = 底 + 框（沒 hover）")
    check(patches[1].path == "media/ui/MinidoracatUI/mui_round_fill.png" and patches[1].x == 10
        and patches[1].y == 20 and patches[1].w == 40 and patches[1].h == 40 and nearly(patches[1].a, 0.8),
        "浮窗底 mui_round_fill (10,20,40,40) BG_PANEL——與換皮前逐位相同")
    check(patches[2].path == "media/ui/MinidoracatUI/mui_round_border.png" and patches[2].x == 10
        and patches[2].y == 20 and patches[2].w == 40 and patches[2].h == 40,
        "浮窗框 mui_round_border (10,20,40,40)")
    check(#buttonScaled == 2 and buttonScaled[1].x == 31 and buttonScaled[1].y == -3
        and buttonScaled[1].w == 10 and buttonScaled[2].x == 32 and buttonScaled[2].y == -2
        and buttonScaled[2].w == 8,
        "浮窗未讀點掛角位置不變 (w-8, -2, 8)：光暈 (31,-3,10) 主點 (32,-2,8)")

    -- 點擊業務綁定：onClick → NBPanel.toggle（stub 計數，不真開面板）
    local savedToggle = NBPanel.toggle
    local toggles = 0
    NBPanel.toggle = function() toggles = toggles + 1 end
    button.onClick(button)
    NBPanel.toggle = savedToggle
    checkEqual(toggles, 1, "浮鈕點擊綁 NBPanel.toggle")

    -- ---------------------------------------------------------------------
    -- 位置持久化：原版 ISLayoutManager ＋ 記憶體 layout.ini，整條序列化往返都跑到。
    -- ---------------------------------------------------------------------
    -- 真的拖一次（框架 setCapture 五件套）：放開那一刻就得落地，不能等遊戲存檔——
    -- 拖完直接 ESC 離開的玩家最多，等 OnPostSave 等於白拖。
    local savedMouseX, savedMouseY = _G.getMouseX, _G.getMouseY
    local mouseX, mouseY = 500, 600
    _G.getMouseX = function() return mouseX end
    _G.getMouseY = function() return mouseY end
    button:setPosition(300, 400)
    button:onMouseDown(0, 0)
    mouseX, mouseY = 560, 640
    button:onMouseMove(60, 40)
    button:onMouseUp(0, 0)
    _G.getMouseX, _G.getMouseY = savedMouseX, savedMouseY
    check(button:getX() == 360 and button:getY() == 440,
        "前提：拖曳確實把浮鈕移到 (360,440)")
    -- 原版 WriteIni 用 pairs 走欄位，欄序不是規格；比對欄本身，不比對順序。
    check(contains(LAYOUT_INI.text, "MinidoracatNBFloatButton")
        and contains(LAYOUT_INI.text, "x=360") and contains(LAYOUT_INI.text, "y=440"),
        "拖曳放開就把落點寫進 layout.ini（不等 OnPostSave 存檔時機）")
    check(not contains(LAYOUT_INI.text, "visible="),
        "保存只寫座標：舊版留下的 visible 欄要清掉（原版會拿它強開／強關浮鈕）")

    -- 下一次開遊戲：重新 ReadIni 再 TryRestore，位置要從那串文字回得來
    button:setPosition(0, 0)
    ISLayoutManager.layouts = nil
    ISLayoutManager.TryRestore("MinidoracatNBFloatButton")
    check(button:getX() == 360 and button:getY() == 440,
        "重讀 layout.ini 之後還原到拖曳落點（序列化往返）")

    -- 可見性不屬於 layout。本 harness 的 Base:setVisible 是 no-op，所以只給浮鈕實例
    -- 單獨接一份真的，才驗得到「還原不碰可見性」。
    button.visible = true
    button.setVisible = function(self, value) self.visible = value end
    button.getIsVisible = function(self) return self.visible end
    button:setVisible(false)
    ISLayoutManager.layouts = nil
    ISLayoutManager.TryRestore("MinidoracatNBFloatButton")
    check(button:getIsVisible() == false,
        "還原只套座標：玩家藏起來的浮鈕不得被 layout 開回來")
    button:setVisible(true)

    -- layout.ini 是玩家改得到的純文字，壞值不得把浮鈕推到摸不到的地方。
    -- inf 特別危險：與 inf 的大小比較永遠不成立，會整條躲過每幀夾限。
    local BAD_COORDS = {
        { text = "x=99999 y=-5", x = 1920 - 40, y = 0, why = "超界數值夾回螢幕內" },
        { text = "x=1e999 y=1e999", x = 360, y = 440, why = "inf 直接拒絕（躲得過夾限）" },
        { text = "x=abc y=10", x = 360, y = 440, why = "非數值直接拒絕，維持現有位置" },
    }
    for _, case in ipairs(BAD_COORDS) do
        button:setPosition(360, 440)
        LAYOUT_INI.text = "[1920x1080]\nMinidoracatNBFloatButton " .. case.text .. "\n"
        ISLayoutManager.layouts = nil
        ISLayoutManager.TryRestore("MinidoracatNBFloatButton")
        check(button:getX() == case.x and button:getY() == case.y,
            "layout.ini 壞值：" .. case.why)
    end

    -- 解析度變更：原版只在 RegisterWindow 那一次 TryRestore，常駐浮鈕得自己重套當前
    -- profile（Core.java:2242-2262 已先更新尺寸才發事件，所以這裡讀到的是新尺寸）。
    local savedScreenW, savedScreenH = SCREEN_WIDTH, SCREEN_HEIGHT
    LAYOUT_INI.text = "[1920x1080]\nMinidoracatNBFloatButton x=300 y=400\n"
        .. "[1280x720]\nMinidoracatNBFloatButton x=100 y=110\n"
    ISLayoutManager.layouts = nil
    SCREEN_WIDTH, SCREEN_HEIGHT = 1280, 720
    NBFloatButton.onResolutionChange()
    check(button:getX() == 100 and button:getY() == 110,
        "換解析度：套用新解析度自己的紀錄，不是沿用舊解析度的座標")

    SCREEN_WIDTH, SCREEN_HEIGHT = 1024, 768
    NBFloatButton.onResolutionChange()
    check(button:getX() == 1024 - 40 - 16 and button:getY() == 768 / 2 - 20,
        "換到沒有紀錄的解析度：回本 MOD 的預設槽位（右緣 16px、垂直居中）")

    button:setVisible(false)
    SCREEN_WIDTH, SCREEN_HEIGHT = 1920, 1080
    NBFloatButton.onResolutionChange()
    check(button:getIsVisible() == false and button:getX() == 300 and button:getY() == 400,
        "解析度事件只動座標：隱藏中的浮鈕維持隱藏")
    button:setVisible(true)
    SCREEN_WIDTH, SCREEN_HEIGHT = savedScreenW, savedScreenH

    -- ensureInstance 是重生／未讀事件的共同入口，不得把玩家拖好的位置重設回預設
    button:setPosition(555, 222)
    check(NBFloatButton.ensureInstance() == button
        and button:getX() == 555 and button:getY() == 222,
        "重複 ensureInstance 不新建浮鈕，也不把拖曳位置重設回預設槽位")

    -- 入口顯示選項（玩家在「選項 > MODS」關掉按鈕）：浮鈕的可見性只聽選項，既有的
    -- 強制顯示路徑（進場、重生、新未讀、換解析度）都不得把玩家藏起來的浮鈕叫回來。
    do
        local savedShow, savedUnreadIds = NBOptions.showButton, NBClient.getUnreadIds
        local shown = false
        NBOptions.showButton = function() return shown end
        local tipOpen = true
        button._tooltipUI = {
            getIsVisible = function() return tipOpen end,
            setVisible = function(_, value) tipOpen = value end,
            removeFromUIManager = function() end,
        }
        NBFloatButton.onOptionsApplied()
        check(button:getIsVisible() == false and tipOpen == false,
            "選項關＋套用：浮鈕立即隱藏，滑鼠提示一併收掉")
        NBClient.getUnreadIds = function() return { "a" } end
        NBFloatButton.onGameStart()
        local createHandlers = Events.OnCreatePlayer.handlers
        for index = 1, #createHandlers do createHandlers[index](0) end
        NBFloatButton.onUnreadChanged({ "a" })
        NBFloatButton.onResolutionChange()
        check(button:getIsVisible() == false and button.unread == true,
            "選項關：進場、重生、新未讀、換解析度都不把浮鈕叫回來（未讀紅點照記）")
        shown = true
        NBFloatButton.onOptionsApplied()
        check(button:getIsVisible() == true, "選項開＋套用：浮鈕立即恢復")

        shown = false
        NBFloatButton.instance = nil
        check(NBFloatButton.ensureInstance() == nil and NBFloatButton.instance == nil,
            "選項關：進場時不建浮鈕")
        shown = true
        _G.getSpecificPlayer = function() return nil end
        NBFloatButton.onOptionsApplied()
        check(NBFloatButton.instance == nil, "主選單（沒有玩家 0）按套用：不建浮鈕")
        _G.getSpecificPlayer = function() return {} end
        NBFloatButton.onOptionsApplied()
        check(NBFloatButton.instance ~= nil, "遊戲中把選項打開：立即建出浮鈕")

        NBFloatButton.instance = button
        button._tooltipUI = nil
        NBOptions.showButton, NBClient.getUnreadIds = savedShow, savedUnreadIds
    end

    -- 家族工具列（Dock，框架 API rev 13）：有能力就登記一個入口、不建浮鈕；
    -- register 回 false 退回浮鈕。框架 Dock 本體由框架 harness 驗，這裡只錄 consumer 給的 spec。
    do
        local ui = MinidoracatUI.v1
        local FW = ui.FloatButton
        local savedNew, savedDock, savedCap = FW.new, ui.Dock, ui.CAPABILITIES.dock
        local savedUnreadIds, savedToggleFn, savedPanel = NBClient.getUnreadIds, NBPanel.toggle, NBPanel.instance
        local created, specs, refreshes, accept = 0, {}, 0, false
        FW.new = function(opts)
            created = created + 1
            return savedNew(opts)
        end
        ui.CAPABILITIES.dock = true
        ui.Dock = {
            register = function(spec)
                specs[#specs + 1] = spec
                return accept
            end,
            refresh = function() refreshes = refreshes + 1 end,
        }

        NBFloatButton.instance = nil
        check(NBFloatButton.ensureInstance() ~= nil and created == 1 and #specs == 1,
            "Dock register 回 false：退回建立浮鈕")

        NBFloatButton.instance = nil
        accept = true
        NBClient.getUnreadIds = function() return { "a" } end
        check(NBFloatButton.ensureInstance() == nil, "Dock 登記成功：ensureInstance 不回浮鈕")
        NBFloatButton.ensureInstance()
        checkEqual(created, 1, "Dock 登記成功：不建立獨立浮鈕")
        checkEqual(#specs, 2, "Dock 只登記一次（重複 ensureInstance 不重登）")
        checkEqual(refreshes, 2, "每次 ensureInstance 都要求 Dock 重算")
        local spec = specs[2]
        check(spec.id == "noticeboard" and spec.order == 20
            and spec.icon == "media/ui/NoticeBoard/nb_megaphone.png", "Dock 入口 id／排序／圖示")
        checkEqual(spec.label(), "[IGUI_MinidoracatNB_PanelTitle]", "Dock 名稱 = 面板標題")
        local savedShow = NBOptions.showButton
        local shown = true
        NBOptions.showButton = function() return shown end
        check(spec.isAvailable() == true, "選項開（預設）：Dock 顯示公告欄入口")
        shown = false
        check(spec.isAvailable() == false, "選項關：Dock 不顯示公告欄入口")
        local beforeApply = refreshes
        NBFloatButton.onOptionsApplied()
        check(refreshes == beforeApply + 1 and created == 1,
            "已登記 Dock 時套用選項：請 Dock 立即重算，不另建浮鈕")
        shown = true
        check(spec.isAvailable() == true, "選項開回來：Dock 入口恢復")
        local unreadNow = #NBClient.getUnreadIds()
        check(unreadNow > 0, "前提：這段 harness 有未讀")
        checkEqual(spec.getBadge(), unreadNow, "有未讀：Dock 徽章是未讀數")
        checkEqual(spec.getStatus(), "[IGUI_MinidoracatNB_UnreadCount]",
            "有未讀：Dock 提示寫未讀幾則")

        NBClient.getUnreadIds = function() return {} end
        local before = refreshes
        NBFloatButton.onUnreadChanged({})
        check(spec.getBadge() == 0 and spec.getStatus() == nil and refreshes > before,
            "未讀清空：Dock 徽章與狀態消失，且要求 Dock 重算")
        before = refreshes
        NBFloatButton.setUnread(3)
        check(spec.getBadge() == 3 and spec.getStatus() == "[IGUI_MinidoracatNB_UnreadCount]"
            and refreshes == before + 1, "setUnread(3)：Dock 徽章 3 並要求重算")

        NBPanel.instance = nil
        check(spec.isActive() == false, "面板未建立：不亮開啟中")
        local visible = true
        NBPanel.instance = { getIsVisible = function() return visible end }
        check(spec.isActive() == true, "面板可見：開啟中")
        visible = false
        check(spec.isActive() == false, "面板關閉：不亮開啟中")
        local toggles = 0
        NBPanel.toggle = function() toggles = toggles + 1 end
        spec.onClick(spec)
        checkEqual(toggles, 1, "Dock 點擊綁 NBPanel.toggle")

        -- 快捷鍵：OnGameBoot 把區段標題與綁定登記進原版 keyBinding 表（MainOptions 從這裡建
        -- 按鍵設定），Dock 的 bind 必須是同一個綁定名，提示才帶得出快捷鍵；兩個名稱在按鍵
        -- 設定畫面都查 UI_optionscreen_binding_<名稱>，四語 UI.json 都要有。
        local savedKeyBinding, savedKeyboard, savedCore = rawget(_G, "keyBinding"), rawget(_G, "Keyboard"), _G.getCore
        _G.keyBinding, _G.Keyboard = {}, { KEY_INSERT = 210 }
        local bootHandlers = Events.OnGameBoot.handlers
        for index = 1, #bootHandlers do bootHandlers[index]() end
        local binds = _G.keyBinding
        check(#binds == 2 and string.sub(binds[1].value, 1, 1) == "[" and binds[1].key == nil
            and binds[2].value == spec.bind and type(binds[2].key) == "number",
            "OnGameBoot 登記區段標題與綁定；Dock 的 bind 就是那個綁定名")
        for _, lang in ipairs({ "EN", "CH", "CN", "JP" }) do
            local fh = io.open(MEDIA_LUA .. "shared/Translate/" .. lang .. "/UI.json", "r")
            local text = fh and fh:read("*a") or ""
            if fh then fh:close() end
            for _, bind in ipairs(binds) do
                local name = string.gsub(bind.value, "[%[%]]", "")
                check(contains(text, '"UI_optionscreen_binding_' .. name .. '"'),
                    lang .. "/UI.json 有按鍵設定名稱 " .. name)
            end
        end

        -- 按鍵：綁定鍵＋有玩家 0 才開關；鍵碼 0（綁定清空時 getKey 也回 0）與其他鍵不動。
        local boundKey = 210
        _G.getCore = function()
            local core = savedCore()
            core.getKey = function(_, name)
                if name == spec.bind then return boundKey end
                return 0
            end
            return core
        end
        local presses = 0
        NBPanel.toggle = function() presses = presses + 1 end
        local keyHandlers = Events.OnKeyPressed.handlers
        local function press(key)
            for index = 1, #keyHandlers do keyHandlers[index](key) end
        end
        press(210)
        checkEqual(presses, 1, "按綁定鍵：開關公告欄")
        press(30)
        checkEqual(presses, 1, "按其他鍵：不動")
        boundKey = 0
        press(0)
        checkEqual(presses, 1, "綁定清空（getKey 回 0）時鍵碼 0 不觸發")
        boundKey = 210
        _G.getSpecificPlayer = function() return nil end
        press(210)
        checkEqual(presses, 1, "沒有玩家 0（主選單）：不開面板")
        _G.getSpecificPlayer = function() return {} end
        shown = false
        press(210)
        checkEqual(presses, 2, "藏起按鈕時快捷鍵照樣開關公告欄")
        _G.keyBinding, _G.Keyboard, _G.getCore = savedKeyBinding, savedKeyboard, savedCore
        NBOptions.showButton = savedShow

        FW.new, ui.Dock, ui.CAPABILITIES.dock = savedNew, savedDock, savedCap
        NBClient.getUnreadIds, NBPanel.toggle, NBPanel.instance = savedUnreadIds, savedToggleFn, savedPanel
        NBFloatButton.instance = button
    end
    _G.getSpecificPlayer = savedGetPlayer

    -- Toast：wrapper 轉發（標題＋色票），動畫落點與換皮前逐位相同
    local FWToast = MinidoracatUI.v1.Toast
    FWToast._resetForTests()
    _G.getTimestampMs = function() return 0 end
    local toast = NBToast.show("hello")
    check(toast ~= nil and toast.titleText == "[IGUI_MinidoracatNB_PanelTitle]",
        "wrapper 帶面板標題進框架 Toast")
    check(NBToast.show("") == nil, "空訊息拒絕（wrapper 前置檢查）")
    local multi = NBToast.show({ "first", "second" })
    check(multi ~= nil and table.concat(multi.lines, " "):find("first second", 1, true) ~= nil,
        "陣列訊息以空白接成一段交給框架（框架折行不認換行字元）")
    -- 避開區：面板開著且展開時回標題列＋工具列的矩形；收合、關著、沒建立時不避
    -- 上面的 _resetForTests 清掉了登記：重新載入 wrapper，攔下它登記的函式
    local avoidFn = nil
    local savedSetAvoid = FWToast.setAvoid
    FWToast.setAvoid = function(owner, fn)
        if owner == "noticeboard" then avoidFn = fn end
    end
    dofile(MEDIA_LUA .. "client/NoticeBoard/NBToast.lua")
    FWToast.setAvoid = savedSetAvoid
    check(avoidFn ~= nil, "NBToast 向框架登記避開公告欄")
    if avoidFn then
        local savedInstance = NBPanel.instance
        local topStrips = 0
        local fake = { isCollapsed = false, contentY = 50,
            getIsVisible = function() return true end,
            getAbsoluteX = function() return 10 end, getAbsoluteY = function() return 20 end,
            getWidth = function() return 800 end,
            bodyTopHeight = function() return topStrips end }
        NBPanel.instance = fake
        local ax, ay, aw, ah = avoidFn()
        check(ax == 10 and ay == 20 and aw == 800 and ah == 50, "面板展開時避開標題列＋工具列")
        topStrips = 64 -- 麵包屑＋更新列：「從頭閱讀」在這一帶，公告更新通知不能蓋住它
        ax, ay, aw, ah = avoidFn()
        check(ah == 50 + 64, "內文上方有更新列／搜尋列時一起避開")
        fake.isCollapsed = true
        check(avoidFn() == nil, "收合時不避")
        fake.isCollapsed = false
        fake.getIsVisible = function() return false end
        check(avoidFn() == nil, "關著時不避")
        NBPanel.instance = nil
        check(avoidFn() == nil, "面板沒建立時不避")
        NBPanel.instance = savedInstance
    end
    patches = {}
    -- 進場第 110ms（ENTER 250ms）：框架 rev 21 起從定位點（x=1802-W，moodle 欄與 Dock 格左邊）右邊 40px 滑進來，
    -- 走了 0.44、alpha 0.44。框架 rev 29 起 W 跟字高放大（字高 stub 18 → 354），舊框架固定 300
    local W = FWToast.currentWidth and FWToast.currentWidth() or 300
    local X = math.floor(1802 - W + 40 - 40 * 0.44)
    _G.getTimestampMs = function() return 110 end
    toast:prerender()
    _G.getTimestampMs = function() return 0 end
    checkEqual(#patches, 2, "Toast 一幀 = 底 + 框")
    check(patches[1].path == "media/ui/MinidoracatUI/mui_round_fill.png" and patches[1].x == X
        and patches[1].y == 60 and patches[1].w == W and patches[1].h == 56,
        "Toast 動畫中的小數 x 必須 floor 後才交給 NinePatchTexture（字高 18：1470.4 → 1470）")
    check(nearly(patches[1].a, 0.85 * 0.44) and nearly(patches[2].a, 0.9 * 0.44),
        "Toast 底／框的 alpha 要乘上動畫 alpha（wrapper 色票 TOAST_BG/TOAST_BORDER）")
    check(patches[2].path == "media/ui/MinidoracatUI/mui_round_border.png" and patches[2].x == X
        and nearly(patches[2].r, 1) and nearly(patches[2].g, 0.85),
        "Toast 框 mui_round_border 染 TOAST_BORDER（琥珀）")
    FWToast._resetForTests()

    _G.NinePatchTexture = nil
    NBSkin.reset()
end)()

-- ---------------------------------------------------------------------------
-- 框架缺席退回（adapter 的 FW == nil 分支）：ARCHITECTURE 三層防線的第 3 層。
-- 在 MinidoracatUI 暫時拔掉的環境下**重新載入** NBSkin，驗 adapter 自己的直角／
-- 方點退回真的會畫、fits 恆 false、且絕不 error——這 30 行退回碼是 adapter 模式
-- 存在的理由，不能只有註解在保證。驗完還原正常綁定供後續段落使用。
-- ---------------------------------------------------------------------------
;(function()
    local savedUI = MinidoracatUI
    local function nearly(a, b) return type(a) == "number" and math.abs(a - b) < 1e-9 end
    MinidoracatUI = nil
    dofile(MEDIA_LUA .. "client/NoticeBoard/NBSkin.lua") -- FW 綁定重算：此環境下為 nil
    local el = { rects = {}, borders = {} }
    el.drawRect = function(_, x, y, w, h, a, r, g, b)
        el.rects[#el.rects + 1] = { x = x, y = y, w = w, h = h, a = a, r = r, g = g, b = b }
    end
    el.drawRectBorder = function(_, x, y, w, h, a, r, g, b)
        el.borders[#el.borders + 1] = { x = x, y = y, w = w, h = h, a = a, r = r, g = g, b = b }
    end
    local okAll = pcall(function()
        NBSkin.fill(el, 1, 2, 300, 50, NBSkin.COLORS.BG_PANEL, false, 0.5)
        NBSkin.border(el, 1, 2, 300, 50, NBSkin.COLORS.BORDER)
        NBSkin.dot(el, 5, 5, 8, NBSkin.COLORS.UNREAD_DOT, NBSkin.COLORS.UNREAD_DOT_OUTLINE)
        NBSkin.reset() -- FW nil 時 reset 也不得炸
    end)
    check(okAll, "框架缺席：fill/border/dot/reset 全程不炸")
    check(#el.rects == 2 and #el.borders == 2,
        "框架缺席：fill→drawRect、border→drawRectBorder、dot→方點＋描邊")
    check(el.rects[1].x == 1 and el.rects[1].w == 300 and nearly(el.rects[1].a, 0.8 * 0.5),
        "框架缺席：退回矩形用相對座標且 alphaScale 有效")
    check(NBSkin.fits(500, 500, false) == false, "框架缺席：fits 恆 false（無貼圖可畫）")
    MinidoracatUI = savedUI
    dofile(MEDIA_LUA .. "client/NoticeBoard/NBSkin.lua") -- 還原：FW 重綁框架
    check(NBSkin.fits(12, 12, false) == true, "還原後 fits 恢復框架夾限（重綁成功哨兵）")
    NBSkin.reset()
end)()

-- ---------------------------------------------------------------------------
-- 新公告提示音：**一批一聲**（不是一則一聲），且沙盒關掉就完全不響。
-- 直接跑 NBPanel.notifyUnread（測試閘，見該行註解）：從 handleContentReady 那端跑要把
-- 整個進場流程 stub 起來，測到的會是 stub 而不是這裡的收斂邏輯。
-- ---------------------------------------------------------------------------
;(function()
    local sounds, toasts, volumes = {}, {}, {}
    _G.getSoundManager = function()
        return {
            playUISound = function(_, name) sounds[#sounds + 1] = name; return 4242 end,
            getUIEmitter = function()
                return { setVolume = function(_, ref, volume)
                    volumes[#volumes + 1] = { ref = ref, volume = volume }
                end, stopSoundLocal = function() end }
            end,
        }
    end
    local realToastShow = NBToast.show
    NBToast.show = function(message) toasts[#toasts + 1] = message end

    local snapshot = { files = {
        { id = "a.md", title = "A", h = "1111" },
        { id = "b.md", title = "B", h = "2222" },
        { id = "c.md", title = "C", h = "3333" },
    } }
    UNREAD_IDS = {}
    -- 這個 harness 的 NBClient.isUnread 綁在建立時的 UNREAD_IDS 表上，重新指派全域不會生效，
    -- 所以改內容而不是換表（下面每段都清乾淨再填）。
    local unread = _G.NBClient.isUnread
    local unreadSet = {}
    _G.NBClient.isUnread = function(fileId) return unreadSet[fileId] == true end

    unreadSet["a.md"], unreadSet["b.md"], unreadSet["c.md"] = true, true, true
    local savedInstance = NBPanel.instance
    NBPanel.instance = nil
    NBPanel.notifyUnread(snapshot, nil)
    checkEqual(#toasts, 1, "一批三則未讀只跳一張 toast")
    check(type(toasts[1]) == "table" and toasts[1][1] == "[IGUI_MinidoracatNB_ToastBatch]"
        and toasts[1][2] == "[IGUI_MinidoracatNB_ToastIncludes]",
        "多則：寫則數＋包含第一則的標題（不寫最新）")
    checkEqual(toasts[1][3], "[IGUI_MinidoracatNB_ToastOpenHint]", "面板沒開：附上開啟快捷鍵")
    checkEqual(#sounds, 1, "同一批通知只播一次提示音（不是每則一次）")
    checkEqual(sounds[1], "MinidoracatNBNotify",
        "提示音必須是 MOD 自帶的音檔名（media/sound/<name>.wav，見 NBPanel 的 NOTIFY_SOUND）")

    sounds, toasts = {}, {}
    NBPanel.notifyUnread(snapshot, { ["b.md"] = true }, { ["a.md"] = "1111", ["c.md"] = "3333" })
    checkEqual(#toasts, 1, "只有內容變更的那一則跳 toast")
    checkEqual(#sounds, 1, "變更一則也只有一聲")
    checkEqual(toasts[1][1], "[IGUI_MinidoracatNB_ToastNewContent]", "上一份快照沒有這個 id：新公告")

    sounds, toasts = {}, {}
    NBPanel.notifyUnread(snapshot, { ["b.md"] = true }, { ["b.md"] = "0000" })
    checkEqual(toasts[1][1], "[IGUI_MinidoracatNB_ToastUpdated]", "上一份快照已有這個 id：公告更新")

    sounds, toasts = {}, {}
    NBPanel.instance = { getIsVisible = function() return true end }
    NBPanel.notifyUnread(snapshot, { ["b.md"] = true }, { ["b.md"] = "0000" })
    checkEqual(#toasts[1], 1, "面板開著：不附開啟快捷鍵")
    NBPanel.instance = nil
    local savedCore = _G.getCore
    _G.getCore = function()
        local core = savedCore()
        core.getKey = function() return 0 end
        return core
    end
    sounds, toasts = {}, {}
    NBPanel.notifyUnread(snapshot, { ["b.md"] = true }, { ["b.md"] = "0000" })
    checkEqual(#toasts[1], 1, "快捷鍵沒綁（鍵碼 0）：不寫開啟提示")
    _G.getCore = savedCore
    NBPanel.instance = savedInstance

    sounds, toasts = {}, {}
    unreadSet["a.md"], unreadSet["b.md"], unreadSet["c.md"] = nil, nil, nil
    NBPanel.notifyUnread(snapshot, nil)
    checkEqual(#toasts, 0, "全部已讀時不跳 toast")
    checkEqual(#sounds, 0, "沒有 toast 就不該有聲音")

    sounds, toasts = {}, {}
    unreadSet["a.md"] = true
    _G.SandboxVars = { MinidoracatNB = { NotifySound = false } }
    NBPanel.notifyUnread(snapshot, nil)
    checkEqual(#toasts, 1, "關掉提示音不影響 toast")
    checkEqual(#sounds, 0, "沙盒 NotifySound = false 時完全不播")

    _G.SandboxVars = { MinidoracatNB = {} }
    NBPanel.notifyUnread(snapshot, nil)
    checkEqual(#sounds, 1, "沒設定 NotifySound 時預設要播（缺值＝預設行為）")

    -- 玩家端音量（NBOptions）：滿音量不呼叫 setVolume（少一次 Java 呼叫）、
    -- 中間值要把 playUISound 回傳的 ref 與 0..1 音量原樣交給 UI emitter、
    -- 0 代表關閉（連 playUISound 都不該呼叫）。
    sounds, toasts, volumes = {}, {}, {}
    SOUND_VOLUME.value = 1
    NBPanel.notifyUnread(snapshot, nil)
    checkEqual(#sounds, 1, "滿音量仍要播")
    checkEqual(#volumes, 0, "滿音量不必呼叫 setVolume")

    sounds, toasts, volumes = {}, {}, {}
    SOUND_VOLUME.value = 0.45
    NBPanel.notifyUnread(snapshot, nil)
    checkEqual(#sounds, 1, "中間音量要播")
    checkEqual(#volumes, 1, "中間音量必須套用一次 setVolume")
    checkEqual(volumes[1].ref, 4242, "setVolume 要用 playUISound 回傳的 instance ref")
    checkEqual(volumes[1].volume, 0.45, "音量要原樣傳給 UI emitter（0..1）")

    sounds, toasts, volumes = {}, {}, {}
    SOUND_VOLUME.value = 0
    NBPanel.notifyUnread(snapshot, nil)
    checkEqual(#toasts, 1, "音量 0 不影響 toast")
    checkEqual(#sounds, 0, "音量 0（或玩家關閉）連 playUISound 都不該呼叫")
    SOUND_VOLUME.value = 1

    -- Select through the actual toolbar menu, then observe the next notification.
    -- 設定視窗（NBSettings）沒載入：「設定」鈕退回語音選單（另附重設大小）。
    local panel = NBPanel:new()
    panel:createChildren()
    checkEqual(_G.NBSettings, nil, "前提：這段 harness 沒有設定視窗")
    panel.settingsButton.onclick(panel, panel.settingsButton)
    local menu = CONTEXT_MENUS.list[#CONTEXT_MENUS.list]
    -- 主選單：5 個語言＋1 個「聲音」入口＋重設大小；聲音在子選單。一串選項只會有一個勾。
    local expectedParams = { "chime", "auto", "CH", "EN", "JP" }
    checkEqual(#menu.options, #expectedParams + 2,
        "voice menu lists five languages, the voice entry, then reset size")
    local resetOption = menu.options[#expectedParams + 2]
    check(resetOption.title == "Reset size"
        and resetOption.callback == NBPanel.resetToDefaultSize and resetOption.target == panel,
        "settings fallback keeps reset size reachable after it left the toolbar")
    for index, code in ipairs(expectedParams) do
        checkEqual(menu.options[index].param, code, "voice languages keep their order")
        checkEqual(menu.options[index].callback, NBPanel.onVoiceLanguageSelected,
            "language rows route to the language handler")
    end
    local actorEntry = menu.options[#expectedParams + 1]
    checkEqual(actorEntry.title, "[IGUI_MinidoracatNB_VoiceActorMenu]",
        "voice entry names the current voice")
    check(actorEntry.callback == nil and actorEntry.subMenu ~= nil,
        "voice entry only opens a submenu (no onSelect, ISContextMenu.lua:164)")
    local actorParams = { "stacy", "yui", "classic" }
    checkEqual(#actorEntry.subMenu.options, #actorParams, "voice submenu lists three voices")
    for index, name in ipairs(actorParams) do
        local option = actorEntry.subMenu.options[index]
        checkEqual(option.param, name, "voices keep the saved-index order")
        checkEqual(option.callback, NBPanel.onVoiceActorSelected, "voice rows route to the voice handler")
        checkEqual(option.title, "[IGUI_MinidoracatNB_VoiceActor_" .. name .. "]",
            "voice rows drop the group prefix inside the submenu")
    end
    local function checkedParams()
        local langs, actors = {}, {}
        local reopened = CONTEXT_MENUS.list[#CONTEXT_MENUS.list]
        for _, option in ipairs(reopened.options) do
            if option.checked then langs[#langs + 1] = option.param end
            if option.subMenu then
                for _, sub in ipairs(option.subMenu.options) do
                    if sub.checked then actors[#actors + 1] = sub.param end
                end
            end
        end
        return langs, actors
    end
    local savedTranslator = _G.Translator
    local gameLanguage = "CN"
    _G.Translator = { getLanguage = function()
        return { name = function() return gameLanguage end }
    end }
    local expectedSounds = {
        chime = "MinidoracatNBNotify", auto = "MinidoracatNBVoiceCHStacy",
        CH = "MinidoracatNBVoiceCHStacy", EN = "MinidoracatNBVoiceENStacy",
        JP = "MinidoracatNBVoiceJPStacy",
    }
    for index = 1, 5 do
        local option = menu.options[index]
        sounds = {}
        option.callback(option.target, option.param)
        checkEqual(sounds[1], expectedSounds[option.param],
            "selecting a voice immediately previews that voice")
        sounds, toasts = {}, {}
        NBPanel.notifyUnread(snapshot, nil)
        checkEqual(sounds[1], expectedSounds[option.param],
            "selected voice controls notification playback")
        panel.settingsButton.onclick(panel, panel.settingsButton)
        local langs, actors = checkedParams()
        check(#langs == 1 and langs[1] == option.param, "reopened menu marks only the selected language")
        check(#actors == 1 and actors[1] == "stacy", "reopened menu marks only the current actor")
    end

    -- 語系 x 聲音全矩陣：CN 共用國語音檔、不支援的遊戲語系退英文、classic 無後綴。
    local actorSuffix = { stacy = "Stacy", yui = "Yui", classic = "" }
    local cases = {
        { pref = "CH", base = "CH" }, { pref = "EN", base = "EN" }, { pref = "JP", base = "JP" },
        { pref = "auto", game = "CH", base = "CH" }, { pref = "auto", game = "CN", base = "CH" },
        { pref = "auto", game = "EN", base = "EN" }, { pref = "auto", game = "JP", base = "JP" },
        { pref = "auto", game = "FR", base = "EN" },
    }
    for _, case in ipairs(cases) do
        for actor, suffix in pairs(actorSuffix) do
            VOICE_PREFERENCE.value, VOICE_ACTOR.value = case.pref, actor
            gameLanguage = case.game or "CN"
            sounds = {}
            NBPanel.notifyUnread(snapshot, nil)
            checkEqual(sounds[1], "MinidoracatNBVoice" .. case.base .. suffix,
                "voice file = language base + actor suffix (" .. case.pref .. "/"
                .. tostring(case.game) .. "/" .. actor .. ")")
        end
    end
    VOICE_PREFERENCE.value, VOICE_ACTOR.value = "chime", "yui"
    sounds = {}
    NBPanel.notifyUnread(snapshot, nil)
    checkEqual(sounds[1], "MinidoracatNBNotify", "chime ignores the actor")

    -- 選聲音：存檔、原提示音自動切到「自動」、確認 toast、立刻試聽新聲音。
    gameLanguage = "CN"
    VOICE_PREFERENCE.value, VOICE_ACTOR.value, VOICE_ACTOR.saves = "chime", "stacy", 0
    panel.settingsButton.onclick(panel, panel.settingsButton)
    local yui = CONTEXT_MENUS.list[#CONTEXT_MENUS.list].options[6].subMenu.options[2]
    sounds, toasts = {}, {}
    yui.callback(yui.target, yui.param)
    checkEqual(VOICE_ACTOR.saves, 1, "picking an actor saves it")
    checkEqual(VOICE_ACTOR.value, "yui", "picked actor becomes current")
    checkEqual(VOICE_PREFERENCE.value, "auto", "picking an actor while on chime switches to auto")
    checkEqual(toasts[#toasts], "[IGUI_MinidoracatNB_VoiceActorSelected]", "actor pick confirms")
    checkEqual(sounds[1], "MinidoracatNBVoiceCHYui", "actor pick previews the new voice")
    panel.settingsButton.onclick(panel, panel.settingsButton)
    local langs, actors = checkedParams()
    check(#langs == 1 and langs[1] == "auto", "reopened menu shows the auto switch")
    check(#actors == 1 and actors[1] == "yui", "reopened menu marks the picked actor")
    VOICE_PREFERENCE.value = "JP"
    sounds, toasts = {}, {}
    NBPanel.onVoiceActorSelected(panel, "classic")
    checkEqual(VOICE_PREFERENCE.value, "JP", "explicit voice language survives an actor pick")
    checkEqual(sounds[1], "MinidoracatNBVoiceJP", "classic previews the original file")
    VOICE_ACTOR.allow = false
    sounds, toasts = {}, {}
    NBPanel.onVoiceActorSelected(panel, "stacy")
    checkEqual(toasts[1], "[IGUI_MinidoracatNB_VoiceActorSaveFailed]", "failed actor save is visible")
    checkEqual(sounds[1], "MinidoracatNBVoiceJPStacy", "failed save still previews the live choice")
    VOICE_ACTOR.allow = true

    VOICE_PREFERENCE.value = "auto"
    SOUND_VOLUME.value = 0
    sounds = {}
    NBPanel.notifyUnread(snapshot, nil)
    checkEqual(#sounds, 0, "voice selection cannot bypass player mute")
    SOUND_VOLUME.value = 1
    _G.SandboxVars = { MinidoracatNB = { NotifySound = false } }
    NBPanel.notifyUnread(snapshot, nil)
    checkEqual(#sounds, 0, "voice selection cannot bypass server mute")
    VOICE_PREFERENCE.value, VOICE_ACTOR.value = "chime", "stacy"
    _G.Translator = savedTranslator

    -- 音效系統整個壞掉（getSoundManager 拋錯）不得讓通知跟著失敗。
    sounds, toasts = {}, {}
    _G.getSoundManager = function() error("no sound device") end
    _G.SandboxVars = {}
    NBPanel.notifyUnread(snapshot, nil)
    checkEqual(#toasts, 1, "音效拋錯時 toast 仍要照跳")

    _G.NBClient.isUnread = unread
    NBToast.show = realToastShow
    _G.getSoundManager = nil
    _G.SandboxVars = {}
end)()

-- 伺服器語音包：「自動」（含沒選過）優先播服主包裡的 NBCore.SERVER_VOICE_SOUND；
-- 那個名稱播不出來（回 0）退回內建語音；玩家明確選的語言與原提示音不受影響；
-- 選單的「自動」標示跟著包在不在切換。偵測走 GameSounds 的 clip 檔名，不必真的播。
;(function()
    local sounds, failing = {}, {}
    _G.getSoundManager = function()
        return {
            playUISound = function(_, name)
                sounds[#sounds + 1] = name
                return failing[name] and 0 or 4242
            end,
            getUIEmitter = function()
                return { setVolume = function() end, stopSoundLocal = function() end }
            end,
        }
    end
    local packFile = "media/sound/" .. NBCore.SERVER_VOICE_SOUND .. ".wav"
    _G.GameSounds = { getSound = function(name)
        return { getRandomClip = function()
            return { getFile = function()
                if name == NBCore.SERVER_VOICE_SOUND then return packFile end
                return nil
            end }
        end }
    end }
    local savedTranslator = _G.Translator
    _G.Translator = { getLanguage = function() return { name = function() return "EN" end } end }
    local realToastShow = NBToast.show
    NBToast.show = function() end
    local unread = _G.NBClient.isUnread
    _G.NBClient.isUnread = function() return true end
    _G.SandboxVars = {}
    local snapshot = { files = { { id = "a.md", title = "A", h = "1111" } } }

    VOICE_PREFERENCE.value, VOICE_ACTOR.value = "auto", "stacy"
    NBPanel.notifyUnread(snapshot, nil)
    checkEqual(table.concat(sounds, ","), NBCore.SERVER_VOICE_SOUND,
        "auto plays only the server voice pack when the server ships one")

    sounds, failing = {}, { [NBCore.SERVER_VOICE_SOUND] = true }
    NBPanel.notifyUnread(snapshot, nil)
    checkEqual(table.concat(sounds, ","), NBCore.SERVER_VOICE_SOUND .. ",MinidoracatNBVoiceENStacy",
        "a server voice that cannot play (ref 0) falls back to the built-in auto voice")
    failing = {}

    local explicit = { CH = "MinidoracatNBVoiceCHStacy", EN = "MinidoracatNBVoiceENStacy",
        JP = "MinidoracatNBVoiceJPStacy", chime = "MinidoracatNBNotify" }
    for pref, expected in pairs(explicit) do
        VOICE_PREFERENCE.value, sounds = pref, {}
        NBPanel.notifyUnread(snapshot, nil)
        checkEqual(table.concat(sounds, ","), expected,
            "an explicit choice (" .. pref .. ") keeps its own sound over the server voice")
    end

    VOICE_PREFERENCE.value = "auto"
    local panel = NBPanel:new()
    panel:createChildren()
    panel.settingsButton.onclick(panel, panel.settingsButton)
    local menu = CONTEXT_MENUS.list[#CONTEXT_MENUS.list]
    checkEqual(menu.options[2].param, "auto", "auto stays the second voice choice")
    checkEqual(menu.options[2].title, "[IGUI_MinidoracatNB_Voice_auto_server]",
        "auto names the server voice while the server ships one")

    packFile = nil
    sounds = {}
    NBPanel.notifyUnread(snapshot, nil)
    checkEqual(table.concat(sounds, ","), "MinidoracatNBVoiceENStacy",
        "without a server voice pack, auto keeps the built-in voice")
    panel.settingsButton.onclick(panel, panel.settingsButton)
    menu = CONTEXT_MENUS.list[#CONTEXT_MENUS.list]
    checkEqual(menu.options[2].title, "[IGUI_MinidoracatNB_Voice_auto]",
        "auto keeps its usual label without a server voice pack")

    VOICE_PREFERENCE.value, VOICE_ACTOR.value = "chime", "stacy"
    _G.Translator = savedTranslator
    _G.NBClient.isUnread = unread
    NBToast.show = realToastShow
    _G.GameSounds = nil
    _G.getSoundManager = nil
end)()

-- findLinkAt 吃**內容座標**：兩個呼叫端（getMouseX/Y 與 onMouseUp 參數）給的座標
-- 都已扣掉捲動（ISUIElement.lua:339-350、UIElement.java:1311-1321），這裡不得再加
-- getYScroll() 補償。踩過：加了一次 → 捲動後判定區上移，「要在連結上方才觸發」。
;(function()
    local panel = NBPanel:new()
    panel.linkHitRegions = {
        {
            url = "https://discord.gg/Gur2V67",
            segments = { { x1 = 10, x2 = 50, y1 = 100, y2 = 110 } },
        },
    }
    -- 模擬捲動中的 richText：getYScroll 回傳 -50（往下捲了 50px）
    panel.richText = { getYScroll = function() return -50 end }

    local hit = panel:findLinkAt(20, 105)
    check(hit ~= nil and hit.url == "https://discord.gg/Gur2V67",
        "內容座標直接命中，不受捲動影響")
    check(panel:findLinkAt(20, 55) == nil,
        "舊實作（加 scrollY）會在文字上方 50px 誤命中——不得復發")
    check(panel:findLinkAt(20, 130) == nil, "區域外不命中")
end)()

-- 行內連結的點擊區，跑在真的 paginate 上：區域只能覆蓋連結文字本身的 chunk
-- （同一視覺行上的前後文字不得命中），折行的連結要有多個 segment，粗體內的連結照樣成立。
-- chunk 範圍來自 NBLinkRichTextPanel:processCommand 記下的 <NBLINK:n>／<NBLINKEND:n> 索引。
-- 幾何常數：每字 8px、行高 18px、marginLeft 20、marginTop 10、可用寬 570px（見檔頭 stub）。
;(function()
    local function layout(markdown)
        local owner = NBPanel:new()
        local richText = newRichText()
        owner.richText = richText
        richText.owner = owner
        local parsed = MDParser.parse(markdown)
        owner.currentParsed = parsed
        richText.text = owner:preflightImages(parsed)
        local ok, pageError = richText:paginate()
        check(ok, "paginate 拋錯：" .. tostring(pageError))
        return owner, richText
    end

    -- 同一行：`before␣` 佔 7 字 = 56px，連結 "Site" 從 x=20+56=76 到 108
    local owner, richText = layout("before [Site](https://a.example) after")
    checkEqual(#owner.linkHitRegions, 1, "行內連結必須建出一個點擊區")
    local region = owner.linkHitRegions[1]
    checkEqual(region.url, "https://a.example", "點擊區 URL 錯誤")
    checkEqual(#region.segments, 1, "沒折行的連結只有一個 segment")
    checkEqual(region.segments[1].x1, 76, "連結 segment 左緣錯誤（前文寬度沒算進去）")
    checkEqual(region.segments[1].x2, 108, "連結 segment 右緣錯誤")
    checkEqual(region.segments[1].y1, 10, "連結 segment 上緣錯誤")
    checkEqual(region.segments[1].y2, 28, "連結 segment 下緣錯誤")
    check(owner:findLinkAt(90, 15) ~= nil, "連結文字上必須命中")
    check(owner:findLinkAt(30, 15) == nil, "同一行的前文不得命中（舊版整行判定會誤中）")
    check(owner:findLinkAt(130, 15) == nil, "同一行的後文不得命中")
    -- hover 變色只動連結文字的 chunk：多含一個空 chunk 會把它的 rgb 一起改掉，
    -- render 的顏色延續（ISRichTextPanel.lua:617-621）會讓後文跟著變色
    checkEqual(#region.indices, 1, "hover 索引只能含連結文字的 chunk")
    checkEqual(richText.lines[region.indices[1]], "Site", "hover 索引指到的 chunk 不是連結文字")

    -- 折行：15 個 "word" 以空白相連超過 570px，引擎在 chunk 內換行 -> 兩個 segment、兩個 y
    local words = {}
    local wordIndex
    for wordIndex = 1, 15 do
        words[wordIndex] = "word"
    end
    owner = layout("[" .. table.concat(words, " ") .. "](https://b.example)")
    checkEqual(#owner.linkHitRegions, 1, "折行的連結仍是同一個點擊區")
    region = owner.linkHitRegions[1]
    checkEqual(#region.segments, 2, "折行的連結必須有兩個 segment")
    check(region.segments[1].y1 < region.segments[2].y1, "第二個 segment 必須在下一行")
    checkEqual(region.segments[2].x1, 20, "折行後的 segment 從行首開始")
    check(owner:findLinkAt(25, region.segments[2].y1 + 2) ~= nil, "第二行的連結文字必須命中")

    -- 粗體內的連結（舊版會把粗體切成兩行）：連結照常可點，且前後粗體文字不命中
    owner = layout("**see [here](https://c.example) now**")
    checkEqual(#owner.linkHitRegions, 1, "粗體內的連結必須建出點擊區")
    region = owner.linkHitRegions[1]
    -- `see␣` = 4 字 = 32px -> 連結 "here" 從 20+32=52 到 84
    checkEqual(region.segments[1].x1, 52, "粗體內連結的左緣錯誤")
    checkEqual(region.segments[1].x2, 84, "粗體內連結的右緣錯誤")
    check(owner:findLinkAt(30, 15) == nil, "粗體的前半段不得命中")

    -- 同一行兩個連結：各自獨立、順序與 links[] 對齊
    owner = layout("[a](https://a.example) x [b](https://b.example)")
    checkEqual(#owner.linkHitRegions, 2, "兩個連結要有兩個點擊區")
    checkEqual(owner.linkHitRegions[1].url, "https://a.example", "第一個點擊區順序錯誤")
    checkEqual(owner.linkHitRegions[2].url, "https://b.example", "第二個點擊區順序錯誤")
    check(owner.linkHitRegions[1].segments[1].x2 <= owner.linkHitRegions[2].segments[1].x1,
        "兩個點擊區不得重疊")

    -- 有序清單項內的連結：編號 "1." 與連結之間的 NBSP 讓連結不貼著編號
    owner = layout("1. [Site](https://a.example)")
    checkEqual(#owner.linkHitRegions, 1, "清單項內的連結必須建出點擊區")
    -- INDENT:20 + "1.␣"（3 字 = 24px）-> 連結從 20+20+24=64 起
    checkEqual(owner.linkHitRegions[1].segments[1].x1, 64, "清單項內連結的左緣錯誤")
end)()

-- 連結 hover 提示（NBPanel:renderLinkTooltip）：顯示完整網址、過長截斷、邊界 clamp。
-- 直接呼叫 renderLinkTooltip 而不跑整個 render：這裡要驗的是提示框自己的幾何與文字，
-- 不是 render 的其他部分（那些已在上面的 stencil／頁籤測試涵蓋）。
;(function()
    local panel = NBPanel:new()
    panel.isCollapsed = false
    panel.width, panel.height = 400, 300
    panel.contentState = "ready"

    local rects, texts = {}, {}
    panel.drawRect = function(_, x, y, w, h) rects[#rects + 1] = { x = x, y = y, w = w, h = h } end
    panel.drawRectBorder = function() end
    panel.drawText = function(_, str, x, y) texts[#texts + 1] = { str = str, x = x, y = y } end

    local hovered = nil
    panel.getHoveredLink = function() return hovered end
    local mouseX, mouseY = 0, 0
    panel.getMouseX = function() return mouseX end
    panel.getMouseY = function() return mouseY end
    local function reset() rects, texts = {}, {} end

    -- 無 hover：一筆都不該畫
    reset()
    panel:renderLinkTooltip()
    checkEqual(#texts, 0, "沒有 hover 的連結時不畫提示")
    checkEqual(#rects, 0, "沒有 hover 的連結時不畫提示底")

    -- hover：顯示完整網址（含底框）
    hovered = { url = "https://discord.gg/Gur2V67" }
    mouseX, mouseY = 40, 50
    reset()
    panel:renderLinkTooltip()
    checkEqual(#texts, 1, "hover 連結時畫出一段提示文字")
    checkEqual(texts[1].str, "https://discord.gg/Gur2V67", "提示顯示完整網址")
    check(#rects >= 1, "提示要有底框（框架缺席時 Skin.fill 退 drawRect）")
    checkEqual(texts[1].x, 40 + 12 + 6, "提示文字 x = 游標 +12 偏移 +6 padding")

    -- 摺疊時跳過：Skin.fill/border 沒有 isCollapsed 守衛，靠這裡擋
    panel.isCollapsed = true
    reset()
    panel:renderLinkTooltip()
    checkEqual(#texts, 0, "面板摺疊時不畫連結提示")
    panel.isCollapsed = false

    -- 過長網址截斷：stub 的 MeasureStringX = 字數 × 8，maxWidth = 400 - 6*2 - 8 = 380
    -- → 可容納 47 字元；截斷後長度含 "..." 不得超過該上限
    local longUrl = "https://example.com/" .. string.rep("a", 120)
    hovered = { url = longUrl }
    reset()
    panel:renderLinkTooltip()
    checkEqual(#texts, 1, "過長網址仍畫出提示")
    check(string.len(texts[1].str) < string.len(longUrl), "過長網址要被截斷")
    check(string.sub(texts[1].str, -3) == "...", "截斷後補省略號")
    check(string.len(texts[1].str) * 8 <= 380, "截斷後寬度不超過可用寬度")
    checkEqual(string.sub(texts[1].str, 1, 20), "https://example.com/", "截斷從尾端砍，網域保留")

    -- 快取：同一網址重畫不重算（換網址才更新）
    local firstText = texts[1].str
    reset()
    panel:renderLinkTooltip()
    checkEqual(texts[1].str, firstText, "同一網址的截斷結果一致（走快取）")

    -- 右邊界 clamp：游標貼近右緣時提示不得超出面板
    hovered = { url = "https://discord.gg/Gur2V67" }
    mouseX, mouseY = 395, 50
    reset()
    panel:renderLinkTooltip()
    local box = rects[#rects]
    check(box.x + box.w <= panel.width - 4, "提示框不超出面板右緣")
    check(box.x >= 4, "提示框不超出面板左緣")

    -- 下方空間不足時翻到游標上方
    mouseX, mouseY = 40, 295
    reset()
    panel:renderLinkTooltip()
    box = rects[#rects]
    check(box.y < 295, "下方空間不足時提示翻到游標上方")
end)()

-- ---------------------------------------------------------------------------
-- A 款文件樹側欄：分類展開／收合、未讀聚合、選取保存、強制收合與偏好。
-- 用真的 ISScrollingListBox（上方 dofile 原版）：items／rowAt／捲動高度都是引擎的，
-- 這裡驗的是 NBPanel 疊在上面的模型與繪製。
-- ---------------------------------------------------------------------------
;(function()
    local function newSidebarPanel()
        local panel = NBPanel:new()
        panel:createChildren()
        panel.resizeWidget = { getIsVisible = function() return true end }
        return panel
    end

    local function file(id, title, category, content)
        return { id = id, title = title, category = category, h = id,
            content = content or ("# " .. title) }
    end

    local function kinds(panel)
        local result = {}
        local index
        for index = 1, #panel.docTree.items do
            local entry = panel.docTree.items[index].item
            result[index] = entry.kind .. ":" .. (entry.kind == "category"
                and entry.key or entry.id)
        end
        return table.concat(result, ",")
    end

    -- 舊版 server 的快照：沒有 categories、files 也沒有 category 欄位。
    local legacy = { sid = "s", files = {
        file("alpha", "Alpha"), file("beta", "Beta"),
    } }
    local panel = newSidebarPanel()
    panel:setSnapshot(legacy, nil)
    checkEqual(kinds(panel), "category:,file:alpha,file:beta",
        "舊快照（無 categories／category）顯示單一語系根層分類，公告全掛在它底下")
    checkEqual(panel.docTree.items[1].item.label, "[IGUI_MinidoracatNB_CategoryRoot]",
        "根層分類用翻譯 key，不是硬寫的字面文字")
    checkEqual(panel.selectedFileId, "alpha", "沒有 preferredId 時選第一份公告")
    check(panel:selectFile("beta", false), "舊快照的每一份公告都選得到")
    checkEqual(panel.selectedFileId, "beta", "選取以裸檔名保存")

    -- 伺服器分類：order 依 snapshot.categories，空分類不顯示，未宣告的分類補在最後。
    local snapshot = { sid = "s",
        categories = {
            { key = "10_rules", label = "Rules" },
            { key = "20_events", label = "Events" },
            { key = "90_empty", label = "Empty" },
        },
        files = {
            file("welcome", "Welcome", ""),
            file("rule1", "No griefing", "10_rules"),
            file("rule2", "Base rules", "10_rules"),
            file("party", "Summer party", "20_events"),
            file("stray", "Stray notice", "99_undeclared"),
        } }
    panel = newSidebarPanel()
    panel:setSnapshot(snapshot, nil)
    checkEqual(kinds(panel),
        "category:,file:welcome,category:10_rules,file:rule1,file:rule2,"
            .. "category:20_events,file:party,category:99_undeclared,file:stray",
        "順序：語系根層 -> snapshot 宣告的分類 -> 未宣告的漏網分類；空分類整列不出現")
    checkEqual(panel.docTree.items[3].item.label, "Rules",
        "伺服器分類用 snapshot 給的 label")
    checkEqual(panel.docTree.items[8].item.label, "99_undeclared",
        "沒有 label 的分類退回 key，服主看得出是哪個目錄")

    -- 展開／收合：分類列點擊只切換展開，不改選取
    panel:selectFile("rule2", false)
    checkEqual(panel.selectedFileId, "rule2", "先選一份 10_rules 底下的公告")
    panel:onTreeRowClicked(panel.docTree.items[3].item)
    checkEqual(kinds(panel),
        "category:,file:welcome,category:10_rules,category:20_events,file:party,"
            .. "category:99_undeclared,file:stray",
        "收合分類後它底下的公告列整批消失（重建可見 items，不是設 height=0）")
    checkEqual(panel.selectedFileId, "rule2", "點分類列不得改變選取的公告")
    checkEqual(panel.docTree.selected, -1, "選取的公告被收起來時 listbox 沒有選中列")
    panel:onTreeRowClicked(panel.docTree.items[3].item)
    checkEqual(kinds(panel),
        "category:,file:welcome,category:10_rules,file:rule1,file:rule2,"
            .. "category:20_events,file:party,category:99_undeclared,file:stray",
        "再點一次展開回來")
    checkEqual(panel.docTree.selected, 5, "展開後 listbox 的 selected 對回選取的公告")

    -- 收合的分類裡有 preferredId：setSnapshot 必須展開父分類再選
    panel:onTreeRowClicked(panel.docTree.items[3].item)
    check(panel.docTree.items[4].item.kind == "category", "10_rules 現在是收合狀態")
    panel:setSnapshot(snapshot, "rule1")
    checkEqual(panel.selectedFileId, "rule1", "preferredId 被選中")
    checkEqual(kinds(panel),
        "category:,file:welcome,category:10_rules,file:rule1,file:rule2,"
            .. "category:20_events,file:party,category:99_undeclared,file:stray",
        "preferredId 落在收合分類時，父分類必須被展開")

    -- 手動收合記到下次進場：上面三次點分類列（收、開、收）各寫一次；setSnapshot 為了露出
    -- preferredId 的自動展開不是玩家的意思，不改那份紀錄。
    local writes = COLLAPSED_PREFERENCE.writes
    checkEqual(writes[#writes].keys, "10_rules", "點分類列寫的是那個分類的鍵")
    checkEqual(writes[#writes].collapsed, true, "最後一次點擊是收合")
    checkEqual(writes[#writes - 1].collapsed, false, "手動展開要把紀錄清掉")
    checkEqual(COLLAPSED_PREFERENCE.keys["10_rules"], true,
        "revealFile 的自動展開不得清掉手動收合的紀錄")
    COLLAPSED_PREFERENCE.remember = true
    panel = newSidebarPanel()
    panel:setSnapshot(snapshot, nil)
    checkEqual(kinds(panel),
        "category:,file:welcome,category:10_rules,category:20_events,file:party,"
            .. "category:99_undeclared,file:stray",
        "新面板第一次見到分類時照上次的手動收合，其餘照舊展開")
    -- 全部收合／全部展開整批只寫一次
    local before = #writes
    panel:onCollapseAllCategories()
    checkEqual(#writes, before + 1, "全部收合只寫一次檔")
    checkEqual(writes[#writes].keys, "|10_rules|20_events|99_undeclared",
        "全部收合記下目前存在的每個分類（語系根層的鍵是空字串）")
    panel:onExpandAllCategories()
    checkEqual(writes[#writes].collapsed, false, "全部展開把紀錄清掉")
    checkEqual(next(COLLAPSED_PREFERENCE.keys), nil, "全部展開後沒有任何分類留著收合紀錄")
    -- 第一個分類被玩家收合：開面板的預設選取不得把它攤開，改選第一個展開中分類的第一份
    COLLAPSED_PREFERENCE.keys[""] = true
    panel = newSidebarPanel()
    panel:setSnapshot(snapshot, nil)
    checkEqual(panel.selectedFileId, "rule1", "預設選取跳過玩家收合的分類")
    checkEqual(kinds(panel),
        "category:,category:10_rules,file:rule1,file:rule2,category:20_events,file:party,"
            .. "category:99_undeclared,file:stray",
        "第一個分類照上次的收合，不因為開面板被攤開")
    -- 全部收合：目錄維持玩家留下的樣子，內文照樣有第一份可看
    COLLAPSED_PREFERENCE.keys["10_rules"], COLLAPSED_PREFERENCE.keys["20_events"] = true, true
    COLLAPSED_PREFERENCE.keys["99_undeclared"] = true
    panel = newSidebarPanel()
    panel:setSnapshot(snapshot, nil)
    checkEqual(kinds(panel), "category:,category:10_rules,category:20_events,category:99_undeclared",
        "全部收合時開面板不攤開任何分類")
    checkEqual(panel.selectedFileId, "welcome", "全部收合時內文顯示整份清單的第一份")
    COLLAPSED_PREFERENCE.keys[""], COLLAPSED_PREFERENCE.keys["10_rules"] = nil, nil
    COLLAPSED_PREFERENCE.keys["20_events"], COLLAPSED_PREFERENCE.keys["99_undeclared"] = nil, nil
    COLLAPSED_PREFERENCE.remember = false

    -- 未讀聚合：分類的紅點是子項的 OR，收合起來也還在
    UNREAD_IDS = {}
    UNREAD_IDS.rule2 = true
    panel = newSidebarPanel()
    panel:setSnapshot(snapshot, nil)
    checkEqual(panel.docTree.items[3].item.unread, true, "有未讀子項的分類要亮紅點")
    checkEqual(panel.docTree.items[5].item.unread, true, "未讀的公告列自己也亮紅點")
    checkEqual(panel.docTree.items[6].item.unread, false, "沒有未讀子項的分類不亮")
    panel:onTreeRowClicked(panel.docTree.items[3].item)
    checkEqual(panel.docTree.items[3].item.unread, true,
        "分類收合後紅點仍在（否則未讀會整批消失在看不見的地方）")
    panel:onTreeRowClicked(panel.docTree.items[3].item)

    -- markRead 之後紅點立刻消失，且不重建（捲動位置不被洗掉）
    READ_MARKS = {}
    panel:selectFile("rule2", true)
    checkEqual(READ_MARKS[1], "rule2", "選取時 markRead 走裸檔名")
    checkEqual(panel.docTree.items[5].item.unread, false, "markRead 後公告列的紅點立刻消失")
    checkEqual(panel.docTree.items[3].item.unread, false, "最後一個未讀清掉後分類紅點也跟著滅")
    UNREAD_IDS = {}

    -- 同篇更新（2026-12-12 實機重現 update-read-sp）：開著看的這篇被改了
    panel = newSidebarPanel()
    panel:setSnapshot(snapshot, "rule2")
    local scrollY = -500
    panel.richText.getYScroll = function() return scrollY end
    panel.richText.setYScroll = function(_, value) scrollY = value end
    READ_MARKS = {}
    panel:setSnapshot(snapshot, nil, { rule2 = true })
    checkEqual(#READ_MARKS, 0, "正在看的這篇被更新：不替玩家標已讀")
    check(panel.updatedFileId == "rule2" and panel:isShowingUpdate(), "正在看的這篇被更新：亮更新列")
    checkEqual(scrollY, -500, "正在看的這篇被更新：捲動位置不動")
    checkEqual(panel:bodyTopHeight(), panel:breadcrumbHeight() + panel.updateRowHeight,
        "帶狀區在麵包屑下多一列更新列")
    panel:setSnapshot(snapshot, nil, { rule1 = true })
    check(#READ_MARKS == 0 and panel:isShowingUpdate(), "別篇更新：這篇的提示還在，不被順手標已讀")
    panel:onReadFromTop()
    checkEqual(READ_MARKS[#READ_MARKS], "rule2", "從頭閱讀：標成已讀")
    checkEqual(scrollY, 0, "從頭閱讀：捲回開頭")
    check(panel.updatedFileId == nil and not panel:isShowingUpdate(), "從頭閱讀：更新列消失")
    checkEqual(panel:bodyTopHeight(), panel:breadcrumbHeight(), "從頭閱讀：帶狀區只剩麵包屑")
    -- 更新列亮著時再點一次同一篇（或「下一則未讀」繞回自己）：一樣算從頭讀，捲回開頭
    scrollY = -500
    panel:setSnapshot(snapshot, nil, { rule2 = true })
    READ_MARKS = {}
    panel:selectFile("rule2", true)
    check(READ_MARKS[1] == "rule2" and panel.updatedFileId == nil, "重選更新中的這篇：標已讀、更新列消失")
    checkEqual(scrollY, 0, "重選更新中的這篇：捲回開頭（不停在舊版的位置）")
    -- 已讀存不下來：更新列留著，從頭閱讀可以再試
    scrollY = -500
    panel:setSnapshot(snapshot, nil, { rule2 = true })
    local realMarkRead = NBClient.markRead
    NBClient.markRead = function() return false end
    panel:onReadFromTop()
    check(panel:isShowingUpdate(), "已讀存檔失敗：更新列不消失")
    NBClient.markRead = realMarkRead
    panel:onReadFromTop()
    check(not panel:isShowingUpdate(), "再按一次從頭閱讀：存成功才清掉")
    -- 收合中被更新：看不到內文，跟關著一樣不標已讀；展開就看到更新列
    panel.isCollapsed = true
    READ_MARKS = {}
    panel:setSnapshot(snapshot, nil, { rule2 = true })
    check(#READ_MARKS == 0 and panel:isShowingUpdate(), "收合時被更新：不標已讀、更新列留著")
    -- 收合中選的那篇被刪：退回預設的那篇，一樣不替玩家標已讀
    local withoutRule2 = { sid = snapshot.sid, categories = snapshot.categories, files = {} }
    for index = 1, #snapshot.files do
        if snapshot.files[index].id ~= "rule2" then
            withoutRule2.files[#withoutRule2.files + 1] = snapshot.files[index]
        end
    end
    panel:setSnapshot(withoutRule2, nil, {})
    check(panel.selectedFileId ~= nil and panel.selectedFileId ~= "rule2" and #READ_MARKS == 0,
        "收合中選的那篇被刪：改選預設那篇但不標已讀")
    panel:setSnapshot(snapshot, "rule2", {})
    panel.isCollapsed = false
    -- 換語言（changed = nil）：舊語言的更新提示不帶到新內容
    panel:setSnapshot(snapshot, nil, nil)
    check(panel.updatedFileId == nil and not panel:isShowingUpdate(), "換語言：更新提示清掉")
    -- 面板關著時被更新：不標已讀；打開時才算讀過，並從開頭顯示新內容
    local shown = false
    panel.getIsVisible = function() return shown end
    scrollY = -500
    READ_MARKS = {}
    panel:setSnapshot(snapshot, nil, { rule2 = true })
    checkEqual(#READ_MARKS, 0, "面板關著時被更新：不標已讀（打開才算讀過）")
    check(panel.updatedFileId == "rule2", "面板關著時被更新：記著這篇被更新")
    shown = true
    panel:setVisible(true)
    checkEqual(READ_MARKS[1], "rule2", "打開面板：標成已讀")
    check(panel.updatedFileId == nil, "打開面板：更新提示清掉")
    checkEqual(scrollY, 0, "打開面板：從開頭顯示新內容")
    panel.getIsVisible = nil
    READ_MARKS = {}

    -- 經 onContentReady 的整條路（handleContentReady）：首次載入與換語言不算更新，內容變了才算
    do
        local savedInstance, savedSession = NBPanel.instance, NBPanel.session
        local savedSwitch = NBClient.consumeLanguageSwitch
        local switched = false
        NBClient.consumeLanguageSwitch = function()
            local value = switched
            switched = false
            return value
        end
        panel = newSidebarPanel()
        panel.getIsVisible = function() return true end
        NBPanel.instance = panel
        NBPanel.session = { startedAtMs = 0, waiting = false, timedOut = false, contentReceived = false,
            hashes = {}, imageReadyVersion = 0 }
        NBPanel.onContentReady(snapshot)
        panel:selectFile("rule2", true)
        check(panel.updatedFileId == nil, "onContentReady 首次載入：不算更新")
        local edited = { sid = "s", categories = snapshot.categories, files = {} }
        for index = 1, #snapshot.files do
            local source = snapshot.files[index]
            edited.files[index] = { id = source.id, title = source.title, category = source.category,
                h = source.h, content = source.content }
        end
        edited.files[3].h, edited.files[3].content = "rule2-v2", "# Base rules v2"
        READ_MARKS = {}
        NBPanel.onContentReady(edited)
        check(panel:isShowingUpdate() and #READ_MARKS == 0, "onContentReady：正在看的這篇內容變了就亮更新列")
        switched = true
        NBPanel.onContentReady(snapshot)
        check(panel.updatedFileId == nil and not panel:isShowingUpdate(),
            "onContentReady 換語言：舊語言的更新提示清掉")
        NBPanel.instance, NBPanel.session = savedInstance, savedSession
        NBClient.consumeLanguageSwitch = savedSwitch
        READ_MARKS = {}
    end

    -- 側欄幾何：min(floor(width*0.32), 320)；<640 強制收合，所以最窄是 204
    panel = newSidebarPanel()
    panel.width = 500
    checkEqual(panel:sidebarWidth(), 0, "寬度 <640 強制收合，側欄寬 0")
    check(panel:isSidebarForcedCollapsed(), "500px 屬於強制收合區間")
    panel.width = 640
    checkEqual(panel:sidebarWidth(), 204, "640px 剛好不強制收合：floor(640*0.32)=204")
    panel.width = 900
    checkEqual(panel:sidebarWidth(), 288, "900px：floor(900*0.32)=288 還沒到上限")
    panel.width = 2000
    checkEqual(panel:sidebarWidth(), 320, "2000px：floor(2000*0.32)=640 被上限 320 夾住")

    -- 強制收合時 richText 吃滿全寬，工具列按鈕照樣在
    panel.width = 500
    panel:updateLayout()
    checkEqual(panel.richText.x, 0, "強制收合：內文從最左緣起算")
    checkEqual(panel.richText.width, 500, "強制收合：內文吃滿面板全寬")
    checkEqual(panel.docTree.width, 0, "強制收合：文件樹寬 0")
    check(panel.langButton ~= nil and panel.settingsButton ~= nil
        and panel.sidebarButton ~= nil,
        "收合狀態仍保留工具列按鈕（語言／設定／側欄開關）")
    do
        -- harness 的 setVisible 是空殼：攔下兩顆標頭鈕收到的值
        local shown = {}
        panel.expandAllButton.setVisible = function(_, visible) shown.expand = visible end
        panel.collapseAllButton.setVisible = function(_, visible) shown.collapse = visible end
        panel.width = 499
        panel:updateLayout()
        check(shown.expand == false and shown.collapse == false,
            "側欄收起時標頭的展開／收合鈕跟著藏起來")
        panel.width = 900
        panel:updateLayout()
        check(shown.expand == true and shown.collapse == true, "側欄回來時標頭鈕跟著出現")
        panel.expandAllButton.setVisible, panel.collapseAllButton.setVisible = nil, nil
        panel.width = 500
        panel:updateLayout()
    end

    -- 內容寬度改變必須重跑 renderSelected，讓圖片尺寸與連結區依新寬度重建；
    -- 只設 textDirty 只會 paginate 舊的 <IMAGE:path,w,h>。
    panel.selectedFileId = "wide"
    panel.fileEntries.wide = { id = "wide", file = file("wide", "Wide") }
    local rerenders = {}
    local originalRenderSelected = panel.renderSelected
    panel.renderSelected = function(_, markRead)
        rerenders[#rerenders + 1] = markRead
    end
    panel.width = 900
    panel:updateLayout()
    checkEqual(#rerenders, 1, "側欄／視窗改變內容寬度時必須重跑目前公告")
    checkEqual(rerenders[1], false, "幾何重排不得把公告誤標成已讀")
    panel.renderSelected = originalRenderSelected
    panel.selectedFileId = nil
    panel.fileEntries.wide = nil

    -- 偏好：手動切換寫進 NBClient，拉寬視窗後回到偏好值
    SIDEBAR_PREFERENCE.value = nil
    SIDEBAR_PREFERENCE.writes = 0
    panel.width = 1382
    panel:onSidebarToggle()
    checkEqual(SIDEBAR_PREFERENCE.writes, 1, "手動切換寫一次偏好")
    checkEqual(SIDEBAR_PREFERENCE.value, true, "從展開切到收合，偏好記 true")
    checkEqual(panel:sidebarWidth(), 0, "偏好收合時側欄寬 0")
    panel.width = 500
    panel:onSidebarToggle()
    checkEqual(SIDEBAR_PREFERENCE.value, false,
        "強制收合期間切換照樣記下偏好（玩家的意思是「我要目錄」）")
    checkEqual(panel:sidebarWidth(), 0, "但視窗還是太窄，實際仍收合")
    panel.width = 1382
    checkEqual(panel:sidebarWidth(), 320, "拉寬之後偏好生效，側欄自己回來")

    -- 沒有偏好時一律展開：目錄是這個面板的主要導覽，不再依公告數／有無分類猜。
    -- 舊版的門檻（>4 份或有 server 分類）刻意連同常數一起刪掉，這幾條就是它的墓碑。
    SIDEBAR_PREFERENCE.value = nil
    panel = newSidebarPanel()
    panel:setSnapshot(legacy, nil)
    checkEqual(panel:sidebarWidth(), 319, "無偏好 + 無分類 + 只有 2 份公告 -> 仍然預設展開")
    panel = newSidebarPanel()
    panel:setSnapshot(snapshot, nil)
    checkEqual(panel:sidebarWidth(), 319, "無偏好但伺服器有分類 -> 預設展開")
    panel = newSidebarPanel()
    panel:setSnapshot({ sid = "s", files = { file("only", "Only") } }, nil)
    checkEqual(panel:sidebarWidth(), 319, "無偏好、只有 1 份公告 -> 一樣展開（不再有數量門檻）")
    SIDEBAR_PREFERENCE.value = true
    panel = newSidebarPanel()
    panel:setSnapshot(snapshot, nil)
    checkEqual(panel:sidebarWidth(), 0, "偏好收合時照偏好走，換快照也不會被翻回展開")
    SIDEBAR_PREFERENCE.value = false
    panel = newSidebarPanel()
    panel:setSnapshot(legacy, nil)
    checkEqual(panel:sidebarWidth(), 319, "偏好展開時照偏好走")
    SIDEBAR_PREFERENCE.value = nil

    -- 列的繪製：選中公告的 2px 琥珀線在左緣、未讀紅點在右緣、分類有展開記號。
    -- **這一段是「沒有圖示」的版面**：圖示資產（mui_icon_*.png）還沒註冊進 TEXTURE_SIZES，
    -- 框架的 Icons.draw 一律回 false，所以走的是 ASCII 記號 + 18/26 縮排那條退回路徑。
    -- 圖示版面（chevron／folder／document 與加寬的按鈕）在下面獨立一段驗。
    UNREAD_IDS = {}
    UNREAD_IDS.party = true
    panel = newSidebarPanel()
    panel:setSnapshot(snapshot, nil)
    local tree = panel.docTree
    local rowRects, rowTexts = {}, {}
    tree.drawRect = function(_, x, y, w, h, a, r, g, b)
        rowRects[#rowRects + 1] = { x = x, y = y, w = w, h = h, a = a, r = r, g = g, b = b }
    end
    tree.drawRectBorder = function(_, x, y, w, h)
        rowRects[#rowRects + 1] = { x = x, y = y, w = w, h = h, border = true }
    end
    tree.drawText = function(_, text, x, y)
        rowTexts[#rowTexts + 1] = { text = text, x = x, y = y }
    end
    -- mui_dot.png 在上方的皮膚段落已註冊進 TEXTURE_SIZES，所以未讀點走的是框架的
    -- 貼圖路徑（光暈 + 主點兩次 drawTextureScaled），不是 E0 那條方點退回。
    local rowScaled = {}
    tree.drawTextureScaled = function(_, texture, x, y, w, h)
        rowScaled[#rowScaled + 1] = { x = x, y = y, w = w, h = h }
    end
    local function drawRow(index)
        rowRects, rowTexts, rowScaled = {}, {}, {}
        tree.items[index].index = index
        tree:doDrawItem(0, tree.items[index], false)
    end

    drawRow(2) -- file:welcome（目前選中的第一份公告）
    checkEqual(panel.selectedFileId, "welcome", "第一份公告預設被選中")
    local accent = nil
    local rowIndex
    for rowIndex = 1, #rowRects do
        if rowRects[rowIndex].w == 2 and rowRects[rowIndex].x == 0 then
            accent = rowRects[rowIndex]
        end
    end
    check(accent ~= nil and accent.h == 23 and accent.r == 1 and accent.g == 0.85,
        "選中公告的左緣 2px 琥珀線（高 = 列高 24 - 1）")
    checkEqual(rowTexts[1].x, 26, "公告列的文字縮排在分類之下（x=26）")
    checkEqual(tree.items[2].tooltip, nil, "沒被截斷的列不出提示框")

    drawRow(6) -- category:20_events（有未讀子項 party）
    checkEqual(rowTexts[1].text, "-", "展開中的分類記號是 ASCII 的 -")
    checkEqual(rowTexts[1].x, 6, "分類記號畫在最左的記號欄")
    checkEqual(rowTexts[2].x, 18, "分類文字接在記號右側")
    checkEqual(#rowScaled, 2, "未讀點 = 光暈 + 主點兩次 drawTextureScaled")
    check(rowScaled[2].x == 319 - 14 and rowScaled[2].y == 8
        and rowScaled[2].w == 8 and rowScaled[2].h == 8,
        "未讀紅點畫在列的右緣（width-14）並垂直置中")

    panel:onTreeRowClicked(tree.items[6].item)
    drawRow(6)
    checkEqual(rowTexts[1].text, "+", "收合中的分類記號是 ASCII 的 +")

    -- 長標題依側欄寬截斷（stub 量測是每 byte 8px）
    panel = newSidebarPanel()
    panel:setSnapshot({ sid = "s", files = {
        file("long", string.rep("W", 200)),
    } }, nil)
    tree = panel.docTree
    rowTexts = {}
    tree.drawText = function(_, text, x, y)
        rowTexts[#rowTexts + 1] = { text = text, x = x, y = y }
    end
    tree.items[2].index = 2
    tree:doDrawItem(0, tree.items[2], false)
    check(string.len(rowTexts[1].text) < 200, "過長標題必須截斷")
    check(string.sub(rowTexts[1].text, -3) == "...", "截斷後補省略號")
    check(string.len(rowTexts[1].text) * 8 <= tree.width - 26 - 20,
        "截斷後寬度不超過側欄可用寬（width - 文字 x - 右側留白）")
    checkEqual(tree.items[2].tooltip, string.rep("W", 200), "被截斷的列在提示框顯示完整標題")

    -- 分類沒有內文可開：被截掉的分類名只能靠提示框看到全名
    local longLabel = string.rep("C", 100)
    panel = newSidebarPanel()
    panel:setSnapshot({ sid = "s", categories = { { key = "10_long", label = longLabel } },
        files = { file("inside", "Inside", "10_long") } }, nil)
    tree = panel.docTree
    tree.items[1].index = 1
    tree:doDrawItem(0, tree.items[1], false)
    checkEqual(tree.items[1].tooltip, longLabel, "被截斷的分類名在提示框顯示全名")

    local emoji = "😀"
    panel = newSidebarPanel()
    panel:setSnapshot({ sid = "s", files = {
        file("emoji", "prefix-" .. string.rep(emoji, 100)),
    } }, nil)
    tree = panel.docTree
    rowTexts = {}
    tree.drawText = function(_, value)
        rowTexts[#rowTexts + 1] = value
    end
    tree:doDrawItem(0, tree.items[2], false)
    local fitted = rowTexts[1]
    check(string.sub(fitted, -3) == "...", "emoji 長標題截斷後仍要補省略號")
    check(string.sub(fitted, -7, -4) == emoji,
        "標準 Lua 的 UTF-8 測試環境不得把 emoji 砍在續接位元組中間")
    UNREAD_IDS = {}
end)()

-- ---------------------------------------------------------------------------
-- 跨公告搜尋：側欄搜尋框篩選目錄、內文標出命中。驗玩家看得到的結果：列出哪些公告、
-- 玩家的展開狀態有沒有被改掉、打字會不會換公告或消掉未讀、命中方框落在哪、Enter／Esc 的去向，
-- 以及輸入框不會在面板或側欄藏起來後還吃著鍵盤（聚焦時遊戲按鍵全被擋）。
-- ---------------------------------------------------------------------------
;(function()
    local function file(id, title, category, body)
        return { id = id, title = title, category = category, h = id,
            content = "# " .. title .. "\n\n" .. (body or "") }
    end
    local function kinds(panel)
        local result = {}
        local index
        for index = 1, #panel.docTree.items do
            local entry = panel.docTree.items[index].item
            result[index] = entry.kind .. ":" .. (entry.kind == "category"
                and entry.key or entry.id)
        end
        return table.concat(result, ",")
    end
    local function newPanel(snapshot)
        local panel = NBPanel:new()
        panel:createChildren()
        panel:setSnapshot(snapshot, nil)
        return panel
    end
    -- 輸入框文字變了之後，面板在下一幀的 update 比對到（pollSearchText）
    local function typeQuery(panel, text)
        panel.searchEntry:setText(text)
        panel:update()
    end

    local snapshot = { sid = "s",
        categories = {
            { key = "10_rules", label = "Rules" },
            { key = "20_events", label = "Events" },
        },
        files = {
            file("welcome", "Welcome", "", "Hello survivors."),
            file("rule1", "No griefing", "10_rules", "The safe zone is protected."),
            file("rule2", "Base rules", "10_rules", "Build outside the Safe Zone."),
            file("party", "Summer party", "20_events",
                "Join us on [Discord](https://discord.gg/abc). ![poster](images/poster.png)"),
        } }

    -- 篩選：跨公告、不分大小寫、空白正規化；搜尋中攤開分類但不改寫玩家的展開狀態；
    -- 打字不換公告、不標已讀。
    UNREAD_IDS = { rule2 = true, party = true }
    local panel = newPanel(snapshot)
    panel:onTreeRowClicked(panel.docTree.items[3].item)
    checkEqual(kinds(panel), "category:,file:welcome,category:10_rules,category:20_events,file:party",
        "前提：玩家先把 Rules 收起來")
    READ_MARKS = {}
    typeQuery(panel, "  SAFE   zone ")
    checkEqual(kinds(panel), "category:10_rules,file:rule1,file:rule2",
        "只列命中的公告；大小寫與多餘空白不影響；收著的分類在搜尋中攤開")
    checkEqual(panel.expandedCategories["10_rules"], false, "搜尋不得改寫玩家的展開狀態")
    checkEqual(panel.selectedFileId, "welcome", "打字只篩選目錄、不換公告")
    checkEqual(#READ_MARKS, 0, "打字不得把任何公告標成已讀")
    checkEqual(panel.docTree.items[1].item.unread, true, "分類紅點照算列出來的公告（rule2 未讀）")
    local preferenceWrites = #COLLAPSED_PREFERENCE.writes
    panel:onTreeRowClicked(panel.docTree.items[1].item)
    checkEqual(kinds(panel), "category:10_rules", "搜尋中照樣能收合分類")
    checkEqual(panel.expandedCategories["10_rules"], false, "搜尋中的收合也不寫進玩家的展開狀態")
    panel:onCollapseAllCategories()
    panel:onExpandAllCategories()
    checkEqual(#COLLAPSED_PREFERENCE.writes, preferenceWrites,
        "搜尋中點分類列、全部收合、全部展開都不寫下次進場的收合偏好")
    typeQuery(panel, "safe zone is")
    checkEqual(kinds(panel), "category:10_rules,file:rule1",
        "換關鍵字後新的命中一律攤開，不藏在上一輪收起來的分類裡")

    -- 只比對畫面上看得到的字：連結網址、圖片路徑與替代文字都不算
    typeQuery(panel, "discord.gg")
    checkEqual(kinds(panel), "", "只出現在連結網址裡的字不算命中")
    typeQuery(panel, "poster")
    checkEqual(kinds(panel), "", "圖片路徑與替代文字不算命中")
    typeQuery(panel, "Discord")
    checkEqual(kinds(panel), "category:20_events,file:party", "連結的顯示文字照樣搜得到")
    UNREAD_IDS = { rule2 = true }
    panel:refreshTreeUnread()
    checkEqual(panel.docTree.items[1].item.unread, false,
        "分類紅點只看列出來的公告：Events 列出的 party 已讀，就算別的分類有未讀也不亮")

    typeQuery(panel, "")
    checkEqual(kinds(panel), "category:,file:welcome,category:10_rules,category:20_events,file:party",
        "清空搜尋：目錄回到原樣，玩家收起來的 Rules 仍收著")
    UNREAD_IDS = {}

    -- 內文命中：跨粗體邊界、跨自動折行都算連續文字（拆成兩段方框）；分段不算。
    -- stub 字寬每字 8px，折行點用 richText 的可用寬算：filler + " safe" 剛好排滿一列，" zone" 折到下一列。
    local probe = NBPanel:new()
    probe:createChildren()
    local available = probe.richText.width - probe.richText.marginLeft - probe.richText.marginRight
    local perLine = math.floor(available / 8)
    local filler = string.rep("x", perLine - 5)
    local docPanel = newPanel({ sid = "s", files = {
        file("doc", "Doc", "", "Danger: **safe** zone ahead\n\n" .. filler
            .. " safe zone here\n\nsafe\n\nzone"),
    } })
    typeQuery(docPanel, "Safe Zone")
    local hits = docPanel.searchHits
    checkEqual(#hits, 2, "粗體邊界與自動折行都算連續文字；分段（跨邏輯行）不算")
    checkEqual(#hits[1].segments, 1, "同一列跨粗體邊界的命中合成一個方框（一筆只框一圈）")
    checkEqual(#hits[2].segments, 2, "跨自動折行的命中拆成兩段方框")
    local boxes = docPanel:collectChunkBoxes()
    local lines = docPanel.richText.lines
    local boldChunk, wrapChunk
    local chunkIndex
    for chunkIndex = 1, #lines do
        -- 第三段的單獨 "safe" 也是同樣的字：取第一個，才是粗體那段
        if lines[chunkIndex] == "safe" and boldChunk == nil then
            boldChunk = chunkIndex
        elseif lines[chunkIndex] == filler .. " safe" then
            wrapChunk = chunkIndex
        end
    end
    check(boldChunk ~= nil and wrapChunk ~= nil, "前提：粗體與折行各自成一個 chunk")
    checkEqual(hits[1].segments[1].x1, boxes[boldChunk].x1, "合併的方框從粗體 chunk 的左緣起")
    checkEqual(hits[1].segments[1].x2 - hits[1].segments[1].x1, 72,
        "合併的方框涵蓋粗體 safe（4 字）與後面的 NBSP+zone（5 字）")
    checkEqual(hits[2].segments[1].x1, boxes[wrapChunk].x1 + (perLine - 4) * 8,
        "折行前那段從 filler 與空白之後起算")
    check(hits[2].segments[2].y1 > hits[2].segments[1].y1, "折行後那段在下一列")
    checkEqual(docPanel.searchHitIndex, 1, "新的關鍵字從第一筆開始")

    -- 命中底色只畫在可視範圍內（引擎的 stencil 那時還沒設）；外框只框目前這一筆。
    local fills, borders = {}, {}
    docPanel.richText.drawRect = function(_, x, y, w, h)
        fills[#fills + 1] = { y1 = y, y2 = y + h }
    end
    docPanel.richText.drawRectBorder = function()
        borders[#borders + 1] = true
    end
    docPanel.richText.getYScroll = function() return -(hits[1].segments[1].y1 + 4) end
    docPanel:drawSearchHits()
    local top = hits[1].segments[1].y1 + 4
    local bottom = top + docPanel.richText:getHeight()
    check(#fills >= 1, "可視範圍內的命中要畫")
    local fillIndex
    for fillIndex = 1, #fills do
        check(fills[fillIndex].y1 >= top and fills[fillIndex].y2 <= bottom,
            "命中方框不得畫出內容區（被夾在可視範圍內）")
    end
    checkEqual(#borders, 1, "目前這一筆只框一圈，其他命中只有底色")
    docPanel.richText.getYScroll = nil
    docPanel.richText.drawRect = nil
    docPanel.richText.drawRectBorder = nil

    -- Enter：本篇沒有命中時開下一份命中公告（標成已讀、捲到命中）；本篇之內逐筆往下，走到頭換下一份。
    local body = {}
    local lineIndex
    for lineIndex = 1, 120 do
        body[#body + 1] = "line " .. tostring(lineIndex)
    end
    body[#body + 1] = "needle one"
    body[#body + 1] = ""
    body[#body + 1] = "needle two"
    local navPanel = newPanel({ sid = "s", files = {
        file("top", "Top", "", "Nothing here."),
        file("long", "Long", "", table.concat(body, "\n\n")),
    } })
    local scrolls = {}
    navPanel.richText.setYScroll = function(_, value)
        scrolls[#scrolls + 1] = value
    end
    READ_MARKS = {}
    typeQuery(navPanel, "needle")
    checkEqual(navPanel.selectedFileId, "top", "前提：打字後仍停在原本的公告")
    checkEqual(#navPanel.searchHits, 0, "前提：目前這份沒有命中")
    navPanel:onSearchEnter()
    checkEqual(navPanel.selectedFileId, "long", "本篇沒有命中時 Enter 開下一份命中公告")
    checkEqual(READ_MARKS[#READ_MARKS], "long", "Enter 開的公告照常標成已讀")
    checkEqual(navPanel.searchHitIndex, 1, "換公告後停在第一筆")
    local firstHit = navPanel.searchHits[1].segments[1]
    checkEqual(scrolls[#scrolls], math.floor(navPanel.richText:getHeight() / 3) - firstHit.y1,
        "第一筆在可視範圍外：捲到內容區上方約三分之一處")
    navPanel:onSearchEnter()
    checkEqual(navPanel.searchHitIndex, 2, "Enter 在本篇內往下一筆")
    navPanel:onSearchEnter()
    checkEqual(navPanel.selectedFileId, "long", "命中公告只有一份：走到頭留在這份")
    checkEqual(navPanel.searchHitIndex, 1, "走到頭繞回第一筆")
    -- 搜尋中讀被更新的這篇：從開頭讀，搜尋位置回到第一筆（不接續舊版的第 N 筆、不跳去命中處）
    navPanel:onSearchEnter()
    checkEqual(navPanel.searchHitIndex, 2, "前提：停在第二筆")
    navPanel.updatedFileId = "long"
    scrolls = {}
    navPanel:selectFile("long", true)
    check(navPanel.searchHitIndex == 1 and scrolls[#scrolls] == 0,
        "搜尋中讀更新的這篇：捲回開頭、搜尋位置回到第一筆")
    -- 換語言（changed＝nil）：同檔名的另一份內容從第一筆開始，捲到第一筆
    navPanel:onSearchEnter()
    checkEqual(navPanel.searchHitIndex, 2, "前提：又停在第二筆")
    navPanel:setSnapshot(navPanel.snapshot, nil, nil)
    checkEqual(navPanel.searchHitIndex, 1, "換語言：搜尋位置從第一筆開始")

    -- Shift+Enter：第一份的第一筆往前，繞回最後一份的最後一筆。
    local backPanel = newPanel({ sid = "s", files = {
        file("first", "First", "", "needle"),
        file("last", "Last", "", "needle\n\nneedle"),
    } })
    typeQuery(backPanel, "needle")
    checkEqual(backPanel.selectedFileId, "first", "前提：打字後停在第一份")
    checkEqual(#backPanel.searchHits, 1, "前提：第一份只有一筆命中")
    local savedKeyboard = rawget(_G, "Keyboard")
    _G.Keyboard = { KEY_LSHIFT = 42, KEY_RSHIFT = 54, isKeyDown = function() return true end }
    backPanel:onSearchEnter()
    _G.Keyboard = savedKeyboard
    checkEqual(backPanel.selectedFileId, "last", "第一份往前繞回最後一份")
    checkEqual(backPanel.searchHitIndex, #backPanel.searchHits, "往前換公告停在最後一筆")
    checkEqual(backPanel.searchHitIndex, 2, "前提：最後一份有兩筆命中")

    -- 內文搜尋列的上一筆／下一筆鈕走 Enter／Shift+Enter 同一條路；清除搜尋鈕同 Esc。
    local function press(button) button.onclick(button.target, button) end
    -- 本 harness 的 Base:setVisible 是 no-op：這三顆換成記值的版本，再強制重排一次
    local stripButtons = { backPanel.searchPrevHitButton, backPanel.searchNextHitButton, backPanel.searchClearButton }
    for _, button in ipairs(stripButtons) do
        button.setVisible = function(self, value) self.visible = value end
        button.getIsVisible = function(self) return self.visible end
    end
    backPanel.layoutWidth = nil
    backPanel:updateLayout()
    check(backPanel.searchPrevHitButton:getIsVisible() and backPanel.searchNextHitButton:getIsVisible()
        and backPanel.searchClearButton:getIsVisible(), "搜尋中：內文搜尋列的三顆鈕出現")
    press(backPanel.searchNextHitButton)
    check(backPanel.selectedFileId == "first" and backPanel.searchHitIndex == 1,
        "下一筆鈕：最後一份的最後一筆之後繞回第一份")
    press(backPanel.searchPrevHitButton)
    check(backPanel.selectedFileId == "last" and backPanel.searchHitIndex == 2,
        "上一筆鈕：第一份的第一筆往前繞回最後一份的最後一筆")
    press(backPanel.searchClearButton)
    checkEqual(backPanel:isSearching(), false, "清除搜尋鈕：回到一般目錄")
    check(not backPanel.searchPrevHitButton:getIsVisible() and not backPanel.searchClearButton:getIsVisible(),
        "清掉搜尋：搜尋列的按鈕跟著藏起來")

    -- Esc：清空搜尋、離開輸入框；其他交給 onOtherKey 的鍵（Tab）不動搜尋。
    navPanel.searchEntry:focus()
    navPanel:onSearchOtherKey(15)
    checkEqual(navPanel.searchEntry:getInternalText(), "needle", "Esc 以外的鍵不動搜尋")
    navPanel:onSearchOtherKey(1)
    checkEqual(navPanel.searchEntry:getInternalText(), "", "Esc 清空搜尋框")
    check(not navPanel.searchEntry:isFocused(), "Esc 離開輸入框，遊戲按鍵回來")
    checkEqual(navPanel:isSearching(), false, "Esc 之後立刻回到一般目錄")
    checkEqual(#navPanel.searchHits, 0, "Esc 之後內文不再標示命中")

    -- 輸入框聚焦時遊戲按鍵全被擋：面板關掉、側欄收起時都要放開
    navPanel.searchEntry:focus()
    navPanel:setVisible(false)
    check(not navPanel.searchEntry:isFocused(), "面板關掉時輸入框放開鍵盤")
    navPanel.searchEntry:focus()
    navPanel.width = 500
    navPanel:updateLayout()
    check(not navPanel.searchEntry:isFocused(), "側欄被強制收起時輸入框放開鍵盤")
    checkEqual(navPanel.searchEntry.visible, false, "側欄收起時輸入框跟著藏起來")
end)()

-- ---------------------------------------------------------------------------
-- 工具列的「全部展開」／「全部收合」：一次點擊處理整棵樹。
-- 每一條都經由**按鈕自己的 onclick**跑（原生 ISButton 就是 onclick(target, self)），
-- 不直接呼叫方法：兩顆按鈕接到對調的 callback（貼上時最常見的錯）只有這樣驗得出來。
-- 這一段在圖示資產註冊之前，所以兩顆是純文字按鈕——批次行為與有沒有圖示無關。
-- ---------------------------------------------------------------------------
;(function()
    local savedPreferenceValue = SIDEBAR_PREFERENCE.value

    local function file(id, title, category)
        return { id = id, title = title, category = category, h = id,
            content = "# " .. title }
    end
    local snapshot = { sid = "s",
        categories = {
            { key = "10_rules", label = "Rules" },
            { key = "20_events", label = "Events" },
        },
        files = {
            file("welcome", "Welcome", ""),
            file("rule1", "No griefing", "10_rules"),
            file("rule2", "Base rules", "10_rules"),
            file("party", "Summer party", "20_events"),
        } }
    local ALL_EXPANDED = "category:,file:welcome,category:10_rules,file:rule1,"
        .. "file:rule2,category:20_events,file:party"

    local function kinds(panel)
        local result = {}
        local index
        for index = 1, #panel.docTree.items do
            local entry = panel.docTree.items[index].item
            result[index] = entry.kind .. ":" .. (entry.kind == "category"
                and entry.key or entry.id)
        end
        return table.concat(result, ",")
    end
    -- 真的按下去。原生 ISButton 的 onclick 收 (target, button)。
    local function click(button)
        button.onclick(button.target, button)
    end
    local function newPanel()
        local panel = NBPanel:new()
        panel:createChildren()
        panel:setSnapshot(snapshot, nil)
        return panel
    end
    -- 重建次數是這兩顆按鈕的效能合約：逐一分類各自 rebuildTree 也會通過下面每一條
    -- 狀態斷言，但分類多的伺服器上一次點擊就是一次看得見的頓卡。
    local function countCalls(panel, methodName)
        local counter = { count = 0 }
        local original = panel[methodName]
        panel[methodName] = function(...)
            counter.count = counter.count + 1
            return original(...)
        end
        return counter
    end

    -- 兩顆按鈕對每個玩家都存在：純本地操作，不經過網路，與 admin 權限無關。
    local panel = newPanel()
    check(panel.expandAllButton ~= nil and panel.collapseAllButton ~= nil,
        "非 admin 的連線玩家也有全部展開／全部收合")
    local savedIsClient = _G.isClient
    _G.isClient = function() return false end
    local spPanel = NBPanel:new()
    spPanel:createChildren()
    _G.isClient = savedIsClient
    checkEqual(spPanel.adminVisible, false, "前提：SP 環境沒有 admin 按鈕")
    check(spPanel.expandAllButton ~= nil and spPanel.collapseAllButton ~= nil,
        "SP 同樣要有這兩顆按鈕（它們不送任何網路封包）")

    -- 全部收合：整棵樹只剩分類列，選取／內文／未讀／側欄偏好一概不動。
    UNREAD_IDS = {}
    UNREAD_IDS.party = true
    SIDEBAR_PREFERENCE.value = false
    panel = newPanel()
    checkEqual(kinds(panel), ALL_EXPANDED, "前提：分類預設全部展開")
    panel:selectFile("rule2", false)
    checkEqual(panel.selectedFileId, "rule2", "前提：先選一份 10_rules 底下的公告")
    local rebuilds = countCalls(panel, "rebuildTree")
    local renders = countCalls(panel, "renderSelected")
    READ_MARKS = {}
    SIDEBAR_PREFERENCE.writes = 0
    click(panel.collapseAllButton)
    checkEqual(kinds(panel), "category:,category:10_rules,category:20_events",
        "全部收合：所有公告列一次消失，只剩三列分類")
    checkEqual(rebuilds.count, 1,
        "一次點擊只准重建一棵樹（不是每個分類重建一次）")
    local index
    for index = 1, #panel.categoryOrder do
        local key = panel.categoryOrder[index]
        checkEqual(panel.expandedCategories[key], false,
            "全部收合：分類「" .. key .. "」的狀態必須是布林 false")
    end
    checkEqual(panel.selectedFileId, "rule2", "全部收合不得改變選取的公告")
    checkEqual(renders.count, 0, "全部收合的點擊處理器本身不得重跑公告內容")
    checkEqual(#READ_MARKS, 0, "全部收合不得把任何公告標成已讀")
    checkEqual(panel.docTree.items[3].item.unread, true,
        "全部收合後未讀仍在（分類紅點是整個 bucket 的 OR）")
    checkEqual(panel.docTree.selected, -1,
        "選取的公告被收起來時 listbox 沒有選中列（與單列收合同一條紀律）")
    checkEqual(SIDEBAR_PREFERENCE.writes, 0, "全部收合不得寫側欄偏好")
    check(panel:sidebarWidth() > 0, "全部收合不得把側欄一起關掉")

    -- server refresh 仍沿用既有「選中的公告必須在目錄裡看得見」不變式：只重新展開
    -- selectedFileId 的父分類，其他分類維持批次收合狀態。
    local refreshPanel = newPanel()
    refreshPanel:selectFile("rule2", false)
    click(refreshPanel.collapseAllButton)
    refreshPanel:setVisible(false)
    refreshPanel:setSnapshot(snapshot, nil)
    checkEqual(kinds(refreshPanel),
        "category:,category:10_rules,file:rule1,file:rule2,category:20_events",
        "快照刷新只重新展開選中公告的父分類")
    checkEqual(refreshPanel.expandedCategories[""], false,
        "快照刷新不得展開沒有選中公告的根分類")
    checkEqual(refreshPanel.expandedCategories["10_rules"], true,
        "快照刷新必須展開選中公告所在分類")
    checkEqual(refreshPanel.expandedCategories["20_events"], false,
        "快照刷新不得展開其他分類")
    checkEqual(refreshPanel.selectedFileId, "rule2",
        "快照刷新後仍選中原公告")
    READ_MARKS = {}

    -- 全部展開：公告列全部回來，選取自己對回去。
    rebuilds.count = 0
    click(panel.expandAllButton)
    checkEqual(kinds(panel), ALL_EXPANDED, "全部展開：所有公告列一次回來")
    checkEqual(rebuilds.count, 1, "全部展開同樣只重建一棵樹")
    for index = 1, #panel.categoryOrder do
        local key = panel.categoryOrder[index]
        checkEqual(panel.expandedCategories[key], true,
            "全部展開：分類「" .. key .. "」的狀態必須是布林 true")
    end
    checkEqual(panel.selectedFileId, "rule2", "全部展開不得改變選取的公告")
    checkEqual(panel.docTree.selected, 5,
        "全部展開後 listbox 的 selected 對回選取的公告")
    checkEqual(renders.count, 0, "全部展開的點擊處理器本身不得重跑公告內容")
    checkEqual(#READ_MARKS, 0, "全部展開不得把任何公告標成已讀")
    checkEqual(panel.docTree.items[7].item.unread, true, "未讀狀態不受批次操作影響")
    checkEqual(SIDEBAR_PREFERENCE.writes, 0,
        "側欄本來就開著時全部展開不得多寫一次偏好")

    -- 批次操作不得配置「每分類一個」的 UI 元件：兩顆工具列按鈕就是全部的介面，
    -- 面板的子層數在點擊前後必須一模一樣。
    local childrenBefore = #panel.children
    click(panel.collapseAllButton)
    click(panel.expandAllButton)
    checkEqual(#panel.children, childrenBefore,
        "批次操作不得新增任何子元件（可見列仍只由 docTree 的 items 表示）")

    -- 唯一直接呼叫 setter 的一條：正規化是它自己的合約，按鈕永遠只傳字面 true／false。
    -- expandedCategories 混進 "yes"／1 這類值時，isCategoryExpanded 的 `~= false`
    -- 會把它們一律當展開，狀態就再也對不回按鈕按的是哪一顆。
    panel:setAllCategoriesExpanded("yes")
    checkEqual(panel.expandedCategories[panel.categoryOrder[1]], false,
        "只有布林 true 算展開：非布林的真值一律正規化成 false（全檔的 == true 紀律）")
    click(panel.expandAllButton)

    -- 兩顆批次鈕在側欄標頭裡、隨側欄隱藏：只動分類，側欄與側欄偏好一律不碰。
    SIDEBAR_PREFERENCE.value = nil
    panel = newPanel()
    click(panel.sidebarButton)
    checkEqual(panel:sidebarWidth(), 0, "前提：玩家手動收起側欄")
    checkEqual(SIDEBAR_PREFERENCE.value, true, "前提：收起側欄的偏好已寫下")
    SIDEBAR_PREFERENCE.writes = 0
    click(panel.collapseAllButton)
    click(panel.expandAllButton)
    checkEqual(SIDEBAR_PREFERENCE.writes, 0, "全部收合／展開都不碰側欄偏好")
    checkEqual(panel.sidebarCollapsed, true, "全部收合／展開都不翻動側欄")
    for index = 1, #panel.categoryOrder do
        checkEqual(panel.expandedCategories[panel.categoryOrder[index]], true,
            "側欄收起時分類照樣全部打開（打開側欄就看得到）")
    end

    -- 舊的單列 toggle 不得退化：批次之後單獨點一列仍然只影響那一列。
    SIDEBAR_PREFERENCE.value = false
    panel = newPanel()
    click(panel.collapseAllButton)
    panel:onTreeRowClicked(panel.docTree.items[2].item) -- category:10_rules
    checkEqual(kinds(panel),
        "category:,category:10_rules,file:rule1,file:rule2,category:20_events",
        "全部收合之後單獨展開一列，只有那一列展開")
    click(panel.expandAllButton)
    panel:onTreeRowClicked(panel.docTree.items[6].item) -- category:20_events
    checkEqual(kinds(panel),
        "category:,file:welcome,category:10_rules,file:rule1,file:rule2,"
            .. "category:20_events",
        "全部展開之後單獨收合一列，只有那一列收合")

    -- 還沒收到快照時兩顆按鈕就已經可以按：空樹不得拋錯。
    local emptyPanel = NBPanel:new()
    emptyPanel:createChildren()
    checkEqual(#emptyPanel.categoryOrder, 0, "前提：還沒收到快照時沒有任何分類")
    click(emptyPanel.collapseAllButton)
    click(emptyPanel.expandAllButton)
    checkEqual(#emptyPanel.docTree.items, 0, "空樹批次操作後仍是空樹，且不得拋錯")

    -- 宣告了卻沒有檔案的分類不得被批次操作復活成一列。
    local emptyCategoryPanel = NBPanel:new()
    emptyCategoryPanel:createChildren()
    emptyCategoryPanel:setSnapshot({ sid = "s",
        categories = { { key = "90_empty", label = "Empty" } },
        files = { file("only", "Only", "") } }, nil)
    click(emptyCategoryPanel.collapseAllButton)
    click(emptyCategoryPanel.expandAllButton)
    checkEqual(kinds(emptyCategoryPanel), "category:,file:only",
        "全部展開不得把空分類變出一列（可見列的來源仍是 categoryOrder）")
    checkEqual(emptyCategoryPanel.expandedCategories["90_empty"], nil,
        "空分類不在 categoryOrder 裡，展開狀態也不該被寫進去")

    UNREAD_IDS = {}
    READ_MARKS = {}
    SIDEBAR_PREFERENCE.value = savedPreferenceValue
    SIDEBAR_PREFERENCE.writes = 0
end)()

-- ---------------------------------------------------------------------------
-- A 設計稿的圖示（框架 Icons，API v1 rev>=2）：文件樹的 chevron／folder／document，
-- 以及工具列按鈕的 sidebar／language／settings／server。
-- 玩家實際會遇到三種環境，三種都要驗——圖示是外觀升級，缺了不能吃掉文字或操作：
--   I1 框架有能力但**資產缺**（服主換掉圖、檔名打錯、舊資產包）→ draw 回 false，退回 ASCII；
--   I2 資產齊全 → 圖示版面（座標、tint、按鈕加寬）；
--   I0 **舊框架**（rev 1）→ NBPanel 綁定期就當沒有圖示，資產在也一律 ASCII。
-- 順序刻意是 I1 -> I2 -> I0：I0 放在資產已註冊之後，才證明得了「擋的是 API 版本、不是資產」。
-- ---------------------------------------------------------------------------
;(function()
    local UI = MinidoracatUI.v1
    check(UI.API_REVISION >= 2 and UI.CAPABILITIES.icons == true and UI.Icons ~= nil,
        "前提：框架已發布 Icons（rev>=2 + capability + 模組），否則以下三段驗不到東西")

    -- 契約表（家族共用，見框架 repo 的 Icons 段）：key -> 檔名。任一邊改名這段就紅。
    local ICON_DIR = "media/ui/MinidoracatUI/"
    local ICON_FILES = {
        sidebar = "mui_icon_sidebar.png",
        folder = "mui_icon_folder.png",
        document = "mui_icon_document.png",
        chevronRight = "mui_icon_chevron_right.png",
        chevronLeft = "mui_icon_chevron_left.png",
        chevronDown = "mui_icon_chevron_down.png",
        language = "mui_icon_language.png",
        bell = "mui_icon_bell.png",
        settings = "mui_art_settings.png",
        server = "mui_art_server.png",
    }
    local function iconPath(key)
        return ICON_DIR .. ICON_FILES[key]
    end
    -- NBSkin.reset() 連 Icons 的「載不到」黑名單一起清（框架的 Icons 與 Skin 共用同一份
    -- 貼圖快取），否則前面段落記下的 false 會讓 I2 永遠看不到圖示。
    local function setIconAssets(present)
        local key
        for key in pairs(ICON_FILES) do
            TEXTURE_SIZES[iconPath(key)] = present and { 32, 32 } or nil
        end
        NBSkin.reset()
    end

    local function file(id, title, category)
        return { id = id, title = title, category = category, h = id,
            content = "# " .. title }
    end
    local snapshot = { sid = "s",
        categories = { { key = "10_rules", label = "Rules" } },
        files = {
            file("welcome", "Welcome", ""),
            file("rule1", "No griefing", "10_rules"),
        } }
    -- items：1 = 語系根層分類、2 = file:welcome、3 = category:10_rules、4 = file:rule1

    -- 面板 + 一棵被攔下所有繪製呼叫的文件樹。drawRow 回傳這一列畫了哪些文字與貼圖。
    local function newPanel()
        local panel = NBPanel:new()
        panel:createChildren()
        panel:setSnapshot(snapshot, nil)
        local tree = panel.docTree
        local texts, images = {}, {}
        tree.drawRect = function() end
        tree.drawRectBorder = function() end
        tree.drawText = function(_, text, x, y, r, g, b)
            texts[#texts + 1] = { text = text, x = x, y = y,
                tint = string.format("%s,%s,%s", tostring(r), tostring(g), tostring(b)) }
        end
        tree.drawTextureScaled = function(_, texture, x, y, w, h, a, r, g, b)
            images[#images + 1] = { path = texture and texture.path, x = x, y = y,
                w = w, h = h,
                tint = string.format("%s,%s,%s", tostring(r), tostring(g), tostring(b)) }
        end
        local function drawRow(index)
            texts, images = {}, {}
            tree.items[index].index = index
            tree:doDrawItem(0, tree.items[index], false)
            return texts, images
        end
        return panel, tree, drawRow
    end

    -- I1：資產缺 → 版面與「從來沒有圖示」的舊版逐位相同
    setIconAssets(false)
    local panel, tree, drawRow = newPanel()
    local texts, images = drawRow(1)
    checkEqual(texts[1].text, "-", "I1 資產缺：分類記號退回 ASCII 的 -")
    checkEqual(texts[1].x, 6, "I1 資產缺：ASCII 記號留在原本的記號欄 x=6")
    checkEqual(texts[2].x, 18, "I1 資產缺：分類文字留在 x=18，不留圖示的空欄")
    checkEqual(#images, 0, "I1 資產缺：一顆圖示都不畫")
    texts = drawRow(2)
    checkEqual(texts[1].x, 26, "I1 資產缺：公告文字留在 x=26")
    checkEqual(panel.sidebarButton.iconTexture, nil, "I1 資產缺：側欄開關沒有 iconTexture")
    checkEqual(panel.langButton.iconTexture, nil, "I1 資產缺：語系按鈕沒有 iconTexture")
    checkEqual(panel.settingsButton.iconTexture, nil, "I1 資產缺：設定按鈕沒有 iconTexture")
    check(panel.expandAllButton.iconTexture == nil and panel.expandAllButton.title == "+"
        and panel.collapseAllButton.iconTexture == nil and panel.collapseAllButton.title == "-",
        "I1 資產缺：側欄標頭兩顆退成分類列同一組 ASCII 記號（不能變成空按鈕）")
    check(panel.navPrevButton.title == "<" and panel.navNextButton.title == ">",
        "I1 資產缺：上一則／下一則退成 ASCII 的 < >（不能變成沒有字也沒有圖的空按鈕）")
    local plainSidebarWidth = panel.sidebarButton.width
    local plainLangWidth = panel.langButton.width
    local plainCollapseWidth = panel.collapseAllButton.width


    -- 核心 tree icon 任一張缺失時整棵退回文字，避免分類有圖示縮排、公告卻比它更靠左。
    setIconAssets(true)
    TEXTURE_SIZES[iconPath("document")] = nil
    NBSkin.reset()
    panel, tree, drawRow = newPanel()
    texts, images = drawRow(1)
    checkEqual(texts[1].text, "-", "I1 單張 document 缺失時整棵 tree 退回 ASCII")
    texts = drawRow(2)
    checkEqual(texts[1].x, 26, "I1 單張缺失時公告文字也回純文字縮排，不與分類倒置")
    -- I2：資產齊全 → 圖示版面
    setIconAssets(true)
    panel, tree, drawRow = newPanel()
    texts, images = drawRow(1)
    checkEqual(#texts, 1, "I2 分類列只剩標籤一段文字（ASCII 記號由 chevron 取代）")
    checkEqual(texts[1].x, 38, "I2 分類文字讓開 chevron 與 folder（x=38）")
    checkEqual(#images, 2, "I2 展開中的分類 = chevron + folder 兩顆圖示")
    checkEqual(images[1].path, iconPath("chevronDown"), "I2 展開中的分類畫 chevronDown")
    check(images[1].x == 4 and images[1].y == 5 and images[1].w == 14 and images[1].h == 14,
        "I2 chevron 落在 (4, 列高 24 置中 → 5)、邊長 14")
    checkEqual(images[2].path, iconPath("folder"), "I2 分類的第二顆圖示是 folder")
    checkEqual(images[2].x, 20, "I2 folder 接在 chevron 右側（x=20）")
    checkEqual(images[1].tint, "0.62,0.62,0.62", "I2 未選中列的圖示染 TAB_TEXT_UNSELECTED")
    checkEqual(texts[1].tint, images[1].tint,
        "I2 圖示必須與同列文字同色，否則圖示看起來像壞掉的資產")

    panel:onTreeRowClicked(tree.items[3].item) -- 收合 10_rules
    texts, images = drawRow(3)
    checkEqual(images[1].path, iconPath("chevronRight"), "I2 收合中的分類畫 chevronRight")

    texts, images = drawRow(2) -- file:welcome（預設選中）
    checkEqual(images[1].path, iconPath("document"), "I2 公告列畫 document")
    checkEqual(images[1].x, 22, "I2 document 落在 folder 與分類文字之間（x=22）")
    checkEqual(texts[1].x, 40, "I2 公告文字讓開 document（x=40）")
    checkEqual(images[1].tint, "1,1,1", "I2 選中的公告列圖示染 TAB_TEXT_SELECTED")

    checkEqual(panel.sidebarButton.iconTexture.path, iconPath("sidebar"),
        "I2 側欄開關掛 sidebar 圖示")
    checkEqual(panel.sidebarButton.joypadTextureWH, 14,
        "I2 圖示尺寸走原生 joypadTextureWH（預設 32 對 24px 高的工具列太大）")
    checkEqual(panel.langButton.iconTexture.path, iconPath("language"),
        "I2 語系按鈕掛 language 圖示")
    checkEqual(panel.settingsButton.iconTexture.path, iconPath("settings"),
        "I2 設定按鈕掛 settings 圖示")
    check(panel.navPrevButton.iconTexture.path == iconPath("chevronLeft")
        and panel.navNextButton.iconTexture.path == iconPath("chevronRight"),
        "I2 上一則／下一則掛左右箭頭")
    check(panel.navPrevButton.title == "" and panel.navPrevButton.width == 24,
        "I2 上一則是純圖示按鈕：寬 = 圖示 14 + 左右各 5（原生把圖示畫在 x=5）")
    checkEqual(panel.navPrevButton.tooltip, "[IGUI_MinidoracatNB_PrevNotice]",
        "I2 純圖示按鈕的名稱放在 tooltip（鍵盤焦點的說明也讀它）")
    checkEqual(panel.navUnreadButton.iconTexture.path, iconPath("bell"),
        "I2 下一則未讀掛 bell")
    checkEqual(panel.sidebarButton.width - plainSidebarWidth, 19,
        "I2 有圖示的按鈕寬 = 純文字寬 + 圖示 14 + 原生間距 5")
    checkEqual(panel.langButton.width - plainLangWidth, 19,
        "I2 加寬規則對每顆按鈕都一樣（少加會把標題推出按鈕右緣）")
    checkEqual(panel.expandAllButton.iconTexture.path, iconPath("chevronDown"),
        "I2 全部展開掛 chevronDown（與展開中的分類列同一張資產）")
    checkEqual(panel.collapseAllButton.iconTexture.path, iconPath("chevronRight"),
        "I2 全部收合掛 chevronRight（與收合中的分類列同一張資產）")
    check(panel.expandAllButton.title == "" and panel.expandAllButton.width == 24
        and panel.collapseAllButton.title == "" and panel.collapseAllButton.width == 24
        and panel.collapseAllButton.joypadTextureWH == 14,
        "I2 側欄標頭兩顆是純圖示按鈕：寬 = 圖示 14 + 左右各 5")
    checkEqual(panel.expandAllButton.tooltip, "Expand all", "I2 批次按鈕的名稱放在 tooltip")
    -- 側欄標頭：全部收合貼側欄右緣、全部展開在它左邊；工具列左邊只剩目錄 chip
    checkEqual(panel.sidebarButton:getX(), 6,
        "I2 目錄仍貼在工具列最左（左緣留一個 6px 間距）")
    checkEqual(panel.collapseAllButton:getX() + panel.collapseAllButton:getWidth(),
        panel:sidebarWidth() - 4, "I2 全部收合貼側欄右緣（留白 4）")
    checkEqual(panel.expandAllButton:getX() + panel.expandAllButton:getWidth() + 4,
        panel.collapseAllButton:getX(), "I2 全部展開緊接在全部收合左邊")
    -- 伺服器管理會寫伺服器磁碟，非 admin 連按鈕都不該有（server 端仍是權威）
    checkEqual(panel.adminButton, nil, "I2 非 admin 不得建立伺服器管理按鈕")

    -- SP／本地權威端沒有 player-targeted ack 收件人，admin 字串即使存在也不能建立兩顆
    -- 永遠無反應的網路操作按鈕。
    local savedAccess = _G.getAccessLevel
    local savedIsClient = _G.isClient
    _G.getAccessLevel = function() return "admin" end
    _G.isClient = function() return false end
    local localAdminPanel = NBPanel:new()
    localAdminPanel:createChildren()
    checkEqual(localAdminPanel.adminVisible, false,
        "非 client 環境不得把 admin 網路操作標成可見")
    checkEqual(localAdminPanel.adminButton, nil,
        "非 client 環境不得建立伺服器管理按鈕")
    _G.isClient = savedIsClient

    -- 重新載入只有 admin 看得到，單獨換一次權限建面板
    _G.getAccessLevel = function() return "admin" end
    local adminPanel = NBPanel:new()
    adminPanel:createChildren()
    _G.getAccessLevel = savedAccess
    checkEqual(adminPanel.adminButton.iconTexture.path, iconPath("server"),
        "I2 admin 的伺服器管理按鈕掛 server 圖示")
    checkEqual(adminPanel.adminButton.onclick, NBPanel.onAdminButton,
        "I2 伺服器管理按鈕接到 onAdminButton")
    -- 右側順序（由右往左）：伺服器管理最右、設定在它左邊、再往左是語言。
    checkEqual(adminPanel.width - 6 - adminPanel.adminButton:getWidth(),
        adminPanel.adminButton:getX(),
        "I2 伺服器管理必須貼在工具列最右（右緣留一個 6px 間距）")
    checkEqual(adminPanel.settingsButton:getX() + adminPanel.settingsButton:getWidth() + 6,
        adminPanel.adminButton:getX(), "I2 設定緊接在伺服器管理左邊")
    checkEqual(adminPanel.langButton:getX() + adminPanel.langButton:getWidth() + 6,
        adminPanel.settingsButton:getX(), "I2 語言緊接在設定左邊")
    checkEqual(panel.width - 6 - panel.settingsButton:getWidth(), panel.settingsButton:getX(),
        "I2 非 admin：設定貼在工具列最右")
    check(adminPanel.minimumWidth > panel.minimumWidth,
        "I2 多一顆 admin 按鈕必須把動態 minimumWidth 一起撐大，否則工具列會重疊")
    check(adminPanel.sidebarButton:getX() + adminPanel.sidebarButton:getWidth() + 6
        <= adminPanel.langButton:getX(),
        "I2 預設寬度下左／右工具列群不得重疊")
    -- 設定／管理視窗缺席（這個 harness 沒載入 NBSettings／NBAdmin）時的退路
    do
        local reloads = 0
        local savedOnReload = adminPanel.onReload
        adminPanel.onReload = function() reloads = reloads + 1 end
        adminPanel.adminButton.onclick(adminPanel, adminPanel.adminButton)
        checkEqual(reloads, 1, "管理視窗缺席：伺服器管理鈕退回直接重新載入")
        adminPanel.onReload = savedOnReload
    end

    -- 小畫面／大字型／admin 四鈕：建立當下就要把目前寬度夾到動態 minimum，
    -- 不能只改限制值後仍讓這一幀維持重疊。
    local savedScreenW, savedScreenH = SCREEN_WIDTH, SCREEN_HEIGHT
    SCREEN_WIDTH, SCREEN_HEIGHT = 640, 480
    _G.getAccessLevel = function() return "admin" end
    local narrowAdmin = NBPanel:new()
    narrowAdmin:createChildren()
    _G.getAccessLevel = savedAccess
    check(narrowAdmin.minimumWidth > 460,
        "I2 640×480 admin 工具列需要的動態 minimumWidth 應高於預設寬 460（被螢幕寬 72% 夾住）")
    checkEqual(narrowAdmin.width, narrowAdmin.minimumWidth,
        "I2 createChildren 必須立即把目前寬度夾到動態 minimumWidth")
    narrowAdmin:setWidth(700)
    narrowAdmin:resetToDefaultSize()
    checkEqual(narrowAdmin.width, narrowAdmin.minimumWidth,
        "I2 重設大小也不得把面板重新縮回工具列會重疊的寬度")
    SCREEN_WIDTH, SCREEN_HEIGHT = savedScreenW, savedScreenH

    -- 真實 vscroll：捲軸出現時文字留白與未讀點一起讓開 17px。原生 stencil 右緣收到
    -- vscroll.x + 3 = 寬-13（ISScrollingListBox.lua:494-496），而紅點原本從 寬-14 起、
    -- 邊長 8——只剩 1px 露在裁切範圍內，看起來就是紅點消失了。
    UNREAD_IDS.rule1 = true
    panel, tree, drawRow = newPanel()
    texts, images = drawRow(4) -- file:rule1（未讀、未選中）
    checkEqual(texts[1].tint, "1,1,1", "未讀的公告列沒選中也是白字（與已讀的暗字分得出來）")
    checkEqual(images[#images].x, 319 - 14, "捲軸不可見時未讀點仍在 width-14")
    local availableNoScroll = tree.items[4].item.fitWidth
    tree.height = 48
    tree.vscroll = {
        x = tree.width - 16,
        width = 17,
        height = tree.height,
        getWidth = function(self) return self.width end,
        getHeight = function(self) return self.height end,
    }
    check(tree:isVScrollBarVisible(), "vscroll 必須由實際 scrollHeight > viewport 觸發")
    local stencilRect = nil
    tree.setStencilRect = function(_, x, y, w, h)
        stencilRect = { x = x, y = y, w = w, h = h }
    end
    tree.clearStencilRect = function() end
    tree:prerender()
    check(stencilRect ~= nil and stencilRect.w == tree.width - 13,
        "原生 listbox prerender 在 vscroll 可見時把 stencil 右緣收到 width-13")
    texts, images = drawRow(4)
    checkEqual(images[#images].x, 319 - 17 - 14,
        "捲軸可見時未讀點左移 17px（避開 stencil 右緣，不被裁掉）")
    checkEqual(tree.items[4].item.fitWidth, availableNoScroll - 17,
        "捲軸可見時文字可用寬同步少 17px（紅點與文字之間的 6px 間距不變）")
    tree.vscroll = nil
    UNREAD_IDS = {}

    -- I0：舊框架（rev 1）→ 綁定期就當沒有圖示。資產仍註冊著，所以擋的是 API 版本。
    local savedRevision = UI.API_REVISION
    UI.API_REVISION = 1
    dofile(MEDIA_LUA .. "client/NoticeBoard/NBPanel.lua") -- Icons 綁定重算：此環境下為 nil
    panel, tree, drawRow = newPanel()
    texts, images = drawRow(1)
    checkEqual(texts[1].text, "-", "I0 舊框架：分類記號退回 ASCII，資產在也不畫圖示")
    checkEqual(texts[2].x, 18, "I0 舊框架：分類文字留在 x=18")
    checkEqual(#images, 0, "I0 舊框架：不畫任何圖示")
    checkEqual(panel.sidebarButton.iconTexture, nil, "I0 舊框架：工具列按鈕沒有 iconTexture")
    checkEqual(panel.sidebarButton.width, plainSidebarWidth,
        "I0 舊框架：按鈕寬回到純文字寬（不留圖示的空欄）")
    checkEqual(panel.collapseAllButton.iconTexture, nil,
        "I0 舊框架：批次按鈕同樣沒有 iconTexture")
    checkEqual(panel.collapseAllButton.width, plainCollapseWidth,
        "I0 舊框架：批次按鈕寬回到純文字寬")
    UI.API_REVISION = savedRevision
    dofile(MEDIA_LUA .. "client/NoticeBoard/NBPanel.lua") -- 還原正常綁定
    setIconAssets(false)
end)()

-- ---------------------------------------------------------------------------
-- 重建範例的送出（管理視窗的確認框按下確定後呼叫 onExamplesLanguageSelected）與六則回饋。
-- 它會**直接覆寫伺服器 live tree** 的 categories.txt、README.txt 與選定語系的三份公告：
--   * 選了哪個語系就必須送哪個語系（接錯參數＝重建錯語系，服主的公告被換掉）；
--   * 送出成功／送不出去各一則（送出 != 伺服器已寫好）；
--   * server 的四種結果各一則，成功那則必須把檔數帶進文字；
--   * 每一則同時出 toast 與寫進管理視窗（NBAdmin.onStatus）；
--   * 非 admin 呼叫入口不得送出（按鈕本來就不存在，這是第二層）。
-- getText 的 stub 平常只回 "[key]"，這一段臨時換成會把參數接在後面的版本——
-- 否則「成功幾檔」與「送出的是哪個語系」進不進 toast 完全驗不到。
-- ---------------------------------------------------------------------------
;(function()
    local savedAccess = _G.getAccessLevel
    local savedGetText = _G.getText
    local savedToastShow = NBToast.show
    local toasts, statuses = {}, {}
    NBToast.show = function(message)
        toasts[#toasts + 1] = message
    end
    _G.NBAdmin = { onStatus = function(text) statuses[#statuses + 1] = text end }
    _G.getText = function(key, ...)
        local parts = { tostring(key) }
        local values = { ... }
        local index
        for index = 1, #values do
            parts[#parts + 1] = tostring(values[index])
        end
        return "[" .. table.concat(parts, "|") .. "]"
    end

    local function resetRequests()
        EXAMPLE_REQUESTS.count = 0
        EXAMPLE_REQUESTS.langs = {}
        CONTEXT_MENUS.list = {}
        toasts, statuses = {}, {}
    end

    _G.getAccessLevel = function() return "admin" end
    local panel = NBPanel:new()
    panel:createChildren()

    -- --- 1. 兩個語系各送一次：送出的語系必須與參數一致 ---------------------------
    local SELECTED = { "CH", "EN" }
    local selectIndex
    for selectIndex = 1, #SELECTED do
        local language = SELECTED[selectIndex]
        resetRequests()
        EXAMPLE_REQUESTS.allow = true
        panel:onExamplesLanguageSelected(language)
        checkEqual(EXAMPLE_REQUESTS.count, 1, "送出恰好一次：" .. language)
        checkEqual(EXAMPLE_REQUESTS.langs[1], language, "送出的語系必須就是參數：" .. language)
        checkEqual(#toasts, 1, "送出後必須有一則回饋：" .. language)
        checkEqual(toasts[1], "[IGUI_MinidoracatNB_ExamplesSent|" .. language .. "]",
            "送出成功顯示『已送出』並帶語系（連按兩次不同語系要分得出來）：" .. language)
        checkEqual(statuses[1], toasts[1], "同一則也寫進管理視窗：" .. language)
    end

    -- --- 3. 送不出去（網路層拋錯／client 端語系驗證失敗） -----------------------
    resetRequests()
    EXAMPLE_REQUESTS.allow = false
    panel:onExamplesLanguageSelected("CH")
    checkEqual(EXAMPLE_REQUESTS.count, 1, "送出失敗仍必須真的嘗試過一次")
    checkEqual(toasts[1], "[IGUI_MinidoracatNB_ExamplesSendFailed]",
        "送不出去必須明說，不得靜默（否則分不出按鈕壞了還是伺服器沒反應）")
    EXAMPLE_REQUESTS.allow = true

    -- --- 5. 權限當場被撤掉：確認框還在畫面上，但送出入口不得動作 ----------------
    resetRequests()
    _G.getAccessLevel = function() return "None" end
    panel:onExamplesLanguageSelected("CH")
    checkEqual(EXAMPLE_REQUESTS.count, 0, "非 admin 不得送出重建範例請求")
    checkEqual(#toasts, 0, "非 admin 的點擊不得留下任何 toast")
    _G.getAccessLevel = function() return "admin" end

    -- --- 6. server 的四種結果：走的是真正註冊上去的那個 handler -----------------
    toasts, statuses = {}, {}
    NBPanel.onExamplesStatus({ kind = "success", count = 5 })
    checkEqual(toasts[1], "[IGUI_MinidoracatNB_ExamplesDone|5]",
        "成功的 toast 必須帶上實際寫出的檔數")
    checkEqual(statuses[1], toasts[1], "伺服器結果也寫進管理視窗")

    toasts = {}
    NBPanel.onExamplesStatus({ kind = "failed" })
    checkEqual(toasts[1], "[IGUI_MinidoracatNB_ExamplesWriteFailed]",
        "伺服器寫入失敗必須有自己的訊息（不可與送出失敗共用）")

    toasts = {}
    NBPanel.onExamplesStatus({ kind = "cooldown" })
    checkEqual(toasts[1], "[IGUI_MinidoracatNB_ExamplesCooldown]",
        "冷卻中必須明說，不得看起來像成功")

    toasts = {}
    NBPanel.onExamplesStatus({ kind = "forbidden" })
    checkEqual(toasts[1], "[IGUI_MinidoracatNB_ExamplesForbidden]",
        "權限不足必須明說")

    -- 形狀壞掉不得炸面板、也不得出無意義的 toast
    toasts = {}
    NBPanel.onExamplesStatus(nil)
    NBPanel.onExamplesStatus("success")
    NBPanel.onExamplesStatus({})
    NBPanel.onExamplesStatus({ kind = "partial" })
    checkEqual(#toasts, 0, "不認識的狀態 payload 一律不出 toast")

    CONTEXT_MENUS.list = {}
    EXAMPLE_REQUESTS.count = 0
    EXAMPLE_REQUESTS.langs = {}
    _G.getAccessLevel = savedAccess
    _G.getText = savedGetText
    NBToast.show = savedToastShow
    _G.NBAdmin = nil
end)()

-- Voice preview lifecycle (volume itself lives in the settings window / ModOptions now)
-- and the mute reason the settings window shows.
;(function()
    local savedManager, savedToast, savedSandbox = getSoundManager, NBToast.show, SandboxVars
    local active, played, messages = {}, 0, {}
    local emitter = {
        setVolume = function(_, ref, volume) active[ref].volume = volume end,
        stopSoundLocal = function(_, ref) active[ref] = nil end,
    }
    _G.getSoundManager = function()
        return {
            getUIEmitter = function() return emitter end,
            playUISound = function(_, name)
                played = played + 1
                active[played] = { name = name, volume = 1 }
                return played
            end,
        }
    end
    NBToast.show = function(message) messages[#messages + 1] = message end
    _G.SandboxVars = {}
    SOUND_VOLUME.value, SOUND_VOLUME.saves = 1, 0
    local panel = NBPanel:new()
    panel:createChildren()
    panel:onVoiceLanguageSelected("EN")
    checkEqual(active[1].name, "MinidoracatNBVoiceENStacy", "language selection previews immediately")
    panel:onVoiceLanguageSelected("JP")
    check(active[1] == nil and active[2].name == "MinidoracatNBVoiceJPStacy",
        "new selection replaces only the previous preview")

    SOUND_VOLUME.value = 0
    panel:onVoiceLanguageSelected("EN")
    checkEqual(played, 2, "zero volume stops preview without starting a new sound")
    checkEqual(active[2], nil, "zero volume silences the preceding sample")
    check(contains(messages[#messages], "PreviewMuted"), "mute produces visible feedback")
    SOUND_VOLUME.value = 1
    _G.SandboxVars = { MinidoracatNB = { NotifySound = false } }
    panel:onVoiceLanguageSelected("EN")
    checkEqual(played, 2, "server mute applies to manual previews")
    _G.SandboxVars = {}
    panel:onVoiceLanguageSelected("EN")
    checkEqual(played, 3, "positive volume can preview again")

    -- 關面板：停試聽，並關掉錨在面板上的設定／管理視窗（兩個模組都可能缺席）
    local closed = {}
    _G.NBSettings = { close = function() closed[#closed + 1] = "settings" end }
    _G.NBAdmin = { close = function() closed[#closed + 1] = "admin" end }
    panel:setVisible(false)
    checkEqual(active[3], nil, "closing the panel stops its sample")
    checkEqual(table.concat(closed, ","), "settings,admin", "closing the panel closes both side windows")
    _G.NBSettings, _G.NBAdmin = nil, nil
    check(pcall(panel.setVisible, panel, false), "closing the panel works without the side windows")

    -- 收合不經 setVisible：update 進入收合時關一次兩個視窗；點面板（bringToTop）把開著的視窗提到它之上
    closed = {}
    _G.NBSettings = { close = function() closed[#closed + 1] = "settings" end,
        raise = function() closed[#closed + 1] = "raise-settings" end }
    _G.NBAdmin = { close = function() closed[#closed + 1] = "admin" end,
        raise = function() closed[#closed + 1] = "raise-admin" end }
    panel.getIsVisible = function() return true end
    panel.isCollapsed = false
    panel:update()
    panel.isCollapsed = true
    panel:update()
    panel:update()
    checkEqual(table.concat(closed, ","), "settings,admin", "collapsing closes both side windows once")
    panel.isCollapsed = false
    panel:update()
    closed = {}
    panel:bringToTop()
    checkEqual(table.concat(closed, ","), "raise-settings,raise-admin",
        "raising the panel raises the side windows after it")
    _G.NBSettings, _G.NBAdmin = nil, nil
    check(pcall(panel.bringToTop, panel), "raising works without the side windows")
    panel.getIsVisible = nil

    -- 未釘選自動收合（原版 onMouseMoveOutside）：設定／管理視窗開著時滑鼠在面板外不收合，都關了才收
    do
        -- harness 的基底沒有這個方法：照原版 ISCollapsableWindow.lua:237-245 的累加與門檻放一個替身
        -- （step＝multiplier／trueMultiplier／0.8，快轉時一次就超過 20）
        local step = 1
        ISCollapsableWindowJoypad.onMouseMoveOutside = function(self)
            if not self.pin and self:getMouseX() < 0 then
                self.collapseCounter = self.collapseCounter + step
                if self.collapseCounter > 20 and not self.isCollapsed then
                    self.isCollapsed = true
                end
            end
        end
        local settingsOpen = true
        _G.NBSettings = { isOpen = function() return settingsOpen end, close = function() end }
        panel.pin, panel.isCollapsed, panel.collapseCounter = false, false, 0
        panel.getMouseX = function() return -5 end
        for _ = 1, 30 do panel:onMouseMoveOutside(1, 0) end
        checkEqual(panel.isCollapsed, false, "設定視窗開著：滑鼠移到面板外不自動收合")
        step = 80
        panel:onMouseMoveOutside(1, 0)
        check(panel.isCollapsed == false and panel.pin == false, "快轉中一次加超過門檻也不收合，釘選狀態照舊")
        step = 1
        settingsOpen = false
        for _ = 1, 30 do panel:onMouseMoveOutside(1, 0) end
        checkEqual(panel.isCollapsed, true, "視窗都關了：照原版自動收合")
        _G.NBSettings, ISCollapsableWindowJoypad.onMouseMoveOutside = nil, nil
        panel.getMouseX, panel.isCollapsed, panel.pin = nil, false, true
    end

    -- Java visibility changes do not call NBPanel:setVisible.
    local visible = true
    panel.getIsVisible = function() return visible end
    panel:onVoiceLanguageSelected("EN")
    visible = false
    panel:update()
    checkEqual(active[4], nil, "native Toggle UI stops the sample through update")
    checkEqual(played, 4, "native hiding never starts a preview")
    panel.getIsVisible = nil

    -- 設定視窗的靜音說明：服主關掉優先，其次是玩家的開關，最後才是音量 0
    _G.SandboxVars = { MinidoracatNB = { NotifySound = false } }
    checkEqual(NBPanel.muteReason(), "server", "server mute wins over everything")
    _G.SandboxVars = {}
    SOUND_VOLUME.value = 1
    checkEqual(NBPanel.muteReason(), nil, "audible when nothing mutes it")
    SOUND_VOLUME.value = 0
    checkEqual(NBPanel.muteReason(), "volume", "volume 0 without a player switch reads as volume")
    local savedSoundEnabled = NBOptions.soundEnabled
    NBOptions.soundEnabled = function() return false end
    SOUND_VOLUME.value = 0 -- soundVolume() is 0 while the switch is off, volume stays configured
    NBOptions.volumePercent = function() return 60 end
    checkEqual(NBPanel.muteReason(), "self", "player switch off reads as self")
    NBOptions.volumePercent = function() return SOUND_VOLUME.value * 100 end
    NBOptions.soundEnabled = savedSoundEnabled
    SOUND_VOLUME.value = 1
    checkEqual(NBPanel.VOICE_CHOICES[1], "chime", "voice choices are exported in menu order")
    checkEqual(NBPanel.voiceChoiceLabel("CH"), "[IGUI_MinidoracatNB_Voice_CH]",
        "voice labels are exported for the settings window")
    _G.getSoundManager = savedManager
    NBToast.show, _G.SandboxVars = savedToast, savedSandbox
    SOUND_VOLUME.value, VOICE_PREFERENCE.value = 1, "chime"
end)()

-- Native ModOptions serialization: one volume source, verified saves and retry.
;(function()
    local savedOptions, savedAPI = NBOptions, PZAPI
    local savedReader, savedWriter, savedSplit = getFileReader, getFileWriter, luautils.split
    local disk = "slider|MinidoracatNoticeBoard|sound_volume|60\n"
        .. "tickbox|Other|enabled|false\n"
    local writes, dropWrites, failReads = 0, false, false
    _G.getFileReader = function(path)
        assert(path == "ModOptions.ini")
        if failReads then error("read unavailable") end
        local lines = string.gmatch(disk, "[^\r\n]+")
        return { readLine = function() return (lines()) end, close = function() end }
    end
    _G.getFileWriter = function(path)
        assert(path == "ModOptions.ini")
        writes = writes + 1
        local text = ""
        return {
            write = function(_, value) text = text .. value end,
            close = function() if not dropWrites then disk = text end end,
        }
    end
    luautils.split = string.split
    local native = gameFile("ModOptions.ini")
    local nativeLines = native.lines
    local usedNative = false
    native.lines = function() usedNative = true; return nativeLines() end
    GameFile.MOD_OPTIONS = native
    dofile(VANILLA_LUA .. "/client/PZAPI/ModOptions.lua")
    local other = PZAPI.ModOptions:create("Other", "Other")
    other:addTickBox("enabled", "Enabled", true)
    _G.NBOptions = nil
    dofile(MEDIA_LUA .. "client/NoticeBoard/NBOptions.lua")
    checkEqual(NBOptions.volumePercent(), 60, "load existing volume from native settings")
    check(usedNative, "42.23 原版 ModOptions 經 GameFile.MOD_OPTIONS 讀主檔")
    check(NBOptions.setVolumePercent(25, false), "live adjustment accepted")
    checkEqual(NBOptions.soundVolume(), 0.25, "live adjustment affects notification gain")
    checkEqual(writes, 0, "uncommitted adjustment never saves")
    check(NBOptions.setVolumePercent(75, true), "committed volume verifies on disk")
    other:getOption("enabled"):setValue(true) -- Clear the live value before testing durable reload.
    PZAPI.ModOptions:load()
    checkEqual(NBOptions.volumePercent(), 75, "native reload restores committed volume")
    checkEqual(other:getOption("enabled"):getValue(), false, "save preserves other mods' settings")
    dropWrites = true
    checkEqual(NBOptions.setVolumePercent(80, true), false, "silent write loss is reported")
    checkEqual(NBOptions.volumePercent(), 80, "failed save retains the live adjustment")
    dropWrites = false
    check(NBOptions.setVolumePercent(80, true), "same value can retry a failed save")
    NBOptions._options:getOption(NBOptions.SOUND_ENABLED):setValue(false)
    checkEqual(NBOptions.volumePercent(), 80, "muting does not erase the configured volume")
    checkEqual(NBOptions.soundVolume(), 0, "muting still disables playback")
    checkEqual(NBOptions.setVolumePercent(0 / 0, true), false, "NaN never enters native settings")
    check(NBOptions.setVolumePercent(200, true), "out-of-range volume is clamped")
    checkEqual(NBOptions.volumePercent(), 100, "volume cannot exceed 100 percent")

    -- 入口顯示選項：ini 沒有這一行＝顯示；套用時讀值立即更新並通知入口。
    checkEqual(NBOptions.showButton(), true, "ini 沒有 show_button：預設顯示")
    local savedFloat, applied = NBFloatButton, 0
    _G.NBFloatButton = { onOptionsApplied = function() applied = applied + 1 end }
    NBOptions._options:getOption(NBOptions.SHOW_BUTTON):setValue(false)
    NBOptions._options:apply()
    check(NBOptions.showButton() == false and applied == 1, "選項關＋套用：讀值立即變 false 並通知入口")
    NBOptions._options:getOption(NBOptions.SHOW_BUTTON):setValue(true)
    NBOptions._options:apply()
    check(NBOptions.showButton() == true and applied == 2, "選項開＋套用：讀值恢復並通知入口")
    _G.NBFloatButton = savedFloat

    -- Voice actor combo: index order is the persistence contract; missing/bad values mean Stacy.
    local combo = NBOptions._options:getOption(NBOptions.VOICE_ACTOR)
    checkEqual(table.concat(combo.values, ","), "[IGUI_MinidoracatNB_VoiceActor_stacy],"
        .. "[IGUI_MinidoracatNB_VoiceActor_yui],[IGUI_MinidoracatNB_VoiceActor_classic]",
        "actor combo order is Stacy, Yui, Classic")
    checkEqual(NBOptions.voiceActor(), "stacy", "missing actor row defaults to Stacy")
    check(NBOptions.setVoiceActor("yui"), "actor pick verifies on disk")
    check(contains(disk, "combobox|MinidoracatNoticeBoard|voice_actor|2"),
        "actor persists as its combo index")
    combo:setValue(1)
    PZAPI.ModOptions:load()
    checkEqual(NBOptions.voiceActor(), "yui", "native reload restores the picked actor")
    checkEqual(NBOptions.setVoiceActor("bogus"), false, "unknown actor is rejected")
    checkEqual(NBOptions.voiceActor(), "yui", "rejected actor leaves the choice alone")
    dropWrites = true
    checkEqual(NBOptions.setVoiceActor("classic"), false, "silent actor write loss is reported")
    checkEqual(NBOptions.voiceActor(), "classic", "failed actor save keeps the live choice")
    dropWrites = false
    disk = string.gsub(disk, "voice_actor|%d+", "voice_actor|9")
    PZAPI.ModOptions:load()
    checkEqual(NBOptions.voiceActor(), "stacy", "out-of-range stored actor falls back to Stacy")
    failReads = true
    _G.NBOptions = nil
    dofile(MEDIA_LUA .. "client/NoticeBoard/NBOptions.lua")
    local previousWrites = writes
    checkEqual(NBOptions.setVolumePercent(35, true), false, "failed initial load blocks saving")
    checkEqual(writes, previousWrites, "failed load cannot overwrite unread settings")
    failReads = false
    check(NBOptions.setVolumePercent(35, true), "user can retry after an initial load failure")
    checkEqual(NBOptions.volumePercent(), 35, "retry restores editable volume")

    -- show_button 寫在 ini：重進遊戲（新的 ModOptions 註冊）讀回隱藏；讀不到 ini 一律顯示。
    disk = disk .. "tickbox|MinidoracatNoticeBoard|show_button|false\n"
    dofile(VANILLA_LUA .. "/client/PZAPI/ModOptions.lua")
    _G.NBOptions = nil
    dofile(MEDIA_LUA .. "client/NoticeBoard/NBOptions.lua")
    checkEqual(NBOptions.showButton(), false, "ini 存了 false：讀回隱藏")
    failReads = true
    dofile(VANILLA_LUA .. "/client/PZAPI/ModOptions.lua")
    _G.NBOptions = nil
    dofile(MEDIA_LUA .. "client/NoticeBoard/NBOptions.lua")
    checkEqual(NBOptions.showButton(), true, "讀不到 ModOptions.ini：入口照樣顯示")
    failReads = false

    -- 回歸：這次啟動還沒讀過值，就在選項畫面按套用（MainOptions.lua:3760-3766：畫面值寫回
    -- option → 逐頁 options:apply() → save）。apply 不得觸發全域 load，否則所有 MOD 頁剛套用
    -- 的值被 ini 舊值蓋回、再被 save 寫回去，玩家的改動全部消失。
    disk = "tickbox|Other|enabled|false\n"
        .. "tickbox|MinidoracatNoticeBoard|show_button|false\n"
        .. "slider|MinidoracatNoticeBoard|sound_volume|60\n"
    dofile(VANILLA_LUA .. "/client/PZAPI/ModOptions.lua")
    local otherPage = PZAPI.ModOptions:create("Other", "Other")
    otherPage:addTickBox("enabled", "Enabled", true)
    _G.NBOptions = nil
    dofile(MEDIA_LUA .. "client/NoticeBoard/NBOptions.lua")
    PZAPI.ModOptions:load() -- MainOptions:addModOptionsPanel 建頁時那一次（MainOptions.lua:2796）
    local loads, realLoad = 0, PZAPI.ModOptions.load
    PZAPI.ModOptions.load = function(...)
        loads = loads + 1
        return realLoad(...)
    end
    otherPage:getOption("enabled"):setValue(true)
    NBOptions._options:getOption(NBOptions.SHOW_BUTTON):setValue(true)
    NBOptions._options:getOption(NBOptions.SOUND_VOLUME):setValue(15)
    local savedFloatButton = NBFloatButton
    _G.NBFloatButton = nil
    for _, page in ipairs(PZAPI.ModOptions.Data) do page:apply() end
    PZAPI.ModOptions:save()
    _G.NBFloatButton = savedFloatButton
    checkEqual(loads, 0, "還沒讀過值時套用：apply 不觸發 ModOptions:load()")
    check(contains(disk, "tickbox|Other|enabled|true")
        and contains(disk, "tickbox|MinidoracatNoticeBoard|show_button|true")
        and contains(disk, "slider|MinidoracatNoticeBoard|sound_volume|15"),
        "套用的值（含別的 MOD 頁）原樣寫進 ini，不被 ini 舊值蓋回")
    checkEqual(NBOptions.showButton(), true, "套用後入口讀值＝剛套用的值")

    checkEqual(NBOptions.volumePercent(), 15, "首次讀取使用剛套用的值")
    local loadsBeforeSave = loads
    GameFile.MOD_OPTIONS = native
    -- 私檔與原版主檔蓄意相反：不論成功或吞寫，都不能從私檔判斷。
    _G.getModStorage = function() error("native options are not mod data") end
    local mainReader = getFileReader
    _G.getFileReader = function()
        return { readLine = string.gmatch("slider|MinidoracatNoticeBoard|sound_volume|40", "[^\n]+"),
            close = function() end }
    end
    check(NBOptions.setVolumePercent(30, true), "舊私檔不能誤報主檔寫入失敗")
    dropWrites = true
    check(not NBOptions.setVolumePercent(40, true), "私檔碰巧相同也不能掩蓋主檔寫入失敗")
    checkEqual(loads, loadsBeforeSave, "驗證不觸發全域 reload")
    _G.getModStorage, _G.getFileReader = nil, mainReader
    GameFile.MOD_OPTIONS = nil
    _G.NBOptions, _G.PZAPI = savedOptions, savedAPI
    _G.getFileReader, _G.getFileWriter, luautils.split = savedReader, savedWriter, savedSplit
end)()

-- ---------------------------------------------------------------------------
-- 公告很多時的瀏覽：目錄列把標題開頭的日期拆到右側、分類列寫未讀數、側欄有一行未讀總數、
-- 閱讀區底部有上一則／下一則／下一則未讀，連結常駐底線。
-- 這兩段共用同一份快照（7 則、3 個分類）與「帶參數的 getText」：全域 stub 不看參數，
-- 這裡要看得出填進字串的數字。
-- ---------------------------------------------------------------------------
local function browseFile(id, title, category)
    return { id = id, title = title, category = category, h = id, content = "# " .. title }
end
local BROWSE_SNAPSHOT = { sid = "s",
    categories = {
        { key = "10_news", label = "News" },
        { key = "20_old", label = "Archive" },
    },
    files = {
        browseFile("welcome", "Welcome", ""),
        browseFile("n1", "2026/11/17 Server maintenance", "10_news"),
        browseFile("n2", "2026-1-5 New year event", "10_news"),
        browseFile("n3", "2026.12.31 Wipe notice", "10_news"),
        browseFile("n4", "2026/13/01 Not a date", "10_news"),
        browseFile("n5", "2026/11/17", "10_news"),
        browseFile("o1", "1.2.3 patch notice", "20_old"),
    } }
local function newBrowsePanel()
    local panel = NBPanel:new()
    panel:createChildren()
    panel.resizeWidget = { getIsVisible = function() return true end }
    panel:setSnapshot(BROWSE_SNAPSHOT, nil)
    return panel
end
-- 文件樹上某一列的 entry 與索引（kind 是 "category"／"file"，ident 是分類鍵或裸檔名）
local function browseRow(panel, kind, ident)
    local items = panel.docTree.items
    for index = 1, #items do
        local entry = items[index].item
        if entry.kind == kind and (entry.id or entry.key) == ident then
            return entry, index
        end
    end
    return nil
end
-- 沒帶參數的鍵照全域 stub 走（工具列用短標籤，否則長鍵名會把面板的最小寬度撐大）
local plainGetText = _G.getText
local function getTextWithArgs(key, ...)
    if select("#", ...) > 0 then
        return "[" .. tostring(key) .. ":" .. table.concat({ ... }, ",") .. "]"
    end
    return plainGetText(key)
end

-- 框架的 Focus 在這一段沒載入（harness 只 dofile V1.lua）：同時驗「沒有鍵盤導覽時滑鼠照樣能用」。
;(function()
    local savedGetText = _G.getText
    _G.getText = getTextWithArgs
    local function click(button)
        button.onclick(button.target, button)
    end

    check(NBPanel.keyboardTargets == nil and NBPanel.onKeyPress == nil and NBPanel.onJoypadDown == nil,
        "框架沒有 Focus 時面板不掛任何鍵盤／手把覆寫")

    UNREAD_IDS = { n2 = true, n3 = true, o1 = true }
    local panel = newBrowsePanel()
    local tree = panel.docTree

    -- 標題開頭的日期：年在前，/ - . 三種分隔符都拆，月日補零成 MM/DD
    local entry, index = browseRow(panel, "file", "n1")
    checkEqual(entry.label, "Server maintenance", "目錄列先寫標題，日期不佔開頭")
    checkEqual(entry.trail, "11/17", "日期縮成 MM/DD 放到列的右側")
    checkEqual(browseRow(panel, "file", "n2").label, "New year event", "- 分隔的日期同樣拆開")
    checkEqual(browseRow(panel, "file", "n2").trail, "01/05", "個位數的月、日補零")
    checkEqual(browseRow(panel, "file", "n3").trail, "12/31", ". 分隔的日期同樣拆開")
    entry = browseRow(panel, "file", "n4")
    check(entry.label == "2026/13/01 Not a date" and entry.trail == nil, "月份 13 不是日期：原樣顯示")
    entry = browseRow(panel, "file", "n5")
    check(entry.label == "2026/11/17" and entry.trail == nil,
        "只有日期沒有標題：原樣顯示，不留一列空白")
    entry = browseRow(panel, "file", "o1")
    check(entry.label == "1.2.3 patch notice" and entry.trail == nil, "版本號開頭不當成日期")
    checkEqual(panel.fileEntries.n1.title, "2026/11/17 Server maintenance",
        "搜尋索引與 Toast 用的標題仍是全名")

    -- 列的畫法（側欄 319、無圖示版面：公告列文字 x=26、右側留白 20）。
    -- "11/17" = 5 字 x 8px = 40，結尾對齊 319-20=299 → x=259；標題可用寬 = 319-26-20-(40+6) = 227
    local texts = {}
    tree.drawText = function(_, text, x) texts[#texts + 1] = { text = text, x = x } end
    tree.items[index].index = index
    tree:doDrawItem(0, tree.items[index], false)
    checkEqual(texts[1].text, "Server maintenance", "列上畫的是拆掉日期的標題")
    checkEqual(texts[2].text, "11/17", "右側畫出日期")
    checkEqual(texts[2].x, 259, "日期的結尾對齊列的右側留白")
    checkEqual(tree.items[index].item.fitWidth, 227, "標題的可用寬扣掉日期與 6px 間距")
    checkEqual(tree.items[index].tooltip, "2026/11/17 Server maintenance",
        "日期被縮短的列，提示框給完整標題（含年份）")
    tree.width = 100
    texts = {}
    tree:doDrawItem(0, tree.items[index], false)
    checkEqual(#texts, 1, "側欄太窄（小字會佔掉一半以上）時標題優先，不畫日期")
    checkEqual(tree.items[index].item.fitWidth, 54, "不畫日期時標題拿回整段寬度（100-26-20）")
    tree.width = 319

    -- 分類列的未讀數（含收合起來看不見的）與側欄的未讀行
    checkEqual(browseRow(panel, "category", "10_news").trail, "2", "分類列寫出它底下有幾則未讀")
    checkEqual(browseRow(panel, "category", "20_old").trail, "1", "每個分類各算各的")
    checkEqual(browseRow(panel, "category", "").trail, nil, "沒有未讀的分類不寫數字")
    local summary = {}
    panel.drawText = function(_, text, x, y) summary[#summary + 1] = { text = text, x = x, y = y } end
    local chip = panel.unreadFilterButton
    checkEqual(chip.fullTitle, "[IGUI_MinidoracatNB_UnreadCount:3]", "側欄標頭的「只看未讀」chip 寫出全部未讀數")
    check(chip.x == 4 and chip.y == panel.expandAllButton.y,
        "chip 在側欄標頭列、和全部展開／收合同一列")
    check(#chip.title < #chip.fullTitle and chip.x + chip.width <= panel.expandAllButton.x - 4,
        "chip 放不下全文時截斷，夾在全部展開鈕左邊、不壓到按鈕")
    check(chip.enable ~= false and chip.backgroundColor ~= NBSkin.COLORS.TAB_SELECTED_FILL,
        "有未讀：chip 可按、還沒開")
    panel:drawUnreadSummary()
    checkEqual(#summary, 0, "沒在搜尋時標頭左邊由 chip 畫，drawUnreadSummary 不畫")

    -- 導覽列：位置字、按鈕狀態與幾何。無圖示版面：< 與 > 各寬 8+16=24；
    -- 位置字欄寬照「7,7」那句量（36 字 = 288）；未讀鈕 33 字 x 8 + 16 = 280。
    checkEqual(panel.selectedFileId, "welcome", "起點是第一則")
    checkEqual(panel.navPositionText, "[IGUI_MinidoracatNB_NavPosition:1,7]", "位置字：第 1／7 則")
    checkEqual(panel.navPrevButton.enable, false, "第一則：上一則停用")
    check(panel.navNextButton.enable ~= false, "第一則：下一則可用")
    checkEqual(panel.navUnreadButton.title, "[IGUI_MinidoracatNB_NextUnread:3]",
        "下一則未讀鈕寫出還剩幾則")
    checkEqual(panel.navPrevButton.x, 325, "上一則貼齊內文區左緣（側欄 319 + 6）")
    checkEqual(panel.navPrevButton.y, 719, "上一則在導覽列裡垂直置中（導覽列頂 718 + 1）")
    checkEqual(panel.navNextButton.x, 649, "下一則在位置字欄的右邊（325+24+6+288+6）")
    checkEqual(panel.navUnreadButton.x + panel.navUnreadButton.width, 992,
        "下一則未讀靠右，離面板右緣 6px")
    local centred = {}
    panel.drawTextCentre = function(_, text, x) centred[#centred + 1] = { text = text, x = x } end
    panel:drawNavBar()
    check(#centred == 1 and centred[1].text == panel.navPositionText and centred[1].x == 499,
        "位置字置中畫在上一則與下一則之間（355 + 288/2）")

    -- 出錯的占位多畫一行「接下來怎麼辦」；同步中與沒有公告維持一行
    local function placeholderLines(state)
        local lines = {}
        panel.contentState = state
        panel.drawTextCentre = function(_, _, _, y) lines[#lines + 1] = y end
        panel:drawContentPlaceholder()
        return lines
    end
    local timeoutLines = placeholderLines("timeout")
    check(#timeoutLines == 2 and timeoutLines[2] == timeoutLines[1] + 22,
        "同步逾時的占位有第二行（字高 18 + 間距 4）")
    -- 無法顯示改畫內文區頂端的錯誤橫幅（三行：哪裡錯、哪一份、怎麼辦），不走置中的占位字
    local bannerTexts = {}
    panel.drawText = function(_, text, x, y) bannerTexts[#bannerTexts + 1] = { text = text, y = y } end
    checkEqual(#placeholderLines("error"), 0, "無法顯示不畫置中占位")
    check(#bannerTexts == 3 and bannerTexts[2].y == bannerTexts[1].y + 22
        and bannerTexts[1].y > panel.richText:getY() - panel:bodyTopHeight(),
        "錯誤橫幅三行，畫在麵包屑下面")
    panel.drawText = function(_, text, x, y) summary[#summary + 1] = { text = text, x = x, y = y } end
    checkEqual(#placeholderLines("syncing"), 1, "同步中只有一行")
    checkEqual(#placeholderLines("empty"), 1, "沒有公告只有一行")
    panel.contentState = "ready"

    -- 下一則／上一則：照目錄順序跨分類，換過去就標已讀
    click(panel.navNextButton)
    checkEqual(panel.selectedFileId, "n1", "下一則跨過分類邊界（根層 → News）")
    click(panel.navNextButton)
    checkEqual(panel.selectedFileId, "n2", "再下一則")
    checkEqual(UNREAD_IDS.n2, nil, "用導覽列換到的公告標成已讀")
    checkEqual(panel.navUnreadButton.title, "[IGUI_MinidoracatNB_NextUnread:2]",
        "看過一則，未讀鈕的數字跟著少")
    checkEqual(browseRow(panel, "category", "10_news").trail, "1", "分類列的未讀數就地更新")
    checkEqual(tree.cursor, select(2, browseRow(panel, "file", "n2")), "鍵盤游標跟著選取走")
    click(panel.navPrevButton)
    checkEqual(panel.selectedFileId, "n1", "上一則")

    -- 目標在收合的分類裡：自動展開，但不改玩家的收合紀錄
    panel:selectFile("welcome", false)
    panel:onTreeRowClicked(browseRow(panel, "category", "10_news"))
    checkEqual(browseRow(panel, "file", "n1"), nil, "前提：News 已收合")
    local writesBefore = #COLLAPSED_PREFERENCE.writes
    click(panel.navNextButton)
    checkEqual(panel.selectedFileId, "n1", "下一則落在收合的分類裡")
    check(browseRow(panel, "file", "n1") ~= nil, "那個分類被展開，選到的公告在目錄上看得到")
    checkEqual(#COLLAPSED_PREFERENCE.writes, writesBefore, "自動展開不寫收合偏好")

    -- 頭尾不繞
    panel:selectFile("o1", false)
    checkEqual(panel.navPositionText, "[IGUI_MinidoracatNB_NavPosition:7,7]", "最後一則的位置字")
    checkEqual(panel.navNextButton.enable, false, "最後一則：下一則停用（不繞回開頭）")
    checkEqual(panel:stepFile(1), false, "最後一則再往下：不動")
    checkEqual(panel.selectedFileId, "o1", "選取留在最後一則")

    -- 下一則未讀：從目前這一則往後找，到尾端繞回開頭；看完就停用
    UNREAD_IDS = { n3 = true, o1 = true }
    panel:selectFile("n5", false)
    click(panel.navUnreadButton)
    checkEqual(panel.selectedFileId, "o1", "往後找到的第一則未讀")
    checkEqual(UNREAD_IDS.o1, nil, "跳過去就標已讀")
    click(panel.navUnreadButton)
    checkEqual(panel.selectedFileId, "n3", "後面沒有未讀了：繞回開頭繼續找")
    checkEqual(panel.navUnreadButton.enable, false, "全部看完：下一則未讀停用")
    checkEqual(panel:nextUnread(), false, "沒有未讀時不動")
    checkEqual(panel.selectedFileId, "n3", "選取不變")
    checkEqual(chip.fullTitle, "[IGUI_MinidoracatNB_UnreadNone]", "沒有未讀時 chip 改寫「沒有未讀」")
    checkEqual(chip.enable, false, "沒有未讀、篩選沒開：chip 停用")

    -- 搜尋中：上一則／下一則只走命中的公告（n3、o1 的標題有 notice）
    panel:selectFile("welcome", false)
    panel:updateLayout()
    local richTop = panel.richText:getY()
    panel:setSearchQuery("notice")
    checkEqual(panel.selectedFileId, "welcome", "打字只篩選目錄，不換公告")
    checkEqual(panel.navPositionText, "", "目前這一則不在搜尋結果裡：不寫位置")
    check(panel.navPrevButton.enable == false and panel.navNextButton.enable ~= false,
        "不在搜尋結果裡時只能往下走到第一筆命中")
    checkEqual(panel.docTree.y, 95, "搜尋中文件樹不讓位：本篇第幾筆搬到內文的搜尋列")
    checkEqual(panel.richText:getY() - richTop, panel.stripRowHeight, "搜尋中內文往下讓出一列搜尋列")
    summary = {}
    panel:drawUnreadSummary()
    local shown = summary[1].text:gsub("%.%.%.$", "")
    check(#shown > 0 and ("[IGUI_MinidoracatNB_SearchMatchCount:2]"):find(shown, 1, true) == 1
        and panel.unreadSummaryCache.count == 2, "搜尋中側欄標頭寫符合幾則（窄側欄截斷）")
    checkEqual(panel.navUnreadAllText, "[IGUI_MinidoracatNB_UnreadAll:0]", "搜尋中全部未讀數搬到導覽列")
    checkEqual(panel.navUnreadAllX, nil, "導覽列放不下「全部未讀」時不畫，不壓到下一則")
    summary = {}
    panel:drawSearchStrip()
    check(summary[1] and summary[1].text:find("[IGUI_Mini", 1, true) == 1
        and summary[1].x > 319 and summary[1].x + 8 * #summary[1].text <= panel.searchPrevHitButton.x,
        "搜尋列從內文左緣寫「搜尋：查詢字」，截在上一筆鈕前面")
    check(summary[2] and summary[2].text ~= ""
        and summary[2].x + 8 * #summary[2].text <= panel.searchPrevHitButton.x,
        "筆數狀態也在搜尋列上、不超過上一筆鈕")
    -- 長查詢字（貼上一大段）：狀態仍留在列上，不被查詢字整段擠掉
    panel:setSearchQuery(string.rep("x", 3000))
    summary = {}
    panel:drawSearchStrip()
    check(summary[2] and summary[2].text:find("[IGUI_Mini", 1, true) == 1,
        "長查詢字：筆數狀態照樣顯示（只截短不消失）")
    panel:setSearchQuery("notice")
    click(panel.navNextButton)
    checkEqual(panel.selectedFileId, "n3", "搜尋中的下一則＝第一筆命中")
    -- 本篇有命中＋長查詢字：第幾筆、共幾筆兩個數字都完整畫出（放不下全文就改 N/M），不被查詢字截掉
    do
        local total = #panel.searchHits
        check(total > 0, "前提：n3 有命中")
        panel.searchDisplayQuery = string.rep("x", 300)
        panel.searchStripCache = nil
        summary = {}
        panel:drawSearchStrip()
        local status = summary[2] and summary[2].text or ""
        local index = tostring(panel.searchHitIndex)
        check(status == "[IGUI_MinidoracatNB_SearchHitPosition:" .. index .. "," .. total .. "]"
            or status == index .. "/" .. total, "長查詢字：第幾筆與共幾筆都完整（" .. status .. "）")
        check(summary[2] and summary[2].x + 8 * #status <= panel.searchPrevHitButton.x, "狀態不壓上一筆鈕")
        -- 極窄：連省略號都放不下的那段不畫，畫出來的字都不壓到上一筆鈕；放得下 N/M 時它完整
        local savedPrevX, textX = panel.searchPrevHitButton.x, summary[1].x
        for _, room in ipairs({ 70, 12 }) do
            panel.searchPrevHitButton.x = textX + room
            panel.searchStripCache = nil
            summary = {}
            panel:drawSearchStrip()
            for _, drawn in ipairs(summary) do
                check(drawn.x + 8 * #drawn.text <= panel.searchPrevHitButton.x,
                    "寬 " .. room .. "：「" .. drawn.text .. "」不壓上一筆鈕")
            end
            if room == 70 then
                checkEqual(panel.searchStripCache.status, index .. "/" .. total, "寬 70：N/M 完整")
            end
        end
        panel.searchPrevHitButton.x = savedPrevX
        panel.searchDisplayQuery = "notice"
        panel.searchStripCache = nil
    end
    checkEqual(panel.navPositionText, "[IGUI_MinidoracatNB_NavPosition:1,2]", "位置字的分母換成命中數")
    click(panel.navNextButton)
    checkEqual(panel.selectedFileId, "o1", "搜尋中的下一則跳過沒命中的公告")
    checkEqual(panel.navNextButton.enable, false, "最後一筆命中：下一則停用")
    panel:setSearchQuery("")
    checkEqual(panel.navPositionText, "[IGUI_MinidoracatNB_NavPosition:7,7]",
        "清掉搜尋：回到全部公告裡的位置")
    checkEqual(panel.docTree.y, 95, "清掉搜尋：文件樹回到原位")

    -- 內文捲動（PgUp／PgDn 與手把右搖桿共用）：夾在內容範圍內
    local scrollY = 0
    panel.richText.getYScroll = function() return scrollY end
    panel.richText.setYScroll = function(_, value) scrollY = value end
    panel.richText.getScrollHeight = function() return 5000 end
    panel:scrollBody(100)
    checkEqual(scrollY, -100, "往下捲 100px")
    panel:scrollBody(-500)
    checkEqual(scrollY, 0, "往上不超過開頭")
    panel:scrollBody(99999)
    checkEqual(scrollY, -(5000 - panel.richText:getHeight()), "往下不超過內容底（內容高 5000 - 可視高）")

    -- 窄視窗：位置字放不下就不畫，下一則緊接上一則，不和右側的未讀鈕重疊
    panel:setWidth(700)
    panel:updateLayout()
    checkEqual(panel.navNextButton.x, 260, "700 寬：下一則緊接上一則（側欄 224+6+24+6）")
    check(panel.navNextButton.x + panel.navNextButton.width <= panel.navUnreadButton.x,
        "700 寬：下一則不和未讀鈕重疊")
    centred = {}
    panel:drawNavBar()
    checkEqual(#centred, 0, "位置字放不下時不畫")
    -- 側欄收起來：導覽列從內文左緣起算，照常可用
    panel:setWidth(998)
    panel:onSidebarToggle()
    panel:updateLayout()
    checkEqual(panel.navPrevButton.x, 6, "側欄收起來時上一則貼齊面板左緣")
    click(panel.navPrevButton)
    checkEqual(panel.selectedFileId, "n5", "側欄收起來時照樣能換公告")

    -- 連結常駐 1px 底線：只畫可視範圍內的那幾段；滑鼠指著的換亮色
    local owner = NBPanel:new()
    local richText = newRichText()
    owner.richText, richText.owner = richText, owner
    local near = { url = "a", indices = {}, segments = { { x1 = 10, x2 = 50, y1 = 100, y2 = 118 } } }
    local far = { url = "b", indices = {}, segments = { { x1 = 10, x2 = 50, y1 = 900, y2 = 918 } } }
    owner.linkHitRegions = { near, far }
    local hovered = nil
    owner.getHoveredLink = function() return hovered end
    local viewY = 0
    richText.getYScroll = function() return viewY end
    local lines
    richText.drawRect = function(_, x, y, w, h, a, r, g, b)
        if h == 1 and x == 10 then
            lines[#lines + 1] = { y = y, w = w, r = r, g = g, b = b }
        end
    end
    local LINK, LINK_HOVER = NBSkin.COLORS.LINK, NBSkin.COLORS.LINK_HOVER
    lines = {}
    richText:render()
    check(#lines == 1 and lines[1].y == 117 and lines[1].w == 40,
        "可視範圍（0-400）內的連結在字的底緣畫 1px 底線，寬＝連結文字寬")
    check(lines[1].r == LINK.r and lines[1].g == LINK.g and lines[1].b == LINK.b, "底線是連結色")
    viewY = -800
    lines = {}
    richText:render()
    check(#lines == 1 and lines[1].y == 917,
        "捲到 800：只畫看得到的那個連結，捲出去的不畫到工具列或導覽列上")
    hovered = far
    lines = {}
    richText:render()
    check(lines[1].r == LINK_HOVER.r and lines[1].g == LINK_HOVER.g and lines[1].b == LINK_HOVER.b,
        "滑鼠指著的連結底線換亮色")

    UNREAD_IDS = {}
    SIDEBAR_PREFERENCE.value = nil
    COLLAPSED_PREFERENCE.keys, COLLAPSED_PREFERENCE.writes = {}, {}
    _G.getText = savedGetText
end)()

-- 只看未讀：側欄標頭的 chip 是開關（這一段沒載 Focus 與 Controls：滑鼠點、原生按鈕）。
;(function()
    local savedGetText = _G.getText
    _G.getText = getTextWithArgs
    UNREAD_IDS, READ_MARKS = { n2 = true, o1 = true }, {}
    COLLAPSED_PREFERENCE.keys, COLLAPSED_PREFERENCE.writes = {}, {}
    local panel = newBrowsePanel()
    local chip = panel.unreadFilterButton
    local function click(button)
        button.onclick(button.target, button)
    end
    local function fileRows()
        local ids = {}
        for index = 1, #panel.docTree.items do
            local entry = panel.docTree.items[index].item
            if entry.kind == "file" then
                ids[#ids + 1] = entry.id
            end
        end
        return table.concat(ids, ",")
    end
    local chipShown
    chip.setVisible = function(_, visible) chipShown = visible end

    checkEqual(fileRows(), "welcome,n1,n2,n3,n4,n5,o1", "前提：篩選關著時列出全部公告")
    panel:onTreeRowClicked(browseRow(panel, "category", "10_news"))
    checkEqual(browseRow(panel, "file", "n2"), nil, "前提：玩家把 News 收起來")
    local writes = #COLLAPSED_PREFERENCE.writes
    READ_MARKS = {} -- 開面板時選到的第一則已標過已讀
    click(chip)
    check(panel.unreadOnly and chip.backgroundColor == NBSkin.COLORS.TAB_SELECTED_FILL,
        "按 chip：只看未讀開啟、chip 換成選中的底色")
    checkEqual(fileRows(), "n2,o1", "只列未讀的公告；玩家收起來的 News 在篩選中攤開")
    checkEqual(browseRow(panel, "category", ""), nil, "沒有未讀的分類整列不出現")
    check(panel.selectedFileId == "welcome" and #READ_MARKS == 0, "開篩選不換公告、不標已讀")
    checkEqual(panel.navPositionText, "", "目前這一則不在清單裡：不寫位置")
    panel:onTreeRowClicked(browseRow(panel, "category", "20_old"))
    checkEqual(browseRow(panel, "file", "o1"), nil, "篩選中也能收合分類")
    panel:onTreeRowClicked(browseRow(panel, "category", "20_old"))
    checkEqual(#COLLAPSED_PREFERENCE.writes, writes, "篩選中的收合不寫收合偏好")

    click(panel.navNextButton)
    checkEqual(panel.selectedFileId, "n2", "篩選中的下一則＝清單第一則")
    checkEqual(UNREAD_IDS.n2, nil, "換過去就標已讀")
    checkEqual(fileRows(), "n2,o1", "讀過的留在清單裡，清單不跳")
    checkEqual(browseRow(panel, "file", "n2").unread, false, "讀過的那列紅點消失")
    checkEqual(panel.navPositionText, "[IGUI_MinidoracatNB_NavPosition:1,2]", "位置字的分母是清單大小")

    panel:setSearchQuery("maintenance")
    checkEqual(fileRows(), "n1", "搜尋優先：搜尋中看搜尋結果（n1 不在清單裡也列出）")
    checkEqual(chipShown, false, "搜尋中 chip 讓位給「符合 N 則」")
    panel:setSearchQuery("")
    checkEqual(fileRows(), "n2,o1", "清除搜尋回到未讀清單")
    checkEqual(chipShown, true, "清除搜尋 chip 回來")

    UNREAD_IDS.n4 = true
    panel:setSnapshot(BROWSE_SNAPSHOT, nil, { n4 = true })
    checkEqual(fileRows(), "n2,n4,o1", "新快照帶來的未讀加進清單")
    panel:setSnapshot(BROWSE_SNAPSHOT, nil, nil)
    checkEqual(fileRows(), "n4,o1", "整份換新（換語言）：重新整理，讀過的離開清單")
    UNREAD_IDS.n4 = nil
    panel:setVisible(false)
    checkEqual(fileRows(), "o1", "關面板時重新整理：讀過的不在了")
    UNREAD_IDS.o1 = nil
    panel:refreshNav()
    check(panel.unreadOnly and chip.enable ~= false, "篩選開著時讀完全部，chip 仍可按（它是出口）")
    panel:setVisible(false)
    check(not panel.unreadOnly and chip.backgroundColor ~= NBSkin.COLORS.TAB_SELECTED_FILL,
        "清單空了自動關篩選")
    checkEqual(fileRows(), "welcome,o1", "關掉篩選：回到玩家原本的展開狀態（News 仍收著）")
    checkEqual(chip.enable, false, "沒有未讀：chip 停用")

    UNREAD_IDS, READ_MARKS = {}, {}
    COLLAPSED_PREFERENCE.keys, COLLAPSED_PREFERENCE.writes = {}, {}
    _G.getText = savedGetText
end)()

-- ---------------------------------------------------------------------------
-- 鍵盤與手把：載入框架真的 Focus.lua（不是 stub）再重載面板，驗接上之後玩家按得到的結果。
-- 鍵碼是 LWJGL 的實際值（Keyboard.KEY_*）；手把狀態只模擬 JoyPadSetup.lua:537-569 那三個函式。
-- ---------------------------------------------------------------------------
;(function()
    local UI = MinidoracatUI.v1
    local savedGetText, savedKeyboard = _G.getText, rawget(_G, "Keyboard")
    _G.getText = getTextWithArgs
    local shiftHeld = false
    local K = { KEY_ESCAPE = 1, KEY_TAB = 15, KEY_RETURN = 28, KEY_LCONTROL = 29, KEY_LSHIFT = 42,
        KEY_C = 46, KEY_RSHIFT = 54, KEY_SPACE = 57, KEY_NUMPADENTER = 156, KEY_RCONTROL = 157,
        KEY_HOME = 199, KEY_UP = 200, KEY_PRIOR = 201, KEY_LEFT = 203, KEY_RIGHT = 205,
        KEY_END = 207, KEY_DOWN = 208, KEY_NEXT = 209,
        isKeyDown = function(key) return shiftHeld and (key == 42 or key == 54) end }
    _G.Keyboard = K
    local joypad, joypadBound, stickY = { id = 0 }, false, 0
    _G.getJoypadData = function(player) return player == 0 and joypadBound and joypad or nil end
    _G.getJoypadFocus = function(player)
        local data = getJoypadData(player)
        return data and data.focus or nil
    end
    _G.setJoypadFocus = function(player, control)
        local data = getJoypadData(player)
        if data then
            data.prevprevfocus, data.prevfocus, data.focus = data.prevfocus, data.focus, control
        end
    end
    _G.getJoypadAimingAxisY = function() return stickY end
    _G.UIManager = { getMillisSinceLastRender = function() return 33.3 end }
    Joypad.AButton, Joypad.BButton, Joypad.YButton, Joypad.LBumper, Joypad.RBumper = 0, 1, 3, 4, 5
    Joypad.Texture.LBumper, Joypad.Texture.RBumper, Joypad.Texture.YButton = "LB", "RB", "Y"

    dofile((string.gsub(MUI_V1, "V1%.lua$", "Focus.lua")))
    local Focus = UI.Focus
    check(Focus ~= nil and UI.CAPABILITIES.focus == true, "框架的 Focus 已載入")
    dofile(MEDIA_LUA .. "client/NoticeBoard/NBPanel.lua") -- Focus 綁定重算

    UNREAD_IDS = { n3 = true }
    READ_MARKS = {}
    local panel = newBrowsePanel()
    local tree = panel.docTree
    -- Focus 只認引擎裡真的存在的元件（javaObject）；harness 的元件沒有那一層
    panel.javaObject, tree.javaObject = {}, {}
    panel.navPrevButton.javaObject, panel.navNextButton.javaObject = {}, {}
    panel.navUnreadButton.javaObject = {}
    panel.sidebarButton.javaObject, panel.langButton.javaObject = {}, {}
    panel.settingsButton.javaObject, panel.unreadFilterButton.javaObject = {}, {}
    local scrollY = 0
    panel.richText.getYScroll = function() return scrollY end
    panel.richText.setYScroll = function(_, value) scrollY = value end
    panel.richText.getScrollHeight = function() return 5000 end
    -- 一次完整的按鍵：回這個鍵有沒有被面板吃掉（吃掉的鍵不會再傳給遊戲）
    local function press(key)
        panel:onKeyPress(key)
        local consumed = panel:isKeyConsumed(key)
        panel:onKeyRelease(key)
        panel:isKeyConsumed(key)
        return consumed
    end
    local function cursorFrames(row)
        local frames = 0
        tree.drawRectBorder = function() frames = frames + 1 end
        tree.items[row].index = row
        tree:doDrawItem(0, tree.items[row], false)
        tree.drawRectBorder = nil
        return frames
    end

    check(panel.wantKeyEvents == true, "面板向引擎登記要收按鍵（只有頂層元件收得到）")
    local targets = panel:keyboardTargets()
    check(targets == panel:keyboardTargets(), "keyboardTargets 每次回同一張表（Focus.render 每幀呼叫，不配置）")
    check(#targets == 4 and targets[1].control == tree and targets[2].controls[3] == panel.navUnreadButton
        and targets[3].controls[1] == panel.sidebarButton and #targets[3].controls == 3
        and targets[4].control == panel.unreadFilterButton,
        "鍵盤目標：文件樹、導覽列三顆、工具列（不是 admin：沒有伺服器管理）、只看未讀")
    for index = 1, #targets do
        check(targets[index].control ~= panel.searchEntry, "搜尋框不是鍵盤目標（Enter 要留在輸入框裡逐筆往下）")
    end

    -- 沒按 Tab 之前：按鍵照常給遊戲，面板什麼都不動
    local startCursor = tree.cursor
    checkEqual(startCursor, select(2, browseRow(panel, "file", "welcome")), "游標起點＝選取的公告")
    check(not press(K.KEY_DOWN) and not press(K.KEY_RETURN) and not press(K.KEY_ESCAPE),
        "沒有焦點框時方向鍵、Enter、Esc 都不吃")
    check(tree.cursor == startCursor and panel.selectedFileId == "welcome", "沒有焦點框時游標與選取都不動")
    checkEqual(cursorFrames(startCursor), 0, "沒有焦點框時游標列不畫框")

    -- Tab：焦點進文件樹，游標列畫 2px 框（兩圈 drawRectBorder）
    check(press(K.KEY_TAB), "Tab 被面板吃掉")
    check(Focus.isKeyboardFocused(tree), "Tab 之後焦點在文件樹")
    checkEqual(cursorFrames(tree.cursor), 2, "游標列畫 2px 框")
    checkEqual(cursorFrames(tree.cursor + 1), 0, "其他列不畫框")

    -- 上下鍵只移動游標：不開公告、不標已讀
    READ_MARKS = {}
    check(press(K.KEY_DOWN), "方向鍵被面板吃掉（角色不會跟著走）")
    checkEqual(tree.cursor, startCursor + 1, "下鍵把游標移到下一列")
    checkEqual(tree.items[tree.cursor].item.key, "10_news", "下一列是 News 分類")
    check(panel.selectedFileId == "welcome" and #READ_MARKS == 0, "移動游標不換公告、不標已讀")
    -- Enter 在分類列＝展開收合，游標留在那一列
    press(K.KEY_RETURN)
    checkEqual(browseRow(panel, "file", "n1"), nil, "Enter 收合游標所在的分類")
    checkEqual(tree.items[tree.cursor].item.key, "10_news", "收合後游標仍在那個分類列")
    press(K.KEY_RETURN)
    check(browseRow(panel, "file", "n1") ~= nil, "再按 Enter 展開")
    -- Enter 在公告列＝開啟
    press(K.KEY_DOWN)
    press(K.KEY_RETURN)
    checkEqual(panel.selectedFileId, "n1", "Enter 開啟游標所在的公告")
    -- PgDn／PgUp 捲內文，游標不動
    local cursorBefore = tree.cursor
    check(press(K.KEY_NEXT), "PgDn 被面板吃掉")
    local pageDown = -(panel.richText:getHeight() - 24)
    checkEqual(scrollY, pageDown, "PgDn 把內文往下捲一頁（可視高 - 一列 24）")
    press(K.KEY_PRIOR)
    checkEqual(scrollY, 0, "PgUp 捲回來")
    checkEqual(tree.cursor, cursorBefore, "捲內文時游標留在目錄原位")

    -- 再按 Tab：焦點到導覽列；左右鍵在三顆按鈕之間移動，Enter 等於按下去
    press(K.KEY_TAB)
    checkEqual(Focus.focused(), panel.navPrevButton, "第二次 Tab 到導覽列的第一顆按鈕")
    checkEqual(cursorFrames(tree.cursor), 0, "焦點離開文件樹後游標列不再畫框")
    press(K.KEY_RIGHT)
    checkEqual(Focus.focused(), panel.navNextButton, "右鍵移到下一則")
    press(K.KEY_RETURN)
    checkEqual(panel.selectedFileId, "n2", "Enter 按下「下一則」")
    press(K.KEY_NEXT)
    checkEqual(scrollY, pageDown, "焦點在導覽列時 PgDn 同樣捲內文")
    shiftHeld = true
    press(K.KEY_TAB)
    shiftHeld = false
    check(Focus.isKeyboardFocused(tree), "Shift+Tab 回到文件樹")

    -- 工具列與只看未讀排在導覽列之後：Tab 依序到「目錄」、左右換鈕、再 Tab 到只看未讀、再繞回文件樹
    press(K.KEY_TAB)
    press(K.KEY_TAB)
    checkEqual(Focus.focused(), panel.sidebarButton, "導覽列之後的 Tab 到工具列的「目錄」")
    press(K.KEY_RIGHT)
    checkEqual(Focus.focused(), panel.langButton, "右鍵到「語言」")
    press(K.KEY_RIGHT)
    checkEqual(Focus.focused(), panel.settingsButton, "再右鍵到「設定」")
    press(K.KEY_TAB)
    checkEqual(Focus.focused(), panel.unreadFilterButton, "工具列之後的 Tab 到「只看未讀」")
    checkEqual(panel.unreadFilterButton:focusLabel(), panel.unreadFilterButton.tooltip,
        "焦點說明讀 tooltip（標題只有未讀數，看不出按下去做什麼）")
    press(K.KEY_RETURN)
    check(panel.unreadOnly, "Enter 打開只看未讀")
    press(K.KEY_RETURN)
    check(not panel.unreadOnly, "再按 Enter 關掉")
    press(K.KEY_TAB)
    check(Focus.isKeyboardFocused(tree), "再 Tab 繞回文件樹")

    -- 「語言」：Enter 開原版選單並停在第一項；上下鍵與 Enter 轉給選單，左右鍵不換鈕，Esc 只關選單
    local savedLanguage = { NBClient.getLanguagePreference, NBClient.setLanguagePreference,
        NBReader.getLanguages, NBToast.show }
    local chosen = nil
    NBClient.getLanguagePreference = function() return "auto" end
    NBClient.setLanguagePreference = function(code) chosen = code return "sent" end
    NBReader.getLanguages = function() return { "CH", "EN" } end
    NBToast.show = function() end
    press(K.KEY_TAB)
    press(K.KEY_TAB)
    press(K.KEY_RIGHT)
    checkEqual(Focus.focused(), panel.langButton, "前提：焦點在「語言」")
    local menuCount = #CONTEXT_MENUS.list
    press(K.KEY_RETURN)
    local menu = CONTEXT_MENUS.list[#CONTEXT_MENUS.list]
    check(#CONTEXT_MENUS.list == menuCount + 1 and menu.mouseOver == 1, "Enter 開出語言選單，停在第一項")
    check(press(K.KEY_DOWN), "選單開著時下鍵被面板吃掉")
    checkEqual(menu.mouseOver, 2, "下鍵轉給選單")
    press(K.KEY_RIGHT)
    checkEqual(Focus.focused(), panel.langButton, "選單開著時左右鍵不換按鈕")
    check(press(K.KEY_ESCAPE), "選單開著時 Esc 被面板吃掉")
    check(not menu:getIsVisible() and Focus.isKeyboardFocused(panel.langButton),
        "Esc 只關選單，焦點框留在「語言」")
    press(K.KEY_RETURN)
    menu = CONTEXT_MENUS.list[#CONTEXT_MENUS.list]
    press(K.KEY_DOWN)
    press(K.KEY_RETURN)
    check(not menu:getIsVisible() and chosen == "CH", "下鍵＋Enter 選了第二項（CH）")
    checkEqual(Focus.focused(), panel.langButton, "選完焦點留在「語言」")
    press(K.KEY_RETURN)
    menu = CONTEXT_MENUS.list[#CONTEXT_MENUS.list]
    press(K.KEY_TAB)
    check(not menu:getIsVisible() and Focus.focused() == panel.unreadFilterButton,
        "選單開著時 Tab：選單關掉、焦點照常走到下一個目標（只看未讀）")
    Focus.clear(panel)
    panel.langButton.onclick(panel.langButton.target, panel.langButton)
    menu = CONTEXT_MENUS.list[#CONTEXT_MENUS.list]
    checkEqual(menu.mouseOver, nil, "滑鼠開的選單不預選第一項")
    menu:closeAll()
    press(K.KEY_TAB)
    check(Focus.isKeyboardFocused(tree), "前提：焦點回到文件樹")
    -- 開關篩選時游標跟著還在的那一列走；後面的手把段從選取的那一列起算
    tree.cursor = select(2, browseRow(panel, "file", panel.selectedFileId))

    -- Esc：只收掉焦點框，不關視窗；之後按鍵回到遊戲
    local hidden = false
    panel.setVisible = function(_, visible) if not visible then hidden = true end end
    check(press(K.KEY_ESCAPE), "焦點框亮著時 Esc 被面板吃掉")
    check(Focus.focused() == nil and not hidden, "Esc 收掉焦點框，視窗還開著")
    check(not press(K.KEY_ESCAPE) and not press(K.KEY_DOWN), "焦點框收掉後按鍵回到遊戲")
    panel.setVisible = nil

    -- 手把：面板看得到、手把沒有人接時自己接手；導覽列按鈕換成 LB／RB／Y 的圖示
    panel:updateJoypad()
    check(joypad.focus == nil and not panel.navPrevButton.isJoypad, "鍵盤滑鼠玩家（沒有手把資料）不受影響")
    joypadBound = true
    panel:updateJoypad()
    checkEqual(joypad.focus, panel, "手把沒有人接時面板接手")
    check(panel.navPrevButton.joypadTexture == "LB" and panel.navNextButton.joypadTexture == "RB"
        and panel.navUnreadButton.joypadTexture == "Y", "導覽列按鈕標上 LB／RB／Y")
    check(Focus.isKeyboardFocused(tree), "接手後焦點框落在文件樹")
    local row = tree.cursor
    panel:onJoypadDirDown(joypad)
    checkEqual(tree.cursor, row + 1, "方向鍵下移動游標")
    panel:onJoypadDown(Joypad.AButton, joypad)
    checkEqual(panel.selectedFileId, "n3", "A 開啟游標所在的公告")
    panel:selectFile("n1", false)
    panel:onJoypadDown(Joypad.RBumper, joypad)
    checkEqual(panel.selectedFileId, "n2", "RB＝下一則")
    panel:onJoypadDown(Joypad.LBumper, joypad)
    checkEqual(panel.selectedFileId, "n1", "LB＝上一則")
    UNREAD_IDS = { o1 = true }
    panel:onJoypadDown(Joypad.YButton, joypad)
    checkEqual(panel.selectedFileId, "o1", "Y＝下一則未讀")
    -- 目錄第一列再往上：Focus.step 環狀，先到「只看未讀」、再到工具列；A 開的選單接手手把
    UNREAD_IDS = { n4 = true }
    panel:refreshNav()
    tree.cursor = 1
    panel:onJoypadDirUp(joypad)
    checkEqual(Focus.focused(), panel.unreadFilterButton, "目錄第一列按上：到「只看未讀」")
    panel:onJoypadDirUp(joypad)
    checkEqual(Focus.focused(), panel.settingsButton, "再按上：反向進工具列，落在最後一顆「設定」")
    panel:onJoypadDirLeft(joypad)
    checkEqual(Focus.focused(), panel.langButton, "左：到「語言」")
    panel:onJoypadDown(Joypad.AButton, joypad)
    menu = CONTEXT_MENUS.list[#CONTEXT_MENUS.list]
    check(menu.mouseOver == 1 and menu.origin == panel and joypad.focus == menu,
        "手把 A 開的語言選單接手手把、停在第一項")
    menu:onJoypadDown(Joypad.AButton)
    checkEqual(joypad.focus, panel, "選單關掉後手把回到面板")
    -- 面板關掉：還開著的選單一起關，共用選單上的 origin 不留著（之後滑鼠關掉世界右鍵選單時
    -- closeAll 會把手把丟回看不見的面板）
    panel:onJoypadDown(Joypad.AButton, joypad)
    menu = CONTEXT_MENUS.list[#CONTEXT_MENUS.list]
    check(menu:getIsVisible() and joypad.focus == menu, "前提：手把 A 再開一次語言選單")
    panel:setVisible(false)
    check(not menu:getIsVisible() and menu.origin == nil and joypad.focus ~= panel and joypad.focus ~= menu,
        "關面板：選單一起關、origin 拿掉，手把不留在面板或選單上")
    NBClient.getLanguagePreference, NBClient.setLanguagePreference = savedLanguage[1], savedLanguage[2]
    NBReader.getLanguages, NBToast.show = savedLanguage[3], savedLanguage[4]
    Focus.clear(panel)
    tree.cursor = select(2, browseRow(panel, "file", panel.selectedFileId))
    Focus.step(panel, 1)
    scrollY, stickY = 0, 1
    panel:updateJoypad()
    checkEqual(scrollY, -20, "右搖桿往下推：內文每 33.3ms 捲 20px")
    stickY = 0
    -- 另一個介面拿走手把時不搶；面板收合或關閉時把手把還回去
    local other = {}
    joypad.focus = other
    panel:updateJoypad()
    checkEqual(joypad.focus, other, "手把在別的介面上時不搶")
    check(not panel.navPrevButton.isJoypad, "手把不在面板上時導覽列按鈕拿掉手把圖示")
    joypad.focus = nil
    panel:updateJoypad()
    checkEqual(joypad.focus, panel, "別的介面放掉之後再接手")
    panel.isCollapsed = true
    panel:update()
    check(joypad.focus == nil and Focus.focused() == nil, "面板收合：手把還給角色、焦點框收掉")
    panel.isCollapsed = false
    panel:update()
    checkEqual(joypad.focus, panel, "展開後再接手")
    panel:onJoypadDown(Joypad.BButton, joypad)
    checkEqual(joypad.focus, nil, "B 關閉面板，手把還給角色")

    -- 收合中被打開（玩家拔過圖釘：下次進場 RestoreLayout 直接把面板設成收合）：不接手把。
    -- update 的收合分支只在剛變成看不見時放一次，隱藏期間那一次已經用掉——接了就沒有人放，
    -- B 又被框架擋掉（收合的 root 不處理按鍵），角色動不了。
    panel.getIsVisible = function() return false end
    panel:update()
    panel.getIsVisible = nil
    panel.isCollapsed = true
    panel:setVisible(true)
    panel:update()
    checkEqual(joypad.focus, nil, "收合中的面板被打開時不接手把")
    -- 別的視窗關掉時把焦點還給收合中的面板：Y 不得在看不見的面板上標已讀，B 要能脫困
    joypad.focus = panel
    UNREAD_IDS = { n2 = true }
    panel:onJoypadDown(Joypad.YButton, joypad)
    check(panel.selectedFileId == "o1" and UNREAD_IDS.n2 == true, "收合中 Y 不換公告、不標已讀")
    panel:onJoypadDown(Joypad.BButton, joypad)
    checkEqual(joypad.focus, nil, "收合中 B 把手把還給角色")
    panel.isCollapsed = false
    -- 隱藏的面板被丟回手把焦點（別的 MOD 的選單 origin 之類）：一樣自己攔
    panel.getIsVisible = function() return false end
    joypad.focus = panel
    panel:onJoypadDown(Joypad.YButton, joypad)
    check(panel.selectedFileId == "o1" and UNREAD_IDS.n2 == true, "隱藏時 Y 不換公告、不標已讀")
    panel:onJoypadDown(Joypad.BButton, joypad)
    checkEqual(joypad.focus, nil, "隱藏時 B 把手把還給角色")
    panel.getIsVisible = nil

    -- 還原：拿掉 Focus 與手把模擬，面板回到沒有鍵盤導覽的綁定
    Focus.clear()
    UI.Focus = nil
    UI.CAPABILITIES.focus, UI.CAPABILITIES.focusCaption, UI.CAPABILITIES.focusLabel = false, false, false
    _G.Keyboard, _G.getText = savedKeyboard, savedGetText
    _G.getJoypadData, _G.getJoypadFocus, _G.setJoypadFocus = nil, nil, nil
    _G.getJoypadAimingAxisY, _G.UIManager = nil, nil
    Joypad.AButton, Joypad.BButton, Joypad.YButton, Joypad.LBumper, Joypad.RBumper = nil, nil, nil, nil, nil
    Joypad.Texture.LBumper, Joypad.Texture.RBumper, Joypad.Texture.YButton = nil, nil, nil
    dofile(MEDIA_LUA .. "client/NoticeBoard/NBPanel.lua")
    UNREAD_IDS, READ_MARKS = {}, {}
end)()

-- ---------------------------------------------------------------------------
-- 框架 UI.Button 路徑（rev>=14 + CAPABILITIES.controls）：工具列、側欄標頭與導覽列改用框架按鈕。
-- 上面各段都沒載 Controls.lua，驗的是原生 ISButton 退路；這段載入真的 Controls.lua 驗玩家實際拿到的版本。
-- ---------------------------------------------------------------------------
;(function()
    local UI = MinidoracatUI.v1
    local savedCaps, savedKeys = {}, {}
    for key, value in pairs(UI.CAPABILITIES) do savedCaps[key] = value end
    for key in pairs(UI) do savedKeys[key] = true end
    local loaded, loadError = pcall(dofile, (string.gsub(MUI_V1, "V1%.lua$", "Widgets/Controls.lua")))
    check(loaded and UI.CAPABILITIES.controls == true and UI.Button ~= nil,
        "框架 Controls.lua 在 harness 載得起來：" .. tostring(loadError))
    if UI.Button then
        local ICON_FILES = { sidebar = "mui_icon_sidebar.png", settings = "mui_art_settings.png",
            chevronLeft = "mui_icon_chevron_left.png", chevronDown = "mui_icon_chevron_down.png" }
        for _, name in pairs(ICON_FILES) do TEXTURE_SIZES["media/ui/MinidoracatUI/" .. name] = { 32, 32 } end
        NBSkin.reset()

        local panel = NBPanel:new()
        panel:createChildren()
        panel:updateLayout()
        check(panel.frameworkButtons == true and getmetatable(panel.settingsButton) == UI.Button,
            "框架在：工具列用框架按鈕")
        checkEqual(panel.sidebarButton.style, "chip", "目錄是 chip")
        check(panel.sidebarButton:isActive(), "側欄開著：chip 是 active")
        panel:onSidebarToggle()
        panel:updateLayout() -- 引擎每幀的 prerender 會跑這一步
        check(not panel.sidebarButton:isActive(), "側欄收起：chip 取消 active")
        panel:onSidebarToggle()
        panel:updateLayout()
        checkEqual(panel.sidebarButton.icon, "sidebar", "框架按鈕拿 Icons key（以字色染色），不拿貼圖")
        checkEqual(panel.settingsButton.icon, "settings", "設定按鈕掛 settings")
        checkEqual(panel.expandAllButton.style, "ghost", "側欄標頭兩顆是 ghost")
        check(panel.expandAllButton.icon == "chevronDown" and panel.expandAllButton.title == "",
            "全部展開是純圖示按鈕")
        checkEqual(panel.collapseAllButton.title, "-", "缺圖示的那顆退成 ASCII 記號")
        local chip = panel.unreadFilterButton
        checkEqual(chip.style, "chip", "只看未讀是 chip")
        check(chip:getX() + chip:getWidth() <= panel.expandAllButton:getX() - 4, "chip 夾在全部展開鈕左邊")
        UNREAD_IDS = { a = true }
        panel.unreadOnly = true
        panel:refreshNav()
        check(chip:isActive() and chip:isEnabled(), "篩選開著：chip 是 active")
        panel.unreadOnly = false
        UNREAD_IDS = {}
        panel:refreshNav()
        check(not chip:isActive() and not chip:isEnabled(), "沒有未讀、篩選關：chip 不是 active、停用")
        checkEqual(panel.collapseAllButton:getX() + panel.collapseAllButton:getWidth(),
            panel:sidebarWidth() - 4, "框架按鈕一樣貼側欄右緣")
        checkEqual(panel.navUnreadButton.style, "primary", "下一則未讀是主要按鈕")
        checkEqual(panel.width - 6, panel.settingsButton:getX() + panel.settingsButton:getWidth(),
            "設定貼工具列最右")
        check(panel.sidebarButton:getX() + panel.sidebarButton:getWidth() + 6 <= panel.langButton:getX(),
            "左右兩組不重疊")

        -- 手把接手：導覽鈕換成按鍵圖示，放手換回原本的圖示
        local glyph = { path = "glyph" }
        panel:setNavGlyph(panel.navPrevButton, glyph)
        checkEqual(panel.navPrevButton.icon, glyph, "手把接手時顯示按鍵圖示")
        panel:setNavGlyph(panel.navPrevButton, nil)
        checkEqual(panel.navPrevButton.icon, "chevronLeft", "放手後換回原本的箭頭")

        for _, name in pairs(ICON_FILES) do TEXTURE_SIZES["media/ui/MinidoracatUI/" .. name] = nil end
        NBSkin.reset()
    end
    for key in pairs(UI.CAPABILITIES) do UI.CAPABILITIES[key] = savedCaps[key] end
    for key in pairs(UI) do
        if not savedKeys[key] then UI[key] = nil end
    end
end)()

-- ---------------------------------------------------------------------------
-- 中日文斷行（NBLinkRichTextPanel:layoutText）。引擎只在半形空白斷行，中日文整句沒有空白：
-- 文字欄有寬度上限後整句掉到下一列、超出文字欄，清單記號孤零零留在上一列（2026-11-18 實拍）。
-- stub 的 MeasureStringX = bytes x 8，UTF-8 中文一字 24px；欄寬 200 - 20 - 10 = 170，一列 7 個中文字。
-- ---------------------------------------------------------------------------
;(function()
    local function layout(text, useEngine)
        local panel = newRichText()
        panel.width = 200
        panel.text = text
        if useEngine then
            ISRichTextPanel.paginate(panel)
        else
            panel:layoutText()
        end
        return panel
    end
    local maxWidth = 200 - 20 - 10

    -- 沒有中日文字界的內容和原版 paginate 逐列相同：照抄的部分沒有走樣
    TEXTURE_SIZES["media/textures/pack/nb_cjk_probe.png"] = { 40, 40 }
    local samples = {
        "Plain words that wrap across several lines in a narrow column of text here.",
        " <INDENT:16> - list item that is long enough to wrap twice inside the column ok <INDENT:0> <LINE> next",
        "averyveryveryveryveryveryveryveryverylongwordthatcannotfitanywhere tail",
        " <RGB:1,0.5,0> colored words <POPRGB> after the color and more words to wrap around <LINE>  <LINE> end",
        "word <IMAGE:media/textures/pack/nb_cjk_probe.png,40,40> after image words keep wrapping along",
    }
    for _, text in ipairs(samples) do
        local ours, engine = layout(text), layout(text, true)
        checkEqual(#ours.lines, #engine.lines, "chunk 數要和原版相同：" .. text)
        local same = true
        local index
        for index = 1, #engine.lines do
            if ours.lines[index] ~= engine.lines[index] or ours.lineX[index] ~= engine.lineX[index]
                or ours.lineY[index] ~= engine.lineY[index] then
                same = false
            end
        end
        check(same, "每個 chunk 的文字與座標要和原版相同：" .. text)
    end

    local function nonEmpty(panel)
        local out = {}
        local index
        for index = 1, #panel.lines do
            if panel.lines[index] ~= "" then
                out[#out + 1] = index
            end
        end
        return out
    end

    -- 沒有空白的一整句：每列都不超出文字欄、字一個不少、標點不在行首、續行有標記
    local sentence = "公告放在伺服器的資料夾裡面，所以改公告永遠不必重新發布。"
    local panel = layout(sentence)
    local chunks = nonEmpty(panel)
    check(#chunks >= 4, "28 字的句子在 7 字寬的欄裡要折成多列（實際 " .. #chunks .. " 列）")
    local joined, fits, punctuationLead, continued = {}, true, false, true
    for _, index in ipairs(chunks) do
        local text = panel.lines[index]
        joined[#joined + 1] = text
        if panel.lineX[index] + string.len(text) * 8 > maxWidth then
            fits = false
        end
        if string.find(text, "^，") or string.find(text, "^。") then
            punctuationLead = true
        end
        if index ~= chunks[1] and not panel.cjkContinued[index] then
            continued = false
        end
    end
    check(fits, "中文句子每一列都要在文字欄內")
    checkEqual(table.concat(joined), sentence, "折行不得增減任何字")
    check(not punctuationLead, "逗號、句號不得出現在行首")
    check(continued, "中文字界切出的續行要記在 cjkContinued（搜尋流不插空白）")

    -- 清單記號後面接一長句：記號不得單獨留在上一列
    panel = layout(" <INDENT:16> - 表格。引擎完全沒有欄位排版原語。 <INDENT:0> ")
    chunks = nonEmpty(panel)
    check(string.find(panel.lines[chunks[1]], "^%- 表") ~= nil,
        "清單記號要和第一段字同列（實際第一列 '" .. tostring(panel.lines[chunks[1]]) .. "'）")
    checkEqual(panel.lineX[chunks[2]], 16, "清單續行縮排到 INDENT")

    -- 拉丁字夾在中文裡：英文字本身不切開
    panel = layout("請到工作坊訂閱MinidoracatLib再重開遊戲")
    local whole = false
    for _, index in ipairs(nonEmpty(panel)) do
        if string.find(panel.lines[index], "MinidoracatLib", 1, true) then
            whole = true
        end
    end
    check(whole, "中文裡的英文字不得被切成兩半")

    -- 中文後面接一個放不下的長英文字：英文字換到下一列就好，不得多空一列（2026-11-18 審查）
    panel = layout("中" .. string.rep("a", 22))
    local zhY, latinY
    for _, index in ipairs(nonEmpty(panel)) do
        if panel.lines[index] == "中" then
            zhY = panel.lineY[index]
        elseif string.find(panel.lines[index], "aaaa", 1, true) then
            latinY = panel.lineY[index]
        end
    end
    checkEqual(latinY and zhY and latinY - zhY,
        getTextManager():getFontFromEnum(panel.font):getLineHeight(), "長英文字只往下一列")

    -- 半形濁音記號不得和前一個假名分開（7 個ｶ剛好 168px，下一個ﾞ會超出）
    panel = layout(string.rep("ｶ", 7) .. "ﾞｷ")
    local markLead = false
    for _, index in ipairs(nonEmpty(panel)) do
        if string.find(panel.lines[index], "^ﾞ") then
            markLead = true
        end
    end
    check(not markLead, "濁音記號不得出現在行首")

    -- 搜尋跨中文續行：流裡不插空白，命中照找得到
    panel = layout(sentence)
    local owner = setmetatable({ richText = panel, searchQuery = "伺服器的資料" }, { __index = NBPanel })
    checkEqual(#owner:findSearchHits(), 1, "跨中文折行的字串要搜得到")
    owner.searchQuery = "器 的"
    checkEqual(#owner:findSearchHits(), 0, "中文續行之間不得多出空白")
end)()

print("Step 2 tests passed: " .. assertionCount .. " assertions")
