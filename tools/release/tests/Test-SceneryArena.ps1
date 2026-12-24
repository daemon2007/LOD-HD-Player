#requires -Version 5.1
# The battle arena picture folder: full check on rescan and Save, names/sizes/links/locks at launch, consent, catalog validation.
# Uses a two-picture fixture folder and a fixture JAR, never the real pack. Windows PowerShell 5.1.
param(
  [Parameter(Mandatory)][string]$Scratch,
  [Parameter(Mandatory)][string]$JavaHome
)
$ErrorActionPreference = 'Stop'
. (Join-Path (Split-Path $PSScriptRoot) 'Scenery-Configuration.ps1')
if (Test-Path -LiteralPath $Scratch) { throw 'Choose an unused test directory.' }
function Assert-Case($Value,$Name) { if (!$Value) { if ($script:lastRows) { $script:lastRows | Format-List | Out-String | Write-Output }; throw "Failed: $Name" }; Write-Output "PASS $Name" }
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
$classes = Join-Path $Scratch 'classes'
$insp = Join-Path $Scratch 'insp'
foreach ($dir in $mods,$state,$classes,$insp,(Join-Path $state 'mods'),(Join-Path $pack 'ArenaHD\Sky'),(Join-Path $pack 'ArenaHD\Surface')) { [void][IO.Directory]::CreateDirectory($dir) }
& "$JavaHome/bin/javac.exe" -proc:none -d $insp (Join-Path (Split-Path (Split-Path (Split-Path $PSScriptRoot))) 'src\main\java\legend\game\release\SceneryInspect.java')
if ($LASTEXITCODE) { throw 'SceneryInspect compilation failed.' }
$ann = Join-Path $Scratch 'Mod.java'
$prov = Join-Path $Scratch 'ArenaHD.java'
[IO.File]::WriteAllText($ann,'package org.legendofdragoon.modloader; @java.lang.annotation.Retention(java.lang.annotation.RetentionPolicy.RUNTIME) public @interface Mod { String id(); }')
[IO.File]::WriteAllText($prov,'package seraphim.arena; @org.legendofdragoon.modloader.Mod(id="seraphim_arenas") public class ArenaHD { static { if (true) { throw new Error("must never load"); } } }')
& "$JavaHome/bin/javac.exe" -proc:none -d $classes $ann $prov
if ($LASTEXITCODE) { throw 'Fixture compilation failed.' }
$jar = Join-Path $mods 'ArenaHD-fixture.jar'
& "$JavaHome/bin/jar.exe" cf $jar -C $classes seraphim
if ($LASTEXITCODE) { throw 'Fixture packaging failed.' }
$sky = Join-Path $pack 'ArenaHD\Sky\001.png'
$surface = Join-Path $pack 'ArenaHD\Surface\001.png'
[IO.File]::WriteAllBytes($sky,[byte[]](1..40))
[IO.File]::WriteAllBytes($surface,[byte[]](50..120))
function New-Listing { foreach ($rel in 'Sky/001.png','Surface/001.png') { $f = Join-Path $pack ('ArenaHD\' + $rel.Replace('/','\')); $rel + '|' + (Get-Item -LiteralPath $f).Length + '|' + (Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash.ToLowerInvariant() } }
$seed = [pscustomobject]@{revision=2;modules=@([pscustomobject]@{
  id='seraphim_arenas';provider='seraphim.arena.ArenaHD';group='Battle';category='battle'
  sha256=(Get-FileHash -LiteralPath $jar -Algorithm SHA256).Hash.ToLowerInvariant()
  folder=[pscustomobject]@{leaf='ArenaHD';files=2;bytes=111;list=@(New-Listing)}
})}
$seedPath = Join-Path $Scratch 'seed.json'
Write-SceneryJson $seedPath $seed
Assert-SceneryCatalog (Read-SceneryJson $seedPath)

function Get-Rows([string]$Mode,$Locks = $null,[scriptblock]$Progress = $null) {
  @(Get-SceneryInventory $pack $state $JavaHome @('seraphim_arenas') $Locks $insp $seedPath -FolderCheck $Mode -Progress $Progress)
}

# --- catalog validation of the folder block (the real catalog is validated by Test-SceneryCatalog) ---
function New-BadSeed([scriptblock]$Change) { $copy = [IO.File]::ReadAllText($seedPath) | ConvertFrom-Json; & $Change $copy; $copy }
$badBlocks = [ordered]@{
  'no leaf'          = { param($c) $c.modules[0].folder.leaf = '' }
  'leaf with a path' = { param($c) $c.modules[0].folder.leaf = '..\x' }
  'count mismatch'   = { param($c) $c.modules[0].folder.files = 5 }
  'bad list line'    = { param($c) $c.modules[0].folder.list[0] = 'Sky/001.png|40|zz' }
  'path traversal'   = { param($c) $c.modules[0].folder.list[0] = ('../Sky.png|40|' + ('a' * 64)) }
  'duplicate file'   = { param($c) $c.modules[0].folder.list[1] = $c.modules[0].folder.list[0] }
}
foreach ($name in $badBlocks.Keys) {
  $bad = New-BadSeed $badBlocks[$name]
  Assert-Rejected { Assert-SceneryCatalog $bad } 'folder'
}

# --- rescan (Full): everything hashed ---
$ticks = [Collections.Generic.List[string]]::new()
$rows = @(Get-Rows 'Full' $null { param($done,$total) $ticks.Add("$done/$total") })
$script:lastRows = $rows
Assert-Case ($rows.Count -eq 1 -and $rows[0].status -ceq 'Verified' -and $rows[0].folderContent -and $rows[0].folderListing) 'matching folder is Verified on rescan'
Assert-Case ($ticks.Count -eq 2 -and $ticks[-1] -ceq '2/2') 'rescan reports progress for every file'
Assert-Case ((Get-Rows 'Names')[0].status -ceq 'Verified') 'matching folder is Verified at launch'

# --- a changed picture, same size: caught on rescan, not at launch ---
$original = [IO.File]::ReadAllBytes($sky)
[IO.File]::WriteAllBytes($sky,[byte[]](41..80))
$full = (Get-Rows 'Full')[0]
Assert-Case ($full.status -ceq 'Experimental' -and $full.folderChanged) 'a same-size changed picture is caught on rescan'
Assert-Case ((Get-Rows 'Names')[0].status -ceq 'Verified') 'the launch check does not catch a same-size change (documented limit)'
# consent for the changed folder: needed on Save, and bound to that exact content
Assert-Rejected { Save-SceneryProfile $state $pack @($full) @() } 'Consent required'
Save-SceneryProfile $state $pack @($full) @($full.sha256)
$profile = Read-SceneryJson (Join-Path $state 'scenery.json')
Assert-Case ($profile.arena -ceq 'ArenaHD' -and @($profile.modules).Count -eq 1 -and $profile.modules[0].id -ceq 'seraphim_arenas') 'Save writes the arena folder beside its module'
Assert-Case ((Test-SceneryConsent $state (Get-Rows 'Full')[0])) 'the same changed folder is approved again after the consent'
[IO.File]::WriteAllBytes($sky,[byte[]](81..120))
Assert-Case (!(Test-SceneryConsent $state (Get-Rows 'Full')[0])) 'a different change to the folder needs new consent'
[IO.File]::WriteAllBytes($sky,$original)
$back = (Get-Rows 'Full')[0]
Assert-Case ($back.status -ceq 'Verified') 'putting the original picture back makes it Verified again'

# --- file set changes: caught in both checks ---
$extra = Join-Path $pack 'ArenaHD\Sky\002.png'
[IO.File]::WriteAllBytes($extra,[byte[]](7,7))
Assert-Case ((Get-Rows 'Full')[0].folderChanged -and (Get-Rows 'Names')[0].status -ceq 'Experimental') 'an extra picture is caught by both checks'
[IO.File]::Delete($extra)
$other = Join-Path $pack 'ArenaHD\Sky\notes.txt'
[IO.File]::WriteAllText($other,'x')
Assert-Case ((Get-Rows 'Names')[0].status -ceq 'Experimental') 'an extra file of any kind is caught'
[IO.File]::Delete($other)
$extraDir = Join-Path $pack 'ArenaHD\Other'
[void][IO.Directory]::CreateDirectory($extraDir)
Assert-Case ((Get-Rows 'Names')[0].status -ceq 'Experimental') 'an extra folder is caught'
[IO.Directory]::Delete($extraDir)
$moved = Join-Path $Scratch 'moved.png'
[IO.File]::Move($surface,$moved)
Assert-Case ((Get-Rows 'Names')[0].status -ceq 'Experimental' -and (Get-Rows 'Full')[0].folderChanged) 'a missing picture is caught by both checks'
[IO.File]::Move($moved,$surface)
[IO.File]::WriteAllBytes($surface,[byte[]](50..121))
Assert-Case ((Get-Rows 'Names')[0].status -ceq 'Experimental') 'a size change is caught at launch'
[IO.File]::WriteAllBytes($surface,[byte[]](50..120))

# --- links and a missing folder ---
$skyDir = Join-Path $pack 'ArenaHD\Sky'
$realSky = Join-Path $Scratch 'sky-elsewhere'
[IO.Directory]::Move($skyDir,$realSky)
$null = New-Item -ItemType Junction -Path $skyDir -Target $realSky
$linked = (Get-Rows 'Names')[0]
Assert-Case ($linked.status -ceq 'Conflict' -and $linked.folderError -match 'Linked scenery path') 'a linked picture folder is refused, with the reason'
[IO.Directory]::Delete($skyDir)
[IO.Directory]::Move($realSky,$skyDir)
Assert-Case ((Get-Rows 'Names')[0].status -ceq 'Verified') 'folder is Verified again after the link is removed'
[IO.Directory]::Move((Join-Path $pack 'ArenaHD'),(Join-Path $Scratch 'ArenaHD-away'))
Assert-Case ((Get-Rows 'Names')[0].status -ceq 'Incompatible') 'a missing picture folder cannot be selected'
[IO.Directory]::Move((Join-Path $Scratch 'ArenaHD-away'),(Join-Path $pack 'ArenaHD'))

# --- the pictures are held for reading while the launch holds them ---
$locks = [Collections.Generic.List[IO.FileStream]]::new()
try {
  $held = (Get-Rows 'Names' $locks)[0]
  Assert-Case ($held.status -ceq 'Verified' -and $locks.Count -eq 3) 'launch holds the JAR and both pictures'
  $blocked = $false
  try { [IO.File]::OpenWrite($sky).Dispose() } catch [IO.IOException] { $blocked = $true }
  Assert-Case $blocked 'a held picture cannot be opened for writing'
  $blocked = $false
  try { [IO.File]::Delete($surface) } catch [IO.IOException] { $blocked = $true }
  Assert-Case ($blocked -and (Test-Path -LiteralPath $surface)) 'a held picture cannot be deleted'
  [IO.File]::OpenRead($sky).Dispose()
  Assert-Case $true 'a held picture can still be read by others'
} finally { foreach ($h in $locks) { $h.Dispose() } }
$locks = [Collections.Generic.List[IO.FileStream]]::new()
try {
  $null = Get-Rows 'Full' $locks
  Assert-Case ($locks.Count -eq 3) 'the full check also holds every file'
} finally { foreach ($h in $locks) { $h.Dispose() } }
Assert-Rejected { Get-SceneryInventory $pack $state $JavaHome $null $null $insp $seedPath -FolderCheck 'Quick' } 'Unknown folder check'

# --- profile rules ---
$verified = (Get-Rows 'Full')[0]

# --- the consent window text: a changed JAR and changed pictures are both shown ---
$entry = $seed.modules[0]
$jarOnly = $verified.PSObject.Copy(); $jarOnly.status = 'Experimental'; $jarOnly.sha256 = ('f' * 64)
$picturesOnly = $verified.PSObject.Copy(); $picturesOnly.status = 'Experimental'; $picturesOnly | Add-Member folderChanged $true
$both = $picturesOnly.PSObject.Copy(); $both.sha256 = ('f' * 64)
$jarText = Get-SceneryConsentText $jarOnly $entry
$picText = Get-SceneryConsentText $picturesOnly $entry
$bothText = Get-SceneryConsentText $both $entry
Assert-Case ($jarText -match 'can run Java code with your account' -and $jarText.Contains('f' * 64) -and $jarText -notmatch 'pictures of' -and $jarText.EndsWith('Trust this exact version?')) 'a changed JAR alone shows the Java warning and its SHA-256'
Assert-Case ($picText -match 'pictures of seraphim_arenas' -and $picText -notmatch 'Java code' -and $picText.EndsWith('Trust this exact folder?')) 'changed pictures alone show the pictures text'
Assert-Case ($bothText -match 'can run Java code with your account' -and $bothText.Contains('f' * 64) -and $bothText -match 'pictures of seraphim_arenas' -and $bothText.IndexOf('Java code') -lt $bothText.IndexOf('pictures of') -and $bothText.EndsWith('Trust this exact version and folder?')) 'a changed JAR and changed pictures show both parts, the JAR first'

# --- Save reads the pictures again ---
$ticks2 = [Collections.Generic.List[string]]::new()
Assert-Case (Test-ScenerySelectionCurrent @($verified) $pack $state $JavaHome { param($done,$total) $ticks2.Add("$done/$total") } $insp $seedPath) 'Save check: nothing changed since the window was opened'
Assert-Case ($ticks2.Count -eq 2 -and $ticks2[-1] -ceq '2/2') 'Save check: every picture is read again, with progress'
$keep = [IO.File]::ReadAllBytes($sky)
[IO.File]::WriteAllBytes($sky,[byte[]](200..239))
Assert-Case (!(Test-ScenerySelectionCurrent @($verified) $pack $state $JavaHome $null $insp $seedPath)) 'Save check: a picture changed to the same size after the window opened is noticed'
[IO.File]::WriteAllBytes($sky,$keep)
Assert-Case (Test-ScenerySelectionCurrent @($verified) $pack $state $JavaHome $null $insp $seedPath) 'Save check: the restored picture passes again'
Assert-Case (Test-ScenerySelectionCurrent @() $pack $state $JavaHome $null $insp $seedPath) 'Save check: a selection without picture folders needs no reading'
Save-SceneryProfile $state $pack @($verified) @()
$profile = Read-SceneryJson (Join-Path $state 'scenery.json')
Assert-Case ($profile.arena -ceq 'ArenaHD') 'a verified folder saves without any consent'
$selected = Get-ScenerySelection $profile $pack $state $JavaHome $null $insp $seedPath
Assert-Case ($selected.arena -ceq 'ArenaHD' -and $selected.modules.Count -eq 1) 'the saved profile resolves to the arena folder and module'
Save-SceneryProfile $state $pack @() @()
$off = Read-SceneryJson (Join-Path $state 'scenery.json')
Assert-Case (!$off.PSObject.Properties['arena'] -and !$off.enabled) 'saving with the arena box off writes no arena folder'
# --- the battle shader text the arena mod patches (it copies and edits it at run time, so a change here can silently switch the HD ground off) ---
# If this fails: a battle shader file changed. Re-run the arena check (an arena launch must still log "Arena HD surface" and "Arena HD sky" and no
# "retained" line, and the ground must differ from the off picture), then update the pins below. Line endings are ignored (installs carry Windows ones).
$shaderDir = Join-Path (Split-Path (Split-Path (Split-Path $PSScriptRoot))) 'gfx\shaders'
$shaderPins = [ordered]@{
  'battle_tmd.vsh' = '6eb1d9398fc90cee9e557f765c12216248cd80c651a9f90e4432bce8a17bf397'
  'tmd.gsh'        = '96b7ba7f5dfad00947f9780feffecacf98479f81b4afe3d70329b2cd48f6ee34'
  'battle_tmd.fsh' = '23e8531f98fa898678d3059eee3ea2fe7dd719ea8bf9bbf9a54bf669981b4d03'
}
$shaderText = @{}
foreach ($name in $shaderPins.Keys) {
  $text = [IO.File]::ReadAllText((Join-Path $shaderDir $name)).Replace("`r`n","`n")
  $shaderText[$name] = $text
  Assert-Case ((Get-SceneryTextSha256 $text) -ceq $shaderPins[$name]) "battle shader $name is unchanged since the arena check (re-run the arena check and update the pin if it changed on purpose)"
}
$needed = @(
  @('battle_tmd.vsh',"void main() {"),@('battle_tmd.vsh',"  vs_out.vertUv = inUv;"),@('battle_tmd.vsh',"  gl_Position = camera * t.model * pos;"),
  @('battle_tmd.vsh',"  vs_out.viewspaceZ = gl_Position.z;"),@('tmd.gsh',"gs_out.vertUv ="),@('tmd.gsh',"smooth vec2 vertUv;"),
  @('battle_tmd.fsh',"outColour = clamp(outColour * texColour, 0.0, 1.0);"),@('battle_tmd.fsh',"if(texColour.a == 0 &&")
)
foreach ($pair in $needed) { Assert-Case ($shaderText[$pair[0]].Contains($pair[1])) "$($pair[0]) still holds the text the arena mod searches for: $($pair[1])" }
Write-Output 'ALL PASS'
