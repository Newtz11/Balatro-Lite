$ErrorActionPreference = 'Stop'
$originalAppData = $env:APPDATA
$originalLocalAppData = $env:LOCALAPPDATA
$testRoot = Join-Path ([IO.Path]::GetTempPath()) ('Balatro-Lite-test-' + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($testRoot) | Out-Null
$passed = 0
function Require($condition,[string]$message) {
    if (!$condition) { throw $message }
}
function Reject([scriptblock]$body,[string]$pattern) {
    try { $null = & $body } catch {
        if ($_.Exception.Message -like "*$pattern*") { return }
        throw
    }
    throw "Expected rejection: $pattern"
}
function Pass([string]$name) {
    $script:passed++
    Write-Host "PASS $name"
}
function Put([string]$path,[string]$value) {
    [IO.Directory]::CreateDirectory((Split-Path -Parent $path)) | Out-Null
    [IO.File]::WriteAllText($path,$value)
}
function New-ZipFixture([string]$path,[array]$entries) {
    $zip = [IO.Compression.ZipFile]::Open($path,[IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($row in $entries) {
            $entry = $zip.CreateEntry($row.Name)
            if ($row.ContainsKey('Flags')) {
                $field = $entry.GetType().GetField('_externalFileAttr',[Reflection.BindingFlags]'Instance,NonPublic')
                $field.SetValue($entry,[uint32]$row.Flags)
            }
            $writer = [IO.StreamWriter]::new($entry.Open())
            try { $writer.Write([string]$row['Text']) } finally { $writer.Dispose() }
        }
    } finally { $zip.Dispose() }
}

try {
    $env:APPDATA = Join-Path $testRoot 'Roaming'
    $env:LOCALAPPDATA = Join-Path $testRoot 'Local'
    . (Join-Path (Split-Path -Parent $PSScriptRoot) 'Balatro-Lite.ps1') -Action End -LibraryOnly
    $packages = Join-Path $testRoot 'Packages'
    [IO.Directory]::CreateDirectory($packages) | Out-Null

    $steam = Join-Path $testRoot 'Steam'
    $library = Join-Path $testRoot ('Thu vien ' + [char]0x0110)
    $game = Join-Path $library 'steamapps\common\Balatro Steam'
    $exe = Join-Path $game 'Balatro.exe'
    Put (Join-Path $steam 'steamapps\libraryfolders.vdf') ('"path" "' + $library.Replace('\','\\') + '"')
    Require (!(Find-Game -SteamRoots @($steam) -NonInteractive)) 'Game incorrectly detected'
    Pass 'missing Steam game'
    Put (Join-Path $library 'steamapps\appmanifest_2379780.acf') '"appid" "2379780" "installdir" "Balatro Steam"'
    Put $exe 'fake exe'
    Require ((Find-Game -SteamRoots @($steam) -NonInteractive) -ceq $game) 'Custom library not detected'
    $GamePath = '"' + $exe + '"'
    Require ((Find-Game) -ceq $game) 'Quoted manual exe did not resolve'
    $GamePath = ''
    Pass 'Steam manifest, custom library, spaces and Unicode'

    $mods = Join-Path $root 'Mods'
    $smodsZip = Join-Path $packages 'Steamodded.zip'
    $apZip = Join-Path $packages 'BalatroAP.zip'
    $lovelyZip = Join-Path $packages 'Lovely.zip'
    New-ZipFixture $smodsZip @(
        @{Name='smods/version.lua';Text='return "1.0.0~BETA-1224a-STEAMODDED"'}
        @{Name='smods/lovely/core.toml';Text='fixture'}
        @{Name='smods/src/core.lua';Text='fixture'}
        @{Name='smods/src/utils.lua';Text='function convert_save_data()'}
    )
    New-ZipFixture $lovelyZip @(@{Name='version.dll';Text='fake loader'})
    $apEntries = @(foreach ($name in @('randomizer.lua','ap_connection.lua','lovely.toml','lua-apclientpp/lua-apclientpp.dll')) {
        $content = if ($name -eq 'lovely.toml') { 'pattern = "function convert_save_data()"' } else { 'fixture' }
        @{Name="BalatroAP/$name";Text=$content}
    })
    New-ZipFixture $apZip $apEntries
    $packageSpecs.Lovely.Hash = (Get-FileHash -LiteralPath $lovelyZip).Hash
    $packageSpecs.BalatroAP.Hash = ('0' * 64)
    Reject { Confirm-Mods $game } 'SHA-256 package'
    Require (!(Test-Path -LiteralPath $mods)) 'Partial installation after bad package'
    Require (!(Test-Path -LiteralPath (Join-Path $game 'version.dll'))) 'Loader installed after bad package'
    Pass 'bad package cache rejected before installation'
    $packageSpecs.BalatroAP.Hash = (Get-FileHash -LiteralPath $apZip).Hash
    Confirm-Mods $game
    Require ((Test-Smods (Join-Path $mods 'smods')) -and (Test-AP (Join-Path $mods 'BalatroAP'))) 'Mods missing'
    Pass 'install all missing components from valid offline cache'
    [IO.File]::Delete($lovelyZip)
    [IO.File]::Delete($apZip)
    Confirm-Mods $game
    Pass 'complete installation skips packages'
    [IO.File]::Delete((Join-Path $game 'version.dll'))
    New-ZipFixture $lovelyZip @(@{Name='version.dll';Text='replacement loader'})
    $packageSpecs.Lovely.Hash = (Get-FileHash -LiteralPath $lovelyZip).Hash
    Confirm-Mods $game
    Require ([IO.File]::Exists((Join-Path $game 'version.dll'))) 'Single missing loader not installed'
    Pass 'install one missing component only'
    $utils = Join-Path $mods 'smods\src\utils.lua'
    Put $utils 'function convert_save_data(profile, silent)'
    Reject { Confirm-Mods $game } 'patch convert_save_data()'
    Put $utils 'function convert_save_data()'
    $conflict = Join-Path $game 'winmm.dll'
    Put $conflict 'conflicting loader'
    Reject { Confirm-Mods $game } 'Co ca version.dll va winmm.dll'
    [IO.File]::Delete($conflict)
    Pass 'incompatible patch and multiple loaders detected'
    $main = Join-Path (Split-Path -Parent $PSScriptRoot) 'Balatro-Lite.ps1'
    $startOutput = '0' | & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $main -Action Start -GamePath $exe
    Require ($LASTEXITCODE -eq 0 -and ($startOutput -join ' ') -like '*[[]0] Exit*') 'Start did not reach and exit its menu'
    Pass 'Start entry point reaches menu and exits without launching'

    $profile = Join-Path $root '7'
    $run = Join-Path $profile 'save.jkr'
    $stale = Join-Path $profile 'meta.jkr'
    $vanilla = Join-Path $root '1\profile.jkr'
    $settingsPath = Join-Path $root 'APSettings.json'
    Put $vanilla 'vanilla source'
    Put $run 'original run'
    Put $settingsPath '{"APAddress":"server","APPort":38281,"APSlot":"Test","APPassword":"fake-secret","unknown":"private"}'
    Put (Join-Path $root 'settings.jkr') 'local preferences'
    $name = 'Balatro_2026-12-10_12-00-00.zip'
    $zipPath = Get-BackupDestination $testRoot $name
    $null = Write-Backup $root $zipPath -OnlyProfile '7'
    $manifest = Read-Backup $zipPath
    Require (@($manifest.files).Count -eq 2) 'Unexpected portable files'
    $inspect = Join-Path $testRoot 'inspect'
    $null = Read-Backup $zipPath $inspect
    $settings = [IO.File]::ReadAllText((Join-Path $inspect 'APSettings.json')) | ConvertFrom-Json
    Require ($settings.APSlot -ceq 'Test' -and @($settings.PSObject.Properties).Count -eq 3) 'Settings not sanitized'
    Pass 'first backup, dynamic profile, password and unknown settings excluded'
    $second = Get-BackupDestination $testRoot $name
    Require ($second -ine $zipPath) 'Backup name collision'
    $null = Write-Backup $root $second
    Require (@((Read-Backup $second).files).Count -eq 3) 'Fallback missed verified numeric profile save'
    Reject { Write-Backup $root $zipPath } 'ZIP da ton tai'
    Reject { Write-Backup $root (Join-Path $root 'i.zip') } 'trong thu muc Balatro'
    Pass 'repeat backup, fallback, no overwrite and no nested ZIP'
    $junction = Join-Path $testRoot 'linked-destination'
    $null = New-Item -ItemType Junction -Path $junction -Target $root
    try { Reject { Write-Backup $root (Join-Path $junction 'i.zip') } 'Khong ho tro link/junction' }
    finally { [IO.Directory]::Delete($junction) }
    Pass 'filesystem junction cannot redirect backup into the save tree'

    $sourceRoot = $root
    $root = Join-Path $testRoot 'Clean Balatro'
    Require (Restore-Backup $zipPath) 'Restore returned false'
    Require ([IO.File]::ReadAllText((Join-Path $root '7\save.jkr')) -ceq 'original run') 'Fresh restore failed'
    Pass 'restore on clean destination'
    $root = $sourceRoot
    Put $run 'changed'
    Put $stale 'stale AP data'
    Put $vanilla 'vanilla target'
    $modHash = (Get-FileHash -LiteralPath (Join-Path $mods 'smods\version.lua')).Hash
    function Read-Host { return 'CANCEL' }
    try { Require (!(Restore-Backup $second -Interactive)) 'Declined restore proceeded' }
    finally { Remove-Item Function:Read-Host }
    Require ([IO.File]::ReadAllText($vanilla) -ceq 'vanilla target') 'Declined restore changed vanilla'
    Pass 'wide restore scope requires confirmation'
    Require (Restore-Backup $zipPath) 'Restore returned false'
    Require ([IO.File]::ReadAllText($run) -ceq 'original run') 'Wrong restored run'
    Require (!(Test-Path -LiteralPath $stale)) 'Stale AP metadata remains'
    Require ([IO.File]::ReadAllText($vanilla) -ceq 'vanilla target') 'Vanilla save changed'
    Require ((Get-FileHash -LiteralPath (Join-Path $mods 'smods\version.lua')).Hash -ceq $modHash) 'Mod changed'
    $prior = @(Get-ChildItem -LiteralPath $recovery -Recurse -Filter before-restore.zip)
    Require ($prior.Count -eq 1) 'Missing recovery backup'
    Require (Restore-Backup $prior[0].FullName) 'Recovery restore returned false'
    Require ([IO.File]::ReadAllText($run) -ceq 'changed') 'Recovery archive failed'
    Pass 'existing restore, stale removal, vanilla/mod preservation and undo'

    $tampered = Join-Path $testRoot 'tampered.zip'
    $manifestJson = $manifest | ConvertTo-Json -Depth 5 -Compress
    $portable = [IO.File]::ReadAllText((Join-Path $inspect 'APSettings.json'))
    New-ZipFixture $tampered @(
        @{Name='manifest.json';Text=$manifestJson}
        @{Name='data/APSettings.json';Text=$portable}
        @{Name='data/7/save.jkr';Text='modified run'}
    )
    Reject { Read-Backup $tampered } 'SHA-256 khong khop'
    Pass 'wrong SHA-256 rejected'
    $duplicate = Join-Path $testRoot 'duplicate.zip'
    New-ZipFixture $duplicate @(@{Name='data/7/save.jkr'},@{Name='DATA/7/SAVE.JKR'})
    # A case-variant data prefix is also an invalid path.
    Reject { Read-Backup $duplicate } 'ZIP trung entry'
    $traversal = Join-Path $testRoot 'traversal.zip'
    New-ZipFixture $traversal @(
        @{Name='manifest.json';Text='{"format":"balatro-lite-save","version":2,"files":[{"path":"../outside.jkr"}]}'}
        @{Name='data/../outside.jkr'}
    )
    Reject { Read-Backup $traversal } 'Manifest khong hop le'
    Reject { Expand-ModZip $traversal (Join-Path $testRoot 'unsafe-stage') } 'khong an toan'
    $link = Join-Path $testRoot 'link.zip'
    New-ZipFixture $link @(@{Name='data/7/save.jkr';Flags=2684354560L})
    Reject { Read-Backup $link } 'ZIP chua link'
    $invalid = Join-Path $testRoot 'truncated.zip'
    Put $invalid 'PK'
    Reject { Read-Backup $invalid } 'Central Directory'
    Pass 'traversal, duplicate, link and truncated ZIP rejected'
    $legacy = Join-Path $testRoot 'v1.zip'
    New-ZipFixture $legacy @(@{Name='manifest.json';Text='{"format":"balatro-lite-save","version":1,"files":[]}'})
    Reject { Read-Backup $legacy } 'ZIP v0.1'
    Pass 'legacy restore rejected with migration guidance'
    $wrongGame = Join-Path $testRoot 'wrong-game.zip'
    New-ZipFixture $wrongGame @(@{Name='manifest.json';Text='{"format":"other-game","version":2,"files":[]}'})
    Reject { Read-Backup $wrongGame } 'Sai dinh dang'
    $wrongCrc = Join-Path $testRoot 'wrong-crc.zip'
    [IO.File]::Copy($zipPath,$wrongCrc)
    $zipBytes = [IO.File]::ReadAllBytes($wrongCrc)
    for ($index = 0; $index -lt $zipBytes.Length - 19; $index++) {
        if ([BitConverter]::ToUInt32($zipBytes,$index) -eq 0x02014B50) {
            $zipBytes[$index + 16] = $zipBytes[$index + 16] -bxor 1
            break
        }
    }
    [IO.File]::WriteAllBytes($wrongCrc,$zipBytes)
    Reject { Read-Backup $wrongCrc } 'hoac CRC'
    Pass 'wrong game and corrupt CRC rejected'

    $before = [IO.File]::ReadAllText($run)
    $realAssertClosed = (Get-Command Assert-Closed).ScriptBlock
    function Assert-Closed {
        if ([IO.File]::Exists($run) -and [IO.File]::ReadAllText($run) -ceq 'original run') { throw 'simulated failure after installing new run' }
    }
    try { Reject { Restore-Backup $zipPath } 'da hoan tac' } finally { Set-Item Function:Assert-Closed $realAssertClosed }
    Require ([IO.File]::ReadAllText($run) -ceq $before) 'Rollback lost original run'
    Require ([IO.File]::Exists($stale)) 'Rollback lost original metadata'
    Pass 'rollback after partial commit'
    function Get-Process { [pscustomobject]@{ProcessName='Balatro'} }
    try { Reject { Assert-Closed } 'thoat Balatro' } finally { Remove-Item Function:Get-Process }
    Pass 'running Balatro blocks operations (simulated process)'
    $handle = Enter-Operation
    $cliZip = Join-Path $testRoot 'cli.zip'
    try {
        Reject { Enter-Operation } 'Khong the khoa thao tac'
        $cliOutput = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $main -Action End -OutputPath $cliZip -NoOpenFolder
        Require ($LASTEXITCODE -eq 1 -and ($cliOutput -join ' ') -like '*Khong the khoa thao tac*') 'Second process acquired lock'
    } finally { $handle.Dispose() }
    (Enter-Operation).Dispose()
    Pass 'parallel operation lock and release'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $main -Action End -OutputPath $cliZip -NoOpenFolder -ProfileId 7
    Require ($LASTEXITCODE -eq 0 -and [IO.File]::Exists($cliZip)) 'End entry point did not create backup'
    $null = Read-Backup $cliZip
    Pass 'End entry point writes a verified ZIP'
} finally {
    $env:APPDATA = $originalAppData
    $env:LOCALAPPDATA = $originalLocalAppData
    if ([IO.Directory]::Exists($testRoot)) {
        $verifiedRoot = [IO.Path]::GetFullPath($testRoot)
        $tempPrefix = [IO.Path]::Combine([IO.Path]::GetTempPath(), 'Balatro-Lite-test-')
        if (!$verifiedRoot.StartsWith($tempPrefix,[StringComparison]::OrdinalIgnoreCase)) { throw 'Unexpected test cleanup path.' }
        [IO.Directory]::Delete($verifiedRoot,$true)
    }
}
Write-Host "PASS $passed checks on Windows PowerShell $($PSVersionTable.PSVersion)"
