import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import qs.Widgets
import qs.Modules.Plugins
import qs.DCommon.Widgets

// AIDEV-NOTE: Direct port of codeburn/gnome/indicator.js. Property and
// function names mirror the GNOME source (_refresh → refresh, _fmt → fmtCost)
// so behavior can be diffed against the original.
PluginComponent {
    id: root

    // ═══ Constants (ported from gnome/indicator.js) ═══

    readonly property var periods: [
        { id: "today", label: "Today" },
        { id: "week", label: "7 Days" },
        { id: "30days", label: "30 Days" },
        { id: "month", label: "Month" },
        { id: "all", label: "6 Months" }
    ]
    readonly property var insights: [
        { id: "activity", label: "Activity" },
        { id: "trend", label: "Trend" },
        { id: "forecast", label: "Forecast" },
        { id: "pulse", label: "Pulse" },
        { id: "stats", label: "Stats" }
    ]
    readonly property var providerLabels: ({
        "all": "All", "claude": "Claude", "codex": "Codex", "cursor": "Cursor",
        "copilot": "Copilot", "devin": "Devin", "opencode": "OpenCode", "pi": "Pi",
        "droid": "Droid", "gemini": "Gemini", "kilo-code": "Kilo Code", "kiro": "Kiro",
        "kimi": "Kimi", "roo-code": "Roo Code"
    })
    readonly property var currencies: [
        { code: "USD", symbol: "$" }, { code: "EUR", symbol: "€" },
        { code: "GBP", symbol: "£" }, { code: "CAD", symbol: "C$" },
        { code: "AUD", symbol: "A$" }, { code: "JPY", symbol: "¥" },
        { code: "INR", symbol: "₹" }, { code: "BRL", symbol: "R$" },
        { code: "CHF", symbol: "CHF " }, { code: "SEK", symbol: "kr " },
        { code: "SGD", symbol: "S$" }, { code: "HKD", symbol: "HK$" },
        { code: "KRW", symbol: "₩" }, { code: "MXN", symbol: "MX$" },
        { code: "ZAR", symbol: "R " }, { code: "DKK", symbol: "kr " },
        { code: "RON", symbol: "lei " }, { code: "CNY", symbol: "¥" },
        { code: "THB", symbol: "฿" }
    ]
    readonly property int cacheTtlMs: 300000
    readonly property int chartHeight: 52
    readonly property int topActivities: 10

    // ═══ Settings (pluginData, written by CodeBurnSettings.qml) ═══

    readonly property int refreshIntervalSecs: {
        const v = Number(pluginData.refreshInterval ?? 30);
        if (Number.isFinite(v) && v >= 5 && v <= 300) return v;
        return 30;
    }
    readonly property bool compactMode: pluginData.compactMode ?? false
    readonly property bool exactCosts: pluginData.showExactCosts ?? false
    readonly property string defaultPeriod: pluginData.defaultPeriod ?? "today"
    readonly property bool budgetEnabled: pluginData.budgetAlertEnabled ?? false
    readonly property real budgetThreshold: {
        const v = parseFloat(pluginData.budgetThreshold ?? "0");
        if (Number.isFinite(v) && v > 0) return v;
        return 0;
    }
    readonly property string cliPath: String(pluginData.cliPath ?? "").trim()
    readonly property var disabledProviders: {
        const raw = String(pluginData.disabledProviders ?? "");
        if (raw.length === 0) return [];
        return raw.split(",").map(s => s.trim()).filter(s => s.length > 0);
    }

    // ═══ State ═══

    property bool _ready: false
    property string period: "today"
    property string insight: "activity"
    property string provider: "all"
    property var detectedProviders: []
    property var payload: null
    // AIDEV-NOTE: no optional chaining (?.) anywhere in DMS plugin QML — the
    // Qt5 qmllint syntax gate rejects it (?? is fine). Use these guards.
    readonly property var currentData: payload && payload.current ? payload.current : null
    readonly property var optimizeData: payload && payload.optimize ? payload.optimize : null
    property var payloadCache: ({})
    property int refreshGen: 0
    property bool loading: false
    property bool fetchQueued: false
    property string stdoutBuffer: ""
    property string detectBuffer: ""
    property string errorKind: ""
    property string errorMessage: ""
    property string currencyCode: "USD"
    property string currencySymbol: "$"
    property var fxCache: ({ "USD": 1 })
    property real fxRate: 1
    property string lastUpdated: ""
    property bool currencyPickerOpen: false
    property var chartHover: null

    property string _pluginDir: ""
    readonly property string usageScript: _pluginDir + "/providers/get-codeburn-usage"
    readonly property string providersScript: _pluginDir + "/providers/get-codeburn-providers"
    readonly property string terminalScript: _pluginDir + "/providers/run-in-terminal"
    readonly property string setCurrencyScript: _pluginDir + "/providers/set-codeburn-currency"

    // ═══ Format helpers (ported verbatim) ═══

    function fmtCost(value) {
        const n = (Number(value) || 0) * (Number(fxRate) || 1);
        const abs = Math.abs(n);
        if (!exactCosts && abs >= 1000) return currencySymbol + (n / 1000).toFixed(abs >= 10000 ? 0 : 1) + "k";
        const parts = n.toFixed(2).split(".");
        parts[0] = parts[0].replace(/\B(?=(\d{3})+(?!\d))/g, ",");
        return currencySymbol + parts.join(".");
    }

    function formatTokensCompact(n) {
        const v = Number(n) || 0;
        if (v >= 1000000000) return (v / 1000000000).toFixed(1) + "B";
        if (v >= 1000000) return (v / 1000000).toFixed(1) + "M";
        if (v >= 1000) return (v / 1000).toFixed(1) + "k";
        return String(v);
    }

    function formatTime(iso) {
        if (!iso) return "";
        const d = new Date(iso);
        if (Number.isNaN(d.getTime())) return "";
        const diffSec = Math.floor((Date.now() - d.getTime()) / 1000);
        if (diffSec < 60) return "just now";
        if (diffSec < 3600) return Math.floor(diffSec / 60) + "m ago";
        if (diffSec < 86400) return Math.floor(diffSec / 3600) + "h ago";
        return d.toLocaleDateString();
    }

    function providerLabel(id) {
        return providerLabels[id] ?? id;
    }

    // AIDEV-NOTE: same allowlist as the adapter's SAFE_ARG_RE — applied again
    // here because terminal commands are built as shell strings.
    function resolvedCliBase() {
        if (cliPath.length > 0 && /^[A-Za-z0-9 ._/-]+$/.test(cliPath)) return cliPath;
        return "codeburn";
    }

    // ═══ Fetch pipeline (ported from _refresh / DataClient) ═══

    function cacheKey() {
        return period + "|" + provider;
    }

    function refresh(force) {
        const forced = force === true;
        const key = cacheKey();
        const cached = payloadCache[key];
        const cacheAge = cached ? Date.now() - cached.fetchedAt : Infinity;

        if (!forced && cached && cacheAge < cacheTtlMs) {
            payload = cached.payload;
            errorKind = "";
            errorMessage = "";
            lastUpdated = formatTime(payload && payload.generated ? payload.generated : "");
            return;
        }

        // dataClient.cancelInFlight() parity: one fetch at a time.
        if (procUsage.running) {
            fetchQueued = true;
            procUsage.running = false;
            return;
        }
        startFetch(cached ? cached.payload : null);
    }

    function startFetch(stalePayload) {
        fetchQueued = false;
        stdoutBuffer = "";
        refreshGen++;
        if (stalePayload) {
            payload = stalePayload;
        }
        loading = true;
        procUsage.command = ["bash", usageScript, period, provider, cliPath];
        procUsage.running = true;
    }

    function handleFetchResult(text) {
        loading = false;
        if (!text || text.trim().length === 0) {
            setError("exit", "CLI returned empty output");
            return;
        }
        let parsed = null;
        try {
            parsed = JSON.parse(text);
        } catch (e) {
            setError("invalid-json", String(e).substring(0, 80));
            return;
        }
        if (parsed.error) {
            setError(String(parsed.error.kind ?? "exit"), String(parsed.error.message ?? "Unknown error"));
            return;
        }
        errorKind = "";
        errorMessage = "";
        payload = parsed;
        const updatedCache = payloadCache;
        updatedCache[cacheKey()] = { payload: parsed, fetchedAt: Date.now() };
        payloadCache = updatedCache;
        lastUpdated = formatTime(parsed && parsed.generated ? parsed.generated : "");
    }

    function setError(kind, message) {
        errorKind = kind;
        errorMessage = message;
        if (!payload) lastUpdated = "";
    }

    // ═══ Currency / FX (ported from _loadCurrency/_setCurrency/_updateFxRate) ═══

    function applyCurrency(code) {
        const known = currencies.find(c => c.code === code);
        currencyCode = code;
        currencySymbol = known ? known.symbol : code + " ";
        updateFxRate();
    }

    function pickCurrency(code) {
        applyCurrency(code);
        currencyPickerOpen = false;
        Quickshell.execDetached(["bash", setCurrencyScript, code, cliPath]);
    }

    function updateFxRate() {
        const code = currencyCode;
        if (fxCache[code] !== undefined) {
            fxRate = fxCache[code];
            return;
        }
        const xhr = new XMLHttpRequest();
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return;
            try {
                const json = JSON.parse(xhr.responseText);
                const rate = json && json.rates ? json.rates[code] : undefined;
                if (typeof rate === "number" && rate > 0) {
                    const updatedCache = fxCache;
                    updatedCache[code] = rate;
                    fxCache = updatedCache;
                    fxRate = rate;
                }
            } catch (e) {
                // FX fetch failed — silent fallback to rate 1 (GNOME parity)
            }
        };
        // AIDEV-NOTE: frankfurter.app 301s to frankfurter.dev/v1 — use the
        // canonical endpoint directly (GNOME extension still uses the old one).
        xhr.open("GET", "https://api.frankfurter.dev/v1/latest?from=USD&to=" + encodeURIComponent(code));
        xhr.send();
    }

    // ═══ Derived view models ═══

    // Agent tab list mirrors _buildAgentTabs: badge for a single detected
    // provider, otherwise All + detected minus disabled.
    readonly property var agentTabs: {
        const detected = detectedProviders;
        if (detected.length === 0) return [];
        if (detected.length === 1) return [detected[0]];
        const disabled = disabledProviders;
        const tabs = ["all"];
        for (let i = 0; i < detected.length; i++) {
            if (disabled.indexOf(detected[i]) < 0) tabs.push(detected[i]);
        }
        return tabs;
    }
    readonly property bool singleProviderBadge: detectedProviders.length === 1

    readonly property var dailyHistory: payload && payload.history && payload.history.daily ? payload.history.daily : []

    readonly property var chartDays: {
        const days = dailyHistory.slice(-19);
        if (days.length === 0) return [];
        let maxTotal = 1;
        let hasAny = false;
        for (let i = 0; i < days.length; i++) {
            const day = days[i] || {};
            const t = (Number(day.inputTokens) || 0) + (Number(day.outputTokens) || 0);
            if (t > maxTotal) maxTotal = t;
            if (t > 0) hasAny = true;
        }
        if (!hasAny) return [];
        const result = [];
        for (let i = 0; i < days.length; i++) {
            const day = days[i] || {};
            const inTok = Number(day.inputTokens) || 0;
            const outTok = Number(day.outputTokens) || 0;
            result.push({
                date: day.date ?? "",
                inTok: inTok,
                outTok: outTok,
                total: inTok + outTok,
                cost: day.cost !== undefined ? day.cost : null,
                ratio: (inTok + outTok) / maxTotal
            });
        }
        return result;
    }

    readonly property string chartSummaryText: {
        let totalIn = 0;
        let totalOut = 0;
        const days = chartDays;
        for (let i = 0; i < days.length; i++) {
            totalIn += days[i].inTok;
            totalOut += days[i].outTok;
        }
        return "In: " + formatTokensCompact(totalIn) + "  Out: " + formatTokensCompact(totalOut);
    }

    readonly property string chartHeaderText: {
        if (chartHover) {
            const cost = chartHover.cost != null ? fmtCost(chartHover.cost) : "";
            return chartHover.date + "  " + formatTokensCompact(chartHover.inTok) + "/" + formatTokensCompact(chartHover.outTok) + "  " + cost;
        }
        return chartSummaryText;
    }

    readonly property var activityModel: {
        const acts = currentData ? currentData.topActivities : null;
        if (!Array.isArray(acts)) return [];
        return acts.slice(0, topActivities);
    }
    readonly property real activityMaxCost: {
        let max = 0;
        const acts = activityModel;
        for (let i = 0; i < acts.length; i++) max = Math.max(max, Number(acts[i].cost) || 0);
        return max || 1;
    }
    readonly property var modelsModel: {
        const models = currentData ? currentData.topModels : null;
        if (!Array.isArray(models)) return [];
        return models.slice(0, 3);
    }
    readonly property var trendModel: dailyHistory.slice(-7).reverse()

    readonly property var forecastModel: {
        const daily = dailyHistory;
        if (daily.length < 3) return null;
        const last7 = daily.slice(-7);
        let sum = 0;
        for (let i = 0; i < last7.length; i++) sum += Number(last7[i].cost || 0);
        const avg = sum / last7.length;
        const yesterday = daily.length >= 2 ? daily[daily.length - 2] : null;
        const yestCost = Number(yesterday && yesterday.cost ? yesterday.cost : 0);
        const lastDay = daily[daily.length - 1] || {};
        const todCost = Number(lastDay.cost || 0);
        const dod = yestCost > 0 ? ((todCost - yestCost) / yestCost) * 100 : 0;
        const now = new Date();
        const dayOfMonth = now.getUTCDate();
        const daysInMonth = new Date(now.getUTCFullYear(), now.getUTCMonth() + 1, 0).getUTCDate();
        return {
            avg: avg,
            yesterday: yesterday ? yestCost : null,
            dod: dod,
            monthProjection: avg * daysInMonth,
            dayOfMonth: dayOfMonth,
            daysInMonth: daysInMonth
        };
    }

    readonly property var pulseModel: {
        const daily = dailyHistory;
        if (daily.length === 0) return null;
        const last7 = daily.slice(-7);
        let sumCost = 0;
        let sumCalls = 0;
        let peak = last7[0];
        for (let i = 0; i < last7.length; i++) {
            sumCost += Number(last7[i].cost || 0);
            sumCalls += Number(last7[i].calls || 0);
            const peakCost = peak ? Number(peak.cost || 0) : 0;
            if (Number(last7[i].cost || 0) > peakCost) peak = last7[i];
        }
        return { totalCost: sumCost, totalCalls: sumCalls, peakDate: peak && peak.date ? peak.date : "-", peakCost: peak ? peak.cost : 0 };
    }

    readonly property var statsModel: {
        const daily = dailyHistory;
        const models = currentData ? currentData.topModels : null;
        const favModel = (Array.isArray(models) && models.length > 0 && models[0]) ? (models[0].name ?? "-") : "-";
        let activeDays = 0;
        let peak = null;
        for (let i = 0; i < daily.length; i++) {
            if (Number(daily[i].cost || 0) > 0) activeDays++;
            const peakCost = peak ? Number(peak.cost || 0) : 0;
            if (Number(daily[i].cost || 0) > peakCost) peak = daily[i];
        }
        let streak = 0;
        for (let i = daily.length - 1; i >= 0; i--) {
            if (Number(daily[i].cost || 0) > 0) streak++;
            else break;
        }
        return { favModel: favModel, activeDays: activeDays, streak: streak, peakDate: peak ? peak.date : null, peakCost: peak ? peak.cost : null };
    }

    readonly property int findingCount: Number(optimizeData ? (optimizeData.findingCount ?? 0) : 0)
    readonly property real findingSavings: Number(optimizeData ? (optimizeData.savingsUSD ?? 0) : 0)

    readonly property bool budgetExceeded: {
        if (!budgetEnabled || budgetThreshold <= 0 || !currentData) return false;
        const cost = Number(currentData.cost ?? 0) * fxRate;
        return cost >= budgetThreshold * fxRate;
    }

    readonly property string heroMetaText: {
        const current = currentData;
        if (!current) return "";
        const calls = Number(current.calls ?? 0);
        const sessions = Number(current.sessions ?? 0);
        const savings = Number(current.localModelSavings ? (current.localModelSavings.totalUSD ?? 0) : 0);
        const parts = [calls.toLocaleString() + " calls", sessions + " sessions"];
        if (savings > 0) parts.push("saved " + fmtCost(savings));
        return parts.join("   ");
    }

    readonly property bool cliMissing: errorKind === "not-found"
    readonly property bool showSkeleton: loading && !payload
    readonly property bool dimContent: loading && payload !== null

    // ═══ Processes ═══

    Process {
        id: procUsage
        stdout: SplitParser {
            splitMarker: ""
            onRead: data => root.stdoutBuffer += data
        }
        onExited: code => {
            if (root.fetchQueued) {
                root.startFetch(null);
                return;
            }
            const text = root.stdoutBuffer;
            root.stdoutBuffer = "";
            root.handleFetchResult(text);
        }
    }

    Process {
        id: procDetect
        command: ["bash", root.providersScript]
        stdout: SplitParser {
            splitMarker: ""
            onRead: data => root.detectBuffer += data
        }
        onExited: code => {
            const text = root.detectBuffer;
            root.detectBuffer = "";
            try {
                const arr = JSON.parse(text);
                if (Array.isArray(arr)) root.detectedProviders = arr;
            } catch (e) {
                root.detectedProviders = [];
            }
            if (root.detectedProviders.length === 1) root.provider = root.detectedProviders[0];
            root.refresh();
        }
    }

    // Initial currency from ~/.config/codeburn/config.json (GNOME parity).
    FileView {
        id: configView
        path: Quickshell.env("HOME") + "/.config/codeburn/config.json"
        onLoaded: {
            try {
                const cfg = JSON.parse(configView.text());
                const code = cfg && cfg.currency ? cfg.currency.code : "";
                if (code) root.applyCurrency(code);
            } catch (e) {
                // default USD
            }
        }
    }

    Timer {
        interval: root.refreshIntervalSecs * 1000
        repeat: true
        running: root.effectiveVisible && root._ready
        onTriggered: root.refresh()
    }

    onDefaultPeriodChanged: {
        if (!_ready) return;
        period = defaultPeriod;
        refresh();
    }

    onCliPathChanged: {
        if (!_ready) return;
        refresh(true);
    }

    Component.onCompleted: {
        if (pluginService && pluginId) {
            const fromService = pluginService.getPluginPath(pluginId);
            if (fromService && fromService.length > 0) _pluginDir = fromService;
        }
        if (!_pluginDir) {
            const selfUrl = Qt.resolvedUrl("CodeBurnWidget.qml").toString();
            const withoutScheme = selfUrl.startsWith("file://") ? selfUrl.substring(7) : selfUrl;
            const lastSlash = withoutScheme.lastIndexOf("/");
            _pluginDir = lastSlash !== -1 ? withoutScheme.substring(0, lastSlash) : withoutScheme;
        }
        period = defaultPeriod;
        _ready = true;
        updateFxRate();
        procDetect.running = true;
    }

    // ═══ Pill ═══

    readonly property string pillText: {
        if (payload) return fmtCost(currentData ? currentData.cost : 0);
        if (errorKind !== "") return "!";
        return "...";
    }

    horizontalBarPill: Component {
        Row {
            spacing: Theme.spacingS
            // AIDEV-NOTE: GNOME pill uses the 🔥 emoji (indicator.js _panelIcon),
            // not the SVG — emoji avoids IconImage colorization issues.
            StyledText {
                text: "🔥"
                font.pixelSize: Theme.fontSizeMedium
                anchors.verticalCenter: parent.verticalCenter
            }
            StyledText {
                visible: !root.compactMode
                text: root.pillText
                color: root.errorKind !== "" && !root.payload ? Theme.error : Theme.surfaceText
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Font.DemiBold
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }

    verticalBarPill: Component {
        Column {
            spacing: Theme.spacingXS
            StyledText {
                text: "🔥"
                font.pixelSize: Theme.fontSizeMedium
                anchors.horizontalCenter: parent.horizontalCenter
            }
            StyledText {
                visible: !root.compactMode
                text: root.pillText
                color: root.errorKind !== "" && !root.payload ? Theme.error : Theme.surfaceText
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Font.DemiBold
                anchors.horizontalCenter: parent.horizontalCenter
            }
        }
    }

    // ═══ Popup dashboard ═══

    popoutWidth: 380
    popoutHeight: 640

    popoutContent: Component {
        PopoutComponent {
            id: popout

            headerText: "CodeBurn"
            detailsText: "AI Coding Cost Tracker" + (root.lastUpdated.length > 0 ? "  ·  Updated " + root.lastUpdated : "")
            showCloseButton: true

            Item {
                width: parent.width
                implicitHeight: root.popoutHeight - popout.headerHeight - popout.detailsHeight - Theme.spacingM

                Flickable {
                    id: contentFlick
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: footer.top
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    contentWidth: width
                    contentHeight: contentColumn.implicitHeight

                    Column {
                        id: contentColumn
                        width: contentFlick.width - Theme.spacingL * 2
                        x: Theme.spacingL
                        spacing: Theme.spacingS
                        opacity: root.dimContent ? 0.5 : 1.0

                        // ── Agent tabs (ported from _buildAgentTabs) ──
                        Item {
                            width: parent.width
                            height: root.agentTabs.length > 0 ? 30 : 0
                            visible: root.agentTabs.length > 0

                            // Single detected provider → static badge
                            StyledRect {
                                visible: root.singleProviderBadge
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                width: badgeLabel.implicitWidth + Theme.spacingM * 2
                                height: 24
                                radius: 12
                                color: Theme.withAlpha(Theme.primary, 0.15)
                                StyledText {
                                    id: badgeLabel
                                    anchors.centerIn: parent
                                    text: root.providerLabel(root.detectedProviders[0] ?? "")
                                    color: Theme.primary
                                    font.pixelSize: Theme.fontSizeSmall
                                    font.weight: Font.DemiBold
                                }
                            }

                            Flickable {
                                id: agentFlick
                                anchors.fill: parent
                                visible: !root.singleProviderBadge
                                clip: true
                                boundsBehavior: Flickable.StopAtBounds
                                contentWidth: tabRow.width
                                contentHeight: height

                                Row {
                                    id: tabRow
                                    spacing: Theme.spacingXS
                                    Repeater {
                                        model: root.agentTabs
                                        StyledRect {
                                            required property string modelData
                                            required property int index
                                            readonly property bool isActive: root.provider === modelData
                                            // AIDEV-NOTE: ≤5 tabs spread full width (GNOME x_expand);
                                            // more scroll horizontally (GNOME agentScroll). Width must
                                            // reference agentFlick, not tabRow.parent — Flickable
                                            // reparents children to its contentItem, so parent.width
                                            // is a circular binding through contentWidth.
                                            readonly property int count: root.agentTabs.length
                                            width: count > 0 && count <= 5
                                                   ? (agentFlick.width - (count - 1) * Theme.spacingXS) / count
                                                   : tabLabel.implicitWidth + Theme.spacingM * 2
                                            height: 30
                                            radius: Theme.cornerRadius
                                            color: isActive ? Theme.withAlpha(Theme.primary, 0.18) : "transparent"

                                            StyledText {
                                                id: tabLabel
                                                anchors.centerIn: parent
                                                text: root.providerLabel(modelData)
                                                color: parent.isActive ? Theme.primary : Theme.surfaceVariantText
                                                font.pixelSize: Theme.fontSizeSmall
                                                font.weight: parent.isActive ? Font.DemiBold : Font.Normal
                                            }
                                            MouseArea {
                                                anchors.fill: parent
                                                onClicked: {
                                                    root.provider = modelData;
                                                    root.refresh();
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // ── Hero (ported from _buildHero/_render) ──
                        Column {
                            width: parent.width
                            spacing: 2

                            Row {
                                spacing: Theme.spacingS
                                Rectangle {
                                    width: 8
                                    height: 8
                                    radius: 4
                                    color: root.errorKind !== "" ? Theme.error : Theme.primary
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                                StyledText {
                                    text: root.cliMissing ? "CodeBurn CLI not found"
                                          : (root.errorKind !== "" && !root.payload ? "Error loading data"
                                          : (currentData && currentData.label ? currentData.label : "Loading..."))
                                    color: Theme.surfaceVariantText
                                    font.pixelSize: Theme.fontSizeSmall
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }
                            StyledText {
                                text: {
                                    if (root.errorKind !== "" && !root.payload) return "";
                                    return root.fmtCost(root.currentData ? root.currentData.cost : 0);
                                }
                                color: Theme.surfaceText
                                font.pixelSize: Theme.fontSizeXLarge
                                font.weight: Font.Bold
                            }
                            StyledText {
                                text: root.cliMissing ? "Install: npm i -g codeburn"
                                      : (root.errorKind !== "" && !root.payload ? root.errorMessage.substring(0, 80)
                                      : root.heroMetaText)
                                color: Theme.surfaceVariantText
                                font.pixelSize: Theme.fontSizeSmall
                                visible: text.length > 0
                            }
                        }

                        // ── Period tabs (ported from _buildPeriodTabs) ──
                        Row {
                            width: parent.width
                            spacing: Theme.spacingXS
                            Repeater {
                                model: root.periods
                                StyledRect {
                                    required property var modelData
                                    readonly property bool isActive: root.period === modelData.id
                                    width: (parent.width - (root.periods.length - 1) * Theme.spacingXS) / root.periods.length
                                    height: 28
                                    radius: Theme.cornerRadius
                                    color: isActive ? Theme.withAlpha(Theme.primary, 0.18) : "transparent"
                                    StyledText {
                                        anchors.centerIn: parent
                                        text: modelData.label
                                        color: parent.isActive ? Theme.primary : Theme.surfaceVariantText
                                        font.pixelSize: Theme.fontSizeSmall
                                        font.weight: parent.isActive ? Font.DemiBold : Font.Normal
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        onClicked: {
                                            root.period = modelData.id;
                                            root.refresh();
                                        }
                                    }
                                }
                            }
                        }

                        // ── Insight pills (ported from _buildInsightPills) ──
                        Row {
                            width: parent.width
                            spacing: Theme.spacingXS
                            Repeater {
                                model: root.insights
                                StyledRect {
                                    required property var modelData
                                    readonly property bool isActive: root.insight === modelData.id
                                    width: (parent.width - (root.insights.length - 1) * Theme.spacingXS) / root.insights.length
                                    height: 26
                                    radius: 13
                                    color: isActive ? Theme.withAlpha(Theme.primary, 0.18) : Theme.withAlpha(Theme.surfaceContainer, 0.6)
                                    StyledText {
                                        anchors.centerIn: parent
                                        text: modelData.label
                                        color: parent.isActive ? Theme.primary : Theme.surfaceVariantText
                                        font.pixelSize: Theme.fontSizeSmall
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        onClicked: root.insight = modelData.id
                                    }
                                }
                            }
                        }

                        // ── Token chart (ported from _buildTokenChart/_renderChart) ──
                        Column {
                            width: parent.width
                            spacing: Theme.spacingXS
                            visible: root.chartDays.length > 0

                            Row {
                                width: parent.width
                                StyledText {
                                    text: "Tokens"
                                    color: Theme.surfaceVariantText
                                    font.pixelSize: Theme.fontSizeSmall
                                    width: parent.width - chartTotal.implicitWidth
                                }
                                StyledText {
                                    id: chartTotal
                                    text: root.chartHeaderText
                                    color: root.chartHover ? Theme.primary : Theme.surfaceText
                                    font.pixelSize: Theme.fontSizeSmall
                                    font.weight: root.chartHover ? Font.DemiBold : Font.Normal
                                }
                            }
                            Row {
                                id: chartBars
                                width: parent.width
                                height: root.chartHeight
                                spacing: 2
                                Repeater {
                                    model: root.chartDays
                                    Item {
                                        required property var modelData
                                        readonly property int count: root.chartDays.length
                                        width: Math.max(4, (chartBars.width - 2 * (count - 1)) / Math.max(1, count))
                                        height: root.chartHeight
                                        Rectangle {
                                            anchors.bottom: parent.bottom
                                            width: parent.width
                                            height: Math.max(2, Math.round(modelData.ratio * root.chartHeight))
                                            radius: 1
                                            color: root.chartHover === modelData ? Theme.primary : Theme.withAlpha(Theme.primary, 0.55)
                                        }
                                        MouseArea {
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            onEntered: root.chartHover = modelData
                                            onExited: if (root.chartHover === modelData) root.chartHover = null
                                        }
                                    }
                                }
                            }
                        }

                        // ── Loading skeleton (ported from _buildLoadingIndicator) ──
                        Column {
                            width: parent.width
                            spacing: Theme.spacingM
                            visible: root.showSkeleton
                            Repeater {
                                model: [0.85, 0.6, 0.92, 0.5, 0.75, 0.45]
                                Rectangle {
                                    required property real modelData
                                    required property int index
                                    width: Math.round((contentColumn.width) * modelData)
                                    height: 10
                                    radius: 5
                                    color: Theme.surfaceContainer
                                    SequentialAnimation on opacity {
                                        running: root.showSkeleton
                                        loops: Animation.Infinite
                                        PauseAnimation { duration: index * 120 }
                                        NumberAnimation { to: 0.25; duration: 900; easing.type: Easing.InOutSine }
                                        NumberAnimation { to: 1.0; duration: 900; easing.type: Easing.InOutSine }
                                    }
                                }
                            }
                        }

                        Rectangle {
                            width: parent.width
                            height: 1
                            color: Theme.withAlpha(Theme.surfaceText, 0.08)
                        }

                        // ── Insight content (ported from _renderContent + views) ──
                        Loader {
                            width: parent.width
                            sourceComponent: root.insight === "trend" ? trendView
                                           : root.insight === "forecast" ? forecastView
                                           : root.insight === "pulse" ? pulseView
                                           : root.insight === "stats" ? statsView
                                           : activityView
                        }

                        // ── Budget warning (ported from _updateBudget) ──
                        StyledText {
                            width: parent.width
                            visible: root.budgetExceeded
                            text: "Budget exceeded: " + root.fmtCost(root.currentData ? root.currentData.cost : 0) + " / " + root.fmtCost(root.budgetThreshold)
                            color: Theme.error
                            font.pixelSize: Theme.fontSizeSmall
                            font.weight: Font.DemiBold
                            wrapMode: Text.WordWrap
                        }

                        // ── Findings (ported from _renderFindings) ──
                        StyledRect {
                            width: parent.width
                            height: 36
                            radius: Theme.cornerRadius
                            visible: root.findingCount > 0
                            color: findingsMouse.containsMouse ? Theme.withAlpha(Theme.primary, 0.25) : Theme.withAlpha(Theme.primary, 0.15)
                            Row {
                                anchors.centerIn: parent
                                spacing: Theme.spacingM
                                StyledText {
                                    text: root.findingCount + " optimize findings"
                                    color: Theme.primary
                                    font.pixelSize: Theme.fontSizeSmall
                                    font.weight: Font.DemiBold
                                }
                                StyledText {
                                    text: "save ~" + root.fmtCost(root.findingSavings)
                                    color: Theme.surfaceVariantText
                                    font.pixelSize: Theme.fontSizeSmall
                                }
                            }
                            MouseArea {
                                id: findingsMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: Quickshell.execDetached(["bash", root.terminalScript, root.resolvedCliBase() + " optimize"])
                            }
                        }

                        Item { width: 1; height: Theme.spacingXS }
                    }
                }

                // ── Currency picker overlay (ported from _buildFooter picker) ──
                StyledRect {
                    id: currencyPicker
                    visible: root.currencyPickerOpen
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: footer.top
                    anchors.bottomMargin: Theme.spacingXS
                    height: Math.min(currencyList.contentHeight + Theme.spacingS * 2, 260)
                    radius: Theme.cornerRadius
                    color: Theme.surfaceContainer
                    border.width: 1
                    border.color: Theme.withAlpha(Theme.surfaceText, 0.1)

                    ListView {
                        id: currencyList
                        anchors.fill: parent
                        anchors.margins: Theme.spacingS
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: root.currencies
                        delegate: StyledRect {
                            required property var modelData
                            width: currencyList.width
                            height: 30
                            radius: Theme.cornerRadius
                            color: modelData.code === root.currencyCode ? Theme.withAlpha(Theme.primary, 0.18) : "transparent"
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.leftMargin: Theme.spacingM
                                text: modelData.symbol + " " + modelData.code
                                color: modelData.code === root.currencyCode ? Theme.primary : Theme.surfaceText
                                font.pixelSize: Theme.fontSizeSmall
                                font.weight: modelData.code === root.currencyCode ? Font.DemiBold : Font.Normal
                            }
                            MouseArea {
                                anchors.fill: parent
                                onClicked: root.pickCurrency(modelData.code)
                            }
                        }
                    }
                }

                // ── Footer (ported from _buildFooter) ──
                Row {
                    id: footer
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.leftMargin: Theme.spacingL
                    anchors.rightMargin: Theme.spacingL
                    spacing: Theme.spacingS
                    height: 40

                    DButton {
                        text: root.currencyCode + " ⌄"
                        buttonHeight: 32
                        anchors.verticalCenter: parent.verticalCenter
                        onClicked: root.currencyPickerOpen = !root.currencyPickerOpen
                    }
                    DButton {
                        iconName: "refresh"
                        text: "Refresh"
                        buttonHeight: 32
                        anchors.verticalCenter: parent.verticalCenter
                        onClicked: root.refresh(true)
                    }
                    DButton {
                        text: "Full Report"
                        buttonHeight: 32
                        anchors.verticalCenter: parent.verticalCenter
                        onClicked: Quickshell.execDetached(["bash", root.terminalScript, root.resolvedCliBase() + " report --period " + root.period + " --provider " + root.provider])
                    }
                    DActionButton {
                        iconName: "settings"
                        buttonSize: 32
                        anchors.verticalCenter: parent.verticalCenter
                        onClicked: {
                            if (popout.closePopout) popout.closePopout();
                            PopoutService.openSettings();
                        }
                    }
                }
            }
        }
    }

    // ═══ Insight views (ported from _render*View) ═══

    Component {
        id: activityView
        Column {
            width: parent ? parent.width : 0
            spacing: Theme.spacingXS

            StyledText {
                text: "Activity"
                color: Theme.surfaceVariantText
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Font.DemiBold
            }
            Row {
                width: parent.width
                StyledText { text: "Name"; color: Theme.surfaceVariantText; font.pixelSize: Theme.fontSizeSmall; width: parent.width - 165 }
                StyledText { text: "Cost"; color: Theme.surfaceVariantText; font.pixelSize: Theme.fontSizeSmall; width: 70; horizontalAlignment: Text.AlignRight }
                StyledText { text: "Turns"; color: Theme.surfaceVariantText; font.pixelSize: Theme.fontSizeSmall; width: 45; horizontalAlignment: Text.AlignRight }
                StyledText { text: "1-shot"; color: Theme.surfaceVariantText; font.pixelSize: Theme.fontSizeSmall; width: 50; horizontalAlignment: Text.AlignRight }
            }
            StyledText {
                visible: root.activityModel.length === 0
                text: "No activity for this period"
                color: Theme.surfaceVariantText
                font.pixelSize: Theme.fontSizeSmall
            }
            Repeater {
                model: root.activityModel
                Column {
                    required property var modelData
                    width: parent ? parent.width : 0
                    spacing: 2
                    Row {
                        width: parent.width
                        StyledText {
                            text: modelData.name ?? ""
                            color: Theme.surfaceText
                            font.pixelSize: Theme.fontSizeSmall
                            width: parent.width - 165
                            elide: Text.ElideRight
                        }
                        StyledText {
                            text: root.fmtCost(modelData.cost)
                            color: Theme.surfaceText
                            font.pixelSize: Theme.fontSizeSmall
                            width: 70
                            horizontalAlignment: Text.AlignRight
                        }
                        StyledText {
                            text: String(Number(modelData.turns) || 0)
                            color: Theme.surfaceVariantText
                            font.pixelSize: Theme.fontSizeSmall
                            width: 45
                            horizontalAlignment: Text.AlignRight
                        }
                        StyledText {
                            text: modelData.oneShotRate != null ? Math.round(Number(modelData.oneShotRate) * 100) + "%" : "--"
                            color: Theme.surfaceVariantText
                            font.pixelSize: Theme.fontSizeSmall
                            width: 50
                            horizontalAlignment: Text.AlignRight
                        }
                    }
                    StyledRect {
                        width: parent.width
                        height: 3
                        radius: 2
                        color: Theme.withAlpha(Theme.surfaceText, 0.08)
                        Rectangle {
                            height: parent.height
                            radius: 2
                            width: Math.round(parent.width * Math.max(0.02, Math.min(1, (Number(modelData.cost) || 0) / root.activityMaxCost)))
                            color: Theme.primary
                        }
                    }
                }
            }

            StyledText {
                visible: root.modelsModel.length > 0
                text: "Models"
                color: Theme.surfaceVariantText
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Font.DemiBold
                topPadding: Theme.spacingS
            }
            Row {
                visible: root.modelsModel.length > 0
                width: parent.width
                StyledText { text: "Model"; color: Theme.surfaceVariantText; font.pixelSize: Theme.fontSizeSmall; width: parent.width - 190 }
                StyledText { text: "Cost"; color: Theme.surfaceVariantText; font.pixelSize: Theme.fontSizeSmall; width: 70; horizontalAlignment: Text.AlignRight }
                StyledText { text: "Saved"; color: Theme.surfaceVariantText; font.pixelSize: Theme.fontSizeSmall; width: 60; horizontalAlignment: Text.AlignRight }
                StyledText { text: "Calls"; color: Theme.surfaceVariantText; font.pixelSize: Theme.fontSizeSmall; width: 60; horizontalAlignment: Text.AlignRight }
            }
            Repeater {
                model: root.modelsModel
                Row {
                    required property var modelData
                    width: parent ? parent.width : 0
                    StyledText {
                        text: modelData.name ?? ""
                        color: Theme.surfaceText
                        font.pixelSize: Theme.fontSizeSmall
                        width: parent.width - 190
                        elide: Text.ElideRight
                    }
                    // AIDEV-NOTE: "saved" is the counterfactual local-model
                    // savings, kept as its own column (GNOME parity) — never
                    // summed with actual cost.
                    StyledText {
                        text: root.fmtCost(modelData.cost)
                        color: Theme.surfaceText
                        font.pixelSize: Theme.fontSizeSmall
                        width: 70
                        horizontalAlignment: Text.AlignRight
                    }
                    StyledText {
                        text: Number(modelData.savingsUSD || 0) > 0 ? root.fmtCost(modelData.savingsUSD) : "—"
                        color: Theme.surfaceVariantText
                        font.pixelSize: Theme.fontSizeSmall
                        width: 60
                        horizontalAlignment: Text.AlignRight
                    }
                    StyledText {
                        text: (Number(modelData.calls) || 0).toLocaleString()
                        color: Theme.surfaceVariantText
                        font.pixelSize: Theme.fontSizeSmall
                        width: 60
                        horizontalAlignment: Text.AlignRight
                    }
                }
            }
        }
    }

    Component {
        id: trendView
        Column {
            width: parent ? parent.width : 0
            spacing: Theme.spacingXS
            StyledText {
                visible: root.trendModel.length === 0
                text: "Not enough history yet"
                color: Theme.surfaceVariantText
                font.pixelSize: Theme.fontSizeSmall
            }
            Repeater {
                model: root.trendModel
                Row {
                    required property var modelData
                    width: parent ? parent.width : 0
                    StyledText {
                        text: modelData.date ?? ""
                        color: Theme.surfaceText
                        font.pixelSize: Theme.fontSizeSmall
                        width: parent.width - 150
                    }
                    StyledText {
                        text: root.fmtCost(modelData.cost)
                        color: Theme.surfaceText
                        font.pixelSize: Theme.fontSizeSmall
                        width: 80
                        horizontalAlignment: Text.AlignRight
                    }
                    StyledText {
                        text: (Number(modelData.calls) || 0).toLocaleString() + " calls"
                        color: Theme.surfaceVariantText
                        font.pixelSize: Theme.fontSizeSmall
                        width: 70
                        horizontalAlignment: Text.AlignRight
                    }
                }
            }
        }
    }

    Component {
        id: forecastView
        Column {
            width: parent ? parent.width : 0
            spacing: Theme.spacingXS
            StyledText {
                visible: root.forecastModel === null
                text: "Need at least 3 days of history"
                color: Theme.surfaceVariantText
                font.pixelSize: Theme.fontSizeSmall
            }
            Repeater {
                model: root.forecastModel ? [
                    { label: "7-day avg", value: root.fmtCost(root.forecastModel.avg) },
                    { label: "Yesterday", value: root.forecastModel.yesterday !== null ? root.fmtCost(root.forecastModel.yesterday) : "-" },
                    { label: "Day-over-day", value: (root.forecastModel.dod > 0 ? "+" : "") + root.forecastModel.dod.toFixed(1) + "%" },
                    { label: "Month projection", value: root.fmtCost(root.forecastModel.monthProjection) },
                    { label: "Days elapsed", value: root.forecastModel.dayOfMonth + " of " + root.forecastModel.daysInMonth }
                ] : []
                Row {
                    required property var modelData
                    width: parent ? parent.width : 0
                    StyledText {
                        text: modelData.label
                        color: Theme.surfaceVariantText
                        font.pixelSize: Theme.fontSizeSmall
                        width: parent.width - 120
                    }
                    StyledText {
                        text: modelData.value
                        color: Theme.surfaceText
                        font.pixelSize: Theme.fontSizeSmall
                        width: 120
                        horizontalAlignment: Text.AlignRight
                    }
                }
            }
        }
    }

    Component {
        id: pulseView
        Column {
            width: parent ? parent.width : 0
            spacing: Theme.spacingS

            StyledText {
                text: "Pulse"
                color: Theme.surfaceVariantText
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Font.DemiBold
            }
            Row {
                width: parent.width
                spacing: Theme.spacingS
                Repeater {
                    model: [
                        { value: root.fmtCost(root.currentData ? root.currentData.cost : 0), label: "cost" },
                        { value: (Number(root.currentData ? root.currentData.calls : 0) || 0).toLocaleString(), label: "calls" },
                        { value: (Number(root.currentData ? root.currentData.cacheHitPercent : 0) || 0).toFixed(0) + "%", label: "cache hit" }
                    ]
                    StyledRect {
                        required property var modelData
                        width: (parent.width - 2 * Theme.spacingS) / 3
                        height: 52
                        radius: Theme.cornerRadius
                        color: Theme.withAlpha(Theme.surfaceContainer, 0.6)
                        Column {
                            anchors.centerIn: parent
                            spacing: 2
                            StyledText {
                                text: modelData.value
                                color: Theme.surfaceText
                                font.pixelSize: Theme.fontSizeMedium
                                font.weight: Font.Bold
                                anchors.horizontalCenter: parent.horizontalCenter
                            }
                            StyledText {
                                text: modelData.label
                                color: Theme.surfaceVariantText
                                font.pixelSize: Theme.fontSizeSmall
                                anchors.horizontalCenter: parent.horizontalCenter
                            }
                        }
                    }
                }
            }

            StyledText {
                visible: root.pulseModel !== null
                text: "Last 7 days"
                color: Theme.surfaceVariantText
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Font.DemiBold
            }
            Repeater {
                model: root.pulseModel ? [
                    { label: "Total spend", value: root.fmtCost(root.pulseModel.totalCost) },
                    { label: "Total calls", value: root.pulseModel.totalCalls.toLocaleString() },
                    { label: "Peak day", value: root.pulseModel.peakDate + "  " + root.fmtCost(root.pulseModel.peakCost) }
                ] : []
                Row {
                    required property var modelData
                    width: parent ? parent.width : 0
                    StyledText {
                        text: modelData.label
                        color: Theme.surfaceVariantText
                        font.pixelSize: Theme.fontSizeSmall
                        width: parent.width - 160
                    }
                    StyledText {
                        text: modelData.value
                        color: Theme.surfaceText
                        font.pixelSize: Theme.fontSizeSmall
                        width: 160
                        horizontalAlignment: Text.AlignRight
                    }
                }
            }
        }
    }

    Component {
        id: statsView
        Column {
            width: parent ? parent.width : 0
            spacing: Theme.spacingXS
            StyledText {
                text: "Stats"
                color: Theme.surfaceVariantText
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Font.DemiBold
            }
            Repeater {
                model: {
                    const s = root.statsModel;
                    const rows = [
                        { label: "Favorite model", value: s.favModel },
                        { label: "Active days", value: String(s.activeDays) },
                        { label: "Current streak", value: s.streak + " days" }
                    ];
                    if (s.peakDate) rows.push({ label: "Peak day", value: s.peakDate + "  " + root.fmtCost(s.peakCost) });
                    return rows;
                }
                Row {
                    required property var modelData
                    width: parent ? parent.width : 0
                    StyledText {
                        text: modelData.label
                        color: Theme.surfaceVariantText
                        font.pixelSize: Theme.fontSizeSmall
                        width: parent.width - 160
                    }
                    StyledText {
                        text: modelData.value
                        color: Theme.surfaceText
                        font.pixelSize: Theme.fontSizeSmall
                        width: 160
                        horizontalAlignment: Text.AlignRight
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }
}
