import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:himi_syncwatch/services/log_service.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';
import 'package:himi_syncwatch/widgets/glass/glass_shader_zone.dart';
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
/// 723（W2）：**动态光角预热**——真机回归「每次打开首页第一次滚鼠标
/// 闪一下黑屏」。根因：MotionLightDriver 首次滚动才广播非静止 lightAngle
/// → 全树玻璃首次进入「动态高光」渲染路径 → Windows FXC 现场编译着色器
/// 阻塞一帧。714 只预热了静止态玻璃，漏了这条动态管线。
///
/// 现在预热期内用 [lg.GlassMotionScope] 广播若干非静止角度（π/2±0.3），
/// 让动态高光在启动期（窗口已可见、被背景盖住）编译完，生产滚动逻辑
/// 零变化。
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

  /// 723 W2：动态光角预热开关（测试注入）；缺省恒开。
  static bool Function()? motionWarmupOverride;

  /// 静止光角（MotionLightDriver 的 rest）。预热围绕此值偏转。
  static const double restLightAngle = 1.5707963267948966; // π/2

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

  /// 723 W2：动态光角 stream（broadcast，预热期发出若干非静止角）。
  /// 暴露给测试断言「广播了非 rest 角度」。
  @visibleForTesting
  static final StreamController<double> motionAngles =
      StreamController<double>.broadcast(sync: true);

  static bool get _motionEnabled =>
      GlassPipelineWarmup.motionWarmupOverride?.call() ?? true;

  @override
  void initState() {
    super.initState();
    // 832：GlassPerf 打点——预热开始/结束耗时，定位「启动期是否被 shader
    // 编译拖住」（与 [PagePerf] 首开打点配套）。
    LogService().log('GlassPerf',
        '管线预热开始（hold=${widget.hold.inMilliseconds}ms '
        'warmNav=${GlassPipelineWarmup.needsNavWarmup()} '
        'zone=${GlassShaderZone.isPartitionPlatform ? "standard" : "透传"}）');
    // 723 W2：post-frame 广播（确保 GlassMotionScope 已订阅 stream），
    // 覆盖真实滚动的偏转方向（±0.3rad），触发动态高光管线编译。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_motionEnabled) return;
      for (final a in [
        GlassPipelineWarmup.restLightAngle + 0.3,
        GlassPipelineWarmup.restLightAngle - 0.3,
        GlassPipelineWarmup.restLightAngle + 0.15,
      ]) {
        motionAngles.add(a);
      }
    });
    _timer = Timer(widget.hold, () {
      LogService().log('GlassPerf',
          '管线预热结束（hold 到期，standard 管线 + 动态光角已绘制）');
      if (mounted) setState(() => _warming = false);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    // stream 为静态 broadcast 控制器且可能被多处预热实例复用——不 close，
    // 仅让作用域自然失效（预热 widget 卸载后 scope 消失）。
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_warming) return const SizedBox.shrink();
    final warmNav = GlassPipelineWarmup.needsNavWarmup();
    // 723 W2：动态高光管线——用 GlassMotionScope 覆盖子树 lightAngle，
    // 与生产 MotionLightDriver 同款路径；配合 post-frame 广播触发编译。
    Widget warmGlass = SizedBox(
      width: 200,
      height: 60,
      child: lg.GlassContainer(child: SizedBox.expand()),
    );
    if (_motionEnabled) {
      warmGlass = lg.GlassMotionScope(
        lightAngle: motionAngles.stream,
        child: warmGlass,
      );
    }
    // 832：预热必须画在 standard zone 内——Windows 根层钉在 minimal，
    // 不抬回 standard 的话预热画的是 BackdropFilter（零 shader）= 白热。
    // 仅 Windows 插入 scope，其他平台透传（行为零变化）。
    return GlassShaderZone(
      child: IgnorePointer(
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
            // 面板同款管线（弹层/浮层玻璃）——全平台都会用，保留；
            // 723 W2：置于 GlassMotionScope 内预热动态高光。
            warmGlass,
            // 766（W4）：进房玻璃栈——房间面板同款**包装层**变体（popup
            // 深色磨砂弹层面 + 普通面板面），真实绘制数帧（703d 真绘哲学）。
            // 手机端覆盖 popup 变体装配/着色路径；桌面端走原生磨砂分支
            // （零 shader）白画无害，仍覆盖包装层 Consumer 装配。
            SizedBox(
              width: 220,
              height: 80,
              child: GlassContainer(popup: true, child: const SizedBox.expand()),
            ),
            SizedBox(
              width: 220,
              height: 60,
              child: GlassContainer(child: const SizedBox.expand()),
            ),
          ],
        ),
      ),
    );
  }
}
