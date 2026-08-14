# Plugin Settings Specification

## Purpose

Provides the DMS settings panel for the CodeBurn plugin, covering every setting the GNOME extension exposes, persisted through DMS plugin settings.

## Requirements

### Requirement: Display settings
The settings panel SHALL expose:
- Refresh interval in seconds (range 5–300, default 30) — changing it restarts the refresh loop
- Compact mode toggle (default off) — hides the pill cost label
- Show exact costs toggle (default off) — switches between compact ($2.7k) and exact ($2,655.23) cost formatting
- Default period selector (Today/7 Days/30 Days/Month/6 Months, default Today) — used on popup load

#### Scenario: Change refresh interval
- **WHEN** user sets refresh interval to 60
- **THEN** subsequent auto-refreshes occur every 60 seconds

### Requirement: Budget alert settings
The settings panel SHALL expose a budget alerts toggle (default off) and a daily budget threshold in USD (0–1000, default 0, where 0 disables). Changes MUST take effect on the currently rendered data without a refetch.

#### Scenario: Enable budget alert
- **WHEN** user enables alerts with threshold $10 and current cost is $12
- **THEN** the popup budget warning appears without a refetch

### Requirement: Provider toggles
The settings panel SHALL list all known providers (Claude, Codex, Copilot, Cursor, Devin, Droid, Gemini, Goose, Kilo Code, Kiro, Kimi, OpenClaw, OpenCode, Pi, Qwen, Roo Code, Antigravity) with a toggle each. Disabled providers MUST be excluded from cost accounting and from the popup's agent tabs.

#### Scenario: Disable Cursor
- **WHEN** user toggles Cursor off
- **THEN** Cursor disappears from the popup tab row and is excluded from "All" accounting

### Requirement: Custom CLI path
The settings panel SHALL expose a free-text CodeBurn CLI path (default empty = use PATH). Changes MUST take effect on the next fetch.

#### Scenario: Set custom path
- **WHEN** user enters `/home/user/.bun/bin/codeburn`
- **THEN** the next fetch uses that binary

### Requirement: Settings persistence
All settings SHALL persist across DMS restarts via the DMS plugin settings store and MUST survive plugin upgrades.

#### Scenario: Restart DMS
- **WHEN** DMS restarts after settings were changed
- **THEN** all values are restored as set
