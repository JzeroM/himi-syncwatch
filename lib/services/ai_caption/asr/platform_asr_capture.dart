import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'asr_audio_capture.dart';
import '../../player/qt_player_adapter.dart';

/// 安卓听译采集：AudioPlaybackCapture（系统混音，simul 同款验证路线）。
///
/// Kotlin 侧（`himi_asr_audio` 通道）：MediaProjection 授权弹窗（首次一次）
/// → 前台服务（mediaProjection 类型，安卓 14+ 强制）→ AudioRecord 混音
/// 采集 16k 单声道 → EventChannel 喂帧。拒绝授权/低版本抛
/// [AsrCaptureException]，面板显示明确文案。
class AndroidPlaybackCapture implements AsrAudioCapture {
  static const MethodChannel _method = MethodChannel('himi_asr_audio');
  static const EventChannel _events = EventChannel('himi_asr_audio/frames');

  final _slicer = FrameSlicer();
  StreamController<Float32List>? _ctrl;
  bool _listening = false;

  @override
  Stream<Float32List> get frames {
    _ctrl ??= StreamController<Float32List>.broadcast();
    if (!_listening) {
      // 只挂一次监听（getter 可能被多次调用，别重复订阅事件通道）。
      _listening = true;
      final out = _ctrl!;
      _events.receiveBroadcastStream().listen((e) {
        if (e is Float32List) {
          for (final frame in _slicer.push(e)) {
            out.add(frame);
          }
        }
      }, onError: (Object e) {
        out.addError(e);
      });
    }
    return _ctrl!.stream;
  }

  @override
  Future<void> start() async {
    try {
      await _method.invokeMethod<void>('start');
    } on PlatformException catch (e) {
      throw AsrCaptureException(e.message ?? e.code);
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _method.invokeMethod<void>('stop');
    } catch (_) {}
    _slicer.reset();
  }
}

/// Windows 听译采集：Qt 进程 WASAPI loopback → 管道 `asrPcm`（base64 s16）
/// → 还原 f32 帧。start/stop 经 `setAsrCapture` 管道命令。
class QtLoopbackCapture implements AsrAudioCapture {
  QtLoopbackCapture(this._adapter);

  final QtPlayerAdapter _adapter;
  final _slicer = FrameSlicer();

  @override
  Stream<Float32List> get frames => _adapter.asrPcmFrames.expand(_slicer.push);

  @override
  Future<void> start() async {
    _slicer.reset();
    _adapter.setAsrCapture(true);
  }

  @override
  Future<void> stop() async {
    _adapter.setAsrCapture(false);
    _slicer.reset();
  }
}

/// 任意块长 PCM → 定长 512 采样帧（尾数留待下一块）。
class FrameSlicer {
  FrameSlicer({this.frameSize = 512});

  final int frameSize;
  Float32List _rest = Float32List(0);

  List<Float32List> push(Float32List chunk) {
    var all = _rest.isEmpty ? chunk : Float32List.fromList([..._rest, ...chunk]);
    _rest = Float32List(0);
    final out = <Float32List>[];
    var off = 0;
    while (all.length - off >= frameSize) {
      out.add(Float32List.sublistView(all, off, off + frameSize));
      off += frameSize;
    }
    if (off < all.length) {
      _rest = Float32List.sublistView(all, off);
    }
    return out;
  }

  void reset() => _rest = Float32List(0);
}

/// 采集启动失败（授权拒绝/平台不支持等）。
class AsrCaptureException implements Exception {
  const AsrCaptureException(this.message);

  final String message;

  @override
  String toString() => 'AsrCaptureException: $message';
}

/// 按平台挑采集实现（一期：安卓 / Windows Qt）；不支持返回 null。
AsrAudioCapture? createAsrCapture({QtPlayerAdapter? qt}) {
  if (Platform.isAndroid) return AndroidPlaybackCapture();
  if (Platform.isWindows && qt != null) return QtLoopbackCapture(qt);
  return null;
}
