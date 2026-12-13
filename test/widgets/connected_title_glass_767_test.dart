import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/widgets/glass/connected_title_glass.dart';

/// 767：⌐ 形连体玻璃守卫（用户诉求「自绘玻璃标题条要和侧边栏连接」）。
///
/// 结构：侧边栏玻璃柱升到窗口顶（全高）+ 标题横臂向右延伸，两段由
/// 单一 GlassContainer + L 形裁剪合为**一块玻璃**——单实例 = 左上角
/// 无接缝（两块玻璃拼接会产生双模糊带/双描边线）。
void main() {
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

    test('宽度动画重裁（shouldReclip 随 railWidth 变化）', () {
      const a = LShapeClipper(railWidth: 72, armHeight: 44);
      const b = LShapeClipper(railWidth: 200, armHeight: 44);
      expect(a.shouldReclip(b), isTrue);
      expect(a.shouldReclip(a), isFalse);
    });
  });

  group('767 shell/app 接线守卫', () {
    String src(String p) => File(p).readAsStringSync();

    test('shell 连体态：L 玻璃背景 + 标题条手势层 + 内容让出横臂', () {
      final shell = src('lib/screens/shell/shell_side_drawer.dart');
      expect(shell, contains('LShapedGlass('),
          reason: '连体玻璃背景必须挂载');
      expect(shell, contains('WindowTitleBar(showButtons: false)'),
          reason: '标题条手势层（拖拽/双击/右键）在 shell 内');
      expect(
          shell,
          contains(
              'EdgeInsets.fromLTRB(16, WindowTitleBar.defaultHeight, 4, 8)'),
          reason: '柱内容顶部让出横臂高度');
      expect(shell, contains('WindowControls.isSupported'),
          reason: '按平台门控（手机端零占位）');
    });

    test('app 全站：内容下沉 44px + 全局窗口控制覆盖层', () {
      final app = src('lib/core/app.dart');
      expect(
          RegExp(r'EdgeInsets\.only\(\s*top: WindowTitleBar\.defaultHeight')
              .hasMatch(app),
          isTrue, reason: '全站内容必须下沉让出标题条区域');
      expect(app, contains('WindowControlsOverlay()'),
          reason: '全局三钮覆盖层（推送页也有窗口控制）');
      expect(app, contains('WindowControls.isSupported'),
          reason: '按平台门控');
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
