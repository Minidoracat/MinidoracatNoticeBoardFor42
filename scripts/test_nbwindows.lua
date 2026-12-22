-- 設定視窗（NBSettings）與管理視窗（NBAdmin）的離線行為測試：用真的家族框架 widget（Window／Controls／
-- Dropdown／TextWrap）與真的 NBOptions、NBCore，NBPanel／NBClient／NBToast 用 stub 記錄呼叫。
-- 驗：重建範例只有明確確認才送、確認框列出全部受管檔、缺 dialog 時不建重建按鈕；音量停手 300ms 才存一次、
-- 關窗補存；開關存檔讀回（true/false）、讀回不符要報錯；顯示入口開關同步 option／快取／入口；
-- 輪詢秒數夾限與管理視窗說明。
-- 框架 repo 預設在本 repo 同層，放別處用 MUI_LUA 指到 V1.lua；找不到就 SKIP（同 test_nbpanel）。
local MEDIA_LUA = "MOD/MinidoracatNoticeBoardFor42/Contents/mods/MinidoracatNoticeBoardFor42/42/media/lua/"
local MUI_V1 = os.getenv("MUI_LUA")
    or "../MinidoracatUIFor42/MOD/MinidoracatUIFor42/Contents/mods/MinidoracatUIFor42/42/media/lua/client/MinidoracatUI/V1.lua"
do
    local fh = io.open(MUI_V1, "rb")
    if not fh then
        print("SKIP test_nbwindows: framework V1.lua not found at " .. MUI_V1)
        print("     (clone MinidoracatUIFor42 beside this repo, or set MUI_LUA=<path to V1.lua>)")
        os.exit(0)
    end
    fh:close()
end
local MUI_DIR = MUI_V1:gsub("V1%.lua$", "")

local failures, passes = 0, 0
local function check(condition, message)
    if condition then
        passes = passes + 1
    else
        failures = failures + 1
        print("FAIL: " .. message)
    end
end
local function checkEqual(actual, expected, message)
    check(actual == expected, message .. " (expected " .. tostring(expected) .. ", got " .. tostring(actual) .. ")")
end

package.path = MEDIA_LUA .. "shared/?.lua;" .. package.path
local NBCore = require "NoticeBoard/NBCore"
_G.NBCore = NBCore
_G.getFileSeparator = function() return "/" end
_G.NBStorage = require "NoticeBoard/NBStorage"
_G.NBReader = { NOTICE_ROOT = "NoticeBoard" }

-- ---------- 引擎 stub ----------
local nowMs = 5000000
local gameLanguage = "EN"
_G.getTimestampMs = function() return nowMs end
_G.getCore = function()
    return { getScreenWidth = function() return 1920 end, getScreenHeight = function() return 1080 end }
end
_G.getTextManager = function()
    return {
        MeasureStringX = function(_, _, text) return string.len(text or "") * 8 end,
        getFontHeight = function() return 12 end,
    }
end
_G.UIFont = { NewSmall = "NewSmall", Small = "Small", Medium = "Medium" }
-- 回鍵名，參數以 | 接在後面（驗得到 %1 帶了什麼）
_G.getText = function(key, ...)
    local s = tostring(key)
    for i = 1, select("#", ...) do
        s = s .. "|" .. tostring(select(i, ...))
    end
    return s
end
_G.Translator = { getLanguage = function() return { name = function() return gameLanguage end } end }
_G.SandboxVars = { MinidoracatNB = { PollIntervalSeconds = 5 } }
_G.getSoundManager = function() return { playUISound = function() end } end
_G.Keyboard = { KEY_ESCAPE = 1, KEY_RETURN = 28, KEY_NUMPADENTER = 156 }
_G.getMouseX = function() return 0 end
_G.getMouseY = function() return 0 end

local added = {}
ISPanel = {}
ISPanel.__index = ISPanel
function ISPanel:derive(name)
    local class = setmetatable({ Type = name }, self)
    class.__index = class
    return class
end
function ISPanel.new(class, x, y, w, h)
    local o = setmetatable({}, class)
    o.x, o.y, o.width, o.height = x, y, w, h
    o.visible = true
    o.children = {}
    o.childrenInOrder = o.children
    o.javaObject = {}
    o.texts = {}
    return o
end
function ISPanel:initialise() end
function ISPanel:instantiate() end
function ISPanel:setX(x) self.x = x end
function ISPanel:setY(y) self.y = y end
function ISPanel:getX() return self.x end
function ISPanel:getY() return self.y end
function ISPanel:setWidth(w) self.width = w end
function ISPanel:setHeight(h) self.height = h end
function ISPanel:getWidth() return self.width end
function ISPanel:getHeight() return self.height end
function ISPanel:getAbsoluteX() return self.x end
function ISPanel:getAbsoluteY() return self.y end
function ISPanel:setVisible(v) self.visible = v end
function ISPanel:getIsVisible() return self.visible end
function ISPanel:addToUIManager() self.inUIManager = true; added[#added + 1] = self end
function ISPanel:removeFromUIManager() self.inUIManager = false end
function ISPanel:setAlwaysOnTop() end
function ISPanel:setWantKeyEvents() end
function ISPanel:bringToTop() end
function ISPanel:setCapture() end
function ISPanel:isMouseOver() return false end
function ISPanel:getMouseX() return 0 end
function ISPanel:getMouseY() return 0 end
function ISPanel:addChild(c) self.children[#self.children + 1] = c; c.parent = self end
function ISPanel:removeChild() end
function ISPanel:isReallyVisible()
    local e = self
    while e do
        if not e.visible then return false end
        e = e.parent
    end
    return true
end
function ISPanel:setStencilRect() end
function ISPanel:clearStencilRect() end
function ISPanel:drawText(text, x, y) self.texts[#self.texts + 1] = { text = text, x = x, y = y } end
function ISPanel:drawTextCentre() end
function ISPanel:drawRect() end
function ISPanel:drawRectBorder() end
function ISPanel:drawTextureScaled() end

ISButton = ISPanel:derive("ISButton")
function ISButton.new(class, x, y, w, h, title, target, onclick)
    local minW = getTextManager():MeasureStringX(UIFont.Small, title) + 10
    local o = ISPanel.new(class, x, y, math.max(w, minW), h)
    o.title, o.target, o.onclick, o.onClickArgs = title, target, onclick, {}
    o.enable, o.font = true, UIFont.Small
    return o
end
function ISButton:setEnable(e) self.enable = e end
function ISButton:forceClick()
    if not self:getIsVisible() or not self.enable or self.onclick == nil then return end
    self.onclick(self.target, self, self.onClickArgs[1], self.onClickArgs[2])
end
ISTextEntryBox = ISPanel:derive("ISTextEntryBox")
function ISTextEntryBox:new(title, x, y, w, h)
    local o = ISPanel.new(self, x, y, w, h)
    o.title = title
    return o
end

-- 框架內部以 require 取 TextWrap：只讓它找得到，其他 require（ISUI、PZAPI、Focus）照遊戲外失敗
local loaded = {}
package.preload["MinidoracatUI/TextWrap"] = function() return dofile(MUI_DIR .. "TextWrap.lua") end
_G.require = function(name)
    if loaded[name] == nil and package.preload[name] then
        loaded[name] = package.preload[name]() or true
    end
    return loaded[name]
end
dofile(MUI_V1)
local UI = MinidoracatUI.v1
require "MinidoracatUI/TextWrap"
dofile(MUI_DIR .. "Widgets/Controls.lua")
dofile(MUI_DIR .. "Widgets/Window.lua")
dofile(MUI_DIR .. "Widgets/Dropdown.lua")
local caps = UI.CAPABILITIES
check(caps.window and caps.controls and caps.dialog and caps.dropdown and caps.sliderRow and caps.textWrap,
    "框架 widget 都載入（window/controls/dialog/dropdown/sliderRow/textWrap）")

-- ---------- PZAPI.ModOptions：記憶體裡的 ModOptions.ini ----------
local OPTIONS_ID = "MinidoracatNoticeBoard"
local ini = {} -- id -> 存檔那一行
local dropRows = false -- true＝模擬 PrintWriter 吞掉錯誤：save 回成功但行沒寫進去
local saves = 0
local optionList = {}
local optionsObj = {}
function optionsObj:getOption(id)
    return optionList[id]
end
local function addOption(id, rowType, value)
    local option = { id = id, rowType = rowType, value = value }
    function option:getValue() return self.value end
    function option:setValue(v) self.value = v end
    optionList[id] = option
    return option
end
function optionsObj:addTickBox(id, _, value) return addOption(id, "tickbox", value) end
function optionsObj:addSlider(id, _, _, _, _, value) return addOption(id, "slider", value) end
function optionsObj:addComboBox(id)
    local option = addOption(id, "combobox", 1)
    function option:addItem() end
    return option
end
PZAPI = { ModOptions = {
    getOptions = function() return nil end,
    create = function() return optionsObj end,
    load = function() end,
    save = function()
        saves = saves + 1
        for id, option in pairs(optionList) do
            if not dropRows then
                ini[id] = option.rowType .. "|" .. OPTIONS_ID .. "|" .. id .. "|" .. tostring(option.value)
            end
        end
    end,
} }
-- 原版主檔只經 GameFile.MOD_OPTIONS 讀（Java ArrayList 形狀：size() ＋ 0-based get()）。
_G.GameFile = { MOD_OPTIONS = { lines = function()
    local lines = { "VERSION=1" }
    for _, line in pairs(ini) do
        lines[#lines + 1] = line
    end
    return { size = function() return #lines end, get = function(_, i) return lines[i + 1] end }
end } }

-- ---------- NBPanel／NBClient／NBToast／NBFloatButton stub ----------
local toasts, calls = {}, { previews = 0, stops = 0, reloads = 0, examples = {}, resets = 0, applied = 0 }
local muteReason = nil
NBToast = { show = function(text) toasts[#toasts + 1] = text end }
NBFloatButton = { onOptionsApplied = function() calls.applied = calls.applied + 1 end }
local voicePref = "auto"
local boardInfo = nil
NBClient = {
    getBoardInfo = function() return boardInfo end,
    getVoiceLanguagePreference = function() return voicePref end,
    setVoiceLanguagePreference = function(code) voicePref = code; return true end,
}
NBPanel = {
    VOICE_CHOICES = { "auto", "EN", "CH", "chime" },
    voiceChoiceLabel = function(code) return "voice:" .. code end,
    muteReason = function() return muteReason end,
    previewVoice = function() calls.previews = calls.previews + 1 end,
    stopVoicePreview = function() calls.stops = calls.stops + 1 end,
}
local panel = {
    onReload = function() calls.reloads = calls.reloads + 1 end,
    onExamplesLanguageSelected = function(_, lang) calls.examples[#calls.examples + 1] = lang end,
    resetToDefaultSize = function() calls.resets = calls.resets + 1 end,
}

local CLIENT = MEDIA_LUA .. "client/NoticeBoard/"
dofile(CLIENT .. "NBOptions.lua")
dofile(CLIENT .. "NBSettings.lua")
dofile(CLIENT .. "NBAdmin.lua")
local Options = NBOptions

local function lastToast() return toasts[#toasts] end
local function hasLine(lines, text)
    for i = 1, #lines do
        if lines[i] == text then return true end
    end
    return false
end
local function frame(w) w.body:prerender() end

-- ============================================================
print("NBCore：受管範例檔清單與輪詢秒數")
-- ============================================================
do
    local files = NBCore.examplePackFiles("CH")
    checkEqual(#files, NBCore.EXAMPLE_PACK_FILE_COUNT, "清單長度＝server 的檔數常數")
    check(hasLine(files, "categories.txt") and hasLine(files, "README.txt") and hasLine(files, "CH/10_welcome.txt"),
        "清單含共用的 categories.txt、README.txt 與語系檔")
    check(NBCore.examplePackFiles("XX") == nil and NBCore.examplePackFiles(nil) == nil, "白名單外語系回 nil")
    checkEqual(NBCore.pollIntervalSeconds(5), 10, "輪詢秒數下限 10")
    checkEqual(NBCore.pollIntervalSeconds(99999), 3600, "輪詢秒數上限 3600")
    checkEqual(NBCore.pollIntervalSeconds(30.5), 60, "非整數退預設 60")
    checkEqual(NBCore.pollIntervalSeconds(nil), 60, "缺值退預設 60")
    checkEqual(NBCore.pollIntervalSeconds("120"), 120, "字串數字照讀")
end

-- ============================================================
print("NBOptions：存檔讀回與顯示入口開關")
-- ============================================================
do
    check(Options.setSoundEnabled(false) and Options.soundEnabled() == false,
        "tickbox 存 false 讀回 false 算成功")
    check(Options.setSoundEnabled(true) and Options.soundEnabled() == true, "tickbox 存 true 讀回 true 算成功")
    dropRows = true
    ini = {}
    check(not Options.setSoundEnabled(false), "讀不到本 MOD 那一行＝存檔失敗")
    check(not Options.setVolumePercent(30, true), "slider 讀回不符＝存檔失敗")
    dropRows = false
    Options.setSoundEnabled(true) -- 失敗時 live 值已改：還原給下面的視窗情境

    check(Options.showButton() == true, "入口預設顯示")
    local applied = calls.applied
    check(Options.setShowButton(false), "關掉入口存檔成功")
    check(optionList.show_button.value == false and Options.showButton() == false, "option 值與快取都跟著關")
    checkEqual(calls.applied, applied + 1, "入口立即收到 onOptionsApplied")
    dropRows = true
    check(not Options.setShowButton(true), "存檔失敗回 false")
    check(Options.showButton() == true, "存檔失敗時快取照 option 現值（與 ModOptions 畫面一致）")
    dropRows = false
    Options.setShowButton(true)
end

-- ============================================================
print("NBSettings：開關、聲音、音量延遲存檔、靜音原因")
-- ============================================================
do
    check(NBSettings.available(), "框架齊全時可用")
    local keepRev = UI.API_REVISION
    UI.API_REVISION = 16
    check(not NBSettings.available(), "框架 rev 不足 17 時不可用（NBPanel 退回舊選單）")
    UI.API_REVISION = keepRev

    NBSettings.toggle(panel, nil)
    local w = added[#added]
    check(NBSettings.isOpen() and w and w.volume and w.cbSound, "toggle 開出設定視窗")
    check(w.width >= 380 and w.x >= 0 and w.x + w.width <= 1920 and w.y + w.height <= 1080, "視窗在螢幕內")
    checkEqual(w.ddLang:getSelected(), "auto", "語音語系初值＝NBClient 偏好")
    checkEqual(w.ddActor:getSelected(), Options.voiceActor(), "聲音初值＝NBOptions")
    checkEqual(w.volume:getValue(), Options.volumePercent(), "音量初值＝NBOptions")

    -- 音量：拖動中只改 live 值；停手 300ms 才存一次並試聽一次
    local saves0, previews0 = saves, calls.previews
    w.volume:setValue(40)
    checkEqual(optionList.sound_volume.value, 40, "拖動即時改 live 值")
    check(calls.stops >= 1 and w._volumeAt ~= nil, "拖動中停掉試聽")
    nowMs = nowMs + 100
    frame(w)
    w.volume:setValue(45)
    nowMs = nowMs + 299
    frame(w)
    checkEqual(saves, saves0, "停手不到 300ms 不存檔")
    nowMs = nowMs + 1
    frame(w)
    checkEqual(saves, saves0 + 1, "停手 300ms 存一次")
    checkEqual(calls.previews, previews0 + 1, "存檔後試聽一次")
    check(string.find(ini.sound_volume or "", "|45$") ~= nil, "存進去的是最後的值 45")
    frame(w)
    checkEqual(saves, saves0 + 1, "之後的 frame 不重複存")

    -- 靜音原因：聲音開關改完重算；server／self 鎖音量
    muteReason = "self"
    w.cbSound:setChecked(false)
    check(optionList.sound_enabled.value == false and ini.sound_enabled ~= nil
        and ini.sound_enabled:find("|false$") ~= nil, "聲音開關存 false")
    check(hasLine(w._muteLines, "IGUI_MinidoracatNB_MutedBySelf"), "自己關掉時顯示 MutedBySelf")
    check(not w.volume:isEnabled(), "自己關掉時音量停用")
    muteReason = "volume"
    w.cbSound:setChecked(true)
    check(hasLine(w._muteLines, "IGUI_MinidoracatNB_MutedByVolume") and w.volume:isEnabled(),
        "音量 0 的原因不鎖音量")
    muteReason = nil
    dropRows = true
    w.cbSound:setChecked(false)
    checkEqual(lastToast(), "IGUI_MinidoracatNB_SettingSaveFailed", "開關存檔失敗跳提示")
    dropRows = false
    w.cbSound:setChecked(true)
    check(#w._muteLines == 0, "沒有靜音原因就不顯示原因行")
    -- 寫入根本沒套用（setValue 丟錯）：開關回到實際值，不留在玩家點的狀態
    local keepSetValue = optionList.sound_enabled.setValue
    optionList.sound_enabled.setValue = function() error("boom") end
    w.cbSound:setChecked(false)
    checkEqual(lastToast(), "IGUI_MinidoracatNB_SettingSaveFailed", "沒套用也跳存檔失敗提示")
    check(w.cbSound:getChecked() == true and Options.soundEnabled() == true, "沒套用：開關回到實際的開")
    optionList.sound_enabled.setValue = keepSetValue

    -- 聲音：在 chime 時選聲音改回 auto，並試聽
    voicePref = "chime"
    w.ddLang:setSelected("chime", true)
    local previews1 = calls.previews
    w.ddActor:setSelected("yui")
    checkEqual(Options.voiceActor(), "yui", "聲音存進 NBOptions")
    checkEqual(voicePref, "auto", "chime 時選聲音改回 auto")
    checkEqual(w.ddLang:getSelected(), "auto", "語系選單同步顯示 auto")
    checkEqual(calls.previews, previews1 + 1, "選聲音試聽一次")
    w.ddLang:setSelected("CH")
    checkEqual(voicePref, "CH", "選語系寫進 NBClient")
    checkEqual(calls.previews, previews1 + 2, "選語系試聽一次")
    -- 原提示音時聲音選單是空的（placeholder＝原提示音）：選目前存的那個也是改變，改回 auto 並試聽
    w.ddLang:setSelected("chime")
    checkEqual(w.ddActor:getSelected(), nil, "選原提示音後聲音選單清空")
    local stored, previews2 = Options.voiceActor(), calls.previews
    w.ddActor:setSelected(stored)
    checkEqual(voicePref, "auto", "原提示音時選目前存的聲音也改回 auto")
    checkEqual(w.ddActor:getSelected(), stored, "聲音選單回到存的聲音")
    checkEqual(calls.previews, previews2 + 1, "並試聽一次")
    w.ddLang:setSelected("CH")
    -- 存檔失敗後照提示重選同一個聲音：再存一次並試聽（框架選同值不回呼，NBSettings 自己接）
    local other = Options.VOICE_ACTORS[1] == Options.voiceActor() and Options.VOICE_ACTORS[2]
        or Options.VOICE_ACTORS[1]
    dropRows = true
    w.ddActor:setSelected(other)
    checkEqual(lastToast(), "IGUI_MinidoracatNB_VoiceActorSaveFailed", "聲音存檔失敗跳提示")
    dropRows = false
    local saves4, previews4, toasts4 = saves, calls.previews, #toasts
    w.ddActor:setSelected(other)
    check(saves == saves4 + 1 and ini.voice_actor ~= nil, "重選同一個聲音：再存一次")
    check(calls.previews == previews4 + 1 and #toasts == toasts4, "重選同一個聲音：存成功、試聽一次")
    w.ddActor:setSelected(other, true)
    checkEqual(saves, saves4 + 1, "程式同步選單（silent）不觸發存檔")

    -- 顯示：入口開關與還原大小
    local applied = calls.applied
    w.cbButton:setChecked(false)
    check(Options.showButton() == false and calls.applied == applied + 1, "入口開關即時生效")
    w.cbButton:setChecked(true)
    w.btnReset:forceClick()
    checkEqual(calls.resets, 1, "還原大小呼叫 panel:resetToDefaultSize")

    -- 停手前關窗：補存不試聽
    local saves2, previews2 = saves, calls.previews
    w.volume:setValue(70)
    NBSettings.close()
    check(not NBSettings.isOpen(), "close 關窗")
    checkEqual(saves, saves2 + 1, "停手前關窗仍存一次")
    checkEqual(calls.previews, previews2, "關窗補存不試聽")
    check(ini.sound_volume:find("|70$") ~= nil, "補存的是 70")

    -- Esc 路徑（框架 Focus.close 只 setVisible(false)）也補存
    NBSettings.toggle(panel, nil)
    w = added[#added]
    local saves3 = saves
    w.volume:setValue(20)
    w:setVisible(false)
    checkEqual(saves, saves3 + 1, "直接 setVisible(false) 也補存")

    -- Toggle UI 把視窗一起藏起來（不經 setVisible）：面板的收尾呼叫 settle，補存不試聽；介面回來也不試聽
    NBSettings.toggle(panel, nil)
    w = added[#added]
    frame(w)
    local slider = w.volume._slider
    slider:onMouseDown(1, 1) -- 按住滑桿沒放就 Toggle UI
    check(slider._drag == true, "前提：滑桿拖曳中")
    local saves5, previews5 = saves, calls.previews
    w.volume:setValue(55)
    w.getIsVisible = function() return false end
    NBSettings.settle()
    checkEqual(saves, saves5 + 1, "Toggle UI 藏起來時補存一次")
    check(not slider._drag and w.volume:isEnabled(), "藏起來時放掉拖曳（藏著收不到放開），滑桿仍可用")
    check(ini.sound_volume:find("|55$") ~= nil and calls.previews == previews5, "補存 55、不試聽")
    w.getIsVisible = nil
    nowMs = nowMs + 400
    frame(w)
    check(saves == saves5 + 1 and calls.previews == previews5, "介面回來後不再存檔或試聽")
    NBSettings.close()

    -- toggle：開著就關
    NBSettings.toggle(panel, nil)
    NBSettings.toggle(panel, nil)
    check(not NBSettings.isOpen(), "再按一次 toggle 關窗")

    -- 錨點：右緣對齊、在按鈕下方
    local anchor = ISPanel.new(ISPanel, 1500, 100, 30, 24)
    NBSettings.toggle(panel, anchor)
    w = added[#added]
    checkEqual(w.x + w.width, 1530, "右緣對齊錨點")
    checkEqual(w.y, 128, "在錨點下方 4px")
    NBSettings.close()

    voicePref = "chime"
    NBSettings.toggle(panel, nil)
    w = added[#added]
    checkEqual(w.ddActor:getSelected(), nil, "原提示音時開窗，聲音選單是空的")
    NBSettings.close()
    voicePref = "CH"

    -- 標題比內容寬（長翻譯、大字級）：視窗跟著標題放寬，關閉鈕不壓字
    local keepGetText = getText
    _G.getText = function(key, ...)
        if key == "IGUI_MinidoracatNB_SettingsTitle" then return string.rep("W", 60) end
        return keepGetText(key, ...)
    end
    NBSettings.toggle(panel, nil)
    w = added[#added]
    check(w.width >= 60 * 8 + 8 + 16 + 6 + 8 + 24, "設定視窗寬度容得下標題列")
    NBSettings.close()
    _G.getText = keepGetText

    -- 點面板（NBPanel:bringToTop）時把開著的視窗再提上來；關著時不動
    NBSettings.toggle(panel, nil)
    w = added[#added]
    local raised = 0
    w.bringToTop = function() raised = raised + 1 end
    NBSettings.raise()
    checkEqual(raised, 1, "開著時 raise 提到最上層")
    NBSettings.close()
    NBSettings.raise()
    checkEqual(raised, 1, "關著時 raise 不動")
end

-- ============================================================
print("NBAdmin：重新載入、狀態行、重建範例只在確認後送出")
-- ============================================================
do
    check(NBAdmin.available(), "框架齊全時可用")
    local shown = {}
    local keepShow = UI.Dialog.show
    UI.Dialog.show = function(opts)
        shown[#shown + 1] = opts
        local dlg = keepShow(opts)
        opts._dialog = dlg
        return dlg
    end

    NBAdmin.toggle(panel, nil)
    local w = added[#added]
    check(NBAdmin.isOpen() and w.btnReload and w.btnExamples, "toggle 開出管理視窗")
    check(hasLine(w._pollLines, "IGUI_MinidoracatNB_AdminPollHint|10"), "輪詢說明用夾限後的秒數")

    -- 最上面寫現在要改哪個資料夾；下面的說明依 server 送來的狀態
    local folder = "mod_storage/minidoracatnoticeboardfor42/NoticeBoard/"
    local function folderText(info)
        NBAdmin.close()
        boardInfo = info
        NBAdmin.toggle(panel, nil)
        w = added[#added]
        frame(w)
        local drawn, wide = {}, 0
        for _, t in ipairs(w.body.texts) do
            drawn[#drawn + 1] = t.text
            wide = math.max(wide, t.x + #t.text * 8)
        end
        check(hasLine(drawn, folder), "寫出新資料夾的路徑")
        check(wide <= w.width - 12, "資料夾說明不超出視窗")
        check(w._folderY + #w._folderLines * 12 < w._rowUpdates.y, "資料夾說明不壓到下一區")
        return (table.concat(w._folderLines, ""):gsub(" ", "")) -- 假鍵名沒有空白，換行會切在字中間
    end
    checkEqual(folderText(nil), "", "還沒收到 server 資訊時只寫路徑")
    checkEqual(folderText({ pending = false, old = false, kept = 0 }), "", "沒有舊資料夾時只寫路徑")
    checkEqual(folderText({ pending = true, old = true, kept = 2 }),
        "IGUI_MinidoracatNB_AdminFolderPending|Lua/NoticeBoard/", "還沒搬完只寫這件事")
    checkEqual(folderText({ pending = false, old = true, kept = 0 }),
        "IGUI_MinidoracatNB_AdminFolderOld|Lua/NoticeBoard/", "搬完寫舊資料夾不再讀取")
    local both = folderText({ pending = false, old = true, kept = 2 })
    check(both:find("AdminFolderOld", 1, true) and both:find("AdminFolderKept|2|_upgrade/both-folders.txt", 1, true),
        "兩邊都有的檔要寫幾個、清單在哪")
    checkEqual(w.ddLang:getSelected(), "EN", "遊戲語系 EN 時預設 EN")

    w.btnReload:forceClick()
    checkEqual(calls.reloads, 1, "重新載入呼叫 panel:onReload")
    NBAdmin.onStatus("status line")
    check(hasLine(w._statusLines, "status line"), "onStatus 顯示在視窗")

    w.btnExamples:forceClick()
    checkEqual(#shown, 1, "按鈕只開確認框")
    checkEqual(#calls.examples, 0, "開確認框時不送")
    local opts = shown[1]
    check(opts.danger == true, "確認框是 danger 樣式")
    local files = NBCore.examplePackFiles("EN")
    for i = 1, #files do
        check(string.find(opts.text, files[i], 1, true) ~= nil, "確認框列出 " .. files[i])
    end
    check(string.find(opts.text, "IGUI_MinidoracatNB_ExamplesConfirmBody|" .. #files, 1, true) ~= nil,
        "確認框帶檔數")
    UI.Dialog.close(opts._dialog, false)
    checkEqual(#calls.examples, 0, "取消不送")

    w.ddLang:setSelected("CH")
    w.btnExamples:forceClick()
    UI.Dialog.close(shown[2]._dialog, true)
    checkEqual(#calls.examples, 1, "確認才送")
    checkEqual(calls.examples[1], "CH", "送的是選單上的語系")
    NBAdmin.close()

    NBAdmin.toggle(panel, nil)
    w = added[#added]
    checkEqual(w.ddLang:getSelected(), "CH", "重開記得上次選的語系")
    check(hasLine(w._statusLines, "status line"), "重開仍顯示最後狀態")
    -- 確認框開著時管理視窗被關（面板關、收合、Esc 都走 setVisible(false)）：確認框一起關、當成取消
    w.btnExamples:forceClick()
    local pending = shown[#shown]._dialog
    check(pending:getIsVisible(), "確認框開著")
    NBAdmin.close()
    check(not pending:getIsVisible() and w._dialog == nil, "關管理視窗時確認框一起關")
    checkEqual(#calls.examples, 1, "跟著關＝取消，不送")
    NBAdmin.toggle(panel, nil)
    w = added[#added]
    w.btnExamples:forceClick()
    pending = shown[#shown]._dialog
    w:setVisible(false)
    check(not pending:getIsVisible(), "直接 setVisible(false)（Esc）也關確認框")
    checkEqual(#calls.examples, 1, "Esc 關窗也不送")

    -- 標題比內容寬：管理視窗跟著標題放寬
    local keepGetText = getText
    _G.getText = function(key, ...)
        if key == "IGUI_MinidoracatNB_Admin" then return string.rep("W", 60) end
        return keepGetText(key, ...)
    end
    NBAdmin.toggle(panel, nil)
    w = added[#added]
    check(w.width >= 60 * 8 + 8 + 16 + 6 + 8 + 24, "管理視窗寬度容得下標題列")
    NBAdmin.close()
    _G.getText = keepGetText

    caps.dialog = false
    NBAdmin.toggle(panel, nil)
    w = added[#added]
    check(w.btnExamples == nil and w.ddLang == nil, "沒有確認框能力時不建重建範例按鈕")
    check(w.btnReload ~= nil, "重新載入照常提供")
    NBAdmin.close()
    caps.dialog = true
    UI.Dialog.show = keepShow
end

print(string.format("test_nbwindows: %d passed, %d failed", passes, failures))
if failures > 0 then
    os.exit(1)
end
