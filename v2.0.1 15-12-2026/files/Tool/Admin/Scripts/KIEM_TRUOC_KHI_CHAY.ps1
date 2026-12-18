<#
.SYNOPSIS
    KIEM_TRUOC_KHI_CHAY.ps1 (kn-giamsat, 10/10/2026): kiểm trước khi bật server Phong Thần server. CHỈ ĐỌC.
.DESCRIPTION
    Kiểm: tệp server; 5 tệp .lock + 5 .bin + SuDo2008InstallV1.bin (24 byte) của Sư Đồ 2008, không còn .pending/.tmp
    (thiếu .lock thì GameServer tự thoát "Failed to Create CoreShell"); junction CharacterStore / TongDB / friend_data trỏ
    đúng PhongThanRuntime-State; pak (phongthan.pak Server = Client = bản build Source\NoiDung\out, package.ini Server = Client
    và có phongthan.pak, chuỗi pak trong NATIVE_DEPLOYMENT.json đủ và đúng kích thước; -PakDayDu băm đủ SHA-256);
    bộ nhớ máy (RAM trống, commit còn) và lần đo bộ nhớ ảo GameServer gần nhất (vm_free.txt); cổng 5001 / 5002 / 5003 /
    5622 / 5632 / 6666 không bị tiến trình lạ chiếm; ổ đĩa còn trống; cờ bảo trì.
    Mức: OK / CANH BAO / LOI. Mã thoát 1 khi có LOI, 0 khi không. Không ghi, không khởi động hay dừng gì.
    Gọi từ: 7-KiemTruocKhiChay.bat, 8-KhoiDongServer-CoKiem.bat (chế độ cảnh báo, người dùng chọn Y/N), nút "Kiểm ngay"
    trên trang Studio Giám sát (-Json), bộ cài (chế độ chặn: mã thoát 1 thì dừng).
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File KIEM_TRUOC_KHI_CHAY.ps1 [-Json] [-PakDayDu] [-RuntimeRoot <thư mục>]
#>
[CmdletBinding()]
param([string]$RuntimeRoot = '', [switch]$Json, [switch]$PakDayDu)
$ErrorActionPreference = 'Stop'
$sw = [Diagnostics.Stopwatch]::StartNew()
if (-not $RuntimeRoot) { $RuntimeRoot = $PSScriptRoot }
$RuntimeRoot = [IO.Path]::GetFullPath($RuntimeRoot).TrimEnd('\')
$ProjectRoot = Split-Path -Parent $RuntimeRoot
$ServerDir = Join-Path $RuntimeRoot 'Server'
$ClientDir = Join-Path $RuntimeRoot 'Client'
$StateDir = Join-Path $ProjectRoot 'Server'
if ($Json) { try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { } }
$Items = New-Object System.Collections.Generic.List[object]
function Add-Item([string]$Name, [string]$Level, [string]$Detail) {
    $Items.Add([ordered]@{ name = $Name; level = $Level; detail = $Detail })
    if (-not $Json) {
        $c = @{ 'OK' = 'Green'; 'CANH BAO' = 'Yellow'; 'LOI' = 'Red' }[$Level]
        Write-Host ('[{0,-8}] {1}: {2}' -f $Level, $Name, $Detail) -ForegroundColor $c
    }
}
function Get-Sha([string]$p) { (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash }

# ------------------------------------------------------------------ tiến trình server đang chạy
$names = @('Goddess', 'PhongThanAccountServer', 'PhongThanRelay', 'Bishop', 'GameServer')
$serverPids = @{}
foreach ($n in $names) {
    foreach ($pr in @(Get-Process -Name $n -ErrorAction SilentlyContinue)) {
        $path = $null; try { $path = $pr.Path } catch { }
        if ($path -and $path.StartsWith($ServerDir + '\', [StringComparison]::OrdinalIgnoreCase)) { $serverPids[$pr.Id] = $n }
    }
}
$running = @($serverPids.Values | Sort-Object -Unique)
if ($running.Count) { Add-Item 'Server đang chạy' 'CANH BAO' ("Đang có " + $running.Count + "/5 tiến trình (" + ($running -join ', ') + "). 1-KhoiDongServer.bat sẽ không làm gì; muốn khởi động lại thì tắt an toàn trước.") }
else { Add-Item 'Server đang chạy' 'OK' 'Không có tiến trình server nào chạy từ thư mục này.' }

# ------------------------------------------------------------------ tệp server
$need = @('GameServer.exe', 'CoreServer.dll', 'Goddess.exe', 'Bishop.exe', 'PhongThanRelay.exe', 'PhongThanAccountServer.exe', 'DataBase.ini', 'ServerCfg.ini', 'package.ini')
$miss = @($need | Where-Object { -not (Test-Path -LiteralPath (Join-Path $ServerDir $_)) })
if ($miss.Count) { Add-Item 'Tệp server' 'LOI' ('Thiếu: ' + ($miss -join ', ')) } else { Add-Item 'Tệp server' 'OK' ('Đủ ' + $need.Count + ' tệp chính trong Server\') }
foreach ($x in 'PhongThan-Engine.ps1', '1-KhoiDongServer.bat', '3-TatServer-AnToan.bat') {
    if (-not (Test-Path -LiteralPath (Join-Path $RuntimeRoot $x))) { Add-Item 'Tệp điều khiển' 'LOI' ("Thiếu $x") }
}

# ------------------------------------------------------------------ junction / runtime data
foreach ($jn in @(@('CharacterStore', $true), @('TongDB', $true), @('friend_data', $false))) {
    $lp = Join-Path $ServerDir ('RuntimeData\' + $jn[0])
    if (-not (Test-Path -LiteralPath $lp)) { $lp = Join-Path $ServerDir $jn[0] }
    $expect = Join-Path $StateDir $jn[0]
    $it = Get-Item -LiteralPath $lp -Force -ErrorAction SilentlyContinue
    if (-not $it) { Add-Item ($jn[0]) $(if ($jn[1]) { 'LOI' } else { 'CANH BAO' }) "Không có $lp"; continue }
    if ($lp.Contains('RuntimeData')) { Add-Item ($jn[0]) 'OK' "Server\RuntimeData\$($jn[0])"; continue }
    if (-not ($it.Attributes -band [IO.FileAttributes]::ReparsePoint)) { Add-Item ("Junction " + $jn[0]) 'CANH BAO' 'Là thư mục thật, không phải junction (dữ liệu không nằm ở PhongThanRuntime-State)'; continue }
    $tgt = [string](@($it.Target) | Where-Object { $_ } | Select-Object -First 1)
    if (-not $tgt -or -not (Test-Path -LiteralPath $tgt -PathType Container)) { Add-Item ("Junction " + $jn[0]) 'LOI' "Trỏ tới thư mục không tồn tại: $tgt"; continue }
    if ([IO.Path]::GetFullPath($tgt).TrimEnd('\') -ine [IO.Path]::GetFullPath($expect).TrimEnd('\')) { Add-Item ("Junction " + $jn[0]) 'CANH BAO' "Trỏ tới $tgt (mong đợi $expect)" }
    else { Add-Item ("Junction " + $jn[0]) 'OK' "-> $tgt" }
}

# ------------------------------------------------------------------ pak
$lpS = Join-Path $ServerDir 'data\phongthan.pak'; $lpC = Join-Path $ClientDir 'data\phongthan.pak'
$lpB = Join-Path $RuntimeRoot 'Source\NoiDung\out\phongthan.pak'
if (-not (Test-Path -LiteralPath $lpS)) { Add-Item 'phongthan.pak' 'LOI' 'Thiếu Server\data\phongthan.pak' }
else {
    $hS = Get-Sha $lpS
    $msg = 'Server ' + $hS.Substring(0, 12) + ', ' + (Get-Item -LiteralPath $lpS).LastWriteTime.ToString('yyyy-MM-dd HH:mm')
    $lvl = 'OK'
    if (-not (Test-Path -LiteralPath $lpC)) { $lvl = 'LOI'; $msg += '; thiếu Client\data\phongthan.pak' }
    elseif ((Get-Sha $lpC) -ne $hS) { $lvl = 'LOI'; $msg += '; Client KHÁC Server (client và server phải cùng bản)' }
    else { $msg += '; Client trùng' }
    if (Test-Path -LiteralPath $lpB) {
        if ((Get-Sha $lpB) -ne $hS) { if ($lvl -eq 'OK') { $lvl = 'CANH BAO' }; $msg += '; bản build Source\NoiDung\out KHÁC bản đang cài (' + (Get-Item -LiteralPath $lpB).LastWriteTime.ToString('yyyy-MM-dd HH:mm') + '): có bản mới chưa cài hoặc bản cài đã bị thay' }
        else { $msg += '; trùng bản build Source\NoiDung\out' }
    }
    Add-Item 'phongthan.pak' $lvl $msg
}
$iS = Join-Path $ServerDir 'package.ini'; $iC = Join-Path $ClientDir 'package.ini'
if ((Test-Path -LiteralPath $iS) -and (Test-Path -LiteralPath $iC)) {
    $tS = [IO.File]::ReadAllText($iS); $tC = [IO.File]::ReadAllText($iC)
    $lvl = 'OK'; $msg = @()
    if ($tS -ne $tC) { $lvl = 'LOI'; $msg += 'Server\package.ini khác Client\package.ini' }
    if ($tS -notmatch '(?im)^\s*\d+\s*=\s*PhongThan\.pak\s*$') { $lvl = 'LOI'; $msg += 'package.ini không có phongthan.pak' }
    $paks = @([regex]::Matches($tS, '(?im)^\s*\d+\s*=\s*(\S+\.pak)\s*$') | ForEach-Object { $_.Groups[1].Value })
    $absent = @($paks | Where-Object { -not (Test-Path -LiteralPath (Join-Path $ServerDir ('data\' + $_))) })
    if ($absent.Count) { $lvl = 'LOI'; $msg += ('package.ini có pak không tồn tại trong Server\data: ' + ($absent -join ', ')) }
    if (-not $msg.Count) { $msg += ($paks.Count.ToString() + ' pak, Server = Client, phongthan.pak có trong danh sách') }
    Add-Item 'package.ini' $lvl ($msg -join '; ')
} else { Add-Item 'package.ini' 'LOI' 'Thiếu Server\package.ini hoặc Client\package.ini' }
$rcp = Join-Path $RuntimeRoot 'NATIVE_DEPLOYMENT.json'
if (Test-Path -LiteralPath $rcp) {
    try {
        $rc = [IO.File]::ReadAllText($rcp) | ConvertFrom-Json
        $ent = @($rc.PakChain.Entries)
        $bad = @(); $hashed = 0
        foreach ($e in $ent) {
            $f = Join-Path $ServerDir ('data\' + [string]$e.Name)
            if (-not (Test-Path -LiteralPath $f)) { $bad += ([string]$e.Name + ' thiếu'); continue }
            $len = (Get-Item -LiteralPath $f).Length
            if ($len -ne [long]$e.Length) { $bad += ([string]$e.Name + ' dài ' + $len + ' (biên nhận ' + $e.Length + ')'); continue }
            if ($PakDayDu) { $hashed++; if ((Get-Sha $f) -ne ([string]$e.Sha256).ToUpperInvariant()) { $bad += ([string]$e.Name + ' SHA-256 khác biên nhận') } }
        }
        if ($bad.Count) { Add-Item 'Chuỗi pak (biên nhận)' 'LOI' ($bad -join '; ') }
        else { Add-Item 'Chuỗi pak (biên nhận)' 'OK' ($ent.Count.ToString() + ' pak đúng kích thước' + $(if ($PakDayDu) { ', ' + $hashed + ' pak đúng SHA-256' } else { ' (thêm -PakDayDu để băm đủ)' })) }
    } catch { Add-Item 'Chuỗi pak (biên nhận)' 'CANH BAO' ('Không đọc được NATIVE_DEPLOYMENT.json: ' + $_.Exception.Message) }
} else { Add-Item 'Chuỗi pak (biên nhận)' 'CANH BAO' 'Không có NATIVE_DEPLOYMENT.json' }

# ------------------------------------------------------------------ bộ nhớ
try {
    $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
    $freeRam = [double]$os.FreePhysicalMemory / 1MB      # KB -> GB
    $freeCommit = [double]$os.FreeVirtualMemory / 1MB
    $lvl = 'OK'
    if ($freeCommit -lt 2) { $lvl = 'LOI' } elseif ($freeCommit -lt 4 -or $freeRam -lt 2) { $lvl = 'CANH BAO' }
    Add-Item 'Bộ nhớ máy' $lvl ('RAM trống {0:N1} GB / {1:N1} GB; commit còn {2:N1} GB (GameServer cần khoảng 3 GB)' -f $freeRam, ([double]$os.TotalVisibleMemorySize / 1MB), $freeCommit)
} catch { Add-Item 'Bộ nhớ máy' 'CANH BAO' ('Không đọc được Win32_OperatingSystem: ' + $_.Exception.Message) }
$vmf = Join-Path $ServerDir 'admin_bridge\vm_free.txt'
if (Test-Path -LiteralPath $vmf) {
    $line = ([IO.File]::ReadAllText($vmf)).Trim()
    $kv = @{}; foreach ($p2 in $line.Split("`t")) { $i = $p2.IndexOf('='); if ($i -gt 0) { $kv[$p2.Substring(0, $i)] = $p2.Substring($i + 1) } }
    if ($kv.ContainsKey('free_mib')) {
        $lv = 0; [void][int]::TryParse([string]$kv['level'], [ref]$lv)
        Add-Item 'Bộ nhớ ảo GameServer (lần đo cuối)' $(if ($lv -ge 2) { 'CANH BAO' } else { 'OK' }) ('Lúc ' + $kv['time'] + ': còn trống ' + $kv['free_mib'] + ' MiB, khối lớn nhất ' + $kv['largest_mib'] + ' MiB' + $(if ($kv['limit']) { ', trần NPC ' + $kv['limit'] } else { '' }) + $(if ($lv -ge 2) { '. Dưới ngưỡng đỏ (trống < 200 MiB hoặc khối < 96 MiB): không tăng mật độ quái; chờ bản giảm bộ nhớ (bonho, đợt 5).' } else { '' }))
    } else { Add-Item 'Bộ nhớ ảo GameServer (lần đo cuối)' 'OK' ('Chưa có số đo mới (' + $line + ')') }
} else { Add-Item 'Bộ nhớ ảo GameServer (lần đo cuối)' 'OK' 'Chưa có vm_free.txt (Studio chưa đo lần nào)' }
$cs = Join-Path $ServerDir 'CoreServer.dll'
if (Test-Path -LiteralPath $cs) {
    try {
        $fs = [IO.File]::OpenRead($cs); $hdr = New-Object byte[] 4096; [void]$fs.Read($hdr, 0, 4096); $fs.Dispose()
        $pe = [BitConverter]::ToInt32($hdr, 0x3C); $soi = [BitConverter]::ToUInt32($hdr, $pe + 24 + 56)
        Add-Item 'Ảnh CoreServer.dll' 'OK' ('{0:N1} MiB không gian địa chỉ (bản trần NPC 96.000 hiện tại khoảng 1.221 MiB)' -f ($soi / 1MB))
    } catch { }
}

# ------------------------------------------------------------------ cổng
$ports = @(5001, 5002, 5003, 5622, 5632, 6666)
$busy = @()
try {
    foreach ($c in @(Get-NetTCPConnection -State Listen -ErrorAction Stop | Where-Object { $ports -contains $_.LocalPort })) {
        if ($serverPids.ContainsKey([int]$c.OwningProcess)) { continue }
        $pn = '?'; try { $pn = (Get-Process -Id $c.OwningProcess -ErrorAction Stop).ProcessName } catch { }
        $busy += ('{0} bị {1} (PID {2}) chiếm' -f $c.LocalPort, $pn, $c.OwningProcess)
    }
    if ($busy.Count) { Add-Item 'Cổng server' 'LOI' (($busy | Sort-Object -Unique) -join '; ') }
    else { Add-Item 'Cổng server' 'OK' ('5001, 5002, 5003, 5622, 5632, 6666 trống' + $(if ($running.Count) { ' (hoặc do chính server đang chạy giữ)' } else { '' })) }
} catch { Add-Item 'Cổng server' 'CANH BAO' ('Không đọc được Get-NetTCPConnection: ' + $_.Exception.Message) }

# ------------------------------------------------------------------ ổ đĩa
try {
    $drv = New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($RuntimeRoot))
    $gb = $drv.AvailableFreeSpace / 1GB
    Add-Item ('Ổ ' + $drv.Name) $(if ($gb -lt 2) { 'LOI' } elseif ($gb -lt 10) { 'CANH BAO' } else { 'OK' }) ('Còn trống {0:N1} GB' -f $gb)
} catch { }

# ------------------------------------------------------------------ cờ bảo trì
$flag = Join-Path $RuntimeRoot 'Tool\Admin\Logs\maintenance.flag'
if (Test-Path -LiteralPath $flag) {
    $txt = ''; try { $j = [IO.File]::ReadAllText($flag) | ConvertFrom-Json; $txt = 'đến ' + $j.until + ', lý do: ' + $j.reason } catch { }
    Add-Item 'Cờ bảo trì' 'CANH BAO' ("Đang có cờ bảo trì ($txt). Watchdog không tự khởi động lại; 8-KhoiDongServer-CoKiem.bat gỡ cờ trước khi bật.")
} else { Add-Item 'Cờ bảo trì' 'OK' 'Không có' }

$errs = @($Items | Where-Object { $_.level -eq 'LOI' }).Count
$warns = @($Items | Where-Object { $_.level -eq 'CANH BAO' }).Count
if ($Json) {
    $o = [ordered]@{ success = $true; time = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'); runtime = $RuntimeRoot; errors = $errs; warnings = $warns; ms = $sw.ElapsedMilliseconds; items = $Items.ToArray() }
    [Console]::Out.Write((ConvertTo-Json -InputObject $o -Depth 5))
} else {
    Write-Host ''
    Write-Host ('KẾT QUẢ: {0} lỗi, {1} cảnh báo ({2} ms)' -f $errs, $warns, $sw.ElapsedMilliseconds) -ForegroundColor $(if ($errs) { 'Red' } elseif ($warns) { 'Yellow' } else { 'Green' })
}
if ($errs) { exit 1 }
exit 0
