-- NBSettings: the notice board settings window (opened by the toolbar "Settings" button in NBPanel).
--   Sound:   new-notice sound switch, voice language and voice actor dropdowns, volume slider, mute reason
--   Display: show-the-board-button switch, reset panel size
-- Every change takes effect at once; the window has no Apply button. Values live in NBOptions (ModOptions.ini)
-- and NBClient (voice language, settings.ini); this file only shows and edits them.
-- Needs the family framework (MinidoracatUIFor42) rev 17 with window/controls/dropdown/sliderRow/textWrap;
-- available() is false otherwise and NBPanel keeps its context-menu fallback.
-- NBPanel is looked up at call time (it loads before this file and calls into it; no require cycle).
-- String literals are ASCII only; visible text comes from Translate.

if not NBClient then
    require "NoticeBoard/NBClient"
end
if not NBOptions then
    require "NoticeBoard/NBOptions"
end
if not NBToast then
    require "NoticeBoard/NBToast"
end
if not (MinidoracatUI and MinidoracatUI.v1) then
    pcall(require, "MinidoracatUI/V1")
end

NBSettings = NBSettings or {}

local Client = NBClient
local Options = NBOptions

local PAD = 12
local GAP = 8
local MIN_WIDTH = 380
local SCREEN_MARGIN = 40
local TOGGLE_RESERVE = 44 -- Checkbox: switch 36 + label gap 8 (framework Controls.lua)
-- SliderRow has no release callback: the value is saved (and previewed once) after it stays still this long
local VOLUME_SETTLE_MS = 300

local MUTE_KEYS = {
    server = "IGUI_MinidoracatNB_MutedByServer",
    self = "IGUI_MinidoracatNB_MutedBySelf",
    volume = "IGUI_MinidoracatNB_MutedByVolume",
}

local win = nil

local function framework()
    local UI = MinidoracatUI and MinidoracatUI.v1
    if not (UI and UI.API_MAJOR == 1 and (tonumber(UI.API_REVISION) or 0) >= 17) then
        return nil
    end
    local caps = UI.CAPABILITIES
    if not (caps and caps.window and caps.controls and caps.dropdown and caps.sliderRow and caps.textWrap) then
        return nil
    end
    return UI
end

function NBSettings.available()
    return framework() ~= nil and NBPanel ~= nil and type(NBPanel.VOICE_CHOICES) == "table"
        and type(NBPanel.voiceChoiceLabel) == "function"
end

local function measure(font, text)
    return getTextManager():MeasureStringX(font, text or "")
end

local function toast(key)
    NBToast.show(getText(key))
end

-- title bar needs padding + icon + title + close button (framework Window.lua: TITLE_PAD 8, TITLE_ICON 16,
-- close button as wide as the title bar)
local function titleWidth(font, title)
    return 8 + 16 + 6 + measure(font, title) + 8 + math.max(24, getTextManager():getFontHeight(font) + 10)
end

-- the actor dropdown is blank (placeholder: the plain chime) while no voice plays, so picking any actor
-- is a change and switches the voice back on
local function actorSelection()
    return Client.getVoiceLanguagePreference() ~= "chime" and Options.voiceActor() or nil
end

-- controls show what actually applied: a failed write may not have changed the option at all
local function syncVoice(w)
    w.ddLang:setSelected(Client.getVoiceLanguagePreference(), true)
    w.ddActor:setSelected(actorSelection(), true)
end

local function previewVoice()
    if NBPanel and NBPanel.previewVoice then
        NBPanel.previewVoice()
    end
end

-- label beside the control; above it when both do not fit one line (same as the framework DockSettings).
-- Returns the y of the next row.
local function placeRow(w, row, control, y)
    row.x = PAD
    if PAD + measure(w.font, row.text) + GAP + control.width <= w.width - PAD then
        control:setX(w.width - PAD - control.width)
        control:setY(y)
        row.y = y + math.floor((control.height - w._fontH) / 2)
        return y + control.height + GAP
    end
    row.y = y
    control:setX(PAD)
    control:setY(y + w._fontH + 2)
    return y + w._fontH + 2 + control.height + GAP
end

local function placeControl(control, y)
    control:setX(PAD)
    control:setY(y)
    return y + control.height + GAP
end

local function layout(w)
    local fontH = w._fontH
    local y = w:contentTop() + PAD
    w._rowSound.x, w._rowSound.y = PAD, y
    y = y + fontH + 6
    y = placeControl(w.cbSound, y)
    y = placeRow(w, w._rowLang, w.ddLang, y)
    y = placeRow(w, w._rowActor, w.ddActor, y)
    y = placeControl(w.volume, y)
    w._muteY = y
    if #w._muteLines > 0 then
        y = y + #w._muteLines * fontH + GAP
    end
    w._dividerY = y
    y = y + GAP
    w._rowDisplay.x, w._rowDisplay.y = PAD, y
    y = y + fontH + 6
    y = placeControl(w.cbButton, y)
    y = placeControl(w.btnReset, y) - GAP + PAD
    w:setHeight(y)
    w.body:setHeight(y - w.body:getY())
end

-- the reason line follows NBPanel.muteReason(); volume is locked while the server or the player muted it
local function refreshMute(w)
    local reason = NBPanel and NBPanel.muteReason and NBPanel.muteReason() or nil
    if reason == w._muteReason then
        return
    end
    w._muteReason = reason
    local key = reason and MUTE_KEYS[reason]
    w._muteLines = key and w._UI.Text.wrap(getText(key), w.width - PAD * 2, w.font) or {}
    w.volume:setEnabled(reason ~= "server" and reason ~= "self")
    layout(w)
end

local function commitVolume(w, preview)
    w._volumeAt = nil
    if not Options.setVolumePercent(w.volume:getValue(), true) then
        toast("IGUI_MinidoracatNB_VolumeSaveFailed")
        w.volume:setValue(Options.volumePercent(), true)
    end
    if preview then
        previewVoice()
    end
end

local function onSound(w, checked)
    if not Options.setSoundEnabled(checked) then
        toast("IGUI_MinidoracatNB_SettingSaveFailed")
        w.cbSound:setChecked(Options.soundEnabled(), true)
    end
    refreshMute(w)
end

local function onVoiceLanguage(w, code)
    Client.setVoiceLanguagePreference(code) -- a failed save is reported by NBClient's status event
    syncVoice(w)
    previewVoice()
end

local function onVoiceActor(w, actor)
    if not Options.setVoiceActor(actor) then
        toast("IGUI_MinidoracatNB_VoiceActorSaveFailed")
    end
    -- picking a voice means wanting to hear it: leave the plain chime for "auto" (same as NBPanel's menu)
    if Client.getVoiceLanguagePreference() == "chime" then
        Client.setVoiceLanguagePreference("auto")
    end
    syncVoice(w)
    previewVoice()
end

local function onVolume(w, value)
    Options.setVolumePercent(value, false)
    if NBPanel and NBPanel.stopVoicePreview then
        NBPanel.stopVoicePreview()
    end
    w._volumeAt = getTimestampMs()
    refreshMute(w)
end

local function onShowButton(w, checked)
    if not Options.setShowButton(checked) then
        toast("IGUI_MinidoracatNB_SettingSaveFailed")
        w.cbButton:setChecked(Options.showButton(), true)
    end
end

local function onResetSize(w)
    local panel = w._panel
    if panel and panel.resetToDefaultSize then
        panel:resetToDefaultSize()
    end
end

-- every hide path ends here: the close button and close() go through setVisible(false), and so does Esc
-- (framework Focus.close hides the root without calling close)
local function setVisibleHook(w, visible)
    if not visible and w._volumeAt then
        commitVolume(w, false) -- hidden before the slider settled: save, but do not play
    end
    w._UI.Window.setVisible(w, visible)
end

local function onEscapeWindow(w)
    local Focus = w._UI.Focus
    if Focus then Focus.close(w) else w:close() end
    return true
end

local function formatPercent(v)
    return tostring(math.floor(v + 0.5)) .. "%"
end

-- static text, and the settle check for the volume slider (runs only while the window is shown)
local Body = ISPanel:derive("MinidoracatNBSettingsBody")

function Body:prerender()
    local w = self.win
    if w._volumeAt and getTimestampMs() - w._volumeAt >= VOLUME_SETTLE_MS then
        commitVolume(w, true)
    end
    local c = w.theme.colors
    local top = self:getY()
    local font = w.font
    local rows = w._rows
    for i = 1, #rows do
        local row = rows[i]
        local color = row.muted and c.textMuted or c.text
        self:drawText(row.text, row.x, row.y - top, color.r, color.g, color.b, color.a, font)
    end
    local muted = c.textMuted
    local lines = w._muteLines
    for i = 1, #lines do
        self:drawText(lines[i], PAD, w._muteY - top + (i - 1) * w._fontH, muted.r, muted.g, muted.b, muted.a, font)
    end
    local b = c.border
    self:drawRect(PAD, w._dividerY - top, w.width - PAD * 2, 1, b.a, b.r, b.g, b.b)
end

local function create(UI, panel)
    local theme = UI.Theme.create()
    local font = theme.font or UIFont.Small
    local rowLang = { text = getText("IGUI_MinidoracatNB_VoiceLanguage"), x = 0, y = 0 }
    local rowActor = { text = getText("IGUI_MinidoracatNB_VoiceActor"), x = 0, y = 0 }
    local soundLabel = getText("IGUI_MinidoracatNB_OptSoundEnabled")
    local buttonLabel = getText("IGUI_MinidoracatNB_OptShowButton")
    local volumeLabel = getText("IGUI_MinidoracatNB_Volume")

    local langOptions = {}
    for i = 1, #NBPanel.VOICE_CHOICES do
        local code = NBPanel.VOICE_CHOICES[i]
        langOptions[i] = { id = code, label = NBPanel.voiceChoiceLabel(code) }
    end
    local actorOptions = {}
    for i = 1, #Options.VOICE_ACTORS do
        local actor = Options.VOICE_ACTORS[i]
        actorOptions[i] = { id = actor, label = getText("IGUI_MinidoracatNB_VoiceActor_" .. actor) }
    end
    local ddLang = UI.Dropdown.new({ theme = theme, options = langOptions, onChange = onVoiceLanguage,
        selected = Client.getVoiceLanguagePreference() })
    local ddActor = UI.Dropdown.new({ theme = theme, options = actorOptions, onChange = onVoiceActor,
        selected = actorSelection(), placeholder = NBPanel.voiceChoiceLabel("chime") })
    -- picking the shown voice again saves and plays it again (retries a failed save, as the toast says);
    -- the framework skips same-value picks without calling onChange
    local pickActor = ddActor.setSelected
    ddActor.setSelected = function(dd, id, ...)
        local silent = ... -- picks omit it: varargs, not a fixed slot Kahlua may leave stale
        if not silent and id ~= nil and id == dd:getSelected() and dd.target then
            onVoiceActor(dd.target, id)
            return
        end
        pickActor(dd, id, silent)
    end
    local btnReset = UI.Button.new({ title = getText("IGUI_MinidoracatNB_ResetSize"), theme = theme,
        onClick = onResetSize })
    local title = getText("IGUI_MinidoracatNB_SettingsTitle")

    -- width follows the widest string (translations), inside the screen
    local labelW = math.max(measure(font, rowLang.text), measure(font, rowActor.text), measure(font, volumeLabel))
    local ddW = math.max(ddLang.width, ddActor.width)
    local width = math.max(MIN_WIDTH, PAD * 2 + labelW + GAP + ddW,
        PAD * 2 + TOGGLE_RESERVE + math.max(measure(font, soundLabel), measure(font, buttonLabel)),
        PAD * 2 + btnReset.width, titleWidth(font, title))
    width = math.min(width, getCore():getScreenWidth() - SCREEN_MARGIN)
    ddW = math.min(ddW, width - PAD * 2)
    ddLang:setWidth(ddW)
    ddActor:setWidth(ddW)

    local w = UI.Window.new({ x = 0, y = 0, width = width, height = 200, theme = theme,
        title = title, icon = "settings", opaque = UI.CAPABILITIES.opaqueWindow == true })
    w._UI = UI
    w.setVisible = setVisibleHook
    w._panel = panel
    w._muteReason = false -- not a reason value: the first refresh always lays out
    w._muteLines = {}
    w._muteY, w._dividerY = 0, 0
    w._rowSound = { text = getText("IGUI_MinidoracatNB_SettingsSound"), x = 0, y = 0, muted = true }
    w._rowDisplay = { text = getText("IGUI_MinidoracatNB_SettingsDisplay"), x = 0, y = 0, muted = true }
    w._rowLang, w._rowActor = rowLang, rowActor
    w._rows = { w._rowSound, rowLang, rowActor, w._rowDisplay }
    w.onEscape = onEscapeWindow

    local body = ISPanel.new(Body, 0, w:contentTop(), width, 200) -- under the title bar: dragging stays the window's
    body.background = false
    body.win = w
    body:initialise()
    w:addChild(body)
    w.body = body

    local inner = width - PAD * 2
    w.cbSound = UI.Checkbox.new({ width = inner, label = soundLabel, checked = Options.soundEnabled(),
        theme = theme, target = w, onChange = onSound })
    ddLang.target, ddActor.target = w, w
    w.ddLang, w.ddActor = ddLang, ddActor
    w.volume = UI.SliderRow.new({ width = inner, label = getText("IGUI_MinidoracatNB_Volume"), labelWidth = labelW,
        min = 0, max = 100, step = 5, value = Options.volumePercent(), format = formatPercent,
        theme = theme, target = w, onChange = onVolume })
    w.cbButton = UI.Checkbox.new({ width = inner, label = buttonLabel, checked = Options.showButton(),
        theme = theme, target = w, onChange = onShowButton })
    btnReset.target = w
    w.btnReset = btnReset
    w:addChild(w.cbSound)
    w:addChild(ddLang)
    w:addChild(ddActor)
    w:addChild(w.volume)
    w:addChild(w.cbButton)
    w:addChild(w.btnReset)
    refreshMute(w)
    return w
end

-- under the button that opened it, right edges aligned; centred on the screen without an anchor
local function place(w, anchor)
    local core = getCore()
    local sw, sh = core:getScreenWidth(), core:getScreenHeight()
    local x, y
    if anchor and anchor.getAbsoluteX then
        x = anchor:getAbsoluteX() + anchor:getWidth() - w.width
        y = anchor:getAbsoluteY() + anchor:getHeight() + 4
    else
        x = math.floor((sw - w.width) / 2)
        y = math.floor((sh - w.height) / 2)
    end
    w:setX(math.max(0, math.min(x, sw - w.width)))
    w:setY(math.max(0, math.min(y, sh - w.height)))
end

function NBSettings.isOpen()
    return win ~= nil and win:getIsVisible()
end

-- Toggle UI hides this window without setVisible (ISUIHandler.setVisibleAllUI), so the hook never runs:
-- NBPanel's hide path calls this to save an unsettled volume now instead of playing it when the UI returns
function NBSettings.settle()
    if not win then
        return
    end
    -- a hidden window gets no mouse-up: drop a held slider drag so moving the mouse later changes nothing
    if win.volume:isEnabled() then
        win.volume:setEnabled(false)
        win.volume:setEnabled(true)
    end
    if win._volumeAt then
        commitVolume(win, false)
    end
end

function NBSettings.close()
    if NBSettings.isOpen() then
        win:close()
    end
end

-- NBPanel:bringToTop calls this so clicking the panel does not bury the window
function NBSettings.raise()
    if NBSettings.isOpen() then
        win:bringToTop()
    end
end

-- rebuilt on every open so labels and values are current (translations, server voice pack, ModOptions edits)
function NBSettings.toggle(panel, anchor)
    if NBSettings.isOpen() then
        NBSettings.close()
        return
    end
    local UI = framework()
    if not UI or not NBSettings.available() then
        return
    end
    if win then
        win:removeFromUIManager()
    end
    win = create(UI, panel)
    place(win, anchor)
    win:addToUIManager()
end

return NBSettings
