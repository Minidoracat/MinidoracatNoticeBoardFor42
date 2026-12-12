# UI 設計方向 — MinidoracatNoticeBoardFor42

> **【2026-08-25 上移註記】** 本文提及的 `nb_round_*`／`nb_roundtop_*`／`nb_dot.png` 貼圖與其
> 載入邏輯已上移家族 UI 框架 repo（`D:/github/MinidoracatUIFor42`，檔名前綴改 `mui_`、目錄
> `42/media/ui/MinidoracatUI/`）；本 repo 的 `NBSkin.lua` 現為框架 thin adapter（缺框架退直角），
> 不再攜帶 PNG。本文的視覺設計決策（色票、圓角語彙、元件版面）仍為權威；貼圖檔名與路徑
> 敘述為歷史原貌，現行以框架 repo 為準。


依據 `.omc/plans/ralplan-noticeboard.md`（NBPanel/NBFloatButton/NBToast、彈窗決策、未讀紅點）與 PZ B42 原生視覺語言（`SurvivalGuide.lua`、`ISUI/ISCollapsableWindow.lua`、`ISUI/ISScrollingListBox.lua`、`ISUI/ISRichTextPanel.lua`）撰寫。全部效果限定 ISUI 既有 API：`drawRect` / `drawRectBorder` / `drawTextureScaled` / `drawText(Centre)` / `ISButton` / `ISScrollingListBox` / `ISRichTextPanel` / `UITransition`，加上引擎原生 9-slice `NinePatchTexture`（`zombie/core/textures/NinePatchTexture.java`，出處與坑見 AGENTS.md API 表）配家族 UI 框架的白色圓角貼圖；不新增自訂 shader、不假設引擎沒有的模糊效果。

設計基調：延續原生「深色半透明公告板」語彙（黑底高透明度＋淺灰細邊框），小半徑（6px）圓角、平面染色，不做漸層／模糊，貼合 PZ 廢土求生的樸素工具面板風格。琥珀色（amber）作為公告板慣用的警示膠帶/圖釘意象，僅用於少量強調點（粗體、Toast 邊框、未讀強調），不大面積使用。

圓角的實作集中在 `lua/client/NoticeBoard/NBSkin.lua`（`fill`／`border`／`dot` 三個 helper＋色票 `NBSkin.COLORS`）：貼圖第一次繪製時才載入（pcall＋nil 檢查、失敗永不重試），**任一貼圖缺失或引擎沒有 `NinePatchTexture` 時一律退回原本的 `drawRect`／`drawRectBorder` 直角畫法**，版面與功能零差異。

---

## 0. 色票總表（全篇色彩的唯一權威來源）

r,g,b,a 皆為 0–1 浮點，對應 PZ 所有 draw 系 API 的參數格式。命名供後續章節引用。

| Token | r | g | b | a | 用途 | 出處/依據 |
|---|---|---|---|---|---|---|
| `BG_WINDOW` | 0 | 0 | 0 | 1.0 | 主面板背景（不透明：遊戲畫面不透出來，長文好讀） | 方案 A（2026-12-12）；原本用 `BG_PANEL` |
| `BG_PANEL` | 0 | 0 | 0 | 0.8 | 浮鈕底等半透明小元件 | `ISCollapsableWindow:new` 預設 `backgroundColor`（ISCollapsableWindow.lua:374） |
| `BORDER` | 0.4 | 0.4 | 0.4 | 1.0 | 面板/分隔線/未選取邊框 | `ISCollapsableWindow:new` 預設 `borderColor`（:373）、`ISTabPanel:new`（:622） |
| `TITLE_TEXT` | 1 | 1 | 1 | 1.0 | 標題列文字 | `ISCollapsableWindow:prerender` `drawTextCentre(self.title,...,1,1,1,1,...)`（:174） |
| `TITLEBAR_FILL` | 1 | 1 | 1 | 0.10 | 標題列疊色（畫在 `BG_WINDOW` 面板底之上、`nb_roundtop_fill` 上圓下直） | 取代原生 `Panel_TitleBar.png` 灰階漸層（直角條與 r=6 相衝）。與側欄共用的 `TAB_SELECTED_FILL`(0.12)／`TAB_HOVER_FILL`(0.06) 同屬白色疊層族 |
| `TAB_TRAY_BG` | 0 | 0 | 0 | 0.5 | 工具列與文件樹背景（比面板底稍淺，做出「凹槽」層次） | 對照 `SurvivalGuide.listBox.backgroundColor`（SurvivalGuide.lua:46）；token 名保留以免三個 UI 檔分叉 |
| `TAB_SELECTED_FILL` | 1 | 1 | 1 | 0.12 | 側欄選中公告填色 | 自訂，弱化版白色高亮，避免刺眼 |
| `TAB_HOVER_FILL` | 1 | 1 | 1 | 0.06 | 側欄列與浮窗按鈕 hover 填色 | 自訂，比選中更淡 |
| `TAB_TEXT_SELECTED` | 1 | 1 | 1 | 1.0 | 側欄選中公告文字 | 同 TITLE_TEXT |
| `TAB_TEXT_UNSELECTED` | 0.62 | 0.62 | 0.62 | 1.0 | 側欄未選中、已讀的公告與分類文字（未讀的公告列一律白字） | 原為 `ISRichTextPanel` `TEXT` 指令預設灰 0.7（ISRichTextPanel.lua:50-52）；方案 A 壓暗一階，讓未讀的白字分得出來 |
| `ACCENT_AMBER` | 1 | 0.85 | 0.4 | 1.0 | 強調色（粗體、Toast 邊框、目錄選中列左緣與游標框、搜尋目前這一筆外框、更新列外框、逾時時鐘圖示） | 與 MDParser 粗體映射 `<PUSHRGB:1,0.85,0.4>` 同值（ralplan 表格） |
| `LINK` | 0.35 | 0.65 | 1.0 | 1.0 | 連結文字 | 自訂：與 amber/red 區隔的冷色；方案 A 加深一階，和白色內文拉開 |
| `LINK_HOVER` | 0.65 | 0.85 | 1.0 | 1.0 | 連結 hover（加亮；1px 底線平常就有，色同當下的字色） | 自訂 |
| `SEARCH_HIT_FILL` | 1 | 1 | 1 | 0.18 | 搜尋命中底色（畫在字的下面；目前這一筆另加 1px `ACCENT_AMBER` 外框） | 白色疊層族，比選中列的 `TAB_SELECTED_FILL`（0.12）深一階；不改字色——字色已帶粗體／連結／斜體／程式碼的語意。琥珀外框沿用選中列的「目前這一個」標記 |
| `UNREAD_DOT` | 0.85 | 0.15 | 0.15 | 1.0 | 未讀紅點主色 | 自訂：PZ「壞/警示」語彙的飽和紅（對照 RichText `RED` 指令 `1,0,0`，此處降飽和避免過刺眼） |
| `UNREAD_DOT_OUTLINE` | 0 | 0 | 0 | 0.6 | 未讀紅點描邊，確保任何背景下可辨識 | 自訂 |
| `ERROR_BG` | 0.3 | 0.05 | 0.05 | 0.5 | 錯誤橫幅底色 | 自訂，暗紅低飽和 |
| `ERROR_TEXT` | 0.9 | 0.35 | 0.3 | 1.0 | 錯誤橫幅外框與文字 | 自訂 |
| `PLACEHOLDER_TEXT` | 0.55 | 0.55 | 0.55 | 1.0 | 缺圖 `[alt]` 占位文字（中性灰，非錯誤語氣） | 比 TAB_TEXT_UNSELECTED 略暗，區隔「純提示」與「錯誤」 |
| `TOAST_BG` | 0 | 0 | 0 | 0.85 | Toast 背景 | 比 BG_PANEL 更不透明，蓋在遊戲畫面上仍需可讀 |
| `TOAST_BORDER` | 1 | 0.85 | 0.4 | 0.9 | Toast 邊框（=ACCENT_AMBER，略降 a） | 與強調色一致，讓玩家一眼認出「這是公告通知」 |
| `SCROLLBAR_TRACK` | 0 | 0 | 0 | 0.4 | 內容區捲軸軌道（若需自繪，多數情況用 `addScrollBars()` 內建即可） | 對照 BG_PANEL 系列降階 |

> 色票在程式碼裡的唯一來源是 `NBSkin.COLORS`（NBPanel／NBFloatButton／NBToast 都引用它，不各自複製）。標題列與底部 resize 列改為平面染色：原生 `Panel_TitleBar.png`／`Panel_StatusBar.png` 不再使用；`ResizeIcon.png` 沿用原位、邊長縮 2px。工具列、側欄標頭與導覽列的按鈕在框架有 `UI.Button`（API rev≥14、`CAPABILITIES.controls`）時用框架按鈕，否則退原生 `ISButton`；關閉／釘選／收合鈕、語系選單（原生 context menu）、捲軸仍是原生鉻件不換皮。

---

## 1. 主面板（NBPanel）

### 1.1 基底與骨架
繼承 `ISCollapsableWindowJoypad`（`SurvivalGuide.lua:1` 同基底），沿用原生標題列鉻件：左上關閉鈕、右上收合／釘選鈕（`ISCollapsableWindow:createChildren`，:55-91）——**不重繪、不隱藏**，這些是玩家熟悉的既有操作。

版面：
```
┌───────────────────────────────────────────────────────┐
│ [X]              伺服器公告欄             [釘][收合] │  原生標題列
├───────────────────────────────────────────────────────┤
│ [≡ 目錄]                      [🌐 語言][⚙ 設定][🖥 伺服器管理] │ 工具列
├──────────────────┬────────────────────────────────────┤
│ 🔍[搜尋所有公告 ×]│ 一般公告 > 2026/11/08              │ 麵包屑
│ 未讀 9 則   [▾][▸]│                                    │ 側欄標頭
│ ▾ 📁 一般公告  1●│   ISRichTextPanel 內容區           │
│    📄 歡迎公告   │   （文字欄約 40 個全形字、靠左）   │
│ ▸ 📁 伺服器規則 ●│                    ＋原生捲軸      │
│ ▾ 📁 活動公告  8●│                                    │
│    📄 週末活動 11/08●├────────────────────────────────────┤
│  原生清單捲軸   │ [‹] 第 3／43 則 [›]   [🔔 下一則未讀 (9)] │ 導覽列
└──────────────────┴────────────────────────────────────┘
```

- **面板底與外框**：`prerender`／`render` 整段覆寫、不再呼叫父類版本（父類會畫直角底與直角貼圖條）；面板底用 `NBSkin.fill(..., BG_WINDOW)`、外框用 `NBSkin.border(..., BORDER)`，底部 resize 列保留原生把手與 1px 分隔線。文件樹與 RichText 各自使用原生 stencil 收支；主面板不再維護舊頁籤的額外巢狀 stencil，因此 `scripts/test_nbpanel.lua` 釘住 `maxLevel == 1` 且沒有主面板 repaint。
- **標題列**：高度與原生 `titleBarHeight()` 相同，疊 `TITLEBAR_FILL`、下緣 1px `BORDER`；標題 `IGUI_MinidoracatNB_PanelTitle` 置中。
- **工具列**：高度 = `getTextManager():getFontHeight(UIFont.Small) + 6`，y = `titleBarHeight()`。左邊只有「目錄」chip（側欄開著時是 active）；右組由左到右為語言、設定、伺服器管理（僅 admin）。**伺服器管理固定在最右**，非 admin 不建立，server 仍重新驗證權限。圖示：`sidebar`／`language`／`settings`／`server`。框架按鈕吃 Icons key、以字色染色；原生退路沿用 `ISButton.iconTexture` ＋ `joypadTextureWH = 14`，原生圖示與標題間距為 5（`ISButton.lua:238-246`），有圖示時寬度多留 19px；缺圖示退純文字，不留空欄。minimumWidth 由目錄鈕與右組最左的語言鈕計算，避免群組互相覆蓋。工具列在鍵盤與手把的焦點順序裡（見 1.6）。
- **舊工具列按鈕的去處**：語音、音量、重設大小搬進設定視窗（`NBSettings`）；重新載入、重建範例（含確認框）搬進伺服器管理視窗（`NBAdmin`）；全部展開／收合搬到側欄標頭。兩個視窗都錨在面板上：面板關閉或收合時一起關（確認框也一起取消），點面板時跟著提到面板之上。視窗模組缺席時的退路：設定鈕開語音選單（末項是重設大小）、伺服器管理鈕直接重新載入；音量改到「選項 → MODS」；重建範例沒有退路（避免沒有確認框就覆寫伺服器檔）。
- **搜尋列**：側欄頂端一列，輸入框與工具列按鈕同高（`toolbarHeight - 2`），四周留 4px；左側是框架 `search` 圖示（缺圖示退成文字標籤「搜尋」）。輸入框是原生 `ISTextEntryBox`：清除鈕、提示字「搜尋所有公告」、滑鼠停留時的鍵盤說明都是原版功能，外觀與工具列的原生按鈕同一套，框架缺席也能用。搜尋中的筆數狀態寫在內文頂部的搜尋列（見 1.5），側欄標頭改寫符合幾則，文件樹不讓位。側欄收起（玩家收或視窗太窄強制收合）時搜尋列一起藏起來，並放開鍵盤。搜尋行為見 1.5。
- **文件樹**：原生 `ISScrollingListBox` 子類 `NBDocTree`，自繪分類與公告列，不畫原生每列外框。展開／收合時重建可見 items，讓 rowAt、捲動高度與 ensureVisible 全部沿用原生實作。
- **側欄標頭**：搜尋列與文件樹之間一列。左邊是「只看未讀」開關（`chip` 按鈕，標題「未讀 N 則」或「沒有未讀公告」，tooltip「只看未讀公告」），放不下時截斷在展開鈕左邊；沒有未讀時停用，開著時一律可按。搜尋中整顆藏起來、標頭改寫「符合 N 則」。沒有「全部已讀」按鈕：使用者裁定不做，怕玩家跳過重要公告（2026-11-17）。右邊是全部展開（`chevronDown`）、全部收合（`chevronRight`）兩顆 ghost 圖示鈕（名稱在 tooltip；缺圖示退 `+`／`-`），貼側欄右緣留 4px。這兩顆只動分類，不開關側欄。
- **只看未讀**：按下時凍結「當下的未讀」清單，目錄只列這些；讀過的留在清單（紅點消失），不會一讀就跳走。之後新到的未讀會加進來；面板關掉再開時重新凍結。分類全部展開，玩家在篩選中收合的分類不寫進 `collapsed=`。搜尋優先：搜尋中照搜尋結果列、搜尋清掉後回到篩選。清單重新整理後是空的（服主刪檔、關面板時已全部讀完、換到沒有未讀的語言）就自動關閉。導覽列的上一則／下一則與位置跟著清單走，「下一則未讀」不變。只在這一場有效，不存檔。
- **麵包屑**：內文區頂端一行「分類 > 日期」（標題沒拆出日期就只有分類；根層用 `IGUI_MinidoracatNB_CategoryRoot`），`PLACEHOLDER_TEXT` 色、與內文左緣對齊、放不下截斷；內文從它下面開始。
- **錯誤橫幅**：公告解析失敗時，內文區頂端（麵包屑下）一塊 `ERROR_BG` 底、`ERROR_TEXT` 框的橫幅：警示圖示加三行（哪裡錯、哪一份檔案、怎麼辦）。同步逾時的占位字上方加一個琥珀色 `clock` 圖示。
- **內容區**：`ISRichTextPanel`＋`addScrollBars()`，`autosetheight=false`、`clip=true`、`doRepaintStencil=true`。左 margin 是 `10 + scrollbarWidth`；右 margin 至少一樣，內文區比文字欄上限（1.4）寬時多出來的全部給右 margin，所以文字欄靠左、`<H1>`／`<CENTRE>` 對齊文字欄的中心。用 `setMargins`，不用 `maxLineWidth`：引擎的折行、置中與圖片夾限都算在兩個 margin 之間。排版用照抄引擎 `paginate` 的 `layoutText`：引擎只在半形空白換行，中日文整句沒有空白，所以多切中日文字界（逗號、句號不放行首，開頭括號不放行尾；韓文詞間有空白，照舊在空白換行）。連結平常就畫 1px 底線（連結色與內文色的對比不到 3:1，只靠顏色認不出哪裡可以點）。側欄寬度改變時 `updateLayout()` 手動調整子元件，不同時使用 anchors。
- **導覽列**：內文正下方一列，高度同工具列，側欄收起來時佔滿整個寬度。內容與行為見 1.6。

### 1.2 文件樹視覺與互動

- 分類列的展開／收合記號優先用框架圖示 `chevronDown`／`chevronRight`，並在其右側加一張 `folder`；公告列加一張 `document`。全部染成該列的文字色（選中 `TAB_TEXT_SELECTED`、否則 `TAB_TEXT_UNSELECTED`），資產本身是純白，換色不換材質。圖示版的欄位：chevron x=4、folder x=20、分類文字 x=38；公告 document x=22、文字 x=40，圖示與文字各自在列高內垂直置中。
- **四張核心 tree icons（chevronDown／chevronRight／folder／document）必須全數可用才啟用圖示版面**；任一張缺失、框架 API rev < 2 或能力關閉時，整棵樹退回 ASCII `-`／`+`，分類文字回 x=18、公告文字回 x=26，不留下空圖示欄。分類標籤由 server snapshot 提供，語系根層使用 `IGUI_MinidoracatNB_CategoryRoot`。
- 公告列比分類縮一層（圖示版 x=40、退回版 x=26）；選中時疊 `TAB_SELECTED_FILL`，左緣畫 2px `ACCENT_AMBER`。這是舊頁籤琥珀底線旋轉 90 度後的同一視覺語意。
- Hover 疊 `TAB_HOVER_FILL`；過長標籤依實際字寬截斷並加 `...`，完整標題與內容資料不改。
- 列上看不到完整名稱時（被截斷，或日期被拆到右邊只剩月日），把完整名稱交給原生清單的提示框（`ISScrollingListBox` 的 `item.tooltip`），滑鼠停在列上就看得到全名；看得到全名的列不出提示框。分類沒有內文可開，這是看到完整分類名的唯一途徑。
- 點分類只展開／收合，不選公告、不標已讀；點公告後立即顯示內容並寫入既有 ReadState。
- snapshot 更新以裸檔名保存選取；指定的公告（新公告彈出）或沿用的選取位於收合分類時，先展開父分類再選中並 `ensureVisible()`。沒有指定、沿用的選取也不在了，才退回預設：第一個展開中分類的第一份，不為它攤開任何分類；全部收合時內文顯示整份清單的第一份，目錄維持收合。
- 空分類不顯示。分類目錄以外的根層公告固定排第一組，其餘依 server 給的分類順序。
- **日期拆到右邊**：公告在目錄顯示的標題開頭是 `YYYY/MM/DD`（分隔也可以是 `-` 或 `.`，月日可以一位數）加空白時，目錄列只顯示後面的標題，右邊顯示 `MM/DD`。標題在前，截斷時先截標題、日期留著；側欄窄到日期會佔掉一半以上的可用寬時，日期不畫、整列給標題。內文、搜尋、提示框與 Toast 用的標題不變。
- **分類列的未讀數**：分類有未讀時，紅點左邊多一個數字（這個分類裡的未讀則數），收合時照樣顯示。
- **記住收合**：玩家收合的分類寫進 `NoticeBoard/settings.ini` 的 `collapsed=`（1.4），下次開遊戲還是收合的。開啟收合分類裡的公告（下一則、下一則未讀、新公告彈出）會把那個分類暫時攤開，不改這個偏好。搜尋中的展開／收合照舊另存一份（1.5）。
- **鍵盤游標**：鍵盤或手把的焦點在目錄上時，游標那一列畫 2px 琥珀框（1.6）。游標只是停在哪一列，移動它不開公告、不標已讀。

### 1.3 未讀紅點

- 公告列右側用 `NBSkin.dot(..., 8, UNREAD_DOT, UNREAD_DOT_OUTLINE)`；貼圖載不到時由 NBSkin 退回方點。
- **垂直捲軸出現時紅點與文字留白一起讓開 17px**。原生 vscroll 是 `x = 寬-16`、寬 17（`ISScrollBar.lua:274-276`），而 `ISScrollingListBox:prerender` 把 stencil 右緣收到 `vscroll.x + 3 = 寬-13`（`:494-496`）——紅點原本從 `寬-14` 起、邊長 8，只剩 1px 露在裁切範圍內，看起來就是紅點消失了。兩者同時平移，紅點與文字之間原本的 6px 間距不變。
- 分類列紅點是所有子公告未讀狀態的 OR；分類收合後仍保留，避免未讀內容被藏起來。
- 選中公告寫回 ReadState 後，公告列與父分類紅點立即刷新；狀態是離散事件，不做淡出動畫。

### 1.4 尺寸與收合

| 項目 | 數值 | 依據 |
|---|---|---|
| 預設寬 × 高 | 寬 = `max(螢幕 52%, 側欄 320 + 文字欄上限 + 46)`、高 = 螢幕 70%；再夾到螢幕 72%、上限 1440 × 1080、與螢幕邊留 80，基礎下限 420 × 260 | 1920×1080 約 998×756（側欄 319、內文 679）；啟用中文翻譯包（文字欄 656）時寬 1022。只佔畫面一半，遊戲畫面還看得到 |
| 側欄寬 | `min(floor(width × 0.32), 320)` | 預設面板下約 15 個全形字的標題加日期不截斷 |
| 內文文字欄上限 | 內文字型（`UIFont.NewSmall`）量到的 41 個全形字；量不到（拉丁語系的字型量全形字是 0）時退回字高的 28 倍 | 使用者裁定約 40 個全形字、靠左（2026-11-17）。實機：原版 CH 字型 533px、啟用 Minidoracat 中文翻譯包 656px、FR 532px |
| 實際最小寬 | `max(420, 目錄鈕＋間距＋右側工具列整組＋左右 margin, 導覽列三顆按鈕)` | createChildren 在圖示、翻譯、字型與 admin 狀態都確定後量測，避免工具列互相覆蓋。admin 多一顆伺服器管理，量測值必須跟著變大，不能寫死 |
| 強制收合 | 視窗寬 `< 640` | 窄窗把內容寬優先留給 RichText；實際最小寬仍受上一列工具列量測約束 |
| 無偏好預設 | **一律展開** | 目錄是主要導覽；舊版的「公告 >4 或有 server 分類」門檻對玩家不可見，小型公告板永遠開不出目錄 |
| 偏好持久化 | `NoticeBoard/settings.ini` 的 `sidebar=true/false` 與 `collapsed=`（收合的分類鍵，用直線符號 U+007C 分隔；根層寫 `.`，最多 64 個） | 強制收合不覆寫偏好；拉寬後恢復。分類鍵只收英數、`_`、`-`，寫檔後讀回比對，不洗掉其他欄位。設定檔還沒讀到時不記分類收合，避免把磁碟上的值洗掉 |
| 可縮放 | 是，沿用原生 `ISResizeWidget` | `updateLayout()` 每幀只在幾何改變時落地 |
| 位置記憶 | 沿用 `ISLayoutManager` | 與原生視窗同套 `layout.ini` 機制 |

### 1.5 搜尋

- **範圍**：這個語系快照裡的全部公告（全文本來就在 client），不經伺服器。比對畫面上看得到的字：標題＋內文的可見文字；連結網址、圖片路徑與替代文字、markdown 記號都不算。大小寫不拘，連續空白視為一個。
- **目錄**：有查詢字時只列有命中的公告，沒有命中的分類整列不出現；有命中的分類一律攤開。搜尋中的展開／收合另存一份，不改玩家平常的展開狀態，清除搜尋後原樣恢復；換關鍵字時新的命中一律攤開。分類紅點只看列出來的公告。
- **打字不換公告**：輸入只篩選目錄，正在看的公告不變、也不標成已讀。點目錄裡的公告或按 Enter 才開啟，照常標成已讀。
- **命中標示**：開著的公告裡所有命中畫 `SEARCH_HIT_FILL` 底色，目前這一筆另加 1px 琥珀外框；跨粗體邊界的命中合成一個方框，跨自動折行的分成兩段，分段（跨邏輯行）不算一筆。開啟公告時捲到第一筆（捲到內容區上方約三分之一處），之後換筆時只在那一筆不在畫面內才捲。
- **狀態字**：搜尋中內文頂部多一列搜尋列：左邊「搜尋：關鍵字」＋「本篇第 N 筆，共 M 筆」（本篇沒有命中時「本篇沒有符合的內容」），右邊是上一筆、下一筆、清除搜尋。筆數狀態先留位，關鍵字太長時截關鍵字。側欄標頭改寫符合幾則。
- **鍵盤**：Enter 下一筆，走到本篇最後一筆就開目錄順序的下一份命中公告，最後一份之後回到第一份；Shift+Enter 反向。Esc 清空搜尋並離開輸入框（引擎會吃掉這一鍵，不會開暫停選單）。輸入框聚焦時遊戲按鍵全部停用，所以面板隱藏、收合或側欄收起時一律放開鍵盤；滑鼠點任何地方也會離開輸入框。
- **沒有任何命中**：文件樹藏起來，側欄改寫「找不到符合「關鍵字」的公告。按 Esc 或搜尋框右側的清除鈕可清除搜尋。」，框架有斷行（rev≥16）就分行，沒有就截成一行。
- **輸入法**：中日文用輸入法確定送出的字會進輸入框；引擎沒有組字預覽，組字中的字不會顯示在框內。面板每幀比對輸入框文字，不依賴 `onTextChange`。手把的原版螢幕鍵盤只有拉丁字母。

### 1.6 導覽列、鍵盤與手把

- **導覽列**：`[‹] 第 i／n 則 [›]` 靠左，`[🔔 下一則未讀 (k)]` 靠右。順序就是目錄順序（跨分類）；搜尋中「上一則／下一則」只走有命中的公告。頭尾不繞：按鈕停用就是到頭了。位置字的欄寬照 `n／n` 留，翻頁時「下一則」不會左右跳；放不下就不顯示位置字。
- **下一則未讀**：從正在看的公告往後找（到底再從頭），開啟並標成已讀；沒有未讀時停用。它不看搜尋條件。這是「一則一則看完」的路，沒有一次全部標成已讀的功能（使用者裁定）。
- **鍵盤**（家族 UI 框架 `UI.Focus`，API rev≥16）：Tab 依序走目錄 → 導覽列 → 工具列（目錄、語言、設定、伺服器管理）→ 只看未讀，左右鍵在導覽列與工具列內換鈕。在目錄上，上下鍵移動游標、Enter 開啟公告或展開收合分類；Enter 按下其他按鈕；PgUp／PgDn 捲內文（焦點在目錄、導覽列、工具列時都一樣）。語言選單是原版右鍵選單：開啟時停在第一項，上下鍵移動、Enter 選取、Esc 只關選單。Esc 收起焦點框，不關面板、不開暫停選單。沒按 Tab 之前按鍵照常給遊戲。
- **手把**：開啟面板的當下直接接手，關閉時還給原本拿著手把的視窗；面板開著而手把沒有人接（別的視窗關掉後）時，面板每幀檢查並接回來，別的視窗拿著就不搶。面板收合時不接手，B 把手把還給角色，其他按鈕沒有作用。方向鍵移動游標（目錄第一列再按上到「只看未讀」，再上到工具列），A 開啟或按下按鈕，LB／RB 上一則／下一則，Y 下一則未讀，右搖桿捲內文，B 關閉面板。語言選單由選單接手手把，選完或關掉還給面板。接手時導覽列三顆按鈕換成 LB／RB／Y 的圖示。
- **做不到的事**：搜尋框與側欄標頭的全部展開／收合沒有放進焦點順序，只能用滑鼠；分割畫面只有第 1 位玩家的手把能操作面板。
- **框架缺席或版本太舊**：導覽列照樣有、只能用滑鼠點；鍵盤與手把的處理一個都不掛，其餘不變。

---

## 2. 浮窗（NBFloatButton）

- **尺寸**：40 × 40 px 正方形圖示鈕（比原生標題列鈕大一級，因為要獨立浮在畫面上被辨識，且要容納右上角紅點不擠壓圖示本體）。
- **外觀**：沿用面板同款鉻件語彙——`NBSkin.fill(0,0,w,h, BG_PANEL)` 底 + hover 疊 `TAB_HOVER_FILL` + `NBSkin.border(0,0,w,h, BORDER)` 邊框（四角 r=6，與面板同一組 `nb_round_*` 貼圖；維持四角圓的方鈕、不做正圓——正圓要另一組 r=20 貼圖，與面板語彙也不一致），中央疊一張 MOD 自帶的單色圖示貼圖（建議「公告板/圖釘」剪影，白色單色，`drawTextureScaled` 上色即可換色，不必做多套材質）。若暫無自製圖示，退而求其次用 `drawTextCentre("!", ...)`（`UIFont.Medium`，置中）純文字圖示頂上，之後再補真圖示，不阻塞開發。
- **紅點**：位置與規格同 1.3（`NBSkin.dot`，圓點＋光暈），釘在按鈕右上角外緣。只要任一公告未讀即顯示，不顯示數字徽章。
- **拖曳手感**：完全比照 `ISCollapsableWindow` 的拖動實作（ISCollapsableWindow.lua:206-280）——`onMouseDown` 記錄 `downX/downY`、設 `self.moving=true`、`bringToTop()`；`onMouseMove` 期間依 `dx,dy` 更新 `setX/setY`；`onMouseUp` 清 `moving`。點擊（mouseDown 後未發生 `onMouseMove` 就 mouseUp）視為「開/關面板」；一旦收到 `onMouseMove` 事件即判定為拖曳，不觸發開面板——避免拖曳結束時誤觸開面板。
- **位置持久化**：`ISLayoutManager.RegisterWindow`（沿用原生視窗位置記憶機制，同面板 1.4 出處），重開遊戲後浮窗停在玩家上次拖放的位置；預設初始位置建議螢幕右側中段（`getScreenWidth()-56, getScreenHeight()/2-20`），避開常見的右下角物欄與右上角血條/moodle 堆疊。

---

## 3. Toast

- **位置**：畫面右上角，`x = getScreenWidth() - width - 16`，`y = 60`（預留 60px 避開伺服器 MOTD/FPS 顯示等頂部覆蓋物），多則 Toast 由上而下堆疊，每則間距 8px；同時最多顯示 3 則，超出排入佇列依序播放（避免刷屏）。選右上角是因為 PZ 預設 HUD 熱區集中在左下（聊天）、下中（快捷欄）、右下（物欄常見停靠位）——右上是原生留白最大、最不易與其他浮動視窗重疊的角落。
- **尺寸**：寬 300 px（依文字自適應，上限 300，內文超長時截斷加「…」，避免無界長寬）；高依單/雙行文字自動：`titleLine(NewSmall) + bodyLine(NewSmall) + 上下 padding 各 8px`，約 48-64 px。
- **配色**：背景 `NBSkin.fill(0,0,w,h, TOAST_BG, false, alpha)`、邊框 `NBSkin.border(0,0,w,h, TOAST_BORDER, false, alpha)`（四角 r=6，`nb_round_*`；`TOAST_BORDER`=`ACCENT_AMBER` 略降 a），alpha 乘上動畫值；文字白 `TITLE_TEXT`；小圖示（可選）用同款公告板剪影，8px 內邊距。動畫期間 `setX/setY` 是小數，`NBSkin` 內部先 `math.floor` 絕對座標再交給 `NinePatchTexture.render`（它不 floor，GL_NEAREST 遇半像素會在邊上抖 1px）。
- **進出場動畫**：
  - **進場**：250ms，`x` 從 `screenWidth+width`（畫面外）滑入到目標 `x`，同時 alpha `0→1`；用簡單線性/緩出插值即可（`UIManager.getMillisSinceLastRender()` 累加計時，同 `ISTabPanel` 淡入淡出的計時手法，ISTabPanel.lua:134-146，或直接用引擎既有的 `UITransition`，`ISTabPanel.lua:490` 已示範 `UITransition.new()` 的用法，可直接複用做 alpha 補間，不必手刻緩動函式）。
  - **停留**：3000ms 原樣顯示（沿用 ralplan 定案「自製 3 秒淡出 toast」）。
  - **退場**：400ms，alpha `1→0` 同時 `y` 向上位移 -10px 做輕微上浮消失感；結束後 `removeFromUIManager()` 並讓佇列遞補下一則。
  - 總時長：250 + 3000 + 400 = 3650ms／則。
- **觸發時機**：在線更新推播抵達（manifest 帶來新 hash）→ 依 PopupMode 決策（見 4）若未直接彈窗，則降級為 Toast＋浮窗紅點；SP 遊戲中改檔同理。文案模板 `IGUI_MinidoracatNB_ToastNewContent` 的 `%1` 是公告標題，禁裸 `%`。
- **提示音與語音**：跳 Toast 時以 `getSoundManager():playUISound` 播放玩家選定的通知音；預設是「自動」語音（跟隨遊戲語系，聲音預設 Stacy），明選原提示音才播 `MinidoracatNBNotify`。語音音效名＝語系底名（`MinidoracatNBVoiceCH`／`EN`／`JP`）＋聲音後綴（`Stacy`／`Yui`；經典無後綴），聲音取自 ModOptions `voice_actor`。全部位於 `42/media/sound/`，走 `GameSounds` 的 non-bank fallback（`GameSounds.java:95-137`），不需要 FMOD bank。自動模式直接讀遊戲 `Translator`，不讀公告內容語系；CN 共用 CH，其他未支援語系使用 EN。資產替換與語系／聲音選擇見 `ADMIN_GUIDE.md` 的「換掉提示音」及「玩家自己的音效設定」。
- **音量**：玩家在「選項 → MODS」的滑桿（`PZAPI.ModOptions`，`NBOptions.lua`）決定，0 = 靜音；實作是拿 `playUISound` 回傳的 instance ref 呼叫 `getUIEmitter():setVolume(ref, 0..1)`（`SoundManager.java:201,875-880`、`FMODSoundEmitter.java:284-298`，`FileSound.tick` 每幀套用 `:1242`）。沙盒 `NotifySound` 是服主端總開關，與玩家設定是 AND 關係。**一批一聲不是一則一聲**——首次同步逾時那條路徑會一次帶出所有未讀，逐則播就是連續叭好幾聲；換語系的第一份快照本來就靜音（hash 全變不算新內容），因此也不響。服主可用沙盒選項 `NotifySound` 關閉；沒有 Toast 可跳時（全部已讀）不會有聲音。

---

## 4. 未讀／彈窗決策的視覺呈現

沿用 ralplan「未讀／彈窗決策」邏輯（`always`/`unread`/`never` 三模式 + 10 秒有界等待降級），本節只定視覺：
- **`always`**：內容就緒即直接開面板，開啟時預設選中第一份未讀公告（若多份未讀，依檔名排序取第一份）。
- **`unread`**：有未讀才自動開面板；無未讀則僅浮窗保持無紅點的常態圖示，不做任何提示。
- **`never`**：不自動開面板，僅浮窗紅點反映未讀；Toast 仍會在「在線更新」時彈出（Toast 屬通知層級，不受 PopupMode 影響 popup 開關，但**進場即有內容**的情境下 `never` 模式也不彈 Toast，只點紅點——因為那不是「更新」而是「初始同步」，避免每次進場都跳通知）。
- **有界等待降級（10s）**：面板本身不彈，但玩家若在等待中手動開了面板，內容區顯示「同步中…」置中灰字（`PLACEHOLDER_TEXT`，`UIFont.NewSmall`），可選用 `UITransition` 做 alpha 0.4↔1.0 的緩慢脈動暗示載入中（同 3 節的 UITransition 復用，不需新元件）；10 秒後若內容抵達，直接刷新面板內容並照常規則決定是否彈 Toast。

---

## 5. 字型選用（PZ 內建字型常數，皆為既有 `UIFont` 列舉值，不引入外部字型）

| 用途 | UIFont | 依據 |
|---|---|---|
| 面板標題列 | `UIFont.Small` | `ISCollapsableWindow:new` 預設 `titleFont`（ISCollapsableWindow.lua:398） |
| 文件樹分類／公告文字 | `UIFont.Small` | `ISScrollingListBox:setFont("Small", 3)`，列高由字高＋上下 padding 決定 |
| 側欄搜尋框 | `UIFont.Small` | 原生 `ISTextEntryBox` 預設字型，與文件樹同字級 |
| 搜尋狀態字、無結果說明 | `UIFont.NewSmall` | 與占位提示同級，屬說明文字 |
| 內文本文（MDParser 一般段落／`<TEXT>`） | `UIFont.NewSmall` | `ISRichTextPanel` 預設 `defaultFont = UIFont.NewSmall`（ISRichTextPanel.lua:769），MD→RichText 映射沿用引擎原生行為，不覆寫 |
| `# ` 一級標題（`<H1>`） | `UIFont.Large` | `ISRichTextPanel:processCommand` H1 指令固定映射（ISRichTextPanel.lua:35），已由 RichText 原生決定，非本 MOD 可調 |
| `## ` 二級標題（`<H2>`） | `UIFont.Medium` | 同上 H2 指令（:44） |
| 工具列、側欄標頭與導覽列按鈕 | `UIFont.NewSmall` | 對照 `SurvivalGuide.closeButton:setFont(UIFont.NewSmall)`（SurvivalGuide.lua:88）；框架按鈕與原生退路同一字級 |
| Toast 標題/內文 | `UIFont.NewSmall` | 精簡通知，與面板本文字級一致，降低視覺跳動感 |
| 浮窗退回文字圖示（無自製貼圖時的 `!`） | `UIFont.Medium` | 40px 方鈕置中單字需要比 Small 稍大才不會太小氣 |
| 錯誤/占位提示文字 | `UIFont.NewSmall` | 與內文同級，不因為是「提示」就特別放大搶戲 |

不使用任何非 PZ 內建的自訂字型檔——PZ 的 `UIFont` 是引擎編譯期綁定的點陣/向量字型集合，MOD 端無法動態載入新字型（會是「發明引擎做不到的效果」），故本節全表皆為既有列舉值直接指定。

---

## 6. 各狀態視覺示意

### 6.1 文件樹：分類與未讀

有圖示（框架 rev>=2 且資產在）：
```
▾ 📁 一般公告 ●      展開分類；任一子公告未讀時顯示紅點
     📄 歡迎公告      已讀公告
     📄 八月更新 ●    未讀公告
▸ 📁 伺服器規則       收合分類
```

圖示畫不出來時的退回（框架舊／資產缺）——只換記號欄，文字不留空格：
```
- 一般公告 ●        展開分類；任一子公告未讀時顯示紅點
   歡迎公告          已讀公告
   八月更新 ●        未讀公告
+ 伺服器規則         收合分類
```

### 6.2 錯誤占位頁（parse/render pcall 失敗，ralplan「壞 md／服主誤寫」風險項）
- 內文頂部一塊橫幅（`drawErrorBanner`）：`ERROR_BG` 底、`ERROR_TEXT` 外框，三行字——警告圖示＋標題（`ParseError`「無法顯示這則公告。」）、哪一個檔（`ParseErrorFile`「檔案：%1」）、接下來能做什麼（`ParseErrorHint`「其他公告不受影響，請通知伺服器管理員。」）。服主拿到截圖就知道要修哪一份；每行截在橫幅寬度內，標題另扣警告圖示的寬。
- 語氣定調：**不責怪玩家、明確指向服主**，因為錯誤源頭必定是公告檔本身，不是玩家操作。
- 該公告列本身**不**額外標記紅色（避免與未讀紅點的紅撞色混淆語意），錯誤只在內容區呈現。

### 6.3 缺圖占位（`![alt](path)` 的 `getTexture` 為 nil）
- 原圖片位置改印純文字 `[alt文字]`，色 `PLACEHOLDER_TEXT`（中性灰，非錯誤紅），與周圍本文字級相同（`UIFont.NewSmall`），不加框、不加背景色塊——刻意做得「安靜」，因為缺圖是常見的服主疏漏（漏塞圖檔），不是需要玩家警覺的異常，跟 6.2 的錯誤語氣區隔開。
- 若 `alt` 為空字串，退回顯示 `[圖片]`（`IGUI_MinidoracatNB_ImagePlaceholder`），避免留白到看不出這裡本該有內容。

### 6.4 同步中（有界等待內手動開面板）
```
        （內容區置中）
        同步中…
```
- 灰字 `PLACEHOLDER_TEXT`、`UIFont.NewSmall`，可選 alpha 脈動（見第 4 節），10 秒等待上限一到即被真實內容或「錯誤/空」狀態取代，不會無限轉圈。

### 6.5 浮窗：一般 vs 有未讀
```
一般：  ╭────╮
        │ 🏳 │      BG_PANEL + BORDER（四角 r=6）+ 白色圖示
        ╰────╯

有未讀：╭────╮●
        │ 🏳 │      同上 + 右上弧上 8x8 UNREAD_DOT 圓點（黑色光暈）
        ╰────╯
```

### 6.6 搜尋沒有結果
```
🔍[ safezone      ×]
符合 0 則                    [+] [-]
找不到符合「safezone」的公告。按 Esc 或
搜尋框右側的清除鈕可清除搜尋。
```
- 文件樹藏起來，側欄底色一路畫到底，說明文字寫在文件樹原本的位置（`TAB_TEXT_UNSELECTED`、`UIFont.NewSmall`）。

---

## 落地檢查清單（供 Step 4 實作對照）
- [ ] 全部顏色數值取自本文件第 0 節 token（程式碼裡＝`NBSkin.COLORS`），禁止面板/浮窗/Toast 內散落魔法數字色碼。
- [ ] 文件樹、紅點、Toast 均只用既有 ISUI／NBSkin 繪製能力；文件樹基於原生 `ISScrollingListBox`，不自建第二套捲動或命中模型。
- [ ] 任一貼圖載入失敗（或引擎沒有 `NinePatchTexture`）必退回 `drawRect`／`drawRectBorder` 路徑，面板照樣進得去；`scripts/test_nbpanel.lua` 在沒有 `NinePatchTexture` 的 harness 裡仍全綠，並用 stub 驗有貼圖／壞貼圖兩種環境。
- [ ] 圖示（框架 `Icons`，API v1 rev>=2）一律以回傳值判斷：`get` 回 nil 就不掛 `iconTexture`、`draw` 回 false 就退回 ASCII 記號與純文字寬。舊框架、能力關閉、貼圖缺任一種情況下，面板的每一段文字與每一顆按鈕都要照樣可讀可按；`scripts/test_nbpanel.lua` 的 I0／I1／I2 三段就是這條紅線。
- [ ] 面板的關閉/釘選/收合鈕、縮放把手、位置記憶 100% 沿用 `ISCollapsableWindowJoypad` 原生行為；`prerender`／`render` 整段覆寫但版面數字（`titleBarHeight`／`resizeWidgetHeight`／richText rect／stencil）一個都不動。
- [ ] H1/H2/本文字級與顏色完全交給 `ISRichTextPanel` 原生指令映射，MDParser 只負責產出對應 tag，不在 UI 層覆寫字級/顏色。
- [ ] 伺服器管理鈕僅在 client 端判定 admin 時才 `addChild`；server 端 `reload` 與 `examples` 指令仍照網路協定表重新驗證 access level。`examples` 帶 `lang`，client 與 server 都只接受精確的 `CH`／`EN`（其他值零寫入、零冷卻消耗、節流 log、回 `failed`），另有 per-admin 10 秒冷卻與 `examplesResult` 回覆（`success`／`failed`／`cooldown`／`forbidden`），四種都要有面板提示。`success` 帶固定檔數 5 且伺服器已刷新快照——**玩家端畫面會跟著更新**（新公告、通知、未讀紅點），所以提示文案不能再說「畫面不會有變化」。
- [ ] 搜尋框聚焦時遊戲按鍵全部停用：面板隱藏、收合、側欄收起都要放開鍵盤；Esc 由面板自己處理（引擎只轉給輸入框的 `onOtherKey`）。命中標示畫在 richText 的字下面、不改 RichText 字串。
