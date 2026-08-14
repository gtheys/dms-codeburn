# Dankbar Pill Specification

## Purpose

Shows CodeBurn spend at a glance in the DankBar: a flame icon plus the current-period cost, matching the GNOME panel indicator's behavior.

## Requirements

### Requirement: Pill displays current-period cost
The pill SHALL display a flame icon followed by the cost of the currently selected period, formatted with the active currency symbol and FX conversion. The cost shown MUST equal the `current.cost` value of the most recent successful data fetch for the active period and provider selection.

#### Scenario: Cost visible after successful fetch
- **WHEN** data fetch succeeds for the active period
- **THEN** pill shows flame icon and formatted cost (e.g. `$12.34`)

#### Scenario: Compact notation for large costs
- **WHEN** cost is ≥ 1000 and "show exact costs" is off
- **THEN** pill shows compact notation (e.g. `$2.7k`); when "show exact costs" is on, the full grouped value is shown (e.g. `$2,655.23`)

### Requirement: Compact mode hides cost label
When compact mode is enabled, the pill SHALL show only the flame icon and MUST NOT show the cost label. Toggling the setting MUST take effect without a restart.

#### Scenario: Toggle compact mode
- **WHEN** user enables compact mode in settings
- **THEN** pill shows only the icon; when disabled again, the cost label reappears

### Requirement: Error indicator on failure
When data fetch fails, the pill SHALL display `!` in place of the cost (matching GNOME behavior) until a fetch succeeds again.

#### Scenario: CLI not found
- **WHEN** the `codeburn` CLI is missing or fetch fails
- **THEN** pill shows `!` instead of a cost

### Requirement: Pill opens popup on click
Clicking the pill SHALL open the dashboard popup anchored to the bar.

#### Scenario: Click opens popup
- **WHEN** user clicks the pill
- **THEN** the dashboard popup opens; clicking again (or clicking away) closes it

### Requirement: Placeholder before first fetch
Before the first successful fetch, the pill SHALL show `...` as the label placeholder.

#### Scenario: Initial state
- **WHEN** plugin loads and no fetch has completed
- **THEN** pill shows `...`
