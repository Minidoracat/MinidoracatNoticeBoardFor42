-- NBAdmin: the server admin window (opened by the toolbar "Server admin" button in NBPanel, admins in MP only).
--   Notice folder:  where to edit the notices, and what became of the pre-42.23 folder (NBClient.getBoardInfo)
--   Notice updates: poll interval hint, Reload, the last result line (NBAdmin.onStatus)
--   Example files:  language dropdown and the danger "Rebuild examples" button behind a confirm dialog that
--                   lists every file the server will overwrite (NBCore.examplePackFiles, the list the server writes)
-- The window only asks; NBPanel:onReload / onExamplesLanguageSelected send (and toast), the server checks the
-- access level. Without the framework dialog the rebuild controls are not created: no confirm, no overwrite.
-- Needs the family framework rev 17 with window/controls/dropdown/textWrap; available() is false otherwise and
-- NBPanel falls back to sending a reload directly.
-- The panel comes in as an argument; NBPanel calls into this file (no require cycle).
-- String literals are ASCII only; visible text comes from Translate.

if not NBCore then
    require "NoticeBoard/NBCore"
end
if not NBReader then
    require "NoticeBoard/NBReader"
end
if not (MinidoracatUI and MinidoracatUI.v1) then
    pcall(require, "MinidoracatUI/V1")
end

NBAdmin = NBAdmin or {}

local Core = NBCore
-- the server admin's folder, not this client's: always "/" (relative to the server's data folder)
local FOLDER = string.gsub(NBStorage.prefix(false) .. NBReader.NOTICE_ROOT, "\\", "/") .. "/"
local OLD_FOLDER = "Lua/" .. NBReader.NOTICE_ROOT .. "/"
local KEPT_LIST = "_upgrade/both-folders.txt" -- written by NBMigrate

local PAD = 12
local GAP = 8
local MIN_WIDTH = 380
local SCREEN_MARGIN = 40
local ICON = 16
local DIALOG_WIDTH = 440
local DIALOG_PAD = 12 -- framework Dialog inner padding (Window.lua DIALOG_PAD)
local EXAMPLE_LANGS = { "CH", "EN" } -- codes, same as the language menu; NBCore.EXAMPLE_PACK_LANGS is the whitelist

local win = nil
local status = "" -- the last result; kept across opens
local exampleLang = nil -- the last picked example language; kept across opens

local function framework()
    local UI = MinidoracatUI and MinidoracatUI.v1
    if not (UI and UI.API_MAJOR == 1 and (tonumber(UI.API_REVISION) or 0) >= 17) then
        return nil
    end
    local caps = UI.CAPABILITIES
    if not (caps and caps.window and caps.controls and caps.dropdown and caps.textWrap) then
        return nil
    end
    return UI
end

function NBAdmin.available()
    return framework() ~= nil
end

local function measure(font, text)
    return getTextManager():MeasureStringX(font, text or "")
end

local function pollSeconds()
    local options = type(SandboxVars) == "table" and rawget(SandboxVars, "MinidoracatNB") or nil
    return Core.pollIntervalSeconds(type(options) == "table" and rawget(options, "PollIntervalSeconds") or nil)
end

local function defaultExampleLang()
    local ok, language = pcall(function()
        return Translator.getLanguage():name()
    end)
    if ok and (language == "CH" or language == "CN") then
        return "CH"
    end
    return "EN"
end

local function folderNotes(UI, width, font)
    local info = NBClient.getBoardInfo()
    if not info then
        return {}
    end
    if info.pending then
        return UI.Text.wrap(getText("IGUI_MinidoracatNB_AdminFolderPending", OLD_FOLDER), width, font)
    end
    if not info.old then
        return {}
    end
    local lines = UI.Text.wrap(getText("IGUI_MinidoracatNB_AdminFolderOld", OLD_FOLDER), width, font)
    if info.kept > 0 then
        local kept = UI.Text.wrap(getText("IGUI_MinidoracatNB_AdminFolderKept", tostring(info.kept), KEPT_LIST),
            width, font)
        for i = 1, #kept do
            lines[#lines + 1] = kept[i]
        end
    end
    return lines
end

local function placeControl(control, y)
    control:setX(PAD)
    control:setY(y)
    return y + control.height + GAP
end

local function layout(w)
    local fontH = w._fontH
    local y = w:contentTop() + PAD
    w._rowFolder.x, w._rowFolder.y = PAD, y
    y = y + fontH + 6
    w._rowPath.x, w._rowPath.y = PAD, y
    y = y + fontH
    w._folderY = y
    y = y + #w._folderLines * fontH + GAP
    w._folderDividerY = y
    y = y + GAP
    w._rowUpdates.x, w._rowUpdates.y = PAD, y
    y = y + fontH + 6
    w._pollY = y
    y = y + #w._pollLines * fontH + GAP
    y = placeControl(w.btnReload, y)
    w._statusY = y
    if #w._statusLines > 0 then
        y = y + #w._statusLines * fontH + GAP
    end
    if w.btnExamples then
        w._dividerY = y
        y = y + GAP
        w._rowExamples.x, w._rowExamples.y = PAD, y
        y = y + fontH + 6
        w._warnY = y
        y = y + #w._warnLines * fontH + GAP
        local row, dd = w._rowLang, w.ddLang
        row.x = PAD
        if PAD + measure(w.font, row.text) + GAP + dd.width <= w.width - PAD then
            dd:setX(w.width - PAD - dd.width)
            dd:setY(y)
            row.y = y + math.floor((dd.height - fontH) / 2)
            y = y + dd.height + GAP
        else
            row.y = y
            dd:setX(PAD)
            dd:setY(y + fontH + 2)
            y = y + fontH + 2 + dd.height + GAP
        end
        y = placeControl(w.btnExamples, y)
    end
    y = y - GAP + PAD
    w:setHeight(y)
    w.body:setHeight(y - w.body:getY())
end

local function setStatusLines(w)
    w._statusLines = status ~= "" and w._UI.Text.wrap(status, w.width - PAD * 2, w.font) or {}
    layout(w)
end

-- NBPanel calls this with the toast text it just showed (reload sent/failed, examples sent/failed/result)
function NBAdmin.onStatus(text)
    status = type(text) == "string" and text or ""
    if win ~= nil then
        setStatusLines(win)
    end
end

local function onReload(w)
    local panel = w._panel
    if panel and panel.onReload then
        panel:onReload()
    end
end

local function onExampleLang(w, id)
    exampleLang = id
end

-- the dialog body: what will be overwritten, one file per line, then the warning
function NBAdmin.confirmText(language)
    local files = Core.examplePackFiles(language)
    if not files then
        return nil
    end
    return getText("IGUI_MinidoracatNB_ExamplesConfirmBody", tostring(#files)) .. "\n\n"
        .. table.concat(files, "\n") .. "\n\n"
        .. getText("IGUI_MinidoracatNB_ExamplesConfirmWarn") .. "\n"
        .. getText("IGUI_MinidoracatNB_ExamplesConfirmBackup")
end

-- the button only opens the dialog; only an explicit confirm sends (cancel, Esc and the close button do not)
local function onExamples(w)
    local language = w.ddLang:getSelected()
    local text = NBAdmin.confirmText(language)
    if not text then
        return
    end
    local UI = w._UI
    local font = w.font
    local files = Core.examplePackFiles(language)
    local width = DIALOG_WIDTH
    for i = 1, #files do
        width = math.max(width, measure(font, files[i]) + DIALOG_PAD * 2 + GAP)
    end
    local panel = w._panel
    w._dialog = UI.Dialog.show({
        title = getText("IGUI_MinidoracatNB_ExamplesConfirmTitle"),
        text = text,
        confirmText = getText("IGUI_MinidoracatNB_ExamplesConfirmOk"),
        cancelText = getText("UI_Cancel"),
        danger = true,
        width = math.min(width, getCore():getScreenWidth() - SCREEN_MARGIN),
        opaque = UI.CAPABILITIES.opaqueWindow == true,
        onResult = function(ok)
            w._dialog = nil
            if ok == true and panel and panel.onExamplesLanguageSelected then
                panel:onExamplesLanguageSelected(language)
            end
        end,
    })
end

-- every hide path ends here (close button, close(), Esc via framework Focus.close): an open confirm
-- dialog belongs to this window, so it goes too, as a cancel
local function setVisibleHook(w, visible)
    if not visible and w._dialog and w._UI.Dialog.close then
        w._UI.Dialog.close(w._dialog, false)
    end
    w._UI.Window.setVisible(w, visible)
end

local function onEscapeWindow(w)
    local Focus = w._UI.Focus
    if Focus then Focus.close(w) else w:close() end
    return true
end

-- title bar needs padding + icon + title + close button (framework Window.lua: TITLE_PAD 8, TITLE_ICON 16,
-- close button as wide as the title bar)
local function titleWidth(font, title)
    return 8 + 16 + 6 + measure(font, title) + 8 + math.max(24, getTextManager():getFontHeight(font) + 10)
end

local function drawLines(self, lines, y, color, font, fontH, x)
    for i = 1, #lines do
        self:drawText(lines[i], x, y + (i - 1) * fontH, color.r, color.g, color.b, color.a, font)
    end
end

-- static text
local Body = ISPanel:derive("MinidoracatNBAdminBody")

function Body:prerender()
    local w = self.win
    local c = w.theme.colors
    local top = self:getY()
    local font, fontH = w.font, w._fontH
    local rows = w._rows
    for i = 1, #rows do
        local row = rows[i]
        local color = row.muted and c.textMuted or c.text
        self:drawText(row.text, row.x, row.y - top, color.r, color.g, color.b, color.a, font)
    end
    local b = c.border
    drawLines(self, w._folderLines, w._folderY - top, c.text, font, fontH, PAD)
    self:drawRect(PAD, w._folderDividerY - top, w.width - PAD * 2, 1, b.a, b.r, b.g, b.b)
    drawLines(self, w._pollLines, w._pollY - top, c.text, font, fontH, PAD)
    drawLines(self, w._statusLines, w._statusY - top, c.textMuted, font, fontH, PAD)
    if w.btnExamples then
        self:drawRect(PAD, w._dividerY - top, w.width - PAD * 2, 1, b.a, b.r, b.g, b.b)
        local warn = c.warning or c.errorText
        local textX = PAD
        if w._UI.Icons.draw(self, "warning", PAD, w._warnY - top + math.floor((fontH - ICON) / 2), ICON, warn) then
            textX = PAD + ICON + 6
        end
        drawLines(self, w._warnLines, w._warnY - top, warn, font, fontH, textX)
    end
end

local function create(UI, panel)
    local theme = UI.Theme.create()
    local font = theme.font or UIFont.Small
    local canRebuild = UI.CAPABILITIES.dialog == true and UI.Dialog ~= nil
    local rowLang = { text = getText("IGUI_MinidoracatNB_AdminExamplesLang"), x = 0, y = 0 }
    local title = getText("IGUI_MinidoracatNB_Admin")
    local folderTitle = getText("IGUI_MinidoracatNB_AdminFolder")
    local btnReload = UI.Button.new({ title = getText("IGUI_MinidoracatNB_Reload"), icon = "reload", theme = theme,
        onClick = onReload })
    local ddLang, btnExamples = nil, nil
    -- width follows the title and the auto-width buttons too (long translations, big fonts)
    local width = math.max(MIN_WIDTH, titleWidth(font, title), PAD * 2 + btnReload.width,
        PAD * 2 + measure(font, folderTitle), PAD * 2 + measure(font, FOLDER))
    if canRebuild then
        local options = {}
        for i = 1, #EXAMPLE_LANGS do
            options[i] = { id = EXAMPLE_LANGS[i], label = EXAMPLE_LANGS[i] }
        end
        exampleLang = exampleLang or defaultExampleLang()
        ddLang = UI.Dropdown.new({ theme = theme, options = options, selected = exampleLang, onChange = onExampleLang })
        btnExamples = UI.Button.new({ title = getText("IGUI_MinidoracatNB_Examples"), style = "danger",
            theme = theme, onClick = onExamples })
        width = math.max(width, PAD * 2 + measure(font, rowLang.text) + GAP + ddLang.width,
            PAD * 2 + btnExamples.width)
    end
    width = math.min(width, getCore():getScreenWidth() - SCREEN_MARGIN)

    local w = UI.Window.new({ x = 0, y = 0, width = width, height = 200, theme = theme,
        title = title, icon = "server", opaque = UI.CAPABILITIES.opaqueWindow == true })
    w._UI = UI
    w.setVisible = setVisibleHook
    w._panel = panel
    local inner = width - PAD * 2
    w._rowFolder = { text = folderTitle, x = 0, y = 0, muted = true }
    w._rowPath = { text = FOLDER, x = 0, y = 0 }
    w._folderLines = folderNotes(UI, inner, font)
    w._rowUpdates = { text = getText("IGUI_MinidoracatNB_AdminUpdates"), x = 0, y = 0, muted = true }
    w._rowExamples = { text = getText("IGUI_MinidoracatNB_AdminExamples"), x = 0, y = 0, muted = true }
    w._rowLang = rowLang
    w._rows = { w._rowFolder, w._rowPath, w._rowUpdates }
    w._pollLines = UI.Text.wrap(getText("IGUI_MinidoracatNB_AdminPollHint", tostring(pollSeconds())), inner, font)
    w._statusLines = {}
    w._folderY, w._folderDividerY, w._pollY, w._statusY, w._dividerY, w._warnY = 0, 0, 0, 0, 0, 0
    w.onEscape = onEscapeWindow

    local body = ISPanel.new(Body, 0, w:contentTop(), width, 200) -- under the title bar: dragging stays the window's
    body.background = false
    body.win = w
    body:initialise()
    w:addChild(body)
    w.body = body

    btnReload.target = w
    w.btnReload = btnReload
    w:addChild(btnReload)
    if canRebuild then
        w._rows[#w._rows + 1] = w._rowExamples
        w._rows[#w._rows + 1] = rowLang
        w._warnLines = UI.Text.wrap(getText("IGUI_MinidoracatNB_AdminExamplesHint"), inner - ICON - 6, font)
        ddLang.target = w
        w.ddLang = ddLang
        w:addChild(ddLang)
        btnExamples.target = w
        w.btnExamples = btnExamples
        w:addChild(btnExamples)
    end
    setStatusLines(w)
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

function NBAdmin.isOpen()
    return win ~= nil and win:getIsVisible()
end

function NBAdmin.close()
    if NBAdmin.isOpen() then
        win:close()
    end
end

-- NBPanel:bringToTop calls this so clicking the panel does not bury the window
function NBAdmin.raise()
    if NBAdmin.isOpen() then
        win:bringToTop()
    end
end

-- rebuilt on every open so the poll hint follows the current sandbox value
function NBAdmin.toggle(panel, anchor)
    if NBAdmin.isOpen() then
        NBAdmin.close()
        return
    end
    local UI = framework()
    if not UI then
        return
    end
    if win then
        win:removeFromUIManager()
    end
    win = create(UI, panel)
    place(win, anchor)
    win:addToUIManager()
end

return NBAdmin
