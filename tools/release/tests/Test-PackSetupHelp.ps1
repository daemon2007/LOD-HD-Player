#requires -Version 5.1
# The 4K pack setup help: the one-time Play HD tip (matrix), the setup page (one source, the approved links, no personal paths, no unsafe undo wording, nothing that
# calls out), and the builder hook that puts the tip behind the shared updater's Show-StartTip. Windows PowerShell 5.1.
param([Parameter(Mandatory)][string]$Scratch,[Parameter(Mandatory)][string]$Python)
$ErrorActionPreference = 'Stop'
$tool = Split-Path $PSScriptRoot
$repo = Split-Path (Split-Path $tool)
if (Test-Path -LiteralPath $Scratch) { throw 'Choose an unused test directory.' }
[void][IO.Directory]::CreateDirectory($Scratch)
function Assert-Case($Value,$Name) { if (!$Value) { throw "Failed: $Name" }; Write-Output "PASS $Name" }
$tipSource = [IO.File]::ReadAllText((Join-Path $tool 'Player-StartTip.ps1.in'))
. ([scriptblock]::Create($tipSource))
function New-Install([string]$Name,$Profile = $null) {
  $root = Join-Path $Scratch $Name
  [void][IO.Directory]::CreateDirectory((Join-Path $root 'state'))
  if ($null -ne $Profile) { [IO.File]::WriteAllText((Join-Path $root 'state/scenery.json'),$Profile) }
  $root
}
function Get-Shown([string]$Root) { $out = @(& { Show-StartTip $Root } *>&1 | ForEach-Object { [string]$_ }); ($out -join "`n") }

# ---- the tip ----
$root = New-Install 'fresh'
$first = Get-Shown $root
$record = Join-Path $root '.hd-control/tip.json'
Assert-Case ($first -match 'HD Backgrounds\.cmd' -and $first -match 'Set up the 4K pack\.html' -and $first -match 'only once' -and [IO.File]::Exists($record)) 'with no profile the tip is shown and recorded'
$text = [IO.File]::ReadAllText($record)
Assert-Case (($text | ConvertFrom-Json).schemaVersion -eq 1 -and ($text | ConvertFrom-Json).shownUtc -match '^\d{4}-\d\d-\d\dT') 'the record holds a schema version and the time it was shown'
Assert-Case ((Get-Shown $root) -ceq '') 'the second start shows nothing'
$root = New-Install 'extrasonly' '{"schemaVersion":2,"enabled":false,"packRoot":"","preset":"off","smoothBattles":true,"updateCheck":true,"modules":[]}'
Assert-Case ((Get-Shown $root) -match 'Tip:') '60 FPS alone (no pack folder saved) still gets the tip once'
$root = New-Install 'configured' '{"schemaVersion":2,"enabled":false,"packRoot":"D:\\LOD 4K Pack","preset":"off","modules":[]}'
Assert-Case ((Get-Shown $root) -ceq '' -and ![IO.File]::Exists((Join-Path $root '.hd-control/tip.json'))) 'a saved pack folder, even with every mod switched off, means no tip and no record'
$root = New-Install 'corrupt' '{ not json'
Assert-Case ((Get-Shown $root) -ceq '' -and ![IO.File]::Exists((Join-Path $root '.hd-control/tip.json'))) 'an unreadable profile means no tip, never a guess'
$root = New-Install 'huge' ('{"packRoot":"","pad":"' + ('x' * 70000) + '"}')
Assert-Case ((Get-Shown $root) -ceq '') 'an oversized profile means no tip'
$root = New-Install 'badrecord'
[void][IO.Directory]::CreateDirectory((Join-Path $root '.hd-control'))
[IO.File]::WriteAllText((Join-Path $root '.hd-control/tip.json'),'garbage')
Assert-Case ((Get-Shown $root) -ceq '' -and [IO.File]::ReadAllText((Join-Path $root '.hd-control/tip.json')) -ceq 'garbage') 'an unreadable record counts as shown and is left alone'
$root = New-Install 'locked'
[IO.File]::WriteAllText((Join-Path $root '.hd-control'),'a file where the folder should be')
Assert-Case ((Get-Shown $root) -ceq '') 'if the record cannot be written the tip is not shown (it could repeat)'
$one = New-Install 'install-one'; $two = New-Install 'install-two'
$null = Get-Shown $one
Assert-Case ((Get-Shown $two) -match 'Tip:' -and (Get-Shown $one) -ceq '') 'two installs each get their own tip'
$timer = [Diagnostics.Stopwatch]::StartNew()
$null = Get-Shown (New-Install 'timed')
Assert-Case ($timer.ElapsedMilliseconds -lt 200) 'the tip takes under 200 ms'
$body = $tipSource.Substring($tipSource.IndexOf('function Show-StartTip'))
Assert-Case ($body -notmatch 'Invoke-WebRequest|WebClient|Invoke-RestMethod|Start-Sleep|Read-Host|Start-Process|Out-GridView|ShowDialog') 'the tip has no network call, wait, question, window or program start'
Assert-Case ($body.IndexOf('WriteAllText') -lt $body.IndexOf('Write-Host') -and $tipSource.IsAscii -ne $false -and ($tipSource -cmatch '\A[\x00-\x7f]*\z')) 'the record is written before any text is printed, and the text is plain ASCII'
$update = [IO.File]::ReadAllText((Join-Path $tool 'Player-Update.ps1.in'))
$main = [IO.File]::ReadAllText((Join-Path $tool 'Player-Manager-Main.ps1.in'))
Assert-Case (([regex]::Matches($update,'function Show-StartTip\(\[string\]\$Root\) \{ \}')).Count -eq 1 -and ([regex]::Matches($main,'Show-StartTip \$root')).Count -eq 1 -and $main -match "if \(\`$outcome -ceq 'Skipped'\) \{ Show-StartTip \`$root \}") 'the shared updater part still has one empty hook, called only when no new-version message was shown'
$builder = [IO.File]::ReadAllText((Join-Path $tool 'build_player_v020.py'))
Assert-Case ($builder -match 'edit=add_start_tip' -and $builder.Contains("'Player-Update.ps1.in'") -eq $false) 'the builder fills the hook itself and leaves the shared files alone'
$hookProbe = "import sys; sys.path.insert(0, r'$(Split-Path $PSScriptRoot)'); import build_player_v020 as b; stub = b'x\r\nfunction Show-StartTip([string]`$Root) { }\r\ny'; out = b.add_start_tip(stub); sys.exit(0 if isinstance(out, bytes) and b'Show-StartTip' in out and out.startswith(b'x\r\n') and out.endswith(b'\r\ny') and out != stub else 1)"
& $Python -I -c $hookProbe
Assert-Case ($LASTEXITCODE -eq 0) 'the hook fill works on the rendered manager bytes and keeps its line endings'

# ---- the check before launch covers every window file ----
$loop = [regex]::Match($main,'(?s)foreach \(\$tool in ([^\r\n]+) \{\r?\n.*?\r?\n    \}\r?\n')
Assert-Case ($loop.Success) 'the manager still has its one-line list of scenery files checked before launch'
$listed = @([regex]::Matches($loop.Groups[1].Value,"'([^']+)'") | ForEach-Object { $_.Groups[1].Value })
$need = 'Scenery-Configuration.ps1','scenery-seed.json','Scenery-Configurator.ps1','Scenery-Window.ps1','Scenery-Window-Model.ps1','scenery-window-text.json','Cast-Drawing.xaml','Style.xaml'
Assert-Case (@($need | Where-Object { $_ -cnotin $listed }).Count -eq 0 -and $listed.Count -eq $need.Count) 'the list names the three old scenery files, the four window files and Style.xaml'
# Run the loop itself with stand-ins: a changed or unlisted file is refused for every name in the list.
$action = 'Backgrounds'; $root = 'r'
function Get-Member($Root,$Relative) { $Relative }
function Test-Exact($Path,$Record) { $Path -ceq $Record.ok }
$loopText = $loop.Value
foreach ($name in $need) {
  foreach ($case in 'changed','unlisted') {
    $files = @($need | ForEach-Object { [pscustomobject]@{ path = "runtime/$_"; ok = "runtime/$_" } })
    if ($case -ceq 'changed') { ($files | Where-Object path -ceq "runtime/$name").ok = 'other' } else { $files = @($files | Where-Object path -cne "runtime/$name") }
    $prior = [pscustomobject]@{ Index = [pscustomobject]@{ files = $files } }
    $refused = $false
    try { & ([scriptblock]::Create($loopText)) } catch { $refused = $_.Exception.Message -ceq "Missing or modified scenery component: $name. Run Repair." }
    if (!$refused) { throw "Failed: $name $case was not refused" }
  }
}
Write-Output 'PASS a changed or missing file of any of the eight is refused before launch, with the same message as for the old three'
$prior = [pscustomobject]@{ Index = [pscustomobject]@{ files = @($need | ForEach-Object { [pscustomobject]@{ path = "runtime/$_"; ok = "runtime/$_" } }) } }
& ([scriptblock]::Create($loopText))
Write-Output 'PASS with every file unchanged nothing is refused'
# ---- the page ----
$page = Join-Path $tool 'Set up the 4K pack.html'
$source = Join-Path $repo 'docs/setup-4k-pack.md'
$again = Join-Path $Scratch 'again.html'
& $Python (Join-Path $tool 'make_setup_page.py') $source $again
if ($LASTEXITCODE) { throw 'The page generator failed.' }
Assert-Case ([Convert]::ToBase64String([IO.File]::ReadAllBytes($page)) -ceq [Convert]::ToBase64String([IO.File]::ReadAllBytes($again))) 'the shipped page is exactly what the generator makes from docs/setup-4k-pack.md'
$html = [IO.File]::ReadAllText($page,[Text.Encoding]::UTF8)
Assert-Case ($html -cnotmatch '\*\*|<strong></strong>') 'no raw ** mark is left on the setup page (bold may wrap a code word)'
Assert-Case ($html -cmatch '<strong>[^<]*<code>[^<]*</code>[^<]*</strong>') 'bold around a code word is converted'
$md = [IO.File]::ReadAllText($source,[Text.Encoding]::UTF8)
$words = Get-Content -LiteralPath (Join-Path $tool 'scenery-window-text.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$links = @($words.links | ForEach-Object { $_.url })
$hrefs = @([regex]::Matches($html,'href="([^"]+)"') | ForEach-Object { $_.Groups[1].Value })
Assert-Case (($hrefs -join '|') -ceq ($links -join '|')) 'the page shows exactly the three approved links, official first, as the window does'
$mdUrls = @([regex]::Matches($md,'https://\S+') | ForEach-Object { $_.Value })
Assert-Case (($mdUrls -join '|') -ceq ($links -join '|')) 'the public copy of the page has the same three links'
Assert-Case ($html -notmatch '(?i)<script|<img|<link|<iframe|src=|@import|url\(|http-equiv|onclick') 'the page has no script, picture, style file or outside request'
Assert-Case ($html -cmatch '\A[\x00-\x7f]*\z' -and $html -match '<meta charset="utf-8">' -and $html -match '<html lang="en">') 'the page is plain text with its language and character set stated'
Assert-Case ($html -cnotmatch '(?i)X:\\|Dart Remaster|\\Users\\|daemo|AppData|@gmail') 'the page has no personal path or name'
$undo = $md.Substring($md.IndexOf('## I already merged'))
$unsafe = @([regex]::Matches($undo,'(?is)(delete|remove|erase|clear)\b.{0,60}?(saves|state\\mods|your own mods)') | Where-Object { $_.Value -cnotmatch "(?i)not delete|never|nothing|do not|don't" })
Assert-Case ($unsafe.Count -eq 0 -and $undo -cnotmatch 'Remove-Item|\bdel /|rmdir|rd /s') 'the undo steps never tell anyone to delete saves or their own mods, and run no command that deletes'
Assert-Case ($undo -match 'Move, do not delete' -and $undo -match 'never touch `state\\saves`') 'the undo steps say move, never delete, and never touch the saves'
Assert-Case ($md -match 'Do not follow the pack''s own "Install HD.txt"' -and $md -match '33 GB' -and $md -match '16 GB to download') 'the page warns about the pack''s Install HD.txt and says the sizes'
$install = [IO.File]::ReadAllText((Join-Path $repo 'tools/release/scenery-window-text.json'))
Assert-Case ($install -match 'Install HD\.txt' -and $install -match 'Open the setup steps') 'the window carries the Install HD.txt warning and the link to the page'
Write-Output 'ALL PASS'
