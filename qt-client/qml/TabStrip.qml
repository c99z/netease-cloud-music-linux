pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Text tabs with a gliding accent indicator. Each tab is { key, label, count }.
Item {
    id: strip
    property var tabs: []
    property string current
    property int textSize: 15
    signal chosen(string key)

    implicitHeight: 34
    implicitWidth: row.implicitWidth

    readonly property int selectedIndex: {
        for (let i = 0; i < tabs.length; ++i) {
            if (tabs[i].key === current)
                return i
        }
        return -1
    }
    readonly property Item activeTab: selectedIndex >= 0 && selectedIndex < tabRepeater.count
                                      ? tabRepeater.itemAt(selectedIndex) : null

    Row {
        id: row
        height: parent.height
        spacing: 22

        Repeater {
            id: tabRepeater
            model: strip.tabs
            delegate: AbstractButton {
                id: tab
                required property var modelData
                readonly property bool selected: strip.current === modelData.key
                height: strip.height
                hoverEnabled: true
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                focusPolicy: Qt.TabFocus
                Accessible.name: modelData.label
                onClicked: strip.chosen(modelData.key)
                scale: tab.down ? 0.96 : 1.0
                Behavior on scale { NumberAnimation { duration: Theme.durPress; easing.type: Easing.OutCubic } }
                contentItem: RowLayout {
                    spacing: 3
                    Label {
                        text: tab.modelData.label
                        color: tab.selected ? Theme.text : tab.hovered ? Theme.text : Theme.secondary
                        Behavior on color { ColorAnimation { duration: Theme.durHover } }
                        font.pixelSize: strip.textSize
                        font.weight: tab.selected ? Font.Bold : Font.Normal
                    }
                    Label {
                        Layout.alignment: Qt.AlignTop
                        Layout.topMargin: 3
                        visible: text.length > 0
                        text: tab.modelData.count !== undefined && tab.modelData.count !== "" ? String(tab.modelData.count) : ""
                        color: tab.selected ? Theme.accent : Theme.muted
                        Behavior on color { ColorAnimation { duration: Theme.durHover } }
                        font.pixelSize: 10
                    }
                }
                background: Item {}
            }
        }
    }

    // Gliding accent bar tracking the active tab smoothly.
    Rectangle {
        id: indicator
        anchors.bottom: parent.bottom
        height: 3
        radius: 1.5
        color: Theme.accent
        visible: strip.activeTab !== null
        x: strip.activeTab ? strip.activeTab.x + Math.max(0, Math.min(8, (strip.activeTab.width - width) * 0.25)) : 0
        width: strip.activeTab ? Math.max(16, Math.min(26, strip.activeTab.width * 0.55)) : 16
        opacity: strip.activeTab ? 1 : 0
        Behavior on x {
            NumberAnimation {
                duration: Theme.durMove
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.curveOut
            }
        }
        Behavior on width {
            NumberAnimation {
                duration: Theme.durMove
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.curveOut
            }
        }
        Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
    }
}
