# Marantz Remote - version 1.0.0 | Contrôle réseau local pour amplificateurs AV compatibles
# Local LAN control for a Marantz/Denon AVR using the documented ASCII TCP protocol.
# Requires Windows PowerShell 5.1 on Windows. No third-party modules required.

# Relaunch in STA mode if started from a host that uses MTA (required by WinForms).
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') {
    $hostExe = Join-Path $PSHOME 'powershell.exe'
    if (-not (Test-Path $hostExe)) { $hostExe = 'powershell.exe' }
    $scriptPath = $MyInvocation.MyCommand.Path
    if (-not $scriptPath) {
        Write-Warning 'Enregistre ce script dans un fichier .ps1, puis relance-le.'
        exit
    }
    Start-Process -FilePath $hostExe -ArgumentList @('-NoProfile','-STA','-ExecutionPolicy','Bypass','-File',('"{0}"' -f $scriptPath))
    exit
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# Resolve the application folder both when running as .ps1 and when packaged with PS2EXE.
$script:AppRoot = $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($script:AppRoot)) {
    $compiledRoot = Get-Variable -Name ScriptRoot -ValueOnly -ErrorAction SilentlyContinue
    if ($compiledRoot) { $script:AppRoot = [string]$compiledRoot }
}
if ([string]::IsNullOrWhiteSpace($script:AppRoot)) {
    $script:AppRoot = [System.IO.Path]::GetDirectoryName([Environment]::GetCommandLineArgs()[0])
}

# Per-user settings survive updates and are shared by the script and compiled EXE.
$script:ConfigDirectory = Join-Path $env:APPDATA 'MarantzRemote'
$script:ConfigPath = Join-Path $script:ConfigDirectory 'settings.json'
$script:Settings = @{
    ReceiverHost = ''
    ReceiverPort = 23
    MediaVolumeUp = $false
    MediaVolumeDown = $false
    MediaMute = $false
    StartWithWindows = $false
}
if (Test-Path -LiteralPath $script:ConfigPath) {
    try {
        $saved = Get-Content -LiteralPath $script:ConfigPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        foreach ($key in @('ReceiverHost','ReceiverPort','MediaVolumeUp','MediaVolumeDown','MediaMute','StartWithWindows')) {
            $property = $saved.PSObject.Properties[$key]
            if ($null -ne $property) { $script:Settings[$key] = $property.Value }
        }
    }
    catch { }
}
$script:StartHidden = [bool]$script:Settings.StartWithWindows

# Register global shortcuts (Ctrl+Alt+Up / Down / M).
# The C# helper is kept in a separate .cs file so Windows PowerShell 5.1
# never has to parse C# source embedded inside this .ps1 script.
$hotKeySourcePath = Join-Path $script:AppRoot 'MarantzRemoteHotKeys.cs'
if (-not ('MarantzRemote.Interop.MarantzRemoteHotKeys' -as [type])) {
    if (-not (Test-Path -LiteralPath $hotKeySourcePath)) {
        throw "Fichier requis introuvable : $hotKeySourcePath"
    }
    $winFormsAssemblyPath = [System.Windows.Forms.Form].Assembly.Location
    Add-Type -Path $hotKeySourcePath -ReferencedAssemblies $winFormsAssemblyPath -ErrorAction Stop
}

# --------------------------- Configuration / state ---------------------------
$script:ReceiverHost = [string]$script:Settings.ReceiverHost
$script:ReceiverPort = [int]$script:Settings.ReceiverPort
$script:TcpClient = $null
$script:NetworkStream = $null
$script:ReceiveText = ''
$script:CurrentLevel = $null       # AVR scale: 80 = 0.0 dB; .5 increments supported
$script:MaximumLevel = 98.0
$script:IsMuted = $null
$script:LastPoll = [datetime]::MinValue
$script:LastReconnect = [datetime]::MinValue
$script:UpdatingTrackBar = $false
$script:DraggingTrackBar = $false
$script:ManualDisconnect = $false
$script:ClosingApp = $false
$script:HotKeys = $null
$script:MediaHook = $null

# --------------------------- Helper functions ---------------------------
function Set-ConnectionStatus {
    param([string]$Message, [bool]$Connected = $false)
    if ($script:StatusLabel) {
        $script:StatusLabel.Text = $Message
        if ($Connected) { $script:StatusLabel.ForeColor = [System.Drawing.Color]::FromArgb(99, 210, 145) }
        else { $script:StatusLabel.ForeColor = [System.Drawing.Color]::FromArgb(235, 174, 91) }
    }
}

function Close-ReceiverConnection {
    if ($script:VolumeTrack) { $script:VolumeTrack.Enabled = $false }
    try { if ($script:NetworkStream) { $script:NetworkStream.Dispose() } } catch {}
    try { if ($script:TcpClient) { $script:TcpClient.Dispose() } } catch {}
    $script:NetworkStream = $null
    $script:TcpClient = $null
    $script:ReceiveText = ''
}

function Connect-Receiver {
    $script:ManualDisconnect = $false
    Close-ReceiverConnection
    $script:ReceiverHost = $script:HostBox.Text.Trim()
    $parsedPort = 0
    if (-not [int]::TryParse($script:PortBox.Text.Trim(), [ref]$parsedPort) -or $parsedPort -lt 1 -or $parsedPort -gt 65535) {
        Set-ConnectionStatus 'Port invalide' $false
        return $false
    }
    $script:ReceiverPort = $parsedPort
    if ([string]::IsNullOrWhiteSpace($script:ReceiverHost)) {
        Set-ConnectionStatus 'Adresse IP manquante' $false
        return $false
    }

    try {
        Set-ConnectionStatus 'Connexion en cours…' $false
        $client = [System.Net.Sockets.TcpClient]::new()
        $client.NoDelay = $true
        $client.SendTimeout = 1500
        $client.ReceiveTimeout = 1500
        $connectTask = $client.ConnectAsync($script:ReceiverHost, $script:ReceiverPort)
        if (-not $connectTask.Wait(1800)) {
            $client.Dispose()
            throw 'Délai de connexion dépassé.'
        }
        if ($connectTask.IsFaulted) {
            $client.Dispose()
            throw $connectTask.Exception.GetBaseException().Message
        }
        $script:TcpClient = $client
        $script:NetworkStream = $client.GetStream()
        $script:ReceiveText = ''
        Set-ConnectionStatus ("Connecté · {0}:{1}" -f $script:ReceiverHost, $script:ReceiverPort) $true
        Send-ReceiverCommand 'MV?'
        Send-ReceiverCommand 'MU?'
        $script:LastPoll = Get-Date
        return $true
    }
    catch {
        Close-ReceiverConnection
        Set-ConnectionStatus ("Hors ligne · {0}" -f $_.Exception.Message) $false
        return $false
    }
}

function Send-ReceiverCommand {
    param([Parameter(Mandatory=$true)][string]$Command)
    if (-not $script:NetworkStream -or -not $script:TcpClient -or -not $script:TcpClient.Connected) {
        return $false
    }
    try {
        $bytes = [System.Text.Encoding]::ASCII.GetBytes($Command + "`r")
        $script:NetworkStream.Write($bytes, 0, $bytes.Length)
        $script:NetworkStream.Flush()
        return $true
    }
    catch {
        Close-ReceiverConnection
        Set-ConnectionStatus 'Connexion interrompue · reconnexion automatique…' $false
        return $false
    }
}

function Format-Db {
    param([double]$ScaleLevel)
    $db = $ScaleLevel - 80.0
    $formatted = $db.ToString('+0.0;-0.0;0.0', [Globalization.CultureInfo]::InvariantCulture)
    return ($formatted + ' dB')
}

function Convert-LevelToProtocol {
    param([double]$ScaleLevel)
    $whole = [int][math]::Floor($ScaleLevel + 0.0001)
    $fraction = $ScaleLevel - $whole
    $encoded = $whole.ToString('00', [Globalization.CultureInfo]::InvariantCulture)
    if ($fraction -ge 0.25) { $encoded += '5' }
    return ('MV' + $encoded)
}

function Update-VolumeDisplay {
    if ($null -eq $script:CurrentLevel -or -not $script:VolumeLabel) { return }
    $script:VolumeLabel.Text = Format-Db $script:CurrentLevel
    $script:VolumeTrack.Enabled = $true
    $script:ScaleLabel.Text = ('Échelle Marantz : {0:0.0} · maximum {1:0.0}' -f $script:CurrentLevel, $script:MaximumLevel)
    if ($script:DraggingTrackBar) { return }
    $maxTrack = [math]::Max(1, [int][math]::Round($script:MaximumLevel * 2))
    $script:VolumeTrack.Maximum = $maxTrack
    $trackValue = [int][math]::Round($script:CurrentLevel * 2)
    $trackValue = [math]::Max($script:VolumeTrack.Minimum, [math]::Min($maxTrack, $trackValue))
    $script:UpdatingTrackBar = $true
    $script:VolumeTrack.Value = $trackValue
    $script:UpdatingTrackBar = $false
}

function Update-MuteDisplay {
    if (-not $script:MuteButton) { return }
    if ($script:IsMuted -eq $true) {
        $script:MuteButton.Text = 'RÉACTIVER LE SON'
        $script:MuteButton.BackColor = [System.Drawing.Color]::FromArgb(102, 60, 49)
        $script:MuteStateLabel.Text = 'SON COUPÉ'
        $script:MuteStateLabel.ForeColor = [System.Drawing.Color]::FromArgb(255, 174, 145)
    }
    elseif ($script:IsMuted -eq $false) {
        $script:MuteButton.Text = 'SOURDINE'
        $script:MuteButton.BackColor = [System.Drawing.Color]::FromArgb(55, 64, 77)
        $script:MuteStateLabel.Text = 'SON ACTIF'
        $script:MuteStateLabel.ForeColor = [System.Drawing.Color]::FromArgb(130, 205, 160)
    }
    else {
        $script:MuteButton.Text = 'SOURDINE'
        $script:MuteStateLabel.Text = 'ÉTAT INCONNU'
        $script:MuteStateLabel.ForeColor = [System.Drawing.Color]::Silver
    }
}

function Process-ReceiverLine {
    param([string]$Line)
    $line = $Line.Trim()
    if (-not $line) { return }

    # The AVR uses two digits for whole dB steps and a trailing 5 for half-dB steps.
    # Example: MV55 = -25.0 dB; MV555 = -24.5 dB (80 = 0.0 dB).
    if ($line -match '^MV(\d{2})(5?)$') {
        $level = [double]$matches[1]
        if ($matches[2] -eq '5') { $level += 0.5 }
        $script:CurrentLevel = $level
        Update-VolumeDisplay
    }
    elseif ($line -match '^MVMAX\s+(\d{2})(5?)$') {
        $max = [double]$matches[1]
        if ($matches[2] -eq '5') { $max += 0.5 }
        $script:MaximumLevel = $max
        if ($script:VolumeTrack) {
            $script:VolumeTrack.Maximum = [math]::Max(1, [int][math]::Round($max * 2))
        }
        Update-VolumeDisplay
    }
    elseif ($line -eq 'MUON') {
        $script:IsMuted = $true
        Update-MuteDisplay
    }
    elseif ($line -eq 'MUOFF') {
        $script:IsMuted = $false
        Update-MuteDisplay
    }
}

function Read-ReceiverData {
    if (-not $script:NetworkStream -or -not $script:TcpClient) { return }
    try {
        if ($script:TcpClient.Client.Poll(0, [System.Net.Sockets.SelectMode]::SelectRead) -and $script:TcpClient.Available -eq 0) {
            Close-ReceiverConnection
            Set-ConnectionStatus 'Connexion perdue · reconnexion automatique…' $false
            return
        }
        while ($script:NetworkStream.DataAvailable) {
            $buffer = New-Object byte[] 2048
            $count = $script:NetworkStream.Read($buffer, 0, $buffer.Length)
            if ($count -le 0) { break }
            $script:ReceiveText += [System.Text.Encoding]::ASCII.GetString($buffer, 0, $count)
        }
        if ($script:ReceiveText) {
            $normalized = $script:ReceiveText.Replace("`r", "`n")
            $parts = $normalized.Split([char]10)
            for ($i = 0; $i -lt ($parts.Length - 1); $i++) {
                Process-ReceiverLine $parts[$i]
            }
            $script:ReceiveText = $parts[$parts.Length - 1]
        }
    }
    catch {
        Close-ReceiverConnection
        Set-ConnectionStatus 'Erreur réseau · reconnexion automatique…' $false
    }
}

function Invoke-VolumeStep {
    param([ValidateSet('UP','DOWN')][string]$Direction)
    if (-not $script:NetworkStream) { $script:ManualDisconnect = $false; [void](Connect-Receiver) }
    if ($script:NetworkStream) {
        if ($Direction -eq 'UP') { [void](Send-ReceiverCommand 'MVUP') }
        else { [void](Send-ReceiverCommand 'MVDOWN') }
        [void](Send-ReceiverCommand 'MV?')
        $script:LastPoll = Get-Date
    }
}

function Commit-TrackBarVolume {
    if ($script:UpdatingTrackBar) { return }
    if ($null -eq $script:CurrentLevel) { return }
    if (-not $script:NetworkStream) { $script:ManualDisconnect = $false; [void](Connect-Receiver) }
    if (-not $script:NetworkStream) { return }
    $newLevel = $script:VolumeTrack.Value / 2.0
    $command = Convert-LevelToProtocol $newLevel
    [void](Send-ReceiverCommand $command)
    [void](Send-ReceiverCommand 'MV?')
    $script:LastPoll = Get-Date
}

function Invoke-MuteToggle {
    if (-not $script:NetworkStream) { $script:ManualDisconnect = $false; [void](Connect-Receiver) }
    if (-not $script:NetworkStream) { return }
    if ($script:IsMuted -eq $true) { [void](Send-ReceiverCommand 'MUOFF') }
    else { [void](Send-ReceiverCommand 'MUON') }
    [void](Send-ReceiverCommand 'MU?')
}

function Invoke-HotKey {
    param([int]$Id)
    switch ($Id) {
        1 { Invoke-VolumeStep 'UP' }
        2 { Invoke-VolumeStep 'DOWN' }
        3 { Invoke-MuteToggle }
        4 { Invoke-VolumeStep 'UP' }
        5 { Invoke-VolumeStep 'DOWN' }
        6 { Invoke-MuteToggle }
    }
}

function Save-AppSettings {
    try {
        if (-not (Test-Path -LiteralPath $script:ConfigDirectory)) {
            [void](New-Item -ItemType Directory -Path $script:ConfigDirectory -Force)
        }
        $settingsObject = [pscustomobject]@{
            ReceiverHost = $script:HostBox.Text.Trim()
            ReceiverPort = [int]$script:PortBox.Text
            MediaVolumeUp = [bool]$script:MediaUpCheck.Checked
            MediaVolumeDown = [bool]$script:MediaDownCheck.Checked
            MediaMute = [bool]$script:MediaMuteCheck.Checked
            StartWithWindows = [bool]$script:StartupCheck.Checked
        }
        $settingsObject | ConvertTo-Json | Set-Content -LiteralPath $script:ConfigPath -Encoding UTF8
    }
    catch {
        [System.Windows.Forms.MessageBox]::Show(
            ('Impossible d''enregistrer les préférences : ' + $_.Exception.Message),
            'Marantz Remote', [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Warning
        ) | Out-Null
    }
}

function Set-StartupShortcut {
    param([bool]$Enabled)
    $startupFolder = [Environment]::GetFolderPath([Environment+SpecialFolder]::Startup)
    $shortcutPath = Join-Path $startupFolder 'Marantz Remote.lnk'
    if (-not $Enabled) {
        if (Test-Path -LiteralPath $shortcutPath) { Remove-Item -LiteralPath $shortcutPath -Force }
        return $true
    }

    $exePath = Join-Path $script:AppRoot 'MarantzRemote.exe'
    $vbsPath = Join-Path $script:AppRoot 'Lancer_MarantzRemote.vbs'
    $powershellPath = Join-Path $PSHOME 'powershell.exe'
    $wsh = New-Object -ComObject WScript.Shell
    $shortcut = $wsh.CreateShortcut($shortcutPath)

    if (Test-Path -LiteralPath $exePath) {
        $shortcut.TargetPath = $exePath
        $shortcut.Arguments = ''
        $shortcut.WorkingDirectory = $script:AppRoot
    }
    elseif (Test-Path -LiteralPath $vbsPath) {
        $shortcut.TargetPath = (Join-Path $env:WINDIR 'System32\wscript.exe')
        $shortcut.Arguments = '"' + $vbsPath + '"'
        $shortcut.WorkingDirectory = $script:AppRoot
    }
    else {
        $ps1Path = Join-Path $script:AppRoot 'MarantzRemote.ps1'
        $shortcut.TargetPath = $powershellPath
        $shortcut.Arguments = '-NoLogo -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $ps1Path + '"'
        $shortcut.WorkingDirectory = $script:AppRoot
    }
    $shortcut.WindowStyle = 7
    $shortcut.Description = 'Démarrer Marantz Remote réduit dans la zone de notification'
    $shortcut.Save()
    return $true
}

function Update-MediaHookSettings {
    if ($script:MediaHook) {
        $script:MediaHook.VolumeUpEnabled = [bool]$script:MediaUpCheck.Checked
        $script:MediaHook.VolumeDownEnabled = [bool]$script:MediaDownCheck.Checked
        $script:MediaHook.MuteEnabled = [bool]$script:MediaMuteCheck.Checked
    }
}

# --------------------------- User interface ---------------------------
$script:Form = New-Object System.Windows.Forms.Form
$script:Form.Text = 'Marantz Remote · Amplificateur AV'
$script:Form.StartPosition = 'CenterScreen'
$script:Form.Size = New-Object System.Drawing.Size(520, 730)
$script:Form.MinimumSize = New-Object System.Drawing.Size(520, 730)
$script:Form.MaximumSize = New-Object System.Drawing.Size(520, 730)
$script:Form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedSingle
$script:Form.MaximizeBox = $false
$script:Form.BackColor = [System.Drawing.Color]::FromArgb(24, 28, 35)
$script:Form.ForeColor = [System.Drawing.Color]::FromArgb(235, 239, 244)
$script:Form.Font = New-Object System.Drawing.Font('Segoe UI', 9)

$header = New-Object System.Windows.Forms.Label
$header.Text = 'MARANTZ REMOTE'
$header.Location = New-Object System.Drawing.Point(24, 18)
$header.Size = New-Object System.Drawing.Size(300, 30)
$header.Font = New-Object System.Drawing.Font('Segoe UI', 16, [System.Drawing.FontStyle]::Bold)
$header.ForeColor = [System.Drawing.Color]::FromArgb(245, 247, 250)
$script:Form.Controls.Add($header)

$model = New-Object System.Windows.Forms.Label
$model.Text = 'AMPLIFICATEURS AV COMPATIBLES  ·  CONTRÔLE RÉSEAU LOCAL'
$model.Location = New-Object System.Drawing.Point(26, 49)
$model.Size = New-Object System.Drawing.Size(330, 20)
$model.ForeColor = [System.Drawing.Color]::FromArgb(153, 164, 178)
$model.Font = New-Object System.Drawing.Font('Segoe UI', 8)
$script:Form.Controls.Add($model)

$script:StatusLabel = New-Object System.Windows.Forms.Label
$script:StatusLabel.Text = 'Non connecté'
$script:StatusLabel.Location = New-Object System.Drawing.Point(26, 79)
$script:StatusLabel.Size = New-Object System.Drawing.Size(450, 22)
$script:StatusLabel.ForeColor = [System.Drawing.Color]::FromArgb(235, 174, 91)
$script:Form.Controls.Add($script:StatusLabel)

# Receiver connection panel
$connectionPanel = New-Object System.Windows.Forms.Panel
$connectionPanel.Location = New-Object System.Drawing.Point(22, 108)
$connectionPanel.Size = New-Object System.Drawing.Size(460, 66)
$connectionPanel.BackColor = [System.Drawing.Color]::FromArgb(34, 40, 49)
$script:Form.Controls.Add($connectionPanel)

$ipLabel = New-Object System.Windows.Forms.Label
$ipLabel.Text = 'Adresse IP'
$ipLabel.Location = New-Object System.Drawing.Point(12, 8)
$ipLabel.Size = New-Object System.Drawing.Size(75, 18)
$ipLabel.ForeColor = [System.Drawing.Color]::FromArgb(174, 185, 198)
$connectionPanel.Controls.Add($ipLabel)

$script:HostBox = New-Object System.Windows.Forms.TextBox
$script:HostBox.Text = $script:ReceiverHost
$script:HostBox.Location = New-Object System.Drawing.Point(12, 30)
$script:HostBox.Size = New-Object System.Drawing.Size(190, 25)
$script:HostBox.BackColor = [System.Drawing.Color]::FromArgb(22, 27, 34)
$script:HostBox.ForeColor = [System.Drawing.Color]::White
$script:HostBox.BorderStyle = 'FixedSingle'
$connectionPanel.Controls.Add($script:HostBox)

$portLabel = New-Object System.Windows.Forms.Label
$portLabel.Text = 'Port'
$portLabel.Location = New-Object System.Drawing.Point(214, 8)
$portLabel.Size = New-Object System.Drawing.Size(45, 18)
$portLabel.ForeColor = [System.Drawing.Color]::FromArgb(174, 185, 198)
$connectionPanel.Controls.Add($portLabel)

$script:PortBox = New-Object System.Windows.Forms.TextBox
$script:PortBox.Text = [string]$script:ReceiverPort
$script:PortBox.Location = New-Object System.Drawing.Point(214, 30)
$script:PortBox.Size = New-Object System.Drawing.Size(48, 25)
$script:PortBox.BackColor = [System.Drawing.Color]::FromArgb(22, 27, 34)
$script:PortBox.ForeColor = [System.Drawing.Color]::White
$script:PortBox.BorderStyle = 'FixedSingle'
$connectionPanel.Controls.Add($script:PortBox)

$script:ConnectButton = New-Object System.Windows.Forms.Button
$script:ConnectButton.Text = 'CONNECTER'
$script:ConnectButton.Location = New-Object System.Drawing.Point(282, 27)
$script:ConnectButton.Size = New-Object System.Drawing.Size(164, 31)
$script:ConnectButton.FlatStyle = 'Flat'
$script:ConnectButton.FlatAppearance.BorderSize = 0
$script:ConnectButton.BackColor = [System.Drawing.Color]::FromArgb(47, 112, 83)
$script:ConnectButton.ForeColor = [System.Drawing.Color]::White
$script:ConnectButton.Cursor = [System.Windows.Forms.Cursors]::Hand
$connectionPanel.Controls.Add($script:ConnectButton)

# Main volume card
$volumePanel = New-Object System.Windows.Forms.Panel
$volumePanel.Location = New-Object System.Drawing.Point(22, 188)
$volumePanel.Size = New-Object System.Drawing.Size(460, 224)
$volumePanel.BackColor = [System.Drawing.Color]::FromArgb(34, 40, 49)
$script:Form.Controls.Add($volumePanel)

$volumeTitle = New-Object System.Windows.Forms.Label
$volumeTitle.Text = 'VOLUME PRINCIPAL'
$volumeTitle.Location = New-Object System.Drawing.Point(18, 14)
$volumeTitle.Size = New-Object System.Drawing.Size(220, 20)
$volumeTitle.ForeColor = [System.Drawing.Color]::FromArgb(153, 164, 178)
$volumeTitle.Font = New-Object System.Drawing.Font('Segoe UI', 9, [System.Drawing.FontStyle]::Bold)
$volumePanel.Controls.Add($volumeTitle)

$script:MuteStateLabel = New-Object System.Windows.Forms.Label
$script:MuteStateLabel.Text = 'ÉTAT INCONNU'
$script:MuteStateLabel.Location = New-Object System.Drawing.Point(315, 14)
$script:MuteStateLabel.Size = New-Object System.Drawing.Size(125, 20)
$script:MuteStateLabel.TextAlign = 'MiddleRight'
$script:MuteStateLabel.ForeColor = [System.Drawing.Color]::Silver
$volumePanel.Controls.Add($script:MuteStateLabel)

$script:VolumeLabel = New-Object System.Windows.Forms.Label
$script:VolumeLabel.Text = '--.- dB'
$script:VolumeLabel.Location = New-Object System.Drawing.Point(18, 43)
$script:VolumeLabel.Size = New-Object System.Drawing.Size(424, 62)
$script:VolumeLabel.TextAlign = 'MiddleCenter'
$script:VolumeLabel.Font = New-Object System.Drawing.Font('Segoe UI', 34, [System.Drawing.FontStyle]::Regular)
$script:VolumeLabel.ForeColor = [System.Drawing.Color]::FromArgb(245, 247, 250)
$volumePanel.Controls.Add($script:VolumeLabel)

$script:VolumeTrack = New-Object System.Windows.Forms.TrackBar
$script:VolumeTrack.Location = New-Object System.Drawing.Point(20, 112)
$script:VolumeTrack.Size = New-Object System.Drawing.Size(420, 48)
$script:VolumeTrack.Minimum = 0
$script:VolumeTrack.Maximum = 196
$script:VolumeTrack.Enabled = $false
$script:VolumeTrack.TickFrequency = 10
$script:VolumeTrack.SmallChange = 1
$script:VolumeTrack.LargeChange = 2
$script:VolumeTrack.BackColor = $volumePanel.BackColor
$volumePanel.Controls.Add($script:VolumeTrack)

$script:ScaleLabel = New-Object System.Windows.Forms.Label
$script:ScaleLabel.Text = 'Échelle Marantz : -- · maximum --'
$script:ScaleLabel.Location = New-Object System.Drawing.Point(20, 160)
$script:ScaleLabel.Size = New-Object System.Drawing.Size(420, 18)
$script:ScaleLabel.TextAlign = 'MiddleCenter'
$script:ScaleLabel.ForeColor = [System.Drawing.Color]::FromArgb(153, 164, 178)
$script:ScaleLabel.Font = New-Object System.Drawing.Font('Segoe UI', 8)
$volumePanel.Controls.Add($script:ScaleLabel)

# Action buttons
function New-RemoteButton {
    param([string]$Text, [int]$X, [int]$Y, [int]$Width, [System.Drawing.Color]$BackColor)
    $button = New-Object System.Windows.Forms.Button
    $button.Text = $Text
    $button.Location = New-Object System.Drawing.Point($X, $Y)
    $button.Size = New-Object System.Drawing.Size($Width, 43)
    $button.FlatStyle = 'Flat'
    $button.FlatAppearance.BorderSize = 0
    $button.BackColor = $BackColor
    $button.ForeColor = [System.Drawing.Color]::White
    $button.Font = New-Object System.Drawing.Font('Segoe UI', 9, [System.Drawing.FontStyle]::Bold)
    $button.Cursor = [System.Windows.Forms.Cursors]::Hand
    return $button
}

$minusButton = New-RemoteButton '− 0,5 dB' 22 426 132 ([System.Drawing.Color]::FromArgb(55, 64, 77))
$muteButton = New-RemoteButton 'SOURDINE' 166 426 172 ([System.Drawing.Color]::FromArgb(55, 64, 77))
$script:MuteButton = $muteButton
$plusButton = New-RemoteButton '+ 0,5 dB' 350 426 132 ([System.Drawing.Color]::FromArgb(47, 112, 83))
$script:Form.Controls.AddRange(@($minusButton, $muteButton, $plusButton))

$keyboardPanel = New-Object System.Windows.Forms.Panel
$keyboardPanel.Location = New-Object System.Drawing.Point(22, 482)
$keyboardPanel.Size = New-Object System.Drawing.Size(460, 124)
$keyboardPanel.BackColor = [System.Drawing.Color]::FromArgb(34, 40, 49)
$script:Form.Controls.Add($keyboardPanel)

$keyboardTitle = New-Object System.Windows.Forms.Label
$keyboardTitle.Text = 'TOUCHES MULTIMÉDIAS DU CLAVIER'
$keyboardTitle.Location = New-Object System.Drawing.Point(14, 10)
$keyboardTitle.Size = New-Object System.Drawing.Size(420, 20)
$keyboardTitle.ForeColor = [System.Drawing.Color]::FromArgb(153, 164, 178)
$keyboardTitle.Font = New-Object System.Drawing.Font('Segoe UI', 9, [System.Drawing.FontStyle]::Bold)
$keyboardPanel.Controls.Add($keyboardTitle)

$script:MediaUpCheck = New-Object System.Windows.Forms.CheckBox
$script:MediaUpCheck.Text = 'Volume +'
$script:MediaUpCheck.Location = New-Object System.Drawing.Point(16, 39)
$script:MediaUpCheck.Size = New-Object System.Drawing.Size(120, 24)
$script:MediaUpCheck.ForeColor = [System.Drawing.Color]::FromArgb(235, 239, 244)
$script:MediaUpCheck.Checked = [bool]$script:Settings.MediaVolumeUp
$keyboardPanel.Controls.Add($script:MediaUpCheck)

$script:MediaDownCheck = New-Object System.Windows.Forms.CheckBox
$script:MediaDownCheck.Text = 'Volume −'
$script:MediaDownCheck.Location = New-Object System.Drawing.Point(156, 39)
$script:MediaDownCheck.Size = New-Object System.Drawing.Size(120, 24)
$script:MediaDownCheck.ForeColor = [System.Drawing.Color]::FromArgb(235, 239, 244)
$script:MediaDownCheck.Checked = [bool]$script:Settings.MediaVolumeDown
$keyboardPanel.Controls.Add($script:MediaDownCheck)

$script:MediaMuteCheck = New-Object System.Windows.Forms.CheckBox
$script:MediaMuteCheck.Text = 'Sourdine'
$script:MediaMuteCheck.Location = New-Object System.Drawing.Point(296, 39)
$script:MediaMuteCheck.Size = New-Object System.Drawing.Size(110, 24)
$script:MediaMuteCheck.ForeColor = [System.Drawing.Color]::FromArgb(235, 239, 244)
$script:MediaMuteCheck.Checked = [bool]$script:Settings.MediaMute
$keyboardPanel.Controls.Add($script:MediaMuteCheck)

$shortcutLabel = New-Object System.Windows.Forms.Label
$shortcutLabel.Text = 'Raccourcis alternatifs : Ctrl + Alt + ↑ / ↓ et Ctrl + Alt + M.'
$shortcutLabel.Location = New-Object System.Drawing.Point(16, 69)
$shortcutLabel.Size = New-Object System.Drawing.Size(430, 18)
$shortcutLabel.ForeColor = [System.Drawing.Color]::FromArgb(153, 164, 178)
$shortcutLabel.Font = New-Object System.Drawing.Font('Segoe UI', 8)
$keyboardPanel.Controls.Add($shortcutLabel)

$mediaHelp = New-Object System.Windows.Forms.Label
$mediaHelp.Text = 'Cochée : la touche pilote le Marantz au lieu du volume Windows.'
$mediaHelp.Location = New-Object System.Drawing.Point(16, 91)
$mediaHelp.Size = New-Object System.Drawing.Size(430, 18)
$mediaHelp.ForeColor = [System.Drawing.Color]::FromArgb(119, 132, 148)
$mediaHelp.Font = New-Object System.Drawing.Font('Segoe UI', 7.5)
$keyboardPanel.Controls.Add($mediaHelp)

$script:StartupCheck = New-Object System.Windows.Forms.CheckBox
$script:StartupCheck.Text = 'Démarrer avec Windows, réduit dans la zone de notification'
$script:StartupCheck.Location = New-Object System.Drawing.Point(26, 620)
$script:StartupCheck.Size = New-Object System.Drawing.Size(450, 25)
$script:StartupCheck.ForeColor = [System.Drawing.Color]::FromArgb(235, 239, 244)
$script:StartupCheck.Checked = [bool]$script:Settings.StartWithWindows
$script:Form.Controls.Add($script:StartupCheck)

$trayLabel = New-Object System.Windows.Forms.Label
$trayLabel.Text = 'La croix et le bouton Réduire masquent la fenêtre ; clic droit sur son icône pour Quitter.'
$trayLabel.Location = New-Object System.Drawing.Point(26, 648)
$trayLabel.Size = New-Object System.Drawing.Size(460, 24)
$trayLabel.ForeColor = [System.Drawing.Color]::FromArgb(119, 132, 148)
$trayLabel.Font = New-Object System.Drawing.Font('Segoe UI', 7.5)
$script:Form.Controls.Add($trayLabel)

# Tray icon and context menu
$script:TrayMenu = New-Object System.Windows.Forms.ContextMenuStrip
$showItem = $script:TrayMenu.Items.Add('Afficher Marantz Remote')
$hideItem = $script:TrayMenu.Items.Add('Masquer')
[void]$script:TrayMenu.Items.Add('-')
$exitItem = $script:TrayMenu.Items.Add('Quitter')
$script:TrayIcon = New-Object System.Windows.Forms.NotifyIcon
$trayIconPath = Join-Path $script:AppRoot 'MarantzRemote.ico'
if (Test-Path -LiteralPath $trayIconPath) {
    $script:TrayIcon.Icon = New-Object System.Drawing.Icon($trayIconPath)
}
else {
    $script:TrayIcon.Icon = [System.Drawing.SystemIcons]::Application
}
$script:TrayIcon.Text = 'Marantz Remote · AVR'
$script:TrayIcon.ContextMenuStrip = $script:TrayMenu
$script:TrayIcon.Visible = $true
if ($script:StartHidden) { $script:Form.Opacity = 0.0; $script:Form.ShowInTaskbar = $false }

$showAction = {
    $script:Form.Opacity = 1.0
    $script:Form.ShowInTaskbar = $true
    $script:Form.Show()
    $script:Form.WindowState = [System.Windows.Forms.FormWindowState]::Normal
    $script:Form.Activate()
}
$hideAction = { $script:Form.Hide() }
$showItem.add_Click($showAction)
$hideItem.add_Click($hideAction)
$script:TrayIcon.add_DoubleClick($showAction)
$exitItem.add_Click({ $script:ClosingApp = $true; $script:Form.Close() })

# UI events
$script:ConnectButton.add_Click({
    if ($script:NetworkStream) {
        $script:ManualDisconnect = $true
        Close-ReceiverConnection
        Set-ConnectionStatus 'Déconnecté' $false
        $script:ConnectButton.Text = 'CONNECTER'
    }
    else {
        $script:ManualDisconnect = $false
        if (Connect-Receiver) { $script:ConnectButton.Text = 'DÉCONNECTER' }
    }
})
$minusButton.add_Click({ Invoke-VolumeStep 'DOWN' })
$plusButton.add_Click({ Invoke-VolumeStep 'UP' })
$muteButton.add_Click({ Invoke-MuteToggle })
$mediaChanged = {
    Update-MediaHookSettings
    Save-AppSettings
}
$script:MediaUpCheck.add_CheckedChanged($mediaChanged)
$script:MediaDownCheck.add_CheckedChanged($mediaChanged)
$script:MediaMuteCheck.add_CheckedChanged($mediaChanged)

$script:StartupCheck.add_CheckedChanged({
    try {
        [void](Set-StartupShortcut -Enabled $script:StartupCheck.Checked)
        Save-AppSettings
        if ($script:StartupCheck.Checked) {
            $script:TrayIcon.BalloonTipTitle = 'Marantz Remote'
            $script:TrayIcon.BalloonTipText = 'Marantz Remote démarrera automatiquement, masqué dans la zone de notification.'
            $script:TrayIcon.ShowBalloonTip(2500)
        }
    }
    catch {
        $script:StartupCheck.Checked = $false
        [System.Windows.Forms.MessageBox]::Show(
            ('Impossible de configurer le démarrage Windows : ' + $_.Exception.Message),
            'Marantz Remote', [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Error
        ) | Out-Null
    }
})
$script:VolumeTrack.add_Scroll({
    if (-not $script:UpdatingTrackBar) {
        $preview = $script:VolumeTrack.Value / 2.0
        $script:VolumeLabel.Text = Format-Db $preview
    }
})
$script:VolumeTrack.add_MouseDown({ $script:DraggingTrackBar = $true })
$script:VolumeTrack.add_MouseUp({ $script:DraggingTrackBar = $false; Commit-TrackBarVolume })
$script:VolumeTrack.add_KeyUp({ Commit-TrackBarVolume })
$script:Form.add_Resize({
    if ($script:Form.WindowState -eq [System.Windows.Forms.FormWindowState]::Minimized) { $script:Form.Hide() }
})
$script:Form.add_FormClosing({
    param($sender, $eventArgs)
    if (-not $script:ClosingApp) {
        # Keep the process alive when the user clicks X; Quitter in the tray exits.
        $eventArgs.Cancel = $true
        $sender.Hide()
    }
})
$script:Form.add_FormClosed({
    try { Save-AppSettings } catch {}
    try { $script:PollTimer.Stop(); $script:PollTimer.Dispose() } catch {}
    try { Close-ReceiverConnection } catch {}
    try { if ($script:HotKeys) { $script:HotKeys.Dispose() } } catch {}
    try { if ($script:MediaHook) { $script:MediaHook.Dispose() } } catch {}
    try { $script:TrayIcon.Visible = $false; $script:TrayIcon.Dispose() } catch {}
    try { if ($trayIconPath -and (Test-Path -LiteralPath $trayIconPath)) { $script:TrayIcon.Icon.Dispose() } } catch {}
    try { $script:TrayMenu.Dispose() } catch {}
})

# Global keyboard shortcuts
$hotkeyAction = [System.Action[int]]{
    param($id)
    Invoke-HotKey -Id $id
}
try {
    $script:HotKeys = [MarantzRemote.Interop.MarantzRemoteHotKeys]::new($hotkeyAction)
    if ($script:HotKeys.Failures.Count -gt 0) {
        $shortcutLabel.Text = 'Raccourcis indisponibles : ' + ($script:HotKeys.Failures -join ', ')
    }
}
catch {
    $shortcutLabel.Text = 'Raccourcis Ctrl+Alt indisponibles sur cette session.'
}

# Optional interception of physical multimedia volume keys. Unchecked keys remain
# fully available to Windows and its own volume overlay.
try {
    # The low-level hook only queues key IDs in C#. The WinForms timer below
    # drains them on the PowerShell UI thread, so no PowerShell scriptblock is
    # called from the native keyboard-hook callback thread.
    $script:MediaHook = [MarantzRemote.Interop.MarantzMediaKeyHook]::new()
    Update-MediaHookSettings
}
catch {
    $mediaHelp.Text = 'Interception indisponible : ' + $_.Exception.Message
    $mediaHelp.ForeColor = [System.Drawing.Color]::FromArgb(235, 174, 91)
    $script:MediaUpCheck.Enabled = $false
    $script:MediaDownCheck.Enabled = $false
    $script:MediaMuteCheck.Enabled = $false
}

# Periodic receive + polling + automatic reconnect.
$script:PollTimer = New-Object System.Windows.Forms.Timer
$script:PollTimer.Interval = 40
$script:PollTimer.add_Tick({
    # Process captured physical media keys on this UI thread. The C# hook
    # filters auto-repeat and waits only 40 ms between UI timer ticks for low latency.
    # The hook suppresses Windows volume handling only when the corresponding option is enabled.
    if ($script:MediaHook) {
        try {
            foreach ($mediaId in $script:MediaHook.DrainActions()) {
                Invoke-HotKey -Id ([int]$mediaId)
            }
        }
        catch {
            $mediaHelp.Text = 'Erreur de traitement des touches : ' + $_.Exception.Message
            $mediaHelp.ForeColor = [System.Drawing.Color]::FromArgb(235, 174, 91)
        }
    }

    if (-not $script:NetworkStream) {
        if (-not $script:ManualDisconnect -and -not [string]::IsNullOrWhiteSpace($script:HostBox.Text) -and (((Get-Date) - $script:LastReconnect).TotalSeconds -ge 5)) {
            $script:LastReconnect = Get-Date
            if (Connect-Receiver) { $script:ConnectButton.Text = 'DÉCONNECTER' }
        }
        return
    }

    Read-ReceiverData
    if ($script:NetworkStream -and (((Get-Date) - $script:LastPoll).TotalSeconds -ge 2)) {
        [void](Send-ReceiverCommand 'MV?')
        [void](Send-ReceiverCommand 'MU?')
        $script:LastPoll = Get-Date
    }
    if (-not $script:NetworkStream) { $script:ConnectButton.Text = 'CONNECTER' }
})

$script:Form.add_Shown({
    if (Connect-Receiver) { $script:ConnectButton.Text = 'DÉCONNECTER' }
    $script:PollTimer.Start()
    if ($script:StartHidden) {
        try { [void](Set-StartupShortcut -Enabled $true) } catch {}
        $script:Form.Hide()
    }
})

# The NotifyIcon remains alive while the main window is hidden in the notification area.
[System.Windows.Forms.Application]::Run($script:Form)
