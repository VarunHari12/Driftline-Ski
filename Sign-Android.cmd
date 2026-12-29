@echo off
setlocal EnableExtensions DisableDelayedExpansion
cd /d "%~dp0"
title Driftline - Sign your Android update locally
set "BASE=%~dp0Driftline-Android-base.apk"
set "KEYDIR=%USERPROFILE%\.driftline"
set "KEY=%KEYDIR%\android.p12"
if not defined ANDROID_HOME set "ANDROID_HOME=%LOCALAPPDATA%\Android\Sdk"
if exist "%ProgramFiles%\Android\Android Studio\jbr\bin\keytool.exe" set "JAVA_HOME=%ProgramFiles%\Android\Android Studio\jbr"
if not exist "%BASE%" goto missing
if not exist "%JAVA_HOME%\bin\keytool.exe" goto missing
set "SIGN="
for /f "delims=" %%d in ('dir /b /ad /o-n "%ANDROID_HOME%\build-tools" 2^>nul') do if not defined SIGN if exist "%ANDROID_HOME%\build-tools\%%d\apksigner.bat" set "SIGN=%ANDROID_HOME%\build-tools\%%d\apksigner.bat"
if not defined SIGN goto missing
call "%SIGN%" verify "%BASE%" || goto fail
if not exist "%KEYDIR%" mkdir "%KEYDIR%"
if exist "%KEY%" goto sign
echo No existing Driftline signing key found at "%KEY%".
echo For an update, restore your previous key first. Do not create a new one.
choice /M "Is this your first personal build and do you want to make a key"
if errorlevel 2 exit /b 1
"%JAVA_HOME%\bin\keytool.exe" -genkeypair -alias driftline -storetype PKCS12 -keystore "%KEY%" -keyalg RSA -keysize 3072 -validity 12000 -dname "CN=Driftline Personal" || goto fail
echo Back up "%KEY%" and keep the password safe. Never upload them.
:sign
echo Signing with your private local key. Enter your keystore password.
call "%SIGN%" sign --ks "%KEY%" --ks-key-alias driftline --out "%~dp0Driftline-Install.apk" "%BASE%" || goto fail
call "%SIGN%" verify --print-certs "%~dp0Driftline-Install.apk" || goto fail
echo Done. Send Driftline-Install.apk to your phone, not the base file.
pause
exit /b 0
:missing
echo Extract the full Android-install-kit first. Install Android Studio with Android SDK Build-Tools and JDK 21.
echo Nonstandard folders? Set ANDROID_HOME and JAVA_HOME before running this script.
:fail
echo Could not complete signing. Do not install an incomplete output.
pause
exit /b 1
