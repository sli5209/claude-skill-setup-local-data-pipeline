# Windows 11 開發雷區對照表

實戰踩過的坑 + 修法。當使用者貼錯誤訊息或截圖時,Claude 對照這份找解法,**不要憑空猜**。

---

## 錯誤:Docker Desktop「Virtualization support not detected」

**最常見原因(70%)**:Win11 的 Memory Integrity / VBS 把虛擬化資源獨佔了,Docker 拿不到。**不是** BIOS 沒開虛擬化(雖然這也可能)。

**判斷方式**:
```powershell
# 看 systeminfo 輸出,如果有這行 → VBS 在跑(原因是 1)
# "Virtualization-based security: Status: Running"
# "Hyper-V Requirements: A hypervisor has been detected"
systeminfo | Select-String "Virtualization","Hyper-V"
```

**處理(按順序試)**:

### 方案 A — 打開 Windows 功能(70% 有效)

1. Win + 打「開啟或關閉 Windows 功能」→ Enter
2. 勾選:
   - ✅ 虛擬機器平台 (Virtual Machine Platform)
   - ✅ Windows Hypervisor Platform
   - ✅ 適用於 Linux 的 Windows 子系統
3. 確定 → 跳「正在套用」→ 重新啟動

### 方案 B — 關 Memory Integrity

1. Win+I → 隱私權與安全性 → Windows 安全性 → 裝置安全性
2. 核心隔離 → 核心隔離詳細資料 → 把「記憶體完整性」開關關掉
3. 重開機

### 方案 C — 進 BIOS 開 VT-x

只在 A、B 都試過還不行才動。看 `windows_prereqs.md` 的「2. 虛擬化」段。

---

## 錯誤:Docker Desktop「WSL needs updating」(底下顯示 `wsl --update`)

**原因**:Win11 內建的「舊版 WSL」(透過 Windows 功能勾選的那個)版本太舊,Docker 4.x 需要「新版 Store WSL」。

**注意**:跑 `wsl --update` 可能會回「WSL 未安裝」— 這是因為「舊版 WSL」跟「新版 Store WSL」是兩套系統。

**修法**(必須 admin PowerShell):
```powershell
wsl --install --no-distribution
# 會下載 + 安裝 Store 版 WSL 2.7+
```

裝完**重開機**,然後再開 Docker Desktop。

---

## 錯誤:Playwright「spawn UNKNOWN」/「side-by-side configuration is incorrect」

**原因**:VC++ Redistributable 沒裝。Playwright 下載的 Chrome for Testing 沒有打包 VC++ runtime,執行時找不到依賴 DLL。

**判斷方式**:
```powershell
# 直接試跑 Chromium,看 Windows 事件紀錄
$chrome = "$env:LOCALAPPDATA\ms-playwright\chromium-*\chrome-win64\chrome.exe"
& (Resolve-Path $chrome) --version
# 如果跳 "side-by-side" 錯誤 → 確認是 VC++ 缺
```

**修法**:
```powershell
winget install --id Microsoft.VCRedist.2015+.x64 --silent --accept-source-agreements --accept-package-agreements
```

---

## 錯誤:Playwright「Executable doesn't exist at chrome.exe」

**原因**:`playwright install chromium` 中斷過(網路斷掉、PowerShell 視窗被關),只下載了 `winldd` 跟部分檔案但 `chrome.exe` 本體沒到位。

**修法**:
```powershell
uv run playwright install chromium --force
# --force 才會強制重新下載完整版
```

下載完整版約 180 MB,確認看到 `Chrome for Testing 147.x.x downloaded` 才算完成。

---

## 錯誤:Smart App Control 擋 Chromium 啟動

**症狀**:chrome.exe 檔案存在、VC++ 也裝了,但 Playwright `launch()` 還是失敗。

**判斷方式**:
```powershell
Get-MpComputerStatus | Select-Object SmartAppControlState
# 若顯示 "Eval" 或 "On" → 就是這個原因
Get-AuthenticodeSignature "$env:LOCALAPPDATA\ms-playwright\chromium-*\chrome-win64\chrome.exe" |
    Select-Object Status, StatusMessage
# 多半顯示 NotSigned,因為 Chrome for Testing 沒簽章
```

**修法(不要關 Smart App Control,一次性關掉就回不去了)**:改用 `channel="msedge"` 走系統 Edge:

```python
# 在 Playwright code 裡
browser = p.chromium.launch(channel="msedge", headless=False, ...)
# 或
context = p.chromium.launch_persistent_context(channel="msedge", ..., user_data_dir=...)
```

`assets/login_helper.py.template` 跟 `assets/explore_api.py.template` 都已採用這寫法。

---

## 錯誤:Google OAuth popup 顯示空白(about:blank)

**原因**:Google 偵測到 Playwright 的自動化痕跡(`navigator.webdriver=true`、`--enable-automation` flag),擋住 OAuth 頁面。

**修法**:用 `launch_persistent_context` + 移除自動化旗標:

```python
context = p.chromium.launch_persistent_context(
    user_data_dir=str(AUTH_DIR / "edge-profile"),
    channel="msedge",
    headless=False,
    locale="zh-TW",
    args=["--disable-blink-features=AutomationControlled"],
    ignore_default_args=["--enable-automation"],  # ← 關鍵
)
```

效果:Google 看到的是「正常的 Edge 安裝」,允許 OAuth 流程繼續。

---

## 錯誤:gh CLI 從 Git Bash 看不到 / 報 "not logged in"

**原因**:Win11 上 `gh auth login` 把 token 存進 **Windows Credential Manager**(keyring 模式),Git Bash 看不到這層儲存。

**判斷方式**:
- PowerShell 跑 `gh auth status` → 正常顯示 logged in
- Git Bash 跑同一指令 → 顯示 not logged in

**修法**:**寫腳本/呼叫 gh 一律用 PowerShell**,而且用完整路徑:
```powershell
& "C:\Program Files\GitHub CLI\gh.exe" auth status
```

或請使用者在使用 Claude 工具時優先選 PowerShell 工具而非 Bash 工具。

---

## 錯誤:.gitignore 設了 `.auth/` 但目錄還是被 git 追蹤

**原因**:git 的 .gitignore **不接受 inline 註解**。寫法如下會出問題:

```
.auth/                # Playwright 登入 cookie
```

git 會把整行當作模式 `.auth/                # Playwright 登入 cookie`,自然不會 match `.auth/`。

**修法**:註解寫**獨立行**:

```
# Playwright 登入 cookie / storage_state
.auth/
```

驗證:
```powershell
git check-ignore -v .auth/somefile
# 應該回 .gitignore:<行號>:.auth/	.auth/somefile
# 沒回東西代表沒被 ignore
```

---

## 錯誤:SQLAlchemy 跑 `text()` 含 `:param::jsonb` 解析失敗

**症狀**:
```
psycopg.errors.SyntaxError: syntax error at or near ":"
LINE 7:    $6, $7, $8, $9, $10, :metadata::jsonb)
                                          ^
```

**原因**:SQLAlchemy 看到 `:metadata::jsonb`,把 `:metadata` 解析成命名參數,但後面又接 `::jsonb`(PostgreSQL cast 運算子),整體 token 化錯亂。

**修法**:改用 SQL 函數形式 `cast()`:

```python
# ❌ 不行
stmt = text("INSERT INTO t (data) VALUES (:metadata::jsonb)")

# ✅ 可以
stmt = text("INSERT INTO t (data) VALUES (cast(:metadata as jsonb))")
```

---

## 錯誤:PowerShell 印 emoji 或部分中文炸 `UnicodeEncodeError: 'cp950'`

**原因**:Win11 PowerShell 預設 console codepage 950(Big5),不支援多 byte UTF-8 字元(emoji、簡體字、特殊符號)。

**修法**(Python 那邊):
```powershell
$env:PYTHONIOENCODING="utf-8"
uv run python myscript.py
```

或在腳本最前面:
```python
import sys, io
sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding='utf-8')
```

或全域修改 PowerShell 編碼(影響範圍大):
```powershell
$OutputEncoding = [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
```

---

## 錯誤:`docker ps` 從 Git Bash 跑回「failed to connect to Docker API」

**原因**:Docker Desktop 沒啟動,或 PATH 沒到 Docker 的 bin 目錄。

**判斷**:
```powershell
Get-Process | Where-Object Name -match "docker"
# 沒任何 Docker 程序 → Docker Desktop 沒開
```

**修法**:Win + 打 Docker Desktop 啟動,等右下角鯨魚變綠 + 主介面顯示 Engine running。

如果 GUI 沒視窗(系統匣有圖示但點不開):
```powershell
# 強制叫到前景
$p = Get-Process "Docker Desktop" | Where-Object MainWindowTitle | Select-Object -First 1
Add-Type @"
using System.Runtime.InteropServices;
public class W {
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(System.IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(System.IntPtr h, int n);
}
"@
[W]::ShowWindow($p.MainWindowHandle, 9)
[W]::SetForegroundWindow($p.MainWindowHandle)
```

---

## 額外提示:Web 爬蟲遇 Cloudflare / Akamai 等 bot 防護

`storage_state` cookie 通常會帶 `cf_clearance`(Cloudflare 通過憑證)。只要 cookie 還沒過期,httpx 帶這個 cookie 就能繞過。

過期後重跑 login_helper 即可。**不要**自己研究怎麼破解 Cloudflare challenge,風險高且違反 ToS。
