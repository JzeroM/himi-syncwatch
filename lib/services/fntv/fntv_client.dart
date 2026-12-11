import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'package:himi_syncwatch/services/emby_user_agent.dart';

import 'fntv_auth.dart';

/// 700：飞牛影视（fnOS FnNas）API 客户端。
///
/// 端点面（经 fnmedia/fntv-electron、AniBox、nexus-media 交叉核对，
/// 路径 `/v/api/v1`）：
/// 登录 `login`、媒体库 `mediadb/list`、条目 `item/list`（POST）、
/// 季/集 `season|episode/list`、详情 `item/{guid}`、搜索 `search/list?q=`、
/// 海报 `sys/img{path}`、取流 `stream`/`stream/list`、
/// range 直链 `media/range/{guid}`、字幕 `subtitle/dl/{guid}`、
/// 已看 `item/watched`、播放记录 `play/record`、续播清单 `play/list`。
///
/// **响应信封**：所有 JSON 端点返回 `{code, msg, data}`，`code == 0` 成功
/// （本类自动解包出 `data`）；签名失效（`invalid sign`）自动换 nonce 重签
/// 一次；令牌失效（HTTP 401/403 或 code 语义）自动重登并重放。
///
/// 鉴权：`Authx` 签名头（[genFnAuthx]）+ `Authorization: <token>`。
class FnTvClient {
  FnTvClient({
    required this.baseUrl,
    required this.username,
    this.password = '',
    this.token = '',
    this.userAgent,
    this.onTokenRefresh,
    http.Client? client,
    this.timeout = const Duration(seconds: 30),
  }) : _client = client ?? http.Client();

  /// API 基地址（如 `http://192.168.1.100:8005`，可含路径前缀）。
  final String baseUrl;
  final String username;
  final String password;
  String token;

  /// 每服务器自定义 User-Agent（空 = 默认 `kEmbyUserAgent`）。
  /// 700：此前 API 请求裸 `Dart/3.x (dart:io)` 默认 UA——遇 UA 白名单
  /// 网关（699 实测存在）全部被拦，与图片/播放器口径统一注入生效 UA。
  final String? userAgent;
  final void Function(String token)? onTokenRefresh;
  final http.Client _client;
  final Duration timeout;

  String get _ua => resolveEmbyUserAgent(userAgent);

  bool _reloginAttempted = false;

  String get _base => baseUrl.replaceAll(RegExp(r'/+$'), '');

  /// 账号密码登录，成功后返回 token（并触发 [onTokenRefresh]）。
  Future<String> login() async {
    final data = await call('post', '/v/api/v1/login', data: {
      'app_name': 'trimemedia-web',
      'username': username,
      'password': password,
    });
    final t = (data as Map?)?['token'];
    if (t is! String || t.isEmpty) {
      throw const FnTvException('登录成功但未返回 token');
    }
    token = t;
    _reloginAttempted = false;
    onTokenRefresh?.call(t);
    return t;
  }

  /// 令牌有效性校验（`user/info`）；401/403 会触发自动重登。
  Future<bool> validateToken() async {
    try {
      await call('get', '/v/api/v1/user/info');
      return true;
    } on FnTvException {
      return false;
    }
  }

  // ── 媒体库/浏览 ──────────────────────────────────────────────

  /// 媒体库列表（`mediadb/list`）。
  Future<List<dynamic>> mediadbList() async {
    final data = await call('get', '/v/api/v1/mediadb/list');
    return data is List ? data : const [];
  }

  /// 条目列表（POST；库级浏览走 [ancestorGuid] + [tags]，目录下钻走
  /// [parentGuid]——fnOS 两者语义不同：库 guid 填 parent_guid 恒返回空）。
  ///
  /// 真机语义（fnOS 0.4.x）：`page` 1 起始；两者都不传时服务端默认
  /// `page_size=500` 静默截断大库，全量拉取务必显式分页。
  /// 返回 `{total, list}`（[FnTvItemList]）。
  Future<FnTvItemList> itemList({
    String parentGuid = '',
    String ancestorGuid = '',
    Map<String, Object?>? tags,
    int excludeFolder = 0,
    String sortColumn = 'sort_title',
    String sortType = 'ASC',
    int? page,
    int? pageSize,
  }) async {
    final data = await call('post', '/v/api/v1/item/list', data: {
      if (parentGuid.isNotEmpty) 'parent_guid': parentGuid,
      if (ancestorGuid.isNotEmpty) 'ancestor_guid': ancestorGuid,
      if (tags != null && tags.isNotEmpty) 'tags': tags,
      'exclude_folder': excludeFolder,
      'sort_column': sortColumn,
      'sort_type': sortType,
      if (page != null) 'page': page,
      if (pageSize != null) 'page_size': pageSize,
    });
    return FnTvItemList.fromData(data);
  }

  /// 剧集所属季列表。
  Future<List<dynamic>> seasonList(String tvGuid) async {
    final data = await call('get', '/v/api/v1/season/list/$tvGuid');
    return data is List ? data : const [];
  }

  /// 某季的分集列表。
  Future<List<dynamic>> episodeList(String parentGuid) async {
    final data = await call('get', '/v/api/v1/episode/list/$parentGuid');
    return data is List ? data : const [];
  }

  /// 条目详情（比列表多 logos/backdrops/original_title 等字段）。
  Future<Map<String, dynamic>> itemDetail(String guid) async {
    final data = await call('get', '/v/api/v1/item/$guid');
    return data is Map<String, dynamic> ? data : <String, dynamic>{};
  }

  /// 全库搜索（`search/list?q=`；返回条目列表）。
  ///
  /// 【签名口径·实测】GET 带查询串时，签名 data = `q=原文` 的 UTF-8 字节
  /// （不是空、不是 URL 编码、不是 JSON）——与 synctv `authx_data(path,
  /// canonical_query)` 同款；查询串按 k=v&k=v 序拼接。
  Future<List<dynamic>> search(String keyword) async {
    final data = await call('get', '/v/api/v1/search/list',
        query: {'q': keyword});
    return data is List ? data : const [];
  }

  /// 重建搜索索引（新库刮削后媒体不进搜索索引的根因；幂等维护）。
  Future<bool> searchRebuild() async {
    await call('post', '/v/api/v1/search/rebuild', data: {});
    return true;
  }

  /// 搜索索引健康（`{rebuilding: bool}`）。
  Future<Map<String, dynamic>> searchIndexStatus() async {
    final data = await call('get', '/v/api/v1/search/indexStatus');
    return data is Map<String, dynamic> ? data : <String, dynamic>{};
  }

  /// 各媒体库计数（`{libGuid: n, movie: n, tv: n, total: n, favorite: n}`）。
  Future<Map<String, dynamic>> mediadbSum() async {
    final data = await call('get', '/v/api/v1/mediadb/sum');
    return data is Map<String, dynamic> ? data : <String, dynamic>{};
  }

  /// 上传临时图（`POST /image/temp/upload`，multipart `file` + `image_type`）。
  ///
  /// 752 真机实证：字段名 `file` + `image_type`（poster/backdrop/logo/thumb），
  /// 响应信封 `data: {filename, hash_path, expire_time}`——后续 [setPoster]
  /// 的 `poster` 传 **filename**（hash_path 会报 `File Not exist`）。
  Future<Map<String, dynamic>> uploadPosterTemp(
    List<int> bytes, {
    String filename = 'cover.png',
    String imageType = 'poster',
  }) async {
    final path = '/v/api/v1/image/temp/upload';
    final uri = Uri.parse('$_base$path');
    final request = http.MultipartRequest('POST', uri)
      ..headers.addAll({
        'Cookie': 'mode=relay',
        'User-Agent': _ua,
        // multipart 无 JSON 业务体 → Authx 空 body 签名（真机实证口径）。
        'Authx': genFnAuthx(path),
        if (token.isNotEmpty) 'Authorization': token,
      })
      ..fields['image_type'] = imageType
      ..files.add(http.MultipartFile.fromBytes('file', bytes, filename: filename));
    final streamed = await request.send().timeout(timeout);
    final resp = await http.Response.fromStream(streamed);
    if (resp.statusCode >= 400) {
      throw FnTvException('上传封面失败（HTTP ${resp.statusCode}）：$path',
          code: resp.statusCode, kind: FnTvExceptionKind.server);
    }
    final decoded = _tryDecode(resp.bodyBytes);
    if (decoded is Map && decoded['code'] != null) {
      if (decoded['code'] != 0) {
        throw FnTvException(
            '${decoded['msg'] ?? '上传封面失败'}：$path',
            code: decoded['code'] is int ? decoded['code'] as int : null);
      }
      final data = decoded['data'];
      return data is Map<String, dynamic> ? data : <String, dynamic>{};
    }
    throw FnTvException('响应不是合法 JSON：$path');
  }

  /// 设置媒体库封面（`POST /mdb/setPoster`；`/mediadb/` 前缀 501，勿改）。
  ///
  /// [posterType] 1 = 单图自定义（[poster] 传 [uploadPosterTemp] 的
  /// `filename`）；0 = 恢复自动拼贴（[poster] 传空串）。
  Future<void> setPoster(String guid, int posterType, String poster) async {
    await call('post', '/v/api/v1/mdb/setPoster',
        data: {'guid': guid, 'poster_type': posterType, 'poster': poster});
  }

  /// 类型标签映射（`[{id, value}]`，genres 数字 ID → 中文名）。
  Future<List<dynamic>> tagGenres() async {
    final data = await call('get', '/v/api/v1/tag/genres', query: {'lan': 'zh-CN'});
    return data is List ? data : const [];
  }

  /// 筛选标签面（genres IDs / resolutions / color_range / audio_type…）。
  Future<Map<String, dynamic>> tagList({String ancestorGuid = ''}) async {
    final data = await call('get', '/v/api/v1/tag/list',
        query: {if (ancestorGuid.isNotEmpty) 'ancestor_guid': ancestorGuid});
    return data is Map<String, dynamic> ? data : <String, dynamic>{};
  }

  /// ISO3166 国家码 → 本地化名（`tag/iso3166?lan=zh-CN` 实测 `[{key, value}]`）。
  Future<List<dynamic>> tagIso3166({String lan = 'zh-CN'}) async {
    final data =
        await call('get', '/v/api/v1/tag/iso3166', query: {'lan': lan});
    return data is List ? data : const [];
  }

  /// 演职员（官方路由表 `POST /person/list/:guid`，实测 `{total, list}`：
  /// name/original_name/role/job/order/profile_path/…；GET 方法 501）。
  Future<Map<String, dynamic>> personList(String itemGuid) async {
    final data = await call('post', '/v/api/v1/person/list/$itemGuid', data: {});
    return data is Map<String, dynamic> ? data : <String, dynamic>{};
  }

  /// 海报图 URL（真机验证规则：{base}/v/api/v1/sys/img{posterPath}?w=400）。
  String imageUrl(String posterPath, {int width = 400}) {
    if (posterPath.startsWith('http')) return posterPath;
    final p = posterPath.startsWith('/') ? posterPath : '/$posterPath';
    return '$_base/v/api/v1/sys/img$p?w=$width';
  }

  /// 图片请求头（Authx 对**含查询串**的完整路径签名 + token）。
  Map<String, String> imageHeaders(String posterPath, {int width = 400}) {
    final p = posterPath.startsWith('/') ? posterPath : '/$posterPath';
    return {
      'Authx': genFnAuthx('/v/api/v1/sys/img$p?w=$width'),
      if (token.isNotEmpty) 'Authorization': token,
    };
  }

  // ── 播放 ────────────────────────────────────────────────────

  /// 播放信息（含断点 `ts`、默认流 `media_guid`、`video_guid`/`audio_guid`
  /// 服务端记忆轨与条目元数据）。
  Future<Map<String, dynamic>> playInfo(String itemGuid) async {
    final data = await call('post', '/v/api/v1/play/info', data: {
      'item_guid': itemGuid,
    });
    return data is Map<String, dynamic> ? data : <String, dynamic>{};
  }

  /// 流列表（files / video_streams / audio_streams / subtitle_streams）。
  ///
  /// 真机：服务端对未缓存的 4K 大文件可能预扫描 25s+，调用方可放宽超时。
  Future<Map<String, dynamic>> streamList(String itemGuid,
      {Duration? timeout}) async {
    final data = await call('get', '/v/api/v1/stream/list/$itemGuid',
        timeout: timeout);
    return data is Map<String, dynamic> ? data : <String, dynamic>{};
  }

  /// 取流（换链：`header.User-Agent` 声明播放端 UA、`ip` 伪 IP、`level: 1`；
  /// 返回 qualities / direct_link_qualities / 所需请求头）。
  Future<Map<String, dynamic>> stream(String mediaGuid,
      {String? userAgent}) async {
    final out = await call('post', '/v/api/v1/stream', data: {
      'header': {'User-Agent': [userAgent ?? 'HIMI/1.0 (mpv)']},
      'level': 1,
      'media_guid': mediaGuid,
      'ip': fnStringToUuid(username),
    });
    return out is Map<String, dynamic> ? out : <String, dynamic>{};
  }

  /// range 直链地址（mpv 可直接播；鉴权走 [videoUrlHeaders] 头）。
  String videoUrl(String mediaGuid) {
    return '$_base/v/api/v1/media/range/$mediaGuid';
  }

  /// range 直链的请求头（与 fnmedia 本地代理转发口径一致：`Authorization`
  /// + Cookie 即可，**不带** Authx——mpv 对同一流复用头，Authx 时间戳会在
  /// 长播放中过期）。
  Map<String, String> videoUrlHeaders(String mediaGuid) => {
        if (token.isNotEmpty) 'Authorization': token,
        'Cookie': 'mode=relay',
      };

  /// 字幕文件字节（SRT/ASS 原样）。
  Future<List<int>> downloadSubtitle(String subtitleGuid) async {
    final data =
        await call('get', '/v/api/v1/subtitle/dl/$subtitleGuid', raw: true);
    return data is List<int> ? data : const [];
  }

  // ── 进度/已看 ───────────────────────────────────────────────

  Future<bool> setWatched(String itemGuid) async {
    await call('post', '/v/api/v1/item/watched', data: {
      'item_guid': itemGuid,
    });
    return true;
  }

  /// 取消已看（官方路由表 `delWatched: DELETE /item/watched`）。
  Future<bool> deleteWatched(String itemGuid) async {
    await call('delete', '/v/api/v1/item/watched', data: {
      'item_guid': itemGuid,
    });
    return true;
  }

  /// 收藏（官方路由表 `favorite: PUT /item/favorite`）。
  ///
  /// 【700·实测】body 键名是 **`item_guid`**（发 `guid` 服务端回
  /// `code=-6 Not Found`——「收藏操作失败」的根因；DELETE 两种都收，
  /// 统一 `item_guid`）。端到端实测：PUT `{item_guid}` → 详情
  /// `is_favorite=1` → `favorite/list` 可回读。
  Future<bool> setFavorite(String itemGuid) async {
    await call('put', '/v/api/v1/item/favorite', data: {
      'item_guid': itemGuid,
    });
    return true;
  }

  /// 取消收藏（官方路由表 `delFavorite: DELETE /item/favorite`）。
  Future<bool> deleteFavorite(String itemGuid) async {
    await call('delete', '/v/api/v1/item/favorite', data: {
      'item_guid': itemGuid,
    });
    return true;
  }

  /// 回传播放进度（`ts`/`duration` 单位**秒**，与服务端播放器语义一致）。
  Future<bool> playRecord({
    required String itemGuid,
    required String mediaGuid,
    String videoGuid = '',
    String audioGuid = '',
    String subtitleGuid = '',
    String playLink = '',
    int positionMs = 0,
    int durationMs = 0,
  }) async {
    await call('post', '/v/api/v1/play/record', data: {
      'item_guid': itemGuid,
      'media_guid': mediaGuid,
      'video_guid': videoGuid,
      'audio_guid': audioGuid,
      'subtitle_guid': subtitleGuid,
      'play_link': playLink,
      'ts': positionMs ~/ 1000,
      'duration': durationMs ~/ 1000,
    });
    return true;
  }

  /// 收藏列表（`POST /favorite/list` 实测 `{total, list}`——行字段与
  /// item/list 同族；`sort_column`/`sort_type`/分页可传，700）。
  Future<FnTvItemList> favoriteList({
    String sortColumn = 'sort_title',
    String sortType = 'ASC',
  }) async {
    final data = await call('post', '/v/api/v1/favorite/list', data: {
      'sort_column': sortColumn,
      'sort_type': sortType,
    });
    return FnTvItemList.fromData(data);
  }

  /// 续播清单（`play/list`：服务端记录的最近播放/进度条目）。
  Future<List<dynamic>> playList() async {
    final data = await call('get', '/v/api/v1/play/list');
    return data is List ? data : const [];
  }

  // ── 通用调用（Authx 签名 + token + 信封解包 + 失败重试）────────

  /// 执行 API 请求并**解包信封**（`{code, msg, data}` → `data`）。
  ///
  /// [path] 以 `/v/api/v1` 开头（签名路径 = 不含查询串的 pathname）；
  /// [query] GET 查询参数——**参与签名**：data = `k=v&k=v` 原文（UTF-8）
  /// 拼接串的 md5（synctv/官方实测口径）；[data] 为 POST 业务体（nonce
  /// 自动追加）；[raw] 返回字节（字幕下载用）。
  Future<Object?> call(
    String method,
    String path, {
    Map<String, Object?>? data,
    Map<String, String>? query,
    bool raw = false,
    Duration? timeout,
  }) async {
    var bodyData = data;
    Object? result;
    for (var signAttempt = 0; signAttempt < 3; signAttempt++) {
      String? bodyStr;
      if (method.toLowerCase() == 'post' ||
          method.toLowerCase() == 'put' ||
          method.toLowerCase() == 'delete') {
        // invalid sign 重试：换新 nonce 重签（与业务体无关的防重放字段）。
        bodyStr = fnSignedBody(bodyData ?? {});
      }
      result = await _doCall(method, path, bodyStr,
          query: query, raw: raw, timeout: timeout);
      if (result is! _FnInvalidSign) break;
    }
    if (result is _FnInvalidSign) {
      throw const FnTvException('签名校验失败（invalid sign）',
          kind: FnTvExceptionKind.sign);
    }
    return result;
  }

  Future<Object?> _doCall(String method, String path, String? bodyStr,
      {Map<String, String>? query, bool raw = false, Duration? timeout}) async {
    // 签名：path（不含查询串）+ 查询串原文拼接（GET）/ 业务体（POST/PUT/DELETE）。
    final signData = bodyStr ?? fnQuerySignData(query);
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Cookie': 'mode=relay',
      'User-Agent': _ua,
      'Authx': genFnAuthx(path, bodyStr: signData),
      if (token.isNotEmpty) 'Authorization': token,
    };
    final uri = query == null || query.isEmpty
        ? Uri.parse(_base + path)
        : Uri.parse(_base + path).replace(queryParameters: query);
    final m = method.toLowerCase();
    final http.Response resp;
    try {
      if (m == 'get') {
        resp = await _client.get(uri, headers: headers).timeout(timeout ?? this.timeout);
      } else if (m == 'put') {
        resp = await _client
            .put(uri,
                headers: headers,
                body: bodyStr == null ? null : utf8.encode(bodyStr))
            .timeout(timeout ?? this.timeout);
      } else if (m == 'delete') {
        resp = await _client
            .delete(uri,
                headers: headers,
                body: bodyStr == null ? null : utf8.encode(bodyStr))
            .timeout(timeout ?? this.timeout);
      } else {
        resp = await _client
            .post(uri,
                headers: headers,
                body: bodyStr == null ? null : utf8.encode(bodyStr))
            .timeout(timeout ?? this.timeout);
      }
    } on TimeoutException {
      throw FnTvException('网络连接超时，请检查网络或服务器', kind: FnTvExceptionKind.network);
    } on SocketException {
      throw FnTvException('网络无法连接服务器，请检查网络或服务器地址',
          kind: FnTvExceptionKind.network);
    } on http.ClientException {
      throw FnTvException('网络无法连接服务器，请检查网络或服务器地址',
          kind: FnTvExceptionKind.network);
    } on HttpException {
      throw FnTvException('网络无法连接服务器，请检查网络或服务器地址',
          kind: FnTvExceptionKind.network);
    }

    if ((resp.statusCode == 401 || resp.statusCode == 403) &&
        password.isNotEmpty &&
        !_reloginAttempted) {
      // 令牌疑似失效：重新登录一次并重放本请求。
      _reloginAttempted = true;
      await login();
      final out = await _doCall(method, path, bodyStr,
          query: query, raw: raw, timeout: timeout);
      _reloginAttempted = false;
      return out;
    }
    if (resp.statusCode >= 400) {
      // 【错误分级·700】网关层失败（穿透/反代失效）：openresty 等反代在
      // 找不到后端路由时回 HTML 404 页（实测连 `/` 都是同一个页）——这不是
      // 服务端 JSON 信封错误，给明确的入口不可达文案（此前一律「加载失败」
      // 无法排障）。
      final ct = resp.headers['content-type'] ?? '';
      final bodyHead = resp.body.trimLeft();
      final isGatewayPage = ct.contains('text/html') ||
          bodyHead.startsWith('<') ||
          (resp.statusCode == 404 && bodyHead.isEmpty);
      if (isGatewayPage) {
        throw FnTvException('服务器公网入口不可达（穿透/反代失效），请检查映射或改用内网地址',
            code: resp.statusCode, kind: FnTvExceptionKind.gateway);
      }
      throw FnTvException('请求失败（HTTP ${resp.statusCode}）：$path',
          code: resp.statusCode, kind: FnTvExceptionKind.server);
    }
    if (raw) {
      // 非 JSON 响应直接回字节（字幕下载）；JSON 错误信封仍需判读。
      final ct = resp.headers['content-type'] ?? '';
      if (ct.contains('application/json')) {
        final env = _tryDecode(resp.bodyBytes);
        if (env is Map && env['code'] != null && env['code'] != 0) {
          throw FnTvException('${env['msg'] ?? '服务端错误'}：$path',
              code: env['code'] is int ? env['code'] as int : null);
        }
      }
      return resp.bodyBytes;
    }
    if (resp.body.isEmpty) return null;
    final decoded = _tryDecode(resp.bodyBytes);
    if (decoded == null) {
      throw FnTvException('响应不是合法 JSON：$path');
    }
    // 信封解包：{code, msg, data}（code==0 成功）；非信封原样返回。
    if (decoded is Map && decoded['code'] != null) {
      final code = decoded['code'];
      final msg = (decoded['msg'] ?? '').toString();
      if (code == 0) return decoded['data'];
      if (code == _codeInvalidSign && msg == 'invalid sign') {
        return const _FnInvalidSign();
      }
      if (_isAuthError(code, msg) &&
          password.isNotEmpty &&
          !_reloginAttempted) {
        // 信封级令牌失效：同样走一次重登重放（与 HTTP 401 同语义）。
        _reloginAttempted = true;
        try {
          await login();
          return await _doCall(method, path, bodyStr,
              query: query, raw: raw, timeout: timeout);
        } finally {
          _reloginAttempted = false;
        }
      }
      throw FnTvException(msg.isEmpty ? '服务端错误（code $code）' : msg,
          code: code is int ? code : null);
    }
    return decoded;
  }

  static const int _codeInvalidSign = 5000; // 网关层签名错误码（msg=='invalid sign'，fntv-electron request.ts 实锤）

  /// 令牌失效语义（code/msg 双通道判读）。
  static bool _isAuthError(Object? code, String msg) {
    if (code == 401 || code == 403) return true;
    final m = msg.toLowerCase();
    return m.contains('token') ||
        m.contains('auth') ||
        msg.contains('登录') ||
        msg.contains('令牌');
  }

  static Object? _tryDecode(List<int> bytes) {
    try {
      return jsonDecode(utf8.decode(bytes));
    } catch (_) {
      return null;
    }
  }

  void dispose() {
    _client.close();
  }
}

/// invalid sign 重试信号（内部）。
class _FnInvalidSign {
  const _FnInvalidSign();
}

/// `item/list` 响应（`{total, list}`）。
class FnTvItemList {
  const FnTvItemList({this.total = 0, this.items = const []});

  final int total;
  final List<dynamic> items;

  factory FnTvItemList.fromData(Object? data) {
    if (data is List) {
      return FnTvItemList(total: data.length, items: data);
    }
    if (data is Map) {
      final list = data['list'];
      return FnTvItemList(
        total: (data['total'] as num?)?.toInt() ?? 0,
        items: list is List ? list : const [],
      );
    }
    return const FnTvItemList();
  }
}

/// 飞牛 API 错误类别（UI 错误分级文案/排障用）。
enum FnTvExceptionKind {
  /// 网络层失败（拒绝连接/超时/传输错误）。
  network,

  /// 网关入口失败（穿透/反代失效，HTML 404 页等）。
  gateway,

  /// 签名校验失败（invalid sign）。
  sign,

  /// 令牌失效（需重登）。
  auth,

  /// 服务端业务错误（JSON 信封 code != 0 / HTTP 4xx-5xx）。
  server,
}

/// 飞牛 API 错误（面板文案来源；[message] 面向用户）。
class FnTvException implements Exception {
  const FnTvException(this.message, {this.code, this.kind = FnTvExceptionKind.server});

  final String message;
  final int? code;
  final FnTvExceptionKind kind;

  @override
  String toString() => 'FnTvException: $message';
}
