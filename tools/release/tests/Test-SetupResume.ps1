#requires -Version 5.1
<#
.SYNOPSIS
  Setup over an unfinished older install, extraction-folder collisions and disc messages, on small offline fixtures.
.PARAMETER Record  Keep going after a failed case and list every failure (used to record how older code behaves).
#>
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Python, [Parameter(Mandatory)][string]$Scratch, [switch]$Record)
$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSEdition -ne 'Desktop' -or $PSVersionTable.PSVersion -lt [version]'5.1') {
  throw 'Run with Windows PowerShell 5.1.'
}
$Scratch = [IO.Path]::GetFullPath($Scratch)
if (Test-Path -LiteralPath $Scratch) { throw 'Select a new fixture directory.' }
[void][IO.Directory]::CreateDirectory($Scratch)
$oldPythonFlag = $env:PYTHONDONTWRITEBYTECODE
$env:PYTHONDONTWRITEBYTECODE = '1'
try { & $Python (Join-Path $PSScriptRoot 'setup_resume_fixtures.py') $Scratch }
finally { $env:PYTHONDONTWRITEBYTECODE = $oldPythonFlag }
if ($LASTEXITCODE -ne 0) { throw 'Could not build offline packages.' }

$lad = Join-Path $Scratch 'Local AppData'
[void][IO.Directory]::CreateDirectory($lad)
$java = Join-Path $Scratch 'Java 25'
$retail = Join-Path $Scratch 'retail/files'
$support = Join-Path $Scratch 'support'
$discs = Join-Path $Scratch 'discs'
$winps = Join-Path $PSHOME 'powershell.exe'
$legacyManager = Join-Path $Scratch 'legacy-media/Release-Manager.ps1'
# A UTF-8 console would prefix a byte-order mark to each redirected answer.
[Console]::InputEncoding = [Text.UTF8Encoding]::new($false)
$script:passed = 0
$script:failed = @()
$uni = "Sp$([char]0x00E4)ter $([char]0x00DC)n$([char]0x00EF)code $([char]0x65E5)$([char]0x672C)"

function Put([string]$Base, [string]$Relative, [string]$Value) {
  $path = Join-Path $Base $Relative
  [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
  [IO.File]::WriteAllText($path,$Value)
}
function Read-Text([string]$Base, [string]$Relative) { [IO.File]::ReadAllText((Join-Path $Base $Relative)) }
function Check([bool]$Condition, [string]$Message) { if (!$Condition) { throw $Message } }
function Snapshot([string]$Folder) {
  Get-ChildItem -LiteralPath $Folder -Recurse -File -Force | Sort-Object FullName | ForEach-Object {
    '{0} {1}' -f $_.FullName.Substring($Folder.Length), (Get-FileHash -LiteralPath $_.FullName).Hash
  }
}
function Installed([string]$Target) { (Read-Text $Target '.hd-control/active.json' | ConvertFrom-Json).release }
function Asides([string]$Root) {
  @(Get-ChildItem -LiteralPath ([IO.Path]::GetDirectoryName($Root)) -Directory -Force |
    Where-Object { $_.Name.StartsWith([IO.Path]::GetFileName($Root) + ' (', [StringComparison]::Ordinal) })
}

function Invoke-Case([string]$Name, [string]$Program, [string[]]$Arguments, [int]$Code = 0, [string]$Answer = '') {
  $start = [Diagnostics.ProcessStartInfo]::new()
  $start.UseShellExecute = $false
  $start.CreateNoWindow = $true
  $start.RedirectStandardInput = $true
  $start.RedirectStandardOutput = $true
  $start.RedirectStandardError = $true
  $start.StandardOutputEncoding = [Text.Encoding]::UTF8
  $start.StandardErrorEncoding = [Text.Encoding]::UTF8
  $start.EnvironmentVariables['LOCALAPPDATA'] = $lad
  $quoted = ($Arguments | ForEach-Object { '"' + $_ + '"' }) -join ' '
  if ($Program.EndsWith('.cmd')) {
    $start.FileName = $env:ComSpec
    $start.Arguments = "/d /s /c " + '""' + $Program + '" ' + $quoted + '"'
  } else {
    $start.FileName = $Program
    $start.Arguments = $quoted
  }
  $child = [Diagnostics.Process]::Start($start)
  try {
    $out = $child.StandardOutput.ReadToEndAsync()
    $err = $child.StandardError.ReadToEndAsync()
    if ($Answer) { $child.StandardInput.WriteLine($Answer) }
    $child.StandardInput.Close()
    if (!$child.WaitForExit(60000)) { $child.Kill(); throw "Timed out in $Name" }
    $log = $out.Result + $err.Result
    [IO.File]::WriteAllText((Join-Path $Scratch "$Name.log"),$log)
    if ($Code -eq -1) { Check ($child.ExitCode -ne 0) "$Name unexpectedly succeeded" }
    else { Check ($child.ExitCode -eq $Code) "$Name exit $($child.ExitCode), expected $Code. $log" }
    return $log
  } finally { $child.Dispose() }
}

# Setup through a release's own Release-Manager.ps1 (a path with non-English letters does not survive a .cmd wrapper).
function Setup([string]$Name, [string]$Media, [string]$Root, [string[]]$Source, [int]$Code = 0, [string]$Answer = '') {
  Invoke-Case $Name $winps (@('-NoProfile','-ExecutionPolicy','Bypass','-File',(Join-Path $Media 'Release-Manager.ps1'),
    '-Action','Setup','-InstallRoot',$Root,'-JavaHome',$java,'-LocalSupport',$support) + $Source) $Code $Answer
}
$files = @('-RetailFiles',$retail)
function FromDiscs([string]$Folder) { @('-DiscFolder',(Join-Path $discs $Folder)) }

# Leaves what an interrupted Setup leaves: identity, pending record, managed files, a scratch extraction, no receipt.
function Leave-Unfinished([string]$Name, [string]$Media, [string]$Root, [bool]$Legacy = $false) {
  $env:SRF_FAIL_EXTRACT = '1'
  try {
    if ($Legacy) {
      Invoke-Case $Name $winps (@('-NoProfile','-ExecutionPolicy','Bypass','-File',$legacyManager,'-Action','Setup','-InstallRoot',$Root,
        '-JavaHome',$java,'-LocalSupport',$support) + (FromDiscs 'good')) 2 | Out-Null
    } else { Setup $Name $Media $Root (FromDiscs 'good') 2 | Out-Null }
  } finally { Remove-Item Env:\SRF_FAIL_EXTRACT -ErrorAction SilentlyContinue }
  Check (Test-Path -LiteralPath (Join-Path $Root '.hd-control/identity')) "$Name left no identity"
  Check (!(Test-Path -LiteralPath (Join-Path $Root '.hd-control/active.json'))) "$Name left a receipt"
}

function Case([string]$Name, [scriptblock]$Body) {
  try { & $Body; $script:passed++; Write-Host "PASS $Name" }
  catch {
    if (!$Record) { throw }
    $script:failed += $Name
    Write-Host "FAIL $Name :: $(($_.Exception.Message -split "`n")[0])"
  }
}

Put $java 'release' "JAVA_VERSION=`"25`"`nOS_ARCH=`"amd64`"`n"
Put $java 'bin/java.exe' 'fixture'
Put $retail 'version' '5'
Put $support 'gfx/intro.mp4' 'locally supplied intro'
$media16 = Join-Path $Scratch 'media16'
$media17 = Join-Path $Scratch 'media17'
$media18 = Join-Path $Scratch 'media18'

Case 'Reported case: Setup over an unfinished install left by an older version' {
  $root = Join-Path $lad 'Reported'
  Leave-Unfinished 'reported-old' $null $root $true
  Check ((Read-Text $root '.hd-control/identity') -ceq 'sc-hd-player-v0.1.3-beta') 'Fixture identity is not the older release'
  $before = @(Snapshot $root)
  $setupCmd = Join-Path $media17 'Setup.cmd'
  $log = Invoke-Case 'reported-new' $setupCmd (@('-InstallRoot',$root,'-JavaHome',$java,'-LocalSupport',$support) + $files)
  $aside = @(Asides $root)
  Check ($aside.Count -eq 1) "Expected one set-aside folder, found $($aside.Count). $log"
  Check ($log.Contains($aside[0].FullName)) "The message does not name the set-aside folder. $log"
  Check (!(Compare-Object $before @(Snapshot $aside[0].FullName))) 'The unfinished folder changed while being moved'
  Check ((Installed $root) -ceq 'sc-hd-player-v0.1.7-beta') 'The new install was not activated'
  Check (@(Get-ChildItem -LiteralPath $lad -Directory -Force -Filter '.hd-extraction-*').Count -ge 1) 'The earlier scratch extraction was touched'
  Invoke-Case 'reported-verify' $winps @('-NoProfile','-ExecutionPolicy','Bypass','-File',(Join-Path $root 'Release-Manager.ps1'),'-Action','Verify') | Out-Null
}

Case 'Unfinished install from the previous release (not the oldest format) is set aside too' {
  $root = Join-Path $lad 'Previous'
  Leave-Unfinished 'previous-old' $media16 $root
  $before = @(Snapshot $root)
  $log = Setup 'previous-new' $media17 $root $files
  $aside = @(Asides $root)
  Check ($aside.Count -eq 1 -and !(Compare-Object $before @(Snapshot $aside[0].FullName))) "Previous unfinished install was not preserved. $log"
  Check ((Installed $root) -ceq 'sc-hd-player-v0.1.7-beta') 'Not activated'
}

Case 'Same release resumes in place and extracts from the discs' {
  $root = Join-Path $lad 'Resume'
  Leave-Unfinished 'resume-old' $media17 $root
  $log = Setup 'resume-new' $media17 $root (FromDiscs 'good')
  Check (@(Asides $root).Count -eq 0) "Resuming the same release moved the folder aside. $log"
  Check ((Installed $root) -ceq 'sc-hd-player-v0.1.7-beta') 'Not activated'
  $receipt = Read-Text $root '.hd-control/active.json' | ConvertFrom-Json
  Check ($receipt.native -ceq (Join-Path "$root Retail Data" 'files')) "Unexpected extraction folder: $($receipt.native)"
}

Case 'Older Setup over a newer unfinished install stops with a clear message' {
  $root = Join-Path $lad 'Newer'
  Leave-Unfinished 'newer-make' $media18 $root
  $before = @(Snapshot $root)
  $log = Setup 'newer-old-setup' $media17 $root $files 2
  Check ($log -match 'newer' -and $log.Contains('v0.1.8')) "Missing newer-install message. $log"
  Check (!(Compare-Object $before @(Snapshot $root)) -and @(Asides $root).Count -eq 0) 'Older Setup changed the newer install'
}

Case 'Completed install upgrades without setting anything aside' {
  $root = Join-Path $lad 'Upgrade'
  Setup 'upgrade-first' $media17 $root $files | Out-Null
  $log = Setup 'upgrade-second' $media18 $root $files
  Check ((Installed $root) -ceq 'sc-hd-player-v0.1.8-beta' -and @(Asides $root).Count -eq 0) "Upgrade misbehaved. $log"
}

Case 'Uninstall then reinstall a newer release works as before' {
  $root = Join-Path $lad 'Reinstall'
  Setup 'reinstall-first' $media17 $root $files | Out-Null
  Invoke-Case 'reinstall-uninstall' (Join-Path $root 'Uninstall.cmd') @() | Out-Null
  Check ((Read-Text $root '.hd-control/identity') -ceq 'sc-hd-player-uninstalled-v1') 'Uninstall marker missing'
  $log = Setup 'reinstall-second' $media18 $root $files
  Check ((Installed $root) -ceq 'sc-hd-player-v0.1.8-beta' -and @(Asides $root).Count -eq 0) "Reinstall misbehaved. $log"
}

Case 'Saves in the unfinished folder: kept, named, and offered' {
  $root = Join-Path $lad 'Saves'
  Leave-Unfinished 'saves-old' $null $root $true
  Put $root 'state/saves/Slot 1/a.dsav' 'my progress'
  Put $root 'state/config.conf' 'my settings'
  $before = @(Snapshot $root)
  $log = Setup 'saves-new' $media17 $root $files 0 'Y'
  $aside = @(Asides $root)
  Check ($aside.Count -eq 1 -and !(Compare-Object $before @(Snapshot $aside[0].FullName))) 'Saves or settings changed in the set-aside folder'
  Check ($log -match 'saves' -and $log.Contains($aside[0].FullName)) "Saves are not mentioned with their folder. $log"
  Check ((Read-Text $root 'state/saves/Slot 1/a.dsav') -ceq 'my progress') 'Saves were not copied after answering Y'
  Check (!(Test-Path -LiteralPath (Join-Path $root 'state/config.conf'))) 'Settings were copied without being offered'
  $declined = Join-Path $lad 'Saves Declined'
  Leave-Unfinished 'saves2-old' $null $declined $true
  Put $declined 'state/saves/Slot 1/a.dsav' 'my progress'
  $null = Setup 'saves2-new' $media17 $declined $files 0 'N'
  Check (!(Test-Path -LiteralPath (Join-Path $declined 'state/saves'))) 'Saves were copied after answering N'
  Check ((Read-Text (@(Asides $declined))[0].FullName 'state/saves/Slot 1/a.dsav') -ceq 'my progress') 'Declined saves were lost'
}

Case 'Folder in use: refused with nothing changed' {
  $root = Join-Path $lad 'Busy'
  Leave-Unfinished 'busy-make' $null $root $true
  $before = @(Snapshot $root)
  $held = [IO.File]::Open((Join-Path $root 'runtime/runtime-lock.json'),[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
  try { $log = Setup 'busy-file' $media17 $root $files 2 } finally { $held.Dispose() }
  Check ($log -match 'could not move|Close ') "Missing steps for an open file. $log"
  Check (!(Compare-Object $before @(Snapshot $root)) -and @(Asides $root).Count -eq 0) 'A failed move changed something'
  foreach ($lockRel in '.hd-control/operation.lock','state/.launch/session.lock') {
    $lockFile = Join-Path $root $lockRel
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($lockFile))
    $handle = [IO.File]::Open($lockFile,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try { $log = Setup ('busy-' + [IO.Path]::GetFileName($lockFile)) $media17 $root $files 2 } finally { $handle.Dispose() }
    Check ($log -match 'Close the game|game is running') "Missing running-game refusal. $log"
    Check (@(Asides $root).Count -eq 0) 'A running game did not stop the move'
    if ($lockRel.StartsWith('state/')) { [IO.File]::Delete($lockFile) }
  }
  $log = Setup 'busy-after' $media17 $root $files
  Check ((Installed $root) -ceq 'sc-hd-player-v0.1.7-beta') "Setup did not succeed once the folder was free. $log"
}

Case 'Paths with spaces and non-English letters, custom install folder' {
  $root = Join-Path (Join-Path $lad $uni) 'LOD HD Player'
  Leave-Unfinished 'unicode-make' $null $root $true
  $before = @(Snapshot $root)
  $log = Setup 'unicode-new' $media17 $root $files
  $aside = @(Asides $root)
  Check ($aside.Count -eq 1 -and !(Compare-Object $before @(Snapshot $aside[0].FullName))) "Unicode folder was not set aside intact. $log"
  Check ((Installed $root) -ceq 'sc-hd-player-v0.1.7-beta') 'Not activated'
}

Case 'A folder with files Setup did not put there is left alone' {
  $root = Join-Path $lad 'Strange'
  Leave-Unfinished 'strange-make' $null $root $true
  Put $root 'my notes.txt' 'not from Setup'
  $before = @(Snapshot $root)
  $log = Setup 'strange-new' $media17 $root $files 2
  Check ($log.Contains('my notes.txt')) "Unexpected files are not named. $log"
  Check (!(Compare-Object $before @(Snapshot $root)) -and @(Asides $root).Count -eq 0) 'Setup moved a folder it was not sure about'
}

Case 'Other actions on an unfinished install point to Setup' {
  $root = Join-Path $lad 'Verify Unfinished'
  Leave-Unfinished 'verify-make' $null $root $true
  $before = @(Snapshot $root)
  $log = Invoke-Case 'verify-unfinished' $winps @('-NoProfile','-ExecutionPolicy','Bypass','-File',(Join-Path $media17 'Release-Manager.ps1'),
    '-Action','Verify','-InstallRoot',$root) 2
  Check ($log -match 'Run Setup') "Missing pointer to Setup. $log"
  Check (!(Compare-Object $before @(Snapshot $root))) 'Verify changed the unfinished folder'
}

Case 'An earlier Retail Data folder is neither reused nor a dead end' {
  $root = Join-Path $lad 'Retail'
  Leave-Unfinished 'retail-make' $null $root $true
  $old = "$root Retail Data"
  Put $old 'files/version' '5'
  Put $old 'files/partial.bin' 'half written'
  $oldSnapshot = @(Snapshot $old)
  $log = Setup 'retail-new' $media17 $root (FromDiscs 'good')
  Check (!(Compare-Object $oldSnapshot @(Snapshot $old))) 'The earlier Retail Data folder was changed'
  $receipt = Read-Text $root '.hd-control/active.json' | ConvertFrom-Json
  Check ($receipt.native -ceq (Join-Path "$root Retail Data 2" 'files')) "Extraction did not go to a new folder: $($receipt.native)"
  Check ($log.Contains("$root Retail Data 2") -and $log.Contains($old)) "Both folders are not named. $log"
  # A chosen folder that exists is refused plainly, before anything is installed.
  $other = Join-Path $lad 'Retail Chosen'
  $log = Setup 'retail-chosen' $media17 $other ((FromDiscs 'good') + @('-NativeDestination',$old)) 2
  Check ($log.Contains('already exists') -and $log.Contains($old)) "Missing plain collision message. $log"
  Check (!(Test-Path -LiteralPath $other)) 'A refused destination still created the install folder'
}

Case 'Disc messages say what is wrong and name the missing discs' {
  $expect = @(
    @('iso',     @('.iso','raw','Disc 1','Disc 4')),
    @('cooked',  @('not in the raw','2352','disc1.bin')),
    @('euro',    @('disc1.bin','Europe')),
    @('other',   @('Disc 4','SLUS00123','not one of the four')),
    @('missing', @('Disc 4 (SCUS94586)')),
    @('notps',   @('disc1.bin','not a PlayStation')),
    @('mode1',   @('disc1.bin','Mode 2')),
    @('junk',    @('noise.bin')),
    @('sub',     @('subfolder')),
    @('empty',   @('no .bin'))
  )
  foreach ($item in $expect) {
    $root = Join-Path $lad ('Disc ' + $item[0])
    $log = Setup ('discs-' + $item[0]) $media17 $root (FromDiscs $item[0]) 2
    foreach ($text in $item[1]) { Check ($log.Contains($text)) "Disc case $($item[0]) lacks '$text'. $log" }
    Check ($log.Contains('Missing NTSC-U disc images') -or $item[0] -eq 'sub') "Disc case $($item[0]) lost the missing-disc line. $log"
    Check (!(Test-Path -LiteralPath $root)) "Disc case $($item[0]) created the install folder"
  }
  $log = Setup 'discs-dup' $media17 (Join-Path $lad 'Disc dup') (FromDiscs 'dup') 2
  Check ($log.Contains('More than one BIN represents SCUS94491')) $log
  # The accepted set is unchanged: the good folder (with an extra audio track) installs.
  $root = Join-Path $lad 'Disc good'
  $log = Setup 'discs-good' $media17 $root (FromDiscs 'good')
  Check ((Installed $root) -ceq 'sc-hd-player-v0.1.7-beta') $log
  # Explicit images get the same explanations.
  $list = (1..4 | ForEach-Object { "'$(Join-Path $discs "euro/disc$_.bin")'" }) -join ','
  $command = "& '$(Join-Path $media17 'Release-Manager.ps1')' -Action Setup -InstallRoot '$(Join-Path $lad 'Disc explicit')' -JavaHome '$java' -LocalSupport '$support' -NativeDestination '$(Join-Path $lad 'Disc explicit data')' -DiscImages $list"
  $log = Invoke-Case 'discs-explicit-euro' $winps @('-NoProfile','-ExecutionPolicy','Bypass','-Command',$command) -1
  Check ($log.Contains('Europe') -and $log.Contains('disc1.bin')) $log
}

Case 'Failure after the discs were accepted does not blame the discs' {
  $root = Join-Path $lad 'Accepted'
  $env:SRF_FAIL_EXTRACT = '1'
  try { $log = Setup 'accepted-failure' $media17 $root (FromDiscs 'good') 2 } finally { Remove-Item Env:\SRF_FAIL_EXTRACT -ErrorAction SilentlyContinue }
  Check ($log -match 'were accepted') "Missing statement that the discs were accepted. $log"
  Check ($log -match 'debug\.log' -and $log.Contains('.hd-extraction-')) "Does not name where the partial extraction is. $log"
  Check ($log -match 'Run Setup again') "Missing next step. $log"
  Check ($log -notmatch 'Portable launcher exited 2\.\s*$') 'Still ends with the bare launcher message'
}

Case 'Recheck 1: a raw image of a correct disc named .iso is named, and still not accepted' {
  $root = Join-Path $lad 'Raw iso'
  $log = Setup 'discs-rawiso' $media17 $root (FromDiscs 'rawiso') 2
  Check ($log.Contains('Disc 1 (SCUS94491)') -and $log.Contains('only files whose names end in .bin') -and $log.Contains('disc1.iso')) "Raw .iso not explained. $log"
  Check ($log -notmatch 'not one of the four') "Raw .iso called another game. $log"
  Check ($log.Contains('Missing NTSC-U disc images') -and !(Test-Path -LiteralPath $root)) 'The .iso was accepted or the install started'
}

Case 'Recheck 2: explaining a refused disc never throws' {
  $folder = Join-Path $discs 'locked'
  [void][IO.Directory]::CreateDirectory($folder)
  foreach ($n in 1..4) { Copy-Item -LiteralPath (Join-Path $discs "iso/disc$n.iso") -Destination $folder }
  $held = [IO.File]::Open((Join-Path $folder 'disc1.iso'),[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::None)
  try { $log = Setup 'discs-locked' $media17 (Join-Path $lad 'Locked discs') @('-DiscFolder',$folder) 2 } finally { $held.Dispose() }
  Check ($log.Contains('Missing NTSC-U disc images') -and $log.Contains('disc1.iso') -and $log -match 'could not be read') "Locked file broke the explanation. $log"
  Check ($log.Contains('disc2.iso is not in the raw format')) "Other files lost their explanation. $log"
}

Case 'Recheck 3: trailing slash or backslash on the install folder' {
  $root = Join-Path $lad 'Slash'
  Leave-Unfinished 'slash-make' $null $root $true
  $before = @(Snapshot $root)
  $log = Setup 'slash-new' $media17 ($root.Replace('\','/') + '/') $files
  $aside = @(Asides $root)
  Check ($aside.Count -eq 1 -and !(Compare-Object $before @(Snapshot $aside[0].FullName))) "Set-aside name was built from the untrimmed path. $log"
  Check ((Installed $root) -ceq 'sc-hd-player-v0.1.7-beta') 'Not activated'
  $second = Join-Path $lad 'Slash Discs'
  $command = "& '$(Join-Path $media17 'Release-Manager.ps1')' -Action Setup -InstallRoot '$second\' -JavaHome '$java' -LocalSupport '$support' -DiscFolder '$(Join-Path $discs 'good')'"
  $null = Invoke-Case 'slash-discs' $winps @('-NoProfile','-ExecutionPolicy','Bypass','-Command',$command)
  $receipt = Read-Text $second '.hd-control/active.json' | ConvertFrom-Json
  Check ($receipt.native -ceq (Join-Path "$second Retail Data" 'files')) "Extraction folder name came from the untrimmed path: $($receipt.native)"
}

Case 'Recheck 5: interrupted after the saves answer, the rerun copies without asking again' {
  $root = Join-Path $lad 'Interrupted'
  Leave-Unfinished 'interrupted-make' $null $root $true
  Put $root 'state/saves/Slot 1/a.dsav' 'my progress'
  $env:SRF_FAIL_EXTRACT = '1'
  try { $null = Setup 'interrupted-first' $media17 $root (FromDiscs 'good') 2 'Y' } finally { Remove-Item Env:\SRF_FAIL_EXTRACT -ErrorAction SilentlyContinue }
  Check (!(Test-Path -LiteralPath (Join-Path $root 'state/saves'))) 'Saves were copied before the install finished'
  $log = Setup 'interrupted-second' $media17 $root (FromDiscs 'good')
  Check (@(Asides $root).Count -eq 1) 'The rerun set another folder aside'
  Check ((Read-Text $root 'state/saves/Slot 1/a.dsav') -ceq 'my progress') "Saves were not copied on the rerun. $log"
  Check ($log -notmatch 'Copy the save files') "The player was asked about saves twice. $log"
}
$summary = "SETUP_RESUME=$script:passed passed, $($script:failed.Count) failed, 0 skipped"
if ($script:failed.Count) { $summary += " (failed: $($script:failed -join '; '))" }
Write-Host $summary
if ($script:failed.Count) { exit 1 }
