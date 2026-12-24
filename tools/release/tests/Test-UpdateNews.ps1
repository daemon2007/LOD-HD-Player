#requires -Version 5.1
# The what's-new list: what the builder accepts, and what the updater shows from good, damaged and hostile lists. No network, no files changed.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Python, [Parameter(Mandatory)][string]$Scratch)
$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSEdition -ne 'Desktop') { throw 'Run with Windows PowerShell 5.1.' }
$Scratch = [IO.Path]::GetFullPath($Scratch)
if (Test-Path -LiteralPath $Scratch) { throw 'Select a new fixture directory.' }
[void][IO.Directory]::CreateDirectory($Scratch)
$tool = Split-Path -Parent $PSScriptRoot
$script:passed = 0
function Check([bool]$Condition, [string]$Message) { if (!$Condition) { throw $Message } }
function Pass([string]$Name) { $script:passed++; Write-Host "PASS $Name" }
. ([scriptblock]::Create([IO.File]::ReadAllText((Join-Path $tool 'Player-News.ps1.in'),[Text.Encoding]::UTF8)))

# ---- the builder ----
$probe = Join-Path $Scratch 'probe.py'
[IO.File]::WriteAllText($probe,@'
import copy, sys
sys.path.insert(0, sys.argv[1])
import whats_new
def entry(version, count=3): return {'version': version, 'zh': ['\u65b0\u529f\u80fd'] * count, 'tw': ['\u65b0\u529f\u80fd'] * count, 'en': ['New thing'] * count}
LANGUAGES = ('zh', 'tw', 'en')
good = [entry(f'0.{n}.0-beta') for n in range(12, 5, -1)]
result = whats_new.check(good, '0.12.0-beta', LANGUAGES)
assert [e['version'] for e in result] == [f'0.{n}.0-beta' for n in range(12, 7, -1)], result
assert whats_new.check([{'version': '0.2.0-beta', 'en': ['a', 'b', 'c']}], '0.2.0-beta', ('en',))
assert whats_new.page(result[0], ('zh', 'en')) == '- \u65b0\u529f\u80fd\n' * 3 + '\n' + '- New thing\n' * 3
def bad(name, change, version='0.12.0-beta'):
    entries = copy.deepcopy(good)
    entries = change(entries) or entries
    try: whats_new.check(entries, version, LANGUAGES)
    except ValueError: return
    raise SystemExit(f'Accepted: {name}')
bad('empty', lambda e: [[]][0:1] and e.clear())
bad('no entry for this version', lambda e: None, '0.13.0-beta')
bad('missing language', lambda e: e[0].pop('tw') and None)
bad('unknown language', lambda e: e[0].update(fr=['a', 'b', 'c']))
bad('empty list', lambda e: e[0].update(zh=[]))
bad('too many lines', lambda e: e[0].update({name: ['x'] * 6 for name in LANGUAGES}))
bad('different number of lines', lambda e: e[0].update(tw=['x'] * 4))
bad('too long', lambda e: e[0]['en'].__setitem__(0, 'x' * 161))
bad('blank line', lambda e: e[0]['en'].__setitem__(0, ' '))
bad('line break', lambda e: e[0]['en'].__setitem__(0, 'a\nb'))
bad('invisible character', lambda e: e[0]['en'].__setitem__(0, 'a\u202eb'))
bad('not a text', lambda e: e[0]['en'].__setitem__(0, 5))
bad('wrong order', lambda e: e.insert(1, e.pop(2)))
bad('twice', lambda e: e.insert(1, copy.deepcopy(e[0])))
print('ok')
'@)
$answer = & $Python -B -I $probe $tool
Check ($LASTEXITCODE -eq 0 -and $answer -ceq 'ok') "The builder check failed: $answer"
Pass 'The build stops on missing languages, empty, long, unordered or badly written lists'

# ---- the updater ----
function Manifest($News, [string]$Version = '0.5.0-beta') { (@{ version=$Version; whats_new=$News } | ConvertTo-Json -Depth 6) | ConvertFrom-Json }
function Entry([string]$Version, [int]$Count = 3) { [ordered]@{ version=$Version; zh=@(1..$Count | ForEach-Object { "zh $Version $_" }); en=@(1..$Count | ForEach-Object { "en $Version $_" }) } }
function Select-News($Manifest, [string]$Installed = '0.2.0') { Select-UpdateNews $Manifest ([version]$Installed) @('zh','en') }

$news = Select-News (Manifest @((Entry '0.5.0-beta'),(Entry '0.4.0-beta'),(Entry '0.2.0-beta'),(Entry '0.1.0-beta')))
Check (($news.Lines.en -join '|') -ceq 'en 0.5.0-beta 1|en 0.5.0-beta 2|en 0.5.0-beta 3|en 0.4.0-beta 1|en 0.4.0-beta 2|en 0.4.0-beta 3') "Wrong lines: $($news.Lines.en)"
Check ($news.Lines.zh.Count -eq 6 -and $news.Lines.zh[0] -ceq 'zh 0.5.0-beta 1' -and !$news.More) 'Wrong second language'
Pass 'Every version after the installed one is shown, newest first, in both languages'
$news = Select-News (Manifest @((Entry '0.5.0-beta' 5),(Entry '0.4.0-beta' 5),(Entry '0.2.0-beta')))
Check ($news.Lines.en.Count -eq 8 -and $news.Lines.zh.Count -eq 8 -and $news.More) 'A long list was not cut'
Check ((Select-News (Manifest @((Entry '0.5.0-beta'),(Entry '0.4.0-beta')))).More) 'A list that ends too early must point to the release page'
$news = Select-News (Manifest @(,(Entry '0.5.0-beta' 1)))
Check ($news.Lines.en.Count -eq 1) 'A list with one line was lost'
Pass 'At most eight lines, then the release page'

$damaged = [ordered]@{
  'missing' = ('{"version":"0.5.0-beta"}' | ConvertFrom-Json)
  'null' = (Manifest $null)
  'a text' = (Manifest 'news')
  'an object' = (Manifest @{ version='0.5.0-beta' })
  'empty' = (Manifest @())
  'numbers' = (Manifest @(1,2))
  'bad version' = (Manifest @(,(Entry '0.5.0')))
  'newer than offered' = (Manifest @((Entry '0.6.0-beta'),(Entry '0.5.0-beta')))
  'wrong order' = (Manifest @((Entry '0.4.0-beta'),(Entry '0.5.0-beta')))
  'a missing language' = (Manifest @(,@{ version='0.5.0-beta'; en=@('a','b') }))
  'lines that are not texts' = (Manifest @(,@{ version='0.5.0-beta'; zh=@('a','b'); en=@(@{ x=1 },2) }))
  'a damaged second entry' = (Manifest @((Entry '0.5.0-beta'),@{ version='0.4.0-beta' }))
}
foreach ($name in $damaged.Keys) {
  $news = Select-News $damaged[$name]
  Check ($news.Lines.zh.Count -eq 0 -and $news.Lines.en.Count -eq 0 -and !$news.More) "A damaged list was shown: $name"
}
Pass 'A damaged list is left out without an error'

$escape = [string][char]27; $bidi = [string][char]0x202E; $zero = [string][char]0x200B
$hostile = Manifest @(,[ordered]@{ version='0.5.0-beta'; zh=@('a','b'); en=@("red$escape[31m$bidi$zero`r`nsecond`tline",('x' * 5000)) })
$news = Select-News $hostile
Check ($news.Lines.en[0] -ceq 'red [31m second line') "Control characters were shown: $($news.Lines.en[0])"
Check ($news.Lines.en[1].Length -eq 163) 'A very long line was not cut'
Pass 'Control and invisible characters are removed and long lines are cut'

$rare = [char]::ConvertFromUtf32(0x20BB7); $emoji = [char]::ConvertFromUtf32(0x1F409); $half = [string][char]0xD842
$news = Select-News (Manifest @(,[ordered]@{ version='0.5.0-beta'; zh=@('a','b'); en=@("$rare one$emoji two$half",(('x' * 159) + $rare + 'yy')) }))
Check ($news.Lines.en[0] -ceq "$rare one two") 'A rare Chinese character must stay, and emoji and broken halves go'
Check ($news.Lines.en[1] -ceq (('x' * 159) + '...')) 'A rare Chinese character was cut in half'
Pass 'Rare Chinese characters stay whole, and emoji are left out'
Write-Host "UPDATE_NEWS=$script:passed passed, 0 failed, 0 skipped"
