@echo off
chcp 65001 >nul
setlocal EnableDelayedExpansion
cd /d "%~dp0"

set WIPE=0
if /I "%~1"=="--wipe" set WIPE=1
if /I "%~1"=="--help" goto :usage
if /I "%~1"=="-h" goto :usage

set IMG=images
for %%f in (boot.img dtbo.img vendor_boot.img vbmeta.img vbmeta_system.img system.img system_ext.img product.img vendor.img odm.img) do (
    if not exist "%IMG%\%%f" (
        echo [ERROR] Missing image: %IMG%\%%f
        exit /b 1
    )
)

where fastboot >nul 2>&1
if errorlevel 1 (
    echo [ERROR] fastboot not found in PATH. Install Android platform-tools first.
    exit /b 1
)

echo ================================
echo  Xiaomi Pad 5 Pro 12.4 (dagu)
echo  PixelOS 17 QPR2 fastboot flasher
echo ================================
echo.

echo [0/5] Checking device...
where adb >nul 2>&1
if not errorlevel 1 (
    adb devices | findstr /R /C:"device$" >nul && (
        echo Device in Android detected, rebooting to bootloader...
        adb reboot bootloader
        timeout /t 8 /nobreak >nul
    )
)

echo Waiting for fastboot device...
set FASTBOOT_OK=0
for /L %%i in (1,1,30) do (
    if "!FASTBOOT_OK!"=="0" (
        fastboot devices 2>nul | findstr /R "[0-9a-fA-F]" >nul && set FASTBOOT_OK=1
        if "!FASTBOOT_OK!"=="0" timeout /t 2 /nobreak >nul
    )
)
if not "%FASTBOOT_OK%"=="1" (
    echo [ERROR] No fastboot device found. Put the tablet into bootloader mode ^(Vol-Down + Power^) and check USB cable/driver.
    exit /b 1
)

echo.
echo [1/5] Flashing bootloader partitions ^(slot a^): boot / dtbo / vendor_boot / vbmeta...
fastboot --set-active=a >nul 2>&1
fastboot flash boot_a %IMG%\boot.img || goto :fail
fastboot flash dtbo_a %IMG%\dtbo.img || goto :fail
fastboot flash vendor_boot_a %IMG%\vendor_boot.img || goto :fail
fastboot flash vbmeta_a %IMG%\vbmeta.img || goto :fail
fastboot flash vbmeta_system_a %IMG%\vbmeta_system.img || goto :fail

echo.
echo [2/5] Rebooting to fastbootd...
fastboot reboot fastboot
timeout /t 10 /nobreak >nul
set IN_FD=0
for /L %%i in (1,1,40) do (
    if "!IN_FD!"=="0" (
        fastboot devices 2>nul | findstr /R "fastbootd" >nul && set IN_FD=1
        if "!IN_FD!"=="0" timeout /t 2 /nobreak >nul
    )
)
if not "%IN_FD%"=="1" (
    echo [ERROR] Failed to enter fastbootd. Try: adb reboot fastboot, then run again.
    exit /b 1
)

echo.
echo [3/5] Flashing logical partitions ^(slot a^): system / system_ext / product / vendor / odm...
fastboot flash system_a %IMG%\system.img || goto :fail
fastboot flash system_ext_a %IMG%\system_ext.img || goto :fail
fastboot flash product_a %IMG%\product.img || goto :fail
fastboot flash vendor_a %IMG%\vendor.img || goto :fail
fastboot flash odm_a %IMG%\odm.img || goto :fail

if "%WIPE%"=="1" (
    echo.
    echo [4/5] Formatting userdata ^(f2fs with encrypt feature^)...
    fastboot format userdata
    if errorlevel 1 (
        echo    format userdata failed, trying erase userdata...
        fastboot erase userdata
        fastboot erase metadata
    )
)

echo.
echo [5/5] Rebooting...
fastboot reboot
echo.
echo Done. First boot takes ~40-90 seconds ^(boot animation -^> Setup Wizard^).
echo For adb: tap "Allow USB debugging" on the device.
echo If it boots into recovery: re-run with --wipe ^(fastboot format userdata^).
exit /b 0

:fail
echo.
echo [ERROR] A fastboot command failed. Check the device state and USB connection, then retry.
exit /b 1

:usage
echo Usage: flash_all.bat [--wipe]
echo   --wipe   reformat userdata ^(required for first install / switching ROM^)
exit /b 0
