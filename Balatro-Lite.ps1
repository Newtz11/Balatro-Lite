# Balatro Lite 0.2 - Windows PowerShell 5.1, no admin required.
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][ValidateSet('Start','End')][string]$Action,
    [string]$GamePath, [string]$ArchivePath, [string]$OutputPath,
    [ValidatePattern('^[1-9][0-9]{0,3}$')][string]$ProfileId, [switch]$NoOpenFolder, [switch]$LibraryOnly
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$root = Join-Path $env:APPDATA 'Balatro'
$recovery = Join-Path $env:APPDATA 'Balatro-Lite-Recovery'
$packages = Join-Path $PSScriptRoot 'Packages'
$maxBytes = 512MB
$maxFiles = 2048
$lock = $null

function Assert-Closed {
    if (Get-Process -Name Balatro -ErrorAction SilentlyContinue) { throw 'Hay thoat Balatro hoan toan truoc khi tiep tuc.' }
}
function Assert-Regular($item) {
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Khong ho tro link/junction: $($item.FullName)" }
}
function Clean-Path([string]$p) { [IO.Path]::GetFullPath($p.Trim().Trim('"')) }
function Clear-Stage([string]$path,[string]$parent) {
    if (!(Test-Path -LiteralPath $path -PathType Container)) { return }
    $target = Clean-Path $path
    if ([IO.Path]::GetDirectoryName($target) -ine (Clean-Path $parent).TrimEnd('\')) {
        throw "Duong dan tam nam ngoai thu muc du kien: $target"
    }
    Assert-SafePath $target
    try { [IO.Directory]::Delete($target,$true) }
    catch { Write-Warning "Khong the don thu muc tam $target. $($_.Exception.Message)" }
}
function Assert-SafePath([string]$path) {
    $current = Clean-Path $path
    while ($current) {
        $item = Get-Item -LiteralPath $current -Force -ErrorAction SilentlyContinue
        if ($item) { Assert-Regular $item }
        $current = [IO.Path]::GetDirectoryName($current)
    }
}
function Assert-ZipEntry($entry) {
    # Unix symbolic links and Windows reparse points are disallowed.
    $property = $entry.PSObject.Properties['ExternalAttributes']
    $attributes = if ($property) { $property.Value } else {
        # .NET Framework's ZIP entry keeps these attributes in a private field.
        $flags = $entry.GetType().GetField('_externalFileAttr', [Reflection.BindingFlags]'Instance,NonPublic')
        if (!$flags) { throw 'Khong doc duoc thuoc tinh ZIP.' }
        $flags.GetValue($entry)
    }
    if (($attributes -band 0xF0000000) -eq 0xA0000000 -or ($attributes -band 0x400)) {
        throw "ZIP chua link: $($entry.FullName)"
    }
}
function Assert-FreeSpace([string]$path,[long]$bytes) {
    $volume = [IO.Path]::GetPathRoot((Clean-Path $path))
    if ($volume.StartsWith('\\')) { return } # Network destinations report errors during staging.
    if ([IO.DriveInfo]::new($volume).AvailableFreeSpace -lt $bytes) {
        throw "Khong du dung luong trong: $volume"
    }
}
function Is-DataName([string]$path) {
    $path -cmatch '^(?:[1-9][0-9]{0,3}/(?:profile|save|meta|unlock_notify)\.jkr(?:\.bak)?|APSettings\.json)$'
}
function Get-PortableSettings([byte[]]$bytes) {
    if ($bytes.Length -gt 64KB) { throw 'APSettings.json qua lon.' }
    $settings = [Text.Encoding]::UTF8.GetString($bytes).TrimStart([char]0xFEFF) | ConvertFrom-Json
    if ($settings -isnot [pscustomobject]) { throw 'APSettings.json sai dinh dang.' }
    $safe = [ordered]@{}
    foreach ($key in @('APAddress','APPort','APSlot')) {
        $property = $settings.PSObject.Properties[$key]
        if (!$property) { continue }
        if ($property.Value -isnot [string] -and ($key -ne 'APPort' -or $property.Value -isnot [ValueType])) {
            throw "APSettings.json sai kieu: $key"
        }
        $safe[$key] = $property.Value
    }
    return ,([Text.Encoding]::UTF8.GetBytes(($safe | ConvertTo-Json -Compress)))
}
function Get-DataFiles([string]$base) {
    Assert-SafePath $base
    if (!(Test-Path -LiteralPath $base)) { return }
    $dir = Get-Item -LiteralPath $base -Force
    Assert-Regular $dir
    if (!$dir.PSIsContainer) { throw "Khong phai thu muc: $base" }
    foreach ($item in Get-ChildItem -LiteralPath $base -Force) {
        if ($item.PSIsContainer -and $item.Name -cmatch '^[1-9][0-9]{0,3}$') {
            Assert-Regular $item
            foreach ($child in Get-ChildItem -LiteralPath $item.FullName -Force -File) {
                $rel = $item.Name + '/' + $child.Name
                if (Is-DataName $rel) { Assert-Regular $child; [pscustomobject]@{Rel=$rel; Full=$child.FullName; Length=$child.Length} }
            }
        } elseif (!$item.PSIsContainer -and (Is-DataName $item.Name)) {
            Assert-Regular $item
            [pscustomobject]@{Rel=$item.Name; Full=$item.FullName; Length=$item.Length}
        }
    }
}
function Hash-Stream($stream) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash($stream))).Replace('-','').ToLowerInvariant() }
    finally { $sha.Dispose() }
}
function Write-Backup([string]$base,[string]$dest,[switch]$AllowEmpty,[string]$OnlyProfile,[string[]]$Scope) {
    Assert-Closed
    $items = @(Get-DataFiles $base | Where-Object {
        (!$OnlyProfile -or $_.Rel.StartsWith($OnlyProfile + '/') -or $_.Rel -ceq 'APSettings.json') -and
        (!$Scope -or ($_.Rel.Split('/')[0] -cin $Scope))
    })
    if (!$AllowEmpty -and !(@($items | Where-Object { $_.Rel -match '\.jkr(?:\.|$)' }).Count)) { throw 'Chua tim thay save .jkr. Hay choi game va thoat game truoc.' }
    if ($items.Count -gt $maxFiles) { throw 'Qua nhieu file save.' }
    $total = 0L
    foreach ($item in $items) { $total += $item.Length }
    if ($total -gt $maxBytes) { throw 'Save vuot gioi han 512 MiB.' }
    $dest = Clean-Path $dest
    $prefix = [IO.Path]::GetFullPath($base).TrimEnd('\') + '\'
    if ($dest.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)) { throw 'Khong luu ZIP trong thu muc Balatro.' }
    if (Test-Path -LiteralPath $dest) { throw "ZIP da ton tai: $dest" }
    Assert-SafePath $dest
    $parent = Split-Path -Parent $dest
    if (!(Test-Path -LiteralPath $parent -PathType Container)) { throw "Thu muc dich khong ton tai: $parent" }
    Assert-FreeSpace $parent ($total + 2MB)
    $tmp = Join-Path $parent ('.balatro-' + [guid]::NewGuid().ToString('N') + '.tmp')
    try {
        $zip = [IO.Compression.ZipFile]::Open($tmp,[IO.Compression.ZipArchiveMode]::Create)
        try {
            $rows = @()
            $sourceHashes = @{}
            foreach ($item in $items) {
                $source = [IO.File]::Open($item.Full,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
                try {
                    if ($source.Length -ne $item.Length) { throw "Save dang thay doi: $($item.Rel)" }
                    $rawHash = Hash-Stream $source
                    $source.Position = 0
                    $payload = $source
                    if ($item.Rel -ceq 'APSettings.json') {
                        if ($source.Length -gt 64KB) { throw 'APSettings.json qua lon.' }
                        $settingsBytes = [IO.File]::ReadAllBytes($item.Full)
                        $payload = [IO.MemoryStream]::new((Get-PortableSettings $settingsBytes))
                    }
                    $hash = Hash-Stream $payload
                    $payload.Position = 0
                    $sourceHashes[$item.Rel] = $rawHash
                    $entry = $zip.CreateEntry('data/' + $item.Rel,[IO.Compression.CompressionLevel]::Optimal)
                    $entryLength = $payload.Length
                    $out = $entry.Open()
                    try { $payload.CopyTo($out) } finally { $out.Dispose(); if ($payload -ne $source) { $payload.Dispose() } }
                    $rows += [ordered]@{path=$item.Rel; bytes=$entryLength; sha256=$hash}
                } finally { $source.Dispose() }
            }
            $meta = [ordered]@{format='balatro-lite-save'; version=2; createdUtc=[DateTime]::UtcNow.ToString('o'); files=$rows}
            $entry = $zip.CreateEntry('manifest.json')
            $writer = [IO.StreamWriter]::new($entry.Open(),[Text.UTF8Encoding]::new($false))
            try { $writer.Write(($meta | ConvertTo-Json -Depth 5)) } finally { $writer.Dispose() }
        } finally { $zip.Dispose() }
        $null = Read-Backup $tmp -AllowEmpty:$AllowEmpty
        # Verify the current source again, not just the data stored inside the archive.
        Assert-Closed
        $current = @(Get-DataFiles $base | Where-Object {
            (!$OnlyProfile -or $_.Rel.StartsWith($OnlyProfile + '/') -or $_.Rel -ceq 'APSettings.json') -and
            (!$Scope -or ($_.Rel.Split('/')[0] -cin $Scope))
        })
        if ($current.Count -ne $items.Count) { throw 'Danh sach save thay doi khi backup.' }
        if ($items.Count -gt 0 -and @(Compare-Object @($items | ForEach-Object {$_.Rel}) @($current | ForEach-Object {$_.Rel}) -CaseSensitive).Count -gt 0) { throw 'Danh sach save thay doi khi backup.' }
        foreach ($item in $items) {
            if ((Get-FileHash -LiteralPath $item.Full -Algorithm SHA256).Hash -ine $sourceHashes[$item.Rel]) { throw "Save thay doi khi backup: $($item.Rel)" }
        }
        [IO.File]::Move($tmp,$dest)
        return $dest
    } finally { [IO.File]::Delete($tmp) }
}
function Read-ZipEntry($entry,[IO.Stream]$output) {
    # Windows PowerShell uses .NET Framework, whose entry stream does not validate CRC.
    $flags = [Reflection.BindingFlags]'Static,Public,NonPublic'
    $crcType = $entry.GetType().Assembly.GetType('System.IO.Compression.Crc32Helper')
    $update = if ($crcType) { $crcType.GetMethod('UpdateCrc32',$flags) }
    $crcProperty = $entry.PSObject.Properties['Crc32']
    $expectedCrc = if ($crcProperty) { $crcProperty.Value } else {
        $field = $entry.GetType().GetField('_crc32',[Reflection.BindingFlags]'Instance,NonPublic')
        $field.GetValue($entry)
    }
    if (!$update) { throw 'Khong the kiem tra CRC. Hay chay bang Windows PowerShell 5.1.' }
    $crcSignature = [Linq.Expressions.Expression]::GetFuncType([type[]]@([uint32],[byte[]],[int],[int],[uint32]))
    $crcUpdate = [Delegate]::CreateDelegate($crcSignature,$update)
    $stream = $entry.Open()
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $buffer = New-Object byte[] 65536
        $length = 0L
        $crc = [uint32]0
        while (($read = $stream.Read($buffer,0,$buffer.Length)) -gt 0) {
            $length += $read
            if ($length -gt $entry.Length) { throw "ZIP vuot kich thuoc khai bao: $($entry.FullName)" }
            $crc = $crcUpdate.Invoke($crc,$buffer,0,$read)
            $null = $sha.TransformBlock($buffer,0,$read,$buffer,0)
            if ($output) { $output.Write($buffer,0,$read) }
        }
        if ($length -ne $entry.Length -or $crc -ne $expectedCrc) {
            throw "ZIP sai kich thuoc hoac CRC: $($entry.FullName)"
        }
        $null = $sha.TransformFinalBlock($buffer,0,0)
        return ([BitConverter]::ToString($sha.Hash)).Replace('-','')
    } finally { $stream.Dispose(); $sha.Dispose() }
}
function Read-Backup([string]$path,[string]$Stage,[switch]$AllowEmpty) {
    Assert-SafePath $path
    if ((Get-Item -LiteralPath (Clean-Path $path)).Length -gt 520MB) { throw 'ZIP qua lon.' }
    $zip = [IO.Compression.ZipFile]::OpenRead((Clean-Path $path))
    try {
        if ($zip.Entries.Count -gt ($maxFiles + 1)) { throw 'ZIP co qua nhieu entry.' }
        $index = @{}
        $total = 0L
        foreach ($entry in $zip.Entries) {
            Assert-ZipEntry $entry
            $name = $entry.FullName
            if ($index.ContainsKey($name)) { throw "ZIP trung entry: $name" }
            if ($name -cne 'manifest.json') {
                if (!$name.StartsWith('data/',[StringComparison]::Ordinal)) { throw "ZIP co duong dan khong hop le: $name" }
                $total += $entry.Length
                if ($total -gt $maxBytes) { throw 'ZIP vuot gioi han 512 MiB sau giai nen.' }
            } elseif ($entry.Length -gt 2MB) { throw 'Manifest qua lon.' }
            $index[$name] = $entry
        }
        if (!$index.ContainsKey('manifest.json')) { throw 'Day khong phai ZIP do Balatro Lite tao (thieu manifest).' }
        if ($Stage) { Assert-FreeSpace $Stage $total }
        $ms = [IO.MemoryStream]::new()
        try {
            $null = Read-ZipEntry $index['manifest.json'] $ms
            $meta = [Text.Encoding]::UTF8.GetString($ms.ToArray()) | ConvertFrom-Json
        } finally { $ms.Dispose() }
        if ($meta.format -ceq 'balatro-lite-save' -and $meta.version -eq 1) { throw 'ZIP v0.1: xem README de trich save thu cong an toan.' }
        if ($meta.format -cne 'balatro-lite-save' -or $meta.version -ne 2) { throw 'Sai dinh dang/format ZIP.' }
        if ($meta.version -isnot [ValueType] -or $meta.files -isnot [array]) { throw 'Manifest khong hop le.' }
        $rows = @($meta.files)
        if ($rows.Count -ne ($index.Count - 1)) { throw 'Manifest khong khop ZIP.' }
        if (!$AllowEmpty -and !(@($rows | Where-Object {$_.path -match '\.jkr(?:\.|$)'}).Count)) { throw 'ZIP khong chua save .jkr.' }
        $seen = @{}
        foreach ($row in $rows) {
            $rel = $row.path
            if ($rel -isnot [string] -or !(Is-DataName $rel) -or $seen.ContainsKey($rel) -or
                $row.bytes -isnot [ValueType] -or $row.sha256 -isnot [string] -or
                $row.sha256 -notmatch '^[a-fA-F0-9]{64}$') { throw 'Manifest khong hop le.' }
            $seen[$rel] = $true
            $key = 'data/' + $rel
            if (!$index.ContainsKey($key)) { throw "Thieu file: $rel" }
            $entry = $index[$key]
            if ($entry.FullName -cne $key -or $entry.Length -ne $row.bytes) { throw "Sai ten/kich thuoc: $rel" }
            if ($Stage) {
                $target = Join-Path $Stage ($rel.Replace('/','\'))
                [IO.Directory]::CreateDirectory((Split-Path -Parent $target)) | Out-Null
                $output = [IO.File]::Open($target,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write)
                try { $null = Read-ZipEntry $entry $output } finally { $output.Dispose() }
                $hash = (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash
            } else {
                $hash = Read-ZipEntry $entry
            }
            if ($hash -ine $row.sha256) { throw "SHA-256 khong khop: $rel" }
        }
        return $meta
    } finally { $zip.Dispose() }
}
function Restore-Backup([string]$path,[switch]$Interactive) {
    Assert-Closed
    Assert-SafePath $root
    Assert-SafePath $recovery
    $work = Join-Path $recovery ((Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0,8))
    $stage = Join-Path $work 'incoming'
    $old = Join-Path $work 'original'
    [IO.Directory]::CreateDirectory($stage) | Out-Null
    [IO.Directory]::CreateDirectory($old) | Out-Null
    $movedOld = New-Object 'System.Collections.Generic.List[string]'
    $movedNew = New-Object 'System.Collections.Generic.List[string]'
    try {
        $meta = Read-Backup $path $stage
        $scope = @($meta.files | ForEach-Object { $_.path.Split('/')[0] } | Select-Object -Unique)
        $existing = @(Get-DataFiles $root | Where-Object { $_.Rel.Split('/')[0] -cin $scope })
        if ($Interactive -and $existing.Count) {
            Write-Warning ("Se thay du lieu trong: " + ($scope -join ', ') + ". Pham vi nay co the gom profile vanilla.")
            if ((Read-Host 'Nhap RESTORE de xac nhan') -cne 'RESTORE') { return $false }
        }
        if ('APSettings.json' -cin $scope) {
            $settingsPath = Join-Path $stage 'APSettings.json'
            if ((Get-Item -LiteralPath $settingsPath).Length -gt 64KB) { throw 'APSettings.json qua lon.' }
            [IO.File]::WriteAllBytes($settingsPath, (Get-PortableSettings ([IO.File]::ReadAllBytes($settingsPath))))
        }
        foreach ($row in $meta.files) {
            $dest = Join-Path $root ($row.path.Replace('/','\'))
            $dir = Split-Path -Parent $dest
            if (Test-Path -LiteralPath $dir) { $d = Get-Item -LiteralPath $dir -Force; Assert-Regular $d; if (!$d.PSIsContainer) { throw "Xung dot thu muc: $dir" } }
            if (Test-Path -LiteralPath $dest) {
                $f = Get-Item -LiteralPath $dest -Force; Assert-Regular $f
                if ($f.PSIsContainer) { throw "Xung dot file: $dest" }
            }
        }
        if ($existing.Count) {
            $backup = Write-Backup $root (Join-Path $work 'before-restore.zip') -AllowEmpty -Scope $scope
            Write-Host "ZIP du phong: $backup" -ForegroundColor Yellow
        }
        $plan = [ordered]@{
            previous = @($existing | ForEach-Object Rel)
            incoming = @($meta.files | ForEach-Object path)
        }
        [IO.File]::WriteAllText((Join-Path $work 'restore-plan.json'), ($plan | ConvertTo-Json -Depth 4))
        Assert-Closed
        foreach ($item in $existing) {
            Assert-Closed
            $dest = Join-Path $old ($item.Rel.Replace('/','\'))
            [IO.Directory]::CreateDirectory((Split-Path -Parent $dest)) | Out-Null
            [IO.File]::Move($item.Full,$dest)
            $movedOld.Add($item.Rel)
        }
        foreach ($row in $meta.files) {
            Assert-Closed
            $rel = $row.path.Replace('/','\')
            $dest = Join-Path $root $rel
            [IO.Directory]::CreateDirectory((Split-Path -Parent $dest)) | Out-Null
            [IO.File]::Move((Join-Path $stage $rel),$dest)
            $movedNew.Add($row.path)
        }
        Assert-Closed
        Write-Host "Restore OK. Ban goc (neu co): $old" -ForegroundColor Green
        return $true
    } catch {
        $failure = $_.Exception.Message
        $rollbackErrors = @()
        foreach ($rel in $movedNew) {
            try {
                $destination = Join-Path $root ($rel.Replace('/','\'))
                Assert-SafePath $destination
                [IO.File]::Delete($destination)
            } catch { $rollbackErrors += $_.Exception.Message }
        }
        foreach ($rel in $movedOld) {
            try { $r = $rel.Replace('/','\'); [IO.File]::Move((Join-Path $old $r),(Join-Path $root $r)) } catch { $rollbackErrors += $_.Exception.Message }
        }
        if ($rollbackErrors.Count) { throw "Restore that bai: $failure. Hoan tac chua day du. Ban goc o $old. $rollbackErrors" }
        throw "Restore that bai; da hoan tac cac thay doi: $failure. Thu muc recovery: $work"
    } finally { Clear-Stage $stage $work }
}
function Test-SteamManifest([string]$game) {
    $game = Clean-Path $game
    $common = Split-Path -Parent $game
    if (!$common -or (Split-Path -Leaf $common) -ine 'common') { return $false }
    $apps = Split-Path -Parent $common
    if ((Split-Path -Leaf $apps) -ine 'steamapps') { return $false }
    $manifest = Join-Path $apps 'appmanifest_2379780.acf'
    if (!(Test-Path -LiteralPath $manifest -PathType Leaf)) { return $false }
    $acf = Get-Content -LiteralPath $manifest -Raw -Encoding UTF8
    return ($acf -match '"appid"\s*"2379780"' -and $acf -match '"installdir"\s*"([^"\\/]+)"' -and $Matches[1] -ieq (Split-Path -Leaf $game))
}
function Find-Game([string[]]$SteamRoots,[switch]$NonInteractive) {
    if ($GamePath) {
        $p = Clean-Path $GamePath
        if (Test-Path -LiteralPath $p -PathType Leaf) { $p = Split-Path -Parent $p }
        if (!(Test-Path -LiteralPath (Join-Path $p 'Balatro.exe') -PathType Leaf) -or !(Test-SteamManifest $p)) { throw 'Can Balatro Steam va appmanifest_2379780.acf khop thu muc game.' }
        return $p
    }
    $steam = @()
    foreach ($reg in @('HKCU:\Software\Valve\Steam','HKLM:\SOFTWARE\WOW6432Node\Valve\Steam','HKLM:\SOFTWARE\Valve\Steam')) {
        $v = Get-ItemProperty -LiteralPath $reg -ErrorAction SilentlyContinue
        if ($v) { foreach ($k in @('SteamPath','InstallPath')) { if ($v.PSObject.Properties[$k]) { $steam += $v.$k } } }
    }
    if (${env:ProgramFiles(x86)}) { $steam += (Join-Path ${env:ProgramFiles(x86)} 'Steam') }
    if ($env:ProgramFiles) { $steam += (Join-Path $env:ProgramFiles 'Steam') }
    if ($PSBoundParameters.ContainsKey('SteamRoots')) { $steam = $SteamRoots }
    $libraries = @($steam)
    foreach ($s in ($steam | Select-Object -Unique)) {
        if (!$s) { continue }
        $vdf = Join-Path $s 'steamapps\libraryfolders.vdf'
        if (Test-Path -LiteralPath $vdf) {
            foreach ($line in Get-Content -LiteralPath $vdf -Encoding UTF8) {
                if ($line -match '^\s*"(?:path|\d+)"\s*"([^"]+)"') {
                    $library = $Matches[1].Replace('\\','\')
                    if ([IO.Path]::IsPathRooted($library)) { $libraries += $library }
                }
            }
        }
    }
    $candidates = @()
    foreach ($s in ($libraries | Select-Object -Unique)) {
        if (!$s) { continue }
        $inst = 'Balatro'
        $manifest = Join-Path $s 'steamapps\appmanifest_2379780.acf'
        if (Test-Path -LiteralPath $manifest) {
            $m = Get-Content -LiteralPath $manifest -Raw -Encoding UTF8
            if ($m -match '"installdir"\s*"([^"\\/]+)"') { $inst = $Matches[1] }
        }
        $candidates += (Join-Path $s ('steamapps\common\' + $inst))
    }
    if (!$PSBoundParameters.ContainsKey('SteamRoots')) {
        foreach ($drive in Get-PSDrive -PSProvider FileSystem) {
            foreach ($sub in @('Steam\steamapps\common\Balatro','Games\SteamLibrary\steamapps\common\Balatro','SteamLibrary\steamapps\common\Balatro')) {
                $candidates += (Join-Path $drive.Root $sub)
            }
        }
    }
    $found = @($candidates | Select-Object -Unique | Where-Object {
        (Test-Path -LiteralPath (Join-Path $_ 'Balatro.exe') -PathType Leaf) -and (Test-SteamManifest $_)
    })
    if ($found.Count -eq 1) {
        return (Clean-Path $found[0])
    }
    if ($NonInteractive) { return }
    if ($found.Count -gt 1) { Write-Host ($found -join [Environment]::NewLine) }
    $GamePath = Read-Host 'Dan duong dan thu muc game Steam hoac Balatro.exe'
    if (!$GamePath) { throw 'Chua chon game.' }
    Find-Game
}
function Test-Smods([string]$dir) {
    return ((Test-Path -LiteralPath (Join-Path $dir 'lovely\core.toml') -PathType Leaf) -and (Test-Path -LiteralPath (Join-Path $dir 'src') -PathType Container) -and (Test-Path -LiteralPath (Join-Path $dir 'version.lua') -PathType Leaf))
}
function Test-AP([string]$dir) {
    return ((Test-Path -LiteralPath (Join-Path $dir 'randomizer.lua') -PathType Leaf) -and (Test-Path -LiteralPath (Join-Path $dir 'ap_connection.lua') -PathType Leaf) -and (Test-Path -LiteralPath (Join-Path $dir 'lovely.toml') -PathType Leaf) -and (Test-Path -LiteralPath (Join-Path $dir 'lua-apclientpp\lua-apclientpp.dll') -PathType Leaf))
}
$packageSpecs = @{
    Lovely = @{
        Url = 'https://github.com/ethangreen-dev/lovely-injector/releases/download/v0.9.0/lovely-x86_64-pc-windows-msvc.zip'
        Hash = '40b994a055ee75e5f2aba81e7ae06f2c17460e18cc346483089921899fadd1f7'
        Dll = 'version.dll'
    }
    Steamodded = @{
        Url = 'https://github.com/Steamodded/smods/archive/0540aa9d98b713bb334a8a5acfc0a6b1f459b318.zip'
        Hash = $null
        Version = '1.0.0~BETA-1224a-STEAMODDED'
    }
    BalatroAP = @{
        Url = 'https://github.com/BurndiL/BalatroAP/releases/download/v0.1.9f/BalatroAP.zip'
        Hash = '54f5817a44f2348003132f7da227ef538a0f981a38ae4eb5a1e0edaf17c17a09'
    }
}
function Get-SmodsVersion([string]$dir) {
    $version = Get-Content -LiteralPath (Join-Path $dir 'version.lua') -Raw -Encoding UTF8
    if ($version -match '^\s*return\s+["'']([^"'']+)["'']') { return $Matches[1] }
}
function Get-Package([string]$component,[string]$stage) {
    $spec = $packageSpecs[$component]
    $cache = Join-Path $packages ($component + '.zip')
    Assert-SafePath $cache
    $download = $cache + '.' + [guid]::NewGuid().ToString('N') + '.download'
    $cached = Test-Path -LiteralPath $cache
    try {
        $path = $cache
        if (!$cached) {
            Write-Host "Thieu $component. Nguon: $($spec.Url)"
            if ((Read-Host 'Nhap D de tai ban co dinh chua test trong game') -ine 'D') { throw "Chua co package: $cache" }
            [IO.Directory]::CreateDirectory($packages) | Out-Null
            [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
            Invoke-WebRequest -UseBasicParsing -Uri $spec.Url -OutFile $download -TimeoutSec 120
            $path = $download
        }
        try {
            if ($spec.Hash -and (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ine $spec.Hash) {
                throw 'SHA-256 package khong khop.'
            }
            Expand-ModZip $path $stage
            if ($component -eq 'Lovely') {
                $valid = @(Get-ChildItem -LiteralPath $stage -Recurse -File -Filter $spec.Dll | ForEach-Object FullName)
            } else {
                $candidates = @($stage) + @(Get-ChildItem -LiteralPath $stage -Directory | ForEach-Object FullName)
                $valid = @(if ($component -eq 'Steamodded') {
                    $candidates | Where-Object { (Test-Smods $_) -and (Get-SmodsVersion $_) -ceq $spec.Version }
                } else { $candidates | Where-Object { Test-AP $_ } })
            }
            if ($valid.Count -ne 1) { throw 'Package sai cau truc hoac phien ban.' }
        } catch {
            if ($cached) { throw "Cache khong hop le: $cache. Di chuyen file ra khoi Packages va chay lai. $($_.Exception.Message)" }
            throw
        }
        if (!$cached) { [IO.File]::Move($download,$cache) }
        return $valid[0]
    } finally {
        if (Test-Path -LiteralPath $download -PathType Leaf) { [IO.File]::Delete($download) }
    }
}
function Expand-ModZip([string]$path,[string]$dest) {
    # Only user-approved, official package ZIPs. Extract to new folder; reject traversal and collisions.
    [IO.Directory]::CreateDirectory($dest) | Out-Null
    if ((Get-Item -LiteralPath $path).Length -gt 520MB) { throw 'Package qua lon.' }
    $archive = [IO.Compression.ZipFile]::OpenRead($path)
    try {
        $prefix = $dest.TrimEnd('\') + '\'; $total = 0L; $seen = @{}
        if ($archive.Entries.Count -gt 20000) { throw 'Mod ZIP qua nhieu entry.' }
        foreach ($entry in $archive.Entries) {
            Assert-ZipEntry $entry
            $name = $entry.FullName.Replace('\','/')
            if ($name -match '(^/|:|(^|/)\.\.?(/|$))') { throw "Duong dan ZIP khong an toan: $name" }
            $parts = $name.TrimEnd('/').Split('/')
            foreach ($part in $parts) {
                if (!$part -or $part -match '[<>"|?*\x00-\x1f]' -or $part -match '[ .]$' -or $part -match '^(?i:CON|PRN|AUX|NUL|COM[0-9]|LPT[0-9])(?:\.|$)') { throw "Ten ZIP khong an toan: $name" }
            }
            $target = [IO.Path]::GetFullPath((Join-Path $dest ($name.Replace('/','\'))))
            if (!$target.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)) { throw 'ZIP thoat thu muc.' }
            $key = $target.TrimEnd('\')
            if ($seen.ContainsKey($key)) { throw 'Mod ZIP trung duong dan.' }; $seen[$key] = $true
            if ($name.EndsWith('/')) {
                if ($entry.Length -ne 0) { throw 'Entry thu muc co du lieu.' }
                $null = Read-ZipEntry $entry
                [IO.Directory]::CreateDirectory($target) | Out-Null
                continue
            }
            $total += $entry.Length
            if ($total -gt 512MB) { throw 'Mod ZIP vuot 512 MiB.' }
            [IO.Directory]::CreateDirectory((Split-Path -Parent $target)) | Out-Null
            $output = [IO.File]::Open($target,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write)
            try { $null = Read-ZipEntry $entry $output } finally { $output.Dispose() }
        }
    } finally { $archive.Dispose() }
}
function Assert-ModPatches([string]$steamoddedDir,[string]$apDir) {
    $patchFile = Join-Path $apDir 'lovely.toml'
    $utilsFile = Join-Path $steamoddedDir 'src/utils.lua'
    Assert-SafePath $patchFile
    Assert-SafePath $utilsFile
    $patch = Get-Content -LiteralPath $patchFile -Raw -Encoding UTF8
    if ($patch -cmatch 'function convert_save_data\(\)' -and
        (!(Test-Path -LiteralPath $utilsFile -PathType Leaf) -or
            (Get-Content -LiteralPath $utilsFile -Raw -Encoding UTF8) -cnotmatch 'function convert_save_data\(\)')) {
        throw 'BalatroAP dang can patch convert_save_data() ma Steamodded hien tai khong co. Hay dung Steamodded beta-1224a voi BalatroAP v0.1.9f.'
    }
}
function Confirm-Mods([string]$game) {
    Assert-Closed
    $mods = Join-Path $root 'Mods'
    Assert-SafePath $mods
    Assert-SafePath $game
    $oldDll = Join-Path $game 'version.dll'
    $newDll = Join-Path $game 'winmm.dll'
    $loaders = @(foreach ($dll in @($oldDll,$newDll)) {
        Assert-SafePath $dll
        if (Test-Path -LiteralPath $dll) {
            if (!(Test-Path -LiteralPath $dll -PathType Leaf)) { throw "Xung dot DLL: $dll" }
            $dll
        }
    })
    if ($loaders.Count -gt 1) { throw 'Co ca version.dll va winmm.dll. Hay kiem tra va tu di chuyen loader thua.' }
    foreach ($name in @('dinput8.dll','dxgi.dll','winhttp.dll')) {
        if (Test-Path -LiteralPath (Join-Path $game $name)) { throw "Loader co the xung dot: $name. Hay kiem tra thu muc game." }
    }
    $folders = @(if (Test-Path -LiteralPath $mods) {
        if (Get-ChildItem -LiteralPath $mods -File -Filter '*.zip' -Force) {
            throw 'Co mod dang ZIP trong Mods. Hay kiem tra va giai nen mod can dung de tranh cai trung.'
        }
        Get-ChildItem -LiteralPath $mods -Directory -Force
    })
    foreach ($folder in $folders) { Assert-Regular $folder }
    $sm = @($folders | Where-Object { Test-Smods $_.FullName })
    $ap = @($folders | Where-Object { Test-AP $_.FullName })
    if ($sm.Count -gt 1 -or $ap.Count -gt 1) { throw 'Co nhieu ban Steamodded/BalatroAP. Hay giu dung mot ban.' }
    foreach ($folder in @($sm) + @($ap)) {
        if (Test-Path -LiteralPath (Join-Path $folder.FullName '.lovelyignore')) { throw "Mod bi tat: $($folder.FullName)" }
    }
    $recognized = @(@($sm) + @($ap) | ForEach-Object FullName)
    if ($folders | Where-Object { $_.Name -match '^(smods|Steamodded|BalatroAP)' -and $_.FullName -notin $recognized }) {
        throw 'Co thu muc mod thieu file. Hay kiem tra va tu di chuyen thu muc hong.'
    }
    if ($sm.Count) {
        $version = Get-SmodsVersion $sm[0].FullName
        if ($version -match 'BETA-(03\d{2}|04\d{2}|05\d{2}|06(?:0\d|1[0-3]))[a-z]') {
            throw "Steamodded $version duoi yeu cau cua BalatroAP v0.1.9f. Hay kiem tra huong dan cap nhat."
        }
        if ($version -ne $packageSpecs.Steamodded.Version) { Write-Warning "Steamodded $version khac ban co dinh. Kiem tra tuong thich." }
    }
    if ($loaders -contains $newDll) { Write-Warning 'Phat hien winmm.dll. Kiem tra phien ban Lovely voi Steamodded; bo tai co dinh dung version.dll.' }
    $missing = [ordered]@{}
    if (!$sm.Count) { $missing.Steamodded = Join-Path $mods 'smods' }
    if (!$ap.Count) { $missing.BalatroAP = Join-Path $mods 'BalatroAP' }
    if (!$loaders.Count) { $missing.Lovely = Join-Path $game $packageSpecs.Lovely.Dll }

    $token = '.balatro-lite-' + [guid]::NewGuid().ToString('N')
    $appStage = Join-Path $env:APPDATA $token
    $gameStage = Join-Path $game $token
    $staged = @{}
    $moved = [Collections.Generic.List[string]]::new()
    try {
        foreach ($component in $missing.Keys) {
            $base = if ($component -eq 'Lovely') { $gameStage } else { $appStage }
            $staged[$component] = Get-Package $component (Join-Path $base $component)
        }
        $steamoddedDir = if ($sm.Count) { $sm[0].FullName } else { $staged.Steamodded }
        $apDir = if ($ap.Count) { $ap[0].FullName } else { $staged.BalatroAP }
        Assert-ModPatches $steamoddedDir $apDir
        if (!$missing.Count) {
            Write-Host 'Da tim thay ba thanh phan mod.'
            return
        }
        [IO.Directory]::CreateDirectory($mods) | Out-Null
        foreach ($component in $missing.Keys) {
            Assert-Closed
            $target = $missing[$component]
            Assert-SafePath $target
            if ($component -eq 'Lovely') { [IO.File]::Move($staged[$component],$target) }
            else { [IO.Directory]::Move($staged[$component],$target) }
            $moved.Add($component)
        }
        Write-Host ('Da cai: ' + ($moved -join ', '))
    } catch {
        $installFailure = $_.Exception.Message
        $rollbackErrors = @()
        foreach ($component in $moved) {
            try {
                if ($component -eq 'Lovely') { [IO.File]::Move($missing[$component],$staged[$component]) }
                else { [IO.Directory]::Move($missing[$component],$staged[$component]) }
            } catch { $rollbackErrors += $missing[$component] }
        }
        if ($rollbackErrors.Count) { throw "Cai mod loi: $installFailure. Kiem tra cac duong dan chua hoan tac: $rollbackErrors" }
        throw
    } finally {
        Clear-Stage $appStage $env:APPDATA
        Clear-Stage $gameStage $game
    }
}
function Get-BackupDestination([string]$directory,[string]$name) {
    $candidate = Join-Path $directory $name
    $number = 1
    while (Test-Path -LiteralPath $candidate) {
        $candidate = Join-Path $directory ("{0}_{1}.zip" -f [IO.Path]::GetFileNameWithoutExtension($name), $number)
        $number++
    }
    $candidate
}
function Enter-Operation {
    $lockDir = Join-Path $env:LOCALAPPDATA 'Balatro-Lite'
    $lockPath = Join-Path $lockDir 'operation.lock'
    Assert-SafePath $lockPath
    [IO.Directory]::CreateDirectory($lockDir) | Out-Null
    try { [IO.File]::Open($lockPath,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None) }
    catch [IO.IOException] { throw "Khong the khoa thao tac. Kiem tra cua so Start/End khac: $($_.Exception.Message)" }
}

if ($LibraryOnly) { return }

try {
    $lock = Enter-Operation
    Write-Host "=== BALATRO LITE 0.2 / $Action ===" -ForegroundColor Cyan
    Assert-Closed
    Write-Host "Save: $root"
    if ($Action -eq 'Start') {
        $game = Find-Game
        Write-Host "Game: $game"
        Confirm-Mods $game
        if (!$ArchivePath) {
            Write-Host '[1] Restore save and play'
            Write-Host '[2] Start without restoring'
            Write-Host '[0] Exit'
            $choice = Read-Host 'Chon 1, 2 hoac 0'
            if (!$choice -or $choice -eq '0') { return }
            if ($choice -eq '1') { $ArchivePath = Read-Host 'Dan duong dan ZIP do Balatro Lite tao'; if (!$ArchivePath) { throw 'Chua chon ZIP.' } }
            elseif ($choice -ne '2') { throw 'Da huy.' }
        }
        if ($ArchivePath) {
            Write-Warning 'Truoc khi restore, tat Steam Cloud rieng cho Balatro de tranh Steam ghi de save.'
            if (!(Restore-Backup (Clean-Path $ArchivePath) -Interactive)) { return }
        }
        Assert-Closed
        Start-Process 'steam://rungameid/2379780'
        $deadline = [DateTime]::UtcNow.AddSeconds(20)
        while (!(Get-Process Balatro -ErrorAction SilentlyContinue)) {
            if ([DateTime]::UtcNow -ge $deadline) { throw 'Steam chua mo Balatro. Kiem tra Steam dang dang nhap va thu Play trong Steam.' }
            Start-Sleep -Milliseconds 400
        }
        Write-Host 'Da gui lenh mo game. Chon profile Archipelago, room va slot dung. Steam phai dang dang nhap.'
    } else {
        if (!$ProfileId) { Write-Host 'Se luu cac profile co file save hop le. ZIP co the gom profile vanilla.' }
        $name = 'Balatro_' + (Get-Date -Format 'yyyy-MM-dd_HH-mm-ss') + '.zip'
        if (!$OutputPath) {
            $docs = [Environment]::GetFolderPath('MyDocuments')
            if (!$docs -or !(Test-Path -LiteralPath $docs -PathType Container)) { $docs = $env:USERPROFILE }
            $default = Get-BackupDestination $docs $name
            $OutputPath = Read-Host "Dan thu muc hoac ten ZIP (Enter = $default)"
            if (!$OutputPath) { $OutputPath = $default }
        }
        $OutputPath = Clean-Path $OutputPath
        if (Test-Path -LiteralPath $OutputPath -PathType Container) { $OutputPath = Get-BackupDestination $OutputPath $name }
        if ([IO.Path]::GetExtension($OutputPath) -ine '.zip') { throw 'Dich phai la thu muc ton tai hoac ten file .zip.' }
        $result = Write-Backup $root $OutputPath -OnlyProfile $ProfileId
        Write-Host ("Dung luong: {0:N0} byte" -f (Get-Item -LiteralPath $result).Length)
        Write-Host "ZIP: $result" -ForegroundColor Green
        Write-Host ('SHA-256: ' + (Get-FileHash -LiteralPath $result -Algorithm SHA256).Hash)
        Write-Host 'Hay tai ZIP ve may that TRUOC khi tra may ao.'
        if (!$NoOpenFolder) { Start-Process explorer.exe -ArgumentList ('"' + (Split-Path -Parent $result) + '"') }
    }
} catch {
    Write-Host ('LOI: ' + $_.Exception.Message) -ForegroundColor Red
    exit 1
} finally { if ($null -ne $lock) { $lock.Dispose() } }
