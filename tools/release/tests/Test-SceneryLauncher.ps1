#requires -Version 5.1
param([string]$Case, [string]$Fixture)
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
if ($Case -eq 'junction') {
  $link = Join-Path $Fixture 'linked'
  [void](New-Item -ItemType Junction -Path $link -Target $external)
  $external = $link
}
if ($Case -eq 'missing') { $external = Join-Path $Fixture 'absent' }
try {
  foreach ($name in 'Launch-HDRelease.ps1','Launch-ContributorLive.ps1') {
    $path = Join-Path (Split-Path $PSScriptRoot) $name
    $tokens = $errors = $null
    $tree = [Management.Automation.Language.Parser]::ParseFile($path,[ref]$tokens,[ref]$errors)
    if ($errors.Count) { throw $errors[0] }
    foreach ($fn in $tree.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -in 'Get-OrdinaryPath','Assert-Disjoint','Get-SceneryArguments'},$true)) {
      . ([scriptblock]::Create($fn.Extent.Text))
    }
    $start = [pscustomobject]@{Arguments=''}
    $argfile = 'baseline.args'
    $SceneryPack = if (($Case -ne 'omitted' -and $Case -notlike 'profile-*') -or $Case -eq 'profile-override') { $external }
    $extract = $false
    $VerifyOnly = $Case -eq 'profile-verify'
    $stateRoot = $sourceRoot = $root = $payloadRoot = $javaRoot = $state
    if ($Case -eq 'overlap') { $sourceRoot = $Fixture }
    [switch]$Native = $Case -in 'native','profile-native'
    $block = $tree.FindAll({param($n) $n -is [Management.Automation.Language.IfStatementAst] -and $n.Extent.Text.StartsWith('if ($SceneryPack -or ')},$true)
    if ($block.Count -ne 1) { throw 'Expected a single scenery launch branch.' }
    $start.Arguments = '@' + $argfile
    $failure = $null
    try { . ([scriptblock]::Create($block[0].Extent.Text)) } catch { $failure = $_ }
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
  if ($Case -eq 'junction') { [IO.Directory]::Delete($link) }
}
