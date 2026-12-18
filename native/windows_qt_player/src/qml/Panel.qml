import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import HimiPlayer
import "evolveui" as EUI

// 665：通用选择面板（EvolveUI `ECard` 容器 + modelData 行，对应 Flutter
// `_openSelectorPanel` / `SelectorSidePanel`）。
//
// 【665 真机回归：面板全空】EList 的 `model.xxx` 播放委托对**缺失角色**
// 访问报错（我们的条目没有 iconChar 键）→ 委托创建失败 → 列表空白。
// 行改标准 `modelData` 委托（659 已验证模式）+ EvolveUI 配色。
//
// 【交互对齐 Flutter】无 ✕ 关闭钮：再点同一控件 / 点窗口空白处收回。
//
// 【两种形态】普通两行列表（SideOptionRow）；[cardMode] = 选集海报
// 卡片网格（照 `EpisodeSelectPanel`：剧照 + 选中勾 + cardTitle）。
EUI.ECard {
    id: root

    property string title: ""
    property var items: []           // [{ id, display, sub, selected, poster? }]
    property bool cardMode: false

    // 【671 B2】选集列数控件（− [n] +）：每列宽 = 封面横卡**原始宽度**
    //（Flutter EpisodeSelectPanel cacheWidth 280 + 16:9 + 196 行跨距，
    // 不压缩卡片），面板宽度随列数自适应；上限收紧到总宽不超播放器宽。
    property int columns: 1   // 674：默认一列（列数控件可调 1~8）
    property int currentIndex: -1
    readonly property int cardWidth: 280
    /// 816：卡片行跨距 = 卡片实际高度（delegate 内 `anchors.margins: 4`
    /// 上下各 4 + 海报 150 + 标题间距 6 + 标题行 ≈ 16），**不再用 196
    /// 估算**——估算大于实际会留出空白行间隙（与 Flutter 侧 816 修复同源：
    /// 定位必须基于实测尺寸，而非猜一个数）。
    readonly property int cardStride: 4 + 4 + 150 + 6 + Theme.captionSize + 6
    readonly property int maxColumns: Math.max(1, Math.min(8,
        Math.floor(((parent ? parent.width : 1280) - root.padding * 2)
                   / cardWidth)))

    signal itemClicked(var id)
    signal closed()

    onColumnsChanged: columns = Math.max(1, Math.min(columns, maxColumns))
    onVisibleChanged: {
        if (visible && cardMode && currentIndex >= 0
            && currentIndex < items.length) {
            cards.positionViewAtIndex(currentIndex, GridView.Contain)
        }
    }

    /// 行高合计（列表模式）
    readonly property real rowsHeight: {
        var h = 0
        for (var i = 0; i < items.length; i++) {
            var it = items[i]
            h += (it.sub !== undefined && it.sub !== "" && it.sub !== null)
                 ? 56 : 44
            if (i < items.length - 1) h += 6
        }
        return h
    }

    /// 【676】列表可用高 = 面板高 - 上下内边距 - 标题行（36）。
    /// 旧实现列表 preferredHeight 恒等于内容高 → 视口 == 内容高，
    /// 超出部分被裁掉且**没有滚动范围**（滚轮/拖动都滚不动）。
    readonly property real listAvailableHeight:
        Math.max(44, height - padding * 2 - 36)

    width: cardMode
           ? root.padding * 2 + Math.min(columns, maxColumns) * cardWidth
           : Math.max(Theme.panelMinWidth,
                     Math.min(Theme.panelMaxWidth,
                              parent ? parent.width * 0.42 : Theme.panelMinWidth))
    height: Math.min(parent ? parent.height - Theme.panelTopOffset
                                  - Theme.panelBottomOffset : 400,
                     root.padding * 2 + 36 + (cardMode
                         ? Math.ceil(items.length / Math.min(columns, maxColumns))
                           * cardStride + 8
                         : rowsHeight))
    radius: 20
    // 668：液态玻璃卡（半透明，视频透过来）
    cardColor: Qt.rgba(0.07, 0.07, 0.09, 0.72)
    visible: false

    // ── 标题行（无 ✕：照 Flutter，点别处/再点控件收回）──
    RowLayout {
        Layout.fillWidth: true
        Layout.preferredHeight: 36

        Text {
            Layout.fillWidth: true
            text: root.title
            color: theme.textColor
            font.pixelSize: Theme.panelTitleSize
            font.weight: 600
        }

        // 【671 B2】列数控件（仅选集卡片形态）：− [n] +
        RowLayout {
            visible: root.cardMode
            spacing: 4
            Layout.preferredHeight: 28

            Rectangle {
                Layout.preferredWidth: 28
                Layout.preferredHeight: 28
                radius: 14
                color: colMinusMouse.containsMouse
                       ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.07)
                Text {
                    anchors.centerIn: parent
                    text: "\u2212"
                    color: theme.textColor
                    font.pixelSize: 16
                }
                MouseArea {
                    id: colMinusMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.columns = Math.max(1, root.columns - 1)
                }
            }
            Text {
                Layout.preferredWidth: 28
                horizontalAlignment: Text.AlignHCenter
                text: root.columns
                color: theme.textColor
                font.pixelSize: Theme.panelOptionSize
                font.weight: 600
            }
            Rectangle {
                Layout.preferredWidth: 28
                Layout.preferredHeight: 28
                radius: 14
                color: colPlusMouse.containsMouse
                       ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.07)
                Text {
                    anchors.centerIn: parent
                    text: "+"
                    color: theme.textColor
                    font.pixelSize: 16
                }
                MouseArea {
                    id: colPlusMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.columns = Math.min(root.maxColumns,
                                                       root.columns + 1)
                }
            }
        }
    }

    // ── 列表形态（两行：主文 + 副文 + 选中勾）──
    ListView {
        id: list
        Layout.fillWidth: true
        // 676：内容更矮时按内容（滚动条自动隐藏），更高时按可用高（滚动）
        Layout.preferredHeight: Math.min(root.rowsHeight,
                                         root.listAvailableHeight)
        Layout.minimumHeight: 0
        visible: !root.cardMode
        clip: true
        spacing: 6
        boundsBehavior: Flickable.StopAtBounds
        model: root.items

        // 【676】纵向滚动条（与选集面板同款）：固定长度手柄 96px、
        // 10px 粗、可拖拽；**内容够长才显示**。
        Item {
            id: listScroll
            parent: list
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.rightMargin: 2
            width: 10
            z: 10
            visible: list.contentHeight > list.height + 4

            readonly property real ratio: Math.max(0, Math.min(1,
                list.contentY / Math.max(1, list.contentHeight - list.height)))

            Rectangle {
                id: listHandle
                width: 10
                height: 96
                radius: 5
                x: 0
                y: listScroll.ratio * Math.max(0, listScroll.height - height)
                color: listHandleMouse.containsMouse || listHandleMouse.pressed
                       ? Qt.rgba(1, 1, 1, 0.55) : Qt.rgba(1, 1, 1, 0.35)

                MouseArea {
                    id: listHandleMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    preventStealing: true
                    drag.target: listHandle
                    drag.axis: Drag.YAxis
                    drag.minimumY: 0
                    drag.maximumY: Math.max(0, listScroll.height - listHandle.height)
                    onPositionChanged: {
                        if (!pressed) return
                        var span = Math.max(1, listScroll.height - listHandle.height)
                        list.contentY = (listHandle.y / span)
                                * Math.max(0, list.contentHeight - list.height)
                    }
                }
            }
        }

        delegate: Rectangle {
            width: list.width
            height: (modelData.sub !== undefined && modelData.sub !== ""
                     && modelData.sub !== null) ? 56 : 44
            radius: 8
            color: modelData.selected
                   ? theme.focusColor
                   : (rowMouse.containsMouse
                      ? (theme.isDark ? Qt.rgba(1, 1, 1, 0.08)
                                      : Qt.rgba(0, 0, 0, 0.06))
                      : "transparent")

            Column {
                anchors.left: parent.left
                anchors.leftMargin: 8
                anchors.right: checkMark.left
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

                Text {
                    width: parent.width
                    text: modelData.display
                    color: modelData.selected ? theme.primaryColor : theme.textColor
                    font.pixelSize: Theme.panelOptionSize
                    elide: Text.ElideRight
                }
                Text {
                    visible: modelData.sub !== undefined && modelData.sub !== ""
                             && modelData.sub !== null
                    width: parent.width
                    text: modelData.sub || ""
                    color: modelData.selected ? theme.primaryColor
                                              : Theme.mutedText
                    font.pixelSize: Theme.captionSize
                    elide: Text.ElideRight
                }
            }

            Text {
                id: checkMark
                visible: modelData.selected === true
                anchors.right: parent.right
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.panelCheckSlot
                text: ""
                font.family: iconFont.name
                font.pixelSize: 18
                color: modelData.selected ? theme.primaryColor : theme.textColor
                horizontalAlignment: Text.AlignRight
            }

            MouseArea {
                id: rowMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.itemClicked(modelData.id)
            }
        }
    }

    // ── 卡片形态（选集：海报 + 选中勾 + 标题，照 EpisodeSelectPanel）──
    GridView {
        id: cards
        Layout.fillWidth: true
        Layout.preferredHeight: parent ? Math.min(
            root.height - root.padding * 2 - 36,
            Math.ceil(root.items.length / Math.min(root.columns, root.maxColumns))
                * root.cardStride + 8) : 300
        visible: root.cardMode
        clip: true
        // 671 B2：每列 = 横卡**原始宽度**（280，不压缩），列数可调
        cellWidth: root.cardWidth
        cellHeight: root.cardStride
        model: root.items

        // 【672 E】纵向滚动条**自绘**：固定长度手柄（96px，不随条目
        // 数变短）+ 加粗 10px——QQC2 ScrollBar 手柄按比例缩（真机回归
        // 「滚动条太短」）。手柄可拖拽；滚轮走 GridView 原生滚动。

        // 自绘纵向滚动条（672 E：固定长度 + 加粗）
        Item {
            id: vScroll
            parent: cards
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.rightMargin: 2
            width: 10
            z: 10
            visible: cards.contentHeight > cards.height + 4

            readonly property real ratio: Math.max(0, Math.min(1,
                cards.contentY / Math.max(1, cards.contentHeight - cards.height)))

            Rectangle {
                id: vHandle
                width: 10
                height: 96
                radius: 5
                x: 0
                y: vScroll.ratio * Math.max(0, vScroll.height - height)
                color: vHandleMouse.containsMouse || vHandleMouse.pressed
                       ? Qt.rgba(1, 1, 1, 0.55) : Qt.rgba(1, 1, 1, 0.35)

                MouseArea {
                    id: vHandleMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    preventStealing: true
                    drag.target: vHandle
                    drag.axis: Drag.YAxis
                    drag.minimumY: 0
                    drag.maximumY: Math.max(0, vScroll.height - vHandle.height)
                    onPositionChanged: {
                        if (!pressed) return
                        var span = Math.max(1, vScroll.height - vHandle.height)
                        cards.contentY = (vHandle.y / span)
                                * Math.max(0, cards.contentHeight - cards.height)
                    }
                }
            }
        }

        delegate: Item {
            width: cards.cellWidth
            height: cards.cellHeight

            Rectangle {
                anchors.fill: parent
                anchors.margins: 4
                radius: 10
                color: cardMouse.containsMouse
                       ? (theme.isDark ? Qt.rgba(1, 1, 1, 0.08)
                                       : Qt.rgba(0, 0, 0, 0.06))
                       : "transparent"

                // 剧照（poster 已带 api_key）
                Rectangle {
                    id: posterBox
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    height: 150
                    radius: 8
                    clip: true
                    color: theme.isDark ? Qt.rgba(1, 1, 1, 0.06)
                                        : Qt.rgba(0, 0, 0, 0.06)

                    Image {
                        anchors.fill: parent
                        source: modelData.poster || ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        // 673：目标像素解码（对齐安卓 inSampleSize）——
                        // 原图全尺寸解码慢且费内存；按显示像素缩放解码。
                        sourceSize: Qt.size(
                            Math.round(posterBox.width * 2),
                            Math.round(posterBox.height * 2))
                    }

                    // 选中勾（照 Flutter：黑底圆 + accent 勾）
                    Rectangle {
                        visible: modelData.selected === true
                        anchors.top: parent.top
                        anchors.right: parent.right
                        anchors.margins: 6
                        width: 22
                        height: 22
                        radius: 11
                        color: Qt.rgba(0, 0, 0, 0.55)

                        Text {
                            anchors.centerIn: parent
                            text: ""
                            font.family: iconFont.name
                            font.pixelSize: 14
                            color: theme.focusColor
                        }
                    }
                }

                Text {
                    anchors.top: posterBox.bottom
                    anchors.topMargin: 6
                    anchors.left: parent.left
                    anchors.right: parent.right
                    text: modelData.display
                    color: theme.textColor
                    font.pixelSize: Theme.captionSize
                    font.weight: 500
                    elide: Text.ElideRight
                }

                MouseArea {
                    id: cardMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.itemClicked(modelData.id)
                }
            }
        }
    }
}
