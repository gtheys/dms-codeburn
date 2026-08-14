import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import qs.Common
import qs.Widgets
import qs.Modules.Plugins

// AIDEV-NOTE: Ports every setting from codeburn/gnome/prefs.js. Display keys
// use DMS typed settings widgets; disabledProviders stays a CSV string to
// mirror the GNOME gsettings strv.
PluginSettings {
    id: root
    pluginId: "codeburn"

    // prefs.js provider list (17 entries — superset of the 7 auto-detected
    // in the popup, same asymmetry as the GNOME extension).
    readonly property var allProviders: [
        { id: "claude", label: "Claude" }, { id: "codex", label: "Codex" },
        { id: "copilot", label: "Copilot" }, { id: "cursor", label: "Cursor" },
        { id: "devin", label: "Devin" }, { id: "droid", label: "Droid" },
        { id: "gemini", label: "Gemini" }, { id: "goose", label: "Goose" },
        { id: "kilo-code", label: "Kilo Code" }, { id: "kiro", label: "Kiro" },
        { id: "kimi", label: "Kimi" }, { id: "openclaw", label: "OpenClaw" },
        { id: "opencode", label: "OpenCode" }, { id: "pi", label: "Pi" },
        { id: "qwen", label: "Qwen" }, { id: "roo-code", label: "Roo Code" },
        { id: "antigravity", label: "Antigravity" }
    ]

    property string disabledCsv: loadValue("disabledProviders", "")

    function isDisabled(id) {
        const parts = disabledCsv.split(",");
        for (let i = 0; i < parts.length; i++) {
            if (parts[i].trim() === id) return true;
        }
        return false;
    }

    function setProviderEnabled(id, enabled) {
        const parts = disabledCsv.split(",").map(s => s.trim()).filter(s => s.length > 0);
        const idx = parts.indexOf(id);
        if (enabled) {
            if (idx >= 0) parts.splice(idx, 1);
        } else {
            if (idx < 0) parts.push(id);
        }
        disabledCsv = parts.join(",");
        saveValue("disabledProviders", disabledCsv);
    }

    StyledText {
        text: "Display"
        font.pixelSize: Theme.fontSizeLarge
        font.weight: Font.Medium
        color: Theme.surfaceText
    }

    Column {
        spacing: Theme.spacingM
        anchors.left: parent.left
        anchors.right: parent.right

        SliderSetting {
            settingKey: "refreshInterval"
            label: "Refresh Interval"
            description: "Seconds between data refreshes."
            defaultValue: 30
            minimum: 5
            maximum: 300
            unit: "s"
        }

        ToggleSetting {
            settingKey: "compactMode"
            label: "Compact Mode"
            description: "Show only the flame icon in the bar, hide the cost label."
            defaultValue: false
        }

        ToggleSetting {
            settingKey: "showExactCosts"
            label: "Show Exact Costs"
            description: "Show full values like $2,655.23 instead of $2.7k."
            defaultValue: false
        }

        SelectionSetting {
            settingKey: "defaultPeriod"
            label: "Default Period"
            description: "Time period shown when the popup opens."
            options: [
                { label: "Today", value: "today" },
                { label: "7 Days", value: "week" },
                { label: "30 Days", value: "30days" },
                { label: "Month", value: "month" },
                { label: "6 Months", value: "all" }
            ]
            defaultValue: "today"
        }
    }

    StyledText {
        text: "Budget Alerts"
        font.pixelSize: Theme.fontSizeLarge
        font.weight: Font.Medium
        color: Theme.surfaceText
        topPadding: Theme.spacingL
    }

    Column {
        spacing: Theme.spacingM
        anchors.left: parent.left
        anchors.right: parent.right

        ToggleSetting {
            settingKey: "budgetAlertEnabled"
            label: "Enable Budget Alerts"
            description: "Show a warning in the popup when spending exceeds the threshold."
            defaultValue: false
        }

        StringSetting {
            settingKey: "budgetThreshold"
            label: "Daily Budget (USD)"
            description: "Set to 0 to disable."
            placeholder: "0"
            defaultValue: "0"
        }
    }

    StyledText {
        text: "Providers"
        font.pixelSize: Theme.fontSizeLarge
        font.weight: Font.Medium
        color: Theme.surfaceText
        topPadding: Theme.spacingL
    }

    StyledText {
        text: "Toggle providers on/off for cost accounting and the popup tab row."
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.surfaceVariantText
        wrapMode: Text.WordWrap
        anchors.left: parent.left
        anchors.right: parent.right
    }

    Column {
        spacing: Theme.spacingS
        anchors.left: parent.left
        anchors.right: parent.right

        Repeater {
            model: root.allProviders
            CheckBox {
                required property var modelData
                checked: !root.isDisabled(modelData.id)
                anchors.left: parent.left
                leftPadding: Theme.spacingS
                Material.accent: Theme.primary
                onToggled: root.setProviderEnabled(modelData.id, checked)

                Component.onCompleted: {
                    this.indicator.anchors.left = this.left
                    this.indicator.anchors.leftMargin = Theme.spacingM
                }

                contentItem: StyledText {
                    text: modelData.label
                    font.pixelSize: Theme.fontSizeMedium
                    color: Theme.surfaceText
                    leftPadding: parent.indicator.width + Theme.spacingM + Theme.spacingS
                    verticalAlignment: Text.AlignVCenter
                }
            }
        }
    }

    StyledText {
        text: "Advanced"
        font.pixelSize: Theme.fontSizeLarge
        font.weight: Font.Medium
        color: Theme.surfaceText
        topPadding: Theme.spacingL
    }

    Column {
        spacing: Theme.spacingM
        anchors.left: parent.left
        anchors.right: parent.right

        StringSetting {
            settingKey: "cliPath"
            label: "CodeBurn CLI Path"
            description: "Custom path to the codeburn executable. Leave empty to use PATH."
            placeholder: "codeburn"
            defaultValue: ""
        }
    }
}
