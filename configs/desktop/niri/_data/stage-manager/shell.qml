import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    id: root

    // Design tokens shared across the shelf surface, cards, and motion
    readonly property color shelfBackground: Qt.rgba(24 / 255, 24 / 255, 28 / 255, 0.78)
    readonly property color shelfBorder: Qt.rgba(1, 1, 1, 0.12)
    readonly property color hoverFill: Qt.rgba(1, 1, 1, 0.06)
    readonly property color activeFill: Qt.rgba(1, 1, 1, 0.10)
    readonly property color accentColor: "#4c9aff"
    readonly property color textPrimary: "#f5f5f7"
    readonly property color textSecondary: "#b0b3bc"
    readonly property color urgentColor: "#ff5c5c"
    readonly property color closeSurface: Qt.rgba(1, 1, 1, 0.14)

    readonly property int shelfWidth: 176
    readonly property int edgeGap: 6
    readonly property int sensorWidth: 8
    readonly property int shelfPadding: 8
    readonly property int shelfRadius: 16
    readonly property int borderWidth: 1
    // inner = max(0, outer - gap - border)
    readonly property int cardRadius: Math.max(0, shelfRadius - shelfPadding - borderWidth)
    readonly property int cardHeight: 68
    readonly property int cardSpacing: 8
    readonly property int iconSize: 28
    readonly property int pinnedExclusiveZone: shelfWidth + edgeGap * 2

    readonly property int motionFast: 80
    readonly property int motionFastExit: 60
    readonly property int motionSlow: 240
    readonly property int motionSlowExit: 160

    readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR") || ""
    readonly property string modeFilePath: runtimeDir !== "" ? runtimeDir + "/niri-stage-manager-mode" : ""
    readonly property string desktopTriggerPath: runtimeDir !== "" ? runtimeDir + "/niri-stage-manager-desktop" : ""

    property string mode: "auto"
    property var stagesByOutput: ({})
    property bool desktopTriggerReady: false

    function applyMode(raw) {
        const cleaned = (raw || "").trim()
        root.mode = (cleaned === "pinned" || cleaned === "hidden" || cleaned === "auto") ? cleaned : "auto"
    }

    function sendBridgeCommand(action, windowId) {
        bridge.write(action + " " + windowId + "\n")
    }

    function resolveIcon(appId) {
        if (!appId) {
            return ""
        }
        const entry = DesktopEntries.heuristicLookup(appId)
        if (entry && entry.icon) {
            const path = Quickshell.iconPath(entry.icon, true)
            if (path) {
                return path
            }
        }
        return Quickshell.iconPath(appId, true)
    }

    FileView {
        id: modeFile
        path: root.modeFilePath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.applyMode(text())
        onLoadFailed: root.applyMode("auto")
    }

    FileView {
        id: desktopTriggerFile
        path: root.desktopTriggerPath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            if (!root.desktopTriggerReady) {
                root.desktopTriggerReady = true
                return
            }
            root.sendBridgeCommand("desktop-toggle", "*")
        }
        onLoadFailed: root.desktopTriggerReady = true
    }

    Process {
        id: bridge
        running: true
        stdinEnabled: true
        command: ["python3", Quickshell.shellPath("niri-stage-bridge.py")]

        stdout: SplitParser {
            onRead: line => {
                try {
                    const data = JSON.parse(line)
                    root.stagesByOutput = (data.stagesByOutput && typeof data.stagesByOutput === "object") ? data.stagesByOutput : ({})
                } catch (e) {
                }
            }
        }

        onExited: restartTimer.start()
    }

    Timer {
        id: restartTimer
        interval: 1000
        repeat: false
        onTriggered: bridge.running = true
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: desktopBackdrop
            required property var modelData

            screen: modelData
            color: "transparent"

            anchors {
                left: true
                right: true
                top: true
                bottom: true
            }

            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: 0
            WlrLayershell.layer: WlrLayer.Bottom
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            WlrLayershell.namespace: "niri-desktop-click"

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton
                onClicked: root.sendBridgeCommand("desktop", desktopBackdrop.modelData.name || "*")
            }
        }
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: panel
            required property var modelData

            screen: modelData
            visible: root.mode !== "hidden"
            color: "transparent"

            property bool edgeHovered: false
            property bool shelfHovered: false
            property int hoveredIndex: -1
            readonly property var stages: {
                const name = modelData ? modelData.name : ""
                if (name && root.stagesByOutput && Array.isArray(root.stagesByOutput[name])) {
                    return root.stagesByOutput[name]
                }
                return []
            }
            readonly property bool isShelfOpen: root.mode === "pinned" || (root.mode === "auto" && (edgeHovered || shelfHovered))

            Connections {
                target: root
                function onModeChanged() {
                    if (root.mode !== "auto") {
                        panel.edgeHovered = false
                        panel.shelfHovered = false
                        panel.hoveredIndex = -1
                    }
                }
            }

            Timer {
                id: collapseTimer
                interval: 120
                repeat: false
                onTriggered: {
                    if (!sensorArea.containsMouse && !shelfHover.hovered) {
                        panel.edgeHovered = false
                        panel.shelfHovered = false
                        panel.hoveredIndex = -1
                    }
                }
            }

            anchors {
                left: true
                top: true
                bottom: true
            }

            margins {
                left: 0
                top: 8
                bottom: 8
            }

            implicitWidth: root.shelfWidth + root.edgeGap
            exclusionMode: ExclusionMode.Normal
            exclusiveZone: root.mode === "pinned" ? root.pinnedExclusiveZone : 0
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.namespace: "niri-stage-manager"

            mask: Region {
                item: sensorStrip

                Region {
                    item: panel.isShelfOpen ? shelfZone : null
                }
            }

            BackgroundEffect.blurRegion: Region {
                item: panel.isShelfOpen ? shelf : null
            }

            Item {
                id: sensorStrip
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: root.sensorWidth

                MouseArea {
                    id: sensorArea
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.NoButton
                    onEntered: {
                        if (root.mode === "auto") {
                            collapseTimer.stop()
                            panel.edgeHovered = true
                        }
                    }
                    onExited: {
                        if (root.mode === "auto") {
                            collapseTimer.restart()
                        }
                    }
                }
            }

            Item {
                id: shelfZone
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: root.edgeGap + root.shelfWidth
                height: Math.min(parent.height, Math.max(88, cardList.contentHeight + root.shelfPadding * 2))

                HoverHandler {
                    id: shelfHover
                    onHoveredChanged: {
                        if (root.mode !== "auto") {
                            return
                        }
                        if (hovered) {
                            collapseTimer.stop()
                            panel.shelfHovered = true
                        } else {
                            collapseTimer.restart()
                        }
                    }
                }

                Rectangle {
                    id: shelf
                    y: 0
                    x: panel.isShelfOpen ? root.edgeGap : -(root.shelfWidth + root.edgeGap * 2)
                    width: root.shelfWidth
                    height: parent.height
                    radius: root.shelfRadius
                    color: root.shelfBackground
                    border.width: root.borderWidth
                    border.color: root.shelfBorder
                    opacity: panel.isShelfOpen ? 1.0 : 0.0
                    clip: true

                    Behavior on x {
                        NumberAnimation {
                            duration: panel.isShelfOpen ? root.motionSlow : root.motionSlowExit
                            easing.type: panel.isShelfOpen ? Easing.OutCubic : Easing.InOutQuad
                        }
                    }

                    Behavior on opacity {
                        NumberAnimation {
                            duration: panel.isShelfOpen ? root.motionSlow : root.motionSlowExit
                            easing.type: panel.isShelfOpen ? Easing.OutCubic : Easing.InOutQuad
                        }
                    }

                    Text {
                        anchors.centerIn: parent
                        visible: panel.stages.length === 0
                        text: "No background stages"
                        color: root.textSecondary
                        font.pixelSize: 11
                        horizontalAlignment: Text.AlignHCenter
                        width: parent.width - root.shelfPadding * 2
                        wrapMode: Text.WordWrap
                    }

                    ListView {
                        id: cardList
                        anchors.fill: parent
                        anchors.margins: root.shelfPadding
                        spacing: root.cardSpacing
                        clip: true
                        interactive: contentHeight > height
                        model: panel.stages

                        // Single gliding highlight avoids blinking when crossing gaps between cards
                        Rectangle {
                            id: hoverHighlight
                            parent: cardList.contentItem
                            z: -1
                            width: cardList.width
                            height: root.cardHeight
                            radius: root.cardRadius
                            color: root.hoverFill
                            readonly property bool isActive: panel.hoveredIndex >= 0 && panel.hoveredIndex < cardList.count
                            opacity: isActive ? 1.0 : 0.0
                            y: panel.hoveredIndex >= 0 ? panel.hoveredIndex * (root.cardHeight + root.cardSpacing) : 0

                            Behavior on y {
                                NumberAnimation {
                                    duration: root.motionFast
                                    easing.type: Easing.OutCubic
                                }
                            }

                            Behavior on opacity {
                                NumberAnimation {
                                    duration: hoverHighlight.isActive ? root.motionFast : root.motionFastExit
                                    easing.type: Easing.InOutQuad
                                }
                            }
                        }

                        delegate: Item {
                            id: card
                            required property int index
                            required property var modelData

                            width: cardList.width
                            height: root.cardHeight

                            readonly property bool isHovered: panel.hoveredIndex === index
                            readonly property string iconSource: root.resolveIcon(modelData.appId)

                            Rectangle {
                                anchors.fill: parent
                                radius: root.cardRadius
                                color: cardMouseArea.pressed ? root.activeFill : "transparent"
                                border.width: modelData.urgent ? 1 : 0
                                border.color: modelData.urgent ? root.urgentColor : "transparent"

                                Behavior on color {
                                    ColorAnimation {
                                        duration: root.motionFast
                                    }
                                }
                            }

                            MouseArea {
                                id: cardMouseArea
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                                cursorShape: Qt.PointingHandCursor
                                onEntered: panel.hoveredIndex = card.index
                                onExited: {
                                    if (panel.hoveredIndex === card.index && !closeMouseArea.containsMouse) {
                                        panel.hoveredIndex = -1
                                    }
                                }
                                onClicked: mouse => {
                                    if (mouse.button === Qt.MiddleButton) {
                                        root.sendBridgeCommand("close", card.modelData.windowId)
                                    } else if (mouse.modifiers & Qt.ShiftModifier) {
                                        root.sendBridgeCommand("pull", card.modelData.windowId)
                                    } else {
                                        root.sendBridgeCommand("focus", card.modelData.windowId)
                                    }
                                }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                anchors.topMargin: 8
                                anchors.bottomMargin: 8
                                spacing: 8

                                Item {
                                    Layout.preferredWidth: root.iconSize
                                    Layout.preferredHeight: root.iconSize
                                    Layout.alignment: Qt.AlignVCenter

                                    Image {
                                        anchors.fill: parent
                                        source: card.iconSource
                                        sourceSize.width: root.iconSize * 2
                                        sourceSize.height: root.iconSize * 2
                                        smooth: true
                                        visible: status === Image.Ready
                                    }

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: 6
                                        color: root.accentColor
                                        opacity: 0.22
                                        visible: card.iconSource === ""
                                    }

                                    Text {
                                        anchors.centerIn: parent
                                        visible: card.iconSource === ""
                                        text: (card.modelData.appLabel || "A").slice(0, 1).toUpperCase()
                                        color: root.textPrimary
                                        font.pixelSize: 12
                                        font.weight: Font.DemiBold
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignVCenter
                                    spacing: 2

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 4

                                        Text {
                                            Layout.fillWidth: true
                                            text: card.modelData.appLabel || "App"
                                            textFormat: Text.PlainText
                                            color: root.textPrimary
                                            font.pixelSize: 12
                                            font.weight: Font.DemiBold
                                            elide: Text.ElideRight
                                        }

                                        Rectangle {
                                            visible: (card.modelData.count || 0) > 1
                                            radius: 8
                                            color: root.activeFill
                                            implicitWidth: Math.max(16, countLabel.implicitWidth + 8)
                                            implicitHeight: 16

                                            Text {
                                                id: countLabel
                                                anchors.centerIn: parent
                                                text: String(card.modelData.count)
                                                color: root.textPrimary
                                                font.pixelSize: 10
                                                font.weight: Font.Medium
                                            }
                                        }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: card.modelData.title || ""
                                        textFormat: Text.PlainText
                                        color: root.textSecondary
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        visible: !card.modelData.sameWorkspace && (card.modelData.workspace || "") !== ""
                                        text: card.modelData.workspace
                                        textFormat: Text.PlainText
                                        color: card.modelData.urgent ? root.urgentColor : root.accentColor
                                        font.pixelSize: 10
                                        elide: Text.ElideRight
                                    }
                                }
                            }

                            Rectangle {
                                id: closeButton
                                anchors.top: parent.top
                                anchors.right: parent.right
                                anchors.margins: 4
                                width: 18
                                height: 18
                                radius: 9
                                color: closeMouseArea.containsMouse ? root.urgentColor : root.closeSurface
                                readonly property bool isShown: card.isHovered || closeMouseArea.containsMouse
                                opacity: isShown ? 1.0 : 0.0
                                visible: opacity > 0
                                z: 2

                                Behavior on opacity {
                                    NumberAnimation {
                                        duration: closeButton.isShown ? root.motionFast : root.motionFastExit
                                    }
                                }

                                Text {
                                    anchors.centerIn: parent
                                    text: "×"
                                    color: root.textPrimary
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                }

                                MouseArea {
                                    id: closeMouseArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onEntered: panel.hoveredIndex = card.index
                                    onClicked: root.sendBridgeCommand("close", card.modelData.windowId)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
