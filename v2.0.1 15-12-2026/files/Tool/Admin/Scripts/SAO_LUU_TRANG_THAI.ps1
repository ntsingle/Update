# SAO_LUU_TRANG_THAI.ps1 - Lam (agent f6, Dot F, 2026-10-09). ASCII only.
# Sao luu / khoi phuc du lieu ben NGOAI DB account ma Studio d1d_charbackup chua gom:
#   CharacterStore  Server\CharacterStore (junction -> PhongThanRuntime-State\Server\CharacterStore)
#   TongDB-live     Server\TongDB  (noi GameServer ghi Nguc Phap/PlayTime/Territory/Towers; tu 10/10 la junction -> TongDB-state)
#   friend_data     Server\friend_data (junction -> PhongThanRuntime-State\Server\friend_data: ban be / ke thu) - kn-saoluu 2026-10-10
#   admin_bridge_kn Server\admin_bridge, CHI file / thu muc con khop $PartFilter (kn_*, lam_kn_*, lam_huongdan_*, lbphat*: so tien
#                   nap kn_tichnap\, so giftcode da dung, hang cho / ket qua dua top, so qua kn_tienich...) - kn-saoluu 2026-10-11
#   kn-saoluu 2026-10-10: phan la junction tro CUNG thu muc that voi phan khac thi khong chep lan hai; manifest ghi "aliases"
#   (vd TongDB-live -> TongDB-state). Khoi phuc hieu "aliases"; 2 phan cung thu muc that chi chep 1 lan (uu tien TongDB-live).
#   TongDB-state    PhongThanRuntime-State\Server\TongDB (ban cu, chua PhongThanTerritoryV1.bin 06/10)
#   SuDo2008        LedgerPath trong Server\SuDo2008Startup.ini (gom ca 5 file .lock: GameServer can chung de khoi dong)
# Khong sua hethong_sao_luu_nhan_vat.ps1 (studiops dang tich hop). Ban sao luu: <Runtime>\Tool\Admin\Backups\nhan_vat\trang_thai\yyyyMMdd-HHmmss\
# kem manifest.json (SHA-256 tung file). Giu 14 ban moi nhat.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File SAO_LUU_TRANG_THAI.ps1                 # sao luu (server phai tat)
#   ... -AllowOnline                                                                            # sao luu khi server dang chay (file .lock bi khoa -> tao file rong)
#   ... -List                                                                                   # liet ke ban sao luu
#   ... -Restore 20261009-221500 [-Parts TongDB-live,SuDo2008] [-DryRun]                        # khoi phuc (server phai tat)
#   ... -Json                                                                                   # ket qua dang JSON (de Studio goi)
[CmdletBinding()]
param(
    [string]$RuntimeRoot = '',
    [switch]$AllowOnline,
    [switch]$List,
    [string]$Restore = '',
    [string[]]$Parts = @(),
    [switch]$DryRun,
    [switch]$Json,
    [int]$Keep = 14
)
$ErrorActionPreference = 'Stop'
if (-not $RuntimeRoot) { $RuntimeRoot = (Join-Path $PSScriptRoot '..\..\..') }
$RuntimeRoot = [IO.Path]::GetFullPath($RuntimeRoot).TrimEnd('\')
$server = Join-Path $RuntimeRoot 'Server'
$project = Split-Path -Parent $RuntimeRoot
$stateServer = $server   # v1.0.3: khong con PhongThanRuntime-State, du lieu nam trong Server
$backupRoot = Join-Path $RuntimeRoot 'Tool\Admin\Backups\nhan_vat\trang_thai'   # v1.0.3: du an moi E:\PhongThan
if (-not (Test-Path -LiteralPath $server -PathType Container)) { throw "Khong tim thay runtime server: $server" }
if ($Parts.Count -eq 1 -and $Parts[0] -match ',') { $Parts = $Parts[0] -split ',' }

function Get-StateParts {
    $p = [ordered]@{}
    $cs = Join-Path $server 'RuntimeData\CharacterStore'
    if (-not (Test-Path -LiteralPath $cs)) { $cs = Join-Path $server 'CharacterStore' }
    $p['CharacterStore'] = $cs
    $tdb = Join-Path $server 'RuntimeData\TongDB'
    if (-not (Test-Path -LiteralPath $tdb)) { $tdb = Join-Path $server 'TongDB' }
    $p['TongDB-live'] = $tdb
    $p['TongDB-state'] = Join-Path $stateServer 'TongDB'
    $fd = Join-Path $server 'RuntimeData\friend_data'
    if (-not (Test-Path -LiteralPath $fd)) { $fd = Join-Path $server 'friend_data' }
    $p['friend_data'] = $fd   # kn-saoluu 2026-10-10
    $p['admin_bridge_kn'] = Join-Path $server 'admin_bridge'   # kn-saoluu 2026-10-11: CHI file khop $PartFilter (so giftcode, dua top, huong dan...)
    $p
}
# kn-saoluu 2026-10-11: phan chi lay file khop mau ten (khong de quy). Goi kn-* sau dat file trang thai theo mau nay la tu vao.
# Giu giong $global:KnSL_BridgePatterns trong Tool\Admin\Scripts\lib\hethong_sao_luu_chung.ps1 (anh chup 2 gio / lan).
$PartFilter = @{ 'admin_bridge_kn' = @('kn_*', 'lam_kn_*', 'lam_huongdan_*', 'lbphat*') }
# file khop mau + MOI file trong thu muc con khop mau (vd admin_bridge\kn_tichnap\ = so tien nap), khong theo junction
function Get-FilteredFiles([string]$Dir, [string[]]$Pat) {
    foreach ($x in @(Get-ChildItem -LiteralPath $Dir -Force -ErrorAction SilentlyContinue)) {
        $nm = $x.Name
        if (-not @($Pat | Where-Object { $nm -like $_ }).Count) { continue }
        if ($x.PSIsContainer) { if (-not ($x.Attributes -band [IO.FileAttributes]::ReparsePoint)) { Get-ChildItem -LiteralPath $x.FullName -File -Recurse -ErrorAction SilentlyContinue } }
        else { $x }
    }
}

# kn-saoluu 2026-10-10: thu muc that cua 1 phan (theo junction / symlink 1 cap)
function Get-RealDir([string]$Path) {
    $i = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if (-not $i) { return [IO.Path]::GetFullPath($Path).TrimEnd('\') }
    if (($i.Attributes -band [IO.FileAttributes]::ReparsePoint) -and $i.Target) {
        $t = [string]@($i.Target)[0]
        if ($t -match '^UNC\\') { $t = '\' + $t.Substring(3) }
        if (-not [IO.Path]::IsPathRooted($t)) { $t = Join-Path (Split-Path -Parent $i.FullName) $t }
        return [IO.Path]::GetFullPath($t).TrimEnd('\')
    }
    $i.FullName.TrimEnd('\')
}

# kn-saoluu 2026-10-10: phan -> phan goc khi 2 phan cung thu muc that (phan la junction nhuong cho phan thu muc that)
function Get-PartAliases($PartMap) {
    $real = @{}; $isLink = @{}
    foreach ($n in $PartMap.Keys) {
        $real[$n] = Get-RealDir $PartMap[$n]
        $it = Get-Item -LiteralPath $PartMap[$n] -Force -ErrorAction SilentlyContinue
        $isLink[$n] = [bool]($it -and ($it.Attributes -band [IO.FileAttributes]::ReparsePoint))
    }
    $alias = [ordered]@{}
    foreach ($n in $PartMap.Keys) {
        if ($alias.Contains($n)) { continue }
        $same = @($PartMap.Keys | Where-Object { $_ -ne $n -and -not $alias.Contains($_) -and $real[$_] -ieq $real[$n] })
        if (-not $same.Count) { continue }
        $grp = @($n) + $same
        $canon = @($grp | Where-Object { -not $isLink[$_] })[0]
        if (-not $canon) { $canon = $grp[0] }
        foreach ($g in $grp) { if ($g -ne $canon) { $alias[$g] = $canon } }
    }
    $alias
}

function Get-Running {
    @('GameServer', 'Goddess', 'Bishop') | Where-Object { Get-Process -Name $_ -ErrorAction SilentlyContinue }
}

function Read-Shared([string]$Path) {
    # FileShare.ReadWrite|Delete: the server keeps its stores open; never block it
    $fs = New-Object IO.FileStream($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]'ReadWrite, Delete')
    try {
        $buf = New-Object byte[] $fs.Length
        $off = 0
        while ($off -lt $buf.Length) { $n = $fs.Read($buf, $off, $buf.Length - $off); if ($n -le 0) { break }; $off += $n }
        return ,$buf
    } finally { $fs.Dispose() }
}

function Get-Sha([byte[]]$Data) {
    $h = [Security.Cryptography.SHA256]::Create()
    try { ([BitConverter]::ToString($h.ComputeHash($Data))).Replace('-', '') } finally { $h.Dispose() }
}

function Invoke-Backup {
    $run = @(Get-Running)
    if ($run.Count -and -not $AllowOnline) { throw ('Server dang chay (' + ($run -join ', ') + '). Tat an toan truoc, hoac dung -AllowOnline.') }
    New-Item -ItemType Directory -Force -Path $backupRoot | Out-Null
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $dest = Join-Path $backupRoot $stamp
    $tmp = "$dest.tmp"
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $tmp | Out-Null
    $rows = @(); $bad = 0; $done = $false
    try {
    $partMap = Get-StateParts
    $aliases = Get-PartAliases $partMap   # kn-saoluu 2026-10-10: TongDB-live la junction -> khong chep lan hai
    foreach ($name in $partMap.Keys) {
        $src = $partMap[$name]
        if ($aliases.Contains($name)) { $rows += [pscustomobject]@{ part = $name; file = ''; size = 0; sha256 = ''; note = ('alias: cung thu muc that voi ' + $aliases[$name] + ' (junction), khong chep lan hai') }; continue }
        $item = Get-Item -LiteralPath $src -ErrorAction SilentlyContinue
        if (-not $item) { $rows += [pscustomobject]@{ part = $name; file = ''; size = 0; sha256 = ''; note = "missing: $src" }; continue }
        $pd = Join-Path $tmp $name
        New-Item -ItemType Directory -Force -Path $pd | Out-Null
        $pf = $PartFilter[$name]   # kn-saoluu 2026-10-11: phan loc theo mau ten, khong de quy
        foreach ($f in @(if ($pf) { Get-FilteredFiles $src $pf } else { Get-ChildItem -LiteralPath $src -File -Recurse -ErrorAction SilentlyContinue })) {
            if ($f.Name -match '\.tmp$|\.tmp\.') { continue }
            $rel = $f.FullName.Substring($item.FullName.TrimEnd('\').Length + 1)
            $out = Join-Path $pd $rel
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $out) | Out-Null
            $note = ''
            try { $data = [byte[]](Read-Shared $f.FullName); if ($null -eq $data) { $data = [byte[]]@() } }
            catch {
                if ($f.Length -eq 0) { $data = [byte[]]@(); $note = 'locked empty file recreated' }
                else { $bad++; $rows += [pscustomobject]@{ part = $name; file = $rel; size = $f.Length; sha256 = ''; note = 'UNREADABLE: ' + $_.Exception.Message }; continue }
            }
            [IO.File]::WriteAllBytes($out, $data)
            (Get-Item -LiteralPath $out).LastWriteTime = $f.LastWriteTime
            $rows += [pscustomobject]@{ part = $name; file = $rel; size = $data.Length; sha256 = (Get-Sha $data); saved = $f.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'); note = $note }
        }
    }
    $man = [ordered]@{
        time = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'); tool = 'SAO_LUU_TRANG_THAI.ps1 (f6)'; online = [bool]$run.Count
        sources = $partMap; aliases = $aliases; bad = $bad; files = $rows
    }
    [IO.File]::WriteAllText((Join-Path $tmp 'manifest.json'), (ConvertTo-Json -InputObject $man -Depth 5), (New-Object Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $tmp -Destination $dest
    $done = $true
    } finally {
        # a failed run never leaves a half-written .tmp folder behind
        if (-not $done -and (Test-Path -LiteralPath $tmp)) { Remove-Item -LiteralPath $tmp -Recurse -Force }
    }
    $drop = @(Get-ChildItem -LiteralPath $backupRoot -Directory | Where-Object { $_.Name -match '^\d{8}-\d{6}$' } | Sort-Object Name -Descending | Select-Object -Skip $Keep)
    foreach ($d in $drop) { Remove-Item -LiteralPath $d.FullName -Recurse -Force }
    [ordered]@{ success = ($bad -eq 0); folder = $dest; files = $rows.Count; bad = $bad; pruned = $drop.Count; online = [bool]$run.Count }
}

function Get-Backups {
    $list = @()
    if (Test-Path -LiteralPath $backupRoot) {
        foreach ($d in @(Get-ChildItem -LiteralPath $backupRoot -Directory | Where-Object { $_.Name -match '^\d{8}-\d{6}$' } | Sort-Object Name -Descending)) {
            $m = $null
            try { $m = [IO.File]::ReadAllText((Join-Path $d.FullName 'manifest.json'), [Text.Encoding]::UTF8) | ConvertFrom-Json } catch { }
            $list += [pscustomobject]@{ name = $d.Name; time = $(if ($m) { $m.time } else { '' }); files = $(if ($m) { @($m.files).Count } else { 0 }); bad = $(if ($m) { $m.bad } else { -1 }); online = $(if ($m) { $m.online } else { $null }) }
        }
    }
    [ordered]@{ success = $true; root = $backupRoot; backups = $list }
}

function Invoke-Restore([string]$Name) {
    if ($Name -notmatch '^\d{8}-\d{6}$') { throw 'Ten ban sao luu phai co dang yyyyMMdd-HHmmss' }
    $dir = Join-Path $backupRoot $Name
    $manPath = Join-Path $dir 'manifest.json'
    if (-not (Test-Path -LiteralPath $manPath)) { throw "Khong co ban sao luu: $dir" }
    $run = @(Get-Running)
    if ($run.Count) { throw ('Server dang chay (' + ($run -join ', ') + '). Phai tat GameServer, Goddess, Bishop truoc khi khoi phuc.') }
    $man = [IO.File]::ReadAllText($manPath, [Text.Encoding]::UTF8) | ConvertFrom-Json
    $partMap = Get-StateParts
    $want = @($partMap.Keys | Where-Object { -not $Parts.Count -or $Parts -contains $_ })
    # kn-saoluu 2026-10-10: ban moi ghi "aliases" (phan -> phan duoc chep thay); ban cu khong co thi moi phan tu chep
    $bkAlias = @{}
    if ($man.PSObject.Properties['aliases'] -and $man.aliases) { foreach ($ap in $man.aliases.PSObject.Properties) { $bkAlias[$ap.Name] = [string]$ap.Value } }
    $srcOf = @{}
    foreach ($n in $want) { $srcOf[$n] = $(if ($bkAlias.ContainsKey($n)) { $bkAlias[$n] } else { $n }) }
    $needParts = @($srcOf.Values | Sort-Object -Unique)
    # verify every file first: a corrupted backup never overwrites live data
    foreach ($r in @($man.files)) {
        if (-not ($needParts -contains $r.part) -or -not $r.file) { continue }
        if (-not $r.sha256) { throw "Ban sao luu thieu file $($r.part)\$($r.file) (UNREADABLE luc sao luu)" }
        $p = Join-Path (Join-Path $dir $r.part) $r.file
        if (-not (Test-Path -LiteralPath $p)) { throw "Thieu file trong ban sao luu: $p" }
        if ((Get-Sha ([IO.File]::ReadAllBytes($p))) -ne $r.sha256) { throw "Sai SHA-256: $p" }
    }
    $safe = Join-Path $backupRoot ('truoc-khoi-phuc-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
    $done = @()
    $realDone = @{}   # kn-saoluu 2026-10-10: 2 phan cung thu muc that (TongDB-live junction -> TongDB-state) chi chep 1 lan
    foreach ($name in $want) {
        $src = Join-Path $dir $srcOf[$name]
        if (-not (Test-Path -LiteralPath $src)) { continue }
        $dst = $partMap[$name]
        $rdst = Get-RealDir $dst
        if ($realDone.ContainsKey($rdst)) { $done += "$name -> (bo qua: cung thu muc that voi $($realDone[$rdst]))"; continue }
        $realDone[$rdst] = $name
        $done += "$name -> $dst" + $(if ($srcOf[$name] -ne $name) { " (tu phan $($srcOf[$name]) cua ban sao luu)" } else { '' })
        if ($DryRun) { continue }
        if (Test-Path -LiteralPath $dst) {
            $sp = Join-Path $safe $name
            New-Item -ItemType Directory -Force -Path $sp | Out-Null
            $pf = $PartFilter[$name]   # kn-saoluu 2026-10-11: phan loc -> chi chep file khop mau vao ban an toan
            Get-ChildItem -LiteralPath $dst -Force | Where-Object { $it0 = $_; -not $pf -or @($pf | Where-Object { $it0.Name -like $_ }).Count -gt 0 } | Copy-Item -Destination $sp -Recurse -Force
        } else { New-Item -ItemType Directory -Force -Path $dst | Out-Null }
        # copy over (files absent from the backup are kept; the safety copy holds the previous state)
        Get-ChildItem -LiteralPath $src -Force | Copy-Item -Destination $dst -Recurse -Force
    }
    [ordered]@{ success = $true; dryRun = [bool]$DryRun; restored = $done; safeCopy = $(if ($DryRun) { '' } else { $safe }) }
}

try {
    if ($List) { $r = Get-Backups }
    elseif ($Restore) { $r = Invoke-Restore $Restore }
    else { $r = Invoke-Backup }
} catch {
    $r = [ordered]@{ success = $false; error = $_.Exception.Message }
}
if ($Json) { ConvertTo-Json -InputObject $r -Depth 5 }
else {
    foreach ($k in $r.Keys) {
        $v = $r[$k]
        if ($v -is [System.Collections.IEnumerable] -and -not ($v -is [string])) { "${k}:"; foreach ($x in $v) { "  $x" } } else { "${k}: $v" }
    }
}
if (-not $r.success) { exit 1 }
