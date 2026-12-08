import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// 713（R2）：启动轻骨架门——首帧只画纯色骨架（零玻璃/零着色器/零图片），
/// 让引擎「首帧渲染完成」回调秒触发；随后才挂真树，玻璃着色器编译风暴
/// 发生在窗口已可见之后，不再挡住窗口出现。
///
/// 背景（真机 713 取证）：「启动 15 秒才出窗口」的黑箱 = 首帧光栅化时
/// fxc/ANGLE 现场编译液态玻璃 1.25.2 重着色器（每次冷启动重编译、无
/// 跨进程缓存，单核 CPU 打满 13s、GPU 0%），而窗口 Show 挂在首帧渲染
/// 完成回调上 → 编译多久窗口就晚出多久。首帧改轻骨架后 raster <1ms，
/// 窗口 ~1.5s 必现（C++ 侧另有解耦 Show + 3s 看门狗双保险）。
///
/// 仅 Windows 启用：手机端有原生启动屏遮蔽编译风暴；测试跑在 Linux VM
/// 上天然不激活，不改任何现有测试时序（[gateOverride] 可注入强制开启
/// 以覆盖测试本逻辑）。
class BootSkeletonGate extends StatefulWidget {
  const BootSkeletonGate({super.key, required this.child});

  final Widget child;

  /// 门控判定注入（测试用）：返回 true = 强制启用骨架门。
  static bool Function()? gateOverride;

  @override
  State<BootSkeletonGate> createState() => _BootSkeletonGateState();
}

class _BootSkeletonGateState extends State<BootSkeletonGate> {
  bool _revealed = false;
  Timer? _timer;

  static bool needsGate() {
    final override = BootSkeletonGate.gateOverride;
    if (override != null) return override();
    return !kIsWeb && Platform.isWindows;
  }

  @override
  void initState() {
    super.initState();
    if (!needsGate()) {
      _revealed = true;
      return;
    }
    // 首帧（骨架）提交后极短延迟再挂真树：骨架先上屏（raster 极快 →
    // 窗口 Show），真树的编译风暴发生在窗口已可见之后。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _timer = Timer(const Duration(milliseconds: 450), () {
        if (mounted) setState(() => _revealed = true);
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_revealed) return widget.child;
    // 纯色骨架：与全局背景兜底底色一致（ArtworkAmbientBackground），
    // 零着色器/零图片，光栅化 <1ms。
    return const ColoredBox(
      color: Color(0xFF0B0B0D),
      child: SizedBox.expand(),
    );
  }
}
