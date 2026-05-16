# Windows 11 環境前置條件

這份文件給 Claude 用來逐項對使用者解釋「為什麼某個東西要先準備好」,並提供白話比喻。

## 1. WSL2(Windows Subsystem for Linux 2)

**這是什麼**:把 Linux 系統「灌進 Windows 裡」的官方方案,Docker 在 Windows 上跑就是靠它。

**比喻**:像在 Windows 裡蓋了一個小房間給 Linux 住,Docker 容器都住那個房間裡。

**檢查方式**:
```powershell
wsl --version
# 應該看到 WSL 版本 2.x.x、核心版本 6.x、Windows 版本 10.x.26200+
```

如果顯示「Windows 子系統 Linux 未安裝」:
```powershell
# 必須 admin
wsl --install --no-distribution
# --no-distribution 是因為 Docker 自帶兩個 WSL 子系統,我們不需要 Ubuntu
```

裝完一定要**重開機**。

## 2. 虛擬化(VT-x / AMD-V)

**這是什麼**:CPU 的硬體功能,讓電腦能同時跑多個作業系統。WSL2 + Docker 都需要。

**比喻**:CPU 本來只能演一個角色,虛擬化讓它能「分身」演多個。

**檢查方式**(以 admin 跑):
```powershell
Get-ComputerInfo -Property "HyperV*"
# 或看 systeminfo 結果中的 "Hyper-V Requirements"
```

也看一下 BIOS 是否啟用:
```powershell
(Get-CimInstance Win32_Processor).VirtualizationFirmwareEnabled
# True = BIOS 已啟用 / False = 要進 BIOS 開
```

**注意**:如果 `systeminfo` 顯示「A hypervisor has been detected」**而 Docker 仍說「Virtualization not detected」**,那是 Win11 的 Memory Integrity 鎖住了虛擬化資源(看 windows_gotchas.md 的「Smart App Control / Memory Integrity」段)。

進 BIOS 方式因廠牌不同:
- **ASUS**:重開 → 連按 F2 → F7 切 Advanced Mode → Advanced → CPU Configuration → Intel Virtualization Technology = Enabled → F10 存檔
- **Dell / Lenovo / HP**:Win+I → 系統 → 復原 → 進階啟動 → 立即重新啟動 → 疑難排解 → 進階選項 → UEFI 韌體設定(不需記 F 鍵時機)

## 3. Visual C++ Redistributable

**這是什麼**:微軟提供的「執行階段元件」,很多 C++ 寫的軟體(包括 Chromium)需要這個才能跑。

**比喻**:像「英文字母 c, h, r, o, m, e」,Chrome 缺了字母就拼不出來。

**檢查方式**:
```powershell
Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*" -ErrorAction SilentlyContinue |
    Where-Object { $_.DisplayName -like "*Visual C++*2015*" } |
    Select-Object DisplayName, DisplayVersion
```

沒裝就裝:
```powershell
winget install --id Microsoft.VCRedist.2015+.x64 --silent --accept-source-agreements --accept-package-agreements
```

**為什麼這個是這 skill 的必裝**:Playwright 下載的 Chromium 是 Google 的 "Chrome for Testing" 版本,該版本依賴 VC++ runtime。沒裝會跳「side-by-side configuration is incorrect」啟動錯誤。

## 4. winget(Windows Package Manager)

**這是什麼**:微軟官方的軟體包管理工具,類似 macOS 的 Homebrew、Ubuntu 的 apt。

Win11 預設都有,但有些舊版可能太舊:
```powershell
winget --version
# 應該 v1.20+,太舊跑某些 install 會失敗
```

## 5. PowerShell 版本

PowerShell 5.1(Windows 內建)在大多場景夠用,但要注意:
- 預設 Console 編碼 cp950(Big5)會炸 emoji 跟部分中文
- 跑 Python 時建議:`$env:PYTHONIOENCODING="utf-8"`

要求高的話可裝 PowerShell 7:
```powershell
winget install --id Microsoft.PowerShell --silent
```

## 6. 磁碟空間

完整跑完七階段需要的空間:
- Docker Desktop:~3 GB
- Docker images(Supabase 全套):~3 GB
- WSL2 子系統:~2 GB
- Playwright Chromium:~600 MB
- Python 環境 + 依賴:~500 MB
- **總計約 9 GB**

Docker images 會存在 `%LOCALAPPDATA%\Docker\wsl\`,要在 C 槽留出空間。

## 一次性檢查清單

讓 Claude 跑這個 PowerShell 一次看全:

```powershell
& "$env:USERPROFILE\.claude\skills\setup-local-data-pipeline\scripts\check_prereqs.ps1"
```

腳本會給每項一個「✓ / ⚠ / ✗」,最後輸出總結。
