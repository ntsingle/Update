@echo off
title AUTO SETUP PHONG THAN ONLINE

cd /d "%~dp0..\.."
set "ROOT_DIR=%CD%"
set "DB_DIR=%~dp0"

echo ===================================================
echo   DANG TIEN HANH CAI DAT TU DONG 1-CLICK...
echo ===================================================
echo.

:: 1. KIEM TRA VA BAT BUOC CAI DAT SQL LOCALDB
echo [1/3] Kiem tra SQL LocalDB...
where sqllocaldb >nul 2>&1
if %ERRORLEVEL% NEQ 0 (
    echo     [!] Chua co SQL LocalDB tren may. Tien hanh cai dat...
    if exist "%DB_DIR%Setup\SqlLocalDB.msi" (
        echo     =^> Dang mo file SqlLocalDB.msi. Vui long bam Next de cai dat hoan tat!
        msiexec /i "%DB_DIR%Setup\SqlLocalDB.msi"
        echo.
        echo     ---------------------------------------------------
        echo     [?] HAY DAM BAO BAN DA CAI DAT XONG SQL LOCALDB!
        echo     ---------------------------------------------------
        pause
    ) else (
        echo     [X] Khong tim thay file Tool\Database\Setup\SqlLocalDB.msi! Vui long kiem tra lai.
        pause
        exit
    )
) else (
    echo     =^> SQL LocalDB da co san tren may. Bo qua buoc cai dat.
)
echo.

:: 2. KHOI TAO MSSQLLOCALDB
echo [2/3] Khoi tao Instance MSSQLLocalDB...
sqllocaldb create MSSQLLocalDB -s >nul 2>&1
sqllocaldb start MSSQLLocalDB >nul 2>&1
echo     =^> Instance MSSQLLocalDB da san sang.
echo.

:: 3. CHAY SCRIPT RESTORE DATABASE
echo [3/3] Kiem tra Database account - chi khoi phuc tu account.bak neu may chua co...
if exist "%DB_DIR%RestoreDB.ps1" (
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%DB_DIR%RestoreDB.ps1" -Force
    if errorlevel 1 (
        echo     [X] Khoi phuc Database that bai. Xem thong bao phia tren.
        pause
        exit /b 1
    )
) else (
    echo     [X] Khong tim thay file RestoreDB.ps1!
)
echo.

echo ===================================================
echo   HOAN THANH CAI DAT THANH CONG!
echo ===================================================
echo.
pause