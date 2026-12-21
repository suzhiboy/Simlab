@echo off
setlocal
set "LOCAL=%~dp0.build-local"
set "PROJECT=%~dp0godot_project"
set "DOTNET_ROOT=%LOCAL%\dotnet"
set "DOTNET_ROOT_X64=%DOTNET_ROOT%"
set "PATH=%DOTNET_ROOT%;%PROJECT%\bin;%PATH%"
set "GODOT=%LOCAL%\Godot_v4.3-stable_mono_win64\Godot_v4.3-stable_mono_win64_console.exe"
if "%~1"=="" set "GODOT=%LOCAL%\Godot_v4.3-stable_mono_win64\Godot_v4.3-stable_mono_win64.exe"
if not exist "%GODOT%" goto missing
if not exist "%DOTNET_ROOT%\dotnet.exe" goto missing
if not exist "%PROJECT%\.godot\mono\temp\bin\Debug\SimLab.dll" (
    pwsh -NoProfile -File "%~dp0tools\managed.ps1" -BuildOnly
    if errorlevel 1 exit /b 1
)
if "%~1"=="" goto desktop
"%GODOT%" --path "%PROJECT%" %*
exit /b %ERRORLEVEL%
:desktop
start "" "%GODOT%" --path "%PROJECT%"
exit /b %ERRORLEVEL%
:missing
echo Install Godot 4.3 .NET and .NET 8 SDK as described in README.md.
if "%~1"=="" pause
exit /b 1
