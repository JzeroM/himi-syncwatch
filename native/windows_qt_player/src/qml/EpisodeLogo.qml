import QtQuick
import HimiPlayer

// 662：左下角剧集 Logo（照 Flutter 播放页）。
//
// 规格：240×44，距左 16、距底 116（`logoWidth/logoHeight`）。
// 条件：`logoUrl` 非空 且 非房间模式（`!isRoom`）——与 Flutter 一致。
//
// 668：直接叠在视频上（悬浮层真合成，PNG 透明处见视频 = 零黑底）。
//
// 710：**跟随控件显隐**（用户真机反馈「logo 没跟控件一起自动隐藏」）——
// Flutter 侧 logo 在底部控制条 Column 内天然随控件隐藏，Qt 侧原是独立
// 悬浮 Item 只看 logoUrl → 控件 5s 自动隐藏后 logo 还挂在左下角。
// 现对齐 BottomBar/TopBar 模式：opacity 跟 controlsVisible + 200ms 淡入
// 淡出；source 绑 logoReady（不是 visible），隐藏期图片不卸载、恢复即显。
Item {
    id: root

    /// 是否有可显示的 logo（数据条件，与控件显隐无关）。
    readonly property bool logoReady:
        playerState.logoUrl !== "" && playerState.logoUrl !== null
        && !playerState.isRoom

    // 数据 OK 且 opacity > 0 才真正上屏（对齐 BottomBar: visible: opacity > 0）。
    visible: logoReady && opacity > 0
    opacity: playerState.controlsVisible ? 1 : 0
    Behavior on opacity {
        NumberAnimation { duration: Theme.controlsFadeMs }
    }

    width: logo.width
    height: logo.height

    Image {
        id: logo
        anchors.centerIn: parent
        source: root.logoReady ? playerState.logoUrl : ""
        fillMode: Image.PreserveAspectFit
        width: Theme.fpLogoWidth
        height: Theme.fpLogoHeight
        asynchronous: true
        sourceSize: Qt.size(Theme.fpLogoWidth * 2, Theme.fpLogoHeight * 2)
    }
}
