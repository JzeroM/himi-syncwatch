/// Erika 超分档位/后端 ↔ 引擎无关枚举的纯映射（可单测）。
///
/// 2026-12 同步 erika_flutter 0.3.9 后，上游新增了 Anime4K CNN 五档 + Denoise
/// 五档、ArtCNN 变体（DN/DS/R8F64）、FSR1、平台超分（VideoToolbox VSR /
/// MetalFX Spatial）与自定义模型。映射表必须**全量覆盖** `ErikaUpscalerMode`
/// 与 `ErikaUpscalerBackendStatus`，穷举 switch 由分析器强制（漏项 = 编译错误）。
///
/// 【重同步注意】上游再加枚举值时，本文件两个 switch 会报
/// `non_exhaustive_switch_statement`，那是**特性**不是噪音：新档位出现时
/// 必须在这里决定映射语义，别随手加 `default:` 了事。
library;

import 'package:erika_flutter/erika_flutter.dart';

import '../player_data_models.dart';

/// `PlayerUpscalerMode` → Erika 原生档位。
ErikaUpscalerMode toNativeUpscalerMode(PlayerUpscalerMode mode) {
  switch (mode) {
    case PlayerUpscalerMode.off:
      return ErikaUpscalerMode.off;
    case PlayerUpscalerMode.erikaArtCnnC4F16:
      return ErikaUpscalerMode.artCnnC4F16;
    case PlayerUpscalerMode.erikaArtCnnC4F32:
      return ErikaUpscalerMode.artCnnC4F32;
    case PlayerUpscalerMode.erikaArtCnnC4F16Ds:
      return ErikaUpscalerMode.artCnnC4F16Ds;
    case PlayerUpscalerMode.erikaArtCnnC4F16Dn:
      return ErikaUpscalerMode.artCnnC4F16Dn;
    case PlayerUpscalerMode.erikaArtCnnC4F32Ds:
      return ErikaUpscalerMode.artCnnC4F32Ds;
    case PlayerUpscalerMode.erikaArtCnnC4F32Dn:
      return ErikaUpscalerMode.artCnnC4F32Dn;
    case PlayerUpscalerMode.erikaArtCnnR8F64:
      return ErikaUpscalerMode.artCnnR8F64;
    case PlayerUpscalerMode.erikaAnime4kS:
      return ErikaUpscalerMode.anime4kS;
    case PlayerUpscalerMode.erikaAnime4kM:
      return ErikaUpscalerMode.anime4kM;
    case PlayerUpscalerMode.erikaAnime4kL:
      return ErikaUpscalerMode.anime4kL;
    case PlayerUpscalerMode.erikaAnime4kVl:
      return ErikaUpscalerMode.anime4kVl;
    case PlayerUpscalerMode.erikaAnime4kUl:
      return ErikaUpscalerMode.anime4kUl;
    case PlayerUpscalerMode.erikaAnime4kDenoiseS:
      return ErikaUpscalerMode.anime4kDenoiseS;
    case PlayerUpscalerMode.erikaAnime4kDenoiseM:
      return ErikaUpscalerMode.anime4kDenoiseM;
    case PlayerUpscalerMode.erikaAnime4kDenoiseL:
      return ErikaUpscalerMode.anime4kDenoiseL;
    case PlayerUpscalerMode.erikaAnime4kDenoiseVl:
      return ErikaUpscalerMode.anime4kDenoiseVl;
    case PlayerUpscalerMode.erikaAnime4kDenoiseUl:
      return ErikaUpscalerMode.anime4kDenoiseUl;
    case PlayerUpscalerMode.erikaFsr1:
      return ErikaUpscalerMode.fsr1;
    case PlayerUpscalerMode.erikaPlatformVideo:
      return ErikaUpscalerMode.platformVideo;
    case PlayerUpscalerMode.erikaMetalFxSpatial:
      return ErikaUpscalerMode.metalFxSpatial;
    case PlayerUpscalerMode.erikaCustom:
      return ErikaUpscalerMode.custom;
  }
}

/// Erika 原生档位 → `PlayerUpscalerMode`（1:1，未知值由上游枚举穷举保证不出现）。
PlayerUpscalerMode fromNativeUpscalerMode(ErikaUpscalerMode mode) {
  switch (mode) {
    case ErikaUpscalerMode.off:
      return PlayerUpscalerMode.off;
    case ErikaUpscalerMode.artCnnC4F16:
      return PlayerUpscalerMode.erikaArtCnnC4F16;
    case ErikaUpscalerMode.artCnnC4F32:
      return PlayerUpscalerMode.erikaArtCnnC4F32;
    case ErikaUpscalerMode.artCnnC4F16Ds:
      return PlayerUpscalerMode.erikaArtCnnC4F16Ds;
    case ErikaUpscalerMode.artCnnC4F16Dn:
      return PlayerUpscalerMode.erikaArtCnnC4F16Dn;
    case ErikaUpscalerMode.artCnnC4F32Ds:
      return PlayerUpscalerMode.erikaArtCnnC4F32Ds;
    case ErikaUpscalerMode.artCnnC4F32Dn:
      return PlayerUpscalerMode.erikaArtCnnC4F32Dn;
    case ErikaUpscalerMode.artCnnR8F64:
      return PlayerUpscalerMode.erikaArtCnnR8F64;
    case ErikaUpscalerMode.anime4kS:
      return PlayerUpscalerMode.erikaAnime4kS;
    case ErikaUpscalerMode.anime4kM:
      return PlayerUpscalerMode.erikaAnime4kM;
    case ErikaUpscalerMode.anime4kL:
      return PlayerUpscalerMode.erikaAnime4kL;
    case ErikaUpscalerMode.anime4kVl:
      return PlayerUpscalerMode.erikaAnime4kVl;
    case ErikaUpscalerMode.anime4kUl:
      return PlayerUpscalerMode.erikaAnime4kUl;
    case ErikaUpscalerMode.anime4kDenoiseS:
      return PlayerUpscalerMode.erikaAnime4kDenoiseS;
    case ErikaUpscalerMode.anime4kDenoiseM:
      return PlayerUpscalerMode.erikaAnime4kDenoiseM;
    case ErikaUpscalerMode.anime4kDenoiseL:
      return PlayerUpscalerMode.erikaAnime4kDenoiseL;
    case ErikaUpscalerMode.anime4kDenoiseVl:
      return PlayerUpscalerMode.erikaAnime4kDenoiseVl;
    case ErikaUpscalerMode.anime4kDenoiseUl:
      return PlayerUpscalerMode.erikaAnime4kDenoiseUl;
    case ErikaUpscalerMode.fsr1:
      return PlayerUpscalerMode.erikaFsr1;
    case ErikaUpscalerMode.platformVideo:
      return PlayerUpscalerMode.erikaPlatformVideo;
    case ErikaUpscalerMode.metalFxSpatial:
      return PlayerUpscalerMode.erikaMetalFxSpatial;
    case ErikaUpscalerMode.custom:
      return PlayerUpscalerMode.erikaCustom;
  }
}

/// Erika 原生加速后端 → `PlayerUpscalerBackendStatus`。
///
/// 上游解析器（`ErikaUpscalerBackendStatus.fromNativeValue`）会把未知原生值
/// 归一到 `off`，所以穷举 switch 是安全的；`unknown` 只表示「状态取不到」
/// （如旧运行时/查询失败时 [PlayerUpscalerStatus.off] 之外的占位）。
PlayerUpscalerBackendStatus fromNativeUpscalerBackend(
  ErikaUpscalerBackendStatus status,
) {
  switch (status) {
    case ErikaUpscalerBackendStatus.off:
      return PlayerUpscalerBackendStatus.off;
    case ErikaUpscalerBackendStatus.inactive:
      return PlayerUpscalerBackendStatus.inactive;
    case ErikaUpscalerBackendStatus.building:
      return PlayerUpscalerBackendStatus.building;
    case ErikaUpscalerBackendStatus.scalar:
      return PlayerUpscalerBackendStatus.scalar;
    case ErikaUpscalerBackendStatus.simdgroupMatrix:
      return PlayerUpscalerBackendStatus.simdgroupMatrix;
    case ErikaUpscalerBackendStatus.cooperativeMatrix:
      return PlayerUpscalerBackendStatus.cooperativeMatrix;
    case ErikaUpscalerBackendStatus.linalgMatrix:
      return PlayerUpscalerBackendStatus.linalgMatrix;
    case ErikaUpscalerBackendStatus.videoProcessor:
      return PlayerUpscalerBackendStatus.videoProcessor;
    case ErikaUpscalerBackendStatus.videoToolbox:
      return PlayerUpscalerBackendStatus.videoToolbox;
    case ErikaUpscalerBackendStatus.metalFx:
      return PlayerUpscalerBackendStatus.metalFx;
    case ErikaUpscalerBackendStatus.tensorOps:
      return PlayerUpscalerBackendStatus.tensorOps;
  }
}
