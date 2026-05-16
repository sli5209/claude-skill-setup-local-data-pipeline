# =========================================================================
# 環境前置條件檢查腳本(Windows 11)
# =========================================================================
# 用途:在開始建立資料管道專案之前,一次跑完所有檢查,
#       並對每個項目顯示「通過 / 警告 / 失敗 + 建議」
#
# 使用:
#   & "$env:USERPROFILE\.claude\skills\setup-local-data-pipeline\scripts\check_prereqs.ps1"
#
# 結尾會印「總結」與下一步建議。
# =========================================================================

$ErrorActionPreference = "Continue"
$OutputEncoding = [Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$results = @()

function Test-Item {
    param(
        [string]$Name,
        [scriptblock]$Check,
        [scriptblock]$OnFail
    )
    Write-Host "[檢查] $Name ... " -NoNewline
    try {
        $passed = & $Check
        if ($passed) {
            Write-Host "✓ 通過" -ForegroundColor Green
            $script:results += [PSCustomObject]@{ name=$Name; status="通過"; suggestion="" }
        } else {
            Write-Host "✗ 失敗" -ForegroundColor Red
            $suggestion = if ($OnFail) { & $OnFail } else { "" }
            $script:results += [PSCustomObject]@{ name=$Name; status="失敗"; suggestion=$suggestion }
        }
    } catch {
        Write-Host "✗ 例外: $_" -ForegroundColor Red
        $script:results += [PSCustomObject]@{ name=$Name; status="例外"; suggestion=$_.ToString() }
    }
}

Write-Host ""
Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "    setup-local-data-pipeline · 環境前置檢查" -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan
Write-Host ""

# ----------------------------------------------------------------------
# 1. Windows 版本
# ----------------------------------------------------------------------
Test-Item -Name "Windows 11" -Check {
    $os = (Get-CimInstance Win32_OperatingSystem).Caption
    $os -match "Windows 11"
} -OnFail { "需 Windows 11(本 skill 為 Win11 設計,Win10 部分步驟可能不同)" }

# ----------------------------------------------------------------------
# 2. winget
# ----------------------------------------------------------------------
Test-Item -Name "winget 已安裝" -Check {
    [bool](Get-Command winget -ErrorAction SilentlyContinue)
} -OnFail { "從 Microsoft Store 搜尋『App Installer』安裝" }

# ----------------------------------------------------------------------
# 3. WSL
# ----------------------------------------------------------------------
Test-Item -Name "WSL 已安裝(版本 2.x)" -Check {
    # wsl.exe 輸出是 UTF-16,要先切 console encoding 才讀得到
    if (-not (Get-Command wsl -ErrorAction SilentlyContinue)) { return $false }
    $savedEnc = [Console]::OutputEncoding
    try {
        [Console]::OutputEncoding = [System.Text.Encoding]::Unicode
        $wslOut = wsl --version 2>&1 | Out-String
        if ($LASTEXITCODE -ne 0) { return $false }
        # 在輸出找 "X.Y.Z" 形式版本號(避開中/英語系差異)
        return ([bool]($wslOut -match "\d+\.\d+\.\d+"))
    } finally {
        [Console]::OutputEncoding = $savedEnc
    }
} -OnFail { "以系統管理員 PowerShell 跑:wsl --install --no-distribution → 重開機" }

# ----------------------------------------------------------------------
# 4. 虛擬化(看 systeminfo)
# ----------------------------------------------------------------------
Test-Item -Name "虛擬化已可用(hypervisor detected)" -Check {
    $info = systeminfo 2>&1 | Out-String
    $info -match "hypervisor|Virtualization-based security: Status: Running"
} -OnFail {
    "1) 先試 Windows 功能 → 勾『虛擬機器平台』+『Hypervisor Platform』+『WSL』
2) 還不行 → Windows 安全性 → 核心隔離 → 關 Memory Integrity → 重開
3) 還不行 → 進 BIOS 啟用 Intel VT-x / AMD-V"
}

# ----------------------------------------------------------------------
# 5. Docker Desktop
# ----------------------------------------------------------------------
Test-Item -Name "Docker Desktop 已安裝" -Check {
    Test-Path "C:\Program Files\Docker\Docker\Docker Desktop.exe"
} -OnFail { "winget install --id Docker.DockerDesktop --silent --accept-source-agreements --accept-package-agreements" }

Test-Item -Name "Docker 引擎可連線" -Check {
    $dockerExe = "C:\Program Files\Docker\Docker\resources\bin\docker.exe"
    if (-not (Test-Path $dockerExe)) { return $false }
    $version = & $dockerExe version --format "{{.Server.Version}}" 2>$null
    return ($LASTEXITCODE -eq 0 -and $version)
} -OnFail { "啟動 Docker Desktop GUI(Win + 打 Docker)等鯨魚變綠 / Engine running" }

# ----------------------------------------------------------------------
# 6. VC++ Redistributable
# ----------------------------------------------------------------------
Test-Item -Name "Visual C++ Redistributable 2015-2022 x64" -Check {
    # winget 裝的可能叫 v14 / 2015-2022 / 2022 都算合格
    $paths = @(
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
    )
    $vcc = $paths | ForEach-Object {
        Get-ItemProperty $_ -ErrorAction SilentlyContinue
    } | Where-Object {
        $_.DisplayName -and
        $_.DisplayName -match "Visual C\+\+.*(20(15|17|19|22)|v14).*x64"
    }
    [bool]$vcc
} -OnFail { "winget install --id Microsoft.VCRedist.2015+.x64 --silent --accept-source-agreements --accept-package-agreements" }

# ----------------------------------------------------------------------
# 7. GitHub CLI
# ----------------------------------------------------------------------
Test-Item -Name "GitHub CLI (gh) 已安裝" -Check {
    Test-Path "C:\Program Files\GitHub CLI\gh.exe"
} -OnFail { "winget install --id GitHub.cli --silent --accept-source-agreements --accept-package-agreements" }

Test-Item -Name "GitHub CLI 已登入" -Check {
    $ghExe = "C:\Program Files\GitHub CLI\gh.exe"
    if (-not (Test-Path $ghExe)) { return $false }
    & $ghExe auth status 2>&1 | Out-Null
    return ($LASTEXITCODE -eq 0)
} -OnFail { "gh auth login → GitHub.com → HTTPS → Yes → Login with web browser" }

# ----------------------------------------------------------------------
# 8. Scoop + Supabase CLI
# ----------------------------------------------------------------------
Test-Item -Name "Scoop 已安裝" -Check {
    Test-Path "$env:USERPROFILE\scoop\shims\scoop.ps1"
} -OnFail { "Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser; irm https://get.scoop.sh | iex" }

Test-Item -Name "Supabase CLI 已安裝" -Check {
    Test-Path "$env:USERPROFILE\scoop\shims\supabase.exe"
} -OnFail { '& "$env:USERPROFILE\scoop\shims\scoop.ps1" bucket add supabase https://github.com/supabase/scoop-bucket.git; & "$env:USERPROFILE\scoop\shims\scoop.ps1" install supabase' }

# ----------------------------------------------------------------------
# 9. uv (Python package manager)
# ----------------------------------------------------------------------
Test-Item -Name "uv 已安裝" -Check {
    Test-Path "$env:USERPROFILE\.local\bin\uv.exe"
} -OnFail { 'powershell -ExecutionPolicy ByPass -c "irm https://astral.sh/uv/install.ps1 | iex"' }

# ----------------------------------------------------------------------
# 10. Python(uv 會自己處理但有外部 Python 比較保險)
# ----------------------------------------------------------------------
Test-Item -Name "Python 3.12+ 已存在(任一處)" -Check {
    $py = Get-Command python -ErrorAction SilentlyContinue
    if (-not $py) { return $false }
    $ver = python --version 2>&1
    $ver -match "Python 3\.(1[2-9]|[2-9][0-9])"
} -OnFail { "uv 可以自動安裝 Python,但有系統 Python 比較方便:winget install --id Python.Python.3.12 --silent" }

# ----------------------------------------------------------------------
# 11. Smart App Control 狀態(僅警告,不擋)
# ----------------------------------------------------------------------
Write-Host "[檢查] Smart App Control 狀態 ... " -NoNewline
try {
    $sac = (Get-MpComputerStatus -ErrorAction SilentlyContinue).SmartAppControlState
    if ($sac -eq "Off") {
        Write-Host "✓ Off(對 Playwright 最友善)" -ForegroundColor Green
        $results += [PSCustomObject]@{ name="Smart App Control"; status="通過"; suggestion="" }
    } elseif ($sac -eq "Eval" -or $sac -eq "On") {
        Write-Host "⚠ $sac" -ForegroundColor Yellow
        Write-Host "         → Playwright 的 Chromium 沒簽章可能被擋,scaffold 已內建 channel='msedge' 規避" -ForegroundColor Yellow
        $results += [PSCustomObject]@{ name="Smart App Control"; status="警告"; suggestion="Stage 7 的 scaffold 已用 channel='msedge' 規避,理論上不影響" }
    } else {
        Write-Host "? 未知狀態" -ForegroundColor Gray
        $results += [PSCustomObject]@{ name="Smart App Control"; status="警告"; suggestion="無法判斷,若 Playwright 啟動失敗請參考 windows_gotchas.md" }
    }
} catch {
    Write-Host "? 無法檢查" -ForegroundColor Gray
}

# ----------------------------------------------------------------------
# 總結
# ----------------------------------------------------------------------
Write-Host ""
Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "    總結" -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan

$passed   = ($results | Where-Object status -eq "通過").Count
$failed   = ($results | Where-Object status -eq "失敗").Count
$warnings = ($results | Where-Object status -eq "警告").Count
$total    = $results.Count

Write-Host ""
Write-Host "通過: $passed / $total" -ForegroundColor Green
Write-Host "警告: $warnings"   -ForegroundColor Yellow
Write-Host "失敗: $failed"    -ForegroundColor Red

if ($failed -gt 0) {
    Write-Host ""
    Write-Host "----- 失敗項目處理建議 -----" -ForegroundColor Yellow
    $results | Where-Object status -eq "失敗" | ForEach-Object {
        Write-Host ""
        Write-Host "  ✗ $($_.name)" -ForegroundColor Red
        Write-Host "    $($_.suggestion)" -ForegroundColor Gray
    }
    Write-Host ""
    Write-Host "→ 跑完上述建議後,重新執行這個 check 腳本確認" -ForegroundColor Cyan
} else {
    Write-Host ""
    Write-Host "全部就緒,可以開始 Stage 2(安裝 CLI 工具)" -ForegroundColor Green
    Write-Host "  詳細步驟:讀 ~/.claude/skills/setup-local-data-pipeline/SKILL.md" -ForegroundColor Gray
}
Write-Host ""
