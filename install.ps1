param(
    [string]$TernConfig = (Join-Path $env:APPDATA "Tern")
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$config = $TernConfig

New-Item -ItemType Directory -Force -Path (Join-Path $config "themes") | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $config "plugins") | Out-Null

Copy-Item (Join-Path $root "themes\slateline.json") (Join-Path $config "themes\slateline.json") -Force

foreach ($plugin in @("slateline", "powerline", "omp-stats")) {
    $src = Join-Path $root "plugins\$plugin"
    $dst = Join-Path $config "plugins\$plugin"
    New-Item -ItemType Directory -Force -Path $dst | Out-Null
    Copy-Item (Join-Path $src "*") $dst -Recurse -Force
}

# omp reads its own themes folder when running outside Tern.
$ompDir = Join-Path $HOME ".omp\agent"
if (Test-Path $ompDir) {
    $ompThemes = Join-Path $ompDir "themes"
    New-Item -ItemType Directory -Force -Path $ompThemes | Out-Null
    Copy-Item (Join-Path $root "themes\slateline.json") (Join-Path $ompThemes "slateline.json") -Force
}

# Merge the settings preset over any existing Tern settings.json.
$settingsPath = Join-Path $config "settings.json"
$merged = @{}
if (Test-Path $settingsPath) {
    $existing = Get-Content -Raw $settingsPath | ConvertFrom-Json
    foreach ($prop in $existing.PSObject.Properties) {
        $merged[$prop.Name] = $prop.Value
    }
}
$preset = Get-Content -Raw (Join-Path $root "settings\settings.json") | ConvertFrom-Json
foreach ($prop in $preset.PSObject.Properties) {
    $merged[$prop.Name] = $prop.Value
}
$merged | ConvertTo-Json -Depth 10 | Set-Content -Encoding UTF8 $settingsPath

if (Get-Command tern -ErrorAction SilentlyContinue) {
    tern plugin reload
}

Write-Host "Vbz Tern RICE installed into $config"
Write-Host 'Run "Reload settings" and "Reload plugins" from Tern''s command palette (or restart Tern).'
Write-Host 'Font required: JetBrainsMono NFM (JetBrainsMono Nerd Font Mono).'
