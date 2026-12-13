# Minidoracat Notice Board

遊戲內公告欄，直接編輯 Markdown 檔案即可更新（依伺服器輪詢間隔生效），多份檔案以可收合文件樹瀏覽，並支援自訂分類與多語公告；玩家可跟隨遊戲語系或自行切換伺服器提供的語系

Project Zomboid Build 42 MOD。

## 截圖

### 繁體中文

| | |
|---|---|
| ![Markdown 標題與段落](docs/screenshots/steam/zh/01-markdown-headings.jpg) | ![行內語法與公告圖片](docs/screenshots/steam/zh/02-markdown-inline-and-images.jpg) |
| ![PZ RichText 標記與 emoji 限制](docs/screenshots/steam/zh/03-richtext-and-emoji-limitations.jpg) | ![沙盒選項](docs/screenshots/steam/zh/04-sandbox-options-zh.jpg) |

### English

| | |
|---|---|
| ![Notice board document tree and admin tools](docs/screenshots/steam/en/01-panel-document-tree.jpg) | ![Language menu populated from server content](docs/screenshots/steam/en/02-language-menu.jpg) |
| ![Server NoticeBoard language folders](docs/screenshots/steam/en/03-server-language-folders.jpg) | ![Sandbox options](docs/screenshots/steam/en/04-sandbox-options.jpg) |
| ![Markdown headings and paragraphs](docs/screenshots/steam/en/05-markdown-headings-en.jpg) | ![Inline Markdown and notice images](docs/screenshots/steam/en/06-markdown-inline-and-images-en.jpg) |
| ![PZ RichText markup and emoji limitations](docs/screenshots/steam/en/07-richtext-and-emoji-limitations-en.jpg) | |

上面的圖就是上 Steam 的那批 JPG（`docs/screenshots/steam/{zh,en}/`，作品頁預覽圖與 Steam 指南共用，每張 ≤280KB），作品頁依英文→中文、檔名順序排列。

公告與玩家本機資料：42.22 在各自資料目錄的 `Lua/NoticeBoard/`，42.23 新建在 `mod_storage/minidoracatnoticeboardfor42/NoticeBoard/`。升級前先看 [服主管理指南](docs/ADMIN_GUIDE.md)，備份兩個目錄、整份核對後再切換。

## 功能

- **Markdown 公告**：公告內容以 Markdown 撰寫，遊戲內自動排版顯示。**引擎限制與取捨**：遊戲的文字面板只有換色與換字級兩種樣式、沒有粗體／斜體字型；要補真正的粗體得替換遊戲其他畫面在用的字型，或自帶粗體字型並自行排版——而且公告支援全部語系，字型得像遊戲本身一樣按語系各準備一套（中／日／韓／泰／西里爾……每種字級各一份，光中文就數十 MB），漏掉的語系會直接缺字。我們判斷不值得，所以粗體＝琥珀色、斜體＝綠色、行內程式碼＝粉色，刪除線只去記號、不支援表格（完整差異見 `docs/ADMIN_GUIDE.md`）
- **浮動圖標位置**：拖曳放開後立即保存，每種解析度各自記憶；重生與重新進入遊戲時還原，位置還原不會強制開啟已隱藏的圖標
- **近即時更新**：編輯公告檔案存檔後，遊戲內於伺服器輪詢間隔（`PollIntervalSeconds`，預設 60 秒；管理員可按面板「重新載入」立即刷新）內反映，不需重啟伺服器
- **多檔文件樹與自訂分類**：每份 `.md`/`.txt` 都是獨立公告（每語系上限 200 檔）；服主可用 `NoticeBoard/categories.txt` 宣告多語分類並把檔案放進對應目錄，玩家從側欄快速切換。側欄預設就是展開的，分類與公告各有圖示（缺前置 MOD 的圖示資產時自動退回文字記號，功能不受影響）。側欄工具列提供「全部展開」與「全部收合」按鈕，一鍵操作所有分類，不必逐個點擊；展開時若玩家曾明確收合側欄，會一併打開側欄；窄視窗強制收合仍優先保護內文寬度
- **公告搜尋**：側欄最上方的搜尋框一次搜尋這個語系的所有公告，大小寫不拘，目錄只留下有命中的公告；按 Enter 開啟命中的公告並捲到命中處，所有命中都標上底色，再按 Enter 跳到下一筆（到最後一筆後換下一份公告），Shift+Enter 往回，Esc 或清除鈕結束搜尋。只比對畫面上看得到的文字（連結網址、圖片路徑不算）；打字時不會換掉正在看的公告，也不會把公告標成已讀
- **公告很多時**：目錄上方的「未讀 N 則」可以按，切成只看未讀（列出按下當下的未讀公告，讀過的留在清單；搜尋時以搜尋結果為準），分類列的紅點旁邊顯示該分類的未讀數；內文下方有「上一則／下一則」與「下一則未讀」（逐則開啟並標已讀，刻意不做「全部標成已讀」，避免玩家跳過重要公告）。玩家收合的分類會記住（`NoticeBoard/settings.ini` 的 `collapsed=`）；標題用 `YYYY/MM/DD` 開頭時，目錄把月/日顯示在右邊；內文一行最多約 40 個全形字。可用鍵盤（Tab、方向鍵、Enter、PgUp／PgDn、Esc）與手把（LB／RB／Y／A／B、右搖桿）操作，工具列的目錄、語言、設定、伺服器管理和「只看未讀」也走得到，需要前置 MOD 的 API rev 16 以上。服主排法見 `docs/ADMIN_GUIDE.md`「公告很多時怎麼排」
- **自訂公告語系**：服主可用 PZ 支援的語系代碼建立 `NoticeBoard/<LANG>/`，想提供幾種就放幾種；有 `.md`/`.txt` 公告內容的語系會自動出現在工具列選單，玩家可選「自動（跟隨遊戲語系）」或手動切換
- **公告語音與試聽**：面板的「語音」圖示按鈕可切換中文、英文、日文或跟隨遊戲語系，與公告文字語系分開記憶；同一個選單可挑語音的聲音——Stacy（甜美，預設）、Yui（溫柔）或改版前的「經典」，三種都有中英日。預設跟隨遊戲語系播放 Stacy 語音，想要原本的提示音可選「原提示音（無語音）」。旁邊的音量滑桿顯示百分比，可拖曳或用滑鼠滾輪調整，放開滑桿、捲動滾輪或選擇語音時立即試聽。音量與聲音都和「選項 → MODS」共用，既有靜音設定同樣適用
- **伺服器語音包（服主選用）**：想讓新公告播自己伺服器錄的語音，照 [`PACKS/NoticeBoardVoicePackExample/`](PACKS/NoticeBoardVoicePackExample/) 的範本做一個只放音檔的小 MOD，上傳 Workshop 後加進伺服器的 `Mods=` 與 `WorkshopItems=`；語音設定是「自動」的玩家會改播這段語音，選單顯示「自動（使用伺服器語音）」。範本附中英日四語說明（`README.txt`）
- **公告可放圖片，自動同步給玩家**：把 PNG 放進伺服器的 `NoticeBoard/images/`，在公告裡用 Markdown 圖片語法引用即可；伺服器分批推送到玩家本機快取，**不需要另外做圖包 MOD、玩家也不必額外訂閱**。放新檔名的圖或原地覆蓋同名檔案都會自動偵測（比對檔案大小），下一輪輪詢生效
- **圖片尺寸與容量可控**：支援 `![alt](path =600x200)` 指定顯示尺寸（`=600x`／`=x200` 依原圖比例補另一邊）；張數（`MaxImageCount`）、單張大小（`MaxImageKB`）、總量（`MaxImageTotalKB`）皆為沙盒選項。玩家端快取以連線的伺服器位址分命名空間、總量 128 MB 上限、最久未使用者優先在背景淘汰，同步中斷會從缺的分塊接續而非整張重傳
- **一鍵重建範例公告（管理員限定）**：按面板上的「重建範例」並選 CH 或 EN，伺服器會把所選語系三則示範公告連同根層 `README.txt`、`categories.txt` 直接寫進正式公告目錄並立即刷新；符合語系可見規則的玩家不必等下一輪輪詢。每次固定覆寫這 5 個路徑，另一語系、其他公告與 `images/` 不動不刪。根層 `categories.txt` 會改成範例分類，選單已明示警告，按前請先備份

## 安裝

- Steam Workshop：https://steamcommunity.com/sharedfiles/filedetails/?id=3789836823
- **必要前置 MOD**：[Minidoracat UI Library](https://steamcommunity.com/sharedfiles/filedetails/?id=3789836701)（`require=MinidoracatUIFor42`；未訂閱時本 MOD 不會載入）
- 手動安裝：把 `MOD/MinidoracatNoticeBoardFor42/Contents/mods/MinidoracatNoticeBoardFor42` 複製到 `%USERPROFILE%\Zomboid\mods\` 並將資料夾改名為 `MinidoracatNoticeBoardFor42`

## 開發

- `link_workshop.bat`：手動同步、狀態檢查與歸檔卸載（實體副本）
- `PZ_Test.bat`：啟動前自動同步 MOD 與家族依賴；Steam／no-Steam／Debug／多開皆保留。資料邊界見 `../pz-family-docs/tools.md`

## 版本

版本號格式：`{PZ 版本}-{mod 版本}`（例 `42.20.2-0.1.0`），詳見 [CHANGELOG.md](CHANGELOG.md)。

## 授權

本專案採 [MIT License](LICENSE)（Copyright (c) 2026 Minidoracat），涵蓋作者持有權利的全部內容：`MOD/**/media/lua/` 下的 Lua、`scripts/` 下的 Python／PowerShell／Lua 測試、`docs/` 說明文件、翻譯 JSON、`mod.info`／`workshop.txt`／`sandbox-options.txt` 等設定檔，以及自製的封面、介面素材與音訊（`preview.png`、`42/poster.png`、`workshop/preview.gif`、`media/ui/NoticeBoard/*.png`、`media/sound/MinidoracatNBNotify.wav`、`media/sound/MinidoracatNBVoice{CH,EN,JP}{,Stacy,Yui}.wav`）。

提示音與中／英／日語音由作者確認使用自己的帳號生成並提供；作者就其持有的權利，一併以 MIT 授權。

下列素材含第三方權利，不在 MIT 授權範圍內：

- `docs/screenshots/**`：Project Zomboid 實際遊戲畫面截圖，畫面內容權利屬 The Indie Stone，僅作為本 MOD 的說明用途。

程式碼註解與文件中的 `*.java:行號` 是對 Project Zomboid 引擎行為的出處標註，本倉庫不含任何反編譯原始碼。

## 作者

Minidoracat — [Discord](https://discord.gg/Gur2V67) | [Twitch](https://www.twitch.tv/minidoracat)

### 發布到 Workshop

雙擊 `Publish_Workshop.bat`：先確認 Steam 用戶端已以作者帳號登入（未登入會喚起 Steam 並等你登入後重試），
再選擇更新 MOD 內容（含 `STEAM_CHANGELOG.md` 更新說明）／GIF 封面／簡介／全部；提交後回查 Steam，
任一不符即以非零碼結束。設定在 `scripts/workshop_publish.json`（Workshop ID、簡介語言槽來源、GIF 路徑）。

```
uv run --no-project python -B scripts/publish_workshop.py --mode all --yes       # 自動化／AI；或 content / preview / description
uv run --no-project python -B scripts/publish_workshop.py --mode all --dry-run   # 只檢查、顯示計畫
```

退出碼：`0` 成功／`2` 參數或取消／`3` 未登入、帳號不是擁有者／`4` 前置檢查失敗／`5` 提交失敗／`6` 已提交但回查不符。
網頁動態封面放 `MOD/<資料夾>/workshop/preview.gif`（不在 `Contents/`，不會下載給玩家）；遊戲內上傳器仍用 `preview.png`，
且每次會把網頁封面覆回靜態，需要動態封面時一律改用本工具發布。
