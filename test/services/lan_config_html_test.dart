import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/services/lan_config/lan_config_html.dart';

void main() {
  String page(LanConfigFeature feature) => buildLanConfigPage(
        feature,
        ips: ['192.168.1.5'],
        port: 8096,
        token: 'tok',
      );

  String index({Set<LanConfigFeature>? available}) => buildLanConfigIndex(
        ips: ['192.168.1.5'],
        port: 8096,
        token: 'tok',
        available: available ?? LanConfigFeature.values.toSet(),
      );

  group('805 一功能一页：每页只含自己的表单', () {
    test('Emby 页：字段与顺序对齐手机端（名称/地址/路径+端口/HTTPS/账号/密码/备注/UA）',
        () {
      final html = page(LanConfigFeature.emby);
      // 字段
      expect(html, contains('id="emby_name"'));
      expect(html, contains('id="emby_host"'));
      expect(html, contains('id="emby_path"'));
      expect(html, contains('id="emby_port"'));
      expect(html, contains('id="emby_https"'));
      expect(html, contains('id="emby_user"'));
      expect(html, contains('id="emby_pass"'));
      expect(html, contains('id="emby_remark"'));
      expect(html, contains('id="emby_ua"'));
      // 端口默认 + 手机端同款交互
      expect(html, contains('value="8096"'));
      expect(html, contains('togglePw'));
      expect(html, contains('submitServer'));
      expect(html, contains('连接并登录'));
      // 字段顺序（手机端同序）
      final order = [
        'emby_name',
        'emby_host',
        'emby_path',
        'emby_port',
        'emby_https',
        'emby_user',
        'emby_pass',
        'emby_remark',
        'emby_ua',
      ];
      var last = -1;
      for (final id in order) {
        final at = html.indexOf('id="$id"');
        expect(at, greaterThan(last), reason: '$id 顺序不对');
        last = at;
      }
    });

    test('Emby 页不含其它功能的表单项与提交函数', () {
      final html = page(LanConfigFeature.emby);
      for (final other in [
        'tmdb_key',
        'danmaku_url',
        'route_host',
        'fntv_host',
        '/api/tmdb',
        '/api/danmaku',
        '/api/route',
        '/api/fntv',
      ]) {
        expect(html, isNot(contains(other)), reason: 'Emby 页不应出现 $other');
      }
    });

    test('飞牛页：端口默认 8005 + 品牌行 + 不出现 Emby 字眼', () {
      final html = page(LanConfigFeature.fntv);
      expect(html, contains('id="fntv_host"'));
      expect(html, contains('value="8005"'));
      expect(html, contains('飞牛影视 FnNas'));
      expect(html, isNot(contains('id="emby_')));
      expect(html, isNot(contains('/api/emby')));
      expect(html, isNot(contains('Emby')));
      expect(html, contains('Path（如有反代子路径）'));
    });

    test('TMDB / 弹幕 / 线路：各自独立、只提交自己的接口', () {
      final tmdb = page(LanConfigFeature.tmdb);
      expect(tmdb, contains('id="tmdb_key"'));
      expect(tmdb, contains('/api/tmdb'));
      expect(tmdb, isNot(contains('id="danmaku_url"')));
      expect(tmdb, isNot(contains('id="route_host"')));

      final danmaku = page(LanConfigFeature.danmaku);
      expect(danmaku, contains('id="danmaku_url"'));
      expect(danmaku, contains('/api/danmaku'));
      expect(danmaku, isNot(contains('id="tmdb_key"')));
      expect(danmaku, isNot(contains('id="route_host"')));

      final route = page(LanConfigFeature.route);
      expect(route, contains('id="route_host"'));
      expect(route, contains('id="route_https"'));
      expect(route, contains('id="route_proxy"'));
      expect(route, contains('/api/route'));
      expect(route, isNot(contains('id="tmdb_key"')));
      expect(route, isNot(contains('id="danmaku_url"')));
    });

    test('每页恒为单表单 + 单个主按钮（不再拼多个区块）', () {
      for (final f in LanConfigFeature.values) {
        final html = page(f);
        expect('<form '.allMatches(html).length, 1, reason: '${f.path} 表单数');
        expect('class="primary"'.allMatches(html).length, 1,
            reason: '${f.path} 主按钮数');
      }
    });

    test('页脚备选 IP 指向当前功能页（不丢 token）', () {
      for (final f in LanConfigFeature.values) {
        expect(page(f),
            contains('http://192.168.1.5:8096/${f.path}?t=tok'));
      }
    });
  });

  group('805 导航页：只列入口、零表单', () {
    test('含各功能链接（带 token），不含任何输入框/提交', () {
      final html = index();
      for (final f in LanConfigFeature.values) {
        expect(html, contains('href="/${f.path}?t=tok"'));
      }
      expect(html, isNot(contains('<input')));
      expect(html, isNot(contains('<form')));
      expect(html, isNot(contains('submitServer')));
      expect(html, isNot(contains('submitTmdb')));
    });

    test('只列可用功能（未接入回调的功能不出现）', () {
      final html = index(available: {LanConfigFeature.emby});
      expect(html, contains('href="/emby?t=tok"'));
      expect(html, isNot(contains('href="/tmdb?t=tok"')));
      expect(html, isNot(contains('href="/fntv?t=tok"')));
    });
  });

  group('805 视觉与手机端一致（设计 token）', () {
    test('底色 / 主题色 / 圆角 / 输入填充与 HimiColors 对齐', () {
      final html = page(LanConfigFeature.emby);
      expect(html, contains('#0F1116'), reason: '页面底色');
      expect(html, contains('#6366F1'), reason: '主按钮主题色');
      expect(html, contains('rgba(255,255,255,0.08)'), reason: '输入框填充');
      expect(html, contains('border-radius: 12px'), reason: '输入圆角');
      expect(html, contains('height: 44px'), reason: '主按钮高度');
      expect(html, contains('color-scheme: dark'));
    });

    test('服务器地址提示包含 IPv6 与粘贴完整 URL', () {
      final html = page(LanConfigFeature.emby);
      expect(html, contains('[IPv6]'));
      expect(html, contains('粘贴完整 URL'));
    });

    test('不再有旧版 mode 高亮逻辑', () {
      for (final f in LanConfigFeature.values) {
        final html = page(f);
        expect(html, isNot(contains('highlight(')));
        expect(html, isNot(contains('scrollIntoView')));
      }
    });
  });

  test('feature 路径解析（含老链接 mode 兼容）', () {
    expect(LanConfigFeature.fromPath('emby'), LanConfigFeature.emby);
    expect(LanConfigFeature.fromPath('/fntv'), LanConfigFeature.fntv);
    expect(LanConfigFeature.fromPath('agora'), isNull);
    expect(LanConfigFeature.fromPath(''), isNull);
  });
}
