#requires -Version 5.1
param(
  [Parameter(Mandatory)][string]$Scratch,
  [Parameter(Mandatory)][string]$JavaHome,
  [string]$InspectorClasspath = '',
  [string]$BuildJavaHome = ''
)
$ErrorActionPreference = 'Stop'
$env:LOD_HD_CLASSIC_WINDOW = '1'   # these tests drive the classic window
if (!$BuildJavaHome) { $BuildJavaHome = $JavaHome }
. (Join-Path (Split-Path $PSScriptRoot) 'Scenery-Configuration.ps1')
if (Test-Path -LiteralPath $Scratch) { throw 'Choose an unused test directory.' }
$state = Join-Path $Scratch 'state'
$pack = Join-Path $Scratch ('pack with spaces ' + [char]0x8cc7 + [char]0x683c)
$mods = Join-Path $pack 'mods'
$classes = Join-Path $Scratch 'classes'
foreach ($dir in $state,$mods,$classes,(Join-Path $state 'mods')) { [void][IO.Directory]::CreateDirectory($dir) }
if (!$InspectorClasspath) {
  $inspSrc = Join-Path (Split-Path (Split-Path (Split-Path $PSScriptRoot))) 'src\main\java\legend\game\release\SceneryInspect.java'
  $InspectorClasspath = Join-Path $Scratch 'inspector-classes'
  [void][IO.Directory]::CreateDirectory($InspectorClasspath)
  & "$BuildJavaHome/bin/javac.exe" -proc:none -d $InspectorClasspath $inspSrc
  if ($LASTEXITCODE) { throw 'SceneryInspect compilation failed.' }
}
function Assert-Case($Value,$Name) {
  if (!$Value) { throw "Failed: $Name" }
  Write-Output "PASS $Name"
}
function Assert-Rejected([scriptblock]$Action,[string]$Pattern) {
  try { $null = & $Action } catch {
    if ($_.Exception.Message -notmatch $Pattern) { throw }
    Write-Output "PASS rejection $Pattern"
    return
  }
  throw "Expected rejection: $Pattern"
}
Assert-Case ((Resolve-SceneryPackInput (' "' + $pack + '" ')) -ceq (Resolve-SceneryPackInput $pack)) 'quoted Explorer paste and typed path agree'
Assert-Rejected { Resolve-SceneryPackInput "$pack\mods\.." } 'traversal'
Assert-Rejected { Resolve-SceneryPackInput '\\server\pack' } 'local path'
Assert-Rejected { Resolve-SceneryPackInput $mods } 'parent folder'
$junction = Join-Path $Scratch 'linked pack'
$null = New-Item -ItemType Junction -Path $junction -Target $pack
Assert-Rejected { Resolve-SceneryPackInput $junction } 'Linked scenery path'
Assert-Case ((Get-ScenerySummary 0) -match '0 selected.*turn backgrounds off') 'zero selection explains Off'
Assert-Case ((Get-ScenerySummary 10) -match '10 of 10') 'all selections counted'
Assert-Case ((Get-ScenerySummary 0 2 10 8 0 0) -match '0 of 10 backgrounds and 2 of 8 interface extras') 'extras counted apart from backgrounds'
Assert-Case ((Get-ScenerySummary 10 8 10 8 0 0) -match '10 of 10 backgrounds and 8 of 8 interface extras') 'all eighteen counted'
Assert-Case ((Get-ScenerySummary 0 0 10 8 0 8) -match 'interface extras and field and battle effects') 'zero selection names effects when the catalog has any'
Assert-Case ((Get-ScenerySummary 0 0 10 8 0 0) -notmatch 'effects') 'zero selection leaves effects out when the catalog has none'
Assert-Case ((Get-ScenerySummary 3 2 10 8 1 8) -match '3 of 10 backgrounds, 2 of 8 interface extras and 1 of 8 field and battle effects') 'effects counted when the catalog has any'
# The catalog is validated for real, not by a fixed count.
$realSeedPath = Join-Path (Split-Path $PSScriptRoot) 'scenery-seed.json'
$realSeed = Read-SceneryJson $realSeedPath
Assert-SceneryCatalog $realSeed
Assert-Case ($realSeed.revision -eq 2 -and $realSeed.modules.Count -eq 45) 'shipping catalog is revision 2 with forty-five entries (nineteen earlier ones, eleven world map and field mods and fifteen battle, screen and movie mods)'
Assert-Case (@($realSeed.modules | Where-Object category -ceq 'interface' | ForEach-Object { $_.id } | Sort-Object) -join ',' -ceq 'battle_hud_hd,battle_text,hd_dialogue,hd_markers,hd_menus,legacy_ui,save_point_fx,title_background_4k') 'the eight extras are the interface entries'
# The fifteen battle, screen and movie mods: three more boxes, all optional, nothing from the five excluded mods and not MorphFX.
$battleSet = @($realSeed.modules | Where-Object { $_.category -ceq 'battle' -and $_.id -cne 'seraphim_arenas' })
Assert-Case ($battleSet.Count -eq 15 -and @($battleSet | Where-Object { !$_.optional -or !$_.PSObject.Properties['box'] }).Count -eq 0) 'fifteen battle effect mods, each optional and in a box'
Assert-Case ((@($battleSet | Where-Object box -ceq 'battle_spells' | ForEach-Object { $_.id }) -join ',') -ceq 'magic_fx,trail_fx,bitmap_fx,particle_alpha,particle_fx,ray_fx,arc_light,spell_light,transform_fx') 'spell box members in the planned load order'
Assert-Case ((@($battleSet | Where-Object box -ceq 'battle_boss' | ForEach-Object { $_.id }) -join ',') -ceq 'boss_fx,summon_fx') 'boss box members in the planned order'
Assert-Case ((@($battleSet | Where-Object box -ceq 'battle_screen' | ForEach-Object { $_.id }) -join ',') -ceq 'screen_fx,transition_fx,addition_fx,iki_cinema') 'screen box members in the planned order'
Assert-Case ((@($battleSet | Where-Object { $_.PSObject.Properties['together'] } | ForEach-Object { $_.id + ':' + $_.together }) -join ',') -ceq 'magic_fx:spell_materials,trail_fx:spell_materials,bitmap_fx:spell_materials') 'MagicFX, TrailFX and BitmapFX are one together set'
Assert-Case (@($realSeed.modules | Where-Object { $_.id -cin 'morph_fx','battle_actors' -or $_.provider -cmatch 'Morph|BattleActors' }).Count -eq 0) 'MorphFX and BattleActors stay out of the catalog'
Assert-Case (@($realSeed.modules | Where-Object { $_.PSObject.Properties['box'] } | ForEach-Object { $_.box } | Sort-Object -Unique | Where-Object { $_ -cnotin @($realSeed.boxes | ForEach-Object { $_.id }) }).Count -eq 0) 'every box named by a module is defined'
function New-MutatedCatalog([scriptblock]$Change) {
  $copy = [IO.File]::ReadAllText($realSeedPath) | ConvertFrom-Json
  & $Change $copy
  return $copy
}
$catalogRejections = [ordered]@{
  'old revision'        = { param($c) $c.revision = 1 }
  'duplicate ID'        = { param($c) $c.modules[1].id = $c.modules[0].id }
  'unknown category'    = { param($c) $c.modules[0].category = 'party' }
  'missing category'    = { param($c) $c.modules[0].PSObject.Properties.Remove('category') }
  'short SHA-256'       = { param($c) $c.modules[0].sha256 = 'abc' }
  'upper-case SHA-256'  = { param($c) $c.modules[0].sha256 = ('A' * 64) }
  'bad entry class'     = { param($c) $c.modules[0].provider = 'no spaces allowed' }
  'invalid ID'          = { param($c) $c.modules[0].id = 'Bad-ID' }
  'empty module list'   = { param($c) $c.modules = @() }
}
foreach ($name in $catalogRejections.Keys) {
  $bad = New-MutatedCatalog $catalogRejections[$name]
  Assert-Rejected { Assert-SceneryCatalog $bad } 'Unexpected scenery seed catalog'
}
foreach ($excluded in 'party_field','seles_dart_model','seles_dart','battle_actors','combat_contact') {
  $bad = New-MutatedCatalog ([scriptblock]::Create('param($c) $c.modules[0].id = ''' + $excluded + ''''))
  Assert-Rejected { Assert-SceneryCatalog $bad } 'is not a supported mod'
}
foreach ($class in 'seraphim.party.PartyField','seraphim.dart.GlobalDart','seraphim.seles.character.SelesDart','seraphim.actors.BattleActors','seraphim.contact.CombatContact') {
  $bad = New-MutatedCatalog ([scriptblock]::Create('param($c) $c.modules[0].provider = ''' + $class + ''''))
  Assert-Rejected { Assert-SceneryCatalog $bad } 'is not a supported mod'
}
# preset is worked out from the backgrounds, and any extra makes it custom.
$bgIds = @($realSeed.modules | Where-Object category -ceq 'background')
$generalIds = @($bgIds | Where-Object group -ceq 'General')
$extraEntries = @($realSeed.modules | Where-Object category -ceq 'interface')
Assert-Case ((Get-SceneryPreset @() $realSeed.modules) -ceq 'off') 'preset off'
Assert-Case ((Get-SceneryPreset $generalIds $realSeed.modules) -ceq 'essentials') 'preset essentials'
Assert-Case ((Get-SceneryPreset $bgIds $realSeed.modules) -ceq 'complete') 'preset complete'
Assert-Case ((Get-SceneryPreset @($bgIds[0]) $realSeed.modules) -ceq 'custom') 'preset custom for a few backgrounds'
Assert-Case ((Get-SceneryPreset $extraEntries $realSeed.modules) -ceq 'custom') 'extras only is custom'
Assert-Case ((Get-SceneryPreset @($generalIds + $extraEntries[0]) $realSeed.modules) -ceq 'custom') 'general plus an extra is custom'
Assert-Case ((Get-SceneryPreset @($bgIds + $extraEntries) $realSeed.modules) -ceq 'custom') 'all eighteen is custom'
Assert-Case (Confirm-SceneryRescan $false { throw 'clean rescan prompted' }) 'clean rescan'
Assert-Case (!(Confirm-SceneryRescan $true { param($message)
  if ($message -notmatch 'discard your unsaved selections') { throw 'Missing rescan warning' }
  return $false
})) 'declining rescan preserves selections'
Assert-Case (Confirm-SceneryRescan $true { $true }) 'explicit discard allows rescan'
$annotation = Join-Path $Scratch 'Mod.java'
$provider = Join-Path $Scratch 'SelesVillage.java'
[IO.File]::WriteAllText($annotation,'package org.legendofdragoon.modloader; @java.lang.annotation.Retention(java.lang.annotation.RetentionPolicy.RUNTIME) public @interface Mod { String id(); }')
[IO.File]::WriteAllText($provider,'package seraphim.seles; @org.legendofdragoon.modloader.Mod(id="seles_village") public class SelesVillage { static { if (true) { throw new Error("must never load"); } } }')
& "$BuildJavaHome/bin/javac.exe" -proc:none -d $classes $annotation $provider
if ($LASTEXITCODE) { throw 'Fixture compilation failed.' }
$jar = Join-Path $mods 'replacement.jar'
$asciiJar = Join-Path $Scratch 'fixture.jar'
& "$BuildJavaHome/bin/jar.exe" cf $asciiJar -C $classes seraphim
if ($LASTEXITCODE) { throw 'Fixture packaging failed.' }
[IO.File]::Move($asciiJar,$jar)
$entries = @(Get-SceneryInventory $pack $state $JavaHome $null $null $InspectorClasspath)
$selection = @($entries | Where-Object status -eq 'Experimental')
Assert-Case ($entries.Count -eq 45 -and $selection.Count -eq 1 -and $selection[0].id -ceq 'seles_village') 'annotation read without initialization'
Assert-Case (@($entries | Where-Object category -ceq 'background').Count -eq 10 -and @($entries | Where-Object category -ceq 'interface').Count -eq 8 -and @($entries | Where-Object category -ceq 'battle').Count -eq 16 -and @($entries | Where-Object category -ceq 'field').Count -eq 11) 'inventory reports ten backgrounds, eight interface extras, sixteen battle modules (the arenas and fifteen effect mods) and eleven field and world map modules'
# Two interface extras as real fixture jars, so the window's buttons can act on verified extras.
$extraClasses = Join-Path $Scratch 'extra-classes'
[void][IO.Directory]::CreateDirectory($extraClasses)
$extraSources = @($annotation)
$extraFixtures = @(@('hd_markers','seraphim.markers.Markers'),@('battle_hud_hd','seraphim.hud.BattleHudHD'),@('hd_menus','seraphim.hdmenus.HDMenus'),@('battle_text','seraphim.battletext.BattleText'),@('hd_dialogue','seraphim.dialogue.HDDialogue'),@('legacy_ui','seraphim.legacyui.LegacyUI'))
foreach ($fixture in $extraFixtures) {
  $parts = $fixture[1].Split('.')
  $src = Join-Path $Scratch ($parts[-1] + '.java')
  [IO.File]::WriteAllText($src,('package ' + ($parts[0..($parts.Count-2)] -join '.') + '; @org.legendofdragoon.modloader.Mod(id="' + $fixture[0] + '") public class ' + $parts[-1] + ' { static { if (true) { throw new Error("must never load"); } } }'))
  $extraSources += $src
}
& "$BuildJavaHome/bin/javac.exe" -proc:none -d $extraClasses $extraSources
if ($LASTEXITCODE) { throw 'Extra fixture compilation failed.' }
$extraSha = @{}
foreach ($fixture in $extraFixtures) {
  # The pack path has non-ASCII characters, which the jar tool cannot take: package, then move.
  $extraJar = Join-Path $mods ($fixture[0] + '.jar')
  $asciiExtra = Join-Path $Scratch ($fixture[0] + '.jar')
  & "$BuildJavaHome/bin/jar.exe" cf $asciiExtra -C $extraClasses ($fixture[1].Replace('.','/') + '.class')
  if ($LASTEXITCODE) { throw 'Extra fixture packaging failed.' }
  [IO.File]::Move($asciiExtra,$extraJar)
  $extraSha[$fixture[0]] = (Get-FileHash -LiteralPath $extraJar -Algorithm SHA256).Hash.ToLowerInvariant()
}
# Verify the 'Verified' status name (renamed from 'Seed') and pinned read locks.
$fixtureSeed = Read-SceneryJson (Join-Path (Split-Path $PSScriptRoot) 'scenery-seed.json')
# The two-column window tests below describe a catalog without a field or battle entry; the real catalog (with the arena entry) has its own window test.
$fixtureSeed.modules = @($fixtureSeed.modules | Where-Object { $_.category -cin 'background','interface' })
$fixtureSeed.PSObject.Properties.Remove('boxes')
foreach ($m in $fixtureSeed.modules) {
  if ($m.id -ceq 'seles_village') { $m.sha256 = $selection[0].sha256 }
  if ($extraSha.ContainsKey($m.id)) { $m.sha256 = $extraSha[$m.id] }
}
$fixtureSeedPath = Join-Path $Scratch 'fixture-seed.json'
Write-SceneryJson $fixtureSeedPath $fixtureSeed
# Run the shipping WinForms handlers without a modal window or changing the clipboard.
$configurator = Join-Path (Split-Path $PSScriptRoot) 'Scenery-Configurator.ps1'
$source = [IO.File]::ReadAllText($configurator)
$end = $source.IndexOf('try { [void]$form.ShowDialog()')
if ($end -lt 0) { throw 'Missing configurator entry point' }
$source = $source.Substring(0,$end).Replace('$PSScriptRoot',("'" + (Split-Path $PSScriptRoot).Replace("'","''") + "'"))
$source = $source.Replace('Get-SceneryInventory $candidate $State $JavaHome','Get-SceneryInventory $candidate $State $JavaHome $null $null $InspectorClasspath $fixtureSeedPath')
$narrowDir = Join-Path $Scratch 'narrow-catalog'
[void][IO.Directory]::CreateDirectory($narrowDir)
Write-SceneryJson (Join-Path $narrowDir 'scenery-seed.json') $fixtureSeed
$narrowSource = $source.Replace("Join-Path '$((Split-Path $PSScriptRoot).Replace("'","''"))' 'scenery-seed.json'","Join-Path '$($narrowDir.Replace("'","''"))' 'scenery-seed.json'")
if ($narrowSource -ceq $source) { throw 'Narrow catalog substitution failed' }
& {
  . ([scriptblock]::Create($narrowSource)) -State $state -JavaHome $JavaHome
  try {
    if ($folder.ReadOnly -or !$folder.ShortcutsEnabled) { throw 'Paste disabled' }
    $folder.SelectedText = '"' + $pack + '"'
    Show-Inventory
    Assert-Case ($save.Enabled -and $summary.Text -match '0 selected' -and $folder.Text -ceq $pack) 'pasted pack scanned with zero selection'
    Assert-Case ($boxes.Count -eq 18 -and $extraBoxes.Count -eq 8 -and $effectBoxes.Count -eq 0 -and $form.ClientSize.Width -eq 714) 'window builds eighteen boxes from the catalog, two columns while no effect exists'
    Assert-Case (@($boxes | Where-Object { $kind[$_.Name] -ceq 'background' }).Count -eq 10) 'ten boxes are backgrounds'
    $marker = @($boxes | Where-Object Name -ceq 'hd_markers')[0]
    Assert-Case ($marker.Enabled -and $marker.Text -ceq 'Player and location markers  (Verified)' -and $marker.Left -gt 300) 'extra shows its plain name in the right-hand group'
    Assert-Case (!(@($boxes | Where-Object Name -ceq 'title_background_4k')[0].Enabled)) 'missing extra cannot be selected'
    $dialogueBox = @($boxes | Where-Object Name -ceq 'hd_dialogue')[0]
    $chapterBox = @($boxes | Where-Object Name -ceq 'legacy_ui')[0]
    Assert-Case ($dialogueBox.Text -ceq 'HD text and dialogue boxes  (Verified)' -and $chapterBox.Text -ceq 'Chapter titles, Game Over, credits  (Verified)' -and $dialogueBox.Left -gt 300 -and $chapterBox.Left -gt 300) 'HD text and chapter extras carry their plain names in the extras column'
    Assert-Case ($extras.Top -lt 232 -and $extras.Bottom -le 232 -and ($extraBoxes | Measure-Object -Property Top -Minimum).Minimum -ge 232) 'All verified extras sits on the header row, above the boxes'
    function Invoke-Click($Button) { $Button.GetType().GetMethod('OnClick',[Reflection.BindingFlags]'NonPublic,Instance').Invoke($Button,@([EventArgs]::Empty)) | Out-Null }
    Invoke-Click $all
    Assert-Case (@($extraBoxes | Where-Object Checked).Count -eq 0) 'All verified backgrounds leaves extras alone'
    Invoke-Click $extras
    $checkedExtras = @($extraBoxes | Where-Object Checked | ForEach-Object { $_.Name })
    Assert-Case ($checkedExtras.Count -eq 6 -and 'hd_markers' -in $checkedExtras -and 'battle_hud_hd' -in $checkedExtras -and 'hd_menus' -in $checkedExtras -and 'battle_text' -in $checkedExtras -and 'hd_dialogue' -in $checkedExtras -and 'legacy_ui' -in $checkedExtras) 'All verified extras selects only verified extras, text and chapter extras included'
    Assert-Case ($summary.Text -match '6 of 8 interface extras') 'summary counts extras separately'
    Invoke-Click $general
    Assert-Case (@($extraBoxes | Where-Object Checked).Count -eq 6) 'General backgrounds only leaves extras alone'
    Invoke-Click $off
    Assert-Case (@($boxes | Where-Object Checked).Count -eq 0 -and $summary.Text -match '0 selected') 'Off clears backgrounds and extras'
    # 60 FPS (Experimental) beside the pack boxes: off by default, independent in both directions, saved with or without a pack module.
    $script:cards = 0; $script:messages = 0
    function Show-ThanksCard([bool]$AfterSave) { $script:cards++ }
    function Show-SavedMessage { $script:messages++ }
    Assert-Case ($fps.Text -ceq '60 FPS (Experimental)' -and !$fps.Checked) '60 FPS box is off by default'
    Assert-Case ($fps.Left -ge 368 -and $fps.Top -ge ($extraBoxes | Measure-Object -Property Bottom -Maximum).Maximum -and ($fps.Bottom -lt $summary.Top)) '60 FPS box sits under the extras and above the summary'
    # The window grows by one row for each extra beyond five; nothing overlaps, nothing is cut off, and it still fits a 1366x768 screen at 100%.
    $note = @($form.Controls | Where-Object { $_ -is [Windows.Forms.Label] -and $_.Text -like 'Smoother HD battles only*' })[0]
    $column = @($extraBoxes + $extras + $fps + $note | Sort-Object Top)
    $stacked = $true
    for ($i = 1; $i -lt $column.Count; $i++) { if ($column[$i].Top -lt $column[$i-1].Bottom) { $stacked = $false } }
    Assert-Case ($stacked -and $extras.Bottom -le ($extraBoxes | Measure-Object -Property Top -Minimum).Minimum -and $fps.Top -ge ($extraBoxes | Measure-Object -Property Bottom -Maximum).Maximum -and $note.Top -ge $fps.Bottom -and $note.Bottom -lt $summary.Top) 'extras, 60 FPS and its note stack without overlap, the button on the header row'
    $cut = @($form.Controls | Where-Object { $_.Bottom -gt $form.ClientSize.Height -or $_.Right -gt $form.ClientSize.Width })
    Assert-Case ($cut.Count -eq 0 -and $form.ClientSize.Height -eq 680 -and $form.Height -lt 720 -and $save.Bottom -lt $form.ClientSize.Height) 'every control sits inside the window and the window stays under 720 px high'
    $fps.Checked = $true
    Invoke-Click $off
    Assert-Case ($fps.Checked) 'turning every pack box off leaves 60 FPS on'
    $marker.Checked = $true
    $fps.Checked = $false
    Assert-Case ($marker.Checked) 'turning 60 FPS off leaves the pack boxes alone'
    $fps.Checked = $true
    Invoke-Click $save
    $withPack = Read-SceneryJson (Join-Path $state 'scenery.json')
    Assert-Case ($withPack.smoothBattles -eq $true -and $withPack.enabled -and @($withPack.modules).Count -eq 1 -and $script:cards -eq 1 -and $script:messages -eq 0) 'save with a pack module and 60 FPS shows the card'
    $marker.Checked = $false
    Invoke-Click $save
    $noModule = Read-SceneryJson (Join-Path $state 'scenery.json')
    Assert-Case ($noModule.smoothBattles -eq $true -and !$noModule.enabled -and @($noModule.modules).Count -eq 0 -and $script:cards -eq 1 -and $script:messages -eq 1) 'save without a pack module shows the plain message and keeps 60 FPS'
    Assert-Case ($updateCheck.Checked -and $updateCheck.Text -ceq 'Tell me about new versions' -and $noModule.updateCheck -eq $true -and $updateCheck.Bottom -lt $form.ClientSize.Height -and $updateCheck.Right -lt $cancel.Left) 'the new-version box is on by default, saved as updateCheck, and fits the bottom row'
    $updateCheck.Checked = $false
    $cardsBefore = $script:cards; $messagesBefore = $script:messages
    Invoke-Click $save
    $script:cards = $cardsBefore; $script:messages = $messagesBefore
    $notTold = Read-SceneryJson (Join-Path $state 'scenery.json')
    Assert-Case ($notTold.updateCheck -eq $false -and $notTold.smoothBattles -eq $true -and !(Get-UpdateCheck $notTold) -and (Get-UpdateCheck $withPack) -and (Get-UpdateCheck ('{"schemaVersion":2}' | ConvertFrom-Json))) 'unticking the new-version box saves updateCheck false and nothing else changes; older settings count as on'
    $updateCheck.Checked = $true
    $marker.Checked = $true
    $beforePending = (Get-FileHash -LiteralPath (Join-Path $state 'scenery.json') -Algorithm SHA256).Hash
    $folder.Text = "$pack\.."
    Assert-Case (!$save.Enabled) 'a ticked pack box still needs the folder checked before Save'
    Invoke-Click $save
    Assert-Case ((Get-FileHash -LiteralPath (Join-Path $state 'scenery.json') -Algorithm SHA256).Hash -ceq $beforePending -and $script:cards -eq 1 -and $script:messages -eq 1 -and $status.Text -match 'traversal|Check the folder again') 'an unchecked folder with a ticked pack box refuses to save, exactly as before'
    $marker.Checked = $false
    # Changed test (0.2 review): this line used to expect Save to stay on after a typed, unchecked folder with nothing ticked, which let Save wipe the saved mods
    # without a question. A non-empty folder that was changed and not checked now keeps Save off; an emptied box can still be saved (after the question).
    Assert-Case (!$save.Enabled -and $ui.root -ceq '') 'a typed, unchecked folder keeps Save off even with nothing ticked and forgets the checked folder'
    $folder.Text = ''
    Assert-Case ($save.Enabled) 'an emptied folder box can be saved (the existing question comes first)'
    $folder.Text = "$pack\.."
    Assert-Case (!$save.Enabled -and $status.Text -match 'Press Enter or Rescan' -and $summary.Text -match 'Press Enter or Rescan') 'typing a folder again turns Save off again and says to press Enter or Rescan'
    $folder.Text = $pack
    $ui.dirty = $false
    Show-Inventory
    $verifiedBox = @($boxes | Where-Object Enabled)[0]
    $verifiedBox.Checked = $true
    Assert-Case ($ui.dirty -and $summary.Text -match '1 of 10 backgrounds') 'checkbox updates rescan warning state and summary'
    $folder.Text = "$pack\.."
    Assert-Case (!$save.Enabled -and !$verifiedBox.Enabled) 'path edits invalidate pending Save'
    Assert-Case ($form.Text -ceq 'LOD HD Player  |  HD Backgrounds and Extras') 'window title names backgrounds and extras'
    $pickerSource = (Get-Command Select-SceneryPackFolder).ScriptBlock.Ast.Find({
      param($n) $n -is [Management.Automation.Language.StringConstantExpressionAst] -and $n.Value.StartsWith('using System;')
    },$true)
    Add-Type -TypeDefinition $pickerSource.Value
    Assert-Case ($null -ne ('SceneryFolderPicker' -as [type])) 'Explorer picker compiles on Windows PowerShell'
  } finally { $form.Dispose() }
}
# The shipping catalog itself: its one battle entry opens the third column, in a window that still fits a 1366x768 screen
# together with the new-version box on the bottom row. The pack fixture has no arena JAR, so the entry reads Missing and cannot be ticked.
$realSource = $source.Replace('$InspectorClasspath $fixtureSeedPath','$InspectorClasspath $realSeedPath')
if ($realSource -ceq $source) { throw 'Real catalog substitution failed' }
$realState = Join-Path $Scratch 'real-window-state'
[void][IO.Directory]::CreateDirectory($realState)
& {
  . ([scriptblock]::Create($realSource)) -State $realState -JavaHome $JavaHome
  try {
    $folder.Text = $pack
    Show-Inventory
    $arenaBox = @($boxes | Where-Object Name -ceq 'seraphim_arenas')[0]
    Assert-Case ($boxes.Count -eq 45 -and $effectBoxes.Count -eq 27 -and $extraBoxes.Count -eq 8 -and $arenaBox -and $boxControls.Count -eq 5) 'the shipping catalog builds forty-five members, five visible box controls (the world map and the field boxes are merged) and the battle arenas'
    Assert-Case ($form.ClientSize.Width -eq 1040 -and $form.ClientSize.Height -eq 680 -and $form.Height -lt 720) 'the shipping window is three columns, 1,040 px wide and under 720 px high (fits 768)'
    Assert-Case ($arenaBox.Left -ge 726 -and $arenaBox.Text -ceq 'Battle arenas (HD ground and sky)  (Missing)' -and !$arenaBox.Enabled) 'battle arenas sits in the third column, plainly named, and a missing module cannot be ticked'
    # Backup download links: the official link stays first, both backups are the ones in the README, credited to qmqz; they only open the browser.
    $backupLabel = @($form.Controls | Where-Object Name -ceq 'backup_links')[0]
    $readme = [IO.File]::ReadAllText((Join-Path (Split-Path (Split-Path (Split-Path $PSScriptRoot))) 'README.md'))
    $linkUrls = @($backupLabel.Links | ForEach-Object { [string]$_.LinkData })
    $selfPattern = [regex]::Escape('Start-Process ([string]$e.Link.LinkData)')
    Assert-Case ($backupLabel -and $backupLabel.Text -match 'approved by qmqz' -and $linkUrls.Count -eq 2 -and $official.Top -lt $backupLabel.Top -and $official.Left -eq $backupLabel.Left) 'two backup links sit under the official link and are credited to qmqz'
    Assert-Case ($linkUrls[0] -ceq $packLinks.googleDrive -and $linkUrls[1] -ceq $packLinks.oneDrive -and $readme.Contains($packLinks.googleDrive) -and $readme.Contains($packLinks.oneDrive) -and $readme.Contains('drive.google.com/drive/folders/1CxU0UhbBCANn4AnsIKWYmYQwGX2cTgZl')) 'the backup links are exactly the approved links from the README, Google Drive then OneDrive'
    Assert-Case (@($packLinks.Values | Where-Object { $_ -notmatch '^https://(drive\.google\.com|1drv\.ms)/' }).Count -eq 0 -and $packLinks.Keys[0] -ceq 'official') 'the official link is listed first and every link is on the approved hosts'
    $configuratorText = [IO.File]::ReadAllText((Join-Path (Split-Path $PSScriptRoot) 'Scenery-Configurator.ps1'))
    Assert-Case (([regex]::Matches($configuratorText,'Start-Process')).Count -eq 2 -and $configuratorText -match $selfPattern) 'link clicks only open the browser (two Start-Process calls, both with a link address)'

    $cut = @($form.Controls | Where-Object { $_.Bottom -gt $form.ClientSize.Height -or $_.Right -gt $form.ClientSize.Width -or $_.Left -lt 0 })
    Assert-Case ($cut.Count -eq 0 -and $updateCheck.Bottom -lt $form.ClientSize.Height -and $updateCheck.Right -lt $cancel.Left) 'with the third column every control, the new-version box included, stays inside the window'
    $overlap = @($form.Controls | Where-Object { $_ -ne $updateCheck -and $_.Bounds.IntersectsWith($updateCheck.Bounds) })
    Assert-Case ($overlap.Count -eq 0) 'the new-version box overlaps no other control'
    Assert-Case ($effects -and $effects.Right -le $form.ClientSize.Width -and $summary.Text -match 'field and battle effects') 'the battle entry brings its header button and the summary counts it'
  } finally { $form.Dispose() }
}
# Third column: a fixture catalog (the real one plus one battle and seven field entries, labelled fixtures) builds the wide window the later pack steps need.
$wideDir = Join-Path $Scratch 'wide-catalog'
[void][IO.Directory]::CreateDirectory($wideDir)
$wideSeed = Read-SceneryJson $realSeedPath
$wideSeed.modules = @($wideSeed.modules | Where-Object { $_.category -cin 'background','interface' })
$wideSeed.PSObject.Properties.Remove('boxes')
$wideExtra = @(@('arena_fixture','battle'),@('shadows_fixture','field'),@('water_fixture','field'),@('lava_fixture','field'),@('flow_fixture','field'),@('atmosphere_fixture','field'),@('weather_fixture','field'),@('props_fixture','field'))
foreach ($item in $wideExtra) {
  $wideSeed.modules += [pscustomobject]@{id=$item[0];provider=('fixture.' + $item[0].Replace('_fixture','') + '.Module');group='Fixture';category=$item[1];sha256=('0' * 64)}
}
Assert-SceneryCatalog $wideSeed
Write-SceneryJson (Join-Path $wideDir 'scenery-seed.json') $wideSeed
$toolsDir = (Split-Path $PSScriptRoot).Replace("'","''")
$wideSource = $source.Replace("Join-Path '$toolsDir' 'scenery-seed.json'","Join-Path '$($wideDir.Replace("'","''"))' 'scenery-seed.json'")
if ($wideSource -ceq $source) { throw 'Wide catalog substitution failed' }
$wideState = Join-Path $Scratch 'wide-state'
[void][IO.Directory]::CreateDirectory($wideState)
& {
  . ([scriptblock]::Create($wideSource)) -State $wideState -JavaHome $JavaHome
  try {
    Assert-Case ($boxes.Count -eq 26 -and $extraBoxes.Count -eq 8 -and $effectBoxes.Count -eq 8) 'wide window builds three columns from the catalog'
    Assert-Case ($form.ClientSize.Width -eq 1040 -and $form.ClientSize.Height -eq 680 -and $form.Height -lt 720) 'wide window is 1,040 px wide and no taller than the narrow one'
    $cut = @($form.Controls | Where-Object { $_.Bottom -gt $form.ClientSize.Height -or $_.Right -gt $form.ClientSize.Width -or $_.Left -lt 0 })
    Assert-Case ($cut.Count -eq 0 -and $save.Right -le $form.ClientSize.Width -and $save.Bottom -lt $form.ClientSize.Height) 'every control of the wide window sits inside it'
    $columns = @($boxes | Group-Object { $_.Left })
    Assert-Case ($columns.Count -eq 3 -and @($effectBoxes | Where-Object { $_.Left -lt 726 }).Count -eq 0 -and @($extraBoxes | Where-Object { $_.Right -gt 726 }).Count -eq 0) 'boxes fall into exactly three non-overlapping columns'
    $stack = @($effectBoxes | Sort-Object Top)
    $ok = $true
    for ($i = 1; $i -lt $stack.Count; $i++) { if ($stack[$i].Top -lt $stack[$i-1].Bottom) { $ok = $false } }
    Assert-Case ($ok -and $effects -and $effects.Top -lt 232 -and $effects.Right -le $form.ClientSize.Width -and $effects.Left -gt 726 -and $stack[-1].Bottom -lt $summary.Top) 'effects stack in column 3 under a header-row button, above the summary'
    $wideNote = @($form.Controls | Where-Object { $_ -is [Windows.Forms.Label] -and $_.Text -like 'Smoother HD battles only*' })[0]
    function Test-Stacked($Items) { $sorted = @($Items | Sort-Object Top); for ($i = 1; $i -lt $sorted.Count; $i++) { if ($sorted[$i].Top -lt $sorted[$i-1].Bottom) { return $false } }; return $true }
    $columnTwo = @($extraBoxes + $extras + $fps + $wideNote)
    Assert-Case ($wideNote -and (Test-Stacked $columnTwo) -and $extras.Top -lt 232 -and $fps.Top -ge ($extraBoxes | Measure-Object -Property Bottom -Maximum).Maximum -and $wideNote.Top -ge $fps.Bottom -and $wideNote.Bottom -lt $summary.Top) 'column 2 stacks extras, 60 FPS and its note without overlap in the wide window too'
    $probe = New-Object Windows.Forms.CheckBox; $probe.SetBounds($fps.Left, $fps.Top, $fps.Width, $fps.Height)
    Assert-Case (!(Test-Stacked @($columnTwo + $probe))) 'the overlap check fails when a control overlaps another (self-test)'
    $probe.Dispose()
    function Invoke-WideClick($Button) { $Button.GetType().GetMethod('OnClick',[Reflection.BindingFlags]'NonPublic,Instance').Invoke($Button,@([EventArgs]::Empty)) | Out-Null }
    foreach ($box in $boxes) { $box.Tag = [pscustomobject]@{status='Verified';group='Fixture'}; $box.Enabled = $true }
    Invoke-WideClick $effects
    Assert-Case (@($effectBoxes | Where-Object Checked).Count -eq 8 -and @($extraBoxes | Where-Object Checked).Count -eq 0 -and @($boxes | Where-Object { $kind[$_.Name] -ceq 'background' -and $_.Checked }).Count -eq 0) 'All verified effects selects only column 3'
    Assert-Case ($summary.Text -match '0 of 10 backgrounds, 0 of 8 interface extras and 8 of 8 field and battle effects') 'wide summary counts the three kinds apart'
    Invoke-WideClick $off
    Assert-Case (@($boxes | Where-Object Checked).Count -eq 0) 'Off clears the third column too'
  } finally { $form.Dispose() }
}
$locks = [Collections.Generic.List[IO.FileStream]]::new()
try {
  $verified = @(Get-SceneryInventory $pack $state $JavaHome @('seles_village') $locks $InspectorClasspath $fixtureSeedPath)
  Assert-Case ($verified.Count -eq 1 -and $verified[0].status -ceq 'Verified' -and $locks.Count -eq 1) 'verified status and pinned lock'
} finally {
  foreach ($h in $locks) { $h.Dispose() }
}
Assert-Rejected { Save-SceneryProfile $state $pack $selection @() } 'Consent required'
Save-SceneryProfile $state $pack $selection @($selection[0].sha256)
Save-SceneryProfile $state $pack $selection @()
$profile = Read-SceneryJson (Join-Path $state 'scenery.json')
$renamed = Join-Path $mods 'new name.jar'
[IO.File]::Move($jar,$renamed)
function Resolve-Test { Get-ScenerySelection $profile $pack $state $JavaHome $null $InspectorClasspath }
Assert-Case ((Resolve-Test).modules[0].file -ceq 'mods\new name.jar') 'rename and remembered fingerprint'
$profile.modules += $profile.modules
Assert-Rejected { Resolve-Test } 'duplicate'
$profile = Read-SceneryJson (Join-Path $state 'scenery.json')
[IO.File]::Copy($renamed,$jar)
Assert-Rejected { Resolve-Test } 'conflicting'
[IO.File]::Move($jar,(Join-Path $state 'mods/ordinary.jar'))
Assert-Rejected { Resolve-Test } 'conflicting'
[IO.File]::Move((Join-Path $state 'mods/ordinary.jar'),(Join-Path $Scratch 'outside.jar'))
[IO.File]::WriteAllText((Join-Path $classes 'extra.txt'),'changed')
[IO.File]::Move($renamed,$asciiJar)
& "$BuildJavaHome/bin/jar.exe" uf $asciiJar -C $classes extra.txt
if ($LASTEXITCODE) { throw 'Fixture update failed.' }
[IO.File]::Move($asciiJar,$renamed)
Assert-Rejected { Resolve-Test } 'changed'
$profile.modules[0].sha256 = (Get-FileHash $renamed).Hash.ToLowerInvariant()
Assert-Rejected { Resolve-Test } 'Consent required'
$profile.modules[0].id = 'unknown'
Assert-Rejected { Resolve-Test } 'Unsupported'
# Verify hashing works in Windows PowerShell 5.1 even when a PowerShell 7 Utility manifest shadows Get-FileHash.
$shadowModules = Join-Path $Scratch 'shadow-psmodules'
$shadowUtility = Join-Path $shadowModules 'Microsoft.PowerShell.Utility'
[void][IO.Directory]::CreateDirectory($shadowUtility)
@'
@{
  GUID = '1DA87E53-152B-403E-98DC-74D7B4D63D59'
  ModuleVersion = '7.0.0.0'
  CompatiblePSEditions = @('Core')
  PowerShellVersion = '3.0'
  CmdletsToExport = @('ConvertFrom-Json', 'Get-FileHash', 'Add-Member', 'Get-Member', 'Select-Object', 'Sort-Object', 'Write-Output', 'Write-Host', 'Format-List', 'Out-String', 'Select-String', 'ConvertTo-Json')
  FunctionsToExport = @()
  AliasesToExport = @()
  NestedModules = @('Microsoft.PowerShell.Commands.Utility.dll')
}
'@ | Set-Content -LiteralPath (Join-Path $shadowUtility 'Microsoft.PowerShell.Utility.psd1') -Encoding UTF8
$shaObj = [Security.Cryptography.SHA256]::Create()
try {
  $stream = [IO.File]::OpenRead($renamed)
  try { $expectedSha = [BitConverter]::ToString($shaObj.ComputeHash($stream)).Replace('-', '').ToLowerInvariant() }
  finally { $stream.Dispose() }
} finally { $shaObj.Dispose() }
$seedNoMod = Read-SceneryJson $fixtureSeedPath
foreach ($m in $seedNoMod.modules) { if ($m.id -ceq 'seles_village') { $m.sha256 = $expectedSha } }
$seedNoModPath = Join-Path $Scratch 'fixture-seed-nomod.json'
Write-SceneryJson $seedNoModPath $seedNoMod
$helperFile = Join-Path (Split-Path $PSScriptRoot) 'Scenery-Configuration.ps1'
$probeScript = Join-Path $Scratch 'probe-no-psmodulepath.ps1'
@'
param([string]$Helper,[string]$Pack,[string]$State,[string]$JavaHome,[string]$InspectorCp,[string]$SeedPath,[string]$ExpectedSha)
$ErrorActionPreference = 'Stop'
if (Get-Command Get-FileHash -ErrorAction SilentlyContinue) { throw 'Expected Get-FileHash to be unavailable under shadowed PSModulePath' }
. $Helper
$unlocked = @(Get-SceneryInventory $Pack $State $JavaHome @('seles_village') $null $InspectorCp $SeedPath)
if ($unlocked.Count -ne 1 -or $unlocked[0].status -cne 'Verified' -or $unlocked[0].sha256 -cne $ExpectedSha) {
  throw "Unlocked inventory failed: $($unlocked | ConvertTo-Json -Compress)"
}
$locks = [Collections.Generic.List[IO.FileStream]]::new()
try {
  $locked = @(Get-SceneryInventory $Pack $State $JavaHome @('seles_village') $locks $InspectorCp $SeedPath)
  if ($locked.Count -ne 1 -or $locked[0].status -cne 'Verified' -or $locked[0].sha256 -cne $ExpectedSha -or $locks.Count -ne 1) {
    throw "Locked inventory failed: count=$($locks.Count) $($locked | ConvertTo-Json -Compress)"
  }
} finally {
  foreach ($h in $locks) { $h.Dispose() }
}
if (Get-Command Get-FileHash -ErrorAction SilentlyContinue) { throw 'Expected Get-FileHash to remain unavailable after scenery inventory' }
'@ | Set-Content -LiteralPath $probeScript -Encoding UTF8
$oldModPath = $env:PSModulePath
$ps51Exe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
try {
  $env:PSModulePath = "$shadowModules;$oldModPath"
  $probeOut = & $ps51Exe -NoProfile -ExecutionPolicy Bypass -File $probeScript $helperFile $pack $state $JavaHome $InspectorClasspath $seedNoModPath $expectedSha 2>&1
  if ($LASTEXITCODE -ne 0) { throw "Shadowed PSModulePath probe failed (exit $LASTEXITCODE): $($probeOut -join [Environment]::NewLine)" }
} finally {
  $env:PSModulePath = $oldModPath
}
Write-Output 'PASS hashing without Get-FileHash (shadowed PSModulePath)'

# Extras only: saving selects no texture folder, and the profile resolves to exactly those extras.
$extraState = Join-Path $Scratch 'extra-state'
[void][IO.Directory]::CreateDirectory((Join-Path $extraState 'mods'))
$extraRows = @(Get-SceneryInventory $pack $state $JavaHome @('hd_markers','battle_hud_hd','hd_menus','battle_text','hd_dialogue','legacy_ui') $null $InspectorClasspath $fixtureSeedPath)
Assert-Case ($extraRows.Count -eq 6 -and @($extraRows | Where-Object status -cne 'Verified').Count -eq 0 -and @($extraRows | Where-Object category -cne 'interface').Count -eq 0) 'fixture extras verify against the catalog'
Save-SceneryProfile $extraState $pack $extraRows @() (Get-SceneryPreset $extraRows $realSeed.modules)
$extraProfile = Read-SceneryJson (Join-Path $extraState 'scenery.json')
Assert-Case ($extraProfile.schemaVersion -eq 2 -and $extraProfile.enabled -and $extraProfile.preset -ceq 'custom' -and !$extraProfile.PSObject.Properties['disc1'] -and !$extraProfile.PSObject.Properties['later'] -and $extraProfile.modules.Count -eq 6) 'extras-only profile keeps schema 2 and no texture folders'
$extraPlan = Get-ScenerySelection $extraProfile $pack $extraState $JavaHome $null $InspectorClasspath $fixtureSeedPath
Assert-Case ($extraPlan.modules.Count -eq 6 -and !$extraPlan.PSObject.Properties['disc1'] -and !$extraPlan.PSObject.Properties['later']) 'extras-only profile resolves without backgrounds'
Write-Output 'PASS extras-only profile round trip'
