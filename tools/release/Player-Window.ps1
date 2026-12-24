# The updater's window. It only shows the pages it is sent and says which button was pressed. Player-UpdateWindow.ps1.in in the
# manager has all the texts and does all the work, so nothing that happens here can harm an installation.
#
# In:   one line per page on the standard input, Base64 of UTF-8 JSON:
#         id, caption, title, note, head, lines [{ text, sub, mark }], progress { percent, left, right, detail }, foot, link { text, url },
#         buttons [{ id, text, main, key }], close (the button that closing the window or Esc stands for, empty if it can't be closed)
#       The same id again only updates the progress. The end of the input closes the window.
# Out:  "READY", then "<page id> <button id>" for every button pressed.
param([string]$Style = (Join-Path $PSScriptRoot 'Style.xaml'), [switch]$Library)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework

# Text made here in code takes its colour from the window, not from the style.
$windowLayout = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
  SizeToContent="WidthAndHeight" ResizeMode="CanMinimize" WindowStartupLocation="CenterScreen" UseLayoutRounding="True"
  Background="{DynamicResource Back}" TextElement.FontFamily="{DynamicResource Ui}" TextElement.Foreground="{DynamicResource Ink}"
  InputMethod.IsInputMethodEnabled="False">
  <Grid Width="620" Background="{DynamicResource Back}"><Grid Margin="30,26">
    <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
    <TextBlock x:Name="PageTitle" Style="{DynamicResource Title}"/>
    <TextBlock x:Name="PageNote" Grid.Row="1" Style="{DynamicResource Note}" Margin="0,4,0,0"/>
    <Border x:Name="Panel" Grid.Row="2" Style="{DynamicResource Panel}" Margin="0,18,0,0"><ScrollViewer x:Name="Scroll" VerticalScrollBarVisibility="Auto" Focusable="False"><StackPanel>
      <TextBlock x:Name="Head" Style="{DynamicResource Head}" Margin="0,0,0,10"/>
      <StackPanel x:Name="Lines"/>
      <StackPanel x:Name="Progress">
        <DockPanel Margin="0,0,0,10"><TextBlock x:Name="Right" DockPanel.Dock="Right" FontWeight="SemiBold"/><TextBlock x:Name="Left"/></DockPanel>
        <ProgressBar x:Name="Bar"/>
        <TextBlock x:Name="Detail" Style="{DynamicResource Note}" Margin="0,10,0,0"/></StackPanel>
    </StackPanel></ScrollViewer></Border>
    <TextBlock x:Name="Foot" Grid.Row="3" Style="{DynamicResource Note}" Margin="0,16,0,0"/>
    <TextBlock x:Name="LinkLine" Grid.Row="4" Style="{DynamicResource Note}" Margin="0,6,0,0"/>
    <Grid x:Name="Buttons" Grid.Row="5" Margin="0,18,0,0"/>
  </Grid></Grid>
</Window>
'@

function New-PlayerWindow([string]$StylePath) {
  $window = [Windows.Markup.XamlReader]::Parse($windowLayout)
  $window.Resources.MergedDictionaries.Add([Windows.Markup.XamlReader]::Parse([IO.File]::ReadAllText($StylePath)))
  $window.MaxHeight = [Windows.SystemParameters]::WorkArea.Height
  $ui = @{ Window=$window; Page=$null; Shown=[Diagnostics.Stopwatch]::StartNew(); Finished=$false; Answer={ param($line) } }
  foreach ($name in 'PageTitle','PageNote','Panel','Scroll','Head','Lines','Progress','Left','Right','Bar','Detail','Foot','LinkLine','Buttons') { $ui[$name] = $window.FindName($name) }
  $window.Tag = $ui
  $window.Add_PreviewKeyDown({ param($sender,$event) Read-PlayerKey $sender.Tag $event })
  $window.Add_Closing({
    param($sender,$event)
    $ui = $sender.Tag
    if ($ui.Finished) { return }
    $event.Cancel = $true
    if ($ui.Page -and $ui.Page.close) { Send-PlayerAnswer $ui $ui.Page.close }
  })
  return $ui
}

function Set-PlayerText($Block, [string]$Text) {
  $Block.Text = $Text
  $Block.Visibility = if ($Text) { 'Visible' } else { 'Collapsed' }
}

function New-PlayerText([string]$Text, [string]$StyleName, [string]$Margin) {
  $block = [Windows.Controls.TextBlock]::new()
  $block.Text = $Text
  $block.Margin = [Windows.ThicknessConverter]::new().ConvertFromInvariantString($Margin)
  if ($StyleName) { $block.SetResourceReference([Windows.FrameworkElement]::StyleProperty,$StyleName) }
  return $block
}

function Set-PlayerProgress($Ui, $Progress) {
  $Ui.Progress.Visibility = if ($Progress) { 'Visible' } else { 'Collapsed' }
  if (!$Progress) { return }
  Set-PlayerText $Ui.Left $Progress.left
  Set-PlayerText $Ui.Right $Progress.right
  Set-PlayerText $Ui.Detail $Progress.detail
  # Without a percentage the whole bar is shown and pulses.
  $unknown = $Progress.percent -lt 0
  if ($unknown -and !$Ui.Bar.IsIndeterminate) {
    $pulse = [Windows.Media.Animation.DoubleAnimation]::new(1,0.35,[Windows.Duration]::new([TimeSpan]::FromSeconds(0.9)))
    $pulse.AutoReverse = $true
    $pulse.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever
    $Ui.Bar.BeginAnimation([Windows.UIElement]::OpacityProperty,$pulse)
  } elseif (!$unknown) {
    $Ui.Bar.BeginAnimation([Windows.UIElement]::OpacityProperty,$null)
    $Ui.Bar.Value = [double]$Progress.percent
  }
  $Ui.Bar.IsIndeterminate = $unknown
}

function Show-PlayerPage($Ui, $Page) {
  if ($Ui.Page -and $Ui.Page.id -eq $Page.id) { Set-PlayerProgress $Ui $Page.progress; return }
  $Ui.Page = $Page
  $Ui.Window.Title = $Page.caption
  Set-PlayerText $Ui.PageTitle $Page.title
  Set-PlayerText $Ui.PageNote $Page.note
  Set-PlayerText $Ui.Head $Page.head
  Set-PlayerText $Ui.Foot $Page.foot
  $Ui.Lines.Children.Clear()
  $lines = @($Page.lines | Where-Object { $_ })
  for ($i = 0; $i -lt $lines.Count; $i++) {
    $gap = if ($i -lt $lines.Count - 1) { 9 } else { 0 }
    # A marked line keeps its further lines clear of the mark.
    $row = [Windows.Controls.DockPanel]::new()
    if ($lines[$i].mark) {
      $mark = New-PlayerText $lines[$i].mark '' '0'
      $mark.Width = 14
      [void]$row.Children.Add($mark)
    }
    $texts = [Windows.Controls.StackPanel]::new()
    $texts.Margin = [Windows.Thickness]::new(0,0,0,$gap)
    [void]$texts.Children.Add((New-PlayerText $lines[$i].text '' '0'))
    if ($lines[$i].sub) { [void]$texts.Children.Add((New-PlayerText $lines[$i].sub 'Note' '0,1,0,0')) }
    [void]$row.Children.Add($texts)
    [void]$Ui.Lines.Children.Add($row)
  }
  $Ui.Scroll.ScrollToTop()
  Set-PlayerProgress $Ui $Page.progress
  $Ui.Panel.Visibility = if ($Page.head -or $lines.Count -or $Page.progress) { 'Visible' } else { 'Collapsed' }

  $Ui.LinkLine.Inlines.Clear()
  $Ui.LinkLine.Visibility = 'Collapsed'
  if ($Page.link -and $Page.link.url -cmatch '^https://github\.com/') {
    $link = [Windows.Documents.Hyperlink]::new([Windows.Documents.Run]::new($Page.link.text))
    $link.SetResourceReference([Windows.Documents.TextElement]::ForegroundProperty,'Link')
    $link.Tag = $Page.link.url
    $link.Add_Click({ param($sender) try { [void][Diagnostics.Process]::Start($sender.Tag) } catch { } })
    $Ui.LinkLine.Inlines.Add($link)
    $Ui.LinkLine.Visibility = 'Visible'
  }

  $Ui.Buttons.Children.Clear()
  $Ui.Buttons.ColumnDefinitions.Clear()
  $buttons = @($Page.buttons | Where-Object { $_ })
  $main = $null
  for ($i = 0; $i -lt $buttons.Count; $i++) {
    if ($i) {
      $between = [Windows.Controls.ColumnDefinition]::new()
      $between.Width = [Windows.GridLength]::new(12)
      $Ui.Buttons.ColumnDefinitions.Add($between)
    }
    $Ui.Buttons.ColumnDefinitions.Add([Windows.Controls.ColumnDefinition]::new())
    $button = [Windows.Controls.Button]::new()
    $button.Content = New-PlayerText $buttons[$i].text '' '0'
    $button.Content.TextAlignment = 'Center'
    $button.Content.FontWeight = 'SemiBold'
    [Windows.Automation.AutomationProperties]::SetName($button,$buttons[$i].text)
    [Windows.Automation.AutomationProperties]::SetAutomationId($button,$buttons[$i].id)
    $button.Tag = $buttons[$i].id
    if ($buttons[$i].main) {
      $button.SetResourceReference([Windows.FrameworkElement]::StyleProperty,'Main')
      $button.IsDefault = $true
      $main = $button
    }
    if ($buttons.Count -eq 1) { $button.HorizontalAlignment = 'Right'; $button.MinWidth = 150 }
    $button.Add_Click({ param($sender) $ui = [Windows.Window]::GetWindow($sender).Tag; Send-PlayerAnswer $ui $sender.Tag })
    [Windows.Controls.Grid]::SetColumn($button,$i * 2)
    [void]$Ui.Buttons.Children.Add($button)
  }
  $Ui.Buttons.Visibility = if ($buttons.Count) { 'Visible' } else { 'Collapsed' }
  if ($main) { [void]$main.Focus() }
  $Ui.Shown.Restart()
}

# One answer per page. The first moment doesn't count, so that a double click or a held key can't answer the next page too.
function Send-PlayerAnswer($Ui, [string]$Button) {
  if (!$Ui.Page -or $Ui.Page.answered -or $Ui.Shown.ElapsedMilliseconds -lt 300) { return }
  $Ui.Page | Add-Member -NotePropertyName answered -NotePropertyValue $true -Force
  foreach ($child in $Ui.Buttons.Children) { $child.IsEnabled = $false }
  & $Ui.Answer "$($Ui.Page.id) $Button"
}

function Read-PlayerKey($Ui, $Event) {
  if (!$Ui.Page) { return }
  if ($Event.IsRepeat -and $Event.Key -in 'Return','Space','Escape') { $Event.Handled = $true; return }
  if ($Event.Key -eq 'Escape') {
    $Event.Handled = $true
    if ($Ui.Page.close) { Send-PlayerAnswer $Ui $Ui.Page.close }
    return
  }
  # As a number: PowerShell doesn't recognise the name None of this type.
  if ([int][Windows.Input.Keyboard]::Modifiers) { return }
  foreach ($button in @($Ui.Page.buttons)) {
    if ($button.key -and [string]$Event.Key -ceq $button.key) { $Event.Handled = $true; Send-PlayerAnswer $Ui $button.id; return }
  }
  # N means no, like Esc.
  if ($Event.Key -eq 'N' -and $Ui.Page.close) { $Event.Handled = $true; Send-PlayerAnswer $Ui $Ui.Page.close }
}

if ($Library) { return }

$out = [IO.StreamWriter]::new([Console]::OpenStandardOutput(),[Text.Encoding]::ASCII)
$out.AutoFlush = $true
$in = [IO.StreamReader]::new([Console]::OpenStandardInput(),[Text.Encoding]::ASCII)
$ui = New-PlayerWindow $Style
$ui.Answer = { param($line) try { $out.WriteLine($line) } catch { $ui.Finished = $true; $ui.Window.Close() } }
$state = @{ Next=$in.ReadLineAsync() }
$timer = [Windows.Threading.DispatcherTimer]::new()
$timer.Interval = [TimeSpan]::FromMilliseconds(40)
$timer.Add_Tick({
  try {
    while ($state.Next.IsCompleted) {
      $line = $state.Next.Result
      # The manager is done, or gone.
      if ($null -eq $line) { $timer.Stop(); $ui.Finished = $true; $ui.Window.Close(); [Windows.Threading.Dispatcher]::ExitAllFrames(); return }
      Show-PlayerPage $ui ([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($line)) | ConvertFrom-Json)
      if (!$ui.Window.IsVisible) {
        $ui.Window.Show()
        # Windows allows this only while the player is still in the window that started it, not over another program.
        [void]$ui.Window.Activate()
        foreach ($button in $ui.Buttons.Children) { if ($button.IsDefault) { [void]$button.Focus() } }
      }
      $state.Next = $in.ReadLineAsync()
    }
  } catch { [Environment]::Exit(3) }
})
$timer.Start()
$out.WriteLine('READY')
[Windows.Threading.Dispatcher]::Run()
