import 'package:erika_flutter/erika_flutter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/player_core/adapters/erika_upscaler_mapping.dart';
import 'package:himi_syncwatch/player_core/player_data_models.dart';

/// 超分档位映射守卫（erika_flutter 0.3.9 同步后的映射表）。
///
/// 映射走穷举 switch——上游加枚举值时编译期就会红；本测试补运行期双向
/// 1:1 断言，防「新档位被映射到错误语义」这种编译器查不出来的问题。
void main() {
  group('超分档位双向映射', () {
    test('每个 PlayerUpscalerMode 都有原生对应且可逆', () {
      for (final mode in PlayerUpscalerMode.values) {
        final native = toNativeUpscalerMode(mode);
        expect(fromNativeUpscalerMode(native), mode,
            reason: '${mode.name} ↔ ${native.name} 不是 1:1');
      }
    });

    test('每个 ErikaUpscalerMode 都被本项目语义覆盖', () {
      for (final native in ErikaUpscalerMode.values) {
        final mode = fromNativeUpscalerMode(native);
        expect(toNativeUpscalerMode(mode), native,
            reason: '${native.name} 未被 PlayerUpscalerMode 覆盖');
      }
    });

    test('ArtCNN 变体按画质/降噪/去隔行命名对应', () {
      expect(toNativeUpscalerMode(PlayerUpscalerMode.erikaArtCnnC4F16Dn),
          ErikaUpscalerMode.artCnnC4F16Dn);
      expect(toNativeUpscalerMode(PlayerUpscalerMode.erikaArtCnnR8F64),
          ErikaUpscalerMode.artCnnR8F64);
      expect(toNativeUpscalerMode(PlayerUpscalerMode.erikaAnime4kDenoiseVl),
          ErikaUpscalerMode.anime4kDenoiseVl);
      expect(toNativeUpscalerMode(PlayerUpscalerMode.erikaMetalFxSpatial),
          ErikaUpscalerMode.metalFxSpatial);
      expect(toNativeUpscalerMode(PlayerUpscalerMode.erikaPlatformVideo),
          ErikaUpscalerMode.platformVideo);
    });
  });

  group('超分后端映射', () {
    test('每个 ErikaUpscalerBackendStatus 都有 Player 侧对应', () {
      for (final status in ErikaUpscalerBackendStatus.values) {
        final mapped = fromNativeUpscalerBackend(status);
        expect(mapped, isNot(PlayerUpscalerBackendStatus.unknown),
            reason: '${status.name} 被丢成 unknown');
        if (status == ErikaUpscalerBackendStatus.off) {
          expect(mapped, PlayerUpscalerBackendStatus.off);
        }
      }
    });

    test('新后端（cooperativeMatrix / videoToolbox / metalFx…）语义对应', () {
      expect(fromNativeUpscalerBackend(ErikaUpscalerBackendStatus.cooperativeMatrix),
          PlayerUpscalerBackendStatus.cooperativeMatrix);
      expect(fromNativeUpscalerBackend(ErikaUpscalerBackendStatus.linalgMatrix),
          PlayerUpscalerBackendStatus.linalgMatrix);
      expect(fromNativeUpscalerBackend(ErikaUpscalerBackendStatus.videoProcessor),
          PlayerUpscalerBackendStatus.videoProcessor);
      expect(fromNativeUpscalerBackend(ErikaUpscalerBackendStatus.videoToolbox),
          PlayerUpscalerBackendStatus.videoToolbox);
      expect(fromNativeUpscalerBackend(ErikaUpscalerBackendStatus.metalFx),
          PlayerUpscalerBackendStatus.metalFx);
      expect(fromNativeUpscalerBackend(ErikaUpscalerBackendStatus.tensorOps),
          PlayerUpscalerBackendStatus.tensorOps);
    });
  });
}
