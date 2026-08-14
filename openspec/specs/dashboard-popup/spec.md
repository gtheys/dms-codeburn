# Dashboard Popup Specification

## Purpose

Replicates the GNOME CodeBurn popup as a DMS dashboard: agent/period tabs, hero summary, insight views, token chart, budget warning, findings, and footer actions.

## Requirements

### Requirement: Brand header
The popup SHALL show the "CodeBurn" brand header with the "AI Coding Cost Tracker" subheading at the top, above scrollable content.

#### Scenario: Popup opens
- **WHEN** popup opens
- **THEN** brand header is visible and fixed above the scroll area

### Requirement: Provider agent tabs
The popup SHALL show one tab per detected provider (plus "All"), limited to providers detected on the filesystem and not disabled in settings. Clicking a tab MUST set the active provider and refetch data. When exactly one provider is detected, a static badge MUST be shown instead of tabs.

#### Scenario: Switch provider tab
- **WHEN** user clicks a provider tab
- **THEN** that provider becomes active (visually highlighted) and data is refetched for the current period with that provider filter

#### Scenario: Provider disabled in settings
- **WHEN** a provider is added to disabled providers
- **THEN** its tab is excluded from the tab row (unless it is the only detected provider)

### Requirement: Hero summary
The popup SHALL show a hero block with the period label, the formatted total cost for the active period/provider, and a meta line of `<calls> calls   <sessions> sessions`, appended with `saved <amount>` when local-model savings are reported.

#### Scenario: Render after fetch
- **WHEN** fetch succeeds
- **THEN** hero shows period label, formatted cost, calls and sessions counts, and savings when `current.localModelSavings.totalUSD` > 0

### Requirement: Period tabs
The popup SHALL show five period tabs — Today, 7 Days, 30 Days, Month, 6 Months. Clicking a tab MUST set the active period and refetch. The active tab MUST be visually highlighted. The default period on load MUST come from settings.

#### Scenario: Switch period
- **WHEN** user clicks "7 Days"
- **THEN** period changes to week, tab highlights, and data refetches

### Requirement: Insight pills and views
The popup SHALL show five insight pills — Activity, Trend, Forecast, Pulse, Stats. Selecting a pill MUST swap the content view without refetching. The views MUST match GNOME behavior:

- **Activity**: top activities table (name, cost, turns, 1-shot %) with cost-proportional bar tracks, max 10 rows, followed by a top-models table (model, cost, saved, calls), max 3 rows
- **Trend**: last 7 daily entries, newest first (date, cost, calls); empty message when no history
- **Forecast**: 7-day average, yesterday, day-over-day %, month projection, days elapsed; requires ≥ 3 days of history, otherwise an explanatory message
- **Pulse**: three tiles (cost, calls, cache hit %) plus last-7-days totals and peak day
- **Stats**: favorite model, active days, current streak, peak day

#### Scenario: Select Trend pill
- **WHEN** user clicks the Trend pill with history present
- **THEN** content shows last 7 daily rows without a new fetch

#### Scenario: Insufficient forecast history
- **WHEN** user selects Forecast with fewer than 3 days of history
- **THEN** content shows "need at least 3 days of history" style message instead of stats

### Requirement: Token bar chart
The popup SHALL render a bar chart of the last 19 days of token history (input + output stacked totals normalized to the max day). Hovering a bar MUST show that day's date, in/out tokens, and cost in the chart header; leaving MUST restore the aggregate `In: X  Out: Y` summary. The chart MUST be hidden when there is no token data.

#### Scenario: Hover a bar
- **WHEN** user hovers a chart bar
- **THEN** header shows `<date>  <in>/<out>  <cost>` for that day and the bar highlights

#### Scenario: No token data
- **WHEN** history has zero tokens for all days
- **THEN** chart section is hidden entirely

### Requirement: Budget warning
When budget alerts are enabled, threshold > 0, and the current period cost (FX-converted) meets or exceeds the converted threshold, the popup SHALL show a warning line `Budget exceeded: <cost> / <threshold>`; otherwise it MUST be hidden.

#### Scenario: Threshold exceeded
- **WHEN** alerts enabled, threshold $10, current cost $12
- **THEN** warning shows `Budget exceeded: $12.00 / $10.00`

### Requirement: Optimize findings button
When the payload reports `optimize.findingCount` > 0, the popup SHALL show a button with `<count> optimize findings` and `save ~<amount>`; clicking it MUST open a terminal running `codeburn optimize`. With zero findings the button MUST be hidden.

#### Scenario: Findings present
- **WHEN** payload has 3 findings worth $5.20
- **THEN** button shows `3 optimize findings` / `save ~$5.20` and is clickable

### Requirement: Footer actions
The popup footer SHALL provide: a currency picker button showing the active currency code, a Refresh button forcing a refetch, a Full Report button opening a terminal with `codeburn report --period <active> --provider <active>`, and a settings button opening the plugin settings page. A timestamp line `Updated <relative time>` MUST appear below the footer after a successful fetch.

#### Scenario: Refresh clicked
- **WHEN** user clicks Refresh
- **THEN** data refetches bypassing the cache and the updated timestamp refreshes

### Requirement: Currency picker
The currency button SHALL toggle a list of supported currencies (USD, EUR, GBP, CAD, AUD, JPY, INR, BRL, CHF, SEK, SGD, HKD, KRW, MXN, ZAR, DKK, RON, CNY). Selecting one MUST persist it via `codeburn currency <code>`, update all displayed amounts, and fetch the FX rate from frankfurter.app (cached per session, falling back to rate 1 on failure). The initial currency MUST be read from `~/.config/codeburn/config.json`, defaulting to USD.

#### Scenario: Switch to EUR
- **WHEN** user selects EUR
- **THEN** amounts re-render using the EUR rate, and `codeburn currency EUR` is invoked

#### Scenario: FX fetch fails
- **WHEN** the FX request fails
- **THEN** amounts render at rate 1 (USD values) without an error surface

### Requirement: Loading skeleton
While the first fetch for a period/provider combination is in flight (no cached data), the popup SHALL show a skeleton loading block with staggered animated bars. When cached data exists, the stale content MUST render dimmed instead.

#### Scenario: First load
- **WHEN** popup opens with no cached payload
- **THEN** skeleton bars animate until fetch completes

### Requirement: Error state
When fetch fails and no payload exists, the hero MUST show an error state: "CodeBurn CLI not found" with install instructions when the binary is missing, otherwise "Error loading data" with the error message truncated to 80 chars.

#### Scenario: CLI missing
- **WHEN** fetch fails because the CLI is not found
- **THEN** hero shows "CodeBurn CLI not found" and `Install: npm i -g codeburn`

### Requirement: Auto-refresh with cache
The popup/pill data MUST refresh on the configured interval. Responses MUST be cached per period+provider for 5 minutes; switching tabs within the TTL MUST render cached data without a fetch. Manual refresh MUST bypass the cache.

#### Scenario: Tab switch within TTL
- **WHEN** user switches back to a period fetched 1 minute ago
- **THEN** cached payload renders immediately with no CLI invocation
