#requires -Version 5.1
param([string]$Python,[string]$JavaHome,[string]$Scratch)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Test-Folder.ps1')
Assert-TestFolder $Scratch @($JavaHome)
if (Test-Path $Scratch) { throw 'Use a fresh fixture folder' }
function Folder($dir) { [IO.Directory]::CreateDirectory($dir).FullName }
$script:passed = 0
function Check($ok,$name) { if (!$ok) { throw $name }; $script:passed++; Write-Host "PASS $name" }
function Refuse($code,$name) {
  $reason = ''
  try { & $code } catch { $reason = $_.Exception.Message }
  Check ([bool]$reason) $name
}
$state = Folder "$Scratch\player\state"
$served = Folder "$Scratch\served"
$rt = "$Scratch\runtime"
& $Python -B "$PSScriptRoot\render_pack.py" $rt
if ($LASTEXITCODE) { throw 'Cannot render scripts' }
& $Python -B "$PSScriptRoot\pack_fixtures.py" $served
if ($LASTEXITCODE) { throw 'Cannot make fixture' }
$start = [Diagnostics.ProcessStartInfo]::new($Python,'-B "' + $PSScriptRoot + '\update_server.py" "' + $served + '"')
$start.UseShellExecute = $false; $start.RedirectStandardOutput = $true; $start.CreateNoWindow = $true
$server = [Diagnostics.Process]::Start($start)
try {
  $port = [int]$server.StandardOutput.ReadLine()
  if (!$port) { throw 'Missing server' }
  $local = "http://127.0.0.1:$port/packs/LOD-4K-Pack.zip"
  $file = "$rt\Scenery-Pack.ps1"
  $text = [IO.File]::ReadAllText($file)
  $pin = 'https://pub-b1c968718af347a89989248d61d26fdb.r2.dev/packs/LOD-4K-Pack.zip'
  Check ($text.Contains($pin)) 'Pinned pack URL'
  $text = $text.Replace($pin,$local).Replace("Get-ItemProperty -LiteralPath 'HKCU:", "Get-ItemProperty -LiteralPath 'NoRegistry:")
  [IO.File]::WriteAllText($file,$text,[Text.Encoding]::UTF8)
  $env:USERPROFILE = Folder "$Scratch\profile"
  Add-Type -AssemblyName System.Windows.Forms
  . "$rt\Scenery-Configuration.ps1"
  . "$rt\Scenery-Pack.ps1"
  $source = Get-Item "$served\LOD-4K-Pack.zip"
  $inner = Get-Item "$served\inner.zip"
  $hash = (Get-FileHash $source.FullName).Hash.ToLowerInvariant()
  $info = @{url=$local;archiveBytes=$source.Length;unpackedBytes=(2MB + 2*$inner.Length + 3);sha256=$hash}
  $name = ".lod-4k-pack.$hash.partial"
  $dest = Folder "$Scratch\packs\$([char]0x6e38) 4K"
  $partial = Join-Path $dest $name
  $script:scans = 0
  function Get-PackFree { $script:available }
  function Install($where,$cancel={ $false },$verify={ param($path) $script:scans++; [IO.File]::Exists("$path\mods\fixture.jar") }) {
    Invoke-PackInstall $info $where $state $JavaHome { } $cancel { $true } $verify
  }
  foreach ($dir in @("$Scratch\player",$state,(Folder "$Scratch\player\runtime"),(Folder "$Scratch\player\.hd-control"))) {
    Refuse { Assert-PackFolder $dir $state } "Reject install path $dir"
  }
  $link = New-Item -ItemType Junction -Path "$Scratch\linked" -Target $dest
  Refuse { Assert-PackFolder $link.FullName $state } 'Reject junction'
  $script:available = $info.archiveBytes + $info.unpackedBytes + 1GB - 1
  Refuse { Install $dest } 'Enforce free space before download'
  Check (!(Test-Path $partial) -and !(Test-Path "$served\log.txt")) 'No network request on insufficient space'
  $script:available++
  [IO.File]::WriteAllText("$served\mode.txt",'slow')
  Refuse { Install $dest { (Test-Path $partial) -and (Get-Item $partial).Length -gt 0 } } 'Stop the transfer'
  $offset = (Get-Item $partial).Length
  Check ($offset -gt 0 -and $offset -lt $info.archiveBytes) 'Preserve partial on cancel'
  $script:available -= $offset
  [IO.File]::WriteAllText("$served\mode.txt",'droponce')
  Install $dest
  Check ((Get-Content "$served\log.txt") -contains "droponce bytes=$offset-") 'Resume at exact offset with only remaining space'
  Check ($script:scans -eq 1 -and !(Test-Path $partial)) 'Scan and remove owned partial on success'
  Check ((Get-FileHash "$dest\Disc1-4K\area.zip").Hash -eq (Get-FileHash $inner.FullName).Hash) 'JDK ZIP64 keeps inner ZIP closed'
  Refuse { Assert-PackFolder $dest $state } 'Protect existing pack'
  $unsafe = Folder "$Scratch\unsafe"
  foreach ($i in 0..4) {
    Refuse { Invoke-PackExtract "$served\bad$i.zip" $unsafe 2 $JavaHome { } } "Reject unsafe entry $i"
    Check (!(Test-Path "$unsafe\mods")) 'Check all names before first write'
  }
  $script:available = $info.archiveBytes + $info.unpackedBytes + 1GB
  $mismatch = Folder "$Scratch\wrong-hash"
  [IO.File]::WriteAllText("$served\mode.txt",'bad')
  Refuse { Install $mismatch } 'Reject incorrect SHA-256 before extraction'
  Check (!(Test-Path "$mismatch\mods") -and $script:scans -eq 1) 'Bad content cannot reach extraction or scan'
  [IO.File]::WriteAllText("$served\mode.txt",'ok')
  $bad = Folder "$Scratch\incomplete"
  Refuse { Install $bad { $false } { $false } } 'Do not accept failed scan'
  Check ((Get-FileHash "$bad\$name").Hash -eq $hash) 'Failed scan retains complete temporary file'
  foreach ($location in @((Folder "$env:USERPROFILE\Downloads"),(Folder "$Scratch\manual"))) {
    $target = Folder "$location\new"
    $manual = Join-Path $location $source.Name
    Copy-Item $source.FullName $manual
    [IO.File]::SetAttributes($manual,'ReadOnly')
    $before = (Get-Item "$served\log.txt").Length
    $script:available = $info.unpackedBytes + 1GB - 1
    Refuse { Install $target } 'Local ZIP requires unpacked space and margin'
    $script:available++
    Install $target
    Check ((Get-FileHash $manual).Hash -eq $hash -and (Get-Item $manual).IsReadOnly -and (Get-Item "$served\log.txt").Length -eq $before) 'Manual ZIP stays intact without HTTP'
    $env:USERPROFILE = "$Scratch\empty"
  }
  Write-Host "PACK_INSTALL=$script:passed passed, 0 failed, 0 skipped"
} finally { if (!$server.HasExited) { $server.Kill() }; $server.Dispose() }
