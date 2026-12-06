import 'dart:async';

import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

/// 703d I4：启动期管线预热——把重渲染管线（玻璃面 shader + 抬起透镜 +
/// MaskingQuality 双层裁剪）在启动头几百毫秒**真实绘制**一遍，让 Impeller
/// 的首用管线编译发生在启动期，而不是第一次滑动（编译尖峰 = 滚动抖动）。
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
    return IgnorePointer(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 导航同款管线：玻璃面 shader + 抬起透镜 + masking 双层裁剪 + 果冻。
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
          // 面板同款管线（弹层/浮层玻璃）。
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
