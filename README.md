# setup-local-data-pipeline

一個 Claude Code Skill,在 **Windows 11** 從零建立「個人爬蟲 + 資料庫 + 網頁後台」開發環境。

## 這 skill 做什麼

讓 Claude 自動完成下列七階段環境建置,**並避開實戰踩過的雷區**:

1. 環境前置檢查(BIOS、WSL2、虛擬化、VC++ Redist、Smart App Control)
2. 安裝 CLI 工具(Docker Desktop、GitHub CLI、scoop、Supabase CLI、uv)
3. GitHub 帳號連線(gh auth + git 全域身份)
4. 專案目錄初始化(git + .gitignore 模板 + GitHub private repo)
5. 本地 Supabase 啟動(Postgres + Studio 後台 UI)
6. Python 專案搭建(uv + Playwright with Edge + SQLAlchemy)
7. 認證型爬蟲腳手架(cookie/storage_state + Edge 持久化 profile)

## 為誰準備

- 非工程師背景,但想做個人爬蟲/閱讀器/資料整理專案
- 在 Windows 11(尤其新筆電,Smart App Control 在 Eval 模式)
- 想抓需要登入的網站(Substack、方格子 Vocus、付費電子報)
- 本地先跑通,之後想搬上雲端(Supabase + Cloud Run)

## 安裝方式

### 方式 1:直接 clone 到 Claude skills 目錄

```powershell
# 假設你的 Claude 個人 skills 在 ~/.claude/skills/
cd "$env:USERPROFILE\.claude\skills"
git clone https://github.com/<your-username>/claude-skill-setup-local-data-pipeline.git setup-local-data-pipeline
```

### 方式 2:Symlink(repo 放別處)

```powershell
# Repo 放專案目錄
cd "D:\code"
git clone https://github.com/<your-username>/claude-skill-setup-local-data-pipeline.git
# 建 junction 指回 skills 目錄
New-Item -ItemType Junction `
    -Path "$env:USERPROFILE\.claude\skills\setup-local-data-pipeline" `
    -Target "D:\code\claude-skill-setup-local-data-pipeline"
```

## 怎麼觸發

裝完後在 Claude Code 對話內以下類型的提問會自動觸發:

| 你說什麼 | 預期觸發 |
|---|---|
| 「我想做一個爬 [某站] 的工具」 | ✅ |
| 「幫我建一個個人閱讀後台」 | ✅ |
| 「Docker Desktop 跳 Virtualization not detected」 | ✅ |
| 「Playwright 報 spawn UNKNOWN」 | ✅ |

也能手動 `/setup-local-data-pipeline`。

## 目錄結構

```
setup-local-data-pipeline/
├── SKILL.md                              # 主腳本(七階段步驟)
├── README.md                             # 你正在看的
├── references/                           # 詳細參考(失敗時讀)
│   ├── windows_prereqs.md
│   ├── windows_gotchas.md                # 11 大雷區對照表
│   ├── supabase_setup.md
│   ├── python_project_setup.md
│   └── auth_scraper_pattern.md
├── assets/                               # 直接複製到新專案的範本
│   ├── schema_template.sql
│   ├── pyproject.toml.template
│   ├── gitignore.template
│   ├── gitattributes.template
│   ├── env.example.template
│   ├── login_helper.py.template
│   └── explore_api.py.template
└── scripts/
    └── check_prereqs.ps1                 # 一鍵 14 項環境檢查
```

## 主要踩過的雷(skill 已內建解法)

- Win11 Smart App Control 擋未簽章 Chromium → 用 `channel="msedge"`
- VC++ Redistributable 缺失導致 spawn UNKNOWN → winget 裝
- WSL2 太舊 → `wsl --install --no-distribution`(admin)
- Memory Integrity 鎖虛擬化 → 關核心隔離
- Google OAuth 偵測 Playwright → `launch_persistent_context` + 移除 `--enable-automation`
- gh token 存 Windows Credential Manager,Git Bash 看不到 → 用 PowerShell 呼叫 gh
- `.gitignore` inline 註解失效 → 註解獨立行
- SQLAlchemy `:param::jsonb` 解析錯 → `cast(:param as jsonb)`
- PowerShell cp950 編碼炸中文 → `$env:PYTHONIOENCODING="utf-8"`
- Playwright install 中斷殘檔 → `--force` 強制重下
- `wsl --version` 輸出 UTF-16 → 切 `[Console]::OutputEncoding`

詳細在 `references/windows_gotchas.md`。

## 授權

MIT — 拿去改、拿去用,不用問。
