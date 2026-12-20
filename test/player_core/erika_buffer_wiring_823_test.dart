import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 823：Erika 缓冲参数必须真正传进 `open()`。
///
/// 这条守的是踩过的坑：参数定义齐全但**调用点没传**，等于没修
/// （上一版渐进图片就是「写了没接上」）。
void main() {
  final adapter =
      File('lib/player_core/adapters/nipa_erika_adapter.dart').readAsStringSync();

  test('open() 传 httpReadAheadBytes / httpBackBufferBytes', () {
    expect(adapter, contains('httpReadAheadBytes: readAheadBytes'));
    expect(adapter, contains('httpBackBufferBytes: backBufferBytes'));
  });

  test('两个窗口由 MB 换算成字节，且做上限钳制', () {
    expect(adapter, contains('readAheadMb.clamp('));
    expect(adapter, contains('backBufferMb.clamp('));
    expect(adapter, contains('* 1024 * 1024'));
  });

  test('续播失败自动降级为「从头 open + seek」', () {
    expect(adapter, contains('续播 open 失败'));
    // 降级分支里的 open 不得再带 startPosition（否则等于没降级）。
    final idx = adapter.indexOf('续播 open 失败');
    expect(idx, greaterThan(-1));
    final tail = adapter.substring(idx, (idx + 900).clamp(0, adapter.length));
    expect(tail, contains('_player.open('));
    final callStart = tail.indexOf('_player.open(');
    final callEnd = tail.indexOf(');', callStart);
    final call = tail.substring(callStart, callEnd);
    expect(call.contains('startPosition'), isFalse,
        reason: '降级重试必须从头打开（不带 startPosition）');
    expect(call.contains('httpReadAheadBytes'), isTrue,
        reason: '降级重试同样要带缓冲参数');
  });

  test('日志只记 host（云盘直链含签名，不能整条落日志）', () {
    expect(adapter, contains('_mediaHost()'));
    expect(adapter, contains('uri?.host'));
  });
}
