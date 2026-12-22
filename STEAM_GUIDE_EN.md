<!-- 指南網址：https://steamcommunity.com/sharedfiles/filedetails/?id=3817843667 -->
<!-- Steam guide source (English): the full reference for this mod; the Workshop description only summarizes. Format and sync: pz-family-docs/release.md「完整說明：Steam 指南」 -->
<!-- 標題：📖 Notice Board Mod Guide: Server Owner Manual & Markdown -->
<!-- 摘要：Illustrated guide to the Minidoracat Notice Board mod: where notices live, file names and languages, categories, supported Markdown and images, search, notification sound and voice, admin tools and sandbox options. -->
=== 🚀 Quick start
[b]繁體中文版：[/b][url=https://steamcommunity.com/sharedfiles/filedetails/?id=3817843626]公告板 MOD 完整說明[/url]

The mod on Steam Workshop:
https://steamcommunity.com/sharedfiles/filedetails/?id=3789836823
[list]
[*] [b]Requires[/b]: Build 42.23.0+ (does not load on 42.22) and [url=https://steamcommunity.com/sharedfiles/filedetails/?id=3789836701]Minidoracat UI Library[/url].
[*] [b]Multiplayer[/b]: the server must enable this mod.
[/list]
{{img:notify-open-en.gif}}
[i]What players see: a new-notice alert in the top right, Insert to open the board, then "Next unread" to go through unread notices.[/i]
[olist]
[*] [b]Start once[/b]: enable the mod and start the server (or a singleplayer game) once. If there are no notices yet, EN and CH starter examples are created.
[*] [b]Write notices[/b]: in the notice folder (see "Where notices live"), add your own .md or .txt file to the EN folder, e.g. 20_news.md, and every player gets it. EN is the default notice language. If you edit the examples instead, change the file in both EN and CH.
[*] [b]Save[/b]: the server checks for changes every 60 seconds by default, then sends them to online players. In multiplayer, an admin can select Server admin → Reload to check right away; in singleplayer, wait for the automatic check.
[*] [b]Players open the board[/b]: click the speaker icon or press Insert. The number on the icon shows how many notices are unread.
[/olist]
=== 🧰 Where notices live
Use the server's Zomboid data directory (or -cachedir). For co-op or singleplayer, use the host's directory. Editing notices needs no Workshop update.
[list]
[*] [b]Notice folder[/b]: mod_storage/minidoracatnoticeboardfor42/NoticeBoard/
[*] [b]Old 42.22 folder[/b]: Lua/NoticeBoard/. Once it has been copied it is no longer read, so changes there have no effect.
[/list]
[b]Upgrading[/b]: nothing to move by hand. When the server starts, notices, images and categories missing from the new folder are copied over. The old folder is never changed.
[list]
[*] [b]Files in both folders[/b]: the new folder's copy is used. Their names are in _upgrade/both-folders.txt in the new folder; to use an old one, copy it over.
[*] [b]Unfinished copies don't stop notices[/b]: if the disk is full, for example, the next start continues. The server log says why.
[*] [b]Which folder to edit[/b]: admins can check the top of the Server admin window.
[*] [b]Keep storage.ini[/b]: without it, the next start copies the old notices again.
[/list]
[h3]Language folders[/h3]
{{img:folders.gif}}
[i]Inside NoticeBoard: one folder per language, with category folders and notice files in it.[/i]
[list]
[*] [b]Folder names[/b]: use the PZ language code (uppercase), e.g. EN, CH (Traditional Chinese), CN (Simplified), JP. The sandbox "Default notice language" dropdown lists them all.
[*] [b]Shown automatically[/b]: languages with notices appear in the players' Language menu.
[*] [b]Always use a language folder[/b]: notices placed directly in NoticeBoard/ are not read.
[/list]
[h3]File names and order[/h3]
[list]
[*] [b]Format[/b]: .md or .txt, e.g. 10_welcome.md. We recommend only English letters, digits, _ and - in the name. Max 128 characters including the extension.
[*] [b]Order[/b]: sorted by the number at the start of the name. The number is optional; files without one come last. Leave gaps (10_, 20_, 30_) for later inserts.
[*] [b]Sidebar name[/b]: the first "# heading", or the file name if none. Hover a cut-off name to see it in full.
[*] [b]The file name is the notice ID[/b]: use the same name (with extension) in every language. Renaming makes it a new notice and notifies players again.
[*] [b]Limits[/b]: 200 KB per file; 200 notices and 512 KB per language. Past that, the highest prefixes are dropped.
[/list]
=== 🧰 Languages and categories
{{img:language.gif}}
[i]The same notice: English players see English, Chinese players see Chinese.[/i]
[h3]Which notices each player sees[/h3]
[list]
[*] [b]Shared baseline[/b]: the sandbox "Default notice language" folder (default EN), shown to every language, so one version is enough.
[*] [b]Translations replace it[/b]: a same-named file in the player's language folder is shown instead; untranslated notices fall back to the baseline.
[*] [b]One language only[/b]: add .only to the name, e.g. EN/20_notice.only.txt. Marked files are never used as baseline.
[*] [b]Switching[/b]: players can follow the game language or pick one in the panel's Language menu:
[/list]
{{img:02-language-menu.jpg}}
[h3]Categories (optional)[/h3]
[list]
[*] [b]Declare[/b]: in NoticeBoard/categories.txt, one label per line: key|language|name, e.g. 10_news|EN|News.
[*] [b]Create the folders yourself[/b]: the file only declares; create NoticeBoard/<LANG>/<key>/ yourself. Undeclared folders are not read.
[*] [b]Keys[/b]: must start with an English letter or digit; _ and - are allowed after that. Max 48 characters. The number at the start sets the sidebar order. Max 32 categories.
[*] [b]General[/b]: notices placed directly in a language folder go under "General".
[*] [b]Unique names[/b]: file names must be unique across a language's categories.
[/list]
=== 🧰 Supported Markdown
{{img:05-markdown-headings-en.jpg}}
The game's text panel has no bold or italic fonts, so some styles become colors. Anything not listed shows as plain text; for what isn't supported, see "Known limitations".
[h3]Blocks[/h3]
[table]
[tr][th]Syntax[/th][th]Result[/th][/tr]
[tr][td]# heading[/td][td]Large, white, centered[/td][/tr]
[tr][td]##[/td][td]Medium, light gray[/td][/tr]
[tr][td]###[/td][td]Same size, cyan[/td][/tr]
[tr][td]#### to ######[/td][td]Body size, each dimmer[/td][/tr]
[tr][td]Paragraphs[/td][td]Blank line between; a single line break joins the paragraph. Force a break with two trailing spaces or a trailing \ (backslash)[/td][/tr]
[tr][td]Lists: - * +[/td][td]Bullets; 1. auto-numbered; indent 2+ spaces to nest, up to 4 levels[/td][/tr]
[tr][td]Quotes: >[/td][td]Gray and indented, up to 4 levels[/td][/tr]
[tr][td]Rule: --- / *** / ___ on its own line[/td][td]A horizontal rule[/td][/tr]
[tr][td]Code block: fence with ```[/td][td]Light blue, not parsed[/td][/tr]
[/table]
{{img:06-markdown-inline-and-images-en.jpg}}
[h3]Inline[/h3]
[table]
[tr][th]Syntax[/th][th]Result[/th][/tr]
[tr][td]**bold** / __bold__[/td][td][b]Amber[/b] text[/td][/tr]
[tr][td]*italic* / _italic_[/td][td][b]Green[/b] text; bold italic shows green[/td][/tr]
[tr][td]`inline code`[/td][td][b]Pink[/b] text, backticks kept[/td][/tr]
[tr][td]~~strike~~[/td][td]Markers removed, text shown normally[/td][/tr]
[tr][td][text](https://url) or <https://url>[/td][td]Blue link; clicking copies it, and official PZ and Steam Community links also try to open. Bare URLs aren't linked[/td][/tr]
[tr][td]![caption](images/news.png)[/td][td]Image, optional " =WxH"; see "Images"[/td][/tr]
[/table]
=== 🧰 Images
[list]
[*] [b]Where[/b]: put PNGs in NoticeBoard/images/ (shared by all languages) and write ![caption](images/news.png).
[*] [b]Synced for you[/b]: the server sends them to players: no texture-pack mod, nothing extra to subscribe to. Added and deleted images are handled at the next check; replacing an image under the same name may take a few more checks.
[*] [b]Format[/b]: PNG only. Names must start with an English letter or digit and use only English letters, digits, _ and -. Max 64 characters including .png.
[*] [b]Size[/b]: ![caption](images/a.png =600x200), or =600x / =x200 to keep the aspect ratio. A space before "=" is required; a malformed size shows the line as raw text.
[*] [b]Width[/b]: images wider than the reading area scale down to fit. Resize large images first to save bandwidth.
[/list]
[h3]Limits[/h3]
[table]
[tr][th]Limit[/th][th]Default[/th][th]Sandbox max[/th][/tr]
[tr][td]Per image[/td][td]512 KB[/td][td]4096 KB[/td][/tr]
[tr][td]Images[/td][td]20[/td][td]200[/td][/tr]
[tr][td]Total[/td][td]4 MB[/td][td]16384 KB[/td][/tr]
[/table]
Players download it all on first join (16 MB ≈ 3 min in the background).
=== 🧰 Searching notices
{{img:search-en.gif}}
[i]Type a keyword at the top of the sidebar and only notices with a match stay listed. Press Enter to jump to the match.[/i]
[list]
[*] [b]Enter / Shift+Enter[/b]: next / previous match. After the last match in a notice it moves on to the next notice; going back from the first match wraps to the last match in the last matching notice.
[*] [b]Works with the sidebar closed[/b]: the bar above the notice moves between matches or clears the search.
[*] [b]End the search[/b]: press Esc or the clear button in the search box; the list goes back to how you had it expanded.
[*] [b]What counts[/b]: every notice in the current notice language, but only text you can see; link addresses, image paths and Markdown symbols are ignored. Case and extra spaces don't matter.
[*] [b]Typing doesn't mark as read[/b]: it never switches the open notice or marks anything as read.
[/list]
=== 🧰 Lots of notices
{{img:unread-en.gif}}
[i]Click "Unread: N" to list only unread notices. Click it again to show them all.[/i]
[list]
[*] [b]Read notices stay for now[/b]: notices you read stay on the unread list until you reopen the board. A search takes precedence over this filter.
[*] [b]Next unread[/b]: jumps to the next notice you haven't read and opens its category if needed. There is no "mark all as read"; players read them one by one.
[*] [b]Previous / next[/b]: the arrows below the notice move through the list in order.
[*] [b]Updates while reading[/b]: the board keeps your place and marks the new version unread. Choose "Read from the top", switch away and back, or reopen the board to see the start and mark it read.
[*] [b]Collapsed categories are remembered[/b]: a category a player collapses stays collapsed next time they play.
[*] [b]Keyboard[/b]: Tab moves through the list, the navigation buttons below the notice, the top toolbar and the unread filter. Use the arrow keys to move, Enter to select, PgUp / PgDn to scroll and Esc to hide the focus frame.
[*] [b]Controller[/b]: D-pad and A pick a notice, LB / RB previous / next, Y next unread, right stick scrolls, B closes.
[/list]
[h3]Organizing many notices (server owners)[/h3]
[list]
[*] [b]Start headings with a date[/b]: e.g. "# 2026/11/08 Weekend supply run" shows as "Weekend supply run" with 11/08 on the right. Write year, month, day, then one normal space and the title; / or - or . all work as separators. Headings without a date show as written.
[*] [b]Newest on top[/b]: the list is sorted by the number at the start of the file name, not by date. Give new notices smaller numbers, e.g. 900_ first, then 890_, 880_.
[*] [b]Move old notices to an archive category[/b]: add a last category in categories.txt and move expired notices there. Keep the file names so read notices stay read.
[/list]
=== 🧰 Board button & shortcut
[list]
[*] [b]Where it is[/b]: the speaker icon in the family toolbar, or a draggable floating speaker button when there is no toolbar (for example, the UI Library hasn't been updated yet).
[*] [b]Hide it[/b]: in the notice board settings under Options → MODS, untick "Show Server Notice Board button" and press Apply; it takes effect at once. Tick it again to get the button back.
[*] [b]While hidden[/b]: new notices don't bring the button back, and the board still pops up following the server's popup mode.
[*] [b]Shortcut[/b]: press Insert to open or close the board (it also works while the button is shown).
[*] [b]Change the key[/b]: Options → Key Bindings, "Minidoracat Notice Board", "Toggle notice board".
[/list]
=== 🧰 Notification sound & voice
{{img:01-settings-en.jpg}}
New or updated notices play one sound per batch. Open Settings on the toolbar to turn the sound on or off, choose a voice and adjust the volume. Each player has their own settings.
[list]
[*] [b]Voice menu[/b]: Auto (default; matches a Chinese or Japanese game, else English), Chinese, English, Japanese or "Original sound (no voice)". Traditional and Simplified Chinese share the Chinese voice. This only picks the voice language; the language of the notice text is picked in the Language menu.
[*] [b]Voice actor[/b]: Stacy (sweet, default), Yui (gentle) or Classic (original voice). All three speak Chinese, English and Japanese.
[*] [b]Volume[/b]: adjust the slider to hear a preview. Volume and the sound switch are shared with Options → MODS. If the slider is disabled, the window explains why.
[*] [b]Off for the whole server[/b]: turn off the sandbox option "Play a sound for new notices".
[/list]
[h3]Server voice pack (optional, for server owners)[/h3]
[list]
[*] [b]What it is[/b]: to play your own recorded line for new notices, make a small MOD that only holds the audio file, upload it to the Workshop and add it to the server's Mods= and WorkshopItems=.
[*] [b]Who hears it[/b]: players whose voice setting is Auto hear that line, and the menu shows "Auto (server voice)".
[*] [b]Template download[/b]: [url=https://github.com/Minidoracat/MinidoracatNoticeBoardFor42/releases/latest/download/NoticeBoardVoicePackExample.zip]voice pack template (zip file)[/url], then follow the README.txt inside (four languages).
[*] [b]Before uploading[/b]: give the pack its own id.
[/list]
=== ⚙️ Admin tools
{{img:02-server-admin-en.jpg}}
Open Server admin on the toolbar. Only players with the admin access level on a multiplayer server see this button, and the server checks permissions again.
[list]
[*] [b]Reload[/b]: re-reads and pushes all notices and images now, the fastest way for urgent notices. Wait 10 seconds between presses; a press that comes too soon is ignored. The polling interval can also go down to 10s.
[*] [b]Rebuild examples[/b]: pick Traditional Chinese or English and click Rebuild examples to review the file list. Only Overwrite and rebuild writes the files and sends the notices immediately. Cancel or Esc leaves the files untouched.
[*] [b]What it writes[/b]: 5 fixed files (root README.txt and categories.txt, plus 3 notices in that language); other notices, the other language and images/ are untouched.
[*] [b]Warning[/b]: the root categories.txt is replaced (only 10_news and 20_rules remain) and edits to those 5 files are reverted; back up first.
[/list]
=== ⚙️ Sandbox options and defaults
{{img:04-sandbox-options.jpg}}
The sandbox options are on the "Minidoracat Notice Board" page.
[table]
[tr][th]Option[/th][th]Default[/th][th]Notes[/th][/tr]
[tr][td]Automatic popup mode[/td][td]Unread notices only[/td][td]Also: Always, Never. Players can still open the board themselves[/td][/tr]
[tr][td]Notice polling interval[/td][td]60s[/td][td]10–3600[/td][/tr]
[tr][td]Default notice language[/td][td]EN[/td][td]The baseline language. After changing it, restart the server (or reopen your singleplayer save); Reload does not apply it[/td][/tr]
[tr][td]Play a sound for new notices[/td][td]On[/td][td]Server-wide switch for the notice sound and voice[/td][/tr]
[tr][td]Max image size (KB)[/td][td]512[/td][td]Up to 4096[/td][/tr]
[tr][td]Max number of images[/td][td]20[/td][td]Up to 200[/td][/tr]
[tr][td]Max total image size (KB)[/td][td]4096[/td][td]Up to 16384[/td][/tr]
[/table]
=== ⚠️ Known limitations
{{img:07-richtext-and-emoji-limitations-en.jpg}}
[list]
[*] [b]No font fallback[/b]: text uses the font of the player's game language. The English font lacks Chinese and Japanese, the Chinese font lacks kana; missing characters show as ? or blanks.
[*] [b]Tables are not supported[/b]: use lists or code blocks.
[*] [b]No emoji[/b]: game fonts have none (shown as ? or nothing). Don't rely on emoji; use a PNG for pictures.
[*] [b]Overwriting an image[/b]: a new file with the exact same size isn't detected. Rename it and update the path in the notice, or have a multiplayer admin press Reload.
[/list]
=== ❓ FAQ
[h3]Can the board pop up automatically when players join?[/h3]
[list]
[*] Yes. Set the sandbox option "Minidoracat Notice Board → Automatic popup mode" to "Always". By default it only pops up when there are unread notices.
[/list]
[h3]The notice board button is gone?[/h3]
[list]
[*] It was probably hidden: tick "Show Server Notice Board button" under Options → MODS to bring it back, or just press Insert.
[/list]
[h3]Why do bold and italic turn into colors?[/h3]
[list]
[*] The game's text panel has no bold or italic fonts, so colors are used instead (see "Supported Markdown").
[/list]
[h3]I edited a notice but players don't see it?[/h3]
[list]
[*] The server checks every 60 seconds by default, so give it a moment. A multiplayer admin can press Reload to check right away.
[*] Notices belong in an uppercase language folder (e.g. EN) or in a declared category folder inside it. notice root= in the server log shows which folder is being read.
[*] Edited only EN/10_welcome.txt? Players using Traditional Chinese still see CH/10_welcome.txt, so change both files.
[*] Changed the sandbox "Default notice language"? Restart the server, or reopen your singleplayer save.
[*] Server log lines tagged [MinidoracatNoticeBoardFor42] say why a file was skipped.
[/list]
[h3]Images show only a [caption] placeholder?[/h3]
[list]
[*] It's still syncing right after you add an image or join.
[*] If it never appears, check it's a PNG with a valid name, the path is right and the limits aren't exceeded.
[/list]
=== 💬 Feedback
[list]
[*] [b][url=https://github.com/Minidoracat/MinidoracatNoticeBoardFor42/issues]GitHub Issues[/url][/b]: please include (remove private server details)
[list]
[*] game and mod versions
[*] SP or MP
[*] the problem notice text
[*] log lines
[/list]
[*] [b][url=https://discord.gg/Gur2V67]Discord[/url][/b]
[/list]
