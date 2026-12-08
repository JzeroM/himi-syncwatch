/// 709：构建期版本（TV / 手机彻底分离）。
///
/// 由 `flutter build --dart-define=EDITION=phone|tv` 注入（CI 双次构建）：
/// - **phone**：手机版——仅 arm64、Impeller 开（opengles）、恒非 TV 模式；
/// - **tv**：TV 版——32+64 双 ABI、Impeller 关（回落 Skia，703 前的老
///   后端，盒子上有历史验证）、恒 TV 模式。
///
/// `bool.fromEnvironment` 是**编译期常量**——包内按它做的分支在编译期即被
/// 消除（死代码不进包），实现「只要属于自身那部分」的轻量拆分。
library;

/// 当前构建版本：`phone` / `tv`（缺省 phone——本地 `flutter run` 默认手机版）。
const String kEdition = String.fromEnvironment('EDITION', defaultValue: 'phone');

/// TV 版包（恒 TV 模式、Skia、双 ABI）。
const bool kTvEdition = kEdition == 'tv';

/// 手机版包（恒非 TV 模式、Impeller、仅 arm64）。
const bool kPhoneEdition = kEdition == 'phone';
