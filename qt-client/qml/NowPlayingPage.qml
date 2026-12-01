pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects
import QtMultimedia
import QtCore

// Full-window immersive player with album-driven flowing light backdrop,
// three switchable stage modes (vinyl, floating cover, lyrics theater),
// three flow styles (liquid, aurora, caustic), fade-masked synced lyrics,
// and glassmorphic similar recommendations.
Item {
    id: page
    required property Library library
    signal closeRequested()
    signal collectionChosen(var data)
    signal loginRequested()

    readonly property var track: library.currentTrack
    readonly property var lines: library.lyrics
    readonly property int activeLine: lyricIndex(library.playbackPosition)
    readonly property bool playing: library.media.playbackState === MediaPlayer.PlayingState && !library.playbackBusy
    readonly property bool instrumentalTrack: lines.length === 0
        || (lines.length === 1 && lines[0].time < 0 && String(lines[0].text || "").indexOf("纯音乐") >= 0)
    property bool followLyrics: true
    property string panel: "lyrics"

    // Persisted stage preferences
    property string stageMode: "vinyl"          // "vinyl" | "cover" | "theater" | "kinetic"
    property string flowStyle: "liquid"         // "liquid" | "aurora" | "caustic"
    property real flowSpeed: 1.0                // 0.55 | 1.0 | 1.75
    property bool showPulse: true
    property string kineticPreset: "auto"       // "auto" | 11 choreography keys
    property string kineticWeather: "auto"      // "auto" | "none" | "snow" | "rain" | "petals" | "embers" | "ink" | "cyber"
    property string kineticIntensity: "standard" // "soft" | "standard" | "intense"
    property bool kineticAutoFlow: true
    property bool kineticAutoHide: true
    property bool kineticTranslation: true
    property bool showApiDrawer: false

    // Auto-hide chrome state for pure immersive kinetic mode
    property bool chromeIdle: false
    property bool externalChromeHovered: false
    readonly property bool isKinetic: stageMode === "kinetic"
    readonly property bool chromePinned: topBarHover.hovered || flowPopup.opened || externalChromeHovered
    readonly property bool immersiveChromeHidden: visible && isKinetic && kineticAutoHide && chromeIdle && !chromePinned

    function wakeChrome() {
        chromeIdle = false
        if (visible && isKinetic && kineticAutoHide && !chromePinned)
            chromeIdleTimer.restart()
        else
            chromeIdleTimer.stop()
    }

    Timer {
        id: chromeIdleTimer
        interval: 2600
        onTriggered: {
            if (page.visible && page.isKinetic && page.kineticAutoHide && !page.chromePinned)
                page.chromeIdle = true
        }
    }

    onChromePinnedChanged: {
        if (chromePinned) {
            chromeIdle = false
            chromeIdleTimer.stop()
        } else if (visible && isKinetic && kineticAutoHide) {
            chromeIdleTimer.restart()
        }
    }
    onKineticAutoHideChanged: wakeChrome()

    Settings {
        category: "nowPlaying"
        property alias stageMode: page.stageMode
        property alias flowStyle: page.flowStyle
        property alias flowSpeed: page.flowSpeed
        property alias showPulse: page.showPulse
        property alias kineticPreset: page.kineticPreset
        property alias kineticWeather: page.kineticWeather
        property alias kineticIntensity: page.kineticIntensity
        property alias kineticAutoFlow: page.kineticAutoFlow
        property alias kineticAutoHide: page.kineticAutoHide
        property alias kineticTranslation: page.kineticTranslation
    }

    readonly property var qualityLabels: ({
        standard: "标准", higher: "较高", exhigh: "极高", lossless: "SQ 无损",
        hires: "Hi-Res", jyeffect: "高清臻音", sky: "沉浸环绕",
        dolby: "杜比全景声", vivid: "臻音全景", jymaster: "超清母带"
    })
    readonly property string qualityBadgeText: {
        const name = qualityLabels[library.currentQuality] || ""
        const codec = library.audioTrackInfo.codec || ""
        return [name, codec].filter(Boolean).join(" · ")
    }
    readonly property string effectiveFlowStyle: (isKinetic && kineticAutoFlow) ? kineticStage.recommendedFlowStyle : flowStyle
    readonly property string flowLabel: {
        switch (effectiveFlowStyle) {
        case "aurora":  return "极光绸带"
        case "caustic": return "棱镜光束"
        case "bokeh":   return "散景星尘"
        case "wave":    return "声浪山峦"
        case "nebula":  return "星云流光"
        default:        return "液态流光"
        }
    }

    function lyricIndex(position: real): int {
        if (!lines.length || lines[0].time < 0)
            return -1
        let low = 0
        let high = lines.length
        while (low < high) {
            const mid = Math.floor((low + high) / 2)
            if (lines[mid].time <= position)
                low = mid + 1
            else
                high = mid
        }
        return low - 1
    }

    function centerOnPlayback(animated) {
        if (!visible || !followLyrics || !lyrics.count)
            return
        const from = lyrics.contentY
        lyrics.positionViewAtIndex(Math.max(0, activeLine), ListView.Center)
        const to = lyrics.contentY
        lyricScroll.stop()
        if (animated !== true || Math.abs(to - from) > lyrics.height)
            return
        lyrics.contentY = from
        lyricScroll.from = from
        lyricScroll.to = to
        lyricScroll.start()
    }

    onActiveLineChanged: Qt.callLater(centerOnPlayback, true)
    onLinesChanged: {
        followLyrics = true
        if (visible && isKinetic)
            library.directCurrentTrack(false)
    }
    onStageModeChanged: {
        wakeChrome()
        if (visible && isKinetic)
            library.directCurrentTrack(false)
        Qt.callLater(centerOnPlayback)
    }
    onVisibleChanged: {
        if (visible) {
            followLyrics = true
            wakeChrome()
            library.loadCurrentLyrics()
            if (isKinetic)
                library.directCurrentTrack(false)
            if (panel === "similar")
                library.loadSimilar()
            Qt.callLater(centerOnPlayback)
        } else {
            chromeIdleTimer.stop()
            chromeIdle = false
        }
    }
    onPanelChanged: {
        if (panel === "similar")
            library.loadSimilar()
    }

    // Activate C++ real-time FFT / beat analyzer only while NowPlayingPage is visible
    Binding {
        target: page.library.analyzer
        property: "active"
        value: page.visible
    }

    // Observe pointer motion across the stage without interfering with child controls
    HoverHandler {
        enabled: page.visible && page.isKinetic
        onPointChanged: page.wakeChrome()
    }

    Connections {
        target: page.library
        enabled: page.visible
        function onQueueChanged() {
            page.library.loadCurrentLyrics()
            if (page.panel === "similar")
                page.library.loadSimilar()
        }
    }

    // Dynamic flowing fluid-light backdrop driven by real-time audio energy & beats
    FluidBackdrop {
        id: backdrop
        anchors.fill: parent
        source: page.track.art || ""
        playing: page.playing
        active: page.visible
        flowStyle: page.effectiveFlowStyle
        weatherEffect: page.isKinetic
            ? (page.kineticWeather === "auto" ? kineticStage.recommendedWeather : page.kineticWeather)
            : "none"
        sceneImageUrl: page.isKinetic ? kineticStage.activeSceneImageUrl : ""
        speed: page.flowSpeed
        deckCenterXRatio: (page.stageMode === "theater" || page.isKinetic) ? 0.50 : 0.28
        audioEnergy: page.library.analyzer ? page.library.analyzer.energy : 0
        audioBass: page.library.analyzer ? page.library.analyzer.bass : 0
        audioMid: page.library.analyzer ? page.library.analyzer.mid : 0
        audioHigh: page.library.analyzer ? page.library.analyzer.high : 0
        beatPulse: page.library.analyzer ? page.library.analyzer.beatPulse : 0
        audioBands: page.library.analyzer ? page.library.analyzer.bands : []
        kineticFocus: page.isKinetic
        reactivity: page.isKinetic
            ? (page.kineticIntensity === "soft" ? 0.65 : page.kineticIntensity === "intense" ? 1.38 : 1.02)
            : 0.45
    }

    // Swallow background mouse/wheel events so main pages underneath don't react
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onWheel: (wheel) => wheel.accepted = true
        onClicked: if (page.isKinetic) page.wakeChrome()
    }

    // =========================================================================
    // FULL-BLEED IMMERSIVE KINETIC LYRICS STAGE (MODE 4: "律动沉浸")
    // =========================================================================
    KineticLyricsStage {
        id: kineticStage
        anchors.fill: parent
        visible: page.isKinetic
        active: page.visible && page.isKinetic
        library: page.library
        playing: page.playing
        color1: backdrop.liveC1
        color2: backdrop.liveC2
        color3: backdrop.liveC3
        color4: backdrop.liveC4
        color5: backdrop.liveC5
        presetPreference: page.kineticPreset
        intensityMode: page.kineticIntensity
        showTranslation: page.kineticTranslation
        z: 2
    }

    // =========================================================================
    // TOP CHROME: Collapse + Drag Area + Flow Style Pill + Stage Mode + Window
    // =========================================================================
    Item {
        id: topBar
        anchors.left: parent.left
        anchors.right: parent.right
        y: page.immersiveChromeHidden ? -16 : 0
        height: 62
        z: 10
        opacity: page.immersiveChromeHidden ? 0.0 : 1.0
        enabled: !page.immersiveChromeHidden
        Behavior on opacity { NumberAnimation { duration: 360; easing.type: Easing.InOutCubic } }
        Behavior on y { NumberAnimation { duration: 360; easing.type: Easing.InOutCubic } }

        HoverHandler { id: topBarHover }

        // Draggable window title background
        Item {
            anchors.fill: parent
            TapHandler {
                onDoubleTapped: {
                    const win = page.Window.window
                    if (!win)
                        return
                    if (win.visibility === Window.Maximized)
                        win.showNormal()
                    else
                        win.showMaximized()
                }
            }
            DragHandler {
                target: null
                onActiveChanged: if (active && page.Window.window) page.Window.window.startSystemMove()
            }
        }

        // Collapse button (top-left glass square)
        AbstractButton {
            id: collapseBtn
            anchors.left: parent.left
            anchors.leftMargin: 24
            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: 36
            implicitHeight: 36
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            Accessible.name: "收起播放页"
            onClicked: page.closeRequested()
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            background: Rectangle {
                radius: 10
                color: collapseBtn.down ? "#36ffffff" : collapseBtn.hovered ? "#28ffffff" : "#18ffffff"
                border.color: "#26ffffff"
                border.width: 1
                Behavior on color { ColorAnimation { duration: 120 } }
            }
            contentItem: Symbol {
                anchors.centerIn: parent
                width: 16
                height: 16
                name: "down"
                tint: "#f2ffffff"
            }
            ToolTip.visible: hovered
            ToolTip.delay: 500
            ToolTip.text: "收起播放页 (Esc)"
        }

        // Center-left interactive ambient flow selector pill
        AbstractButton {
            id: flowPill
            anchors.centerIn: parent
            implicitHeight: 30
            implicitWidth: flowPillRow.implicitWidth + 24
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            Accessible.name: "动态光影设置"
            onClicked: flowPopup.opened ? flowPopup.close() : flowPopup.open()
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            background: Rectangle {
                radius: 15
                color: flowPopup.opened || flowPill.hovered ? "#2cffffff" : "#1c0e1018"
                border.color: flowPopup.opened ? "#52ffffff" : "#26ffffff"
                border.width: 1
                Behavior on color { ColorAnimation { duration: 140 } }
            }
            contentItem: RowLayout {
                id: flowPillRow
                anchors.centerIn: parent
                spacing: 8
                Rectangle {
                    width: 6
                    height: 6
                    radius: 3
                    color: page.playing ? Theme.accent : "#66ffffff"
                    Behavior on color { ColorAnimation { duration: 220 } }
                }
                Label {
                    text: {
                        if (!page.isKinetic)
                            return (page.playing ? "正在播放" : "已暂停") + " · " + page.flowLabel
                        const dir = page.library.director
                        if (dir && dir.enabled && (dir.status === "directing" || dir.status === "generating"))
                            return dir.statusText
                        if (dir && dir.enabled && dir.genre.length > 0)
                            return "AI · " + dir.genre + " · " + kineticStage.activeMoodLabel
                        return (page.playing ? kineticStage.activeMoodLabel : "已暂停") + " · " + page.flowLabel
                    }
                    color: "#e6ffffff"
                    font.pixelSize: 12
                }
                Symbol {
                    width: 11
                    height: 11
                    name: flowPopup.opened ? "up" : "down"
                    tint: "#b0ffffff"
                }
            }
        }

        // Frosted popover for Flow Style, Speed, Pulse & AI Kinetic Choreography Settings
        Popup {
            id: flowPopup
            x: flowPill.x + (flowPill.width - width) / 2
            y: flowPill.y + flowPill.height + 10
            width: page.isKinetic ? 386 : 332
            height: Math.min(popupFlick.contentHeight + 32, Math.max(360, page.height - 130))
            padding: 16
            closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
            background: Rectangle {
                radius: 14
                color: "#f0151722"
                border.color: "#2bffffff"
                border.width: 1
            }
            contentItem: Flickable {
                id: popupFlick
                clip: true
                contentWidth: width
                contentHeight: popupBody.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                ColumnLayout {
                    id: popupBody
                    width: popupFlick.width
                    spacing: 12

                // ---- Kinetic Mode Choreography & AI Director Controls ----
                ColumnLayout {
                    visible: page.isKinetic
                    Layout.fillWidth: true
                    spacing: 10

                    // AI Director Status & Controls Card
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: aiCardCol.implicitHeight + 20
                        radius: 11
                        color: "#16ffffff"
                        border.color: (page.library.director && page.library.director.enabled) ? "#42fc3d49" : "#1effffff"
                        border.width: 1

                        ColumnLayout {
                            id: aiCardCol
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 8

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                Rectangle {
                                    width: 7; height: 7; radius: 3.5
                                    color: {
                                        const st = page.library.director ? page.library.director.status : "idle"
                                        if (st === "ready") return "#5ce6a0"
                                        if (st === "directing" || st === "generating") return "#ffd166"
                                        if (st === "error") return "#ff6b6b"
                                        return "#77ffffff"
                                    }
                                }
                                Label {
                                    Layout.fillWidth: true
                                    text: page.library.director ? page.library.director.statusText : "AI 导演待命"
                                    color: "#f0ffffff"
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }
                                AbstractButton {
                                    id: regenBtn
                                    implicitHeight: 22
                                    implicitWidth: regenLbl.implicitWidth + 14
                                    visible: page.library.director && page.library.director.enabled
                                    hoverEnabled: true
                                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                                    onClicked: page.library.directCurrentTrack(true)
                                    background: Rectangle {
                                        radius: 6
                                        color: regenBtn.hovered ? "#2cffffff" : "#18ffffff"
                                        border.color: "#28ffffff"
                                        border.width: 1
                                    }
                                    contentItem: Label {
                                        id: regenLbl
                                        text: "重新编排"
                                        color: "#e6ffffff"
                                        font.pixelSize: 11
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                    }
                                }
                            }

                            Label {
                                Layout.fillWidth: true
                                visible: page.library.director && page.library.director.moodSummary.length > 0
                                text: page.library.director ? page.library.director.moodSummary : ""
                                color: "#a8ffffff"
                                font.pixelSize: 11
                                wrapMode: Text.Wrap
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Label {
                                    Layout.fillWidth: true
                                    text: "AI 分镜编排 (" + (page.library.director ? page.library.director.directorModel : "") + ")"
                                    color: "#dce0ec"
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                }
                                AbstractButton {
                                    implicitWidth: 38; implicitHeight: 20
                                    hoverEnabled: true
                                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                                    onClicked: if (page.library.director) {
                                        page.library.director.enabled = !page.library.director.enabled
                                        if (page.library.director.enabled)
                                            page.library.directCurrentTrack(false)
                                    }
                                    background: Rectangle {
                                        radius: 10
                                        color: (page.library.director && page.library.director.enabled) ? Theme.accent : "#2cffffff"
                                        Behavior on color { ColorAnimation { duration: 150 } }
                                        Rectangle {
                                            width: 14; height: 14; radius: 7; y: 3
                                            x: (page.library.director && page.library.director.enabled) ? parent.width - width - 3 : 3
                                            color: "#ffffff"
                                            Behavior on x { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                        }
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Label {
                                    Layout.fillWidth: true
                                    text: "AI 意境画卷背景 (" + (page.library.director ? page.library.director.imageModel : "") + ")"
                                    color: "#dce0ec"
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                }
                                AbstractButton {
                                    implicitWidth: 38; implicitHeight: 20
                                    hoverEnabled: true
                                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                                    onClicked: if (page.library.director) page.library.director.aiImagesEnabled = !page.library.director.aiImagesEnabled
                                    background: Rectangle {
                                        radius: 10
                                        color: (page.library.director && page.library.director.aiImagesEnabled) ? Theme.accent : "#2cffffff"
                                        Behavior on color { ColorAnimation { duration: 150 } }
                                        Rectangle {
                                            width: 14; height: 14; radius: 7; y: 3
                                            x: (page.library.director && page.library.director.aiImagesEnabled) ? parent.width - width - 3 : 3
                                            color: "#ffffff"
                                            Behavior on x { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                        }
                                    }
                                }
                            }

                            // Collapsible API endpoint & model override drawer
                            AbstractButton {
                                Layout.alignment: Qt.AlignLeft
                                implicitHeight: 20
                                implicitWidth: apiToggleLbl.implicitWidth + 8
                                hoverEnabled: true
                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                onClicked: page.showApiDrawer = !page.showApiDrawer
                                background: Item {}
                                contentItem: Label {
                                    id: apiToggleLbl
                                    text: page.showApiDrawer ? "▾ 收起 API / 模型配置" : "▸ 配置 API / 模型（默认已接入 xiaoyuapi）"
                                    color: "#8eb8ff"
                                    font.pixelSize: 11
                                }
                            }

                            ColumnLayout {
                                visible: page.showApiDrawer
                                Layout.fillWidth: true
                                spacing: 6

                                TextField {
                                    Layout.fillWidth: true
                                    placeholderText: "Base URL (如 https://chatapi.xiaoyu.ai/v1)"
                                    text: page.library.director ? page.library.director.baseUrl : ""
                                    color: "#ffffff"
                                    placeholderTextColor: "#66ffffff"
                                    font.pixelSize: 11
                                    background: Rectangle { radius: 6; color: "#1c000000"; border.color: "#28ffffff"; border.width: 1 }
                                    onEditingFinished: if (page.library.director) page.library.director.baseUrl = text
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    TextField {
                                        Layout.fillWidth: true
                                        placeholderText: "导演模型 (gemini-3.1-flash-lite)"
                                        text: page.library.director ? page.library.director.directorModel : ""
                                        color: "#ffffff"
                                        placeholderTextColor: "#66ffffff"
                                        font.pixelSize: 11
                                        background: Rectangle { radius: 6; color: "#1c000000"; border.color: "#28ffffff"; border.width: 1 }
                                        onEditingFinished: if (page.library.director) page.library.director.directorModel = text
                                    }
                                    TextField {
                                        Layout.fillWidth: true
                                        placeholderText: "生图模型 (gemini-3.1-flash-lite-image)"
                                        text: page.library.director ? page.library.director.imageModel : ""
                                        color: "#ffffff"
                                        placeholderTextColor: "#66ffffff"
                                        font.pixelSize: 11
                                        background: Rectangle { radius: 6; color: "#1c000000"; border.color: "#28ffffff"; border.width: 1 }
                                        onEditingFinished: if (page.library.director) page.library.director.imageModel = text
                                    }
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Label {
                            Layout.fillWidth: true
                            text: "意象环境粒子"
                            color: "#99ffffff"
                            font.pixelSize: 11
                            font.weight: Font.Medium
                        }
                        Label {
                            visible: page.kineticWeather === "auto"
                            text: "当前：" + (backdrop.weatherEffect === "snow" ? "飘雪"
                                : backdrop.weatherEffect === "rain" ? "斜雨"
                                : backdrop.weatherEffect === "petals" ? "落樱"
                                : backdrop.weatherEffect === "embers" ? "星火"
                                : backdrop.weatherEffect === "ink" ? "水墨"
                                : backdrop.weatherEffect === "cyber" ? "赛博网格" : "纯净")
                            color: "#d4ffffff"
                            font.pixelSize: 11
                        }
                    }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: 4
                        columnSpacing: 5
                        rowSpacing: 5
                        Repeater {
                            model: [
                                { key: "auto",   label: "随曲自动" },
                                { key: "none",   label: "关闭" },
                                { key: "snow",   label: "飘雪" },
                                { key: "rain",   label: "斜雨" },
                                { key: "petals", label: "落樱" },
                                { key: "embers", label: "星火" },
                                { key: "ink",    label: "水墨" },
                                { key: "cyber",  label: "赛博" }
                            ]
                            delegate: AbstractButton {
                                id: wOpt
                                required property var modelData
                                readonly property bool chosen: page.kineticWeather === modelData.key
                                Layout.fillWidth: true
                                implicitHeight: 28
                                hoverEnabled: true
                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                onClicked: page.kineticWeather = modelData.key
                                background: Rectangle {
                                    radius: 8
                                    color: wOpt.chosen ? "#3dffffff"
                                         : wOpt.hovered ? "#22ffffff" : "#12ffffff"
                                    border.color: wOpt.chosen ? "#66ffffff" : "#1cffffff"
                                    border.width: 1
                                }
                                contentItem: Label {
                                    text: wOpt.modelData.label
                                    color: wOpt.chosen ? "#ffffff" : "#cfd5e2"
                                    font.pixelSize: 11
                                    font.weight: wOpt.chosen ? Font.DemiBold : Font.Normal
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Label {
                            Layout.fillWidth: true
                            text: "歌词特效意境（11 种）"
                            color: "#99ffffff"
                            font.pixelSize: 11
                            font.weight: Font.Medium
                        }
                        Label {
                            visible: page.kineticPreset === "auto"
                            text: "当前：" + kineticStage.activeMoodLabel
                            color: "#d4ffffff"
                            font.pixelSize: 11
                        }
                    }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: 3
                        columnSpacing: 6
                        rowSpacing: 6
                        Repeater {
                            model: [
                                { key: "auto",         label: "智能自动" },
                                { key: "karaokePop",   label: "逐字弹跳" },
                                { key: "scatter",      label: "飞字聚散" },
                                { key: "pulseFlash",   label: "鼓点闪现" },
                                { key: "wave",         label: "声浪波纹" },
                                { key: "kineticSplit", label: "海报错落" },
                                { key: "typewriter",   label: "节奏敲击" },
                                { key: "vertical",     label: "竖排诗韵" },
                                { key: "mist",         label: "柔雾飘散" },
                                { key: "inkBloom",     label: "水墨晕染" },
                                { key: "glitchSlice",  label: "故障撕裂" },
                                { key: "echoTrail",    label: "迷幻重影" }
                            ]
                            delegate: AbstractButton {
                                id: moodOpt
                                required property var modelData
                                readonly property bool chosen: page.kineticPreset === modelData.key
                                Layout.fillWidth: true
                                implicitHeight: 31
                                hoverEnabled: true
                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                onClicked: page.kineticPreset = modelData.key
                                background: Rectangle {
                                    radius: 9
                                    color: moodOpt.chosen ? Theme.accent
                                         : moodOpt.hovered ? "#22ffffff" : "#12ffffff"
                                    border.color: moodOpt.chosen ? Theme.accent : "#1cffffff"
                                    border.width: 1
                                    Behavior on color { ColorAnimation { duration: 140 } }
                                }
                                contentItem: Label {
                                    text: moodOpt.modelData.label
                                    color: moodOpt.chosen ? "#ffffff" : "#d8dce8"
                                    font.pixelSize: 12
                                    font.weight: moodOpt.chosen ? Font.DemiBold : Font.Normal
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                            }
                        }
                    }

                    Label {
                        Layout.topMargin: 2
                        text: "律动强度"
                        color: "#99ffffff"
                        font.pixelSize: 11
                        font.weight: Font.Medium
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Repeater {
                            model: [
                                { key: "soft",     label: "柔和克制" },
                                { key: "standard", label: "标准均衡" },
                                { key: "intense",  label: "强劲冲击" }
                            ]
                            delegate: AbstractButton {
                                id: intOpt
                                required property var modelData
                                readonly property bool chosen: page.kineticIntensity === modelData.key
                                Layout.fillWidth: true
                                implicitHeight: 30
                                hoverEnabled: true
                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                onClicked: page.kineticIntensity = modelData.key
                                background: Rectangle {
                                    radius: 8
                                    color: intOpt.chosen ? "#36ffffff"
                                         : intOpt.hovered ? "#20ffffff" : "#10ffffff"
                                    border.color: intOpt.chosen ? "#55ffffff" : "#18ffffff"
                                    border.width: 1
                                }
                                contentItem: Label {
                                    text: intOpt.modelData.label
                                    color: intOpt.chosen ? "#ffffff" : "#c8ccd8"
                                    font.pixelSize: 12
                                    font.weight: intOpt.chosen ? Font.DemiBold : Font.Normal
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 1
                        color: "#1cffffff"
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Label {
                            Layout.fillWidth: true
                            text: "背景随歌曲意境自动切换"
                            color: "#dce0ec"
                            font.pixelSize: 12
                        }
                        AbstractButton {
                            implicitWidth: 42; implicitHeight: 22
                            hoverEnabled: true
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            onClicked: page.kineticAutoFlow = !page.kineticAutoFlow
                            background: Rectangle {
                                radius: 11
                                color: page.kineticAutoFlow ? Theme.accent : "#2cffffff"
                                Behavior on color { ColorAnimation { duration: 160 } }
                                Rectangle {
                                    width: 16; height: 16; radius: 8; y: 3
                                    x: page.kineticAutoFlow ? parent.width - width - 3 : 3
                                    color: "#ffffff"
                                    Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Label {
                            Layout.fillWidth: true
                            text: "鼠标静止自动隐藏顶底栏"
                            color: "#dce0ec"
                            font.pixelSize: 12
                        }
                        AbstractButton {
                            implicitWidth: 42; implicitHeight: 22
                            hoverEnabled: true
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            onClicked: page.kineticAutoHide = !page.kineticAutoHide
                            background: Rectangle {
                                radius: 11
                                color: page.kineticAutoHide ? Theme.accent : "#2cffffff"
                                Behavior on color { ColorAnimation { duration: 160 } }
                                Rectangle {
                                    width: 16; height: 16; radius: 8; y: 3
                                    x: page.kineticAutoHide ? parent.width - width - 3 : 3
                                    color: "#ffffff"
                                    Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Label {
                            Layout.fillWidth: true
                            text: "显示歌词翻译"
                            color: "#dce0ec"
                            font.pixelSize: 12
                        }
                        AbstractButton {
                            implicitWidth: 42; implicitHeight: 22
                            hoverEnabled: true
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            onClicked: page.kineticTranslation = !page.kineticTranslation
                            background: Rectangle {
                                radius: 11
                                color: page.kineticTranslation ? Theme.accent : "#2cffffff"
                                Behavior on color { ColorAnimation { duration: 160 } }
                                Rectangle {
                                    width: 16; height: 16; radius: 8; y: 3
                                    x: page.kineticTranslation ? parent.width - width - 3 : 3
                                    color: "#ffffff"
                                    Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                }
                            }
                        }
                    }

                    Rectangle {
                        visible: !page.kineticAutoFlow
                        Layout.fillWidth: true
                        Layout.preferredHeight: 1
                        color: "#1cffffff"
                    }
                }

                // ---- Backdrop Flow Style Controls (always shown outside kinetic, or when autoFlow is off) ----
                ColumnLayout {
                    visible: !page.isKinetic || !page.kineticAutoFlow
                    Layout.fillWidth: true
                    spacing: 12

                    Label {
                        text: "流动光影风格"
                        color: "#99ffffff"
                        font.pixelSize: 11
                        font.weight: Font.Medium
                    }
                    GridLayout {
                        Layout.fillWidth: true
                        columns: 3
                        columnSpacing: 6
                        rowSpacing: 6
                        Repeater {
                            model: [
                                { key: "liquid",  label: "液态流光" },
                                { key: "aurora",  label: "极光绸带" },
                                { key: "caustic", label: "棱镜光束" },
                                { key: "bokeh",   label: "散景星尘" },
                                { key: "wave",    label: "声浪山峦" },
                                { key: "nebula",  label: "星云流光" }
                            ]
                            delegate: AbstractButton {
                                id: styleOpt
                                required property var modelData
                                readonly property bool chosen: page.flowStyle === modelData.key
                                Layout.fillWidth: true
                                implicitHeight: 32
                                hoverEnabled: true
                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                onClicked: page.flowStyle = modelData.key
                                background: Rectangle {
                                    radius: 9
                                    color: styleOpt.chosen ? Theme.accent
                                         : styleOpt.hovered ? "#22ffffff" : "#12ffffff"
                                    border.color: styleOpt.chosen ? Theme.accent : "#1cffffff"
                                    border.width: 1
                                    Behavior on color { ColorAnimation { duration: 140 } }
                                }
                                contentItem: Label {
                                    text: styleOpt.modelData.label
                                    color: styleOpt.chosen ? "#ffffff" : "#d8dce8"
                                    font.pixelSize: 12
                                    font.weight: styleOpt.chosen ? Font.DemiBold : Font.Normal
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                            }
                        }
                    }

                    Label {
                        Layout.topMargin: 2
                        text: "光影流速"
                        color: "#99ffffff"
                        font.pixelSize: 11
                        font.weight: Font.Medium
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Repeater {
                            model: [
                                { val: 0.55, label: "舒缓" },
                                { val: 1.0,  label: "适中" },
                                { val: 1.75, label: "律动" }
                            ]
                            delegate: AbstractButton {
                                id: spdOpt
                                required property var modelData
                                readonly property bool chosen: Math.abs(page.flowSpeed - modelData.val) < 0.05
                                Layout.fillWidth: true
                                implicitHeight: 30
                                hoverEnabled: true
                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                onClicked: page.flowSpeed = modelData.val
                                background: Rectangle {
                                    radius: 8
                                    color: spdOpt.chosen ? "#36ffffff"
                                         : spdOpt.hovered ? "#20ffffff" : "#10ffffff"
                                    border.color: spdOpt.chosen ? "#55ffffff" : "#18ffffff"
                                    border.width: 1
                                }
                                contentItem: Label {
                                    text: spdOpt.modelData.label
                                    color: spdOpt.chosen ? "#ffffff" : "#c8ccd8"
                                    font.pixelSize: 12
                                    font.weight: spdOpt.chosen ? Font.DemiBold : Font.Normal
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    visible: !page.isKinetic
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: "#1cffffff"
                }

                RowLayout {
                    visible: !page.isKinetic
                    Layout.fillWidth: true
                    Label {
                        Layout.fillWidth: true
                        text: "唱盘律动光环"
                        color: "#dce0ec"
                        font.pixelSize: 12
                    }
                    AbstractButton {
                        id: pulseSwitch
                        implicitWidth: 42
                        implicitHeight: 22
                        hoverEnabled: true
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        onClicked: page.showPulse = !page.showPulse
                        background: Rectangle {
                            radius: 11
                            color: page.showPulse ? Theme.accent : "#2cffffff"
                            Behavior on color { ColorAnimation { duration: 160 } }
                            Rectangle {
                                width: 16
                                height: 16
                                radius: 8
                                y: 3
                                x: page.showPulse ? parent.width - width - 3 : 3
                                color: "#ffffff"
                                Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                            }
                        }
                    }
                }
                }
            }
        }

        // Right cluster: 3-Mode Stage Switcher + Window Controls
        RowLayout {
            anchors.right: parent.right
            anchors.rightMargin: 20
            anchors.verticalCenter: parent.verticalCenter
            spacing: 14

            Rectangle {
                implicitWidth: modeRow.implicitWidth + 6
                implicitHeight: 30
                radius: 15
                color: "#220e1018"
                border.color: "#24ffffff"
                border.width: 1
                RowLayout {
                    id: modeRow
                    anchors.centerIn: parent
                    spacing: 2
                    Repeater {
                        model: [
                            { key: "vinyl",   label: "黑胶唱片" },
                            { key: "cover",   label: "纯粹封面" },
                            { key: "theater", label: "歌词剧场" },
                            { key: "kinetic", label: "律动沉浸" }
                        ]
                        delegate: AbstractButton {
                            id: modeBtn
                            required property var modelData
                            readonly property bool chosen: page.stageMode === modelData.key
                            implicitHeight: 24
                            implicitWidth: modeCap.implicitWidth + 20
                            hoverEnabled: true
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            onClicked: page.stageMode = modelData.key
                            background: Rectangle {
                                radius: 12
                                color: modeBtn.chosen ? "#3dffffff"
                                     : modeBtn.hovered ? "#1affffff" : "transparent"
                                Behavior on color { ColorAnimation { duration: 140 } }
                            }
                            contentItem: Label {
                                id: modeCap
                                text: modeBtn.modelData.label
                                color: modeBtn.chosen ? "#ffffff" : "#b8ffffff"
                                font.pixelSize: 12
                                font.weight: modeBtn.chosen ? Font.DemiBold : Font.Normal
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }
                        }
                    }
                }
            }

            RowLayout {
                spacing: 0
                IconButton {
                    symbol: "minimize"
                    text: "最小化"
                    tint: "#c8ffffff"
                    onDark: true
                    iconSize: 15
                    onClicked: if (page.Window.window) page.Window.window.showMinimized()
                }
                IconButton {
                    symbol: page.Window.window && page.Window.window.visibility === Window.Maximized ? "restore" : "maximize"
                    text: page.Window.window && page.Window.window.visibility === Window.Maximized ? "还原" : "最大化"
                    tint: "#c8ffffff"
                    onDark: true
                    iconSize: 14
                    onClicked: {
                        const win = page.Window.window
                        if (!win)
                            return
                        if (win.visibility === Window.Maximized)
                            win.showNormal()
                        else
                            win.showMaximized()
                    }
                }
                IconButton {
                    symbol: "close"
                    text: "关闭"
                    tint: "#c8ffffff"
                    onDark: true
                    iconSize: 14
                    onClicked: if (page.Window.window) page.Window.window.close()
                }
            }
        }
    }

    // =========================================================================
    // MAIN STAGE CONTENT (Vinyl / Cover / Theater)
    // =========================================================================
    RowLayout {
        visible: !page.isKinetic
        anchors.fill: parent
        anchors.topMargin: 68
        anchors.bottomMargin: 94
        anchors.leftMargin: page.stageMode === "theater"
            ? Math.max(40, (parent.width - 780) / 2)
            : Math.max(36, parent.width * 0.065)
        anchors.rightMargin: page.stageMode === "theater"
            ? Math.max(40, (parent.width - 780) / 2)
            : Math.max(36, parent.width * 0.065)
        spacing: Math.max(36, parent.width * 0.05)

        // LEFT VISUAL DECK (Vinyl or Pure Floating Cover; hidden in Theater mode)
        Item {
            id: deck
            visible: page.stageMode !== "theater"
            Layout.fillHeight: true
            Layout.preferredWidth: Math.min(parent.width * 0.43, height)
            readonly property real discSize: Math.min(width, height) * 0.75

            // Ambient breathing pulse rings (2 staggered ripples while playing)
            Repeater {
                model: 2
                delegate: Rectangle {
                    id: ripple
                    required property int index
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: page.stageMode === "vinyl" ? deck.discSize * 0.04 : 0
                    width: deck.discSize
                    height: deck.discSize
                    radius: page.stageMode === "cover" ? 26 : width / 2
                    color: "transparent"
                    border.width: 1.2
                    border.color: Qt.rgba(1, 1, 1, 0.24)
                    visible: page.showPulse && page.visible
                    opacity: 0
                    scale: 0.96

                    SequentialAnimation {
                        running: page.visible && page.playing && page.showPulse
                        loops: Animation.Infinite
                        PauseAnimation { duration: ripple.index * 1700 }
                        ParallelAnimation {
                            NumberAnimation {
                                target: ripple
                                property: "scale"
                                from: 0.98
                                to: 1.36
                                duration: 3400
                                easing.type: Easing.OutQuad
                            }
                            SequentialAnimation {
                                NumberAnimation {
                                    target: ripple
                                    property: "opacity"
                                    from: 0
                                    to: 0.34
                                    duration: 420
                                    easing.type: Easing.OutQuad
                                }
                                NumberAnimation {
                                    target: ripple
                                    property: "opacity"
                                    from: 0.34
                                    to: 0
                                    duration: 2980
                                    easing.type: Easing.InQuad
                                }
                            }
                        }
                    }
                }
            }

            // -----------------------------------------------------------------
            // MODE 1: HIGH-CRAFT VINYL TURNTABLE + BRUSHED METALLIC TONEARM
            // -----------------------------------------------------------------
            Item {
                id: vinylAssembly
                visible: page.stageMode === "vinyl"
                anchors.centerIn: parent
                anchors.verticalCenterOffset: deck.discSize * 0.04
                width: deck.discSize
                height: deck.discSize
                scale: page.playing ? 1.0 : 0.965
                Behavior on scale { NumberAnimation { duration: 480; easing.type: Easing.OutCubic } }

                // Lightweight soft ambient drop shadow (pure GPU, zero MultiEffect blur overhead)
                Rectangle {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: 14
                    width: parent.width * 1.08
                    height: width
                    radius: width / 2
                    color: "#38000000"
                }
                Rectangle {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: 8
                    width: parent.width * 1.03
                    height: width
                    radius: width / 2
                    color: "#44000000"
                }

                // Frosted translucent glass outer halo ring
                Rectangle {
                    id: record
                    anchors.fill: parent
                    radius: width / 2
                    color: "#16ffffff"
                    border.color: "#30ffffff"
                    border.width: 1.2

                    // Vinyl disc with realistic grooves & diagonal specular sheen
                    Canvas {
                        id: vinylGrooves
                        anchors.fill: parent
                        anchors.margins: parent.width * 0.036
                        onWidthChanged: requestPaint()
                        onHeightChanged: requestPaint()
                        onPaint: {
                            const ctx = getContext("2d")
                            const w = width
                            const h = height
                            const cx = w / 2
                            const cy = h / 2
                            const r = Math.min(w, h) / 2
                            ctx.clearRect(0, 0, w, h)

                            // Matte black vinyl base
                            const baseG = ctx.createRadialGradient(cx, cy, r * 0.2, cx, cy, r)
                            baseG.addColorStop(0, "#0b0c10")
                            baseG.addColorStop(0.7, "#121319")
                            baseG.addColorStop(1, "#0a0b0f")
                            ctx.fillStyle = baseG
                            ctx.beginPath()
                            ctx.arc(cx, cy, r, 0, Math.PI * 2)
                            ctx.fill()

                            // Fine concentric micro-grooves
                            ctx.lineWidth = 0.8
                            for (let frac = 0.64; frac <= 0.96; frac += 0.028) {
                                ctx.strokeStyle = (Math.round(frac * 100) % 2 === 0)
                                    ? "rgba(255,255,255,0.055)" : "rgba(255,255,255,0.022)"
                                ctx.beginPath()
                                ctx.arc(cx, cy, r * frac, 0, Math.PI * 2)
                                ctx.stroke()
                            }

                            // Diagonal specular sheen wedges (top-right & bottom-left)
                            ctx.save()
                            ctx.beginPath()
                            ctx.arc(cx, cy, r - 1, 0, Math.PI * 2)
                            ctx.clip()

                            const sheen1 = ctx.createLinearGradient(0, 0, w, h)
                            sheen1.addColorStop(0, "rgba(255,255,255,0)")
                            sheen1.addColorStop(0.42, "rgba(255,255,255,0)")
                            sheen1.addColorStop(0.50, "rgba(255,255,255,0.11)")
                            sheen1.addColorStop(0.58, "rgba(255,255,255,0)")
                            sheen1.addColorStop(1, "rgba(255,255,255,0)")
                            ctx.fillStyle = sheen1
                            ctx.fillRect(0, 0, w, h)

                            const sheen2 = ctx.createLinearGradient(w, 0, 0, h)
                            sheen2.addColorStop(0, "rgba(255,255,255,0)")
                            sheen2.addColorStop(0.45, "rgba(255,255,255,0)")
                            sheen2.addColorStop(0.50, "rgba(255,255,255,0.07)")
                            sheen2.addColorStop(0.55, "rgba(255,255,255,0)")
                            sheen2.addColorStop(1, "rgba(255,255,255,0)")
                            ctx.fillStyle = sheen2
                            ctx.fillRect(0, 0, w, h)
                            ctx.restore()

                            // Outer rim edge highlight
                            ctx.strokeStyle = "rgba(255,255,255,0.13)"
                            ctx.lineWidth = 1.2
                            ctx.beginPath()
                            ctx.arc(cx, cy, r - 0.8, 0, Math.PI * 2)
                            ctx.stroke()
                        }

                        // Rotating circular album cover label with smooth turntable inertia
                        Item {
                            id: rotor
                            anchors.centerIn: parent
                            width: parent.width * 0.65
                            height: width
                            property real angularVelocity: 0
                            FrameAnimation {
                                running: page.visible && page.stageMode === "vinyl"
                                         && (page.playing || rotor.angularVelocity > 0.15)
                                onTriggered: {
                                    const target = page.playing ? 15.0 : 0.0
                                    rotor.angularVelocity += (target - rotor.angularVelocity) * Math.min(1, frameTime * 4.5)
                                    if (!page.playing && rotor.angularVelocity < 0.15)
                                        rotor.angularVelocity = 0
                                    rotor.rotation = (rotor.rotation + rotor.angularVelocity * frameTime) % 360
                                }
                            }
                            Rectangle {
                                anchors.fill: parent
                                radius: width / 2
                                color: "#0b0c10"
                                border.color: "#22ffffff"
                                border.width: 1
                            }
                            Cover {
                                anchors.fill: parent
                                anchors.margins: 4
                                round: true
                                source: page.track.art || ""
                            }
                        }

                        // Metallic spindle hub
                        Rectangle {
                            anchors.centerIn: parent
                            width: Math.max(12, parent.width * 0.052)
                            height: width
                            radius: width / 2
                            border.color: "#99000000"
                            border.width: 2.5
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: "#f4f7fc" }
                                GradientStop { position: 0.6; color: "#8890a0" }
                                GradientStop { position: 1.0; color: "#2d313c" }
                            }
                        }
                    }
                }

                // Brushed metallic tonearm pivoting gracefully onto the record
                Item {
                    id: tonearm
                    readonly property real armSpan: record.width * 0.54
                    x: record.width * 0.77
                    y: -record.width * 0.11
                    width: 1
                    height: 1
                    rotation: page.playing ? 12 : -15
                    Behavior on rotation { NumberAnimation { duration: 540; easing.type: Easing.OutCubic } }

                    Canvas {
                        id: armCanvas
                        readonly property real s: Math.max(120, tonearm.armSpan)
                        x: -s * 0.45
                        y: -s * 0.18
                        width: s * 0.9
                        height: s * 1.28
                        onWidthChanged: requestPaint()
                        onHeightChanged: requestPaint()
                        onPaint: {
                            const ctx = getContext("2d")
                            ctx.clearRect(0, 0, width, height)
                            const px = width * 0.50
                            const py = height * 0.14
                            const bendX = px - width * 0.08
                            const bendY = py + height * 0.46
                            const tipX = px - width * 0.22
                            const tipY = py + height * 0.67

                            // Drop shadow
                            ctx.save()
                            ctx.strokeStyle = "rgba(0,0,0,0.40)"
                            ctx.lineWidth = 7
                            ctx.lineCap = "round"
                            ctx.lineJoin = "round"
                            ctx.beginPath()
                            ctx.moveTo(px + 3, py + 6)
                            ctx.lineTo(bendX + 3, bendY + 6)
                            ctx.lineTo(tipX + 3, tipY + 6)
                            ctx.stroke()
                            ctx.restore()

                            // Metallic rod
                            const metalG = ctx.createLinearGradient(px - 10, py, tipX + 10, tipY)
                            metalG.addColorStop(0.0, "#f6f8fc")
                            metalG.addColorStop(0.45, "#bcc4d4")
                            metalG.addColorStop(1.0, "#6f7788")
                            ctx.strokeStyle = metalG
                            ctx.lineWidth = Math.max(4.5, width * 0.038)
                            ctx.lineCap = "round"
                            ctx.lineJoin = "round"
                            ctx.beginPath()
                            ctx.moveTo(px, py)
                            ctx.lineTo(bendX, bendY)
                            ctx.lineTo(tipX, tipY)
                            ctx.stroke()

                            // Cartridge / stylus head
                            ctx.save()
                            ctx.translate(tipX, tipY)
                            ctx.rotate(0.56)
                            const cw = Math.max(12, width * 0.095)
                            const ch = Math.max(22, width * 0.175)
                            const headG = ctx.createLinearGradient(-cw / 2, 0, cw / 2, ch)
                            headG.addColorStop(0, "#eef2f8")
                            headG.addColorStop(0.6, "#aeb7c7")
                            headG.addColorStop(1, "#6b7384")
                            ctx.fillStyle = headG
                            ctx.beginPath()
                            ctx.roundedRect(-cw / 2, -2, cw, ch, 3.5, 3.5)
                            ctx.fill()
                            ctx.fillStyle = "#232631"
                            ctx.fillRect(-cw * 0.22, ch * 0.22, cw * 0.44, ch * 0.36)
                            ctx.fillStyle = "#fc3d49"
                            ctx.beginPath()
                            ctx.arc(0, ch * 0.78, Math.max(1.8, cw * 0.14), 0, Math.PI * 2)
                            ctx.fill()
                            ctx.restore()

                            // Pivot gimbal base
                            const pr = Math.max(15, width * 0.13)
                            ctx.fillStyle = "rgba(255,255,255,0.14)"
                            ctx.strokeStyle = "rgba(255,255,255,0.24)"
                            ctx.lineWidth = 1
                            ctx.beginPath()
                            ctx.arc(px, py, pr * 1.38, 0, Math.PI * 2)
                            ctx.fill()
                            ctx.stroke()

                            const pivG = ctx.createRadialGradient(px - pr * 0.3, py - pr * 0.3, 1, px, py, pr)
                            pivG.addColorStop(0, "#ffffff")
                            pivG.addColorStop(0.55, "#b7c0cf")
                            pivG.addColorStop(1, "#4e5566")
                            ctx.fillStyle = pivG
                            ctx.beginPath()
                            ctx.arc(px, py, pr * 0.85, 0, Math.PI * 2)
                            ctx.fill()

                            ctx.fillStyle = "#292d38"
                            ctx.beginPath()
                            ctx.arc(px, py, pr * 0.28, 0, Math.PI * 2)
                            ctx.fill()
                        }
                    }
                }
            }

            // -----------------------------------------------------------------
            // MODE 2: PURE FLOATING COVER (Apple Music-inspired Lift & Glow)
            // -----------------------------------------------------------------
            Item {
                id: coverStage
                visible: page.stageMode === "cover"
                anchors.centerIn: parent
                width: deck.discSize * 0.98
                height: width
                scale: page.playing ? 1.02 : 0.90
                Behavior on scale { NumberAnimation { duration: 540; easing.type: Easing.OutCubic } }

                // Lightweight color-matched ambient halo + contact shadow (zero heavy per-frame blur)
                Rectangle {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: 10
                    width: parent.width * 1.12
                    height: width
                    radius: 34
                    color: backdrop.primaryAccent
                    opacity: page.playing ? 0.22 : 0.08
                    Behavior on opacity { NumberAnimation { duration: 480 } }
                }
                Rectangle {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: 14
                    width: parent.width * 1.04
                    height: width
                    radius: 26
                    color: "#4a000000"
                }

                Cover {
                    anchors.fill: parent
                    edge: 20
                    source: page.track.art || ""
                }

                // Subtle glass bevel rim
                Rectangle {
                    anchors.fill: parent
                    radius: 20
                    color: "transparent"
                    border.color: "#36ffffff"
                    border.width: 1
                }
            }
        }

        // =====================================================================
        // RIGHT COLUMN (OR FULL CENTERED STAGE IN THEATER MODE)
        // =====================================================================
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.maximumWidth: page.stageMode === "theater" ? 780 : 660
            spacing: 10

            // Compact centered header used in "theater" mode
            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: 2
                visible: page.stageMode === "theater"
                spacing: 14
                Cover {
                    Layout.preferredWidth: 50
                    Layout.preferredHeight: 50
                    edge: 10
                    source: page.track.art || ""
                }
                ColumnLayout {
                    spacing: 3
                    Label {
                        text: page.track.title || Qt.application.displayName
                        textFormat: Text.PlainText
                        color: "#ffffff"
                        font.pixelSize: 21
                        font.weight: Font.Bold
                        elide: Text.ElideRight
                        Layout.maximumWidth: 560
                    }
                    RowLayout {
                        spacing: 10
                        Label {
                            text: [page.track.artist, page.track.album].filter(Boolean).join(" · ")
                            textFormat: Text.PlainText
                            color: "#b8ffffff"
                            font.pixelSize: 12
                            elide: Text.ElideRight
                            Layout.maximumWidth: 460
                        }
                        Label {
                            visible: page.qualityBadgeText.length > 0
                            text: page.qualityBadgeText
                            color: "#f6ce7a"
                            font.pixelSize: 10
                            font.weight: Font.DemiBold
                            leftPadding: 6
                            rightPadding: 6
                            topPadding: 2
                            bottomPadding: 2
                            background: Rectangle {
                                radius: 5
                                color: "#22f6ce7a"
                                border.color: "#55f6ce7a"
                                border.width: 1
                            }
                        }
                    }
                }
            }

            // Standard left-aligned song header for Vinyl & Cover modes
            Label {
                Layout.fillWidth: true
                Layout.topMargin: 8
                visible: page.stageMode !== "theater"
                text: page.track.title || Qt.application.displayName
                textFormat: Text.PlainText
                color: "#ffffff"
                font.pixelSize: 28
                font.weight: Font.Bold
                elide: Text.ElideRight
            }
            RowLayout {
                Layout.fillWidth: true
                visible: page.stageMode !== "theater"
                spacing: 16
                Label {
                    Layout.maximumWidth: implicitWidth
                    Layout.fillWidth: true
                    visible: !!page.track.album
                    text: "专辑：" + (page.track.album || "")
                    textFormat: Text.PlainText
                    color: albumHover.hovered && page.track.albumId ? "#ffffff" : "#b4ffffff"
                    font.pixelSize: 13
                    elide: Text.ElideRight
                    HoverHandler { id: albumHover; cursorShape: page.track.albumId ? Qt.PointingHandCursor : Qt.ArrowCursor }
                    TapHandler {
                        enabled: !!page.track.albumId
                        onTapped: {
                            page.collectionChosen({ id: page.track.albumId, kind: "album", title: page.track.album, art: page.track.art })
                            page.closeRequested()
                        }
                    }
                }
                Label {
                    Layout.maximumWidth: implicitWidth
                    Layout.fillWidth: true
                    visible: !!page.track.artist
                    text: page.track.artist ? "歌手：" + page.track.artist : ""
                    textFormat: Text.PlainText
                    color: artistHover.hovered && page.track.artistId ? "#ffffff" : "#b4ffffff"
                    font.pixelSize: 13
                    elide: Text.ElideRight
                    HoverHandler { id: artistHover; cursorShape: page.track.artistId ? Qt.PointingHandCursor : Qt.ArrowCursor }
                    TapHandler {
                        enabled: !!page.track.artistId
                        onTapped: {
                            page.collectionChosen({ id: page.track.artistId, kind: "artist",
                                                    title: String(page.track.artist).split(" / ")[0], art: "" })
                            page.closeRequested()
                        }
                    }
                }
                Label {
                    visible: page.qualityBadgeText.length > 0
                    text: page.qualityBadgeText
                    color: "#f6ce7a"
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    leftPadding: 7
                    rightPadding: 7
                    topPadding: 2
                    bottomPadding: 2
                    background: Rectangle {
                        radius: 5
                        color: "#22f6ce7a"
                        border.color: "#55f6ce7a"
                        border.width: 1
                    }
                }
                Item { Layout.fillWidth: true }
            }

            // Frosted panel switcher: 歌词 | 相似推荐
            Rectangle {
                Layout.topMargin: 6
                Layout.alignment: page.stageMode === "theater" ? Qt.AlignHCenter : Qt.AlignLeft
                implicitWidth: switcher.implicitWidth + 6
                implicitHeight: 30
                radius: 15
                color: "#1cffffff"
                border.color: "#22ffffff"
                border.width: 1
                RowLayout {
                    id: switcher
                    anchors.centerIn: parent
                    spacing: 2
                    Repeater {
                        model: [{ key: "lyrics", label: "歌词" }, { key: "similar", label: "相似推荐" }]
                        delegate: AbstractButton {
                            id: choice
                            required property var modelData
                            readonly property bool chosen: page.panel === modelData.key
                            implicitHeight: 24
                            implicitWidth: caption.implicitWidth + 24
                            hoverEnabled: true
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            onClicked: page.panel = modelData.key
                            background: Rectangle {
                                radius: 12
                                color: choice.chosen ? "#3dffffff"
                                     : Theme.interactive("transparent", choice.hovered, choice.down, true)
                                Behavior on color { ColorAnimation { duration: 140 } }
                            }
                            contentItem: Label {
                                id: caption
                                text: choice.modelData.label
                                color: choice.chosen ? "#ffffff" : "#b8ffffff"
                                font.pixelSize: 12
                                font.weight: choice.chosen ? Font.DemiBold : Font.Normal
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }
                        }
                    }
                }
            }

            // Dynamic Lyrics / Instrumental Breathing State / Glass Similar Panel
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.topMargin: 8

                // Vertical soft fade mask for top & bottom edges of lyrics
                Rectangle {
                    id: lyricsFadeMask
                    anchors.fill: parent
                    visible: false
                    layer.enabled: true
                    gradient: Gradient {
                        GradientStop { position: 0.00; color: "#00ffffff" }
                        GradientStop { position: 0.14; color: "#ffffffff" }
                        GradientStop { position: 0.86; color: "#ffffffff" }
                        GradientStop { position: 1.00; color: "#00ffffff" }
                    }
                }

                Item {
                    anchors.fill: parent
                    visible: page.panel === "lyrics" && !page.instrumentalTrack && lyrics.count > 0
                    layer.enabled: true
                    layer.effect: MultiEffect {
                        maskEnabled: true
                        maskSource: lyricsFadeMask
                    }

                    ListView {
                        id: lyrics
                        anchors.fill: parent
                        model: page.lines
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        spacing: 8
                        onCountChanged: Qt.callLater(page.centerOnPlayback)
                        onMovementStarted: {
                            lyricScroll.stop()
                            page.followLyrics = false
                        }
                        NumberAnimation {
                            id: lyricScroll
                            target: lyrics
                            property: "contentY"
                            duration: 460
                            easing.type: Easing.OutCubic
                        }
                        onMovementEnded: resume.restart()
                        Timer {
                            id: resume
                            interval: 3000
                            onTriggered: {
                                page.followLyrics = true
                                page.centerOnPlayback(true)
                            }
                        }
                        header: Item { height: Math.max(0, lyrics.height * 0.44) }
                        footer: Item { height: Math.max(0, lyrics.height * 0.44) }
                        delegate: AbstractButton {
                            id: lyric
                            required property int index
                            required property var modelData
                            readonly property bool activeLine: index === page.activeLine
                            readonly property bool nearLine: Math.abs(index - page.activeLine) === 1
                            readonly property bool canJump: modelData.time >= 0
                                && page.library.canSeekPlayback && !page.library.playbackBusy
                            width: lyrics.width
                            leftPadding: 10
                            rightPadding: 10
                            topPadding: 9
                            bottomPadding: 9
                            hoverEnabled: true
                            HoverHandler { cursorShape: lyric.canJump ? Qt.PointingHandCursor : Qt.ArrowCursor }
                            Accessible.name: modelData.text
                            onClicked: {
                                if (canJump) {
                                    page.followLyrics = true
                                    page.library.seekPlayback(modelData.time)
                                }
                            }
                            background: Rectangle {
                                radius: 10
                                color: lyric.hovered && lyric.canJump ? "#18ffffff" : "transparent"
                                Behavior on color { ColorAnimation { duration: 140 } }
                            }
                            contentItem: ColumnLayout {
                                spacing: 4
                                transformOrigin: page.stageMode === "theater" ? Item.Center : Item.Left
                                scale: lyric.activeLine ? 1.06 : 1.0
                                Behavior on scale { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                                Label {
                                    Layout.fillWidth: true
                                    text: lyric.modelData.text
                                    textFormat: Text.PlainText
                                    wrapMode: Text.Wrap
                                    horizontalAlignment: page.stageMode === "theater" ? Text.AlignHCenter : Text.AlignLeft
                                    color: "#ffffff"
                                    opacity: lyric.activeLine ? 1.0 : lyric.hovered ? 0.90 : lyric.nearLine ? 0.62 : 0.36
                                    font.pixelSize: page.stageMode === "theater" ? 22 : 19
                                    font.weight: lyric.activeLine ? Font.Bold : Font.Medium
                                    Behavior on opacity { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                                }
                                Label {
                                    Layout.fillWidth: true
                                    visible: text.length > 0
                                    text: lyric.modelData.translation
                                    textFormat: Text.PlainText
                                    wrapMode: Text.Wrap
                                    horizontalAlignment: page.stageMode === "theater" ? Text.AlignHCenter : Text.AlignLeft
                                    color: "#ffffff"
                                    opacity: lyric.activeLine ? 0.84 : lyric.nearLine ? 0.46 : 0.28
                                    font.pixelSize: 13
                                    Behavior on opacity { NumberAnimation { duration: 260 } }
                                }
                            }
                        }
                    }
                }

                // Refined Instrumental / Loading / Error Breathing State
                ColumnLayout {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: page.stageMode === "theater" ? undefined : parent.left
                    anchors.horizontalCenter: page.stageMode === "theater" ? parent.horizontalCenter : undefined
                    visible: page.panel === "lyrics" && (page.instrumentalTrack || lyrics.count === 0)
                    spacing: 14

                    Row {
                        Layout.alignment: page.stageMode === "theater" ? Qt.AlignHCenter : Qt.AlignLeft
                        spacing: 5
                        height: 30
                        visible: !page.library.lyricsBusy && !page.library.lyricsError.length
                        Repeater {
                            model: [0, 180, 360, 520, 240, 420, 120]
                            delegate: Rectangle {
                                id: waveBar
                                required property int modelData
                                width: 3.5
                                height: 8
                                radius: 2
                                anchors.verticalCenter: parent.verticalCenter
                                color: "#e6ffffff"
                                opacity: page.playing ? 0.9 : 0.38
                                SequentialAnimation on height {
                                    running: page.visible && page.playing && page.panel === "lyrics"
                                             && (page.instrumentalTrack || lyrics.count === 0)
                                    loops: Animation.Infinite
                                    PauseAnimation { duration: waveBar.modelData }
                                    NumberAnimation { from: 7; to: 26; duration: 680; easing.type: Easing.InOutSine }
                                    NumberAnimation { from: 26; to: 7; duration: 680; easing.type: Easing.InOutSine }
                                }
                            }
                        }
                    }

                    Label {
                        Layout.alignment: page.stageMode === "theater" ? Qt.AlignHCenter : Qt.AlignLeft
                        text: page.library.lyricsBusy ? "正在加载歌词…"
                            : page.library.lyricsError.length ? "歌词加载失败"
                            : "纯音乐，请静心欣赏"
                        color: "#f2ffffff"
                        font.pixelSize: 22
                        font.weight: Font.DemiBold
                    }
                    Label {
                        Layout.alignment: page.stageMode === "theater" ? Qt.AlignHCenter : Qt.AlignLeft
                        visible: !page.library.lyricsBusy && !page.library.lyricsError.length
                        text: "可点击顶部光影胶囊切换流动氛围，或浏览「相似推荐」"
                        color: "#8cffffff"
                        font.pixelSize: 13
                    }
                }

                // Glassmorphic Similar Recommendations Panel
                Flickable {
                    anchors.fill: parent
                    visible: page.panel === "similar"
                    clip: true
                    contentHeight: similar.implicitHeight + 12
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: ScrollBar {}
                    ColumnLayout {
                        id: similar
                        width: parent.width
                        spacing: 14
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: lists.implicitHeight + 28
                            visible: page.library.similarPlaylists.length > 0
                            radius: 14
                            color: "#18ffffff"
                            border.color: "#22ffffff"
                            border.width: 1
                            ColumnLayout {
                                id: lists
                                anchors.fill: parent
                                anchors.margins: 15
                                spacing: 10
                                Label { text: "相关歌单"; color: "#ffffff"; font.pixelSize: 15; font.weight: Font.DemiBold }
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12
                                    Repeater {
                                        model: page.library.similarPlaylists.slice(0, 3)
                                        delegate: AbstractButton {
                                            id: list
                                            required property var modelData
                                            Layout.fillWidth: true
                                            Layout.preferredWidth: 1
                                            Layout.preferredHeight: width + 34
                                            hoverEnabled: true
                                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                                            onClicked: {
                                                page.collectionChosen(modelData)
                                                page.closeRequested()
                                            }
                                            background: Item {}
                                            contentItem: ColumnLayout {
                                                spacing: 6
                                                Cover {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: width
                                                    edge: 10
                                                    source: list.modelData.art
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: list.modelData.title
                                                    textFormat: Text.PlainText
                                                    color: list.hovered ? "#ffffff" : "#d8ffffff"
                                                    font.pixelSize: 12
                                                    elide: Text.ElideRight
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: songsBox.implicitHeight + 28
                            visible: page.library.similarSongs.length > 0
                            radius: 14
                            color: "#18ffffff"
                            border.color: "#22ffffff"
                            border.width: 1
                            ColumnLayout {
                                id: songsBox
                                anchors.fill: parent
                                anchors.margins: 15
                                spacing: 4
                                RowLayout {
                                    spacing: 10
                                    Label { text: "相似歌曲"; color: "#ffffff"; font.pixelSize: 15; font.weight: Font.DemiBold }
                                    PillButton {
                                        implicitHeight: 24
                                        leftPadding: 10
                                        symbol: "play"
                                        text: "播放全部"
                                        onClicked: page.library.playAll(page.library.similarSongs)
                                    }
                                }
                                Repeater {
                                    model: page.library.similarSongs
                                    delegate: AbstractButton {
                                        id: song
                                        required property int index
                                        required property var modelData
                                        Layout.fillWidth: true
                                        implicitHeight: 50
                                        hoverEnabled: true
                                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                                        onClicked: page.library.playCollection(page.library.similarSongs, index)
                                        background: Rectangle {
                                            radius: 9
                                            color: song.hovered ? "#1effffff" : "transparent"
                                            Behavior on color { ColorAnimation { duration: 120 } }
                                        }
                                        contentItem: RowLayout {
                                            spacing: 11
                                            Cover {
                                                Layout.preferredWidth: 38
                                                Layout.preferredHeight: 38
                                                Layout.leftMargin: 4
                                                edge: 7
                                                source: song.modelData.art
                                            }
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: song.modelData.title
                                                    textFormat: Text.PlainText
                                                    color: "#ffffff"
                                                    font.pixelSize: 13
                                                    font.weight: Font.Medium
                                                    elide: Text.ElideRight
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: song.modelData.artist
                                                    textFormat: Text.PlainText
                                                    color: "#a8ffffff"
                                                    font.pixelSize: 11
                                                    elide: Text.ElideRight
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        Label {
                            visible: page.library.similarSongs.length === 0 && page.library.similarPlaylists.length === 0
                            text: "暂无相似推荐"
                            color: "#a8ffffff"
                            font.pixelSize: 14
                        }
                    }
                }
            }
        }
    }
}
