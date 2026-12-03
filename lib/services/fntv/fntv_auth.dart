

library;

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// 700：飞牛影视（fnOS FnNas）API 认证签名。
///
/// 语义移植 fntv-electron `genFnAuthx`（经 fnmedia/fnapi 交叉核对）：
///
/// ```
/// sign = MD5( [api_key, url_path, nonce, timestamp, MD5(json_body), api_secret].join('_') )
/// Authx header = "nonce=<6位>&timestamp=<毫秒>&sign=<md5>"
/// ```
///
/// 要点：
/// - GET body 为空串，`MD5('') = d41d8…8427e`；
/// - POST/PUT 请求体**末尾追加随机 nonce 字段**（与 header 的 nonce 是两枚
///   独立随机数），签名与实际发送的 body 必须逐字节一致；
/// - JSON 序列化与 JS `JSON.stringify` 等价：紧凑分隔符（无空格）、
///   保持键插入顺序、非 ASCII 原样（Dart `jsonEncode` 默认即此语义）。
///
/// [apiKey]/[apiSecret] 是**飞牛官方客户端公钥**（全部第三方客户端同款，
/// 等同 Emby 公开 appId 的性质），不是用户凭据。
/// 飞牛官方客户端公钥（公开常量，见库注释）。
const String fnApiKey = 'NDzZTVxnRKP8Z0jXg1VAMonaG8akvh';
const String fnApiSecret = '16CCEB3D-AB42-077D-36A1-F355324E4237';

/// 与 JS `JSON.stringify` 等价的紧凑序列化（Dart jsonEncode 默认语义
/// 已满足：`,`/`:` 分隔、键序保持、非 ASCII 原样）。
String fnDumpsCompact(Object? obj) {
  if (obj == null) return '';
  return jsonEncode(obj);
}

/// 6 位随机数字字符串（防重放）。
String fnGenerateNonce([Random? random]) {
  final r = random ?? Random.secure();
  return (100000 + r.nextInt(900000)).toString();
}

String fnMd5(String text) =>
    md5.convert(utf8.encode(text)).toString();

/// 生成 `Authx` 请求头。
///
/// [urlPath]：API 路径（含 `/v/api/v1` 前缀，不含域名），须与实际请求
/// 路径完全一致；[bodyStr]：实际发送的 JSON body 字符串（GET 传 null）。
/// [nonce]/[timestampMs] 可注入（测试钉向量用）。
String genFnAuthx(
  String urlPath, {
  String? bodyStr,
  String? nonce,
  String? timestampMs,
}) {
  final n = nonce ?? fnGenerateNonce();
  final ts = timestampMs ?? DateTime.now().millisecondsSinceEpoch.toString();
  final bodyMd5 = fnMd5(bodyStr ?? '');
  final sign =
      fnMd5([fnApiKey, urlPath, n, ts, bodyMd5, fnApiSecret].join('_'));
  return 'nonce=$n&timestamp=$ts&sign=$sign';
}

/// POST/PUT 业务体 → 追加防重放 nonce 并紧凑序列化。
///
/// 返回「实际发送的 body 字符串」（签名输入即它）。
String fnSignedBody(Map<String, Object?> data, {String? nonce}) {
  final payload = <String, Object?>{...data, 'nonce': nonce ?? fnGenerateNonce()};
  return fnDumpsCompact(payload);
}

/// 【700·实测】GET 查询参数的签名 data：`k=v&k=v` **原文**（UTF-8）拼接串
/// ——不是空、不是 JSON、不是 URL 编码（synctv `authx_data(path,
/// canonical_query)` 与真机验证口径；值用解码后的原文）。
///
/// [genFnAuthx] 的 [bodyStr] 传本函数返回值；签名路径不含查询串。
String fnQuerySignData(Map<String, String>? query) {
  if (query == null || query.isEmpty) return '';
  return query.entries.map((e) => '${e.key}=${e.value}').join('&');
}

/// 账号名 → UUID 形式伪 IP 标识（sha1 前 16 字节 hex，8-4-4-4-12）。
String fnStringToUuid(String? text) {
  if (text == null || text.isEmpty) {
    return '00000000-0000-0000-0000-000000000000';
  }
  final digest = sha1.convert(utf8.encode(text)).toString();
  final h = digest.substring(0, 32);
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
      '${h.substring(16, 20)}-${h.substring(20)}';
}
