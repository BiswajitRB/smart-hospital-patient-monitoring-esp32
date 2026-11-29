@echo off
setlocal
title ESP32 Smart Hospital - Compile and Upload Tool

echo =========================================================================
echo       APOLLO SMART HOSPITAL - 1-CLICK ESP32 FIRMWARE UPLOADER
echo =========================================================================
echo This tool compiles and flashes the Smart Hospital firmware directly.
echo =========================================================================
echo.

set "GLOBAL_CLI=%LOCALAPPDATA%\ArduinoCLI\arduino-cli.exe"
set "LOCAL_CLI=%~dp0tools\arduino-cli.exe"

set "CLI="
if exist "%LOCAL_CLI%" set "CLI=%LOCAL_CLI%"
if defined CLI goto CHECK_SKETCH

if exist "%GLOBAL_CLI%" set "CLI=%GLOBAL_CLI%"
if defined CLI goto CHECK_SKETCH

if exist "%LOCALAPPDATA%\Programs\Arduino IDE\resources\app\lib\backend\resources\arduino-cli.exe" (
    set "CLI=%LOCALAPPDATA%\Programs\Arduino IDE\resources\app\lib\backend\resources\arduino-cli.exe"
    goto CHECK_SKETCH
)

if exist "C:\Program Files\Arduino IDE\resources\app\lib\backend\resources\arduino-cli.exe" (
    set "CLI=C:\Program Files\Arduino IDE\resources\app\lib\backend\resources\arduino-cli.exe"
    goto CHECK_SKETCH
)

for /f "delims=" %%i in ('where arduino-cli 2^>nul') do (
    set "CLI=%%i"
    goto CHECK_SKETCH
)

echo [INFO] Searching for Arduino engine downloaded by Step 1.
for /f "delims=" %%f in ('powershell -NoProfile -Command "Get-ChildItem -Path $env:LOCALAPPDATA -Filter 'arduino-cli.exe' -Recurse -ErrorAction SilentlyContinue | Select-Object -ExpandProperty FullName -First 1"') do set "CLI=%%f"

if defined CLI goto CHECK_SKETCH

echo [INFO] Auto-fetching standalone portable engine.
if not exist "%LOCALAPPDATA%\ArduinoCLI" mkdir "%LOCALAPPDATA%\ArduinoCLI"
powershell -NoProfile -Command "[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; Invoke-WebRequest -Uri 'https://downloads.arduino.cc/arduino-cli/arduino-cli_latest_Windows_64bit.zip' -OutFile '%LOCALAPPDATA%\ArduinoCLI\cli.zip'; Expand-Archive '%LOCALAPPDATA%\ArduinoCLI\cli.zip' -DestinationPath '%LOCALAPPDATA%\ArduinoCLI' -Force; Get-ChildItem -Path '%LOCALAPPDATA%\ArduinoCLI' -Filter 'arduino-cli.exe' -Recurse | Select-Object -First 1 | ForEach-Object { Copy-Item $_.FullName '%LOCALAPPDATA%\ArduinoCLI\arduino-cli.exe' -Force }; Remove-Item '%LOCALAPPDATA%\ArduinoCLI\cli.zip' -Force -ErrorAction SilentlyContinue"

if exist "%LOCALAPPDATA%\ArduinoCLI\arduino-cli.exe" set "CLI=%LOCALAPPDATA%\ArduinoCLI\arduino-cli.exe"

if not defined CLI goto ENGINE_NOT_FOUND

:CHECK_SKETCH
echo [OK] Active Arduino Engine: %CLI%
echo.

set "SKETCH_PATH=%~dp0Smart_Hospital_ESP32"

if exist "%SKETCH_PATH%" goto CHECK_CORE

echo.
echo =========================================================================
echo [WARNING] The sketch folder 'Smart_Hospital_ESP32' was not found!
echo This happens if you run directly inside a ZIP file without extracting it.
echo.
echo PLEASE DO THIS:
echo 1. Right-click the downloaded zip file in Downloads
echo 2. Click 'Extract All' and click 'Extract'
echo 3. Open the extracted folder and run this file again!
echo =========================================================================
echo.
pause
exit /b 1

:CHECK_CORE
set ESP32_URL=https://raw.githubusercontent.com/espressif/arduino-esp32/gh-pages/package_esp32_index.json

echo [1/3] Checking ESP32 Board Core installation...
"%CLI%" core list | findstr /i "esp32:esp32" >nul 2>nul
if errorlevel 1 goto INSTALL_MISSING_CORE
echo [OK] ESP32 Core platform is already installed.
goto START_COMPILE

:INSTALL_MISSING_CORE
echo [INFO] ESP32 Board Core not detected on this laptop.
echo [INFO] Auto-installing ESP32 Core v3.0.7 and libraries (please wait ~1 minute)...
echo.
"%CLI%" core update-index --additional-urls %ESP32_URL%
"%CLI%" core install esp32:esp32@3.0.7 --additional-urls %ESP32_URL%
"%CLI%" lib install "LiquidCrystal"
"%CLI%" lib install "SparkFun MAX3010x Pulse and Proximity Sensor Library"
"%CLI%" lib install "DallasTemperature"
"%CLI%" lib install "OneWire"
"%CLI%" lib install "HX711"
echo.
echo [OK] Core and libraries successfully installed.
echo.

:START_COMPILE
echo [2/3] Compiling ESP32 sketch with HX711, MAX30102, DS18B20...
"%CLI%" compile --fqbn esp32:esp32:esp32 "%SKETCH_PATH%"

if errorlevel 1 goto COMPILE_FAILED

echo.
echo [SUCCESS] Firmware compiled cleanly into binary!
echo.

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

if not defined COMPORT goto UPLOAD_AUTO
goto UPLOAD_MANUAL

:UPLOAD_AUTO
echo [3/3] Auto-detecting port and uploading firmware...
"%CLI%" upload --fqbn esp32:esp32:esp32 "%SKETCH_PATH%"
goto CHECK_UPLOAD_RESULT

:UPLOAD_MANUAL
echo [3/3] Uploading firmware to ESP32 on %COMPORT%...
"%CLI%" upload -p %COMPORT% --fqbn esp32:esp32:esp32 "%SKETCH_PATH%"
goto CHECK_UPLOAD_RESULT

:CHECK_UPLOAD_RESULT
if errorlevel 1 goto UPLOAD_FAILED

echo.
echo =========================================================================
echo [CONGRATULATIONS] ESP32 Programmed and Active!
echo =========================================================================
echo 1. Your 16x2 LCD should now display: "Smart Hospital / Bed 04"
echo 2. Access Point "Smart-Hospital-Bed04" (pass: hospital123) is broadcasting.
echo 3. Live Cloud Web Dashboard: https://smart-hospital-web.vercel.app
echo =========================================================================
goto FINISHED

:ENGINE_NOT_FOUND
echo.
echo =========================================================================
echo [ERROR] arduino-cli.exe engine could not be initialized!
echo Please ensure this laptop has an active internet connection.
echo =========================================================================
echo.
pause
exit /b 1

:COMPILE_FAILED
echo.
echo =========================================================================
echo [ERROR] Compilation failed!
echo Please ensure '1_install_esp32_and_libraries.bat' finished successfully.
echo =========================================================================
echo.
pause
exit /b 1

:UPLOAD_FAILED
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
