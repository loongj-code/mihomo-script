@echo off
setlocal
set "SCRIPT_DIR=%~dp0"
where pwsh >nul 2>nul
if %errorlevel%==0 (
    pwsh -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_DIR%mihomo-manager.ps1"
) else (
    echo [ERR ] 未找到 pwsh（PowerShell 7）。请先安装 PowerShell 7 后再运行本脚本。
    exit /b 1
)
