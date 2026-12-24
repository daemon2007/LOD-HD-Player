#requires -Version 5.1
# The new HD Backgrounds window (WPF) and its model: the eight switches, partial states, the click cycle, Save without a click, profiles from Player 0.1.9,
# the new-version box, the not-set-up view, the texts, the cast drawing, the links and the fallback hook. Small fixture JARs, never the real pack.
# Windows PowerShell 5.1, run with -STA (the window needs it). The window is built but never shown.
param(
  [Parameter(Mandatory)][string]$Scratch,
  [Parameter(Mandatory)][string]$JavaHome
)
$ErrorActionPreference = 'Stop'
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') {
  $self = $MyInvocation.MyCommand.Path
  & powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File $self -Scratch $Scratch -JavaHome $JavaHome
  exit $LASTEXITCODE
}
$tool = Split-Path $PSScriptRoot
. (Join-Path $tool 'Scenery-Configuration.ps1')
. (Join-Path $tool 'Scenery-Window-Model.ps1')
if (Test-Path -LiteralPath $Scratch) { throw 'Choose an unused test directory.' }
function Assert-Case($Value,$Name) { if (!$Value) { throw "Failed: $Name" }; Write-Output "PASS $Name" }
$env:LOD_HD_CLASSIC_WINDOW = ''

# ---------- model, real catalog ----------
$real = Read-SceneryJson (Join-Path $tool 'scenery-seed.json')
Assert-SceneryCatalog $real
$switches = @(Get-WindowSwitches $real)
Assert-Case (($switches.id -join ',') -ceq 'backgrounds,interface,seraphim_arenas,world_map,field_effects,battle_spells,battle_boss,battle_screen') 'the real catalog gives exactly the eight main switches in the approved order'
Assert-Case ($switches[0].members.Count -eq 10 -and $switches[1].members.Count -eq 8 -and $switches[3].members.Count -eq 3 -and $switches[4].members.Count -eq 8 -and $switches[7].members.Count -eq 4) 'the switches hold 10 places, 8 interface parts, 3 world map mods, 8 field mods and 4 screen mods'
Assert-Case (@($switches | ForEach-Object { $_.members }).Count -eq 45 -and @($switches | ForEach-Object { $_.members } | Select-Object -Unique).Count -eq 45) 'every one of the 45 modules is in exactly one switch'
Assert-Case ('field_props' -in $switches[4].members -and 'legacy_ui' -in $switches[1].members -and @($switches | Where-Object { !$_.inAll }).Count -eq 0) 'field_props and legacy_ui are separate members, and every switch counts in Turn on all verified'

$v019 = 'disc1_scenery','later_scenery','seles_village','seles_overlook','seles_parents','fletz_entrance','fletz_canal_bridge','fletz_crystal_shop','fletz_city','donau_city'
Assert-Case (@($v019 | Where-Object { $_ -cnotin $switches[0].members }).Count -eq 0) 'all ten background ids that Player 0.1.9 saved are still in the 4K backgrounds switch'
function New-Row($Id,$Status,[hashtable]$Extra = @{}) {
  $row = [ordered]@{id=$Id;file="$Id.jar";sha256=((($Id + 'x') * 64).GetHashCode().ToString('x8') * 8);status=$Status;category='interface';group='Interface'}
  foreach ($key in $Extra.Keys) { $row[$key] = $Extra[$key] }
  [pscustomobject]$row
}
$sw = [pscustomobject]@{id='t';kind='box';members=@('a','b','c','d');inAll=$true;effect=$true}
$rows = @{ a=(New-Row a Verified); b=(New-Row b Verified); c=(New-Row c Verified); d=(New-Row d Missing) }
$none = @{ a=$false;b=$false;c=$false;d=$false }
$state = Get-SwitchState $sw $rows $none
Assert-Case ($state.state -ceq 'off' -and $state.chip -ceq 'verified' -and $state.usable -eq 3 -and $state.total -eq 4) 'a missing member counts out of the available ones'
$partial = @{ a=$true;b=$false;c=$false;d=$false }
$state = Get-SwitchState $sw $rows $partial
Assert-Case ($state.state -ceq 'partial' -and $state.chip -ceq 'count' -and $state.on -eq 1 -and $state.usable -eq 3) 'a saved partial choice shows as partly on with its count out of the available members'
$next = Step-Switch $sw $rows $partial
Assert-Case ($next.a -and $next.b -and $next.c -and !$next.d) 'the first click on a partial switch turns every available member on, never a missing one'
$next2 = Step-Switch $sw $rows $next
Assert-Case (!$next2.a -and !$next2.b -and !$next2.c -and (Get-SwitchState $sw $rows $next2).state -ceq 'off') 'the next click turns all off, and never goes back to partial'
Assert-Case ((Get-SwitchState $sw $rows $next).chip -ceq 'verified') 'fully on shows the status word, not a count'
$rowsX = @{ a=(New-Row a Verified); b=(New-Row b Experimental); c=(New-Row c Verified); d=(New-Row d Missing) }
Assert-Case ((Get-SwitchState $sw $rowsX $none).chip -ceq 'experimental') 'a box with an Experimental member says Experimental'
$allMissing = @{ a=(New-Row a Missing); b=(New-Row b Missing); c=(New-Row c Missing); d=(New-Row d Missing) }
Assert-Case ((Get-SwitchState $sw $allMissing $none).state -ceq 'unavailable' -and (Get-SwitchState $sw $allMissing $none).chip -ceq 'missing' -and !(Step-Switch $sw $allMissing $none).a) 'a switch with nothing found is Missing and a click changes nothing'
Assert-Case ((Get-SwitchState $sw $null @{}).state -ceq 'notscanned' -and (Get-SwitchState $sw $null @{}).chip -ceq 'notscanned') 'before a scan every switch is Not scanned'
$all = Set-AllVerified @($sw) $rowsX $none
Assert-Case ($all.a -and $all.c -and !$all.b -and !$all.d) 'Turn on all verified switches on Verified members only: not Experimental, not Missing'
Assert-Case (@((Set-AllVerified @($sw) $null $none).Values | Where-Object { $_ }).Count -eq 0) 'Turn on all verified does nothing before a scan'

# ---------- fixture pack ----------
$pack = Join-Path $Scratch 'pack'
$mods = Join-Path $pack 'mods'
$stateDir = Join-Path $Scratch 'state'
$insp = Join-Path $Scratch 'insp'
$classes = Join-Path $Scratch 'classes'
foreach ($dir in $mods,$stateDir,$insp,$classes,(Join-Path $stateDir 'mods')) { [void][IO.Directory]::CreateDirectory($dir) }
& "$JavaHome/bin/javac.exe" -proc:none -d $insp (Join-Path (Split-Path (Split-Path (Split-Path $PSScriptRoot))) 'src\main\java\legend\game\release\SceneryInspect.java')
if ($LASTEXITCODE) { throw 'SceneryInspect compilation failed.' }
$fixtures = [ordered]@{ bg1=@('fx.B1','background','General'); bg2=@('fx.B2','background','General'); bg3=@('fx.B3','background','General')
  ui_a=@('fx.UA','interface','Interface'); ui_b=@('fx.UB','interface','Interface'); solo=@('fx.Solo','battle','Battle')
  box_a=@('fx.A','field','Field'); box_b=@('fx.B','field','Field') }
$ann = Join-Path $Scratch 'Mod.java'
[IO.File]::WriteAllText($ann,'package org.legendofdragoon.modloader; @java.lang.annotation.Retention(java.lang.annotation.RetentionPolicy.RUNTIME) public @interface Mod { String id(); }')
$sources = @($ann)
foreach ($id in $fixtures.Keys) {
  $simple = $fixtures[$id][0].Split('.')[1]
  $file = Join-Path $Scratch "$simple.java"
  [IO.File]::WriteAllText($file,"package fx; @org.legendofdragoon.modloader.Mod(id=`"$id`") public class $simple { static { if (true) { throw new Error(`"must never load`"); } } }")
  $sources += $file
}
& "$JavaHome/bin/javac.exe" -proc:none -d $classes @sources
if ($LASTEXITCODE) { throw 'Fixture compilation failed.' }
$hashes = @{}
foreach ($id in $fixtures.Keys) {
  $simple = $fixtures[$id][0].Split('.')[1]
  if ($id -ceq 'bg3') { $hashes[$id] = ('b' * 64); continue }    # in the catalog, not in the pack: Missing
  $work = Join-Path $Scratch "jar-$simple"
  [void][IO.Directory]::CreateDirectory("$work\fx")
  Copy-Item (Join-Path $classes "fx\$simple.class") "$work\fx\"
  $jar = Join-Path $mods "$simple.jar"
  & "$JavaHome/bin/jar.exe" cf $jar -C $work .
  if ($LASTEXITCODE) { throw 'Fixture packaging failed.' }
  $hashes[$id] = (Get-FileHash -LiteralPath $jar -Algorithm SHA256).Hash.ToLowerInvariant()
}
function New-Entry([string]$Id,[hashtable]$Extra = @{}) {
  $entry = [ordered]@{ id=$Id; provider=$fixtures[$Id][0]; group=$fixtures[$Id][2]; category=$fixtures[$Id][1]; sha256=$hashes[$Id] }
  foreach ($key in $Extra.Keys) { $entry[$key] = $Extra[$key] }
  [pscustomobject]$entry
}
$seed = [pscustomobject]@{ revision=2; boxes=@([pscustomobject]@{id='wm';label='Fixture box'})
  modules=@((New-Entry bg1),(New-Entry bg2),(New-Entry bg3),(New-Entry ui_a),(New-Entry ui_b),(New-Entry solo),
    (New-Entry box_a @{name='Alpha';box='wm';optional=$true}),(New-Entry box_b @{name='Beta';box='wm';optional=$true})) }
$seedPath = Join-Path $Scratch 'seed.json'
Write-SceneryJson $seedPath $seed
$scan = Invoke-WindowScan $pack $stateDir $JavaHome $null $seedPath $insp
Assert-Case ($scan.rows.Count -eq 8 -and $scan.rows['bg1'].status -ceq 'Verified' -and $scan.rows['bg3'].status -ceq 'Missing') 'the model scan returns the rows as a table and marks the absent file Missing'

# ---------- the window ----------
$windowScript = Join-Path $tool 'Scenery-Window.ps1'
$windowText = [IO.File]::ReadAllText($windowScript)
$cut = $windowText.IndexOf('[void]$window.ShowDialog()')
if ($cut -lt 0) { throw 'Missing window entry point' }
$windowBody = $windowText.Substring(0,$cut).Replace('$PSScriptRoot',("'" + $tool.Replace("'","''") + "'"))
$windowBlock = [scriptblock]::Create($windowBody)
function Read-Profile { [IO.File]::ReadAllBytes((Join-Path $stateDir 'scenery.json')) }
function Get-ProfileIds { @((Read-SceneryJson (Join-Path $stateDir 'scenery.json')).modules | ForEach-Object { $_.id }) }
function Wait-Render { $window.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Background) }

# Player 0.1.9 wrote the ids only (no update box). Here: two backgrounds and one interface part, 60 FPS off.
$old = [ordered]@{schemaVersion=2;enabled=$true;packRoot=$pack;preset='custom';smoothBattles=$false;modules=@(
  @{id='bg1';file='B1.jar';sha256=$hashes.bg1;enabled=$true}, @{id='ui_a';file='UA.jar';sha256=$hashes.ui_a;enabled=$true})}
Write-SceneryJson (Join-Path $stateDir 'scenery.json') $old
& {
  . $windowBlock -State $stateDir -JavaHome $JavaHome -CatalogPath $seedPath -InspectorClasspath $insp
  function Show-ThanksCard([bool]$AfterSave) { $script:cards++ }
  function Show-Info([string]$Text,[string]$Title) { $script:infos++ }
  $script:cards = 0; $script:infos = 0
  Assert-Case ($switches.Count -eq 4 -and $ui.items.Count -eq 4) 'the window builds one control per switch from the catalog'
  Start-Scan
  Assert-Case ($ui.scanned -and $ctl.Status.Text -ceq $w.scannedStatus) 'the window scans the fixture folder'
  Assert-Case ($ui.checked['bg1'] -and !$ui.checked['bg2'] -and $ui.checked['ui_a'] -and !$ui.checked['ui_b']) 'a profile in the 0.1.9 format (ids only) shows the same modules on'
  $bgState = Get-SwitchState $ui.items['backgrounds'].switch $ui.rows $ui.checked
  Assert-Case ($bgState.state -ceq 'partial' -and $ui.items['backgrounds'].check.IsChecked -eq $null -and $ui.items['backgrounds'].chipText.Text -ceq '1 of 2') 'two of the three places are available (one is missing), one is on: the box is partly on and says 1 of 2'
  Assert-Case ($ui.items['interface'].chipText.Text -ceq '1 of 2' -and $ui.items['wm'].chipText.Text -ceq $w.chips.verified -and $ui.items['wm'].check.IsChecked -eq $false) 'interface is partly on; an untouched box says Verified, with no count'
  Assert-Case ($ctl.AllVerified.IsEnabled -and $ctl.Banner.Visibility -ceq 'Collapsed') 'a scanned window enables Turn on all verified and hides the not-set-up banner'
  Assert-Case ($ctl.Summary.Text -ceq '1 of 2 places, 1 of 2 interface parts, 0 of 2 effects selected.') 'the summary counts places, interface parts and effects out of those found in the folder'
  Assert-Case ($ui.items['backgrounds'].chipText.Text -ceq '1 of 2' -and $ctl.Summary.Text.StartsWith('1 of 2 places')) 'the badge on a switch and the summary line use the same basis: parts found in the folder'
  Invoke-SaveClick
  $script:afterFirst = Read-Profile
  $modulesAfter = Get-ProfileIds
  Assert-Case ((@('bg1','ui_a') -join ',') -ceq ($modulesAfter -join ',') -and $script:cards -eq 1) 'Save without a click keeps the same modules from a 0.1.9 profile and shows the thank-you card'
  $first = Read-SceneryJson (Join-Path $stateDir 'scenery.json')
  Assert-Case ($first.smoothBattles -eq $false -and $first.updateCheck -eq $true -and $first.packRoot -ceq $pack) 'the 0.1.9 profile gets the update choice on, and 60 FPS stays off'
}
& {
  . $windowBlock -State $stateDir -JavaHome $JavaHome -CatalogPath $seedPath -InspectorClasspath $insp
  function Show-ThanksCard([bool]$AfterSave) { }
  function Show-Info([string]$Text,[string]$Title) { }
  Start-Scan
  Invoke-SaveClick
  $afterSecond = Read-Profile
  Assert-Case (([Convert]::ToBase64String($afterSecond)) -ceq ([Convert]::ToBase64String($afterFirst))) 'opening the window and pressing Save again without a click writes the same bytes'
}
# A click then Save: the whole switch comes on, and a partial one the next time Save without a click keeps it.
& {
  . $windowBlock -State $stateDir -JavaHome $JavaHome -CatalogPath $seedPath -InspectorClasspath $insp
  function Show-ThanksCard([bool]$AfterSave) { }
  function Show-Info([string]$Text,[string]$Title) { }
  Start-Scan
  Invoke-SwitchClick 'backgrounds'
  Assert-Case ($ui.checked['bg1'] -and $ui.checked['bg2'] -and $ui.items['backgrounds'].check.IsChecked -eq $true -and $ui.items['backgrounds'].chipText.Text -ceq $w.chips.verified) 'the first click on the partly-on backgrounds switch turns every available place on'
  Invoke-SwitchClick 'wm'
  Invoke-SwitchClick 'solo'
  Assert-Case ($ui.checked['box_a'] -and $ui.checked['box_b'] -and $ui.checked['solo']) 'a box and a single switch turn all their members on'
  $ctl.AllVerified.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
  Assert-Case ($ui.checked['ui_a'] -and $ui.checked['ui_b']) 'Turn on all verified switches on the rest of the verified modules'
  $ctl.Off.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
  Assert-Case (@($ui.checked.Values | Where-Object { $_ }).Count -eq 0 -and $ctl.Summary.Text -ceq $w.summaryNone) 'Turn everything off clears every module'
  Invoke-SwitchClick 'backgrounds'; Invoke-SwitchClick 'interface'
  Invoke-SaveClick
  Assert-Case (((Get-ProfileIds) -join ',') -ceq 'bg1,bg2,ui_a,ui_b') 'Save writes the modules of the switches that are on'
}
# The new-version box: off, Save, open again, Save again: still off.
& {
  . $windowBlock -State $stateDir -JavaHome $JavaHome -CatalogPath $seedPath -InspectorClasspath $insp
  function Show-ThanksCard([bool]$AfterSave) { }
  function Show-Info([string]$Text,[string]$Title) { }
  Assert-Case ($ctl.UpdateCheck.IsChecked -eq $true) 'the new-version box is on when the profile says on'
  Start-Scan
  $ctl.UpdateCheck.IsChecked = $false
  Invoke-SaveClick
  Assert-Case ((Read-SceneryJson (Join-Path $stateDir 'scenery.json')).updateCheck -eq $false) 'the new-version box saved off'
}
& {
  . $windowBlock -State $stateDir -JavaHome $JavaHome -CatalogPath $seedPath -InspectorClasspath $insp
  function Show-ThanksCard([bool]$AfterSave) { }
  function Show-Info([string]$Text,[string]$Title) { }
  Assert-Case ($ctl.UpdateCheck.IsChecked -eq $false) 'reopened, the new-version box is still off'
  Start-Scan
  Invoke-SaveClick
  Assert-Case ((Read-SceneryJson (Join-Path $stateDir 'scenery.json')).updateCheck -eq $false) 'saving a second time leaves the new-version box off'
}
# Not set up: no profile, no folder.
$freshState = Join-Path $Scratch 'fresh'
[void][IO.Directory]::CreateDirectory($freshState)
& {
  . $windowBlock -State $freshState -JavaHome $JavaHome -CatalogPath $seedPath -InspectorClasspath $insp
  function Show-ThanksCard([bool]$AfterSave) { }
  $script:infos = 0
  function Show-Info([string]$Text,[string]$Title) { $script:infos++ }
  Assert-Case ($ctl.Banner.Visibility -ceq 'Visible' -and $ctl.SetupSteps.Visibility -ceq 'Visible' -and !$ctl.AllVerified.IsEnabled -and $ctl.Off.IsEnabled -and $ctl.Save.IsEnabled) 'not set up: the banner and the Open the setup steps button show, Turn on all verified is greyed out, Turn everything off and Save stay usable'
  Assert-Case (@($ui.items.Values | Where-Object { $_.check.IsEnabled }).Count -eq 0 -and @($ui.items.Values | Where-Object { $_.chipText.Text -cne $w.chips.notscanned }).Count -eq 0) 'not set up: every switch is dim and says Not scanned'
  Assert-Case ($fps.IsChecked -eq $false -and $fps.IsEnabled) '60 FPS is off by default and usable without a pack'
  $fps.IsChecked = $true
  Invoke-SaveClick
  $profile = Read-SceneryJson (Join-Path $freshState 'scenery.json')
  Assert-Case ($profile.smoothBattles -eq $true -and $profile.enabled -eq $false -and $profile.updateCheck -eq $true -and @($profile.modules).Count -eq 0 -and $script:infos -eq 1) '60 FPS saves without a pack and the plain message is shown'
  # The hover help: leaving restores the default text.
  Set-Help $w.switches.world_map
  Assert-Case ($ctl.HelpTitle.Text -ceq '4K world map' -and $ctl.HelpCost.Visibility -ceq 'Visible') 'the help panel shows the title, the text and the cost of the switch under the mouse'
  Set-Help $w.legend
  Assert-Case ($ctl.HelpTitle.Text -ceq $w.legend.title) 'leaving restores the default help'
  # Layout: the description starts where the name starts, and nothing important is cut at the starting size.
  $window.Width = 1240; $window.Height = 728
  $window.Content.Measure([Windows.Size]::new(1240,728)); $window.Content.Arrange([Windows.Rect]::new(0,0,1240,728)); $window.Content.UpdateLayout()
  $entry = $ui.items['backgrounds']
  $labelX = $entry.check.Content.Children[0].TranslatePoint([Windows.Point]::new(0,0),$window.Content).X
  $descX = $entry.item.Child.Children[1].TranslatePoint([Windows.Point]::new(0,0),$window.Content).X
  Assert-Case ([Math]::Abs($labelX - $descX) -le 1) 'each description starts at the same x as the name text'
  Assert-Case ($ctl.Cast.Fill -is [Windows.Media.DrawingBrush] -and $null -eq [Windows.Automation.Peers.UIElementAutomationPeer]::CreatePeerForElement($ctl.Cast) -and !$ctl.Cast.Focusable -and !$ctl.Cast.IsHitTestVisible) 'the cast drawing is decorative: a painted shape with no automation peer (screen readers never see it), no name and not a tab stop'
  Assert-Case ($null -eq [Windows.Automation.Peers.UIElementAutomationPeer]::CreatePeerForElement($ctl.Lettering) -and !$ctl.Lettering.Focusable) 'the qmqz lettering is decorative too: no automation peer, not a tab stop'
  Assert-Case ($ctl.Cast.Visibility -ceq 'Collapsed' -and $ctl.Lettering.Visibility -ceq 'Collapsed') 'the cast drawing and the lettering are hidden while the window is narrower than 1,100 px (an unshown window has no width)'
}
# The real catalog with made-up scan rows: all eight switches and the 60 FPS card fit at the starting size without scrolling; the help panel never changes height.
& {
  . $windowBlock -State $freshState -JavaHome $JavaHome
  $rows = @{}
  foreach ($m in $catalog.modules) { $rows[$m.id] = [pscustomobject]@{id=$m.id;status='Verified';sha256=$m.sha256;file='x.jar'} }
  $rows['legacy_ui'].status = 'Missing'
  $ui.loading = $true; $ctl.Folder.Text = 'D:\Pack'; $ui.loading = $false
  $ui.rows = $rows; $ui.scanned = $true; $ui.root = 'D:\Pack'
  $ui.checked = @{}; foreach ($k in $rows.Keys) { $ui.checked[$k] = $false }
  foreach ($k in 'hd_menus','battle_text') { $ui.checked[$k] = $true }
  Update-View
  Assert-Case ($ui.items['interface'].chipText.Text -ceq '2 of 7' -and $ctl.Summary.Text -match '2 of 7 interface parts') 'with one interface part missing the badge and the summary both say 2 of 7'
  $height = [Math]::Min(760,[Windows.SystemParameters]::WorkArea.Height)
  Assert-Case ($window.Height -le [Windows.SystemParameters]::WorkArea.Height -and $window.Height -ge $height - 1) 'the window starts at 760 px high, or as high as the screen allows'
  $window.Content.Measure([Windows.Size]::new(1240,$window.Height)); $window.Content.Arrange([Windows.Rect]::new(0,0,1240,$window.Height)); $window.Content.UpdateLayout()
  Assert-Case ($ctl.Scroll.ExtentHeight -le $ctl.Scroll.ViewportHeight + 0.5) "in the set-up view all eight switches and the whole 60 FPS card show without scrolling at the starting size (content $([int]$ctl.Scroll.ExtentHeight) of $([int]$ctl.Scroll.ViewportHeight) px)"
  $panel = $ctl.HelpTitle.Parent.Parent
  $heights = @(); foreach ($h in @($w.legend) + @($w.switches.PSObject.Properties | ForEach-Object { $_.Value })) { Set-Help $h; $panel.Measure([Windows.Size]::new(1184,[double]::PositiveInfinity)); $heights += [Math]::Round($panel.DesiredSize.Height) }
  Assert-Case (@($heights | Select-Object -Unique).Count -eq 1) 'the help panel has the same height for every help text, so it never jumps'
}
# The Save rule: a folder that was typed and not checked cannot be saved; an emptied box can, after the question; 60 FPS alone needs no scan.
$ruleState = Join-Path $Scratch 'rulestate'
New-Item -ItemType Directory -Path $ruleState -Force | Out-Null
Copy-Item -LiteralPath (Join-Path $stateDir 'scenery.json') -Destination $ruleState
function Read-Rule { [IO.File]::ReadAllBytes((Join-Path $ruleState 'scenery.json')) }
& {
  . $windowBlock -State $ruleState -JavaHome $JavaHome -CatalogPath $seedPath -InspectorClasspath $insp
  function Show-ThanksCard([bool]$AfterSave) { }
  function Show-Info([string]$Text,[string]$Title) { }
  $script:asked = 0; $script:answer = $false
  function Show-Question([string]$Title,[string]$Text,[string]$Kind) { $script:asked++; return $script:answer }
  Start-Scan
  Assert-Case ($ui.scanned -and $ctl.Save.IsEnabled) 'rule: a scanned folder can be saved'
  $before = Read-Rule
  # the wipe case: the folder text is replaced and not checked
  $ctl.Folder.Text = Join-Path $Scratch 'somewhere else'
  Assert-Case (!$ctl.Save.IsEnabled -and $ui.root -ceq '' -and $ctl.Status.Text -ceq $w.pressEnterFirst) 'rule: a changed folder that was not checked turns Save off, forgets the checked folder and says to press Enter or Rescan'
  Invoke-SaveClick
  Assert-Case ($script:asked -eq 1 -and [Convert]::ToBase64String((Read-Rule)) -ceq [Convert]::ToBase64String($before)) 'rule: if Save is reached anyway the question comes first, and No leaves the file byte-identical'
  # an emptied box
  $ctl.Folder.Text = ''
  Assert-Case ($ctl.Save.IsEnabled) 'rule: an emptied folder box can be saved'
  $script:asked = 0; Invoke-SaveClick
  Assert-Case ($script:asked -eq 1 -and [Convert]::ToBase64String((Read-Rule)) -ceq [Convert]::ToBase64String($before)) 'rule: an emptied box asks the existing question, and No leaves the file byte-identical'
  $ctl.Folder.Text = $pack; Assert-Case (!$ctl.Save.IsEnabled) 'rule: typing the folder again turns Save off again'
  Start-Scan
  Assert-Case ($ctl.Save.IsEnabled) 'rule: Enter or Rescan turns Save back on'
}
& {
  # a first-time pasted folder, and 60 FPS alone
  . $windowBlock -State $freshState -JavaHome $JavaHome -CatalogPath $seedPath -InspectorClasspath $insp
  function Show-ThanksCard([bool]$AfterSave) { }
  function Show-Info([string]$Text,[string]$Title) { }
  $ctl.Folder.Text = $pack
  Assert-Case (!$ctl.Save.IsEnabled) 'rule: a first-time pasted folder cannot be saved before it is checked'
  Start-Scan
  Assert-Case ($ctl.Save.IsEnabled) 'rule: after the check it can'
  $ctl.Folder.Text = ''
  $fps.IsChecked = $true
  Assert-Case ($ctl.Save.IsEnabled) 'rule: changing only 60 FPS with an empty folder box saves without a scan'
}
# The setup button: Start-Process has no -LiteralPath; the call must be valid for a path with spaces.
$windowText = Get-Content -LiteralPath (Join-Path $PSScriptRoot '..\Scenery-Window.ps1') -Raw
Assert-Case ($windowText -cnotmatch 'Start-Process\s+-LiteralPath' -and $windowText -cmatch 'Start-Process -FilePath \$setupPage') 'the setup button opens the page with -FilePath'
$probe = Join-Path $Scratch 'a folder with spaces\Set up the 4K pack.html'
New-Item -ItemType Directory -Path (Split-Path $probe) -Force | Out-Null; Set-Content -LiteralPath $probe 'x'
$ast = [Management.Automation.Language.Parser]::ParseInput('Start-Process -FilePath $setupPage -ErrorAction Stop',[ref]$null,[ref]$null)
$cmd = $ast.Find({ param($n) $n -is [Management.Automation.Language.CommandAst] },$true)
$names = @($cmd.CommandElements | Where-Object { $_ -is [Management.Automation.Language.CommandParameterAst] } | ForEach-Object ParameterName)
Assert-Case (@($names | Where-Object { (Get-Command Start-Process).Parameters.ContainsKey($_) }).Count -eq $names.Count) 'every parameter of that call exists on Start-Process'
foreach ($file in Get-ChildItem (Join-Path $PSScriptRoot '..') -Filter '*.ps1') {
  Assert-Case (([IO.File]::ReadAllText($file.FullName)) -cnotmatch 'Start-Process\s+-LiteralPath') "no script uses Start-Process -LiteralPath ($($file.Name))"
}
# ---------- parity: the new window and the classic fallback window keep saved choices the same way ----------
# Both run their real code against the same saved profile and the same fixture pack. (Changed 0.2: the classic window used to read .Enabled of a control
# inside the form it had just disabled for the scan, so it restored no saved tick and the next Save removed every saved mod.)
$narrowSeed = [pscustomobject]@{ revision=2; modules=@($seed.modules | Where-Object { $_.category -cin 'background','interface' }) }
$narrowSeedPath = Join-Path $Scratch 'seed-narrow.json'
Write-SceneryJson $narrowSeedPath $narrowSeed
$classicSource = [IO.File]::ReadAllText((Join-Path $tool 'Scenery-Configurator.ps1'))
$classicCut = $classicSource.IndexOf('try { [void]$form.ShowDialog()')
if ($classicCut -lt 0) { throw 'Missing configurator entry point' }
$classicSource = $classicSource.Substring(0,$classicCut).Replace('$PSScriptRoot',("'" + $tool.Replace("'","''") + "'"))
$classicSource = $classicSource.Replace("Join-Path '$($tool.Replace("'","''"))' 'scenery-seed.json'","'$($narrowSeedPath.Replace("'","''"))'")
$classicSource = $classicSource.Replace('Get-SceneryInventory $candidate $State $JavaHome',"Get-SceneryInventory `$candidate `$State `$JavaHome `$null `$null '$($insp.Replace("'","''"))' '$($narrowSeedPath.Replace("'","''"))'")
$classicBlock = [scriptblock]::Create($classicSource)
$env:LOD_HD_CLASSIC_WINDOW = '1'   # the classic script opens the new window first unless told not to
function Invoke-ClassicClick($Button) { $Button.GetType().GetMethod('OnClick',[Reflection.BindingFlags]'NonPublic,Instance').Invoke($Button,@([EventArgs]::Empty)) | Out-Null }
function Write-ParityProfile([string]$Dir,[string[]]$Ids) {
  [void][IO.Directory]::CreateDirectory($Dir)
  Write-SceneryJson (Join-Path $Dir 'scenery.json') ([ordered]@{schemaVersion=2;enabled=$true;packRoot=$pack;preset='custom';smoothBattles=$false;
    modules=@($Ids | ForEach-Object { @{id=$_;file="$_.jar";sha256=$hashes[$_];enabled=$true} })})
}
function Invoke-Parity([string]$Kind,[string]$Case,[string[]]$Ids,[string]$Action) {
  $dir = Join-Path $Scratch "par-$Kind-$Case"
  Remove-Item -Recurse -Force $dir -ErrorAction SilentlyContinue
  Write-ParityProfile $dir $Ids
  $script:twice = $null
  foreach ($round in 1,2) {
    if ($Kind -ceq 'new') {
      & {
        . $windowBlock -State $dir -JavaHome $JavaHome -CatalogPath $narrowSeedPath -InspectorClasspath $insp
        function Show-ThanksCard([bool]$AfterSave) { }
        function Show-Info([string]$Text,[string]$Title) { }
        function Show-Question([string]$Title,[string]$Text,[string]$Kind) { return $true }
        Start-Scan
        if ($round -eq 1) {
          if ($Action -ceq 'fps') { $fps.IsChecked = $true }
          if ($Action -ceq 'update') { $ctl.UpdateCheck.IsChecked = $false }
        }
        Invoke-SaveClick
      }
    } else {
      & {
        . $classicBlock -State $dir -JavaHome $JavaHome
        function Show-ThanksCard([bool]$AfterSave) { }
        function Show-SavedMessage { }
        $folder.Text = $pack
        Show-Inventory
        if ($round -eq 1) {
          if ($Action -ceq 'fps') { $fps.Checked = $true }
          if ($Action -ceq 'update') { $updateCheck.Checked = $false }
        }
        Invoke-ClassicClick $save
      }
    }
    if ($round -eq 1) { $script:firstBytes = [IO.File]::ReadAllBytes((Join-Path $dir 'scenery.json')) }
  }
  $profile = Read-SceneryJson (Join-Path $dir 'scenery.json')
  [pscustomobject]@{ ids = (@($profile.modules | Where-Object enabled | ForEach-Object { $_.id } | Sort-Object) -join ','); smooth = [bool]$profile.smoothBattles
    update = ($profile.PSObject.Properties['updateCheck'] -and [bool]$profile.updateCheck); stable = ([Convert]::ToBase64String($script:firstBytes) -ceq [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $dir 'scenery.json')))) }
}
$parityCases = @(
  @{ name='reopen';  ids=@('bg1','ui_a'); action='none';   expect='bg1,ui_a'; smooth=$false; update=$true },
  @{ name='fps';     ids=@('bg1','ui_a'); action='fps';    expect='bg1,ui_a'; smooth=$true;  update=$true },
  @{ name='update';  ids=@('bg1','ui_a'); action='update'; expect='bg1,ui_a'; smooth=$false; update=$false },
  @{ name='partly';  ids=@('bg1','bg2','ui_a'); action='none'; expect='bg1,bg2,ui_a'; smooth=$false; update=$true },
  @{ name='missing'; ids=@('bg1','bg3','ui_a'); action='none'; expect='bg1,ui_a'; smooth=$false; update=$true }
)
foreach ($case in $parityCases) {
  $results = @{}
  foreach ($kind in 'new','classic') { $results[$kind] = Invoke-Parity $kind $case.name $case.ids $case.action }
  foreach ($kind in 'new','classic') {
    $r = $results[$kind]
    Assert-Case ($r.ids -ceq $case.expect -and $r.smooth -eq $case.smooth -and $r.update -eq $case.update) "parity $($case.name), $kind window: saved choices that are still available stay ($($r.ids)), 60 FPS $($r.smooth), update box $($r.update)"
    Assert-Case $r.stable "parity $($case.name), $kind window: saving again without a click writes the same bytes"
  }
}
# ---------- texts, links, files ----------
$textFile = Join-Path $tool 'scenery-window-text.json'
$words = Get-Content -LiteralPath $textFile -Raw -Encoding UTF8 | ConvertFrom-Json
$flat = [IO.File]::ReadAllText($textFile)
Assert-Case ($flat -cnotmatch '(?i)weather') 'no text in the window promises weather'
$ids = @($switches | ForEach-Object { $_.id }) + 'smooth_battles'
$missing = @($ids | Where-Object { $i = $words.window.switches.$_; !$i -or !$i.name -or !$i.desc -or !$i.title -or !$i.text -or !$i.cost })
Assert-Case ($missing.Count -eq 0) 'every switch has a name, a description, a title, a help text and a cost line'
$modNames = @($real.modules | ForEach-Object { $_.id }) + @($real.modules | ForEach-Object { $_.provider.Split('.')[-1] })
$helpText = ($words.window.switches.PSObject.Properties | ForEach-Object { $_.Value.title,$_.Value.text,$_.Value.cost,$_.Value.desc }) -join ' '
$leak = @($modNames | Where-Object { $_.Length -gt 4 -and $helpText -cmatch [regex]::Escape($_) })
Assert-Case ($leak.Count -eq 0) 'no help text names a module id, class or JAR'
Assert-Case ($words.window.subtitle -ceq '4K backgrounds, interface, world and battle mods by qmqz. All optional, all off until you switch them on.') 'the subtitle covers the world and battle mods'
Assert-Case ($words.window.switches.battle_screen.name -ceq 'Battle screen effects and movies' -and $words.window.switches.field_effects.name -ceq 'Field effects and props') 'the merged and renamed switches carry their approved names'
Assert-Case ($words.window.switches.seraphim_arenas.text -match 'six battle places' -and $words.window.switches.battle_boss.text -match 'No visible change was seen for the bosses' -and $words.window.switches.battle_boss.text -match 'Only Dart') 'the arena text says which battles were tested and the boss text promises no visible improvement'
$readme = [IO.File]::ReadAllText((Join-Path (Split-Path (Split-Path (Split-Path $PSScriptRoot))) 'README.md'))
$urls = @($words.links | ForEach-Object { $_.url })
Assert-Case ($words.links[0].id -ceq 'official' -and $words.links[1].id -ceq 'googleDrive' -and $words.links[2].id -ceq 'oneDrive' -and @($urls | Where-Object { $_ -notmatch '^https://(drive\.google\.com|1drv\.ms)/' }).Count -eq 0 -and $readme.Contains($urls[1]) -and $readme.Contains($urls[2])) 'the window links are the approved ones, official first, then Google Drive and OneDrive, as in the README'
$starts = [regex]::Matches($windowText,'Start-Process[^\r\n]*')
Assert-Case ($starts.Count -eq 2 -and @($starts | Where-Object { $_.Value -match '\(\[string\]\$s\.Tag\)|-FilePath \$setupPage' }).Count -eq 2) 'the window only opens a link address or the setup page it ships'
Assert-Case ($windowText -notmatch 'Invoke-WebRequest|WebClient|Invoke-RestMethod|Test-Connection') 'the window makes no network call'
$cast = [IO.File]::ReadAllText((Join-Path $tool 'Cast-Drawing.xaml'))
Assert-Case ($cast -notmatch '<TextBlock|<Image|FontFamily|Source=' -and $cast.Length -lt 80000) 'the cast drawing is plain vector shapes, with no text and no picture files'
$configuratorText = [IO.File]::ReadAllText((Join-Path $tool 'Scenery-Configurator.ps1'))
Assert-Case ($configuratorText -match 'Scenery-Window\.ps1' -and $configuratorText -match "LOD_HD_CLASSIC_WINDOW" -and $configuratorText -match '\[switch\]\$Classic' -and $configuratorText -match "'fallback'") 'the classic window is still shipped and is opened by -Classic, LOD_HD_CLASSIC_WINDOW=1 or any problem with the new one'
Write-Output 'ALL PASS'
