#requires -RunAsAdministrator
<#
    LWA Ultimate Safe Tweaker
    dev by lwa
#>

$ErrorActionPreference = "Stop"

# =========================
# CONFIG (EDIT THIS)
# =========================
# You can put either:
# 1) plain password text, e.g. "1234"
# 2) SHA256 hash (64 hex chars), e.g. "03AC674216F3E15C761EE1A5E255F067953623C8B388B4459E13F978D7C846F4"
$PASSWORD_SECRET = "lwa123123"

# Paths
$BackupDir = "C:\LWA_Tweak_Backup"
$LogFile   = "$BackupDir\lwa_tweak.log"

function Show-Banner {
    Clear-Host
    Write-Host "==============================================" -ForegroundColor Cyan
    Write-Host "        LWA ULTIMATE SAFE TWEAKER" -ForegroundColor Green
    Write-Host "               dev by lwa" -ForegroundColor Yellow
    Write-Host "==============================================" -ForegroundColor Cyan
    Write-Host ""
}

function Write-Log($msg) {
    $line = "[{0}] {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $msg
    Add-Content -Path $LogFile -Value $line
    Write-Host $msg
}

function Get-Sha256([string]$text) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($text)
    $hashBytes = $sha.ComputeHash($bytes)
    return ([BitConverter]::ToString($hashBytes) -replace "-", "").ToUpper()
}

function Read-PasswordMasked {
    $secure = Read-Host "Enter password" -AsSecureString
    $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
    try { [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }
}

function Check-Password {
    $inputPassword = Read-PasswordMasked
    $inputHash = Get-Sha256 $inputPassword
    $stored = $PASSWORD_SECRET.Trim()
    $expectedHash = ""

    # If value is already SHA256 hash (64 hex chars), use it directly.
    if ($stored -match "^[A-Fa-f0-9]{64}$") {
        $expectedHash = $stored.ToUpper()
    }
    else {
        # Otherwise treat it as plain password and hash it.
        $expectedHash = Get-Sha256 $stored
    }

    if ($inputHash -ne $expectedHash) {
        Write-Host "Wrong password. Exit." -ForegroundColor Red
        throw "Authentication failed."
    }
}

function Ensure-Setup {
    if (!(Test-Path $BackupDir)) { New-Item -Path $BackupDir -ItemType Directory | Out-Null }
    if (!(Test-Path $LogFile)) { New-Item -Path $LogFile -ItemType File | Out-Null }

    Write-Log "Preparing backup and restore point..."

    reg export "HKCU\System\GameConfigStore" "$BackupDir\GameConfigStore.reg" /y | Out-Null
    reg export "HKLM\SOFTWARE\Policies\Microsoft\Windows\GameDVR" "$BackupDir\GameDVR_Policy.reg" /y | Out-Null
    reg export "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile" "$BackupDir\SystemProfile.reg" /y | Out-Null
    reg export "HKLM\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters" "$BackupDir\TcpipParameters.reg" /y | Out-Null
    reg export "HKCU\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications" "$BackupDir\BackgroundApps.reg" /y | Out-Null
    reg export "HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management" "$BackupDir\MemoryManagement.reg" /y | Out-Null

    Enable-ComputerRestore -Drive "C:\" | Out-Null
    Checkpoint-Computer -Description "LWA_BEFORE_TWEAK" -RestorePointType "MODIFY_SETTINGS" | Out-Null
    Write-Log "Backup + restore point done."
}

function Apply-Tweaks {
    Write-Log "Applying tweaks..."

    Write-Log "Power: Ultimate Performance"
    powercfg -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61 | Out-Null
    $ultimate = (powercfg -l | Select-String "Ultimate Performance")
    if ($ultimate) {
        $guid = ($ultimate.ToString().Split()[3])
        powercfg -setactive $guid | Out-Null
    }

    Write-Log "GameDVR: OFF"
    reg add "HKCU\System\GameConfigStore" /v GameDVR_Enabled /t REG_DWORD /d 0 /f | Out-Null
    reg add "HKCU\System\GameConfigStore" /v GameDVR_FSEBehavior /t REG_DWORD /d 2 /f | Out-Null
    reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\GameDVR" /v AllowGameDVR /t REG_DWORD /d 0 /f | Out-Null

    Write-Log "CPU Scheduling tweaks"
    reg add "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile" /v SystemResponsiveness /t REG_DWORD /d 0 /f | Out-Null
    reg add "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile" /v NetworkThrottlingIndex /t REG_DWORD /d 4294967295 /f | Out-Null

    Write-Log "Network latency tweaks"
    reg add "HKLM\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters" /v TCPNoDelay /t REG_DWORD /d 1 /f | Out-Null
    reg add "HKLM\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters" /v TcpAckFrequency /t REG_DWORD /d 1 /f | Out-Null
    netsh int tcp set global autotuninglevel=normal | Out-Null
    ipconfig /flushdns | Out-Null

    Write-Log "Disabling DiagTrack"
    sc stop DiagTrack | Out-Null
    sc config DiagTrack start= disabled | Out-Null

    Write-Log "Background apps: OFF"
    reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications" /v GlobalUserDisabled /t REG_DWORD /d 1 /f | Out-Null

    Write-Log "Memory tweak"
    reg add "HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management" /v ClearPageFileAtShutdown /t REG_DWORD /d 0 /f | Out-Null

    Write-Log "Cleanup temp files"
    Remove-Item "$env:TEMP\*" -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item "C:\Windows\Temp\*" -Recurse -Force -ErrorAction SilentlyContinue

    Write-Log "Tweaks applied successfully."
    Write-Host "`nDONE. Please RESTART your PC." -ForegroundColor Green
}

function Rollback-Tweaks {
    Write-Log "Rollback started..."
    $files = @(
        "$BackupDir\GameConfigStore.reg",
        "$BackupDir\GameDVR_Policy.reg",
        "$BackupDir\SystemProfile.reg",
        "$BackupDir\TcpipParameters.reg",
        "$BackupDir\BackgroundApps.reg",
        "$BackupDir\MemoryManagement.reg"
    )

    foreach ($f in $files) {
        if (Test-Path $f) { reg import $f | Out-Null }
    }

    sc config DiagTrack start= demand | Out-Null
    netsh winsock reset | Out-Null
    netsh int ip reset | Out-Null
    ipconfig /flushdns | Out-Null

    Write-Log "Rollback completed."
    Write-Host "`nRollback done. Please RESTART your PC." -ForegroundColor Yellow
}

try {
    Show-Banner
    Check-Password
    Ensure-Setup

    Write-Host "1) Apply LWA Tweaks"
    Write-Host "2) Rollback"
    Write-Host "3) Exit"
    $choice = Read-Host "Select option"

    switch ($choice) {
        "1" { Apply-Tweaks }
        "2" { Rollback-Tweaks }
        default { Write-Host "Exit." }
    }
}
catch {
    Write-Host ""
    Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
}
finally {
    Write-Host ""
    Read-Host "Press Enter to close"
}
