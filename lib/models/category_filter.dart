/// 播放状态筛选（Emby `/Items` 的 `Filters` 参数子集）。
enum WatchStatusFilter {
  any('任意', null),
  watched('已播放', 'IsPlayed'),
  unwatched('未播放', 'IsUnplayed'),
  resumable('继续观看', 'IsResumable');

  final String label;
  final String? embyValue;
  const WatchStatusFilter(this.label, this.embyValue);
}

/// 筛选维度选项（飞牛 tags 多维；[value] 即下发服务端的标量值）。
class MediaFilterChoice {
  const MediaFilterChoice({required this.value, required this.label});

  /// 下发值（genres 为数字 id 字符串，其余为枚举原值字符串）。
  final String value;
  final String label;
}

/// 筛选维度组（飞牛官方八维数据驱动：类型/分辨率/视频动态范围/音频规格/
/// 国家地区/发行年份/匹配状态/是否已观看）。每维**单选**（官方服务端 tags
/// 只收单标量，数组一律 Internal Error——2026-12 实测）。
///
/// [id] 即 fnOS `item/list` 的 tags 键名（注意官方键名单复数混用：
/// `resolution`/`decade` 单数、`color_range` 等下划线形）。
class MediaFilterGroup {
  const MediaFilterGroup({
    required this.id,
    required this.label,
    required this.options,
  });

  /// fnOS tags 键名（[CategoryFilter.fnosFilterTags] 按此装配）。
  final String id;
  final String label;
  final List<MediaFilterChoice> options;

  /// 需整数标量的组（官方 `genres` 实测只收 int，字符串/数组均 -4）。
  static const String idGenres = 'genres';
}

/// 筛选面板可选项。
/// - Emby：`GET /Items/Filters` 三组多选（[genres]/[years]/[ratings]），
///   某组为空时面板隐藏该行（服务端无该维度数据）；
/// - 飞牛：官方八维 [groups]（每维单选），[groups] 非空时面板走组模式。
class MediaFilterOptions {
  const MediaFilterOptions({
    this.genres = const [],
    this.years = const [],
    this.ratings = const [],
    this.groups = const [],
  });

  final List<String> genres;
  final List<int> years;
  final List<String> ratings;

  /// 飞牛官方八维（数据驱动单选组）；Emby 恒空。
  final List<MediaFilterGroup> groups;

  bool get hasGenres => genres.isNotEmpty;
  bool get hasYears => years.isNotEmpty;
  bool get hasRatings => ratings.isNotEmpty;
  bool get hasGroups => groups.isNotEmpty;
  bool get isEmpty =>
      !hasGenres && !hasYears && !hasRatings && !hasGroups;
}

/// 分类页 / 收藏页的服务端筛选条件。
/// - Emby：播放状态单选 + 类型/年份/分级多选（「或」语义，一次查询）；
/// - 飞牛：官方八维**每维单选**（[fnSelections]，组 id → 选项值），多维间
///   「与」语义——服务端 tags 只收单标量（数组一律 Internal Error，2026-12
///   实测），故每维至多一个值。
class CategoryFilter {
  const CategoryFilter({
    this.watchStatus = WatchStatusFilter.any,
    this.genres = const {},
    this.years = const {},
    this.ratings = const {},
    this.fnSelections = const {},
  });

  static const CategoryFilter empty = CategoryFilter();

  final WatchStatusFilter watchStatus;
  final Set<String> genres;
  final Set<int> years;
  final Set<String> ratings;

  /// 飞牛八维单选（组 id（= tags 键名）→ 选项值字符串）。
  final Map<String, String> fnSelections;

  bool get isEmpty =>
      watchStatus == WatchStatusFilter.any &&
      genres.isEmpty &&
      years.isEmpty &&
      ratings.isEmpty &&
      fnSelections.isEmpty;

  bool get isNotEmpty => !isEmpty;

  /// `Filters` 参数增量（仅播放状态；收藏页会与 `IsFavorite` 合并）。
  String? get watchStatusParam => watchStatus.embyValue;

  /// `Genres` 参数：管道符分隔（Emby 约定）。
  String? get genresParam =>
      genres.isEmpty ? null : genres.join('|');

  /// `Years` 参数：逗号分隔（Emby 约定）。
  String? get yearsParam =>
      years.isEmpty ? null : years.join(',');

  /// `OfficialRatings` 参数：管道符分隔（Emby 约定）。
  String? get ratingsParam =>
      ratings.isEmpty ? null : ratings.join('|');

  /// 飞牛 `item/list` 的 tags 增量（不含隐藏 `type`——库分类约束由适配器
  /// 始终附加）。值形态按官方实测：`genres` **int 标量**，其余**字符串
  /// 标量**（`watched` '0'/'1'、`recognition_status` '1'/'2'/'3'…）。
  Map<String, Object?> get fnosFilterTags {
    if (fnSelections.isEmpty) return const {};
    final out = <String, Object?>{};
    for (final e in fnSelections.entries) {
      out[e.key] = e.key == MediaFilterGroup.idGenres
          ? (int.tryParse(e.value) ?? 0)
          : e.value;
    }
    return out;
  }

  CategoryFilter copyWith({
    WatchStatusFilter? watchStatus,
    Set<String>? genres,
    Set<int>? years,
    Set<String>? ratings,
    Map<String, String>? fnSelections,
  }) {
    return CategoryFilter(
      watchStatus: watchStatus ?? this.watchStatus,
      genres: genres ?? this.genres,
      years: years ?? this.years,
      ratings: ratings ?? this.ratings,
      fnSelections: fnSelections ?? this.fnSelections,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CategoryFilter &&
      other.watchStatus == watchStatus &&
      other.genres.length == genres.length &&
      other.genres.containsAll(genres) &&
      other.years.length == years.length &&
      other.years.containsAll(years) &&
      other.ratings.length == ratings.length &&
      other.ratings.containsAll(ratings) &&
      other.fnSelections.length == fnSelections.length &&
      other.fnSelections.entries
          .every((e) => fnSelections[e.key] == e.value);

  @override
  int get hashCode => Object.hash(
      watchStatusHash, genresHash, yearsHash, ratingsHash, fnSelectionsHash);

  int get watchStatusHash => watchStatus.index;
  int get genresHash => Object.hashAllUnordered(genres);
  int get yearsHash => Object.hashAllUnordered(years);
  int get ratingsHash => Object.hashAllUnordered(ratings);
  int get fnSelectionsHash => Object.hashAllUnordered(
      fnSelections.entries.map((e) => Object.hash(e.key, e.value)));
}
