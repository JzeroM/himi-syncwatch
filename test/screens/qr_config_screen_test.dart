import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/lan_config_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/settings/qr_config_screen.dart';
import 'package:himi_syncwatch/services/lan_config/emby_setup_service.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../helpers/test_fakes.dart';

/// 空字段提交直接抛业务异常（绕开真实服务的平台通道依赖）。
class _ThrowingEmbySetup extends EmbySetupService {
  _ThrowingEmbySetup()
      : super(
          embyService: FakeEmbyService(),
          authService: FakeEmbyAuthService(),
          serverListNotifier: EmbyServerListNotifier(),
          configNotifier: EmbyConfigNotifier(),
          readServers: () => const [],
        );

  @override
  Future<EmbyServerConfig> addAndActivate({
    required String serverUrl,
    required String username,
    required String password,
    String? serverName,
    void Function(String serverName)? onServerInfo,
    String? userAgent,
  }) async {
    throw EmbySetupException('服务器地址和用户名不能为空');
  }
}

void main() {
  /// 真实 IO（端口绑定/网络接口枚举）需在 runAsync 窗口执行。
  Future<ProviderContainer> pumpScreen(
    WidgetTester tester, {
    String mode = '',
    String? serverId,
  }) async {
    late ProviderContainer container;
    await tester.runAsync(() async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(
              (ref) => FakeSettingsNotifier(const AppSettings()),
            ),
            lanConfigBasePortProvider.overrideWithValue(0),
            embySetupServiceProvider.overrideWith((_) => _ThrowingEmbySetup()),
          ],
          child: MaterialApp(home: _Entry(mode: mode, serverId: serverId)),
        ),
      );
      await tester.pump(); // Entry postFrame → push
      await tester.pump(); // 转场开始
      await Future<void>.delayed(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      container = ProviderScope.containerOf(
        tester.element(find.byType(QrConfigScreen)),
      );
    });
    return container;
  }

  testWidgets('进入页面自动启动服务并显示二维码与地址', (tester) async {
    final container = await pumpScreen(tester);

    expect(find.byType(QrImageView), findsOneWidget);

    final state = container.read(lanConfigProvider);
    expect(state.running, isTrue);
    expect(state.url, startsWith('http://'));
    expect(state.url, contains('t='));
    expect(find.textContaining('http://${state.ips.first}'), findsWidgets);
    expect(find.textContaining('同一 WiFi'), findsOneWidget);
  });

  testWidgets('mode=emby 时二维码 URL 走独立页路径 /emby', (tester) async {
    await pumpScreen(tester, mode: 'emby');

    // 805：一功能一页——二维码地址是 /emby?t=…（不再是 ?mode=emby）
    expect(find.textContaining('/emby?t='), findsOneWidget);
  });

  testWidgets('mode=fntv：标题切换飞牛影视，二维码走 /fntv', (tester) async {
    await pumpScreen(tester, mode: 'fntv');

    expect(find.text('扫码配置飞牛影视'), findsOneWidget);
    expect(find.textContaining('飞牛影视服务器地址'), findsOneWidget);
    expect(find.textContaining('/fntv?t='), findsOneWidget);
    expect(find.byType(QrImageView), findsOneWidget);
  });

  testWidgets('mode=danmaku：标题与提示切换为弹幕配置，二维码走 /danmaku', (tester) async {
    await pumpScreen(tester, mode: 'danmaku');

    expect(find.text('扫码配置弹幕源'), findsOneWidget);
    expect(find.textContaining('填写弹幕源地址'), findsOneWidget);
    expect(find.textContaining('/danmaku?t='), findsOneWidget);
    expect(find.byType(QrImageView), findsOneWidget);
  });

  testWidgets('mode=tmdb：标题与提示切换为 TMDB 配置，二维码走 /tmdb', (tester) async {
    await pumpScreen(tester, mode: 'tmdb');

    expect(find.text('扫码配置 TMDB'), findsOneWidget);
    expect(find.textContaining('TMDB API Key'), findsOneWidget);
    expect(find.textContaining('/tmdb?t='), findsOneWidget);
    expect(find.byType(QrImageView), findsOneWidget);
  });

  testWidgets('mode=route：标题切换、二维码走 /route、注入目标服务器（v1.1.243）',
      (tester) async {
    final container = await pumpScreen(tester, mode: 'route', serverId: 'cfg1');

    expect(find.text('扫码添加备用线路'), findsOneWidget);
    expect(find.textContaining('填写线路信息并提交'), findsOneWidget);
    expect(find.textContaining('/route?t='), findsOneWidget);
    expect(
      container.read(lanConfigProvider.notifier).routeTargetServerId,
      'cfg1',
      reason: 'routeTargetServerId 应注入目标服务器本地 id',
    );
  });

  testWidgets('手机提交失败后页面展示错误结果卡片', (tester) async {
    final container = await pumpScreen(tester);
    final state = container.read(lanConfigProvider);
    final token = Uri.parse(state.url!).queryParameters['t'];
    // flutter_test 的 HttpOverrides 全局 mock 会劫持真实请求，此处显式绕过
    await tester.runAsync(() {
      return HttpOverrides.runWithHttpOverrides(() async {
        final client = HttpClient()..findProxy = ((_) => 'DIRECT');
        final postUri = Uri.parse(
          'http://127.0.0.1:${state.port}/api/emby?t=$token',
        );
        final req = await client.openUrl('POST', postUri);
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode({'url': '', 'username': ''}));
        final res = await req.close();
        final bodyText = await utf8.decoder.bind(res).join();
        expect(res.statusCode, HttpStatus.badRequest, reason: bodyText);
        client.close();
      }, _DirectHttpOverrides());
    });

    await tester.pump();
    expect(find.textContaining('服务器地址和用户名不能为空'), findsOneWidget);
  });

  testWidgets('返回页面时自动停止服务', (tester) async {
    final container = await pumpScreen(tester);
    expect(container.read(lanConfigProvider).running, isTrue);

    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // stop() 的服务关闭是真实 IO，需在 runAsync 窗口等待完成
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();

    expect(container.read(lanConfigProvider).running, isFalse);
    expect(container.read(lanConfigProvider).url, isNull);
  });
}

class _Entry extends StatefulWidget {
  const _Entry({required this.mode, this.serverId});

  final String mode;
  final String? serverId;

  @override
  State<_Entry> createState() => _EntryState();
}

class _EntryState extends State<_Entry> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              QrConfigScreen(mode: widget.mode, serverId: widget.serverId),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) => const Scaffold(body: SizedBox());
}

/// flutter_test 全局 mock（HttpOverrides.global）下仍创建真实 HttpClient。
class _DirectHttpOverrides extends HttpOverrides {}
