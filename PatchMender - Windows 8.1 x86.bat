@echo off
setlocal
title PatchMender - Windows 8.1 x86
set "LPLOG=%~dp0PatchMender - Windows 8.1 x86 log.txt"

net session >nul 2>&1
if %errorlevel% neq 0 (
  powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
  exit /b
)

echo ============================================================
echo  PatchMender - Windows 8.1 x86
echo  Finds and installs all available Windows updates.
echo  Do not close this window. Scanning can take a long time.
echo ============================================================
echo.
powershell -NoProfile -ExecutionPolicy Bypass -Command "$f=Get-Content -LiteralPath '%~f0' -Raw; $i=$f.IndexOf('#'+'PS#'); Invoke-Expression $f.Substring($i)"
set "RC=%errorlevel%"
echo.
if "%RC%"=="3010" (
  choice /c YN /m "Restart now"
  if not errorlevel 2 shutdown /r /t 10 /c "PatchMender: restarting to finish updates"
)
echo Log saved to "%LPLOG%"
pause
exit /b
#PS#
$ErrorActionPreference = 'Continue'
try { Start-Transcript -Path $env:LPLOG -Append | Out-Null } catch {}
function Say($m){ Write-Host $m }
Say '[1/4] Making sure the Windows Update services are enabled...'
foreach($n in 'wuauserv','bits','cryptsvc','UsoSvc'){
  $svc = Get-Service $n -ErrorAction SilentlyContinue
  if($svc){ try{ Set-Service $n -StartupType Manual -ErrorAction SilentlyContinue; if($svc.Status -ne 'Running'){ Start-Service $n -ErrorAction SilentlyContinue } }catch{} }
}
# remove policies that block Windows Update, and force TLS 1.2 for WinHTTP / .NET
$wu='HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
foreach($v in 'DisableWindowsUpdateAccess','DoNotConnectToWindowsUpdateInternetLocations','WUServer','WUStatusServer'){ Remove-ItemProperty -Path $wu -Name $v -ErrorAction SilentlyContinue }
Remove-ItemProperty -Path "$wu\AU" -Name 'UseWUServer' -ErrorAction SilentlyContinue
foreach($k in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Internet Settings\WinHttp','HKLM:\SOFTWARE\Wow6432Node\Microsoft\Windows\CurrentVersion\Internet Settings\WinHttp'){
  if(-not (Test-Path $k)){ New-Item -Path $k -Force | Out-Null }
  New-ItemProperty -Path $k -Name DefaultSecureProtocols -Value 2688 -PropertyType DWord -Force | Out-Null
}
foreach($k in 'HKLM:\SOFTWARE\Microsoft\.NETFramework\v4.0.30319','HKLM:\SOFTWARE\Wow6432Node\Microsoft\.NETFramework\v4.0.30319'){
  if(-not (Test-Path $k)){ New-Item -Path $k -Force | Out-Null }
  New-ItemProperty -Path $k -Name SchUseStrongCrypto -Value 1 -PropertyType DWord -Force | Out-Null
}
$session = New-Object -ComObject Microsoft.Update.Session
$session.ClientApplicationID = 'PatchMender'
$rebootNeeded = $false
$totalInstalled = 0
for($pass=1; $pass -le 4; $pass++){
  Say ''
  Say ("[2/4] Pass {0}: searching for updates (this can take a long time)..." -f $pass)
  try{
    $searcher = $session.CreateUpdateSearcher()
    $result = $searcher.Search("IsInstalled=0 and IsHidden=0 and Type='Software'")
  }catch{
    Say ("Search failed: 0x{0:X8} {1}" -f $_.Exception.HResult, $_.Exception.Message)
    if($pass -eq 1){
      Say 'Resetting Windows Update components and retrying once...'
      Stop-Service wuauserv,bits,cryptsvc -Force -ErrorAction SilentlyContinue
      $sd = Join-Path $env:windir 'SoftwareDistribution'
      if(Test-Path "$sd.bak"){ Remove-Item "$sd.bak" -Recurse -Force -ErrorAction SilentlyContinue }
      if(Test-Path $sd){ Rename-Item $sd 'SoftwareDistribution.bak' -ErrorAction SilentlyContinue }
      Start-Service cryptsvc,bits,wuauserv -ErrorAction SilentlyContinue
      $session = New-Object -ComObject Microsoft.Update.Session
      continue
    }
    break
  }
  if($result.Updates.Count -eq 0){ Say 'No more updates found.'; break }
  $list = New-Object -ComObject Microsoft.Update.UpdateColl
  foreach($u in $result.Updates){
    if($u.InstallationBehavior.CanRequestUserInput){ Say ("  skip (needs user input): {0}" -f $u.Title); continue }
    if(-not $u.EulaAccepted){ $u.AcceptEula() }
    Say ("  + {0}" -f $u.Title)
    [void]$list.Add($u)
  }
  if($list.Count -eq 0){ break }
  Say ("[3/4] Downloading {0} update(s)..." -f $list.Count)
  $dl = $session.CreateUpdateDownloader(); $dl.Updates = $list
  try{ [void]$dl.Download() }catch{ Say ("Download problem: " + $_.Exception.Message) }
  $ready = New-Object -ComObject Microsoft.Update.UpdateColl
  foreach($u in $list){ if($u.IsDownloaded){ [void]$ready.Add($u) } }
  if($ready.Count -eq 0){ Say 'Nothing finished downloading.'; break }
  Say ("[4/4] Installing {0} update(s)..." -f $ready.Count)
  $inst = $session.CreateUpdateInstaller(); $inst.Updates = $ready
  $inst.AllowSourcePrompts = $false
  try{
    $res = $inst.Install()
    $totalInstalled += $ready.Count
    Say ("Result code: {0} (2 = success, 3 = success with errors)  Reboot required: {1}" -f $res.ResultCode, $res.RebootRequired)
    if($res.RebootRequired){ $rebootNeeded = $true; break }
  }catch{ Say ("Install problem: 0x{0:X8} {1}" -f $_.Exception.HResult, $_.Exception.Message); break }
}
Say ''
Say ("Finished. Updates installed this run: {0}" -f $totalInstalled)
if($rebootNeeded){ Say 'A restart is required. After restarting, run this file again until it says no more updates were found.' }
try { Stop-Transcript | Out-Null } catch {}
if($rebootNeeded){ exit 3010 } else { exit 0 }
