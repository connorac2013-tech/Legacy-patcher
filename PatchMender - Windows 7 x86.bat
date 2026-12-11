@echo off
setlocal enabledelayedexpansion
title PatchMender - Windows 7 x86 - Windows Update fixer
set "LOG=%~dp0PatchMender - Windows 7 x86 log.txt"

net session >nul 2>&1
if %errorlevel% neq 0 (
  powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
  exit /b
)

echo ==== %date% %time% ==== > "%LOG%"
echo Fixing built-in Windows Update (error 80072EFE). Do not close this window.
echo.

set "DL=%TEMP%\w7fix"
if not exist "%DL%" mkdir "%DL%"

echo [1/5] Enabling TLS 1.1 / 1.2 in Schannel...
for %%R in (Client Server) do for %%V in (1.1 1.2) do (
  reg add "HKLM\SYSTEM\CurrentControlSet\Control\SecurityProviders\SCHANNEL\Protocols\TLS %%V\%%R" /v DisabledByDefault /t REG_DWORD /d 0 /f >>"%LOG%" 2>&1
  reg add "HKLM\SYSTEM\CurrentControlSet\Control\SecurityProviders\SCHANNEL\Protocols\TLS %%V\%%R" /v Enabled /t REG_DWORD /d 1 /f >>"%LOG%" 2>&1
)

echo [2/5] Installing prerequisite updates (downloaded over HTTP, may take a few minutes)...
call :getinstall KB4490628 "http://download.windowsupdate.com/c/msdownload/update/software/secu/2019/03/windows6.1-kb4490628-x86_3cdb3df55b9cd7ef7fcb24fc4e237ea287ad0992.msu"
echo   - KB4474419 (x86): no verified download link yet, install it manually if Windows Update still fails ^(>>"%LOG%" 2^>^&1^)
echo   - KB3140245 (x86): no verified download link yet, install it manually if Windows Update still fails

echo [3/5] Making WinHTTP and .NET use TLS 1.1/1.2 by default...
for %%K in ("HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Internet Settings\WinHttp" "HKLM\SOFTWARE\Wow6432Node\Microsoft\Windows\CurrentVersion\Internet Settings\WinHttp") do (
  reg add %%K /v DefaultSecureProtocols /t REG_DWORD /d 2688 /f >>"%LOG%" 2>&1
)
for %%K in ("HKLM\SOFTWARE\Microsoft\.NETFramework\v4.0.30319" "HKLM\SOFTWARE\Wow6432Node\Microsoft\.NETFramework\v4.0.30319" "HKLM\SOFTWARE\Microsoft\.NETFramework\v2.0.50727" "HKLM\SOFTWARE\Wow6432Node\Microsoft\.NETFramework\v2.0.50727") do (
  reg add %%K /v SchUseStrongCrypto /t REG_DWORD /d 1 /f >>"%LOG%" 2>&1
)

echo [4/5] Resetting Windows Update components...
net stop wuauserv >>"%LOG%" 2>&1
net stop cryptSvc >>"%LOG%" 2>&1
net stop bits >>"%LOG%" 2>&1
if exist "%windir%\SoftwareDistribution.bak" rmdir /s /q "%windir%\SoftwareDistribution.bak" >>"%LOG%" 2>&1
if exist "%windir%\System32\catroot2.bak" rmdir /s /q "%windir%\System32\catroot2.bak" >>"%LOG%" 2>&1
ren "%windir%\SoftwareDistribution" SoftwareDistribution.bak >>"%LOG%" 2>&1
ren "%windir%\System32\catroot2" catroot2.bak >>"%LOG%" 2>&1
reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update" /v AUOptions /t REG_DWORD /d 4 /f >>"%LOG%" 2>&1
reg delete "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired" /f >>"%LOG%" 2>&1
sc config wuauserv start= delayed-auto >>"%LOG%" 2>&1
net start cryptSvc >>"%LOG%" 2>&1
net start bits >>"%LOG%" 2>&1
net start wuauserv >>"%LOG%" 2>&1
wuauclt /resetauthorization /detectnow >nul 2>&1

echo [5/5] Done. A restart is required to finish the installs.
echo If Windows Update still shows an error after restarting, run this file once more.
echo.
choice /c YN /m "Restart now"
if errorlevel 2 goto :end
shutdown /r /t 10 /c "Restarting to finish Windows Update fix"
:end
echo Log saved to "%LOG%"
pause
exit /b

:getinstall
set "KB=%~1"
set "URL=%~2"
set "FILE=%DL%\%KB%.msu"
echo   - %KB%: downloading...
echo %KB%: downloading >>"%LOG%"
powershell -NoProfile -Command "try{(New-Object Net.WebClient).DownloadFile('%URL%','%FILE%')}catch{Write-Host $_.Exception.Message;exit 1}" >>"%LOG%" 2>&1
if not exist "%FILE%" (
  echo   - %KB%: download failed, skipping
  echo %KB%: download failed >>"%LOG%"
  exit /b
)
echo   - %KB%: installing...
wusa.exe "%FILE%" /quiet /norestart
echo %KB%: wusa exit code !errorlevel! >>"%LOG%"
del /q "%FILE%" >nul 2>&1
exit /b
