pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtMultimedia

Rectangle {
    id: bar
    required property Library library
    property bool queueVisible: false
    property bool stage: false            // drawn over the now-playing page
    property bool desktopLyricsShown: false
    property bool desktopLyricsLocked: false
    property string desktopLyricsStyle: "vinyl"
    signal desktopLyricsRequested()
    signal desktopLyricsStyleSelected(string styleKey)
    signal queueRequested()
    signal nowPlayingRequested()
    signal loginRequested()
    signal collectionChosen(var data)
    readonly property bool playing: library.media.playbackState === MediaPlayer.PlayingState
                                    && !library.playbackBusy && library.playbackError.length === 0
    readonly property bool hasTrack: library.queueIndex >= 0
    readonly property real duration: library.playbackDuration || library.currentTrack.duration || 0
    readonly property color ink: stage ? "#f4ffffff" : Theme.text
    readonly property color soft: stage ? "#b8ffffff" : Theme.secondary
    readonly property bool liked: library.likesRevision >= 0 && library.currentLiked
    readonly property var modeIcons: ["loop", "loopOne", "shuffle", "sequence"]
    readonly property var modeNames: ["列表循环", "单曲循环", "随机播放", "顺序播放"]
    readonly property var qualityNames: ({
        standard: "标准", higher: "较高", exhigh: "极高", lossless: "无损", hires: "Hi-Res",
        jyeffect: "高清臻音", sky: "沉浸环绕声", dolby: "杜比全景声", vivid: "臻音全景声", jymaster: "超清母带"
    })
    readonly property string currentQualityName: qualityNames[library.currentQuality] || library.currentQuality
    readonly property int liveBitrate: library.liveBitrate
    readonly property int trackBitrate: library.audioTrackInfo.bitrate || 0
    // Measured from the frames being played; the track's metadata or the server's figure stand in.
    readonly property int displayedBitrate: liveBitrate || trackBitrate || library.currentBitrate
    readonly property string bitrateText: displayedBitrate > 0 ? Math.round(displayedBitrate / 1000) + " kbps" : ""
    readonly property string bitrateSource: liveBitrate ? "实时 " : trackBitrate ? "音轨 " : "标称 "
    readonly property string currentQualityDetail: [currentQualityName, library.audioTrackInfo.codec,
        bitrateText ? bitrateSource + bitrateText : ""].filter(Boolean).join(" · ")

    color: stage ? "#7a0c0d16" : Theme.bar
    Behavior on color { ColorAnimation { duration: Theme.durMove; easing.type: Easing.OutCubic } }
    implicitHeight: 80
    Rectangle {
        width: parent.width
        height: 1
        color: bar.stage ? "#22ffffff" : Theme.line
        Behavior on color { ColorAnimation { duration: Theme.durMove } }
    }

    // Full-width interactive seek bar along the top edge of the Now Playing stage bar.
    Item {
        id: stageSeekArea
        visible: bar.stage
        anchors.left: parent.left
        anchors.right: parent.right
        y: -7
        height: 15
        z: 5

        readonly property bool canSeek: !bar.library.playbackBusy && bar.library.canSeekPlayback && bar.duration > 0
        property bool dragging: false
        property real dragFraction: 0
        readonly property real shownFraction: dragging
            ? dragFraction
            : (bar.duration > 0 ? Math.max(0, Math.min(1, bar.library.playbackPosition / bar.duration)) : 0)

        Rectangle {
            id: stageRail
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            height: stageSeekMouse.containsMouse || stageSeekArea.dragging ? 5 : 2.5
            color: "#22ffffff"
            Behavior on height { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }

            Repeater {
                model: bar.library.bufferedRanges
                delegate: Rectangle {
                    required property var modelData
                    x: stageRail.width * modelData.start
                    width: stageRail.width * Math.max(0, modelData.end - modelData.start)
                    height: stageRail.height
                    color: "#33ffffff"
                }
            }
            Rectangle {
                width: stageRail.width * stageSeekArea.shownFraction
                height: stageRail.height
                color: Theme.accent
            }
        }
        Rectangle {
            visible: stageSeekArea.canSeek && (stageSeekMouse.containsMouse || stageSeekArea.dragging)
            width: 11
            height: 11
            radius: 5.5
            x: Math.max(0, Math.min(stageSeekArea.width - width, stageSeekArea.width * stageSeekArea.shownFraction - width / 2))
            anchors.verticalCenter: parent.verticalCenter
            color: "#ffffff"
            border.color: Theme.accent
            border.width: 2
        }
        MouseArea {
            id: stageSeekMouse
            anchors.fill: parent
            hoverEnabled: true
            enabled: stageSeekArea.canSeek
            cursorShape: stageSeekArea.canSeek ? Qt.PointingHandCursor : Qt.ArrowCursor
            function fractionFor(mx) {
                return Math.max(0, Math.min(1, mx / Math.max(1, width)))
            }
            onPressed: (mouse) => {
                stageSeekArea.dragging = true
                stageSeekArea.dragFraction = fractionFor(mouse.x)
            }
            onPositionChanged: (mouse) => {
                if (stageSeekArea.dragging)
                    stageSeekArea.dragFraction = fractionFor(mouse.x)
            }
            onReleased: (mouse) => {
                if (!stageSeekArea.dragging)
                    return
                const frac = fractionFor(mouse.x)
                stageSeekArea.dragging = false
                bar.library.seekPlayback(frac * bar.duration)
            }
            onCanceled: stageSeekArea.dragging = false
        }
    }

    component PlayerSlider: Slider {
        id: slider
        property bool segmented: false
        property var bufferedRegions: []
        property real playedFraction: position
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        implicitHeight: 16
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        background: Rectangle {
            id: rail
            x: slider.leftPadding
            y: slider.topPadding + (slider.availableHeight - height) / 2
            width: slider.availableWidth
            height: slider.hovered || slider.pressed ? 5 : 3
            Behavior on height { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
            radius: height / 2
            color: bar.stage ? "#4a403c" : Theme.line
            Rectangle {
                visible: !slider.segmented
                width: slider.visualPosition * parent.width
                height: parent.height
                radius: 2
                color: Theme.accent
            }
            Repeater {
                model: slider.bufferedRegions
                delegate: Rectangle {
                    id: segment
                    required property var modelData
                    readonly property real start: modelData.start
                    x: rail.width * start
                    width: rail.width * (modelData.end - start)
                    height: rail.height
                    radius: Math.min(rail.radius, width / 2)
                    color: bar.stage ? "#6b605b" : Theme.bufferedAudio
                }
            }
            Rectangle {
                visible: slider.segmented
                width: rail.width * Math.max(0, Math.min(1, slider.playedFraction))
                height: rail.height
                radius: rail.radius
                color: Theme.accent
            }
        }
        handle: Rectangle {
            readonly property bool shown: slider.enabled && (slider.hovered || slider.pressed || slider.visualFocus)
            x: slider.leftPadding + slider.visualPosition * (slider.availableWidth - width)
            y: slider.topPadding + (slider.availableHeight - height) / 2
            width: 11
            height: 11
            radius: 5.5
            color: "white"
            border.color: Theme.accent
            border.width: 2
            opacity: shown ? 1.0 : 0.0
            scale: slider.pressed ? 1.2 : shown ? 1.0 : 0.45
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        }
    }

    component BarButton: IconButton {
        tint: bar.soft
        onDark: bar.stage || Theme.dark
        iconSize: 18
    }

    Menu {
        id: collectMenu
        padding: 5
        background: Rectangle {
            implicitWidth: 210
            radius: 8
            color: Theme.panel
            border.color: Theme.line
        }
        Instantiator {
            model: bar.library.createdPlaylists
            delegate: MenuItem {
                id: entry
                required property var modelData
                text: modelData.title
                implicitHeight: 32
                onTriggered: bar.library.addToPlaylist(modelData.id, bar.library.currentTrack.id)
                contentItem: Label {
                    leftPadding: 6
                    text: entry.text
                    color: Theme.text
                    font.pixelSize: 12
                    elide: Text.ElideRight
                    verticalAlignment: Text.AlignVCenter
                }
                background: Rectangle { radius: 5; color: Theme.interactive("transparent", entry.highlighted, entry.down) }
            }
            onObjectAdded: (index, object) => collectMenu.insertItem(index, object)
            onObjectRemoved: (index, object) => collectMenu.removeItem(object)
        }
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 20
        anchors.rightMargin: 20
        spacing: 16

        RowLayout {
            Layout.preferredWidth: 330
            Layout.minimumWidth: 200
            Layout.fillWidth: true
            spacing: 12
            visible: !bar.stage || true
            AbstractButton {
                id: coverButton
                Layout.preferredWidth: 54
                Layout.preferredHeight: 54
                enabled: bar.hasTrack
                hoverEnabled: true
                Accessible.name: bar.stage ? "收起播放页" : "打开播放页"
                onClicked: bar.nowPlayingRequested()
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                visible: !bar.stage
                scale: coverButton.down ? 0.94 : coverButton.hovered ? 1.04 : 1.0
                Behavior on scale { NumberAnimation { duration: Theme.durHover; easing.type: Easing.OutCubic } }
                background: Item {}
                contentItem: Item {
                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: "#1d1d1f"
                    }
                    Cover {
                        anchors.fill: parent
                        anchors.margins: 7
                        round: true
                        source: bar.library.currentTrack.art || ""
                        RotationAnimator on rotation {
                            from: 0
                            to: 360
                            duration: 24000
                            loops: Animation.Infinite
                            running: bar.playing
                        }
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: "#66000000"
                        opacity: coverButton.hovered ? 1.0 : 0.0
                        visible: opacity > 0.01
                        Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
                        Symbol {
                            anchors.centerIn: parent
                            width: 18
                            height: 18
                            name: "up"
                            tint: "white"
                            transform: Translate {
                                y: coverButton.hovered ? 0 : 4
                                Behavior on y { NumberAnimation { duration: Theme.durHover; easing.type: Easing.OutCubic } }
                            }
                        }
                    }
                }
            }
            AbstractButton {
                id: stageCoverButton
                Layout.preferredWidth: 44
                Layout.preferredHeight: 44
                enabled: bar.hasTrack
                hoverEnabled: true
                visible: bar.stage && bar.hasTrack
                Accessible.name: "收起播放页"
                onClicked: bar.nowPlayingRequested()
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                scale: stageCoverButton.down ? 0.94 : stageCoverButton.hovered ? 1.04 : 1.0
                Behavior on scale { NumberAnimation { duration: Theme.durHover; easing.type: Easing.OutCubic } }
                background: Item {}
                contentItem: Item {
                    Cover {
                        anchors.fill: parent
                        edge: 8
                        source: bar.library.currentTrack.art || ""
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: 8
                        color: "transparent"
                        border.color: "#2effffff"
                        border.width: 1
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: 8
                        color: "#77000000"
                        opacity: stageCoverButton.hovered ? 1.0 : 0.0
                        visible: opacity > 0.01
                        Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
                        Symbol {
                            anchors.centerIn: parent
                            width: 16
                            height: 16
                            name: "down"
                            tint: "white"
                            transform: Translate {
                                y: stageCoverButton.hovered ? 0 : -4
                                Behavior on y { NumberAnimation { duration: Theme.durHover; easing.type: Easing.OutCubic } }
                            }
                        }
                    }
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Label {
                        Layout.maximumWidth: implicitWidth
                        Layout.fillWidth: true
                        text: bar.library.currentTrack.title || Qt.application.displayName
                        textFormat: Text.PlainText
                        color: bar.ink
                        font.pixelSize: 14
                        font.weight: bar.stage ? Font.Medium : Font.Normal
                        elide: Text.ElideRight
                    }
                    Label {
                        Layout.fillWidth: true
                        text: bar.library.playbackBusy || bar.library.media.mediaStatus === MediaPlayer.StalledMedia
                              ? "  正在缓冲…"
                              : bar.hasTrack ? " - " + (bar.library.currentTrack.artist || "") + (bar.library.preview ? "（试听）" : "")
                              : ""
                        textFormat: Text.PlainText
                        color: bar.stage ? "#96ffffff" : Theme.muted
                        font.pixelSize: 12
                        elide: Text.ElideRight
                    }
                }
                RowLayout {
                    spacing: 6
                    visible: bar.hasTrack
                    BarButton {
                        implicitWidth: 26
                        implicitHeight: 26
                        iconSize: 16
                        symbol: "collect"
                        text: "收藏到歌单"
                        onClicked: {
                            if (!bar.library.loggedIn)
                                bar.loginRequested()
                            else if (bar.library.createdPlaylists.length)
                                collectMenu.popup(this, 0, -collectMenu.implicitHeight - 4)
                        }
                    }
                    BarButton {
                        implicitWidth: 26
                        implicitHeight: 26
                        iconSize: 16
                        symbol: "dislike"
                        text: "不喜欢（漫游）"
                        visible: bar.library.roamPlaying
                        enabled: !bar.library.playbackBusy
                        onClicked: bar.library.dislikeRoamTrack()
                    }
                    BarButton {
                        implicitWidth: 26
                        implicitHeight: 26
                        iconSize: 16
                        symbol: "link"
                        text: "复制歌曲链接"
                        onClicked: {
                            clipboard.text = "https://music.163.com/song?id=" + bar.library.currentTrack.id
                            clipboard.selectAll()
                            clipboard.copy()
                            bar.library.notification("链接已复制。")
                        }
                    }
                    Label {
                        Layout.leftMargin: 4
                        visible: bar.stage
                        text: Theme.time(stageSeekArea.dragging ? stageSeekArea.dragFraction * bar.duration : bar.library.playbackPosition)
                              + " / " + Theme.time(bar.duration)
                        color: "#96ffffff"
                        font.pixelSize: 11
                    }
                }
            }
        }
        TextEdit { id: clipboard; visible: false }

        ColumnLayout {
            Layout.preferredWidth: 440
            Layout.maximumWidth: 520
            Layout.fillWidth: true
            spacing: 2
            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: 14
                BarButton {
                    id: barHeart
                    symbol: "heart"
                    filled: bar.liked
                    tint: bar.liked ? Theme.accent : bar.soft
                    text: bar.liked ? "取消喜欢" : "喜欢"
                    enabled: bar.hasTrack
                    onClicked: {
                        if (!bar.liked && bar.library.loggedIn)
                            barHeartPop.restart()
                        bar.library.loggedIn ? bar.library.toggleLike() : bar.loginRequested()
                    }
                    SequentialAnimation {
                        id: barHeartPop
                        NumberAnimation { target: barHeart.contentItem; property: "scale"; to: 1.3; duration: 110; easing.type: Easing.OutCubic }
                        NumberAnimation { target: barHeart.contentItem; property: "scale"; to: 1.0; duration: 190; easing.type: Easing.OutBack }
                    }
                }
                BarButton {
                    symbol: "previous"
                    text: "上一首"
                    tint: bar.ink
                    enabled: bar.library.hasPrevious || bar.library.canSeekPlayback
                    onClicked: bar.library.previous()
                }
                IconButton {
                    symbol: bar.playing ? "pause" : "play"
                    text: bar.playing ? "暂停" : bar.library.playbackError.length ? "重试" : "播放"
                    featured: true
                    iconSize: 18
                    enabled: !bar.library.playbackBusy && (bar.hasTrack || bar.library.freshTracks.length > 0)
                    onClicked: bar.library.togglePlayback()
                }
                BarButton {
                    symbol: "next"
                    text: "下一首"
                    tint: bar.ink
                    enabled: bar.library.hasNext && !(bar.library.roamPlaying && bar.library.playbackBusy)
                    onClicked: bar.library.next()
                }
                BarButton {
                    symbol: bar.modeIcons[bar.library.playMode]
                    text: bar.library.roamPlaying ? "漫游中，按推荐顺序播放" : bar.modeNames[bar.library.playMode]
                    tint: bar.library.playMode === 0 || bar.library.roamPlaying ? bar.soft : Theme.accent
                    enabled: !bar.library.roamPlaying
                    onClicked: bar.library.cyclePlayMode()
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                visible: !bar.stage
                Label {
                    text: Theme.time(progress.pressed ? progress.value : bar.library.playbackPosition)
                    color: Theme.muted
                    font.pixelSize: 11
                }
                PlayerSlider {
                    id: progress
                    property real pendingSeek: 0
                    segmented: true
                    bufferedRegions: bar.library.bufferedRanges
                    playedFraction: bar.duration > 0 ? (pressed ? value : bar.library.playbackPosition) / bar.duration : 0
                    Layout.fillWidth: true
                    from: 0
                    to: Math.max(1, bar.duration)
                    enabled: !bar.library.playbackBusy && bar.library.canSeekPlayback && bar.duration > 0
                    Accessible.name: "播放进度"
                    Binding on value {
                        value: bar.library.playbackPosition
                        when: !progress.pressed
                        restoreMode: Binding.RestoreNone
                    }
                    onMoved: {
                        if (pressed)
                            pendingSeek = value
                        else
                            bar.library.seekPlayback(value)
                    }
                    onPressedChanged: {
                        if (pressed)
                            pendingSeek = value
                        else if (enabled)
                            bar.library.seekPlayback(pendingSeek)
                    }
                }
                Label {
                    text: Theme.time(bar.duration)
                    color: Theme.muted
                    font.pixelSize: 11
                }
            }
        }

        RowLayout {
            Layout.preferredWidth: 330
            Layout.minimumWidth: bar.stage ? 213 : 249
            Layout.fillWidth: true
            spacing: 4
            Item { Layout.fillWidth: true }
            BarButton {
                id: qualityButton
                symbol: ""
                glyph: bar.bitrateText || bar.currentQualityName || "音质"
                Layout.preferredWidth: 72
                implicitHeight: 32
                iconSize: 15
                text: bar.currentQualityDetail ? "播放音质 · " + bar.currentQualityDetail : "播放音质"
                selected: qualityMenu.opened
                onClicked: qualityMenu.popup(qualityButton, 0, -qualityMenu.implicitHeight - 6)
            }
            Menu {
                id: qualityMenu
                width: 246
                padding: 6
                background: Rectangle {
                    radius: 8
                    color: Theme.panel
                    border.color: Theme.line
                }
                Label {
                    leftPadding: 10
                    topPadding: 8
                    bottomPadding: 6
                    text: bar.library.queueIndex >= 0 ? "本曲音质" : "首选音质"
                    color: Theme.text
                    font.bold: true
                    font.pixelSize: 13
                }
                Instantiator {
                    model: bar.library.availableQualities
                    delegate: MenuItem {
                        id: qualityEntry
                        required property string modelData
                        // The level this song resolves to under the current preference.
                        readonly property bool preferred: modelData === bar.library.effectiveQuality
                        text: bar.qualityNames[modelData]
                        implicitHeight: 30
                        enabled: !bar.library.playbackBusy
                        Accessible.checkable: true
                        Accessible.checked: preferred
                        onTriggered: bar.library.selectQuality(modelData)
                        contentItem: RowLayout {
                            Label {
                                Layout.fillWidth: true
                                leftPadding: 6
                                text: qualityEntry.text
                                color: !qualityEntry.enabled ? Theme.muted : qualityEntry.preferred ? Theme.accent : Theme.text
                                font.pixelSize: 12
                            }
                            Symbol {
                                Layout.preferredWidth: 14
                                Layout.preferredHeight: 14
                                Layout.rightMargin: 6
                                visible: qualityEntry.preferred
                                name: "check"
                                tint: Theme.accent
                            }
                        }
                        background: Rectangle {
                            radius: 5
                            color: Theme.interactive("transparent", qualityEntry.highlighted, qualityEntry.down)
                        }
                    }
                    onObjectAdded: (index, object) => qualityMenu.insertItem(index + 1, object)
                    onObjectRemoved: (index, object) => qualityMenu.removeItem(object)
                }
                Label {
                    width: qualityMenu.availableWidth
                    leftPadding: 10
                    rightPadding: 10
                    topPadding: 6
                    bottomPadding: 6
                    visible: bar.library.qualitiesLoading || bar.library.availableQualities.length === 0
                    height: visible ? implicitHeight : 0
                    text: bar.library.qualitiesLoading ? "正在读取本曲音质…" : "本曲暂无可选音质"
                    color: Theme.muted
                    font.pixelSize: 11
                }
                Label {
                    width: qualityMenu.availableWidth
                    leftPadding: 10
                    rightPadding: 10
                    topPadding: 6
                    bottomPadding: 2
                    visible: bar.library.effectiveQuality.length > 0
                             && bar.library.effectiveQuality !== bar.library.preferredQuality
                    height: visible ? implicitHeight : 0
                    text: "首选「" + (bar.qualityNames[bar.library.preferredQuality] || bar.library.preferredQuality)
                          + "」本曲不可用，已自动选择「"
                          + (bar.qualityNames[bar.library.effectiveQuality] || bar.library.effectiveQuality) + "」"
                    wrapMode: Text.Wrap
                    color: Theme.secondary
                    font.pixelSize: 11
                }
                Label {
                    // Fixed width: the live bitrate changes this text every second, and a
                    // content-sized width would feed back into the collapsed height below.
                    width: qualityMenu.availableWidth
                    elide: Text.ElideRight
                    leftPadding: 10
                    rightPadding: 10
                    topPadding: 6
                    bottomPadding: 6
                    visible: bar.currentQualityDetail.length > 0
                    height: visible ? implicitHeight : 0
                    text: "当前 · " + bar.currentQualityDetail
                    color: Theme.secondary
                    font.pixelSize: 11
                }
            }
            BarButton {
                symbol: bar.library.audio.muted || bar.library.audio.volume === 0 ? "muted" : "volume"
                text: bar.library.audio.muted || bar.library.audio.volume === 0 ? "恢复声音" : "静音"
                onClicked: bar.library.toggleMute()
            }
            PlayerSlider {
                Layout.preferredWidth: bar.width < 1020 ? 48 : 86
                from: 0
                to: 1
                value: bar.library.audio.muted ? 0 : bar.library.audio.volume
                Accessible.name: "音量"
                onMoved: {
                    bar.library.audio.volume = value
                    bar.library.audio.muted = false
                }
            }
            BarButton {
                id: lyricsButton
                symbol: ""
                glyph: "词"
                iconSize: 17
                text: !bar.desktopLyricsShown ? "打开桌面歌词（右键切换风格）"
                      : bar.desktopLyricsLocked ? "解锁桌面歌词（右键切换风格）" : "关闭桌面歌词（右键切换风格）"
                selected: bar.desktopLyricsShown
                onClicked: bar.desktopLyricsRequested()
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: lyricsMenu.popup(lyricsButton, -lyricsMenu.implicitWidth + lyricsButton.width, -lyricsMenu.implicitHeight - 6)
                }
            }
            Menu {
                id: lyricsMenu
                padding: 6
                background: Rectangle {
                    implicitWidth: 168
                    radius: 8
                    color: Theme.panel
                    border.color: Theme.line
                }
                Instantiator {
                    model: [
                        { key: "vinyl", label: "黑胶胶囊（风格 B）" },
                        { key: "stage", label: "舞台双轨（风格 C）" },
                        { key: "card",  label: "唱片铭牌（风格 D）" },
                        { key: "pure",  label: "透明纯字（风格 E）" }
                    ]
                    delegate: MenuItem {
                        id: styleEntry
                        required property var modelData
                        text: styleEntry.modelData.label
                        implicitHeight: 32
                        onTriggered: bar.desktopLyricsStyleSelected(styleEntry.modelData.key)
                        contentItem: RowLayout {
                            spacing: 6
                            Label {
                                Layout.fillWidth: true
                                leftPadding: 6
                                text: styleEntry.text
                                color: bar.desktopLyricsStyle === styleEntry.modelData.key ? Theme.accent : Theme.text
                                font.pixelSize: 12
                                verticalAlignment: Text.AlignVCenter
                            }
                            Symbol {
                                Layout.preferredWidth: 13
                                Layout.preferredHeight: 13
                                Layout.rightMargin: 4
                                visible: bar.desktopLyricsStyle === styleEntry.modelData.key
                                name: "check"
                                tint: Theme.accent
                            }
                        }
                        background: Rectangle { radius: 5; color: Theme.interactive("transparent", styleEntry.highlighted, styleEntry.down) }
                    }
                    onObjectAdded: (index, object) => lyricsMenu.insertItem(index, object)
                    onObjectRemoved: (index, object) => lyricsMenu.removeItem(object)
                }
            }
            BarButton {
                symbol: "output"
                text: "音频输出 · " + bar.library.outputName
                selected: outputChooser.opened
                onClicked: outputChooser.open()
            }
            BarButton {
                symbol: "queue"
                text: "播放列表"
                selected: bar.queueVisible
                visible: !bar.stage
                onClicked: bar.queueRequested()
            }
        }
    }

    component AudioActionButton: AbstractButton {
        id: deviceButton
        property bool selected: false
        Layout.fillWidth: true
        implicitHeight: 34
        hoverEnabled: true
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        contentItem: RowLayout {
            Label {
                Layout.fillWidth: true
                leftPadding: 8
                text: deviceButton.text
                color: !deviceButton.enabled ? Theme.muted : deviceButton.selected ? Theme.accent : Theme.text
                elide: Text.ElideRight
                font.pixelSize: 12
            }
            Symbol {
                Layout.preferredWidth: 14
                Layout.preferredHeight: 14
                Layout.rightMargin: 8
                visible: deviceButton.selected
                name: "check"
                tint: Theme.accent
            }
        }
        background: Rectangle {
            radius: 6
            color: Theme.interactive("transparent", deviceButton.hovered, deviceButton.down)
        }
    }

    Popup {
        id: outputChooser
        x: bar.width - width - 20
        y: -height - 8
        width: 300
        padding: 10
        transformOrigin: Popup.BottomRight
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 170; easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.94; to: 1.0; duration: 190; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveOut }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 120; easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 1.0; to: 0.96; duration: 120; easing.type: Easing.OutCubic }
            }
        }
        background: Rectangle {
            color: Theme.panel
            radius: 10
            border.color: Theme.line
        }
        contentItem: ColumnLayout {
            spacing: 2
            Label {
                Layout.fillWidth: true
                Layout.margins: 8
                text: "音频输出"
                color: Theme.text
                font.pixelSize: 13
                font.bold: true
            }
            AudioActionButton {
                text: "跟随系统默认"
                selected: bar.library.outputId === ""
                onClicked: {
                    bar.library.selectOutput("")
                    outputChooser.close()
                }
            }
            Repeater {
                model: bar.library.outputDevices
                delegate: AudioActionButton {
                    required property var modelData
                    text: modelData.label
                    selected: bar.library.outputId === modelData.id
                    onClicked: {
                        bar.library.selectOutput(modelData.id)
                        outputChooser.close()
                    }
                }
            }
            Rectangle {
                Layout.fillWidth: true
                Layout.topMargin: 4
                Layout.bottomMargin: 4
                Layout.preferredHeight: 1
                color: Theme.line
            }
            AudioActionButton {
                text: "切换音源"
                enabled: bar.hasTrack && !bar.library.playbackBusy
                onClicked: {
                    bar.library.switchAudioStream()
                    outputChooser.close()
                }
            }
        }
    }
}
