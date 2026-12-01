# Noorjahan for qBittorrent - installer
# Installs the Inter font for the current user (no admin needed), copies the four themes
# into qBittorrent's folder and, if qBittorrent is closed, can switch one on or update the
# one in use. Theme files carry their version ("Noorjahan Dark Compact-1.3.2.qbtheme").
# Nothing is deleted: older Noorjahan theme files are moved into "Older Noorjahan versions".
# qBittorrent.ini is backed up before it is changed.
# NJ_TEST_ROOT=<folder> redirects every path and the registry key (for testing).

$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$test = $env:NJ_TEST_ROOT

if ($test) {
    $fontDir  = Join-Path $test 'Fonts'
    $fontKey  = 'HKCU:\Software\NoorjahanInstallerTest\Fonts'
    $qbtDir   = Join-Path $test 'qBittorrent'
} else {
    $fontDir  = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Fonts'
    $fontKey  = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Fonts'
    $qbtDir   = Join-Path $env:APPDATA 'qBittorrent'
}
$themeDir = Join-Path $qbtDir 'themes'
$ini      = Join-Path $qbtDir 'qBittorrent.ini'

function Say($t, $c = 'Gray') { Write-Host $t -ForegroundColor $c }

Say ''
Say '  Noorjahan for qBittorrent' 'Cyan'
Say '  -------------------------' 'Cyan'
Say ''

# 1. Inter font ---------------------------------------------------------------
function Test-Inter {
    if ($test) { $keys = @($fontKey) }
    else { $keys = @($fontKey, 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts') }
    foreach ($k in $keys) {
        if (-not (Test-Path $k)) { continue }
        $p = Get-ItemProperty $k
        foreach ($n in $p.PSObject.Properties.Name) {
            if ($n -match '^Inter( |\(|$)' -and $n -notmatch '^Inter \d+pt') { return $true }
        }
    }
    return $false
}

if (Test-Inter) {
    Say '  [ok] Inter is already installed.' 'Green'
} else {
    New-Item -ItemType Directory -Force $fontDir | Out-Null
    if (-not (Test-Path $fontKey)) { New-Item -Force $fontKey | Out-Null }
    $fonts = @(@{ File = 'Inter.ttf'; Name = 'Inter (TrueType)' },
               @{ File = 'Inter-Italic.ttf'; Name = 'Inter Italic (TrueType)' })
    foreach ($f in $fonts) {
        $src = Join-Path $here ('fonts\' + $f.File)
        $dst = Join-Path $fontDir $f.File
        Copy-Item $src $dst -Force
        New-ItemProperty -Path $fontKey -Name $f.Name -Value $dst -PropertyType String -Force | Out-Null
    }
    if (-not $test) {
        # let running apps know (new apps see the font anyway)
        Add-Type -Namespace NJ -Name Font -MemberDefinition @'
[DllImport("gdi32.dll", CharSet = CharSet.Unicode)] public static extern int AddFontResource(string f);
[DllImport("user32.dll")] public static extern System.IntPtr SendMessageTimeout(System.IntPtr h, uint m, System.IntPtr w, System.IntPtr l, uint f, uint t, out System.IntPtr r);
'@
        foreach ($f in $fonts) { [void][NJ.Font]::AddFontResource((Join-Path $fontDir $f.File)) }
        $r = [IntPtr]::Zero
        [void][NJ.Font]::SendMessageTimeout([IntPtr]0xffff, 0x001D, [IntPtr]::Zero, [IntPtr]::Zero, 2, 1000, [ref]$r)
    }
    Say '  [ok] Installed the Inter font (for this Windows user).' 'Green'
}

# 2. Themes -------------------------------------------------------------------
$variants = 'Light', 'Dark', 'Light Compact', 'Dark Compact'
$first = Get-ChildItem -LiteralPath $here -Filter 'Noorjahan Light-*.qbtheme' | Select-Object -First 1
if (-not $first -or $first.BaseName -notmatch '-(\d+(\.\d+)+)$') { throw 'The theme files are missing next to install.ps1. Unzip the whole Noorjahan-Setup.zip first.' }
$ver = $Matches[1]
function ThemeFile($v) { "Noorjahan $v-$ver.qbtheme" }

New-Item -ItemType Directory -Force $themeDir | Out-Null
foreach ($v in $variants) {
    Copy-Item -LiteralPath (Join-Path $here (ThemeFile $v)) (Join-Path $themeDir (ThemeFile $v)) -Force
}
Say "  [ok] Copied Noorjahan $ver (Light, Dark and their Compact versions) to $themeDir" 'Green'
Say ''

# any Noorjahan theme file name, old or new: "Noorjahan Dark Compact.qbtheme",
# "Noorjahan-Dark-Compact.qbtheme" (website/GitHub download), "Noorjahan Dark Compact-1.3.2.qbtheme"
$njName = '^Noorjahan[ -](Light|Dark)([ -]Compact)?(-\d+(\.\d+)+)?\.qbtheme$'
function VariantOf([string]$path) {
    if (-not $path) { return $null }
    $leaf = Split-Path -Leaf $path.Replace('/', '\')
    if ($leaf -match $njName) { if ($Matches[2]) { return "$($Matches[1]) Compact" } else { return $Matches[1] } }
    return $null
}

# 3. Switch it on, or update the one in use (only when qBittorrent is closed) --
$running = $false
if (-not $test) { $running = [bool](Get-Process qbittorrent -ErrorAction SilentlyContinue) }

function Set-IniValue([string[]]$lines, [string]$section, [string]$key, [string]$value) {
    $out = New-Object System.Collections.Generic.List[string]
    $in = $false; $done = $false; $seen = $false
    foreach ($l in $lines) {
        if ($l -match '^\s*\[(.+)\]\s*$') {
            if ($in -and -not $done) { $out.Add("$key=$value"); $done = $true }
            $in = ($Matches[1] -eq $section); if ($in) { $seen = $true }
            $out.Add($l); continue
        }
        if ($in -and $l.StartsWith("$key=")) { if (-not $done) { $out.Add("$key=$value"); $done = $true }; continue }
        $out.Add($l)
    }
    if ($in -and -not $done) { $out.Add("$key=$value"); $done = $true }
    if (-not $seen) { if ($out.Count -and $out[$out.Count - 1] -ne '') { $out.Add('') }; $out.Add("[$section]"); $out.Add("$key=$value") }
    return ,$out.ToArray()
}

function Get-IniValue([string[]]$lines, [string]$section, [string]$key) {
    $in = $false
    foreach ($l in $lines) {
        if ($l -match '^\s*\[(.+)\]\s*$') { $in = ($Matches[1] -eq $section); continue }
        if ($in -and $l.StartsWith("$key=")) { return $l.Substring($key.Length + 1) }
    }
    return $null
}

# Qt offers the windows11 style only on Windows 11 (build 22000+); Windows 10 uses windowsvista
$style = if ([Environment]::OSVersion.Version.Build -ge 22000) { 'windows11' } else { 'windowsvista' }

$inUse = $null; $inUseVariant = $null
if (Test-Path $ini) {
    $lines0 = [System.IO.File]::ReadAllLines($ini)
    if ((Get-IniValue $lines0 'Preferences' 'General\UseCustomUITheme') -eq 'true') {
        $inUse = Get-IniValue $lines0 'Preferences' 'General\CustomUIThemePath'
        $inUseVariant = VariantOf $inUse
    }
}

function Show-Manual {
    Say '    Tools > Options > Behavior: tick "Use custom UI theme", choose a file from'
    Say "    $themeDir"
    Say "    and set Style to $style."
}

if ($running) {
    Say '  qBittorrent is open, so its settings were left alone. To finish:' 'Yellow'
    if ($inUseVariant) {
        Say "    Tools > Options > Behavior: choose $(ThemeFile $inUseVariant) from"
        Say "    $themeDir"
        Say '    then restart qBittorrent.'
    } else {
        Show-Manual
        Say '    Then restart qBittorrent.'
    }
} elseif (-not (Test-Path $ini)) {
    Say '  qBittorrent has no settings file yet (open it once first). To finish:' 'Yellow'
    Show-Manual
} else {
    if ($inUseVariant) {
        Say "  You are using Noorjahan $inUseVariant."
        $q = "  [Enter] Update it to $ver   Or switch: [L] Light  [D] Dark  [LC] Light Compact  [DC] Dark Compact  [N] Leave it"
    } else {
        $q = '  Turn it on now? [L] Light  [D] Dark  [LC] Light Compact  [DC] Dark Compact  [N] No, I will do it myself'
    }
    $ans = if ($env:NJ_TEST_ANSWER) { $env:NJ_TEST_ANSWER.Trim() -replace '^enter$', '' } else { Read-Host $q }
    $pick = if ($ans -match '^\s*[lL]\s*[cC]') { 'Light Compact' }
            elseif ($ans -match '^\s*[dD]\s*[cC]') { 'Dark Compact' }
            elseif ($ans -match '^\s*[lL]') { 'Light' }
            elseif ($ans -match '^\s*[dD]') { 'Dark' }
            elseif ($inUseVariant -and $ans -match '^\s*$') { $inUseVariant }
            else { $null }
    if ($pick) {
        $bak = "$ini.before-noorjahan-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.bak'
        Copy-Item $ini $bak
        $lines = [System.IO.File]::ReadAllLines($ini)
        $path  = (Join-Path $themeDir (ThemeFile $pick)).Replace('\', '/')
        $lines = Set-IniValue $lines 'Preferences' 'General\UseCustomUITheme' 'true'
        $lines = Set-IniValue $lines 'Preferences' 'General\CustomUIThemePath' $path
        $lines = Set-IniValue $lines 'Appearance' 'Style' $style
        [System.IO.File]::WriteAllLines($ini, $lines)
        $inUse = $path
        Say "  [ok] Noorjahan $pick $ver is on. Your old settings are saved as" 'Green'
        Say "       $bak"
        Say '  Open qBittorrent to see it.'
    } else {
        Say '  Settings left alone. To switch it on later:'
        Show-Manual
    }
}

# 4. Tidy up: older Noorjahan theme files move into a subfolder, never deleted --
# (the file qBittorrent is set to use stays where it is)
$current = $variants | ForEach-Object { ThemeFile $_ }
$inUseFull = if ($inUse) { [System.IO.Path]::GetFullPath($inUse.Replace('/', '\')) } else { '' }
$old = @(Get-ChildItem -LiteralPath $themeDir -File | Where-Object {
    $_.Name -match $njName -and $current -notcontains $_.Name -and $_.FullName -ne $inUseFull })
if ($old.Count) {
    $olderDir = Join-Path $themeDir 'Older Noorjahan versions'
    New-Item -ItemType Directory -Force $olderDir | Out-Null
    $moved = 0
    foreach ($f in $old) {
        $dst = Join-Path $olderDir $f.Name
        if (Test-Path -LiteralPath $dst) { $dst = Join-Path $olderDir ($f.BaseName + ' (' + (Get-Date -Format 'yyyyMMdd-HHmmss') + ')' + $f.Extension) }
        try { Move-Item -LiteralPath $f.FullName $dst -ErrorAction Stop; $moved++ } catch { }
    }
    if ($moved) {
        Say ''
        Say "  [ok] Moved $moved older Noorjahan theme file(s) to" 'Green'
        Say "       $olderDir"
    }
}
Say ''
