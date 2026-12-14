import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/widgets/glass/connected_title_glass.dart';

/// 767：⌐ 形连体玻璃守卫（用户诉求「自绘玻璃标题条要和侧边栏连接」）。
///
/// 结构：侧边栏玻璃柱升到窗口顶（全高）+ 标题横臂向右延伸，两段由
/// 单一 GlassContainer + L 形裁剪合为**一块玻璃**——单实例 = 左上角
/// 无接缝（两块玻璃拼接会产生双模糊带/双描边线）。
///
/// 768 增量（用户「两之间夹角不要直角，侧边栏两状态都不要直角」+
/// 三现象根因修复）：
/// 1. 内凹拐角 1/4 圆弧（radius 20，收起/展开/动画中间态全圆角）；
/// 2. **禁止全局下沉回归**——767 的 app 级 Padding(top: 44) 包整棵
///    shell，把玻璃/手势层拖低 44px（玻璃不贴顶、手势层吞页面顶部
///    点击）——下沉只作用于页面内容；
/// 3. A1/A2/A3 玻璃质感（顶光渐变/弯角弧光/描边渐变）随文件在位。
void main() {
  String src(String p) => File(p).readAsStringSync();

  group('767 L 形裁剪几何', () {
    test('rail ∪ arm 并集（柱全高 + 横臂全宽，nonzero 合一）', () {
      const clipper = LShapeClipper(railWidth: 72, armHeight: 44);
      final path = clipper.getClip(const Size(960, 600));

      // 柱内点（导航区）。
      expect(path.contains(const Offset(36, 300)), isTrue, reason: '柱中部');
      // 横臂内点（标题区）。
      expect(path.contains(const Offset(500, 22)), isTrue, reason: '横臂中部');
      // 左上角交叠区（接缝处——必须在内）。
      expect(path.contains(const Offset(36, 22)), isTrue, reason: '交叠区');
      // 右侧内容区（不在玻璃内）。
      expect(path.contains(const Offset(500, 300)), isFalse,
          reason: '内容区不属玻璃');
      // 柱右侧、横臂下方（内凹直角外侧）。
      expect(path.contains(const Offset(100, 300)), isFalse,
          reason: '内凹区不属玻璃');
      // 横臂下方左侧（柱内、臂外）。
      expect(path.contains(const Offset(36, 100)), isTrue, reason: '柱在臂下');
    });

    test('768 内凹拐角圆角：拐点薄片被填（与直角版可区分）、弧外不入', () {
      // r=20：圆心 (92, 64)；弧向拐点 (72, 44) 弯，最近距 0.414r。
      const clipper = LShapeClipper(railWidth: 72, armHeight: 44);
      final path = clipper.getClip(const Size(960, 600));
      // 拐点薄片（弧与拐点之间）→ 玻璃已填进拐角（直角版此处是缺口）。
      expect(path.contains(const Offset(75, 47)), isTrue,
          reason: '凹弧把拐角圆滑填过（夹角不做直角）');
      // 弧外远侧（缺口深处）→ 仍属缺口。
      expect(path.contains(const Offset(80, 52)), isFalse,
          reason: '弧外缺口仍在（不吞内容区）');
    });

    test('768 收起 72 / 展开 200 两状态拐角都圆角（shouldReclip 含 radius）',
        () {
      for (final w in [72.0, 200.0]) {
        final clipper = LShapeClipper(railWidth: w, armHeight: 44);
        final path = clipper.getClip(const Size(960, 600));
        final r = kLShapeCornerRadius;
        // 拐点薄片点（0.1r 偏移，在弧与拐点之间）→ 玻璃（直角版为缺口）。
        expect(path.contains(Offset(w + 0.1 * r, 44 + 0.1 * r)), isTrue,
            reason: 'railWidth=$w 拐角应圆角（薄片填进拐角）');
        // 弧外点（0.4r 偏移，在圆外远侧）→ 仍属缺口。
        expect(path.contains(Offset(w + 0.4 * r, 44 + 0.4 * r)), isFalse,
            reason: 'railWidth=$w 弧外缺口仍在');
      }
      const a = LShapeClipper(railWidth: 72, armHeight: 44);
      const b = LShapeClipper(railWidth: 200, armHeight: 44);
      const c = LShapeClipper(railWidth: 72, armHeight: 44, radius: 8);
      expect(a.shouldReclip(b), isTrue);
      expect(a.shouldReclip(a), isFalse);
      expect(a.shouldReclip(c), isTrue, reason: 'radius 变化也必须重裁');
    });

    test('769 缺口互补：拐角薄片归玻璃、不归内容（透明真因回归钉死）', () {
      // 769 真机取证：内容盒 z 序在玻璃之上，把弧形薄片盖成透明——
      // 修法 = 内容按缺口互补裁剪。互补性：任意点不得同时属于两侧。
      const r = kLShapeCornerRadius;
      const glass = LShapeClipper(railWidth: 72, armHeight: 44);
      // 缺口裁剪在内容盒本地坐标：本地 (0,0) = 窗口 (72, 0)。
      const notch = LShapeNotchClipper(armHeight: 44);
      final g = glass.getClip(const Size(960, 600));
      // 窗口坐标 (75,47) = 拐角薄片 → 玻璃内；内容本地 (3,47)。
      expect(g.contains(const Offset(75, 47)), isTrue,
          reason: '薄片必须是玻璃');
      expect(notch.getClip(const Size(888, 600)).contains(const Offset(3, 47)),
          isFalse,
          reason: '内容不得盖住薄片（769 透明真因）');
      // 窗口 (82,50)（弧外缺口）→ 内容区；本地 (10,50)。
      expect(g.contains(const Offset(82, 50)), isFalse);
      expect(notch.getClip(const Size(888, 600)).contains(const Offset(10, 50)),
          isTrue, reason: '缺口内容照常显示');
      // 内容本地 (300,300) 常规内容区 → 内容内。
      expect(notch.getClip(const Size(888, 600)).contains(const Offset(300, 300)),
          isTrue);
      // 内容本地 (3,3)（标题带下的柱侧）→ 不属内容（玻璃/横臂区）。
      expect(notch.getClip(const Size(888, 600)).contains(const Offset(3, 3)),
          isFalse);
      expect(notch.shouldReclip(const LShapeNotchClipper(armHeight: 44)),
          isFalse);
      expect(
          notch.shouldReclip(
              const LShapeNotchClipper(armHeight: 44, radius: 8)),
          isTrue);
      // 769 拍板「拐角不用加大」——半径守卫防误改。
      expect(kLShapeCornerRadius, 20, reason: '用户拍板 radius 保持 20');
    });
  });

  group('768 玻璃质感/圆角源码特征', () {
    final glass = src('lib/widgets/glass/connected_title_glass.dart');

    test('A1 顶光渐变（横臂 + 柱左缘）+ A2 弯角弧光 + A3 描边渐变', () {
      expect(glass, contains('_TopLightGradient'), reason: 'A1 顶光渐变层');
      expect(glass, contains('Alignment.topCenter'), reason: '横臂自上而下');
      expect(glass, contains('Alignment.centerLeft'), reason: '柱左缘竖向');
      expect(glass, contains('MaskFilter.blur'), reason: 'A2 弯角折光模糊');
      expect(glass, contains('createShader'), reason: 'A3 描边渐变 shader');
    });

    test('拐角走弧线（arcToPoint/arcTo），描边不再两直线拐点硬碰', () {
      expect(glass, contains('arcToPoint'), reason: 'clipper 凹弧过渡');
      expect(glass, contains('arcTo('), reason: 'rim 描边随弧');
      // 直角版特征：横臂下缘与柱右缘两根独立 drawLine 在拐点收口。
      expect(glass, isNot(contains('drawLine(Offset(railWidth, y)')),
          reason: '禁止回到两直线硬碰的直角描边');
    });

    test('C6 失焦淡化（focused 参数 + AnimatedOpacity）', () {
      expect(glass, contains('this.focused = true'));
      expect(glass, contains('AnimatedOpacity'));
    });
  });

  group('768 shell/app/router 接线守卫（含根因防回退）', () {
    test('shell：⌐ 玻璃贴顶 + 内容下沉 + HIMI 品牌 + 不再自挂手势层', () {
      final shell = src('lib/screens/shell/shell_side_drawer.dart');
      expect(shell, contains('LShapedGlass('),
          reason: '连体玻璃背景必须挂载');
      expect(
          shell,
          contains(
              RegExp(r'EdgeInsets\.fromLTRB\(\s*12,\s*WindowTitleBar\.defaultHeight,\s*12,\s*8\s*\)')),
          reason: '柱内容左右对称 12——折叠态图标居中（769：原 16/4 偏右 6px）');
      expect(
          shell,
          contains(RegExp(
              r'EdgeInsets\.only\(\s*top:\s*connected\s*\?\s*WindowTitleBar\.defaultHeight\s*:\s*0')),
          reason: '页面内容下沉（原全局下沉的正确归宿）——781 起顶距参数化'
              '（0 ⇄ 44，恒定子树防翻转重建）');
      expect(shell, contains('LShapeNotchClipper('),
          reason: '内容必须按缺口裁剪（否则盖住拐角玻璃——769 透明真因）');
      expect(shell, contains('_buildBrand(_drawerT)'),
          reason: '770：品牌挂标题横臂（随抽屉宽度定位）');
      expect(shell, contains('Center(child: _buildBrand(_drawerT))'),
          reason: '771：品牌居中于侧边栏与标题栏交界区（柱宽中心）');
      expect(shell, isNot(contains('left: width + 14')),
          reason: '771：旧「柱接壤处右侧」定位不得回退');
      expect(shell, isNot(contains('letterSpacing: 3')),
          reason: '770：裸 HIMI 文字已去除（用户拍板「去掉标题栏的 HIMI 文字」）');
      expect(shell, contains("'HIMI'"), reason: '品牌块保留 HIMI 字样（迁移非删除）');
      expect(shell, isNot(contains('WindowTitleBar(showButtons: false)')),
          reason: 'shell 不再自挂手势层（全局 overlay 全宽手势带承担）');
      expect(shell, contains('WindowControls.isSupported'),
          reason: '按平台门控（手机端零占位）');
      expect(shell, contains('focused: focused'), reason: 'C6 焦点减淡接线');
    });

    test('769 折叠把手 Option A：拉丝常态 + 双向箭头胶囊 + 按压回缩', () {
      final shell = src('lib/screens/shell/shell_side_drawer.dart');
      expect(shell, contains('keyboard_double_arrow_right'),
          reason: '收起态 »（展开暗示）');
      expect(shell, contains('keyboard_double_arrow_left'),
          reason: '展开态 «（收起暗示）');
      expect(shell, contains('Alignment.topCenter'),
          reason: '拉丝横条顶亮底暗（金属拉手光感）');
      expect(shell, contains("ValueKey('drawerToggle')"),
          reason: '既有 key 不得丢（测试/自动化依赖）');
      // 769 拍板：radius 保持 20，禁止误「加大」。
      final glassSrc = src('lib/widgets/glass/connected_title_glass.dart');
      expect(glassSrc, contains('kLShapeCornerRadius = 20'));
    });

    test('app：**不得回退**全局下沉（767 真凶）', () {
      final app = src('lib/core/app.dart');
      expect(
          app,
          isNot(contains(
              RegExp(r'EdgeInsets\.only\(\s*top: WindowTitleBar\.defaultHeight'))),
          reason: '全局 Padding 包 modeSubtree 会把 ⌐ 玻璃/手势层拖低 44px');
      expect(app, contains('WindowControlsOverlay()'),
          reason: '全局三钮覆盖层（推送页也有窗口控制）');
    });

    test('router：8 条顶级 push 路由全部 WindowChromeInset 下沉', () {
      final router = src('lib/core/router.dart');
      final count =
          RegExp(r'WindowChromeInset\(').allMatches(router).length;
      expect(count, greaterThanOrEqualTo(8),
          reason: '/favorites/all /category /detail /tmdb×2 /player /room /scan');
      for (final p in [
        "'/favorites/all'",
        "'/category/:id'",
        "'/detail/:id'",
        "'/tmdb/section/:section'",
        "'/tmdb/platform/:providerId'",
        "'/player/:id'",
        "'/room'",
        "'/scan'",
      ]) {
        final i = router.indexOf('path: $p');
        expect(i, greaterThan(0), reason: '缺路由 $p');
        // 段窗口 = 到下一条路由的 path: 为止（防跨路由误匹配）。
        final next = router.indexOf("path: '", i + 8);
        final seg = router.substring(i, next < 0 ? router.length : next);
        expect(seg, contains('WindowChromeInset('),
            reason: '路由 $p 未包 WindowChromeInset');
      }
    });

    test('overlay：拖拽带全宽 Listener（全站可拖 + 点击穿透）', () {
      final bar = src('lib/widgets/window_title_bar.dart');
      expect(bar, contains('HitTestBehavior.translucent'),
          reason: '全宽拖拽带必须穿透点击（零手势竞技场参与）');
      expect(bar, contains('_TitleDragStrip'));
      expect(bar, isNot(contains('dragStripWidth = 160')),
          reason: '不再只有右上 160px 抓手');
    });

    test('main.dart：启动挂状态推送 + warmUpMode 平台化（767 黑屏回归修复）',
        () {
      final main = src('lib/main.dart');
      expect(main, contains('WindowControls.ensureInitialized()'),
          reason: '最大化⇄还原状态推送必须接线');
      // 766 把 always 设成全局后 Windows 回归启动黑屏（premium 着色器
      // 预载 = 给不画的功能付 FXC 编译费）——767 平台化：仅安卓 always。
      expect(
          RegExp(
                  r"warmUpMode: \(!kIsWeb && defaultTargetPlatform == TargetPlatform\.android\)\s*\? GlassWarmUpMode\.always\s*: GlassWarmUpMode\.auto")
              .hasMatch(main),
          isTrue,
          reason: 'warmUpMode 必须平台化（安卓 always / 其余 auto）');
      expect(main, isNot(contains('warmUpMode: GlassWarmUpMode.always,')),
          reason: '禁止回退无条件 always（Windows 启动黑屏回归）');
    });
  });
}
