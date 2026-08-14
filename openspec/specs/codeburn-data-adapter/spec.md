# Codeburn Data Adapter Specification

## Purpose

Fetches CodeBurn usage data for the widget by invoking the `codeburn` CLI with the menubar JSON format, handling PATH discovery, timeouts, and structured errors.

## Requirements

### Requirement: CLI invocation contract
The adapter SHALL invoke `codeburn status --format menubar-json --period <period> --no-optimize`, appending `--provider <id>` only when a provider other than `all` is selected. Period MUST be one of `today`, `week`, `30days`, `month`, `all`.

#### Scenario: All providers, week period
- **WHEN** widget requests week data for all providers
- **THEN** CLI runs as `codeburn status --format menubar-json --period week --no-optimize`

#### Scenario: Single provider filter
- **WHEN** widget requests today data for provider `claude`
- **THEN** CLI runs with `--provider claude` appended

### Requirement: Custom CLI path
When a custom CLI path is configured, the adapter SHALL use it instead of `codeburn` from PATH. The configured value MUST be validated to contain only safe characters (`[A-Za-z0-9 ./_-]` and spaces) before use; invalid values MUST fall back to plain `codeburn`.

#### Scenario: Custom path set
- **WHEN** setting `cliPath` is `/home/user/.bun/bin/codeburn`
- **THEN** that binary is invoked

#### Scenario: Malicious path rejected
- **WHEN** setting contains shell metacharacters (e.g. `$(rm -rf ~)`)
- **THEN** adapter falls back to `codeburn` from PATH

### Requirement: Augmented PATH discovery
The adapter MUST locate `codeburn` installed via common user package managers by augmenting PATH with: `/usr/local/bin`, `~/.local/bin`, `~/.npm-global/bin`, `~/.volta/bin`, `~/.bun/bin`, `~/.cargo/bin`, `~/.asdf/shims`, `~/.local/share/fnm/aliases/default/bin`, `~/.local/share/pnpm`.

#### Scenario: Bun-installed CLI
- **WHEN** `codeburn` exists only in `~/.bun/bin` and not in the session PATH
- **THEN** adapter still finds and invokes it

### Requirement: Timeout
The adapter SHALL abort the CLI invocation after 15 seconds and report a timeout error.

#### Scenario: Hung CLI
- **WHEN** CLI does not exit within 15 seconds
- **THEN** adapter kills the process and returns a timeout error

### Requirement: Structured output
On success the adapter SHALL emit the CLI's parsed JSON payload unchanged. On failure it MUST emit a structured error (missing CLI, timeout, non-zero exit with stderr, or empty/invalid JSON) that the widget can map to the CLI-not-found or generic error states.

#### Scenario: Non-zero exit
- **WHEN** CLI exits non-zero with stderr `boom`
- **THEN** adapter returns an error carrying message `boom`

#### Scenario: Empty output
- **WHEN** CLI exits zero with empty stdout
- **THEN** adapter returns a "CLI returned empty output" error

### Requirement: Single in-flight fetch
The adapter/widget MUST NOT run concurrent fetches for the same period+provider key; a new fetch request for a different key MUST cancel the previous in-flight invocation.

#### Scenario: Rapid tab switching
- **WHEN** user switches period twice quickly
- **THEN** only the latest fetch's result is rendered; the earlier invocation is cancelled or its result discarded
