import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import HimiPlayer
import "evolveui" as EUI

// 664：「显示调节」面板（EvolveUI `ECard` + `EList` + `ESlider` 组合，
// 对照 Flutter `DisplayAdjustPanel`：字幕段 + 弹幕段）。
//
// 【构成】
//   字幕：大小(0.5~3.0×) / 位置(0~200px) / 延迟(-5.0~+5.0s) / 恢复默认
//   弹幕：速度(0.5~2.0×) / 大小(0.5~2.0×) / 透明度(10~100%) / 恢复默认
//
// 【组件】滑杆行 = PlayerSlider（ESlider 封装，自带标签+数值列）；
// 恢复默认 = EList 单行（选中态 = 已在默认值）；容器 = ECard。
//
// 【命令】拖动 → `adjustDisplay {key,value}`（与安卓/鸿蒙同协议）；
// 恢复默认 → `resetDisplay {scope: subtitle|danmaku}`。
// 延迟滑杆以秒显示（-5~5s）但命令按毫秒发（×1000）；
// 透明度滑杆以百分比显示（10~100%）但命令按 0~1 发（÷100）。
EUI.ECard {
    id: root

    signal closed()
    signal adjust(string key, real value)
    signal reset(string scope)
    // 700：AI 翻译字幕（字幕面板头部：开关 + 配色）
    signal aiToggle(bool enabled)
    signal aiPalette(string paletteId)

    width: Math.max(Theme.panelMinWidth,
                    Math.min(Theme.panelMaxWidth,
                             parent ? parent.width * 0.42 : Theme.panelMinWidth))
    height: Math.min(parent ? parent.height - Theme.panelTopOffset
                                  - Theme.panelBottomOffset : 400,
                     root.padding * 2 + 36 + contentCol.implicitHeight)
    radius: 20
    // 668：液态玻璃卡（半透明，视频透过来）
    cardColor: Qt.rgba(0.07, 0.07, 0.09, 0.72)
    visible: false

    // 700：字幕配色方案（与 Dart AiCaptionPalette.presets 同值，
    // id 持久化勿改名；一致性由 test/services/ai_caption_test.dart 钉）。
    readonly property var aiPalettes: [
        {"id": "ink", "label": "墨色", "bg": "#FF1A1A1E", "zh": "#FFFFFFFF"},
        {"id": "white", "label": "经典白", "bg": "#FF100E1A", "zh": "#FFFFFFFF"},
        {"id": "yellow", "label": "影院黄", "bg": "#FF000000", "zh": "#FFFFE066"},
        {"id": "mint", "label": "薄荷绿", "bg": "#FF0B1F1A", "zh": "#FFA7F3D0"},
        {"id": "sky", "label": "天空蓝", "bg": "#FF0B1726", "zh": "#FFBAE6FD"},
        {"id": "sakura", "label": "樱花粉", "bg": "#FF24101C", "zh": "#FFFBCFE8"},
        {"id": "paper", "label": "白底黑字", "bg": "#FFFFFFFF", "zh": "#FF16151C"}
    ]

    // ── 段标题 ──
    component SectionHeader: Item {
        property string label: ""
        width: parent ? parent.width : 260
        height: 26
        Text {
            anchors.left: parent.left
            anchors.leftMargin: Theme.panelPadH
            anchors.bottom: parent.bottom
            text: parent.label
            color: Theme.mutedText
            font.pixelSize: Theme.captionSize
            font.weight: 500
        }
    }

    // ── 标题栏（无 ✕：照 Flutter，点别处/再点控件收回）──
    RowLayout {
        Layout.fillWidth: true
        Layout.preferredHeight: 36

        Text {
            Layout.fillWidth: true
            text: "显示调节"
            color: theme.textColor
            font.pixelSize: Theme.panelTitleSize
            font.weight: 600
        }
    }

    // ── 内容 ──
    Column {
        id: contentCol
        Layout.fillWidth: true
        Layout.preferredHeight: implicitHeight

        SectionHeader { label: "字幕" }

        // ── 700：AI 实时翻译（开关行）──
        Rectangle {
            width: contentCol.width
            height: 44
            color: aiRowMouse.containsMouse
                   ? (theme.isDark ? Qt.rgba(1, 1, 1, 0.08)
                                   : Qt.rgba(0, 0, 0, 0.06))
                   : "transparent"
            Text {
                anchors.left: parent.left
                anchors.leftMargin: Theme.panelPadH
                anchors.verticalCenter: parent.verticalCenter
                text: "AI 实时翻译"
                color: playerState.aiTranslateEnabled
                       ? theme.focusColor : theme.textColor
                font.pixelSize: Theme.panelOptionSize
            }
            // 小开关（圆角轨道 + 滑块）
            Rectangle {
                id: aiSwitchTrack
                anchors.right: parent.right
                anchors.rightMargin: Theme.panelPadH
                anchors.verticalCenter: parent.verticalCenter
                width: 40
                height: 22
                radius: 11
                color: playerState.aiTranslateEnabled
                       ? theme.focusColor : "#4A4F57"
                Behavior on color { ColorAnimation { duration: 180 } }
                Rectangle {
                    width: 18
                    height: 18
                    radius: 9
                    color: "white"
                    anchors.verticalCenter: parent.verticalCenter
                    x: playerState.aiTranslateEnabled
                       ? parent.width - width - 2 : 2
                    Behavior on x {
                        NumberAnimation {
                            duration: 180
                            easing.type: Easing.OutBack
                        }
                    }
                }
            }
            MouseArea {
                id: aiRowMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.aiToggle(!playerState.aiTranslateEnabled)
            }
        }

        // ── 700：AI 状态行（路由结果 / 翻译进度）──
        // QML Text 没有 leftPadding（那是 Control 的）——非法属性会整个
        // 文件编译失败（Overlay 回退 Flutter，AGENTS.md 陷阱同款）。
        Item {
            width: contentCol.width
            height: aiStatusText.implicitHeight
            visible: aiStatusText.text.length > 0
            Text {
                id: aiStatusText
                anchors.left: parent.left
                anchors.leftMargin: Theme.panelPadH
                anchors.right: parent.right
                anchors.rightMargin: Theme.panelPadH
                text: playerState.aiCaptionStatus
                color: theme.mutedText
                font.pixelSize: Theme.captionSize
            }
        }

        // ── 700：字幕配色（7 套五色一体预设；译文/听译字幕用）──
        // Flow 同样没有 padding——Item 包裹内缩（同上陷阱）。
        Item {
            width: contentCol.width
            height: aiPaletteFlow.height
            Flow {
                id: aiPaletteFlow
                anchors.left: parent.left
                anchors.leftMargin: Theme.panelPadH
                anchors.right: parent.right
                anchors.rightMargin: Theme.panelPadH
                spacing: 8
                Repeater {
                model: root.aiPalettes
                // modelData 走上下文属性（Repeater + JS 数组模型；
                // declared required property 在部分 Qt 6 会静默创建失败）。
                delegate: Rectangle {
                    width: aiPalLabel.implicitWidth + 34
                    height: 30
                    radius: 15
                    color: playerState.aiCaptionPaletteId === modelData.id
                           ? Qt.rgba(0.50, 0.88, 0.64, 0.20)
                           : Qt.rgba(1, 1, 1, 0.08)
                    border.width: playerState.aiCaptionPaletteId === modelData.id ? 2 : 1
                    border.color: playerState.aiCaptionPaletteId === modelData.id
                                  ? theme.focusColor : Qt.rgba(1, 1, 1, 0.20)
                    Rectangle {
                        anchors.left: parent.left
                        anchors.leftMargin: 5
                        anchors.verticalCenter: parent.verticalCenter
                        width: 20
                        height: 20
                        radius: 10
                        color: modelData.bg
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.30)
                        Text {
                            anchors.centerIn: parent
                            text: "字"
                            color: modelData.zh
                            // 算出的字号必须 Math.round + int（QML 只吃整数）
                            readonly property int glyphSize: Math.round(10)
                            font.pixelSize: glyphSize
                            font.bold: true
                        }
                    }
                    Text {
                        id: aiPalLabel
                        anchors.left: parent.left
                        anchors.leftMargin: 29
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData.label
                        color: playerState.aiCaptionPaletteId === modelData.id
                               ? theme.focusColor : theme.textColor
                        font.pixelSize: Theme.captionSize
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.aiPalette(modelData.id)
                    }
                }
                }
            }
        }

        PlayerSlider {
            width: contentCol.width
            text: "大小"
            minimumValue: 0.5
            maximumValue: 3.0
            decimals: 2
            valueSuffix: "×"
            value: playerState.subtitleScale
            onMoved: (v) => root.adjust("subtitleScale", v)
        }
        PlayerSlider {
            width: contentCol.width
            text: "位置"
            minimumValue: 0
            maximumValue: 200
            decimals: 0
            valueSuffix: "px"
            value: playerState.subtitleMarginY
            onMoved: (v) => root.adjust("subtitleMarginY", Math.round(v))
        }
        PlayerSlider {
            width: contentCol.width
            text: "延迟"
            minimumValue: -5
            maximumValue: 5
            decimals: 1
            valueSuffix: "s"
            value: playerState.subtitleDelayMs / 1000
            onMoved: (v) => root.adjust("subtitleDelayMs", Math.round(v * 1000))
        }
        // 恢复默认（EList 单行；选中 = 当前已是默认值）
        // 恢复默认（自绘行；667：EList 播放委托缺失角色报错 → 行不显示）
        Rectangle {
            width: contentCol.width
            height: 44
            radius: 8
            color: subResetMouse.containsMouse
                   ? (theme.isDark ? Qt.rgba(1, 1, 1, 0.08)
                                   : Qt.rgba(0, 0, 0, 0.06))
                   : "transparent"
            Text {
                anchors.left: parent.left
                anchors.leftMargin: Theme.panelPadH
                anchors.verticalCenter: parent.verticalCenter
                text: "恢复默认"
                color: (Math.abs(playerState.subtitleScale - 1.0) < 0.01
                        && playerState.subtitleMarginY === 22
                        && Math.abs(playerState.subtitleDelayMs) < 0.5)
                       ? theme.focusColor : theme.textColor
                font.pixelSize: Theme.panelOptionSize
            }
            MouseArea {
                id: subResetMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.reset("subtitle")
            }
        }

        Rectangle {
            width: contentCol.width
            height: 1
            color: theme.borderColor
        }

        SectionHeader { label: "弹幕" }

        PlayerSlider {
            width: contentCol.width
            text: "速度"
            minimumValue: 0.5
            maximumValue: 2.0
            decimals: 2
            valueSuffix: "×"
            value: playerState.danmakuSpeed
            onMoved: (v) => root.adjust("danmakuSpeed", v)
        }
        PlayerSlider {
            width: contentCol.width
            text: "大小"
            minimumValue: 0.5
            maximumValue: 2.0
            decimals: 2
            valueSuffix: "×"
            value: playerState.danmakuFontSize
            onMoved: (v) => root.adjust("danmakuFontSize", v)
        }
        PlayerSlider {
            width: contentCol.width
            text: "透明度"
            minimumValue: 10
            maximumValue: 100
            decimals: 0
            valueSuffix: ""
            value: playerState.danmakuOpacity * 100
            onMoved: (v) => root.adjust("danmakuOpacity", v / 100)
        }
        Rectangle {
            width: contentCol.width
            height: 44
            radius: 8
            color: dmResetMouse.containsMouse
                   ? (theme.isDark ? Qt.rgba(1, 1, 1, 0.08)
                                   : Qt.rgba(0, 0, 0, 0.06))
                   : "transparent"
            Text {
                anchors.left: parent.left
                anchors.leftMargin: Theme.panelPadH
                anchors.verticalCenter: parent.verticalCenter
                text: "恢复默认"
                color: (Math.abs(playerState.danmakuSpeed - 0.7) < 0.01
                        && Math.abs(playerState.danmakuFontSize - 0.5) < 0.01
                        && Math.abs(playerState.danmakuOpacity - 0.8) < 0.01)
                       ? theme.focusColor : theme.textColor
                font.pixelSize: Theme.panelOptionSize
            }
            MouseArea {
                id: dmResetMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.reset("danmaku")
            }
        }
    }
}
