<#
  Install-Software.ps1
  -------------------------------------------------------------------
  Installs a list of Windows programs in one go, with default settings.
  It uses winget (the Windows Package Manager built into Windows 10/11).

  HOW TO USE
    1. Double-click "Run-Install.bat"  (easiest)
       - or - right-click this file and choose "Run with PowerShell".
    2. Click "Yes" when Windows asks for administrator permission.
    3. Wait. Each program installs quietly, one after another.
    4. A summary shows at the end. A log file is saved next to this script.

  IF WINDOWS BLOCKS IT ("Smart App Control blocked a file...")
    Files downloaded from the internet get an "internet" marker.
    Remove it once, on your master copy, before you copy it to other PCs:
      Right-click each file > Properties > tick "Unblock" > OK
    Do this for BOTH Run-Install.bat and Install-Software.ps1.

  TO ADD OR REMOVE SOFTWARE
    Edit the $Apps list below.
    - Put a # at the start of a line to skip that program.
    - To add a program, find its ID by typing this in a terminal:
          winget search "program name"
      then copy the ID into a new line.

  OFFLINE BACKUP (if a program's website is down)
    Put the program's own installer in the "Offline" folder next to this
    script, and add Offline / OfflineArgs to its line in the list.
    If winget cannot download it, the script installs from that file instead.
    Example: HxD uses Offline\HxDSetup.exe
#>

# ======================== SOFTWARE LIST ========================
$Apps = @(
    @{ Name = 'Core Temp';        Id = 'ALCPU.CoreTemp' }
    @{ Name = 'HeavyLoad';        Id = 'JAMSoftware.HeavyLoad' }
    @{ Name = 'Prime95';          Id = 'mersenne.prime95' }
    @{ Name = 'Cinebench R23';    Id = 'Maxon.CinebenchR23' }
    @{ Name = 'HxD Hex Editor';   Id = 'MHNexus.HxD'
       Offline = 'Offline\HxDSetup.exe'; OfflineArgs = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART' }
    @{ Name = 'Git';              Id = 'Git.Git' }
    @{ Name = 'Visual Studio Code'; Id = 'Microsoft.VisualStudioCode' }
)
# ===============================================================


# ---------- 1. Make sure we are running as administrator ----------
# (S-1-16-12288 = "High" level, which Windows gives only to admin windows.
#  This check works even when Smart App Control limits PowerShell.)
$IsAdmin = [bool]((whoami /groups) -match 'S-1-16-12288')
if (-not $IsAdmin) {
    Write-Host "Asking for administrator permission..." -ForegroundColor Yellow
    Start-Process -FilePath 'powershell.exe' -Verb RunAs `
        -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    exit
}


# ---------- 2. Start a log file ----------
$Folder = $PSScriptRoot
if (-not $Folder) { $Folder = "$env:USERPROFILE\Desktop" }
$LogFile = Join-Path $Folder ("install-log_{0}.txt" -f (Get-Date -Format 'yyyyMMdd_HHmm'))
Start-Transcript -Path $LogFile | Out-Null


# ---------- 3. Check winget is available ----------
if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
    Write-Host ""
    Write-Host "winget was not found on this computer." -ForegroundColor Red
    Write-Host "Fix: open Microsoft Store, search for 'App Installer', click Install or Update."
    Write-Host "Then run this script again."
    Stop-Transcript | Out-Null
    Read-Host "Press Enter to close"
    exit 1
}

# winget result codes this script understands
$CODE_OK         = 0
$CODE_NO_UPGRADE = -1978335189   # 0x8A15002B  already installed, nothing newer
$CODE_ALREADY    = -1978335135   # 0x8A150061  already installed
$CODE_RESTART    = -1978334967   # 0x8A150109  installed, restart needed
$CODE_NOT_FOUND  = -1978335212   # 0x8A150014  no package with this ID (ID is wrong)

Write-Host ""
Write-Host "Getting the latest software list from winget..." -ForegroundColor Cyan
winget source update --name winget | Out-Null


# ---------- 4. Install each program ----------
$Results       = @()
$RestartNeeded = $false
$Total         = $Apps.Count
$Count         = 0

foreach ($app in $Apps) {
    $Count++
    Write-Host ""
    Write-Host "[$Count/$Total] $($app.Name)" -ForegroundColor Cyan

    # Skip it if it is already installed
    winget list --id $app.Id --exact --source winget --accept-source-agreements | Out-Null
    if ($LASTEXITCODE -eq 0) {
        Write-Host "   Already installed - skipped." -ForegroundColor DarkYellow
        $Results += [pscustomobject]@{ Program = $app.Name; Result = 'Already installed' }
        continue
    }

    # Install with default settings, no pop-ups
    winget install --id $app.Id --exact --source winget --silent `
        --accept-package-agreements --accept-source-agreements
    $code = $LASTEXITCODE

    if     ($code -eq $CODE_OK)                                   { $status = 'Installed' }
    elseif ($code -eq $CODE_RESTART)                              { $status = 'Installed (restart needed)'; $RestartNeeded = $true }
    elseif ($code -eq $CODE_ALREADY -or $code -eq $CODE_NO_UPGRADE) { $status = 'Already installed' }
    elseif ($code -eq $CODE_NOT_FOUND)                            { $status = 'FAILED (wrong ID - not found in winget)' }
    else                                                         { $status = "FAILED (code $code)" }

    # If winget could not download it, use the offline installer (if there is one)
    if ($status -like 'FAILED*' -and $app.Offline) {
        $OfflineFile = Join-Path $Folder $app.Offline
        if (Test-Path $OfflineFile) {
            Write-Host "   Download failed - installing from the offline copy instead..." -ForegroundColor Yellow
            $p = Start-Process -FilePath $OfflineFile -ArgumentList $app.OfflineArgs -Wait -PassThru
            if ($p.ExitCode -eq 0) { $status = 'Installed (offline copy)' }
            else                   { $status = "FAILED (offline copy, code $($p.ExitCode))" }
        }
        else {
            Write-Host "   No offline copy found at: $OfflineFile" -ForegroundColor DarkYellow
        }
    }

    $Results += [pscustomobject]@{ Program = $app.Name; Result = $status }
}


# ---------- 5. Summary ----------
Write-Host ""
Write-Host "======================== SUMMARY ========================" -ForegroundColor Cyan
foreach ($r in $Results) {
    $colour = 'Green'
    if     ($r.Result -like 'FAILED*')  { $colour = 'Red' }
    elseif ($r.Result -like 'Already*') { $colour = 'DarkYellow' }
    Write-Host ("  {0,-20} {1}" -f $r.Program, $r.Result) -ForegroundColor $colour
}

$Failed = @($Results | Where-Object { $_.Result -like 'FAILED*' }).Count
Write-Host ""
if ($Failed -gt 0) {
    Write-Host "$Failed program(s) failed." -ForegroundColor Red
    Write-Host "  'wrong ID' = fix the Id in the list. Find the right one with: winget search `"program name`"" -ForegroundColor Red
    Write-Host "  Any other code = check the internet connection and run the script again." -ForegroundColor Red
}
else {
    Write-Host "All done." -ForegroundColor Green
}
if ($RestartNeeded) {
    Write-Host "Please restart the computer to finish some installs." -ForegroundColor Yellow
}
Write-Host "Log saved to: $LogFile"

Stop-Transcript | Out-Null
Read-Host "Press Enter to close"
