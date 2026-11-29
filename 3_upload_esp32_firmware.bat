@echo off
setlocal
title ESP32 Smart Hospital - 1-Click Firmware Flasher

echo =========================================================================
echo       APOLLO SMART HOSPITAL - 1-CLICK ESP32 FIRMWARE FLASHER
echo =========================================================================
echo This tool flashes the complete Smart Hospital firmware to your ESP32.
echo   - 100 percent Pre-compiled (No compiler or internet required!)
echo   - Flashes all sensors, Wi-Fi hotspot, LCD, and Cloud Web telemetry
echo =========================================================================
echo.

set "TOOL_DIR=%~dp0tools"
set "ESPTOOL=%TOOL_DIR%\esptool.exe"

if exist "%ESPTOOL%" goto ESPTOOL_FOUND

echo [INFO] Searching for portable flasher...
for /f "delims=" %%f in ('powershell -NoProfile -Command "Get-ChildItem -Path $env:LOCALAPPDATA -Filter 'esptool.exe' -Recurse -ErrorAction SilentlyContinue | Select-Object -ExpandProperty FullName -First 1"') do set "ESPTOOL=%%f"

if exist "%ESPTOOL%" goto ESPTOOL_FOUND

echo [INFO] Auto-fetching standalone flasher...
if not exist "%TOOL_DIR%" mkdir "%TOOL_DIR%"
powershell -NoProfile -Command "[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; Invoke-WebRequest -Uri 'https://github.com/espressif/esptool/releases/download/v4.8.1/esptool-v4.8.1-win64.zip' -OutFile '%TOOL_DIR%\esptool.zip'; Expand-Archive '%TOOL_DIR%\esptool.zip' -DestinationPath '%TOOL_DIR%' -Force; Get-ChildItem -Path '%TOOL_DIR%' -Filter 'esptool.exe' -Recurse | Select-Object -First 1 | ForEach-Object { Copy-Item $_.FullName '%TOOL_DIR%\esptool.exe' -Force }; Remove-Item '%TOOL_DIR%\esptool.zip' -Force -ErrorAction SilentlyContinue"
set "ESPTOOL=%TOOL_DIR%\esptool.exe"

:ESPTOOL_FOUND
echo [OK] Active ESP32 Flasher: %ESPTOOL%
echo.

set "BIN_FILE=%~dp0firmware\smart_hospital_all_in_one.bin"

if not exist "%BIN_FILE%" (
    echo.
    echo =========================================================================
    echo [ERROR] Firmware binary not found at %BIN_FILE%!
    echo Please make sure you extracted the ZIP file completely.
    echo =========================================================================
    echo.
    pause
    exit /b 1
)

echo Scanning for connected USB serial devices...
set "DETECTED_PORTS="
for /f "tokens=*" %%p in ('%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe -NoProfile -Command "[System.IO.Ports.SerialPort]::GetPortNames() -join ' '"') do set "DETECTED_PORTS=%%p"

if not "%DETECTED_PORTS%"=="" (
    echo [FOUND] Connected COM Ports: %DETECTED_PORTS%
) else (
    echo [NOTICE] No COM port detected yet.
    echo          Please plug your ESP32 into a USB port on this laptop.
)

echo.
echo NOTE: If upload displays "Connecting........_____.....",
echo       HOLD the physical "BOOT" button on your ESP32 board for 2 seconds!
echo.

set "COMPORT="
set /p "COMPORT=Enter your ESP32 COM port (e.g. COM3, COM4) or press ENTER for Auto: "

if defined COMPORT set "COMPORT=%COMPORT: =%"

echo.
echo [STARTING] Flashing Smart Hospital Firmware to ESP32...
echo Please do not unplug the USB cable while flashing...
echo.

if not defined COMPORT (
    "%ESPTOOL%" --chip esp32 --baud 921600 write_flash -z 0x0 "%BIN_FILE%"
) else (
    "%ESPTOOL%" --chip esp32 --port %COMPORT% --baud 921600 write_flash -z 0x0 "%BIN_FILE%"
)

if errorlevel 1 goto FLASH_FAILED

echo.
echo =========================================================================
echo [CONGRATULATIONS] ESP32 Programmed and Active!
echo =========================================================================
echo 1. Your 16x2 LCD should now display: "Smart Hospital / Bed 04"
echo 2. Access Point "Smart-Hospital-Bed04" (pass: hospital123) is broadcasting.
echo 3. Live Cloud Web Dashboard: https://smart-hospital-web.vercel.app
echo =========================================================================
goto FINISHED

:FLASH_FAILED
echo.
echo =========================================================================
echo [TROUBLESHOOTING TIPS]
echo 1. Make sure your USB cable is a DATA cable.
echo 2. Check Device Manager to verify the correct COM port.
echo 3. When you see "Connecting........_____.....", HOLD the "BOOT" button on
echo    the ESP32 board for 2 seconds.
echo =========================================================================
goto FINISHED

:FINISHED
echo.
pause
