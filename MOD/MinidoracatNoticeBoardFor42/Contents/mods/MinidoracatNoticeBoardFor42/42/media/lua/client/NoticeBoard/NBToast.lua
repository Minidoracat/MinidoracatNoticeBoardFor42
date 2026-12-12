-- NBToast：家族 UI 框架 Toast 的 thin wrapper。
--
-- 通知堆疊本體（滑入/停留/淡出動畫、MAX_VISIBLE 3、pending 5、surrogate-safe
-- 截字）已上移框架 `MinidoracatUI/Widgets/Toast.lua`，且堆疊是**全域共用**
-- ——本 MOD 與其他家族 MOD 同時通知不會互相重疊。本檔只剩：
--   1. 保留 `NBToast.show(message)` 既有簽章（12 個呼叫端不動）；message 也可以是幾段字串的陣列
--   2. 帶上本 MOD 的 title（面板標題）與色票（TOAST_BG/TOAST_BORDER/TITLE_TEXT）
--   3. 框架有 toastAvoid（rev 12）時登記避開公告欄的標題列、工具列與內文上方的帶狀列
--
-- 【退回】框架 Toast 能力缺席（CAPABILITIES.toast ~= true）時 show 靜默 no-op
-- 回 nil——通知是輔助回饋，面板本體與浮鈕紅點不受影響；不自帶降級實作。

if not NBSkin then
    require "NoticeBoard/NBSkin"
end

local Skin = NBSkin
if not Skin then
    error("NoticeBoard toast dependencies failed to load")
end

NBToast = NBToast or {}

local COLORS = Skin.COLORS

local function frameworkToast()
    local ui = MinidoracatUI and MinidoracatUI.v1
    if ui and ui.API_MAJOR == 1 and ui.CAPABILITIES and ui.CAPABILITIES.toast == true then
        return ui.Toast
    end
    return nil
end
local FW = frameworkToast()

-- 通知堆疊避開公告欄的標題列、工具列，以及內文上方的麵包屑／搜尋列／更新列（面板拉大或移到右上角時，
-- Toast 不蓋住關閉鈕、工具列、清除搜尋與「從頭閱讀」——公告更新通知正好在更新列出現時跳出來）。
-- 每幀可能被呼叫：只回數字、不配置；面板不在、關著或收合時回 nil＝不避開。
local function panelToolbarRect()
    local panel = NBPanel and NBPanel.instance
    if not panel or not panel:getIsVisible() or panel.isCollapsed or not panel.contentY then
        return nil
    end
    return panel:getAbsoluteX(), panel:getAbsoluteY(), panel:getWidth(), panel.contentY + panel:bodyTopHeight()
end
do
    local ui = MinidoracatUI and MinidoracatUI.v1
    if FW and (ui.API_REVISION or 0) >= 12 and ui.CAPABILITIES.toastAvoid == true then
        FW.setAvoid("noticeboard", panelToolbarRect)
    end
end

-- 色票整顆傳框架（color table 引用；NBSkin.COLORS 是唯一權威）
local TOAST_COLORS = {
    surface = COLORS.TOAST_BG,
    border = COLORS.TOAST_BORDER,
    text = COLORS.TITLE_TEXT,
}

-- 陣列的各段以空白相接：框架 Toast 的折行（TextWrap.cut）不認 "\n"。
function NBToast.show(message)
    if not FW then
        return nil
    end
    if type(message) == "table" then
        message = table.concat(message, " ")
    end
    if type(message) ~= "string" or message == "" then
        return nil
    end
    return FW.show({
        title = getText("IGUI_MinidoracatNB_PanelTitle"),
        message = message,
        colors = TOAST_COLORS,
        maxLines = 4, -- 公告通知最多三段（主句、包含、開啟提示）；長譯文換行顯示，不截成一行
    })
end

return NBToast
