import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/models/category_filter.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/category/category_screen.dart';
import 'package:himi_syncwatch/widgets/emby_image.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';

import '../helpers/test_fakes.dart';

Future<void> _pumpScreen(
  WidgetTester tester, {
  FakeEmbyService? emby,
  AppSettings settings = const AppSettings(),
  String collectionType = 'movies',
  EmbyServerConfig? config,
}) async {
  final container = ProviderContainer(
    overrides: [
      settingsProvider.overrideWith((ref) => FakeSettingsNotifier(settings)),
      embyServiceProvider.overrideWith((ref) => emby ?? FakeEmbyService()),
      if (config != null)
        embyConfigProvider.overrideWith(
            (ref) => EmbyConfigNotifier()..setConfig(config)),
    ],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: CategoryScreen(
          libraryId: 'lib1',
          collectionType: collectionType,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('顶栏使用玻璃遮挡板，关闭液态玻璃后仍保留磨砂模糊', (tester) async {
    await _pumpScreen(
      tester,
      settings: const AppSettings(glassUi: false),
    );

    expect(find.byType(GlassBackdrop), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byType(BackdropFilter),
      ),
      findsOneWidget,
    );
  });

  testWidgets('最近添加排序：SortBy=DateLastContentAdded 下传服务端', (tester) async {
    final emby = FakeEmbyService(items: [
      MediaItem(id: 'm1', name: '剧', type: 'Series', posterUrl: ''),
    ]);
    await _pumpScreen(tester, emby: emby);

    expect(SortOption.dateDesc.label, '最近添加');
    expect(SortOption.dateDesc.sortOrder, 'Descending');
    expect(
      SortOption.dateDesc.sortBy,
      'DateLastContentAdded',
      reason: 'DateCreated 是系列首次入库时间、有新集也不变——更新过的'
          '剧集排不到前面；DateLastContentAdded 随子项入库更新',
    );
    expect(emby.lastGetItemsSortBy, 'DateLastContentAdded',
        reason: '默认排序应实际下传服务端');
    expect(emby.lastGetItemsSortOrder, 'Descending');
  });

  testWidgets('分类网格卡片：海报完整 2:3、标题在海报下方、带评分与集数角标', (tester) async {
    await _pumpScreen(
      tester,
      emby: FakeEmbyService(
        items: [
          MediaItem(
            id: 'm1',
            name: '测试影片',
            type: 'Movie',
            posterUrl: '',
            year: '2026',
            communityRating: 8.5,
            indexNumber: 12,
          ),
          MediaItem(
            id: 'm2',
            name: '另一部',
            type: 'Movie',
            posterUrl: '',
          ),
        ],
      ),
    );

    // 不再套黑底 Card
    expect(find.byType(Card), findsNothing);

    final card = find.byKey(const ValueKey('posterCard_m1'));
    expect(card, findsOneWidget);

    final poster = tester.getRect(
      find.descendant(of: card, matching: find.byType(EmbyImage)),
    );
    final title = tester.getRect(
      find.descendant(of: card, matching: find.text('测试影片')),
    );
    final year = tester.getRect(
      find.descendant(of: card, matching: find.text('2026')),
    );

    expect(poster.height, closeTo(poster.width * 1.5, 1.0));
    expect(title.top, greaterThanOrEqualTo(poster.bottom));
    expect(year.top, greaterThanOrEqualTo(title.bottom));

    expect(
      find.descendant(of: card, matching: find.text('8.5')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: card, matching: find.text('12')),
      findsOneWidget,
    );
  });

  group('gridColumns（分类页每行海报数）', () {
    test('自动：TV 每行基准 120 逻辑px（960 宽 → 8 列，原为 5）', () {
      expect(CategoryScreen.gridColumns(width: 960, tvMode: true), 8);
      expect(CategoryScreen.gridColumns(width: 853, tvMode: true), 7);
      expect(CategoryScreen.gridColumns(width: 1280, tvMode: true), 10);
      expect(CategoryScreen.gridColumns(width: 1920, tvMode: true), 14,
          reason: '超宽封顶 14 列');
    });

    test('自动：非 TV 分支（703e B1 加密：宽屏 /153，窄屏 /78）', () {
      expect(CategoryScreen.gridColumns(width: 960, tvMode: false), 6);
      expect(CategoryScreen.gridColumns(width: 1800, tvMode: false), 11);
      expect(CategoryScreen.gridColumns(width: 601, tvMode: false), 3);
      expect(CategoryScreen.gridColumns(width: 500, tvMode: false), 6);
      expect(CategoryScreen.gridColumns(width: 380, tvMode: false), 4);
      expect(CategoryScreen.gridColumns(width: 9600, tvMode: false), 12,
          reason: '非 TV 宽屏封顶 12 列');
    });

    test('指定列数优先，屏幕放不下自动压回（每列 ≥80 逻辑px）', () {
      expect(
        CategoryScreen.gridColumns(width: 960, tvMode: true, columns: 10),
        10,
      );
      expect(
        CategoryScreen.gridColumns(width: 960, tvMode: false, columns: 12),
        12,
      );
      // 380 宽最多 4 列 → 指定 10 压回 4
      expect(
        CategoryScreen.gridColumns(width: 380, tvMode: false, columns: 10),
        4,
        reason: '每列不低于 80 逻辑px',
      );
      // 960 宽上限 12 → 指定 14 压回 12；TV 上限 14 → 指定 14 保留
      expect(
        CategoryScreen.gridColumns(width: 960, tvMode: false, columns: 14),
        12,
      );
      expect(
        CategoryScreen.gridColumns(width: 1920, tvMode: true, columns: 14),
        14,
      );
      // 窄屏自动 4 不受指定影响之外，指定 1 列也允许（超宽海报）
      expect(
        CategoryScreen.gridColumns(width: 380, tvMode: false, columns: 1),
        1,
      );
    });
  });

  group('背景跟随主题色', () {
    BoxDecoration _backgroundDecoration(WidgetTester tester) {
      final container = tester.widget<AnimatedContainer>(
        find.byKey(const Key('categoryBackground')),
      );
      return container.decoration! as BoxDecoration;
    }

    testWidgets('未设主题色：背景透明透出 wash（N44）', (tester) async {
      await _pumpScreen(tester);
      final deco = _backgroundDecoration(tester);
      // N44：页面背景透明——main_shell 海报氛围 wash 透出（非首页同款）。
      expect(deco.color, Colors.transparent, reason: 'N44 透明透出 wash');
      expect(deco.gradient, isNull, reason: '页面不再自渲染渐变');
    });

    testWidgets('设主题色：背景透明无强染（N44）', (
      tester,
    ) async {
      await _pumpScreen(
        tester,
        settings: const AppSettings(themeColor: 0xFF6366F1),
      );
      final deco = _backgroundDecoration(tester);

      // N41/N44：主题色不得染背景——页面透明透出海报 wash。
      expect(deco.color, Colors.transparent, reason: 'N44 透明透出 wash');
      expect(deco.gradient, isNull, reason: '主题色退出背景（无自渲染渐变）');
    });
  });

  group('筛选面板', () {
    /// 打开面板并选择「未播放」+ 类型「动作」后确认。
    Future<void> _applyFilter(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('categoryFilterButton')));
      await tester.pumpAndSettle();

      // 播放状态 → 未播放
      await tester.tap(find.byType(DropdownButton<WatchStatusFilter>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('未播放').last);
      await tester.pumpAndSettle();

      // 类型 → + → 勾选「动作」→ 确认
      await tester.tap(find.byKey(const Key('filterAdd_类型_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('filterPick_类型_动作')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('filterPick_类型_confirm')));
      await tester.pumpAndSettle();

      // 应用筛选
      await tester.tap(find.byKey(const Key('filterConfirmButton')));
      await tester.pumpAndSettle();
    }

    testWidgets('筛选确认后 filters/genres 下传服务端并重载分页', (tester) async {
      final emby = FakeEmbyService(
        items: [MediaItem(id: 'm1', name: '片', type: 'Movie', posterUrl: '')],
        filterOptions: const MediaFilterOptions(
          genres: ['动作', '科幻'],
          years: [2024, 2023],
          ratings: ['R'],
        ),
      );
      await _pumpScreen(tester, emby: emby);
      expect(emby.lastGetItemsFilters, isNull);

      await _applyFilter(tester);

      expect(emby.lastGetItemsFilters, 'IsUnplayed');
      expect(emby.lastGetItemsGenres, '动作');
      expect(emby.lastFilterOptionsParentId, 'lib1',
          reason: '可选项限定当前分类库');
      expect(emby.lastFilterOptionsIncludeItemTypes, 'Movie',
          reason: '电影库可选项按 Movie 限定');
      expect(
        tester
            .widget<IconButton>(find.descendant(
              of: find.byKey(const Key('categoryFilterButton')),
              matching: find.byType(IconButton),
            ))
            .icon,
        isA<Icon>().having((i) => i.color, 'color', isNotNull),
        reason: '筛选激活时按钮着色',
      );
    });

    testWidgets('进页即预取可选项；打开面板不重复请求（v1.1.235）', (tester) async {
      var fetchCount = 0;
      final emby = FakeEmbyService(
        items: const [],
        filterOptions: const MediaFilterOptions(years: [2024]),
      );
      // 计数包装：getFilterOptions 每次调用 +1
      final counting = _CountingEmbyService(emby, () => fetchCount++);
      await _pumpScreen(tester, emby: counting);

      // 进页 initState 已后台预取一次
      expect(fetchCount, 1, reason: '进入分类页即预取可选项');

      // 打开面板走缓存，不再重复请求
      await tester.tap(find.byKey(const Key('categoryFilterButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('filterCancelButton')));
      await tester.pumpAndSettle();
      expect(fetchCount, 1, reason: '打开面板复用预取缓存，不重复请求');

      // 再次打开仍不重复
      await tester.tap(find.byKey(const Key('categoryFilterButton')));
      await tester.pumpAndSettle();
      expect(fetchCount, 1, reason: '同一类型范围内只请求一次可选项');
      await tester.tap(find.byKey(const Key('filterCancelButton')));
      await tester.pumpAndSettle();
    });

    testWidgets('类型范围变更后失效并重新预取（v1.1.235）', (tester) async {
      var fetchCount = 0;
      final emby = FakeEmbyService(
        items: const [],
        filterOptions: const MediaFilterOptions(years: [2024]),
      );
      final counting = _CountingEmbyService(emby, () => fetchCount++);
      // 'all' 库显示筛选 chips，默认 FilterOption.all（全部），预取一次
      await _pumpScreen(tester, emby: counting, collectionType: 'all');
      expect(fetchCount, 1, reason: '进库预取一次');

      // 点「剧集」chip → 类型范围 null→Series → 缓存失效并按新范围重取
      await tester.tap(find.text('剧集'));
      await tester.pumpAndSettle();
      expect(fetchCount, 2, reason: '类型范围变化后重新预取');
      expect(emby.lastFilterOptionsIncludeItemTypes, 'Series',
          reason: '新预取按剧集范围请求');
    });

    testWidgets('先弹后填：面板立即弹出，可选项就绪后补上（防重入，v1.1.235）', (tester) async {
      // 用受控 Future 卡住 getFilterOptions，还原「可选项仍在加载」的场景。
      final gate = Completer<MediaFilterOptions>();
      final emby = _GatedEmbyService(
        FakeEmbyService(items: const []),
        gate,
      );
      await _pumpScreen(tester, emby: emby);

      final btn = find.byKey(const Key('categoryFilterButton'));
      await tester.tap(btn);
      await tester.pump();

      // 先弹后填：不等可选项请求，面板立即弹出且播放状态可用
      expect(find.byKey(const Key('filterPanelBody')), findsOneWidget,
          reason: '面板不等可选项请求，立即弹出');
      expect(find.byKey(const Key('filterConfirmButton')), findsOneWidget);
      expect(find.byKey(const Key('filterOptionsLoading')), findsOneWidget,
          reason: '可选项未就绪时显示加载提示');

      // 防重入：面板打开期间按钮置灰，杜绝二次 _openFilterPanel
      expect(tester.widget<IconButton>(find.descendant(of: btn, matching: find.byType(IconButton))).onPressed, isNull);

      // 可选项就绪 → 补上年份分组，加载提示消失
      gate.complete(const MediaFilterOptions(years: [2024]));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('filterOptionsLoading')), findsNothing);
      expect(find.text('年份'), findsOneWidget);

      // 关闭后按钮恢复可点
      await tester.tap(find.byKey(const Key('filterCancelButton')));
      await tester.pumpAndSettle();
      expect(tester.widget<IconButton>(find.descendant(of: btn, matching: find.byType(IconButton))).onPressed, isNotNull,
          reason: '面板关闭后按钮恢复可点');
    });

    testWidgets('筛选后无结果显示「筛选无匹配项」', (tester) async {
      final emby = FakeEmbyService(
        items: const [],
        filterOptions: const MediaFilterOptions(years: [2024]),
      );
      await _pumpScreen(tester, emby: emby);
      expect(find.text('暂无内容'), findsOneWidget);

      await tester.tap(find.byKey(const Key('categoryFilterButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButton<WatchStatusFilter>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('已播放').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('filterConfirmButton')));
      await tester.pumpAndSettle();

      expect(find.text('筛选无匹配项'), findsOneWidget);
      expect(find.text('暂无内容'), findsNothing);
    });
  });

  group('飞牛影视（拍板 700：去 tab + 官方八维筛选）', () {
    EmbyServerConfig fnosConfig() => EmbyServerConfig(
          id: 'cfg1',
          serverType: ServerTypes.fnos,
          serverUrl: 'http://nas:8005',
          serverName: '飞牛',
          serverId: 's1',
          username: 'u',
        );

    testWidgets('库页隐藏「全部/电影/剧集」tab（库是啥显示啥）', (tester) async {
      final emby = FakeEmbyService(
        items: [MediaItem(id: 'm1', name: '片', type: 'Movie', posterUrl: '')],
      );
      // 'all' 库在 Emby 下显示三 tab（对照见「类型范围变更」用例）
      await _pumpScreen(tester,
          emby: emby, collectionType: 'all', config: fnosConfig());
      expect(find.text('全部'), findsNothing, reason: '飞牛去掉类型 tab');
      expect(find.text('电影'), findsNothing);
      expect(find.text('剧集'), findsNothing);
      expect(find.text('片'), findsOneWidget, reason: '列表正常渲染');
    });

    testWidgets('八维筛选确认后 filterTags 下传服务端（genres int 标量）',
        (tester) async {
      final emby = FakeEmbyService(
        items: [MediaItem(id: 'm1', name: '片', type: 'Movie', posterUrl: '')],
        filterOptions: const MediaFilterOptions(
          groups: [
            MediaFilterGroup(
              id: MediaFilterGroup.idGenres,
              label: '类型',
              options: [MediaFilterChoice(value: '3', label: '动画')],
            ),
          ],
        ),
      );
      await _pumpScreen(tester,
          emby: emby, collectionType: 'all', config: fnosConfig());

      await tester.tap(find.byKey(const Key('categoryFilterButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('filterChoice_genres_3')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('filterConfirmButton')));
      await tester.pumpAndSettle();

      expect(emby.lastGetItemsFilterTags, {'genres': 3});
    });
  });
}

/// 计数包装：统计 getFilterOptions 调用次数，其余转发给内嵌 fake。
class _CountingEmbyService extends FakeEmbyService {
  _CountingEmbyService(this.inner, this.onCall);

  final FakeEmbyService inner;
  final void Function() onCall;

  @override
  Future<MediaFilterOptions> getFilterOptions({
    String? parentId,
    String? includeItemTypes,
  }) async {
    onCall();
    return inner.getFilterOptions(
      parentId: parentId,
      includeItemTypes: includeItemTypes,
    );
  }
}

/// 受控包装：getFilterOptions 挂起在 [gate] 上，便于构造「请求未返回时连点」竞态。
class _GatedEmbyService extends FakeEmbyService {
  _GatedEmbyService(this.inner, this.gate);

  final FakeEmbyService inner;
  final Completer<MediaFilterOptions> gate;

  @override
  Future<MediaFilterOptions> getFilterOptions({
    String? parentId,
    String? includeItemTypes,
  }) =>
      gate.future;
}
