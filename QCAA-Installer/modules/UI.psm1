<#
.SYNOPSIS
    UI.psm1 - Console UI primitives for the QCAA Agent Installer.

    Provides the ASCII banner, bordered boxes, menus, tables, status lines,
    inline progress, masked input and Y/N prompts. All rendering uses ANSI
    escape sequences so it works on Windows PowerShell 5.1, PowerShell 7,
    Windows Terminal and cmd.exe on Windows 10+.

    No external dependencies. Built-in cmdlets only.
#>

# NOTE: StrictMode is intentionally NOT enabled. The config schema has many
# optional fields; lenient property access (returning $null for absent members)
# is required for the defensive "missing field" handling throughout the engine.

# ANSI escape character (PowerShell 5.1 has no `e escape).
$script:e = [char]27
$script:UseAnsi = $true

# --------------------------------------------------------------------------
# Console initialisation
# --------------------------------------------------------------------------

function Enable-VirtualTerminal {
    <# Turn on ENABLE_VIRTUAL_TERMINAL_PROCESSING so legacy conhost renders ANSI. #>
    try {
        $sig = @'
[DllImport("kernel32.dll", SetLastError=true)]
public static extern IntPtr GetStdHandle(int nStdHandle);
[DllImport("kernel32.dll", SetLastError=true)]
public static extern bool GetConsoleMode(IntPtr hConsoleHandle, out uint lpMode);
[DllImport("kernel32.dll", SetLastError=true)]
public static extern bool SetConsoleMode(IntPtr hConsoleHandle, uint dwMode);
'@
        $vt = Add-Type -MemberDefinition $sig -Name 'QcaaVtConsole' -Namespace 'Win32Native' -PassThru -ErrorAction Stop
        $handle = $vt::GetStdHandle(-11)   # STD_OUTPUT_HANDLE
        $mode = [uint32]0
        if ($vt::GetConsoleMode($handle, [ref]$mode)) {
            $mode = $mode -bor 0x0004       # ENABLE_VIRTUAL_TERMINAL_PROCESSING
            [void]$vt::SetConsoleMode($handle, $mode)
        }
        return $true
    } catch {
        return $false
    }
}

function Initialize-Console {
    param([string]$Title = 'QCAA Agent Installer')

    try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}
    try { $global:OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}

    [void](Enable-VirtualTerminal)

    try { $Host.UI.RawUI.WindowTitle = $Title } catch {}

    try {
        $raw  = $Host.UI.RawUI
        $maxW = $raw.MaxPhysicalWindowSize.Width
        $maxH = $raw.MaxPhysicalWindowSize.Height
        $targetW = [Math]::Min(120, $maxW)
        $targetH = [Math]::Min(40, $maxH)

        $buf = $raw.BufferSize
        if ($buf.Width -lt $targetW) {
            $raw.BufferSize = New-Object System.Management.Automation.Host.Size($targetW, [Math]::Max($buf.Height, 3000))
        }
        $win = $raw.WindowSize
        if ($win.Width -lt $targetW -or $win.Height -lt $targetH) {
            $newW = [Math]::Min($targetW, $raw.BufferSize.Width)
            $newH = [Math]::Min($targetH, $raw.MaxWindowSize.Height)
            $raw.WindowSize = New-Object System.Management.Automation.Host.Size($newW, $newH)
        }
    } catch {}
}

# --------------------------------------------------------------------------
# Colour + symbol helpers
# --------------------------------------------------------------------------

function Get-Color {
    param([string]$Name)
    if (-not $script:UseAnsi) { return '' }
    switch ($Name) {
        'red'    { "$($script:e)[91m" }
        'green'  { "$($script:e)[92m" }
        'yellow' { "$($script:e)[93m" }
        'blue'   { "$($script:e)[94m" }
        'cyan'   { "$($script:e)[96m" }
        'white'  { "$($script:e)[97m" }
        'gray'   { "$($script:e)[90m" }
        'grey'   { "$($script:e)[90m" }
        'reset'  { "$($script:e)[0m" }
        default  { '' }
    }
}

function Get-Symbol {
    param([string]$Name)
    switch ($Name) {
        'check'   { [char]0x2713 }   # check mark
        'cross'   { [char]0x2717 }   # ballot X
        'spin'    { [char]0x27F3 }   # clockwise arrow
        'skip'    { [char]0x2298 }   # circled division slash
        'arrow'   { [char]0x2192 }   # right arrow
        'bullet'  { [char]0x2022 }   # bullet
        default   { $Name }
    }
}

function Remove-Ansi {
    param([string]$Text)
    if ($null -eq $Text) { return '' }
    return [regex]::Replace($Text, "$($script:e)\[[0-9;]*m", '')
}

function Get-VisibleLength {
    param([string]$Text)
    return (Remove-Ansi $Text).Length
}

function Write-Color {
    param(
        [string]$Text,
        [string]$Color = 'white',
        [switch]$NoNewline
    )
    $out = (Get-Color $Color) + $Text + (Get-Color 'reset')
    if ($NoNewline) { Write-Host $out -NoNewline } else { Write-Host $out }
}

# --------------------------------------------------------------------------
# Banner
# --------------------------------------------------------------------------

function Write-Banner {
    param(
        [string]$Version = '1.0.0',
        [string]$Build   = '2026-05-21',
        [string]$Organization = 'Qatar Civil Aviation Authority',
        [string]$Subtitle = 'System Support'
    )

    $cyan  = Get-Color 'cyan'
    $white = Get-Color 'white'
    $gray  = Get-Color 'gray'
    $reset = Get-Color 'reset'

    $rule = ('=' * 80)

    $art = @(
        '   ██████╗  ██████╗ █████╗  █████╗     ██╗███╗   ██╗███████╗████████╗ █████╗ ██╗     ██╗     ███████╗██████╗ ',
        '  ██╔═══██╗██╔════╝██╔══██╗██╔══██╗    ██║████╗  ██║██╔════╝╚══██╔══╝██╔══██╗██║     ██║     ██╔════╝██╔══██╗',
        '  ██║   ██║██║     ███████║███████║    ██║██╔██╗ ██║███████╗   ██║   ███████║██║     ██║     █████╗  ██████╔╝',
        '  ██║▄▄ ██║██║     ██╔══██║██╔══██║    ██║██║╚██╗██║╚════██║   ██║   ██╔══██║██║     ██║     ██╔══╝  ██╔══██╗',
        '  ╚██████╔╝╚██████╗██║  ██║██║  ██║    ██║██║ ╚████║███████║   ██║   ██║  ██║███████╗███████╗███████╗██║  ██║',
        '   ╚══▀▀═╝  ╚═════╝╚═╝  ╚═╝╚═╝  ╚═╝    ╚═╝╚═╝  ╚═══╝╚══════╝   ╚═╝   ╚═╝  ╚═╝╚══════╝╚══════╝╚══════╝╚═╝  ╚═╝'
    )

    Write-Host ''
    Write-Host "$gray$rule$reset"
    Write-Host ''
    foreach ($line in $art) { Write-Host "$cyan$line$reset" }
    Write-Host ''
    Write-Host (Format-Centered ("$Organization $([char]0x2014) $Subtitle") 80 $white)
    Write-Host (Format-Centered ("Agent Installer  v$Version") 80 $white)
    Write-Host (Format-Centered ("Build: $Build") 80 $gray)
    Write-Host ''
    Write-Host "$gray$rule$reset"
    Write-Host ''
}

function Format-Centered {
    param([string]$Text, [int]$Width = 80, [string]$ColorCode = '')
    $reset = Get-Color 'reset'
    $vis = $Text.Length
    if ($vis -ge $Width) {
        if ($ColorCode) { return "$ColorCode$Text$reset" } else { return $Text }
    }
    $pad = [int](($Width - $vis) / 2)
    $line = (' ' * $pad) + $Text
    if ($ColorCode) { return "$ColorCode$line$reset" } else { return $line }
}

# --------------------------------------------------------------------------
# Boxes
# --------------------------------------------------------------------------

function Format-PadVisible {
    param([string]$Text, [int]$Width)
    $vis = Get-VisibleLength $Text
    if ($vis -lt $Width) { return $Text + (' ' * ($Width - $vis)) }
    return $Text
}

function Write-Box {
    param(
        [string]$Title,
        [string[]]$Lines = @(),
        [int]$Width = 78,
        [string]$BorderColor = 'cyan'
    )

    $b = Get-Color $BorderColor
    $r = Get-Color 'reset'

    $tl = [char]0x250C; $tr = [char]0x2510; $bl = [char]0x2514; $br = [char]0x2518
    $h  = [char]0x2500; $v  = [char]0x2502; $lt = [char]0x251C; $rt = [char]0x2524

    $hline = ([string]$h * $Width)
    Write-Host "$b$tl$hline$tr$r"

    if ($Title) {
        $centered = Format-Centered $Title $Width
        $padded = Format-PadVisible $centered $Width
        Write-Host "$b$v$r$(Get-Color 'white')$padded$r$b$v$r"
        Write-Host "$b$lt$hline$rt$r"
    }

    foreach ($line in $Lines) {
        $padded = Format-PadVisible $line $Width
        Write-Host "$b$v$r$padded$b$v$r"
    }

    Write-Host "$b$bl$hline$br$r"
}

# --------------------------------------------------------------------------
# Tables
# --------------------------------------------------------------------------

function Write-Table {
    param(
        [string[]]$Headers,
        [object[]]$Rows = @(),
        [string[]]$Colors = @(),
        [string]$BorderColor = 'gray'
    )

    $b = Get-Color $BorderColor
    $r = Get-Color 'reset'
    $hc = Get-Color 'white'

    $tl=[char]0x250C; $tr=[char]0x2510; $bl=[char]0x2514; $brc=[char]0x2518
    $hh=[char]0x2500; $vv=[char]0x2502; $lt=[char]0x251C; $rt=[char]0x2524
    $tt=[char]0x252C; $bt=[char]0x2534; $cc=[char]0x253C

    $colCount = $Headers.Count
    $widths = New-Object int[] $colCount
    for ($i = 0; $i -lt $colCount; $i++) { $widths[$i] = (Remove-Ansi $Headers[$i]).Length }
    foreach ($row in $Rows) {
        for ($i = 0; $i -lt $colCount; $i++) {
            $cell = if ($i -lt $row.Count) { [string]$row[$i] } else { '' }
            $len = (Remove-Ansi $cell).Length
            if ($len -gt $widths[$i]) { $widths[$i] = $len }
        }
    }

    $segs = @(); foreach ($w in $widths) { $segs += ([string]$hh * ($w + 2)) }
    $top    = "$b$tl" + ($segs -join $tt) + "$tr$r"
    $sep    = "$b$lt" + ($segs -join $cc) + "$rt$r"
    $bottom = "$b$bl" + ($segs -join $bt) + "$brc$r"

    Write-Host $top
    $hcells = @()
    for ($i = 0; $i -lt $colCount; $i++) {
        $txt = Format-PadVisible $Headers[$i] $widths[$i]
        $hcells += " $hc$txt$r "
    }
    $vbar = "$b$vv$r"
    Write-Host ($vbar + ($hcells -join $vbar) + $vbar)
    Write-Host $sep

    $idx = 0
    foreach ($row in $Rows) {
        $rowColor = ''
        if ($Colors.Count -gt $idx -and $Colors[$idx]) { $rowColor = Get-Color $Colors[$idx] }
        $cells = @()
        for ($i = 0; $i -lt $colCount; $i++) {
            $cell = if ($i -lt $row.Count) { [string]$row[$i] } else { '' }
            $txt = Format-PadVisible $cell $widths[$i]
            if ($rowColor -and -not ($cell -match [regex]::Escape($script:e))) {
                $txt = "$rowColor$txt$r"
            }
            $cells += " $txt "
        }
        Write-Host ($vbar + ($cells -join $vbar) + $vbar)
        $idx++
    }
    Write-Host $bottom
}

# --------------------------------------------------------------------------
# Status / progress lines
# --------------------------------------------------------------------------

function Write-Status {
    param(
        [string]$Symbol = (Get-Symbol 'check'),
        [string]$Color  = 'green',
        [string]$Text   = '',
        [int]$Indent    = 2
    )
    $c = Get-Color $Color
    $r = Get-Color 'reset'
    $pad = ' ' * $Indent
    Write-Host "$pad[$c$Symbol$r] $Text"
}

function Write-Progress-Inline {
    param(
        [string]$Label,
        [int]$Elapsed = 0,
        [int]$Indent = 2
    )
    $y = Get-Color 'yellow'
    $g = Get-Color 'gray'
    $r = Get-Color 'reset'
    $spin = Get-Symbol 'spin'
    $ts = '{0:00}:{1:00}' -f [int]([Math]::Floor($Elapsed / 60)), [int]($Elapsed % 60)
    $pad = ' ' * $Indent
    $line = "$pad[$y$spin$r] $Label  $g[$ts elapsed]$r"
    Write-Host ("`r" + $line + '   ') -NoNewline
}

# --------------------------------------------------------------------------
# Input helpers
# --------------------------------------------------------------------------

function Read-MaskedInput {
    <# Reads a line of input, echoing '*' per character, returns a SecureString. #>
    param([string]$Prompt)

    Write-Host -NoNewline $Prompt
    $secure = New-Object System.Security.SecureString
    try {
        while ($true) {
            $key = [System.Console]::ReadKey($true)
            if ($key.Key -eq [System.ConsoleKey]::Enter) { Write-Host ''; break }
            elseif ($key.Key -eq [System.ConsoleKey]::Backspace) {
                if ($secure.Length -gt 0) {
                    $secure.RemoveAt($secure.Length - 1)
                    Write-Host -NoNewline "`b `b"
                }
            }
            elseif (-not [char]::IsControl($key.KeyChar)) {
                $secure.AppendChar($key.KeyChar)
                Write-Host -NoNewline '*'
            }
        }
    } catch {
        # Console.ReadKey unavailable (redirected input) - fall back to AsSecureString.
        $secure = Read-Host -AsSecureString
    }
    return $secure
}

function Unprotect-SecureText {
    <# Convert a SecureString to plaintext. Use only at the moment of consumption. #>
    param([System.Security.SecureString]$Secure)
    if (-not $Secure -or $Secure.Length -eq 0) { return '' }
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Secure)
    try {
        return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
    }
}

function Confirm-YesNo {
    param(
        [string]$Prompt,
        [bool]$Default = $false
    )
    $suffix = if ($Default) { '[Y/n]' } else { '[y/N]' }
    while ($true) {
        Write-Host -NoNewline "  $Prompt ${suffix}: "
        $ans = (Read-Host)
        if ([string]::IsNullOrWhiteSpace($ans)) { return $Default }
        switch -regex ($ans.Trim().ToLower()) {
            '^(y|yes)$' { return $true }
            '^(n|no)$'  { return $false }
            default     { Write-Color "  Please answer Y or N." 'yellow' }
        }
    }
}

function Read-MenuSelection {
    <# Loop reading until the operator enters one of $ValidKeys (case-insensitive).
       Returns the matching key as found in $ValidKeys. #>
    param(
        [string]$Prompt = '  Select an option',
        [string[]]$ValidKeys
    )
    while ($true) {
        Write-Host -NoNewline "${Prompt}: "
        $raw = (Read-Host)
        if ($null -eq $raw) { continue }
        $val = $raw.Trim()
        foreach ($k in $ValidKeys) {
            if ($val -ieq $k) { return $k }
        }
        Write-Color "  Invalid selection '$val'. Try again." 'yellow'
    }
}

function Write-Menu {
    <# Render a titled box of options and return the selected key.
       $Options is an ordered list of objects with .Key and .Text properties
       (or [pscustomobject]@{Key=..;Text=..}). #>
    param(
        [string]$Title,
        [object[]]$Options,
        [string]$Prompt = '  Select an option',
        [int]$Width = 78,
        [string[]]$ExtraKeys = @()
    )
    $lines = @('')
    $valid = @()
    foreach ($opt in $Options) {
        $lines += ('    [{0}]  {1}' -f $opt.Key, $opt.Text)
        $valid += [string]$opt.Key
    }
    foreach ($ek in $ExtraKeys) { $valid += $ek }
    $lines += ''
    Write-Box -Title $Title -Lines $lines -Width $Width
    return (Read-MenuSelection -Prompt $Prompt -ValidKeys $valid)
}

function Clear-Screen {
    try { Clear-Host } catch {}
}

function Wait-AnyKey {
    param([string]$Message = '  Press any key to continue...')
    Write-Host ''
    Write-Color $Message 'gray'
    try { [void][System.Console]::ReadKey($true) } catch { Read-Host | Out-Null }
}

Export-ModuleMember -Function `
    Initialize-Console, Enable-VirtualTerminal, Get-Color, Get-Symbol, Remove-Ansi, `
    Get-VisibleLength, Write-Color, Write-Banner, Format-Centered, Write-Box, `
    Write-Table, Write-Status, Write-Progress-Inline, Read-MaskedInput, `
    Unprotect-SecureText, Confirm-YesNo, Read-MenuSelection, Write-Menu, `
    Clear-Screen, Wait-AnyKey, Format-PadVisible
