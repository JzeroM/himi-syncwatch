import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/providers/agora_provider.dart';
import 'package:himi_syncwatch/providers/favorites_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/agora/agora_config_screen.dart';
import 'package:himi_syncwatch/screens/settings/settings_screen.dart';
import 'package:himi_syncwatch/widgets/glass/glass_config.dart';

import '../helpers/test_fakes.dart';

/// 729：声网页「书+笔」被底部悬浮导航胶囊遮挡 + 顶避让双重计算。
///
/// 真因：settings / agora 在 `body: LayoutBuilder(builder:(context,_)=>…)`
/// 里用 `topInsetFor(context, barHeight)`。body 内 `MediaQuery.padding.top`
/// 已被 Scaffold 补成 AppBar 底边（状态栏 + 顶栏高），再 +barHeight →
/// **双重计算**，整块内容下移一整条顶栏高（agora 100px / settings 70px）。
/// agora 书笔因此被顶到底部、羽毛笔压在导航胶囊上。
///
/// 修法：改走 `GlassConfig.bodyTopInsetOf`（只 padding.top+8）；画布
/// 636→680 恢复上下余量；底部再垫 12px 安全垫。
Future<void> _pump(WidgetTester tester, Widget child) async {
  // 真实安卓：1080×2400 @dpr3 → 逻辑 360×800；状态栏 24、三键导航 48。
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3.0;
  tester.view.padding = const FakeViewPadding(top: 72, bottom: 144);
  tester.view.viewPadding = const FakeViewPadding(top: 72, bottom: 144);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPadding);
  addTearDown(tester.view.resetViewPadding);

  final container = ProviderContainer(overrides: [
    settingsProvider
        .overrideWith((ref) => FakeSettingsNotifier(const AppSettings())),
    agoraConfigProvider.overrideWith((ref) => FakeAgoraConfigNotifier()),
    favoriteItemsProvider.overrideWith((ref) async =>
        FavoriteGroups.fromItems([MediaItem(id: 'm', name: '电影A', type: 'Movie')])),
  ]);
  addTearDown(container.dispose);

  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(home: child),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('729：羽毛笔底边距底部预留边界 ≥ 8px（不再压在导航栏上）',
      (tester) async {
    await _pump(tester, const AgoraConfigScreen());

    final ctx = tester.element(find.byType(AgoraConfigScreen));
    final screenH = MediaQuery.sizeOf(ctx).height;
    final reserve = GlassConfig.bottomReserveOf(ctx);
    // 内容区可用的底部边界（保留区，含底部导航）。
    final boundary = screenH - reserve;

    final quill = find.byKey(const ValueKey('agoraQuillButton'));
    expect(quill, findsOneWidget);

    final quillBottom = tester.getRect(quill).bottom;
    expect(quillBottom, lessThanOrEqualTo(boundary - 8),
        reason: '羽毛笔底=$quillBottom 太靠近底部预留边界=$boundary——'
            '会被底部悬浮导航胶囊压住；画布留白/底部安全垫不足');

    expect(tester.takeException(), isNull, reason: '书笔缩放不应产生溢出');
  });

  testWidgets('729：书本顶部贴近顶栏下方（顶避让不双重计算，gap 8~60）',
      (tester) async {
    await _pump(tester, const AgoraConfigScreen());

    final appBarBottom = tester.getBottomLeft(find.byType(AppBar)).dy;
    final bookTop =
        tester.getTopLeft(find.byKey(const ValueKey('agoraGuideBook'))).dy;
    final gap = bookTop - appBarBottom;

    // 旧 bug：topInsetFor 在 body 内双重计算 → gap ≈ 100+；修好后 ≈30。
    expect(gap, greaterThan(8),
        reason: '书本不得钻进顶栏（gap=$gap 太小）');
    expect(gap, lessThan(60),
        reason: '书本离顶栏 gap=$gap 过大——顶避让被双重计算（顶栏高被加两次）');
  });

  testWidgets('729：设置页首卡不再被顶栏高顶下一大段（gap 不过大）',
      (tester) async {
    await _pump(tester, const SettingsScreen());

    final appBarBottom = tester.getBottomLeft(find.byType(AppBar)).dy;
    final firstCardTop = tester.getTopLeft(find.text('外观').first).dy;
    final gap = firstCardTop - appBarBottom;

    expect(gap, greaterThanOrEqualTo(0),
        reason: '设置首卡不得钻进顶栏');
    expect(gap, lessThan(50),
        reason: '设置首卡 gap=$gap 过大——bodyTopInsetOf 应只 +8，'
            '旧 topInsetFor 在 body 内会多算一整条顶栏高(70)');
  });

  test('729：724 书笔内间距 4/8 未被回退', () {
    final src =
        File('lib/widgets/agora/agora_guide_book.dart').readAsStringSync();
    expect(src.contains('const SizedBox(height: 4),'), isTrue,
        reason: '书→控制间距应保持 724 的 4');
    expect(src.contains('const SizedBox(height: 8),'), isTrue,
        reason: '控制→笔间距应保持 724 的 8');
  });
}
