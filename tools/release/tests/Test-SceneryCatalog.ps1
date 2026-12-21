#requires -Version 5.1
param([Parameter(Mandatory)][string]$Scratch,[Parameter(Mandatory)][string]$JavaHome)
$ErrorActionPreference = 'Stop'
. (Join-Path (Split-Path $PSScriptRoot) 'Scenery-Configuration.ps1')
if (Test-Path -LiteralPath $Scratch) { throw 'Choose an unused test directory.' }
$state = Join-Path $Scratch 'state'
$pack = Join-Path $Scratch ('pack with spaces ' + [char]0x8cc7 + [char]0x683c)
$mods = Join-Path $pack 'mods'
$classes = Join-Path $Scratch 'classes'
foreach ($dir in $state,$mods,$classes,(Join-Path $state 'mods')) { [void][IO.Directory]::CreateDirectory($dir) }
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
$annotation = Join-Path $Scratch 'Mod.java'
$provider = Join-Path $Scratch 'SelesVillage.java'
[IO.File]::WriteAllText($annotation,'package org.legendofdragoon.modloader; @java.lang.annotation.Retention(java.lang.annotation.RetentionPolicy.RUNTIME) public @interface Mod { String id(); }')
[IO.File]::WriteAllText($provider,'package seraphim.seles; @org.legendofdragoon.modloader.Mod(id="seles_village") public class SelesVillage { static { if (true) { throw new Error("must never load"); } } }')
& "$JavaHome/bin/javac.exe" -proc:none -d $classes $annotation $provider
if ($LASTEXITCODE) { throw 'Fixture compilation failed.' }
$jar = Join-Path $mods 'replacement.jar'
$asciiJar = Join-Path $Scratch 'fixture.jar'
& "$JavaHome/bin/jar.exe" cf $asciiJar -C $classes seraphim
if ($LASTEXITCODE) { throw 'Fixture packaging failed.' }
[IO.File]::Move($asciiJar,$jar)
$entries = @(Get-SceneryInventory $pack $state $JavaHome)
$selection = @($entries | Where-Object status -eq 'Experimental')
Assert-Case ($entries.Count -eq 10 -and $selection.Count -eq 1 -and $selection[0].id -ceq 'seles_village') 'annotation read without initialization'
Assert-Rejected { Save-SceneryProfile $state $pack $selection @() } 'Consent required'
Save-SceneryProfile $state $pack $selection @($selection[0].sha256)
Save-SceneryProfile $state $pack $selection @()
$profile = Read-SceneryJson (Join-Path $state 'scenery.json')
$renamed = Join-Path $mods 'new name.jar'
[IO.File]::Move($jar,$renamed)
function Resolve-Test { Get-ScenerySelection $profile $pack $state $JavaHome }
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
& "$JavaHome/bin/jar.exe" uf $asciiJar -C $classes extra.txt
if ($LASTEXITCODE) { throw 'Fixture update failed.' }
[IO.File]::Move($asciiJar,$renamed)
Assert-Rejected { Resolve-Test } 'changed'
$profile.modules[0].sha256 = (Get-FileHash $renamed).Hash.ToLowerInvariant()
Assert-Rejected { Resolve-Test } 'Consent required'
$profile.modules[0].id = 'unknown'
Assert-Rejected { Resolve-Test } 'Unsupported'
