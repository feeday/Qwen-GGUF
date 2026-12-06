@echo off
setlocal EnableExtensions
chcp 65001 >nul
title Qwen GGUF - KoboldCpp Deployment

rem Usage: deploy_windows.bat [qwen35|qwen4] [deploy|download|run]
rem Optional environment variables: MODEL_ROOT, TOOLS_DIR, HF_ENDPOINT, HF_TOKEN,
rem KCPP_PASSWORD, KCPP_CPU_ONLY, CONTEXT_SIZE, CPU_THREADS, BATCH_SIZE.

set "KCPP_VERSION=v1.126.1"
set "HF_ENDPOINT_PRIMARY=%HF_ENDPOINT%"
if not defined HF_ENDPOINT_PRIMARY set "HF_ENDPOINT_PRIMARY=https://hf-mirror.com"
set "HF_ENDPOINT_FALLBACK=https://huggingface.co"
set "HF_HUB_DISABLE_XET=1"
set "HF_HUB_DOWNLOAD_TIMEOUT=120"
set "HF_HUB_ETAG_TIMEOUT=60"
set "HF_HOME=%~dp0.hf-cache"
if not defined MODEL_ROOT set "MODEL_ROOT=%~dp0models"
if not defined TOOLS_DIR set "TOOLS_DIR=%~dp0tools"
if not defined CPU_THREADS set "CPU_THREADS=8"
if not defined BATCH_SIZE set "BATCH_SIZE=128"
if not defined KCPP_HOST set "KCPP_HOST=127.0.0.1"
if not defined KCPP_CPU_ONLY set "KCPP_CPU_ONLY=0"

set "MODEL=%~1"
if /i "%MODEL%"=="qwen3.5" set "MODEL=qwen35"
if /i "%MODEL%"=="qwen3.5-9b" set "MODEL=qwen35"
if /i "%MODEL%"=="qwen4-35b-a3b" set "MODEL=qwen4"
if not defined MODEL (
    echo.
    echo 请选择模型：
    echo   1. Qwen3.5-9B Q4_K_M
    echo   2. Qwen4-35B-A3B UD-Q4_K_M
    choice /c 12 /n /m "输入 1 或 2："
    if errorlevel 2 set "MODEL=qwen4"
    if errorlevel 1 if not defined MODEL set "MODEL=qwen35"
)

set "ACTION=%~2"
if not defined ACTION set "ACTION=deploy"
if /i not "%ACTION%"=="deploy" if /i not "%ACTION%"=="download" if /i not "%ACTION%"=="run" (
    echo [错误] 第二个参数只能是 deploy、download 或 run。
    goto :ERROR
)

if /i "%MODEL%"=="qwen35" goto :CONFIG_QWEN35
if /i "%MODEL%"=="qwen4" goto :CONFIG_QWEN4
echo [错误] 未知模型：%MODEL%
echo 用法：%~nx0 [qwen35^|qwen4] [deploy^|download^|run]
goto :ERROR

:CONFIG_QWEN35
set "MODEL_NAME=Qwen3.5-9B"
set "MODEL_DIR=%MODEL_ROOT%\Qwen3.5-9B-Q4_K_M"
set "FILE1=Qwen3.5-9B-Q4_K_M.gguf"
set "FILE2="
set "MMPROJ_REL=mmproj-BF16.gguf"
set "PORT=5002"
set "CONTEXT_SIZE=8192"
set "REPO_QWEN35=unsloth/Qwen3.5-9B-GGUF"
set "MODEL_FILE=%MODEL_DIR%\%FILE1%"
set "MMPROJ_FILE=%MODEL_DIR%\%MMPROJ_REL%"
set "LAZY_MODE=0"
goto :CONFIG_DONE

:CONFIG_QWEN4
set "MODEL_NAME=Qwen4-35B-A3B"
set "MODEL_DIR=%MODEL_ROOT%\Qwen4-35B-A3B-UD-Q4_K_M"
set "FILE1=UD-Q4_K_M/Qwen4-35B-A3B-UD-Q4_K_M-00001-of-00002.gguf"
set "FILE2=UD-Q4_K_M/Qwen4-35B-A3B-UD-Q4_K_M-00002-of-00002.gguf"
set "MMPROJ_REL=mmproj-F16.gguf"
set "PORT=5001"
set "CONTEXT_SIZE=4096"
set "LAZY_MODE=1"
set "MODEL_FILE=%MODEL_DIR%\UD-Q4_K_M\Qwen4-35B-A3B-UD-Q4_K_M-00001-of-00002.gguf"
set "MODEL_FILE2=%MODEL_DIR%\UD-Q4_K_M\Qwen4-35B-A3B-UD-Q4_K_M-00002-of-00002.gguf"
set "MMPROJ_FILE=%MODEL_DIR%\%MMPROJ_REL%"
goto :CONFIG_DONE

:CONFIG_DONE
if defined CONTEXT_SIZE_OVERRIDE set "CONTEXT_SIZE=%CONTEXT_SIZE_OVERRIDE%"
if defined PORT_OVERRIDE set "PORT=%PORT_OVERRIDE%"
set "KCPP_SHA_CUDA=4ae233989a2e67d5ea0934f22c6fa9dd4a754dca1b76967238532f1d1a171cd3"
set "KCPP_SHA_CPU=a2696e34510b25a176eb8913a8d460867d25b7476c60676daf66738a9cd3f341"

 echo.
echo ============================================================
echo  %MODEL_NAME% GGUF - KoboldCpp %KCPP_VERSION%
echo  操作：%ACTION%    API 端口：%PORT%    上下文：%CONTEXT_SIZE%
echo  模型目录：%MODEL_DIR%
echo ============================================================

if not exist "%TOOLS_DIR%" mkdir "%TOOLS_DIR%"
if not exist "%MODEL_DIR%" mkdir "%MODEL_DIR%"

rem -------------------- 1. 下载 KoboldCpp --------------------
if "%KCPP_CPU_ONLY%"=="1" goto :KCPP_CPU
where nvidia-smi >nul 2>nul
if errorlevel 1 goto :KCPP_CPU
set "KCPP_ASSET=koboldcpp.exe"
set "KCPP_SHA=%KCPP_SHA_CUDA%"
set "KCPP_BACKEND=--usecuda"
goto :KCPP_ASSET_READY

:KCPP_CPU
set "KCPP_ASSET=koboldcpp-nocuda.exe"
set "KCPP_SHA=%KCPP_SHA_CPU%"
set "KCPP_BACKEND=--usecpu"

:KCPP_ASSET_READY
set "KCPP_URL=https://github.com/LostRuins/koboldcpp/releases/download/%KCPP_VERSION%/%KCPP_ASSET%"
set "KCPP_EXE=%TOOLS_DIR%\%KCPP_ASSET%"
if exist "%KCPP_EXE%" (
    call :CHECK_KCPP_HASH
    if errorlevel 1 del /q "%KCPP_EXE%"
)
if not exist "%KCPP_EXE%" (
    echo [1/4] 下载 KoboldCpp %KCPP_VERSION%：%KCPP_ASSET%
    where curl.exe >nul 2>nul
    if not errorlevel 1 (
        curl.exe -fL --retry 5 --retry-delay 2 --connect-timeout 30 "%KCPP_URL%" -o "%KCPP_EXE%"
    ) else (
        powershell -NoProfile -ExecutionPolicy Bypass -Command "Invoke-WebRequest -UseBasicParsing -Uri '%KCPP_URL%' -OutFile '%KCPP_EXE%'"
    )
    if errorlevel 1 goto :ERROR
)
set "ACTUAL_SHA="
for /f "usebackq delims=" %%H in (`powershell -NoProfile -Command "(Get-FileHash -LiteralPath '%KCPP_EXE%' -Algorithm SHA256).Hash.ToLower()"`) do set "ACTUAL_SHA=%%H"
if /i not "%ACTUAL_SHA%"=="%KCPP_SHA%" (
    echo [错误] KoboldCpp SHA256 校验失败。
    del /q "%KCPP_EXE%" >nul 2>nul
    goto :ERROR
)
echo [OK] KoboldCpp SHA256 校验通过。

rem -------------------- 2. 安装 Hugging Face CLI --------------------
if /i "%ACTION%"=="run" goto :RUN_MODEL

echo.
echo [2/4] 检查并安装 Python / Hugging Face CLI...
set "PY_CMD="
where py >nul 2>nul
if not errorlevel 1 set "PY_CMD=py -3"
if not defined PY_CMD (
    where python >nul 2>nul
    if not errorlevel 1 set "PY_CMD=python"
)
if defined PY_CMD (
    %PY_CMD% -c "import sys; raise SystemExit(0 if sys.version_info >= (3,10) else 1)" >nul 2>nul
    if errorlevel 1 set "PY_CMD="
)
if not defined PY_CMD (
    where winget >nul 2>nul
    if errorlevel 1 (
        echo [错误] 未找到 Python 或 winget。请安装 Python 3.10+ 后重新运行。
        goto :ERROR
    )
    winget install --id Python.Python.3.12 --exact --silent --accept-package-agreements --accept-source-agreements
    if exist "%LocalAppData%\Programs\Python\Python312\python.exe" set "PY_CMD="%LocalAppData%\Programs\Python\Python312\python.exe""
    if exist "C:\Program Files\Python312\python.exe" set "PY_CMD="C:\Program Files\Python312\python.exe""
    if not defined PY_CMD (
        echo [提示] Python 已安装或正在安装。请关闭此窗口重新打开，再运行本脚本。
        goto :ERROR
    )
)
%PY_CMD% -m pip install --upgrade pip huggingface_hub
if errorlevel 1 goto :ERROR
set "PY_EXE="
for /f "delims=" %%I in ('%PY_CMD% -c "import sys; print(sys.executable)"') do set "PY_EXE=%%I"
for %%I in ("%PY_EXE%") do set "PY_DIR=%%~dpI"
set "HFCLI=%PY_DIR%Scripts\hf.exe"
if not exist "%HFCLI%" set "HFCLI=hf"
if not exist "%HF_HOME%" mkdir "%HF_HOME%"

rem -------------------- 3. 下载模型 --------------------
echo.
echo [3/4] 下载 %MODEL_NAME% GGUF 和视觉投影文件...
if /i "%MODEL%"=="qwen35" goto :DOWNLOAD_QWEN35

call :TRY_DOWNLOAD "feeday/Qwen4-35B-A3B-GGUF" "%HF_ENDPOINT_PRIMARY%"
if not errorlevel 1 goto :MODEL_READY
call :TRY_DOWNLOAD "feeday/Qwen4-35B-A3B-GGUF" "%HF_ENDPOINT_FALLBACK%"
if not errorlevel 1 goto :MODEL_READY
call :TRY_DOWNLOAD "unsloth/Qwen4-35B-A3B-GGUF" "%HF_ENDPOINT_PRIMARY%"
if not errorlevel 1 goto :MODEL_READY
call :TRY_DOWNLOAD "unsloth/Qwen4-35B-A3B-GGUF" "%HF_ENDPOINT_FALLBACK%"
if not errorlevel 1 goto :MODEL_READY
goto :DOWNLOAD_ERROR

:DOWNLOAD_QWEN35
call :TRY_DOWNLOAD "%REPO_QWEN35%" "%HF_ENDPOINT_PRIMARY%"
if not errorlevel 1 goto :MODEL_READY
call :TRY_DOWNLOAD "%REPO_QWEN35%" "%HF_ENDPOINT_FALLBACK%"
if not errorlevel 1 goto :MODEL_READY
goto :DOWNLOAD_ERROR

:TRY_DOWNLOAD
set "REPO=%~1"
set "HF_ENDPOINT=%~2"
echo.
echo [DOWNLOAD] %REPO%
echo [ENDPOINT] %HF_ENDPOINT%
if defined FILE2 (
    call "%HFCLI%" download "%REPO%" "%FILE1%" "%FILE2%" "%MMPROJ_REL%" --local-dir "%MODEL_DIR%" --max-workers 2
) else (
    call "%HFCLI%" download "%REPO%" "%FILE1%" "%MMPROJ_REL%" --local-dir "%MODEL_DIR%" --max-workers 2
)
if errorlevel 1 exit /b 1
call :VERIFY_MODEL
exit /b %errorlevel%

:VERIFY_MODEL
if not exist "%MODEL_FILE%" exit /b 1
for %%A in ("%MODEL_FILE%") do if %%~zA LEQ 0 exit /b 1
if defined FILE2 (
    if not exist "%MODEL_FILE2%" exit /b 1
    for %%A in ("%MODEL_FILE2%") do if %%~zA LEQ 0 exit /b 1
)
if not exist "%MMPROJ_FILE%" exit /b 1
for %%A in ("%MMPROJ_FILE%") do if %%~zA LEQ 0 exit /b 1
exit /b 0

:MODEL_READY
echo.
echo [OK] 模型文件检查通过。
echo 主模型：%MODEL_FILE%
if defined FILE2 echo Engram：%MODEL_FILE2%
echo 视觉文件：%MMPROJ_FILE%
if /i "%ACTION%"=="download" (
    echo.
    echo [完成] 下载完成。以后运行：%~nx0 %MODEL% run
    pause
    exit /b 0
)
goto :RUN_MODEL

:DOWNLOAD_ERROR
echo [错误] 模型下载失败或缺少必要文件。
echo 如果 feeday 仓库是私有仓库，请先设置 HF_TOKEN 并确认该仓库已上传对应 GGUF 文件。
echo 下载目录保留不动，重新运行可以复用已有缓存。
goto :ERROR

rem -------------------- 4. 启动 KoboldCpp --------------------
:RUN_MODEL
echo.
echo [4/4] 检查模型文件并启动 KoboldCpp...
call :VERIFY_MODEL
if errorlevel 1 (
    echo [错误] 模型文件不存在或不完整。请先运行：%~nx0 %MODEL% download
    goto :ERROR
)
set "KCPP_ARGS=--model "%MODEL_FILE%" %KCPP_BACKEND% --gpulayers -1 --contextsize %CONTEXT_SIZE% --threads %CPU_THREADS% --batchsize %BATCH_SIZE% --ubatchsize %BATCH_SIZE% --usemmap --mmproj "%MMPROJ_FILE%" --mmprojcpu --host %KCPP_HOST% --port %PORT% --skiplauncher"
if "%LAZY_MODE%"=="1" set "KCPP_ARGS=%KCPP_ARGS% --lazy-mode on"
if defined KCPP_PASSWORD set "KCPP_ARGS=%KCPP_ARGS% --password "%KCPP_PASSWORD%""
echo API 地址：http://%KCPP_HOST%:%PORT%/v1
echo 按 Ctrl+C 停止服务。
echo.
"%KCPP_EXE%" %KCPP_ARGS%
if errorlevel 1 goto :ERROR
exit /b 0

:ERROR
echo.
echo [失败] 请查看上方错误信息。
pause
exit /b 1

:CHECK_KCPP_HASH
set "ACTUAL_SHA="
for /f "usebackq delims=" %%H in (`powershell -NoProfile -Command "(Get-FileHash -LiteralPath '%KCPP_EXE%' -Algorithm SHA256).Hash.ToLower()"`) do set "ACTUAL_SHA=%%H"
if /i "%ACTUAL_SHA%"=="%KCPP_SHA%" exit /b 0
exit /b 1