import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/category_filter.dart';

void main() {
  group('CategoryFilter 查询参数拼接', () {
    test('空筛选：全部参数为 null、isEmpty', () {
      const f = CategoryFilter.empty;
      expect(f.isEmpty, isTrue);
      expect(f.isNotEmpty, isFalse);
      expect(f.watchStatusParam, isNull);
      expect(f.genresParam, isNull);
      expect(f.yearsParam, isNull);
      expect(f.ratingsParam, isNull);
    });

    test('播放状态映射 Emby Filters 值；任意 → null', () {
      expect(WatchStatusFilter.any.embyValue, isNull);
      expect(
        const CategoryFilter(watchStatus: WatchStatusFilter.watched)
            .watchStatusParam,
        'IsPlayed',
      );
      expect(
        const CategoryFilter(watchStatus: WatchStatusFilter.unwatched)
            .watchStatusParam,
        'IsUnplayed',
      );
      expect(
        const CategoryFilter(watchStatus: WatchStatusFilter.resumable)
            .watchStatusParam,
        'IsResumable',
      );
    });

    test('多选分隔符：Genres/Ratings 管道符、Years 逗号', () {
      final f = CategoryFilter(
        genres: {'动作', '科幻'},
        years: {2024, 2023},
        ratings: {'PG-13', 'R'},
      );
      expect(f.genresParam!.split('|').toSet(), {'动作', '科幻'});
      expect(f.yearsParam, anyOf('2024,2023', '2023,2024'));
      expect(f.ratingsParam, anyOf('PG-13|R', 'R|PG-13'));
      expect(f.isEmpty, isFalse);
    });

    test('copyWith 替换指定维度、保留其余', () {
      final f = CategoryFilter.empty.copyWith(
        watchStatus: WatchStatusFilter.watched,
        genres: {'动作'},
      );
      expect(f.watchStatus, WatchStatusFilter.watched);
      expect(f.genres, {'动作'});
      expect(f.years, isEmpty);

      final cleared = f.copyWith(watchStatus: WatchStatusFilter.any);
      expect(cleared.watchStatus, WatchStatusFilter.any);
      expect(cleared.genres, {'动作'});
    });

    test('相等性：集合内容比较（与插入顺序无关）', () {
      final a = CategoryFilter(genres: {'动作', '科幻'}, years: {2024});
      final b = CategoryFilter(genres: {'科幻', '动作'}, years: {2024});
      final c = CategoryFilter(genres: {'动作'}, years: {2024});
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(c));
    });
  });

  group('MediaFilterOptions 分组可用性', () {
    test('全空 → isEmpty、各组隐藏', () {
      const o = MediaFilterOptions();
      expect(o.isEmpty, isTrue);
      expect(o.hasGenres, isFalse);
      expect(o.hasYears, isFalse);
      expect(o.hasRatings, isFalse);
    });

    test('任一组非空 → 对应 has 为 true', () {
      const o = MediaFilterOptions(years: [2024]);
      expect(o.isEmpty, isFalse);
      expect(o.hasYears, isTrue);
      expect(o.hasGenres, isFalse);
    });
  });

  group('飞牛八维单选（fnosFilterTags 官方值形态，2026-12 实测）', () {
    test('genres 整数标量、其余字符串标量（数组必炸，官方只收单标量）', () {
      const f = CategoryFilter(fnSelections: {
        MediaFilterGroup.idGenres: '3',
        'resolution': '4k',
        'color_range': 'SDR',
        'locate': 'JP',
        'decade': '2010s',
        'recognition_status': '2',
        'watched': '0',
      });
      expect(f.fnosFilterTags, {
        'genres': 3,
        'resolution': '4k',
        'color_range': 'SDR',
        'locate': 'JP',
        'decade': '2010s',
        'recognition_status': '2',
        'watched': '0',
      });
    });

    test('genres 非数字 → 0 兜底；空选 → 空 map', () {
      const bad = CategoryFilter(fnSelections: {MediaFilterGroup.idGenres: 'x'});
      expect(bad.fnosFilterTags, {'genres': 0});
      expect(CategoryFilter.empty.fnosFilterTags, isEmpty);
    });

    test('每维单选：同键覆盖（Map 单值语义）、计入 isEmpty/相等性', () {
      const a = CategoryFilter(fnSelections: {'watched': '1'});
      const b = CategoryFilter(fnSelections: {'watched': '1'});
      const c = CategoryFilter(fnSelections: {'watched': '0'});
      expect(a.isEmpty, isFalse);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(c));
      final updated =
          a.copyWith(fnSelections: {'watched': '0', 'resolution': '4k'});
      expect(updated.fnSelections, {'watched': '0', 'resolution': '4k'});
      expect(a.fnSelections, {'watched': '1'}, reason: 'copyWith 不改原对象');
    });
  });
}
