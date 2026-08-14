# Tasks

## 1. Scaffold

- [x] 1.1 Create `plugin.json` (id `codeburn`, type `bar`, `dankbar-widget` capability, component/settings paths, icon, `requires_dms >=1.2.0`, settings permissions) and copy `icons/codeburn-symbolic.svg` from the GNOME extension
- [x] 1.2 Create `qmldir` and verify the plugin loads in DMS (visible in plugin list)
- [x] 1.3 Create `README.md` with requirements, install steps (`~/.config/DankMaterialShell/plugins/codeburn`, `chmod +x providers/*`, `dms restart`), and settings table

## 2. Data adapter (bash)

- [x] 2.1 Write `providers/get-codeburn-usage`: argv build with safe-arg regex on custom path, augmented PATH (9 entries from design D2), 15s timeout, raw JSON passthrough on success
- [x] 2.2 Add structured error kinds (`not-found`, `timeout`, `exit`+stderr, `empty`, `invalid-json`) as JSON on stdout with exit 0; verify each kind by simulating failures
- [x] 2.3 Write `providers/get-codeburn-providers`: filesystem detection of the 7 PROVIDER_PATHS (incl. XDG opencode), JSON array output
- [x] 2.4 Write `providers/run-in-terminal` helper: `xdg-terminal-exec` → `kgx gnome-terminal alacritty kitty foot wezterm xterm` fallback, `$TERMINAL` override, keep `read -n 1` pause pattern
- [x] 2.5 Self-check: `get-codeburn-usage today all | jq .` returns payload with `current` and `history`; `bash -n` + `shellcheck` clean

## 3. Widget core (state + fetch)

- [x] 3.1 Port constants and format helpers to `CodeBurnWidget.qml`: PERIODS, INSIGHTS, PROVIDERS, CURRENCIES, `formatCost`, `formatTokensCompact`, `formatTime`
- [x] 3.2 Wire `Process` fetch through the adapter with `StdioCollector`, 5-min TTL cache map, in-flight key set, refresh-generation guard, and interval `Timer` from settings
- [x] 3.3 Load currency from `~/.config/codeburn/config.json`, persist via `codeburn currency <code>` one-shot process, FX fetch via `XMLHttpRequest` with session cache and rate-1 fallback

## 4. Pill

- [x] 4.1 Render flame icon + cost label in DankBar pill, `...` placeholder, `!` error state, compact-mode binding, click opens popup

## 5. Popup dashboard

- [x] 5.1 Popup shell: fixed brand header, scrollable content column, footer bar, updated-timestamp line
- [x] 5.2 Agent tabs from detected providers (badge when single, horizontal scroll when >5, disabled-provider filtering) with active highlight and refetch on switch
- [x] 5.3 Hero block: status dot, period label, big amount, meta line (calls / sessions / saved)
- [x] 5.4 Period tabs (5) with active highlight and refetch on switch
- [x] 5.5 Insight pills (5) with view switching and no refetch
- [x] 5.6 Token bar chart: last 19 days, normalized bars, hover swaps header to per-day detail, hidden when no tokens
- [x] 5.7 Activity view: top-10 activities table with bar tracks + top-3 models table
- [x] 5.8 Trend / Forecast / Pulse / Stats views with ported math and empty-state messages
- [x] 5.9 Budget warning line, gated by enabled + threshold + FX-converted comparison
- [x] 5.10 Findings button (count + savings, spawns terminal with `codeburn optimize`, hidden when zero)
- [x] 5.11 Footer: currency button + picker list (18 currencies, active highlight), Refresh (bypasses cache), Full Report (terminal with period+provider), settings ⚙ button
- [x] 5.12 Loading skeleton (6 staggered opacity-animated bars) vs dimmed-stale-content behavior
- [x] 5.13 Error states: CLI-not-found hero with install hint, generic error with 80-char truncated message, findings hidden

## 6. Settings panel

- [x] 6.1 `CodeBurnSettings.qml` (`PluginSettings`): refresh interval slider (5–300, default 30), compact mode toggle, show-exact-costs toggle, default period selector
- [x] 6.2 Budget section: alerts toggle + threshold input (0–1000, 0 disables)
- [x] 6.3 Provider toggle list (17 providers) writing `disabledProviders`
- [x] 6.4 CLI path text field (default empty)
- [x] 6.5 Verify persistence across `dms restart` and live-apply of each setting without refetch where spec requires

## 7. Verify

- [x] 7.1 `jq -e . plugin.json`, `bash -n` + `shellcheck` on all provider scripts, `qmllint` on all QML files
- [x] 7.2 Walk every spec scenario against a live DMS session: pill states, tab/pill switching, cache TTL, error paths, budget warning, findings, currency switch
- [-] 7.3 ~~Side-by-side comparison with the GNOME extension popup~~ — skipped by user (no GNOME session); parity verified via popup screenshots against indicator.js source
