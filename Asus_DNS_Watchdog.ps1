<#PSScriptInfo

.VERSION 1.0.1

.GUID 73174749-59db-488a-b142-0f2df9d5229e

.AUTHOR waresoft

.COMPANYNAME waresoft

.COPYRIGHT Licensed under the MIT License — Copyright (c) 2026 Danny Wareham (waresoft / 2civics)

.TAGS ASUS ASUSWRT Router DNS Watchdog iptables JFFS SSH WPF GUI Networking

.LICENSEURI https://opensource.org/licenses/MIT

.PROJECTURI https://github.com/2civics/Asus-Dns-Watchdog

.RELEASENOTES
v1.0.1: Now Authenticode-signed with my code-signing certificate. No functional changes from the previous version.

Initial release (v1.0.0): Dark-mode WPF GUI to audit, deploy, and self-heal an iptables Port 53 DNAT and IPv6 DNS REJECT watchdog script and cron job on ASUS routers over SSH.

#>

<#
.DESCRIPTION
    A dark-mode Windows WPF GUI to audit, deploy, and self-heal an iptables Port 53 DNS redirect watchdog on ASUS routers over SSH—serving as a drop-in replacement for the missing DNS Director feature on models like the ASUS ZenWiFi XT8 v2.
#>

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase;

<# Enable native Windows 10/11 dark title bar and hide console window #>
$Win32Code = @"
using System;
using System.Runtime.InteropServices;
public class DwmTheme {
    [DllImport("dwmapi.dll")]
    public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);
}
public class ConsoleWindow {
    [DllImport("kernel32.dll")]
    public static extern IntPtr GetConsoleWindow();
    [DllImport("user32.dll")]
    public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
}
"@
Add-Type -TypeDefinition $Win32Code -ErrorAction SilentlyContinue;
$ConsoleHwnd = [ConsoleWindow]::GetConsoleWindow();
if ($ConsoleHwnd -ne [IntPtr]::Zero) {
    [void][ConsoleWindow]::ShowWindow($ConsoleHwnd, 0);
}

<# Connection & Timer Configuration #>
$RouterIP     = "192.168.50.1";
$Username     = "admin";
$KeyPath      = "$env:USERPROFILE\.ssh\id_ed25519";
$DeviceLabel  = "ASUS Router";
$LanInterface = "br0";
$AutoCloseSec = 15; # Set to 0 to keep window pinned open

$router       = "$Username@$RouterIP";

<# Build Dark-Mode WPF Interface #>
[xml]$Xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="ASUS Router - DNS Watchdog"
        Width="780" SizeToContent="Height"
        MinWidth="720" MaxWidth="960"
        WindowStartupLocation="CenterScreen"
        Background="#121417" Foreground="#E6EDF3"
        FontFamily="Segoe UI" FontSize="12.5">

    <Window.Resources>
        <Style x:Key="ActionBtn" TargetType="Button">
            <Setter Property="Background" Value="#21262D"/>
            <Setter Property="Foreground" Value="#E6EDF3"/>
            <Setter Property="BorderBrush" Value="#30363D"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="12,5"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="BtnBorder"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="5"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="BtnBorder" Property="Background" Value="#30363D"/>
                                <Setter TargetName="BtnBorder" Property="BorderBrush" Value="#484F58"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
    </Window.Resources>

    <Grid Margin="16">
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>

        <!-- 1. Hero Status Banner -->
        <Border x:Name="BannerBorder" Grid.Row="0"
                Background="#161B22" BorderBrush="#30363D" BorderThickness="1"
                CornerRadius="8" Padding="14,12" Margin="0,0,0,12">
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="Auto"/>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>

                <Border x:Name="BannerIconBg" Grid.Column="0" Width="38" Height="38"
                        CornerRadius="8" Background="#1F2937" Margin="0,0,12,0"
                        VerticalAlignment="Center">
                    <Path x:Name="BannerIcon" Width="20" Height="20" Stretch="Uniform"
                          Fill="#38BDF8" HorizontalAlignment="Center" VerticalAlignment="Center"
                          Data="M12,1L3,5V11C3,16.55 6.84,21.74 12,23C17.16,21.74 21,16.55 21,11V5L12,1M12,7C13.4,7 14.8,8.1 14.8,9.5V11C15.4,11 16,11.6 16,12.3V15.8C16,16.4 15.4,17 14.7,17H9.2C8.6,17 8,16.4 8,15.7V12.2C8,11.6 8.6,11 9.2,11V9.5C9.2,8.1 10.6,7 12,7M12,8.2C11.2,8.2 10.5,8.7 10.5,9.5V11H13.5V9.5C13.5,8.7 12.8,8.2 12,8.2Z"/>
                </Border>

                <StackPanel Grid.Column="1" VerticalAlignment="Center">
                    <TextBlock x:Name="BannerTitle" Text="AUDITING DNS WATCHDOG STATE..."
                               FontSize="14.5" FontWeight="Bold" Foreground="#F0F6FC"/>
                    <TextBlock x:Name="BannerSubtitle" Text="Connecting to router over SSH to inspect NAT redirects, script, and cron..."
                               FontSize="12" Foreground="#8B949E" Margin="0,2,0,0"/>
                </StackPanel>

                <Border Grid.Column="2" Background="#0D1117" BorderBrush="#30363D"
                        BorderThickness="1" CornerRadius="12" Padding="10,4"
                        VerticalAlignment="Center">
                    <StackPanel Orientation="Horizontal">
                        <Ellipse x:Name="ConnDot" Width="8" Height="8" Fill="#38BDF8" Margin="0,0,6,0" VerticalAlignment="Center"/>
                        <TextBlock x:Name="ConnLabel" Text="admin@192.168.50.1" FontFamily="Consolas" FontSize="11.5" Foreground="#C9D1D9"/>
                    </StackPanel>
                </Border>
            </Grid>
        </Border>

        <!-- 2. Three-Card Health Matrix -->
        <Grid Grid.Row="1" Margin="0,0,0,12">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="10"/>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="10"/>
                <ColumnDefinition Width="*"/>
            </Grid.ColumnDefinitions>

            <!-- Card 1: NAT PREROUTING Rules -->
            <Border x:Name="CardRulesBorder" Grid.Column="0" Background="#161B22"
                    BorderBrush="#30363D" BorderThickness="1" CornerRadius="8" Padding="12">
                <StackPanel>
                    <DockPanel Margin="0,0,0,8">
                        <TextBlock Text="NAT PREROUTING" FontSize="11" FontWeight="Bold" Foreground="#8B949E" DockPanel.Dock="Left"/>
                        <Border x:Name="CardRulesPill" Background="#21262D" CornerRadius="4" Padding="6,1" DockPanel.Dock="Right" HorizontalAlignment="Right">
                            <TextBlock x:Name="CardRulesBadge" Text="CHECKING" FontSize="10" FontWeight="Bold" Foreground="#8B949E"/>
                        </Border>
                    </DockPanel>
                    <TextBlock x:Name="CardRulesStatus" Text="Inspecting iptables..." FontSize="13.5" FontWeight="SemiBold" Foreground="#E6EDF3"/>
                    <TextBlock x:Name="CardRulesDetail" Text="Target: dport 53 DNAT" FontSize="11" Foreground="#8B949E" Margin="0,4,0,0" TextTrimming="CharacterEllipsis"/>
                </StackPanel>
            </Border>

            <!-- Card 2: Watchdog Script File -->
            <Border x:Name="CardFileBorder" Grid.Column="2" Background="#161B22"
                    BorderBrush="#30363D" BorderThickness="1" CornerRadius="8" Padding="12">
                <StackPanel>
                    <DockPanel Margin="0,0,0,8">
                        <TextBlock Text="WATCHDOG SCRIPT" FontSize="11" FontWeight="Bold" Foreground="#8B949E" DockPanel.Dock="Left"/>
                        <Border x:Name="CardFilePill" Background="#21262D" CornerRadius="4" Padding="6,1" DockPanel.Dock="Right" HorizontalAlignment="Right">
                            <TextBlock x:Name="CardFileBadge" Text="PENDING" FontSize="10" FontWeight="Bold" Foreground="#8B949E"/>
                        </Border>
                    </DockPanel>
                    <TextBlock x:Name="CardFileStatus" Text="Waiting..." FontSize="13.5" FontWeight="SemiBold" Foreground="#E6EDF3"/>
                    <TextBlock x:Name="CardFileDetail" Text="/jffs/dns_watchdog.sh" FontFamily="Consolas" FontSize="11" Foreground="#8B949E" Margin="0,4,0,0" TextTrimming="CharacterEllipsis"/>
                </StackPanel>
            </Border>

            <!-- Card 3: Cron Job -->
            <Border x:Name="CardCronBorder" Grid.Column="4" Background="#161B22"
                    BorderBrush="#30363D" BorderThickness="1" CornerRadius="8" Padding="12">
                <StackPanel>
                    <DockPanel Margin="0,0,0,8">
                        <TextBlock Text="CRON DAEMON" FontSize="11" FontWeight="Bold" Foreground="#8B949E" DockPanel.Dock="Left"/>
                        <Border x:Name="CardCronPill" Background="#21262D" CornerRadius="4" Padding="6,1" DockPanel.Dock="Right" HorizontalAlignment="Right">
                            <TextBlock x:Name="CardCronBadge" Text="PENDING" FontSize="10" FontWeight="Bold" Foreground="#8B949E"/>
                        </Border>
                    </DockPanel>
                    <TextBlock x:Name="CardCronStatus" Text="Waiting..." FontSize="13.5" FontWeight="SemiBold" Foreground="#E6EDF3"/>
                    <TextBlock x:Name="CardCronDetail" Text="*/5 * * * * (cru l)" FontFamily="Consolas" FontSize="11" Foreground="#8B949E" Margin="0,4,0,0" TextTrimming="CharacterEllipsis"/>
                </StackPanel>
            </Border>
        </Grid>

        <!-- 3. Telemetry & Audit Console -->
        <Border Grid.Row="2" Background="#0D1117" BorderBrush="#30363D" BorderThickness="1"
                CornerRadius="8" Padding="10" Margin="0,0,0,12">
            <StackPanel>
                <DockPanel Margin="2,0,2,6">
                    <TextBlock Text="EXECUTION TELEMETRY" FontSize="10.5" FontWeight="Bold" Foreground="#8B949E" DockPanel.Dock="Left"/>
                    <TextBlock Text="IPv4 DNAT + IPv6 DNS REJECT" FontSize="10.5" Foreground="#6E7681" DockPanel.Dock="Right" HorizontalAlignment="Right"/>
                </DockPanel>
                <RichTextBox x:Name="LogBox" Height="175" IsReadOnly="True"
                             Background="#0D1117" Foreground="#C9D1D9"
                             BorderThickness="0" FontFamily="Consolas" FontSize="12"
                             VerticalScrollBarVisibility="Auto">
                    <FlowDocument PagePadding="2"/>
                </RichTextBox>
            </StackPanel>
        </Border>

        <!-- 4. Countdown Bar & Interactive Controls -->
        <Grid Grid.Row="3">
            <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
            </Grid.RowDefinitions>

            <ProgressBar x:Name="CountdownBar" Grid.Row="0" Height="3" Minimum="0" Maximum="100" Value="100"
                         Background="#21262D" Foreground="#3FB950" BorderThickness="0" Margin="0,0,0,10"/>

            <DockPanel Grid.Row="1">
                <TextBlock x:Name="CountdownText" DockPanel.Dock="Left" VerticalAlignment="Center"
                           Text="Running diagnostics..." Foreground="#8B949E" FontSize="11.5"/>

                <StackPanel Orientation="Horizontal" DockPanel.Dock="Right" HorizontalAlignment="Right">
                    <Button x:Name="PinBtn" Content="Keep Open" Style="{StaticResource ActionBtn}" Margin="0,0,8,0"/>
                    <Button x:Name="RebuildBtn" Content="Force Rebuild" Style="{StaticResource ActionBtn}" Margin="0,0,8,0"/>
                    <Button x:Name="ReauditBtn" Content="Re-Audit (F5)" Style="{StaticResource ActionBtn}"/>
                </StackPanel>
            </DockPanel>
        </Grid>
    </Grid>
</Window>
"@

$Reader          = New-Object System.Xml.XmlNodeReader $Xaml;
$Window          = [Windows.Markup.XamlReader]::Load($Reader);

$BannerBorder    = $Window.FindName("BannerBorder");
$BannerIconBg    = $Window.FindName("BannerIconBg");
$BannerIcon      = $Window.FindName("BannerIcon");
$BannerTitle     = $Window.FindName("BannerTitle");
$BannerSubtitle  = $Window.FindName("BannerSubtitle");
$ConnDot         = $Window.FindName("ConnDot");
$ConnLabel       = $Window.FindName("ConnLabel");

$CardRulesBorder = $Window.FindName("CardRulesBorder");
$CardRulesPill   = $Window.FindName("CardRulesPill");
$CardRulesBadge  = $Window.FindName("CardRulesBadge");
$CardRulesStatus = $Window.FindName("CardRulesStatus");
$CardRulesDetail = $Window.FindName("CardRulesDetail");

$CardFileBorder  = $Window.FindName("CardFileBorder");
$CardFilePill    = $Window.FindName("CardFilePill");
$CardFileBadge   = $Window.FindName("CardFileBadge");
$CardFileStatus  = $Window.FindName("CardFileStatus");
$CardFileDetail  = $Window.FindName("CardFileDetail");

$CardCronBorder  = $Window.FindName("CardCronBorder");
$CardCronPill    = $Window.FindName("CardCronPill");
$CardCronBadge   = $Window.FindName("CardCronBadge");
$CardCronStatus  = $Window.FindName("CardCronStatus");
$CardCronDetail  = $Window.FindName("CardCronDetail");

$LogBox          = $Window.FindName("LogBox");
$CountdownBar    = $Window.FindName("CountdownBar");
$CountdownText   = $Window.FindName("CountdownText");
$PinBtn          = $Window.FindName("PinBtn");
$RebuildBtn      = $Window.FindName("RebuildBtn");
$ReauditBtn      = $Window.FindName("ReauditBtn");

<# Populate Dynamic Labels #>
$Window.Title         = "$DeviceLabel - DNS Watchdog";
$ConnLabel.Text       = $router;
$CardRulesDetail.Text = "Target: dport 53 DNAT to $RouterIP";

<# Apply Windows 10/11 Dark Title Bar #>
$Window.Add_SourceInitialized({
    $Hwnd = (New-Object System.Windows.Interop.WindowInteropHelper($Window)).Handle;
    $UseDark = 1;
    [void][DwmTheme]::DwmSetWindowAttribute($Hwnd, 20, [ref]$UseDark, 4);
    [void][DwmTheme]::DwmSetWindowAttribute($Hwnd, 19, [ref]$UseDark, 4);
});

<# UI Helpers #>
$BrushConverter = New-Object System.Windows.Media.BrushConverter;
function Get-Brush([string]$Hex) {
    return $BrushConverter.ConvertFromString($Hex);
}

function Write-Telemetry([string]$Level = "INFO", [string]$Message) {
    $Colors = @{
        INFO  = "#8B949E";
        CHECK = "#38BDF8";
        OK    = "#3FB950";
        WARN  = "#D29922";
        HEAL  = "#A371F7";
        ERR   = "#F85149";
    };
    $Time = (Get-Date).ToString("HH:mm:ss");
    $Para = New-Object System.Windows.Documents.Paragraph;
    $Para.Margin = New-Object System.Windows.Thickness(0, 1, 0, 2);

    $RunTime = New-Object System.Windows.Documents.Run("[$Time] ");
    $RunTime.Foreground = Get-Brush "#6E7681";

    $Tag = ("[{0}]" -f $Level).PadRight(8);
    $RunTag = New-Object System.Windows.Documents.Run($Tag);
    $RunTag.Foreground = Get-Brush $Colors[$Level];
    $RunTag.FontWeight = [System.Windows.FontWeights]::Bold;

    $RunMsg = New-Object System.Windows.Documents.Run($Message);
    $RunMsg.Foreground = Get-Brush "#E6EDF3";

    $Para.Inlines.Add($RunTime);
    $Para.Inlines.Add($RunTag);
    $Para.Inlines.Add($RunMsg);

    $LogBox.Document.Blocks.Add($Para);
    $LogBox.ScrollToEnd();
}

function Set-CardState([string]$Card, [string]$State, [string]$Badge, [string]$Status, [string]$Detail = "") {
    $Styles = @{
        CHECKING = @{ Border = "#38BDF8"; PillBg = "#13233A"; Text = "#38BDF8" };
        OK       = @{ Border = "#238636"; PillBg = "#12261E"; Text = "#3FB950" };
        WARN     = @{ Border = "#9E6A03"; PillBg = "#2B2111"; Text = "#D29922" };
        ERR      = @{ Border = "#DA3633"; PillBg = "#2A1517"; Text = "#F85149" };
    };
    $S = $Styles[$State];

    switch ($Card) {
        "Rules" {
            $CardRulesBorder.BorderBrush = Get-Brush $S.Border;
            $CardRulesPill.Background    = Get-Brush $S.PillBg;
            $CardRulesBadge.Foreground   = Get-Brush $S.Text;
            $CardRulesBadge.Text         = $Badge;
            $CardRulesStatus.Text        = $Status;
            if ($Detail) { $CardRulesDetail.Text = $Detail; };
        }
        "File" {
            $CardFileBorder.BorderBrush = Get-Brush $S.Border;
            $CardFilePill.Background    = Get-Brush $S.PillBg;
            $CardFileBadge.Foreground   = Get-Brush $S.Text;
            $CardFileBadge.Text         = $Badge;
            $CardFileStatus.Text        = $Status;
            if ($Detail) { $CardFileDetail.Text = $Detail; };
        }
        "Cron" {
            $CardCronBorder.BorderBrush = Get-Brush $S.Border;
            $CardCronPill.Background    = Get-Brush $S.PillBg;
            $CardCronBadge.Foreground   = Get-Brush $S.Text;
            $CardCronBadge.Text         = $Badge;
            $CardCronStatus.Text        = $Status;
            if ($Detail) { $CardCronDetail.Text = $Detail; };
        }
    };
}

function Set-BannerState([string]$State, [string]$Title, [string]$Subtitle) {
    $Styles = @{
        WORKING = @{ Bg = "#161B22"; Border = "#30363D"; IconBg = "#13233A"; Accent = "#38BDF8" };
        OK      = @{ Bg = "#111D18"; Border = "#238636"; IconBg = "#163024"; Accent = "#3FB950" };
        HEAL    = @{ Bg = "#1E1912"; Border = "#9E6A03"; IconBg = "#2E2312"; Accent = "#D29922" };
        ERR     = @{ Bg = "#201315"; Border = "#DA3633"; IconBg = "#33181B"; Accent = "#F85149" };
    };
    $S = $Styles[$State];
    $BannerBorder.Background   = Get-Brush $S.Bg;
    $BannerBorder.BorderBrush  = Get-Brush $S.Border;
    $BannerIconBg.Background   = Get-Brush $S.IconBg;
    $BannerIcon.Fill           = Get-Brush $S.Accent;
    $ConnDot.Fill              = Get-Brush $S.Accent;
    $BannerTitle.Text          = $Title;
    $BannerSubtitle.Text       = $Subtitle;
    $CountdownBar.Foreground   = Get-Brush $S.Accent;
}

<# Watchdog Payload streamed as pure UTF-8 LF bytes (no PowerShell CRLF pipe) #>
function Deploy-FullWatchdog {
    $payload = @"
cat << 'EOF' > /jffs/dns_watchdog.sh
#!/bin/sh
PATH=/bin:/sbin:/usr/bin:/usr/sbin
if ! iptables -t nat -L PREROUTING -n | grep -q "$RouterIP"; then
    logger -t "DNS_WATCHDOG" "Rules missing. Injecting Port 53 redirects."
    iptables -t nat -D PREROUTING -i $LanInterface -p udp --dport 53 -j DNAT --to $RouterIP 2>/dev/null
    iptables -t nat -I PREROUTING -i $LanInterface -p udp --dport 53 -j DNAT --to $RouterIP
    iptables -t nat -D PREROUTING -i $LanInterface -p tcp --dport 53 -j DNAT --to $RouterIP 2>/dev/null
    iptables -t nat -I PREROUTING -i $LanInterface -p tcp --dport 53 -j DNAT --to $RouterIP
    ip6tables -D FORWARD -i $LanInterface -p udp --dport 53 -j REJECT 2>/dev/null
    ip6tables -I FORWARD -i $LanInterface -p udp --dport 53 -j REJECT
    ip6tables -D FORWARD -i $LanInterface -p tcp --dport 53 -j REJECT 2>/dev/null
    ip6tables -I FORWARD -i $LanInterface -p tcp --dport 53 -j REJECT
else
    logger -t "DNS_WATCHDOG" "Rules present. No action taken."
fi
EOF
chmod +x /jffs/dns_watchdog.sh
cru a dns_watchdog "*/5 * * * * /jffs/dns_watchdog.sh"
sh /jffs/dns_watchdog.sh
exit 0
"@

    $payload = ($payload -replace "`r`n", "`n") + "`n";

    $psi = New-Object System.Diagnostics.ProcessStartInfo;
    $psi.FileName = "ssh.exe";
    $psi.Arguments = "-T -o BatchMode=yes -o ConnectTimeout=5 -i `"$KeyPath`" $router";
    $psi.UseShellExecute = $false;
    $psi.RedirectStandardInput = $true;
    $psi.RedirectStandardOutput = $true;
    $psi.RedirectStandardError = $true;
    $psi.CreateNoWindow = $true;

    $proc = [System.Diagnostics.Process]::Start($psi);
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false);
    $bytes = $utf8NoBom.GetBytes($payload);
    $proc.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length);
    $proc.StandardInput.BaseStream.Flush();
    $proc.StandardInput.Close();

    $stdOut = $proc.StandardOutput.ReadToEnd();
    $stdErr = $proc.StandardError.ReadToEnd();
    $proc.WaitForExit();

    $global:LASTEXITCODE = $proc.ExitCode;
    return ("$stdOut`n$stdErr").Trim();
}

<# Timers & State Machine #>
$Script:AuditStep       = 0;
$Script:ForceRebuild    = $false;
$Script:rulesPresent    = $false;
$Script:filePresent     = $false;
$Script:cronPresent     = $false;
$Script:AutoClosePaused = ($AutoCloseSec -le 0);
$Script:CountdownStart  = [DateTime]::MinValue;

$CountdownTimer = New-Object System.Windows.Threading.DispatcherTimer;
$CountdownTimer.Interval = [TimeSpan]::FromMilliseconds(200);
$CountdownTimer.Add_Tick({
    if ($Script:AutoClosePaused) {
        $CountdownTimer.Stop();
        return;
    };
    $Elapsed   = ([DateTime]::Now - $Script:CountdownStart).TotalSeconds;
    $Remaining = [Math]::Max(0, $AutoCloseSec - $Elapsed);
    $Pct       = ($Remaining / $AutoCloseSec) * 100;
    $CountdownBar.Value = $Pct;

    $TimeLeft = [TimeSpan]::FromSeconds([Math]::Ceiling($Remaining)).ToString("mm\:ss");
    $CountdownText.Text = "Audit complete. Auto-closing in $TimeLeft... (Esc to close)";

    if ($Remaining -le 0) {
        $CountdownTimer.Stop();
        $Window.Close();
    };
});

function Stop-AutoClose {
    if (-not $Script:AutoClosePaused) {
        $Script:AutoClosePaused = $true;
        $CountdownTimer.Stop();
        $CountdownBar.Value = 100;
        $CountdownText.Text = "Auto-close paused. Press Esc to close or F5 to re-audit.";
        $PinBtn.Content = "Pinned";
        $PinBtn.IsEnabled = $false;
    };
}

if ($Script:AutoClosePaused) {
    $CountdownBar.Value = 100;
    $CountdownText.Text = "Auto-close disabled. Press Esc to close or F5 to re-audit.";
    $PinBtn.Content = "Pinned";
    $PinBtn.IsEnabled = $false;
}

$AuditTimer = New-Object System.Windows.Threading.DispatcherTimer;
$AuditTimer.Interval = [TimeSpan]::FromMilliseconds(90);
$AuditTimer.Add_Tick({
    switch ($Script:AuditStep) {
        0 {
            $ReauditBtn.IsEnabled = $false;
            $RebuildBtn.IsEnabled = $false;
            Set-BannerState "WORKING" "AUDITING DNS WATCHDOG STATE..." "Running SSH diagnostics against $router";
            Set-CardState "Rules" "CHECKING" "CHECKING" "Querying NAT...";
            Set-CardState "File"  "CHECKING" "QUEUED"   "Waiting...";
            Set-CardState "Cron"  "CHECKING" "QUEUED"   "Waiting...";
            Write-Telemetry "CHECK" "Auditing DNS Watchdog State...";
            $Script:AuditStep = 1;
        }

        1 {
            $currentRules = ssh -n -o BatchMode=yes -o ConnectTimeout=5 -i "$KeyPath" $router "iptables -t nat -S PREROUTING" 2>&1;
            if ($LASTEXITCODE -ne 0) {
                $AuditTimer.Stop();
                $ErrMsg = ($currentRules | Out-String).Trim();
                if (-not $ErrMsg) { $ErrMsg = "SSH connection failed."; };
                Set-BannerState "ERR" "SSH CONNECTION FAILED" "Unable to reach $router";
                Set-CardState "Rules" "ERR" "ERROR" "Unreachable";
                Set-CardState "File"  "ERR" "ERROR" "Unreachable";
                Set-CardState "Cron"  "ERR" "ERROR" "Unreachable";
                Write-Telemetry "ERR" "SSH failure: $ErrMsg";
                Stop-AutoClose;
                $ReauditBtn.IsEnabled = $true;
                $RebuildBtn.IsEnabled = $true;
                return;
            };

            $Script:rulesPresent = (($currentRules -join "") -match "dport 53 -j DNAT");
            if ($Script:rulesPresent) {
                $DnatCount = @($currentRules | Where-Object { $_ -match "dport 53 -j DNAT" }).Count;
                Set-CardState "Rules" "OK" "ACTIVE" "$DnatCount DNAT rule(s) active" "Redirecting :53 to $RouterIP";
                Write-Telemetry "OK" "Rules Present: True ($DnatCount PREROUTING DNAT rules matched)";
            } else {
                Set-CardState "Rules" "WARN" "MISSING" "No Port 53 DNAT" "Redirects not found in PREROUTING";
                Write-Telemetry "WARN" "Rules Present: False (dport 53 DNAT missing)";
            };
            $Script:AuditStep = 2;
        }

        2 {
            Set-CardState "File" "CHECKING" "CHECKING" "Checking /jffs...";
            $fileExists = ssh -n -o BatchMode=yes -o ConnectTimeout=5 -i "$KeyPath" $router "[ -f /jffs/dns_watchdog.sh ] && echo 'YES' || echo 'NO'" 2>&1;
            $Script:filePresent = (($fileExists -join "") -match "YES");

            if ($Script:filePresent) {
                Set-CardState "File" "OK" "PRESENT" "Script verified" "/jffs/dns_watchdog.sh";
                Write-Telemetry "OK" "File Present:  True (/jffs/dns_watchdog.sh exists)";
            } else {
                Set-CardState "File" "ERR" "MISSING" "Script missing" "/jffs/dns_watchdog.sh not found";
                Write-Telemetry "WARN" "File Present:  False (/jffs/dns_watchdog.sh missing)";
            };
            $Script:AuditStep = 3;
        }

        3 {
            Set-CardState "Cron" "CHECKING" "CHECKING" "Querying cru l...";
            $cronCheck = ssh -n -o BatchMode=yes -o ConnectTimeout=5 -i "$KeyPath" $router "cru l" 2>&1;
            $Script:cronPresent = (($cronCheck -join "") -match "\*/5 \* \* \* \* /jffs/dns_watchdog\.sh");

            if ($Script:cronPresent) {
                Set-CardState "Cron" "OK" "SCHEDULED" "Every 5 minutes" "*/5 * * * * /jffs/dns_watchdog.sh";
                Write-Telemetry "OK" "Cron Present:  True (dns_watchdog scheduled every 5m)";
            } else {
                Set-CardState "Cron" "ERR" "MISSING" "Job not scheduled" "Missing from cru l output";
                Write-Telemetry "WARN" "Cron Present:  False (cron entry missing)";
            };
            $Script:AuditStep = 4;
        }

        4 {
            if (-not $Script:ForceRebuild -and $Script:filePresent -and $Script:cronPresent) {
                if (-not $Script:rulesPresent) {
                    Set-BannerState "HEAL" "SELF-HEALING: INJECTING DNS RULES" "File and cron are present, but rules are missing. Triggering script...";
                    Write-Telemetry "HEAL" "File and cron are present, but rules are missing. Triggering script to inject rules...";
                    $null = ssh -n -o BatchMode=yes -o ConnectTimeout=5 -i "$KeyPath" $router "sh /jffs/dns_watchdog.sh" 2>&1;

                    $VerifyRules = ssh -n -o BatchMode=yes -o ConnectTimeout=5 -i "$KeyPath" $router "iptables -t nat -S PREROUTING" 2>&1;
                    if (($VerifyRules -join "") -match "dport 53 -j DNAT") {
                        $DnatCount = @($VerifyRules | Where-Object { $_ -match "dport 53 -j DNAT" }).Count;
                        Set-CardState "Rules" "OK" "INJECTED" "$DnatCount DNAT rule(s) active" "Injected via dns_watchdog.sh";
                        Set-BannerState "OK" "RULES INJECTED SUCCESSFULLY" "Port 53 IPv4 DNAT and IPv6 REJECT rules are now active.";
                        Write-Telemetry "OK" "Rules injected successfully.";
                    } else {
                        Set-BannerState "ERR" "RULE INJECTION FAILED" "Script executed but DNAT rules were not detected.";
                        Write-Telemetry "ERR" "Verification failed after running /jffs/dns_watchdog.sh.";
                        Stop-AutoClose;
                    };
                } else {
                    Set-BannerState "OK" "ALL SYSTEMS NOMINAL" "File, cron job, and rules are all present.";
                    Write-Telemetry "OK" "File, cron job, and rules are all present.";
                };
            } else {
                $Reason = if ($Script:ForceRebuild) { "Manual rebuild triggered" } else { "File or cron job is missing" };
                Set-BannerState "HEAL" "REBUILDING WATCHDOG & INJECTING RULES" "$Reason. Rebuilding file, cron, and injecting rules...";
                Write-Telemetry "HEAL" "$Reason. Rebuilding file, cron, and injecting rules...";

                $DeployOut = Deploy-FullWatchdog;
                if ($LASTEXITCODE -eq 0) {
                    Set-CardState "File"  "OK" "DEPLOYED"   "Script created"    "chmod +x /jffs/dns_watchdog.sh";
                    Set-CardState "Cron"  "OK" "REGISTERED" "Every 5 minutes"   "cru a dns_watchdog active";
                    Set-CardState "Rules" "OK" "INJECTED"   "DNAT rules active" "IPv4 :53 DNAT + IPv6 REJECT";
                    Set-BannerState "OK" "RECOVERY COMPLETE" "File, cron, and rules have been deployed.";
                    Write-Telemetry "OK" "Recovery complete. File, cron, and rules have been deployed.";
                } else {
                    $ErrText = ($DeployOut | Out-String).Trim();
                    Set-BannerState "ERR" "RECOVERY FAILED" "Error deploying watchdog payload over SSH.";
                    Write-Telemetry "ERR" "Deployment error: $ErrText";
                    Stop-AutoClose;
                };
            };

            $Script:ForceRebuild  = $false;
            $ReauditBtn.IsEnabled = $true;
            $RebuildBtn.IsEnabled = $true;
            $AuditTimer.Stop();

            if (-not $Script:AutoClosePaused) {
                $Script:CountdownStart = [DateTime]::Now;
                $CountdownTimer.Start();
            };
        }
    };
});

function Start-Audit([bool]$Rebuild = $false) {
    $CountdownTimer.Stop();
    $LogBox.Document.Blocks.Clear();
    $Script:ForceRebuild = $Rebuild;
    $Script:AuditStep = 0;
    $AuditTimer.Start();
}

<# Interactive Controls #>
$PinBtn.Add_Click({ Stop-AutoClose; });
$LogBox.Add_PreviewMouseDown({ Stop-AutoClose; });

$ReauditBtn.Add_Click({
    Stop-AutoClose;
    Start-Audit $false;
});

$RebuildBtn.Add_Click({
    Stop-AutoClose;
    $Confirm = [System.Windows.MessageBox]::Show(
        "Overwrite /jffs/dns_watchdog.sh, re-register the 5-minute cron job, and re-apply DNS firewall rules on " + $RouterIP + "?",
        "Confirm Watchdog Rebuild",
        "YesNo",
        "Question"
    );
    if ($Confirm -eq "Yes") {
        Start-Audit $true;
    };
});

$Window.Add_KeyDown({
    param($Sender, $EventArgs);
    if ($EventArgs.Key -eq 'Escape') { $Window.Close(); }
    elseif ($EventArgs.Key -eq 'F5') {
        Stop-AutoClose;
        Start-Audit $false;
    };
});

$Window.Add_ContentRendered({
    Start-Audit $false;
});

[void]$Window.ShowDialog();


# SIG # Begin signature block
# MII9HAYJKoZIhvcNAQcCoII9DTCCPQkCAQExDzANBglghkgBZQMEAgEFADB5Bgor
# BgEEAYI3AgEEoGswaTA0BgorBgEEAYI3AgEeMCYCAwEAAAQQH8w7YFlLCE63JNLG
# KX7zUQIBAAIBAAIBAAIBAAIBADAxMA0GCWCGSAFlAwQCAQUABCCsfwm+6e6b579+
# 98YlJ149X7ril2W8/r4pGMNYQq7IXqCCId4wggXMMIIDtKADAgECAhBUmNLR1FsZ
# lUgTecgRwIeZMA0GCSqGSIb3DQEBDAUAMHcxCzAJBgNVBAYTAlVTMR4wHAYDVQQK
# ExVNaWNyb3NvZnQgQ29ycG9yYXRpb24xSDBGBgNVBAMTP01pY3Jvc29mdCBJZGVu
# dGl0eSBWZXJpZmljYXRpb24gUm9vdCBDZXJ0aWZpY2F0ZSBBdXRob3JpdHkgMjAy
# MDAeFw0yMDA0MTYxODM2MTZaFw00NTA0MTYxODQ0NDBaMHcxCzAJBgNVBAYTAlVT
# MR4wHAYDVQQKExVNaWNyb3NvZnQgQ29ycG9yYXRpb24xSDBGBgNVBAMTP01pY3Jv
# c29mdCBJZGVudGl0eSBWZXJpZmljYXRpb24gUm9vdCBDZXJ0aWZpY2F0ZSBBdXRo
# b3JpdHkgMjAyMDCCAiIwDQYJKoZIhvcNAQEBBQADggIPADCCAgoCggIBALORKgeD
# Bmf9np3gx8C3pOZCBH8Ppttf+9Va10Wg+3cL8IDzpm1aTXlT2KCGhFdFIMeiVPvH
# or+Kx24186IVxC9O40qFlkkN/76Z2BT2vCcH7kKbK/ULkgbk/WkTZaiRcvKYhOuD
# PQ7k13ESSCHLDe32R0m3m/nJxxe2hE//uKya13NnSYXjhr03QNAlhtTetcJtYmrV
# qXi8LW9J+eVsFBT9FMfTZRY33stuvF4pjf1imxUs1gXmuYkyM6Nix9fWUmcIxC70
# ViueC4fM7Ke0pqrrBc0ZV6U6CwQnHJFnni1iLS8evtrAIMsEGcoz+4m+mOJyoHI1
# vnnhnINv5G0Xb5DzPQCGdTiO0OBJmrvb0/gwytVXiGhNctO/bX9x2P29Da6SZEi3
# W295JrXNm5UhhNHvDzI9e1eM80UHTHzgXhgONXaLbZ7LNnSrBfjgc10yVpRnlyUK
# xjU9lJfnwUSLgP3B+PR0GeUw9gb7IVc+BhyLaxWGJ0l7gpPKWeh1R+g/OPTHU3mg
# trTiXFHvvV84wRPmeAyVWi7FQFkozA8kwOy6CXcjmTimthzax7ogttc32H83rwjj
# O3HbbnMbfZlysOSGM1l0tRYAe1BtxoYT2v3EOYI9JACaYNq6lMAFUSw0rFCZE4e7
# swWAsk0wAly4JoNdtGNz764jlU9gKL431VulAgMBAAGjVDBSMA4GA1UdDwEB/wQE
# AwIBhjAPBgNVHRMBAf8EBTADAQH/MB0GA1UdDgQWBBTIftJqhSobyhmYBAcnz1AQ
# T2ioojAQBgkrBgEEAYI3FQEEAwIBADANBgkqhkiG9w0BAQwFAAOCAgEAr2rd5hnn
# LZRDGU7L6VCVZKUDkQKL4jaAOxWiUsIWGbZqWl10QzD0m/9gdAmxIR6QFm3FJI9c
# Zohj9E/MffISTEAQiwGf2qnIrvKVG8+dBetJPnSgaFvlVixlHIJ+U9pW2UYXeZJF
# xBA2CFIpF8svpvJ+1Gkkih6PsHMNzBxKq7Kq7aeRYwFkIqgyuH4yKLNncy2RtNwx
# AQv3Rwqm8ddK7VZgxCwIo3tAsLx0J1KH1r6I3TeKiW5niB31yV2g/rarOoDXGpc8
# FzYiQR6sTdWD5jw4vU8w6VSp07YEwzJ2YbuwGMUrGLPAgNW3lbBeUU0i/OxYqujY
# lLSlLu2S3ucYfCFX3VVj979tzR/SpncocMfiWzpbCNJbTsgAlrPhgzavhgplXHT2
# 6ux6anSg8Evu75SjrFDyh+3XOjCDyft9V77l4/hByuVkrrOj7FjshZrM77nq81YY
# uVxzmq/FdxeDWds3GhhyVKVB0rYjdaNDmuV3fJZ5t0GNv+zcgKCf0Xd1WF81E+Al
# GmcLfc4l+gcK5GEh2NQc5QfGNpn0ltDGFf5Ozdeui53bFv0ExpK91IjmqaOqu/dk
# ODtfzAzQNb50GQOmxapMomE2gj4d8yu8l13bS3g7LfU772Aj6PXsCyM2la+YZr9T
# 03u4aUoqlmZpxJTG9F9urJh4iIAGXKKy7aIwggacMIIEhKADAgECAhMzAA5QoBzA
# 6RqoUzgTAAAADlCgMA0GCSqGSIb3DQEBDAUAMFoxCzAJBgNVBAYTAlVTMR4wHAYD
# VQQKExVNaWNyb3NvZnQgQ29ycG9yYXRpb24xKzApBgNVBAMTIk1pY3Jvc29mdCBJ
# RCBWZXJpZmllZCBDUyBFT0MgQ0EgMDMwHhcNMjYxMjIzMDA0NTU1WhcNMjYxMjI2
# MDA0NTU1WjBdMQswCQYDVQQGEwJVUzELMAkGA1UECBMCcGExETAPBgNVBAcTCEFu
# bnZpbGxlMRYwFAYDVQQKEw1EYW5ueSBXYXJlaGFtMRYwFAYDVQQDEw1EYW5ueSBX
# YXJlaGFtMIIBojANBgkqhkiG9w0BAQEFAAOCAY8AMIIBigKCAYEAiTAUMp6jgfJZ
# t2Obo1DtszAzjKqmTTOAUBiJdsKbK7j9/Ke3Li4xUsdYWAvYZJqHvZvd70caa1pY
# Fnk/4t4mVFeEhLrFSkLA3y9t/tiwFHsvaChOSsIEKo/u888ELANwjYVb24NMh2n5
# NR+zqrz3z91axyZiB0MBnRhM+Q2LegC9mzVTmyhKOMbQQTkObM/0sLxqeK+668xz
# H7FCepttVPUIBVYlo1G9EXzz0LeX9u0PhJLwQsLcshjBzP+Lw8+0jhvCCJAHXLnL
# Of21IGsDIqtgxLf0Nhj++QFGRcj601PbXzUhFINxS8GaUjxPZc7Nd0wwmVu6voe5
# Q9KotGxQkz3Amg93bL4qDwDfGQFF60z8ZuxXrLaC4t9D/OkCppisVSAAFgQfpR2N
# KfHzVzHHTwN7dqhyDACcsMIB67DBFq3q4ymAXBD75yF5bhGmZWZVVXuraRUrVJxU
# uq2mDExwiedKbVQysvoDVLlo3xLr/+3qYDNJertIjGZEaqX1YGe1AgMBAAGjggHW
# MIIB0jAMBgNVHRMBAf8EAjAAMA4GA1UdDwEB/wQEAwIHgDA9BgNVHSUENjA0Bgor
# BgEEAYI3YQEABggrBgEFBQcDAwYcKwYBBAGCN2GCzMacVYPZpoJ1g5y2qSaCwfeU
# ZjAdBgNVHQ4EFgQU2wDWOZDbuEbBZaIuOqdy9w88onUwHwYDVR0jBBgwFoAUa16l
# NMMFxWJKIVqOq3NgYtSsY4UwZwYDVR0fBGAwXjBcoFqgWIZWaHR0cDovL3d3dy5t
# aWNyb3NvZnQuY29tL3BraW9wcy9jcmwvTWljcm9zb2Z0JTIwSUQlMjBWZXJpZmll
# ZCUyMENTJTIwRU9DJTIwQ0ElMjAwMy5jcmwwdAYIKwYBBQUHAQEEaDBmMGQGCCsG
# AQUFBzAChlhodHRwOi8vd3d3Lm1pY3Jvc29mdC5jb20vcGtpb3BzL2NlcnRzL01p
# Y3Jvc29mdCUyMElEJTIwVmVyaWZpZWQlMjBDUyUyMEVPQyUyMENBJTIwMDMuY3J0
# MFQGA1UdIARNMEswSQYEVR0gADBBMD8GCCsGAQUFBwIBFjNodHRwOi8vd3d3Lm1p
# Y3Jvc29mdC5jb20vcGtpb3BzL0RvY3MvUmVwb3NpdG9yeS5odG0wDQYJKoZIhvcN
# AQEMBQADggIBAC1kWY+lIQpI/hIsKkaJzsOqKLeXlASV3k0M48MwgzmSh5/vGU09
# RYMtqQI+t2mmcJr9166c4MOUD8IwHIxSGh+lvsT4K+eap81ExdG+Y/z/y2N33aAO
# C3s1rI2rSydMBjwDjF92uG/bDB1gYfXgQxWKosjfH14on3shIHZ14hB7+7+1+xTS
# Jevda7AmaVDpzwSyn9oeBw0wWj+7TibguPG2Ug5Zoy15/H2x3v3lIiuIz0SpFUaR
# YLKSID1ywn7FlPUP7rUrjoJkn3SI3RvBieZRgvgYIW29dSeWCOiDhiYyef35NSrU
# J28o15bfSXYDMd1stp3z2CjbfsuoJ4YyZTqd/Se/sazINYlIncVsj81uRgrpAMn8
# joNmPAXlPC+fV57wMLanoqssN+V8JMUougxZ4O2yqfsjBBwXF1IULm4Eg4B2V8DU
# WSrKlnVdHMHZFPgbFEo/7372AqjfU37/L0uvEZThEPbe5m1d/Hnz2C1g5oLf8pUx
# cpyMd57cN4v5XcyMQDxtbujlVr2lCXm2CUFydhWJjBsnK8dHtOy9zS+oL+66UKZt
# 8mvTafxOwrQ605P1C3jmkoqUbqFWOgb/ooUAP22nDnD1us9z6F/GWrNKQk/D/D5+
# fznpMk10LnIN076UhamQdPL8eLKtOwoFL5bboMuTGCU2nxkpMvNM3hR6MIIGnDCC
# BISgAwIBAgITMwAOUKAcwOkaqFM4EwAAAA5QoDANBgkqhkiG9w0BAQwFADBaMQsw
# CQYDVQQGEwJVUzEeMBwGA1UEChMVTWljcm9zb2Z0IENvcnBvcmF0aW9uMSswKQYD
# VQQDEyJNaWNyb3NvZnQgSUQgVmVyaWZpZWQgQ1MgRU9DIENBIDAzMB4XDTI2MTIy
# MzAwNDU1NVoXDTI2MTIyNjAwNDU1NVowXTELMAkGA1UEBhMCVVMxCzAJBgNVBAgT
# AnBhMREwDwYDVQQHEwhBbm52aWxsZTEWMBQGA1UEChMNRGFubnkgV2FyZWhhbTEW
# MBQGA1UEAxMNRGFubnkgV2FyZWhhbTCCAaIwDQYJKoZIhvcNAQEBBQADggGPADCC
# AYoCggGBAIkwFDKeo4HyWbdjm6NQ7bMwM4yqpk0zgFAYiXbCmyu4/fynty4uMVLH
# WFgL2GSah72b3e9HGmtaWBZ5P+LeJlRXhIS6xUpCwN8vbf7YsBR7L2goTkrCBCqP
# 7vPPBCwDcI2FW9uDTIdp+TUfs6q898/dWscmYgdDAZ0YTPkNi3oAvZs1U5soSjjG
# 0EE5DmzP9LC8anivuuvMcx+xQnqbbVT1CAVWJaNRvRF889C3l/btD4SS8ELC3LIY
# wcz/i8PPtI4bwgiQB1y5yzn9tSBrAyKrYMS39DYY/vkBRkXI+tNT2181IRSDcUvB
# mlI8T2XOzXdMMJlbur6HuUPSqLRsUJM9wJoPd2y+Kg8A3xkBRetM/GbsV6y2guLf
# Q/zpAqaYrFUgABYEH6UdjSnx81cxx08De3aocgwAnLDCAeuwwRat6uMpgFwQ++ch
# eW4RpmVmVVV7q2kVK1ScVLqtpgxMcInnSm1UMrL6A1S5aN8S6//t6mAzSXq7SIxm
# RGql9WBntQIDAQABo4IB1jCCAdIwDAYDVR0TAQH/BAIwADAOBgNVHQ8BAf8EBAMC
# B4AwPQYDVR0lBDYwNAYKKwYBBAGCN2EBAAYIKwYBBQUHAwMGHCsGAQQBgjdhgszG
# nFWD2aaCdYOctqkmgsH3lGYwHQYDVR0OBBYEFNsA1jmQ27hGwWWiLjqncvcPPKJ1
# MB8GA1UdIwQYMBaAFGtepTTDBcViSiFajqtzYGLUrGOFMGcGA1UdHwRgMF4wXKBa
# oFiGVmh0dHA6Ly93d3cubWljcm9zb2Z0LmNvbS9wa2lvcHMvY3JsL01pY3Jvc29m
# dCUyMElEJTIwVmVyaWZpZWQlMjBDUyUyMEVPQyUyMENBJTIwMDMuY3JsMHQGCCsG
# AQUFBwEBBGgwZjBkBggrBgEFBQcwAoZYaHR0cDovL3d3dy5taWNyb3NvZnQuY29t
# L3BraW9wcy9jZXJ0cy9NaWNyb3NvZnQlMjBJRCUyMFZlcmlmaWVkJTIwQ1MlMjBF
# T0MlMjBDQSUyMDAzLmNydDBUBgNVHSAETTBLMEkGBFUdIAAwQTA/BggrBgEFBQcC
# ARYzaHR0cDovL3d3dy5taWNyb3NvZnQuY29tL3BraW9wcy9Eb2NzL1JlcG9zaXRv
# cnkuaHRtMA0GCSqGSIb3DQEBDAUAA4ICAQAtZFmPpSEKSP4SLCpGic7Dqii3l5QE
# ld5NDOPDMIM5koef7xlNPUWDLakCPrdppnCa/deunODDlA/CMByMUhofpb7E+Cvn
# mqfNRMXRvmP8/8tjd92gDgt7NayNq0snTAY8A4xfdrhv2wwdYGH14EMViqLI3x9e
# KJ97ISB2deIQe/u/tfsU0iXr3WuwJmlQ6c8Esp/aHgcNMFo/u04m4LjxtlIOWaMt
# efx9sd795SIriM9EqRVGkWCykiA9csJ+xZT1D+61K46CZJ90iN0bwYnmUYL4GCFt
# vXUnlgjog4YmMnn9+TUq1CdvKNeW30l2AzHdbLad89go237LqCeGMmU6nf0nv7Gs
# yDWJSJ3FbI/NbkYK6QDJ/I6DZjwF5Twvn1ee8DC2p6KrLDflfCTFKLoMWeDtsqn7
# IwQcFxdSFC5uBIOAdlfA1FkqypZ1XRzB2RT4GxRKP+9+9gKo31N+/y9LrxGU4RD2
# 3uZtXfx589gtYOaC3/KVMXKcjHee3DeL+V3MjEA8bW7o5Va9pQl5tglBcnYViYwb
# JyvHR7Tsvc0vqC/uulCmbfJr02n8TsK0OtOT9Qt45pKKlG6hVjoG/6KFAD9tpw5w
# 9brPc+hfxlqzSkJPw/w+fn856TJNdC5yDdO+lIWpkHTy/HiyrTsKBS+W26DLkxgl
# Np8ZKTLzTN4UejCCBygwggUQoAMCAQICEzMAAAAVBT5uGY6TKdkAAAAAABUwDQYJ
# KoZIhvcNAQEMBQAwYzELMAkGA1UEBhMCVVMxHjAcBgNVBAoTFU1pY3Jvc29mdCBD
# b3Jwb3JhdGlvbjE0MDIGA1UEAxMrTWljcm9zb2Z0IElEIFZlcmlmaWVkIENvZGUg
# U2lnbmluZyBQQ0EgMjAyMTAeFw0yNjAzMjYxODExMjhaFw0zMTAzMjYxODExMjha
# MFoxCzAJBgNVBAYTAlVTMR4wHAYDVQQKExVNaWNyb3NvZnQgQ29ycG9yYXRpb24x
# KzApBgNVBAMTIk1pY3Jvc29mdCBJRCBWZXJpZmllZCBDUyBFT0MgQ0EgMDMwggIi
# MA0GCSqGSIb3DQEBAQUAA4ICDwAwggIKAoICAQDg9Ms9AqovDnMePvMOe+KybhCd
# 8+lokzYORlS3kBVXseecbyGwBcsenlm5bLtMGPjiIFLzBQF+ghlVV/U29q5GcdeE
# EBCHTTGhL2koIrLc4UrliMRcbv9mOMtR/l7/xAmv0Fx4BJHn1dHt37fvrBqXmKjK
# fGf5DpyO/+hnV7TEreMtS19iO+bjZ/9Hnpg3PCk0e7YSbRTFkx97FZwRWpC4s3Ne
# pRfRXQh/WMAj7JmsYeVZohi4TF5yW2JMrJZqwHcyzJZYtD2Hlno5ZEJkdiZcEaxH
# OobmwO06Z1J9c23ps9PGIhGaq1sKLEAz9Doc5rLkYWGteDrscKhAp2kIc/oYlH9I
# j6BkOqqgWINEkEtC8ZNG1Mak+h3o65aj0iQKmdxW7IZaHO5cuyoMi+KtYfXeIIg3
# sVIbS2EL8kUtsDGdEqNqAq/isqTi1jXqLe6iKp1ni1SPdvPW9G03CTsYF68b/yuI
# QRwbdoBCXemMNJCS0dorCRY4b2WAAy4ng7SANcEgrBgZf535+QfLU5hGzrKjIpbM
# abauWb5FKWUKkMsPcXFkXRWO4noKPm4KWlFypqOpbJ/KONVReIlxHQRegAOBzIhR
# B7gr9IDQ1sc2MgOgQ+xVGW4oq4HD0mfAiwiyLskZrkaQ7JoanYjBNcR9RS26YxAV
# bcBtLitFTzCIEg5ZdQIDAQABo4IB3DCCAdgwDgYDVR0PAQH/BAQDAgGGMBAGCSsG
# AQQBgjcVAQQDAgEAMB0GA1UdDgQWBBRrXqU0wwXFYkohWo6rc2Bi1KxjhTBUBgNV
# HSAETTBLMEkGBFUdIAAwQTA/BggrBgEFBQcCARYzaHR0cDovL3d3dy5taWNyb3Nv
# ZnQuY29tL3BraW9wcy9Eb2NzL1JlcG9zaXRvcnkuaHRtMBkGCSsGAQQBgjcUAgQM
# HgoAUwB1AGIAQwBBMBIGA1UdEwEB/wQIMAYBAf8CAQAwHwYDVR0jBBgwFoAU2UEp
# sA8PY2zvadf1zSmepEhqMOYwcAYDVR0fBGkwZzBloGOgYYZfaHR0cDovL3d3dy5t
# aWNyb3NvZnQuY29tL3BraW9wcy9jcmwvTWljcm9zb2Z0JTIwSUQlMjBWZXJpZmll
# ZCUyMENvZGUlMjBTaWduaW5nJTIwUENBJTIwMjAyMS5jcmwwfQYIKwYBBQUHAQEE
# cTBvMG0GCCsGAQUFBzAChmFodHRwOi8vd3d3Lm1pY3Jvc29mdC5jb20vcGtpb3Bz
# L2NlcnRzL01pY3Jvc29mdCUyMElEJTIwVmVyaWZpZWQlMjBDb2RlJTIwU2lnbmlu
# ZyUyMFBDQSUyMDIwMjEuY3J0MA0GCSqGSIb3DQEBDAUAA4ICAQBdbiI8zwXLX8gl
# JEh/8Q22UMCUhWBO46Z9FPhwOR3mdlqRVLkYOon/MczUwrjDhx3X99SPH5PSflkG
# oTvnO9ZWHM5YFVYpO7NYuB+mfVSGAGZwiGOASWk0i2B7vn9nElJJmoiXxugfH5Yd
# BsrUgTt0AFNXkzmqTgk+S1Hxb1u/0HCqEHVZPk2A/6eJXYbtpRM5Fcz00jisUl9B
# RZgSebODV85bBzOveqyC3f0PnHCxRJNhMb8xP/sB/VI7pf2rheSV7zqUSv8vn/fI
# MblXeaVIlpqoq8SP9BJMjE/CoVXJxnkZQRM1Fa7kN9yztvReOhxSgPgpZx/Xl/jk
# wyEFVJTBfBp3sTgfIc/pmqv2ehtakL2AEj78EmOPQohxJT3wyX+P78GA25tLpAvz
# j3RMMHd8z18ZuuVi+60MAzGpOASH1L8Nlr3fZRZnQO+pyye2DCvYmHaIfdUgYJqn
# 7noxxGVv89+RaETh1tgCDvwNpFCSG7vl5A4ako+2fx409r9TWjXC7Oif1IQ5ZJzB
# 4Rf8GvBiHYjvMmHpledp1FGRLdSRFVpC3/OKpZY6avIqZp7+8pP/WQP903DdgrvA
# T6W4xPOBxXPa4tGksN3SuqJaiFYHSNyeBufn8iseujW4IbBSbHD4BPqbF3qZ+7nG
# 9d/d/G2/Lx4kH9cCmBfmsZdSkHmukDCCB54wggWGoAMCAQICEzMAAAAHh6M0o3ul
# jhwAAAAAAAcwDQYJKoZIhvcNAQEMBQAwdzELMAkGA1UEBhMCVVMxHjAcBgNVBAoT
# FU1pY3Jvc29mdCBDb3Jwb3JhdGlvbjFIMEYGA1UEAxM/TWljcm9zb2Z0IElkZW50
# aXR5IFZlcmlmaWNhdGlvbiBSb290IENlcnRpZmljYXRlIEF1dGhvcml0eSAyMDIw
# MB4XDTIxMDQwMTIwMDUyMFoXDTM2MDQwMTIwMTUyMFowYzELMAkGA1UEBhMCVVMx
# HjAcBgNVBAoTFU1pY3Jvc29mdCBDb3Jwb3JhdGlvbjE0MDIGA1UEAxMrTWljcm9z
# b2Z0IElEIFZlcmlmaWVkIENvZGUgU2lnbmluZyBQQ0EgMjAyMTCCAiIwDQYJKoZI
# hvcNAQEBBQADggIPADCCAgoCggIBALLwwK8ZiCji3VR6TElsaQhVCbRS/3pK+MHr
# JSj3Zxd3KU3rlfL3qrZilYKJNqztA9OQacr1AwoNcHbKBLbsQAhBnIB34zxf52bD
# pIO3NJlfIaTE/xrweLoQ71lzCHkD7A4As1Bs076Iu+mA6cQzsYYH/Cbl1icwQ6C6
# 5rU4V9NQhNUwgrx9rGQ//h890Q8JdjLLw0nV+ayQ2Fbkd242o9kH82RZsH3HEyqj
# AB5a8+Ae2nPIPc8sZU6ZE7iRrRZywRmrKDp5+TcmJX9MRff241UaOBs4NmHOyke8
# oU1TYrkxh+YeHgfWo5tTgkoSMoayqoDpHOLJs+qG8Tvh8SnifW2Jj3+ii11TS8/F
# GngEaNAWrbyfNrC69oKpRQXY9bGH6jn9NEJv9weFxhTwyvx9OJLXmRGbAUXN1U9n
# f4lXezky6Uh/cgjkVd6CGUAf0K+Jw+GE/5VpIVbcNr9rNE50Sbmy/4RTCEGvOq3G
# hjITbCa4crCzTTHgYYjHs1NbOc6brH+eKpWLtr+bGecy9CrwQyx7S/BfYJ+ozst7
# +yZtG2wR461uckFu0t+gCwLdN0A6cFtSRtR8bvxVFyWwTtgMMFRuBa3vmUOTnfKL
# sLefRaQcVTgRnzeLzdpt32cdYKp+dhr2ogc+qM6K4CBI5/j4VFyC4QFeUP2YAidL
# tvpXRRo3AgMBAAGjggI1MIICMTAOBgNVHQ8BAf8EBAMCAYYwEAYJKwYBBAGCNxUB
# BAMCAQAwHQYDVR0OBBYEFNlBKbAPD2Ns72nX9c0pnqRIajDmMFQGA1UdIARNMEsw
# SQYEVR0gADBBMD8GCCsGAQUFBwIBFjNodHRwOi8vd3d3Lm1pY3Jvc29mdC5jb20v
# cGtpb3BzL0RvY3MvUmVwb3NpdG9yeS5odG0wGQYJKwYBBAGCNxQCBAweCgBTAHUA
# YgBDAEEwDwYDVR0TAQH/BAUwAwEB/zAfBgNVHSMEGDAWgBTIftJqhSobyhmYBAcn
# z1AQT2ioojCBhAYDVR0fBH0wezB5oHegdYZzaHR0cDovL3d3dy5taWNyb3NvZnQu
# Y29tL3BraW9wcy9jcmwvTWljcm9zb2Z0JTIwSWRlbnRpdHklMjBWZXJpZmljYXRp
# b24lMjBSb290JTIwQ2VydGlmaWNhdGUlMjBBdXRob3JpdHklMjAyMDIwLmNybDCB
# wwYIKwYBBQUHAQEEgbYwgbMwgYEGCCsGAQUFBzAChnVodHRwOi8vd3d3Lm1pY3Jv
# c29mdC5jb20vcGtpb3BzL2NlcnRzL01pY3Jvc29mdCUyMElkZW50aXR5JTIwVmVy
# aWZpY2F0aW9uJTIwUm9vdCUyMENlcnRpZmljYXRlJTIwQXV0aG9yaXR5JTIwMjAy
# MC5jcnQwLQYIKwYBBQUHMAGGIWh0dHA6Ly9vbmVvY3NwLm1pY3Jvc29mdC5jb20v
# b2NzcDANBgkqhkiG9w0BAQwFAAOCAgEAfyUqnv7Uq+rdZgrbVyNMul5skONbhls5
# fccPlmIbzi+OwVdPQ4H55v7VOInnmezQEeW4LqK0wja+fBznANbXLB0KrdMCbHQp
# bLvG6UA/Xv2pfpVIE1CRFfNF4XKO8XYEa3oW8oVH+KZHgIQRIwAbyFKQ9iyj4aOW
# eAzwk+f9E5StNp5T8FG7/VEURIVWArbAzPt9ThVN3w1fAZkF7+YU9kbq1bCR2YD+
# MtunSQ1Rft6XG7b4e0ejRA7mB2IoX5hNh3UEauY0byxNRG+fT2MCEhQl9g2i2fs6
# VOG19CNep7SquKaBjhWmirYyANb0RJSLWjinMLXNOAga10n8i9jqeprzSMU5ODmr
# MCJE12xS/NWShg/tuLjAsKP6SzYZ+1Ry358ZTFcx0FS/mx2vSoU8s8HRvy+rnXqy
# UJ9HBqS0DErVLjQwK8VtsBdekBmdTbQVoCgPCqr+PDPB3xajYnzevs7eidBsM71P
# INK2BoE2UfMwxCCX3mccFgx6UsQeRSdVVVNSyALQe6PT12418xon2iDGE81OGCre
# LzDcMAZnrUAx4XQLUz6ZTl65yPUiOh3k7Yww94lDf+8oG2oZmDh5O1Qe38E+M3vh
# KwmzIeoB1dVLlz4i3IpaDcR+iuGjH2TdaC1ZOmBXiCRKJLj4DT2uhJ04ji+tHD6n
# 58vhavFIrmcxghqUMIIakAIBATBxMFoxCzAJBgNVBAYTAlVTMR4wHAYDVQQKExVN
# aWNyb3NvZnQgQ29ycG9yYXRpb24xKzApBgNVBAMTIk1pY3Jvc29mdCBJRCBWZXJp
# ZmllZCBDUyBFT0MgQ0EgMDMCEzMADlCgHMDpGqhTOBMAAAAOUKAwDQYJYIZIAWUD
# BAIBBQCgXjAQBgorBgEEAYI3AgEMMQIwADAZBgkqhkiG9w0BCQMxDAYKKwYBBAGC
# NwIBBDAvBgkqhkiG9w0BCQQxIgQgf+ewvL9MglzV/tu/Z80IM9few5HgY+k5zqbK
# VBeJnOkwDQYJKoZIhvcNAQEBBQAEggGAdTi/0WIIvzxKfXw7cPkDt7ag+NSPxEKw
# QgKiJknNFjKcvE07/Dk4tuEMJBjqfwv+ifsDVhnQzufUqD2KERw3Z1aPGnIp9/j6
# KwR5bORQ070s1FNFKuGulA0+MAacykxHncSmG9iwH3xttCspxSFk47783plU9KAo
# QlcSs8hl0ZtmOZXtKWIP1oj6eigIeTDljGvonFRRcyYAfJ0j0VsRIGkNFmzPObMI
# MmR/lm7oI4Mh36BUPpY8x1dcSVYNjTRsO93/vXy6L5E0XRiqzovItL8bMOst820r
# Grl8vxuNmLU+jjTVwtZMKSPAL8rgMhi2GWn+GytQzBZVaNghpiOViSMs0/ZC/FYS
# /f7mKq25asixV5HcaY+gqgyZUTUIHbqKavDswA4AABdN0BSaVMMJekBoKwZBManh
# 7PE2WFSEqBhTMMIUPB2phFWADbw/WeOdU+8s7t4guzTrRoRc/ZQEOMDu6qBa+5+m
# sZuskUdYmdwIm+ph4itCM/tAQ23VzGd6oYIYFDCCGBAGCisGAQQBgjcDAwExghgA
# MIIX/AYJKoZIhvcNAQcCoIIX7TCCF+kCAQMxDzANBglghkgBZQMEAgEFADCCAWIG
# CyqGSIb3DQEJEAEEoIIBUQSCAU0wggFJAgEBBgorBgEEAYRZCgMBMDEwDQYJYIZI
# AWUDBAIBBQAEIJ9Yln4H1Ek9o1UGUDpWrSMQFy0LMG7eI3y8flYSz/3HAgZrJPFc
# wY8YEzIwMjYxMjIzMDgzMzM0LjEyNlowBIACAfSggeGkgd4wgdsxCzAJBgNVBAYT
# AlVTMRMwEQYDVQQIEwpXYXNoaW5ndG9uMRAwDgYDVQQHEwdSZWRtb25kMR4wHAYD
# VQQKExVNaWNyb3NvZnQgQ29ycG9yYXRpb24xJTAjBgNVBAsTHE1pY3Jvc29mdCBB
# bWVyaWNhIE9wZXJhdGlvbnMxJzAlBgNVBAsTHm5TaGllbGQgVFNTIEVTTjo3ODAw
# LTA1RTAtRDk0NzE1MDMGA1UEAxMsTWljcm9zb2Z0IFB1YmxpYyBSU0EgVGltZSBT
# dGFtcGluZyBBdXRob3JpdHmggg8hMIIHgjCCBWqgAwIBAgITMwAAAAXlzw//Zi7J
# hwAAAAAABTANBgkqhkiG9w0BAQwFADB3MQswCQYDVQQGEwJVUzEeMBwGA1UEChMV
# TWljcm9zb2Z0IENvcnBvcmF0aW9uMUgwRgYDVQQDEz9NaWNyb3NvZnQgSWRlbnRp
# dHkgVmVyaWZpY2F0aW9uIFJvb3QgQ2VydGlmaWNhdGUgQXV0aG9yaXR5IDIwMjAw
# HhcNMjAxMTE5MjAzMjMxWhcNMzUxMTE5MjA0MjMxWjBhMQswCQYDVQQGEwJVUzEe
# MBwGA1UEChMVTWljcm9zb2Z0IENvcnBvcmF0aW9uMTIwMAYDVQQDEylNaWNyb3Nv
# ZnQgUHVibGljIFJTQSBUaW1lc3RhbXBpbmcgQ0EgMjAyMDCCAiIwDQYJKoZIhvcN
# AQEBBQADggIPADCCAgoCggIBAJ5851Jj/eDFnwV9Y7UGIqMcHtfnlzPREwW9ZUZH
# d5HBXXBvf7KrQ5cMSqFSHGqg2/qJhYqOQxwuEQXG8kB41wsDJP5d0zmLYKAY8Zxv
# 3lYkuLDsfMuIEqvGYOPURAH+Ybl4SJEESnt0MbPEoKdNihwM5xGv0rGofJ1qOYST
# Ncc55EbBT7uq3wx3mXhtVmtcCEr5ZKTkKKE1CxZvNPWdGWJUPC6e4uRfWHIhZcgC
# sJ+sozf5EeH5KrlFnxpjKKTavwfFP6XaGZGWUG8TZaiTogRoAlqcevbiqioUz1Yt
# 4FRK53P6ovnUfANjIgM9JDdJ4e0qiDRm5sOTiEQtBLGd9Vhd1MadxoGcHrRCsS5r
# O9yhv2fjJHrmlQ0EIXmp4DhDBieKUGR+eZ4CNE3ctW4uvSDQVeSp9h1SaPV8UWEf
# yTxgGjOsRpeexIveR1MPTVf7gt8hY64XNPO6iyUGsEgt8c2PxF87E+CO7A28TpjN
# q5eLiiunhKbq0XbjkNoU5JhtYUrlmAbpxRjb9tSreDdtACpm3rkpxp7AQndnI0Sh
# u/fk1/rE3oWsDqMX3jjv40e8KN5YsJBnczyWB4JyeeFMW3JBfdeAKhzohFe8U5w9
# WuvcP1E8cIxLoKSDzCCBOu0hWdjzKNu8Y5SwB1lt5dQhABYyzR3dxEO/T1K/BVF3
# rV69AgMBAAGjggIbMIICFzAOBgNVHQ8BAf8EBAMCAYYwEAYJKwYBBAGCNxUBBAMC
# AQAwHQYDVR0OBBYEFGtpKDo1L0hjQM972K9J6T7ZPdshMFQGA1UdIARNMEswSQYE
# VR0gADBBMD8GCCsGAQUFBwIBFjNodHRwOi8vd3d3Lm1pY3Jvc29mdC5jb20vcGtp
# b3BzL0RvY3MvUmVwb3NpdG9yeS5odG0wEwYDVR0lBAwwCgYIKwYBBQUHAwgwGQYJ
# KwYBBAGCNxQCBAweCgBTAHUAYgBDAEEwDwYDVR0TAQH/BAUwAwEB/zAfBgNVHSME
# GDAWgBTIftJqhSobyhmYBAcnz1AQT2ioojCBhAYDVR0fBH0wezB5oHegdYZzaHR0
# cDovL3d3dy5taWNyb3NvZnQuY29tL3BraW9wcy9jcmwvTWljcm9zb2Z0JTIwSWRl
# bnRpdHklMjBWZXJpZmljYXRpb24lMjBSb290JTIwQ2VydGlmaWNhdGUlMjBBdXRo
# b3JpdHklMjAyMDIwLmNybDCBlAYIKwYBBQUHAQEEgYcwgYQwgYEGCCsGAQUFBzAC
# hnVodHRwOi8vd3d3Lm1pY3Jvc29mdC5jb20vcGtpb3BzL2NlcnRzL01pY3Jvc29m
# dCUyMElkZW50aXR5JTIwVmVyaWZpY2F0aW9uJTIwUm9vdCUyMENlcnRpZmljYXRl
# JTIwQXV0aG9yaXR5JTIwMjAyMC5jcnQwDQYJKoZIhvcNAQEMBQADggIBAF+Idsd+
# bbVaFXXnTHho+k7h2ESZJRWluLE0Oa/pO+4ge/XEizXvhs0Y7+KVYyb4nHlugBes
# nFqBGEdC2IWmtKMyS1OWIviwpnK3aL5JedwzbeBF7POyg6IGG/XhhJ3UqWeWTO+C
# zb1c2NP5zyEh89F72u9UIw+IfvM9lzDmc2O2END7MPnrcjWdQnrLn1Ntday7JSyr
# DvBdmgbNnCKNZPmhzoa8PccOiQljjTW6GePe5sGFuRHzdFt8y+bN2neF7Zu8hTO1
# I64XNGqst8S+w+RUdie8fXC1jKu3m9KGIqF4aldrYBamyh3g4nJPj/LR2CBaLyD+
# 2BuGZCVmoNR/dSpRCxlot0i79dKOChmoONqbMI8m04uLaEHAv4qwKHQ1vBzbV/nG
# 89LDKbRSSvijmwJwxRxLLpMQ/u4xXxFfR4f/gksSkbJp7oqLwliDm/h+w0aJ/U5c
# cnYhYb7vPKNMN+SZDWycU5ODIRfyoGl59BsXR/HpRGtiJquOYGmvA/pk5vC1lcnb
# eMrcWD/26ozePQ/TWfNXKBOmkFpvPE8CH+EeGGWzqTCjdAsno2jzTeNSxlx3glDG
# Jgcdz5D/AAxw9Sdgq/+rY7jjgs7X6fqPTXPmaCAJKVHAP19oEjJIBwD1LyHbaEgB
# xFCogYSOiUIr0Xqcr1nJfiWG2GwYe6ZoAF1bMIIHlzCCBX+gAwIBAgITMwAAAF4u
# EW4cdpzvBQAAAAAAXjANBgkqhkiG9w0BAQwFADBhMQswCQYDVQQGEwJVUzEeMBwG
# A1UEChMVTWljcm9zb2Z0IENvcnBvcmF0aW9uMTIwMAYDVQQDEylNaWNyb3NvZnQg
# UHVibGljIFJTQSBUaW1lc3RhbXBpbmcgQ0EgMjAyMDAeFw0yNjA5MTcxODU3MjNa
# Fw0yNzA5MTQxODU3MjNaMIHbMQswCQYDVQQGEwJVUzETMBEGA1UECBMKV2FzaGlu
# Z3RvbjEQMA4GA1UEBxMHUmVkbW9uZDEeMBwGA1UEChMVTWljcm9zb2Z0IENvcnBv
# cmF0aW9uMSUwIwYDVQQLExxNaWNyb3NvZnQgQW1lcmljYSBPcGVyYXRpb25zMScw
# JQYDVQQLEx5uU2hpZWxkIFRTUyBFU046NzgwMC0wNUUwLUQ5NDcxNTAzBgNVBAMT
# LE1pY3Jvc29mdCBQdWJsaWMgUlNBIFRpbWUgU3RhbXBpbmcgQXV0aG9yaXR5MIIC
# IjANBgkqhkiG9w0BAQEFAAOCAg8AMIICCgKCAgEA1gvOf5GJOt6tgiCImsal0qsT
# NpZZxdPZ0BgboTfVpGX4ciReP1lrOqGv3R6XiKgHqxckp2pqnNRJ6/emfINX3idx
# iueutOYRMa6Geywf+XhIfuDbLOBvWivVAwJgqXq9exjpo4PnjaF0SrAaKu+ECf5k
# L/i0h5pOWIQIHCI3XJVf835ZChkmLvuAvIQ4OalAHaFYrKF8PNmqmc4Lfr6MY0t1
# BcKCtTkuVIlKP6VMjJ8d2vuVZnIT3FaTLJQizcABC1OAb3ZR8MPQACDYfgUOuV+5
# V796DMO7ySpL4OVoMdVcH7mGP5LU+cY4b0OXBUlWRRQDw6F1DuLjFIkrwgOtnUqw
# LmVePfmd9XyVr3JNArx2YUOVhg51wZ0KJml1fsnsfFkhlqo/hx2NCfzvO/2n7Ifl
# uieMVTmlAiIn1mFLZ0Rgdgw9YknK7zPdeWIv8N0GBmK8d4yn05XopzMnAfSt7xXV
# ejk2atcXdGtVBi0IoJHNr/aJ65G3Q9iSWhoxqfMwbprR31qHGEO2ITXVpCFeuWX9
# 1pmYeEGJ5Jwz3t5hPh76TQresBX3od9TqxW0ZeKnku8ndzv48EMyQlh9CX/L+loz
# meFb3BIQgBPyBh0Y9GorOiVh1qb0a+y3xeYdeRBuXq5RswLHADdTYJ4328iHkq9q
# X7t0FmxDjouziOGmQGUCAwEAAaOCAcswggHHMB0GA1UdDgQWBBSQn4797VyQVkhb
# Kvv62rAV6ylG7jAfBgNVHSMEGDAWgBRraSg6NS9IY0DPe9ivSek+2T3bITBsBgNV
# HR8EZTBjMGGgX6BdhltodHRwOi8vd3d3Lm1pY3Jvc29mdC5jb20vcGtpb3BzL2Ny
# bC9NaWNyb3NvZnQlMjBQdWJsaWMlMjBSU0ElMjBUaW1lc3RhbXBpbmclMjBDQSUy
# MDIwMjAuY3JsMHkGCCsGAQUFBwEBBG0wazBpBggrBgEFBQcwAoZdaHR0cDovL3d3
# dy5taWNyb3NvZnQuY29tL3BraW9wcy9jZXJ0cy9NaWNyb3NvZnQlMjBQdWJsaWMl
# MjBSU0ElMjBUaW1lc3RhbXBpbmclMjBDQSUyMDIwMjAuY3J0MAwGA1UdEwEB/wQC
# MAAwFgYDVR0lAQH/BAwwCgYIKwYBBQUHAwgwDgYDVR0PAQH/BAQDAgeAMGYGA1Ud
# IARfMF0wUQYMKwYBBAGCN0yDfQEBMEEwPwYIKwYBBQUHAgEWM2h0dHA6Ly93d3cu
# bWljcm9zb2Z0LmNvbS9wa2lvcHMvRG9jcy9SZXBvc2l0b3J5Lmh0bTAIBgZngQwB
# BAIwDQYJKoZIhvcNAQEMBQADggIBAEW79lPhy+PiUzaKdluIb+ZnLCWQ+h0AoCTe
# h+n+4F78DPqCYIArlLet6k2O0e35wmkYZPVYMgmSsLQeHNyBNRHEFaIe7Aut0CvA
# +UipCAcY1XQq7pjVSOyq5cEy5Pl9NVq+nCqEM6AN00OnGJu+w3gi5joBLYGG0lCj
# nLbc6KzpFTPN3JRsR0OqXxDy4b4qOQ8df2YGB1yzMfYYKO87kY40T5KlUUNQL9CJ
# KPQto93WYQ8EFhI+hqHq7G9y9NwF/7BjizZu7bhbJoX4C9ybfA/sIjfCSBhulWYg
# 0zsEfRzug5MyWb/lZlc1+V6FuA8PifWDqU15Mi18URV/uPtpb+R6jMbvOgG871Hc
# RZjpsln52amTLf/U526cRCxp5Meyjgw01DQ4NYE14od3w8RYR6KE3hbG585OW70n
# mW5RDwc7UWZV0KUvTv7ppgNZn5E5OyyDO/hA16DcnfGvVJ1Hs6i7eXoIIUvgAfqJ
# OSM3UXBH2rrskV+arneJqIRYnsGjdcKmhMz5ZpA8yOLEkDhfHX4bq7ToR6lM2Lpk
# mOLc5b0oHahBl1aippN69lGno6jINvbE+FC0pH0gOu22wMfpbQTSVbufWyKGy9EA
# jDfPK/p/DwPsbGaQ/RVa2RILLNcFtpHRFhccSBSCdVjBdTABr5hy51fHAn7XomWu
# ecLu9IMDMYIHRjCCB0ICAQEweDBhMQswCQYDVQQGEwJVUzEeMBwGA1UEChMVTWlj
# cm9zb2Z0IENvcnBvcmF0aW9uMTIwMAYDVQQDEylNaWNyb3NvZnQgUHVibGljIFJT
# QSBUaW1lc3RhbXBpbmcgQ0EgMjAyMAITMwAAAF4uEW4cdpzvBQAAAAAAXjANBglg
# hkgBZQMEAgEFAKCCBJ8wEQYLKoZIhvcNAQkQAg8xAgUAMBoGCSqGSIb3DQEJAzEN
# BgsqhkiG9w0BCRABBDAcBgkqhkiG9w0BCQUxDxcNMjYxMjIzMDgzMzM0WjAvBgkq
# hkiG9w0BCQQxIgQgr4lmt4urT/ehpXODqSpFoKvKsvGpkXJU/BhgUXwIG28wgbkG
# CyqGSIb3DQEJEAIvMYGpMIGmMIGjMIGgBCDZ9WbMO4dGDK2ZdHltUvszCHQIaqqi
# z7eQNuZeUFfuozB8MGWkYzBhMQswCQYDVQQGEwJVUzEeMBwGA1UEChMVTWljcm9z
# b2Z0IENvcnBvcmF0aW9uMTIwMAYDVQQDEylNaWNyb3NvZnQgUHVibGljIFJTQSBU
# aW1lc3RhbXBpbmcgQ0EgMjAyMAITMwAAAF4uEW4cdpzvBQAAAAAAXjCCA2EGCyqG
# SIb3DQEJEAISMYIDUDCCA0yhggNIMIIDRDCCAiwCAQEwggEJoYHhpIHeMIHbMQsw
# CQYDVQQGEwJVUzETMBEGA1UECBMKV2FzaGluZ3RvbjEQMA4GA1UEBxMHUmVkbW9u
# ZDEeMBwGA1UEChMVTWljcm9zb2Z0IENvcnBvcmF0aW9uMSUwIwYDVQQLExxNaWNy
# b3NvZnQgQW1lcmljYSBPcGVyYXRpb25zMScwJQYDVQQLEx5uU2hpZWxkIFRTUyBF
# U046NzgwMC0wNUUwLUQ5NDcxNTAzBgNVBAMTLE1pY3Jvc29mdCBQdWJsaWMgUlNB
# IFRpbWUgU3RhbXBpbmcgQXV0aG9yaXR5oiMKAQEwBwYFKw4DAhoDFQDerh3ZsDx8
# cNiNdj8L5q428f/oBaBnMGWkYzBhMQswCQYDVQQGEwJVUzEeMBwGA1UEChMVTWlj
# cm9zb2Z0IENvcnBvcmF0aW9uMTIwMAYDVQQDEylNaWNyb3NvZnQgUHVibGljIFJT
# QSBUaW1lc3RhbXBpbmcgQ0EgMjAyMDANBgkqhkiG9w0BAQsFAAIFAO7VXo4wIhgP
# MjAyNjEyMjIyMDM5NDJaGA8yMDI2MTIyMzIwMzk0MlowdzA9BgorBgEEAYRZCgQB
# MS8wLTAKAgUA7tVejgIBADAKAgEAAgIChgIB/zAHAgEAAgITGTAKAgUA7tawDgIB
# ADA2BgorBgEEAYRZCgQCMSgwJjAMBgorBgEEAYRZCgMCoAowCAIBAAIDB6EgoQow
# CAIBAAIDAYagMA0GCSqGSIb3DQEBCwUAA4IBAQCqNRGMkYG5p9ZlXmDKLWYHV00o
# Pif3RvE9dZLRLCobh+iLPnmhz2V8qlipolNcAcs87YGwu80qaxOE/WN45ASXsCJj
# uc5ysMwe+mTZsLceBG5chB5b6jWTSV+YDokOprV+zHrFGWA+8+2KKlCY2thN8cFA
# zWCfjT2m5xo7xqbN/jIEMbHZ0vAXCxeavI69E+XvZYw4YW0NY7rfvFDmMXprErvQ
# 6Y6bHL8Tzf9MiSTk1DJb0Xgc388bIl/QzVxdlaGv8qJe9aOdWCcksI/ElIsNayyk
# /SchJKLHXzb71U21p+oZ9xiSC/pYrAuWvGu8Wqe1ZaUErHYiKvu5xLbJ663XMA0G
# CSqGSIb3DQEBAQUABIICAELQVmjd83dJzSDZhIeENe2VSf8ywndXnh/tzF0Wnev2
# zUUdUod8Qx03mBjjF+l8YvRE8sU6/PpLSW61BEPwKPtDXV/fnZbwm240GFxw8P0f
# SiXYurLZk6z51IlDet0vTgjMKbEVgvKGKPqo91e9fbmVStr277I0uwFoV6pNVeq2
# GKQROKREbUGPdZ9azcTP74B2gI4Hx4I8fcmmerj7EY+DSuzbhbGh9TnruLTseDYh
# b0SM0FvpDeuUzZiVc8XDm/U8Z00DcexSbbTarcNhQjS1hOqZY2snAT+PsJPTn2f+
# Bk+0GqCfC5Ug2BjPg/11q1DhHRVBDGtcDxm7K4/hhy4H2EUqjIuDM5RqzR5NQSJf
# GpYEjI2UKPfqfveZ4qWWNt1F66Bk+UO2Fa0WxKHmSULWIm9Z8jUFBWpwzHVwHFTA
# kGfgto/Pk/0SQM54PeItOt6jqcXqH7gdbanQ/Xg7sOhM28+p3L4APCtD6vF/wkLR
# 7T/iqUpu+91nGckTGripFD5Qo7bhKJULsjZyzM+OY2T2P8W69A69vARsf2b/cwqo
# yvbrDKq3HXXhPmKiF2qj7lLHviBPAr81V5Mr3dFtwZfywnNLMqwfv8Rmt4AICKTd
# ES0s5l0DsCsF6M5L3C8YaDwuYoY9PuCfvixUe1ZRedpg/X0OkEfXAt89FckWY6Wg
# SIG # End signature block

