import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/shell/shell_nav_bar.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';
import 'package:himi_syncwatch/widgets/tintable_icon.dart';
import 'package:himi_syncwatch/widgets/tv/tv_focusable.dart';
import 'package:himi_syncwatch/core/himi_text.dart';

/// 流体液态导航（698 N17-N22，样式注册表第②款）：Dribbble「Bottom
/// Navigation Micro Interaction」**几何/动效/图标 1:1 复刻**（N21 真机
/// 验证「已完整复刻」），**N22 材质换项目液态玻璃风**（用户拍板）。
///
/// **N22 玻璃滴配方**（吸取 N18-N21 真机教训）：
/// - 平涂实心白 = 塑料感 → 滴 = **真玻璃球**：`ClipOval + BackdropFilter`
///   （背景磨砂透出）+ 白径向渐变（顶左 0.55 → 底右 0.28）+ 细 rim——
///   有「厚度」的奶白玻璃；
/// - 太透 = 鬼影 → 渐变实底 0.28-0.55 叠磨砂背景，分量感足；
/// - 悬浮弧线 = 抽象标记 → 零装饰弧，体积感全靠渐变 + rim + 磨砂透底；
/// - 阈值 bug（N21 已修）：`ColorFilter.matrix` 偏移列 0..255 制，
///   jurajkusnier 原值 `0,0,0,50,-5000` 直用（阈值 0.39 硬边）。
///
/// **双玻璃形态（N5-G，回归「液态玻璃」开关）**：
/// - 开 = 液态玻璃：条体 `GlassContainer` 真折射（N19 下缘修复保留：
///   OverflowBox 外扩 + 无自投影）+ 玻璃球滴（BackdropFilter 磨砂透底）；
/// - 关 = 轻量磨砂：条体磨砂白 30% + 平涂白渐变滴（零 blur 省性能）。
///
/// **几何/动效（视频逐帧 + jurajkusnier 源码 1:1，N22 不动）**：
/// 三滴常驻融合/裂开（区间 0/0.1/0.2 → 0.8/0.9/1.0，FastOutSlowIn）、
/// blur σ15 + 硬阈值液桥（近触厚颈拉丝）、＋ 旋 225°、中央空滴缩没、
/// 400ms 环脉冲、图标随滴飞（我们自己的图标）、
/// 透镜叶形条（顶缘八字拱/底缘微下拱）+ 凹口弧与母滴同心恒距 4dp。
class FluidGlassNavBar extends ConsumerStatefulWidget {
  const FluidGlassNavBar({
    super.key,
    required this.currentIndex,
    required this.onSelect,
    this.onCreateRoom,
    this.onJoinRoom,
  });

  final int currentIndex;
  final ValueChanged<int> onSelect;

  /// 「开房」子滴：直弹创建房间流程面板（N28，不切页）。
  final VoidCallback? onCreateRoom;

  /// 「加入」子滴：直弹加入房间流程面板（N28，不切页）。
  final VoidCallback? onJoinRoom;

  // ── 玻璃色板（698 N22，守卫直查）────────────────────────────────

  /// 滴体主题色平涂浓度（698 N27：**主题色磨砂玻璃、无渐变**——
  /// 平涂半透主题色叠轻磨砂透底；折射/色散全去）。
  static const double dropFlatAlpha = 0.40;

  /// 未设主题色回退：银白单色平涂浓度。
  static const double dropFallbackAlpha = 0.28;

  /// 轻磨砂透底强度（BackdropFilter σ；背景隐约透出）。
  static const double dropFrostSigma = 5;

  /// 滴 rim（细亮边，玻璃边缘感）。
  static const Color dropRim = Color(0x66FFFFFF); // 白 α0.4

  /// 磨砂滴层（玻璃开）/ 平涂滴层（玻璃关）——双形态判别。
  static const Key frostedDropsKey = ValueKey('fluidFrostedDrops');
  static const Key flatDropsKey = ValueKey('fluidFlatDrops');

  /// 滴/goo 液体纯色（698 N27：无渐变单色；N43 回退银白——主题规划
  /// 后续再定，未设主题色保持中性银白）。
  @visibleForTesting
  static Color dropFlatColor(int? themeColorValue) {
    return themeColorValue != null
        ? Color(themeColorValue)
        : const Color(0xFFFFFFFF);
  }

  /// 滴/goo 平涂浓度（主题色 0.40 / 银白回退 0.28——goo 液桥层叠 blur
  /// + 硬阈值后视觉略减，与滴体同浓度同族）。
  @visibleForTesting
  static double dropFlatOpacity(int? themeColorValue) {
    return themeColorValue != null ? dropFlatAlpha : dropFallbackAlpha;
  }

  // ── 几何常量（视频像素实测，守卫直查）───────────────────────────

  /// 导航条高（两端厚度；中央因底拱略厚）。
  static const double navHeight = ShellNavBar.navHeight;

  /// 凹口上方飞行区高（展开三钮/命中区；盒子高 = navHeight + flyZone）。
  static const double flyZone = 96;

  /// 中央滴直径（收起态 = 三子滴融合体的视觉直径；展开态 = 细环直径）。
  static const double motherSize = 38;

  /// 子滴直径（展开落位，≈母滴 1.37×，视频实测 74/54）。
  static const double childSize = 52;

  /// 子滴/母滴直径比（守卫：≈1.37 档）。
  static const double childScaleRatio = childSize / motherSize;

  /// 母滴圆心 y（条顶坐标系；中央滴悬浮出条顶 ~7dp）。
  static const double motherCenterY = 12;

  /// 凹口弧与母滴的恒定间距（同心 R+gap，处处等距）。
  static const double notchGap = 4;

  /// 凹口弧半径 = 母滴 R + [notchGap]（与母滴严格同心，守卫恒距）。
  static const double notchRadius = motherSize / 2 + notchGap;

  /// 顶缘八字拱高（中央峰 → 两端缓落，视频 6px/80 厚等比 ≈ 4dp）。
  static const double topArch = 4;

  /// 底缘下拱高（中央微垂，视频 5px/80 等比 ≈ 3.5dp）。
  static const double botArch = 3.5;

  /// 子滴圆心高于母滴圆心的量。
  static const double childRise = 63;

  /// 中心子滴额外上浮（视频中心滴略高）。
  static const double centerExtraRise = 11;

  /// 子滴横向间距（±）。
  static const double childSpread = 92;


  // ── 液桥参数（jurajkusnier 1:1，守卫直查）────────────────────────

  /// metaball blur σ（σ/子滴视觉半径 ≈0.58；静止互不粘连、近触厚颈）。
  static const double gooBlurSigma = 15;

  /// 阈值矩阵 alpha 行 = jurajkusnier Android 原值 `0,0,0,50,-5000`
  /// **原样直用**（[ColorFilter.matrix] 偏移列 0..255 制；阈值 0.39、
  /// 过渡带 0.02 极硬边）。
  static const List<double> gooAlphaRow = [0, 0, 0, 50, -5000];

  /// goo 绘制半径补偿：阈值切回视觉尺寸
  /// （blur 后等照度轮廓 r' = √(R²-0.988σ²) ⇒ R = √(r²+0.988σ²)）。
  @visibleForTesting
  static double gooRadius(double visualR) =>
      math.sqrt(visualR * visualR + 0.988 * gooBlurSigma * gooBlurSigma);

  // ── 动效时间线（归一化 t∈[0,1]，jurajkusnier 区间 + 视频时长）────

  /// 展开 1150ms；收回 850ms。
  static const Duration expandDuration = Duration(milliseconds: 1150);
  static const Duration collapseDuration = Duration(milliseconds: 850);

  /// 点击涟漪时长（jurajkusnier 400ms，sin 脉冲）。
  static const Duration clickDuration = Duration(milliseconds: 400);

  /// 三子滴飞行区间（jurajkusnier 错峰：0/0.1/0.2 → 0.8/0.9/1.0，
  /// 左→中→右；**起点 <1 → 收起时三滴常驻叠母滴融合**）。
  static const List<double> splitStarts = [0.0, 0.1, 0.2];
  static const List<double> splitEnds = [0.8, 0.9, 1.0];

  /// 中央「空滴」缩没区间（jurajkusnier 0.5-0.85）。
  static const double shrinkStart = 0.5;
  static const double shrinkEnd = 0.85;

  /// ＋ 旋转 225° 区间（jurajkusnier 0.35-0.65；225°≡45° 视觉成 ×）。
  static const double iconRotateStart = 0.35;
  static const double iconRotateEnd = 0.65;
  static const double iconRotateDegrees = 225;

  /// 子滴图标渐显区间（jurajkusnier 错峰 0.2/0.3/0.4 → 0.7/0.8/0.9）。
  static const List<double> iconFadeStarts = [0.2, 0.3, 0.4];
  static const List<double> iconFadeEnds = [0.7, 0.8, 0.9];


  /// 归一化区间映射（@visibleForTesting：时间线语义单测直查）。
  @visibleForTesting
  static double interval(double t, double start, double end) =>
      ((t - start) / (end - start)).clamp(0.0, 1.0);

  /// 子滴 i 落位目标（条顶坐标系；i: 0=Emby 左上 / 1=声网 正上 / 2=设置 右上）。
  @visibleForTesting
  static Offset childTarget(int i, {required double totalWidth}) {
    final cx = totalWidth / 2;
    final spread = math.min(childSpread, (totalWidth - childSize) / 2 - 4);
    final dx = switch (i) { 0 => -spread, 2 => spread, _ => 0.0 };
    final dy = -childRise - (i == 1 ? centerExtraRise : 0);
    return Offset(cx + dx, motherCenterY + dy);
  }

  /// 母滴圆心（条顶坐标系）。
  @visibleForTesting
  static Offset motherCenter({required double totalWidth}) =>
      Offset(totalWidth / 2, motherCenterY);

  /// 凹口胶囊路径（条顶坐标系）：**透镜叶形**——顶缘八字拱（二次贝塞尔
  /// 中央峰）、底缘微下拱（二次贝塞尔中央垂）、两端半圆帽、中央
  /// **与母滴同心的凹口弧**（[notchRadius]，恒距 [notchGap]，从母滴
  /// 水平中心线绕底包裹下半圆；肩部 8dp S 弯相切顺入顶缘）。
  ///
  /// 左右严格镜像（右段 = 左段反向参数化），「八字」对称。
  @visibleForTesting
  static Path notchBarPath({required Size size}) {
    final cx = size.width / 2;
    const mcy = motherCenterY;
    const nr = notchRadius;
    final endTopY = topArch;
    final endBotY = size.height;
    final endR = (endBotY - endTopY) / 2;
    final leftEndX = endR;
    final rightEndX = size.width - endR;
    final notchRect = Rect.fromCircle(
      center: Offset(cx, mcy),
      radius: nr,
    );

    final path = Path()..moveTo(leftEndX, endTopY);
    // 顶缘左段：八字拱（端部 endTopY → 中段峰 ≈0 → 肩部 2）。
    path.quadraticBezierTo(cx - 60, -3, cx - nr - 8, 2);
    // 左肩 S 弯：水平切出 → 竖直切入凹口弧起点（与弧相切）。
    path.cubicTo(
      cx - nr, 2,
      cx - nr, mcy - 7,
      cx - nr, mcy,
    );
    // 凹口弧：与母滴同心（R+gap 恒距），绕底包裹下半圆
    //（π → 0 经 π/2 底部，sweep -π）。
    path.arcTo(notchRect, math.pi, -math.pi, false);
    // 右肩 S 弯（左段镜像反向）。
    path.cubicTo(
      cx + nr, mcy - 7,
      cx + nr, 2,
      cx + nr + 8, 2,
    );
    // 顶缘右段（左段镜像反向）。
    path.quadraticBezierTo(cx + 60, -3, rightEndX, endTopY);
    // 右端半圆帽（顶 → 右 → 底）。
    path.arcTo(
      Rect.fromCircle(
        center: Offset(rightEndX, (endTopY + endBotY) / 2),
        radius: endR,
      ),
      -math.pi / 2,
      math.pi,
      false,
    );
    // 底缘：微向下拱（中央垂 botArch）。
    path.quadraticBezierTo(cx, endBotY + 2 * botArch, leftEndX, endBotY);
    // 左端半圆帽（底 → 左 → 顶），闭合。
    path.arcTo(
      Rect.fromCircle(
        center: Offset(leftEndX, (endTopY + endBotY) / 2),
        radius: endR,
      ),
      math.pi / 2,
      math.pi,
      false,
    );
    path.close();
    return path;
  }

  // ── 测试钥匙（守卫直查）─────────────────────────────────────────

  /// 凹口胶囊（玻璃/磨砂皮肤容器）。
  static const Key barKey = ValueKey('fluidNotchBar');

  /// gooey 液层（单层：jurajkusnier 链 = blur + 阈值）。
  static const Key gooKey = ValueKey('fluidGooLayer');

  /// 液滴逐滴钥匙（goo 层）。
  static const Key dropMotherKey = ValueKey('fluidDropMother');
  static const List<Key> dropChildKeys = [
    ValueKey('fluidDropChild0'),
    ValueKey('fluidDropChild1'),
    ValueKey('fluidDropChild2'),
  ];

  /// 中央悬浮钮（＋↔×）。
  static const Key centerKey = ValueKey('fluidCenterButton');

  /// 三子滴命中层（698 N28 左→右：开房 / 设置 / 加入）。
  static const List<Key> actionKeys = [
    ValueKey('fluidActionCreateRoom'),
    ValueKey('fluidActionSettings'),
    ValueKey('fluidActionJoinRoom'),
  ];

  /// 子滴图标（N28）：开房（摄像机＋）/ 设置（沿用①款设置图标）/ 加入（进门）。
  /// 705：开房/加入换自绘 PNG（room_create/room_join），设置保持 Material。
  static const List<IconData> dropActionIcons = [
    Icons.video_call_outlined,
    Icons.settings_outlined,
    Icons.login,
  ];

  /// 705：子滴 PNG 资产（null = 仍用 [dropActionIcons] 的 Material 图标）。
  static const List<String?> dropActionIconAssets = [
    ComponentIcons.roomCreate,
    null,
    ComponentIcons.roomJoin,
  ];

  /// 子滴文案（N28 用户拍板：「开房」「加入」）。
  static const List<String> dropActionLabels = ['开房', '设置', '加入'];

  /// 设置子滴 → 壳层分支下标（ShellNavBar.tab 组）。
  static const int settingsBranch = 4;

  /// 轴向拉丝滴（698 N31）：母滴↔右子滴连线轴中点的 goo-only 液滴盘——
  /// N29 删掉的卫星滴曾沿该轴飞行（= goo alpha 轴向填充 = 右桥拉丝感
  /// 来源）。此滴**不飞行不成球**：分裂中段出现→随分离缩小消失（扯断
  /// 感），收回反向；只参与 goo 液桥，视觉上就是「丝」的一部分。
  static const double strandStart = 0.45;
  static const double strandEnd = 0.88;
  static const double strandRadius = 6;
  static const Key dropStrandKey = ValueKey('fluidDropStrand');

  /// 瓣叶钮分支分配（N28：左瓣 首页/收藏、右瓣 Emby/声网）。
  @visibleForTesting
  static const List<List<int>> lobeBranches = [[0, 1], [2, 3]];

  @override
  ConsumerState<FluidGlassNavBar> createState() => _FluidGlassNavBarState();
}

/// 单个液滴的动画状态（goo 层、玻璃球层与视觉层同源，几何只算一次）。
class _DropState {
  const _DropState({
    required this.key,
    required this.center,
    required this.radius,
    this.rimAlpha = 1,
    this.gooOnly = false,
  });

  final Key key;
  final Offset center;

  /// 视觉半径（goo 层用 [FluidGlassNavBar.gooRadius] 补偿绘制）。
  final double radius;

  /// 光学不透明度（698 N29 卫星滴移除后恒 1，保留字段供淡入扩展）。
  final double opacity = 1;

  /// 滴体白框透明度（698 N30）：母滴恒 1（收起态融合大滴保留玻璃边缘
  /// 感）；三子滴 = 1 − 分裂进度（展开落位无框，收回淡回满框）。
  final double rimAlpha;

  /// 仅参与 goo 液桥（698 N31 轴向拉丝滴）：不进滴层渲染。
  final bool gooOnly;
}

/// 液滴几何（纯函数：goo 层与视觉层同源，jurajkusnier 机制）。
///
/// 三滴常驻：收起叠母滴融合成一滴、展开错峰裂开（区间 + FastOutSlowIn，
/// 无过冲无拉伸——液桥形变全交给 blur+阈值滤镜，源码同款）。
List<_DropState> _computeDrops(double t, double totalWidth) {
  final m = FluidGlassNavBar.motherCenter(totalWidth: totalWidth);
  final rM = FluidGlassNavBar.motherSize / 2;
  final rC = FluidGlassNavBar.childSize / 2;
  final out = <_DropState>[];

  // 中央「空滴」：展开缩没（jurajkusnier scale 1-Linear(0.5,0.85,p)）。
  final shrink = 1 -
      FluidGlassNavBar.interval(
        t,
        FluidGlassNavBar.shrinkStart,
        FluidGlassNavBar.shrinkEnd,
      );
  if (shrink > 0.02) {
    out.add(_DropState(
      key: FluidGlassNavBar.dropMotherKey,
      center: m,
      radius: rM * shrink,
    ));
  }

  // 三子滴常驻：位置 = 母滴→目标 × FastOutSlowIn(区间)；直径恒定。
  for (var i = 0; i < 3; i++) {
    final p = FluidGlassNavBar.interval(
      t,
      FluidGlassNavBar.splitStarts[i],
      FluidGlassNavBar.splitEnds[i],
    );
    final e = Curves.fastOutSlowIn.transform(p);
    final target = FluidGlassNavBar.childTarget(i, totalWidth: totalWidth);
    out.add(_DropState(
      key: FluidGlassNavBar.dropChildKeys[i],
      center: Offset.lerp(m, target, e)!,
      radius: rC,
      // N30：白框随分裂淡出（收起叠位满框 → 展开落位无框）。
      rimAlpha: 1 - e,
    ));
  }

  // 轴向拉丝滴（698 N31）：母↔右子滴轴中点的 goo-only 液滴盘——分裂
  // 中段出现→随分离缩小消失（扯断感），收回反向（丝重新长出并回吸）。
  final pStrand = FluidGlassNavBar.interval(
    t,
    FluidGlassNavBar.strandStart,
    FluidGlassNavBar.strandEnd,
  );
  if (pStrand > 0 && pStrand < 1) {
    final eR = Curves.fastOutSlowIn.transform(FluidGlassNavBar.interval(
      t,
      FluidGlassNavBar.splitStarts[2],
      FluidGlassNavBar.splitEnds[2],
    ));
    final rightPos = Offset.lerp(
      m,
      FluidGlassNavBar.childTarget(2, totalWidth: totalWidth),
      eR,
    )!;
    out.add(_DropState(
      key: FluidGlassNavBar.dropStrandKey,
      center: Offset.lerp(m, rightPos, 0.5)!,
      radius: FluidGlassNavBar.strandRadius * (1 - pStrand),
      gooOnly: true,
    ));
  }
  return out;
}

class _FluidGlassNavBarState extends ConsumerState<FluidGlassNavBar>
    with TickerProviderStateMixin {
  /// 主时序（展开/收起，reverse 即反序吸收）。
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: FluidGlassNavBar.expandDuration,
    reverseDuration: FluidGlassNavBar.collapseDuration,
  );

  /// 点击涟漪（jurajkusnier 400ms sin 脉冲：scale 2→1→2、alpha 0→1→0）。
  late final AnimationController _click = AnimationController(
    vsync: this,
    duration: FluidGlassNavBar.clickDuration,
  );

  bool _expanded = false;

  /// 698 N24：自身点子滴触发的分支切换 → 抑制自动展开（否则收起的面板
  /// 被 didUpdateWidget 立刻复开，「点子滴收不回」真 bug 根因）。
  int? _selfSelectedBranch;

  @override
  void initState() {
    super.initState();
    // 外部选中设置分支 → 自动展开，激活态可见（N28：Emby/声网已是瓣叶钮，
    // 不触发子滴面板）。
    if (widget.currentIndex == FluidGlassNavBar.settingsBranch) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _setExpanded(true));
    }
  }

  @override
  void didUpdateWidget(covariant FluidGlassNavBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_selfSelectedBranch != null) {
      if (_selfSelectedBranch == widget.currentIndex) {
        // 自身点子滴跳页落定 → 不复开（N24 回归守卫）。
        _selfSelectedBranch = null;
        return;
      }
      _selfSelectedBranch = null;
    }
    if (widget.currentIndex == FluidGlassNavBar.settingsBranch &&
        !_expanded) {
      _setExpanded(true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _click.dispose();
    super.dispose();
  }

  void _setExpanded(bool value) {
    if (_expanded == value) return;
    setState(() => _expanded = value);
    if (value) {
      _controller.forward();
    } else {
      _controller.reverse();
    }
    _click.forward(from: 0); // 点击涟漪（环脉冲，视频 f18-f25）
  }

  void _selectAction(int i) {
    switch (i) {
      case 0: // 开房：直弹创建房间面板（不切页），子滴收回母滴
        widget.onCreateRoom?.call();
        _setExpanded(false);
      case 1: // 设置：跳设置分支页（现状行为）
        _selfSelectedBranch = FluidGlassNavBar.settingsBranch;
        widget.onSelect(_selfSelectedBranch!);
        _setExpanded(false);
      case 2: // 加入：直弹加入房间面板（不切页），子滴收回母滴
        widget.onJoinRoom?.call();
        _setExpanded(false);
    }
  }

  void _selectTab(int i) {
    widget.onSelect(i);
    _setExpanded(false);
  }

  @override
  Widget build(BuildContext context) {
    // 698 N24：滴色调跟随主题色（null = 默认底色 → 银白回退）。
    final themeColor = ref.watch(settingsProvider.select((s) => s.themeColor));
    // 698 N27：双形态——开 = 主题色磨砂玻璃滴（轻磨砂透底），关 = 平涂滴。
    final glassOn = ref.watch(settingsProvider.select((s) => s.glassUi));

    return SizedBox(
      // 盒子含飞行区：展开三钮在凹口上方，命中不被 54 高盒子截断；
      // 空白区不命中（hitTestSelf false）→ 手势穿透给正文滚动。
      height: FluidGlassNavBar.flyZone + FluidGlassNavBar.navHeight,
      child: LayoutBuilder(builder: (context, constraints) {
        final totalWidth = constraints.maxWidth;
        return AnimatedBuilder(
          animation: Listenable.merge([_controller, _click]),
          builder: (context, _) {
            final t = _controller.value;
            return Stack(
              clipBehavior: Clip.none,
              children: [
                // 绘制层：胶囊 + gooey 液体 + 滴层 + 环 + 图标（Clip.none 上溢）。
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: FluidGlassNavBar.navHeight,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      _bar(totalWidth),
                      _gooLayer(t, totalWidth, themeColor),
                      _dropLayer(t, totalWidth, glassOn, themeColor),
                      IgnorePointer(
                        child: CustomPaint(
                          size: Size(totalWidth, FluidGlassNavBar.navHeight),
                          painter: _RingPainter(
                            t: t,
                            clickT: _click.value,
                            totalWidth: totalWidth,
                          ),
                        ),
                      ),
                      _lobes(totalWidth),
                      _icons(t, totalWidth),
                    ],
                  ),
                ),
                // 命中层：中央钮 + 三动作钮（外层 Stack 直接子级 → 飞行区可点）。
                _centerHit(totalWidth),
                for (var i = 0; i < 3; i++) _actionHit(i, totalWidth),
              ],
            );
          },
        );
      }),
    );
  }

  // ── 凹口胶囊（恒 GlassContainer：①款同源观感，双形态由其内部
  //    跟随「液态玻璃」开关；下缘直线修复 = 外扩 + 去自投影）──────────

  Widget _bar(double totalWidth) {
    final path = FluidGlassNavBar.notchBarPath(
      size: Size(totalWidth, FluidGlassNavBar.navHeight),
    );
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      height: FluidGlassNavBar.navHeight,
      child: KeyedSubtree(
        key: FluidGlassNavBar.barKey,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ClipPath(
              clipper: _NotchClipper(path),
              // 698 N19 下缘直线修复：玻璃皮肤盒子外扩 14dp →
              // lg.GlassContainer 自带菲涅尔直边/圆角 rim 全部落在
              // 叶形裁剪之外（rim 唯一由 _RimPainter 沿叶形路径描）。
              child: OverflowBox(
                minWidth: totalWidth + 28,
                maxWidth: totalWidth + 28,
                minHeight: FluidGlassNavBar.navHeight + 28,
                maxHeight: FluidGlassNavBar.navHeight + 28,
                child: const GlassContainer(
                  borderRadius: BorderRadius.all(Radius.circular(25)),
                  padding: EdgeInsets.zero,
                  // 悬浮投影画在盒缘 → 叶形内显直边，禁用。
                  showShadow: false,
                  child: SizedBox.expand(),
                ),
              ),
            ),
            // 叶形缘描边（玻璃/磨砂同轮廓）。
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _RimPainter(path),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── gooey 液层（jurajkusnier 链：blur + 硬阈值，白液体 + 液桥）────

  Widget _gooLayer(double t, double totalWidth, int? themeColor) {
    final drops = _computeDrops(t, totalWidth);
    // 698 N27/N28：液体单色平涂（无渐变）——主题色本色 / 银白回退。
    // **必须满不透明**参与 blur+硬阈值（阈值 ≈0.39；半透明输入会让液桥
    // 细颈被阈值裁掉 = N27「拉丝消失」回归根因）。整体浓度（0.40/0.28）
    // 在阈值**之后**的 Opacity 层统一施加（N28 修复）。
    final liquid = FluidGlassNavBar.dropFlatColor(themeColor);
    final children = <Widget>[
      for (final d in drops)
        Positioned(
          left: d.center.dx - FluidGlassNavBar.gooRadius(d.radius),
          top: d.center.dy - FluidGlassNavBar.gooRadius(d.radius),
          width: FluidGlassNavBar.gooRadius(d.radius) * 2,
          height: FluidGlassNavBar.gooRadius(d.radius) * 2,
          child: DecoratedBox(
            key: d.key,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: d.opacity >= 1
                  ? liquid
                  : liquid.withValues(alpha: d.opacity),
            ),
          ),
        ),
    ];

    // metaball：blur 软化 alpha + 阈值矩阵硬化 → 重叠粘连、分离断颈。
    // 阈值行 = jurajkusnier Android 原值 0,0,0,50,-5000（0..255 制）。
    return Positioned.fill(
      child: IgnorePointer(
        child: KeyedSubtree(
          key: FluidGlassNavBar.gooKey,
          // N28：阈值后统一施加浓度（拉丝机制在满不透明输入下工作）。
          child: Opacity(
            opacity: FluidGlassNavBar.dropFlatOpacity(themeColor),
            child: ColorFiltered(
              colorFilter: ColorFilter.matrix([
                1, 0, 0, 0, 0,
                0, 1, 0, 0, 0,
                0, 0, 1, 0, 0,
                ...FluidGlassNavBar.gooAlphaRow,
              ]),
              child: ImageFiltered(
                imageFilter: ui.ImageFilter.blur(
                  sigmaX: FluidGlassNavBar.gooBlurSigma,
                  sigmaY: FluidGlassNavBar.gooBlurSigma,
                ),
                // 700（流畅度）：固化 goo 滴层重模糊——换页动画逐帧重模糊
                // 是掉帧源，固化后只搬图层。
                child: RepaintBoundary(
                  child: Stack(clipBehavior: Clip.none, children: children),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ── 滴层（主题色磨砂玻璃 / 平涂，双形态，698 N27 去折射）─────────

  /// 重叠去重（698 N23/N26/N27）：收起态 4 滴叠同位 → 只渲 1 滴体
  ///（磨砂 BackdropFilter 逐滴开销大；同心即同视觉）。
  static List<_DropState> _dedup(List<_DropState> drops) {
    final kept = <_DropState>[];
    for (final d in drops) {
      var merged = false;
      for (var i = 0; i < kept.length; i++) {
        if ((kept[i].center - d.center).distance < 1.0) {
          merged = true;
          // 同位保留最大滴（收起态母滴与子滴叠位 → 取大）。
          if (d.radius > kept[i].radius) kept[i] = d;
          break;
        }
      }
      if (!merged) kept.add(d);
    }
    return kept;
  }

  Widget _dropLayer(
      double t, double totalWidth, bool glassOn, int? themeColor) {
    // gooOnly（轴向拉丝滴）只参与 goo 液桥，不进滴层。
    final drops = _dedup(
        _computeDrops(t, totalWidth).where((d) => !d.gooOnly).toList());
    final children = <Widget>[
      for (final d in drops)
        Positioned(
          left: d.center.dx - d.radius,
          top: d.center.dy - d.radius,
          width: d.radius * 2,
          height: d.radius * 2,
          child: Opacity(
            opacity: d.opacity,
            child: glassOn
                ? _FrostedDrop(themeColor, rimAlpha: d.rimAlpha)
                : _FlatDrop(themeColor, rimAlpha: d.rimAlpha),
          ),
        ),
    ];
    final stack = Stack(clipBehavior: Clip.none, children: children);
    return Positioned.fill(
      child: IgnorePointer(
        child: KeyedSubtree(
          key: glassOn
              ? FluidGlassNavBar.frostedDropsKey
              : FluidGlassNavBar.flatDropsKey,
          child: stack,
        ),
      ),
    );
  }

  // ── 左右两瓣（N28：左瓣 首页/收藏、右瓣 Emby/声网，两钮并排）───────

  Widget _lobes(double totalWidth) {
    return Positioned.fill(
      child: Row(
        children: [
          Expanded(child: _lobePair(FluidGlassNavBar.lobeBranches[0])),
          SizedBox(width: FluidGlassNavBar.motherSize + 16),
          Expanded(child: _lobePair(FluidGlassNavBar.lobeBranches[1])),
        ],
      ),
    );
  }

  Widget _lobePair(List<int> branches) {
    // 698 N29：两钮各 Expanded 均分半瓣宽——命中区 = 半瓣宽 × 满 navHeight
    //（原来只内容自适应 ~44px → 四周死区点不到）；视觉不变（内容仍居中）。
    return Row(
      children: [
        for (final b in branches)
          Expanded(child: _lobeTab(b, selected: widget.currentIndex == b)),
      ],
    );
  }

  Widget _lobeTab(int i, {required bool selected}) {
    return TvFocusable(
      onTap: () => _selectTab(i),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _selectTab(i),
        child: SizedBox.expand(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // 705：tab 图标换自绘 PNG（选中态跟随主题色）。
              TintableIcon(
                selected
                    ? NavIcons.selected[i]
                    : NavIcons.outlines[i],
                // N28：两钮并排缩比（22→20 / 11→10）。
                size: 20,
                fallback: selected
                    ? ShellNavBar.tabSelectedIcons[i]
                    : ShellNavBar.tabIcons[i],
                color: selected
                    ? UiTokens.navAccent(
                        ref.watch(settingsProvider.select((s) => s.themeColor)))
                    : HimiText.t62(context),
              ),
              const SizedBox(height: 2),
              Text(
                ShellNavBar.tabLabels[i],
                style: TextStyle(
                  fontSize: 10,
                  // 708：选中态文字跟随主题色（与图标同口）。
                  color: selected
                      ? UiTokens.navAccent(ref.watch(
                          settingsProvider.select((s) => s.themeColor)))
                      : HimiText.t62(context),
                  fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── 图标层（jurajkusnier 双层语义：液体 gooey、图标清晰随滴飞）────

  static const List<Shadow> _iconShadows = [
    Shadow(color: Color(0x59000000), blurRadius: 4),
  ];

  Widget _icons(double t, double totalWidth) {
    // ＋↔×：旋转 225°（≡45° 视觉成 ×，225 带「拧」劲）。
    final rot = Curves.fastOutSlowIn.transform(
      FluidGlassNavBar.interval(
        t,
        FluidGlassNavBar.iconRotateStart,
        FluidGlassNavBar.iconRotateEnd,
      ),
    );
    final m = FluidGlassNavBar.motherCenter(totalWidth: totalWidth);
    final children = <Widget>[
      Positioned(
        left: m.dx - 12,
        top: m.dy - 12,
        width: 24,
        height: 24,
        child: IgnorePointer(
          child: Transform.rotate(
            angle: rot *
                FluidGlassNavBar.iconRotateDegrees *
                math.pi /
                180,
            child: const Icon(Icons.add,
                size: 24, color: Colors.white, shadows: _iconShadows),
          ),
        ),
      ),
    ];
    // 子滴图标（我们的 tabIcons）：随滴位置飞、透明度线性错峰渐显。
    for (var i = 0; i < 3; i++) {
      final p = FluidGlassNavBar.interval(
        t,
        FluidGlassNavBar.splitStarts[i],
        FluidGlassNavBar.splitEnds[i],
      );
      final e = Curves.fastOutSlowIn.transform(p);
      final target = FluidGlassNavBar.childTarget(i, totalWidth: totalWidth);
      final pos = Offset.lerp(m, target, e)!;
      final opacity = FluidGlassNavBar.interval(
        t,
        FluidGlassNavBar.iconFadeStarts[i],
        FluidGlassNavBar.iconFadeEnds[i],
      );
      children.add(
        Positioned(
          left: pos.dx - 12,
          top: pos.dy - 12,
          width: 24,
          height: 24,
          child: IgnorePointer(
            child: Opacity(
              opacity: opacity,
              // N28：开房/加入无选中态；设置子滴跟随设置分支高亮。
              // 705：开房/加入换自绘 PNG（设置保持 Material）。
              child: FluidGlassNavBar.dropActionIconAssets[i] == null
                  ? Icon(
                      FluidGlassNavBar.dropActionIcons[i],
                      size: 24,
                      color: i == 1 &&
                              widget.currentIndex ==
                                  FluidGlassNavBar.settingsBranch
                          ? Colors.white
                          : Colors.white70,
                      shadows: _iconShadows,
                    )
                  : TintableIcon(
                      FluidGlassNavBar.dropActionIconAssets[i]!,
                      size: 24,
                      fallback: FluidGlassNavBar.dropActionIcons[i],
                      color: i == 1 &&
                              widget.currentIndex ==
                                  FluidGlassNavBar.settingsBranch
                          ? Colors.white
                          : Colors.white70,
                    ),
            ),
          ),
        ),
      );
    }
    return Stack(clipBehavior: Clip.none, children: children);
  }

  // ── 命中层 ─────────────────────────────────────────────────────

  Widget _centerHit(double totalWidth) {
    return Positioned(
      left: totalWidth / 2 - 30,
      top: FluidGlassNavBar.flyZone + FluidGlassNavBar.motherCenterY - 30,
      width: 60,
      height: 60,
      child: TvFocusable(
        onTap: () => _setExpanded(!_expanded),
        child: GestureDetector(
          key: FluidGlassNavBar.centerKey,
          behavior: HitTestBehavior.opaque,
          onTap: () => _setExpanded(!_expanded),
        ),
      ),
    );
  }

  Widget _actionHit(int i, double totalWidth) {
    final target = FluidGlassNavBar.childTarget(i, totalWidth: totalWidth);
    final visible = _controller.value >
        (FluidGlassNavBar.splitStarts[i] + FluidGlassNavBar.splitEnds[i]) / 2;
    return Positioned(
      left: target.dx - FluidGlassNavBar.childSize / 2,
      top: FluidGlassNavBar.flyZone + target.dy -
          FluidGlassNavBar.childSize / 2,
      width: FluidGlassNavBar.childSize,
      height: FluidGlassNavBar.childSize,
      child: IgnorePointer(
        ignoring: !visible || !_expanded,
        child: TvFocusable(
          onTap: () => _selectAction(i),
          child: GestureDetector(
            key: FluidGlassNavBar.actionKeys[i],
            behavior: HitTestBehavior.opaque,
            onTap: () => _selectAction(i),
          ),
        ),
      ),
    );
  }
}

/// 滴体白框（698 N30）：rimAlpha=0 → [BorderSide.none]（展开子滴完全无边）；
/// >0 → 白 α0.4×rimAlpha 细边（收起态/母滴玻璃边缘感）。
BorderSide dropSide(double rimAlpha) {
  if (rimAlpha <= 0.01) return BorderSide.none;
  return BorderSide(
    color: Colors.white.withValues(alpha: 0.4 * rimAlpha.clamp(0.0, 1.0)),
    width: 1,
  );
}

/// 主题色磨砂玻璃水滴（698 N27：**轻磨砂透底 + 主题色平涂、无渐变**——
/// ClipOval + BackdropFilter 把滴后页面内容轻磨砂透出，叠主题色单色
/// 半透 + 细 rim = 磨砂玻璃球。折射/色散全去）。
class _FrostedDrop extends StatelessWidget {
  const _FrostedDrop(this.themeColor, {this.rimAlpha = 1});

  final int? themeColor;

  /// 白框透明度（698 N30）：0 = 完全无边（展开子滴），1 = 白框（收起/母滴）。
  final double rimAlpha;

  @override
  Widget build(BuildContext context) {
    final tint = FluidGlassNavBar.dropFlatColor(themeColor)
        .withValues(alpha: FluidGlassNavBar.dropFlatOpacity(themeColor));
    return ClipOval(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(
          sigmaX: FluidGlassNavBar.dropFrostSigma,
          sigmaY: FluidGlassNavBar.dropFrostSigma,
        ),
        child: DecoratedBox(
          decoration: ShapeDecoration(
            shape: OvalBorder(side: dropSide(rimAlpha)),
            color: tint,
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

/// 平涂主题色滴（698 N27 玻璃关：单色平涂 + 细 rim，零 shader 省性能）。
class _FlatDrop extends StatelessWidget {
  const _FlatDrop(this.themeColor, {this.rimAlpha = 1});

  final int? themeColor;

  /// 白框透明度（698 N30）：0 = 完全无边（展开子滴），1 = 白框（收起/母滴）。
  final double rimAlpha;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: OvalBorder(side: dropSide(rimAlpha)),
        color: FluidGlassNavBar.dropFlatColor(themeColor)
            .withValues(alpha: FluidGlassNavBar.dropFlatOpacity(themeColor)),
      ),
    );
  }
}

/// 凹口胶囊裁剪（[FluidGlassNavBar.notchBarPath] 同源路径）。
class _NotchClipper extends CustomClipper<Path> {
  const _NotchClipper(this.path);

  final Path path;

  @override
  Path getClip(Size size) => path;

  @override
  bool shouldReclip(_NotchClipper oldClipper) => oldClipper.path != path;
}

/// 叶形缘描边（玻璃/磨砂同轮廓）。
class _RimPainter extends CustomPainter {
  const _RimPainter(this.path);

  final Path path;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Colors.white.withValues(alpha: 0.32),
    );
  }

  @override
  bool shouldRepaint(_RimPainter oldDelegate) => oldDelegate.path != path;
}

/// 环视觉层：常驻细环 + 点击涟漪环（jurajkusnier Circle 机制，视频 f18-f25）。
class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.t,
    required this.clickT,
    required this.totalWidth,
  });

  final double t;
  final double clickT;
  final double totalWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final m = FluidGlassNavBar.motherCenter(totalWidth: totalWidth);
    final rM = FluidGlassNavBar.motherSize / 2;

    // 常驻细环（jurajkusnier Circle(primary α0.5, 0.5)：Ø=母滴）。
    canvas.drawCircle(
      m,
      rM,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white.withValues(alpha: 0.45),
    );

    // 点击涟漪环（400ms sin 脉冲：scale 2→1→2、alpha 0→1→0）。
    if (clickT > 0 && clickT < 1) {
      final s = math.sin(math.pi * clickT);
      canvas.drawCircle(
        m,
        rM * (2 - s),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = Colors.white.withValues(alpha: 0.55 * s),
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      oldDelegate.t != t ||
      oldDelegate.clickT != clickT ||
      oldDelegate.totalWidth != totalWidth;
}
