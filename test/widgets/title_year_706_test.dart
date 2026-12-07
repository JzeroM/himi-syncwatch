import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/widgets/poster_card.dart';
import 'package:himi_syncwatch/widgets/server_title_dropdown.dart';

import '../helpers/test_fakes.dart';

/// 706：标题胶囊字号收敛 + 海报年份去胶囊。
void main() {
  testWidgets('标题胶囊：15px / 线高 ≤20（不再继承 AppBar 22px）', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith((ref) => FakeSettingsNotifier()),
        ],
        child: const MaterialApp(
          home: Scaffold(
            appBar: null,
            body: Center(child: ServerTitleDropdown()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 找到胶囊里的标题文本（HIMI 兜底标签）。
    final titleText = tester.widget<Text>(find.text('HIMI'));
    final size = titleText.style?.fontSize;
    expect(size, isNotNull, reason: '必须显式声明字号');
    expect(size! >= 15 && size <= 16, isTrue,
        reason: '706 拍板 15px（22px 撑爆胶囊观感）');

    // 实际渲染行高不超过 20（防字号/线高回退把胶囊撑爆）。
    final rendered = tester.getSize(find.text('HIMI'));
    expect(rendered.height, lessThanOrEqualTo(20),
        reason: '文字行高 ≤20（44 高胶囊内留白舒适）');
  });

  testWidgets('海报卡年份：纯文字（不再被胶囊徽章包裹）', (tester) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: ProviderContainer(overrides: [
          settingsProvider.overrideWith((ref) => FakeSettingsNotifier()),
        ]),
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 140,
              child: PosterCard(
                item: MediaItem(
                  id: 'm1',
                  name: '影片',
                  type: 'Movie',
                  year: '2024',
                ),
                width: 140,
                onTap: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('2024'), findsOneWidget, reason: '年份仍显示');

    // 年份外层不应再是带底色的胶囊 Container（BoxDecoration + 圆角）。
    final yearText = find.text('2024');
    final containers = find.ancestor(
      of: yearText,
      matching: find.byType(Container),
    );
    var hasPill = false;
    for (final element in containers.evaluate()) {
      final w = element.widget as Container;
      final d = w.decoration;
      if (d is BoxDecoration && d.color != null) {
        hasPill = true;
        break;
      }
    }
    expect(hasPill, isFalse, reason: '706 用户拍板：年份不要胶囊（纯文字副标题）');
  });
}
