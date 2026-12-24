#requires -Version 5.1
param([string]$Case, [string]$Fixture, [string]$JavaHome = '')
$ErrorActionPreference = 'Stop'
$external = Join-Path $Fixture 'external root'
$state = Join-Path $Fixture 'state'
foreach ($folder in $external,$state) { [void][IO.Directory]::CreateDirectory($folder) }
foreach ($leaf in 'one','other','third') { [void][IO.Directory]::CreateDirectory((Join-Path $external $leaf)) }
if ($Case -eq 'disc1-only') {
  '{"disc1":"one"}' | Set-Content (Join-Path $state 'scenery.json') -Encoding UTF8
} elseif ($Case -eq 'modules-only') {
  [IO.File]::WriteAllBytes((Join-Path $external 'one/sample.jar'),[byte[]]@())
  '{"modules":[{"id":"sample","file":"one/sample.jar"}]}' | Set-Content (Join-Path $state 'scenery.json') -Encoding UTF8
} else {
  '{"disc1":"one","later":"other","arena":"third"}' | Set-Content (Join-Path $state 'scenery.json') -Encoding UTF8
}
if ($Case -in 'managed','duplicate','traversal','hash-match','hash-mismatch','hash-malformed') {
  $path = Join-Path $state 'scenery.json'
  $profile = Get-Content $path -Raw | ConvertFrom-Json
  $file = if ($Case -eq 'traversal') { '../outside.jar' } else { 'one/sample.jar' }
  $sampleBytes = [byte[]]@()
  [IO.File]::WriteAllBytes((Join-Path $external 'one/sample.jar'),$sampleBytes)
  $entry = @{id='sample';file=$file}
  if ($Case -eq 'hash-match') {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $entry.sha256 = [BitConverter]::ToString($sha.ComputeHash($sampleBytes)).Replace('-', '').ToLowerInvariant() }
    finally { $sha.Dispose() }
  } elseif ($Case -eq 'hash-mismatch') {
    $entry.sha256 = '0' * 64
  } elseif ($Case -eq 'hash-malformed') {
    $entry.sha256 = 'A' * 64
  }
  $selection = @($entry)
  if ($Case -eq 'duplicate') { $selection += $selection }
  $profile | Add-Member -MemberType NoteProperty -Name modules -Value $selection
  $profile | ConvertTo-Json -Depth 4 | Set-Content $path -Encoding UTF8
}
if ($Case -like 'profile-*') {
  $path = Join-Path $state 'scenery.json'
  $profile = @{schemaVersion=2;enabled=$true;packRoot=$external;disc1='one'}
  switch ($Case) {
    'profile-disabled' { $profile.enabled=$false; $profile.packRoot='missing' }
    'profile-version' { $profile.schemaVersion=3 }
    'profile-override' { $profile.packRoot='missing' }
    'profile-flag' { $profile.enabled='false' }
    'profile-relative' { $profile.packRoot='relative' }
  }
  $profile | ConvertTo-Json | Set-Content $path -Encoding UTF8
  if ($Case -in 'profile-native','profile-verify','profile-bad') { '[]' | Set-Content $path -Encoding UTF8 }
  if ($Case -eq 'profile-missing') { [IO.File]::Delete($path) }
}
$sceneryInspectorCp = ''
$sceneryCatalogPath = ''
$sceneryPromptHandler = $null
if ($Case -like 'v2-*') {
  $repoRoot = Split-Path (Split-Path (Split-Path $PSScriptRoot))
  $helperPath = Join-Path (Split-Path $PSScriptRoot) 'Scenery-Configuration.ps1'
  if (!(Test-Path -LiteralPath $helperPath)) { throw "Missing required Scenery-Configuration.ps1 for $Case" }
  $javaHomeDir = if ($JavaHome) { $JavaHome } elseif ($env:JAVA_HOME) { $env:JAVA_HOME } else { [IO.Path]::GetDirectoryName([IO.Path]::GetDirectoryName((Get-Command java.exe -ErrorAction Stop).Source)) }
  $inspSrc = Join-Path $repoRoot 'src\main\java\legend\game\release\SceneryInspect.java'
  $inspOut = Join-Path $Fixture 'insp-classes'
  $fixClasses = Join-Path $Fixture 'fix-classes'
  $modsDir = Join-Path $external 'mods'
  foreach ($d in $inspOut,$fixClasses,$modsDir,(Join-Path $state 'mods')) { [void][IO.Directory]::CreateDirectory($d) }
  & "$javaHomeDir/bin/javac.exe" -proc:none -d $inspOut $inspSrc
  if ($LASTEXITCODE) { throw 'Failed to compile SceneryInspect' }
  $sceneryInspectorCp = $inspOut
  $multiCase = $Case -in 'v2-old-ten','v2-extras-only','v2-all-eighteen','v2-extra-changed','v2-extras-native','v2-excluded-catalog','v2-fps-with-pack','v2-fps-native','v2-hd-menus-only','v2-hd-menus-native','v2-battle-text-only','v2-battle-text-native','v2-dialogue-only','v2-dialogue-native','v2-all-nineteen','v2-arena-only','v2-arena-native','v2-arena-no-module','v2-arena-bad-leaf','v2-arena-no-key','v2-arena-extra-file','v2-arena-missing-file','v2-arena-size','v2-arena-link','v2-arena-swap','v2-arena-locked','v2-arena-no-folder'
  if ($multiCase) {
    # One fixture jar per catalog entry, each declaring that entry's ID and entry class and never loaded.
    $seedObj = Get-Content -LiteralPath (Join-Path (Split-Path $PSScriptRoot) 'scenery-seed.json') -Raw | ConvertFrom-Json
    $srcDir = Join-Path $Fixture 'multi-src'
    [void][IO.Directory]::CreateDirectory($srcDir)
    $ann = Join-Path $srcDir 'Mod.java'
    [IO.File]::WriteAllText($ann,'package org.legendofdragoon.modloader; @java.lang.annotation.Retention(java.lang.annotation.RetentionPolicy.RUNTIME) public @interface Mod { String id(); }')
    $sources = @($ann)
    foreach ($m in $seedObj.modules) {
      $parts = $m.provider.Split('.')
      $src = Join-Path $srcDir ($parts[-1] + '.java')
      [IO.File]::WriteAllText($src,('package ' + ($parts[0..($parts.Count-2)] -join '.') + '; @org.legendofdragoon.modloader.Mod(id="' + $m.id + '") public class ' + $parts[-1] + ' { static { if (true) { throw new Error("must never load"); } } }'))
      $sources += $src
    }
    & "$javaHomeDir/bin/javac.exe" -proc:none -d $fixClasses $sources
    if ($LASTEXITCODE) { throw 'Failed to compile fixture mods' }
    $shaByModule = @{}
    foreach ($m in $seedObj.modules) {
      $classFile = ($m.provider.Replace('.','/') + '.class')
      $jar = Join-Path $modsDir ($m.id + '.jar')
      & "$javaHomeDir/bin/jar.exe" cf $jar -C $fixClasses $classFile
      if ($LASTEXITCODE) { throw "Failed to package fixture $($m.id)" }
      $shaByModule[$m.id] = (Get-FileHash -LiteralPath $jar -Algorithm SHA256).Hash.ToLowerInvariant()
      $m.sha256 = $shaByModule[$m.id]
    }
    # The arena entry's picture folder is replaced by a two-file fixture (never the pack): names, sizes and hashes are listed in the fixture catalog.
    $arenaDir = Join-Path $external 'ArenaHD'
    foreach ($sub in 'Sky','Surface') { [void][IO.Directory]::CreateDirectory((Join-Path $arenaDir $sub)) }
    [IO.File]::WriteAllBytes((Join-Path $arenaDir 'Sky\001.png'),[byte[]](1..40))
    [IO.File]::WriteAllBytes((Join-Path $arenaDir 'Surface\001.png'),[byte[]](50..120))
    $arenaList = foreach ($rel in 'Sky/001.png','Surface/001.png') {
      $f = Join-Path $arenaDir $rel.Replace('/','\')
      $rel + '|' + (Get-Item -LiteralPath $f).Length + '|' + (Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash.ToLowerInvariant()
    }
    foreach ($m in $seedObj.modules) {
      if ($m.id -ceq 'seraphim_arenas') { $m.folder = [pscustomobject]@{leaf='ArenaHD';files=2;bytes=111;list=@($arenaList)} }
    }
    foreach ($leaf in 'Disc1-4K','Discs2-4-4K') { [void][IO.Directory]::CreateDirectory((Join-Path $external $leaf)) }
    $sceneryCatalogPath = Join-Path $Fixture 'fixture-seed.json'
    [IO.File]::WriteAllText($sceneryCatalogPath, ($seedObj | ConvertTo-Json -Depth 6), [Text.UTF8Encoding]::new($false))
    $chosenIds = switch ($Case) {
      'v2-old-ten' { @($seedObj.modules | Where-Object category -ceq 'background' | ForEach-Object { $_.id }) }
      'v2-extras-only' { @($seedObj.modules | Where-Object category -ceq 'interface' | ForEach-Object { $_.id }) }
      { $_ -in 'v2-hd-menus-only','v2-hd-menus-native' } { @('hd_menus') }
      { $_ -in 'v2-battle-text-only','v2-battle-text-native' } { @('battle_text') }
      { $_ -in 'v2-dialogue-only','v2-dialogue-native' } { @('hd_dialogue','legacy_ui') }
      'v2-all-eighteen' { @($seedObj.modules | Where-Object { $_.category -cin 'background','interface' } | ForEach-Object { $_.id }) }
      'v2-arena-no-module' { @('hd_menus') }
      { $_ -like 'v2-arena-*' -and $_ -cne 'v2-arena-no-module' } { @('seraphim_arenas') }
      default { @($seedObj.modules | ForEach-Object { $_.id }) }
    }
    $multiModules = @($chosenIds | ForEach-Object { @{ id=$_; file=('mods' + $_ + '.jar'); sha256=$shaByModule[$_]; enabled=$true } })
    $multiProfile = [ordered]@{ schemaVersion=2; enabled=$true; packRoot=$external; preset='custom'; smoothBattles=($Case -like 'v2-fps-*'); modules=$multiModules }
    if ('disc1_scenery' -in $chosenIds) { $multiProfile.disc1 = 'Disc1-4K' }
    if ('later_scenery' -in $chosenIds) { $multiProfile.later = 'Discs2-4-4K' }
    if ('seraphim_arenas' -in $chosenIds -and $Case -cne 'v2-arena-no-key') { $multiProfile.arena = 'ArenaHD' }
    if ($Case -ceq 'v2-arena-no-module') { $multiProfile.arena = 'ArenaHD' }
    if ($Case -ceq 'v2-arena-bad-leaf') { $multiProfile.arena = 'third' }
    # What happens to the picture folder between Save and launch.
    $skyFile = Join-Path $arenaDir 'Sky\001.png'
    switch ($Case) {
      'v2-arena-extra-file' { [IO.File]::WriteAllBytes((Join-Path $arenaDir 'Sky\002.png'),[byte[]](9,9)) }
      'v2-arena-missing-file' { [IO.File]::Delete((Join-Path $arenaDir 'Surface\001.png')) }
      'v2-arena-size' { [IO.File]::WriteAllBytes($skyFile,[byte[]](1..41)) }
      'v2-arena-swap' { [IO.File]::WriteAllBytes($skyFile,[byte[]](41..80)) }
      'v2-arena-no-folder' { [IO.Directory]::Delete($arenaDir,$true) }
      'v2-arena-link' {
        $realSky = Join-Path $Fixture 'sky-elsewhere'
        [IO.Directory]::Move((Join-Path $arenaDir 'Sky'),$realSky)
        $null = New-Item -ItemType Junction -Path (Join-Path $arenaDir 'Sky') -Target $realSky
      }
    }
    [IO.File]::WriteAllText((Join-Path $state 'scenery.json'), ($multiProfile | ConvertTo-Json -Depth 6), [Text.UTF8Encoding]::new($false))
    if ($Case -eq 'v2-excluded-catalog') {
      # Each catalog tries to add one mod the owner excluded, by ID or by entry class alone.
      # The excluded ID with a harmless entry class, and the excluded entry class with a harmless ID.
      $excludedFixtures = @()
      foreach ($pair in @(@('party_field','seraphim.party.PartyField'), @('seles_dart_model','seraphim.dart.GlobalDart'),
          @('seles_dart','seraphim.seles.character.SelesDart'), @('battle_actors','seraphim.actors.BattleActors'),
          @('combat_contact','seraphim.contact.CombatContact'))) {
        $excludedFixtures += ,@($pair[0],'seraphim.harmless.Harmless')
        $excludedFixtures += ,@(('harmless_' + $pair[0]),$pair[1])
      }
      $badCatalogs = @()
      for ($n=0; $n -lt $excludedFixtures.Count; $n++) {
        $bad = Get-Content -LiteralPath $sceneryCatalogPath -Raw | ConvertFrom-Json
        $bad.modules += [pscustomobject]@{ id=$excludedFixtures[$n][0]; provider=$excludedFixtures[$n][1]; group='Other'; category='interface'; sha256=('0' * 64) }
        $badPath = Join-Path $Fixture "bad-seed-$n.json"
        [IO.File]::WriteAllText($badPath, ($bad | ConvertTo-Json -Depth 6), [Text.UTF8Encoding]::new($false))
        $badCatalogs += $badPath
      }
      $sceneryCatalogPath = $badCatalogs[0]
    }
    if ($Case -eq 'v2-extra-changed') {
      [IO.File]::WriteAllText((Join-Path $fixClasses 'extra.txt'), 'modified')
      & "$javaHomeDir/bin/jar.exe" uf (Join-Path $modsDir 'hd_markers.jar') -C $fixClasses extra.txt
      if ($LASTEXITCODE) { throw 'Failed to update fixture extra' }
    }
  }
  if (!$multiCase) {
  $ann = Join-Path $Fixture 'Mod.java'
  $prov = Join-Path $Fixture 'SelesVillage.java'
  [IO.File]::WriteAllText($ann,'package org.legendofdragoon.modloader; @java.lang.annotation.Retention(java.lang.annotation.RetentionPolicy.RUNTIME) public @interface Mod { String id(); }')
  [IO.File]::WriteAllText($prov,'package seraphim.seles; @org.legendofdragoon.modloader.Mod(id="seles_village") public class SelesVillage { static { if (true) { throw new Error("must never load"); } } }')
  & "$javaHomeDir/bin/javac.exe" -proc:none -d $fixClasses $ann $prov
  if ($LASTEXITCODE) { throw 'Failed to compile fixture mod' }
  $jarPath = Join-Path $modsDir 'SelesVillage-v01.jar'
  & "$javaHomeDir/bin/jar.exe" cf $jarPath -C $fixClasses seraphim
  if ($LASTEXITCODE) { throw 'Failed to package fixture mod' }
  $jarSha = (Get-FileHash -LiteralPath $jarPath -Algorithm SHA256).Hash.ToLowerInvariant()
  $seedPath = Join-Path (Split-Path $PSScriptRoot) 'scenery-seed.json'
  $seedObj = Get-Content -LiteralPath $seedPath -Raw | ConvertFrom-Json
  if ($Case -in 'v2-verified','v2-changed','v2-native','v2-interactive-changed','v2-interactive-moved','v2-no-psmodulepath') {
    foreach ($m in $seedObj.modules) { if ($m.id -ceq 'seles_village') { $m.sha256 = $jarSha } }
  }
  $sceneryCatalogPath = Join-Path $Fixture 'fixture-seed.json'
  [IO.File]::WriteAllText($sceneryCatalogPath, ($seedObj | ConvertTo-Json -Depth 6), [Text.UTF8Encoding]::new($false))
  $profSha = $jarSha
  if ($Case -in 'v2-changed','v2-interactive-changed') {
    [IO.File]::WriteAllText((Join-Path $fixClasses 'extra.txt'), 'modified')
    & "$javaHomeDir/bin/jar.exe" uf $jarPath -C $fixClasses extra.txt
    if ($LASTEXITCODE) { throw 'Failed to update fixture mod' }
  }
  $packForProfile = if ($Case -in 'v2-interactive-play','v2-interactive-open','v2-missing-unattended') { Join-Path $Fixture 'missing-pack' } else { $external }
  if ($Case -eq 'v2-interactive-cancel') { $packForProfile = Join-Path $Fixture 'absent' }
  if ($Case -eq 'v2-interactive-long') { $packForProfile = Join-Path $Fixture ('very long folder ' * 8 + 'missing') }
  if ($Case -eq 'v2-interactive-moved') {
    $moved = Join-Path $Fixture 'moved pack'
    [IO.Directory]::Move($external,$moved)
  }
  $v2Profile = @{
    schemaVersion = 2
    enabled = $true
    packRoot = $packForProfile
    preset = 'custom'
    modules = @(@{ id='seles_village'; file='mods\SelesVillage-v01.jar'; sha256=$profSha; enabled=$true })
  }
  [IO.File]::WriteAllText((Join-Path $state 'scenery.json'), ($v2Profile | ConvertTo-Json -Depth 6), [Text.UTF8Encoding]::new($false))
  }
}
if ($Case -eq 'junction') {
  $link = Join-Path $Fixture 'linked'
  [void](New-Item -ItemType Junction -Path $link -Target $external)
  $external = $link
}
if ($Case -eq 'missing') { $external = Join-Path $Fixture 'absent' }
$oldUnattended = $env:LOD_HD_UNATTENDED
try {
  foreach ($name in 'Launch-HDRelease.ps1','Launch-ContributorLive.ps1') {
    if (($Case -like 'v2-interactive-*' -or $Case -eq 'v2-missing-unattended') -and $name -ne 'Launch-HDRelease.ps1') { continue }
    $path = Join-Path (Split-Path $PSScriptRoot) $name
    $tokens = $errors = $null
    $tree = [Management.Automation.Language.Parser]::ParseFile($path,[ref]$tokens,[ref]$errors)
    if ($errors.Count) { throw $errors[0] }
    $wantedFns = @('Get-OrdinaryPath','Assert-Disjoint','Get-SceneryArguments','Test-InteractiveLaunch','Show-SceneryRecoveryPrompt','Resolve-SceneryLaunch','Get-ExtrasArguments')
    $scriptDir = Split-Path $PSScriptRoot
    foreach ($fn in $tree.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -in $wantedFns},$true)) {
      $fnText = $fn.Extent.Text.Replace('$PSScriptRoot', ("'" + $scriptDir.Replace("'", "''") + "'"))
      . ([scriptblock]::Create($fnText))
    }
    $start = [pscustomobject]@{Arguments=''}
    $argfile = 'baseline.args'
    $SceneryPack = if (($Case -ne 'omitted' -and $Case -notlike 'profile-*' -and $Case -notlike 'v2-*') -or $Case -eq 'profile-override') { $external }
    $extract = $false
    $VerifyOnly = $Case -eq 'profile-verify'
    $stateRoot = $sourceRoot = $root = $payloadRoot = $javaRoot = $state
    if ($Case -like 'v2-*') { $javaRoot = $javaHomeDir }
    if ($Case -eq 'overlap') { $sourceRoot = $Fixture }
    [switch]$Native = $Case -in 'native','profile-native','v2-native','v2-extras-native','v2-fps-native','v2-hd-menus-native','v2-battle-text-native','v2-dialogue-native','v2-arena-native'
    $sceneryLocks = [Collections.Generic.List[IO.FileStream]]::new()
    $EngineJar = $sceneryInspectorCp
    if ($Case -like 'v2-*') {
      if ($Case -like 'v2-interactive-*') {
        $env:LOD_HD_UNATTENDED = $null
        $profileFile = Join-Path $state 'scenery.json'
        $before = (Get-FileHash $profileFile).Hash
        $chosen = if ($Case -eq 'v2-interactive-play') { 'PlayWithoutBackgrounds' } else { 'OpenConfigurator' }
        if ($Case -in 'v2-interactive-cancel','v2-interactive-long') { $chosen='Cancel' }
        $promptCalled = $false
        $sceneryPromptHandler = {
          param($reason)
          $script:promptCalled = $true
          if ($Case -eq 'v2-interactive-changed' -and $reason -notmatch 'changed') { throw $reason }
          if ($Case -eq 'v2-interactive-long') {
            if (!$reason.Contains($packForProfile)) { throw "Lost path: $reason" }
            # Exercise the real dialog construction without showing a modal window in CI.
            $dialog = $tree.Find({param($n) $n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$dialogScript'},$true)
            $body = $dialog.Right.Extent.Text
            $inspect = 'if ($details.Text -cne $Message -or !$details.ReadOnly -or !$details.Multiline -or $details.ScrollBars -ne "Vertical" -or $label.Text.Contains($Message) -or $form.CancelButton -ne $cancelBtn) { throw "Unsafe recovery layout" }'
            if (!$body.Contains('[void]$form.ShowDialog()')) { throw 'Missing recovery dialog' }
            $probe = & ([scriptblock]::Create($body.Replace('[void]$form.ShowDialog()', $inspect)))
            if ((& $probe $reason) -ne 'Cancel') { throw 'Unexpected default choice' }
          }
          return $chosen
        }
        $plan = Resolve-SceneryLaunch $SceneryPack $stateRoot @($stateRoot,$sourceRoot,$root,$payloadRoot,$javaRoot) $false $true $sceneryLocks $sceneryInspectorCp $sceneryCatalogPath $sceneryPromptHandler
        if (!$script:promptCalled) { throw 'Expected interactive prompt' }
        if ((Get-FileHash $profileFile).Hash -cne $before) { throw 'Recovery altered the saved profile' }
        if ($chosen -ne 'PlayWithoutBackgrounds' -and ($plan.Action -ne $chosen -or $plan.Args.Count)) { throw 'Unexpected recovery decision' }
        if ($Case -eq 'v2-interactive-moved') {
          . $helperPath
          $restored = Get-ScenerySelection $v2Profile $moved $state $javaHomeDir $null $sceneryInspectorCp $sceneryCatalogPath
          if ($restored.modules.Count -ne 1) { throw 'Could not reselect moved pack' }
        }
        if ($sceneryLocks.Count -ne 0) { throw 'Expected locks disposed after interactive fallback' }
        if ($Case -eq 'v2-interactive-play' -and ($plan.Action -ne 'Launch' -or $plan.Args.Count -ne 0)) { throw "Unexpected play fallback: $($plan | ConvertTo-Json -Compress)" }
        if ($Case -eq 'v2-interactive-open' -and $plan.Action -ne 'OpenConfigurator') { throw "Unexpected open action: $($plan | ConvertTo-Json -Compress)" }
        if (!(Test-Path -LiteralPath (Join-Path $state 'scenery.json'))) { throw 'scenery.json must remain preserved' }
        continue
      }
      if ($Case -eq 'v2-missing-unattended') {
        $env:LOD_HD_UNATTENDED = '1'
        $failure = $null
        try { $null = Resolve-SceneryLaunch $SceneryPack $stateRoot @($stateRoot,$sourceRoot,$root,$payloadRoot,$javaRoot) $false $false $sceneryLocks $sceneryInspectorCp $sceneryCatalogPath $null } catch { $failure = $_ }
        if (!$failure -or $failure.Exception.Message -notmatch 'HD Backgrounds problem:.*HD Backgrounds\.cmd') { throw "Unexpected unattended failure: $failure" }
        continue
      }
      if ($Case -eq 'v2-no-psmodulepath') {
        if ($name -ne 'Launch-HDRelease.ps1') { continue }
        $shadowModules = Join-Path $Fixture 'shadow-psmodules'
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
        $probeScript = Join-Path $Fixture 'probe-launch-nomod.ps1'
        @'
param([string]$LauncherPath,[string]$ScriptDir,[string]$External,[string]$StateRoot,[string]$JavaHomeDir,[string]$InspectorCp,[string]$CatalogPath)
$ErrorActionPreference = 'Stop'
if (Get-Command Get-FileHash -ErrorAction SilentlyContinue) { throw 'Expected Get-FileHash to be unavailable under shadowed PSModulePath' }
$tokens = $errors = $null
$tree = [Management.Automation.Language.Parser]::ParseFile($LauncherPath,[ref]$tokens,[ref]$errors)
if ($errors.Count) { throw $errors[0] }
$wanted = @('Get-OrdinaryPath','Assert-Disjoint','Get-SceneryArguments')
foreach ($fn in $tree.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -in $wanted},$true)) {
  $fnText = $fn.Extent.Text.Replace('$PSScriptRoot', ("'" + $ScriptDir.Replace("'", "''") + "'"))
  . ([scriptblock]::Create($fnText))
}
$javaRoot = $JavaHomeDir
$locks = [Collections.Generic.List[IO.FileStream]]::new()
try {
  $extra = @(Get-SceneryArguments $null $StateRoot @($StateRoot) $false $locks $InspectorCp $CatalogPath)
  $actual = ($extra -join ' ') + ' @baseline.args'
  $expected = ('"-Dscenery.module.seles_village={0}\mods\SelesVillage-v01.jar" "-Dscenery.managed=seles_village" @baseline.args' -f $External)
  if ($actual -cne $expected) { throw "Unexpected args: $actual" }
  if ($locks.Count -ne 1) { throw "Expected 1 pinned lock, got $($locks.Count)" }
} finally {
  foreach ($h in $locks) { $h.Dispose() }
}
if (Get-Command Get-FileHash -ErrorAction SilentlyContinue) { throw 'Expected Get-FileHash to remain unavailable after scenery launch resolution' }
'@ | Set-Content -LiteralPath $probeScript -Encoding UTF8
        $oldModPath = $env:PSModulePath
        $ps51Exe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        try {
          $env:PSModulePath = "$shadowModules;$oldModPath"
          $probeOut = & $ps51Exe -NoProfile -ExecutionPolicy Bypass -File $probeScript $path $scriptDir $external $stateRoot $javaHomeDir $sceneryInspectorCp $sceneryCatalogPath 2>&1
          if ($LASTEXITCODE -ne 0) { throw "Shadowed PSModulePath launch probe failed (exit $LASTEXITCODE): $($probeOut -join [Environment]::NewLine)" }
        } finally {
          $env:PSModulePath = $oldModPath
        }
        continue
      }
      $env:LOD_HD_UNATTENDED = '1'
      $failure = $null
      try {
        $extra = @(Get-SceneryArguments $SceneryPack $stateRoot @($stateRoot,$sourceRoot,$root,$payloadRoot,$javaRoot) $Native.IsPresent $sceneryLocks $sceneryInspectorCp $sceneryCatalogPath)
        if ($extra.Count) { $start.Arguments = ($extra -join ' ') + ' @' + $argfile } else { $start.Arguments = '@' + $argfile }
      } catch { $failure = $_ }
      try {
        if ($Case -eq 'v2-verified') {
          if ($failure) { throw $failure }
          $expected = ('"-Dscenery.module.seles_village={0}\mods\SelesVillage-v01.jar" "-Dscenery.managed=seles_village" @baseline.args' -f $external)
          if ($start.Arguments -cne $expected) { throw "Unexpected v2-verified args for $name : $($start.Arguments)" }
          if ($sceneryLocks.Count -ne 1) { throw "Expected 1 pinned read lock for $name, got $($sceneryLocks.Count)" }
        } elseif ($Case -in 'v2-old-ten','v2-extras-only','v2-all-eighteen','v2-all-nineteen','v2-fps-with-pack','v2-hd-menus-only','v2-battle-text-only','v2-dialogue-only','v2-arena-only','v2-arena-swap','v2-arena-locked') {
          if ($failure) { throw $failure }
          $expected = ''
          if ('disc1_scenery' -in $chosenIds) { $expected += ('"-Ddisc1.textures={0}\Disc1-4K" "-Dlater.textures={0}\Discs2-4-4K" ' -f $external) }
          if ('seraphim_arenas' -in $chosenIds) { $expected += ('"-Darena.textures={0}\ArenaHD" ' -f $external) }
          foreach ($id in $chosenIds) { $expected += ('"-Dscenery.module.{0}={1}\mods\{0}.jar" ' -f $id,$external) }
          $expected += ('"-Dscenery.managed={0}" @baseline.args' -f ($chosenIds -join ','))
          if ($start.Arguments -cne $expected) { throw "Unexpected $Case args for $name : $($start.Arguments)" }
          # One lock per module JAR, plus one per picture file of the arena folder (two in the fixture).
          $expectedLocks = $chosenIds.Count + $(if ('seraphim_arenas' -in $chosenIds) { 2 } else { 0 })
          if ($sceneryLocks.Count -ne $expectedLocks) { throw "Expected $expectedLocks pinned locks for $name, got $($sceneryLocks.Count)" }
          if ($Case -eq 'v2-all-nineteen' -and $chosenIds.Count -ne 45) { throw 'Expected all forty-five modules' }
          if ($Case -eq 'v2-arena-only' -and ($start.Arguments -match 'disc1|later' -or $start.Arguments -match 'scenery.module.(?!seraphim_arenas)')) { throw 'Arena alone must pass exactly its own module and folder' }
          if ($Case -eq 'v2-arena-locked') {
            # The held files cannot be written or deleted while the game would run, but others can still read them.
            $locked = $false
            try { [IO.File]::Open((Join-Path $external 'ArenaHD\Sky\001.png'),'Open','Write','ReadWrite').Dispose() } catch [IO.IOException] { $locked = $true }
            if (!$locked) { throw 'A picture file could be opened for writing while held' }
            try { [IO.File]::Delete((Join-Path $external 'ArenaHD\Surface\001.png')); throw 'A held picture file was deleted' } catch [IO.IOException] { }
            [IO.File]::Open((Join-Path $external 'ArenaHD\Sky\001.png'),'Open','Read','ReadWrite').Dispose()
          }
          if ($Case -eq 'v2-arena-swap') { Write-Output 'NOTE a same-size picture swapped after Save is not caught at launch (documented)' }
          # 60 FPS is read on its own: on only when saved on, and it never changes the pack arguments checked above.
          $fpsArgs = @(Get-ExtrasArguments $stateRoot $false)
          if ($Case -eq 'v2-fps-with-pack') {
            if (($fpsArgs -join ' ') -cne '-Dhdbattle.fps=60 -Dhdbattle.gpuskin=all') { throw "60 FPS arguments missing for $name : $($fpsArgs -join ' ')" }
          } elseif ($fpsArgs.Count) { throw "60 FPS must be off unless saved on for $name" }
          if ($Case -eq 'v2-hd-menus-only' -and ($chosenIds.Count -ne 1 -or $start.Arguments -notmatch 'scenery.module.hd_menus=' -or $start.Arguments -match 'textures')) { throw 'HD menus alone must pass exactly its own module' }
          if ($Case -eq 'v2-extras-only' -and $start.Arguments -match 'textures') { throw 'Extras alone must not select a texture folder' }
          if ($Case -eq 'v2-battle-text-only' -and ($chosenIds.Count -ne 1 -or $start.Arguments -notmatch 'scenery.module.battle_text=' -or $start.Arguments -match 'textures')) { throw 'Battle text alone must pass exactly its own module' }
          if ($Case -eq 'v2-dialogue-only' -and ($chosenIds.Count -ne 2 -or $start.Arguments -notmatch 'scenery.module.hd_dialogue=' -or $start.Arguments -notmatch 'scenery.module.legacy_ui=' -or $start.Arguments -match 'textures|hd_menus')) { throw 'HD text and chapter extras alone must pass exactly their own two modules' }
          if ($Case -eq 'v2-extras-only' -and ('hd_dialogue' -cnotin $chosenIds -or 'legacy_ui' -cnotin $chosenIds)) { throw 'The interface extras must include HD text and the chapter extra' }
          if ($Case -eq 'v2-extras-only' -and 'battle_text' -cnotin $chosenIds) { throw 'The interface extras must include Battle text' }
          if ($Case -eq 'v2-extras-only' -and 'hd_menus' -cnotin $chosenIds) { throw 'The interface extras must include HD menus' }
          if ($Case -eq 'v2-all-eighteen' -and $chosenIds.Count -ne 18) { throw 'Expected all eighteen modules' }
          if ($Case -eq 'v2-old-ten' -and ($chosenIds.Count -ne 10 -or $start.Arguments -match 'title_background_4k|hd_markers|save_point_fx|battle_hud_hd|hd_menus|battle_text|hd_dialogue|legacy_ui')) { throw 'An old ten-module profile must select exactly the same ten' }
        } elseif ($Case -eq 'v2-extra-changed') {
          # A changed extra is refused first, then needs the player's consent for the new version.
          if (!$failure -or $failure.Exception.Message -notmatch 'Missing, conflicting or changed scenery provider: hd_markers') { throw "Wrong changed-extra rejection for $name : $failure" }
          foreach ($h in $sceneryLocks) { $h.Dispose() }
          $sceneryLocks.Clear()
          $profileFile = Join-Path $state 'scenery.json'
          $originalProfile = [IO.File]::ReadAllText($profileFile)
          $changedProfile = Get-Content -LiteralPath $profileFile -Raw | ConvertFrom-Json
          $newSha = (Get-FileHash -LiteralPath (Join-Path $external 'mods\hd_markers.jar') -Algorithm SHA256).Hash.ToLowerInvariant()
          foreach ($m in $changedProfile.modules) { if ($m.id -ceq 'hd_markers') { $m.sha256 = $newSha } }
          [IO.File]::WriteAllText($profileFile, ($changedProfile | ConvertTo-Json -Depth 6), [Text.UTF8Encoding]::new($false))
          $failure = $null
          try { $null = @(Get-SceneryArguments $SceneryPack $stateRoot @($stateRoot,$sourceRoot,$root,$payloadRoot,$javaRoot) $false $sceneryLocks $sceneryInspectorCp $sceneryCatalogPath) } catch { $failure = $_ }
          if (!$failure -or $failure.Exception.Message -notmatch 'Consent required for hd_markers') { throw "Wrong consent rejection for $name : $failure" }
          [IO.File]::WriteAllText($profileFile, $originalProfile, [Text.UTF8Encoding]::new($false))
        } elseif ($Case -eq 'v2-excluded-catalog') {
          for ($n=0; $n -lt $badCatalogs.Count; $n++) {
            foreach ($h in $sceneryLocks) { $h.Dispose() }
            $sceneryLocks.Clear()
            $failure = $null
            try { $null = @(Get-SceneryArguments $SceneryPack $stateRoot @($stateRoot,$sourceRoot,$root,$payloadRoot,$javaRoot) $false $sceneryLocks $sceneryInspectorCp $badCatalogs[$n]) } catch { $failure = $_ }
            if (!$failure -or $failure.Exception.Message -notmatch ('Unexpected scenery seed catalog: ' + $excludedFixtures[$n][0] + ' is not a supported mod')) { throw "Excluded catalog $n was not refused for $name : $failure" }
          }
        } elseif ($Case -in 'v2-arena-extra-file','v2-arena-missing-file','v2-arena-size') {
          # A different file set or size needs the same consent as a changed JAR, and nothing stays held when it is refused.
          if (!$failure -or $failure.Exception.Message -notmatch 'Consent required for seraphim_arenas') { throw "Wrong $Case rejection for $name : $failure" }
        } elseif ($Case -in 'v2-arena-link','v2-arena-no-folder') {
          if (!$failure -or $failure.Exception.Message -notmatch 'Missing, conflicting or changed scenery provider: seraphim_arenas') { throw "Wrong $Case rejection for $name : $failure" }
        } elseif ($Case -in 'v2-arena-no-module','v2-arena-bad-leaf') {
          if (!$failure -or $failure.Exception.Message -notmatch 'Invalid field scenery profile') { throw "Wrong $Case rejection for $name : $failure" }
          if ($sceneryLocks.Count -ne 0) { throw "A refused profile must hold no locks for $name" }
        } elseif ($Case -eq 'v2-arena-no-key') {
          if (!$failure -or $failure.Exception.Message -notmatch 'Invalid arena texture root') { throw "Wrong $Case rejection for $name : $failure" }
        } elseif ($Case -in 'v2-native','v2-extras-native','v2-fps-native','v2-hd-menus-native','v2-battle-text-native','v2-dialogue-native','v2-arena-native') {
          if ($failure) { throw $failure }
          # Native never gets 60 FPS, even when it is saved on (the same profile gives it to Play HD).
          if (@(Get-ExtrasArguments $stateRoot $true).Count) { throw "Native must not get 60 FPS for $name" }
          if ($Case -eq 'v2-fps-native' -and @(Get-ExtrasArguments $stateRoot $false).Count -ne 2) { throw "The saved 60 FPS choice was not read for $name" }
          if ($start.Arguments -cne '@baseline.args') { throw "Native must ignore v2 profile for $name : $($start.Arguments)" }
          if ($sceneryLocks.Count -ne 0) { throw "Native must hold 0 locks for $name" }
        } elseif ($Case -eq 'v2-changed') {
          if (!$failure -or $failure.Exception.Message -notmatch 'Missing, conflicting or changed scenery provider') { throw "Wrong v2-changed rejection for $name : $failure" }
        } elseif ($Case -eq 'v2-consent') {
          if (!$failure -or $failure.Exception.Message -notmatch 'Consent required') { throw "Wrong v2-consent rejection for $name : $failure" }
        }
      } finally {
        foreach ($h in $sceneryLocks) { $h.Dispose() }
      }
      continue
    }
    $block = $tree.FindAll({param($n) $n -is [Management.Automation.Language.IfStatementAst] -and $n.Extent.Text.StartsWith('if ($SceneryPack -or ')},$true)
    if ($block.Count -ne 1) { throw 'Expected a single scenery launch branch.' }
    $start.Arguments = '@' + $argfile
    $failure = $null
    try { . ([scriptblock]::Create($block[0].Extent.Text)) } catch { $failure = $_ }
    foreach ($h in $sceneryLocks) { $h.Dispose() }
    if ($Case -like 'profile-*') {
      $pattern = @{'profile-bad'='Invalid scenery profile';'profile-version'='Unsupported scenery';'profile-flag'='enabled flag';'profile-relative'='absolute local'}[$Case]
      if ($pattern) {
        if (!$failure -or $failure.Exception.Message -notmatch $pattern) { throw "Wrong rejection for $name $failure" }
        continue
      }
      if ($failure) { throw $failure }
      $expected = '@baseline.args'
      if ($Case -in 'profile-enabled','profile-override') { $expected = ('"-Ddisc1.textures={0}\one" ' -f $external) + $expected }
      if ($start.Arguments -cne $expected) { throw "Unexpected remembered profile arguments for $name" }
    } elseif ($Case -in 'valid','omitted','managed','hash-match','disc1-only','modules-only') {
      if ($failure) { throw $failure }
      $expected = '@baseline.args'
      if ($Case -in 'managed','hash-match','modules-only') {
        $expected = ('"-Dscenery.module.sample={0}\one\sample.jar" "-Dscenery.managed=sample" ' -f $external) + $expected
      }
      if ($Case -eq 'disc1-only') {
        $expected = ('"-Ddisc1.textures={0}\one" ' -f $external) + $expected
      } elseif ($Case -notin 'omitted','modules-only') {
        $expected = ('"-Ddisc1.textures={0}\one" "-Dlater.textures={0}\other" "-Darena.textures={0}\third" ' -f $external) + $expected
      }
      if ($start.Arguments -cne $expected) { throw "Unexpected launch arguments for $name" }
    } else {
      $pattern = @{native='requires HD mode';missing='absent';junction='Linked paths';overlap='overlap';duplicate='unique';traversal='traversal';'hash-mismatch'='SHA-256 mismatch';'hash-malformed'='64-character lowercase SHA-256'}[$Case]
      if (!$failure -or $failure.Exception.Message -notmatch $pattern) { throw "Unexpected rejection for $name $failure" }
    }
  }
} finally {
  $env:LOD_HD_UNATTENDED = $oldUnattended
  if ($Case -eq 'junction') { [IO.Directory]::Delete($link) }
}
