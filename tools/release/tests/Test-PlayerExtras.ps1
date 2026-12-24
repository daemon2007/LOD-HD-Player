#requires -Version 5.1
# 60 FPS (Experimental) and the thank-you card: everything that needs no pack and no game.
param([Parameter(Mandatory)][string]$Scratch)
$ErrorActionPreference = 'Stop'
$release = Split-Path $PSScriptRoot
. (Join-Path $release 'Scenery-Configuration.ps1')
if (Test-Path -LiteralPath $Scratch) { throw 'Choose an unused test directory.' }
[void][IO.Directory]::CreateDirectory($Scratch)
function Assert-Case($Value,$Name) { if (!$Value) { throw "Failed: $Name" }; Write-Output "PASS $Name" }

# The launcher's own function, taken from the shipping script.
$tokens = $errors = $null
$tree = [Management.Automation.Language.Parser]::ParseFile((Join-Path $release 'Launch-HDRelease.ps1'),[ref]$tokens,[ref]$errors)
if ($errors.Count) { throw $errors[0] }
foreach ($fn in $tree.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -in 'Get-OrdinaryPath','Assert-Disjoint','Get-ExtrasArguments'},$true)) {
  . ([scriptblock]::Create($fn.Extent.Text.Replace('$PSScriptRoot',("'" + $release.Replace("'","''") + "'"))))
}
$main = $tree.Extent.Text
Assert-Case ($main -match "Get-ExtrasArguments \`$stateRoot \`$Native\.IsPresent") 'the launcher asks for the extras with the Native flag'

function New-State([string]$Name,[string]$Json) {
  $dir = Join-Path $Scratch $Name
  [void][IO.Directory]::CreateDirectory($dir)
  if ($null -ne $Json) { [IO.File]::WriteAllText((Join-Path $dir 'scenery.json'),$Json,[Text.UTF8Encoding]::new($false)) }
  return $dir
}
$on = '-Dhdbattle.fps=60 -Dhdbattle.gpuskin=all'
function Extras($State,[bool]$Native=$false) { (@(Get-ExtrasArguments $State $Native) -join ' ') }

# Default off and everything that must stay off
Assert-Case ((Extras (New-State 'none' $null)) -ceq '') 'no profile: 60 FPS off'
Assert-Case ((Extras (New-State 'old' '{"schemaVersion":2,"enabled":true,"packRoot":"X:\\p","preset":"custom","modules":[]}')) -ceq '') 'old profile without the field: off'
Assert-Case ((Extras (New-State 'false' '{"schemaVersion":2,"enabled":false,"smoothBattles":false}')) -ceq '') 'field false: off'
foreach ($bad in '"true"','1','0','null','[true]','{"a":true}') {
  Assert-Case ((Extras (New-State ('bad' + [Guid]::NewGuid().ToString('N')) ('{"schemaVersion":2,"enabled":false,"smoothBattles":' + $bad + '}'))) -ceq '') "field $bad is not a real true: off"
}
Assert-Case ((Extras (New-State 'v3' '{"schemaVersion":3,"enabled":false,"smoothBattles":true}')) -ceq '') 'unknown profile version: off'
Assert-Case ((Extras (New-State 'legacy' '{"smoothBattles":true,"disc1":"x"}')) -ceq '') 'legacy profile without a version: off'
Assert-Case ((Extras (New-State 'broken' '{"schemaVersion":2,')) -ceq '') 'unreadable profile: off, no error'
Assert-Case ((Extras (New-State 'array' '[]')) -ceq '') 'profile that is not an object: off, no error'

# On
Assert-Case ((Extras (New-State 'nopack' '{"schemaVersion":2,"enabled":false,"packRoot":"","preset":"off","smoothBattles":true,"modules":[]}')) -ceq $on) 'on without any pack'
Assert-Case ((Extras (New-State 'withpack' '{"schemaVersion":2,"enabled":true,"packRoot":"X:\\p","preset":"custom","smoothBattles":true,"modules":[{"id":"hd_markers","file":"mods\\x.jar","sha256":"0","enabled":true}]}')) -ceq $on) 'on beside a pack profile (the pack part is tested by the launcher cases)'
Assert-Case ((Extras (New-State 'nativeon' '{"schemaVersion":2,"enabled":false,"smoothBattles":true}') $true) -ceq '') 'Play Native never gets it, whatever is saved'
Assert-Case ((Extras (Join-Path $Scratch 'nopack') $false) -ceq $on) 'the same saved profile gives it to Play HD'

# Saving and an older Player
$state = New-State 'save' $null
Save-SceneryProfile $state '' @() @() 'off' $true
$saved = Read-SceneryJson (Join-Path $state 'scenery.json')
Assert-Case ($saved.schemaVersion -eq 2 -and !$saved.enabled -and $saved.smoothBattles -eq $true -and $saved.packRoot -ceq '' -and @($saved.modules).Count -eq 0) 'save with no pack writes the field and a pack-free profile'
Assert-Case (Get-SmoothBattles $saved) 'saved field reads back on'
Assert-Case ((Extras $state) -ceq $on) 'saved no-pack profile launches with 60 FPS'
Save-SceneryProfile $state '' @() @() 'off'
Assert-Case (!(Get-SmoothBattles (Read-SceneryJson (Join-Path $state 'scenery.json')))) 'saving without the choice writes off'
Assert-Case (!(Get-SmoothBattles ([pscustomobject]@{a=1}))) 'missing field reads as off'
Assert-Case (!(Get-SmoothBattles $null)) 'no profile reads as off'
# An older Player reads only the fields it knows. This profile has enabled=false, so it stops before packRoot or the new field is used.
$older = '{"schemaVersion":2,"enabled":false,"packRoot":"","preset":"off","smoothBattles":true,"modules":[]}' | ConvertFrom-Json
Assert-Case ($older.schemaVersion -eq 2 -and $older.enabled -is [bool] -and !$older.enabled) 'an older launcher sees a normal disabled version 2 profile'

# The thank-you card
Assert-Case ((Get-SaveNotice @()) -ceq 'message' -and (Get-SaveNotice $null) -ceq 'message') 'card is not shown with no pack module'
Assert-Case ((Get-SaveNotice @([pscustomobject]@{id='hd_markers'})) -ceq 'card') 'card is shown when a pack module is on'
$approved = @'
  __ _  _ __ ___    __ _  ____
 / _` || '_ ` _ \  / _` ||_  /
| (_| || | | | | || (_| | / /
 \__, ||_| |_| |_| \__, |/___|
    |_|               |_|

  ~ * ~  T H A N K   Y O U  ~ * ~

The 4K backgrounds, title screen, menus, text and
dialogue boxes, chapter titles, markers, save point
glow, battle HUD and battle text are all the work of
qmqz, who made them and shared them with the community.

Endiness has never looked this good.

[ Visit qmqz on GitHub ]            [ Close ]

Your settings are saved. Open Play HD to start the game.
'@
$approved = ($approved -replace "\r?\n","`r`n").TrimEnd()
$afterSave = Get-ThankYouCardText $true
$fromLink = Get-ThankYouCardText $false
Assert-Case ($afterSave -ceq $approved) 'card text after Save is the approved wording, backticks intact'
Assert-Case ($fromLink -ceq $approved.Substring(0,$approved.IndexOf("`r`n`r`nYour settings")) -and $fromLink -notmatch 'Your settings are saved') 'card text from the link leaves out the last line'
Assert-Case ($afterSave -match [regex]::Escape('/ _` || ''_ ` _ \')) 'card art keeps its backticks'

Add-Type -AssemblyName System.Windows.Forms
$opened = [Collections.Generic.List[string]]::new()
$card = New-ThankYouCard $true { param($address) $opened.Add($address) }
try {
  $art = $card.Controls.Find('cardArt',$true)[0]
  $visit = $card.Controls.Find('cardVisit',$true)[0]
  $close = $card.Controls.Find('cardClose',$true)[0]
  $footer = $card.Controls.Find('cardFooter',$true)[0]
  Assert-Case ($art.Text.StartsWith('  __ _  _ __ ___') -and $art.Text.Contains('T H A N K   Y O U') -and $art.Text.Contains('Endiness has never looked this good.') -and !$art.Text.Contains('Visit qmqz')) 'card shows the art and message above the buttons'
  Assert-Case ($footer.Text -ceq 'Your settings are saved. Open Play HD to start the game.') 'card after Save shows the settings line'
  Assert-Case ($visit.Text -ceq 'Visit qmqz on GitHub' -and $close.Text -ceq 'Close') 'card buttons use the approved labels'
  Assert-Case ($art.Font.Name -ceq 'Consolas' -and $art.ForeColor.R -gt 200 -and $art.ForeColor.B -lt 120 -and $card.BackColor.R -lt 40 -and $card.BackColor.G -lt 40) 'card is dark with gold monospace type'
  Assert-Case ($card.CancelButton -eq $close) 'Escape closes the card'
  Assert-Case ($card.AcceptButton -eq $close -and $card.ActiveControl -eq $close -and $close.TabIndex -lt $visit.TabIndex) 'Close is the default and first-focused button, so Enter never opens the link'
  $panelControl = $art.Parent
  Assert-Case ($card.Padding.Left -ge 20 -and $card.Padding.Left -eq $card.Padding.Right -and $card.Padding.Top -eq $card.Padding.Left -and $card.Padding.Bottom -eq $card.Padding.Left -and $panelControl.Dock -eq 'Fill') 'card has even padding on all four sides'
  Assert-Case ($art.Margin.Left -eq 0 -and $visit.Margin.Left -eq 0 -and $visit.Parent.Margin.Left -eq 0 -and $footer.Margin.Left -eq 0) 'text and buttons share one left edge'
  Assert-Case ($card.AutoSize -and $card.AutoScaleMode -eq 'Dpi' -and $art.AutoSize -and $card.Font.SizeInPoints -ge 11) 'card sizes itself from the text and scales with the display'
  Assert-Case ($opened.Count -eq 0) 'the link is not opened when the card is built'
  $click = { param($b) $b.GetType().GetMethod('OnClick',[Reflection.BindingFlags]'NonPublic,Instance').Invoke($b,@([EventArgs]::Empty)) | Out-Null }
  & $click $visit
  Assert-Case ($opened.Count -eq 1 -and $opened[0] -ceq 'https://github.com/qmqz') 'the link opens only on click, to the qmqz profile'
} finally { $card.Dispose() }
$plain = New-ThankYouCard $false $null
try {
  Assert-Case ($plain.Controls.Find('cardFooter',$true).Count -eq 0) 'card from the link has no settings line'
} finally { $plain.Dispose() }
$failing = New-ThankYouCard $true { throw 'no browser' }
try {
  $failVisit = $failing.Controls.Find('cardVisit',$true)[0]
  $click = { param($b) $b.GetType().GetMethod('OnClick',[Reflection.BindingFlags]'NonPublic,Instance').Invoke($b,@([EventArgs]::Empty)) | Out-Null }
  & $click $failVisit
  Assert-Case ($failing.Controls.Find('cardFooter',$true)[0].Text -match 'Could not open the link') 'a link that cannot open shows a message and does not throw'
} finally { $failing.Dispose() }
Write-Output 'PASS player extras'
