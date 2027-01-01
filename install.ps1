# Apply the Vbz Tern RICE theme, plugins and settings to Tern on this machine.
#   From a clone:  powershell -ExecutionPolicy Bypass -File .\install.ps1
#   One command:   irm https://raw.githubusercontent.com/vvbzv/Vbz-Tern-RICE/main/install.ps1 | iex
# It asks which sidebar to use; set $env:VBZ_SIDEBAR to recent-tabs or agent-deck to skip the question.
param(
    [string]$TernConfig
)

# Runs in a child scope so `irm | iex` leaves the caller's session untouched.
& {
    param([string]$config, [string]$root)

    $ErrorActionPreference = "Stop"
    $ProgressPreference = "SilentlyContinue"

    if (-not $config) { $config = $env:TERN_CONFIG_DIR }
    if (-not $config) { $config = Join-Path $env:APPDATA "Tern" }

    # One sidebar plugin is installed and the other removed. The default is the one installed now.
    $sidebars = @("recent-tabs", "agent-deck")
    $sidebar = $env:VBZ_SIDEBAR
    if (-not $sidebar) {
        $sidebar = $sidebars[0]
        if ((Test-Path (Join-Path $config "plugins\agent-deck")) -and -not (Test-Path (Join-Path $config "plugins\recent-tabs"))) {
            $sidebar = $sidebars[1]
        }
        if (-not [Console]::IsInputRedirected) {
            Write-Host "Which sidebar do you want?"
            Write-Host "  1. recent-tabs  Tern's own tab list: pinned tabs, tabs that need you, then recent ones"
            Write-Host "  2. agent-deck   An extra panel on the right that lists your AI agents by project"
            do { $answer = (Read-Host "1 or 2 (Enter keeps $sidebar)").Trim() } until ($answer -in "", "1", "2")
            if ($answer) { $sidebar = $sidebars[[int]$answer - 1] }
        }
    }
    if ($sidebar -notin $sidebars) { throw "VBZ_SIDEBAR must be recent-tabs or agent-deck, not '$sidebar'" }

    # Fonts go in for the current user only, so no administrator rights are needed.
    $fontDir = Join-Path $env:LOCALAPPDATA "Microsoft\Windows\Fonts"
    $fontKey = "HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Fonts"
    $fontKeys = @($fontKey, "HKLM:\Software\Microsoft\Windows NT\CurrentVersion\Fonts")

    # Fonts of a "registry name -> file name" table that are not installed for the user or machine.
    function Get-MissingFonts($fonts) {
        $missing = [ordered]@{}
        foreach ($name in $fonts.Keys) {
            $found = $false
            foreach ($key in $fontKeys) {
                $file = (Get-ItemProperty -Path $key -ErrorAction SilentlyContinue)."$name (TrueType)"
                if ($file) {
                    if (-not [IO.Path]::IsPathRooted($file)) { $file = Join-Path $env:SystemRoot "Fonts\$file" }
                    if (Test-Path $file) { $found = $true }
                }
            }
            if (-not $found) { $missing[$name] = $fonts[$name] }
        }
        return $missing
    }

    function Install-Fonts($fonts, [string]$from) {
        New-Item -ItemType Directory -Force -Path $fontDir | Out-Null
        if (-not (Test-Path $fontKey)) { New-Item -Path $fontKey -Force | Out-Null }
        if (-not ("VbzRice.Native" -as [type])) {
            Add-Type -Namespace VbzRice -Name Native -MemberDefinition @'
[DllImport("gdi32.dll", CharSet = CharSet.Unicode)] public static extern int AddFontResourceW(string file);
[DllImport("user32.dll")] public static extern IntPtr SendMessageTimeoutW(IntPtr hwnd, uint msg, IntPtr w, IntPtr l, uint flags, uint timeout, out IntPtr result);
'@
        }
        foreach ($name in $fonts.Keys) {
            $file = Join-Path $fontDir $fonts[$name]
            Copy-Item (Join-Path $from $fonts[$name]) $file -Force
            New-ItemProperty -Path $fontKey -Name "$name (TrueType)" -Value $file -PropertyType String -Force | Out-Null
            [void][VbzRice.Native]::AddFontResourceW($file)
        }
        # WM_FONTCHANGE to every window, skipping hung ones.
        $result = [IntPtr]::Zero
        [void][VbzRice.Native]::SendMessageTimeoutW([IntPtr]0xffff, 0x1D, [IntPtr]::Zero, [IntPtr]::Zero, 2, 1000, [ref]$result)
    }

    # Downloads a pinned Nerd Fonts release file and checks it against its published SHA-256.
    function Get-NerdFontArchive([string]$name, [string]$sha256) {
        $file = Join-Path $temp $name
        Invoke-WebRequest -UseBasicParsing -Uri "https://github.com/ryanoasis/nerd-fonts/releases/download/v3.5.1/$name" -OutFile $file
        # .NET rather than Get-FileHash, which Windows PowerShell cannot load when started from PowerShell 7.
        $stream = [IO.File]::OpenRead($file)
        try { $hash = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($stream)) -replace "-" }
        finally { $stream.Dispose() }
        if ($hash -ne $sha256) { throw "$name does not match its checksum" }
        return $file
    }

    $temp = Join-Path ([IO.Path]::GetTempPath()) ("vbz-tern-rice-" + [Guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $temp | Out-Null
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    try {
        # Piped from the web there are no files beside the script: download the repository.
        if (-not $root -or -not (Test-Path (Join-Path $root "themes\slateline.json"))) {
            $zip = Join-Path $temp "repo.zip"
            Write-Host "Downloading Vbz-Tern-RICE..."
            Invoke-WebRequest -UseBasicParsing -Uri "https://github.com/vvbzv/Vbz-Tern-RICE/archive/refs/heads/main.zip" -OutFile $zip
            [IO.Compression.ZipFile]::ExtractToDirectory($zip, $temp)
            $root = Join-Path $temp "Vbz-Tern-RICE-main"
        }

        # Merge the settings preset over any existing settings.json. Parsed before anything is
        # copied, so an unreadable file stops the install with nothing changed.
        $settingsPath = Join-Path $config "settings.json"
        $merged = [ordered]@{}
        foreach ($file in @($settingsPath, (Join-Path $root "settings\settings.json"))) {
            if (Test-Path $file) {
                $json = Get-Content -Raw -Encoding UTF8 $file | ConvertFrom-Json
                foreach ($prop in $json.PSObject.Properties) { $merged[$prop.Name] = $prop.Value }
            }
        }

        New-Item -ItemType Directory -Force -Path (Join-Path $config "themes") | Out-Null
        Copy-Item (Join-Path $root "themes\slateline.json") (Join-Path $config "themes\slateline.json") -Force
        foreach ($plugin in $sidebars -ne $sidebar) {
            $other = Join-Path $config "plugins\$plugin"
            if (Test-Path $other) { Remove-Item $other -Recurse -Force }
        }
        foreach ($plugin in @("slateline", "powerline", "omp-stats", "files-width", $sidebar)) {
            $dst = Join-Path $config "plugins\$plugin"
            New-Item -ItemType Directory -Force -Path $dst | Out-Null
            Copy-Item (Join-Path $root "plugins\$plugin\*") $dst -Recurse -Force
        }

        # omp reads its own themes folder when running outside Tern.
        $ompDir = Join-Path $HOME ".omp\agent"
        if (Test-Path $ompDir) {
            $ompThemes = Join-Path $ompDir "themes"
            New-Item -ItemType Directory -Force -Path $ompThemes | Out-Null
            Copy-Item (Join-Path $root "themes\slateline.json") (Join-Path $ompThemes "slateline.json") -Force
        }

        if (Test-Path $settingsPath) {
            $backup = "$settingsPath.$(Get-Date -Format yyyyMMdd-HHmmss).bak"
            Copy-Item $settingsPath $backup
            Write-Host "Previous settings saved to $backup"
        }
        # WriteAllText writes UTF-8 without a BOM; Windows PowerShell's Set-Content adds one.
        [IO.File]::WriteAllText($settingsPath, ($merged | ConvertTo-Json -Depth 20) + "`n")

        # Fonts come last: the setup works without them, so a failure here is only a warning.
        try {
            $noto = Get-MissingFonts ([ordered]@{
                "Noto Sans Thai"          = "NotoSansThai-Regular.ttf"
                "Noto Sans Thai Medium"   = "NotoSansThai-Medium.ttf"
                "Noto Sans Thai SemiBold" = "NotoSansThai-SemiBold.ttf"
                "Noto Sans Thai Bold"     = "NotoSansThai-Bold.ttf"
            })
            if ($noto.Count) {
                Install-Fonts $noto (Join-Path $root "fonts\NotoSansThai")
                Write-Host "Installed Noto Sans Thai ($($noto.Count) files)"
            }

            # NFM is the terminal and chrome font, NF the interface font.
            $jetbrains = [ordered]@{}
            foreach ($family in @(@("NFM", "NerdFontMono"), @("NF", "NerdFont"))) {
                foreach ($style in @("Regular", "Italic", "SemiBold", "SemiBold Italic", "Bold", "Bold Italic")) {
                    $jetbrains["JetBrainsMono $($family[0]) $style"] = "JetBrainsMono$($family[1])-$($style -replace ' ').ttf"
                }
            }
            $jetbrains = Get-MissingFonts $jetbrains
            if ($jetbrains.Count) {
                Write-Host "Downloading JetBrainsMono Nerd Font..."
                $fontTemp = Join-Path $temp "jetbrains"
                New-Item -ItemType Directory -Path $fontTemp | Out-Null
                $files = @($jetbrains.Values)
                $tar = Join-Path $env:SystemRoot "System32\tar.exe"
                if (Test-Path $tar) {
                    $archive = Get-NerdFontArchive "JetBrainsMono.tar.xz" "04d5e8f903693f9dd13e16f867e994834e681eb3c72c0d337a770dcda09010cf"
                    & $tar -xf $archive -C $fontTemp $files
                }
                # Older Windows has no tar, or one without xz: use the much larger zip.
                if (@($files | Where-Object { -not (Test-Path (Join-Path $fontTemp $_)) }).Count) {
                    Write-Host "Using the zip download instead (134 MB)..."
                    $archive = Get-NerdFontArchive "JetBrainsMono.zip" "fab782a66f7d3019da64f6572db9fc5d3a4bcb19f9fa13e2d8a62e3693d6396e"
                    $fontTemp = Join-Path $temp "jetbrains-zip"
                    [IO.Compression.ZipFile]::ExtractToDirectory($archive, $fontTemp)
                }
                Install-Fonts $jetbrains $fontTemp
                Write-Host "Installed JetBrainsMono Nerd Font ($($jetbrains.Count) files)"
            }
            if (-not $noto.Count -and -not $jetbrains.Count) { Write-Host "Fonts already installed" }
        }
        catch {
            Write-Warning "Fonts were not fully installed: $($_.Exception.Message). Run this again, or install them by hand (see the README)."
        }
    }
    finally {
        Remove-Item $temp -Recurse -Force -ErrorAction SilentlyContinue
    }

    if (Get-Command tern -ErrorAction SilentlyContinue) { tern plugin reload }

    Write-Host "Vbz Tern RICE installed into $config (sidebar: $sidebar)"
    Write-Host "Restart Tern to apply everything."
} $TernConfig $PSScriptRoot
