/// 700：媒体服务器异常 → 面向用户的错误文案（统一入口）。
///
/// 分级（2026-12 实测排障痛点）：
/// - [EmbyException] / [FnTvException]：message 已面向用户——飞牛侧含
///   「公网入口不可达（穿透/反代失效）」「网络无法连接服务器」等分级文案
///   （见 `FnTvExceptionKind`）；
/// - 其余异常给通用兜底（不泄露内部栈）。
library;

import 'package:himi_syncwatch/services/emby_service.dart';
import 'package:himi_syncwatch/services/fntv/fntv_client.dart';

String serverErrorText(Object e) {
  if (e is EmbyException) return e.message;
  if (e is FnTvException) return e.message;
  return '加载失败，请检查网络或服务器';
}
