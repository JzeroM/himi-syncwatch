import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/services/system_proxy.dart';

void main() {
  group('761 SystemProxy 解析（纯函数）', () {
    test('parseRegistryQuery：ProxyEnable/ProxyServer 形态', () {
      const out = r'''
HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Internet Settings
    ProxyEnable    REG_DWORD    0x1
    ProxyServer    REG_SZ    127.0.0.1:7890
''';
      final (enabled, server) = SystemProxy.parseRegistryQuery(out);
      expect(enabled, isTrue);
      expect(server, '127.0.0.1:7890');

      const off = '''
    ProxyEnable    REG_DWORD    0x0
    ProxyServer    REG_SZ    127.0.0.1:7890
''';
      expect(SystemProxy.parseRegistryQuery(off).$1, isFalse,
          reason: 'ProxyEnable=0 不启用');
    });

    test('parseProxyServer：单代理/协议段/裸列表/URL 前缀/空', () {
      expect(SystemProxy.parseProxyServer('127.0.0.1:7890'),
          'PROXY 127.0.0.1:7890; DIRECT');
      expect(
          SystemProxy.parseProxyServer(
              'http=127.0.0.1:7890;https=127.0.0.1:7890'),
          'PROXY 127.0.0.1:7890; DIRECT',
          reason: '同址去重');
      expect(SystemProxy.parseProxyServer('http=a:1 https=b:2'),
          'PROXY a:1; PROXY b:2; DIRECT', reason: '空格分协议段');
      expect(SystemProxy.parseProxyServer('http://p:8080/'), 'PROXY p:8080; DIRECT',
          reason: 'URL 前缀与尾斜杠剥掉');
      expect(SystemProxy.parseProxyServer(''), 'DIRECT');
    });

    test('837 erikaHttpProxyFrom：环境变量形态 → Erika http://host:port', () {
      expect(SystemProxy.erikaHttpProxyFrom('http://127.0.0.1:7890'),
          'http://127.0.0.1:7890');
      expect(SystemProxy.erikaHttpProxyFrom('127.0.0.1:7890'),
          'http://127.0.0.1:7890', reason: '裸 host:port 补 http://');
      expect(SystemProxy.erikaHttpProxyFrom('socks5://h:1080'),
          'http://h:1080', reason: '只取 host:port（Erika 只认 http://）');
      expect(SystemProxy.erikaHttpProxyFrom('http://user:pass@p:8080'),
          'http://p:8080', reason: '凭据必须丢弃（Erika 不接受凭据）');
      expect(SystemProxy.erikaHttpProxyFrom('http://p:8080/'),
          'http://p:8080', reason: '尾路径丢弃');
      expect(SystemProxy.erikaHttpProxyFrom('DIRECT'), isNull);
      expect(SystemProxy.erikaHttpProxyFrom(''), isNull);
      expect(SystemProxy.erikaHttpProxyFrom(null), isNull);
      expect(SystemProxy.erikaHttpProxyFrom('not a proxy'), isNull,
          reason: '非法形态不给原生传（避免 open 抛错）');
      expect(SystemProxy.erikaHttpProxyFrom('http://[::1]:7890'),
          'http://[::1]:7890', reason: 'IPv6 方括号保留');
    });
  });
}
