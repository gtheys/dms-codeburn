## Why

CodeBurn ships a GNOME Shell extension that shows AI coding assistant token usage and costs in the top panel. Users running DankMaterialShell (DMS) on Quickshell cannot use it — DMS has its own plugin system (QML + bash adapters) and GNOME extensions do not run there. A DMS plugin gives CodeBurn users the same "pill + popup dashboard" experience natively in DankBar.

## What Changes

- New DMS bar-widget plugin `codeburn` living in `~/.config/DankMaterialShell/plugins/codeburn`, replicating the GNOME menubar extension's UX as closely as DMS allows:
  - DankBar pill: flame icon + cost label (hidden in compact mode)
  - Popup dashboard: brand header, provider agent tabs, hero (period label, amount, calls/sessions/savings), period tabs (Today/7 Days/30 Days/Month/6 Months), insight pills (Activity/Trend/Forecast/Pulse/Stats), 19-day token bar chart with hover details, insight content views, budget warning, optimize-findings button, footer (currency picker, Refresh, Full Report, settings), updated timestamp
  - Settings panel porting every GNOME pref: refresh interval, default period, compact mode, show exact costs, budget threshold, budget alerts, CLI path, disabled-provider toggles, force dark mode (mapped to DMS theming where applicable)
  - FX conversion via frankfurter.app with in-session cache, matching GNOME behavior
  - Currency persisted through `codeburn currency <code>` and read back from `~/.config/codeburn/config.json`, same as the extension
- Single data source: `codeburn status --format menubar-json --period <p> [--provider <id>] --no-optimize`, invoked from a bash adapter script (mirrors `dataClient.js`: 15s timeout, augmented PATH for npm-global/volta/bun/cargo/asdf/fnm/pnpm shims)
- Reuses existing assets: `codeburn-symbolic.svg` icon and the `menubar-json` payload contract — zero CLI changes

## Capabilities

### New Capabilities

- `dankbar-pill`: Bar pill showing current-period cost and icon, compact mode, error indicator, click-to-open popup
- `dashboard-popup`: Popup dashboard replicating the GNOME popup — agent tabs, hero, period tabs, insight pills and views, token chart, budget warning, findings, footer actions, loading skeleton
- `codeburn-data-adapter`: Bash adapter that shells out to the `codeburn` CLI with augmented PATH, timeout, and structured error output for the widget
- `plugin-settings`: DMS settings panel covering all GNOME extension settings (refresh interval, default period, compact mode, exact costs, budget, CLI path, disabled providers)

### Modified Capabilities

(none — new plugin, no existing specs)

## Impact

- **New code only**: this repo (`dms-codeburn`) is the plugin; no changes to the CodeBurn CLI, GNOME extension, or any other project
- **Runtime dependency**: `codeburn` CLI installed and on PATH (or custom path setting); network access to frankfurter.app for FX (optional, degrades to USD rate 1)
- **Platform**: DankMaterialShell ≥ 1.2.0 on Quickshell; `bash`, `jq`, `curl`
- **Reference material** (read-only): `/home/geert/Code/personal/codeburn/gnome` (source of truth for UX/payload), `/home/geert/Code/personal/AiOverviewControl` (DMS plugin conventions)
