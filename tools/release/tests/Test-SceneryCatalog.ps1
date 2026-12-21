#requires -Version 5.1
param(
  [Parameter(Mandatory)][string]$Scratch,
  [Parameter(Mandatory)][string]$JavaHome,
  [string]$InspectorClasspath = '',
  [string]$BuildJavaHome = ''
)
$ErrorActionPreference = 'Stop'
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
Assert-Case ($entries.Count -eq 10 -and $selection.Count -eq 1 -and $selection[0].id -ceq 'seles_village') 'annotation read without initialization'
# Verify the 'Verified' status name (renamed from 'Seed') and pinned read locks.
$fixtureSeed = Read-SceneryJson (Join-Path (Split-Path $PSScriptRoot) 'scenery-seed.json')
foreach ($m in $fixtureSeed.modules) { if ($m.id -ceq 'seles_village') { $m.sha256 = $selection[0].sha256 } }
$fixtureSeedPath = Join-Path $Scratch 'fixture-seed.json'
Write-SceneryJson $fixtureSeedPath $fixtureSeed
# Run the shipping WinForms handlers without a modal window or changing the clipboard.
$configurator = Join-Path (Split-Path $PSScriptRoot) 'Scenery-Configurator.ps1'
$source = [IO.File]::ReadAllText($configurator)
$end = $source.IndexOf('try { [void]$form.ShowDialog()')
if ($end -lt 0) { throw 'Missing configurator entry point' }
$source = $source.Substring(0,$end).Replace('$PSScriptRoot',("'" + (Split-Path $PSScriptRoot).Replace("'","''") + "'"))
$source = $source.Replace('Get-SceneryInventory $candidate $State $JavaHome','Get-SceneryInventory $candidate $State $JavaHome $null $null $InspectorClasspath $fixtureSeedPath')
& {
  . ([scriptblock]::Create($source)) -State $state -JavaHome $JavaHome
  try {
    if ($folder.ReadOnly -or !$folder.ShortcutsEnabled) { throw 'Paste disabled' }
    $folder.SelectedText = '"' + $pack + '"'
    Show-Inventory
    Assert-Case ($save.Enabled -and $summary.Text -match '0 selected' -and $folder.Text -ceq $pack) 'pasted pack scanned with zero selection'
    $verifiedBox = @($boxes | Where-Object Enabled)[0]
    $verifiedBox.Checked = $true
    Assert-Case ($ui.dirty -and $summary.Text -match '1 of 10') 'checkbox updates rescan warning state and summary'
    $folder.Text = "$pack\.."
    Assert-Case (!$save.Enabled -and !$verifiedBox.Enabled) 'path edits invalidate pending Save'
    $pickerSource = (Get-Command Select-PackFolder).ScriptBlock.Ast.Find({
      param($n) $n -is [Management.Automation.Language.StringConstantExpressionAst] -and $n.Value.StartsWith('using System;')
    },$true)
    Add-Type -TypeDefinition $pickerSource.Value
    Assert-Case ($null -ne ('SceneryFolderPicker' -as [type])) 'Explorer picker compiles on Windows PowerShell'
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
