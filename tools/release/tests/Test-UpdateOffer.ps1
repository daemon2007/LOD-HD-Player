#requires -Version 5.1
# The "new version available" message at Play HD: the check, its limits and every way out. Local fixtures only, no real network:
# the release download function is replaced by a fixture for the manifest cases, and the real one runs against a local listener for the time limit.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Python, [Parameter(Mandatory)][string]$Scratch)
$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSEdition -ne 'Desktop' -or $PSVersionTable.PSVersion -lt [version]'5.1') { throw 'Run with Windows PowerShell 5.1.' }
$Scratch = [IO.Path]::GetFullPath($Scratch)
if (Test-Path -LiteralPath $Scratch) { throw 'Select a new fixture directory.' }
[void][IO.Directory]::CreateDirectory($Scratch)
$tool = Split-Path -Parent $PSScriptRoot
$script:passed = 0
function Check([bool]$Condition, [string]$Message) { if (!$Condition) { throw $Message } }
function Pass([string]$Name) { $script:passed++; Write-Host "PASS $Name" }

$utf8 = [Text.UTF8Encoding]::new($false, $true)
& $Python -B (Join-Path $PSScriptRoot 'render_updater.py') $Scratch
if ($LASTEXITCODE) { throw 'Could not render the updater.' }
$updateSource = Join-Path $Scratch 'english.ps1'
$winps = Join-Path $PSHOME 'powershell.exe'
function Write-Atomic([string]$Path, [byte[]]$Bytes) { [IO.File]::WriteAllBytes($Path, $Bytes) }
. ([scriptblock]::Create([IO.File]::ReadAllText($updateSource, [Text.Encoding]::UTF8)))

# ---- fixtures ----
$receipt = [pscustomobject]@{ release = 'sc-hd-player-v0.1.9-beta' }
function New-Manifest([string]$Version, [hashtable]$Change = @{}) {
  $tag = "v$Version"
  $value = [ordered]@{
    schema_version = 1; version = $Version; release_id = "sc-hd-player-$tag"; tag = $tag
    asset_name = "LOD-HD-Player-$tag-win64.zip"; sha256 = ('ab' * 32); bytes = 885356326
    download_url = "https://github.com/daemon2007/LOD-HD-Player/releases/download/$tag/LOD-HD-Player-$tag-win64.zip"
    summary = 'Optional HD menus and a newer example summary.'
  }
  foreach ($key in $Change.Keys) { $value[$key] = $Change[$key] }
  return ($value | ConvertTo-Json)
}
$script:serve = @{}
# Replaces the real download for the manifest cases
function Receive-ReleaseFile([string]$Url, [string]$Asset, [IO.Stream]$Output, [long]$Limit, [int]$DeadlineMs = 0, [Diagnostics.Stopwatch]$Clock = $null) {
  $script:received += ,@($Url, $Asset, $DeadlineMs)
  $item = $script:serve[$Asset]
  if ($script:named) { $script:named } elseif ($Url -cne $latestManifestUrl) { $Url }
  else { try { "$repository/releases/download/$(($item | ConvertFrom-Json).tag)/latest.json" } catch { "$repository/releases/download/v0.2.0-beta/latest.json" } }
  if ($item -is [scriptblock]) { & $item }
  elseif ($null -eq $item) { throw [Net.WebException]::new('offline') }
  else { $bytes = if ($item -is [byte[]]) { $item } else { [Text.Encoding]::UTF8.GetBytes([string]$item) }; $Output.Write($bytes, 0, $bytes.Length) }
}
Copy-Item function:Receive-ReleaseFile function:Receive-Fixture
function Serve($Manifest, [string]$Named = '') { $script:serve = @{ 'latest.json' = $Manifest }; $script:received = @(); $script:named = $Named }
function Find-Offer { Get-LatestUpdateOfferCore $receipt.release $updateCheckBudgetMs }

# ---- the check: which manifests count ----
Serve (New-Manifest '0.2.0-beta')
$offer = Find-Offer
Check ($null -ne $offer -and $offer.Manifest.version -ceq '0.2.0-beta') 'A newer release was not offered.'
Check ($offer.Url -ceq 'https://github.com/daemon2007/LOD-HD-Player/releases/download/v0.2.0-beta/latest.json') 'The manifest address is not the pinned one.'
Check ($script:received.Count -eq 1 -and $script:received[0][0] -ceq 'https://github.com/daemon2007/LOD-HD-Player/releases/latest/download/latest.json' -and $script:received[0][2] -gt 0 -and $script:received[0][2] -le 3000) 'There must be one request, to the Latest address, with the 3 second budget.'
Pass 'a newer release is offered, from the pinned address, within a 3 second budget'

Serve (New-Manifest '0.1.9-beta')
Check ($null -eq (Find-Offer)) 'The same version was offered.'
Pass 'the same version is not offered'
Serve (New-Manifest '0.1.8-beta')
Check ($null -eq (Find-Offer)) 'An older version was offered.'
Pass 'an older version is not offered'

$bad = @{
  'not json' = 'this is not json'
  'wrong schema' = (New-Manifest '0.2.0-beta' @{ schema_version = 2 })
  'bad sha' = (New-Manifest '0.2.0-beta' @{ sha256 = 'xyz' })
  'bad id' = (New-Manifest '0.2.0-beta' @{ release_id = 'sc-hd-player-v9.9.9-beta' })
  'outside address' = (New-Manifest '0.2.0-beta' @{ download_url = 'https://evil.example/LOD-HD-Player-v0.2.0-beta-win64.zip' })
  'zero size' = (New-Manifest '0.2.0-beta' @{ bytes = 0 })
  'too large' = ('x' * 70000)
}
foreach ($name in $bad.Keys) {
  Serve $bad[$name]
  Check ($null -eq (Find-Offer)) "A malformed manifest was offered: $name"
}
Pass 'malformed manifests are not offered and raise no error'
Serve (New-Manifest '0.2.0-beta') 'https://github.com/daemon2007/LOD-HD-Player/releases/download/v0.3.0-beta/latest.json'
Check ($null -eq (Find-Offer)) 'A manifest from another release was offered.'
Pass 'a manifest must belong to the release it came from'

Serve (New-Manifest '0.2.0-beta')
$script:serve['latest.json'] = { throw 'The release check ran out of time.' }
Check ($null -eq (Find-Offer)) 'A timeout was not swallowed.'
Serve $null
Check ($null -eq (Find-Offer)) 'Offline was not swallowed.'
Pass 'timeout and offline end quietly'
Check ($updateCheckBudgetMs -le 3000 -and $updateCheckEveryHours -eq 24 -and $updateQuietDays -eq 7) 'The limits changed.'
Pass 'limits: 3 seconds, once a day, 7 quiet days'

# ---- the real download against a local listener: the time limit and the pinned redirects ----
$server = Join-Path $Scratch 'server.py'
[IO.File]::WriteAllText($server, @'
import socket, sys, threading, time
srv = socket.socket(); srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv.bind(('127.0.0.1', 0)); srv.listen(8)
print(srv.getsockname()[1], flush=True)
def handle(conn):
    try:
        data = b''
        while b'\r\n\r\n' not in data:
            chunk = conn.recv(4096)
            if not chunk: return
            data += chunk
        path = data.split(b' ')[1]
        if path == b'/stall': time.sleep(30)
        elif path == b'/body': conn.sendall(b'HTTP/1.1 200 OK\r\nContent-Length: 1000\r\n\r\nabc'); time.sleep(30)
        elif path == b'/redirect': conn.sendall(b'HTTP/1.1 302 Found\r\nLocation: http://127.0.0.1:1/x\r\nContent-Length: 0\r\n\r\n')
        else: conn.sendall(b'HTTP/1.1 200 OK\r\nContent-Length: 5\r\nConnection: close\r\n\r\nhello')
    except Exception: pass
    finally: conn.close()
while True:
    conn, _ = srv.accept()
    threading.Thread(target=handle, args=(conn,), daemon=True).start()
'@)
$start = [Diagnostics.ProcessStartInfo]::new($Python, "-I `"$server`"")
$start.UseShellExecute = $false; $start.RedirectStandardOutput = $true; $start.CreateNoWindow = $true
$listener = [Diagnostics.Process]::Start($start)
try {
  $port = [int]$listener.StandardOutput.ReadLine()
  [Net.WebRequest]::DefaultWebProxy = $null
  Remove-Item function:Receive-ReleaseFile
  . ([scriptblock]::Create([IO.File]::ReadAllText($updateSource, [Text.Encoding]::UTF8)))
  function Fetch([string]$Path, [int]$Deadline) {
    $out = [IO.MemoryStream]::new(); $watch = [Diagnostics.Stopwatch]::StartNew(); $failed = $null
    try { Receive-ReleaseFile "http://127.0.0.1:$port$Path" 'x' $out 64KB $Deadline } catch { $failed = $_.Exception.Message }
    return @{ Ms = $watch.ElapsedMilliseconds; Error = $failed; Text = [Text.Encoding]::ASCII.GetString($out.ToArray()) }
  }
  $ok = Fetch '/ok' 1500
  Check ($ok.Text -ceq 'hello' -and !$ok.Error) 'A prompt answer was not received within the deadline.'
  Pass 'a prompt answer is received within the deadline'
  $stalled = Fetch '/stall' 1000
  Check ($stalled.Error -and $stalled.Ms -ge 800 -and $stalled.Ms -le 2500) "A silent server did not stop at the deadline ($($stalled.Ms) ms)."
  Pass 'a server that never answers stops at the deadline'
  $slowBody = Fetch '/body' 1000
  Check ($slowBody.Error -and $slowBody.Ms -ge 800 -and $slowBody.Ms -le 2500) "A stalled body did not stop at the deadline ($($slowBody.Ms) ms)."
  Pass 'an answer that stalls part way stops at the deadline'
  $moved = Fetch '/redirect' 3000
  Check ($moved.Error -match 'outside the pinned' -and $moved.Ms -lt 2500) 'A redirect outside the pinned endpoints was followed.'
  Pass 'redirects outside the pinned GitHub endpoints are still refused'

  # ---- F1: the whole check, proxy lookup included, is cut off at 3 seconds ----
  # The proxy lookup runs before the request returns, so a deadline inside the download function cannot cover it. The stand-ins below are
  # code run inside the check's own process only; the PC's real proxy settings are never touched.
  $dll = Join-Path $Scratch 'proxies.dll'
  Add-Type -OutputAssembly $dll -TypeDefinition @'
using System; using System.Net; using System.Net.Sockets; using System.Threading;
public class SlowProxy : IWebProxy {
  int ms; public SlowProxy(int ms) { this.ms = ms; }
  public ICredentials Credentials { get; set; }
  public Uri GetProxy(Uri destination) { Thread.Sleep(ms); return destination; }
  public bool IsBypassed(Uri host) { return false; }
}
// A proxy script server that accepts the connection and never answers
public class SilentScriptServerProxy : IWebProxy {
  int port; public SilentScriptServerProxy(int port) { this.port = port; }
  public ICredentials Credentials { get; set; }
  public Uri GetProxy(Uri destination) { using (var c = new TcpClient("127.0.0.1", port)) { c.GetStream().ReadByte(); } return destination; }
  public bool IsBypassed(Uri host) { return false; }
}
'@
  $load = "Add-Type -Path '$($dll -replace "'","''")'`n"
  $slowProxy = $load + "[Net.WebRequest]::DefaultWebProxy = [SlowProxy]::new(60000)"
  $scriptServer = $load + "[Net.WebRequest]::DefaultWebProxy = [SilentScriptServerProxy]::new($port)"
  # The shipped script with one line added before the check
  function New-CheckScript([string]$Name, [string]$Prelude, [string]$Edition = 'english') {
    $path = Join-Path $Scratch "$Name.ps1"
    $text = [IO.File]::ReadAllText((Join-Path $Scratch "$Edition-check.ps1"))
    $call = '$found = Get-LatestUpdateOfferCore'
    Check (([regex]::Matches($text,[regex]::Escape($call))).Count -eq 1) 'The check script changed.'
    [IO.File]::WriteAllText($path,$text.Replace($call,$Prelude + "`n" + $call))
    return $path
  }
  foreach ($case in @(@('a proxy lookup that takes a minute', $slowProxy), @('a proxy script server that never answers', $scriptServer))) {
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $result = Get-LatestUpdateOffer $receipt (New-CheckScript 'slow' $case[1])
    Check ($null -eq $result -and $watch.ElapsedMilliseconds -le 3600) "$($case[0]): the check took $($watch.ElapsedMilliseconds) ms."
  }
  Pass 'a hung proxy lookup or proxy script server ends the check at 3 seconds, quietly'

  # What was broken: the download function alone, with its own deadline, waits for the proxy lookup first.
  $control = Join-Path $Scratch 'control.ps1'
  [IO.File]::WriteAllText($control, ($load + '[Net.WebRequest]::DefaultWebProxy = [SlowProxy]::new(6000)') + "`n" + @'
$sw = [Diagnostics.Stopwatch]::StartNew()
try { Receive-ReleaseFile 'https://github.com/daemon2007/LOD-HD-Player/releases/latest/download/latest.json' 'latest.json' ([IO.MemoryStream]::new()) 4MB 1000 } catch { }
[Console]::Out.WriteLine('MS=' + $sw.ElapsedMilliseconds)
'@)
  $before = & $winps -NoProfile -ExecutionPolicy Bypass -Command ". ([scriptblock]::Create([IO.File]::ReadAllText('$($updateSource -replace "'","''")'))); . '$($control -replace "'","''")'"
  Check ((($before -join '') -match 'MS=(\d+)') -and [int]$Matches[1] -ge 5500) "The control did not reproduce the slow proxy lookup: $before"
  Pass 'control: without the separate process the same 1 second deadline waited for the proxy lookup'

  # The process must also be able to end: a check abandoned inside this process would keep it alive.
  $host1 = Join-Path $Scratch 'host.ps1'
  $pidFile = Join-Path $Scratch 'child.pid'
  $stuck = New-CheckScript 'stuck' ("[IO.File]::WriteAllText('$($pidFile -replace "'","''")', [string]`$PID)`n" + $slowProxy)
  [IO.File]::WriteAllText($host1, @"
`$utf8 = [Text.UTF8Encoding]::new(`$false, `$true)
. ([scriptblock]::Create([IO.File]::ReadAllText('$($updateSource -replace "'","''")')))
`$offer = Get-LatestUpdateOffer ([pscustomobject]@{ release = 'sc-hd-player-v0.1.9-beta' }) '$($stuck -replace "'","''")'
[Console]::Out.WriteLine('OFFER=' + [bool]`$offer)
"@)
  $watch = [Diagnostics.Stopwatch]::StartNew()
  $hostOut = & $winps -NoProfile -ExecutionPolicy Bypass -File $host1
  Check ($watch.ElapsedMilliseconds -le 8000 -and ($hostOut -join '') -match 'OFFER=False') "The process did not end promptly after a stuck check: $($watch.ElapsedMilliseconds) ms, $hostOut"
  Start-Sleep -Milliseconds 700
  Check ([IO.File]::Exists($pidFile) -and !(Get-Process -Id ([int][IO.File]::ReadAllText($pidFile)) -ErrorAction SilentlyContinue)) 'A stuck check process was left running.'
  Pass 'a stuck check does not hold the process open, and its process is gone'

  # The child's answer is not trusted: the parent checks the address and the manifest again.
  $goodManifest = New-Manifest '0.2.0-beta'
  function Child-Fixture([string]$ManifestText, [string]$Named = 'https://github.com/daemon2007/LOD-HD-Player/releases/download/v0.2.0-beta/latest.json') {
    $manB64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($ManifestText))
    return @"
function Receive-ReleaseFile([string]`$Url, [string]`$Asset, [IO.Stream]`$Output, [long]`$Limit, [int]`$DeadlineMs = 0, [Diagnostics.Stopwatch]`$Clock = `$null) {
  `$b = [Convert]::FromBase64String('$manB64')
  `$Output.Write(`$b, 0, `$b.Length)
  return '$Named'
}
"@
  }
  function Ask-Child([string]$Prelude) { Get-LatestUpdateOffer $receipt (New-CheckScript 'child' $Prelude) }
  $found = Ask-Child (Child-Fixture $goodManifest)
  Check ($found -and $found.Manifest.version -ceq '0.2.0-beta' -and $found.Url -ceq 'https://github.com/daemon2007/LOD-HD-Player/releases/download/v0.2.0-beta/latest.json') 'The separate-process check did not return a newer release.'
  Check ($null -eq (Ask-Child (Child-Fixture (New-Manifest '0.1.9-beta') 'https://github.com/daemon2007/LOD-HD-Player/releases/download/v0.1.9-beta/latest.json'))) 'The separate-process check offered the same version.'
  Check ($null -eq (Ask-Child 'throw "child failed"')) 'A failing child must end quietly.'
  Check ($null -eq (Get-LatestUpdateOffer $receipt '')) 'A missing or changed check script must end quietly.'
  Pass 'the separate-process check returns the same answers as before, and its output is checked again by the parent'
} finally { if (!$listener.HasExited) { $listener.Kill() }; $listener.Dispose() }

# ---- the parent's own check of the answer, whatever the child says ----
function Answer([string]$ManifestText, [string]$Url = 'https://github.com/daemon2007/LOD-HD-Player/releases/download/v0.2.0-beta/latest.json') {
  $text = "OFFER|$Url|" + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($ManifestText))
  try { return (Read-UpdateAnswer $text $receipt.release) } catch { return $null }
}
Check ((Answer (New-Manifest '0.2.0-beta')).Manifest.version -ceq '0.2.0-beta') 'A good answer was refused.'
Check ($null -eq (Answer (New-Manifest '0.2.0-beta') 'https://evil.example/latest.json')) 'A foreign address was accepted.'
Check ($null -eq (Answer (New-Manifest '0.2.0-beta') 'https://github.com/daemon2007/LOD-HD-Player-Chinese/releases/download/v0.2.0-beta/latest.json')) 'Another repository was accepted.'
Check ($null -eq (Answer (New-Manifest '0.2.0-beta') 'https://github.com/daemon2007/LOD-HD-Player/releases/download/v0.3.0-beta/latest.json')) 'An address of another release was accepted.'
Check ($null -eq (Answer (New-Manifest '0.1.9-beta') 'https://github.com/daemon2007/LOD-HD-Player/releases/download/v0.1.9-beta/latest.json')) 'The installed version was accepted.'
foreach ($name in $bad.Keys) { Check ($null -eq (Answer $bad[$name])) "The parent accepted a bad manifest: $name" }
foreach ($text in '','OFFER|a','OFFER|a|b|c',"OFFER|x|y`nOFFER|x|y") { Check ($null -eq $(try { Read-UpdateAnswer $text $receipt.release } catch { })) "The parent accepted: $text" }
Pass 'the parent checks address, tag, version and manifest itself'

# ---- redirects: from Latest to a release of the same repository, then to the file servers, and nowhere else ----
$cdn = 'https://release-assets.githubusercontent.com/x?sig=1'
$tagged = "$repository/releases/download/v0.2.0-beta/latest.json"
Check (Test-ReleaseRedirect $latestManifestUrl $tagged 'latest.json') 'The Latest redirect was refused.'
Check (Test-ReleaseRedirect $tagged $cdn 'latest.json') 'The file server was refused.'
foreach ($pair in @(
  @($latestManifestUrl,$cdn),
  @($latestManifestUrl,'https://github.com/daemon2007/LOD-HD-Player-Chinese/releases/download/v0.2.0-beta/latest.json'),
  @($latestManifestUrl,"$repository/releases/download/studio-v0.3.2-beta-live-engine/latest.json"),
  @($latestManifestUrl,"$repository/releases/download/v0.2.0-beta/other.json"),
  @($latestManifestUrl,"$repository/releases/download/v0.2.0-beta/latest.json?x=1"),
  @($latestManifestUrl,($tagged -creplace '^https','http')),
  @($latestManifestUrl,($tagged -creplace 'github\.com','github.com:444')),
  @($latestManifestUrl,($tagged -creplace 'github\.com','github.com.evil.example')),
  @($latestManifestUrl,($tagged -creplace 'github\.com','me@github.com')),
  @($tagged,$tagged),
  @($tagged,'https://evil.example/latest.json'),
  @($cdn,$cdn))) {
  Check (!(Test-ReleaseRedirect $pair[0] $pair[1] 'latest.json')) "A redirect was followed: $($pair -join ' -> ')"
}
Check (!(Test-ReleaseRedirect $latestManifestUrl "$repository/releases/download/v0.2.0-beta/a.zip" 'a.zip')) 'The Latest address served something else.'
Pass 'only the two expected redirects are followed'

# ---- Update.cmd: what it says when it finds nothing ----
$script:lines = @()
function Write-Host($Text) { $script:lines += [string]$Text }
foreach ($case in @(
  @('offline',{ throw [Net.WebException]::new('no network') },'Could not reach GitHub'),
  @('timeout',{ throw [IO.IOException]::new('stopped') },'Could not reach GitHub'),
  @('foreign redirect',{ throw 'Release server redirected outside the pinned GitHub asset endpoints.' },'No update information was found'),
  @('damaged file',{ throw 'Invalid Player update manifest.' },'No update information was found'))) {
  $problem = $null
  try { & $case[1] } catch { $problem = $_.Exception }
  Check (((Get-UpdateText (Get-LookupProblem $problem)) -join ' ').Contains($case[2])) "Wrong reason for: $($case[0])"
}
foreach ($case in @(@($null,'Could not reach GitHub'),@('not json','No update information was found'))) {
  Serve $case[0]; $script:lines = @()
  . ([scriptblock]::Create("function Receive-ReleaseFile { $((Get-Item function:Receive-Fixture).ScriptBlock) }"))
  Invoke-PlayerUpdate 'x' 'x' $receipt '' ''
  $text = $script:lines -join "`n"
  Check ($text.Contains($case[1]) -and $text.Contains('https://github.com/daemon2007/LOD-HD-Player/releases/latest') -and !$text.Contains('up to date')) "Wrong message: $text"
}
Remove-Item function:Write-Host
Pass 'Update.cmd says why it found nothing, and never calls that up to date'

# ---- the Chinese and the English Player never take each other's update, and both languages are shown ----
$zh = & {
  . ([scriptblock]::Create([IO.File]::ReadAllText((Join-Path $Scratch 'chinese.ps1'))))
  $tag = 'v0.2.0-beta'
  $own = @{ schema_version=1; version='0.2.0-beta'; release_id="sc-hd-player-chinese-$tag"; tag=$tag; asset_name="LOD-HD-Player-Chinese-$tag-win64.zip"; sha256=('ab' * 32); bytes=5000000
    download_url="https://github.com/daemon2007/LOD-HD-Player-Chinese/releases/download/$tag/LOD-HD-Player-Chinese-$tag-win64.zip"; summary='Summary'
    whats_new=@(,@{ version='0.2.0-beta'; zh=@('zh-line'); tw=@('tw-line'); en=@('en-line') }) } | ConvertTo-Json -Depth 5
  $manifest = Read-UpdateManifest ([Text.Encoding]::UTF8.GetBytes($own))
  Check ($latestManifestUrl -ceq 'https://github.com/daemon2007/LOD-HD-Player-Chinese/releases/latest/download/latest.json') 'Wrong Chinese address'
  foreach ($probe in { Read-UpdateManifest ([Text.Encoding]::UTF8.GetBytes((New-Manifest '0.2.0-beta'))) },{ Get-ReleaseVersion 'sc-hd-player-v0.2.0-beta' },
      { Assert-ManifestUrl 'https://github.com/daemon2007/LOD-HD-Player/releases/download/v0.2.0-beta/latest.json' }) {
    $refused = $false; try { $null = & $probe } catch { $refused = $true }
    Check $refused "The Chinese Player accepted something English: $probe"
  }
  foreach ($language in 'zh','tw') {
    $script:playerLanguages = @($language,'en')
    $text = (Format-UpdateOffer ([version]'0.1.9') $manifest) -join "`n"
    Check ($text.Contains("- $language-line") -and $text.Contains('- en-line') -and !$text.Contains("- $(if ($language -ceq 'zh') { 'tw' } else { 'zh' })-line") -and
      $text.Contains('A new version of LOD HD Player Chinese is available.') -and $text.Contains([string][char]0x7248)) "Wrong languages: $text"
  }
  $script:playerLanguages = $null
  $own
}
$refused = $false; try { $null = Read-UpdateManifest ([Text.Encoding]::UTF8.GetBytes($zh)) } catch { $refused = $true }
Check $refused 'The English Player accepted a Chinese release.'
$refused = $false; try { $null = Get-ReleaseVersion 'sc-hd-player-chinese-v0.2.0-beta' } catch { $refused = $true }
Check $refused 'The English Player accepted a Chinese release id.'
Pass 'the two Players refuse each other, also with equal version numbers'

# ---- the decision: once a day, quiet days, off switch, every way out ----
function New-Install([string]$Name, [string]$Settings = '') {
  $root = Join-Path $Scratch $Name
  $control = Join-Path $root '.hd-control'
  [void][IO.Directory]::CreateDirectory($control)
  [void][IO.Directory]::CreateDirectory((Join-Path $root 'state'))
  if ($Settings) { [IO.File]::WriteAllText((Join-Path $root 'state/scenery.json'), $Settings) }
  return @{ Root = $root; Control = $control }
}
function Offer-Of([string]$Version) { @{ Manifest = ((New-Manifest $Version) | ConvertFrom-Json); Url = "https://github.com/daemon2007/LOD-HD-Player/releases/download/v$Version/latest.json" } }
$script:calls = @{}
function Run-Offer($Install, [datetime]$Now, $Offer, [string]$Answer = 'N', $ApplyBehavior = 'ok', [string]$Installed = 'sc-hd-player-v0.1.9-beta') {
  $script:calls = @{ fetch = 0; apply = 0; said = @() }
  $fetch = { param($known) $script:calls.fetch++; if ($Offer -is [scriptblock]) { & $Offer } else { $Offer } }
  $ask = { $Answer -ceq 'Y' }
  $apply = { param($url)
    $script:calls.apply++; $script:calls.applyUrl = $url
    if ($ApplyBehavior -ceq 'throw') { throw 'The new Player installer exited 1.' }
    if ($ApplyBehavior -ceq 'journal') { [IO.File]::WriteAllText((Join-Path $Install.Control 'upgrade-v1.json'), '{}'); throw 'interrupted' }
  }
  $say = { param($lines) $script:calls.said += @($lines) }
  $active = { if ($ApplyBehavior -ceq 'ok') { 'sc-hd-player-v0.2.0-beta' } else { $Installed } }
  return (Invoke-UpdateOffer $Install.Root $Install.Control $receipt $Now $fetch $ask $apply $say $active)
}
$t0 = [datetime]::new(2026, 12, 23, 12, 0, 0, [DateTimeKind]::Utc)

$a = New-Install 'declined'
Check ((Run-Offer $a $t0 (Offer-Of '0.2.0-beta') 'N') -ceq 'Played') 'Declining did not play.'
Check ($script:calls.fetch -eq 1 -and $script:calls.apply -eq 0) 'Declining must not update.'
$text = $script:calls.said -join "`n"
Check ($text -match 'Your version:  0\.1\.9-beta' -and $text -match 'New version:   0\.2\.0-beta  \(844 MB download\)' -and $text -match 'Optional HD menus and a newer example summary\.' -and
       $text -match 'Type Y and press Enter to update now, or just press Enter to play\.') "The message text is wrong:`n$text"
Pass 'the message shows both versions, the summary and the size, and declining plays'
Check ((Run-Offer $a $t0.AddHours(3) (Offer-Of '0.2.0-beta')) -ceq 'Skipped' -and $script:calls.fetch -eq 0) 'Looked online twice in one day.'
Check ((Run-Offer $a $t0.AddHours(23.5) (Offer-Of '0.2.0-beta')) -ceq 'Skipped' -and $script:calls.fetch -eq 0) 'Looked online twice in one day (23.5 h).'
Pass 'at most one look online a day'
Check ((Run-Offer $a $t0.AddHours(25) (Offer-Of '0.2.0-beta')) -ceq 'Skipped' -and $script:calls.fetch -eq 1 -and $script:calls.said.Count -eq 0) 'The declined version was offered again within 7 days.'
Check ((Run-Offer $a $t0.AddDays(6).AddHours(23) (Offer-Of '0.2.0-beta')) -ceq 'Skipped') 'The declined version was offered again at 6 days 23 hours.'
Pass 'a declined version is not offered again for seven days'
Check ((Run-Offer $a $t0.AddDays(8) (Offer-Of '0.2.0-beta') 'N') -ceq 'Played' -and $script:calls.said.Count -gt 0) 'The declined version was not offered after seven days.'
$b = New-Install 'newer-version'
[void](Run-Offer $b $t0 (Offer-Of '0.2.0-beta') 'N')
Check ((Run-Offer $b $t0.AddDays(2) (Offer-Of '0.2.1-beta') 'N') -ceq 'Played') 'A different newer version was not offered during the quiet days.'
Pass 'after seven days, or for a newer version, it asks again'

$c = New-Install 'offline'
Check ((Run-Offer $c $t0 $null) -ceq 'Skipped' -and $script:calls.said.Count -eq 0) 'Offline showed something.'
Check ((Run-Offer $c $t0.AddHours(1) (Offer-Of '0.2.0-beta')) -ceq 'Skipped' -and $script:calls.fetch -eq 0) 'A failed look was repeated at the next start.'
$d = New-Install 'throws'
Check ((Run-Offer $d $t0 { throw 'boom' }) -ceq 'Skipped' -and $script:calls.said.Count -eq 0) 'A failing check showed something.'
Pass 'no internet or any error in the check: no message, and the game starts'

$e = New-Install 'off' '{"schemaVersion":2,"enabled":false,"updateCheck":false,"modules":[]}'
Check ((Run-Offer $e $t0 (Offer-Of '0.2.0-beta')) -ceq 'Skipped' -and $script:calls.fetch -eq 0) 'The switch is off but the check ran.'
Check (!(Test-Path (Join-Path $e.Control 'update-check.json'))) 'A switched-off check wrote a record.'
foreach ($setting in '{"schemaVersion":2,"updateCheck":true}', '{"schemaVersion":2}', '{"updateCheck":"false"}', 'not json', '[1]') {
  $f = New-Install ('on-' + [Guid]::NewGuid().ToString('N')) $setting
  Check ((Run-Offer $f $t0 (Offer-Of '0.2.0-beta')) -ceq 'Played') "The check is off for $setting."
}
Check (Get-UpdateCheckEnabled (Join-Path $Scratch 'nowhere')) 'No settings file must mean on.'
Pass 'switched off by "updateCheck": false; everything else is on'

$g = New-Install 'accepted'
Check ((Run-Offer $g $t0 (Offer-Of '0.2.0-beta') 'Y' 'ok') -ceq 'Updated') 'Accepting did not report an update.'
Check ($script:calls.apply -eq 1 -and $script:calls.applyUrl -ceq 'https://github.com/daemon2007/LOD-HD-Player/releases/download/v0.2.0-beta/latest.json') 'Accepting did not run the update with the pinned address.'
Check (($script:calls.said -join "`n") -match 'LOD HD Player is now version 0\.2\.0-beta') 'No word that the update is done.'
Pass 'accepting runs the update and says it is done'
$h = New-Install 'quiet-refusal'
Check ((Run-Offer $h $t0 (Offer-Of '0.2.0-beta') 'Y' 'unchanged') -ceq 'Failed') 'An update that changed nothing was reported as done.'
Check (($script:calls.said -join "`n") -match 'unchanged and starts now') 'No playable-install message.'
$i = New-Install 'failed'
Check ((Run-Offer $i $t0 (Offer-Of '0.2.0-beta') 'Y' 'throw') -ceq 'Failed' -and ($script:calls.said -join "`n") -match 'unchanged and starts now') 'A failed update did not leave a playable install.'
$j = New-Install 'interrupted'
Check ((Run-Offer $j $t0 (Offer-Of '0.2.0-beta') 'Y' 'journal') -ceq 'FailedPending') 'An interrupted upgrade did not stop play.'
Check (($script:calls.said -join "`n") -match 'Start Play HD again to finish it') 'No instruction after an interrupted upgrade.'
Pass 'a refused or failed update still leaves a playable install; an interrupted one finishes on the next start'

$m = New-Install 'late-error'
$script:installedNow = 'sc-hd-player-v0.1.9-beta'
function Run-LateError($Install, [string]$InstalledAfter) {
  $script:calls = @{ said = @() }
  $apply = { param($url) $script:installedNow = $InstalledAfter; throw 'The process cannot access the file because it is being used by another process.' }
  $say = { param($lines) $script:calls.said += @($lines) }
  return (Invoke-UpdateOffer $Install.Root $Install.Control $receipt $t0 { param($known) Offer-Of '0.2.0-beta' } { $true } $apply $say { $script:installedNow })
}
Check ((Run-LateError $m 'sc-hd-player-v0.2.0-beta') -ceq 'Updated') 'An update that switched, then failed while cleaning up, was reported as unchanged.'
Check (($script:calls.said -join "`n") -match 'is now version' -and ($script:calls.said -join "`n") -notmatch 'unchanged') 'The late-error message is wrong.'
$m2 = New-Install 'early-error'
Check ((Run-LateError $m2 'sc-hd-player-v0.1.9-beta') -ceq 'Failed') 'An error before the switch must still leave the old version playable.'
Pass 'an error after the switch is reported as updated; an error before it as unchanged'

# Another program blocks the record of the installed version just as the update ends, for a moment or for longer.
$installedWaitMs = 700
function Run-Blocked([string]$Name, [int]$Reads, [string]$Installed, [scriptblock]$Apply = { }) {
  $script:calls = @{ said = @(); reads = 0 }
  $place = New-Install $Name
  return (Invoke-UpdateOffer $place.Root $place.Control $receipt $t0 { Offer-Of '0.2.0-beta' } { $true } $Apply { param($lines) $script:calls.said += @($lines) } `
    { if (++$script:calls.reads -le $Reads) { throw [IO.IOException]::new('blocked',-2147024864) }; $Installed })
}
foreach ($end in @(@('quiet',{ }),@('error',{ throw 'late' }))) {
  Check ((Run-Blocked "blocked-short-$($end[0])" 2 'sc-hd-player-v0.2.0-beta' $end[1]) -ceq 'Updated') "A finished update was not recognised: $($end[0])"
  Check (($script:calls.said -join "`n") -notmatch 'unchanged') 'Called unchanged after the update.'
  Check ((Run-Blocked "blocked-long-$($end[0])" 1000 '' $end[1]) -ceq 'Unknown') "The game would start with an unknown version: $($end[0])"
  Check (($script:calls.said -join "`n") -notmatch 'unchanged|is now version') "Claims something about the version: $($script:calls.said)"
}
Check ((Run-Blocked 'blocked-old' 2 'sc-hd-player-v0.1.9-beta' { throw 'early' }) -ceq 'Failed' -and ($script:calls.said -join "`n") -match 'unchanged') 'The old version, read late, must still be playable.'
Check ((Run-Blocked 'blocked-none' 0 '' { throw 'early' }) -ceq 'Unknown') 'No record is not the old version.'
Pass 'unchanged only when the installed version was read and is the old one'

# ---- every way an update can stop after the player chose it: the reason is in the window, in plain words and in every language ----
$real = @{}
foreach ($pair in @(@('Release-Manager.ps1.in',@('Get-Ordinary','Assert-Relative','Get-Member','Assert-Free')),
    @('Player-Upgrade.ps1.in',@('Assert-NoPendingSetup','Open-Operation','Open-GameGuard','Install-Upgrade')))) {
  $tree = [Management.Automation.Language.Parser]::ParseInput([IO.File]::ReadAllText((Join-Path $tool $pair[0])),[ref]$null,[ref]$null)
  foreach ($name in $pair[1]) { $real[$name] = $tree.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name },$true).Extent.Text }
}
foreach ($edition in @(@('english',''),@('chinese','zh'),@('chinese','tw'))) {
  & {
    . ([scriptblock]::Create([IO.File]::ReadAllText((Join-Path $Scratch "$($edition[0]).ps1"))))
    foreach ($name in $real.Keys) { . ([scriptblock]::Create($real[$name])) }
    $script:playerLanguages = if ($edition[1]) { @($edition[1],'en') } else { $null }
    $unchanged = @{ zh=[regex]::Unescape('\u6ca1\u6709\u6539\u52a8'); tw=[regex]::Unescape('\u6c92\u6709\u66f4\u52d5'); en='unchanged' }
    # A window that keeps its pages and presses Enter
    $updateWindow.Process = [pscustomobject]@{}
    function Read-UpdatePage($Page) { $script:pages += ,$Page; return $Page.buttons[0].id }
    function Write-Host($Text) { }
    function Receive-ReleaseFile { & $script:receive }
    $text = New-Manifest '0.2.0-beta'
    if ($edition[1]) { $text = $text -creplace 'sc-hd-player-v','sc-hd-player-chinese-v' -creplace 'LOD-HD-Player','LOD-HD-Player-Chinese' }
    $offer = @{ Manifest=($text | ConvertFrom-Json); Url="$repository/releases/download/v0.2.0-beta/latest.json" }
    $mine = [pscustomobject]@{ release="$($updateSettings.releasePrefix)0.1.9-beta" }
    $run = 0
    $online = { param($Url) $script:receive = $network; Invoke-PlayerUpdate $place.Root $place.Control $mine $Url '' -Confirmed }
    $cases = @(
      @{ Name='no connection'; Key='offlineNow'; Link=$true; Network={ throw [Net.WebException]::new('The remote name could not be resolved') }; Do=$online },
      @{ Name='unusable answer'; Key='noInformationNow'; Link=$true; Network={ throw 'Invalid Player update manifest.' }; Do=$online },
      @{ Name='game running'; Key='gameRunning'; Do={
        [void][IO.Directory]::CreateDirectory("$($place.Root)\state\.launch")
        $held = [IO.File]::Open("$($place.Root)\state\.launch\session.lock",'Create','ReadWrite','None')
        try { Open-GameGuard $place.Root } finally { $held.Dispose() } } },
      @{ Name='other Setup'; Key='gameRunning'; Do={
        $held = [IO.File]::Open("$($place.Control)\operation.lock",'Create','ReadWrite','None')
        try { Open-Operation $place.Control } finally { $held.Dispose() } } },
      @{ Name='unfinished repair'; Key='pendingSetup'; Do={ [IO.File]::WriteAllText("$($place.Control)\pending.json",'{}'); Assert-NoPendingSetup $place.Control } },
      @{ Name='disk space'; Key='noSpace'; Values=@(1GB,[IO.Path]::GetPathRoot($Scratch).TrimEnd('\')); Do={ Assert-Free $place.Root 1PB } },
      @{ Name='save backup'; Key='savesNotBackedUp'; Do={ try { throw 'Access to X:\secret is denied.' } catch { Stop-SaveBackup $_ } } },
      @{ Name='file of the player'; Key='inTheWay'; Values=@('D:\Games\runtime\mine.bin'); Do={
        # The message as it is in the installer
        $dest = 'D:\Games\runtime\mine.bin'
        if ($real['Install-Upgrade'] -cnotmatch 'throw ("Unowned destination[^"]+")') { throw 'The message is gone.' }
        throw (Invoke-Expression $Matches[1]) } },
      @{ Name='busy file'; Key='fileBusy'; Do={
        $held = [IO.File]::Open("$($place.Root)\busy",'Create','ReadWrite','None')
        try { [void][IO.File]::OpenRead("$($place.Root)\busy") } finally { $held.Dispose() } } },
      @{ Name='unwritable download'; Key='notWritten'; Link=$true; Do={ Stop-Update 'notWritten' } },
      @{ Name='wrong file'; Key='wrongFile'; Link=$true; Do={ Stop-Update 'wrongFile' } },
      @{ Name='anything else'; Key='notInstalled'; Link=$true; Do={ throw 'ZIP entry X:\secret failed with 0x80070005.' } },
      @{ Name='no reason at all'; Key='notInstalled'; Link=$true; Do={ } },
      @{ Name='reason of the new installer'; Key='gameRunning'; Do={
        $failure = [InvalidOperationException]::new('The new Player installer exited 2.')
        $failure.Data['reason'] = [InvalidOperationException]::new('The game is running. Close it before upgrading the Player.')
        throw $failure } },
      @{ Name='new installer without a reason'; Key='notInstalled'; Link=$true; Do={ throw 'The new Player installer exited 2.' } })
    foreach ($case in $cases) {
      $place = New-Install "stop-$($edition -join '')-$((++$run))"
      $network = $case.Network
      $script:pages = @(); $script:told = @()
      $outcome = Invoke-UpdateOffer $place.Root $place.Control $mine $t0 { $offer } { $true } $case.Do { param($lines) $script:told += @($lines) } { $mine.release }
      $where = "$($edition -join ' '), $($case.Name)"
      Check ($outcome -ceq 'Failed' -and $script:pages.Count -eq 1) "Not one page about the problem: $where, $outcome"
      $page = $script:pages[0]
      $shown = @($page.lines | ForEach-Object { $_.text }) -join "`n"
      $values = @($case.Values | Where-Object { $_ })
      $expected = @(Get-UpdateText $case.Key $values) -join "`n"
      Check ($shown.StartsWith($expected)) "Wrong reason: $where`n$shown"
      Check (($script:told -join "`n").Contains($expected)) "The text window has another reason: $where"
      foreach ($language in (Get-UpdateLanguages)) { Check ($shown.Contains($unchanged[$language])) "Not said that nothing was changed: $where, $language" }
      Check ($shown -cnotmatch 'secret|0x|exited|bytes|SHA-256|manifest|remote name') "Raw error text: $where`n$shown"
      Check ([bool]$page.link -eq [bool]$case.Link -and !$shown.Contains('http')) "Wrong link: $where"
      Check ($page.buttons.Count -eq 1 -and $page.buttons[0].id -ceq 'play' -and $page.buttons[0].main -and $page.close -ceq 'play') "Enter does not play: $where"
    }
    # Not even the title claims something when the installed version can't be read.
    $installedWaitMs = 0
    $script:pages = @(); $script:told = @()
    $place = New-Install "stop-$($edition -join '')-unsure"
    Check ((Invoke-UpdateOffer $place.Root $place.Control $mine $t0 { $offer } { $true } { throw 'x' } { param($lines) $script:told += @($lines) } { throw 'blocked' }) -ceq 'Unknown') 'Not unknown'
    $page = $script:pages[0]
    Check ($page.title -ceq @(Get-UpdateText 'winUnsure')[0] -and $page.close -ceq 'close' -and $page.buttons[0].id -ceq 'close') 'Wrong page for an unknown version.'
    Check ((@($page.lines | ForEach-Object { $_.text }) -join "`n") -ceq ((Get-UpdateText 'notChecked') -join "`n")) 'Wrong text for an unknown version.'
    foreach ($word in $unchanged.Values) { Check (!((@($page.lines | ForEach-Object { $_.text }) + $script:told) -join "`n").Contains($word)) 'Called unchanged without knowing.' }
    # Update.cmd takes its text from the same place.
    [IO.File]::WriteAllText("$($place.Control)\upgrade-v1.json",'{}')
    Check (((Get-UpdateProblem ([Exception]::new('x')) $place.Control $mine.release $mine.release).Lines -join "`n") -ceq ((Get-UpdateText 'interrupted') -join "`n")) 'An update stopped half way was called unchanged.'
    $script:playerLanguages = $null
  }
  Pass "every reason an update stops is in the window, in plain words: $($edition -join ' ')"
}
Check ([IO.File]::ReadAllText((Join-Path $tool 'Player-Manager-Main.ps1.in')).Contains("Show-UpdateStop `$problem 'close'")) 'Update.cmd does not explain a failed update in its window.'

$k = New-Install 'records'
[IO.File]::WriteAllText((Join-Path $k.Control 'update-check.json'), '{"lastCheckUtc": 7, "declinedVersion": "evil", "declinedUtc": "nope"}')
Check ((Run-Offer $k $t0 (Offer-Of '0.2.0-beta')) -ceq 'Played') 'A damaged record stopped the check.'
$l = New-Install 'future'
[IO.File]::WriteAllText((Join-Path $l.Control 'update-check.json'), '{"schemaVersion":1,"lastCheckUtc":"2030-01-01T00:00:00.0000000Z","declinedVersion":"","declinedUtc":""}')
Check ((Run-Offer $l $t0 (Offer-Of '0.2.0-beta')) -ceq 'Played') 'A last check dated in the future blocked the check for good.'
$record = [IO.File]::ReadAllText((Join-Path $k.Control 'update-check.json')) | ConvertFrom-Json
Check ($record.declinedVersion -ceq '0.2.0-beta' -and $record.lastCheckUtc -match '^2026-12-23') 'The record is not what it should be.'
Pass 'a damaged or future-dated record cannot block the check'

$n = New-Install 'unwritable'
[void][IO.Directory]::CreateDirectory((Join-Path $n.Control 'update-check.json'))
foreach ($hour in 0,1) {
  Check ((Run-Offer $n $t0.AddHours($hour) (Offer-Of '0.2.0-beta')) -ceq 'Skipped' -and $script:calls.fetch -eq 0) 'Without a record it would look online at every start.'
}
Pass 'no look online when its record cannot be written, so it never becomes one at every start'

# ---- who may see it ----
$before = $env:LOD_HD_UNATTENDED
try {
  $env:LOD_HD_UNATTENDED = '1'
  Check (!(Test-UpdateOfferAllowed 'PlayHD' $false)) 'The message appeared with LOD_HD_UNATTENDED set.'
} finally { $env:LOD_HD_UNATTENDED = $before }
Check (!(Test-UpdateOfferAllowed 'PlayNative' $false)) 'Play Native checked for updates.'
foreach ($other in 'Verify','Setup','Repair','Update','Upgrade','Uninstall') { Check (!(Test-UpdateOfferAllowed $other $false)) "$other checked for updates." }
Check (!(Test-UpdateOfferAllowed 'PlayHD' $true)) 'A verify-only run checked for updates.'
# This harness has redirected input and output, so nobody is there to answer: no message, no waiting for a key
Check (!(Test-UpdateOfferAllowed 'PlayHD' $false)) 'The message appeared with no console to answer it.'
Pass 'only an interactive Play HD; never unattended, Native, verify or a redirected console'

$main = [IO.File]::ReadAllText((Join-Path $tool 'Player-Manager-Main.ps1.in'))
Check (([regex]::Matches($main, 'Invoke-UpdateOffer')).Count -eq 1 -and $main -match "(?s)'PlayHD','PlayNative','Verify' \}.*?Test-UpdateOfferAllowed \`$Action.*?Invoke-Release") 'The message is not wired into Play HD only, before the game starts.'
Check ($main -match '-Confirmed') 'The accepted update must go through Invoke-PlayerUpdate.'
Pass 'wired into the Play HD action, before the game, through the existing update path'

Write-Host "UPDATE_OFFER=$script:passed passed, 0 failed, 0 skipped"
