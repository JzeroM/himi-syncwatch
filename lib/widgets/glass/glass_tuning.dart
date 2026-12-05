import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// 单个可调玻璃参数的规格：滑杆范围 + 默认值的单一事实源。
class GlassParamSpec {
  const GlassParamSpec({
    required this.key,
    required this.label,
    required this.min,
    required this.max,
    required this.defaultValue,
    this.divisions = 20,
    this.decimals = 1,
  });

  /// 与 [AppSettings] 字段名对应的 key（'glassBlur' 等）。
  final String key;
  final String label;
  final double min;
  final double max;

  /// 应用默认值（滑杆回显与「恢复默认」目标；null 字段的渲染兜底）。
  final double defaultValue;
  final int divisions;

  /// 值回显小数位（色散需要 3 位）。
  final int decimals;

  /// 读取 [GlassTuning] 中该参数的当前值（null 回退平台默认 [glassDefault]）。
  double read(GlassTuning tuning) => switch (key) {
        'glassBlur' => tuning.blur ?? glassDefault('glassBlur'),
        'glassThickness' => tuning.thickness ?? glassDefault('glassThickness'),
        'glassEdgeZone' => defaultValue, // 701 滑杆已裁，保留分支兼容旧 key
        'glassSaturation' =>
          tuning.saturation ?? glassDefault('glassSaturation'),
        'glassChromatic' => tuning.chromatic ?? glassDefault('glassChromatic'),
        'glassLightIntensity' =>
          tuning.lightIntensity ?? glassDefault('glassLightIntensity'),
        'glassRefractiveIndex' =>
          tuning.refractiveIndex ?? glassDefault('glassRefractiveIndex'),
        _ => defaultValue,
      };

  /// 把值写回 [AppSettings.copyWith]（保留未传字段）。
  AppSettings apply(AppSettings s, double value) => switch (key) {
        'glassBlur' => s.copyWith(glassBlur: value),
        'glassThickness' => s.copyWith(glassThickness: value),
        'glassEdgeZone' => s.copyWith(glassEdgeZone: value),
        'glassSaturation' => s.copyWith(glassSaturation: value),
        'glassChromatic' => s.copyWith(glassChromatic: value),
        'glassLightIntensity' => s.copyWith(glassLightIntensity: value),
        'glassRefractiveIndex' => s.copyWith(glassRefractiveIndex: value),
        _ => s,
      };
}

/// 液态玻璃可调参数规格（设置页滑杆的展示顺序即列表顺序）。
///
/// [GlassParamSpec.defaultValue] 是「应用默认」的单一事实源：滑杆回显
/// （null 时）与 [GlassTuning.toThemeData] 对 null 字段的兜底都取这里，
/// 保证设置为 null（恢复默认）时滑杆回显 = iOS 27 原厂暗版实际值。
/// 目标观感：照搬官方 example iOS 27（真胶囊 + 魔法放大镜 + 内建折射剖面）。
const List<GlassParamSpec> glassParamSpecs = [
  GlassParamSpec(
    key: 'glassBlur',
    label: '磨砂模糊',
    min: 0,
    max: 20,
    // iOS 27 暗版 blur = 0.6。
    defaultValue: 0.6,
    divisions: 40,
  ),
  GlassParamSpec(
    key: 'glassThickness',
    label: '玻璃厚度',
    min: 0,
    max: 60,
    // iOS 27 暗版 thickness = 32。
    defaultValue: 32,
    divisions: 60,
  ),
  // 701 照搬 iOS 27：折射范围（edgeZone）是 vendored 补丁参数，1.25.2 原厂
  // 无此字段 → 滑杆裁剪（AppSettings.glassEdgeZone 字段保留仅作持久化兼容）。
  GlassParamSpec(
    key: 'glassSaturation',
    label: '饱和增强',
    min: 1.0,
    max: 2.5,
    // iOS 27 暗版 saturation = 1.4。
    defaultValue: 1.4,
    divisions: 30,
  ),
  GlassParamSpec(
    key: 'glassChromatic',
    label: '色散',
    min: 0,
    max: 0.5,
    // iOS 27 原厂 chromaticAberration = 0（色散由 lensModel 物理剖面内建）。
    defaultValue: 0,
    divisions: 50,
    decimals: 3,
  ),
  GlassParamSpec(
    key: 'glassLightIntensity',
    label: '高光强度',
    min: 0,
    max: 2,
    // iOS 27 暗版 lightIntensity = 0（靠折射/rimLight，不靠镜面）。
    defaultValue: 0,
    divisions: 40,
  ),
  GlassParamSpec(
    key: 'glassRefractiveIndex',
    label: '折射强度',
    min: 1.0,
    max: 2.0,
    // iOS 27 暗版 refractiveIndex = 1.24。
    defaultValue: 1.24,
    divisions: 20,
  ),
];

/// 取 [key] 对应参数的默认值：统一用 [glassParamSpecs] 应用默认（= iOS 27
/// 原厂对齐值）。滑杆回显与 null 字段兜底同源。
double glassDefault(String key) {
  return glassParamSpecs.firstWhere((s) => s.key == key).defaultValue;
}

/// 折射强度（glassRefractiveIndex）滑杆可见性：全平台隐藏（1.25.2 已内建
/// lensModel 接管折射剖面，该滑杆仅保留字段兼容持久化）。
bool glassRefractiveIndexVisible({required bool tvMode}) => false;

/// 玻璃参数快照：settings 的可调字段 → 包主题的映射边界。
class GlassTuning {
  const GlassTuning({
    this.blur,
    this.thickness,
    this.saturation,
    this.chromatic,
    this.lightIntensity,
    this.refractiveIndex,
  });

  final double? blur;
  final double? thickness;
  final double? saturation;
  final double? chromatic;
  final double? lightIntensity;

  /// 折射率（null = 应用默认）。
  final double? refractiveIndex;

  factory GlassTuning.fromSettings(AppSettings s) => GlassTuning(
        blur: s.glassBlur,
        thickness: s.glassThickness,
        saturation: s.glassSaturation,
        chromatic: s.glassChromatic,
        lightIntensity: s.glassLightIntensity,
        refractiveIndex: s.glassRefractiveIndex,
      );

  /// 是否全部为包默认（决定「恢复默认」按钮的可用性）。
  bool get isDefault =>
      blur == null &&
      thickness == null &&
      saturation == null &&
      chromatic == null &&
      lightIntensity == null &&
      refractiveIndex == null;

  /// 映射为包主题：null 字段（恢复默认态）兜底到 [glassDefault]（应用
  /// 默认），保证默认观感 = 目标效果而非包 variant 的保守默认。
  GlassThemeData toThemeData() {
    // 701 照搬 iOS 27：基底 = 包内 GlassThemeData.ios27()（官方校准），
    // 用户滑杆仅在显式设值时覆盖对应字段（null = 保持 iOS 27 原厂值，零自研）。
    final base = const GlassThemeData.ios27();
    if (isDefault) return base;
    GlassThemeVariant tune(GlassThemeVariant v) => v.copyWith(
          settings: (v.settings ?? const GlassThemeSettings()).copyWith(
            blur: blur,
            thickness: thickness,
            saturation: saturation,
            chromaticAberration: chromatic,
            lightIntensity: lightIntensity,
            refractiveIndex: refractiveIndex,
          ),
        );
    return GlassThemeData(
      style: base.style,
      light: tune(base.light),
      dark: tune(base.dark),
      interaction: base.interaction,
      brightness: base.brightness,
    );
  }
}

/// 监听设置中的玻璃参数（仅相关字段，无关设置变化不触发重建），
/// 驱动 `LiquidGlassWidgets.wrap(theme:)` 与水珠镜片实时生效。
final glassTuningProvider = Provider<GlassTuning>((ref) {
  final s = ref.watch(
    settingsProvider.select(
      (s) => (
        blur: s.glassBlur,
        thickness: s.glassThickness,
        saturation: s.glassSaturation,
        chromatic: s.glassChromatic,
        lightIntensity: s.glassLightIntensity,
        refractiveIndex: s.glassRefractiveIndex,
      ),
    ),
  );
  return GlassTuning(
    blur: s.blur,
    thickness: s.thickness,
    saturation: s.saturation,
    chromatic: s.chromatic,
    lightIntensity: s.lightIntensity,
    refractiveIndex: s.refractiveIndex,
  );
});
