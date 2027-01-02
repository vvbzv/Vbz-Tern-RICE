# Vbz Tern RICE

My Tern 1.0.8 setup: **Slateline** chrome + **Night Owl Black** palette + **JetBrains Mono Nerd Font** (terminal, code) + **Noto Sans Thai** (chat sentences and all of the interface) + custom widget bar mods, including the `omp-stats` widget plugin.

**Quick install on Windows** (PowerShell; needs Tern and Python 3), theme, plugins, settings and fonts in one go:

```powershell
irm https://raw.githubusercontent.com/vvbzv/Vbz-Tern-RICE/main/install.ps1 | iex
```

macOS / Linux and other ways: see [Install](#install).

Based on [illustriousdevelopment/tern-themes](https://github.com/illustriousdevelopment/tern-themes) (`cb2714a`, MIT). The original theme is Slateline; this repo keeps its layout/CSS structure and changes the palette, font, chat typography, widget plugins, and Tern settings.

## What's inside

| Path | What it is |
| --- | --- |
| `themes/slateline.json` | Tern + omp theme palette — Slateline recolored to **Night Owl Black** (`#000000` editor, `#131313` chrome, `#a599e9`/`#7e57c2` accents, `#d6deeb`/`#8badc1` ink, Night Owl syntax + ANSI). |
| `plugins/slateline/` | Slateline chrome plugin (Tern plugin). Includes the Night Owl Black CSS variables, `Noto Sans Thai` chat and UI text, `JetBrainsMono NFM` code, muted thinking blocks, dimmed tool/work rows, boxed final answers, and squarish chrome. |
| `plugins/powerline/` | Powerline widgets plugin (now playing, CPU, date, clock, host) with **Windows support** in `collect.py`: the song in Spotify or YouTube Music (`now_playing.ps1`), `strftime("%-d")` replaced by `now.day`, and CPU sampling via `GetSystemTimes` (no `/proc` or macOS APIs). |
| `plugins/omp-stats/` | Custom widget plugin: reads the focused tab's omp chat file and offers 6 widgets — `omp-stats/stream` (tok/s + sparkline), `tokens`, `cost`, `cache` (ring/bar cache hit), `context`, `adhd` (shows while ADHD mode is on). |
| `plugins/files-width/` | Keeps the Files panel the same width in every tab (Tern keeps one per tab): drag it in one tab and the others follow when you open them. |
| `plugins/recent-tabs/` | Recent tabs plugin 1.2.0 (upstream `b24deda`): the tab you work in for 2 seconds moves to the top of its session, below pinned tabs. **Needs you** (added here): a tab whose agent waits for your answer turns orange and moves right below the pinned tabs, longest wait first, until you answer; the tab you are in turns orange but does not move. **Pin or unpin tab**: `Ctrl+Alt+P` (`⌥⌘T` on macOS) or the command palette. Patched here because upstream's shortcut becomes `Win+Alt+T` on Windows, which the Game Bar uses. To turn it off: `tern plugin remove recent-tabs`. |
| `plugins/agent-deck/` | The other sidebar choice: [Agent Deck](https://github.com/matteoantoci/tern-agent-deck) 0.1.0 (`7c6c93b`, MIT) with Windows and Linux support added and the theme's fonts and colors. See [Choose your sidebar](#choose-your-sidebar). |
| `settings/settings.json` | My Tern `settings.json` snapshot: `theme_dark: slateline`, 12px JetBrainsMono NFM terminal, 11px UI, tabs along the top, Reader chat style (the theme's chat fonts and boxes only apply to it), widget bar order (Tern defaults + `omp-stats/*` + `powerline/*`). |
| `fonts/NotoSansThai/` | Noto Sans Thai, the chat sentence font (SIL Open Font License, see `OFL.txt` there). |
| `install.ps1` / `install.sh` | Copy the theme and plugins into Tern's config folder and merge the settings preset, keeping a backup. Both also install the fonts. |

### Visual / behavior mods applied

- **Palette**: Night Owl Black (from [thedavej/night-owl-black](https://github.com/thedavej/night-owl-black)).
- **UI font**: everything outside the panes (tabs, sidebar, Files panel, widget bar, Settings, command palette, menus, pop-ups) uses `Noto Sans Thai`. Set `--sl-ui-face` to `var(--sl-face)` in `slateline.css` for JetBrains Mono instead.
- **Code + terminal font**: `JetBrainsMono NFM` (Nerd Font Mono), also for tool rows and the input box. `slateline.css` `--sl-face` puts it first; falls back to Berkeley Mono / system monospace if absent.
- **Thinking blocks**: heavily muted near the black background so reasoning recedes behind the final answer — body `#1f242b`, header `#252b33` at 70% opacity; brighten on hover (`#546373` body, `#5f7e97` header).
- **Tool-call / work rows**: `.sf-tool.sf-work > .sf-tool-head` and `.sf-work .sf-row` at `opacity: 0.58`, full opacity on hover or when expanded.
- **Chat boxes** (exact Night Owl Black colors): final answers in `#011627` with a `#5f7e97` border, your messages in `#131313` with a `#3b3b3b` border. The answer box appears once the turn finishes; mid-turn messages stay unboxed.
- **Chat sentence font**: `Noto Sans Thai`, falling back to `Segoe UI`; code and terminal stay in JetBrains Mono. Change it with `--sl-read-face`, `--sl-read-ws` and `--sl-read-ls` in `slateline.css`, where the presets (including the previous JetBrains Mono look) are listed. Sentences use Medium 500 (`--sl-read-weight`), bold and headings SemiBold 600. `--sl-read-scale: 1.026` scales it to the same drawn letter height as JetBrains Mono.
- **Widget bar**: Tern defaults + Tern's own `gpu` and `memory` (RAM) + `omp-stats/{adhd,context,stream,tokens,cost,cache}` + `powerline/{music,cpu,date,clock,host}` (order as in `settings/settings.json`).

## Choose your sidebar

The installer asks which one to use and keeps your choice on later updates. Run it again to switch.

| | `recent-tabs` (default) | `agent-deck` |
| --- | --- | --- |
| Where | Tern's own tab list | An extra panel on the right of every tab; the tab list stays as Tern has it |
| Lists | Every tab | AI agents and their subagents, by project |
| Order | Pinned, needs you, most recently used | Needs you, working, idle |
| Extras | None | Cost and quota, recent omp chats to resume, tabs named after their agent |
| Shortcut | `Ctrl+Alt+P` pins a tab | `Ctrl+Alt+A` shows or hides the panel |

To skip the question, name the sidebar first:

```powershell
$env:VBZ_SIDEBAR = "agent-deck"; irm https://raw.githubusercontent.com/vvbzv/Vbz-Tern-RICE/main/install.ps1 | iex
```

```sh
curl -fsSL https://raw.githubusercontent.com/vvbzv/Vbz-Tern-RICE/main/install.sh | VBZ_SIDEBAR=agent-deck bash
```

Changes to Agent Deck here: its readers are one Python 3 script, `lib/readers.py`, in place of macOS shell tools, so they run on Windows and Linux too; paths with drive letters work, and the shortcut is `Ctrl+Alt+A` off macOS. The panel keeps a fixed width; upstream's is a share of the tab, so it changes with the Files panel. With tabs along the top, a robot button before the Files button shows or hides the panel; with side tabs the button is in the widget bar. The AI summaries of long replies are removed, so it sends no chat text to a model. Recent lists only chats in `~/.omp/agent/sessions`, not ones started with `--session-dir`.

## Requirements on a new machine

1. **Tern 1.0.8+** (`tern` on PATH).
2. **Python 3.8+** on PATH as `python3` (the `powerline` plugin runs `collect.py`; `install.sh` also uses `python3` to merge settings). On Windows, make sure `python3` resolves to a real interpreter (not the Microsoft Store alias). On macOS, `xcode-select --install` provides it.
3. **JetBrainsMono Nerd Font** (the installers install it) — family `JetBrainsMono NFM` / `JetBrainsMono Nerd Font`.
   Get it from [Nerd Fonts releases](https://github.com/ryanoasis/nerd-fonts/releases) (`JetBrainsMono.zip`), then install the TTF files. Without it, `slateline.css` falls back to Berkeley Mono or system monospace.
4. **Noto Sans Thai** in Regular, Medium, SemiBold and Bold (the installers install it). Without it, chat sentences use Segoe UI or the system sans-serif.
5. `omp` (optional, for the `omp-stats` widgets): the plugin reads the chat file of the omp running in the focused tab, wherever it is saved. In tabs without omp the omp-stats widgets stay hidden.

## Install

### One command (everything)

Installs the theme, plugins, settings and fonts. Used daily on Windows and tested on macOS (Apple silicon); the Linux part has not been run on a real machine yet. It asks which [sidebar](#choose-your-sidebar) you want. Run it again to update.

**Quit Tern first** (`⌘Q` on macOS) and use another terminal app: an open Tern window can save its old settings over the new ones. On macOS the installer stops if Tern is open.

Windows (PowerShell):

```powershell
irm https://raw.githubusercontent.com/vvbzv/Vbz-Tern-RICE/main/install.ps1 | iex
```

macOS / Linux:

```sh
curl -fsSL https://raw.githubusercontent.com/vvbzv/Vbz-Tern-RICE/main/install.sh | bash
```

Then open Tern. The preset replaces matching keys in your `settings.json` and keeps the others; the previous file is saved beside it as `settings.json.<date>.bak`. Missing fonts are installed for the current user only, without administrator rights: Noto Sans Thai from this repo and JetBrainsMono Nerd Font v3.5.1 from the official release (about 7 MB, checksum verified). To install into another Tern config dir, set the `TERN_CONFIG_DIR` environment variable first.

### Plugins only

Leaves your colors and settings alone. Add `--force` to update an installed copy.

```sh
tern plugin install github.com/vvbzv/Vbz-Tern-RICE/plugins/slateline
tern plugin install github.com/vvbzv/Vbz-Tern-RICE/plugins/powerline
tern plugin install github.com/vvbzv/Vbz-Tern-RICE/plugins/omp-stats
tern plugin install github.com/vvbzv/Vbz-Tern-RICE/plugins/files-width
# one sidebar:
tern plugin install github.com/vvbzv/Vbz-Tern-RICE/plugins/recent-tabs
tern plugin install github.com/vvbzv/Vbz-Tern-RICE/plugins/agent-deck
```

### From a clone

```sh
git clone https://github.com/vvbzv/Vbz-Tern-RICE
cd Vbz-Tern-RICE
powershell -ExecutionPolicy Bypass -File .\install.ps1   # Windows
./install.sh                                             # macOS / Linux
```

### Manual install

| Copy from repo | To Tern config dir |
| --- | --- |
| `themes/slateline.json` | `themes/slateline.json` (and optionally `~/.omp/agent/themes/slateline.json` for omp outside Tern) |
| `plugins/slateline/*` | `plugins/slateline/*` |
| `plugins/powerline/*` | `plugins/powerline/*` |
| `plugins/omp-stats/*` | `plugins/omp-stats/*` |
| `plugins/files-width/*` | `plugins/files-width/*` |
| `plugins/recent-tabs/*` or `plugins/agent-deck/*` | the same folder under `plugins/` |
| `settings/settings.json` keys | merge into `settings.json` |

Then install the fonts: the files in `fonts/NotoSansThai/`, and JetBrainsMono Nerd Font (see [Requirements](#requirements-on-a-new-machine)).

Tern config dir: `%APPDATA%\Tern` (Windows), `~/Library/Application Support/Tern` (macOS), `~/.config/tern` or `$XDG_CONFIG_HOME/tern` (Linux).

## Widget notes

- `omp-stats` runs its `host.luau` on the session daemon and reads the chat file Tern reports for the focused tab, so custom `--session-dir` folders work too. Stats are from completed replies (tok/s, tokens, cost, cache hit, context) and show `—` until the first one. Each tab's last stats are remembered, so switching back shows them at once. While omp shows a subagent, the numbers are that subagent's, and the hover card names it. On the main agent the cost reads `$main +$subagents`, with all of its subagents together; on a subagent it is that subagent's own.
- `omp-stats/adhd` shows `● ADHD ON` while the [i-have-adhd](https://github.com/ayghri/i-have-adhd) extension is on in the chat on screen, and stays hidden otherwise. To drop the extension's own badge from omp's message box, put `{ "hideStatus": true }` in `~/.omp/agent/i-have-adhd.json`.
- `powerline/music` shows the playing song, with play/pause and skip when you hover. On Windows: the Spotify and YouTube Music apps, read from Windows' own list of playing media (no login; other apps and browser tabs are ignored). On macOS: the Spotify app, with its volume; macOS asks once to let Tern control Spotify. On Linux it renders nothing and takes no space — remove it with **Edit widgets…** if you prefer.
- `powerline/kube` is intentionally omitted (requires `kubectl`).
- `powerline` Windows adaptation: `collect.py` patched for Windows date formatting and CPU sampling.
- Place/reorder widgets via palette › **Edit widgets…**; the preset bar order is whatever `settings/settings.json` holds.

## Credits / license

- [illustriousdevelopment/tern-themes](https://github.com/illustriousdevelopment/tern-themes) — Slateline chrome, palette format, powerline widgets, recent-tabs (MIT, see `LICENSE`).
- [matteoantoci/tern-agent-deck](https://github.com/matteoantoci/tern-agent-deck) — Agent Deck (MIT, © 2026 Matteo Antoci, see `plugins/agent-deck/LICENSE`).
- [thedavej/night-owl-black](https://github.com/thedavej/night-owl-black) — Night Owl Black colors.
- [ryanoasis/nerd-fonts](https://github.com/ryanoasis/nerd-fonts) — JetBrainsMono Nerd Font.
- [notofonts/thai](https://github.com/notofonts/thai) — Noto Sans Thai (SIL Open Font License 1.1, see `fonts/NotoSansThai/OFL.txt`).
- `omp-stats` plugin — local addition.

MIT licensed, see `LICENSE`; the bundled Noto Sans Thai fonts are under the SIL Open Font License instead.
