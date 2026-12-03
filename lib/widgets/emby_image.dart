import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/services/emby_user_agent.dart';
import 'package:himi_syncwatch/services/fntv/fntv_auth.dart';

/// 【700】飞牛影视图片端点识别（`/v/api/v1/sys/img`）。
bool _isFnOsImage(String url) => url.contains('/v/api/v1/sys/img');

/// 【700】Authx 签名路径：含查询串（`?w=` 缩放参数参与签名）。
String _fnOsSignPath(String url) {
  final u = Uri.tryParse(url);
  if (u == null) return '';
  return u.path + (u.hasQuery ? '?${u.query}' : '');
}

class EmbyImage extends ConsumerWidget {
  final String? url;
  final double? width;
  final double? height;
  final BoxFit fit;
  final Widget? errorWidget;
  final Widget? placeholder;

  /// 解码目标宽（像素，已含 dpr）：非空时按此宽度解码，
  /// 避免原图全尺寸解码的主线程开销（网格/列表海报按显示宽传入）。
  final int? cacheWidth;

  /// 显式图片 Token：跨服务器聚合条目必须传来源服务器 Token。
  final String? accessToken;

  /// 显式 User-Agent：跨服务器聚合条目按来源服务器传（699 网关 UA 拦截）。
  final String? userAgent;

  /// 图片加载完成后的淡入时长；小尺寸海报可缩短以减少迟滞感。
  final Duration fadeInDuration;

  const EmbyImage({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.errorWidget,
    this.placeholder,
    this.cacheWidth,
    this.accessToken,
    this.userAgent,
    this.fadeInDuration = const Duration(milliseconds: 250),
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (url == null || url!.isEmpty) {
      return errorWidget ?? _defaultError();
    }

    final config = ref.watch(embyConfigProvider);
    final token = accessToken ?? config?.accessToken;

    final headers = <String, String>{
      // 【700】飞牛影视图片端点（/v/api/v1/sys/img）需 Authx 签名 + token，
      // 按 URL 形态识别（跨服务器聚合条目同样生效）；Emby 走 X-Emby-Token。
      if (_isFnOsImage(url!)) ...{
        'Authx': genFnAuthx(_fnOsSignPath(url!)),
        if (token != null && token.isNotEmpty) 'Authorization': token,
      } else if (token != null) ...{
        'X-Emby-Token': token,
      },
      // 699：UA 白名单网关拦截（见 kEmbyUserAgent）；跨服务器条目按来源
      // 服务器的自定义 UA。
      'User-Agent': resolveEmbyUserAgent(userAgent ?? config?.userAgent),
    };

    return CachedNetworkImage(
      imageUrl: url!,
      httpHeaders: headers,
      width: width,
      height: height,
      fit: fit,
      memCacheWidth: cacheWidth,
      fadeInDuration: fadeInDuration,
      // 默认占位用静态灰块（698）：转圈 spinner 是永动动画——图片未落定
      // 期间每张海报一个持续 ticker（列表滚动 N 张 = N 个永动源，拖累帧率），
      // 测试环境 pumpAndSettle 也因此永不收敛。静态占位 + 加载完成淡入
      // （[fadeInDuration]）为标准做法；需要转圈的调用方可经 [placeholder]
      // 显式传入。
      placeholder: (_, __) => placeholder ?? Container(color: Colors.grey[850]),
      errorWidget: (_, __, ___) => errorWidget ?? _defaultError(),
    );
  }

  Widget _defaultError() {
    return Container(
      color: Colors.grey[800],
      child: const Center(
        child: Icon(Icons.movie, size: 48, color: Colors.grey),
      ),
    );
  }
}
