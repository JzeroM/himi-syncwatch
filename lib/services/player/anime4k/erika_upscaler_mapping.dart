/// HIMI 画质增强设置 → Erika 超分档位的纯映射（766 阶段 4，可单测）。
///
/// 用户拍板：iOS 不挂 mpv `glsl-shaders`，画质增强统一映射到 Erika 原生超分。
/// 复用现有 `anime4kEnabled` / `anime4kMode` / `anime4kQuality` 设置语义
///（跨端观感一致），另给 iOS 暴露平台视频超分档（MetalFX Spatial /
/// VideoToolbox VSR / FSR1）。
///
/// 能力与限制（0.3.4+）：
/// - Anime4K CNN：S/M/L/VL/UL，另有 Denoise 变体；
/// - ArtCNN：C4F16/F32 + DS/DN 变体、R8F64（仅桌面）；
/// - platformVideo：Apple = VideoToolbox VSR（iOS 26+、8-bit 4:2:0、支持尺寸），
///   Windows = RTX/Intel VSR；条件不满足时引擎报 `inactive`；
/// - MetalFX Spatial / FSR1：空间超分，耗电低。
/// 不满足条件的档位引擎自动回落普通采样并报 `inactive`——状态串须透出原因。
library;

import 'package:himi_syncwatch/player_core/player_data_models.dart';
import 'package:himi_syncwatch/services/player/anime4k/anime4k_catalog.dart';

/// iOS 专属超分档（设置页独立选择器，与 Anime4K 档互斥单选）。
enum ErikaUpscalerChoice {
  /// 跟随现有「画质增强」（Anime4K/ArtCNN 档位映射）。
  followAnime4k('follow', '跟随画质增强'),
  metalFx('metalfx', 'MetalFX 空间超分'),
  videoToolbox('videotoolbox', '视频超分（VSR）'),
  fsr1('fsr1', 'FSR 1.0');

  const ErikaUpscalerChoice(this.id, this.label);

  final String id;
  final String label;

  static ErikaUpscalerChoice fromId(String? id) =>
      ErikaUpscalerChoice.values.firstWhere(
        (c) => c.id == id,
        orElse: () => ErikaUpscalerChoice.followAnime4k,
      );
}

/// 把 HIMI 画质增强设置解析为 Erika 超分档。
///
/// [enabled] 关 / [choice] 平台档 / [mode] Anime4K 模式 / [quality] 质量档。
PlayerUpscalerMode resolveErikaUpscaler({
  required bool enabled,
  required ErikaUpscalerChoice choice,
  required Anime4KMode mode,
  required Anime4KQuality quality,
}) {
  if (!enabled) return PlayerUpscalerMode.off;

  switch (choice) {
    case ErikaUpscalerChoice.metalFx:
      return PlayerUpscalerMode.erikaMetalFxSpatial;
    case ErikaUpscalerChoice.videoToolbox:
      return PlayerUpscalerMode.erikaPlatformVideo;
    case ErikaUpscalerChoice.fsr1:
      return PlayerUpscalerMode.erikaFsr1;
    case ErikaUpscalerChoice.followAnime4k:
      break;
  }

  // Anime4K 模式（含 + 柔和变体）→ Anime4K CNN 尺寸档；
  // ArtCNN 模式 → ArtCNN 模型。
  // 【注意】R8F64 上游标注「仅桌面」——iOS 上选它恒 inactive，故 high 档
  // 在 iOS 映射到 C4F32（Metal 已验证）；桌面若要 R8F64 可后续加平台参数。
  if (mode == Anime4KMode.artCnn) {
    return switch (quality) {
      Anime4KQuality.fast => PlayerUpscalerMode.erikaArtCnnC4F16,
      Anime4KQuality.balanced || Anime4KQuality.high =>
        PlayerUpscalerMode.erikaArtCnnC4F32,
    };
  }
  if (mode == Anime4KMode.off) return PlayerUpscalerMode.off;

  return switch (quality) {
    Anime4KQuality.fast => PlayerUpscalerMode.erikaAnime4kS,
    Anime4KQuality.balanced => PlayerUpscalerMode.erikaAnime4kM,
    Anime4KQuality.high => PlayerUpscalerMode.erikaAnime4kL,
  };
}

/// 面板状态串（含引擎 `inactive` 原因——别让用户开了没效果不知道为什么）。
String erikaUpscalerStatusLabel({
  required PlayerUpscalerMode mode,
  required PlayerUpscalerStatus status,
}) {
  if (mode == PlayerUpscalerMode.off) return '关';
  final backend = status.activeBackend.name;
  return switch (status.activeBackend) {
    PlayerUpscalerBackendStatus.off => '关',
    PlayerUpscalerBackendStatus.inactive =>
      '${mode.name} · 未生效（条件不满足/引擎不支持）',
    PlayerUpscalerBackendStatus.building => '${mode.name} · 编译中',
    _ => '${mode.name} · $backend',
  };
}
