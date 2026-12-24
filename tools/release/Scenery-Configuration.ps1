#requires -Version 5.1
# Shared by the offline configurator and the HD launch path.
function Resolve-SceneryPackInput([string]$Text) {
  # Explorer's Copy as path includes quotes. Never normalize traversal first.
  $candidate = $Text.Trim()
  if ($candidate -match '^"([^"]+)"$') { $candidate=$Matches[1] }
  if (!$candidate) { throw 'Paste the extracted pack folder or choose Browse.' }
  $root = Resolve-SceneryPath $candidate $true
  if ((Split-Path $root -Leaf) -in 'mods','Disc1-4K','Discs2-4-4K' -and
      !(Test-Path -LiteralPath (Join-Path $root 'mods') -PathType Container)) {
    throw "Choose the parent folder: $(Split-Path $root -Parent)"
  }
  return $root
}

# The owner excluded five mods that change characters, models or combat. They are not
# supported here, whatever a catalog says, and are matched by ID and by entry class.
function Assert-SceneryCatalog($Seed) {
  # Column 1 of the window holds 'background', column 2 'interface', and column 3 'field' and 'battle' (only drawn when the catalog has such an entry).
  $categories = @('background','interface','field','battle')
  # The five character and combat mods, MorphFX (needs the excluded BattleActors), the pack's villager mods, DartCart and MenuDetails are never offered.
  $excludedIds = @('party_field','seles_dart_model','seles_dart','battle_actors','combat_contact','morph_fx','dart_cart','menu_details',
    'seles_residents','donau_residents','fletz_residents','disc1_npcs','later_npcs')
  $excludedProviders = @('seraphim.party.PartyField','seraphim.dart.GlobalDart','seraphim.seles.character.SelesDart','seraphim.actors.BattleActors','seraphim.contact.CombatContact',
    'seraphim.morphs.MorphFX','seraphim.expansion.dartcart.DartCart','seraphim.menudetails.MenuDetails','seraphim.seles.residents.Residents',
    'seraphim.donau.residents.Residents','seraphim.fletz.residents.Residents','seraphim.disc1.npcs.Disc1Npcs','seraphim.later.npcs.LaterNpcs')
  if ($null -eq $Seed -or $Seed.revision -ne 2 -or $Seed.modules -isnot [array] -or !$Seed.modules.Count) {
    throw 'Unexpected scenery seed catalog.'
  }
  # Optional boxes: one window control that switches several modules together. Each module keeps its own fingerprint, consent and check.
  # 'box' names a box, 'optional' means a missing, changed or unapproved file is skipped by name instead of failing the whole profile
  # (it is still never loaded), and 'together' names a set that is skipped or kept as a whole. Entries without these keep the old behaviour.
  $boxIds = @{}
  if ($Seed.PSObject.Properties['boxes']) {
    if ($Seed.boxes -isnot [array]) { throw 'Unexpected scenery seed catalog: invalid boxes.' }
    foreach ($box in $Seed.boxes) {
      if ($box.id -isnot [string] -or $box.id -cnotmatch '\A[a-z][a-z0-9_]*\z' -or $boxIds.ContainsKey($box.id) -or
          $box.label -isnot [string] -or $box.label.Length -lt 1 -or $box.label.Length -gt 60 -or $box.label -match '[\x00-\x1f]' -or
          ($box.PSObject.Properties['inAll'] -and $box.inAll -isnot [bool])) {
        throw 'Unexpected scenery seed catalog: invalid box.'
      }
      $boxIds[$box.id] = 0
    }
  }
  $ids = @{}
  $togetherBox = @{}
  foreach ($entry in $Seed.modules) {
    if ($entry.id -isnot [string] -or $entry.id -cnotmatch '\A[a-z][a-z0-9_]*\z') { throw 'Unexpected scenery seed catalog: invalid ID.' }
    if ($ids.ContainsKey($entry.id)) { throw "Unexpected scenery seed catalog: duplicate ID $($entry.id)." }
    $ids[$entry.id] = $true
    if ($entry.id -cin $excludedIds -or $entry.provider -cin $excludedProviders) {
      throw "Unexpected scenery seed catalog: $($entry.id) is not a supported mod."
    }
    if ($entry.provider -isnot [string] -or $entry.provider -cnotmatch '\A[A-Za-z_][A-Za-z0-9_]*(\.[A-Za-z_][A-Za-z0-9_]*)+\z') {
      throw "Unexpected scenery seed catalog: invalid entry class for $($entry.id)."
    }
    if ($entry.group -isnot [string] -or !$entry.group) { throw "Unexpected scenery seed catalog: missing group for $($entry.id)." }
    if ($entry.category -isnot [string] -or $entry.category -cnotin $categories) {
      throw "Unexpected scenery seed catalog: unknown category for $($entry.id)."
    }
    if ($entry.sha256 -isnot [string] -or $entry.sha256 -cnotmatch '\A[0-9a-f]{64}\z') {
      throw "Unexpected scenery seed catalog: invalid SHA-256 for $($entry.id)."
    }
    if ($entry.PSObject.Properties['name'] -and ($entry.name -isnot [string] -or $entry.name -cnotmatch '\A[A-Za-z0-9 ]{1,40}\z')) {
      throw "Unexpected scenery seed catalog: invalid name for $($entry.id)."
    }
    if ($entry.PSObject.Properties['optional'] -and $entry.optional -isnot [bool]) { throw "Unexpected scenery seed catalog: invalid optional flag for $($entry.id)." }
    if ($entry.PSObject.Properties['box']) {
      if ($entry.box -isnot [string] -or !$boxIds.ContainsKey($entry.box) -or $entry.category -cin 'background','interface') {
        throw "Unexpected scenery seed catalog: invalid box for $($entry.id)."
      }
      $boxIds[$entry.box]++
    }
    if ($entry.PSObject.Properties['together']) {
      if ($entry.together -isnot [string] -or $entry.together -cnotmatch '\A[a-z][a-z0-9_]*\z' -or !$entry.PSObject.Properties['box'] -or
          !($entry.PSObject.Properties['optional'] -and $entry.optional)) {
        throw "Unexpected scenery seed catalog: invalid together set for $($entry.id)."
      }
      if ($togetherBox.ContainsKey($entry.together) -and $togetherBox[$entry.together] -cne $entry.box) {
        throw "Unexpected scenery seed catalog: together set $($entry.together) spans two boxes."
      }
      $togetherBox[$entry.together] = $entry.box
    }
    if ($entry.PSObject.Properties['folder']) {
      # A picture folder that belongs to the module: leaf name plus the exact list 'Folder/File.png|bytes|sha256'.
      $folder = $entry.folder
      if ($folder.leaf -isnot [string] -or $folder.leaf -cnotmatch '\A[A-Za-z0-9_-]+\z' -or $folder.list -isnot [array] -or
          !$folder.list.Count -or $folder.files -ne $folder.list.Count) {
        throw "Unexpected scenery seed catalog: invalid folder block for $($entry.id)."
      }
      $names = @{}
      foreach ($line in $folder.list) {
        if ($line -isnot [string] -or $line -cnotmatch '\A[A-Za-z0-9_-]+/[A-Za-z0-9_.-]+\|[0-9]+\|[0-9a-f]{64}\z') {
          throw "Unexpected scenery seed catalog: invalid folder entry for $($entry.id)."
        }
        $name = $line.Split('|')[0]
        if ($names.ContainsKey($name)) { throw "Unexpected scenery seed catalog: duplicate folder file for $($entry.id)." }
        $names[$name] = $true
      }
    }
  }
  foreach ($boxId in $boxIds.Keys) { if (!$boxIds[$boxId]) { throw "Unexpected scenery seed catalog: box $boxId has no module." } }
}

# Checks the picture folder of a module against the catalog list. Mode 'Full' hashes every file; 'Names' checks only the exact
# set of names and sizes. Both refuse links and hold every file open for reading (writers denied) when $Locks is given.
# Returns listing (digest of names and sizes) and, in Full mode, content (digest of names, sizes and hashes).
function Get-SceneryFolderState([string]$Root,$Folder,[string]$Mode,$Locks,[scriptblock]$Progress) {
  $path = Join-Path $Root $Folder.leaf
  if (!(Test-Path -LiteralPath $path -PathType Container)) { return [pscustomobject]@{present=$false} }
  $dir = Resolve-SceneryPath $path $true
  $expected = @{}
  foreach ($line in $Folder.list) { $f = $line.Split('|'); $expected[$f[0]] = @{size=[long]$f[1];sha=$f[2]} }
  $actual = [Collections.Generic.List[object]]::new()
  $extra = [Collections.Generic.List[string]]::new()
  foreach ($item in @(Get-ChildItem -LiteralPath $dir -Recurse -Force)) {
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Linked scenery path: $($item.FullName)" }
    $relative = $item.FullName.Substring($dir.Length + 1).Replace('\','/')
    if ($item.PSIsContainer) {
      if ($relative -cnotin 'Sky','Surface') { $extra.Add($relative + '/|dir') }
    } else { $actual.Add([pscustomobject]@{name=$relative;size=[long]$item.Length;path=$item.FullName}) }
  }
  $listingLines = [Collections.Generic.List[string]]::new()
  foreach ($file in $actual) { $listingLines.Add($file.name + '|' + $file.size) }
  foreach ($name in $extra) { $listingLines.Add($name) }
  $listingArray = $listingLines.ToArray()
  [Array]::Sort($listingArray,[StringComparer]::Ordinal)
  $expectedLines = foreach ($name in $expected.Keys) { $name + '|' + $expected[$name].size }
  $expectedArray = @($expectedLines)
  [Array]::Sort($expectedArray,[StringComparer]::Ordinal)
  $listingMatches = ($listingArray -join "`n") -ceq ($expectedArray -join "`n")
  $result = [ordered]@{present=$true;listing=(Get-SceneryTextSha256 ($listingArray -join "`n"));listingMatches=$listingMatches}
  $handles = [Collections.Generic.List[IO.FileStream]]::new()
  try {
    $contentLines = [Collections.Generic.List[string]]::new()
    $contentMatches = $true
    $done = 0
    foreach ($file in ($actual | Sort-Object { $_.name } -CaseSensitive)) {
      $stream = [IO.File]::Open($file.path,'Open','Read','Read')
      $handles.Add($stream)
      if ($Mode -ceq 'Full') {
        $hash = Get-SceneryStreamSha256 $stream
        $contentLines.Add($file.name + '|' + $file.size + '|' + $hash)
        if (!$expected.ContainsKey($file.name) -or $expected[$file.name].sha -cne $hash) { $contentMatches = $false }
        $done++
        if ($Progress) { & $Progress $done $actual.Count }
      }
    }
    if ($Mode -ceq 'Full') {
      $contentArray = $contentLines.ToArray()
      [Array]::Sort($contentArray,[StringComparer]::Ordinal)
      $result.content = Get-SceneryTextSha256 (($contentArray -join "`n") + "`n" + ($extra -join "`n"))
      $result.contentMatches = ($contentMatches -and $listingMatches)
    }
    if ($null -ne $Locks) { foreach ($handle in $handles) { $Locks.Add($handle) }; $handles.Clear() }
  } finally { foreach ($handle in $handles) { $handle.Dispose() } }
  return [pscustomobject]$result
}

function Get-SceneryTextSha256([string]$Text) {
  $sha = [Security.Cryptography.SHA256]::Create()
  try { return [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Text))).Replace('-','').ToLowerInvariant() }
  finally { $sha.Dispose() }
}

function Get-ScenerySummary([int]$Backgrounds,[int]$Extras = 0,[int]$BackgroundTotal = -1,[int]$ExtraTotal = -1,[int]$Effects = 0,[int]$EffectTotal = -1) {
  if ($BackgroundTotal -lt 0 -or $ExtraTotal -lt 0 -or $EffectTotal -lt 0) {
    $seed = Read-SceneryJson (Join-Path $PSScriptRoot 'scenery-seed.json')
    if ($BackgroundTotal -lt 0) { $BackgroundTotal = @($seed.modules | Where-Object category -ceq 'background').Count }
    if ($ExtraTotal -lt 0) { $ExtraTotal = @($seed.modules | Where-Object category -ceq 'interface').Count }
    if ($EffectTotal -lt 0) { $EffectTotal = @($seed.modules | Where-Object { $_.category -ceq 'field' -or $_.category -ceq 'battle' }).Count }
  }
  if (!$Backgrounds -and !$Extras -and !$Effects) {
    if ($EffectTotal -gt 0) { return '0 selected - saving will turn backgrounds off, along with any interface extras and field and battle effects.' }
    return '0 selected - saving will turn backgrounds off, along with any interface extras.'
  }
  if ($EffectTotal -gt 0) { return "$Backgrounds of $BackgroundTotal backgrounds, $Extras of $ExtraTotal interface extras and $Effects of $EffectTotal field and battle effects selected. Save to use them in Play HD." }
  return "$Backgrounds of $BackgroundTotal backgrounds and $Extras of $ExtraTotal interface extras selected. Save to use them in Play HD."
}

# 'off' with nothing, 'custom' when any extra is chosen, otherwise from the backgrounds alone.
function Get-SceneryPreset([object[]]$Selection,[object[]]$Catalog) {
  $chosen = @($Selection | ForEach-Object { $_.id })
  if (!$chosen.Count) { return 'off' }
  if (@($Selection | Where-Object { $_.category -cne 'background' }).Count) { return 'custom' }
  $backgrounds = @($Catalog | Where-Object category -ceq 'background')
  if ($chosen.Count -eq $backgrounds.Count) { return 'complete' }
  $general = @($backgrounds | Where-Object group -ceq 'General' | ForEach-Object { $_.id })
  if ($chosen.Count -eq $general.Count -and !@($chosen | Where-Object { $_ -cnotin $general }).Count) { return 'essentials' }
  return 'custom'
}

# After Save: the thank-you card when at least one 4K pack module is on, otherwise the plain message.
function Get-SaveNotice([object[]]$Selection) {
  if (@($Selection).Count -gt 0) { return 'card' }
  return 'message'
}

# The saved 60 FPS choice. Missing, or anything that is not exactly true, is off.
function Get-SmoothBattles($Settings) {
  if ($null -eq $Settings) { return $false }
  $flag = $Settings.PSObject.Properties['smoothBattles']
  return ($null -ne $flag -and $flag.Value -is [bool] -and $flag.Value)
}

# The saved "tell me about new versions" choice. Missing, or anything that is not exactly false, is on.
function Get-UpdateCheck($Settings) {
  if ($null -eq $Settings) { return $true }
  $flag = $Settings.PSObject.Properties['updateCheck']
  return !($null -ne $flag -and $flag.Value -is [bool] -and !$flag.Value)
}

# The approved thank-you card. Opened from the window's link it leaves out the last line.
function Get-ThankYouCardText([bool]$AfterSave) {
  $art = @'
  __ _  _ __ ___    __ _  ____
 / _` || '_ ` _ \  / _` ||_  /
| (_| || | | | | || (_| | / /
 \__, ||_| |_| |_| \__, |/___|
    |_|               |_|

  ~ * ~  T H A N K   Y O U  ~ * ~

The 4K backgrounds, title screen, menus, text and
dialogue boxes, chapter titles, markers, save point
glow, battle HUD and battle text are all the work of
qmqz, who made them and shared them with the community.

Endiness has never looked this good.

[ Visit qmqz on GitHub ]            [ Close ]
'@
  $text = ($art -replace "\r?\n","`r`n")
  if ($AfterSave) { $text += "`r`n`r`nYour settings are saved. Open Play HD to start the game." }
  return $text
}

# Builds (does not show) the thank-you card. The link opens only when its button is clicked.
# The size comes from the text and the system font scaling, so it stays readable at 100 to 200 percent.
function New-ThankYouCard([bool]$AfterSave,[scriptblock]$OpenLink) {
  Add-Type -AssemblyName System.Windows.Forms
  Add-Type -AssemblyName System.Drawing
  $gold = [Drawing.Color]::FromArgb(236,193,84)
  $dark = [Drawing.Color]::FromArgb(22,18,12)
  $url = 'https://github.com/qmqz'
  $lines = (Get-ThankYouCardText $AfterSave) -split "\r?\n"
  $buttonRow = 0
  for ($n = 0; $n -lt $lines.Count; $n++) { if ($lines[$n] -like '`[ Visit qmqz on GitHub ]*') { $buttonRow = $n } }
  if (!$buttonRow) { throw 'Unexpected thank-you card text.' }
  $art = ($lines[0..($buttonRow - 1)] -join "`r`n").TrimEnd()
  $footer = if ($lines.Count -gt $buttonRow + 1) { ($lines[($buttonRow + 1)..($lines.Count - 1)] -join "`r`n").Trim() } else { '' }
  $font = [Drawing.Font]::new('Consolas',11)
  $form = [Windows.Forms.Form]::new()
  $form.Text = 'Thank you, qmqz'
  $form.Font = $font
  $form.AutoScaleMode = 'Dpi'
  $form.BackColor = $dark
  $form.ForeColor = $gold
  $form.FormBorderStyle = 'FixedDialog'
  $form.MaximizeBox = $false
  $form.MinimizeBox = $false
  $form.ShowInTaskbar = $false
  $form.StartPosition = 'CenterParent'
  $form.AutoSize = $true
  $form.AutoSizeMode = 'GrowAndShrink'
  # Even space on all four sides: the panel fills the form inside this padding.
  $form.Padding = [Windows.Forms.Padding]::new(24)
  $panel = [Windows.Forms.TableLayoutPanel]::new()
  $panel.Dock = 'Fill'
  $panel.AutoSize = $true
  $panel.AutoSizeMode = 'GrowAndShrink'
  $panel.ColumnCount = 1
  $panel.Margin = [Windows.Forms.Padding]::new(0)
  $panel.Padding = [Windows.Forms.Padding]::new(0)
  $panel.BackColor = $dark
  $artLabel = [Windows.Forms.Label]::new()
  $artLabel.Name = 'cardArt'
  $artLabel.AutoSize = $true
  $artLabel.UseMnemonic = $false
  $artLabel.ForeColor = $gold
  $artLabel.BackColor = $dark
  $artLabel.Text = $art
  $artLabel.Margin = [Windows.Forms.Padding]::new(0,0,0,14)
  $panel.Controls.Add($artLabel)
  $row = [Windows.Forms.FlowLayoutPanel]::new()
  $row.AutoSize = $true
  $row.AutoSizeMode = 'GrowAndShrink'
  $row.WrapContents = $false
  $row.BackColor = $dark
  $row.Margin = [Windows.Forms.Padding]::new(0,0,0,14)
  foreach ($spec in @(@('cardVisit','Visit qmqz on GitHub'),@('cardClose','Close'))) {
    $button = [Windows.Forms.Button]::new()
    $button.Name = $spec[0]
    $button.Text = $spec[1]
    $button.UseMnemonic = $false
    $button.AutoSize = $true
    $button.AutoSizeMode = 'GrowAndShrink'
    $button.FlatStyle = 'Flat'
    $button.FlatAppearance.BorderColor = $gold
    $button.BackColor = $dark
    $button.ForeColor = $gold
    $button.Padding = [Windows.Forms.Padding]::new(8,3,8,3)
    $button.Margin = [Windows.Forms.Padding]::new(0,0,28,0)
    $row.Controls.Add($button)
  }
  $panel.Controls.Add($row)
  $footerLabel = [Windows.Forms.Label]::new()
  $footerLabel.Name = 'cardFooter'
  $footerLabel.AutoSize = $true
  $footerLabel.UseMnemonic = $false
  $footerLabel.ForeColor = $gold
  $footerLabel.BackColor = $dark
  $footerLabel.Text = $footer
  $footerLabel.Margin = [Windows.Forms.Padding]::new(0)
  if ($footer) { $panel.Controls.Add($footerLabel) }
  $form.Controls.Add($panel)
  $close = $row.Controls['cardClose']
  $close.DialogResult = 'Cancel'
  $form.CancelButton = $close
  # Enter must never open a web page: Close is the default button and has the first focus.
  $form.AcceptButton = $close
  $visit = $row.Controls['cardVisit']
  $close.TabIndex = 0
  $visit.TabIndex = 1
  $form.ActiveControl = $close
  $open = if ($OpenLink) { $OpenLink } else { { param($address) Start-Process $address } }
  $visit.Add_Click({
    try { & $open $url }
    catch { $footerLabel.Text = "Could not open the link. The address is $url"; if (!$footerLabel.Parent) { $panel.Controls.Add($footerLabel) } }
  }.GetNewClosure())
  return $form
}

function Confirm-SceneryRescan([bool]$Dirty,[scriptblock]$Ask) {
  if (!$Dirty) { return $true }
  return (& $Ask 'Checking the folder again will discard your unsaved selections. Continue?')
}

function Resolve-SceneryPath([string]$Path,[bool]$Directory) {
  if ($Path -notmatch '^[A-Za-z]:[\\/]' -or $Path.Substring(2) -match '[:*?"<>|\x00-\x1f]' -or
      ($Path -split '[\\/]') -contains '..') { throw 'Select a local path without traversal.' }
  $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
  if ($item.PSIsContainer -ne $Directory) { throw "Unexpected scenery path type: $Path" }
  $full = $item.FullName
  while ($item) {
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Linked scenery path: $($item.FullName)" }
    $item = if ($item.PSIsContainer) { $item.Parent } else { $item.Directory }
  }
  return $full
}

function Read-SceneryJson([string]$Path) {
  $file = Resolve-SceneryPath $Path $false
  $json = [IO.File]::ReadAllText($file,[Text.UTF8Encoding]::new($false,$true))
  if ($json.TrimStart() -notmatch '^\{') { throw 'Expected a scenery JSON object.' }
  $json | ConvertFrom-Json -ErrorAction Stop
}

function Write-SceneryJson([string]$Path,$Data) {
  $parent = Resolve-SceneryPath ([IO.Path]::GetDirectoryName($Path)) $true
  $temp = Join-Path $parent ([IO.Path]::GetRandomFileName())
  $bytes = [Text.Encoding]::UTF8.GetBytes(($Data | ConvertTo-Json -Depth 8))
  $out = [IO.File]::Open($temp,'CreateNew','Write','None')
  try {
    try { $out.Write($bytes,0,$bytes.Length); $out.Flush($true) } finally { $out.Dispose() }
    if (Test-Path -LiteralPath $Path) {
      $null = Resolve-SceneryPath $Path $false
      [IO.File]::Replace($temp,$Path,[NullString]::Value)
    } else { [IO.File]::Move($temp,$Path) }
  } finally { if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) } }
}

function Resolve-SceneryInspectorClasspath([string]$ExplicitClasspath) {
  if ($ExplicitClasspath) {
    $item = Get-Item -LiteralPath $ExplicitClasspath -Force -ErrorAction Stop
    return (Resolve-SceneryPath $ExplicitClasspath $item.PSIsContainer)
  }
  $lock = Read-SceneryJson (Join-Path $PSScriptRoot 'runtime-lock.json')
  if ($lock.classpath -isnot [array] -or !$lock.classpath.Count -or
      $lock.classpath[0].role -cne 'engine' -or
      $lock.classpath[0].path -cnotmatch '^lod-game-[0-9a-f]{40}\.jar$') {
    throw 'Missing or invalid engine JAR in runtime-lock.json.'
  }
  $null = Resolve-SceneryPath (Join-Path $PSScriptRoot $lock.classpath[0].path) $false
  return $lock.classpath[0].path
}

function Get-SceneryStreamSha256([IO.Stream]$Stream) {
  $sha = [Security.Cryptography.SHA256]::Create()
  try {
    return [BitConverter]::ToString($sha.ComputeHash($Stream)).Replace('-', '').ToLowerInvariant()
  } finally {
    $sha.Dispose()
  }
}

function Get-SceneryInventory([string]$Pack,[string]$State,[string]$JavaHome,[string[]]$Only,$Locks,[string]$InspectorClasspath,[string]$CatalogPath,[string]$FolderCheck = 'Names',[scriptblock]$Progress) {
  # $FolderCheck 'Full' (Save and rescan) hashes every picture file; 'Names' (launch) checks names, sizes and links and holds the files.
  if ($FolderCheck -cnotin 'Full','Names') { throw 'Unknown folder check.' }
  $root = Resolve-SceneryPath $Pack $true
  $statePath = Resolve-SceneryPath $State $true
  $mods = Resolve-SceneryPath (Join-Path $root 'mods') $true
  $ordinary = Join-Path $statePath 'mods'
  $java = Resolve-SceneryPath (Join-Path $JavaHome 'bin/java.exe') $false
  $cp = Resolve-SceneryInspectorClasspath $InspectorClasspath
  $seedPath = if ($CatalogPath) { $CatalogPath } else { Join-Path $PSScriptRoot 'scenery-seed.json' }
  $seed = Read-SceneryJson $seedPath
  Assert-SceneryCatalog $seed
  $folders = @($mods)
  if (Test-Path -LiteralPath $ordinary) { $folders += Resolve-SceneryPath $ordinary $true }
  $start = [Diagnostics.ProcessStartInfo]::new($java)
  $start.UseShellExecute = $false
  $start.CreateNoWindow = $true
  $start.RedirectStandardOutput = $true
  $start.WorkingDirectory = $PSScriptRoot
  foreach ($key in 'JAVA_TOOL_OPTIONS','_JAVA_OPTIONS','JDK_JAVA_OPTIONS','CLASSPATH') { $start.EnvironmentVariables.Remove($key) }
  # Windows Java launchers can transcode process arguments through the system code page.
  $encoded = foreach ($folder in $folders) { [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($folder)) }
  $quotedCp = if ($cp -match '\s') { '"' + $cp + '"' } else { $cp }
  $start.Arguments = '-Djoml.nounsafe=true -cp ' + $quotedCp + ' legend.game.release.SceneryInspect ' + ($encoded -join ' ')
  $process = [Diagnostics.Process]::Start($start)
  try {
    $lines = $process.StandardOutput.ReadToEnd()
    $process.WaitForExit()
    if ($process.ExitCode) { throw 'Could not inspect mod declarations. Check the mod directories and Java 25 installation.' }
  } finally { $process.Dispose() }
  $records = foreach ($line in $lines.Split([char]10)) {
    if (!$line.Trim()) { continue }
    $fields = $line.TrimEnd([char]13).Split([char]9)
    if ($fields.Count -ne 3) { throw 'Invalid provider inventory.' }
    $path = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($fields[0]))
    [pscustomobject]@{id=$fields[1]; provider=$fields[2]; path=$path; external=([IO.Path]::GetDirectoryName($path) -ieq $mods)}
  }
  foreach ($entry in $seed.modules) {
    if ($Only -and $entry.id -cnotin $Only) { continue }
    $providers = @($records | Where-Object id -EQ $entry.id)
    $matchesExternal = @($providers | Where-Object external)
    $result = [ordered]@{id=$entry.id;group=$entry.group;category=$entry.category;status='Missing';file=$null;sha256=$null}
    foreach ($flag in 'name','box','optional','together') { if ($entry.PSObject.Properties[$flag]) { $result[$flag] = $entry.$flag } }
    if ($matchesExternal.Count -gt 0) {
      $row = $matchesExternal[0]
      $leaf = [IO.Path]::GetFileName($row.path)
      if ($providers.Count -ne 1 -or @($records | Where-Object path -EQ $row.path).Count -ne 1 -or
          (Test-Path -LiteralPath (Join-Path $ordinary $leaf))) {
        $result.status = 'Conflict'
      } elseif ($row.provider -cne $entry.provider -or $row.id -cne $entry.id) {
        $result.status = 'Incompatible'
      } else {
        $file = Resolve-SceneryPath $row.path $false
        $result.file = 'mods\' + $leaf
        if ($null -ne $Locks) {
          $inputFile = [IO.File]::OpenRead($file)
          $Locks.Add($inputFile)
          $result.sha256 = Get-SceneryStreamSha256 $inputFile
        } else {
          $inputFile = [IO.File]::OpenRead($file)
          try { $result.sha256 = Get-SceneryStreamSha256 $inputFile }
          finally { $inputFile.Dispose() }
        }
        $result.status = if ($result.sha256 -ceq $entry.sha256) { 'Verified' } else { 'Experimental' }
        if ($entry.PSObject.Properties['folder']) {
          # The module's picture folder: any difference from the catalog list needs the same consent as a changed JAR.
          # (Not named $state: PowerShell variable names ignore case and $State is this function's parameter.)
          $folderState = $null
          try { $folderState = Get-SceneryFolderState $root $entry.folder $FolderCheck $Locks $Progress } catch { $result.status = 'Conflict'; $result.folderError = $_.Exception.Message }
          if ($folderState -and !$folderState.present) { $result.status = 'Incompatible' }
          elseif ($folderState) {
            $result.folderListing = $folderState.listing
            $ok = $folderState.listingMatches
            if ($FolderCheck -ceq 'Full') { $result.folderContent = $folderState.content; $ok = $ok -and $folderState.contentMatches }
            if (!$ok) { $result.status = 'Experimental'; $result.folderChanged = $true }
          }
        }
      }
    }
    [pscustomobject]$result
  }
}

# The question in the consent window for an Experimental module. A changed JAR (it can run Java code) and changed pictures are
# separate things to approve: when both differ, both are shown, JAR first. $CatalogEntry is the catalog's row for the module.
function Get-SceneryConsentText($Row,$CatalogEntry) {
  $nl = [Environment]::NewLine
  $jarText = "Unverified $($Row.id) can run Java code with your account's permissions. Compatibility is unknown." + $nl + $Row.sha256
  $picturesText = "The pictures of $($Row.id) are not the versions checked with Player (a file is changed, missing or extra). The mod will load them. The game checks only names and sizes again at each start."
  $changed = $Row.PSObject.Properties['folderChanged'] -and $Row.folderChanged
  if ($changed -and $Row.sha256 -cne $CatalogEntry.sha256) { return $jarText + $nl + $nl + $picturesText + $nl + 'Trust this exact version and folder?' }
  if ($changed) { return $picturesText + $nl + 'Trust this exact folder?' }
  return $jarText + $nl + 'Trust this exact version?'
}

# Save re-reads every picture of a ticked module that has a picture folder, so a picture changed after the window was opened (and so
# after Rescan) cannot be saved or approved on the strength of the old check. $true when nothing differs from what the window showed.
function Test-ScenerySelectionCurrent($Selection,[string]$Pack,[string]$State,[string]$JavaHome,[scriptblock]$Progress,[string]$InspectorClasspath = '',[string]$CatalogPath = '') {
  $folderRows = @($Selection | Where-Object { $_.PSObject.Properties['folderListing'] })
  if (!$folderRows.Count) { return $true }
  $extra = @{}
  if ($InspectorClasspath) { $extra.InspectorClasspath = $InspectorClasspath }
  if ($CatalogPath) { $extra.CatalogPath = $CatalogPath }
  $fresh = @(Get-SceneryInventory $Pack $State $JavaHome ([string[]]@($folderRows.id)) -FolderCheck 'Full' -Progress $Progress @extra)
  foreach ($row in $folderRows) {
    $now = @($fresh | Where-Object { $_.id -ceq $row.id })
    if ($now.Count -ne 1) { return $false }
    foreach ($field in 'status','sha256') { if ($now[0].$field -cne $row.$field) { return $false } }
    foreach ($field in 'folderListing','folderContent') {
      $before = if ($row.PSObject.Properties[$field]) { ConvertTo-Json -InputObject $row.$field -Compress } else { '' }
      $after = if ($now[0].PSObject.Properties[$field]) { ConvertTo-Json -InputObject $now[0].$field -Compress } else { '' }
      if ($before -cne $after) { return $false }
    }
  }
  return $true
}

function Test-SceneryConsent([string]$State,$Entry) {
  if ($Entry.status -ne 'Experimental' -or $Entry.id -cnotmatch '^[a-z][a-z0-9_]*$') { return $false }
  $path = Join-Path $State ('scenery-trust\' + $Entry.id + '.json')
  if (!(Test-Path -LiteralPath $path)) { return $false }
  $receipt = Read-SceneryJson $path
  if (!($receipt.policyVersion -eq 1 -and $receipt.id -ceq $Entry.id -and
      $receipt.sha256 -is [string] -and $receipt.sha256 -ceq $Entry.sha256)) { return $false }
  # A module with a picture folder is approved together with the exact folder listing, and with its content when that was hashed.
  if ($Entry.folderListing -and $receipt.folderListing -cne $Entry.folderListing) { return $false }
  if ($Entry.folderContent -and $receipt.folderContent -cne $Entry.folderContent) { return $false }
  return $true
}

function Save-SceneryProfile([string]$State,[string]$Pack,[object[]]$Selection,[string[]]$Approved,[string]$Preset='custom',[bool]$SmoothBattles=$false,[bool]$UpdateCheck=$true) {
  $statePath = Resolve-SceneryPath $State $true
  $settings = [ordered]@{schemaVersion=2;enabled=($Selection.Count -gt 0);packRoot=$Pack;preset=$Preset;smoothBattles=$SmoothBattles;updateCheck=$UpdateCheck;modules=@()}
  $seen = @{}
  foreach ($entry in $Selection) {
    if ($entry.status -cnotin 'Verified','Experimental' -or $entry.id -cnotmatch '\A[a-z][a-z0-9_]*\z' -or
        $entry.sha256 -cnotmatch '\A[0-9a-f]{64}\z' -or $seen.ContainsKey($entry.id)) { throw 'Invalid scenery selection.' }
    $seen[$entry.id] = $true
    if ($entry.status -eq 'Experimental' -and !(Test-SceneryConsent $statePath $entry)) {
      if ($entry.sha256 -cnotin $Approved) { throw "Consent required for $($entry.id)" }
      $trust = Join-Path $statePath 'scenery-trust'
      [void][IO.Directory]::CreateDirectory($trust)
      $receipt = @{id=$entry.id;sha256=$entry.sha256;policyVersion=1;acceptedUtc=[DateTime]::UtcNow.ToString('o')}
      if ($entry.folderListing) { $receipt.folderListing = $entry.folderListing }
      if ($entry.folderContent) { $receipt.folderContent = $entry.folderContent }
      Write-SceneryJson (Join-Path $trust ($entry.id + '.json')) $receipt
    }
    $settings.modules += @{id=$entry.id;file=$entry.file;sha256=$entry.sha256;enabled=$true}
  }
  if ($seen.disc1_scenery) { $settings.disc1 = 'Disc1-4K' }
  if ($seen.later_scenery) { $settings.later = 'Discs2-4-4K' }
  if ($seen.seraphim_arenas) { $settings.arena = 'ArenaHD' }
  Write-SceneryJson (Join-Path $statePath 'scenery.json') $settings
}

function Get-SceneryModuleName($Item) {
  if ($Item.PSObject.Properties['name']) { return $Item.name }
  return $Item.id
}

# One line per skipped optional module, naming it and saying what to do. Shown when Play HD starts.
function Get-ScenerySkippedMessages($Skipped) {
  foreach ($item in @($Skipped)) { "$($item.name) skipped: $($item.reason). Open HD Backgrounds and press Rescan." }
}

function Get-ScenerySelection($Settings,[string]$Pack,[string]$State,[string]$JavaHome,$Locks,[string]$InspectorClasspath,[string]$CatalogPath) {
  if ($Settings.modules -isnot [array]) { throw 'Invalid field scenery profile.' }
  $wanted = @($Settings.modules | Where-Object enabled | ForEach-Object { $_.id })
  # The arena picture folder is accepted only beside the arena module, and only under its own name.
  if ($Settings.PSObject.Properties['arena'] -and ('seraphim_arenas' -cnotin $wanted -or $Settings.arena -cne 'ArenaHD')) {
    throw 'Invalid field scenery profile.'
  }
  $inventory = if ($wanted.Count) { Get-SceneryInventory $Pack $State $JavaHome $wanted $Locks $InspectorClasspath $CatalogPath }
  $seen = @{}
  $skipped = [Collections.Generic.List[object]]::new()
  $selected = foreach ($module in $Settings.modules) {
    if ($module.id -isnot [string] -or $module.enabled -isnot [bool] -or $seen.ContainsKey($module.id)) { throw 'Invalid or duplicate scenery entry.' }
    $seen[$module.id] = $module.enabled
    if (!$module.enabled) { continue }
    $entry = @($inventory | Where-Object id -CEQ $module.id)
    if ($entry.Count -ne 1) { throw "Unsupported scenery provider: $($module.id)" }
    $item = $entry[0]
    $optional = $item.PSObject.Properties['optional'] -and $item.optional
    $changed = $item.status -cnotin 'Verified','Experimental' -or $module.sha256 -isnot [string] -or $item.sha256 -cne $module.sha256
    if ($changed) {
      # An optional module (a member of a box) is left out by name; it is never loaded. Every other module still fails the whole profile.
      if ($optional) {
        $why = if ($item.status -ceq 'Missing') { 'file not found' } elseif ($item.status -cin 'Verified','Experimental') { 'file changed' } else { 'file in conflict' }
        $skipped.Add([pscustomobject]@{id=$item.id;name=(Get-SceneryModuleName $item);reason=$why})
        continue
      }
      $detail = if ($item.folderError) { ' (' + $item.folderError + ')' } else { '' }
      throw "Missing, conflicting or changed scenery provider: $($module.id). Rescan in HD Backgrounds.$detail"
    }
    if ($item.status -eq 'Experimental' -and !(Test-SceneryConsent $State $item)) {
      if ($optional) { $skipped.Add([pscustomobject]@{id=$item.id;name=(Get-SceneryModuleName $item);reason='not approved'}); continue }
      throw "Consent required for $($module.id)"
    }
    $item
  }
  # A 'together' set runs as a whole or not at all: if any member was skipped, or the profile does not hold every member, the rest of the set is skipped too.
  $kept = @($selected)
  if ($skipped.Count -or @($kept | Where-Object { $_.PSObject.Properties['together'] }).Count) {
    $catalogRows = @((Read-SceneryJson $(if ($CatalogPath) { $CatalogPath } else { Join-Path $PSScriptRoot 'scenery-seed.json' })).modules)
    foreach ($set in @($catalogRows | Where-Object { $_.PSObject.Properties['together'] } | ForEach-Object { $_.together } | Select-Object -Unique)) {
      $members = @($catalogRows | Where-Object { $_.PSObject.Properties['together'] -and $_.together -ceq $set })
      $present = @($kept | Where-Object { $_.PSObject.Properties['together'] -and $_.together -ceq $set })
      if (!$present.Count -or $present.Count -eq $members.Count) { continue }
      $others = @($members | ForEach-Object { if ($_.PSObject.Properties['name']) { $_.name } else { $_.id } }) -join ', '
      foreach ($item in $present) { $skipped.Add([pscustomobject]@{id=$item.id;name=(Get-SceneryModuleName $item);reason="switched off with the rest of its set ($others)"}) }
      $kept = @($kept | Where-Object { !($_.PSObject.Properties['together'] -and $_.together -ceq $set) })
    }
  }
  $plan = @{modules=$kept; skipped=@($skipped)}
  if ($seen.disc1_scenery) { $plan.disc1 = $Settings.disc1 }
  if ($seen.later_scenery) { $plan.later = $Settings.later }
  if ($seen.seraphim_arenas) { $plan.arena = $Settings.arena }
  foreach ($key in 'disc1','later','arena') {
    if (!$plan.ContainsKey($key)) { continue }
    $leaf = $plan[$key]
    if ($leaf -isnot [string] -or $leaf -notmatch '\A[^\\/:*?"<>|\x00-\x1f]+\z' -or $leaf -match '[. ]$') {
      throw "Invalid $key texture root."
    }
    $null = Resolve-SceneryPath (Join-Path $Pack $leaf) $true
  }
  return [pscustomobject]$plan
}

# The folder picker of the HD Backgrounds windows (the Windows common item dialog; the old folder dialog if that cannot start).
function Select-SceneryPackFolder([IntPtr]$Handle,$Owner) {
  # Windows PowerShell 5.1 uses .NET Framework, before FolderBrowserDialog
  # supported the Explorer picker. Use the Windows Common Item Dialog.
  try {
    if (!('SceneryFolderPicker' -as [type])) {
      Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class SceneryFolderPicker {
  [ComImport, Guid("42f85136-db7e-439c-85f1-e4075d135fc8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IFileDialog {
    [PreserveSig] int Show(IntPtr parent);
    void SetFileTypes(); void SetFileTypeIndex(); void GetFileTypeIndex();
    void Advise(); void Unadvise();
    void SetOptions(uint options); void GetOptions(out uint options);
    void SetDefaultFolder(); void SetFolder(); void GetFolder(); void GetCurrentSelection();
    void SetFileName(); void GetFileName();
    void SetTitle([MarshalAs(UnmanagedType.LPWStr)] string title);
    void SetOkButtonLabel(); void SetFileNameLabel();
    void GetResult(out IShellItem result);
  }
  [ComImport, Guid("43826d1e-e718-42ee-bc55-a1e261c37bfe"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IShellItem {
    void BindToHandler(); void GetParent();
    void GetDisplayName(uint type, [MarshalAs(UnmanagedType.LPWStr)] out string path);
  }
  public static string Pick(IntPtr parent) {
    var dlg = (IFileDialog)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("dc1c5a9c-e88a-4dde-a5a1-60f82a20aef7")));
    IShellItem item = null;
    try {
      uint flags;
      dlg.GetOptions(out flags);
      dlg.SetOptions(flags | 0x20 | 0x40 | 0x100000); // folders, filesystem, no link dereferencing
      dlg.SetTitle("Choose the extracted 4K pack folder");
      int result = dlg.Show(parent);
      if (result == unchecked((int)0x800704C7)) return null;
      Marshal.ThrowExceptionForHR(result);
      dlg.GetResult(out item);
      string path;
      item.GetDisplayName(0x80058000, out path);
      return path;
    } finally {
      if (item != null) Marshal.ReleaseComObject(item);
      Marshal.ReleaseComObject(dlg);
    }
  }
}
'@
    }
    return [SceneryFolderPicker]::Pick($Handle)
  } catch {
    $dialog = [Windows.Forms.FolderBrowserDialog]::new()
    try {
      $dialog.ShowNewFolderButton=$false
      $dialog.Description='Choose the extracted 4K pack folder'
      if ($(if ($Owner) { $dialog.ShowDialog($Owner) } else { $dialog.ShowDialog() }) -eq 'OK') { return $dialog.SelectedPath }
    } finally { $dialog.Dispose() }
  }
}
