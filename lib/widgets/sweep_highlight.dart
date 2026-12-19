/// 762 M5：卡片高光扫过——「设为封面成功」这类**确认瞬间**的一次性点缀：
/// 白色渐变带 ~20° 斜扫过卡片（200ms，仅一次），奢侈品开箱感、不滥用。
///
/// 触发：[CoverSweep.request]（传卡片 id）；同 id 的 [SweepHighlight] 播放
/// 一次后自动清信号。无匹配卡片时信号无害残留（下次同 id 请求照播）。
library;

import 'package:flutter/material.dart';
import '../core/ui_tokens.dart';

/// 扫过信号总线（全局一次性触发）。
class CoverSweep {
  CoverSweep._();

  /// 当前待扫卡片 id（null = 无）。
  static final ValueNotifier<String?> target = ValueNotifier(null);

  /// 请求扫过（卡片收到并播完后自行清除）。
  static void request(Object id) => target.value = '$id';
}

/// 卡片高光扫过包裹层（[id] 与 [CoverSweep.request] 对齐）。
class SweepHighlight extends StatefulWidget {
  const SweepHighlight({super.key, required this.id, required this.child});

  final Object id;
  final Widget child;

  @override
  State<SweepHighlight> createState() => _SweepHighlightState();
}

class _SweepHighlightState extends State<SweepHighlight>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  );

  @override
  void initState() {
    super.initState();
    CoverSweep.target.addListener(_onSignal);
    _c.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        _c.reset();
        if (CoverSweep.target.value == '${widget.id}') {
          CoverSweep.target.value = null;
        }
      }
    });
  }

  void _onSignal() {
    if (CoverSweep.target.value == '${widget.id}' &&
        !_c.isAnimating &&
        mounted) {
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    CoverSweep.target.removeListener(_onSignal);
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) {
        final t = _c.value;
        return Stack(
          children: [
            child!,
            if (t > 0 && t < 1)
              Positioned.fill(
                child: IgnorePointer(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(UiTokens.radiusMd),
                    child: CustomPaint(painter: _SweepPainter(t)),
                  ),
                ),
              ),
          ],
        );
      },
      child: widget.child,
    );
  }
}

/// 斜向高光带（~20°）从左扫到右；t ∈ (0,1)。
class _SweepPainter extends CustomPainter {
  const _SweepPainter(this.t);

  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    // 斜切 20°：绕中心旋转后按宽度平移扫过。
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate(-0.35);
    final bandW = size.width * 0.45;
    final travel = size.width + size.height; // 覆盖旋转后的全长
    final x = -travel / 2 + travel * t;
    final rect = Rect.fromLTWH(x - bandW / 2, -travel / 2, bandW, travel);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          colors: [
            Color(0x00FFFFFF),
            Color(0x59FFFFFF),
            Color(0x00FFFFFF),
          ],
          stops: [0.0, 0.5, 1.0],
        ).createShader(rect),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SweepPainter old) => old.t != t;
}
