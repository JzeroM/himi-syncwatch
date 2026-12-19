import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:himi_syncwatch/services/window_controls.dart';
import 'package:himi_syncwatch/core/himi_colors.dart';
import '../core/ui_tokens.dart';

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
/// 【为什么用 Listener 而不是 GestureDetector】手势竞技场「先加入者赢
/// sweep」——GestureDetector 的 onPanStart/onDoubleTap 会吞掉下层控件的
/// 点击（768 实测：translucent 也救不了，tap 在 up 时未赢竞技场就被
/// sweep 掉）。[Listener] 零竞技场参与：拖拽/双击/右键自行判定，普通
/// 点击**原样穿透**给下层。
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
    this.dragWidth,
  });

  /// 标题条高度（逻辑像素）——与 shell 连体玻璃横臂同高。
  static const double defaultHeight = 44;

  final double height;

  /// 是否画右侧窗口按钮（shell 横臂不画——按钮在全局
  /// [WindowControlsOverlay] 常驻，推送路由盖住 shell 时仍可关窗/移动）。
  final bool showButtons;

  /// 拖拽带宽度；null = 自适应填满按钮左侧。
  final double? dragWidth;

  @override
  Widget build(BuildContext context) {
    final dragArea = _TitleDragStrip(
      width: dragWidth ?? double.infinity,
      height: height,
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

/// 标题条拖拽带：[Listener] 原生指针判定（零手势竞技场参与）。
///
/// - 按下后位移 > [_dragSlop] → `startDrag`（原生移动循环，拖拽/贴边
///   系统语义免费）；
/// - 两次轻点 < [_doubleTapWindow] → `toggleMaximize`；
/// - 右键按下 → `systemMenu`；
/// - 轻点（无位移）**不消费**——点击原样穿透给下层控件。
class _TitleDragStrip extends StatefulWidget {
  const _TitleDragStrip({required this.width, required this.height});

  final double width;
  final double height;

  @override
  State<_TitleDragStrip> createState() => _TitleDragStripState();
}

class _TitleDragStripState extends State<_TitleDragStrip> {
  /// 判定位移阈值（逻辑像素）——超过即视为拖拽。
  static const double _dragSlop = 3;

  /// 双击时间窗。
  static const Duration _doubleTapWindow = Duration(milliseconds: 400);

  Offset? _down;
  bool _dragged = false;
  DateTime _lastUpAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  Widget build(BuildContext context) {
    return Listener(
      // translucent：本层收事件但**不拦命中**（返回 false），下层照常命中。
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) {
        if (e.buttons & kSecondaryMouseButton != 0) {
          WindowControls.systemMenu();
          return;
        }
        _down = e.localPosition;
        _dragged = false;
      },
      onPointerMove: (e) {
        final down = _down;
        if (down == null || _dragged) return;
        if ((e.localPosition - down).distance > _dragSlop) {
          _dragged = true;
          WindowControls.startDrag();
        }
      },
      onPointerUp: (e) {
        if (_down != null && !_dragged) {
          final now = DateTime.now();
          if (now.difference(_lastUpAt) < _doubleTapWindow) {
            _lastUpAt = DateTime.fromMillisecondsSinceEpoch(0);
            WindowControls.toggleMaximize();
          } else {
            _lastUpAt = now;
          }
        }
        _down = null;
      },
      onPointerCancel: (_) => _down = null,
      child: SizedBox(width: widget.width, height: widget.height),
    );
  }
}

/// 767：窗口三钮（最小化 / 最大化⇄还原 / 关闭）——玻璃图标按钮，
/// hover 高亮、关闭 hover Windows 红。可独立嵌入任意页面右上角。
///
/// 768（B5）：hover 轻微放大 + 底色渐显、按下回缩（与侧边栏导航方块
/// 同一条交互曲线语言）；768（C6）：窗口失焦时整体减淡。
class WindowControlButtons extends StatelessWidget {
  const WindowControlButtons({super.key, this.height = 32});

  final double height;

  @override
  Widget build(BuildContext context) {
    // 780：按钮行整体 RepaintBoundary——hover 重绘不再牵动 ⌐ 玻璃的
    // BackdropFilter 重合成（白条根治的第二道隔离）。
    final row = RepaintBoundary(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 796：房间模式不再走自绘三钮（frameless=false 时整个覆盖层不渲染）
          // ——这里恒为三枚，无需房间特判。
          _CaptionButton(
            key: const ValueKey('windowCaptionMinimize'),
            tooltip: '最小化',
            onTap: WindowControls.minimize,
            height: height,
            child: const Icon(Icons.remove_rounded, size: 16),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: WindowControls.isMaximized,
            builder: (context, maximized, _) => _CaptionButton(
              key: const ValueKey('windowCaptionMaximize'),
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
            key: const ValueKey('windowCaptionClose'),
            tooltip: '关闭',
            onTap: WindowControls.close,
            height: height,
            hoverColor: const Color(0xFFE81123),
            child: const Icon(Icons.close_rounded, size: 16),
          ),
        ],
      ),
    );
    // 768（C6）：失焦整体减淡（macOS 失焦窗口语义），激活恢复。
    return ValueListenableBuilder<bool>(
      valueListenable: WindowControls.isFocused,
      builder: (context, focused, _) => AnimatedOpacity(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        opacity: focused ? 1.0 : 0.6,
        child: row,
      ),
    );
  }
}

/// 单枚窗口按钮：圆角 hover 高亮（玻璃语言），关闭钮 hover 红底白标。
///
/// 768（B5）微动效：hover scale 1.04 + 底色渐显、按下 scale 0.92 回缩
/// （`onTapDown/Up/Cancel` 与点击同一识别器，不进手势竞技场打架）。
class _CaptionButton extends StatefulWidget {
  const _CaptionButton({
    super.key,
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
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final hc = HimiColors.of(context);
    final hover = widget.hoverColor ??
        (hc.isDark
            ? Colors.white.withValues(alpha: 0.10)
            : hc.inputFill);
    // 780（白条根治）：**去掉 Material Tooltip** —— Flutter 3.47 的
    // `Tooltip` 在 visible 时给子树换层（`RawTooltip`/`OverlayPortal`），
    // 暗主题浮层是**白底**（`white@0.9`），hover 0.6s 冒出「白条」并顶乱
    // 按钮行布局（真机回归：白条把相邻按钮挤到最左）。窗口三钮语义自明
    // （系统标题栏本来也不弹 tooltip），可访问性用 `Semantics` label 保留。
    // 同时去掉 hover `AnimatedScale`——Transform 会进浮层定位链，是错位
    // 类问题的温床；按下反馈改用底色加深（768 B5 的「按下回缩」语义保留）。
    final Color bg;
    if (_pressed) {
      bg = widget.hoverColor != null
          ? const Color(0xFFC50F1F) // Windows 关闭钮按下加深
          : (hc.isDark
              ? Colors.white.withValues(alpha: 0.18)
              : hc.border);
    } else if (_hovering) {
      bg = hover;
    } else {
      bg = Colors.transparent;
    }
    return Semantics(
      button: true,
      label: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovering = true),
        onExit: (_) => setState(() {
          _hovering = false;
          _pressed = false;
        }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          // 780：RepaintBoundary 隔离单钮重绘——防 hover 重绘与 ⌐ 玻璃
          // BackdropFilter 同层重合成（白条/残影的次嫌一并封死）。
          child: RepaintBoundary(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: 46,
              height: widget.height,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(UiTokens.radiusSm),
              ),
              alignment: Alignment.center,
              child: IconTheme(
                data: IconThemeData(
                  color: _hovering && widget.hoverColor != null
                      ? Colors.white
                      : (hc.isDark
                          ? Colors.white.withValues(alpha: 0.85)
                          : hc.textPrimary),
                ),
                child: widget.child,
              ),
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
///
/// 768：拖拽带升级为**全宽 translucent**（原 160px 只能拖右上角）——
/// 标题带 y0..44 任意位置拖拽/双击最大化/右键系统菜单；点击穿透给下层
/// 页面控件（页面内容已全部下沉 44px 让出标题带，translucent 是双保险）。
class WindowControlsOverlay extends StatelessWidget {
  const WindowControlsOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      height: WindowTitleBar.defaultHeight,
      child: Row(
        children: [
          const Expanded(
            child: WindowTitleBar(showButtons: false),
          ),
          const WindowControlButtons(),
          const SizedBox(width: 8),
        ],
      ),
    );
  }
}
