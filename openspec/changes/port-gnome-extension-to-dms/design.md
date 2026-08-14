## Context

See proposal.md — Why. Constraints that shape the design:

- DMS plugins are QML (Quickshell) components plus optional helper scripts, installed at `~/.config/DankMaterialShell/plugins/<id>`. Reference implementation for conventions: `/home/geert/Code/personal/AiOverviewControl` (plugin.json shape, `providers/get-*` bash adapters, `PluginSettings`/`DesktopPluginComponent` base types, DMS `Theme` tokens).
- Source of truth for UX and payload: `/home/geert/Code/personal/codeburn/gnome` (`indicator.js`, `dataClient.js`, `prefs.js`, `stylesheet.css`, `icons/codeburn-symbolic.svg`).
- The `menubar-json` payload contract (fields consumed): `current.{label,cost,calls,sessions,cacheHitPercent,topActivities[],topModels[],localModelSavings.totalUSD}`, `history.daily[].{date,cost,calls,inputTokens,outputTokens}`, `optimize.{findingCount,savingsUSD}`, `generated`.

## Goals / Non-Goals

**Goals:**
- Visual and behavioral parity with the GNOME popup within DMS idioms (DankBar pill + popup, DMS Theme tokens instead of stylesheet.css).
- One bash adapter script as the only process boundary; QML never shells out except through it.
- All logic that is pure formatting/aggregation (cost formatting, token compacting, forecast math, streaks) lives in QML JS, ported 1:1 from `indicator.js` so behavior stays identical.

**Non-Goals:**
- No changes to the `codeburn` CLI or the GNOME extension.
- No per-provider adapters (single CLI call covers everything).
- No history persistence beyond the CLI's own payload (GNOME extension keeps none either).
- No i18n in v1 (GNOME extension is English-only).

## Decisions

### D1: Plugin shape — one bar widget, two QML components
`plugin.json` with `type: "bar"`, `capabilities: ["dankbar-widget"]`, `component: ./CodeBurnWidget.qml`, `settings: ./CodeBurnSettings.qml`, `icon: ./icons/codeburn-symbolic.svg`, `permissions: ["settings_read", "settings_write"]`, `requires_dms: ">=1.2.0"`. The widget renders the pill and hosts the popup dashboard; settings is a `PluginSettings` page. Alternatives considered: separate desktop widget (rejected — user wants the menubar experience, which is a bar item); splitting pill and popup into two plugins (rejected — they share one data pipeline).

### D2: Data layer — single bash adapter, mirrors dataClient.js
`providers/get-codeburn-usage` (bash): takes `<period> <provider>`, builds the argv exactly like `_buildArgv` (including safe-arg regex validation of the custom path), exports the augmented PATH, runs the CLI with a 15s timeout (`timeout(1)` + kill), and prints either the raw JSON payload or a JSON error object `{"error": {"kind": "not-found"|"timeout"|"exit"|"empty"|"invalid-json", "message": "..."}}` on stderr/stdout contract. QML invokes it via `Quickshell.Io.Process` with a `StdioCollector`. Alternatives considered: doing the spawn directly in QML (rejected — PATH augmentation, timeout, and arg validation are simpler and testable in bash, and match AiOverviewControl conventions); node/python helper (rejected — bash + jq suffice, no new runtime dep).

### D3: State and caching in QML, ported from indicator.js
Widget holds `_payloadCache: Map<"period|provider", {payload, fetchedAt}>` with the same 5-minute TTL, `_inFlightKeys` set, and `_refreshGen` guard so stale async results are discarded. A `Timer` drives the configured interval. This keeps tab-switch UX identical to GNOME.

### D4: Currency and FX in QML
Currency list ported verbatim (18 entries). Persist selection by invoking `codeburn currency <code>` via a one-shot `Process`; read initial value from `~/.config/codeburn/config.json` via `Quickshell.Io.FileView` (fall back to USD). FX rates fetched with `XMLHttpRequest` against frankfurter.app, cached in a JS map for the session, fallback rate 1. Alternatives considered: fetching FX in the bash adapter (rejected — currency switching must not refetch usage data; GNOME does FX client-side too).

### D5: Charts and tables in plain QML
The 19-day token chart is a `Row` of fixed-height `Rectangle`s with hover via `MouseArea` — no canvas, no library. Activity/model tables are `Column`s of rows with proportional bar `Rectangle`s. Loading skeleton uses `SequentialAnimation` on opacity, mirroring the Clutter ease.

### D6: Terminal actions — detect, don't hardcode
GNOME hardcodes `gnome-terminal` for `codeburn optimize` / `codeburn report`. DMS runs on many compositors, so the adapter gains a tiny `run-in-terminal` helper: try `xdg-terminal-exec`, then walk `kgx gnome-terminal alacritty kitty foot wezterm xterm` via `command -v`. Command string keeps the GNOME pattern (`...; read -n 1 -s -r -p 'Press any key to close...'`).

### D7: `force-dark-mode` dropped — DMS owns theming
The GNOME popup flips between hand-rolled light/dark style classes. In DMS the popup follows the global `Theme` tokens and DMS already has light/dark handling; a per-plugin dark override would fight the shell. This is the one GNOME setting not ported (specs omit it deliberately). `stylesheet.css` is not ported at all — DMS `Theme.*` tokens replace it.

### D8: Provider detection stays filesystem-based
Port `PROVIDER_PATHS` checks (claude, codex, cursor, copilot, devin, kimi, pi + XDG opencode) into the adapter as `get-codeburn-providers` outputting a JSON array; the widget calls it once on load (and on settings change). Note the GNOME extension detects only these 7, while prefs lists 17 for disabling — same asymmetry is kept.

## Risks / Trade-offs

- **menubar-json schema drift** → the plugin reads a fixed field set; if the CLI renames fields the popup degrades to zeros/empty states. Mitigation: adapter validates top-level shape and returns `invalid-json` kind on missing `current`; version pin documented in README.
- **DMS plugin API moves** (this is a young plugin system) → keep imports narrow (`qs.Common`, `qs.Modules.Plugins`, `qs.Widgets` only as used by AiOverviewControl) and fail gracefully.
- **Terminal detection misses the user's terminal** → fallback order covers common ones; worst case the buttons do nothing visible. Mitigation: log to console and document override via `TERMINAL` env.
- **15s CLI latency on cold cache blocks nothing** (async), but a slow first paint shows the skeleton for a while → acceptable; matches GNOME.
- **FX/network unavailability** → silent rate-1 fallback; amounts shown in USD scale. Same as GNOME.

## Migration Plan

New plugin, nothing to migrate. Install = copy repo to `~/.config/DankMaterialShell/plugins/codeburn`, `chmod +x providers/*`, `dms restart`, enable in DMS settings, add to a DankBar section. Rollback = remove directory.

## Open Questions

- Exact DMS bar-widget popup API (how AiOverviewControl opens its dashboard from the pill) needs confirming against the installed DMS version during implementation — affects wiring, not behavior.
- Whether DMS exposes a native "open plugin settings" call from a running widget (footer ⚙ button); fallback is a README note if not.
