import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

/// 703d I4：启动期管线预热——把重渲染管线在启动头几百毫秒**真实绘制**
/// 一遍，让首用管线编译发生在启动期，而不是第一次滑动（编译尖峰 = 抖动）。
///
/// 714（W1）：**按平台只预热真正会用到的管线**。
///
/// 背景（真机 713 取证）：「窗口秒出但内容要等 ~10 秒」的黑箱 = Windows
/// 首帧光栅化时 FXC 现场编译玻璃着色器（GLSL→HLSL→DXBC 两段翻译，单核
/// 打满、GPU 0%、每次冷启动重编）。而本组件原先**无条件**预热
/// [lg.GlassTabBar.bottom]（玻璃面 + 抬起透镜 + masking 双层裁剪）——
/// 那套「酷安式水滴透镜」**只有手机端底部导航在画**；Windows 走
/// `ShellDesktopLayout` 侧边抽屉（见 main_shell.dart `isDesktop` 分支），
/// **从不渲染 GlassTabBar**。于是 Windows 白白编译了永远不显示的
/// 透镜/色散管线（liquid_glass_render 1564 行含 nativeLens SDF + 5-tap
/// 光谱色散、lens_content_warp 203 行），这就是那 ~10 秒。
///
/// 现在：桌面端只预热 [lg.GlassContainer]（面板/弹层玻璃，真正会用）；
/// 手机端保持原样（导航栏确实需要）。
///
/// 用法：放进全局背景**之下**（先绘制、被不透明色场盖住）→ 用户不可见；
/// [hold] 后自毁（渲染 [SizedBox.shrink]，零残留成本）。
class GlassPipelineWarmup extends StatefulWidget {
  const GlassPipelineWarmup({
    super.key,
    this.hold = const Duration(milliseconds: 800),
  });

  /// 预热保持时长（覆盖若干帧即可，过长只是白占启动期栅格预算）。
  final Duration hold;

  /// 是否预热底部导航（水滴透镜）管线。注入点（测试用）；
  /// 缺省按平台判定——见 [needsNavWarmup]。
  static bool Function()? navWarmupOverride;

  /// 当前平台是否存在「底部胶囊导航」（唯一消费水滴透镜的 UI）。
  ///
  /// - 桌面（Windows/macOS/Linux）：`ShellDesktopLayout` 侧边抽屉，无底部导航。
  /// - 手机/平板/TV：底部导航（玻璃水滴/流体/悬浮方块）在画，需要预热。
  static bool needsNavWarmup() {
    final override = navWarmupOverride;
    if (override != null) return override();
    if (kIsWeb) return false;
    return !(Platform.isWindows || Platform.isMacOS || Platform.isLinux);
  }

  @override
  State<GlassPipelineWarmup> createState() => _GlassPipelineWarmupState();
}

class _GlassPipelineWarmupState extends State<GlassPipelineWarmup> {
  bool _warming = true;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.hold, () {
      if (mounted) setState(() => _warming = false);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_warming) return const SizedBox.shrink();
    final warmNav = GlassPipelineWarmup.needsNavWarmup();
    return IgnorePointer(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 底部导航同款管线：玻璃面 + 抬起透镜 + masking + 果冻。
          // 714（W1）：仅手机端——桌面端无底部导航，预热纯属白付编译。
          if (warmNav)
            SizedBox(
              width: 320,
              height: 110,
              child: lg.GlassTabBar.bottom(
                tabs: const [
                  lg.GlassTab(icon: Icon(Icons.circle), label: 'w1'),
                  lg.GlassTab(icon: Icon(Icons.square), label: 'w2'),
                ],
                selectedIndex: 0,
                onTabSelected: (_) {},
              ),
            ),
          // 面板同款管线（弹层/浮层玻璃）——**全平台都会用**，保留。
          const SizedBox(
            width: 200,
            height: 60,
            child: lg.GlassContainer(child: SizedBox.expand()),
          ),
        ],
      ),
    );
  }
}
