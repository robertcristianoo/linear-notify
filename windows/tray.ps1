param(
    [Parameter(Mandatory = $true)][string]$Distro,
    [Parameter(Mandatory = $true)][string]$Exe,
    [switch]$SelfTest
)
# Icone na bandeja do Windows para o linear-notify (ativar/desativar, status).
# Fala com o script no WSL via `wsl.exe -e <Exe> <comando>`; nao guarda estado proprio.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$LogFile = Join-Path $env:LOCALAPPDATA 'linear-notify\tray.log'
function Write-Log([string]$Message) {
    try {
        if ((Test-Path $LogFile) -and ((Get-Item $LogFile).Length -gt 200KB)) { Remove-Item $LogFile -Force }
        Add-Content -Path $LogFile -Value ('{0} {1}' -f (Get-Date -Format s), $Message)
    } catch { }
}

# ---------- chamada ao WSL ----------
function Invoke-Ln([string[]]$LnArgs) {
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = 'wsl.exe'
    # wsl.exe NAO remove aspas de -d/-e; nome da distro, caminho e argumentos nao podem ter espacos
    $psi.Arguments = '-d ' + $Distro + ' -e ' + $Exe + ' ' + ($LnArgs -join ' ')
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [Text.Encoding]::UTF8
    $p = [Diagnostics.Process]::Start($psi)
    $out = $p.StandardOutput.ReadToEndAsync()
    $err = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit(20000)) {
        try { $p.Kill() } catch { }
        return @{ Code = -1; Out = ''; Err = 'timeout' }
    }
    return @{ Code = $p.ExitCode; Out = $out.Result; Err = $err.Result }
}

function Get-LnStatus {
    try {
        $r = Invoke-Ln @('status', '--json')
        if ($r.Code -ne 0) { Write-Log ('status falhou: ' + $r.Err); return $null }
        return ($r.Out | ConvertFrom-Json)
    } catch {
        Write-Log ('status excecao: ' + $_.Exception.Message)
        return $null
    }
}

# ---------- icones ----------
function New-DotIcon([Drawing.Color]$Fill) {
    $bmp = New-Object Drawing.Bitmap 32, 32
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.TextRenderingHint = [Drawing.Text.TextRenderingHint]::AntiAliasGridFit
    $g.Clear([Drawing.Color]::Transparent)
    $brush = New-Object Drawing.SolidBrush $Fill
    $g.FillEllipse($brush, 1, 1, 30, 30)
    $font = New-Object Drawing.Font('Segoe UI', 17, [Drawing.FontStyle]::Bold, [Drawing.GraphicsUnit]::Pixel)
    $sf = New-Object Drawing.StringFormat
    $sf.Alignment = [Drawing.StringAlignment]::Center
    $sf.LineAlignment = [Drawing.StringAlignment]::Center
    $g.DrawString('L', $font, [Drawing.Brushes]::White, (New-Object Drawing.RectangleF 0, 1, 32, 32), $sf)
    $g.Dispose()
    return [Drawing.Icon]::FromHandle($bmp.GetHicon())
}

$IconOn = New-DotIcon ([Drawing.Color]::FromArgb(46, 164, 79))
$IconOff = New-DotIcon ([Drawing.Color]::FromArgb(139, 148, 158))
$IconWarn = New-DotIcon ([Drawing.Color]::FromArgb(210, 153, 34))

# ---------- texto do estado ----------
function Format-LastRun($s) {
    if (-not $s.last_run) { return 'nunca' }
    try {
        return ([DateTimeOffset]::Parse([string]$s.last_run, [Globalization.CultureInfo]::InvariantCulture)).ToString('dd/MM HH:mm')
    } catch { return [string]$s.last_run }
}

function Get-StateText($s) {
    $r = @{ Icon = $IconWarn; Tip = 'Linear Notify: sem resposta do WSL'; Info = 'Sem resposta do WSL'; Today = ''; Err = ''; Enabled = $false }
    if ($null -eq $s) { return $r }
    $r.Enabled = [bool]$s.enabled
    if ($s.enabled) {
        $r.Icon = $IconOn
        $r.Tip = 'Linear Notify: ativo'
        $r.Info = 'Ativo · última checagem ' + (Format-LastRun $s)
        if ($s.today_off) { $r.Today = 'Hoje: sem avisos (' + $s.today_off + ')' }
        elseif (-not $s.in_window) { $r.Today = 'Fora da janela (' + $s.start + ' a ' + $s.end + ')' }
        else { $r.Today = 'Hoje: monitorando ' + $s.start + ' a ' + $s.end }
    } else {
        $r.Icon = $IconOff
        if ($s.until) {
            $d = [datetime]::ParseExact([string]$s.until, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
            $r.Tip = 'Linear Notify: inativo (volta ' + $d.ToString('dd/MM') + ')'
            $r.Info = 'Inativo · volta em ' + $d.ToString('dd/MM/yyyy')
        } else {
            $r.Tip = 'Linear Notify: inativo'
            $r.Info = 'Inativo até você reativar'
        }
    }
    if ($s.last_error) {
        $msg = [string]$s.last_error
        if ($msg.Length -gt 70) { $msg = $msg.Substring(0, 70) + '...' }
        $r.Err = 'Erro: ' + $msg
        if ($s.enabled) { $r.Icon = $IconWarn; $r.Tip = 'Linear Notify: ativo, com erro' }
    }
    if ($r.Tip.Length -gt 63) { $r.Tip = $r.Tip.Substring(0, 63) }
    return $r
}

# ---------- modo de teste (sem interface) ----------
if ($SelfTest) {
    Write-Output '--- status --json'
    $s0 = Get-LnStatus
    if ($null -eq $s0) { Write-Output 'FALHOU: status'; exit 1 }
    $s0 | ConvertTo-Json -Compress
    Write-Output ('texto: ' + ((Get-StateText $s0).Info))
    Write-Output '--- off --until 2099-01-01 (temporario)'
    $r = Invoke-Ln @('off', '--until', '2099-01-01'); Write-Output $r.Out.Trim()
    $s1 = Get-LnStatus
    Write-Output ('texto: ' + ((Get-StateText $s1).Info))
    Write-Output '--- on (restaura)'
    $r = Invoke-Ln @('on'); Write-Output $r.Out.Trim()
    $s2 = Get-LnStatus
    Write-Output ('texto: ' + ((Get-StateText $s2).Info))
    if ($s1.enabled -or -not $s2.enabled) { Write-Output 'FALHOU: toggle'; exit 1 }
    Write-Output 'OK'
    exit 0
}

# ---------- instancia unica ----------
$script:mutex = New-Object Threading.Mutex($false, 'Local\LinearNotifyTray')
if (-not $script:mutex.WaitOne(0)) { exit 0 }

[Windows.Forms.Application]::EnableVisualStyles()

# ---------- dialogo "desativar ate" ----------
function Show-UntilDialog {
    $f = New-Object Windows.Forms.Form
    $f.Text = 'Desativar linear-notify'
    $f.FormBorderStyle = 'FixedDialog'
    $f.StartPosition = 'CenterScreen'
    $f.MaximizeBox = $false
    $f.MinimizeBox = $false
    $f.ShowInTaskbar = $false
    $f.TopMost = $true
    $f.ClientSize = New-Object Drawing.Size(260, 250)

    $lbl = New-Object Windows.Forms.Label
    $lbl.Text = 'Voltar a avisar neste dia:'
    $lbl.AutoSize = $true
    $lbl.Location = New-Object Drawing.Point(16, 12)
    $f.Controls.Add($lbl)

    $cal = New-Object Windows.Forms.MonthCalendar
    $cal.MaxSelectionCount = 1
    $cal.MinDate = (Get-Date).Date.AddDays(1)
    $cal.SetDate((Get-Date).Date.AddDays(1))
    $cal.Location = New-Object Drawing.Point(16, 36)
    $f.Controls.Add($cal)

    $ok = New-Object Windows.Forms.Button
    $ok.Text = 'Desativar'
    $ok.DialogResult = [Windows.Forms.DialogResult]::OK
    $ok.Location = New-Object Drawing.Point(48, 212)
    $f.Controls.Add($ok)
    $f.AcceptButton = $ok

    $cancel = New-Object Windows.Forms.Button
    $cancel.Text = 'Cancelar'
    $cancel.DialogResult = [Windows.Forms.DialogResult]::Cancel
    $cancel.Location = New-Object Drawing.Point(136, 212)
    $f.Controls.Add($cancel)
    $f.CancelButton = $cancel

    $f.Add_Shown({ param($sender, $e) $sender.Activate() })
    $result = $f.ShowDialog()
    $date = $cal.SelectionStart.ToString('yyyy-MM-dd')
    $f.Dispose()
    if ($result -eq [Windows.Forms.DialogResult]::OK) { return $date }
    return $null
}

# ---------- menu e icone ----------
$script:state = $null

$script:menu = New-Object Windows.Forms.ContextMenuStrip

$script:miTitle = New-Object Windows.Forms.ToolStripMenuItem 'Linear Notify'
$script:miTitle.Enabled = $false
$script:miTitle.Font = New-Object Drawing.Font($script:miTitle.Font, [Drawing.FontStyle]::Bold)
$script:miInfo = New-Object Windows.Forms.ToolStripMenuItem ''
$script:miInfo.Enabled = $false
$script:miToday = New-Object Windows.Forms.ToolStripMenuItem ''
$script:miToday.Enabled = $false
$script:miErr = New-Object Windows.Forms.ToolStripMenuItem ''
$script:miErr.Enabled = $false
$script:miErr.Visible = $false

$script:miToggle = New-Object Windows.Forms.ToolStripMenuItem 'Ativo'
$script:miUntil = New-Object Windows.Forms.ToolStripMenuItem 'Desativar até...'
$script:miOpen = New-Object Windows.Forms.ToolStripMenuItem 'Abrir Inbox no Linear'
$script:miTest = New-Object Windows.Forms.ToolStripMenuItem 'Enviar toast de teste'
$script:miExit = New-Object Windows.Forms.ToolStripMenuItem 'Sair'

[void]$script:menu.Items.Add($script:miTitle)
[void]$script:menu.Items.Add($script:miInfo)
[void]$script:menu.Items.Add($script:miToday)
[void]$script:menu.Items.Add($script:miErr)
[void]$script:menu.Items.Add((New-Object Windows.Forms.ToolStripSeparator))
[void]$script:menu.Items.Add($script:miToggle)
[void]$script:menu.Items.Add($script:miUntil)
[void]$script:menu.Items.Add((New-Object Windows.Forms.ToolStripSeparator))
[void]$script:menu.Items.Add($script:miOpen)
[void]$script:menu.Items.Add($script:miTest)
[void]$script:menu.Items.Add((New-Object Windows.Forms.ToolStripSeparator))
[void]$script:menu.Items.Add($script:miExit)

$script:ni = New-Object Windows.Forms.NotifyIcon
$script:ni.ContextMenuStrip = $script:menu
$script:ni.Icon = $IconWarn
$script:ni.Text = 'Linear Notify'

function Update-Ui {
    $script:state = Get-LnStatus
    $t = Get-StateText $script:state
    $script:ni.Icon = $t.Icon
    $script:ni.Text = $t.Tip
    $script:miInfo.Text = $t.Info
    $script:miToday.Text = $t.Today
    $script:miToday.Visible = [bool]$t.Today
    $script:miErr.Text = $t.Err
    $script:miErr.Visible = [bool]$t.Err
    $script:miToggle.Checked = $t.Enabled
    $script:miToggle.Enabled = ($null -ne $script:state)
    $script:miUntil.Enabled = ($null -ne $script:state)
}

function Invoke-Safe([scriptblock]$Action) {
    try { & $Action } catch { Write-Log ('erro: ' + $_.Exception.Message) }
}

$script:miToggle.Add_Click({
    Invoke-Safe {
        if ($script:state -and $script:state.enabled) { [void](Invoke-Ln @('off')) } else { [void](Invoke-Ln @('on')) }
        Update-Ui
    }
})
$script:miUntil.Add_Click({
    Invoke-Safe {
        $d = Show-UntilDialog
        if ($d) { [void](Invoke-Ln @('off', '--until', $d)); Update-Ui }
    }
})
$script:miOpen.Add_Click({ Invoke-Safe { Start-Process 'https://linear.app/inbox' } })
$script:miTest.Add_Click({ Invoke-Safe { [void](Invoke-Ln @('test')) } })
$script:miExit.Add_Click({
    Invoke-Safe {
        $script:timer.Stop()
        $script:ni.Visible = $false
        $script:ni.Dispose()
        [Windows.Forms.Application]::Exit()
    }
})
# clique esquerdo tambem abre o menu (como em outros apps de bandeja)
$script:ni.Add_MouseUp({
    param($sender, $e)
    if ($e.Button -eq [Windows.Forms.MouseButtons]::Left) {
        Invoke-Safe {
            $m = [Windows.Forms.NotifyIcon].GetMethod('ShowContextMenu', [Reflection.BindingFlags]'Instance,NonPublic')
            [void]$m.Invoke($script:ni, $null)
        }
    }
})

$script:timer = New-Object Windows.Forms.Timer
$script:timer.Interval = 30000
$script:timer.Add_Tick({ Invoke-Safe { Update-Ui } })

Update-Ui
$script:ni.Visible = $true
$script:timer.Start()
Write-Log 'tray iniciado'
[Windows.Forms.Application]::Run((New-Object Windows.Forms.ApplicationContext))
Write-Log 'tray encerrado'
$script:mutex.ReleaseMutex()
