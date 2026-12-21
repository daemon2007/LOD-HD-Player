#requires -Version 5.1
param([Parameter(Mandatory)][string]$State,[Parameter(Mandatory)][string]$JavaHome)
$ErrorActionPreference = 'Stop'
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') { throw 'Open HD Backgrounds.cmd with Windows PowerShell in STA mode.' }
. (Join-Path $PSScriptRoot 'Scenery-Configuration.ps1')
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
$form = [Windows.Forms.Form]::new()
$form.Text = 'LOD HD Player  |  HD Backgrounds'
$form.StartPosition = 'CenterScreen'
$form.ClientSize = [Drawing.Size]::new(680,610)
$form.Font = [Drawing.Font]::new('Segoe UI',10)
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false
$form.AutoScaleMode = 'Dpi'
function Add-Control($Kind,$Text,$X,$Y,$Width,$Height) {
  $control = New-Object "Windows.Forms.$Kind"
  $control.SetBounds($X,$Y,$Width,$Height)
  $control.Text = $Text
  $form.Controls.Add($control)
  return $control
}
$null = Add-Control Label 'External field backgrounds by qmqz' 20 18 320 26
$official = Add-Control LinkLabel 'Official 4k download' 350 18 165 26
$mirror = Add-Control LinkLabel 'Backup pending' 524 18 140 26
$mirror.Enabled = $false
$official.Add_LinkClicked({ Start-Process 'https://drive.google.com/drive/folders/1CxU0UhbBCANn4AnsIKWYmYQwGX2cTgZl?usp=drive_link' })
$folder = Add-Control TextBox '' 20 55 435 28
$folder.ReadOnly = $true
$browse = Add-Control Button 'Browse...' 465 52 95 32
$scan = Add-Control Button 'Rescan' 566 52 94 32
$null = Add-Control Label 'Choose the extracted folder containing mods, Disc1-4K and Discs2-4-4K.' 20 90 640 25
$off = Add-Control Button 'Off' 20 124 90 32
$general = Add-Control Button 'General only' 117 124 150 32
$all = Add-Control Button 'All verified versions' 274 124 185 32
$boxes = @()
for ($i=0; $i -lt 10; $i++) {
  $box = Add-Control CheckBox '' 30 (167 + 30*$i) 620 28
  $box.Enabled = $false
  $boxes += $box
}
$status = Add-Control Label 'Select your pack to inspect its modules.' 20 474 640 45
$null = Add-Control Label 'Known pack issue: visible seams in some locations. Large scenes may use more VRAM.' 20 522 650 28
$save = Add-Control Button 'Save' 538 562 122 34
$cancel = Add-Control Button 'Cancel' 410 562 120 34
$cancel.DialogResult = 'Cancel'
$form.CancelButton = $cancel
$save.Enabled = $false
$path = Join-Path $State 'scenery.json'
$saved = $null
if (Test-Path -LiteralPath $path) {
  $saved = Read-SceneryJson $path
  if (!$saved.PSObject.Properties['schemaVersion']) { throw 'A legacy profile is present. Preserve it before configuring a new field profile.' }
  if ($saved.schemaVersion -ne 2) { throw 'Unsupported profile version. Your settings were preserved.' }
  $folder.Text = $saved.packRoot
}
function Show-Inventory {
  foreach ($box in $boxes) { $box.Checked=$false; $box.Enabled=$false; $box.Tag=$null; $box.Text='' }
  $save.Enabled=$false
  $status.Text='Checking JARs offline...'
  $form.UseWaitCursor=$true
  $form.Refresh()
  try {
    $rows = @(Get-SceneryInventory $folder.Text $State $JavaHome)
    for ($i=0; $i -lt $rows.Count; $i++) {
      $row=$rows[$i]
      $box=$boxes[$i]
      $box.Tag=$row
      $label = (Get-Culture).TextInfo.ToTitleCase($row.id.Replace('_',' '))
      if ($row.id -eq 'later_scenery') { $label = 'Discs 2-4 scenery' }
      if ($row.id -eq 'disc1_scenery') { $label = 'Disc 1 scenery' }
      $box.Text = "$($row.group)    /    $label    ($($row.status))"
      $box.Enabled = $row.status -in 'Verified','Experimental'
      $box.Checked = $box.Enabled -and @($saved.modules | Where-Object {
        $_.id -ceq $row.id -and $_.enabled -and $_.sha256 -ceq $row.sha256
      }).Count -eq 1
    }
    $status.Text='Verified matches the bundled fingerprint. Experimental versions require separate approval.'
    $save.Enabled=$true
  } catch { $status.Text=$_.Exception.Message } finally { $form.UseWaitCursor=$false }
}
$browse.Add_Click({
  $dialog = [Windows.Forms.FolderBrowserDialog]::new()
  try {
    $dialog.ShowNewFolderButton=$false
    $dialog.Description='Choose the extracted 4k mod folder'
    if ($dialog.ShowDialog($form) -eq 'OK') { $folder.Text=$dialog.SelectedPath; Show-Inventory }
  } finally { $dialog.Dispose() }
})
$scan.Add_Click({ Show-Inventory })
$off.Add_Click({ foreach ($box in $boxes) { $box.Checked=$false }; $save.Enabled=$true })
$general.Add_Click({ foreach ($box in $boxes) { $box.Checked=($box.Tag.status -eq 'Verified' -and $box.Tag.group -eq 'General') } })
$all.Add_Click({ foreach ($box in $boxes) { $box.Checked=($box.Tag.status -eq 'Verified') } })
$save.Add_Click({
  try {
    $selection=@($boxes | Where-Object Checked | ForEach-Object { $_.Tag })
    $approved=@()
    foreach ($row in $selection) {
      if ($row.status -eq 'Experimental' -and !(Test-SceneryConsent $State $row)) {
        $warning="Unverified $($row.id) can run Java code with your account's permissions. Compatibility is unknown." +
          [Environment]::NewLine + $row.sha256 + [Environment]::NewLine + 'Trust this exact version?'
        if ([Windows.Forms.MessageBox]::Show($form,$warning,'Experimental module','YesNo','Warning','Button2') -ne 'Yes') { return }
        $approved += $row.sha256
      }
      $leaf = @{disc1_scenery='Disc1-4K';later_scenery='Discs2-4-4K'}[$row.id]
      if ($leaf) { $null = Resolve-SceneryPath (Join-Path $folder.Text $leaf) $true }
    }
    $preset = if (!$selection.Count) { 'off' } elseif ($selection.Count -eq 10) { 'complete' }
      elseif ($selection.Count -eq 2 -and !($selection | Where-Object group -ne 'General')) { 'essentials' } else { 'custom' }
    Save-SceneryProfile $State $folder.Text $selection $approved $preset
    $form.DialogResult = 'OK'
  } catch { $status.Text=$_.Exception.Message }
})
$form.Add_Shown({ if ($folder.Text) { Show-Inventory } })
try { [void]$form.ShowDialog() } finally { $form.Dispose() }
