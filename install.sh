#!/usr/bin/env bash
# Apply the Vbz Tern RICE theme, plugins and settings to Tern on this machine.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ -n "${TERN_CONFIG_DIR:-}" ]]; then
    config="$TERN_CONFIG_DIR"
elif [[ "$(uname)" == MINGW* || "$(uname)" == MSYS* || "$(uname)" == CYGWIN* ]]; then
    config="${APPDATA:-$HOME/AppData/Roaming}/Tern"
elif [[ "$(uname)" == Darwin ]]; then
    config="$HOME/Library/Application Support/Tern"
else
    config="${XDG_CONFIG_HOME:-$HOME/.config}/tern"
fi

mkdir -p "$config/themes" "$config/plugins/slateline" "$config/plugins/powerline" "$config/plugins/omp-stats"

cp "$here/themes/slateline.json" "$config/themes/slateline.json"
cp -R "$here/plugins/slateline/." "$config/plugins/slateline/"
cp -R "$here/plugins/powerline/." "$config/plugins/powerline/"
cp -R "$here/plugins/omp-stats/." "$config/plugins/omp-stats/"

# omp reads its own themes folder when running outside Tern.
if [[ -d "$HOME/.omp/agent" ]]; then
    mkdir -p "$HOME/.omp/agent/themes"
    cp "$here/themes/slateline.json" "$HOME/.omp/agent/themes/slateline.json"
fi

command -v python3 >/dev/null || { echo "python3 is needed to merge settings.json" >&2; exit 1; }

python3 - "$here/settings/settings.json" "$config/settings.json" <<'PY'
import json, os, sys

preset_path, settings_path = sys.argv[1:]

settings = {}
if os.path.exists(settings_path):
    with open(settings_path) as f:
        settings = json.load(f)

with open(preset_path) as f:
    preset = json.load(f)

settings.update(preset)

os.makedirs(os.path.dirname(settings_path), exist_ok=True)
with open(settings_path, "w") as f:
    json.dump(settings, f, indent=2)
    f.write("\n")
PY

if command -v tern >/dev/null; then
    tern plugin reload || true
fi

echo "Vbz Tern RICE installed into $config"
echo 'Run "Reload settings" and "Reload plugins" from Tern'\''s command palette (or restart Tern).'
echo 'Font required: JetBrainsMono NFM (JetBrainsMono Nerd Font Mono).'
