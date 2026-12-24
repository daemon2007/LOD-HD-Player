#requires -Version 5.1
# Boxes: one window control for several modules. Catalog flags (box, optional, together), the optional skip by name, 'together' sets,
# consent per module, unchanged behaviour for entries without the flags, the profile format, and the exclusion list.
# Uses small fixture JARs, never the real pack. Windows PowerShell 5.1.
param(
  [Parameter(Mandatory)][string]$Scratch,
  [Parameter(Mandatory)][string]$JavaHome
)
$ErrorActionPreference = 'Stop'
. (Join-Path (Split-Path $PSScriptRoot) 'Scenery-Configuration.ps1')
if (Test-Path -LiteralPath $Scratch) { throw 'Choose an unused test directory.' }
function Assert-Case($Value,$Name) { if (!$Value) { throw "Failed: $Name" }; Write-Output "PASS $Name" }
function Assert-Rejected([scriptblock]$Action,[string]$Pattern) {
  try { $null = & $Action } catch {
    if ($_.Exception.Message -notmatch $Pattern) { throw }
    Write-Output "PASS rejection $Pattern"
    return
  }
  throw "Expected rejection: $Pattern"
}
$pack = Join-Path $Scratch 'pack'
$mods = Join-Path $pack 'mods'
$state = Join-Path $Scratch 'state'
$insp = Join-Path $Scratch 'insp'
foreach ($dir in $mods,$state,$insp,(Join-Path $state 'mods')) { [void][IO.Directory]::CreateDirectory($dir) }
& "$JavaHome/bin/javac.exe" -proc:none -d $insp (Join-Path (Split-Path (Split-Path (Split-Path $PSScriptRoot))) 'src\main\java\legend\game\release\SceneryInspect.java')
if ($LASTEXITCODE) { throw 'SceneryInspect compilation failed.' }

# Fixture JARs: id -> provider class. Four box members, one plain (old style) module.
$modules = [ordered]@{ box_a='fx.A'; box_b='fx.B'; box_c='fx.C'; solo='fx.Solo'; plain='fx.Plain' }
$classes = Join-Path $Scratch 'classes'
[void][IO.Directory]::CreateDirectory($classes)
$ann = Join-Path $Scratch 'Mod.java'
[IO.File]::WriteAllText($ann,'package org.legendofdragoon.modloader; @java.lang.annotation.Retention(java.lang.annotation.RetentionPolicy.RUNTIME) public @interface Mod { String id(); }')
$sources = @($ann)
foreach ($id in $modules.Keys) {
  $simple = $modules[$id].Split('.')[1]
  $file = Join-Path $Scratch "$simple.java"
  [IO.File]::WriteAllText($file,"package fx; @org.legendofdragoon.modloader.Mod(id=`"$id`") public class $simple { static { if (true) { throw new Error(`"must never load`"); } } }")
  $sources += $file
}
& "$JavaHome/bin/javac.exe" -proc:none -d $classes @sources
if ($LASTEXITCODE) { throw 'Fixture compilation failed.' }
function New-FixtureJar([string]$Id,[string]$Marker = '') {
  $simple = $modules[$Id].Split('.')[1]
  $jar = Join-Path $mods "$simple.jar"
  if (Test-Path -LiteralPath $jar) { Remove-Item -LiteralPath $jar -Force }
  $work = Join-Path $Scratch "jar-$simple"
  if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }
  [void][IO.Directory]::CreateDirectory("$work\fx")
  Copy-Item (Join-Path $classes "fx\$simple.class") "$work\fx\"
  if ($Marker) { [IO.File]::WriteAllText("$work\marker.txt",$Marker) }
  & "$JavaHome/bin/jar.exe" cf $jar -C $work .
  if ($LASTEXITCODE) { throw 'Fixture packaging failed.' }
  $jar
}
$hashes = @{}
foreach ($id in $modules.Keys) { $jar = New-FixtureJar $id; $hashes[$id] = (Get-FileHash -LiteralPath $jar -Algorithm SHA256).Hash.ToLowerInvariant() }
# A rebuilt JAR has new timestamps and so a new hash: keep the originals to put back.
$orig = Join-Path $Scratch 'orig'
[void][IO.Directory]::CreateDirectory($orig)
Copy-Item (Join-Path $mods '*.jar') $orig
function Restore-Jar([string]$Id) { $leaf = $modules[$Id].Split('.')[1] + '.jar'; Copy-Item (Join-Path $orig $leaf) (Join-Path $mods $leaf) -Force }

function New-Entry([string]$Id,[hashtable]$Extra = @{}) {
  $entry = [ordered]@{ id=$Id; provider=$modules[$Id]; group='Field'; category='field'; sha256=$hashes[$Id] }
  foreach ($key in $Extra.Keys) { $entry[$key] = $Extra[$key] }
  [pscustomobject]$entry
}
$seed = [pscustomobject]@{
  revision = 2
  boxes = @([pscustomobject]@{id='trio';label='Trio of effects'}, [pscustomobject]@{id='lone';label='Lone effect';inAll=$false})
  modules = @(
    (New-Entry 'plain'),
    (New-Entry 'box_a' @{name='Alpha';box='trio';optional=$true;together='pair'}),
    (New-Entry 'box_b' @{name='Beta';box='trio';optional=$true;together='pair'}),
    (New-Entry 'box_c' @{name='Gamma';box='trio';optional=$true}),
    (New-Entry 'solo' @{name='Solo';box='lone';optional=$true})
  )
}
$seedPath = Join-Path $Scratch 'seed.json'
Write-SceneryJson $seedPath $seed
Assert-SceneryCatalog (Read-SceneryJson $seedPath)
Write-Output 'PASS a catalog with boxes, optional and together flags is accepted'
function Copy-Seed([scriptblock]$Change) { $copy = [IO.File]::ReadAllText($seedPath) | ConvertFrom-Json; & $Change $copy; $copy }

# --- catalog rules ---
$bad = [ordered]@{
  'unknown box'                 = { param($c) $c.modules[1].box = 'nowhere' }
  'box on a background'         = { param($c) $c.modules[0] | Add-Member box 'trio'; $c.modules[0].category = 'background' }
  'optional that is not a bool' = { param($c) $c.modules[1].optional = 'yes' }
  'together without optional'   = { param($c) $c.modules[1].PSObject.Properties.Remove('optional') }
  'together without a box'      = { param($c) $c.modules[0] | Add-Member together 'x' -Force; $c.modules[0] | Add-Member optional $true -Force }
  'together across two boxes'   = { param($c) $c.modules[4] | Add-Member together 'pair' }
  'box with no module'          = { param($c) $c.boxes += [pscustomobject]@{id='empty';label='Empty'} }
  'duplicate box'               = { param($c) $c.boxes += [pscustomobject]@{id='trio';label='Again'} }
  'bad box label'               = { param($c) $c.boxes[0].label = '' }
  'bad inAll'                   = { param($c) $c.boxes[1].inAll = 'no' }
  'bad name'                    = { param($c) $c.modules[1].name = 'a;b' }
}
foreach ($name in $bad.Keys) {
  $copy = Copy-Seed $bad[$name]
  Assert-Rejected { Assert-SceneryCatalog $copy } 'Unexpected scenery seed catalog'
}
# --- the excluded mods can never be added to the catalog ---
foreach ($pair in @('party_field|seraphim.party.PartyField','seles_dart_model|seraphim.dart.GlobalDart','seles_dart|seraphim.seles.character.SelesDart','battle_actors|seraphim.actors.BattleActors',
    'combat_contact|seraphim.contact.CombatContact','morph_fx|seraphim.morphs.MorphFX','dart_cart|seraphim.expansion.dartcart.DartCart','menu_details|seraphim.menudetails.MenuDetails',
    'seles_residents|seraphim.seles.residents.Residents','donau_residents|seraphim.donau.residents.Residents','fletz_residents|seraphim.fletz.residents.Residents',
    'disc1_npcs|seraphim.disc1.npcs.Disc1Npcs','later_npcs|seraphim.later.npcs.LaterNpcs')) {
  $id,$provider = $pair.Split('|')
  $byId = Copy-Seed { param($c) $c.modules += [pscustomobject]@{id=$id;provider='fx.Other';group='Field';category='field';sha256=('a'*64)} }
  $byProvider = Copy-Seed { param($c) $c.modules += [pscustomobject]@{id='other_one';provider=$provider;group='Field';category='field';sha256=('a'*64)} }
  Assert-Rejected { Assert-SceneryCatalog $byId } 'not a supported mod'
  Assert-Rejected { Assert-SceneryCatalog $byProvider } 'not a supported mod'
}

# --- selection ---
function New-Profile([string[]]$Ids) {
  $list = foreach ($id in $Ids) {
    $simple = $modules[$id].Split('.')[1]
    [pscustomobject]@{ id=$id; file="mods\$simple.jar"; sha256=$hashes[$id]; enabled=$true }
  }
  [pscustomobject]@{ schemaVersion=2; enabled=$true; packRoot=$pack; preset='custom'; smoothBattles=$false; modules=@($list) }
}
function Get-Plan([string[]]$Ids,$Locks = $null) { Get-ScenerySelection (New-Profile $Ids) $pack $state $JavaHome $Locks $insp $seedPath }
$all = 'plain','box_a','box_b','box_c','solo'
$plan = Get-Plan $all
Assert-Case (@($plan.modules).Count -eq 5 -and !@($plan.skipped).Count) 'every module present and verified: all five load, nothing skipped'
Assert-Case ((@($plan.modules | ForEach-Object { $_.id }) -join ',') -ceq ($all -join ',')) 'the profile order is kept'

# a profile saved without any box (the old kind) loads as before
$old = Get-Plan @('plain')
Assert-Case (@($old.modules).Count -eq 1 -and !@($old.skipped).Count) 'a profile that names no box member loads as before'

# missing optional member: skipped by name; its 'together' partner goes with it; the other members and the plain module still load
Move-Item (Join-Path $mods 'B.jar') (Join-Path $Scratch 'B.jar.away')
$plan = Get-Plan $all
$ids = @($plan.modules | ForEach-Object { $_.id })
Assert-Case ($ids -ceq @('plain','box_c','solo') -or ($ids -join ',') -ceq 'plain,box_c,solo') 'a missing optional member and its together partner are left out; the rest load'
$reasons = @($plan.skipped | ForEach-Object { "$($_.name):$($_.reason)" })
Assert-Case ($reasons.Count -eq 2 -and ($reasons -join '|') -match 'Beta:file not found' -and ($reasons -join '|') -match 'Alpha:switched off with the rest of its set \(Alpha, Beta\)') 'each skipped module is named with its reason'
$messages = @(Get-ScenerySkippedMessages $plan.skipped)
Assert-Case ($messages.Count -eq 2 -and ($messages -join '|') -match 'Beta skipped: file not found\. Open HD Backgrounds and press Rescan\.') 'the skipped message names the module and says what to do'
Move-Item (Join-Path $Scratch 'B.jar.away') (Join-Path $mods 'B.jar')

# changed optional member (same id and provider, different file): the profile still names the old fingerprint, so it is skipped and never loaded
New-FixtureJar 'box_c' 'changed' | Out-Null
$plan = Get-Plan $all
Assert-Case (!(@($plan.modules | ForEach-Object { $_.id }) -contains 'box_c') -and @($plan.skipped).Count -eq 1 -and $plan.skipped[0].reason -ceq 'file changed') 'a changed optional file is skipped and not in the module list'
Assert-Case (@($plan.modules).Count -eq 4) 'the others still load when a member that is not in a together set is skipped'
# a profile that names the changed file's fingerprint but has no approval: skipped as "not approved"
$changedRow = @(Get-SceneryInventory $pack $state $JavaHome @('box_c') $null $insp $seedPath)[0]
Assert-Case ($changedRow.status -ceq 'Experimental') 'a changed file is Experimental'
$profile = New-Profile $all
$profile.modules[3].sha256 = $changedRow.sha256
$plan = Get-ScenerySelection $profile $pack $state $JavaHome $null $insp $seedPath
Assert-Case (!(@($plan.modules | ForEach-Object { $_.id }) -contains 'box_c') -and $plan.skipped[0].reason -ceq 'not approved') 'a changed optional file without approval is skipped as not approved'
# approval is per JAR: a receipt for that exact file lets it load; the receipt names that module only
Save-SceneryProfile $state $pack @($changedRow) @($changedRow.sha256)
Assert-Case ((Test-Path (Join-Path $state 'scenery-trust\box_c.json')) -and !(Test-Path (Join-Path $state 'scenery-trust\box_a.json'))) 'the receipt is written for that module only'
$profileNow = Read-SceneryJson (Join-Path $state 'scenery.json')
Assert-Case ((@($profileNow.PSObject.Properties.Name | Sort-Object) -join ',') -ceq 'enabled,modules,packRoot,preset,schemaVersion,smoothBattles,updateCheck' -and
  (@($profileNow.modules[0].PSObject.Properties.Name | Sort-Object) -join ',') -ceq 'enabled,file,id,sha256') 'the saved profile format has no new keys'
$plan = Get-ScenerySelection $profile $pack $state $JavaHome $null $insp $seedPath
Assert-Case (@($plan.modules).Count -eq 5 -and !@($plan.skipped).Count) 'with a receipt for that exact file the module loads'
New-FixtureJar 'box_c' 'changed again' | Out-Null
$again = @(Get-SceneryInventory $pack $state $JavaHome @('box_c') $null $insp $seedPath)[0]
$profile.modules[3].sha256 = $again.sha256
$plan = Get-ScenerySelection $profile $pack $state $JavaHome $null $insp $seedPath
Assert-Case (!(@($plan.modules | ForEach-Object { $_.id }) -contains 'box_c') -and $plan.skipped[0].reason -ceq 'not approved') 'a later change to the file needs new approval'
Restore-Jar 'box_c'
$plan = Get-Plan $all
Assert-Case (@($plan.modules).Count -eq 5) 'the original file loads again'

# hashes must match the profile: a profile that names another fingerprint skips the optional module
$profile = New-Profile $all
$profile.modules[3].sha256 = ('0' * 64)
$plan = Get-ScenerySelection $profile $pack $state $JavaHome $null $insp $seedPath
Assert-Case (!(@($plan.modules | ForEach-Object { $_.id }) -contains 'box_c') -and $plan.skipped[0].reason -ceq 'file changed') 'a saved fingerprint that no longer matches skips the optional module'

# a together set missing from the profile (only one member on): the set is skipped as a whole
$plan = Get-Plan @('plain','box_a')
Assert-Case (@($plan.modules).Count -eq 1 -and $plan.skipped[0].id -ceq 'box_a') 'half of a together set in the profile is not loaded'

# an old-style (not optional) module that changed or is missing still stops the whole profile, exactly as before
New-FixtureJar 'plain' 'changed' | Out-Null
Assert-Rejected { Get-Plan $all } 'Missing, conflicting or changed scenery provider: plain'
Remove-Item (Join-Path $mods 'Plain.jar') -Force
Assert-Rejected { Get-Plan $all } 'Missing, conflicting or changed scenery provider: plain'
Restore-Jar 'plain'
Assert-Case (@((Get-Plan $all).modules).Count -eq 5) 'the plain module loads again'

# the files of loaded modules are held; a skipped one is never opened for the game
$locks = [Collections.Generic.List[IO.FileStream]]::new()
try {
  $plan = Get-Plan $all $locks
  Assert-Case ($locks.Count -eq 5) 'one held file per loaded module'
} finally { foreach ($h in $locks) { $h.Dispose() } }

# an unknown id in the profile still fails (as today), and so does a duplicate
$unknown = New-Profile $all
$unknown.modules += [pscustomobject]@{ id='nothing_here'; file='mods\Nope.jar'; sha256=('1' * 64); enabled=$true }
Assert-Rejected { Get-ScenerySelection $unknown $pack $state $JavaHome $null $insp $seedPath } 'Unsupported scenery provider'
$dup = New-Profile $all
$dup.modules += $dup.modules[1]
Assert-Rejected { Get-ScenerySelection $dup $pack $state $JavaHome $null $insp $seedPath } 'duplicate scenery entry'

# a profile with the box members saved by the window round-trips
$rows = @(Get-SceneryInventory $pack $state $JavaHome $null $null $insp $seedPath)
Assert-Case ($rows.Count -eq 5 -and @($rows | Where-Object { $_.PSObject.Properties['box'] }).Count -eq 4 -and ($rows | Where-Object id -ceq 'box_a').together -ceq 'pair') 'the inventory carries box, optional and together'
Save-SceneryProfile $state $pack $rows @()
Assert-Case (@((Get-ScenerySelection (Read-SceneryJson (Join-Path $state 'scenery.json')) $pack $state $JavaHome $null $insp $seedPath).modules).Count -eq 5) 'a saved box profile loads again'
Write-Output 'ALL PASS'
