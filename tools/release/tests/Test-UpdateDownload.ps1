#requires -Version 5.1
# The download of an update against a server on this PC that drops, stalls, answers wrongly and starts over, and whole updates
# from that server through Update.cmd. Nothing outside this PC is contacted.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Python, [Parameter(Mandatory)][string]$Scratch)
$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSEdition -ne 'Desktop') { throw 'Run with Windows PowerShell 5.1.' }
$Scratch = [IO.Path]::GetFullPath($Scratch)
if (Test-Path -LiteralPath $Scratch) { throw 'Select a new fixture directory.' }
$served = Join-Path $Scratch 'served'
[void][IO.Directory]::CreateDirectory($served)
[Console]::InputEncoding = [Text.UTF8Encoding]::new($false)
$script:passed = 0
function Check([bool]$Condition, [string]$Message) { if (!$Condition) { throw $Message } }
function Pass([string]$Name) { $script:passed++; Write-Host "PASS $Name" }
function Snapshot([string]$Folder) {
  Get-ChildItem -LiteralPath $Folder -Recurse -File -Force | Sort-Object FullName | ForEach-Object { "$($_.FullName.Substring($Folder.Length)) $((Get-FileHash -LiteralPath $_.FullName).Hash)" }
}
function Put([string]$Path, [string]$Text) { [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Path)); [IO.File]::WriteAllText($Path,$Text) }

$start = [Diagnostics.ProcessStartInfo]::new($Python,"-B `"$(Join-Path $PSScriptRoot 'update_server.py')`" `"$served`"")
$start.UseShellExecute = $false; $start.RedirectStandardOutput = $true; $start.CreateNoWindow = $true
$server = [Diagnostics.Process]::Start($start)
try {
  $port = [int]$server.StandardOutput.ReadLine()
  & $Python -B (Join-Path $PSScriptRoot 'render_updater.py') $Scratch $port
  if ($LASTEXITCODE) { throw 'Could not build the fixtures.' }

  # ---- the download itself ----
  $utf8 = [Text.UTF8Encoding]::new($false,$true)
  $shared = [IO.File]::ReadAllText((Join-Path (Split-Path -Parent $PSScriptRoot) 'Release-Manager.ps1.in'))
  $tree = [Management.Automation.Language.Parser]::ParseInput($shared,[ref]$null,[ref]$null)
  foreach ($name in 'Get-Ordinary','Get-Member','Get-Sha','Test-Exact','Assert-Separate','Assert-Relative') {
    . ([scriptblock]::Create($tree.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name },$true).Extent.Text))
  }
  . ([scriptblock]::Create([IO.File]::ReadAllText((Join-Path $Scratch 'english.ps1'))))
  function Remove-EmptyDirectory { }
  $downloadPauses = 0.1,0.1,0.1,0.1,0.1
  $downloadStallMs = 1500
  $manifest = Read-UpdateManifest ([IO.File]::ReadAllBytes("$served\v0.1.15-beta\latest.json"))
  $whole = "$served\v0.1.15-beta\$($manifest.asset_name)"
  $total = $manifest.bytes
  $script:run = 0
  function Get-Zip([string]$Mode, [string]$Path = '', [scriptblock]$Cancelled = { $false }) {
    $script:run++
    if (!$Path) { $Path = "$Scratch\get\$($script:run).partial" }
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Path))
    [IO.File]::WriteAllText("$served\mode.txt","$Mode $($script:run)")
    [IO.File]::Delete("$served\log.txt")
    $result = @{ Path=$Path; Error=''; Steps=[Collections.Generic.List[object]]::new(); Log=@() }
    try { Receive-ReleaseZip $manifest $Path { param($step) $result.Steps.Add($step) } $Cancelled }
    catch { $result.Error = [string]$_.Exception.Data['update']; $result.Text = $_.Exception.Message }
    if (Test-Path "$served\log.txt") { $result.Log = @([IO.File]::ReadAllLines("$served\log.txt")) }
    $result.Good = (Test-Path -LiteralPath $Path) -and (Test-Exact $Path $manifest)
    return $result
  }

  $r = Get-Zip 'ok'
  Check ($r.Good -and !$r.Error -and ($r.Log -join '|') -ceq 'ok -') "Plain download: $($r.Error) $($r.Text) $($r.Log)"
  Check ($r.Steps[-1].State -ceq 'checking' -and @($r.Steps | Where-Object State -CEQ 'downloading')[-1].Received -eq $total) 'Wrong progress'
  Pass 'a download is complete, checked and reports its progress'

  $third = [Math]::Floor($total / 3)
  $r = Get-Zip 'drop'
  Check ($r.Good -and $r.Log.Count -ge 3 -and $r.Log[1] -ceq "drop bytes=$third-") "Dropped connection: $($r.Error) $($r.Text) $($r.Log)"
  Check (@($r.Steps | Where-Object State -CEQ 'waiting').Count -ge 2) 'A dropped connection was not reported'
  Pass 'after a dropped connection it continues where it stopped'
  $r = Get-Zip 'flicker'
  Check $r.Good "Flicker: $($r.Error) $($r.Text)"
  $r = Get-Zip 'stall'
  Check ($r.Good -and $r.Log[1] -ceq "stall bytes=$third-") "Stalled: $($r.Error) $($r.Text) $($r.Log)"
  $r = Get-Zip 'busy'
  Check ($r.Good -and $r.Log.Count -eq 3) "Busy: $($r.Error) $($r.Text)"
  Pass 'a stalled or busy server is tried again'
  $r = Get-Zip 'norange'
  Check ($r.Good -and $r.Log[1] -clike 'norange bytes=*') "Ignored range: $($r.Error) $($r.Text) $($r.Log)"
  Pass 'a server that ignores the request to continue starts the file over'

  $r = Get-Zip 'dead'
  Check ($r.Error -ceq 'dropped' -and @($r.Steps | Where-Object State -CEQ 'waiting').Count -eq 5 -and $r.Text.Contains('(0 MB)') -and $r.Text.Contains('download the ZIP from this page')) "Dead: $($r.Error) $($r.Text) $($r.Log.Count)"
  Pass 'it gives up after five new tries and says how to update by hand'
  $r = Get-Zip 'missing'
  Check ($r.Error -ceq 'zipMissing' -and $r.Log.Count -eq 1) "Missing: $($r.Error)"
  $r = Get-Zip 'elsewhere'
  Check ($r.Error -and !$r.Good -and !(Test-Path -LiteralPath $r.Path)) "Redirect: $($r.Error)"
  $r = Get-Zip 'longer'
  Check ($r.Error -and !$r.Good -and !(Test-Path -LiteralPath $r.Path)) "Wrong size: $($r.Error)"
  Pass 'a missing file, a redirect elsewhere and a file of another size are refused'
  $r = Get-Zip 'bad'
  Check ($r.Error -ceq 'wrongFile' -and $r.Log.Count -eq 2 -and !(Test-Path -LiteralPath $r.Path)) "Wrong hash: $($r.Error) $($r.Log)"
  $r = Get-Zip 'badonce'
  Check ($r.Good -and $r.Log.Count -eq 2) "Wrong hash once: $($r.Error)"
  Pass 'a changed file is deleted and downloaded once more, not again and again'

  function New-Part([string]$Name, [long]$Length, [switch]$Damaged) {
    $bytes = [byte[]]::new($Length)
    $file = [IO.File]::OpenRead($whole); try { [void]$file.Read($bytes,0,[Math]::Min($Length,$total)) } finally { $file.Dispose() }
    if ($Damaged) { $bytes[5] = $bytes[5] -bxor 1 }
    [void][IO.Directory]::CreateDirectory("$Scratch\get"); [IO.File]::WriteAllBytes("$Scratch\get\$Name",$bytes)
    return "$Scratch\get\$Name"
  }
  $r = Get-Zip 'ok' (New-Part 'a' 1000000)
  Check ($r.Good -and ($r.Log -join '|') -ceq 'ok bytes=1000000-') "Continue: $($r.Log)"
  $r = Get-Zip 'ok' (New-Part 'b' 1000000 -Damaged)
  Check ($r.Good -and ($r.Log -join '|') -ceq 'ok bytes=1000000-|ok -') "Damaged part: $($r.Log)"
  $r = Get-Zip 'ok' (New-Part 'c' $total)
  Check ($r.Good -and $r.Log.Count -eq 0) "Complete part: $($r.Log)"
  $r = Get-Zip 'ok' (New-Part 'd' ($total + 10))
  Check ($r.Good -and ($r.Log -join '|') -ceq 'ok -') "Too long part: $($r.Log)"
  $r = Get-Zip 'wrongplace' (New-Part 'e' 1000000)
  Check ($r.Error -ceq 'dropped' -and !$r.Good) "Wrong place: $($r.Error)"
  Pass 'an earlier part is continued, a damaged one starts over once, a complete one needs no download'

  # Another program holds the unfinished file, for good or only at first.
  $part = New-Part 'held' 1000000
  $held = [IO.File]::Open($part,'Open','Read','Read')
  try { $r = Get-Zip 'ok' $part } finally { $held.Dispose() }
  Check ($r.Error -ceq 'notWritten' -and @($r.Steps | Where-Object State -CEQ 'waiting').Count -eq 5 -and !$r.Text.Contains('connection')) "Held part: $($r.Error) $($r.Text)"
  [IO.File]::SetAttributes($part,'ReadOnly')
  $r = Get-Zip 'ok' $part
  Check ($r.Error -ceq 'notWritten') "Write-protected part: $($r.Error) $($r.Text)"
  [IO.File]::SetAttributes($part,'Normal')
  $script:held = [IO.File]::Open($part,'Open','Read','Read')
  $clock = [Diagnostics.Stopwatch]::StartNew()
  $r = Get-Zip 'ok' $part { if ($script:held -and $clock.ElapsedMilliseconds -gt 200) { $script:held.Dispose(); $script:held = $null }; $false }
  Check $r.Good "Held for a moment: $($r.Error) $($r.Text)"
  Pass 'a part that cannot be opened is tried again, and then not called a dropped connection'

  $clock = [Diagnostics.Stopwatch]::StartNew()
  $r = Get-Zip 'slow' '' { $clock.ElapsedMilliseconds -gt 1200 }
  Check ($r.Error -ceq 'stopped' -and $clock.ElapsedMilliseconds -lt 3000 -and [IO.FileInfo]::new($r.Path).Length -gt 100000) "Stop: $($r.Error) $($clock.ElapsedMilliseconds)"
  $r = Get-Zip 'ok' $r.Path
  Check ($r.Good -and $r.Log[0] -cmatch 'bytes=[1-9]') 'The stopped download did not continue'
  Pass 'stopping is quick, keeps the part, and the next try continues'

  # The process ends in the middle, as in a power cut.
  $killed = "$Scratch\get\killed.partial"
  [IO.File]::WriteAllText("$served\mode.txt","slow kill")
  Put "$Scratch\kill.ps1" @"
`$ErrorActionPreference = 'Stop'; `$utf8 = [Text.UTF8Encoding]::new(`$false,`$true)
. ([scriptblock]::Create([IO.File]::ReadAllText('$Scratch\english.ps1')))
Receive-ReleaseZip (Read-UpdateManifest ([IO.File]::ReadAllBytes('$served\v0.1.15-beta\latest.json'))) '$killed' { } { `$false }
"@
  $child = Start-Process (Join-Path $PSHOME 'powershell.exe') "-NoProfile -ExecutionPolicy Bypass -File `"$Scratch\kill.ps1`"" -PassThru -WindowStyle Hidden
  $clock.Restart()
  while ($clock.ElapsedMilliseconds -lt 10000 -and (Get-FileLength $killed) -lt 500000) { Start-Sleep -Milliseconds 50 }
  $child.Kill(); $child.WaitForExit()
  $left = Get-FileLength $killed
  Check ($left -ge 500000 -and $left -lt $total) "The killed download left $left bytes"
  $r = Get-Zip 'ok' $killed
  Check ($r.Good -and $r.Log[0] -ceq "ok bytes=$left-") "After the kill: $($r.Error) $($r.Log)"
  Pass 'a download whose process was killed continues at the next start'

  # ---- a ZIP the player already has ----
  $own = "$Scratch\own"
  foreach ($name in 'good','renamed','short','changed','empty') { [void][IO.Directory]::CreateDirectory("$own\$name") }
  Copy-Item -LiteralPath $whole -Destination "$own\good\$($manifest.asset_name)"
  Copy-Item -LiteralPath $whole -Destination "$own\renamed\copy (1).zip"
  Copy-Item -LiteralPath (New-Part 'x' 1000) -Destination "$own\short\$($manifest.asset_name)"
  Copy-Item -LiteralPath (New-Part 'y' $total -Damaged) -Destination "$own\changed\$($manifest.asset_name)"
  $before = @(Snapshot $own)
  foreach ($name in 'renamed','short','changed','empty','not there') { Check (!(Find-ReleaseZip $manifest "$Scratch\root" @("$own\$name"))) "Accepted the ZIP in: $name" }
  Check ((Find-ReleaseZip $manifest "$Scratch\root" @('?:\bad',"$own\changed","$own\good")) -ceq "$own\good\$($manifest.asset_name)") 'The right ZIP was not found'
  Check (!(Find-ReleaseZip $manifest "$own" @("$own\good"))) 'A ZIP inside the install was used'
  Check (!(Compare-Object $before @(Snapshot $own))) 'The player''s files changed'
  Check (@(Get-ReleaseZipFolders "$Scratch\place\root")[-1] -ceq "$Scratch\place") 'The folder beside the install is not searched'
  Pass 'an existing ZIP counts only with the exact name, size and SHA-256, and is left alone'

  # ---- the text line ----
  foreach ($case in @(
    @(@{ State='downloading'; Received=1MB * 100; Total=1MB * 400; Speed=1MB * 2.5; SecondsLeft=120; Wait=0 },'25%  100 / 400 MB  2.5 MB/s  about 2 min left'),
    @(@{ State='downloading'; Received=1MB * 399; Total=1MB * 400; Speed=1MB; SecondsLeft=0.4; Wait=0 },'99%  399 / 400 MB  1.0 MB/s  about 1 s left'),
    @(@{ State='downloading'; Received=0; Total=1MB * 400; Speed=0; SecondsLeft=-1; Wait=0 },'0%  0 / 400 MB  0.0 MB/s'),
    @(@{ State='waiting'; Received=1MB * 200; Total=1MB * 400; Speed=0; SecondsLeft=-1; Wait=5 },'50%  Connection lost, trying again in 5 s'))) {
    Check ((Format-DownloadProgress $case[0]) -ceq $case[1]) "Progress line: $(Format-DownloadProgress $case[0])"
  }
  Pass 'the progress line shows percent, MB, speed and time left'

  # ---- whole updates through Update.cmd ----
  $java = "$Scratch\Java 25"; $retail = "$Scratch\retail\files"; $support = "$Scratch\support"
  Put "$java\release" "JAVA_VERSION=`"25`"`nOS_ARCH=`"amd64`"`n"; Put "$java\bin\java.exe" 'fixture'
  Put "$retail\version" '5'; Put "$support\gfx\intro.mp4" 'locally supplied intro'
  $root = "$Scratch\AppData\LOD HD Player"
  function Invoke-Command2([string]$Program, [string[]]$Arguments, [string]$Answer, [int]$Code = 0) {
    $quoted = ($Arguments | ForEach-Object { '"' + $_ + '"' }) -join ' '
    $start = [Diagnostics.ProcessStartInfo]::new($env:ComSpec,'/d /s /c ""' + $Program + '" ' + $quoted + '"')
    $start.UseShellExecute = $false; $start.CreateNoWindow = $true
    $start.RedirectStandardInput = $start.RedirectStandardOutput = $start.RedirectStandardError = $true
    $start.EnvironmentVariables['LOCALAPPDATA'] = "$Scratch\AppData"
    $child = [Diagnostics.Process]::Start($start)
    $out = $child.StandardOutput.ReadToEndAsync(); $err = $child.StandardError.ReadToEndAsync()
    if ($Answer) { $child.StandardInput.WriteLine($Answer) }
    $child.StandardInput.Close()
    if (!$child.WaitForExit(60000)) { $child.Kill(); throw "Timed out: $Program" }
    $text = $out.Result + $err.Result
    Check ($child.ExitCode -eq $Code) "Exit $($child.ExitCode), expected ${Code}: $text"
    return $text
  }
  function Update([string]$Mode, [string]$Answer = 'Y', [int]$Code = 0) {
    $script:run++
    [IO.File]::WriteAllText("$served\mode.txt","$Mode $($script:run)"); [IO.File]::Delete("$served\log.txt")
    return Invoke-Command2 "$root\Update.cmd" @() $Answer $Code
  }
  function Installed { ([IO.File]::ReadAllText("$root\.hd-control\active.json") | ConvertFrom-Json).release }
  $null = Invoke-Command2 "$Scratch\site-14\Setup.cmd" @('-JavaHome',$java,'-RetailFiles',$retail,'-LocalSupport',$support) 'N'
  Put "$root\state\saves\slot\a.dsav" 'my progress'
  $saves = @(Snapshot "$root\state\saves")
  $complete = @(Snapshot $root)

  $text = Update 'ok'
  Check ($text.Contains('No update information was found') -and $text.Contains('/releases/latest') -and !$text.Contains('up to date')) "404: $text"
  [IO.File]::WriteAllText("$served\latest.txt",'studio-v0.3.2-beta')
  $text = Update 'ok'
  Check ($text.Contains('No update information was found')) "Other release marked Latest: $text"
  [IO.File]::WriteAllText("$served\latest.txt",'v0.1.14-beta')
  $text = Update 'ok'
  Check ($text.Contains('Already up to date')) "Same version: $text"
  Check (!(Compare-Object $complete @(Snapshot $root))) 'Looking for an update changed files'
  Pass 'Update.cmd: no update information, a wrong release marked Latest, and up to date'

  [IO.File]::WriteAllText("$served\latest.txt",'v0.1.15-beta')
  $text = Update 'bad' 'Y' 2
  Check ($text.Contains('not the same as the released one') -and (Installed) -ceq 'sc-hd-player-v0.1.14-beta') "Bad file: $text"
  Check (!(Compare-Object $complete @(Snapshot $root))) 'A refused download changed files'
  # An old part of another version goes, a part of this version is used.
  Put "$root\.hd-control\downloads\$('0' * 64).partial" 'old'
  Copy-Item -LiteralPath (New-Part 'z' 1000000) -Destination "$root\.hd-control\downloads\$($manifest.sha256).partial"
  $text = Update 'ok' 'N'
  Check ($text.Contains('- News of 15') -and $text.Contains('Update cancelled')) "Declined: $text"
  Check ((@(Get-ChildItem -LiteralPath "$root\.hd-control\downloads" | ForEach-Object Name) -join '|') -ceq "$($manifest.sha256).partial") 'Wrong parts kept'
  $text = Update 'droponce'
  $log = @([IO.File]::ReadAllLines("$served\log.txt"))
  Check ($log[0] -ceq 'droponce bytes=1000000-') "The part was not continued: $log"
  Check ((Installed) -ceq 'sc-hd-player-v0.1.15-beta') "Not updated: $text"
  foreach ($part in 'Continuing the earlier download','Backed up saves:','LOD HD Player is now version 0.1.15-beta.','- News of 15') { Check ($text.Contains($part)) "Missing '$part' in: $text" }
  Check ([IO.File]::ReadAllText("$root\runtime\replaced.bin") -ceq 'content 15') 'Wrong files after the update'
  Check (!(Compare-Object $saves @(Snapshot "$root\state\saves"))) 'The saves changed'
  Check (!(Compare-Object $saves @(Snapshot "$root\.hd-control\saves-before-first-upgrade"))) 'The save backup is wrong'
  Check (!(Test-Path -LiteralPath "$root\.hd-control\downloads")) 'The download was left behind'
  $null = Invoke-Command2 "$root\Repair or Verify.cmd" @() ''
  Pass 'a whole update: continues an earlier part, survives a dropped connection, backs up the saves, and cleans up'

  # The next one uses a ZIP that lies beside the install.
  [IO.File]::WriteAllText("$served\latest.txt",'v0.1.16-beta')
  $next = Get-ChildItem -LiteralPath "$served\v0.1.16-beta" -Filter '*.zip'
  $beside = "$Scratch\AppData\$($next.Name)"
  Copy-Item -LiteralPath $next.FullName -Destination $beside
  $hash = (Get-FileHash -LiteralPath $beside).Hash
  $text = Update 'dead'
  Check ($text.Contains('Using the ZIP you already downloaded') -and (Installed) -ceq 'sc-hd-player-v0.1.16-beta') "Existing ZIP: $text"
  Check (!(Test-Path -LiteralPath "$served\log.txt")) 'It downloaded although the ZIP was there'
  Check ((Get-FileHash -LiteralPath $beside).Hash -ceq $hash) 'The player''s ZIP changed'
  Pass 'a whole update from a ZIP the player already has, which stays where it is'

  # What Play HD would find, through the shipped check script
  $answer = & (Join-Path $PSHOME 'powershell.exe') -NoProfile -ExecutionPolicy Bypass -File "$root\runtime\Update-Check.ps1" -Installed 'sc-hd-player-v0.1.15-beta'
  Check ($answer -clike "OFFER|http://127.0.0.1:$port/daemon2007/LOD-HD-Player/releases/download/v0.1.16-beta/latest.json|*") "The check script found: $answer"
  $answer = & (Join-Path $PSHOME 'powershell.exe') -NoProfile -ExecutionPolicy Bypass -File "$root\runtime\Update-Check.ps1" -Installed 'sc-hd-player-v0.1.16-beta'
  Check (!$answer) 'The check script offered the installed version'
  Pass 'the shipped check script finds the newest release through both redirects'

  Put "$root\.hd-control\downloads\$($manifest.sha256).partial" 'part'
  $text = Invoke-Command2 "$root\Uninstall.cmd" @() ''
  Check (!(Test-Path -LiteralPath "$root\.hd-control\downloads") -and $text.Contains('Save backups were kept in')) "Uninstall: $text"
  Pass 'uninstalling removes an unfinished download and keeps the save backups'
} finally { if (!$server.HasExited) { $server.Kill() }; $server.Dispose() }
Write-Host "UPDATE_DOWNLOAD=$script:passed passed, 0 failed, 0 skipped"
