import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/widgets/glass/glass_pipeline_warmup.dart';

/// 714（W1/W2）：Windows 启动编译瘦身守卫。
///
/// 背景：真机 713 取证「窗口秒出但内容等 ~10 秒」，黑箱 = Windows 首帧
/// 光栅化时 FXC 现场编译玻璃着色器。而 `GlassPipelineWarmup` 原先**无条件**
/// 预热 `GlassTabBar`（酷安式水滴透镜：liquid_glass_render 1564 行 +
/// lens_content_warp 203 行）——那套 UI 只有手机端底部导航在画，Windows
/// 走 ShellDesktopLayout 侧边抽屉**从不渲染**。等于给不用的功能付启动费。
///
/// 本测试锁死：
/// 1. 桌面端 `needsNavWarmup()` == false（不预热透镜管线）；
/// 2. 手机/TV 端 == true（底部导航确实需要，不许一起砍掉）；
/// 3. 源码层面 warmup 的 GlassTabBar 被 warmNav 条件包裹（防回退成无条件）。
void main() {
  tearDown(() => GlassPipelineWarmup.navWarmupOverride = null);

  group('714 W1 按平台预热', () {
    test('桌面三端不需要底部导航预热（Windows 无 GlassTabBar）', () {
      // 本机（Linux CI）即桌面端，直接走真实判定。
      if (kIsWeb) return;
      expect(Platform.isWindows || Platform.isMacOS || Platform.isLinux, isTrue,
          reason: '此断言仅在桌面测试机上有效');
      expect(GlassPipelineWarmup.needsNavWarmup(), isFalse,
          reason: '桌面端没有底部胶囊导航，预热水滴透镜 = 白付 FXC 编译 10 秒');
    });

    test('注入覆盖可强制开启（模拟手机端）', () {
      GlassPipelineWarmup.navWarmupOverride = () => true;
      expect(GlassPipelineWarmup.needsNavWarmup(), isTrue);
      GlassPipelineWarmup.navWarmupOverride = () => false;
      expect(GlassPipelineWarmup.needsNavWarmup(), isFalse);
    });
  });

  group('714 W2 源码守卫（防回退）', () {
    String src() =>
        File('lib/widgets/glass/glass_pipeline_warmup.dart').readAsStringSync();

    test('GlassTabBar 预热被 warmNav 条件包裹（不是无条件）', () {
      final code = src();
      final navIdx = code.indexOf('lg.GlassTabBar.bottom(');
      expect(navIdx, greaterThan(0), reason: '导航预热块应保留（手机端要用）');
      // 向前最近的 if 必须是 warmNav 守卫。
      final before = code.substring(0, navIdx);
      final lastIf = before.lastIndexOf('if (warmNav)');
      expect(lastIf, greaterThan(0),
          reason: 'GlassTabBar 必须在 `if (warmNav)` 内，否则 Windows 又会白编译透镜');
      // 两者之间不应再出现另一个 if 把守卫旁路掉。
      final between = before.substring(lastIf);
      expect(before.length - lastIf, lessThan(400),
          reason: '守卫与预热块之间距离过大，可能被插入了新分支');
    });

    test('面板玻璃 GlassContainer 保留（全平台都会用）', () {
      expect(src(), contains('lg.GlassContainer'));
    });

    test('needsNavWarmup 明确排除桌面三端', () {
      final code = src();
      expect(code, contains('Platform.isWindows'));
      expect(code, contains('Platform.isMacOS'));
      expect(code, contains('Platform.isLinux'));
    });
  });

  group('714 W2 全项目无其他透镜消费点', () {
    test('lib/ 内 GlassTabBar 只出现在手机导航与预热两处', () {
      final hits = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final text = entity.readAsStringSync();
        final lines = text.split('\n');
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i];
          if (line.contains('GlassTabBar') && !line.trimLeft().startsWith('//')) {
            hits.add('${entity.path}:${i + 1}');
          }
        }
      }
      expect(hits.length, 2,
          reason: 'GlassTabBar 只应有 shell_nav_bar(手机) + warmup 两处，'
              '新增点要确认 Windows 不会走到：$hits');
    });
  });
}
