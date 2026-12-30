#requires -Version 5.1
# HD Backgrounds and Extras, the WPF window. It draws what Scenery-Window-Model.ps1 decides and says every word from scenery-window-text.json.
# Returns 'fallback' when the window cannot be built (no WPF, high contrast, any error before it is shown), and the caller then opens the
# classic window (Scenery-Configurator.ps1, which is unchanged apart from asking this script first). LOD_HD_CLASSIC_WINDOW=1 forces the classic one.
param([Parameter(Mandatory)][string]$State,[Parameter(Mandatory)][string]$JavaHome,[string]$CatalogPath = '',[string]$InspectorClasspath = '')
$ErrorActionPreference = 'Stop'
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') { throw 'Open HD Backgrounds.cmd with Windows PowerShell in STA mode.' }
. (Join-Path $PSScriptRoot 'Scenery-Configuration.ps1')
. (Join-Path $PSScriptRoot 'Scenery-Window-Model.ps1')
. (Join-Path $PSScriptRoot 'Scenery-Pack.ps1')
if (!$CatalogPath) { $CatalogPath = Join-Path $PSScriptRoot 'scenery-seed.json' }
$catalog = Read-SceneryJson $CatalogPath
Assert-SceneryCatalog $catalog
$words = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'scenery-window-text.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$w = $words.window
$switches = @(Get-WindowSwitches $catalog)
try {
  Add-Type -AssemblyName PresentationFramework
  if ([Windows.SystemParameters]::HighContrast) { return 'fallback' }
  $layout = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
  Width="1240" Height="760" MinWidth="720" MinHeight="460" WindowStartupLocation="CenterScreen" UseLayoutRounding="True"
  Background="{DynamicResource Back}" TextElement.FontFamily="{DynamicResource Ui}" TextElement.Foreground="{DynamicResource Ink}">
  <Grid>
    <Grid.RowDefinitions><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
    <ScrollViewer x:Name="Scroll" VerticalScrollBarVisibility="Auto" Focusable="False">
      <StackPanel Margin="28,12,28,6">
        <Grid>
          <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
          <StackPanel>
            <TextBlock x:Name="Heading" Style="{DynamicResource Title}" AutomationProperties.HeadingLevel="Level1"/>
            <TextBlock x:Name="Subtitle" Style="{DynamicResource Note}" Margin="0,4,0,0"/>
            <Button x:Name="InstallPack" HorizontalAlignment="Left" Margin="0,8,0,0"/>
            <TextBlock x:Name="Links" Style="{DynamicResource Note}" Margin="0,8,0,0"/>
          </StackPanel>
          <Rectangle x:Name="Lettering" Grid.Column="1" Width="200" Height="84" Margin="20,0,0,0" VerticalAlignment="Top" Cursor="Hand" Focusable="False"/>
        </Grid>
        <Grid Margin="0,8,0,0">
          <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
          <TextBox x:Name="Folder" Padding="9,7" FontSize="14" Background="#1C212D" Foreground="{DynamicResource Ink}" BorderBrush="{DynamicResource LineStrong}" CaretBrush="White" VerticalContentAlignment="Center"/>
          <TextBlock x:Name="FolderHint" Style="{DynamicResource Note}" Margin="11,0,0,0" VerticalAlignment="Center" IsHitTestVisible="False" TextWrapping="NoWrap" TextTrimming="CharacterEllipsis"/>
          <Button x:Name="Browse" Grid.Column="1" Margin="10,0,0,0"/>
          <Button x:Name="Rescan" Grid.Column="2" Margin="10,0,0,0"/>
        </Grid>
        <TextBlock x:Name="Status" Style="{DynamicResource Note}" Margin="0,4,0,0"/>
        <TextBlock x:Name="Warn" Style="{DynamicResource Note}" Foreground="{DynamicResource Warn}" Margin="0,2,0,0"/>
        <Border x:Name="Banner" Style="{DynamicResource Panel}" Margin="0,14,0,0"><StackPanel>
          <TextBlock x:Name="BannerTitle" Style="{DynamicResource Head}"/>
          <StackPanel x:Name="BannerSteps" Margin="0,6,0,0"/>
          <Button x:Name="SetupSteps" Style="{DynamicResource Main}" HorizontalAlignment="Left" Margin="0,12,0,0"/>
        </StackPanel></Border>
        <Border Style="{DynamicResource Panel}" Padding="16,8" Margin="0,8,0,0"><UniformGrid x:Name="Switches" Columns="2"/></Border>
        <Border Style="{DynamicResource Panel}" Padding="16,2" Margin="0,8,0,0"><StackPanel><UniformGrid x:Name="FpsHost" Columns="2"/><StackPanel x:Name="EffectsHost"/></StackPanel></Border>
      </StackPanel>
    </ScrollViewer>
    <Border Grid.Row="1" Background="#0D1017" BorderBrush="{DynamicResource Line}" BorderThickness="0,1,0,0" Padding="28,6,28,8">
      <StackPanel>
        <Border Style="{DynamicResource Panel}" Padding="14,4">
          <Grid x:Name="HelpGrid">
            <Grid.Resources>
              <DataTemplate x:Key="HelpCard">
                <StackPanel>
                  <TextBlock Style="{DynamicResource Head}" FontSize="14"/>
                  <TextBlock Style="{DynamicResource Note}" Foreground="{DynamicResource Ink}" FontSize="13"/>
                  <TextBlock Style="{DynamicResource Note}" Foreground="{DynamicResource Warn}" FontSize="13"/>
                </StackPanel>
              </DataTemplate>
            </Grid.Resources>
          </Grid>
        </Border>
        <Grid Margin="0,6,0,0">
          <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
          <StackPanel VerticalAlignment="Bottom">
            <WrapPanel>
              <Button x:Name="AllVerified" Margin="0,0,10,6"/><Button x:Name="Off" Margin="0,0,14,6"/>
              <TextBlock x:Name="Summary" Style="{DynamicResource Note}" VerticalAlignment="Center" Margin="0,0,0,4"/>
            </WrapPanel>
            <WrapPanel Margin="0,4,0,0">
              <TextBlock x:Name="ThanksHost" Margin="0,0,24,0" VerticalAlignment="Center"/>
              <CheckBox x:Name="UpdateCheck" Margin="0" VerticalAlignment="Center"/>
            </WrapPanel>
          </StackPanel>
          <Rectangle x:Name="Cast" Grid.Column="1" Width="353" Height="66" Margin="16,0,16,0" VerticalAlignment="Bottom" IsHitTestVisible="False" Focusable="False"/>
          <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Bottom">
            <Button x:Name="Cancel" IsCancel="True" Margin="0,0,10,0"/><Button x:Name="Save" Style="{DynamicResource Main}"/>
          </StackPanel>
        </Grid>
      </StackPanel>
    </Border>
  </Grid>
</Window>
'@
  $window = [Windows.Markup.XamlReader]::Parse($layout)
  $window.Resources.MergedDictionaries.Add([Windows.Markup.XamlReader]::Parse([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Style.xaml'))))
  $window.MaxHeight = [Windows.SystemParameters]::WorkArea.Height
  $window.MaxWidth = [Windows.SystemParameters]::WorkArea.Width
  if ($window.Width -gt $window.MaxWidth) { $window.Width = $window.MaxWidth }
  if ($window.Height -gt $window.MaxHeight) { $window.Height = $window.MaxHeight }
} catch { Write-Host "The new window could not be built ($($_.Exception.Message))."; return 'fallback' }

$ctl = @{}
foreach ($name in 'Scroll','FolderHint','Heading','Subtitle','Links','Lettering','Folder','Browse','Rescan','Status','Warn','Banner','BannerTitle','BannerSteps','SetupSteps','Switches','FpsHost','EffectsHost',
  'HelpGrid','AllVerified','Off','Summary','ThanksHost','UpdateCheck','Cast','Cancel','Save') { $ctl[$name] = $window.FindName($name) }
$ui = @{ rows=$null; checked=@{}; root=''; saved=$null; dirty=$false; scanned=$false; changed=$false; loading=$false; items=@{}; result='cancelled' }
$setupPage = Join-Path (Split-Path $PSScriptRoot) 'Set up the 4K pack.html'
if (!(Test-Path -LiteralPath $setupPage)) { $setupPage = Join-Path $PSScriptRoot 'Set up the 4K pack.html' }

function Format-Words([string]$Format,[object[]]$Values) { return [string]::Format($Format,$Values) }
function Get-Brush([string]$Key) { return $window.FindResource($Key) }
function Set-Access($Element,[string]$Name,[string]$Help) {
  [Windows.Automation.AutomationProperties]::SetName($Element,$Name)
  if ($Help) { [Windows.Automation.AutomationProperties]::SetHelpText($Element,$Help) }
}

# --- the help panel: one place for hover and keyboard focus; leaving restores the default text ---
function Set-Help($Help) {
  $card = $helpCards[$Help]
  if ($ctl.ActiveHelp -eq $card) { return }
  if ($ctl.ActiveHelp) { $ctl.ActiveHelp.Visibility = 'Hidden' }
  $card.Visibility = 'Visible'
  $ctl.ActiveHelp = $card
  $ctl.HelpTitle, $ctl.HelpText, $ctl.HelpCost = $card.Children
}
function Add-Help($Element,$Help) {
  $Element.Add_MouseEnter({ param($s,$e) Set-Help $s.Tag.help })
  $Element.Add_GotKeyboardFocus({ param($s,$e) Set-Help $s.Tag.help })
  $Element.Add_MouseLeave({ Set-Help $w.legend })
  $Element.Add_LostKeyboardFocus({ Set-Help $w.legend })
}

# --- static texts and buttons ---
$window.Title = $w.title
$ctl.Heading.Text = $w.heading
$ctl.Subtitle.Text = $w.subtitle
$ctl.Warn.Text = $w.warning
$ctl.FolderHint.Text = $w.folderHint
$ctl.BannerTitle.Text = $w.banner.title
foreach ($step in $w.banner.steps) { $line = [Windows.Controls.TextBlock]::new(); $line.Text = $step; $line.Margin = '0,3,0,0'; [void]$ctl.BannerSteps.Children.Add($line) }
$buttonText = @{ Browse='browse'; Rescan='rescan'; Save='save'; Cancel='cancel'; AllVerified='allVerified'; Off='off'; SetupSteps='setupSteps' }
foreach ($name in $buttonText.Keys) {
  $key = $buttonText[$name]
  $ctl[$name].Content = $w.labels.$key
  $ctl[$name].Tag = @{ help = $w.help.$key }
  Add-Help $ctl[$name] $w.help.$key
  Set-Access $ctl[$name] $w.labels.$key $w.help.$key.text
}
$ctl.UpdateCheck.Content = $w.labels.updateCheck
$ctl.UpdateCheck.Tag = @{ help = $w.help.updateCheck }
Add-Help $ctl.UpdateCheck $w.help.updateCheck
Set-Access $ctl.UpdateCheck $w.labels.updateCheck $w.help.updateCheck.text
Set-Access $ctl.Folder $w.labels.folder $w.folderHint
$ctl.Folder.ToolTip = $w.folderHint

# Links: the official pack first, then the two backups approved by qmqz. They only open the browser.
$linkUrl = @{}
foreach ($link in $words.links) { $linkUrl[$link.id] = $link.url }
function New-Link([string]$Label,[string]$Url) {
  $hyper = [Windows.Documents.Hyperlink]::new([Windows.Documents.Run]::new($Label))
  $hyper.Tag = $Url
  $hyper.Foreground = Get-Brush 'Link'
  $hyper.Add_Click({ param($s,$e) try { Start-Process ([string]$s.Tag) } catch { } })
  return $hyper
}
$ctl.Links.Inlines.Add((New-Link $w.labels.official $linkUrl.official))
$ctl.Links.Inlines.Add([Windows.Documents.Run]::new('     ' + $w.backupsLead + '  '))
$ctl.Links.Inlines.Add((New-Link ($words.links | Where-Object id -ceq 'googleDrive').label $linkUrl.googleDrive))
$ctl.Links.Inlines.Add([Windows.Documents.Run]::new('   '))
$ctl.Links.Inlines.Add((New-Link ($words.links | Where-Object id -ceq 'oneDrive').label $linkUrl.oneDrive))
$thanksLink = [Windows.Documents.Hyperlink]::new([Windows.Documents.Run]::new($w.labels.thanks))
$thanksLink.Foreground = Get-Brush 'Link'
$ctl.ThanksHost.Tag = @{ help = $w.help.thanks }
$ctl.ThanksHost.Inlines.Add($thanksLink)
Add-Help $ctl.ThanksHost $w.help.thanks

# --- the switches ---
function New-SwitchItem($Switch) {
  $info = $w.switches.($Switch.id)
  $item = [Windows.Controls.Border]::new()
  $item.Background = [Windows.Media.Brushes]::Transparent
  $item.Margin = '0,0,20,0'
  $item.Tag = @{ help = $info }
  $stack = [Windows.Controls.StackPanel]::new()
  $check = [Windows.Controls.CheckBox]::new()
  $check.IsThreeState = $true
  $check.Margin = '0,2,0,0'
  $row = [Windows.Controls.StackPanel]::new(); $row.Orientation = 'Horizontal'
  $label = [Windows.Controls.TextBlock]::new(); $label.Text = $info.name; $label.FontWeight = 'SemiBold'; $label.VerticalAlignment = 'Center'
  $chip = [Windows.Controls.Border]::new(); $chip.CornerRadius = 9; $chip.Padding = '8,1'; $chip.Margin = '10,0,0,0'; $chip.BorderThickness = 1
  $chip.Background = [Windows.Media.BrushConverter]::new().ConvertFromString('#222836'); $chip.BorderBrush = Get-Brush 'Line'
  $chipText = [Windows.Controls.TextBlock]::new(); $chipText.FontSize = 12; $chip.Child = $chipText
  [void]$row.Children.Add($label); [void]$row.Children.Add($chip)
  $check.Content = $row
  # The description starts where the name starts: the switch is 38 wide with a 12 gap.
  $desc = [Windows.Controls.TextBlock]::new(); $desc.Text = $info.desc; $desc.Style = Get-Brush 'Note'; $desc.Margin = '50,-4,0,2'
  [void]$stack.Children.Add($check); [void]$stack.Children.Add($desc)
  $item.Child = $stack
  $check.Tag = $Switch.id
  $check.Add_Click({ param($s,$e) Invoke-SwitchClick ([string]$s.Tag) })
  $check.Add_GotKeyboardFocus({ param($s,$e) Set-Help $w.switches.($s.Tag) })
  $check.Add_LostKeyboardFocus({ Set-Help $w.legend })
  $item.Add_MouseEnter({ param($s,$e) Set-Help $s.Tag.help })
  $item.Add_MouseLeave({ Set-Help $w.legend })
  $ui.items[$Switch.id] = @{ switch=$Switch; check=$check; chip=$chip; chipText=$chipText; item=$item; info=$info }
  return $item
}
foreach ($switch in $switches) { [void]$ctl.Switches.Children.Add((New-SwitchItem $switch)) }
# 60 FPS, 120 FPS and HD Effects are not pack mods: they share a card and need no folder. 60 FPS and 120 FPS are off unless saved on and exclude each other; HD Effects is independent and on unless saved off.
function New-FpsCheck($Info) {
  $check = [Windows.Controls.CheckBox]::new()
  $row = [Windows.Controls.WrapPanel]::new()
  $label = [Windows.Controls.TextBlock]::new(); $label.Text = $Info.name; $label.FontWeight = 'SemiBold'; $label.Margin = '0,0,10,0'; $label.VerticalAlignment = 'Center'
  $note = [Windows.Controls.TextBlock]::new(); $note.Text = $Info.desc; $note.Style = Get-Brush 'Note'; $note.VerticalAlignment = 'Center'
  [void]$row.Children.Add($label); [void]$row.Children.Add($note)
  $check.Content = $row
  $check.Margin = '0,0,16,0'
  $check.Tag = @{ help = $Info }
  Add-Help $check $Info
  Set-Access $check $Info.name ($Info.text + ' ' + $Info.cost)
  return $check
}
$fpsInfo = $w.switches.smooth_battles
$fps = New-FpsCheck $fpsInfo
$fps.Name = 'smooth_battles'
[void]$ctl.FpsHost.Children.Add($fps)
$fps120Info = $w.switches.smooth_battles_120
$fps120 = New-FpsCheck $fps120Info
$fps120.Name = 'smooth_battles_120'
$fps120.Margin = '0,0,0,0'
[void]$ctl.FpsHost.Children.Add($fps120)
$hdEffectsInfo = $w.switches.hd_effects
$hdEffects = New-FpsCheck $hdEffectsInfo
$hdEffects.Name = 'hd_effects'
$hdEffects.Margin = '0,2,0,0'
[void]$ctl.EffectsHost.Children.Add($hdEffects)
$fps.Add_Click({ if ($fps.IsChecked) { $fps120.IsChecked = $false }; $ui.dirty = $true })
$fps120.Add_Click({ if ($fps120.IsChecked) { $fps.IsChecked = $false }; $ui.dirty = $true })
$hdEffects.Add_Click({ $ui.dirty = $true })
$ctl.UpdateCheck.Add_Click({ $ui.dirty = $true })

# --- showing the model ---
function Update-View {
  $stateRows = $ui.rows
  foreach ($id in $ui.items.Keys) {
    $entry = $ui.items[$id]
    $state = Get-SwitchState $entry.switch $stateRows $ui.checked
    $entry.check.IsChecked = switch ($state.state) { 'on' { $true } 'partial' { $null } default { $false } }
    $entry.check.IsEnabled = $state.state -cin 'on','off','partial'
    $entry.item.Opacity = if ($entry.check.IsEnabled -or $state.state -ceq 'notscanned') { 1.0 } else { 0.55 }
    $entry.chipText.Text = if ($state.chip -ceq 'count') { Format-Words $w.chips.count @($state.on,$state.usable) } else { $w.chips.($state.chip) }
    $entry.chipText.Foreground = Get-Brush $(switch ($state.chip) { 'verified' { 'Good' } 'experimental' { 'Warn' } 'count' { 'Ink' } default { 'Muted' } })
    $words2 = if ($state.state -ceq 'partial') { 'partly on' } elseif ($state.state -ceq 'on') { 'on' } else { 'off' }
    Set-Access $entry.check ($entry.info.name + ', ' + $entry.chipText.Text + ', ' + $words2) ($entry.info.text + ' ' + $entry.info.cost)
  }
  $ctl.FolderHint.Visibility = if ($ctl.Folder.Text) { 'Collapsed' } else { 'Visible' }
  $ctl.Banner.Visibility = if (!$ui.scanned -and !$ctl.Folder.Text.Trim()) { 'Visible' } else { 'Collapsed' }
  $ctl.SetupSteps.Visibility = if (Test-Path -LiteralPath $setupPage) { 'Visible' } else { 'Collapsed' }
  $ctl.AllVerified.IsEnabled = $ui.scanned
  $anyOn = @($ui.checked.Values | Where-Object { $_ }).Count -gt 0
  # A folder that was typed or pasted and not checked yet cannot be saved (an emptied box can, after the question); otherwise ticks need a scan.
  $needsScan = $ui.changed -and $ctl.Folder.Text.Trim() -and !$ui.scanned
  $ctl.Save.IsEnabled = !$needsScan -and (!$anyOn -or $ui.scanned)
  if ($ui.scanned) {
    $counts = Get-WindowCounts $catalog $switches $ui.checked $ui.rows
    $ctl.Summary.Text = if (!($counts.places + $counts.parts + $counts.effects)) { $w.summaryNone } else {
      Format-Words $w.summary @($counts.places,$counts.placesTotal,$counts.parts,$counts.partsTotal,$counts.effects,$counts.effectsTotal) }
  } else { $ctl.Summary.Text = '' }
  Update-CastVisibility
}

function Update-CastVisibility {
  $room = $window.ActualWidth - 56 - $ctl.Save.ActualWidth - $ctl.Cancel.ActualWidth - 10 - 353 - 32
  $ctl.Summary.Measure([Windows.Size]::new([double]::PositiveInfinity,[double]::PositiveInfinity))
  $left = $ctl.AllVerified.ActualWidth + $ctl.Off.ActualWidth + 24 + $ctl.Summary.DesiredSize.Width
  $ctl.Cast.Visibility = if ($window.ActualWidth -lt 1100 -or $left -gt $room) { 'Collapsed' } else { 'Visible' }
  $ctl.Lettering.Visibility = if ($window.ActualWidth -lt 1100 -or $window.ActualHeight -lt 640) { 'Collapsed' } else { 'Visible' }
}

function Invoke-SwitchClick([string]$Id) {
  if ($ui.loading -or !$ui.scanned) { return }
  $ui.checked = Step-Switch $ui.items[$Id].switch $ui.rows $ui.checked
  $ui.dirty = $true
  Update-View
}

# While the folder is checked the window ignores input but keeps repainting.
function Invoke-Pump { $window.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Background) }
function Set-Busy([bool]$On) {
  $window.IsEnabled = !$On
  $window.Cursor = if ($On) { [Windows.Input.Cursors]::Wait } else { $null }
}
$progress = { param($done,$total) $ctl.Status.Text = Format-Words $w.arenaProgress @($done,$total); Invoke-Pump }
function Show-Question([string]$Title,[string]$Text,[string]$Kind) {
  $icon = if ($Kind -ceq 'warning') { 'Warning' } else { 'Question' }
  return [Windows.MessageBox]::Show($window,$Text,$Title,'YesNo',$icon,'No') -eq 'Yes'
}

function Show-Info([string]$Text,[string]$Title) { [void][Windows.MessageBox]::Show($window,$Text,$Title,'OK','Information') }

function Start-Scan {
  $keep = !(Confirm-SceneryRescan $ui.dirty { param($question) Show-Question $w.discardTitle $question 'question' })
  if ($keep) {
    $ctl.Status.Text = $w.kept
    Update-View
    return
  }
  $ui.dirty = $false; $ui.scanned = $false; $ui.rows = $null; $ui.root = ''; $ui.checked = @{}
  Update-View
  $ctl.Status.Text = $w.scanning
  Set-Busy $true
  Invoke-Pump
  try {
    $scan = Invoke-WindowScan $ctl.Folder.Text $State $JavaHome $progress $CatalogPath $InspectorClasspath
    $ui.loading = $true
    $ctl.Folder.Text = $scan.root
    $ui.loading = $false
    $ui.root = $scan.root
    $ui.rows = $scan.rows
    $ui.checked = Get-InitialChecked $scan.rows $ui.saved
    $ui.scanned = $true
    $ui.changed = $false
    $ctl.Status.Text = $w.scannedStatus
  } catch { $ctl.Status.Text = $_.Exception.Message } finally { $ui.loading = $false; Set-Busy $false }
  Update-View
}

function Show-ThanksCard([bool]$AfterSave) {
  Add-Type -AssemblyName System.Windows.Forms
  Add-Type -AssemblyName System.Drawing
  $card = New-ThankYouCard $AfterSave $null
  try { [void]$card.ShowDialog() } finally { $card.Dispose() }
}

function Invoke-SaveClick {
  try {
    $ask = { param($title,$text,$kind) Show-Question $title $text $kind }
    $outcome = Invoke-WindowSave -Catalog $catalog -State $State -JavaHome $JavaHome -FolderText $ctl.Folder.Text -Root $ui.root -Rows $ui.rows -Checked $ui.checked -Saved $ui.saved `
      -Smooth ([bool]$fps.IsChecked) -Smooth120 ([bool]$fps120.IsChecked) -HdEffects ([bool]$hdEffects.IsChecked) -UpdateCheck ([bool]$ctl.UpdateCheck.IsChecked) -Ask $ask -Progress $progress `
      -Busy { param($on) if ($on) { $ctl.Status.Text = $w.arenaChecking }; Set-Busy $on; Invoke-Pump }
    if ($outcome -ceq 'saved') {
      $ui.result = 'saved'
      $selection = @(Get-WindowSelection $catalog $ui.rows $ui.checked)
      $shown = $false
      if ((Get-SaveNotice $selection) -eq 'card') { try { Show-ThanksCard $true; $shown = $true } catch { } }
      if (!$shown) { Show-Info $w.saved $w.savedTitle }
      $window.Close()
    }
  } catch { $ctl.Status.Text = $_.Exception.Message }
}

# --- wiring ---
$ctl.Folder.Add_TextChanged({
  if ($ui.loading) { return }
  $ui.scanned = $false
  $ui.rows = $null
  $ui.root = ''
  $ui.changed = $true
  $ui.checked = @{}
  $ctl.Summary.Text = ''
  if ($ctl.Folder.Text.Trim()) { $ctl.Status.Text = $w.pressEnterFirst }
  Update-View
})
$ctl.Folder.Add_KeyDown({ param($s,$e) if ($e.Key -eq 'Return') { $e.Handled = $true; Start-Scan } })
$ctl.Browse.Add_Click({
  $handle = [Windows.Interop.WindowInteropHelper]::new($window).Handle
  Add-Type -AssemblyName System.Windows.Forms
  $picked = Select-SceneryPackFolder $handle $null
  if ($picked) { $ctl.Folder.Text = $picked; Start-Scan }
})
$installPack = $window.FindName('InstallPack')
$installPack.Content = Get-PackLabel
$installPack.Add_Click({ Start-PackDialog $window $ctl.Folder $ctl.Status })
$ctl.Rescan.Add_Click({ Start-Scan })
$ctl.AllVerified.Add_Click({ if ($ui.scanned) { $ui.checked = Set-AllVerified $switches $ui.rows $ui.checked; $ui.dirty = $true; Update-View } })
$ctl.Off.Add_Click({ $next = @{}; foreach ($key in $ui.checked.Keys) { $next[$key] = $false }; $ui.checked = $next; $fps.IsChecked = $false; $fps120.IsChecked = $false; $hdEffects.IsChecked = $false; $ui.dirty = $true; Update-View })
$ctl.Save.Add_Click({ Invoke-SaveClick })
$ctl.Cancel.Add_Click({ $window.Close() })
$ctl.SetupSteps.Add_Click({
  try { Start-Process -FilePath $setupPage -ErrorAction Stop } catch { $ctl.Status.Text = $w.setupCannotOpen }
})
$thanksLink.Add_Click({ try { Show-ThanksCard $false } catch { $ctl.Status.Text = 'Could not show the thank-you card.' } })
$ctl.Lettering.Add_MouseLeftButtonUp({ try { Show-ThanksCard $false } catch { } })
$window.Add_SizeChanged({ Update-CastVisibility })

# The decorative cast drawing (our own art, no text, hidden from screen readers) and the lettering, a brush with no text for the reader.
# Shapes have no automation peer, so a Rectangle painted with the drawing is invisible to screen readers (an Image would be announced).
try {
  $castImage = [Windows.Markup.XamlReader]::Parse([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Cast-Drawing.xaml')))
  $ctl.Cast.Fill = [Windows.Media.DrawingBrush]::new($castImage.Drawing)
  $ctl.Cast.Fill.Stretch = 'Uniform'
} catch { $ctl.Cast.Visibility = 'Collapsed' }
try {
  $art = (((Get-ThankYouCardText $false) -split "\r?\n") | Select-Object -First 5) -join "`n"
  $block = [Windows.Controls.TextBlock]::new()
  $block.Text = $art
  $block.FontFamily = [Windows.Media.FontFamily]::new('Consolas')
  $block.FontWeight = 'Bold'
  $block.FontSize = 19
  $block.Foreground = [Windows.Media.SolidColorBrush]::new([Windows.Media.Color]::FromRgb(236,193,84))
  $block.Opacity = 0.47
  $block.Measure([Windows.Size]::new([double]::PositiveInfinity,[double]::PositiveInfinity))
  $block.Arrange([Windows.Rect]::new($block.DesiredSize))
  $ctl.Lettering.Fill = [Windows.Media.VisualBrush]::new($block)
  $ctl.Lettering.Fill.Stretch = 'Uniform'
  $ctl.Lettering.Fill.AlignmentX = 'Right'
} catch { $ctl.Lettering.Visibility = 'Collapsed' }

# --- the saved profile ---
$path = Join-Path $State 'scenery.json'
if (Test-Path -LiteralPath $path) {
  $ui.saved = Read-SceneryJson $path
  if (!$ui.saved.PSObject.Properties['schemaVersion']) { throw 'A legacy profile is present. Preserve it before configuring a new field profile.' }
  if ($ui.saved.schemaVersion -ne 2) { throw 'Unsupported profile version. Your settings were preserved.' }
  $ui.loading = $true
  $ctl.Folder.Text = $ui.saved.packRoot
  $ui.loading = $false
  $fps.IsChecked = Get-SmoothBattles $ui.saved
  $fps120.IsChecked = Get-SmoothBattles120 $ui.saved
  $hdEffects.IsChecked = Get-HdEffects $ui.saved
  $ctl.UpdateCheck.IsChecked = Get-UpdateCheck $ui.saved
} else { $ctl.UpdateCheck.IsChecked = $true; $fps.IsChecked = $false; $fps120.IsChecked = $false; $hdEffects.IsChecked = $true }
$ui.dirty = $false
# Hidden cards still take part in layout. The grid reserves the tallest at the current width.
$helpCards = @{}
$helpTexts = @($w.legend) + @($w.help.PSObject.Properties | ForEach-Object { $_.Value }) + @($w.switches.PSObject.Properties | ForEach-Object { $_.Value })
foreach ($help in $helpTexts) {
  $card = $ctl.HelpGrid.Resources['HelpCard'].LoadContent()
  $card.Visibility = 'Hidden'
  $title, $body, $cost = $card.Children
  $title.Text = $help.title
  $body.Text = $help.text
  if ($help.PSObject.Properties['cost'] -and $help.cost) { $cost.Text = $help.cost }
  else { $cost.Visibility = 'Collapsed' }
  [void]$ctl.HelpGrid.Children.Add($card)
  $helpCards[$help] = $card
}
Set-Help $w.legend
if (!$ctl.Folder.Text) { $ctl.Status.Text = $w.notScannedStatus }
Update-View
$window.Add_ContentRendered({ if ($ctl.Folder.Text -and !$ui.scanned -and !$ui.started) { $ui.started = $true; Start-Scan } })
# --- show ---
[void]$window.ShowDialog()
return 'done'
