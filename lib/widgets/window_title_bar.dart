import 'package:flutter/material.dart';
import 'package:himi_syncwatch/services/window_controls.dart';

/// 767：Windows 无边框自绘玻璃标题条（透明交互层）。
///
/// 只画「手势带 + 右侧三枚窗口按钮」，不画玻璃底——玻璃由 shell 的
/// ⌐ 形连体玻璃（`LShapedGlass`）提供，本层浮在其上；推送页（播放器/
/// 详情）无玻璃横臂时按钮自带 hover 底。
///
/// 手势语义（全部经 [WindowControls] 回原生执行）：
/// - 拖拽空白 → `startDrag`（`WM_NCLBUTTONDOWN(HTCAPTION)` 进原生移动
///   循环：拖动/双击最大化/拖顶贴边全套系统行为）
/// - 双击空白 → 最大化⇄还原
/// - 右键空白 → 原生系统菜单（移动/大小/最小化/关闭）
///
/// 【为什么不返回 HTCAPTION 让原生接管拖拽】窗口命中测试在顶层
/// `WM_NCHITTEST`——标题条区域若返回 HTCAPTION，Flutter 画的按钮点击
/// 会被非客户区吞掉（hover/click 全丢）。手势经 channel 反向调用是
/// window_manager 同款方案。
class WindowTitleBar extends StatelessWidget {
  const WindowTitleBar({
    super.key,
    this.height = defaultHeight,
    this.showButtons = true,
    this.dragTranslucent = false,
    this.dragWidth,
  });

  /// 标题条高度（逻辑像素）——与 shell 连体玻璃横臂同高。
  static const double defaultHeight = 44;

  final double height;

  /// 是否画右侧窗口按钮（shell 横臂不画——按钮在全局
  /// [WindowControlsOverlay] 常驻，推送路由盖住 shell 时仍可关窗/移动）。
  final bool showButtons;

  /// 拖拽带是否穿透点击（全局 overlay 用：下层页面控件仍可点，拖动时
  /// 手势优先）。
  final bool dragTranslucent;

  /// 拖拽带宽度；null = 自适应填满按钮左侧。
  final double? dragWidth;

  @override
  Widget build(BuildContext context) {
    final dragArea = GestureDetector(
      behavior: dragTranslucent
          ? HitTestBehavior.translucent
          : HitTestBehavior.opaque,
      onPanStart: (_) => WindowControls.startDrag(),
      onDoubleTap: () => WindowControls.toggleMaximize(),
      onSecondaryTapDown: (_) => WindowControls.systemMenu(),
      child: SizedBox(width: dragWidth ?? double.infinity, height: height),
    );
    return SizedBox(
      height: height,
      child: Row(
        children: [
          if (dragWidth != null) dragArea else Expanded(child: dragArea),
          if (showButtons)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: WindowControlButtons(height: height - 12),
            ),
        ],
      ),
    );
  }
}

/// 767：窗口三钮（最小化 / 最大化⇄还原 / 关闭）——玻璃图标按钮，
/// hover 高亮、关闭 hover Windows 红。可独立嵌入任意页面右上角。
class WindowControlButtons extends StatelessWidget {
  const WindowControlButtons({super.key, this.height = 32});

  final double height;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _CaptionButton(
          tooltip: '最小化',
          onTap: WindowControls.minimize,
          height: height,
          child: const Icon(Icons.remove_rounded, size: 16),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: WindowControls.isMaximized,
          builder: (context, maximized, _) => _CaptionButton(
            tooltip: maximized ? '还原' : '最大化',
            onTap: WindowControls.toggleMaximize,
            height: height,
            child: Icon(
              maximized ? Icons.filter_none : Icons.crop_square_outlined,
              size: maximized ? 12 : 13,
            ),
          ),
        ),
        _CaptionButton(
          tooltip: '关闭',
          onTap: WindowControls.close,
          height: height,
          hoverColor: const Color(0xFFE81123),
          child: const Icon(Icons.close_rounded, size: 16),
        ),
      ],
    );
  }
}

/// 单枚窗口按钮：圆角 hover 高亮（玻璃语言），关闭钮 hover 红底白标。
class _CaptionButton extends StatefulWidget {
  const _CaptionButton({
    required this.child,
    required this.onTap,
    required this.height,
    required this.tooltip,
    this.hoverColor,
  });

  final Widget child;
  final VoidCallback onTap;
  final double height;
  final String tooltip;
  final Color? hoverColor;

  @override
  State<_CaptionButton> createState() => _CaptionButtonState();
}

class _CaptionButtonState extends State<_CaptionButton> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final hover = widget.hoverColor ?? Colors.white.withValues(alpha: 0.10);
    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 600),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovering = true),
        onExit: (_) => setState(() => _hovering = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: 46,
            height: widget.height,
            decoration: BoxDecoration(
              color: _hovering ? hover : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
            ),
            alignment: Alignment.center,
            child: IconTheme(
              data: IconThemeData(
                color: _hovering && widget.hoverColor != null
                    ? Colors.white
                    : Colors.white.withValues(alpha: 0.85),
              ),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// 767：全局窗口控制覆盖层——挂在 app 根 Stack 顶上（Windows 无边框）。
///
/// shell 的连体横臂没有按钮（按钮在本层），推送页（播放器/详情）没有
/// shell——本层保证**任何路由**都有窗口移动/最小化/最大化/关闭能力。
/// 拖拽带 translucent：点击透给下层页面控件（拖拽/双击仍被本层手势拿走）。
class WindowControlsOverlay extends StatelessWidget {
  const WindowControlsOverlay({super.key});

  /// 拖拽带宽度（按钮左侧的空白抓手区）。
  static const double dragStripWidth = 160;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: 0,
      right: 0,
      height: WindowTitleBar.defaultHeight,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: dragStripWidth,
            height: WindowTitleBar.defaultHeight,
            child: const WindowTitleBar(
              showButtons: false,
              dragTranslucent: true,
              dragWidth: dragStripWidth,
            ),
          ),
          const WindowControlButtons(),
        ],
      ),
    );
  }
}
