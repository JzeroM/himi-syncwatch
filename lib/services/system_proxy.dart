/// 系统代理解析（761）：让应用网络走**系统代理**——浏览器能开 GitHub 而
/// 应用直连被掐（GFW SNI 阻断 / 代理软件只接管浏览器）的根治项。
///
/// - Windows：读注册表 IE 代理设置（`ProxyEnable` / `ProxyServer`，
///   与 Chrome/Edge 同源）；
/// - 其余平台 / Windows 未配置：读 `HTTPS_PROXY` / `HTTP_PROXY` 环境变量；
/// - 都没有 → `DIRECT`。
///
/// 解析结果进程内缓存（[findProxy] 供 `HttpClient.findProxy` 逐请求调用）。
/// 解析函数纯函数可单测（[parseRegistryQuery] / [parseProxyServer]）。
library;

import 'dart:io';

class SystemProxy {
  SystemProxy._();

  /// 测试注入：直接钉 findProxy 返回值（null = 真实解析）。
  static String? debugOverride;

  static String? _cached;

  /// `HttpClient.findProxy` 回调（进程内缓存解析结果）。
  static String findProxy(Uri uri) => debugOverride ?? (_cached ??= _resolve());

  /// 测试用：清缓存。
  static void debugClearCache() => _cached = null;

  static String _resolve() {
    try {
      if (Platform.isWindows) {
        final reg = _readWindowsRegistry();
        if (reg != null && reg.isNotEmpty) return reg;
      }
    } catch (_) {}
    // 环境变量（CI / Linux / 手动配置兜底）。
    final env = Platform.environment;
    final https = env['HTTPS_PROXY'] ?? env['https_proxy'];
    final http = env['HTTP_PROXY'] ?? env['http_proxy'];
    final proxy = https ?? http;
    if (proxy != null && proxy.isNotEmpty) {
      return 'PROXY ${_hostPortOf(proxy)}';
    }
    return 'DIRECT';
  }

  static String? _readWindowsRegistry() {
    // reg query 同步执行（仅进程内首次网络前一次；桌面平台可接受）。
    final key =
        r'Software\Microsoft\Windows\CurrentVersion\Internet Settings';
    final result = Process.runSync(
      'reg',
      ['query', 'HKCU\\$key', '/v', 'ProxyEnable'],
      runInShell: true,
    );
    final server = Process.runSync(
      'reg',
      ['query', 'HKCU\\$key', '/v', 'ProxyServer'],
      runInShell: true,
    );
    final (enabled, serverValue) = parseRegistryQuery(
      '${result.stdout}\n${server.stdout}',
    );
    if (!enabled) return null;
    return parseProxyServer(serverValue);
  }

  /// 解析 `reg query` 输出（两值合串）→ (ProxyEnable, ProxyServer 值)。
  /// 形如 `ProxyEnable    REG_DWORD    0x1` / `ProxyServer    REG_SZ    p:8080`。
  static (bool, String) parseRegistryQuery(String output) {
    var enabled = false;
    var server = '';
    for (final line in output.split(RegExp(r'[\r\n]+'))) {
      final m = RegExp(r'(ProxyEnable|ProxyServer)\s+REG_\w+\s+(.+)$')
          .firstMatch(line.trim());
      if (m == null) continue;
      final value = m.group(2)!.trim();
      if (m.group(1) == 'ProxyEnable') {
        enabled = value.toLowerCase().startsWith('0x1') || value == '1';
      } else {
        server = value;
      }
    }
    return (enabled, server);
  }

  /// 解析 ProxyServer 值 → `HttpClient.findProxy` 串。
  /// 形态：`host:port` / `http=h:p;https=h:p;socks=h:p` /
  /// `http=h:p https=h:p`（空格分协议段）/ `h1:p1 h2:p2`（http https 序）。
  static String parseProxyServer(String value) {
    final v = value.trim();
    if (v.isEmpty) return 'DIRECT';
    final proxies = <String>[];
    // 「协议=地址」形态（; 或空白分段）。
    final protoParts = v.split(RegExp(r'[;\s]+')).where((e) => e.isNotEmpty);
    var sawProto = false;
    for (final part in protoParts) {
      final eq = part.indexOf('=');
      if (eq <= 0) continue;
      sawProto = true;
      final proto = part.substring(0, eq).toLowerCase();
      if (proto == 'http' || proto == 'https') {
        final hp = _hostPortOf(part.substring(eq + 1));
        if (hp.isNotEmpty && !proxies.contains('PROXY $hp')) {
          proxies.add('PROXY $hp');
        }
      }
    }
    if (!sawProto) {
      // 纯 host:port 列表（空格分隔 = http https 顺序，全收）。
      for (final part in protoParts) {
        final hp = _hostPortOf(part);
        if (hp.isNotEmpty && !proxies.contains('PROXY $hp')) {
          proxies.add('PROXY $hp');
        }
      }
    }
    if (proxies.isEmpty) return 'DIRECT';
    return [...proxies, 'DIRECT'].join('; ');
  }

  /// 837：解析成 Erika `open(httpProxy:)` 要求的形态 `http://host[:port]`。
  ///
  /// 只取环境变量（与原生兜底同源），读不到 / `DIRECT` / 剥不出 host 时返回
  /// null（= 交给原生自己读环境变量，行为不变）。凭据与路径一律丢弃——
  /// Erika 只接受 `http://host[:port]`，带凭据会被拒。
  static String? erikaHttpProxyFromEnv() {
    final env = Platform.environment;
    final raw = env['HTTPS_PROXY'] ??
        env['https_proxy'] ??
        env['HTTP_PROXY'] ??
        env['http_proxy'] ??
        env['ALL_PROXY'] ??
        env['all_proxy'];
    return erikaHttpProxyFrom(raw);
  }

  /// 纯函数：`http://p:8080` / `p:8080` / `socks5://h:1` → `http://p:8080`；
  /// 空 / `DIRECT` / 非法返回 null（可单测）。
  static String? erikaHttpProxyFrom(String? raw) {
    if (raw == null) return null;
    final hp = _hostPortOf(raw);
    if (hp.isEmpty || hp.toUpperCase() == 'DIRECT') return null;
    // 丢凭据（user:pass@host:port → host:port）。
    final at = hp.lastIndexOf('@');
    final hostPort = at >= 0 ? hp.substring(at + 1) : hp;
    // 校验 host（IPv4/域名/IPv6 方括号）与可选端口。
    if (!RegExp(r'^(\[[0-9A-Fa-f:.]+\]|[A-Za-z0-9_.-]+)(:[0-9]{1,5})?$')
        .hasMatch(hostPort)) {
      return null;
    }
    return 'http://$hostPort';
  }

  /// 剥协议前缀（用户填 `http://p:8080` 也认）→ `host:port`。
  static String _hostPortOf(String raw) {
    var s = raw.trim();
    s = s.replaceFirst(RegExp(r'^\w+://'), '');
    // 去尾部路径（`p:8080/` 之类）。
    final slash = s.indexOf('/');
    if (slash > 0) s = s.substring(0, slash);
    return s;
  }
}
