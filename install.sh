#!/usr/bin/env bash
# Apply the Vbz Tern RICE theme, plugins and settings to Tern on this machine.
#   From a clone:  ./install.sh
#   One command:   curl -fsSL https://raw.githubusercontent.com/vvbzv/Vbz-Tern-RICE/main/install.sh | bash
# It asks which sidebar to use; set VBZ_SIDEBAR to recent-tabs or agent-deck to skip the question.
set -euo pipefail

temp=""
cleanup() { if [[ -n "$temp" ]]; then rm -rf "$temp"; fi; }
trap cleanup EXIT

# A function, so bash has read the whole script before running it when piped from curl.
main() {
    local here="" config plugin sidebar other answer
    command -v python3 >/dev/null || { echo "python3 is needed to merge settings.json" >&2; exit 1; }

    if [[ -n "${BASH_SOURCE[0]:-}" ]]; then
        here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    fi
    # Piped from the web there are no files beside the script: download the repository.
    if [[ -z "$here" || ! -f "$here/themes/slateline.json" ]]; then
        temp="$(mktemp -d)"
        echo "Downloading Vbz-Tern-RICE..."
        curl -fsSL "https://github.com/vvbzv/Vbz-Tern-RICE/archive/refs/heads/main.tar.gz" -o "$temp/repo.tar.gz"
        (cd "$temp" && tar -xzf repo.tar.gz)
        here="$temp/Vbz-Tern-RICE-main"
    fi

    if [[ -n "${TERN_CONFIG_DIR:-}" ]]; then
        config="$TERN_CONFIG_DIR"
    elif [[ "$(uname)" == MINGW* || "$(uname)" == MSYS* || "$(uname)" == CYGWIN* ]]; then
        config="${APPDATA:-$HOME/AppData/Roaming}/Tern"
    elif [[ "$(uname)" == Darwin ]]; then
        config="$HOME/Library/Application Support/Tern"
    else
        config="${XDG_CONFIG_HOME:-$HOME/.config}/tern"
    fi

    # One sidebar plugin is installed and the other removed. The default is the one installed now.
    sidebar="${VBZ_SIDEBAR:-}"
    if [[ -z "$sidebar" ]]; then
        sidebar=recent-tabs
        if [[ -d "$config/plugins/agent-deck" && ! -d "$config/plugins/recent-tabs" ]]; then
            sidebar=agent-deck
        fi
        # Piped from curl, standard input is this script: ask on the terminal itself.
        if [[ -t 1 ]] && { : </dev/tty; } 2>/dev/null; then
            echo "Which sidebar do you want?"
            echo "  1. recent-tabs  Tern's own tab list: pinned tabs, tabs that need you, then recent ones"
            echo "  2. agent-deck   An extra panel on the right that lists your AI agents by project"
            read -r -p "1 or 2 (Enter keeps $sidebar): " answer </dev/tty || answer=""
            case "$answer" in
                1) sidebar=recent-tabs ;;
                2) sidebar=agent-deck ;;
            esac
        fi
    fi
    case "$sidebar" in
        recent-tabs) other=agent-deck ;;
        agent-deck) other=recent-tabs ;;
        *) echo "VBZ_SIDEBAR must be recent-tabs or agent-deck, not '$sidebar'" >&2; exit 1 ;;
    esac

    # Merge the settings preset over any existing settings.json, keeping a backup. Runs first, so
    # an unreadable file stops the install with nothing changed.
    python3 - "$here/settings/settings.json" "$config/settings.json" <<'PY'
import json, os, shutil, sys, time

preset_path, settings_path = sys.argv[1:]

settings = {}
if os.path.exists(settings_path):
    with open(settings_path, encoding="utf-8-sig") as f:
        settings = json.load(f)
with open(preset_path, encoding="utf-8-sig") as f:
    settings.update(json.load(f))

os.makedirs(os.path.dirname(settings_path), exist_ok=True)
if os.path.exists(settings_path):
    backup = settings_path + time.strftime(".%Y%m%d-%H%M%S.bak")
    shutil.copyfile(settings_path, backup)
    print("Previous settings saved to " + backup)
with open(settings_path, "w", encoding="utf-8") as f:
    json.dump(settings, f, indent=2, ensure_ascii=False)
    f.write("\n")
PY

    mkdir -p "$config/themes"
    cp "$here/themes/slateline.json" "$config/themes/slateline.json"
    rm -rf "$config/plugins/$other"
    for plugin in slateline powerline omp-stats files-width "$sidebar"; do
        mkdir -p "$config/plugins/$plugin"
        cp -R "$here/plugins/$plugin/." "$config/plugins/$plugin/"
    done

    # omp reads its own themes folder when running outside Tern.
    if [[ -d "$HOME/.omp/agent" ]]; then
        mkdir -p "$HOME/.omp/agent/themes"
        cp "$here/themes/slateline.json" "$HOME/.omp/agent/themes/slateline.json"
    fi

    if command -v tern >/dev/null; then
        tern plugin reload </dev/null || true
    fi

    echo "Vbz Tern RICE installed into $config (sidebar: $sidebar)"
    echo "Restart Tern to apply everything."
    echo "Fonts to install by hand: JetBrainsMono Nerd Font, and Noto Sans Thai (fonts/NotoSansThai in the repo)."
}

main "$@"
