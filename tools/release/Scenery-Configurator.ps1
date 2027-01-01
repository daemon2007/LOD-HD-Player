#requires -Version 5.1
param([Parameter(Mandatory)][string]$State,[Parameter(Mandatory)][string]$JavaHome,[switch]$Classic)
$ErrorActionPreference = 'Stop'
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') { throw 'Open HD Backgrounds.cmd with Windows PowerShell in STA mode.' }
# The new window comes first. -Classic or LOD_HD_CLASSIC_WINDOW=1 forces this classic window, and so does any problem building the new one.
if (!$Classic -and $env:LOD_HD_CLASSIC_WINDOW -cne '1' -and (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'Scenery-Window.ps1'))) {
  $opened = 'fallback'
  try { $opened = & (Join-Path $PSScriptRoot 'Scenery-Window.ps1') -State $State -JavaHome $JavaHome } catch { Write-Host "The new window could not start ($($_.Exception.Message)). Opening the classic window." }
  if ($opened -cne 'fallback') { return }
}
. (Join-Path $PSScriptRoot 'Scenery-Configuration.ps1')
. (Join-Path $PSScriptRoot 'Scenery-Pack.ps1')
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
$form = [Windows.Forms.Form]::new()
$form.Text = 'LOD HD Player  |  HD Backgrounds and Extras'
$form.StartPosition = 'CenterScreen'
$form.ClientSize = [Drawing.Size]::new(714,656)  # set again below, once the catalog says how many columns it needs
$form.Font = [Drawing.Font]::new('Segoe UI',10)
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false
$form.AutoScaleMode = 'Dpi'
$form.AutoScroll = $true
function Add-Control($Kind,$Text,$X,$Y,$Width,$Height) {
  $control = New-Object "Windows.Forms.$Kind"
  $control.SetBounds($X,$Y,$Width,$Height)
  $control.Text = $Text
  $form.Controls.Add($control)
  return $control
}
# The boxes come from the catalog, so a new catalog entry needs no edit here.
$catalog = Read-SceneryJson (Join-Path $PSScriptRoot 'scenery-seed.json')
Assert-SceneryCatalog $catalog
$extraNames = @{
  title_background_4k='Title screen'; hd_markers='Player and location markers'
  save_point_fx='Save point glow'; battle_hud_hd='Battle HUD'; hd_menus='HD menus'; battle_text='Battle text'
  hd_dialogue='HD text and dialogue boxes'; legacy_ui='Chapter titles, Game Over, credits'
  seraphim_arenas='Battle arenas (HD ground and sky)'
}
# Three columns: 4K backgrounds, interface extras, and (only when the catalog has such an entry) field and battle effects.
# The third column and the extra width exist only then, so the window stays as small as it can be.
$kind = @{}
foreach ($entry in $catalog.modules) { $kind[$entry.id] = $entry.category }
$hasEffects = @($catalog.modules | Where-Object { $_.category -ceq 'field' -or $_.category -ceq 'battle' }).Count -gt 0
$dx = if ($hasEffects) { 326 } else { 0 }
$null = Add-Control Label '4K backgrounds and interface mods by qmqz' 18 12 395 24
$official = Add-Control LinkLabel 'Download the official 4K pack' (420 + $dx) 12 275 24
$packLinks = [ordered]@{
  official = 'https://drive.google.com/drive/folders/1CxU0UhbBCANn4AnsIKWYmYQwGX2cTgZl?usp=drive_link'
  googleDrive = 'https://drive.google.com/file/d/116NG_674djfnOzG64J9LFJxvcxrS74uX/view'
  oneDrive = 'https://1drv.ms/u/c/b3012d88a0f49a69/IQCChYJ-1MfYTKGD2Kwjxk19AUSH_IOK_4qnl7ZhiYafLEo?e=VddH4W'
}
$official.Add_LinkClicked({ Start-Process $packLinks.official })
# The same file, shared by qmqz's approval as backups. The official link above stays first. These only open the browser.
if ($hasEffects) {
  $backupText = "Backup downloads, approved by qmqz:$([Environment]::NewLine)Google Drive    OneDrive"
  $backups = Add-Control LinkLabel $backupText (420 + $dx) 40 275 46
  $backups.Name = 'backup_links'
  $backups.LinkArea = New-Object Windows.Forms.LinkArea(0,0)
  $backups.Links.Clear()
  $first = $backupText.IndexOf('Google Drive')
  $second = $backupText.IndexOf('OneDrive')
  [void]$backups.Links.Add($first,12,$packLinks.googleDrive)
  [void]$backups.Links.Add($second,8,$packLinks.oneDrive)
  $backups.Add_LinkClicked({ param($sender,$e) Start-Process ([string]$e.Link.LinkData) })
}
$null = Add-Control Label "Unzip the main archive outside the game. Keep area ZIPs closed. Don't merge folders.$([Environment]::NewLine)Paste or browse to the folder containing mods, Disc1-4K and Discs2-4-4K." 18 40 682 46
$folder = Add-Control TextBox '' 18 89 462 30
$browse = Add-Control Button 'Browse...' 487 86 100 32
$scan = Add-Control Button 'Rescan' 594 86 102 32
if ($hasEffects) {
  $installPack = Add-Control Button (Get-PackLabel) 706 86 320 36
  $installPack.UseMnemonic = $false
  $installPack.Add_Click({ Start-PackDialog $form $folder $status })
}
$null = Add-Control Label "These buttons change the boxes below. General covers the discs. All verified adds matching locations. Both change the backgrounds only; interface extras and effects have their own buttons." 18 126 682 40
$off = Add-Control Button 'Off' 18 168 90 32
$general = Add-Control Button 'General backgrounds only' 115 168 257 32
$all = Add-Control Button 'All verified backgrounds' 379 168 317 32
$null = Add-Control Label '4K backgrounds' 22 206 330 24
$null = Add-Control Label 'Interface extras' 368 206 130 24
# The buttons that select a whole column sit on the header row, so the boxes get the room.
$extras = Add-Control Button 'All verified extras' 502 202 200 28
$effects = $null
if ($hasEffects) {
  $null = Add-Control Label 'Field and battle' 726 206 130 24
  $effects = Add-Control Button 'All verified effects' 860 202 166 28
}
$boxes = @()
$left = 0
$right = 0
$third = 0
foreach ($entry in $catalog.modules) {
  $box = switch ($entry.category) {
    'background' { Add-Control CheckBox '' 22 (232 + 24*$left) 340 24; $left++ }
    'interface' { Add-Control CheckBox '' 368 (232 + 24*$right) 336 24; $right++ }
    default {
      # A module that belongs to a box gets a hidden check box of its own (everything below reads them), and the box itself one visible control.
      if ($entry.PSObject.Properties['box']) { Add-Control CheckBox '' 0 0 10 10 } else { Add-Control CheckBox '' 726 (232 + 24*$third) 300 24; $third++ }
    }
  }
  $box.Name = $entry.id
  $box.Enabled = $false
  if ($entry.PSObject.Properties['box']) { $box.Visible = $false }
  $boxes += $box
}
# One visible control per box, in the catalog's order, under the single field and battle modules. Ticking it ticks every member that can be used.
$boxControls = @()
$boxMembers = @{}
if ($catalog.PSObject.Properties['boxes']) {
  foreach ($def in $catalog.boxes) {
    $control = Add-Control CheckBox $def.label 726 (232 + 24*$third) 300 24
    $third++
    $control.Name = 'box_' + $def.id
    $control.Enabled = $false
    $control.Tag = $def
    $members = @($catalog.modules | Where-Object { $_.PSObject.Properties['box'] -and $_.box -ceq $def.id } | ForEach-Object { $_.id })
    $boxMembers[$def.id] = @($boxes | Where-Object { $_.Name -cin $members })
    $boxControls += $control
  }
}
$toolTip = New-Object Windows.Forms.ToolTip
$extraBoxes = @($boxes | Where-Object { $kind[$_.Name] -ceq 'interface' })
$effectBoxes = @($boxes | Where-Object { $kind[$_.Name] -cne 'background' -and $kind[$_.Name] -cne 'interface' })
# The 'All verified effects' button leaves out boxes the catalog marks inAll false (large or heavier ones, which stay a deliberate choice).
$allEffectBoxes = @($effectBoxes | Where-Object {
  $entry = @($catalog.modules | Where-Object id -ceq $_.Name)[0]
  !$entry.PSObject.Properties['box'] -or !($catalog.boxes | Where-Object { $_.id -ceq $entry.box -and $_.PSObject.Properties['inAll'] -and !$_.inAll })
})
# Field and battle effects are counted by what the player sees: the single modules and the boxes, not every member.
$singleEffects = @($effectBoxes | Where-Object { $name = $_.Name; !@($catalog.modules | Where-Object { $_.id -ceq $name -and $_.PSObject.Properties['box'] }).Count })
$effectUnitCount = $singleEffects.Count + $boxControls.Count
# Under the extras: 60 FPS and 120 FPS with their note, then (everything below the columns) the summary, status, notes and buttons. The window grows only when the columns need it
# and stays under 720 px high, so it fits a 1366x768 screen at 100%. The left column (ten boxes) already reaches y=472.
$fpsTop = 232 + 24*[Math]::Max($right,5) + 4
$noteTop = $fpsTop + 24
$summaryTop = [Math]::Max(478, [Math]::Max($noteTop + 50, 232 + 24*$third + 6))
$shift = $summaryTop - 478
$form.ClientSize = [Drawing.Size]::new(714 + $dx, 656 + $shift)
$fps = Add-Control CheckBox '60 FPS (Experimental)' 368 $fpsTop 162 24
$fps.Name = 'smooth_battles'
$fps120 = Add-Control CheckBox '120 FPS (Experimental)' 534 $fpsTop 170 24
$fps120.Name = 'smooth_battles_120'
$null = Add-Control Label 'Smoother HD battles only. 120 FPS needs a 120 Hz screen and a fast PC. Turn off if you see problems.' 368 $noteTop 336 48
# HD Effects sits in the free room in column 3 when three columns are shown, or under the background boxes (still above the summary) in the two-column window.
$hdEffectsX = if ($hasEffects) { 726 } else { 22 }
$hdEffectsW = if ($hasEffects) { 300 } else { 340 }
$hdEffectsTop = if ($hasEffects) { [Math]::Max($fpsTop, 232 + 24*$third + 4) } else { 232 + 24*$left + 3 }
$hdEffects = Add-Control CheckBox 'HD Effects' $hdEffectsX $hdEffectsTop $hdEffectsW 24
$hdEffects.Name = 'hd_effects'
$hdEffects.Checked = $true
$toolTip.SetToolTip($hdEffects, 'Sharper spell and battle effects. No pack needed.')
$hdEffectsNote = $null
if ($hasEffects) {
  $hdEffectsNote = Add-Control Label 'Sharper spell and battle effects. No pack needed.' 726 ($hdEffectsTop + 24) 300 44
  $hdEffectsNote.Name = 'hd_effects_note'
}
$summary = Add-Control Label '' 18 $summaryTop (680 + $dx) 25
$status = Add-Control TextBox '' 18 (504 + $shift) (678 + $dx) 54
$status.Multiline=$true
$status.ReadOnly=$true
$status.ScrollBars='Vertical'
$status.Text='Choose a pack folder to check it offline.'
$null = Add-Control Label "More selections mean more files to check at launch. Large scenes may use more graphics memory. You may see seams in some scenes. Interface extras and effects are used only in Play HD, never saved into a game." 18 (562 + $shift) (682 + $dx) 44
$thanks = Add-Control LinkLabel 'Thank you, qmqz' 18 (619 + $shift) 200 24
$thanks.Name = 'thanks_link'
# On the bottom row, beside the thank-you link: the window does not grow for it
$updateCheck = Add-Control CheckBox 'Tell me about new versions' 228 (619 + $shift) 214 24
$updateCheck.Name = 'update_check'
$updateCheck.Checked = $true
$save = Add-Control Button 'Save' (574 + $dx) (612 + $shift) 122 34
$cancel = Add-Control Button 'Cancel' (446 + $dx) (612 + $shift) 120 34
$cancel.DialogResult = 'Cancel'
$form.CancelButton = $cancel
# root is the checked folder that may be saved, and typing in the folder box clears it. lastRoot is the folder the ticks on screen belong to.
$ui=@{dirty=$false; loading=$false; root=''; lastRoot=''; scanned=$false; changed=$false}
# The picture check's progress line, used by Rescan and by Save. The window ignores input meanwhile.
$progress = { param($done,$total) $status.Text = "Checking battle arena pictures: $done of $total files..."; $status.Refresh(); [Windows.Forms.Application]::DoEvents() }
# Save needs a checked pack folder only when a pack box is ticked. 60 FPS and "everything off" need no folder.
function Update-SaveEnabled {
  # A folder that was typed or pasted and not checked yet cannot be saved (an emptied box can, after the question); otherwise ticks need a scan.
  $needsScan = $ui.changed -and $folder.Text.Trim() -and !$ui.scanned
  $save.Enabled = !$needsScan -and ((!@($boxes | Where-Object Checked).Count) -or $ui.scanned)
}
function Update-Summary {
  $checked = @($boxes | Where-Object Checked)
  $extraCount = @($checked | Where-Object { $kind[$_.Name] -ceq 'interface' }).Count
  $effectCount = @($checked | Where-Object { $kind[$_.Name] -cne 'background' -and $kind[$_.Name] -cne 'interface' }).Count
  Sync-BoxControls
  $effectUnits = @($singleEffects | Where-Object Checked).Count + @($boxControls | Where-Object { $_.CheckState -cne 'Unchecked' }).Count
  $summary.Text=Get-ScenerySummary ($checked.Count - $extraCount - $effectCount) $extraCount ($boxes.Count - $extraBoxes.Count - $effectBoxes.Count) $extraBoxes.Count $effectUnits $effectUnitCount
}
# Each box control mirrors its members: ticked when every usable member is ticked, a square when only some are, off when none is. The label says how many
# of the box's modules were found, and the tool tip lists them.
function Sync-BoxControls {
  foreach ($control in $boxControls) {
    $members = @($boxMembers[$control.Tag.id])
    $usable = @($members | Where-Object { $_.Tag -and $_.Tag.status -in 'Verified','Experimental' })
    $ticked = @($usable | Where-Object Checked)
    $control.CheckState = if ($ticked.Count -eq 0) { 'Unchecked' } elseif ($ticked.Count -eq $usable.Count) { 'Checked' } else { 'Indeterminate' }
    $scanned = @($members | Where-Object Tag).Count -gt 0
    # The row status, not .Enabled: a control inside a disabled form (the scan disables the form) reads as disabled.
    $control.Enabled = $usable.Count -gt 0
    $control.Text = if (!$scanned) { $control.Tag.label } elseif ($members.Count -gt 1) { "$($control.Tag.label)  ($($usable.Count) of $($members.Count))" } else { "$($control.Tag.label)  ($($members[0].Tag.status))" }
    $names = @($members | ForEach-Object { $entry = $_.Tag; if ($entry) { "$($entry.id): $($entry.status)" } else { "$($_.Name)" } })
    $toolTip.SetToolTip($control, ($names -join [Environment]::NewLine))
  }
}
function Set-Choices([bool]$Enabled) {
  $general.Enabled=$all.Enabled=$extras.Enabled=$Enabled
  if ($effects) { $effects.Enabled=$Enabled }
  foreach ($box in $boxes) { $box.Enabled=$Enabled -and $box.Tag.status -in 'Verified','Experimental' }
}
Set-Choices $false
foreach ($box in $boxes) {
  $box.Add_CheckedChanged({ if (!$ui.loading) { $ui.dirty=$true; Update-Summary; Update-SaveEnabled } })
}
$fps.Add_CheckedChanged({
  if (!$ui.loading -and $fps.Checked) {
    $ui.loading = $true
    $fps120.Checked = $false
    $ui.loading = $false
  }
  if (!$ui.loading) { $ui.dirty = $true }
})
$fps120.Add_CheckedChanged({
  if (!$ui.loading -and $fps120.Checked) {
    $ui.loading = $true
    $fps.Checked = $false
    $ui.loading = $false
  }
  if (!$ui.loading) { $ui.dirty = $true }
})
$hdEffects.Add_CheckedChanged({ if (!$ui.loading) { $ui.dirty = $true } })
$path = Join-Path $State 'scenery.json'
$saved = $null
if (Test-Path -LiteralPath $path) {
  $saved = Read-SceneryJson $path
  if (!$saved.PSObject.Properties['schemaVersion']) { throw 'A legacy profile is present. Preserve it before configuring a new field profile.' }
  if ($saved.schemaVersion -ne 2) { throw 'Unsupported profile version. Your settings were preserved.' }
  $folder.Text = $saved.packRoot
  $ui.loading = $true
  $fps.Checked = Get-SmoothBattles $saved
  $fps120.Checked = Get-SmoothBattles120 $saved
  $hdEffects.Checked = Get-HdEffects $saved
  $ui.loading = $false
  $updateCheck.Checked = Get-UpdateCheck $saved
}
Update-SaveEnabled
function Show-Inventory {
  if (!(Confirm-SceneryRescan $ui.dirty {
    param($question)
    [Windows.Forms.MessageBox]::Show($form,$question,'Discard changes?','YesNo','Question','Button2') -eq 'Yes'
  })) {
    # Put the folder of the last check back with its ticks. Without one, the box keeps what was typed and stays unchecked.
    if ($ui.lastRoot) {
      $ui.loading=$true
      $folder.Text=$ui.lastRoot
      $ui.loading=$false
      $ui.root=$ui.lastRoot
      $ui.scanned=$true
      $ui.changed=$false
      Set-Choices $true
    }
    Update-SaveEnabled
    $status.Text='Your selections were kept.'
    Update-Summary
    return
  }
  $ui.loading=$true
  $ui.dirty=$false
  $ui.root=''
  $ui.lastRoot=''
  Set-Choices $false
  $summary.Text=''
  foreach ($box in $boxes) { $box.Checked=$false; $box.Enabled=$false; $box.Tag=$null; $box.Text='' }
  $ui.scanned=$false
  Update-SaveEnabled
  $status.Text='Checking JARs offline...'
  $form.UseWaitCursor=$true
  $form.Refresh()
  # Every picture file of a module folder is hashed here (a few seconds). The status line counts the files ($progress, defined above).
  $form.Enabled=$false
  try {
    $candidate=Resolve-SceneryPackInput $folder.Text
    $rows = @(Get-SceneryInventory $candidate $State $JavaHome -FolderCheck 'Full' -Progress $progress)
    $folder.Text=$candidate
    $ui.root=$candidate
    foreach ($row in $rows) {
      $box = @($boxes | Where-Object Name -ceq $row.id)[0]
      $box.Tag=$row
      $label = (Get-Culture).TextInfo.ToTitleCase($row.id.Replace('_',' '))
      if ($row.id -eq 'later_scenery') { $label = 'Discs 2-4 scenery' }
      if ($row.id -eq 'disc1_scenery') { $label = 'Disc 1 scenery' }
      if ($extraNames.ContainsKey($row.id)) { $label = $extraNames[$row.id] }
      $box.Text = if ($kind[$row.id] -cne 'background') { "$label  ($($row.status))" } else { "$($row.group)  /  $label  ($($row.status))" }
      $box.Enabled = $row.status -in 'Verified','Experimental'
      $box.Checked = ($row.status -in 'Verified','Experimental') -and @($saved.modules | Where-Object {
        $_.id -ceq $row.id -and $_.enabled -and $_.sha256 -ceq $row.sha256
      }).Count -eq 1
    }
    Set-Choices $true
    Update-Summary
    $status.Text='Verified files match the versions checked with Player. Experimental files need your approval. Missing files cannot be selected.'
    $ui.scanned=$true
    $ui.lastRoot=$candidate
    $ui.changed=$false
    Update-SaveEnabled
  } catch { $status.Text=$_.Exception.Message } finally { $form.Enabled=$true; $form.UseWaitCursor=$false; $ui.loading=$false }
}
function Select-PackFolder { return Select-SceneryPackFolder $form.Handle $form }
$folder.Add_TextChanged({
  if ($ui.loading) { return }
  Set-Choices $false
  $ui.scanned=$false
  $ui.root=''
  $ui.changed=$true
  Update-SaveEnabled
  if ($folder.Text.Trim()) {
    $summary.Text='Press Enter or Rescan to check this folder before saving.'
    $status.Text='Press Enter or Rescan to check the folder first. Saving stays off until then.'
  } else {
    $summary.Text=''
    $status.Text='Previous selections cannot be used until the folder is checked.'
  }
})
$folder.Add_KeyDown({
  if ($_.KeyCode -eq 'Enter') { $_.SuppressKeyPress=$true; Show-Inventory }
})
$browse.Add_Click({
  $selected=Select-PackFolder
  if ($selected) { $folder.Text=$selected; Show-Inventory }
})
$scan.Add_Click({ Show-Inventory })
$off.Add_Click({
  foreach ($box in $boxes) { $box.Checked=$false }
  $fps.Checked=$false
  $fps120.Checked=$false
  $hdEffects.Checked=$false
  $ui.dirty=$true
  Update-SaveEnabled
  Update-Summary
})
# General and All verified change backgrounds only. The extras have their own button.
$general.Add_Click({ foreach ($box in $boxes) { if ($kind[$box.Name] -ceq 'background') { $box.Checked=($box.Tag.status -eq 'Verified' -and $box.Tag.group -eq 'General') } } })
$all.Add_Click({ foreach ($box in $boxes) { if ($kind[$box.Name] -ceq 'background') { $box.Checked=($box.Tag.status -eq 'Verified') } } })
$extras.Add_Click({ foreach ($box in $extraBoxes) { $box.Checked=($box.Tag.status -eq 'Verified') } })
if ($effects) { $effects.Add_Click({ foreach ($box in $effectBoxes) { $box.Checked=($box.Tag.status -eq 'Verified' -and $box -in $allEffectBoxes) } }) }
foreach ($control in $boxControls) {
  $control.Add_Click({
    param($sender)
    if ($ui.loading) { return }
    # Anything short of "all ticked" becomes all ticked; a fully ticked box is switched off.
    $members = @($boxMembers[$sender.Tag.id] | Where-Object { $_.Tag -and $_.Tag.status -in 'Verified','Experimental' })
    $on = @($members | Where-Object { !$_.Checked }).Count -gt 0
    foreach ($member in $members) { $member.Checked = $on }
    Sync-BoxControls
  })
}
$save.Add_Click({
  try {
    $selection=@($boxes | Where-Object Checked | ForEach-Object { $_.Tag })
    $approved=@()
    # Nothing ticked and the saved pack could not be checked: saving would quietly turn the 4K mods off.
    if (!$selection.Count -and !$ui.root -and $saved -and @($saved.modules | Where-Object enabled).Count) {
      $turnOff='The 4K pack folder was not checked, so saving now turns your 4K mods off. Continue?'
      if ([Windows.Forms.MessageBox]::Show($form,$turnOff,'Turn 4K mods off?','YesNo','Question','Button2') -ne 'Yes') { return }
    }
    if ($selection.Count -and (!$ui.root -or (Resolve-SceneryPackInput $folder.Text) -cne $ui.root)) {
      throw 'Check the folder again before saving.'
    }
    # Every picture of a ticked picture-folder module is read again now, with the same progress line as Rescan.
    if (@($selection | Where-Object { $_.PSObject.Properties['folderListing'] }).Count) {
      $form.Enabled=$false
      $form.UseWaitCursor=$true
      try {
        $status.Text='Checking battle arena pictures...'
        $status.Refresh()
        $current = Test-ScenerySelectionCurrent $selection $ui.root $State $JavaHome $progress
      } finally { $form.Enabled=$true; $form.UseWaitCursor=$false }
      if (!$current) { throw 'A picture changed after the last check. Nothing was saved. Press Rescan, review the result, then Save.' }
    }
    # The unapproved modules of one box are asked about in one window: each is listed with its own SHA-256, and each keeps its own receipt.
    foreach ($group in @($selection | Where-Object { $_.status -eq 'Experimental' -and $_.PSObject.Properties['box'] -and !(Test-SceneryConsent $State $_) } | Group-Object box)) {
      $text = (@($group.Group | ForEach-Object { Get-SceneryConsentText $_ (@($catalog.modules | Where-Object id -ceq $_.id)[0]) }) -join ([Environment]::NewLine + [Environment]::NewLine)) +
        [Environment]::NewLine + [Environment]::NewLine + 'Trust these exact versions?'
      if ([Windows.Forms.MessageBox]::Show($form,$text,'Experimental modules','YesNo','Warning','Button2') -ne 'Yes') { return }
      $approved += @($group.Group | ForEach-Object { $_.sha256 })
    }
    foreach ($row in $selection) {
      if ($row.status -eq 'Experimental' -and $row.sha256 -cnotin $approved -and !(Test-SceneryConsent $State $row)) {
        $warning = Get-SceneryConsentText $row (@($catalog.modules | Where-Object id -ceq $row.id)[0])
        if ([Windows.Forms.MessageBox]::Show($form,$warning,'Experimental module','YesNo','Warning','Button2') -ne 'Yes') { return }
        $approved += $row.sha256
      }
      $leaf = @{disc1_scenery='Disc1-4K';later_scenery='Discs2-4-4K';seraphim_arenas='ArenaHD'}[$row.id]
      if ($leaf) { $null = Resolve-SceneryPath (Join-Path $folder.Text $leaf) $true }
    }
    $preset = Get-SceneryPreset $selection $catalog.modules
    $packToSave = if ($ui.root) { $ui.root } elseif ($saved -and $saved.packRoot -is [string]) { $saved.packRoot } else { '' }
    Save-SceneryProfile $State $packToSave $selection $approved $preset $fps.Checked $updateCheck.Checked $fps120.Checked $hdEffects.Checked
    # The profile is already written. Nothing about the card may undo that, so any drawing error falls back to the plain message.
    $shown = $false
    if ((Get-SaveNotice $selection) -eq 'card') {
      try { Show-ThanksCard $true; $shown = $true } catch { }
    }
    if (!$shown) { Show-SavedMessage }
    $form.DialogResult = 'OK'
  } catch { $status.Text=$_.Exception.Message }
})
function Show-SavedMessage {
  $null=[Windows.Forms.MessageBox]::Show($form,'Settings saved. Open Play HD to start the game.','HD Backgrounds and Extras','OK','Information')
}
function Show-ThanksCard([bool]$AfterSave) {
  $card = New-ThankYouCard $AfterSave $null
  try { [void]$card.ShowDialog($form) } finally { $card.Dispose() }
}
$thanks.Add_LinkClicked({ try { Show-ThanksCard $false } catch { $status.Text='Could not show the thank-you card.' } })
$form.Add_Shown({ if ($folder.Text) { Show-Inventory } })
try { [void]$form.ShowDialog() } finally { $form.Dispose() }
