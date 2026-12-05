import 'package:flutter/material.dart';
import 'package:himi_syncwatch/utils/motion.dart';

/// 数字滚轮（701）：值变化时各位数字上下滚轮翻动，而非闪变。
///
/// 供进度时间、评分、人数、角标等「数字会变」的位置使用。
///
/// ## 两种用法
///
/// ```dart
/// RollingDigit(value: 128, style: TextStyle(fontSize: 32));  // int
/// RollingDigitText(value: '12:34', style: ...);               // 字符串
/// ```
///
/// ## 行为
///
/// - 值变化：旧字符向上滚出、新字符从下方滚入（260ms，[MotionCurve.soft]）
/// - [RollingDigit] 各位等宽（tabular 数字），翻滚不引起宽度跳动
/// - 系统「减少动画」：直接落位（无滚轮）
/// - 首帧直接显示当前值（无入场动画）
class RollingDigit extends StatelessWidget {
  const RollingDigit({
    super.key,
    required this.value,
    this.style,
    this.duration = const Duration(milliseconds: 260),
    this.curve = MotionCurve.soft,
  });

  /// 要显示的整数（可为负）。
  final int value;

  /// 文本样式（数字自动启用 tabular 等宽，翻滚不抖宽度）。
  final TextStyle? style;

  /// 单次滚轮时长。
  final Duration duration;

  /// 滚轮曲线。
  final Curve curve;

  @override
  Widget build(BuildContext context) {
    final base = style ?? const TextStyle();
    final effective = base.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return RollingDigitText(
      value: value.toString(),
      style: effective,
      duration: duration,
      curve: curve,
      slotWidth: _measureCharWidth(
        '8',
        effective,
        MediaQuery.textScalerOf(context),
      ),
      keyFromRight: true,
    );
  }

  /// 等宽槽位测量：取 '8' 的宽度（tabular 下所有数字同宽）。
  static double _measureCharWidth(
    String char,
    TextStyle style,
    TextScaler textScaler,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: char, style: style),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }
}

/// 字符串滚轮（701）：逐字符槽位，变化的字符上下翻滚。
///
/// 适合时间串（`12:34`）、评分（`8.7`）等定长文本。宽度按内容自适应；
/// 需要数字等宽的用 [RollingDigit]。
class RollingDigitText extends StatelessWidget {
  const RollingDigitText({
    super.key,
    required this.value,
    this.style,
    this.duration = const Duration(milliseconds: 260),
    this.curve = MotionCurve.soft,
    this.slotWidth,
    this.keyFromRight = false,
  });

  /// 要显示的文本（逐字符拆槽位）。
  final String value;

  /// 文本样式。
  final TextStyle? style;

  /// 单次滚轮时长。
  final Duration duration;

  /// 滚轮曲线。
  final Curve curve;

  /// 槽位等宽（非空时每个槽位固定该宽度，数字翻滚不抖动）。
  final double? slotWidth;

  /// 槽位身份按「从右数第几位」取键（数字进位时个位对个位翻滚）。
  final bool keyFromRight;

  @override
  Widget build(BuildContext context) {
    final chars = value.split('');
    final slots = <Widget>[];
    for (var i = 0; i < chars.length; i++) {
      final place = keyFromRight ? chars.length - 1 - i : i;
      slots.add(
        _RollingSlot(
          key: ValueKey<String>('slot_$place'),
          char: chars[i],
          style: style,
          duration: duration,
          curve: curve,
          width: slotWidth,
        ),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: slots,
    );
  }
}

/// 单字符滚轮槽位：字符变化时旧上新下滚入。
class _RollingSlot extends StatefulWidget {
  const _RollingSlot({
    super.key,
    required this.char,
    this.style,
    required this.duration,
    required this.curve,
    this.width,
  });

  final String char;
  final TextStyle? style;
  final Duration duration;
  final Curve curve;
  final double? width;

  @override
  State<_RollingSlot> createState() => _RollingSlotState();
}

class _RollingSlotState extends State<_RollingSlot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  );
  String _current = '';
  String? _outgoing;

  @override
  void initState() {
    super.initState();
    _current = widget.char;
    _controller.addStatusListener(_onStatus);
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _outgoing != null) {
      // 翻滚结束：收拢为单字符（宽度回到内容宽）。
      setState(() => _outgoing = null);
    }
  }

  @override
  void didUpdateWidget(covariant _RollingSlot old) {
    super.didUpdateWidget(old);
    _controller.duration = Motion.of(context, widget.duration);
    if (old.char != widget.char) {
      if (_controller.duration == Duration.zero) {
        // 减少动画：直接落位。
        setState(() {
          _current = widget.char;
          _outgoing = null;
        });
      } else {
        setState(() {
          _outgoing = _current;
          _current = widget.char;
        });
        _controller.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.style;
    final outgoing = _outgoing;
    final Widget content;
    if (outgoing == null) {
      content = Text(_current, style: style, textAlign: TextAlign.center);
    } else {
      content = AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = _controller.value;
          return ClipRect(
            child: Stack(
              alignment: Alignment.center,
              children: [
                FractionalTranslation(
                  translation: Offset(0, -t),
                  child: Text(
                    outgoing,
                    style: style,
                    textAlign: TextAlign.center,
                  ),
                ),
                FractionalTranslation(
                  translation: Offset(0, 1 - t),
                  child: Text(_current, style: style, textAlign: TextAlign.center),
                ),
              ],
            ),
          );
        },
      );
    }
    final width = widget.width;
    return width == null ? content : SizedBox(width: width, child: content);
  }
}
