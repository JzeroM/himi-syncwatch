import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:himi_syncwatch/services/emby_user_agent.dart';

/// 699：下载服务统一注入 User-Agent（媒体中转网关 UA 白名单拦截，
/// 见 kEmbyUserAgent）。调用方已带 User-Agent 时保留（每服务器自定义优先）。
class _UaHttpFileService extends HttpFileService {
  @override
  Future<FileServiceResponse> get(String url, {Map<String, String>? headers}) {
    return super.get(url, headers: withEmbyUa(headers));
  }
}

class HimiImageCacheManager extends CacheManager with ImageCacheManager {
  HimiImageCacheManager._()
      : super(Config(isolatedKey, fileService: _UaHttpFileService()));

  static const isolatedKey = 'himiCachedImageData';
  static const mobileDefaultKey = 'libCachedImageData';

  static final HimiImageCacheManager instance = HimiImageCacheManager._();

  static bool get useIsolatedKey =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  static String get activeKey =>
      useIsolatedKey ? isolatedKey : mobileDefaultKey;

  static BaseCacheManager get activeManager =>
      CachedNetworkImageProvider.defaultCacheManager;

  static void install() {
    if (useIsolatedKey) {
      CachedNetworkImageProvider.defaultCacheManager = instance;
    }
  }
}
