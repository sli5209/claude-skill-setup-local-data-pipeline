---
name: setup-local-data-pipeline
description: >
  Bootstraps a personal "scraper + database + web admin" project from zero on
  Windows 11: local Supabase (Postgres + Studio admin UI via Docker), Python
  with uv + Playwright + SQLAlchemy, GitHub private repo via gh CLI, and an
  authenticated-scraper scaffold using cookies/storage_state with an Edge
  persistent profile (bypasses Google OAuth bot detection). Use this skill
  whenever the user wants to scrape a login-required site (Substack, Vocus
  方格子, Medium, paid newsletters, research reports), build a personal
  Readwise / Pocket / read-later clone, set up a "閱讀後台" or "個人資料庫",
  or start any project combining Python crawler + Postgres + an admin UI
  that should run locally first and migrate to cloud later. Also use when
  troubleshooting Win11 dev-environment errors: Docker Desktop "Virtualization
  not detected" or "WSL needs updating", Playwright "spawn UNKNOWN" or
  "side-by-side configuration is incorrect", Smart App Control blocking
  unsigned Chromium, gh CLI not visible from Git Bash, or chromium
  channel=chrome failing to launch. Triggers should be generous — if the
  user mentions scraping behind a login, wants any admin/reader interface
  for data they collect, or starts a project touching Supabase / Playwright
  / Postgres locally, default to consulting this skill.
---

# Setup Local Data Pipeline(Win11 個人資料管道)

這 skill 在做什麼:幫使用者(預設非工程師,中文溝通)從零建立一個**本地跑、之後能上雲端**的資料管道專案 — 爬蟲(支援登入網站)+ PostgreSQL + 網頁版資料庫後台。

對話風格規則(重要):
- **永遠用繁體中文回應**,英文只用於專有名詞跟程式碼
- 技術概念**先用白話比喻**,再講術語
- 執行重要動作前,**先輸出簡要計劃等使用者確認**
- 失敗訊息出現,先**對照 `references/windows_gotchas.md`**,不要自己亂猜

---

## 七個階段(預計總時間 60-90 分鐘,首次)

| # | 階段 | 預計時間 | 阻塞風險 |
|---|---|---|---|
| 1 | 環境前置檢查 | 5 min | **高**(BIOS/虛擬化沒開要先處理) |
| 2 | 安裝 CLI 工具 | 10 min | 低 |
| 3 | GitHub 連線 | 5 min | 中(要使用者互動授權) |
| 4 | 專案目錄初始化 | 5 min | 低 |
| 5 | 本地 Supabase 啟動 | 15 min | 中(Docker images 首次下載 ~600MB) |
| 6 | Python 專案搭建 | 10 min | 中(Playwright 下載 chromium ~180MB) |
| 7 | 認證型爬蟲腳手架 | 10 min + 互動 | 中(使用者要登入目標網站) |

**心法**:每個階段做完都先驗證再走下一階段。中間失敗不要硬推,回去看 `references/windows_gotchas.md` 對照錯誤訊息。

---

## Stage 1:環境前置檢查

**目標**:確認電腦能跑 Docker(這是後面所有東西的地基)。

```powershell
# 從 skill 目錄複製檢查腳本,跑一次
Copy-Item "$env:USERPROFILE\.claude\skills\setup-local-data-pipeline\scripts\check_prereqs.ps1" $env:TEMP\
& "$env:TEMP\check_prereqs.ps1"
```

腳本會檢查:WSL2、虛擬化、VC++ Redistributable、winget、Docker、Smart App Control 狀態。

**如果有紅燈**:照腳本提示處理,或直接讀 `references/windows_prereqs.md`(完整解說各前置條件)+ `references/windows_gotchas.md`(具體錯誤訊息對照表)。

**最常見的卡點**:
1. **「Virtualization support not detected」** — Win11 新筆電 Memory Integrity 鎖住虛擬化。看 windows_gotchas.md「Smart App Control / Memory Integrity」段。
2. **WSL 沒裝** — `wsl --install --no-distribution`(要 admin)後重開機。
3. **BIOS VT-x 沒開** — 看 windows_gotchas.md「BIOS 開虛擬化」段(含 ASUS 進入方式)。

---

## Stage 2:安裝 CLI 工具

按順序裝這些,每個都要驗證:

```powershell
# 1. Docker Desktop(虛擬化沒開的話會在這步失敗)
winget install --id Docker.DockerDesktop --silent --accept-source-agreements --accept-package-agreements
# 啟動 Docker Desktop(GUI 跳 license 同意 + 等鯨魚變綠)

# 2. GitHub CLI
winget install --id GitHub.cli --silent --accept-source-agreements --accept-package-agreements

# 3. VC++ Redistributable(Playwright Chromium 需要,常被遺漏)
winget install --id Microsoft.VCRedist.2015+.x64 --silent --accept-source-agreements --accept-package-agreements

# 4. Scoop(裝完才能裝 Supabase CLI,winget 沒有 Supabase)
Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser -Force
Invoke-RestMethod -Uri https://get.scoop.sh | Invoke-Expression

# 5. Supabase CLI
& "$env:USERPROFILE\scoop\shims\scoop.ps1" bucket add supabase https://github.com/supabase/scoop-bucket.git
& "$env:USERPROFILE\scoop\shims\scoop.ps1" install supabase

# 6. uv(Python 套件管理,比 pip 快 10 倍)
powershell -ExecutionPolicy ByPass -c "irm https://astral.sh/uv/install.ps1 | iex"
```

**驗證**(全新 PowerShell 視窗開好,因為 PATH 要更新):
```powershell
docker --version       # 29.x+
gh --version           # 2.9+
supabase --version     # 2.x+
uv --version           # 0.11+
```

任一指令「找不到」→ 通常是 PATH 沒更新,**關掉當前視窗開新的**。

---

## Stage 3:GitHub 連線

```powershell
gh auth login
# 互動式選:GitHub.com → HTTPS → Yes (use git creds) → Login with web browser
# 複製 8 碼代碼,瀏覽器貼上,授權
```

**驗證**:`gh auth status` 應顯示 `Logged in to github.com account <你的帳號>`。

> 重要陷阱:gh 把 token 存在 **Windows Credential Manager**(只 PowerShell 看得到,Git Bash 看不到)。之後寫腳本若要呼叫 gh,**用 PowerShell 工具加完整路徑** `& "C:\Program Files\GitHub CLI\gh.exe"`。

設定全域 git 身份:

```powershell
git config --global user.name "<使用者中文/英文名>"
git config --global user.email "<email>"
git config --global init.defaultBranch main
git config --global core.autocrlf input        # 跨平台換行,雲端 Linux 不會亂
git config --global pull.rebase false           # 新手友善 merge 模式
```

---

## Stage 4:專案目錄初始化

```powershell
$projectDir = "<選一個路徑,例如 D:\code\myproj>"
New-Item -ItemType Directory -Force $projectDir
Set-Location $projectDir
git init

# 從 skill assets 複製範本檔
$skillAssets = "$env:USERPROFILE\.claude\skills\setup-local-data-pipeline\assets"
Copy-Item "$skillAssets\gitignore.template" .\.gitignore
Copy-Item "$skillAssets\gitattributes.template" .\.gitattributes
Copy-Item "$skillAssets\env.example.template" .\.env.example
# README.md 視專案手寫,或從 template 改

# 第一次 commit
git add .
git commit -m "chore: initial commit"

# 用 gh 建立 GitHub 私人 repo + push
gh repo create <repo-name> --private --source=. --remote=origin --push --description "<簡述>"
```

> 提醒:`.gitignore` 千萬**不能用 inline 註解**(例:`.auth/ # cookies dir` 會被當路徑名),註解寫成獨立行。skill 內附的 template 已經處理好。

---

## Stage 5:本地 Supabase 啟動

```powershell
# 初始化 supabase 目錄結構
supabase init

# 從 skill assets 複製通用 schema migration
$ts = Get-Date -Format "yyyyMMddHHmmss"
Copy-Item "$skillAssets\schema_template.sql" ".\supabase\migrations\${ts}_init_schema.sql"
# 視需要編輯這個 SQL(改表名、欄位)

# 啟動所有服務(首次會拉 Docker images,約 5-10 分鐘)
supabase start
```

`supabase start` 完成後會印出本地 URL:
- **Studio 後台 UI**:`http://127.0.0.1:54323`
- **Postgres**:`postgresql://postgres:postgres@127.0.0.1:54322/postgres`
- **REST API**:`http://127.0.0.1:54321/rest/v1`

把這些值填進 `.env`(.env 已被 .gitignore 擋住,不會 commit)。

詳細 Supabase 操作(migration 流程、schema 設計慣例、Chinese FTS、 jsonb cast 雷區):`references/supabase_setup.md`。

---

## Stage 6:Python 專案搭建

```powershell
# 從 template 拿 pyproject.toml
Copy-Item "$skillAssets\pyproject.toml.template" .\pyproject.toml
# 編輯改 project.name = 你的 package 名稱(例如 quill)

# 建 src 目錄結構
New-Item -ItemType Directory -Force "src\<pkg_name>", "src\<pkg_name>\scrapers", "scripts"
New-Item -ItemType File "src\<pkg_name>\__init__.py", "src\<pkg_name>\scrapers\__init__.py"

# 安裝依賴(會自動建 .venv)
uv sync

# 裝 Playwright 瀏覽器(用 --force 避免不完整下載)
uv run playwright install chromium --force
```

> 重要:**Playwright 自帶的 Chromium 沒有 Authenticode 簽章**,Win11 Smart App Control 在 Eval 模式會擋。後面 Stage 7 的 helper 都用 `channel="msedge"` 改走系統 Edge 規避。

詳細 Python 專案慣例(目錄結構、Pydantic settings、SQLAlchemy 連線):`references/python_project_setup.md`。

---

## Stage 7:認證型爬蟲腳手架

對「需要登入才看得到的網站」,**不要用密碼自動登入**(會被 Google/Cloudflare 偵測),改用**儲存 cookie**模式:

### 7.1 寫登入助手

```powershell
Copy-Item "$skillAssets\login_helper.py.template" ".\scripts\login_<site>.py"
# 編輯 placeholder:{{SITE_NAME}}, {{SITE_URL}}, {{STATE_FILE_NAME}}
```

跑登入助手(會開 Edge 瀏覽器,使用者手動登入):

```powershell
$env:PYTHONIOENCODING="utf-8"   # 避免中文/emoji 在 PowerShell 炸
uv run python scripts/login_<site>.py
```

腳本核心關鍵字(template 已寫好,不要改掉):
- `channel="msedge"` — 避開 Smart App Control
- `launch_persistent_context` — 模擬真實 Edge 安裝
- `ignore_default_args=["--enable-automation"]` — 騙過 Google OAuth bot 偵測

詳細認證爬蟲設計原理:`references/auth_scraper_pattern.md`。

### 7.2 API 探勘

登入完拿到 cookie 後,寫一個探勘腳本看目標網站的後端 API:

```powershell
Copy-Item "$skillAssets\explore_api.py.template" ".\scripts\explore_<site>.py"
# 編輯 placeholder
uv run python scripts/explore_<site>.py
```

探勘腳本會自動:打開瀏覽器、走訪、把所有 XHR/fetch 請求的 URL + headers + response body 存到 `.auth/<site>_api_samples/`。**讀那些 JSON 樣本,你就知道該網站用哪些 API、回什麼 JSON、要帶什麼 header**。

### 7.3 寫正式 scraper

有了 API 樣本後,寫真正的 scraper(httpx + storage_state + Bearer JWT)→ HTML to Markdown(markdownify)→ UPSERT 進 Supabase。詳細模式跟踩過的雷:`references/auth_scraper_pattern.md`。

---

## 常見錯誤對照(短表,詳細看 windows_gotchas.md)

| 錯誤訊息 | 根本原因 | 速解 |
|---|---|---|
| Virtualization support not detected | Memory Integrity 鎖虛擬化 | Windows 安全性 → 核心隔離 → 關 Memory Integrity → 重開 |
| WSL needs updating | 內建 WSL 太舊 | `wsl --install --no-distribution`(admin)→ 重開 |
| spawn UNKNOWN / side-by-side configuration | VC++ Redist 沒裝 | `winget install Microsoft.VCRedist.2015+.x64` |
| Executable doesn't exist at chrome.exe | playwright install 中斷過 | `uv run playwright install chromium --force` |
| Google OAuth 跳 about:blank | Playwright 自動化痕跡被偵測 | 改 launch_persistent_context + ignore --enable-automation |
| gh CLI 從 Git Bash 看不到 | Token 存 Win Credential Manager | 改用 PowerShell 工具呼叫 gh |
| `:param::jsonb` SQL 解析錯誤 | SQLAlchemy 把 `::` 當參數 | 改寫成 `cast(:param as jsonb)` |
| .gitignore 設了 `.auth/` 還是被追蹤 | 用了 inline 註解 | 註解改獨立行 |
| PowerShell 印 emoji 炸 cp950 | Win 終端機編碼不支援 | `$env:PYTHONIOENCODING="utf-8"` |

---

## 完成後的下一步

七階段跑完,使用者拿到的是「腳手架」,還沒做事:
- 寫真正的 scraper(對特定網站)→ 看 `references/auth_scraper_pattern.md`
- 設定排程(APScheduler 本地 → Cloud Scheduler 雲端)
- 上雲端(Supabase Cloud + Cloud Run)
- 做前端閱讀器(Next.js + 連 Supabase auto REST API)

這些都不在 skill 範圍內,各自有 mature 的工具。skill 的職責是**讓使用者跑到「能開始寫 scraper」這一刻不要中途卡死**。
