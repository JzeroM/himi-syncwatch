/// 699：Emby 请求默认 User-Agent（API 与播放流统一）。
///
/// 【真机根因（cdn.fufuemby.top「别的客户端能添加，HIMI 不行」）】
/// 媒体中转/CDN 网关按 **UA 关键词白名单**拦截热链：实测含
/// `Dalvik` / `ExoPlayer` / `VLC` / `mpv` 的 UA 放行（200）；Dart 默认
/// UA（`Dart/3.x (dart:io)`）、ffmpeg 流默认（`Lavf/...`）、`okhttp` /
/// `Mozilla` / `Emby/x` / `HIMI/1.0` 一律 520/502 → Dart 侧 API 探测
/// 与 mpv 取流全部被挡。
///
/// 默认带 `mpv` 关键词：HIMI 的播放引擎就是 mpv，如实自报。各家中转
/// 白名单关键词不同，此为通用兜底；网关规则不认时只能服务器侧放行
///（或换线路）。
const String kEmbyUserAgent = 'HIMI/1.0 (mpv)';
