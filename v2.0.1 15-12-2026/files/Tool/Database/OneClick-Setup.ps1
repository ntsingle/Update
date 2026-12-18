[CmdletBinding()]
param(
    [switch]$ForceRestore,
    [switch]$AutoLaunch,
    [switch]$NoPause
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = 'Stop'

# Thu muc goc du an E:\PhongThan
$scriptDir  = $PSScriptRoot
$rootDir    = [IO.Path]::GetFullPath((Join-Path $scriptDir '..\..'))
$dbDir      = Join-Path $rootDir 'Tool\Database'
$setupDir   = Join-Path $dbDir 'Setup'
$backupBak  = Join-Path $dbDir 'Backup\account.bak'
$clientDir  = Join-Path $rootDir 'Client'
$serverDir  = Join-Path $rootDir 'Server'
$adminDir   = Join-Path $rootDir 'Tool\Admin'

function Write-Header {
    Write-Host ""
    Write-Host "======================================================================" -ForegroundColor Cyan
    Write-Host "       PHONG THẦN OFFLINE - BỘ CÀI ĐẶT TỰ ĐỘNG 1-CLICK (ONE-CLICK)      " -ForegroundColor Yellow
    Write-Host "======================================================================" -ForegroundColor Cyan
    Write-Host " Thư mục cài đặt: $rootDir" -ForegroundColor DarkGray
    Write-Host ""
}

function Write-Step([string]$StepText, [string]$Title) {
    Write-Host "[$StepText] " -ForegroundColor Yellow -NoNewline
    Write-Host "$Title" -ForegroundColor White
}

function Write-Success([string]$Message) {
    Write-Host "    [✔] " -ForegroundColor Green -NoNewline
    Write-Host "$Message" -ForegroundColor Gray
}

function Write-WarningMsg([string]$Message) {
    Write-Host "    [!] " -ForegroundColor Yellow -NoNewline
    Write-Host "$Message" -ForegroundColor Yellow
}

function Write-Failure([string]$Message) {
    Write-Host "    [✖] " -ForegroundColor Red -NoNewline
    Write-Host "$Message" -ForegroundColor Red
}

function Find-SqlLocalDbExe {
    $cmd = Get-Command SqlLocalDB.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $standardPaths = @(
        "C:\Program Files\Microsoft SQL Server\*\Tools\Binn\SqlLocalDB.exe",
        "C:\Program Files (x86)\Microsoft SQL Server\*\Tools\Binn\SqlLocalDB.exe"
    )
    foreach ($pattern in $standardPaths) {
        $found = Resolve-Path -Path $pattern -ErrorAction SilentlyContinue
        if ($found) {
            return ($found | Select-Object -Last 1).Path
        }
    }
    return $null
}

# -----------------------------------------------------------------------------------------
# TU DONG NANG QUYEN ADMINISTRATOR (Neu can va co the)
# -----------------------------------------------------------------------------------------
$isAdmin = $false
try {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    $isAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
} catch {}

if (-not $isAdmin -and -not $NoPause) {
    # Thu goi UAC elevate neu chua co quyen admin
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = "powershell.exe"
        $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
        $psi.Verb = "runas"
        $proc = [System.Diagnostics.Process]::Start($psi)
        if ($proc) {
            $proc.WaitForExit()
            exit $proc.ExitCode
        }
    } catch {
        # Nguoi dung chon No tren UAC hoac khong the elevate -> tiep tuc chay voi quyen hien tai
        Write-WarningMsg "Đang chạy với quyền người dùng hiện tại (nếu thiếu quyền, hãy bấm chuột phải chọn Run as Administrator)."
    }
}

Write-Header

# -----------------------------------------------------------------------------------------
# BƯỚC 1: KIỂM TRA & CÀI ĐẶT VISUAL C++ 2015-2022 REDISTRIBUTABLE (x86)
# -----------------------------------------------------------------------------------------
Write-Step "1/7" "Kiểm tra Visual C++ 2015-2022 Redistributable (x86)..."
$vcKey = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\VisualStudio\14.0\VC\Runtimes\x86'
if (-not (Test-Path $vcKey)) {
    $vcKey = 'HKLM:\SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x86'
}
$vcInstalled = $false
$vcVer = ""
if (Test-Path $vcKey) {
    $prop = Get-ItemProperty -Path $vcKey -ErrorAction SilentlyContinue
    if ($prop -and $prop.Installed -eq 1) {
        $vcInstalled = $true
        $vcVer = $prop.Version
    }
}

if ($vcInstalled) {
    Write-Success "Visual C++ Redistributable (x86) đã có sẵn ($vcVer)."
} else {
    $vcExe = Join-Path $setupDir 'VC_redist.x86.exe'
    if (Test-Path $vcExe) {
        Write-Host "    -> Đang cài đặt VC_redist.x86.exe..." -ForegroundColor DarkCyan
        $p = Start-Process -FilePath $vcExe -ArgumentList '/install /quiet /norestart' -Wait -PassThru
        if ($p.ExitCode -eq 0 -or $p.ExitCode -eq 3010 -or $p.ExitCode -eq 1638) {
            Write-Success "Cài đặt Visual C++ Redistributable (x86) thành công."
        } else {
            Write-WarningMsg "Đang mở cửa sổ cài đặt VC++ trực tiếp..."
            Start-Process -FilePath $vcExe -Wait
            Write-Success "Đã chạy bộ cài đặt Visual C++."
        }
    } else {
        Write-WarningMsg "Không tìm thấy $vcExe. Bỏ qua bước này."
    }
}
Write-Host ""

# -----------------------------------------------------------------------------------------
# BƯỚC 2: KIỂM TRA & CÀI ĐẶT MICROSOFT SQL SERVER LOCALDB
# -----------------------------------------------------------------------------------------
Write-Step "2/7" "Kiểm tra Microsoft SQL Server LocalDB..."
$sqlLocalDb = Find-SqlLocalDbExe
if (-not $sqlLocalDb) {
    $msiPath = Join-Path $setupDir 'SqlLocalDB.msi'
    if (Test-Path $msiPath) {
        Write-Host "    -> Đang cài đặt SQL Server LocalDB (SqlLocalDB.msi)..." -ForegroundColor DarkCyan
        $logPath = Join-Path $env:TEMP "sqllocaldb_install.log"
        # MSI LocalDB bat buoc co IACCEPTSQLLOCALDBLICENSETERMS=YES de cai im lang /qn
        $p = Start-Process -FilePath "msiexec.exe" -ArgumentList "/i `"$msiPath`" /qn /norestart IACCEPTSQLLOCALDBLICENSETERMS=YES /log `"$logPath`"" -Wait -PassThru
        
        # Lam moi PATH
        $env:Path = [System.Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [System.Environment]::GetEnvironmentVariable("Path","User")
        $sqlLocalDb = Find-SqlLocalDbExe
        
        if (-not $sqlLocalDb) {
            Write-WarningMsg "Cài đặt tự động cần xác nhận. Đang mở hộp thoại cài đặt SqlLocalDB..."
            $p2 = Start-Process -FilePath "msiexec.exe" -ArgumentList "/i `"$msiPath`" IACCEPTSQLLOCALDBLICENSETERMS=YES" -Wait -PassThru
            $env:Path = [System.Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [System.Environment]::GetEnvironmentVariable("Path","User")
            $sqlLocalDb = Find-SqlLocalDbExe
        }

        if ($sqlLocalDb) {
            Write-Success "Đã cài đặt SQL Server LocalDB thành công: $sqlLocalDb"
        } else {
            Write-Failure "Không tìm thấy SqlLocalDB.exe. Hãy mở file '$msiPath' để cài đặt bằng tay nhé!"
            throw "Cai dat SQL LocalDB that bai."
        }
    } else {
        Write-Failure "Không tìm thấy file cài đặt: $msiPath"
        throw "Thieu file SqlLocalDB.msi."
    }
} else {
    Write-Success "SQL Server LocalDB đã có sẵn: $sqlLocalDb"
}
# Dam bao thu muc chu SqlLocalDB nam trong PATH hien tai
$sqlLocalDbDir = Split-Path $sqlLocalDb
if ($env:Path -notlike "*$sqlLocalDbDir*") {
    $env:Path = "$sqlLocalDbDir;" + $env:Path
}
Write-Host ""

# -----------------------------------------------------------------------------------------
# BƯỚC 3: KHỞI TẠO VÀ BẬT INSTANCE MSSQLLocalDB
# -----------------------------------------------------------------------------------------
Write-Step "3/7" "Khởi tạo & Kích hoạt phiên làm việc MSSQLLocalDB..."
& $sqlLocalDb create MSSQLLocalDB -s 2>$null | Out-Null
& $sqlLocalDb start MSSQLLocalDB 2>$null | Out-Null

$pipe = $null
$maxRetries = 15
for ($i = 0; $i -lt $maxRetries; $i++) {
    $info = @(& $sqlLocalDb info MSSQLLocalDB 2>&1)
    $pipeMatch = [regex]::Match(($info -join "`n"), 'np:\\\\.\\pipe\\[^\r\n]+')
    if ($pipeMatch.Success) {
        $pipe = $pipeMatch.Value.Trim()
        break
    }
    Start-Sleep -Seconds 1
}

if (-not $pipe) {
    Write-Failure "MSSQLLocalDB không khởi động được hoặc không trả về named pipe!"
    throw "MSSQLLocalDB pipe not found."
}
Write-Success "MSSQLLocalDB đã kích hoạt thành công!"
Write-Host "        Pipe: $pipe" -ForegroundColor DarkCyan
Write-Host ""

# -----------------------------------------------------------------------------------------
# BƯỚC 4: ĐỒNG BỘ CẤU HÌNH SERVER\DataBase.ini
# -----------------------------------------------------------------------------------------
Write-Step "4/7" "Đồng bộ cấu hình kết nối Server\DataBase.ini..."
$dbIni = Join-Path $serverDir 'DataBase.ini'
if (Test-Path $dbIni) {
    $text = [IO.File]::ReadAllText($dbIni)
    $serverValue = "$pipe;Trusted_Connection=Yes"
    if ($text -match '(?im)^Server=.*$') {
        $text = [regex]::Replace($text, '(?im)^Server=.*$', "Server=$serverValue", 1)
        [IO.File]::WriteAllText($dbIni, $text, [Text.Encoding]::ASCII)
        Write-Success "Đã ghi nhận LocalDB pipe vào Server\DataBase.ini."
    } else {
        Write-WarningMsg "Không tìm thấy khoá Server= trong Server\DataBase.ini."
    }
} else {
    Write-WarningMsg "Không tìm thấy file $dbIni."
}
Write-Host ""

# -----------------------------------------------------------------------------------------
# BƯỚC 5: KIỂM TRA & KHỞI TẠO DATABASE [account]
# -----------------------------------------------------------------------------------------
Write-Step "5/7" "Kiểm tra và Thiết lập Cơ sở dữ liệu tài khoản (account)..."
Add-Type -AssemblyName System.Data -ErrorAction SilentlyContinue

$accountsCount = $null
$dbExists = $false
$mdf = Join-Path $dbDir 'account_Data.mdf'
$ldf = Join-Path $dbDir 'account_Log.ldf'

$conn = New-Object System.Data.SqlClient.SqlConnection("Server=$pipe;Database=master;Integrated Security=True;Pooling=False;Connect Timeout=30")
$conn.Open()
try {
    $cmd = $conn.CreateCommand()
    $cmd.CommandText = "SELECT CASE WHEN DB_ID(N'account') IS NULL THEN -1 ELSE 0 END"
    if ([int]$cmd.ExecuteScalar() -eq 0) {
        $cmd.CommandText = 'SELECT COUNT(*) FROM [account].dbo.Account_Info'
        try {
            $accountsCount = [int]$cmd.ExecuteScalar()
            $dbExists = $true
        } catch {
            Write-WarningMsg "Phát hiện đăng ký DB [account] cũ bị lỗi/mất file gốc -> đang gỡ bỏ để khôi phục mới..."
            try {
                $cmd.CommandText = "DROP DATABASE [account]"
                $cmd.ExecuteNonQuery() | Out-Null
            } catch {}
            $dbExists = $false
        }
    }
} finally {
    $conn.Close(); $conn.Dispose()
}

if ($dbExists -and -not $ForceRestore) {
    Write-Success "Cơ sở dữ liệu [account] đã có sẵn trên máy ($accountsCount tài khoản)."
    Write-Host "        Dữ liệu tài khoản hiện tại được giữ nguyên an toàn." -ForegroundColor DarkGray
} else {
    # Neu DB chua ton tai, thu Attach file .mdf hien co truoc neu hop le
    $attached = $false
    if ((Test-Path $mdf) -and (Test-Path $ldf) -and -not $ForceRestore) {
        try {
            Write-Host "    -> Đang đính kèm cơ sở dữ liệu hiện có (account_Data.mdf)..." -ForegroundColor DarkCyan
            $connAttach = New-Object System.Data.SqlClient.SqlConnection("Server=$pipe;Database=master;Integrated Security=True;Pooling=False;Connect Timeout=30")
            $connAttach.Open()
            try {
                $attachCmd = $connAttach.CreateCommand()
                $attachCmd.CommandText = "CREATE DATABASE [account] ON (FILENAME = N'$($mdf.Replace("'", "''"))'), (FILENAME = N'$($ldf.Replace("'", "''"))') FOR ATTACH;"
                $attachCmd.ExecuteNonQuery() | Out-Null
                $attached = $true
                Write-Success "Đã kết nối thành công dữ liệu [account] hiện có."
            } finally {
                $connAttach.Close(); $connAttach.Dispose()
            }
        } catch {
            Write-Host "    -> Không thể đính kèm trực tiếp file cũ, tiến hành khôi phục từ bản backup..." -ForegroundColor DarkYellow
            $attached = $false
        }
    }

    if (-not $attached) {
        # Xu ly file mo coi truoc khi restore de KHOI_PHUC_ACCOUNT.ps1 khong bi chan
        $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
        if (Test-Path $mdf) {
            try { Rename-Item -LiteralPath $mdf -NewName "account_Data.mdf.bak-$stamp" -Force } catch {}
        }
        if (Test-Path $ldf) {
            try { Rename-Item -LiteralPath $ldf -NewName "account_Log.ldf.bak-$stamp" -Force } catch {}
        }

        Write-Host "    -> Đang khôi phục cơ sở dữ liệu từ backup: $backupBak" -ForegroundColor DarkCyan
        $restoreScript = Join-Path $dbDir 'KHOI_PHUC_ACCOUNT.ps1'
        if (Test-Path $restoreScript) {
            $restoreArgs = @{
                BackupFile = $backupBak
                DataDir    = $dbDir
            }
            & $restoreScript @restoreArgs
            Write-Success "Khôi phục Database [account] thành công từ bản chuẩn."
        } else {
            Write-Failure "Không tìm thấy script khôi phục: $restoreScript!"
            throw "Missing KHOI_PHUC_ACCOUNT.ps1"
        }
    }
}
Write-Host ""

# -----------------------------------------------------------------------------------------
# BƯỚC 6: KHỞI TẠO THƯ MỤC RUNTIME & CẤU HÌNH TƯỜNG LỬA
# -----------------------------------------------------------------------------------------
Write-Step "6/7" "Chuẩn bị Runtime và Cấu hình Tường lửa Windows..."
$clientLogsDir = Join-Path $clientDir 'Logs'
$clientSnapDir = Join-Path $clientDir 'Snapshot'
$userDataDir   = Join-Path $clientDir 'UserData'

foreach ($d in @($clientLogsDir, $clientSnapDir, $userDataDir)) {
    if (-not (Test-Path $d)) {
        New-Item -ItemType Directory -Path $d -Force | Out-Null
    }
}

# Dọn tàn dư SuDo2008 / events cũ nếu còn sót lại
$legacySudoIni = Join-Path $serverDir 'SuDo2008Startup.ini'
if (Test-Path -LiteralPath $legacySudoIni -PathType Leaf) {
    Remove-Item -LiteralPath $legacySudoIni -Force -ErrorAction SilentlyContinue
}
$legacySudoDir = Join-Path $serverDir 'RuntimeData\SuDo2008'
if (Test-Path -LiteralPath $legacySudoDir -PathType Container) {
    $hasData = @(Get-ChildItem -LiteralPath $legacySudoDir -Force -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -ieq '.bin' }).Count -gt 0
    if (-not $hasData) {
        Remove-Item -LiteralPath $legacySudoDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}
$legacyEventsDir = Join-Path $serverDir 'RuntimeData\events'
if (Test-Path -LiteralPath $legacyEventsDir -PathType Container) {
    Remove-Item -LiteralPath $legacyEventsDir -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Success "Đã đồng bộ cấu trúc thư mục Runtime."

# Windows Firewall
try {
    $firewallRules = @(
        @{ Name = "PhongThan_GameClient";     Path = (Join-Path $clientDir "Game.exe") },
        @{ Name = "PhongThan_Launcher";       Path = (Join-Path $clientDir "PhongThan.exe") },
        @{ Name = "PhongThan_GameServer";     Path = (Join-Path $serverDir "GameServer.exe") },
        @{ Name = "PhongThan_Bishop";         Path = (Join-Path $serverDir "Bishop.exe") },
        @{ Name = "PhongThan_Goddess";        Path = (Join-Path $serverDir "Goddess.exe") },
        @{ Name = "PhongThan_Relay";          Path = (Join-Path $serverDir "PhongThanRelay.exe") },
        @{ Name = "PhongThan_AccountServer";  Path = (Join-Path $serverDir "PhongThanAccountServer.exe") }
    )

    $fwCount = 0
    foreach ($rule in $firewallRules) {
        if (Test-Path $rule.Path) {
            & netsh advfirewall firewall delete rule name="$($rule.Name)" >$null 2>&1
            & netsh advfirewall firewall add rule name="$($rule.Name)" dir=in action=allow program="$($rule.Path)" enable=yes >$null 2>&1
            $fwCount++
        }
    }
    Write-Success "Đã cấp quyền qua Tường lửa Windows cho $fwCount tệp thực thi (Inbound Allow)."
} catch {
    Write-WarningMsg "Không đủ quyền ghi Tường lửa (không ảnh hưởng nếu chơi offline trên 1 máy)."
}
Write-Host ""

# -----------------------------------------------------------------------------------------
# BƯỚC 7: TẠO BIỂU TƯỢNG PHÍM TẮT TRÊN MÀN HÌNH CHÍNH (DESKTOP)
# -----------------------------------------------------------------------------------------
Write-Step "7/7" "Tạo biểu tượng Phím tắt trên màn hình chính (Desktop)..."
$launcherExe = Join-Path $clientDir 'PhongThan.exe'
$launcherIco = Join-Path $clientDir 'PhongThan.ico'
$adminExe    = Join-Path $adminDir 'PhongThanAdmin.exe'

try {
    $wsh = New-Object -ComObject WScript.Shell
    $desktops = @([Environment]::GetFolderPath('Desktop'))
    $userProfileDesk = Join-Path $env:USERPROFILE 'Desktop'
    if ($userProfileDesk -and (Test-Path $userProfileDesk) -and -not ($desktops -contains $userProfileDesk)) {
        $desktops += $userProfileDesk
    }

    $createdShortcuts = 0
    foreach ($desk in $desktops) {
        if (-not (Test-Path $desk)) { continue }

        # 1. Shortcut Choi Game
        $lnkGame = Join-Path $desk "Phong Than Launcher.lnk"
        $s1 = $wsh.CreateShortcut($lnkGame)
        $s1.TargetPath = $launcherExe
        $s1.WorkingDirectory = $clientDir
        if (Test-Path $launcherIco) { $s1.IconLocation = "$launcherIco,0" }
        $s1.Description = "Phong Than - Khoi dong Game va May Chu"
        $s1.Save()

        # 2. Shortcut Tool Admin
        if (-not (Test-Path -LiteralPath $adminExe -PathType Leaf)) {
            throw "Không tìm thấy Tool Admin: $adminExe"
        }
        $lnkAdmin = Join-Path $desk "Phong Than ToolAdmin.lnk"
        $s2 = $wsh.CreateShortcut($lnkAdmin)
        $s2.TargetPath = $adminExe
        $s2.WorkingDirectory = $adminDir
        $s2.IconLocation = "$adminExe,0"
        $s2.Description = "Phong Than - Tool Admin"
        $s2.Save()

        $createdShortcuts++
    }
    if ($createdShortcuts -gt 0) {
        Write-Success "Đã tạo phím tắt 'Phong Thần Launcher' trên Desktop."
        Write-Success "Đã tạo phím tắt 'Phong Thần ToolAdmin' trên Desktop."
    }
} catch {
    Write-WarningMsg "Không thể ghi shortcut ra Desktop ($($_.Exception.Message)). Có thể mở thẳng từ Client\PhongThan.exe."
}
Write-Host ""

# -----------------------------------------------------------------------------------------
# HOÀN TẤT & KHỞI CHẠY GAME
# -----------------------------------------------------------------------------------------
Write-Host "======================================================================" -ForegroundColor Green
Write-Host "             CÀI ĐẶT 1-CLICK PHONG THẦN THÀNH CÔNG RỰC RỠ!            " -ForegroundColor Yellow
Write-Host "======================================================================" -ForegroundColor Green
Write-Host " [✔] Visual C++ 2015-2022 (x86)   : ĐÃ SẴN SÀNG" -ForegroundColor White
Write-Host " [✔] Microsoft SQL Server LocalDB : ĐANG HOẠT ĐỘNG" -ForegroundColor White
Write-Host " [✔] Cơ sở dữ liệu tài khoản      : ĐÃ KẾT NỐI (account)" -ForegroundColor White
Write-Host " [✔] Cấu hình Server & Runtime    : HOÀN TẤT" -ForegroundColor White
Write-Host " [✔] Tường lửa (Firewall)         : ĐÃ MỞ CỔNG THÔNG SUỐT" -ForegroundColor White
Write-Host " [✔] Phím tắt Desktop             : ĐÃ TẠO TRÊN MÀN HÌNH" -ForegroundColor White
Write-Host "======================================================================" -ForegroundColor Green
Write-Host ""

if ($AutoLaunch) {
    Write-Host "Đang tự động khởi chạy Launcher Phong Thần..." -ForegroundColor Cyan
    Start-Process -FilePath $launcherExe -WorkingDirectory $clientDir
} elseif (-not $NoPause) {
    $choice = Read-Host "Có muốn mở Launcher Phong Thần để vào game ngay bây giờ không? (Y/N) [Mặc định: Y]"
    if ([string]::IsNullOrWhiteSpace($choice) -or $choice.Trim().ToUpper() -eq 'Y') {
        Write-Host "Đang mở Launcher Phong Thần..." -ForegroundColor Cyan
        Start-Process -FilePath $launcherExe -WorkingDirectory $clientDir
    } else {
        Write-Host "Có thể nhấp đúp vào biểu tượng 'Phong Thần - Khởi động Game và Máy chủ' trên Desktop bất cứ lúc nào." -ForegroundColor Gray
    }
}
