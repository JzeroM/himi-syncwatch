import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/shell/shell_side_drawer.dart';
import 'package:himi_syncwatch/services/window_controls.dart';

import '../helpers/test_fakes.dart';

/// 781：shell 内容区（`widget.content`）**恒定子树**守卫。
///
/// 与 [WindowChromeInset] 同款真因：`_buildLayout` 旧实现的
/// ① Stack 条件条目（`if (connected) Positioned...`）让子项列表长度变化
/// ——无 key 列表按位 diff 匹配失败 → 中段（AnimatedBuilder = 内容区）
/// 整个重建；② 内容包装链 `connected ? ClipPath(Padding(_FadeIn)) :
/// _FadeIn` 换子树根。后果：进/退房 frameless 翻转时**首页/各 tab 状态
/// 全清**（滚动位置、加载态重置闪屏）。
///
/// 守卫：翻转后 content State 不重建 + 源码钉死「槽位恒定、包装链恒定」。
/// （文件自己的教训注释也写着：换 key/换根会销毁重建整棵子树。）
class _Probe extends StatefulWidget {
  const _Probe();

  static int createCount = 0;

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  void initState() {
    super.initState();
    _Probe.createCount++;
  }

  @override
  Widget build(BuildContext context) => const SizedBox(width: 80, height: 80);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    WindowControls.supportedOverride = () => true;
    WindowControls.frameless.value = true;
  });

  tearDown(() {
    WindowControls.supportedOverride = null;
    WindowControls.frameless.value = false;
    WindowControls.isFocused.value = true;
  });

  group('781 shell 内容恒定子树', () {
    test('源码守卫：槽位恒定 + 包装链恒定', () {
      final src =
          File('lib/screens/shell/shell_side_drawer.dart').readAsStringSync();
      final layout = src.substring(src.indexOf('Widget _buildLayout'));
      expect(
          RegExp(r'if \(connected\)\s*\n\s*Positioned').hasMatch(layout),
          isFalse,
          reason: 'Stack 槽位必须恒定（玻璃/品牌条目两态都在）');
      expect(layout,
          contains('clipBehavior: connected ? Clip.antiAlias : Clip.none'),
          reason: '包装链恒定，只变 clipBehavior');
      expect(layout,
          contains('top: connected ? WindowTitleBar.defaultHeight : 0'),
          reason: '包装链恒定，只变顶距');
    });

    testWidgets('connected 翻转：content State 不重建', (tester) async {
      _Probe.createCount = 0;
      await tester.pumpWidget(ProviderScope(
        overrides: [
          settingsProvider
              .overrideWith((ref) => FakeSettingsNotifier(const AppSettings())),
        ],
        child: MaterialApp(
          home: ShellDesktopLayout(
            content: const _Probe(),
            currentIndex: 0,
            onSelect: (_) {},
          ),
        ),
      ));
      await tester.pump();
      expect(_Probe.createCount, 1);

      for (final next in [false, true, false, true]) {
        WindowControls.frameless.value = next;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(_Probe.createCount, 1,
            reason: '翻转到 $next 后 content 不得重建（首页状态不得清零）');
      }
    });
  });
}
