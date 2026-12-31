# Apply the Vbz Tern RICE theme, plugins and settings to Tern on this machine.
#   From a clone:  powershell -ExecutionPolicy Bypass -File .\install.ps1
#   One command:   irm https://raw.githubusercontent.com/vvbzv/Vbz-Tern-RICE/main/install.ps1 | iex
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

    $temp = $null
    try {
        # Piped from the web there are no files beside the script: download the repository.
        if (-not $root -or -not (Test-Path (Join-Path $root "themes\slateline.json"))) {
            [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
            $temp = Join-Path ([IO.Path]::GetTempPath()) ("vbz-tern-rice-" + [Guid]::NewGuid().ToString("N"))
            New-Item -ItemType Directory -Path $temp | Out-Null
            $zip = Join-Path $temp "repo.zip"
            Write-Host "Downloading Vbz-Tern-RICE..."
            Invoke-WebRequest -UseBasicParsing -Uri "https://github.com/vvbzv/Vbz-Tern-RICE/archive/refs/heads/main.zip" -OutFile $zip
            Add-Type -AssemblyName System.IO.Compression.FileSystem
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
        foreach ($plugin in @("slateline", "powerline", "omp-stats")) {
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
    }
    finally {
        if ($temp) { Remove-Item $temp -Recurse -Force -ErrorAction SilentlyContinue }
    }

    if (Get-Command tern -ErrorAction SilentlyContinue) { tern plugin reload }

    Write-Host "Vbz Tern RICE installed into $config"
    Write-Host "Restart Tern to apply everything."
    Write-Host "Fonts to install: JetBrainsMono Nerd Font, and Noto Sans Thai (Regular, Medium, SemiBold, Bold)."
} $TernConfig $PSScriptRoot
