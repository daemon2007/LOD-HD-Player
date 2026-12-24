#requires -Version 5.1
# The HD Backgrounds window without any window: which main switches there are, what state each one is in, what a click does,
# the summary, and Save with all its checks. Scenery-Window.ps1 (WPF) only draws this. Needs Scenery-Configuration.ps1 loaded first.
# Rows are the scan result (Get-SceneryInventory); $Checked is a hashtable of module id -> bool. Nothing here knows a word of English:
# state and chip names are ids, and the texts come from scenery-window-text.json.

function Test-WindowUsable($Row) { return ($null -ne $Row -and $Row.status -cin 'Verified','Experimental') }

# One switch per group of modules, in the order they are shown: backgrounds, interface, single battle modules (the arenas), then the catalog's boxes.
function Get-WindowSwitches($Catalog) {
  $modules = @($Catalog.modules)
  $list = [Collections.Generic.List[object]]::new()
  $list.Add([pscustomobject]@{id='backgrounds';kind='backgrounds';members=@($modules | Where-Object category -ceq 'background' | ForEach-Object { $_.id });inAll=$true;effect=$false})
  $list.Add([pscustomobject]@{id='interface';kind='interface';members=@($modules | Where-Object category -ceq 'interface' | ForEach-Object { $_.id });inAll=$true;effect=$false})
  foreach ($entry in @($modules | Where-Object { $_.category -cin 'field','battle' -and !$_.PSObject.Properties['box'] })) {
    $list.Add([pscustomobject]@{id=$entry.id;kind='single';members=@($entry.id);inAll=$true;effect=$true})
  }
  if ($Catalog.PSObject.Properties['boxes']) {
    foreach ($box in $Catalog.boxes) {
      $inAll = !($box.PSObject.Properties['inAll'] -and !$box.inAll)
      $list.Add([pscustomobject]@{id=$box.id;kind='box';members=@($modules | Where-Object { $_.PSObject.Properties['box'] -and $_.box -ceq $box.id } | ForEach-Object { $_.id });inAll=$inAll;effect=$true})
    }
  }
  return @($list | Where-Object { $_.members.Count })
}

# $Rows: hashtable id -> scan row, or $null while nothing is scanned.
# state: notscanned | unavailable | off | on | partial. chip: count (only when partial) or verified | experimental | missing | notscanned.
function Get-SwitchState($Switch,$Rows,$Checked) {
  $total = $Switch.members.Count
  if ($null -eq $Rows) { return [pscustomobject]@{state='notscanned';chip='notscanned';on=0;usable=0;total=$total} }
  $usable = @($Switch.members | Where-Object { Test-WindowUsable $Rows[$_] })
  $on = @($usable | Where-Object { $Checked[$_] })
  $state = if (!$usable.Count) { 'unavailable' } elseif (!$on.Count) { 'off' } elseif ($on.Count -eq $usable.Count) { 'on' } else { 'partial' }
  $chip = if ($state -ceq 'partial') { 'count' } elseif ($state -ceq 'unavailable') { 'missing' }
    elseif (@($usable | Where-Object { $Rows[$_].status -ceq 'Experimental' }).Count) { 'experimental' } else { 'verified' }
  return [pscustomobject]@{state=$state;chip=$chip;on=$on.Count;usable=$usable.Count;total=$total}
}

# A click: anything short of all on becomes all on, all on becomes all off. Never back to partial. Returns a new table.
function Step-Switch($Switch,$Rows,$Checked) {
  $state = Get-SwitchState $Switch $Rows $Checked
  $result = @{}
  foreach ($key in $Checked.Keys) { $result[$key] = $Checked[$key] }
  if ($state.state -cin 'notscanned','unavailable') { return $result }
  $target = $state.state -cne 'on'
  foreach ($id in $Switch.members) { if (Test-WindowUsable $Rows[$id]) { $result[$id] = $target } }
  return $result
}

# "Turn on all verified": the Verified members of every switch the catalog counts in "all". Experimental and missing members stay as they are chosen. Nothing else changes.
function Set-AllVerified($Switches,$Rows,$Checked) {
  $result = @{}
  foreach ($key in $Checked.Keys) { $result[$key] = $Checked[$key] }
  if ($null -eq $Rows) { return $result }
  foreach ($switch in $Switches) {
    if (!$switch.inAll) { continue }
    foreach ($id in $switch.members) { if ($Rows[$id] -and $Rows[$id].status -ceq 'Verified') { $result[$id] = $true } }
  }
  return $result
}

# What was saved is what is on. A saved id that is not usable any more, or whose file changed, is simply not on (as in the old window).
function Get-InitialChecked($Rows,$Saved) {
  $result = @{}
  foreach ($id in $Rows.Keys) {
    $result[$id] = (Test-WindowUsable $Rows[$id]) -and $null -ne $Saved -and $Saved.modules -is [array] -and
      @($Saved.modules | Where-Object { $_.id -ceq $id -and $_.enabled -and $_.sha256 -ceq $Rows[$id].sha256 }).Count -eq 1
  }
  return $result
}

# The rows to save, in catalog order.
function Get-WindowSelection($Catalog,$Rows,$Checked) {
  return @($Catalog.modules | Where-Object { $Rows -and $Rows[$_.id] -and (Test-WindowUsable $Rows[$_.id]) -and $Checked[$_.id] } | ForEach-Object { $Rows[$_.id] })
}

# Counts for the summary line: places (backgrounds), interface parts, and effect switches (the arenas and the boxes), each as on-or-partial out of
# those FOUND in the folder: the same basis as the badge on every switch ("2 of 7").
function Get-WindowCounts($Catalog,$Switches,$Checked,$Rows) {
  $found = { param($ids) @($ids | Where-Object { Test-WindowUsable $Rows[$_] }) }
  $count = { param($ids) @(& $found $ids | Where-Object { $Checked[$_] }).Count }
  $backgrounds = @($Switches | Where-Object kind -ceq 'backgrounds')[0]
  $interface = @($Switches | Where-Object kind -ceq 'interface')[0]
  $effects = @($Switches | Where-Object { $_.effect -and (& $found $_.members).Count })
  $effectsOn = @($effects | Where-Object { (& $count $_.members) -gt 0 }).Count
  return [pscustomobject]@{
    places = if ($backgrounds) { & $count $backgrounds.members } else { 0 }; placesTotal = if ($backgrounds) { (& $found $backgrounds.members).Count } else { 0 }
    parts = if ($interface) { & $count $interface.members } else { 0 }; partsTotal = if ($interface) { (& $found $interface.members).Count } else { 0 }
    effects = $effectsOn; effectsTotal = $effects.Count }
}

# Scan a folder. Returns the checked root and the rows as a table. The caller reports progress; errors go to the caller.
function Invoke-WindowScan([string]$Text,[string]$State,[string]$JavaHome,[scriptblock]$Progress,[string]$CatalogPath = '',[string]$InspectorClasspath = '') {
  $candidate = Resolve-SceneryPackInput $Text
  $rows = @(Get-SceneryInventory $candidate $State $JavaHome $null $null $InspectorClasspath $CatalogPath -FolderCheck 'Full' -Progress $Progress)
  $table = @{}
  foreach ($row in $rows) { $table[$row.id] = $row }
  return [pscustomobject]@{root=$candidate;rows=$table}
}

# Save, with every check the old window made. $Ask is a script block (title, text, kind) returning $true or $false; it is used for the three questions.
# Returns 'saved' or 'cancelled'; any failure is thrown with a message for the status line.
function Invoke-WindowSave {
  param($Catalog,[string]$State,[string]$JavaHome,[string]$FolderText,[string]$Root,$Rows,$Checked,$Saved,[bool]$Smooth,[bool]$UpdateCheck,
    [scriptblock]$Ask,[scriptblock]$Progress,[scriptblock]$Busy = { param($on) })
  $selection = @(Get-WindowSelection $Catalog $Rows $Checked)
  $approved = @()
  # Nothing ticked and the saved pack could not be checked: saving would quietly turn the 4K mods off.
  if (!$selection.Count -and !$Root -and $Saved -and @($Saved.modules | Where-Object enabled).Count) {
    if (!(& $Ask 'Turn 4K mods off?' 'The 4K pack folder was not checked, so saving now turns your 4K mods off. Continue?' 'question')) { return 'cancelled' }
  }
  if ($selection.Count -and (!$Root -or (Resolve-SceneryPackInput $FolderText) -cne $Root)) { throw 'Check the folder again before saving.' }
  # Every picture of a ticked picture-folder module is read again now.
  if (@($selection | Where-Object { $_.PSObject.Properties['folderListing'] }).Count) {
    & $Busy $true
    try { $current = Test-ScenerySelectionCurrent $selection $Root $State $JavaHome $Progress } finally { & $Busy $false }
    if (!$current) { throw 'A picture changed after the last check. Nothing was saved. Press Rescan, review the result, then Save.' }
  }
  foreach ($group in @($selection | Where-Object { $_.status -eq 'Experimental' -and $_.PSObject.Properties['box'] -and !(Test-SceneryConsent $State $_) } | Group-Object box)) {
    $text = (@($group.Group | ForEach-Object { Get-SceneryConsentText $_ (@($Catalog.modules | Where-Object id -ceq $_.id)[0]) }) -join ([Environment]::NewLine + [Environment]::NewLine)) +
      [Environment]::NewLine + [Environment]::NewLine + 'Trust these exact versions?'
    if (!(& $Ask 'Experimental modules' $text 'warning')) { return 'cancelled' }
    $approved += @($group.Group | ForEach-Object { $_.sha256 })
  }
  foreach ($row in $selection) {
    if ($row.status -eq 'Experimental' -and $row.sha256 -cnotin $approved -and !(Test-SceneryConsent $State $row)) {
      if (!(& $Ask 'Experimental module' (Get-SceneryConsentText $row (@($Catalog.modules | Where-Object id -ceq $row.id)[0])) 'warning')) { return 'cancelled' }
      $approved += $row.sha256
    }
    $leaf = @{disc1_scenery='Disc1-4K';later_scenery='Discs2-4-4K';seraphim_arenas='ArenaHD'}[$row.id]
    if ($leaf) { $null = Resolve-SceneryPath (Join-Path $FolderText $leaf) $true }
  }
  $preset = Get-SceneryPreset $selection $Catalog.modules
  $packToSave = if ($Root) { $Root } elseif ($Saved -and $Saved.packRoot -is [string]) { $Saved.packRoot } else { '' }
  Save-SceneryProfile $State $packToSave $selection $approved $preset $Smooth $UpdateCheck
  return 'saved'
}
