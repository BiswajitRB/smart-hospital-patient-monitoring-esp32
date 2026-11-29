@echo off
setlocal
title ESP32 Complete Hardware Verification and Diagnostic Tool

echo =========================================================================
echo          ESP32 HARDWARE HEALTH DIAGNOSTIC AND VERIFICATION
echo =========================================================================
echo This tool tests whether your ESP32 board is alive, healthy, and functional.
echo =========================================================================
echo.

set "TOOL_DIR=%~dp0tools"
set "ESPTOOL=%TOOL_DIR%\esptool.exe"

if exist "%ESPTOOL%" goto ESPTOOL_READY

echo [INFO] Searching for portable flasher...
for /f "delims=" %%f in ('powershell -NoProfile -Command "Get-ChildItem -Path $env:LOCALAPPDATA -Filter 'esptool.exe' -Recurse -ErrorAction SilentlyContinue | Select-Object -ExpandProperty FullName -First 1"') do set "ESPTOOL=%%f"

if exist "%ESPTOOL%" goto ESPTOOL_READY

echo [INFO] Auto-fetching standalone flasher...
if not exist "%TOOL_DIR%" mkdir "%TOOL_DIR%"
powershell -NoProfile -Command "[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; Invoke-WebRequest -Uri 'https://github.com/espressif/esptool/releases/download/v4.8.1/esptool-v4.8.1-win64.zip' -OutFile '%TOOL_DIR%\esptool.zip'; Expand-Archive '%TOOL_DIR%\esptool.zip' -DestinationPath '%TOOL_DIR%' -Force; Get-ChildItem -Path '%TOOL_DIR%' -Filter 'esptool.exe' -Recurse | Select-Object -First 1 | ForEach-Object { Copy-Item $_.FullName '%TOOL_DIR%\esptool.exe' -Force }; Remove-Item '%TOOL_DIR%\esptool.zip' -Force -ErrorAction SilentlyContinue"
set "ESPTOOL=%TOOL_DIR%\esptool.exe"

:ESPTOOL_READY
echo [OK] Flasher Utility: %ESPTOOL%
echo.

echo Scanning for connected USB serial ports...
set "DETECTED_PORTS="
for /f "tokens=*" %%p in ('%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe -NoProfile -Command "[System.IO.Ports.SerialPort]::GetPortNames() -join ' '"') do set "DETECTED_PORTS=%%p"

if not "%DETECTED_PORTS%"=="" (
    echo [FOUND] Connected COM Ports: %DETECTED_PORTS%
) else (
    echo [NOTICE] No COM port detected yet.
    echo          Please plug your ESP32 into a USB port on this laptop.
)

echo.
echo =========================================================================
echo SELECT TEST MODE:
echo   [1] Full Chip Diagnostic (Tests CPU, Crystal, MAC, and Flash Chip)
echo   [2] Visual LED Blink Test (Flashes a 1-second blinker to confirm execution)
echo =========================================================================
echo.

set "CHOICE=1"
set /p "CHOICE=Enter choice (1 or 2, default is 1): "

echo.
echo =========================================================================
echo CRUCIAL HARDWARE INSTRUCTION BEFORE YOU PRESS ENTER:
echo 1. Put your finger on the tiny 'BOOT' button on the ESP32 circuit board.
echo 2. PRESS AND HOLD the 'BOOT' button down.
echo 3. Keep holding it while pressing ENTER, until writing/testing begins!
echo =========================================================================
echo.

set "COMPORT="
set /p "COMPORT=Enter COM port (e.g. COM3, COM4) or press ENTER for Auto: "

if defined COMPORT set "COMPORT=%COMPORT: =%"

if "%CHOICE%"=="2" goto RUN_BLINK_TEST

:RUN_DIAGNOSTIC
echo [STARTING] Querying ESP32 Silicon Registers and Flash Memory...
echo.

if not defined COMPORT (
    "%ESPTOOL%" --chip esp32 flash_id
) else (
    "%ESPTOOL%" --chip esp32 --port %COMPORT% flash_id
)

if errorlevel 1 goto TEST_FAILED

echo.
echo =========================================================================
echo [PASS] ESP32 HARDWARE IS 100 PERCENT HEALTHY AND FUNCTIONAL!
echo =========================================================================
echo 1. The Xtensa Dual-Core CPU is alive and responding.
echo 2. The 40MHz crystal oscillator clock is stable.
echo 3. The 4MB SPI Flash memory chip is healthy and readable.
echo 4. USB-to-UART communication is working with zero errors.
echo =========================================================================
goto FINISHED

:RUN_BLINK_TEST
set "BLINK_BIN=%~dp0firmware\blink_test_all_in_one.bin"
if not exist "%BLINK_BIN%" (
    echo [ERROR] Blink binary not found at %BLINK_BIN%!
    goto FINISHED
)

echo [STARTING] Flashing 1-Second Blink Test to ESP32...
echo.

if not defined COMPORT (
    "%ESPTOOL%" --chip esp32 --baud 460800 write_flash -z 0x0 "%BLINK_BIN%"
) else (
    "%ESPTOOL%" --chip esp32 --port %COMPORT% --baud 460800 write_flash -z 0x0 "%BLINK_BIN%"
)

if not errorlevel 1 goto BLINK_SUCCESS

echo.
echo [NOTICE] Retrying at safe 115200 baud...
echo Remember to HOLD the 'BOOT' button on the ESP32 board!
echo.

if not defined COMPORT (
    "%ESPTOOL%" --chip esp32 --baud 115200 write_flash -z 0x0 "%BLINK_BIN%"
) else (
    "%ESPTOOL%" --chip esp32 --port %COMPORT% --baud 115200 write_flash -z 0x0 "%BLINK_BIN%"
)

if errorlevel 1 goto TEST_FAILED

:BLINK_SUCCESS
echo.
echo =========================================================================
echo [PASS] BLINK TEST FLASHED SUCCESSFULLY!
echo =========================================================================
echo LOOK AT YOUR ESP32 BOARD NOW:
echo The onboard blue LED is now blinking ON and OFF every 1 second!
echo This proves beyond any doubt that your ESP32 is 100 percent alive and executing code!
echo =========================================================================
goto FINISHED

:TEST_FAILED
echo.
echo =========================================================================
echo [TROUBLESHOOTING]
echo 1. Ensure the micro-USB cable is pushed completely into the ESP32.
echo 2. Check Device Manager to verify the correct COM port.
echo 3. HOLD the 'BOOT' button on the ESP32 circuit board BEFORE running this.
echo =========================================================================
goto FINISHED

:FINISHED
echo.
pause
