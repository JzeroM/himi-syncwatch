# HIMI 双端原生播放器详细计划书

> 状态：**仅计划，不实施**。等待用户在新会话中明确要求后再执行。
> 适用平台：HarmonyOS（手机触控）+ Android（手机 + TV）。
> 不包含：Windows、iOS、鸿蒙 TV。
> 版本基线：`1.5.3+530`。正式开工后每个交付批次递增 build 号，保持 `+N` 单调。

---

## 0. 执行约束

1. 新会话开工前先读本文件，不要重新做选型调研；关键结论已核实。
2. 本轮**不做** Windows / iOS 改造，不影响现有三平台。
3. Texture 模式必须保持现有 Flutter UI，不得回归。
4. 原生 UI 只负责显示、输入、本地进度插值；播放业务与权威状态仍在 Dart。
5. 不改动 `deps-mirror`、不删除任何 release 依赖。
6. 每个阶段完成后必须补测试并跑通，再进入下一阶段。

---

## 1. 背景与已确认事实

### 1.1 鸿蒙

- 鸿蒙 MPV 会话已经由 `plugins/himi_mpv_ohos/ohos/src/main/ets/components/plugin/HimiMpvOhosPlugin.ets` 持有，`MpvLib` 的 `create → setOption → initialize → attachSurface` 链路可用。
- 视频渲染依赖 `XComponent` 提供的真实 `OHNativeWindow`，mpv 的 `ohosvk` 后端不接受 Flutter 纹理。
- 当前 Surface 模式仍走 Flutter PlatformView（`HimiMpvPlatformView` / `HimiMpvSurfaceView`）。最近一次修复让 `surfaceFactory` 返回 `PlatformViewSurface`，但真机仍出现白屏，说明 PlatformView 合成链路不可靠。
- 改用**全屏原生子窗口**可以彻底绕开 PlatformView 合成：
  - `HimiMpvOhosPlugin` 实现 `AbilityAware`，通过 `FlutterManager.getInstance().getWindowStage(ability)` 拿到 `WindowStage`。
  - `@ohos/flutter_ohos` 已导出 `AbilityAware`、`FlutterManager`。
  - `WindowStage.createSubWindow()` / `Window.setUIContent()` 可用。
- 新增页面路由**不需要重新生成 `resources.index`**：
  - 索引文件只记录 `main_pages.json` 的路径；
  - 路由内容在独立的 `main_pages.json` 文件中；
  - 只需同时更新 `ohos/entry/.../main_pages.json` 与 `ohos/template/resources/base/profile/main_pages.json`。
- `ohos_pack.sh` 从本次 Flutter 构建产物复制 `ets/modules.abc`，因此新页面会随构建进入 HAP。

### 1.2 Android

- Android MPV 由 Dart 的 media_kit 驱动，`wid` 使用 `HimiMpvSurfaceView` 的 Java Surface 全局引用。
- `HimiMpvAndroidPlugin` 通过 `himi_mpv_android/surface` EventChannel 回传 surface handle。
- 当前 SurfaceView 位于 Flutter 视图树内，真机黑屏，已确认是层级/遮挡问题。
- 全屏原生 Dialog 的独立窗口可以绕开 Flutter 视图层级，与鸿蒙子窗口思路一致。
- 现有插件已具备 JNI surface 转换能力，可复用到 Dialog 内。

### 1.3 共享

- `MpvSession` 抽象已存在：`plugins/himi_mpv_core/lib/src/mpv_session.dart`。
- `MpvSessionPlatform` 已按平台分派：`lib/services/player/mpv_session_platform.dart`。
- `MpvPlayerAdapter` 已具备 Surface/Texture 决策、HDR gating、轮询与诊断字段。
- 退出/切内核/切输出路径时必须销毁原生宿主，避免悬浮窗口残留。

---

## 2. 目标与非目标

### 2.1 目标

- 鸿蒙 Surface 模式：全屏原生子窗口 + ArkUI 控件 + XComponent，SDR/HDR 正常出画面。
- Android Surface 模式：全屏原生 Dialog + SurfaceView + Compose，SDR/HDR 正常出画面。
- 双端原生 UI 覆盖播放页全部控件、面板、弹幕、房间同步、截图、调试面板。
- Android 同时适配手机触控与 TV 遥控器焦点导航，保留现有 Flutter TV 全部按键语义。
- Texture 模式完全保留现有 Flutter 播放 UI。

### 2.2 非目标

- 鸿蒙 TV / 遥控器。
- Windows / iOS 原生播放器。
- 重写播放业务、房间同步、弹幕协议。
- 改动 mpv 内核或 libmpv 构建脚本（除非原生播放器验证发现必须）。

---

## 3. 总体架构

```text
Flutter/Dart（权威状态）
├── 播放业务 / 房间 / 弹幕 / 设置 / HDR 决策
├── Texture 模式：现有 Flutter UI
└── Surface 模式：隐藏 Flutter 播放 UI
        ↕ MethodChannel + EventChannel
原生播放器宿主
├── Android：MainActivity → 全屏 Dialog → SurfaceView + Compose
└── HarmonyOS：Plugin → WindowStage 子窗口 → XComponent + ArkUI
```

### 3.1 通道

| 通道 | 方向 | 用途 |
|---|---|---|
| `himi_mpv` | Dart → 鸿蒙 | 现有 mpv 控制 |
| `himi_mpv/events` | 鸿蒙 → Dart | 现有 mpv 事件 |
| `himi_mpv/native_ui` | 双向 | 鸿蒙原生 UI 状态与命令 |
| `himi_mpv_android` | Dart → Android 插件 | 现有 Surface/HDR 查询 |
| `himi_mpv_android/surface` | Android → Dart | 现有 Surface handle |
| `himi_native_player` | 双向 | Android 原生 UI 状态与命令 |

### 3.2 状态所有权

- Dart 是唯一权威状态源。
- 原生 UI 每次收到快照后覆盖本地状态，并对 `positionMs` 做本地插值：
  - 播放中：`position + (now - snapshotAt) * speed`
  - 暂停：保持不变
- 原生命令先乐观更新 UI，再发回 Dart；Dart 应用后推回权威快照。

### 3.3 快照频率

- 周期性：250–500ms（复用现有 500ms 轮询）。
- 事件驱动：播放/暂停、seek、切换轨道、切换集数、HDR 状态变化时立即推送。
- 弹幕列表：按分片推送，避免每次全量。

---

## 4. 共享协议

### 4.1 `NativePlayerState`

建议文件：`lib/services/player/native/native_player_state.dart`

```dart
class NativePlayerState {
  // 输出与 HDR
  final String engine;              // mpv / mdk / erika / media_kit
  final String videoOutputRequested;// surface / texture
  final String videoOutputActual;   // surface / texture
  final bool nativeSurface;
  final int textureId;
  final bool hdrOutput;
  final bool displayHdr;
  final String targetTrc;           // pq / hlg / auto
  final String? voConfigured;
  final String? currentVo;
  final String? hwdecCurrent;

  // Surface 诊断
  final bool surfaceAttached;
  final String? surfaceId;
  final String? surfaceError;
  final int surfaceWidth;
  final int surfaceHeight;

  // 播放
  final int positionMs;
  final int durationMs;
  final int bufferedMs;
  final bool paused;
  final bool buffering;
  final bool ended;
  final double volume;              // 0..1
  final double speed;

  // 媒体
  final String? title;
  final String? mediaTitle;
  final String? videoParams;
  final String? audioParams;
  final List<NativeTrack> tracks;
  final int selectedAudioId;
  final int selectedSubtitleId;
  final double subtitleDelayMs;
  final NativeSubtitleStyle subtitleStyle;

  // 选集 / 版本
  final List<NativeEpisode> episodes;
  final int currentEpisodeIndex;
  final List<NativeVersion> versions;
  final int currentVersionIndex;

  // 弹幕
  final bool danmakuEnabled;
  final double danmakuOpacity;
  final double danmakuFontSize;
  final double danmakuSpeed;
  final String danmakuArea;         // scroll / top / bottom
  final List<String> danmakuBlockWords;
  final List<NativeDanmakuItem> danmakuItems;

  // 房间
  final String? roomCode;
  final bool isHost;
  final List<NativeRoomMember> roomMembers;
  final List<NativeRoomChat> roomChat;
  final String roomSyncState;

  // 其他
  final int? segmentIntroEndMs;
  final int? segmentOutroStartMs;
  final bool locked;
  final bool tvMode;
  final bool canControl;
  final List<String> debugLines;
}
```

### 4.2 `NativePlayerCommand`

```dart
sealed class NativePlayerCommand {}

class TogglePlay extends NativePlayerCommand {}
class SeekTo extends NativePlayerCommand { final int positionMs; }
class SeekRelative extends NativePlayerCommand { final int deltaMs; }
class SetVolume extends NativePlayerCommand { final double volume; }
class SetSpeed extends NativePlayerCommand { final double speed; }
class SelectAudio extends NativePlayerCommand { final int id; }
class SelectSubtitle extends NativePlayerCommand { final int id; }
class AddSubtitle extends NativePlayerCommand { final String url; final String title; final String lang; }
class SetSubtitleStyle extends NativePlayerCommand { final NativeSubtitleStyle style; }
class SetSubtitleDelay extends NativePlayerCommand { final double delayMs; }
class SelectEpisode extends NativePlayerCommand { final int index; }
class SelectVersion extends NativePlayerCommand { final int index; }
class SwitchEngine extends NativePlayerCommand { final String engine; }
class SetDecodeMode extends NativePlayerCommand { final String mode; }
class AdjustDisplay extends NativePlayerCommand { final String key; final double value; }
class ToggleDanmaku extends NativePlayerCommand {}
class UpdateDanmakuSettings extends NativePlayerCommand { final Map<String, Object?> values; }
class ToggleRoomSync extends NativePlayerCommand {}
class SendRoomChat extends NativePlayerCommand { final String text; }
class TakeScreenshot extends NativePlayerCommand {}
class ToggleDebug extends NativePlayerCommand {}
class SetSegmentMark extends NativePlayerCommand { final String kind; final int positionMs; }
class RequestBack extends NativePlayerCommand {}
class RequestExit extends NativePlayerCommand {}
```

### 4.3 Dart 控制器

建议文件：`lib/services/player/native/native_player_controller.dart`

职责：

- `open(platform, initialState)` / `update(state)` / `close()`。
- 监听 `himi_mpv/native_ui/commands` 与 `himi_native_player/commands`。
- 把命令转成 `PlayerScreen` / `MpvPlayerAdapter` 可执行的动作。
- 防抖：状态推送至少间隔 200ms，但暂停/seek/切换内容立即推送。
- 幂等：重复 open/close 不产生多个窗口。

---

## 5. HarmonyOS 详细设计

### 5.1 文件清单

新增：

| 文件 | 作用 |
|---|---|
| `plugins/himi_mpv_ohos/ohos/src/main/ets/components/native/HimiMpvNativeHost.ets` | 单例桥：会话引用、状态快照、surface 绑定、命令回调 |
| `plugins/himi_mpv_ohos/ohos/src/main/ets/components/native/NativePlayerState.ets` | `@ObservedV2` + `@Trace` 状态模型 |
| `plugins/himi_mpv_ohos/ohos/src/main/ets/components/native/HimiNativePlayerView.ets` | 全屏 ArkUI 播放器（XComponent + 控件 + 面板 + 弹幕） |
| `plugins/himi_mpv_ohos/ohos/src/main/ets/components/native/NativePlayerControls.ets` | 顶部/底部控制条 |
| `plugins/himi_mpv_ohos/ohos/src/main/ets/components/native/NativePlayerPanels.ets` | 音轨/字幕/选集/版本/内核/解码/显示/设置面板 |
| `plugins/himi_mpv_ohos/ohos/src/main/ets/components/native/NativeDanmakuLayer.ets` | Canvas 弹幕 |
| `plugins/himi_mpv_ohos/ohos/src/main/ets/components/native/NativeDebugPanel.ets` | 调试面板 |
| `ohos/entry/src/main/ets/pages/NativePlayer.ets` | 薄页面，只渲染 HAR 导出的视图 |

修改：

| 文件 | 改动 |
|---|---|
| `plugins/himi_mpv_ohos/ohos/src/main/ets/components/plugin/HimiMpvOhosPlugin.ets` | 实现 `AbilityAware`；子窗口生命周期；`himi_mpv/native_ui`；创建/销毁原生宿主；surface 桥接 |
| `plugins/himi_mpv_ohos/ohos/index.ets` | 导出 `HimiNativePlayerView`、`HimiMpvNativeHost`、状态类型 |
| `ohos/entry/src/main/resources/base/profile/main_pages.json` | 增加 `pages/NativePlayer` |
| `ohos/template/resources/base/profile/main_pages.json` | 增加 `pages/NativePlayer`（打包用） |
| `ohos/entry/oh-package.json5` | 如构建未自动注入，显式加入 `himi_mpv_ohos` |
| `plugins/himi_mpv_ohos/lib/himi_mpv_ohos.dart` | `create(nativeUi: true)`、状态推送、命令流、`close` |
| `plugins/himi_mpv_core/lib/src/mpv_session.dart` | 工厂增加 `nativeUi` 参数 |
| `lib/services/player/mpv_player_adapter.dart` | Surface 模式创建会话时启用原生 UI；状态推送 |
| `lib/screens/player/player_screen.dart` | Surface 模式不再挂 PlatformView；隐藏 Flutter 播放层；关闭时恢复 |

### 5.2 子窗口生命周期

1. Dart 决定 Surface 模式，调用 `MpvSessionPlatform.create(nativeSurface: true, nativeUi: true)`。
2. `HimiMpvPlayer.create` 调插件 `create`，插件创建并初始化 mpv 会话。
3. 插件创建子窗口：
   - `const win = await windowStage.createSubWindow('himi_native_player')`
   - `await win.setWindowLayoutFullScreen(true)`
   - `await win.setWindowSystemBarEnable([])`
   - `await win.setWindowBackgroundColor('#000000')`
   - `await win.setUIContent('pages/NativePlayer', storage)`
   - `win.showWindow()`
4. 页面内 `XComponent` 创建 surface，回调 `HimiMpvNativeHost.instance.attachSurface(surfaceId)`。
5. 插件把 surfaceId 交给现有 `tryBindSurface()`；若媒体 URL 已缓存，则自动加载。
6. 关闭流程：
   - Dart 调 `HimiMpvPlayer.closeNativeUi()` 或 `dispose()`。
   - 插件 `win.destroyWindow()`，清空引用。
   - 恢复主窗口系统栏：`getMainWindow().setWindowSystemBarEnable(['status', 'navigation'])`。

### 5.3 生命周期与窗口事件

- `AbilityAware.onAttachedToAbility(binding)`：保存 `UIAbility`，取 `WindowStage`。
- `onDetachedFromAbility()`：销毁子窗口，清空引用。
- `windowStage.on('windowStageEvent')`：
  - HIDDEN → 子窗口隐藏，通知 Dart 暂停（可选）。
  - SHOWN → 按播放状态恢复子窗口。
- 子窗口 `on('windowSizeChange')`：更新 XComponent 尺寸；通知 mpv。
- 旋转：系统旋转后重新计算全屏尺寸；XComponent 自适应父容器。
- 多窗口/分屏：检测到非全屏时关闭原生播放器并回退 Flutter UI（或提示）。

### 5.4 页面与资源

- `ohos/entry/src/main/ets/pages/NativePlayer.ets`：

```ts
import { HimiNativePlayerView } from 'himi_mpv_ohos';

@Entry
@Component
struct NativePlayer {
  build() {
    HimiNativePlayerView();
  }

  onBackPress(): boolean {
    // 交给原生宿主处理：先关面板 → 再隐藏控件 → 再退出
    return HimiMpvNativeHost.handleBack();
  }
}
```

- `main_pages.json` 两个位置都要加：

```json
{"src":["pages/Index","pages/NativePlayer"]}
```

- 不需要重新生成 `resources.index`；已核实索引只记录路径。
- 打包脚本无需改结构与版本逻辑；继续使用 `scripts/build_ohos_local.sh`。

### 5.5 Surface 绑定

- `HimiNativePlayerView` 内使用 `XComponentController` 子类或复用 `MpvXComponentController`。
- `onSurfaceCreated` → `HimiMpvNativeHost.attachSurface(surfaceId)`。
- `onSurfaceChanged` → 记录 `surfaceWidth/surfaceHeight`，用于诊断与 mpv 尺寸同步。
- `onSurfaceDestroyed` → `HimiMpvNativeHost.detachSurface()`。
- 插件内部复用现有 `handleSurfaceCreated/Changed/Destroyed`，避免重复实现。

### 5.6 原生 UI 范围（手机触控）

- 顶部：返回、标题、时钟、房间状态。
- 底部：播放/暂停、上一集/下一集、进度条、时间、音量、倍速、音轨、字幕、弹幕、锁定、旋转/全屏、选集、版本、内核、解码、显示、设置、截图、调试。
- 面板：
  - 音轨
  - 字幕轨 / 外挂字幕
  - 字幕样式 / 延迟
  - 倍速
  - 选集 / 版本
  - 内核切换
  - 解码模式
  - 显示调节
  - 弹幕设置 / 屏蔽词
  - 片头片尾标记
  - 房间成员 / 聊天 / 同步
- 手势：点屏显隐、双击播放/暂停、左右拖动 seek、上下调亮度/音量、长按倍速。
- 自动隐藏、锁定后禁止误触。
- 返回：先关面板 → 再隐藏控件 → 再请求退出。

### 5.7 诊断字段

调试面板显示：

- 请求路径 / 实际路径
- `nativeSurface` / `textureId`
- `surfaceAttached` / `surfaceId` / `surfaceError`
- `surfaceWidth x surfaceHeight`
- `vo-configured` / `current-vo` / `hwdec-current`
- `target-trc` / `hdrOutput` / `displayHdr`
- `gpu-context`

验收：Surface 模式 `textureId=0`、`surfaceAttached=true`、`vo-configured=yes`、HDR 内容 `target-trc=pq|hlg`。

### 5.8 弹幕

- 使用 ArkUI `Canvas` + `CanvasRenderingContext2D`。
- 维护轨道分配、滚动/顶部/底部三种模式。
- 从 Dart 接收时间轴分片；本地按 `positionMs` 调度。
- 支持透明度、字号、速度、显示区域、屏蔽词。

---

## 6. Android 详细设计

### 6.1 文件清单

新增：

| 文件 | 作用 |
|---|---|
| `android/app/src/main/kotlin/com/himi/syncwatch/nativeplayer/NativePlayerHost.kt` | 全屏 Dialog、Window flags、生命周期 |
| `.../nativeplayer/NativePlayerScreen.kt` | Compose 控件层 + `AndroidView(HimiMpvSurfaceView)` |
| `.../nativeplayer/NativePlayerState.kt` | Android 侧状态模型 |
| `.../nativeplayer/NativePlayerCommands.kt` | 命令解析 |
| `.../nativeplayer/NativeDanmakuLayer.kt` | Compose Canvas 弹幕 |
| `.../nativeplayer/NativePlayerPanels.kt` | 面板 |
| `.../nativeplayer/NativeDebugPanel.kt` | 调试面板 |
| `.../nativeplayer/TvKeyRouter.kt` | TV 遥控器按键与焦点 |
| `lib/services/player/native/android_native_player.dart` | `himi_native_player` 通道 |

修改：

| 文件 | 改动 |
|---|---|
| `android/app/src/main/kotlin/com/himi/syncwatch/MainActivity.kt` | 注册 `himi_native_player` 通道与原生宿主 |
| `android/app/build.gradle` | 开启 Compose，加入 Compose 依赖 |
| `android/settings.gradle` | 加入 Compose compiler plugin（Kotlin 2.1.0） |
| `plugins/himi_mpv_android/.../HimiMpvSurfaceView.kt` | 增加 Dialog 模式构造参数，避免 `setZOrderMediaOverlay` 副作用 |
| `plugins/himi_mpv_android/lib/himi_mpv_android.dart` | surface handle 变化时重建播放器；`nativeUi` 参数 |
| `lib/services/player/mpv_session_platform.dart` | 传 `nativeUi` |
| `lib/services/player/mpv_player_adapter.dart` | 状态推送、命令处理 |
| `lib/screens/player/player_screen.dart` | Surface 模式隐藏 Flutter 播放层 |

### 6.2 全屏 Dialog

- 使用 `Dialog(activity, android.R.style.Theme_Black_NoTitleBar_Fullscreen)`。
- `window.setLayout(MATCH_PARENT, MATCH_PARENT)`。
- `WindowCompat.setDecorFitsSystemWindows(window, false)`。
- `FLAG_KEEP_SCREEN_ON`、`FLAG_FULLSCREEN`。
- `setCanceledOnTouchOutside(false)`。
- 内容：`ComposeView` + `AndroidView(factory = { HimiMpvSurfaceView(it, viewId, useMediaOverlay = false) })`。
- 退出：`dialog.dismiss()` 并通知 Dart。

### 6.3 Surface handle 顺序

正常路径：

1. Dart 决定 Surface 模式。
2. `HimiMpvAndroidSession.create(nativeSurface: true, nativeUi: true)`。
3. `_start()` 先订阅 `himi_mpv_android/surface`，再调用 `himi_native_player.open`。
4. 原生宿主创建 Dialog 与 SurfaceView。
5. `HimiMpvSurfaceView` 创建 Surface → 插件 EventChannel 回传 handle。
6. Dart 收到 handle → 用该 handle 作为 `wid` 创建 media_kit 播放器。
7. `prepare` 打开媒体（暂停态），随后由 Dart 推状态给原生 UI。

异常路径：

- 旋转/窗口重建导致 handle 变化：
  - 记录当前 position；
  - 销毁旧 player；
  - 用新 handle 重建；
  - 恢复 position 与播放状态。
- Dialog 提前关闭：
  - 停止并释放 player；
  - 清除 pending URL；
  - 回到 Flutter UI 或退出播放页。

### 6.4 Compose 依赖

`android/app/build.gradle`：

```gradle
plugins {
    id "org.jetbrains.kotlin.plugin.compose"
}

android {
    buildFeatures { compose true }
}

dependencies {
    implementation platform("androidx.compose:compose-bom:2024.12.01")
    implementation "androidx.compose.ui:ui"
    implementation "androidx.compose.foundation:foundation"
    implementation "androidx.compose.material3:material3"
    implementation "androidx.activity:activity-compose:1.9.3"
    implementation "androidx.lifecycle:lifecycle-runtime-compose:2.8.7"
}
```

`android/settings.gradle`：

```gradle
plugins {
    id "org.jetbrains.kotlin.plugin.compose" version "2.1.0" apply false
}
```

注意：原生 UI 放 app 模块，避免与插件自身 AGP/Kotlin 版本冲突；插件继续只提供 Surface/JNI。

### 6.5 原生 UI 范围

与鸿蒙同一套功能清单，另加：

- TV 遥控器焦点导航
- TV 专属布局与过扫描安全区
- 手机手势

### 6.6 TV 按键语义（必须与现有 Flutter 一致）

- 方向键移动焦点，OK/Enter/Select 确认。
- 媒体播放/暂停键。
- 隐藏态左右键 ±10 秒。
- 进度条单击 ±5 秒，长按每步 ±10 秒。
- 滑杆按下定向到播放按钮。
- 返回：关面板 → 隐藏控件 → 2 秒内二次确认退出。
- 左右组 hop、焦点恢复、自动隐藏计时。
- 焦点描边、overscan 安全区。

实现建议：

- Compose 根节点 `focusRequester` + `focusable` + `onPreviewKeyEvent`。
- Dialog `setOnKeyListener` 处理 BACK / MEDIA 键。
- `TvKeyRouter` 统一映射按键到命令，避免散落。
- 焦点状态用 `FocusRequester` 链式管理，面板关闭后恢复到来源控件。

### 6.7 HDR

- 沿用现有 Android 会话配置：`vo=gpu-next`、`gpu-api=opengl`、`gpu-context=android`。
- HDR 内容：`target-colorspace-hint=yes`、`target-prim=bt.2020`、`target-trc=pq|hlg`、`hdr-compute-peak=auto`、`tone-mapping=clip`。
- Dialog 的 Surface 是正常窗口 Surface，需验证 HDR metadata 是否正常下发。
- 若 `gpu-next` 在 Dialog 下异常，回退 `vo=gpu` 并记录。
- 调试面板显示 `current-vo`、`hwdec-current`、`target-trc`、实际 HDR 状态。

---

## 7. Dart 集成设计

### 7.1 门控

```text
启用原生 UI 的条件：
- 引擎 == mpv
- 实际输出路径 == surface
- 平台 == Android 或 HarmonyOS
- 设置中未关闭「原生播放器」
```

不满足则保持 Flutter UI / Texture。

### 7.2 `MpvPlayerAdapter`

- 新增字段：
  - `nativeUiEnabled`
  - `nativeSurfaceAttached`
  - `nativeSurfaceSize`
- `prepare()`：
  - 决定 `nativeSurface`；
  - 创建会话时传 `nativeUi`；
  - 会话创建成功且 `player.usesNativeSurface == true` 时启用原生 UI；
  - 若请求 Surface 但返回 Texture，记录并回退，不打开原生 UI。
- `_applyPolledState()`：
  - 更新诊断字段；
  - 生成 `NativePlayerState`；
  - 调 `NativePlayerController.update()`。
- 命令处理：
  - `togglePlay` / `seek` / `volume` / `speed` / 轨道 / 选集 / 版本等；
  - 复用现有 adapter 方法；
  - 执行后立即推送状态。

### 7.3 `PlayerScreen`

- `_usesMpvNativeSurface` 为 true 且原生 UI 启用时：
  - 不挂 `HimiMpvSurfaceView` / `HimiMpvAndroidSurfaceView`；
  - 视频区域显示透明占位；
  - Flutter 控件层隐藏或完全透传；
  - 打开原生宿主。
- 退出、切内核、切 Texture、页面销毁时关闭原生宿主。
- 房间/弹幕/截图等回调通过控制器转发。
- 保留现有 TV 按键逻辑作为 Texture 模式路径。

### 7.4 状态映射

- 现有 `MpvPollResult` + adapter 字段 → `NativePlayerState`。
- 现有 `track-list` JSON → `List<NativeTrack>`。
- 现有设置 Provider → 弹幕、字幕、显示、内核等。
- 房间状态 → `NativeRoomMember/Chat`。

---

## 8. 分阶段执行

### Phase 0：共享协议与门控

- [x] 新增 `NativePlayerState` / `NativePlayerCommand` / `NativePlayerController`。
- [x] `MpvSession` 工厂增加 `nativeUi`。
- [x] 门控逻辑与日志。
- [x] 单元测试：序列化、门控、命令路由（45 项）。
- [x] 验收：Texture 模式无变化；Surface 模式不打开原生 UI（阶段 0 仅门控）。

### Phase 1：双端最小原生壳（一起做）

**鸿蒙**

- [x] 插件实现 `AbilityAware`。
- [x] 创建/销毁全屏子窗口。
- [x] 新增 `NativePlayer` 页面与 `main_pages.json`。
- [x] XComponent + surface 绑定。
- [x] 最小控件：播放/暂停、进度、时间、返回、诊断行。
- [x] ArkTS 编译通过（hvigor `CompileArkTS`，随 HAP 构建验证）。
- [x] `himi_mpv/native_ui` 状态与命令。

**Android**

- [x] 全屏 Dialog + SurfaceView 最小壳。
  > 实现说明：用**经典 View**（`FrameLayout` + `SeekBar` + `TextView`）而非
  > Compose。原因：Compose 需新增 compose-bom / compiler 插件，本机与 CI
  > 都缺少可验证的构建回路；经典 View 零新增依赖、与现有 AGP/Kotlin 配置
  > 兼容，且能用 `android.jar` 在本机编译校验。Dart 仍是唯一权威状态源，
  > 后续换实现不影响协议。
  > 代码：`android/app/src/main/kotlin/com/himi/syncwatch/nativeplayer/`
  > （`AndroidNativePlayerState` / `NativePlayerScreenView` /
  > `AndroidNativePlayerHost` / `AndroidNativePlayerChannel`）。
- [x] `himi_native_player` 通道。
- [x] Surface handle 顺序与重建。
  > `HimiMpvAndroidSession` 记住地址与播放点，`surfaceDestroyed` 后清空
  > player，新 surface 到达时用同一地址 + 当前位置重建并保持暂停态。
- [x] 最小控件：播放/暂停、进度、时间、返回、诊断行。
- [x] 状态层纯 JVM 单测（`android/app/src/test`，11 项，本机 kotlinc 实测）。

**验收**

- [ ] 鸿蒙 SDR/HDR 均有画面，`surfaceAttached=true`、`vo-configured=yes`。
- [ ] Android SDR/HDR 均有画面，无黑屏。
- [ ] 播放/暂停/seek/返回可用。
- [ ] Texture 模式回归正常。
- [ ] 输出 signed HAP + signed APK。

**已完成的本地验证（无真机/无 Android SDK 环境下能做的部分）**

- [x] 鸿蒙 ArkTS 编译通过（hvigor `CompileArkTS`），signed HAP 构建并
  `hap-sign-tool verify-app` 通过。
- [x] Android Kotlin 全量编译通过（`android.jar` API 36 + Flutter 桩）。
- [x] Android 原生播放器状态层 11 项 JVM 单测通过。

### Phase 2.5：控制层重画（照 Flutter 观感）+ 第二批面板

本轮目标：把原生控制层从「文本按钮壳」重画为与 Flutter 播放页一致的
手机横屏 / TV 两套排布，并补齐第二批面板。

**单一来源机制（防止三端漂移）**

| 资产 | 单一来源 | 校验测试 |
|---|---|---|
| 图标码点（44 个） | `tool/native_icons.json` | `test/native_player_icons_test.dart` |
| 视觉常量 | `lib/services/player/native/native_player_theme.dart` | `test/native_player_theme_test.dart` |
| 控制层状态字段 | `lib/services/player/native/native_player_state.dart` | `test/services/native_player_state_test.dart` + `AndroidNativePlayerStateTest.kt` |

一致性测试做三层比对：Dart 常量 ↔ `Icons.xxx.codePoint`（保证与 Flutter
同款）↔ Kotlin `NPTheme` / ArkTS 源码字面量（保证原生真用同一套数值）。

**鸿蒙字体打包陷阱（踩过一次，务必按此放置）**

图标字体 `MaterialIcons-Regular.otf`（1.6MB）必须放在
`ohos/entry/src/main/resources/rawfile/`，两处原因缺一不可：

1. `$rawfile('MaterialIcons-Regular.otf')` 只解析到 **entry 模块**的
   rawfile；插件 HAR 的 `resources/` 不会合并进应用包；
2. `scripts/ohos_pack.sh` 重建 HAP 时按**白名单**拷贝 rawfile 项，目前只拷
   `flutter_assets` / `buildinfo.json5` / `MaterialIcons-Regular.otf`。
   新增 rawfile 资源时若忘了同步加白名单，资源不会进包。

曾经的 bug：字体放在插件 HAR 的 rawfile → 既不合并、又没进白名单 →
HAP 里根本没有字体 → `EntryAbility` 注册失败 → 原生控制层所有图标渲染成
空框。`test/native_player_icons_test.dart` 已加两条断言锁死（字体位于
entry rawfile、打包脚本含字体拷贝），改路径或删白名单会直接测试失败。

Android 侧字体位于 `android/app/src/main/assets/fonts/`，由
`NativePlayerIcons.typeface()` 用 `Typeface.createFromAsset` 加载。

**协议扩展（Phase 2.5）**

- `NativePlayerState` 新增 18 字段：`logoUrl` / `networkSpeedText` /
  `clockFormat` / `glassUi` / `engineLabel` / `engineOptions` / `videoFit` /
  `decodeMode` / `subtitleScale` / `subtitleMarginY` /
  `subtitleDelayEnabled` / `subtitleStyleDisabled` / `segmentEnabled` /
  `showDebug` / `isRoom` / `canScreenshot` / `audioStreamCount` /
  `subtitleStreamCount`。
- 新命令：`toggleLock` / `cycleVideoFit` / `toggleOrientation` /
  `clearSegmentMark`；`switchEngine` 接入路由（内核热切换）。
- `NativePlayerUiExtras` 承载低频快照，`PlayerScreen._syncNativePanelData`
  在锁定、网速采样、设置变更、字幕样式、画面比例、弹幕开关、片头片尾、
  内核切换等时机整体重推。

**视觉规格（已从 Flutter 源码 + 截图确认）**

- 手机顶栏：返回 / 标题 16 w600 / 网速 12 white70 / 倍速（speed20 +
  `1.0x`）/ 内核胶囊 / 字幕样式胶囊（tune18）/ 解码胶囊（memory18）/
  画面比例 22 / 转屏 22。
- 手机底栏：Logo 240×44；时间 12 white70（56/78 格）；滑杆 track6 /
  thumb8 / `#6366F1`；锁钮 22；播放组精确居中（28/36/28）；右侧图标 24、
  间距 20（弹幕 / 版本 HQ+n / 字幕+n / 音轨+n / 选集+n），角标 9px
  `#6366F1` 圆底。
- TV 顶栏：返回 / 标题 / 网速 / 内核胶囊 / 时钟（右 12、100×48、13
  white70）。
- TV 底栏：Logo；进度条焦点环 3px `#C1C2FE` + blur14 / spread1.5；播放组
  置左；右侧增加显示调节与倍速，隐藏锁、转屏、画面比例、解码入口。
- 右侧浮层：宽 `clamp(0.42×屏宽, 260, 320)`、`right:12`、
  `top = safeTop+48`、`bottom = 116+safeBottom`、圆角 16、着色
  `0x1F1A1D23`、rim `0x4DFFFFFF`；选中 `#6366F1` + 加粗 + 对勾占 18px 槽；
  标题 15 加粗、选项行 14、padding h16 v12。
- 显示调节：字幕 3 行（大小 0.5–3.0/0.05、位置 0–200/2、延迟
  -5000–5000/100）+ 弹幕 3 行（速度 0.5–2.0/0.05、大小 0.5–2.0/0.05、
  透明度 0.1–1.0/0.05）；行 = 标签 44 / 滑杆 / 数值 48、padding h16 v10；
  段标题 11 white38。
- 解码模式：180 宽、`#1E1E2E`、圆角 8；标题 13 加粗 + 当前值 12
  `#A5B4FC`；3 行单选。
- 片头片尾：居中 360 玻璃卡圆角 18，标题 16 w600 + 当前位置 12 white54，
  两行（icon22、标题14、提示11、chevron18）；已有标记走**原生**二次确认
  （更新 / 清除 / 取消）——Flutter `showDialog` 在原生双窗之上不可见。

**Android 特殊性**：控件层与视频层是两个独立窗口，无法跨窗口真模糊，
用 tint + rim + 圆角近似；鸿蒙用 `backgroundBlurStyle` 真模糊。

### Phase 2：鸿蒙完整原生控件

- [x] 顶部/底部控制条（手机横屏 / TV 两套排布，图标走 MaterialIcons 字体）。
- [x] 倍速/锁定/自动隐藏（音量经命令回传 Flutter 处理）。
- [x] 音轨/字幕（外挂字幕走 Flutter `addSubtitle`）。
- [x] 字幕样式/延迟（「显示调节」面板：字幕 3 滑杆）。
- [x] 选集/版本。
- [x] 内核/解码/显示调节。
- [ ] 播放页设置（房间/调试面板等 Phase 5 字段）。
- [ ] 截图。
- [x] 片头片尾标记（居中玻璃卡 + 原生二次确认）。
- [ ] 手机手势（单独一轮）。
- [ ] 验收：手机触控全功能可用（需真机）。

### Phase 2.6：与 Flutter 观感逐项对齐（1.5.5+562）

> 起因：用户三张截图 + 要求「整体排查，交付效果与 Flutter 播放器一致、
> 双端一致」。逐项对照 Flutter 播放页修正。

**截图暴露的三个缺陷**

- [x] A1 角标：改正圆（`BadgeCircleDrawable`，边长按实测文本宽 + 4dp）
      + 整条父链 `clipChildren=false`（旧实现 19×14 椭圆且右半被切）。
- [x] A2 玻璃面板：`drawRefractedSample` 改为面板屏幕矩形 → 位图源矩形
      映射（旧实现整帧铺满 → 面板显示「缩小版全视频」）。
- [x] A3 竖屏画布：surface 事件带 width/height → Dart 设
      `android-surface-size`（旧实现从不设 → mpv 恒按初始尺寸合成被拉伸）。
- [x] A3 竖屏控件：新增 `ScaleDownBox`（测量级等价 `FittedBox(scaleDown)`）
      替换只收窄间距的 `applyGroupGap`；顶栏标题保底宽 56dp。
- [x] 缩放态触摸热区补偿到 ≥44dp（只扩热区不改视觉）。

**与 Flutter 的视觉/语义偏差**

- [x] B1 TV 时钟：安卓 `clockWrap` 从未挂到顶栏（死代码）→ 已挂载；
      鸿蒙改为仅 TV 显示（旧实现非房间模式恒显示）。
- [x] B2 时钟格式：双端支持 off/12h/24h（鸿蒙旧实现写死 24h）。
- [x] B3 房间「资源面板」按钮：新增 `toggleResourcePanel` 命令
      （旧实现发 `requestBack` → 点一下直接退出播放页）。
- [x] B4 底栏渐变 alpha 0xCC→0xD9（Flutter 0.85）。
- [x] B5 顶/底栏安全区：安卓读 `WindowInsets`/`DisplayCutout`，鸿蒙读
      `getWindowAvoidArea`，喂给控件层避让刘海与手势条。
- [x] B6 鸿蒙自动隐藏 4000ms→5000ms（Flutter 5s）。
- [x] B7 进度条未播段 white@0.16（0x29）统一双端。
- [x] B8 缓冲圈颜色 WHITE_70→accent；鸿蒙补上缓冲圈所需状态字段。
- [x] B9 移除安卓 HDR 徽标（Flutter 控制层无此元素）。
- [x] B10 解码面板：改 180dp 独立 popover（对齐 Flutter `DecodeModePanel`
      的位置/宽度/radio 行样式），删掉死代码 `decodePopoverOpen` 分支；
      档位标签「自动」→「智能」（对齐 Flutter 播放页）。
- [x] B11 面板几何叠加安全区（`safeTop+48` / `116+safeBottom`）。
- [x] B12 显示调节滑杆补 track6/thumb16 玻璃观（鸿蒙旧用系统默认滑杆）。
- [x] B13 鸿蒙长按进度条 → 片头片尾卡加 `tvMode && segmentEnabled` 条件
      （旧实现无条件绑定，手机长按会误弹）。
- [x] B14 鸿蒙锁定态底栏：对齐 Flutter `_buildLockOnlyControls`
      （补渐变底 + 锁钮在时间数显列内居中）。
- [x] B15 顶/底栏内边距统一走 `BAR_PAD_*` 常量。

**跨语言一致性**

- [x] Dart `NativePlayerTheme` 补 `white12`/`accent30`/`barGradientSolid`/
      `barBottomSolid`/`barPad*`/`titleMinWidth`（唯一真相源）。
- [x] 新增 `test/native_player_layout_test.dart`（布局语义 + 显隐谓词 +
      面板几何 + 双端源码静态断言）。
- [x] 扩展 `test/native_player_theme_test.dart`（新增常量三端比对）。

### Phase 2.7：真机回归修复（1.5.8+588）

> 起因：鸿蒙「正常播放还一直转圈」、安卓双击手势图标反了、跳过片头/片尾
> 时机与残留、角标三端不一致、安卓选集封面加载慢、解码面板单选圈错图标。

- [x] 鸿蒙 `pollState` 补 `width`/`height`/`estimated-vf-fps`/
      `frame-drop-count`；适配器 `hasVideoFrame` 作为「首帧已出」第二判据
      （`video-params` 是 NODE 属性、`getPropertyString` 常返空）。
- [x] 缓冲位：`positionMs > 0` 也算在出帧（鸿蒙 `demuxer-cache-time` 常读不到）。
- [x] 安卓双击手势图标方向对齐 Flutter `playPauseHintIcon`。
- [x] 跳过提示：`shouldKeepSkipPrompt` 每 tick 校验（离开片段立刻收起）+
      首帧就绪门禁（`MpvPlayerAdapter.firstFrameReady`）。
- [x] 角标三端统一分档：1~2 位 15dp / 3 位 19dp / 4 位起 24dp
      （`NativePlayerTheme.badgeSizeFor`）。
- [x] 安卓选集封面：4 线程优先级队列 + 磁盘 LRU（64MB）+ 目标宽二次采样 +
      关面板取消队列（`NativeLogoLoader` 重做）。
- [x] 解码面板单选圈：`ICON_RADIO_BUTTON_CHECKED/UNCHECKED = 0xE503/0xE504`
      （旧 0xE838/0xE836 实为 `cancel_sharp`）；图标→文字 8dp；每行含末行
      0.5dp 分隔线；鸿蒙改用图标字体（不再 `●/○`）。
- [x] 手动片头/片尾范围约束（全平台全播放器）：片头结束点 ≤ 10%、
      片尾开始点 ≥ 70%（`lib/utils/segment_mark_rules.dart` 权威校验 +
      安卓/鸿蒙手势与二次确认前置校验 + 设置页说明）。

### Phase 2.8：弹幕重写 + 竖屏标题 + 角标圆底 + 鸿蒙转圈根因（1.5.9+589）

> 起因：安卓 MPV 弹幕与鸿蒙此前遇到的是同一批问题（跳行/中途消失/速度
> 不对）；手机竖屏顶栏标题把尾簇挤出屏；安卓角标只有白字没有靛蓝圆底；
> 鸿蒙正常播放仍显示加载器。

- [x] 安卓 `DanmakuLayerView` 重写：`laneOf` 行号绑定生命周期（禁全量重
      分配）、`flying` 飞行缓存、`currentPositionMs × speed` 倍速外推、
      底部 `(lane+1)`、顶/底冲突表（禁轮转）、行容量扣边距、固定弹幕首尾
      10% 淡入淡出、`measureCache` 文本宽缓存、`onSizeChanged` 重排、
      无活跃弹幕不重绘、w500 + 黑 54% blur3 描影（禁粗描边）。
- [x] 弹幕屏蔽链进原生（三端共用）：`NativePlayerUiExtras` 新增
      `danmakuBlockTop/Bottom/Words`，`_buildDanmakuWindow` 按
      `DanmakuTimeline._filter` 同序过滤 + `timeMs` 升序。
- [x] 鸿蒙弹幕行容量变化也清 `laneOf`（转屏后不越界）。
- [x] 手机竖屏不显示顶栏标题（`PlayerScreen.showTopBarTitle`）；安卓/鸿蒙
      原生早已按 `portrait` 隐藏。
- [x] 安卓角标改系统 `GradientDrawable(OVAL)` + `NPTheme.BADGE_BG`：自绘
      Drawable 的 `draw()` 依赖 `bounds`，`setBackground` 与首次
      `onSizeChanged` 时序不保证 → bounds 恒空 → 圆底完全不画（真机「只有
      白色数字」）。Flutter 角标同时改固定 `width==height`（只给
      `constraints` 下限会被两位数撑成椭圆）。
- [x] 鸿蒙转圈根因：`build()` 里 `this.state().showLoading` 是宿主普通字段
      （不在 ArkUI 观察链上），该 if 节点也不在 epoch 重建块里 → 条件只求值
      一次，起播前的 `true` 永久保留。改为 `@State showLoading` 镜像 +
      build 直读。
- [x] Dart 转圈兜底：`hasVideoFrame` 增 `estimated-vf-fps > 0` 第三判据；
      新增 3s 看门狗（在播且位置已推进即强制收起，不依赖任何视频属性）。

### Phase 2.9：弹幕行分配重建 + 角标 + 四端二维码 + 原生房间资源面板（1.5.10+590）

> 起因：安卓弹幕「只显示最顶一行、一条条冒出来」；角标被裁 + 空/0 显示
> 空白圆点；保存二维码全平台报错；安卓房间模式一播放就全屏、资源面板展
> 不开。

- [x] 弹幕行分配：`assignLanes` 每帧按「当前在场且已分配」的条目重建三组
      冲突表（`fill(0)` + 按 `laneOf` 回填 `max(occupancy)`），再给新条目
      分配。旧实现把 `avail[]` 当跨帧持久状态，离场条目占用不释放 → 新条目
      找不到空行 → `lane=-1` 全部丢弃（只显示最顶一行）。安卓 + 鸿蒙同修。
- [x] 角标空/0：`badgeButton` 创建时 `visibility = GONE`（吸收
      `badgeLastText` 短路歧义——HashMap 缺键取 null 与值为 null 无法区分，
      导致 `visibility` 从未设成 GONE → 空白蓝圆点）；新增
      `badgeText(count)` 统一入口；`applyState` 加
      `toIntOrNull()?.takeIf { it > 0 }` 兜底。
- [x] 角标裁剪：`badgeLayoutParams` 的 `marginEnd` 从 `-dp(2)` 改 0，角标
      完整落在 32dp 命中框内，不再依赖父级 `clipChildren`（旧实现只关了根 /
      topBar / bottomBar，中间层 `buttonRow`、`trailingGroup` 仍会裁）。
- [x] 二维码保存/分享四端统一（`QrExportService`）：Android 走 MediaStore
      （API 29+，`RELATIVE_PATH=DCIM/Himi` + `IS_PENDING`）/ 直写（≤28）；
      iOS 走 `PHPhotoLibrary`；鸿蒙走 `photoAccessHelper.createAsset`；
      Windows 走 FilePicker / 剪贴板。删除两处
      `/storage/emulated/0/DCIM` 直写与「鸿蒙暂不支持」拦截。
- [x] 二维码截图可靠性：`RoomShareDialog` 自持 `qrKey` 并暴露
      `_captureBytes()`，调用方不再依赖跨层传入的 key 时序；加 2s 超时
      兜底（`RepaintBoundary.toImage` 极端情况可能永不返回）。
- [x] 原生房间资源面板（安卓 + 鸿蒙，完整移植）：`NativePlayerUiExtras`
      下发 `roomCode`/`isHost`/`onlineUserCount`/`audienceName`/
      `resourceGroups`/`broadcasts`/`resourcePanelOpen`；新增命令
      `toggleResourceGroup`/`toggleResourceSeason`/`removeResourceEpisode`/
      `openResourceSearch`；`ToggleResourcePanel` 从「只打日志」改为真正
      切换 `_showPanel`。
- [x] 面板展开时视频区收窄：安卓收窄 surface 窗宽（`onVideoInsetRight`）；
      鸿蒙 `XComponent` 宽度 `calc(100% - 320vp)`。否则视频被面板盖住。

### Phase 2.10：手势方向修正 + 房间面板推送（1.5.11+591）

> 起因：安卓 MPV 手势音量/亮度方向反了（上滑减、下滑加）；向上滑时进度条
> 会变；房间模式资源面板全空、播报 (0)、在线人数 0。

- [x] 手势方向：安卓 `onScroll` 的 `distanceY` **正值 = 手指上滑**，旧实现
      写成 `-distanceY`（误以为需与 Flutter 的「正值=下滑」对齐）→ 方向完全
      反了。改为直接相加（上滑增大）。对照 Flutter
      `_brightness - delta/600`（primaryDelta 上滑为负 → 减去后增大）。
- [x] 手势方向锁：旧实现每帧用 `|dx| > |dy|` 重判方向，斜向拖动会在横/纵
      之间来回切换 → 上滑误触发 seek。新增 `dragAxis` 一次性定轴
      （0 未定 / 1 横向 / 2 纵向），`ACTION_DOWN` 复位，`onFling` 与
      `ACTION_UP` 提交都加 `AXIS_HORIZONTAL` 守卫。安卓 + 鸿蒙同修。
- [x] 在线人数：RTM presence 未同步时返回 0 会覆盖初始值 1。新增纯函数
      `PlayerScreen.resolveOnlineCount`（`rtmCount > 0` 采用权威值，否则保留
      当前值且至少 1）。
- [x] 房间面板推送时机（真机「资源面板全空、播报 0」根因）：
      `_addBroadcastMessage` / `_refreshOnlineCount` / `_applyRoomResources`
      都补 `_syncNativePanelData()`。此前播报只更新 `_broadcastVersion`
      （Flutter 内部通知），原生永远收不到。
- [x] `ToggleRoomSync` 命令接线（此前解析后无 case 分支，静默丢弃）。
- [x] 安卓资源面板头部标题补 `ellipsize`，与 Flutter
      `Expanded(资源) | 搜索 | 人数 | 角色` 布局一致。

### Phase 2.11：房间资源面板逐项复刻 Flutter（1.5.12+592）

> 起因：真机房间模式面板全空（「资源」下面一片空白、播报 (0)），且与 Flutter
> `_buildResourcePanel` 差距大。

- [x] **根因：签名初值碰撞**。`roomPanelSig` / `roomBroadcastSig` 初值为 `""`，
  与「零分组/零播报」产生的签名 `""` 相等 → `buildRoomPanelList` 与播报重建
  **从未执行** → 连「暂无资源」「暂无消息」空态都不渲染，列表区纯空白。
  改用哨兵 `ROOM_SIG_UNBUILT`（`"\u0000unbuilt"`）。
- [x] 头部逐项对齐：搜索显隐改 `isHost && !paused`（旧只看 `isHost` 只调
  alpha）；人数胶囊改 `people` 图标字体 12 + 数字 11（旧用 `👥` emoji）；
  胶囊底 white12 圆角 8 padding h6 v2；角色徽章房主 accent / 观众红。
- [x] 分组计数 white54 12sp（旧 WHITE_70 11sp）。
- [x] 季标题：左 24 / 右 12 / 上下 6、white54 16 图标、`第N季` white70 12
  w500、`(N集)` white38 11；且**只在剧集组显示**（旧按 `seasons.size > 1`）。
- [x] 电影组直接列 `seasons.first.episodes`（旧套季循环）。
- [x] 集行：当前集加**左 3dp accent 竖条**（旧只有底色）；缩略图圆角 4 +
  无图时灰底 `movie` 图标；播放/暂停图标随状态；删除 `close` 18 white24。
- [x] 播报板：标题加 `campaign` 图标 12；新消息自动 `fullScroll` 到底；
  空态居中。
- [x] 列表 `padding vertical 4`（对齐 Flutter `ListView`）。
- [x] 鸿蒙 `RoomPanel` 同款复刻：补季行/集行/删除/播放图标/当前集左边框/
  电影组直接展开/人数胶囊图标/播报标题图标/空态居中。

### Phase 2.12：原生播放器与资源面板真双窗口分栏（1.5.13+593）

> 起因：真机房间模式「播放器全屏、资源面板盖在播放器上」，与 Flutter
> `Row(Expanded(video), SizedBox(320))` 的分屏差距大。

- [x] **根因：surface 窗宽度从未真正生效**。`applyVideoInsetRight` 只改
  `window.attributes.width`，而 `applyFullscreen()` 已
  `setLayout(MATCH_PARENT, MATCH_PARENT)`——后者覆盖前者，实际仍全屏。
  改为 **每次都调 `window.setLayout(targetW, MATCH_PARENT)`**（写 attributes
  并立即 apply），并去掉 `if (lp.width == targetW) return` 短路（`show()`
  后可能被重置，必须重申）。
- [x] 控件层同步分栏（`applyVideoSplit`）：左区（`屏宽 - inset`）承载
  手势层/弹幕/顶栏/底栏/面板遮罩/解码 popover/片头片尾卡；右区资源面板改
  「贴左区右缘」（`leftMargin = videoW`）而非 `Gravity.END` 贴屏幕右缘。
- [x] 转屏/尺寸变化后按新屏宽重算分栏（`onSizeChanged` 里重置并重应用）。
- [x] 鸿蒙 `XComponent` 宽度修正：`layoutWeight(1)` 与 `width('100%')` 同时
  设置时 **width 优先**、layoutWeight 失效 → 视频不收窄。改为二选一
  （展开 `width('auto') + layoutWeight(1)`，收起 `width('100%')`）。

### Phase 2.13：资源面板保留非空值 + 竖屏上下结构 + fit 重同步（1.5.14+594）

> 起因：真机「一播放资源面板就空」；「全屏控件失效」；「手动竖屏应该是
> 上下结构」。

- [x] **资源面板一播放就空**：观众端起播路径
  `_playFromUrl` → `_loadEpisodeStream` 会先重置 `_episodes` 再重建，中间
  存在「重置后、重建前」窗口——此时 `_resourceGroups` 为空，推送下去原生
  收到空列表；原生签名已记为「空」，之后要等签名再变一次才重建 → 面板
  长时间空白。Dart 侧新增 `_lastNonEmptyResourceGroups` 保留上次非空值，
  `_nativeResourceGroups()` 空时返回缓存；`clearNativeResourceCache()` 供
  换片/退出房间时明确清空。
- [x] **竖屏上下结构**：安卓 `applyVideoSplit` 增加 `portrait` 分支——视频区
  高 = `屏高 - 280dp`、面板贴下缘全宽；宿主 `applyVideoInsetRight` 按方向
  收窄高/宽（竖屏收窄高度）。新增 `NPTheme.ROOM_PANEL_HEIGHT = 280`
  （对齐 Flutter `SizedBox(height: 280)`）。
- [x] **鸿蒙竖屏**：`build()` 用 `if/else` 双分支（横屏 `Row`、竖屏
  `Column`），视频层+手势层抽成 `VideoStack` @Builder 共用；
  `RoomPanelSlot` 按 `portrait` 切 320vp / 280vp。
  不用 `Flex({direction})`：ArkTS 对三元表达式推断方向枚举报
  `arkts-no-any-unknown`（构建实测）。
- [x] **全屏控件（fit）失效**：`applyVideoFit` 只写 mpv 属性，但 letterbox
  依赖 surface **当前尺寸**；分栏 `setLayout` 异步生效 → 属性已改、尺寸
  还没到，画面按旧尺寸裁切。新增
  `MpvPlayerAdapter.refreshSurfaceAfterFit()`，`_cycleVideoFit` 调用它补
  一次 surface 重同步。

### Phase 2.14：修复房间面板数据链路（1.5.15+595）

> 起因：真机「资源面板还是空」「显示/隐藏资源面板控件点击没反应」「横屏
> 弹出面板被资源面板遮挡」「竖屏底栏控件消失」。

- [x] **数据链路断裂（前三轮一直没修好的真正原因）**：
  `onlineUserCount` / `audienceName` / `resourceGroups` / `broadcasts` /
  `resourcePanelOpen` 此前**只存在于 `NativePlayerUiExtras`**，从未进入
  `NativePlayerState`——构造时漏传、`toJson` 未序列化、`fromJson` 未解析。
  原生 `optJSONArray("resourceGroups")` 永远 null、
  `optBoolean("resourcePanelOpen", true)` 永远默认 true → 面板永远空白、
  开关点了也没变化。
  修法：五层全补（`NativePlayerState` 构造参数 + 字段 + `toJson` +
  `fromJson` + `copyWith` + `==`/`hashCode`，以及
  `MpvPlayerAdapter._buildNativePlayerState()` 传值）。
- [x] **横屏弹出面板被遮挡**：`panelWidthDp()` 按全屏宽算 0.42，分栏后
  父级只有 `videoW` → 面板过宽、右缘被裁。改为按
  `w - lastVideoSplitInsetPx`（视频区宽）计算。
- [x] **竖屏底栏消失**：旧实现 `height = WRAP_CONTENT` +
  `topMargin = videoH - BAR_PAD_TOP - (TRANSPORT_PLAY+8)`——底栏真实高度
  ≈100dp，topMargin 只减 44dp → 底部超出 `videoH` 被裁。改为
  `height = videoH` + `gravity = BOTTOM`，不依赖高度估算。

### Phase 2.15：底栏定位 / 当前集边框 / 搜索条件 / 弹出面板宽度（1.5.16+596）

> 起因：真机「进度条和底栏跑到屏幕顶部」「资源列表当前集前面多一条竖条」
> 「搜索控件应只在暂停时显示」「控件弹出面板没显示」。

- [x] **底栏跑到顶部**：595 把 `bottomBar.height` 设成 `MATCH_PARENT`
  （横屏分支）——底栏内部是 `LinearLayout.VERTICAL`，撑满高度后内容从
  **顶部**开始排，进度条行与控件行跑到屏幕最上方、与顶栏重叠。
  修法：底栏**不改 height**（`WRAP_CONTENT` + `Gravity.BOTTOM` 天然贴底），
  只改 `width` 与 `gravity`，横竖屏一致。
- [x] **当前集竖条**：旧实现用独立 `View` 占 `dp(3)` 布局宽——视觉上
  「多一条竖条」且把右侧内容整体右推。Flutter 用
  `Border(left: BorderSide(accent, 3))` 画在容器内边缘、不占宽。
  修法：安卓改 `foreground = leftAccentDivider()` 自绘（只涂左侧 3dp）；
  鸿蒙改行容器 `.border({ width: { left: 3 }, color: SEL_COLOR })`。
- [x] **搜索控件条件（595 写反了）**：595 写成 `isHost && !paused`
  （播放中显示），而 Flutter 是
  `_roomData != null && _isHost && _player.state != AdapterPlaybackState.playing`
  ——播放中**不**显示。原生侧 `paused == (state == paused || stopped)`，
  等价条件为 `isHost && paused`。真机截图回归：房主播放中仍显示放大镜。
- [x] **弹出面板没显示**：595 在 `applyVideoSplit` 里把
  `panelContainer.width` 改成 `videoW`（整个视频区宽），与
  `renderOverlays()` 的 `lp(panelWidthDp(), MATCH_PARENT)` 冲突 → 面板
  撑满视频区，看起来像「没显示」。修法：`applyVideoSplit` 不动面板宽度
  （由 `panelWidthDp()` 统一决定，它已按 `videoW` 计算），只限制遮罩范围。

### Phase 2.16：弹出面板分栏定位 / 竖屏底栏 / 搜索后重开 / 锁定态底栏（1.5.17+597）

> 起因：真机「弹出面板不显示在视频区内、只让视频区变黑」「竖屏后进度条
> 和底栏没有」「搜索后添加资源、播回来当前暂停的视频黑屏」「锁定态去
> 资源栏切资源后锁控件消失」。

- [x] **弹出面板只让视频区变黑（面板不见）**：`panelContainer` 用
  `Gravity.END + marginEnd`，父级是**根 FrameLayout（全屏宽）**；分栏后
  面板贴在「全屏右缘」——正好落在资源面板下方被完全盖住，而遮罩（黑
  45%）盖住视频区 → 只看到「视频区变黑」。
  修法：改 `Gravity.START + leftMargin = videoAreaWidth() - 面板宽 - 12dp`，
  贴**视频区**右缘；高度也限制在视频区内（`videoAreaHeight() - 上下避让`）。
  `applyVideoSplit` 同步 `leftMargin`（不动 width，避免与 `renderOverlays`
  冲突）。解码 popover（180dp）同理。
- [x] **片头片尾卡相对全屏居中**：`Gravity.CENTER` 是相对根容器，
  竖屏分栏后卡片落到资源面板区；且 width 被撑成 videoW。
  修法：抽 `positionVideoCenteredCard()`——`START|TOP` + 精确 leftMargin，
  垂直方向 `post{}` 读实测高度修正。
- [x] **竖屏进度条/底栏没有**：`bottomBar` 的 LayoutParams 挂在根
  FrameLayout（全屏高），`Gravity.BOTTOM` 贴**全屏底缘**——竖屏分栏后
  资源面板占底部 280dp，底栏整个落在面板下方被盖住。
  修法：竖屏**分栏时**改 `Gravity.TOP + topMargin = videoH - 底栏高`；
  高度未知，先按 `BOTTOM_BAR_ESTIMATED_HEIGHT = 100dp` 估值，再在
  `post{}` 里用实测 `bottomBar.height` 修正（零误差）。未分栏仍走
  `Gravity.BOTTOM`（videoH == 屏高，不必偏移）。鸿蒙用
  `.translate({ y: -ROOM_PANEL_HEIGHT })` 同理。
- [x] **搜索后黑屏**：`_openRoomResourceSearchFromNative()` 里
  `closeNativeUi()` 关掉宿主，回来后只调 `_syncNativePanelData()`，
  **没有任何路径重开原生 UI**（`_openNativeUiIfNeeded()` 只在 `prepare()`
  里调用）→ 原生窗口没了、Flutter 视频层又因 `nativeUiActive` 曾是 true
  而未挂载 → 纯黑。
  修法：`MpvPlayerAdapter.reopenNativeUi()`（清残留控制器 → 走已验证的
  `nativeUiActive=true → open → refreshSurface()` 路径），并在搜索返回后
  `await` 调用。重开前多等 250ms 让 Flutter 平台视图先卸载，避免两个
  SurfaceView 并存抢绑定（v1.5.4 安卓黑屏根因）。
- [x] **锁定态切资源后锁控件消失**：`applyState()` 锁定分支只设
  `leadingGroup.visibility = VISIBLE`，**没设 `bottomBar` 自身**——它由
  `setControlsVisible()` 控制；切资源会走 `closePanel()` →
  `renderOverlays()`，自动隐藏计时器（5s）也可能已把 `controlsVisible`
  置 false，之后无路径显回底栏。
  修法：锁定分支强制 `bottomBar.visibility = VISIBLE`；
  `setControlsVisible()` / `scheduleAutoHide()` / `tick()` 在锁定态
  直接跳过隐藏（锁定态本就该常显，对齐 Flutter `_buildLockOnlyControls`）。

### Phase 2.17：资源行播放图标就地刷新 + 鸿蒙 597 回归回滚（1.5.18+598）

> 起因：真机「资源列表里每个资源前面的播放/暂停图标和实际状态不匹配，
> 暂停了图标也一样该变成暂停」；以及「鸿蒙现在播放控件全消失了」。

- [x] **鸿蒙控件全消失（597 引入的回归）**：597 在**已有**
  `position({y:'100%'}) + markAnchor({x:'0%', y:'100%'})` 的节点上又加
  `.translate({ y: -280 })`。`position` 百分比基准是父容器高度、
  `markAnchor` 再按百分比偏移，本已依赖「Stack 高度已确定」；再叠一个
  绘制层平移 → **布局与绘制两套坐标系打架**，底栏被推到屏幕外，顶栏/
  底栏全部消失（真机「一进入就消失」）。
  触发条件 `roomPanelVisible() && portrait` 只在房间模式 + 竖屏为真，
  非房间模式恒为 0，所以前几轮没暴露。
  修法：**整体回滚鸿蒙 597 改动**（两处 `.translate` + `bottomInset`
  传参与声明），恢复到 596 真机验证过的状态（`git diff 4207239` 为空）。
  **教训**：`.translate` 是全项目首次使用，且与项目明令禁用的
  `position/markAnchor` 百分比定位叠加——不能在没有真机验证的情况下
  「顺手同步三端」。鸿蒙竖屏底栏若仍需修，必须走**流式布局**（`Column`
  + `Blank` 占位），不碰任何百分比定位与平移属性。
- [x] **资源行播放/暂停图标与实际状态不匹配**：列表签名只含 `isPlaying`
  （是否当前集），**不含 `paused`**；而图标判定是
  `ep.isPlaying && !lastState.paused`。暂停/恢复时签名不变 →
  `buildRoomPanelList()` 不重跑 → 图标停留在建列表那一刻的值（播放中
  建的就永远是暂停圈）。
  修法：对齐 Flutter `ValueListenableBuilder` **逐行监听**——
  `roomPlayIcons` 登记 `图标视图 → 是否当前集`，
  `refreshRoomPlayIcons(state)` 就地改文字/颜色，`renderRoomPanel()` 每次
  调用（500ms 轮询推来的 `paused` 立刻生效）。**不把 `paused` 加进签名**：
  那会让每次暂停都整表重建（滚动位置归零、封面重新解码闪烁）。
  颜色语义与 Flutter 一致：只看 `isPlaying`（`isPlaying ? accent :
  white54`），与是否正在播无关。
  签名补 `isHost`——图标只有房主看得到，角色切换必须重建。

### Phase 2.18：鸿蒙 VideoStack 单 Stack 重构（1.5.19+599）

> 起因：真机「鸿蒙进播放页还是没控件」+「点屏幕完全没反应」+「每次进
> 都没有」（截图是**横屏**）。

- [x] **根因（594 引入的结构性 bug，与前两轮判断都不同）**：594 把视频区
  抽成 `@Builder VideoStack()` 时，**误把原本在根 Stack 上的手势层一起搬
  了进去** → 该 @Builder 有 **3 个平级子节点**
  （`XComponent` + 手势层 A + 手势层 B）。而它被放进 `Row()`：
  ```
  Row() { this.VideoStack(); this.RoomPanelSlot(); }
  ```
  @Builder 展开后 Row 里是 4 个节点、其中 3 个都设 `'100%'` →
  - `XComponent` 只占第一格 → **画面偏左/被裁**；
  - 手势层被挤出屏外 → 触摸点落不到它上面 → **点屏幕完全没反应**；
  - Row 尺寸异常 → 破坏根 Stack 后续控件层的定位基准 → **顶栏/底栏全消失**。
- [x] **为什么前两轮都没修好**：597 的 `.translate` 在**横屏**下恒为 `0`
  （`portrait=false`），回滚它必然无效；598 回滚后
  `git diff 4207239 -- plugins/himi_mpv_ohos/` 为 0 行、问题依旧，正是反证。
  根因是 594 的结构错误，一直没被触碰。
- [x] **修法**：`VideoStack()` 只保留**一个顶层节点**（`Stack`），视频与
  手势层在 Stack 内叠放、各占 `100%`；分栏用的
  `layoutWeight`/`width`/`height` 上移到这个 Stack 上。同时删除 590 遗留的
  重复手势层（`GestureGroup` 全文件从 2 处减到 1 处）。
  `XComponent` 的 `onAreaChange` **仍挂在它自己身上**（挂外层 Stack 会
  拿到外层尺寸 → 586 的画质/拉伸问题会复发），`vp2px` 换算一行未动。

### Phase 2.19：鸿蒙房间模式控件收窄 + 资源行图标刷新 + 起播进度条（1.5.20+600）

> 起因：真机「房间模式控件是全屏的，应该和安卓一样」「资源列表前面的
> 播放/暂停控件状态不变化」「每次起播还在加载进度条时进度条会跑到最
> 末端，正常播放了就回到了开头」。

- [x] **房间模式控件层是全屏**：599 已把 `VideoStack` 收窄，但控件层
  （顶栏/底栏）挂在根 Stack 上、宽高都是 `'100%'`（全屏）→ 横跨整屏、
  压在资源面板上。安卓有 `applyVideoSplit()` 专门收窄控件层，鸿蒙没有
  对应逻辑。
  修法：新增 `@State controlsW` / `@State controlsH`，控件层包一层 Column
  按它们收窄（0 时回落 `'100%'`）。语义对齐安卓：
  - **横屏**只收宽度：`controlsW = 屏宽 - ROOM_PANEL_WIDTH`（视频区底
    就是屏幕底）；
  - **竖屏**只收高度：`controlsH = 屏高 - ROOM_PANEL_HEIGHT`（视频区宽
    就是屏幕宽）；
  - **未分栏**两者归零。
  **关键**：`onAreaChange` 只在**屏幕尺寸变化**时触发，房间面板开关时
  屏幕尺寸不变 → 抽成 `updateControlsSplit()`，在 `onAreaChange` /
  `onStateChanged` / `tick` 三处都调用（否则收窄永远不生效）。
- [x] **控件层改流式布局（彻底移除百分比定位）**：底栏壳原本用
  `.position({y:'100%'}) + markAnchor({y:'100%'})` 贴根 Stack 底缘——
  分栏后那是「全屏底」而非「视频区底」（竖屏被资源面板盖住），且百分比
  定位与任何附加属性叠加都会跑位（597 的 `.translate` 就是这么把控件推
  到屏幕外的）。
  修法：控件层改 `Column + Blank` 流式布局——顶栏贴顶、`Blank()` 吃掉
  中间剩余、底栏自然落在容器（= 视频区）底缘。`LockOnlyBar` 同样处理
  （锁定分支 `Blank` 在前推到底）。**全文件不再有 `.position` /
  `.markAnchor` 实际调用**。
- [x] **资源行播放/暂停图标不随状态变化**（与安卓 598 同源 bug）：
  `RoomEpisodeRow` 读 `state().paused` 是宿主**普通字段**（不在 ArkUI
  观察链上），而 `RoomPanel` 又不在任何 `ForEach` 重建块里 → 暂停/恢复
  时面板节点不重建 → 图标停在建列表那一刻的值。
  修法：新增 `@State roomPlayEpoch`，`syncFromHost()` 里按
  `${paused}|${currentEpisodeIndex}` 签名比对、变化才自增（**不用 tick
  每 250ms 推进**——那会把列表滚动位置每 250ms 归零）；`RoomPanelSlot`
  外包 `ForEach([this.roomPlayEpoch])` 按 epoch 重建；图标判定改读
  `@State this.paused`。
- [x] **起播加载时进度条跑到最末端、正常播放后回到开头**：
  `positionNowMs()` 在 `durationMs` 未解析出来时（起播前几秒仍为 0）走
  **无上限外推**，而 `GlassSlider` 的 `max` 此时是兜底值 `1`
  （`durationMs > 0 ? durationMs : 1`）→ `value` 被外推到几千 /
  `max=1` → `toRatio` 钳到 1 → **进度条顶到最右**；等时长就绪、`max`
  变成真实毫秒数，`value` 回到正常位置 → 又跳回开头。
  修法（双保险）：
  - `positionNowMs()` 加前置守卫：`durationMs <= 0` 时直接返回上报位置；
  - `ProgressRow` 的 `max` 兜底改为
    `Math.max(dragging ? dragMs : posMs, 1)`，保证 `value <= max` 恒成立。

### Phase 2.20：鸿蒙横屏控件贴左 + 房间模式锁控件（1.5.21+601）

> 起因：真机「鸿蒙横屏房间模式控件位置不对」（截图：控件整体居中、右缘
> 被资源面板切掉）、「横屏竖屏都没了锁控件」（且确认只在房间模式消失）。

- [x] **横屏控件层整体居中、被面板切掉**：根 `Stack` 的
  `alignContent: Alignment.Top`——`Top` 的**水平**对齐是 `Center`。600
  给控件层容器设的宽度是**具体数值**（`屏宽 - 320vp`，不足 100%），在
  Stack 里就按 Top 的水平居中规则摆放 → 控件整体右移居中、右缘被资源
  面板切掉。
  修法：容器显式 `.align(Alignment.TopStart)` 贴左上。**不改根 Stack 的
  `alignContent`**（会影响所有子节点，风险大）。
- [x] **房间模式锁控件消失（横竖屏都没有）**：`ControlRow` 的底栏锁钮
  条件写死 `!tvMode && !isRoom`——房间模式下整个跳过锁钮，用户无法锁定
  屏幕。而 Flutter 是 `showPhoneLock = phoneControls &&
  showLockButton(tvMode)`（**与房间模式无关**），安卓是
  `lockButton.visibility = if (!tv) VISIBLE else GONE`（也不看 `isRoom`）。
  修法：去掉 `&& !this.state().isRoom`，只看 `tvMode`，对齐两端。

### Phase 2.21：鸿蒙横竖屏切换黑屏 + 控件贴左（1.5.22+602）

> 起因：真机「鸿蒙横屏房间模式的控件 UI 还是老样子」（截图：控件仍居中、
> 右缘被资源面板切掉）、「横竖屏切换为什么会短暂黑屏」。

- [x] **601 的修法无效（`.align()` 用错了）**：601 给控件层容器加了
  `.align(Alignment.TopStart)`。但 `.align()` 的 ArkUI 语义是
  「**组件内容**在自身绘制区内的对齐」，**不能**定位组件在父 `Stack`
  中的位置——真机截图证实控件仍居中。
  正确修法：根 `Stack` 的 `alignContent` 从 `Alignment.Top` 改为
  `Alignment.TopStart`（`Top` 的**水平**对齐是 `Center`）。已核实根
  Stack 其余子节点全部是 `100% × 100%`（分栏容器 / 加载指示器 /
  `DanmakuLayer` / 手势提示 / 倍速提示 / 音量柱条 / `NativePlayerPanel`），
  只有控件层容器宽度是具体数值（`屏宽 - 320vp`）——改 `alignContent`
  只影响控件层，风险可控。
- [x] **横竖屏切换短暂黑屏**：594 的分栏结构是
  `if (portrait) { Column{ VideoStack } } else { Row{ VideoStack } }`——
  `VideoStack()` 在两个分支里**各调用一次**。ArkUI 的 `if/else` 条件翻转
  会**整体销毁旧分支、创建新分支**，里面的 `XComponent` 随之
  `onSurfaceDestroyed`（解绑 → 黑一帧）→ `onSurfaceCreated`（重绑 → 画面
  回来）。
  修法：**视频层提到 if/else 分支之外**，根 Stack 里只存在一份实例；方向
  切换只移动资源面板，视频节点完全不动。
  配套：`VideoStack` 的尺寸从 `layoutWeight`（依赖 Row/Column 弹性布局）
  改为显式 `videoW`/`videoH`（0 = 铺满 100%），由
  `updateControlsSplit()` 一并计算——横屏 `videoW = 屏宽 - 320vp`，
  竖屏 `videoH = 屏高 - 280vp`。资源面板改用 `Blank` 弹性推到边缘
  （竖屏贴底、横屏贴右）。

### Phase 2.22：弹出面板收窄到视频区 + suspend/resume 替代 close/reopen（1.5.23+603）

> 起因：真机「鸿蒙横屏房间模式，所有弹出面板不在视频区域」（截图：显示
> 调节面板整个压在右侧资源面板上）；「点击返回弹出确认框，点取消后播
> 任何视频都白屏」。

- [x] **弹出面板不在视频区**：`NativePlayerPanel` 挂在根 Stack 上，根容器
  是 `100% × 100%`（**全屏**）+ 内部 `Alignment.End` → 贴**全屏右缘**；
  房间模式横屏时资源面板占右侧 320vp，面板正好压在它上面。
  安卓有 `panelLeftMarginPx`（`videoAreaWidth() - 面板宽 - 12dp`）贴视频区
  右缘，鸿蒙完全没有——**599~602 四轮都在改控件层（顶栏/底栏），从未处理
  过弹出面板**。
  修法：`NativePlayerPanel` 新增 `@Prop videoW`，根容器
  `.width(videoW > 0 ? videoW : '100%')`——收窄后内部 `Alignment.End`
  自然落在视频区右缘（与安卓等价，无需额外 margin）。遮罩同步收窄
  （对齐安卓 `panelScrim` 的 `videoW × videoH`）。
  **本轮只改横屏**（竖屏面板避让留待下轮）。
- [x] **取消离房后白屏**：`_exitFromNativeUi` 先 `closeNativeUi()`（销毁
  宿主）再弹确认框；取消分支不 pop → 原生窗口已关、`nativeUiActive` 为
  false → Flutter 视频层重建，但 mpv surface 仍绑在已销毁的原生窗口上
  → 白屏（且无任何恢复路径）。
  修法：三段式 —— **先 `suspendNativeUi()`（只隐藏、不销毁）** → 弹框
  → 取消则 `resumeNativeUi()`（session/surface 原封不动，零白屏）；
  确认才 `closeNativeUi()` + pop。
- [x] **搜索返回黑屏改用 suspend/resume**：597 用
  `closeNativeUi()` + `reopenNativeUi()` 修黑屏，但那是**销毁后重建**——
  要重新绑定 surface，有「两个 SurfaceView 抢绑定」风险（597 为此加了
  250ms 等待）。603 统一改为 `suspendNativeUi()` → 搜索页 →
  `resumeNativeUi()`，session 原封不动。
- [x] **平台侧实现（只隐藏不销毁）**：
  - 鸿蒙：`win.hideWindow()` / `win.showWindow()`（**不** `destroyWindow`），
    resume 后补一次 `feedSafeArea`（隐藏期间安全区可能变化）；
  - 安卓：`dialog.hide()` / `dialog.show()`（**不** `dismiss`），resume 后
    重新 `applyFullscreen` + 按 `lastVideoInsetPx` 重新收窄（`show()` 会把
    窗口尺寸重置回全屏）。

### Phase 2.23：鸿蒙房间面板交互补全 + 分享面板遮挡（1.5.24+604）

> 起因：真机「鸿蒙开空房间或房间未播放资源时资源面板顶部缺几个控件：
> 搜索、人数、用户」「播放时资源面板无法手动展开收起」「资源列表里只能
> 播放/暂停和切换视频（删除无效）」「搜索添加的新资源不能立马显示」
> 「删除不了列表最后一个资源」「安卓和鸿蒙的分享控件弹出面板被原生层
> 遮挡，没显示」。

- [x] **空房间头部缺搜索/人数/角色徽章**：`RoomPanel` 包在
  `ForEach([roomPlayEpoch])` 里，而 600 的签名只含
  `paused | currentEpisodeIndex`——空房间时这两项恒定 → epoch 不推进 →
  面板节点不重建 → 头部那些读宿主普通字段（不在 ArkUI 观察链）的条件
  永远取不到新值。
  修法：签名补全 `isHost` / `onlineUserCount` / `audienceName` /
  `resourcePanelOpen` / `broadcasts.length`，另加轻量的资源分组内容签名
  （组名/季数/各季集数）。
- [x] **播放时无法手动展开/收起资源面板**：鸿蒙**完全没有**资源面板开关
  按钮（安卓有 `panelToggleButton`，条件 `if (state.isRoom)`）→ 面板一旦
  打开就再也关不掉，视频区一直被压缩、其它底栏控件被挤掉。
  修法：`ControlRow` 右侧簇加 `panelToggle` 按钮（图标 `ICON_OPEN_IN_FULL`
  与安卓同源，条件 `isRoom`，发 `toggleResourcePanel` 命令）。
- [x] **列表里删除无效（点了变成切集）**：删除按钮 `Text` 是行容器 `Row`
  的**子节点**，而 `Row` 自己有 onClick（切集/暂停）。ArkUI 的 onClick
  会**冒泡到父节点** → 点删除先发 `removeResourceEpisode`、再触发一次切集。
  且 `ClickEvent` 上**没有** `stopPropagation`（只有 Hover/Mouse/Touch/
  Key 有），无法就地阻止。
  修法：把「缩略图 + 集信息」包进可点击容器，行容器 `Row` 不再挂 onClick
  ——删除按钮与播放图标成为它的**兄弟节点**，互不冒泡。与 Flutter
  （`InkWell` 包内容区 + `IconButton` 兄弟）和安卓（子 View 各自
  `setOnClickListener`）一致。
- [x] **搜索添加的资源不立即显示**：`_addResourceLocally` 只做
  `setState(_rebuildGroups())`，没有推原生；且原生重建签名不含资源分组
  内容 → 新资源加进来后签名不变、列表不重建。
  修法：`_addResourceLocally` 末尾补 `_syncNativePanelData()`；签名补
  资源分组内容（同第一条）。
- [x] **删不掉列表最后一个资源**：594 的「保留非空值」逻辑在
  `_resourceGroups` 为空时返回上次快照——删到最后一个时原生收到的仍是
  删除前的旧列表。（原生命令路径本就有 `_syncNativePanelData()`，问题是
  推送了**旧数据**。）
  修法：新增 `_resourceGroupsCleared` 标记，只由「用户主动删除」置位；
  `_nativeResourceGroups()` 据此放行空列表。594 的保护仍兜住起播瞬态。
  同时 `_removeEpisode` 末尾补 `_syncNativePanelData()`（删除后立即刷新）。
- [x] **分享面板/房间解散提示被原生层遮挡**：原生播放窗口（鸿蒙子窗口 /
  安卓 Dialog）的 z-order 在 Flutter 页面**之上**，`showDialog` 被完全
  盖住。603 已修「离房确认」与「资源搜索」，但**漏了分享**。
  修法：抽公共辅助 `_suspendNativeUiForDialog()` /
  `_resumeNativeUiAfterDialog()`；分享面板与「房间已解散」提示都改为
  「隐藏原生窗口 → 弹框 → 关闭后恢复」（session 未销毁 → 零黑屏）。

### Phase 2.24：鸿蒙面板显隐/头部控件改走 @State（1.5.25+605）

> 起因：真机「鸿蒙初始房间无播放时头部缺搜索、人数、角色徽章」（澄清：
> 播放后就出现，初始也要有）「资源面板收起/展开有问题，横屏竖屏都不对」
> （澄清：点收起后视频全屏了，但面板还在）「资源列表无法展开子分支」。

- [x] **收起后视频全屏了但面板还在**：`build()` 里的
  `if (this.roomPanelVisible())` 读的是 `this.state().resourcePanelOpen`
  ——宿主**普通字段**，不在 ArkUI 观察链上 → 这个 `if` 节点**不会随状态
  变化重新求值**，面板节点一直留在树里。而 `videoW`/`videoH` 是 `@State`
  （会刷新）→ 视频区确实恢复了全屏，两者不同步。
  修法：新增 `@State roomPanelShown`，`syncFromHost()` 里同步
  `s.isRoom && s.resourcePanelOpen`；`build()` 的 `if` 与
  `updateControlsSplit()` 都改读它。
- [x] **初始房间无播放时头部缺三个控件**：搜索/人数/角色徽章的条件与文案
  读 `this.state().isHost` / `onlineUserCount` / `audienceName`——宿主
  普通字段（不在观察链），只能靠面板节点重建才取到新值；而空房间时重建
  签名（`paused|currentEpisodeIndex`）恒定，节点根本不重建 → 永远停在
  首次渲染时的空值。
  修法：新增 `@State roomIsHost` / `roomOnlineCount` / `roomAudienceName`，
  `@Builder` 内直读 `@State` → 任何变化立即刷新（不依赖重建纪元）。
  资源行的房主判断（播放图标/删除按钮/内容区点击）一并改读 `roomIsHost`。
- [x] **资源列表无法展开子分支**：604 的 `groupsSig` 只算
  「组名:季数:各季集数」，**不含 `collapsed`**——折叠/展开只改折叠态，
  签名不变 → 列表不重建 → 箭头与内容都不变。
  修法：签名补组/季的 `collapsed`：
  `${g.name}:${g.collapsed}:${g.seasons.length}:${各季 ${s.collapsed}/${集数}}`。

> **本轮的根因共性**：ArkUI 的 `if` 条件与 `@Builder` 内部**读宿主普通
> 字段都不会自动刷新**，必须镜像到 `@State`。600 在资源行图标上踩过一次
>（`ep.isPlaying && !this.state().paused`），但当时只在那一处修了，没有
> 推广到面板显隐与头部控件——605 一次性补齐。

### Phase 2.25：鸿蒙头部挤压 + 面板开关位置 + 删除播放中资源不停播（1.5.26+606）

> 起因：真机「鸿蒙初始进房间（未播放）头部还是不显示搜索、人数、房主
> 徽章」「面板开关控件在视频区横竖屏都太靠右」「安卓和鸿蒙都有的问题：
> 点击删除正在播放的资源，该资源还在播」。

- [x] **头部三控件被标题挤压到不可见**：`Text('资源')` 用
  `layoutWeight(1)`——ArkUI 里它会吃掉**全部**剩余空间，把兄弟节点压到
  0 宽。安卓注释记录过同一 bug：「标题只占剩余空间（layoutWeight=1），
  但必须给搜索/人数/角色预留固定宽度，否则标题撑满后把三者挤到最右」。
  修法：给人数胶囊 `constraintSize({ minWidth: 40, minHeight: 20 })`、
  角色徽章 `constraintSize({ minWidth: 32, minHeight: 20 })` 保底（搜索
  图标本就有 28×28 显式尺寸）。截图里连**无条件渲染**的人数胶囊/角色徽章
  都不见了，正是被压成 0 宽的表现。
- [x] **面板开关按钮太靠右**：604 把它放进了内层
  `Row({ space: 20 * bottomScale })`——那是图标簇内部用的间距（20×缩放），
  与安卓的 trailing 槽子项布局不同，真机上按钮贴到最右边缘、与其它图标
  脱节。
  修法：移到外层 trailing 槽（`justifyContent: End` 会把它排在图标簇之后），
  并加 `.margin({ left: 20 * bottomScale })` 与簇留间距——对齐安卓
  `trailingGroup.addView(panelToggleButton, llp(dp(32), dp(32), CONTROL_GAP))`。
- [x] **删除正在播放的资源后仍在播（安卓 + 鸿蒙都有）**：
  `_removeEpisode` 设了 `_player.state = AdapterPlaybackState.stopped`
  （该 setter **确实**会调 `player.stop()`），但适配器的 500ms 轮询
  `_applyPolledState` 里有：
  ```dart
  if (_prepared && hasProgress) {
    _setState(state.paused ? paused : playing);   // ← 把 stopped 覆盖回 playing
  }
  ```
  `_prepared` 只在 `prepare()` 里置 true、**从不重置**，而
  `durationMs`/`positionMs` 仍在 → 下一轮轮询立刻把状态改回 `playing` →
  `player.play()` → 画面继续播（暂停态删除同样会被拉回 playing）。
  修法：新增 `MpvPlayerAdapter.unloadMedia()`——重置 `_prepared` /
  `_positionMs` / `_durationMs` / `_bufferedMs` 与属性缓存、置
  `_mediaStatus = unloaded`、显式 `stop()`，让轮询不再认为「有进度在播」。
  `_removeEpisode` 删除当前播放资源时调它。

### Phase 2.26：鸿蒙头部 Blank 占位 + 播放图标点击 + 空态提示（1.5.27+607）

> 起因：真机「鸿蒙初始进房间（未播放）头部还是不显示搜索、人数、房主
> 徽章」「面板开关按钮跑到资源面板里、几乎压线」「删除正在播放的资源
> 不是要暂停，是要把正在播的视频清空（参考 Flutter 房间的删除）」
> 「资源面板每列前面的播放/暂停控件点击没反应」。

- [x] **头部三控件仍不显示**：606 加的 `constraintSize({ minWidth })`
  **无效**——ArkUI 里 `layoutWeight(1)` 的优先级**高于** `constraintSize`，
  `Text('资源')` 仍吃掉全部剩余空间、把兄弟节点压成 0 宽。
  修法：`layoutWeight(1)` → `Blank()` 弹性占位（ArkUI 里唯一可靠「吃掉
  剩余空间且不压扁兄弟节点」的手段，等价 Flutter 的 `Expanded(资源)`）。
- [x] **面板开关按钮压线资源面板边界**：`controlsW` 已生效（底栏只到视频
  区），但 `panelToggle` 是 trailing 槽**最末元素**，右缘正好落在控件层
  右缘（= 视频区/面板分界）。
  修法：`.margin({ left: 20 * bottomScale, right: 8 })` 补右侧留白。
- [x] **播放/暂停图标点击无响应**：604 修「删除按钮冒泡到切集」时把行容器
  的 onClick 移到了内容区容器（缩略图 + 集信息），但**遗漏了播放图标**
  ——它既没有自己的 onClick、也不再能靠父容器冒泡 → 点击完全无响应。
  修法：补独立 `onClick`（对齐 Flutter `TvFocusable.onTap`：当前集→暂停/
  继续，其它集→切集）+ `.hitTestBehavior(HitTestMode.Block)` 防穿透。
- [x] **删除当前播放资源后要「清空视频」而非暂停**：Flutter 侧置
  `_isPlayerReady = false` → 视频区走占位分支（`▶ play_circle_outline
  (64, white24)` + `请从资源面板选择要播放的内容`(14, white38)）。
  原生侧此前**完全没有**这个占位 UI，删除后停在最后一帧（看起来像
  「没删掉」）。
  修法：`NativePlayerState` 新增 `playerReady`（8 层补全：构造参数/字段/
  `fromJson`/`toJson`/`copyWith`/`==`/`hashCode`/`_buildNativePlayerState`），
  与 `_prepared` 绑定（`unloadMedia()` 会重置它）；鸿蒙新增 `@State
  playerReady` + 占位层（尺寸/颜色/间距逐值对齐 Flutter，`hitTestBehavior
  (None)` 不抢手势）。

### Phase 2.27：鸿蒙面板定位改 Stack 对齐 + 缩放宽度补算 + 占位层黑底（1.5.28+608）

> 起因：真机「鸿蒙初始进房间（未播放）和开空资源房间：头部还是没显示
> 搜索、人数、房主徽章」「面板开关按钮横屏不在视频区、竖屏超出手机界面」
> 「删除正在播放的资源会出现隐约的之前视频画面」。

- [x] **头部三控件"消失" + 面板开关按钮飞出屏幕（同一根因）**：
  602~607 一直用 `margin({ left: videoW })` 把面板推到右/下边缘——而
  `videoW` 是用 `areaWidth` 反推的，`areaWidth` 在**子窗口**场景可能大于
  实际内容宽 → `margin.left + 320 > 实际宽` → **面板右缘被裁到屏外**。
  头部右侧三个控件（搜索/人数/徽章）正好落在被裁区域，看起来"消失了"；
  面板开关按钮同理被挤出。
  **截图佐证**：竖屏（面板全宽、无 margin 计算）头部三控件正常；横屏
  （有 margin 计算）全无。
  修法：`RoomPanelSlot` 改用 `Stack` 的 `alignContent` 让框架按**父容器
  实测宽**摆放——横屏 `TopEnd`（贴右上）、竖屏 `BottomStart`（贴左下），
  不参与任何数值计算，从根上消除溢出。容器 `hitTestBehavior(Transparent)`
  让空白区放行给下层手势层。
- [x] **缩放比偏大导致按钮超出**：`trailingNaturalWidth()` 从 604 起**漏算
  房间模式的 `panelToggle`**（32vp + 20 间距）→ `natural` 少 52vp →
  `bottomScale` 算得偏大 → 簇实际宽度超出 trailing 槽 → 按钮被挤出可视区
  （竖屏尤其明显）。
  修法：`if (this.state().isRoom) blocks++;`。
- [x] **删除后出现隐约的旧视频画面**：mpv `stop()` 后 surface 上**仍残留
  最后一帧**，占位层若透明就会让旧画面透出来（真机截图能看到人像隐约
  浮现）。Flutter 侧视频区是独立 Widget 栈、天然不透明，原生必须自己盖
  一层。修法：占位层加 `.backgroundColor(Color.Black)`。

> **本轮的教训**：①和②前几轮一直在调数值（`minWidth` / `margin.right` /
> `constraintSize`），但真正的问题是**用 `areaWidth` 反推布局位置**——
> 这个值在子窗口场景不可靠。改用框架自己的对齐能力（`Stack.alignContent`）
> 才是正确方向。

### Phase 2.28：erika 预编译包下载地址失效（上游改名）（1.5.29+609）

> 起因：Windows CI 从 607 起连续失败（重跑两次仍红），报
> `MSB8066: Custom build for erika_capi_runtime ... exited with code 1`，
> 且 CMake 输出被 MSBuild 吞掉、看不到具体错误。

- [x] **根因：上游仓库改名导致下载 404**：
  `AimesSoft/Erika` 已改名为 **`AimesSoft/liberika`**，旧下载地址返回
  **404**。脚本用 `file(DOWNLOAD ... EXPECTED_HASH)`，拿到的是 9 字节
  `Not Found` 文本 → SHA 校验必然失败 → 自定义构建退出码 1。
- [x] **为什么之前误判为「偶发失败」**：我用 `curl -sIL` 检查地址，看到
  200 就以为正常——但 `-I` 只取响应头、`-L` 跟随重定向后的 200 是重定向链
  的假象。真正用 `curl -sL -o` **实际下载**才暴露：文件只有 9 字节、
  内容是 `Not Found`。
- [x] **修复 3 处下载地址**（`AimesSoft/Erika` → `AimesSoft/liberika`）：
  | 文件 | 平台 |
  |---|---|
  | `third_party/erika_flutter/windows/build_erika_runtime.cmake` | Windows（CI 当前失败） |
  | `third_party/erika_flutter/ohos/src/main/cpp/CMakeLists.txt` | 鸿蒙（本地有预编译缓存掩盖，CI 全新环境会失败） |
  | `third_party/erika_flutter/android/erika-native.gradle` | Android（同上） |
  每处都加了「上游改名、同步时不要回退」的注释。
- [x] **验证**：实际下载 `liberika` 的 windows-x64（143MB）与
  openharmony-arm64（17.6MB），SHA-256 与
  `native_artifacts.properties` 声明值**完全一致**——说明只换了域名、
  包内容未变，无需更新校验值。

### Phase 2.29：鸿蒙 Flex 流式分栏 + 安卓占位层/选集面板/弹幕重排（1.5.30+610）

> 起因：真机「鸿蒙横屏房间模式头部还是不显示搜索、人数、房主徽章」
> 「安卓 + 鸿蒙删除正在播放的资源，安卓占位提示下方还会透出旧画面，鸿蒙
> 整个资源面板都没了」「安卓非房间模式选集面板跑到左边」「安卓原生 MPV
> 的弹幕只有顶部一行、前后跳动抽搐」。

- [x] **鸿蒙横屏面板跑到屏外（头部三控件随之不可见）**：602~608 一直是
  「视频层常驻 + 面板用 `Stack.alignContent` 或 `margin` 叠加定位」，而
  那个 `Stack` 容器是**全屏尺寸**（`width('100%')`）→ `TopEnd` 让面板贴
  **全屏右缘**、正好落在资源面板下面；`margin.left = videoW` 又依赖不可靠
  的 `areaWidth`（子窗口场景偏大 → 面板右缘被裁到屏外）。
  修法：改回**流式布局**——`Flex` 把视频与面板作为兄弟节点排布，宽度由
  框架按父容器实测值分配（`layoutWeight(1)` 吃剩余），不参与任何数值反推。
  **为什么用 Flex 而不是 if/else 换 Row/Column**：换容器类型会让 ArkUI
  整体销毁子树 → `XComponent` 销毁重建 → 转屏黑一帧（594 真机回归）；
  `Flex` 的 `direction` 是**属性**，转屏只改属性、子树不销毁。
- [x] **安卓删除后旧画面还在**：安卓原生侧**完全没有**占位层（607 只给
  鸿蒙加了）。mpv `stop()` 后 surface 残留最后一帧一直可见。
  修法：`AndroidNativePlayerState` 补 `playerReady`；`NativePlayerScreenView`
  新增 `placeholderView`（图标 64 + 文案 14 + **不透明黑底**），加在
  `bufferingView` 之前保证 z-order 低于转圈。
- [x] **安卓非房间选集面板跑到左边**：`panelLeftMarginPx` 旧实现
  `if (fullBleed) return 0` —— `leftMargin = 0` 即贴**左**。而 Flutter 的
  `selectorPanelBox(fullBleed: true)` 是 `right: 0.0`（贴**右**、只是没有
  12dp 间距）。
  修法：`val rightPad = if (fullBleed) 0 else dp(PANEL_RIGHT)`，再算
  `videoAreaWidth() - panelW - rightPad`。
- [x] **安卓弹幕只有一行 + 抽搐**：`onSizeChanged` 只要尺寸变化就
  `laneOf.clear()` —— 而弹幕层在分栏/控件层收窄/视频区缩放时会**频繁**
  触发（尺寸微调但行容量不变），每次都清空所有行号绑定 → 下一帧全部重新
  分配 → 视觉「抽搐」；且首帧布局未完成时 `h` 偏小 → `autoRows` 算成 1 →
  只剩顶行。
  修法：按**行容量**（`autoRows`）判断——容量不变就不清；`h <= 0` 时直接
  返回（不基于无效高度重排）。

### Phase 2.30：鸿蒙头部 flexShrink + 占位层收进视频区 + 弹幕单层插值（1.5.31+611）

> 起因：真机「鸿蒙房间模式头部仍然不显示搜索、人数、房主徽章」（已修 4 轮
> 仍不生效）「鸿蒙删除正在播放的资源后资源面板变成整块黑色」「安卓 MPV
> 弹幕还是抖动」。

- [x] **头部三控件不显示（第 5 轮，终于找到正确方向）**：前 4 轮都在
  ArkUI 里试「让兄弟节点不被压扁」的写法——606 `constraintSize`
  （无效：`layoutWeight` 优先级更高）、607 `Blank()`（无效）、608/610
  也没解决。
  **真正的根因**：**ArkUI 的 `layoutWeight` 与安卓 `LinearLayout` 权重
  语义不同**——安卓 `LayoutParams(0, WRAP_CONTENT, 1f)` 是「先测量兄弟
  节点的自身宽度，剩余空间才给权重节点」；ArkUI `layoutWeight(1)` 会
  直接抢占剩余空间、把兄弟压成 0 宽。
  **修法（对齐安卓）**：改用 `Flex`，标题 `flexShrink(1)`（可收缩但不
  抢占），右侧三个控件 `flexShrink(0)`（固定尺寸、不参与收缩）——
  等价安卓给它们固定 `LayoutParams`。
- [x] **删除后资源面板整块黑色**：607 把空态占位层放在根 `Stack` 上、
  且是 `width('100%') + backgroundColor(Color.Black)` → **不透明黑底盖住
  了整个屏幕**，包括 `Flex` 里的资源面板（截图「面板整块黑色、标题列表
  全无」）。
  修法：占位层放进 `Flex` 的**视频子节点**内（用 `Stack` 包住
  `VideoStack` + 占位），只覆盖视频区。
- [x] **安卓弹幕抖动**：调用方传的是 `pos`（`positionAt()` 的**插值
  结果**），而 `DanmakuLayerView.setClock` 内部又会用墙钟再插值一次 →
  **两层插值叠加**。每次快照刷新（500ms）时 `positionAt` 的基准变化会让
  `pos` 跳变，弹幕位置随之跳动。
  修法：传**未插值的原始位置源** `state.positionMs`，由弹幕层单层插值
  ——对齐 Flutter（MDK 路径）`DanmakuOverlay` 的
  `_nowPosition = _lastPosition + (_elapsed - _alignElapsed)` 语义。

### Phase 2.31：原生 UI 初始快照补推 + 头部 flexGrow + Kotlin 类型修复（1.5.32+612）

> 起因：真机「鸿蒙房间模式初始未播放时头部不显示搜索/人数/房主徽章，
> 选资源播放后才显示」（已修 5 轮）；「三个控件挤在左边、没靠右」；
> 以及 CI 失败（Kotlin 类型不匹配）。

- [x] **初始未播放时头部三控件不显示（第 6 轮，找到真根因）**：前 5 轮
  全在改**布局代码**（`constraintSize` / `Blank` / `flexShrink`），方向
  错了。**根因是数据没送达**：
  `_syncNativePanelData()` 开头有守卫
  `if (mpv is! MpvPlayerAdapter || _disposed) return;`
  ——初始进房间时 `_player` **还不是 MpvPlayerAdapter**（播放器尚未创建）
  → 首次推送被**静默拦截** → `_nativeUiExtras` 从未赋值、保持默认
  `isHost: false` → 原生 UI 打开时读到的就是 false → 头部三控件不渲染。
  播放后（起播/切集路径）再次调用时 `_player` 已是适配器 → 推送成功 →
  头部才显示。
  **关键线索**：同一份布局代码「未播放没有、播放后有」→ 说明不是布局
  问题，是数据问题。
  修法：`_onNativeUiActiveChanged()` 里在 `_nativeUiActive` 为 true 时补推
  一次完整快照——那时 `_player` 必定已创建、守卫不会拦截，不依赖
  `initState` 的调用时机。
- [x] **三个控件挤在标题左边、没靠右**：611 只给了 `flexShrink(1)`——它
  只是「空间不足时可收缩」，**不会撑开**。标题按内容宽度（"资源" 2 字
  ≈28vp），剩余空间没人占 → 右侧控件紧跟标题（靠左）。
  安卓能靠右是因为 `LayoutParams(0, WRAP_CONTENT, 1f)` 的**权重 1 让
  标题吃掉剩余空间**。
  修法：补 `flexGrow(1)`（吃掉剩余空间）+ 保留 `flexShrink(1)`——与安卓
  权重 1 等价。
- [x] **CI Kotlin 类型错误**：`setClock(state.positionMs, ...)` 的
  `positionMs` 是 `Int`，而 `setClock` 签名要 `Long` → 编译失败
  `Argument type mismatch: actual type is 'Int', but 'Long' was expected`。
  修法：`state.positionMs.toLong()`。

### Phase 2.32：房间 UI 渲染层跟随播放器内核（1.5.33+613）

> 起因：真机「鸿蒙初始未播放/空房间时房间头部三控件不显示」已修 6 轮；
> 用户澄清需求：「播放器是原生就打开原生房，不是原生就开 Flutter 房，
> 切换播放器也同理」，且明确「不用提前创建 mpv 会话」。

- [x] **根因（第 7 轮，终于定位到渲染层错配）**：原生 UI 只在
  `prepare()` 里打开，而 `prepare()` 只在加载剧集时调用——**空房间没有
  剧集 → 原生窗口从未打开 → 用户看到的是 Flutter 播放页**。而 Flutter
  头部条件 `_roomData != null && _isHost && 非playing` 里的 `_roomData`
  在 **async 的 `_setupRoomSync()`** 里才赋值 → 初始为 null → 三控件不
  显示。播放后（`prepare()` 打开原生窗口、`isHost` 已推送）才显示。
  **关键线索**：同一份布局代码「未播放没有、播放后有」→ 不是布局问题，
  是**渲染层错配 + 数据时序**。
- [x] **修法（按用户要求，不提前建会话）**：
  1. `MpvPlayerAdapter.prefersNativeRoomUi` —— 纯计算 getter，只读
     `_resolveMpvVideoOutput()`（设置+平台）与 `NativePlayerGating`，
     **不创建会话**；
  2. `_openNativeUiIfNeeded()` 允许在 `prepare()` 之前打开（
     `_nativeUiEnabled` 未算时按 `prefersNativeRoomUi` 补算）；
  3. `PlayerScreen._roomUiShouldBeNative` 用它决定 Flutter 层是否退场
     （房间模式走新判定，非房间模式仍走 `_nativeUiActive`）；
  4. `initState` 里房间模式按判定 `reopenNativeUi()`，且 `_roomData`
     改为**同步** `RoomCode.decode()`（纯同步解码）；
  5. `_switchPlayerKernel` 的 `finally` 里重新判定——原生内核开原生房、
     非原生内核关原生房（旧实现切到 MDK 后仍是原生房、切回 mpv 后仍是
     Flutter 房）。
- [x] **空房间的预期表现**：原生窗口打开后无 mpv 会话 → 视频区显示
  「▶ 请从资源面板选择要播放的内容」占位（黑底），头部三控件正常。

### Phase 2.33：无媒体不转圈 + 安卓回退 613 + 弹幕单层插值对齐鸿蒙（1.5.34+614）

> 起因：真机「安卓和鸿蒙初始未播放不应该有加载器」「安卓房间竖屏画面被
> 拉伸」「点全屏隐藏资源面板时横竖屏画面也拉伸」「安卓非房间竖屏画面和
> 控件都不在屏幕内」「安卓 MPV 弹幕还是前后跳跃、不流畅」。

- [x] **初始未播放仍有加载器（安卓 + 鸿蒙）**：`showLoading` 没有「是否
  加载了媒体」的守卫——空房间/初始未播放时
  `_durationMs==0 && _positionMs==0 && 非playing` 恒真 → 转圈永久显示。
  修法：`final hasMedia = _prepared || _uri != null;` 前置守卫。
- [x] **安卓画面拉伸 / 视频贴左上角一小块（613 回归）**：613 在
  `_openNativeUiIfNeeded` 里补算并**写回** `_nativeUiEnabled`，导致安卓
  非房间播放也打开原生窗口。而安卓的 surface 尺寸由 `window.setLayout` +
  `displayMetrics` 反推（与鸿蒙的 Flex 流式布局机制不同）→ 窗口尺寸未
  就绪时合成 → 画面被缩成左上角一小块。截图实测视频块约 870px 高，与
  `280dp × 3.06 = 857px`（房间面板高度）几乎吻合。
  修法：613 的「提前打开」**只在鸿蒙生效**（`MpvSessionPlatform.isOhos`
  守卫）；安卓回退到 612 行为（只在 `prepare()` 里按实际会话判定）。
  同时 `_closeNativeUi()` 补 `_nativeUiEnabled = false`——该字段此前
  跨会话残留为 true，导致后续非房间播放也误走原生窗口。
- [x] **安卓弹幕前后跳跃**：弹幕层自己维护 `anchorPosMs/anchorWallMs`，
  而 `setClock` 每 500ms 被 `applyState` 调用一次、每次重置锚点；传入的
  位置是**快照时刻**的值（距调用已过去 0~500ms）→ 位置**倒退**再外推
  → 视觉跳跃。叠加调用方此前传 `positionAt()` 的插值结果，还形成
  **两层插值**。
  **鸿蒙为什么平滑**：弹幕层每次渲染直接调宿主 `positionNowMs()`
  （快照 + 墙钟×倍速，**单一锚点、单层插值**），不自维护锚点。
  修法：安卓对齐鸿蒙——`DanmakuLayerView` 改为 `setPositionProvider`
  注入位置源（宿主 `positionAt(now, lastStateAtMs)` 现算），
  `setClock(paused)` 只传暂停态；删除 `anchorPosMs/anchorWallMs`。

### Phase 2.34：安卓横转竖后画面被裁切（surface 窗口尺寸未随转屏重设）（1.5.35+615）

> 起因：真机「安卓非房间模式竖屏画面和控件有问题」——截图显示视频块贴
> 左上角、约占 45% 高，下方大片黑色（Flutter 转圈在其中）。用户澄清
> 「**没拉伸、只是显示部分**」「**横转竖后裁切**」「以前正常过」。

- [x] **根因（590/593 引入的设计缺陷，非新 bug）**：
  `applyVideoInsetRight`（590）用 `window.setLayout` 收窄 surface 窗口，
  但**只在 inset 值变化时**调用（`renderRoomPanel` 的幂等短路
  `if (panelPx != lastVideoInsetRightPx)`）；而 `onSizeChanged`（593）
  又只在 `lastVideoSplitInsetPx > 0`（房间分栏）时重置。
  **非房间模式 inset 恒为 0 → 转屏后两条短路同时拦住** → surface 窗口
  尺寸停留在上一方向（横屏 1900×880 在竖屏下只显示左边 880×880）→
  画面被裁切（内容比例不变，故用户感知为「没拉伸、只是显示部分」）。
  **为什么「以前正常过」**：只有「先横屏播放 → 转竖屏」这个顺序才暴露。
- [x] **修法（三重防御）**：
  1. `onSizeChanged` **无条件**重置两个 inset 并重新应用
     （`applyVideoSplit(prevInset)` + `listener?.onVideoInsetRight(prevInset)`）
     ——inset 值本身不变，但 surface 窗口必须按新屏幕尺寸重新 `setLayout`；
  2. `applyVideoSplit` 的幂等短路改为 `if (insetPx > 0 && insetPx ==
     lastVideoSplitInsetPx) return`——**恢复全屏必须执行**；
  3. `renderRoomPanel` 加 `forceFullscreen = !show &&
     lastVideoInsetRightPx != 0`——非房间模式强制恢复全屏。
- [x] 顺带：`placeholderView`（610 新增的空态占位层）纳入 `applyVideoSplit`
  的收窄列表（否则分栏时会盖住资源面板、转屏后尺寸不跟随）。

### Phase 2.35：安卓弹幕 Choreographer 帧驱动 + 平滑收敛（对齐 Flutter Ticker）（1.5.36+616）

> 起因：用户「安卓 MPV 弹幕还是有点抖动，左右跳，参考 Flutter 如何优化
> 弹幕，保持一致」。615 已修转屏裁切，本轮专攻弹幕时钟。

- [x] **根因（614 引入的「看似单层、实则不同源」缺陷）**：
  614 起弹幕层改为直接读宿主
  `positionAt(System.currentTimeMillis(), lastStateAtMs)`，本意是「单层
  插值、单一锚点」（对齐鸿蒙 `positionNowMs()`）。但其中两个输入**不同源**：
  - `positionMs`：Dart 侧 **500ms 轮询采样**得到的播放位置；
  - `lastStateAtMs`：本机**接收快照的时刻**。
  两者之间有「轮询延迟 + 传输延迟」差（几十毫秒且随网络抖动变化）→
  **每次新快照到达，`positionAt` 的输出就突变一次** → 弹幕 x 位置
  左右跳。播放倍速不为 1 时偏差还会被放大。
- [x] **Flutter 为什么平滑**（`DanmakuOverlay`）：
  ```dart
  Duration get _nowPosition => _lastPosition + (_elapsed - _alignElapsed);
  ```
  - `_elapsed` 是 **Ticker 帧时间**（每帧回调，单调递增）；
  - `_lastPosition` 与 `_alignElapsed` 在 `_onPositionChanged` 里
    **同一时刻赋值**（同步采样）→ 增量项连续，位置不会跳。
- [x] **修法（帧驱动 + 平滑收敛）**：
  1. **Choreographer 帧驱动**：`startFrameLoop()/stopFrameLoop()` 逐帧
     `postFrameCallback` → `invalidate()`，等价 Flutter `Ticker`；
  2. **单调时钟**：帧时间用 `System.nanoTime()`（`frameStartNanos` 构造时
     初始化），不受系统时间调整影响；
  3. **位置公式**：`currentPositionMs() = anchorPosMs + (帧时间 - anchorFrameMs) * playRate`
     ——与 `_lastPosition + (_elapsed - _alignElapsed)` 同构；
  4. **平滑收敛**（消除「不同源」跳变）：快照刷新时算
     `drift = 快照值 - 当前插值`；
     - `|drift| > 150ms`（seek/换集）→ **直接重锚**；
     - 否则 → `anchorPosMs = projected + drift / 10`（**吸收 10%**），
       位置连续推进、无视觉跳变；
  5. **倍速**：第三参 `speed` → `playRate`，否则 2x 播放每秒偏差 1s，
     会被误判成持续大跳（永远走重锚分支）；
  6. **冻结语义**：第二参传「暂停 / 缓冲 / 播完」三态合并，与宿主
     `positionAt` 的冻结条件一致（这几种状态不外推）；
  7. **空态停帧**：`onDraw` 的 `!enabled || items.isEmpty()` 分支与
     `!drewAny` 分支都 `stopFrameLoop()`，防 Choreographer 空转耗电；
  8. **防泄漏**：`onDetachedFromWindow()` 里 `stopFrameLoop()`
     （帧回调持有 this）。
- [x] **顺带**：移除 614 的 `positionProvider`/`setPositionProvider`
  （调用点改回传原始快照位置，避免与帧时间插值叠加成两层）。
- [x] 测试：`android_danmaku_frame_clock_test.dart` 16 项（帧驱动、单调
  时钟、位置公式、平滑收敛、倍速、冻结、空态停帧、销毁清理、Flutter
  参考语义）；同步更新 5 个旧测试文件的 8 条断言。

### Phase 2.36：MPV 音轨/字幕按 Emby 服务端顺序映射（1.5.37+617）

> 起因：用户「我指的是选择的字幕音频和实际不一致」——面板里点第 1 条音轨/
> 字幕，实际播放出来的却是另一条。与 616 的弹幕抖动是**独立问题**，但同属
> 「映射层语义不统一」。

- [x] **根因（三处缺陷叠加，缺一不可）**：
  1. **`_parseTracks` 结构不匹配**：`if (decoded is! List) return` —— 安卓
     `getTracks()` 返回的是**分组 Map**（`{video:[], audio:[], subtitle:[]}`），
     不是 mpv 原生 List → 整段跳过；
  2. **`id` 类型不匹配**：`if (id is! int) continue` —— media_kit 的
     `_Track.id` 是 **String**，即使结构对上也被全部跳过；
  3. **`catch (_) {}` 静默吞异常** —— 上面两个失败都无声无息，真机无从诊断
     （**本 bug 潜伏这么久的直接原因**）。
  → `_audioTrackIds`/`_subtitleTrackIds` **恒为空** → `_mapIndexToTrackId`
  永远返回 null → 选轨退回「Emby 索引 + 1」兜底。
- [x] **致命偏移：media_kit 前置 2 条伪轨**
  ```dart
  // third_party/nipaplay/media_kit real.dart:1752
  final audio = [AudioTrack.auto(), AudioTrack.no()];      // 伪轨
  final subtitle = [SubtitleTrack.auto(), SubtitleTrack.no()];
  ```
  | 下标 | 内容 |
  |---|---|
  | `[0]` | `auto`（mpv 自选） |
  | `[1]` | `no`（关闭） |
  | `[2]` | 第 1 条真实轨 |

  而安卓选轨是 `tracks[id - 1]` → **选第 1 条拿到 `auto`（mpv 自选，可能
  落到别的轨）、选第 2 条拿到 `no`（关闭字幕）**。这就是「选的和实际完全
  不一致」。
- [x] **修法**：
  1. `_parseTracks` 同时兼容 **List（鸿蒙 mpv 原生，带 type 字段）** 与
     **Map（安卓分组，无 type 字段）**，`id` 统一 `int.tryParse`；
  2. 两类 id 表**无条件落表**（旧实现 `isNotEmpty 才覆盖` → 换集后上一集的
     id 残留 → 选轨错位）；`subtitleCount` 改用解析结果；
  3. 失败/异常**改为打日志**（`track-list 解析无结果` / `解析失败`）；
  4. 安卓 + Windows 侧新增 `_isRealTrack`（排除 `auto`/`no`），
     `getTracks()` 与 `setAudioTrack`/`setSubtitleTrack` 全部过滤伪轨；
  5. 选轨改为**真实 track id 优先、1-based 序号兜底**（`int.tryParse(t.id) == id`）；
  6. **外挂字幕单独处理**：`sub-add` 把新轨追加到**容器末尾**，此时 Emby
     索引与容器序号不再对应 → 不再按 `[embyIndex]` 选，改为「真实轨数 - 1」
     选中末尾那条（media_kit 的 `sub-add ... select` 已自动激活）；
  7. 鸿蒙侧 `aid`/`sid` 语义本就正确（收真实 mpv track id），补注释说明。
- [x] 顺带：`activeAudioTracks` 空列表改为下发 `0`（关闭），旧实现直接
  `return` 会静默忽略。
- [x] 测试：`mpv_track_mapping_test.dart` 23 项（两种结构解析、id 类型兼容、
  Emby 顺序保持、空表清空、失败打日志、伪轨过滤、id 优先选轨、外挂字幕末尾、
  空列表关闭、鸿蒙 aid/sid 语义）。

### Phase 2.37：弹幕改无状态纯函数 + MPV 切轨加速（1.5.38+618）

> 起因：用户「MPV 选字幕和音轨切换后画面卡住好久才切换过来，可不可以
> 优化，弹幕仍然跳动」，并明确要求「切换基本无感，和 MDK 一样」「重头写
> MPV 的弹幕，要求效果和 MDK、Erika 弹幕一样」。

#### 一、弹幕：删除 616 的自维护锚点，改无状态纯函数

- [x] **根因（616 方向反了）**：616 引入的「自维护锚点 + `drift/10`
  平滑收敛」正是**鸿蒙在 600 轮次已删除**的东西。`DanmakuLayer.ets` 的
  「非匀速根因」注释原文：*旧实现在外推上叠了「漂移 10%/帧牵引」——每帧
  注入额外位移、速度随漂移量变化 → 弹幕忽快忽慢（真机回归）。修复 =
  删除一切速度修正项*。
- [x] **为什么 616 必跳**：`setClock` 被**两条路径**调用——
  ① Dart 每 200ms 的 `render()`（新快照）；
  ② 本地 500ms 的 `applyState()`（**同一份旧快照**）。
  本地 tick 触发时帧时间已推进 ~250ms，`drift = 旧快照 - 当前插值`
  超过 150ms 阈值 → 走重锚分支 → **位置回退 250ms** → 视觉左右跳。
  （真机两条路径相位随机错开，故「有时跳、有时不跳」。）
- [x] **量化复现**（Dart 200ms 推送 / 本地 tick 500ms / 相位错开 250ms）：
  | 方案 | 位置序列（每 100ms） | 回退 |
  |---|---|---|
  | 616 现状 | `0,100,200,285,385,485,585,685,`**`550`**`,650…` | **-135ms** |
  | 无状态纯函数 | 单调递增 | **0 次** |
- [x] **修法**：位置改为**无状态纯函数**（与鸿蒙 `positionNowMs()` /
  Flutter `_nowPosition` 三者同构）：
  - 删除 `anchorPosMs` / `anchorFrameMs` / `drift/10` / `SEEK_THRESHOLD_MS`
    / `frameStartNanos` / `playRate`；
  - 新增 `snapPosMs` / `snapAtMs` / `snapDurationMs` / `snapPaused` /
    `snapSpeed`；
  - `currentPositionMs() = snapPosMs + (now - snapAtMs) × snapSpeed`；
  - 三态冻结（暂停/缓冲/播完）、时长未知（<=0）不外推、钳到时长上限；
  - **重复调用同一份快照天然幂等**——这是消除跳动的核心。
  - Choreographer 帧回调**保留**（只负责每帧重绘，等价 Flutter Ticker）。
- [x] 顺带：`setClock` 增第四参 `durationMs`；新增回退诊断日志
  （`Log.w("HimiDanmaku", "位置回退 …")`，正常播放不刷屏）。

#### 二、切轨加速：三项叠加，观感对齐 MDK

- [x] **根因（结构性差异）**：
  | | MDK | MPV（修前） |
  |---|---|---|
  | 选轨调用 | `setActiveTracks` **同步 FFI** | `mpv_set_property_async` + **`await`** |
  | 锁 | **无** | 全局 `static final Lock`（所有 player 操作共用） |
  | 样式属性 | 同步写 | `await` 每个 `setProperty` |
  | 叠加重建 | 无 | 切轨后立刻写样式 → **再触发一次重建** |
- [x] **修法**：
  1. **`async: false`**（安卓 + Windows）：`PlayerConfiguration` 改走
     **同步 FFI**（`mpv_set_property` / `mpv_command` 直调，不再
     `await completer.future`），与 MDK `setActiveTracks` 同语义。
     media_kit 默认 `true` 是为 macOS 初始化期 AppKit 重入；Android/Windows
     无此约束。
  2. **`synchronized: false`**：新增 `_selectTrackNoLock`，直调
     `platform.setAudioTrack/setSubtitleTrack` 并跳过全局 `Lock`
     （切轨是单次操作，不存在与自身并发的风险）。
  3. **抑制叠加重建**：新增 `_trackSwitchInFlight` 标志 + 300ms 窗口
     （与音轨侧早已有的 `_audioFilterDeferTimer` 同构）——
     `_applySubtitleStyle` 窗口内直接跳过、窗口结束后补写；
     `_maybeApplySubtitleDelay` 窗口内不重载（避免再 `sub-add` 一次）。
- [x] 顺带：修 617 遗留的重复 `@override`（`himi_mpv_android.dart`）。
- [x] 测试：
  - `android_danmaku_frame_clock_test.dart` 重写为 18 项（无状态纯函数、
    幂等、三态冻结、时长未知不外推、钳位、诊断日志、鸿蒙对照基准）；
  - 新增 `mpv_track_switch_speed_test.dart` 20 项（`async: false`、
    `synchronized: false`、切轨窗口、延迟重载避让、MDK 对照基准）。

### Phase 2.38：弹幕加载加速 + 安卓弹幕抽搐修复（全平台）（1.5.39+619）

> 起因：用户「HIMI 的弹幕出现太慢了，有没有可优化的地方，加快匹配」
> 「安卓 MPV 的弹幕还是抽搐」+ 真机日志。用户明确要求「弹幕优化是指
> **所有平台所有播放器所有模式**」。

#### 一、弹幕「出现太慢」（全平台共用链路，一处修复全覆盖）

- [x] **根因 ①：`withRelated=true` 触发服务端实时聚合（最大单点收益）**
  实测该 API 上**响应体 MD5 完全相同**，但耗时差 10~20 倍：

  | 全新 episodeId | `withRelated=true` | 不带 |
  |---|---|---|
  | 首次请求 | **12.15s** | **1.05s** |
  | 二次请求 | 1.13s | 1.10s |
  | 响应体 MD5 | `6565cfd7…` | `6565cfd7…` **相同** |

  服务端首次请求要**实时去各第三方源聚合**（聚合完才落缓存），而数据
  本身无差异。去掉该参数即省 10+ 秒。
- [x] **根因 ②：字幕组命名导致 match 0 命中 → 落到 105 候选的 search**
  Emby 的 `ep.name` 常含 `[ANi]`/`[Lilith-Raws]` 等标签，
  `DanmakuMatcher.resolve` 优先用 path/单集名 → `match` 返回
  `isMatched=false, 0 条`（实测）→ 必然走 `search/episodes`（实测某番剧
  **105 个候选**）→ 串行逐个 fetch。
  **修法**：match 空结果时用「纯剧名.SxxExx」重试一次（实测
  `葬送的芙莉莲.S01E01` → `isMatched=true`，**1 条候选**），完全跳过 search。
- [x] **根因 ③：候选无上限 + 串行**
  `_tryDanmakuCandidates` 是 `for` 循环内 `await`（串行）。105 候选 × 1s
  ≈ **最坏 105 秒**。新增 `maxDanmakuCandidates = 12` 上限
  （`ordered` 已按「集号命中 + 同年 + match 优先」排序，前 12 覆盖绝大
  多数场景）。
  **不做并行**：实测并行不改变「服务端单请求耗时」这个瓶颈，且曾触发
  429 限流（并行 6 个 → 2 个 429）。
- [x] **覆盖范围**：`DandanplayClient` 是**唯一**弹幕 API 客户端、
  `_loadDanmaku` 是**唯一**加载入口（房间/同步起播/手动开关均走它）→
  ①②③ 天然覆盖**所有平台、所有引擎、所有模式**。

#### 二、安卓弹幕「抽搐」（仅安卓原生 MPV 一处）

- [x] **根因（618 的 `setClock` 缺值去重）**：618 改无状态纯函数后，
  `setClock` **无条件**把 `snapAtMs` 重置为当前墙钟。而它被**两条路径**
  调用：
  | 路径 | 频率 | 传入 |
  |---|---|---|
  | Dart `render()` → `applyState()` | 每 200ms | 新快照 |
  | 本地 `tick()` → `applyState()` | 每 500ms | **同一份旧快照** |

  本地 tick 用落后 ~150ms 的旧快照却重置了插值基准 → 位置瞬间**回退
  150ms**，下一帧再跳回 → 视觉「抽搐」。

  **精确模拟**（Dart 200ms / 本地 500ms / 相位差 250ms）：
  | 时刻 | 618 偏差 | 619 修复后 |
  |---|---|---|
  | 700ms | -100ms | -100ms |
  | **750ms** | **-250ms**（突跳 150ms） | -100ms |
  | 800ms | -100ms | -100ms |
- [x] **修法**：`setClock` 加**值去重**（对齐 Flutter `ValueNotifier` 的
  `if (pos != _positionNotifier.value.inMilliseconds)`）——输入三元组
  （位置/暂停/倍速）不变则直接返回，只补 `durationMs`，不动锚点。
- [x] **全平台覆盖矩阵**（确认只有安卓原生一处有该缺陷）：
  | 平台/引擎 | 渲染层 | 位置源 | 值去重 |
  |---|---|---|---|
  | Android MPV 原生 UI | `DanmakuLayerView.kt` | `setClock` | ✅ 619 新增 |
  | 鸿蒙 MPV 原生 UI | `DanmakuLayer.ets` | `positionNowMs()` 纯函数 | ✅ 天然幂等 |
  | Android/鸿蒙 Flutter UI | `DanmakuOverlay`（Ticker） | `_positionNotifier` | ✅ ValueNotifier |
  | Windows MPV | `DanmakuOverlay`（Ticker） | `_positionNotifier` | ✅ ValueNotifier |
  | MDK / media_kit | `DanmakuOverlay`（Ticker） | `_positionNotifier` | ✅ ValueNotifier |
  | Erika | 引擎内部 GPU 合成 | 引擎内部 | 不在本仓 |
  - 鸿蒙 `applyStateJson` 虽也无条件重置 `lastStateAtMs`，但**没有「用旧
    快照重复推送」的路径**（本地 100ms timer 只读 `positionNowMs()`，
    不写基准）→ 无抽搐。
  - Windows 不在 `NativePlayerGating.supportedPlatforms`（仅
    `android`/`ohos`）→ 走 Flutter 弹幕层，已值去重。

#### 三、顺带：日志噪音

- [x] `track-list` 空表误报 20+ 条（真机日志）：
  ```text
  [mpv] track-list 解析无结果（结构不符？）: {"video":[],"audio":[],"subtitle":[]}
  ```
  起播早期轨道表本来就是空的（正常状态）。改为只在「**有轨道数据但
  解析不出 id**」时才报警（`hasRawTracks` 守卫）。
- [x] 测试：新增 `danmaku_speed_test.dart` 19 项（withRelated 移除、
  match 重试、候选上限、setClock 去重、日志噪音、**全平台覆盖矩阵**）。

### Phase 2.39：MPV 字幕延迟改用原生 `sub-delay`（1.5.40+620）

> 起因：用户问「mpv 的 sub-delay 会更好吗」。排查确认：**明显更好**，
> 而且是当前实现所有痛点的直接解药。

#### 旧实现（重写字幕文件）的四个痛点

```dart
// _reloadSubtitleForDelay 全流程
text = await service.fetchSubtitleText(...)    // ① 重新下载整份字幕
final path = await SubtitleDelayFile.write(...) // ② 改写时间轴 + 写临时文件
await _loadSubtitleFileIntoPlayer(path);        // ③ sub-add 新轨
```

面板滑杆是 **±5000ms / 步进 100ms**——拖一次跨 100 格，每格都可能触发
完整三步流程。

| 痛点 | 后果 |
|---|---|
| ① 三步流程 | 拖滑杆要**等好几秒**才生效 |
| ② 位图字幕（PGS/VobSub） | **完全无法改写**（二进制）→ 延迟彻底失效 |
| ③ 每次 `sub-add` 新轨 | 连续拖动**堆积多条临时轨** |
| ④ 归零重新下载原轨 | **黑屏一瞬** + 每次都有网络往返 |

#### 对比

| 维度 | 旧（重写文件） | `sub-delay` |
|---|---|---|
| 生效延迟 | 几秒 | **立即** |
| 精度 | 受 SRT/ASS 文本格式限制 | **毫秒级** |
| 位图字幕 | **失效** | **正常生效** |
| 连续拖动 | 堆积临时轨 | 只改一个数值 |
| 网络依赖 | 每次往返 | **零网络** |
| 归零 | 重新下载（黑屏） | 属性归零 |
| ASS 动画 | 可能影响 `\move`/`\fade` 相对时序 | **完全不碰字幕内容** |

#### 改动

- [x] **符号方向已对齐**：面板「正=晚显示」（`subtitle_style_panel.dart:51`）
  与 mpv `sub-delay`（正值=延后）**同向**，直接 `delayMs / 1000` 映射
  （mpv 单位是**秒**，浮点）。
- [x] 新增 `_applyMpvSubtitleDelay(int delayMs)`：写 `sub-delay` +
  打日志；切轨窗口内跳过（618 的叠加重建保护）。
- [x] `_onSubtitleDelayChanged`：MPV 分流到 `sub-delay` 并 **early-return**
  （不再走重写文件流程）；其他引擎保留。
- [x] `_applySubtitleStyle` 的 MPV 分支**并入 `sub-delay`**——切轨后
  mpv 重建字幕链，`sub-scale`/`sub-pos`/`sub-delay` 一次落全（比单独
  调用更省）。
- [x] `_onSubtitleStyleReset`：MPV 只写 `sub-delay=0`，**不再重新下载
  原轨**（`_restoreActiveSubtitleSource` 仅非 MPV 执行）。
- [x] `_selectEmbySubtitle`：MPV 不再走 `_maybeApplySubtitleDelay`
  （延迟由切轨窗口结束后的 `_applySubtitleStyle` 补写）。
- [x] **其他引擎保持现状**：核实 MDK（`third_party/fvp`）、media_kit、
  Erika **均无等价延迟属性**（全仓搜索零命中），仍走重写文件方案
  （`_reloadSubtitleForDelay` / `_restoreActiveSubtitleSource` 保留）。
- [x] 测试：新增 `mpv_subtitle_delay_test.dart` 14 项（符号方向、属性写入、
  分流 early-return、切轨落全、归零不重下载、其他引擎保留）。

### Phase 2.40：弹幕位置统一数据源 + 弹幕无效重绘优化 + 字幕 clamp 修正（1.5.41+621）

> 起因：用户「HIMI 字幕还是起播后好久才出现；安卓 MPV 字幕还是跳动」，
> 随后澄清「我说错了，不是字幕，是**弹幕**跳动」，并追问
> 「MPV 字幕位置改用像素更好吗，适用所有类型字幕吗」「位置也用
> sub-delay 不行吗」，最后明确「位置还是走 sub-pos（百分比，
> clamp(0, 100)）；前面提到的弹幕问题一起做」。

#### 一、弹幕跳动：统一位置数据源（真根因）

- [x] **619 只拦住了「同一份快照」，没拦住「两条数据源互相打架」**：
  `positionMs` 有**两条写入路径**：
  | 路径 | 来源 | 频率 | 特性 |
  |---|---|---|---|
  | A（事件） | `media_kit` `player.stream.position` → `_emit('time-pos/full')` → Dart `round(v*1000)` | 高频 | 走 **Stream/EventChannel（异步）** |
  | B（轮询） | `pollState()` → `positionMs: _positionMs`（**会话缓存字段**） | 500ms | **同步直读** |

  事件异步投递、轮询同步读取 → Dart 侧 `_positionMs` 在 `X` 与 `X±几十ms`
  之间**反复横跳** → 619 的「值去重」拦不住（值每次不同）→ `setClock`
  反复重锚 → 弹幕跳动。
- [x] **修法（统一数据源）**：`pollState()` 改为**直读 mpv 实时属性**
  `time-pos`（与事件路径同一个源头），轮询与事件从此给出**同一个值**，
  横跳消失。安卓 + Windows 同步修。属性读不到时回落缓存（不阻塞播放）。
- [x] 顺带：修 618 遗留的重复/错位 `@override`（Windows `_selectTrackNoLock`）。

#### 二、弹幕 `update()` 无效重绘优化

- [x] **根因**：`update()` 每 200ms 被 `applyState()` 调用一次（Dart 快照
  节拍），旧实现**无条件** `invalidate()`；叠加 Choreographer 帧循环后
  实际重绘频率高于 60fps，浪费绘制预算、加剧视觉抖动（4K60 解码吃紧时
  更明显）。
- [x] **修法**：加内容签名（条数 + 首尾 `timeMs`，覆盖「窗口滑动/换集/
  开关弹幕」三类变化），只在 `visibilityChanged || contentChanged` 时
  `invalidate()`。

#### 三、MPV 字幕位置：统一 `sub-pos` + `clamp(0, 100)`

- [x] **权威依据（mpv manual）**：
  - `--sub-margin-y`：*vertical margins of **unstyled text subtitles*** →
    **对 ASS 无效**（ASS 自带 `[V4+ Styles]` 定位）。
  - `--sub-pos`：*vertical position in **% of screen height*** + *Warning:
    Text subtitles may be **cut off** if the value is above 100* +
    *This affects **ASS subtitles as well**.*
  - `--sub-delay`：*Delays primary subtitles by `<sec>` seconds.* → **只改
    时间轴**，不能改位置（用户问「位置也用 sub-delay 不行吗」→ 不行）。
- [x] **决策：位置统一走 `sub-pos`（百分比）**，不按类型分流。
  理由：`sub-pos` 对**所有类型**（SRT/ASS/位图）都生效，行为一致；
  若按类型分流（SRT 用 `sub-margin-y`）会让同一滑杆在不同字幕上表现
  不一致，且 ASS 分支仍需回退 `sub-pos`，复杂度不划算。
- [x] **相对 v1.5.40 的唯一修正**：`clamp(0, 150)` → `clamp(0, 100)`。
  手册警告 >100 文本字幕会被 libass **裁切**；旧值允许到 150 是越界。
  位图字幕不受影响（`sub-pos` 对其本就无效），行为与 v1.5.40 一致。
- [x] **位图字幕面板保持可调**：曾尝试把 `_erikaActiveSubtitleIsBitmap`
  扩展到 MPV，但 `subtitleStyleDisabled` 是**整段禁用**（大小/位置/延迟
  三行全没），而 `sub-delay` 对位图**有效** → 会禁掉「延迟可调」。
  已回退，**只限 Erika**（MPV + 位图：三项仍可拖，位置/大小无效但无害，
  延迟有效）。
- [x] 测试：`mpv_subtitle_position_split_test.dart` 17 项（统一 sub-pos、
  clamp 0~100、delay 与位置互不替代、位图面板保持可调、
  弹幕 update 无效重绘优化、MDK/Erika 路径未受影响）。


### Phase 2.41：房间模式观众权限 + 指示器视频区定位（1.5.42+622）

> 起因：用户要求「房间模式 MPV 原生播放器非房主成员不允许控制播放/暂停
>（包括手势）、切集、换资源和拖进度；非房主成员隐藏播放/暂停、切集和
> 分享房间控件；手势显示控件和加载指示器也应该在视频区域，横竖屏都垂直
> 居中于视频画布；房主所有成员都应该可以手势调节音量和亮度」，补充
> 「资源面板观众也不可点击播放、切换」。

#### 一、排查结果（安卓 vs 鸿蒙差异大）

| 项 | 安卓 | 鸿蒙 |
|---|---|---|
| 双击/长按/横拖手势 | ✅ 有 `canControl` | ✅ 有 |
| **纵拖（音量/亮度）** | ❌ 被 `canControl` 拦 | ❌ 被拦 |
| **播放/暂停按钮** | ❌ **无检查** | ✅ `TransportGlyph(canControl)` |
| **上一集/下一集** | ❌ **无检查** | ✅ 参数已传 |
| **进度条 seek** | ❌ **无检查** | ❌ 无检查 |
| **资源行点集** | ❌ **无检查** | ✅ `if (!roomIsHost) return` |
| **Dart 命令路由** | ❌ **无守卫** | ❌ 同 |
| **分享按钮（观众）** | ❌ 观众也显示 | ❌ 同 |
| **播放/切集按钮（观众）** | ❌ 不隐藏 | ❌ 只置灰不隐藏 |
| **指示器定位** | ❌ 全屏居中 | ❌ 全屏居中 |

#### 二、修复

- [x] **① Dart 命令白名单（最后一道防线）**：新增
  `PlayerScreen.isPlaybackControlCommand`（9 类播放控制）+ 在
  `_handleNativeUiCommand` 开头守卫。即使原生按钮漏守卫也拦得住。
  - 拒绝：`TogglePlay` / `SeekTo` / `SeekRelative` / `SelectEpisode` /
    `SelectVersion` / `RemoveResourceEpisode` / `SetSpeed` /
    `SwitchEngine` / `ShareRoom`
  - 放行（本地设备类）：`SetVolume` / `RequestBack` / `RequestExit` /
    `ToggleResourcePanel` / `ToggleResourceGroup` / `ToggleResourceSeason` /
    `OpenResourceSearch` / `ToggleDebug`
- [x] **② 安卓按钮层**：`configureTransportListeners` 的 prev/play/next
  各加 `if (!lastState.canControl) return@setOnClickListener`；进度条
  `onCommit` 加守卫并**回弹到权威位置**（否则滑杆停在观众拖到的位置）；
  资源行点集加守卫。
- [x] **③ 观众隐藏控件（`INVISIBLE` 占位，布局不塌）**：
  - 安卓：分享、播放/暂停、上一集、下一集
  - 鸿蒙：分享（`Visibility.Hidden`）、`TransportGlyph` 新增 `visible` 参数
    （prev/play/next 传 `canControl`）
- [x] **④ 指示器在视频区内居中**：
  - 安卓：`paintVerticalBar` 从 `CENTER_VERTICAL`（全屏）改
    `TOP` + `(videoAreaHeight() - barH) / 2`；新增
    `positionBufferingInVideoArea()`（加载转圈，显示时按当前视频区重算，
    转屏/分栏自动跟随）
  - 鸿蒙：竖条与加载转圈的容器 `.height(this.videoH > 0 ? this.videoH : '100%')`
- [x] **⑤ 音量/亮度手势对所有人开放**：`onScroll`（安卓）/
  `onPanUpdate`（鸿蒙）只保留 `locked` 检查；**横拖 seek** 仍单独检查
  `canControl`（seek 是播放控制）。
- [x] 测试：新增 `room_audience_permission_test.dart` 18 项（白名单 9 类
  拒绝 + 8 类放行、安卓三处按钮守卫、进度条回弹、资源行守卫、
  观众隐藏、指示器视频区定位、手势权限、鸿蒙进度条与显隐）。

### Phase 2.42：鸿蒙画布自适应 + 手势指示器/柱条对齐 Flutter（1.5.43+623）

> 起因：用户「鸿蒙开房间资源面板未隐藏时画布铺满拉伸了，应该是自适应
>（上下有黑边）才对，当隐藏资源面板再显示资源面板后画布又正常自适应了；
> 前一轮改的手势图标还是没变化，播放/暂停的手势图标不在视频画布中心，
> 音量和亮度的手势进度滑杆也不在画布左右两侧，而且滑杆样式不对，应该
> 和 flutter 的一样」。

#### 一、画布拉伸（核心）

- [x] **根因**：`XComponent.onAreaChange` 在「房间面板**初始就展开**」
  场景可能**早于 Flex 布局完成**（拿到全屏尺寸）→ mpv 按全屏画布合成
  → 画面被拉伸铺满。「隐藏再显示面板」时尺寸**二次变化**、
  `onAreaChange` 正确触发 → 正常自适应。
  **兜底缺失**：`tick()`（250ms）里有 `updateControlsSplit()` 兜底，
  但**没有 surface 尺寸兜底**。
- [x] **修法**：
  1. 新增 `xcWidth`/`xcHeight` 缓存 `onAreaChange` 实测值（vp）；
  2. 新增 `syncSurfaceSize()`：每 tick 把实测值（vp → px）同步给 mpv，
     尺寸未变直接返回（`handleSurfaceChanged` 内部也有
     `prevW !== width` 幂等保护，**双保险**）；
  3. `tick()` 里与 `updateControlsSplit()` 并列调用。

#### 二、手势提示在视频区居中（三处）

- [x] `gestureHint`（双击播放/暂停图标 + 横拖 seek 预览）与长按倍速胶囊
  的容器从 `width('100%') + height('100%')`（**全屏**）改为
  `videoW`/`videoH`（**视频区**）。分栏时不再落到资源面板区域。

#### 三、音量/亮度柱条完整复刻 Flutter

- [x] **旧实现**：单个 `Text("45%")`（48 宽灰底），位置贴边 16vp。
- [x] **新实现**（逐项对齐 Flutter `_buildVerticalBar`）：
  - 竖条本体：**36 宽** · 圆角 **18** · 黑54 底（`#8C000000`）；
  - 三段结构：图标 18（white70）→ 竖排滑杆（`rotate(-90)`，轨道白24%
    + 已填充段 accent + 滑块 12/圆角6）→ 数值 11（white70，**无 % 号**）；
  - 配色：**音量 `#6366F1`（靛蓝）/ 亮度 `#FFD54F`（琥珀）**；
  - 音量图标随百分比切换（`volumeGlyphFor`：0 → off、<50 → down、
    其余 → up）；
  - 定位：容器取视频区尺寸，左右 `20`（音量左/亮度右），上下留白
    `videoH * 0.15`（Flutter 是屏高 15%，这里按视频区高算，分栏后仍在
    画布内）。
- [x] 测试：新增 `ohos_canvas_and_gesture_test.dart` 11 项（缓存字段、
  tick 兜底、幂等短路、vp→px 换算、三处手势提示视频区、竖条 36/18/黑54、
  三段结构、图标切换、配色、15% 定位）。
- [x] 顺带修正 `ohos_rotation_no_black_test` 的一条旧断言（`videoW` 现在
  被手势提示/竖条容器**合法使用**，只断言 `VideoStack` 内不用显式宽度）。

### Phase 2.43：音量/亮度柱条三端样式统一 + 长度 40%（1.5.44+624）

> 起因：用户「音量和亮度柱要如图这样的样式；然后所有播放器这个音量和
> 亮度柱都再缩短点」+ 真机截图（鸿蒙柱条跑到资源面板上、滑块位置错乱）。

#### 一、排查：三端参数差异表

| 项 | Flutter | 安卓 | 鸿蒙（修前） |
|---|---|---|---|
| 宽 / 圆角 / 背景 | 36 / 18 / black54 | 同 | 同 ✅ |
| 图标 / 上边距 | 18 / 12 | 同 | 同 ✅ |
| **图标-轨道间距** | **8** | 8 | ❌ 缺 |
| 轨道粗 / 拇指 | 4 / 6 | 同 | 同 ✅ |
| **光晕半径** | **10** | 10 | ❌ 缺 |
| 百分比字号 | 11 | 11 | 11 ✅ |
| **百分比格式** | 纯数字 | `70%` ❌ | 纯数字 ✅ |
| **长度** | 70% 屏高 | 160dp 固定 ❌ | 70% 视频区高 |
| **位置** | 屏左右 20 | 视频区左右 20 | ❌ **全屏宽** |

#### 二、鸿蒙两处专属 bug

- [x] **① 竖条容器 `width('100%')` 是全屏** → `HorizontalAlign.End`
  （亮度条）贴**全屏右缘**，正好落在资源面板上（真机截图）。
- [x] **② 滑块用 `calc()` 定位** →
  `margin({ left: \`calc(${percent}% - 6vp)\` })`。**ArkUI 不支持
  `calc()`** → 滑块跑到轨道外。

#### 三、修复

- [x] **长度统一 40%**（上下各留 30%，用户要求「缩短点」）：
  - Flutter：`top/bottom: height * 0.30`（旧 0.15 → 70%）；
  - 安卓：`(videoAreaHeight() * 0.4f).toInt()`（旧固定 `dp(160)`）；
  - 鸿蒙：`top/bottom: videoH * 0.30`（旧 0.15）。
- [x] **百分比格式统一为纯数字**：安卓去掉 `%` 后缀
  （`"${percentOf(value)}%"` → `"${percentOf(value)}"`），对齐 Flutter。
- [x] **鸿蒙位置修复**：容器宽度 `'100%'` → `videoW`。
- [x] **鸿蒙滑块定位重写**：弃用 `calc()`，改为轨道
  `.onAreaChange` 实测高度 → `gaugeThumbTop(radius)` 按
  `(1 - ratio) * h - radius` 算 `margin.top`（与安卓自绘同精度）。
- [x] **鸿蒙样式补齐**：图标-轨道间距 8、光晕（20/圆角10/透明度0.25）。
- [x] **加载指示器不再铺满全屏**：622 只改了 `height(videoH)`，漏了
  宽度 → 横屏分栏时水平居中偏右。现宽高**都**取视频区。

### Phase 2.44：鸿蒙画布按视频比例 + 竖条方向 + 安卓手势视频区定位（1.5.45+625）

> 起因：用户「鸿蒙遗留画布拉伸问题怎么解决」「手势音量亮度玻璃柱动画
> 方向反了，是从下往上增长」「安卓 MPV 房间模式的播放/暂停、2 倍速手势
> 图标不在画布中心（现在还是全屏的），音量亮度手势柱也不再画布两侧」。

#### 一、鸿蒙画布拉伸：改「让画布本身就是视频比例」（根治）

- [x] **为什么 623 的 tick 兜底无效**：代码注释早已写明——
  *鸿蒙的 `ohosvk`（Vulkan）是否同样支持运行期重配 swapchain **未知**，
  故先走这条路；若真机仍拉伸，再升级到 vo 重初始化*。真机验证确认
  **ohosvk 不响应运行时 `ohos-surface-size`**，反复写属性无用。
- [x] **根治思路**：不让 mpv 适配画布，而是**让画布本身**就是视频比例。
  XComponent 的物理尺寸即正确比例 → mpv 往里合成时无需缩放 →
  **结构上不可能拉伸**。黑边由外层 Stack 的黑色背景提供。
- [x] **链路打通（此前断了三处）**：
  | 环节 | 修前 | 修后 |
  |---|---|---|
  | mpv 上报 `video-params` | ✅ | ✅ |
  | Dart 解析（含旋转翻转） | ✅ `_lastVideoW/H` | ✅ |
  | **Dart 下发** | ❌ | ✅ `videoWidth`/`videoHeight` |
  | **鸿蒙宿主解析** | ❌ | ✅ `NativePlayerUiState` |
  | **XComponent 布局** | ❌ 撑满 100% | ✅ `videoFitW/H()` |
- [x] **比例算法**（与 mpv `keepaspect` 一致）：
  ```typescript
  videoAspect > areaAspect ? aw : ah * videoAspect   // 宽
  videoAspect > areaAspect ? aw / videoAspect : ah   // 高
  ```
  视频更宽 → 以区域宽为准（上下黑边）；否则以区域高为准（左右黑边）。
  未就绪（0）时返回 -1 → 回落 `'100%'` 撑满（保持旧行为）。
- [x] **视频区实测**：新增 `videoAreaW/H`（`@State`），挂在**视频子节点**
  的 `onAreaChange` 上（不是根 Stack，否则拿到全屏）。
- [x] **Stack 对齐改 Center**：letterbox 黑边需上下/左右**对称**分布
  （旧 `Top` 会把画面顶到上方）。

#### 二、鸿蒙竖条方向反了

- [x] **根因**：旧实现用 `.align(Alignment.Bottom)` —— **ArkUI 的
  `.align()` 只控制组件内容在其绘制区域内的对齐，不定位组件在父 Stack
  中的位置**（AGENTS.md 已记录该坑）。故它跟随外层
  `alignContent: Alignment.Top` 从**顶部往下**长。
- [x] **修法**：改用**容器级** `alignContent`（真正决定子节点位置）：
  ```typescript
  Stack({ alignContent: Alignment.Bottom }) {
    Row().width(4).height(`${percent}%`).backgroundColor(accent);
  }.width('100%').height('100%')
  ```
  与 Flutter `RotatedBox(-1)`（值 0 在底部）/ 安卓
  `trackBottom - filled` 同向。

#### 三、安卓手势图标/柱条不在视频区

- [x] **根因**：两处都用**相对根 FrameLayout（全屏）**的定位：
  - 手势提示 `Gravity.CENTER`（全屏居中 → 横屏分栏时偏右）；
  - 柱条 `Gravity.END`（贴全屏右缘 → 亮度柱落在资源面板上）。
- [x] **修法**：
  - 新增 `positionGestureHintInVideoArea()`：`post{}` 拿 `WRAP_CONTENT`
    实测宽高后按 `videoAreaWidth()/Height()` 算 `leftMargin/topMargin`；
    在 `showHintFor` 里调用（**覆盖双击播放/暂停图标、长按 2 倍速图标、
    横拖 seek 预览、所有文本提示**——它们全走该入口）；
  - 柱条改 `Gravity.START` + 精确 `marginStart`：
    亮度 `videoW - barW - edge`（贴视频区右缘）/ 音量 `edge`（贴左缘）。

#### 四、修掉的 ArkTS 编译错误

- [x] `arkts-no-any-unknown`：`HimiMpvNativeHost.getInstance()` 返回值被
  推断为 any → 改为 `HimiMpvNativeHost.getInstance().state.videoWidth`
  （显式 `number`）。
- [x] `Property 'videoWidth' does not exist on type 'HimiMpvNativeHost'`：
  字段一度加错类。正确位置是 **`NativePlayerUiState`**（状态快照类，负责
  `update()` 解析），`HimiMpvNativeHost` 通过 `readonly state` 暴露。

- [x] 测试：新增 `gauge_direction_and_video_fit_test.dart` 13 项；更新
  4 条旧断言（竖条结构变长、XComponent 不再撑满、Stack 对齐改 Center）。

### Phase 2.45：鸿蒙画布比例链路补齐（video-params 读不到）（1.5.46+626）

> 起因：用户「鸿蒙进房间初始播视频：画布还是拉伸的」——625 已实现
> `videoFitW/H()` 按比例布局，但真机仍拉伸。

- [x] **根因（625 的链路只通了一半）**：`_lastVideoW/H`（真正下发给
  鸿蒙的值）**恒为 0**。原因：
  - `_lastVideoW/H` 只在 `_parseVideoParams` 里赋值；
  - 而 `video-params` 在鸿蒙上是 **NODE 属性**，`getPropertyString`
    返回空串（代码注释 588 已记录）→ `_parseVideoParams` **永不触发**；
  - → `videoFitW()` 返回 -1 → XComponent 回落 `'100%'` 撑满 → 拉伸。
- [x] **修法**：用 `pollState` 的 `videoWidth`/`videoHeight` 兜底赋值。
  这两个值来自鸿蒙的 `width`/`height` **标量属性**（可读），
  `hasVideoFrame`（588）早就用它做「首帧已出」判据，只是没同步给
  `_lastVideoW/H`：
  ```dart
  if ((state.videoWidth ?? 0) > 0 && (state.videoHeight ?? 0) > 0) {
    _lastVideoW = state.videoWidth!;
    _lastVideoH = state.videoHeight!;
  }
  ```
  加 `> 0` 守卫避免 0 覆盖有效值。
- [x] 测试：新增 `video_aspect_chain_test.dart` 9 项（鸿蒙用 width/height
  标量属性、Dart 兜底赋值含守卫、下发/接收/布局全链路、`videoFitW/H`
  缺失时返回 -1）。

### Phase 2.46：鸿蒙 letterbox 尺寸镜像到 @State（初始拉伸的真根因）（1.5.47+627）

> 起因：用户「鸿蒙进房间（面板初始展开）：还是拉伸画面了，**只有点击
> 隐藏资源面板后再显示资源面板后画面才正常**」。

- [x] **根因（ArkUI 依赖收集机制）**：`build()` 里写
  `this.videoFitW()`——**方法体内**的 `@State`/宿主字段读取**不进
  ArkUI 细粒度依赖集** → 视频宽高到达后**不触发重绘** → XComponent
  停留在 `'100%'`。
- [x] **为什么「隐藏再显示面板」就正常**：`roomPanelShown`（@State）翻转
  引起**整树重建**，顺带重算了尺寸——不是依赖生效，是巧合。
- [x] **本文件已有三处同款记录**（都是同一个坑）：
  - 2802 行：播放/暂停图标「不能藏进方法调用——方法体内的读取不进
    ArkUI 细粒度依赖集……隐藏再现才更新」；
  - 299/312 行：控件状态「显式复制到 @State 才能保证同步」；
  - 加载指示器（589）：「宿主字段不在观察链上，必须镜像到 @State」。
- [x] **修法**：
  1. 新增 `@State fitVideoW/fitVideoH`（初值 -1）；
  2. 新增 `refreshVideoFit()`：调 `videoFitW/H()` 后**比对再赋值**
     （防无效重绘）；
  3. `build()` 改**直读** `@State`：
     `.width(this.fitVideoW > 0 ? this.fitVideoW : '100%')`；
  4. 三处触发：`tick()`（250ms）/ `videoArea` 的 `onAreaChange` /
     `syncFromHost()`——覆盖「视频宽高到达 / 分栏变化 / 转屏 / 快照推送」。
- [x] 测试：新增 `ohos_video_fit_state_mirror_test.dart` 6 项；更新 4 条
  旧断言（`videoFitW()` → `fitVideoW`）。

### Phase 2.47：鸿蒙 RTM 接入（声网 RTM ArkTS SDK）（1.5.48+628）

> 起因：鸿蒙房间模式此前走 `UnsupportedRtmBackend`（`createRtmBackend` 把
> `ohos` 归入不支持平台），无法创建/加入房间。

#### 一、SDK 可行性验证（阶段 0，先做后写）

- [x] **SDK 存在**：`RTM_ArkTS_SDK_for_HarmonyOS_v2.3.0.zip`（10MB）
  → 解压得 `AgoraRtmSDK.har`（5.2MB），包名 `@shengwang/rtm-full`。
- [x] **编译兼容**：`compatibleSdkVersion: 12`（项目 26，向下兼容）；
  仅 `arm64-v8a`（鸿蒙设备均为该架构，已确认接受）。
- [x] **API 完整性**：14 个 `RtmBackend` 方法全部有对应 SDK API，
  无需降级。

#### 二、8 个鸿蒙专属坑（全部靠分阶段验证暴露）

| # | 错误 | 根因 | 修复 |
|---|---|---|---|
| 1 | `Bytecode HARs not supported when useNormalizedOHMUrl is not true` | 声网 `.har` 是 **bytecode HAR**（`metadata.byteCodeHar: true`） | `build-profile.json5` 开 `useNormalizedOHMUrl` |
| 2 | `Schema validate failed` | 该字段**不在** `products` 顶层 | 放 `products[].buildOption.strictMode` |
| 3 | `build-profile.json5 does not comply with the schema` | 插件模块用了 `appTasks` | 改 `harTasks`（har 模块专用） |
| 4 | `arkts-no-any-unknown`（循环变量/Map 回调） | ArkTS 禁 any | 补显式类型 + `Array.from(map.keys())` 替代 `forEach` |
| 5 | `Cannot find module '@shengwang/rtm-full'` | **entry 的依赖不传递到 har 模块** | 插件 `oh-package.json5` 自己声明 |
| 6 | `Cannot find name 'MethodChannel'` | 漏导入 | 补 import |
| 7 | `Fetch local file package error` | `file:` 路径**相对 `ohos/` 目录** | `../../../ohos/entry/har/...` |
| 8 | `Expected 0 type arguments` | 鸿蒙 Flutter 的 `call.argument(key)` **不带泛型** | 改 `(call.argument(k) as string)` |

#### 三、SDK API 实测修正（对照 `.d.ets` 声明，避免编译期才发现）

| 项 | 直觉写法 | 实测签名 |
|---|---|---|
| `RtmError` 构造 | `new RtmError('msg')` | `(operation, errorCode, reason)` **三参** → 改用 `Error` |
| `getChannelMetadata` 响应 | `resp.metadata` | **`resp.data`** |
| `setChannelMetadata` 响应 | `resp.metadata.majorRevision` | **无该字段**（只有 channelName/channelType） |

#### 四、实现

- [x] **`ohos/entry/har/AgoraRtmSDK.har`**：SDK 入库（5.2MB）。
- [x] **`ohos/entry/oh-package.json5`**：声明 `@shengwang/rtm-full`。
- [x] **`ohos/entry/src/main/module.json5`**：补 `GET_NETWORK_INFO` 权限。
- [x] **`plugins/himi_ohos_rtm/`**（项目内插件，与 `himi_windows_rtm` 同构）：
  - `lib/himi_ohos_rtm.dart`：MethodChannel + EventChannel 封装；
  - `ohos/src/main/ets/RtmManager.ets`：SDK 封装（14 个方法 + 事件映射）；
  - `ohos/src/main/ets/HimiOhosRtmPlugin.ets`：插件入口；
  - `ohos/oh-package.json5`：**自己声明 SDK 依赖**（不传递）；
  - `ohos/hvigorfile.ts`：`harTasks`；
  - `ohos/src/main/module.json5`：`type: har`。
- [x] **`lib/services/rtm/ohos_rtm_backend.dart`**：Dart 后端，与
  `WindowsRtmBackend` 同构（含订阅失败 500ms 重试、查询失败保留上次值）。
- [x] **`rtm_backend_factory.dart`**：`ohos` 分支返回 `OhosRtmBackend`
  （不再 `Unsupported`）；macOS/Linux 仍降级。
- [x] **Presence 事件映射**：SDK 枚举 `REMOTE_JOIN_CHANNEL=3` /
  `REMOTE_LEAVE_CHANNEL=4` / `REMOTE_TIMEOUT=5` → 字符串
  `join`/`leave`/`timeout` → Dart 枚举。
- [x] 测试：新增 `test/services/rtm/ohos_rtm_backend_test.dart` 20 项
  （SDK 配置、协议一致性、工厂路由、SDK API 用法、后端行为对齐 Windows）。

#### 五、真机事故（见 Phase 2.48）

首次接入打包成功、CI 双绿，但真机**启动即闪退**。根因与改造详见下一节。

### Phase 2.48：鸿蒙 RTM 改 NAPI 直连（绕开 bytecode HAR）（1.5.49+629）

**事故**：1.5.48+628 打包成功、CI 双绿，但真机**启动即闪退**。

真机日志（用户提供 hilog）：

```
com.himi.himi_syncwatch is about to exit due to RuntimeError
Error type: ReferenceError
Error message: Cannot find module 'ets/entryability/EntryAbility',
               which is application Entry Point
```

**根因链**（与 RTM 业务逻辑无关，是构建配置与工具链的兼容性问题）：

| 环节 | 事实 |
|---|---|
| 1 | `@shengwang/rtm-full` 是 bytecode HAR（`metadata.byteCodeHar: true`） |
| 2 | hvigor **硬性校验**：bytecode HAR 必须开 `useNormalizedOHMUrl: true` |
| 3 | 该字段**只能项目级**开（模块级 schema 无此字段，已核 schema） |
| 4 | 开启后改变**全项目** OHM URL 解析规则 |
| 5 | **Flutter-OH 工具链完全不处理该开关**（`flutter_tools/lib/src/ohos/` 零命中） |
| 6 | `pkgContextInfo.json` 里 `entry` 的 `entryPath` 是**目录** `src/main/`（其他包都是 `index.ets` 文件），精确解析模式下 `ets/entryability/EntryAbility` 解析失败 → 启动崩 |

`entryPath` 对照（实测 `ohos/entry/build/.../pkgContextInfo.json`）：

| 包 | entryPath |
|---|---|
| `himi_mpv_ohos` | `index.ets` ✅ |
| `@ohos/flutter_ohos` | `index.ets` ✅ |
| **`entry`（应用本体）** | **`src/main/`**（目录）❌ |
| `@shengwang/rtm-full` | `Index`（无扩展名）⚠️ |

**此前的错误结论（已更正）**

第一轮排查曾判定「`.so` 已 stripped、符号为 0、无法 NAPI 封装」，据此认为
bytecode 是死结。**这个结论是错的**——根因是**本机没有 `readelf` / `nm` /
`objdump`**，命令失败被误读成「没有符号」。改用鸿蒙 SDK 自带的
`$OHOS_BASE_SDK_HOME/26.0.0/native/llvm/bin/llvm-readelf` 重新验证：

| 项 | 实测结果 |
|---|---|
| 动态符号总数 | **427** |
| 已定义导出函数 | 13（`createAgoraRtmClient` / `getVersion` / `getErrorReason` …） |
| NAPI 注册 | `napi_module_register`（UND）+ `napi_define_properties` |
| `nm_modname` | **`agora-rtm-sdk`**（从 `.rela.dyn` 重定位 addend 解出） |
| `nm_register_func` | `0x4aff28` → 调用 `napi_define_properties` |
| `.rodata` 导出名 | 49 个 API **全部存在** |
| NEEDED | `libc.so` / `libaosl.so` / `libace_napi.z.so` / `libhilog_ndk.z.so` … |

**关键洞察**：`ets/modules.abc` 只有 41KB，里面唯一关键字符串是

```
@normalized:Y&&&libagora-rtm-sdk.so&
```

即 ArkTS 层原本就是 `import ... from 'libagora-rtm-sdk.so'`，`.abc` 只是
编译后的空壳，**真正的实现 100% 在 `.so`**。所以不需要反编译 `.abc`，
直接绕过 bytecode 本身即可。

**项目内已有先例**：`mpv.har` 就是这么做的，且已在鸿蒙版稳定运行：

```ts
// plugins/himi_mpv_ohos/ohos/hars/mpv.har → src/main/ets/MpvLib.ets
import libmpv from 'libmpv_wrapper.so';
```

命名规则完全吻合：`libmpv_wrapper.so` → `nm_modname = mpv_wrapper`；
`libagora-rtm-sdk.so` → `nm_modname = agora-rtm-sdk`。

**改造方案（NAPI 直连）**

| # | 动作 |
|---|---|
| 1 | 从 `AgoraRtmSDK.har` 提取 `libagora-rtm-sdk.so`（11.6MB）+ `libaosl.so`（782KB）→ `plugins/himi_ohos_rtm/ohos/libs/arm64-v8a/` |
| 2 | 提取 `src/main/cpp/types/libagora-rtm-sdk/index.d.ts`（766 行，49 个 API 签名）+ 自建 `oh-package.json5` |
| 3 | 插件 `oh-package.json5` 声明 `"libagora-rtm-sdk.so": "file:./src/main/cpp/types/libagora-rtm-sdk"`，**移除** `@shengwang/rtm-full` |
| 4 | 改写 `RtmManager.ets`：`import { ... } from 'libagora-rtm-sdk.so'`，用 `instanceId` 调 NAPI |
| 5 | entry **不**声明 `@shengwang/rtm-full`；`useNormalizedOHMUrl` 保持 `false` |

**API 映射（一对一，业务逻辑零改动）**

| `RtmManager` 方法 | 原 SDK（bytecode） | NAPI（直连） |
|---|---|---|
| `initialize` | `new RtmClient(config)` | `createRtmClient(config)` → `instanceId` |
| `attachListeners` | `client.addEventListener(name, cb)` | `addEventListener(id, name, cb)` |
| `login` | `client.login(token)` | `login(id, token)` |
| `logout` | `client.logout()` | `logout(id)` |
| `subscribe` | `client.subscribe(ch, opts)` | `subscribe(id, ch, opts)` |
| `unsubscribe` | `client.unsubscribe(ch)` | `unsubscribe(id, ch)` |
| `publish` | `client.publish(ch, msg, opts)` | `publish(id, ch, msg, opts)` |
| `getOnlineUsers` | `client.presence.whoNow(...)` | `whoNow(id, ch, 1, opts)` |
| `setChannelMetadata` | `client.storage.setChannelMetadata(...)` | `setChannelMetadata(id, ch, 1, data, opts)` |
| `getChannelMetadata` | `client.storage.getChannelMetadata(...)` | `getChannelMetadata(id, ch, 1)` |
| `release` | `client.release()` | `releaseRtmClient(id)` |

> `RtmChannelType.MESSAGE = 1`（从 `RtmBase.d.ets` 确认）。

**顺带修掉的 628 遗留 bug**：`getOnlineUsers` / `getChannelMetadata` /
`setChannelMetadata` 三个 case 直接 `result.success(data)`，返回的 Map 没有
`ok` 字段，而 Dart 侧 `_invoke` 用 `r['ok'] == true` 判定 → **一律误判为失败**
（在线人数永远走 `_lastOnlineCount` 兜底、房间元数据永远 `storage_null`）。
现已统一包成 `{ok: true, value/metadata/updatedAt}`，并加测试锁死。

**待真机验证（需声网 App ID）**

- [ ] 安装后**不闪退**（`useNormalizedOHMUrl: false`）。
- [ ] 创建房间成功（`createRtmClient` + `login` + `subscribe`）。
- [ ] 鸿蒙创建房间 → 生成房间码/二维码。
- [ ] Android 加入鸿蒙房间 / 鸿蒙加入 Android 房间（消息 + Presence + 同步控制）。
- [ ] 连续进出房间 10 次无泄漏。

### Phase 2.49：Windows 切引擎闪退 + 鸿蒙选图支持（1.5.51+631）

> 起因：用户反馈「windows 版现在切换引擎会闪退」，随后要求把此前
> 讨论的鸿蒙选图改造「一起做」。

#### 一、Windows 切换引擎闪退（回归，根因在 618）

**现象**：Windows 上**从 MPV 切出去**（MPV → MDK/Erika），**点击即闪退**
（进程直接退出，Dart 层 try/catch 抓不到）。

**根因链（全部可从源码验证）**：

| # | 事实 |
|---|---|
| 1 | 618 给 Windows 设了 `async: false`（唯一 Windows MPV 行为变更；此前是默认 `true`） |
| 2 | `async: false` → media_kit 走**同步 FFI**：`mpv_set_property_string(ctx,…)` / `mpv_command(ctx,…)`，**直接解引用 ctx，无有效性检查** |
| 3 | media_kit `Player.dispose()` 内部顺序：`NativeReferenceHolder.remove(ctx)` → **`stop()`** → 才 `disposed = true` |
| 4 | `stop()` 执行时 `disposed` 仍是 false，`_command` 的守卫 `if (_isClosing \|\| disposed) return;` **放行** → 真的往 ctx 写 |
| 5 | `_disposeOldEngine()` 对 dispose 只加 **2s 超时**；超时后继续创建新引擎，旧 session 仍在后台销毁 |
| 6 | 第 4+5 叠加 → 同步 FFI 访问已释放内存 → **段错误** |

**为什么只有 Windows**：

| 平台 | `async` | 结果 |
|---|---|---|
| Windows | `false`（618 改） | ❌ 同步 FFI 解引用悬垂 ctx |
| Android | `false`（618 改） | ⚠️ 同风险但未观察到崩溃 |
| 鸿蒙 / macOS | 默认 `true` | ✅ 不崩 |

**修复（方案 C：只回退 Windows 的 async，保留切轨加速）**：

- [x] `himi_mpv_windows.dart`：删除 `async: false`（回退默认 `true`，
  命令走 `mpv_command_async` **入队**，由 libmpv 内部串行处理，dispose 安全）。
  **保留** `_selectTrackNoLock`（跳过 media_kit 全局 `static Lock`），
  切轨仍比 618 之前快。
- [x] `player_screen.dart`：`_disposeOldEngine` 超时 **2s → 4s**（Windows
  销毁要依次释放 libmpv ctx、等 `MPV_EVENT_SHUTDOWN`、再 `destroySurface`
  销毁 HWND；2s 在慢机器上易超时）。
- [x] Android 保持 `async: false`（未观察到同类崩溃，保留 618 加速）。
- [x] 测试：`mpv_track_switch_speed_test.dart` 改为「Windows 必须
  `async: true` + Android 保留 `false`」；新增
  `mpv_async_dispose_safety_test.dart` 8 项（含 dispose 超时 ≥4s 的
  源码断言、注释留档）。

#### 二、鸿蒙选图支持（相册扫码 + 头像上传）

**根因**：`image_picker` **无鸿蒙实现**（`ohos/entry/oh_modules/` 里没有该
插件），导致三处选图全部被硬编码拦截或失效。

| 位置 | 用途 | 631 前 |
|---|---|---|
| `room_menu_button.dart` | 房间码图片解码 | 硬编码 `if (ohos) return null` |
| `room_menu_button.dart` | 扫码按钮分支 | 鸿蒙走 `/scan` 相机页 → 必报错 |
| `server_service_settings_sheet.dart` | 头像上传 | 硬编码拦截 |

**为什么能修（已验证到底层）**：

| 环节 | 验证结果 |
|---|---|
| 二维码解码 | `QrImageDecoder` 是**纯 Dart**（`image` + `zxing2`），零平台依赖 |
| 相册选图 | `file_picker_ohos` 底层是鸿蒙原生 `picker.PhotoViewPicker`（`MIMEType = IMAGE_TYPE`） |
| 返回真实路径 | `FileUtils.openFileStream` 把相册 URI 复制到 `context.cacheDir/file_picker/`，`file.path` 可直接 `File()` 读 |
| 项目先例 | `player_screen.dart` 已在用 `FilePicker.platform.pickFiles` 选字幕 |

**实现**：

- [x] **新增 `lib/utils/gallery_picker.dart`**：统一封装
  - Android / iOS / Windows → `image_picker`（保留 `maxWidth/maxHeight` 缩放）
  - 鸿蒙 → `file_picker_ohos`（`FileType.image`）
  - 产出 `GalleryImage { path, name, readAsBytes(), isPng }`
- [x] `room_menu_button.dart`：解除鸿蒙拦截，与 Windows 同走相册；
  按钮文案/图标按平台自适应（Windows/鸿蒙 = `image_outlined` +「从相册选图」，
  Android/iOS = `qr_code_scanner` +「扫码加入」）。
- [x] `server_service_settings_sheet.dart`：解除头像拦截，改走 `GalleryPicker`，
  MIME 判断改用 `GalleryImage.isPng`（兼容鸿蒙缓存文件名）。
- [x] `qr_scanner_screen.dart`：鸿蒙提示改为
  「鸿蒙暂不支持相机扫码，请返回后用「从相册选图」或手动输入房间码」
  （相机扫码仍不支持——`mobile_scanner` 无鸿蒙实现）。
- [x] 测试：新增 `test/utils/gallery_picker_test.dart` 19 项（平台分流、
  取消返回 null、path 判空、isPng 双路判断、三处调用点不再拦截鸿蒙、
  已移除 image_picker 依赖）；`ohos_rtm_backend_test.dart` 追加 3 项
  （鸿蒙取码途径）。

**实现中踩到的两个坑（重要，勿回退）**：

| # | 坑 | 根因 | 修法 |
|---|---|---|---|
| 1 | 鸿蒙调 `FilePicker.platform` 抛 `LateInitializationError` | 主包 `file_picker` 的 pubspec **没有 ohos 平台声明**，`dart_plugin_registrant.dart` 的 ohos 分支只注册了 PathProvider / UrlLauncher，**不会**调 `FilePickerIO.registerWith()`；主包 `_instance` 是 `late` | **直接 import `package:file_picker_ohos/file_picker_ohos.dart`**——它的 `_instance = FilePicker._setPlatform()` 是**静态字段初始化**，ohos 分支直接返回 `FilePickerIO()`，**import 即就绪**。两者底层是同一个 MethodChannel（`miguelruivo.flutter.plugins.filepicker`），链路完整 |
| 2 | `flutter test` 编译失败：`BROWSEINFOA`/`OPENFILENAMEW` 必须 `base`/`final`/`sealed` | `file_picker_ohos` 的 `src/windows/file_picker_windows_ffi_types.dart` 用 `dart.library.io` 条件导入，Linux 测试环境也会命中该实现；Dart 3.9 起 `Struct` 是 `base`，子类必须显式标注 | 给两个类加 `base` 修饰（`base class BROWSEINFOA extends Struct`） |

#### 三、待真机验证

- [ ] **Windows**：MPV ↔ MDK ↔ Erika 反复切换 5 次，不闪退、能继续播放。
- [ ] **鸿蒙**：房间「加入」→「从相册选图」→ 选中含二维码的截图 → 自动填码。
- [ ] **鸿蒙**：设置 → 服务器 → 更换头像 → 从相册选图 → 上传成功。
- [ ] 鸿蒙 RTM NAPI 直连（Phase 2.48 遗留）：启动不闪退、创建/加入房间。

### Phase 2.50：房间同步三连修（鸿蒙消息丢失 + 暂停不同步 + 中途进房）（1.5.52+632）

> 起因：用户连续反馈三个现象——
> ① 「鸿蒙端作为观众，房主暂停，鸿蒙没暂停」
> ② 「鸿蒙作为观众中途进房间，资源列表为空」
> ③ 「中途进房显示房间已解散，但实际没解散」
> 随后追问「windows 也有同样问题」，并指出「win 端没问题」。

#### 一、根因：三个现象其实是**同一个根因**

**消息层（鸿蒙 ArkTS 侧）**：

```typescript
// RtmManager.ets —— 632 前的错误实现
out.set('message', typeof e.message === 'string' ? e.message : '');
```

声网 SDK 的 `MessageEvent.message` 声明是 **`string | Uint8Array`**
（`RtmMessageType.STRING = 1` / `BINARY = 0`，见 `RtmEvent.d.ets`）。
只要 SDK 返回的不是原生 string（BINARY 类型，或跨 NAPI 语言边界的包装），
**内容就被丢成空串**。

后果链：

| 环节 | 结果 |
|---|---|
| ArkTS 输出 `message: ''` | — |
| Dart `jsonDecode('')` | 抛 `FormatException` |
| `catch` 里只打一行日志 | **静默吞掉整条消息** |

于是**所有** RTM 消息失效：`roomInfo`、`join`、`heartbeat`、`syncPlay`、`pause`。

这正好解释三个现象：
- 收不到 `roomInfo` → **资源列表为空**
- 收不到 `roomInfo` → 20s 超时 → **误报房间已解散**
- 收不到 `pause` / `heartbeat` → **房主暂停观众不暂停**

**为什么 Windows 正常**：

```cpp
// rtm_client.cpp:264 —— 按字节取，永远成功
out.message.assign(event.message, event.messageLength);
```

Windows 是 C++ 原生层直接拿指针 + 长度，不存在「类型判断」这一步，
所以同样的 bug 不会显现。

#### 二、逻辑层：三个独立的次生缺陷（即使消息通了也要修）

| # | 缺陷 | 位置 | 后果 |
|---|---|---|---|
| 1 | 心跳因 `state != playing` 停发 | `_startHeartbeat` | 房主一暂停就再无心跳 → 观众收不到 `playing:false` |
| 2 | `if (_syncPaused) return;` 前置 | `_handleHeartbeat` | 刚收到 pause 命令的 3 秒窗口内，心跳的暂停状态被整体丢弃 |
| 3 | 观众从不主动请求 roomInfo | `_scheduleStreamRetry` | 它挂在 `_applyStreamsFromRoomInfo` 末尾 = **必须先收到 roomInfo 才会重请求** → 首次丢失就死循环 |
| 4 | `whoNow == 0` 直接判解散 | `_setupRoomSync` | 刚 subscribe 时 presence 未同步返回 0 是常态（鸿蒙 NAPI 订阅更快，更易踩中） |
| 5 | `_roomInfoTimeout` 仅 10s | `_setupRoomSync` | 覆盖不了退避周期 |

#### 三、修复

**消息层**：

- [x] `RtmManager.ets` 新增 `extractMessageText()`：`string` 直返，
      `Uint8Array` 走 `util.TextDecoder.create('utf-8').decodeToString()`；
      `import util from '@ohos.util'`。
- [x] `rtm_service.dart`：空消息不再静默丢弃，显式记
      「收到空消息（内容丢失），publisher=…」；解析失败日志补 `len` 与前 100 字。

**逻辑层**：

- [x] `_startHeartbeat`：去掉 `state != playing` 守卫，心跳常发；
      暂停时 `rate` 传 `1.0`（避免观众按暂停前倍速外推位置）。
- [x] `_handleHeartbeat`：**播放/暂停状态应用提到所有守卫之前**，
      `_syncPaused` / `_isSyncing` / buffering / seeking 只抑制位置校正。
- [x] 新增 `_startRoomInfoRequestRetry()`：观众进房即主动拉 roomInfo，
      指数退避 1/2/4/8/16s（最多 6 次），收到即停。
- [x] `_setupRoomSync`：`whoNow == 0` 不再判解散（只记日志）；
      `_roomInfoTimeout` 10s → **20s**（覆盖 1+2+4+8=15s 退避周期）。
- [x] `_handleRoomInfo` / `dispose`：清理重请求定时器。
- [x] `sendCommand` / `sendRoomInfo` 新增 `paused` 参数；房主下发真实状态，
      观众起播后 `_pauseAfterAudienceStart()` 立即回到暂停态
      （修「房主暂停时中途进房的观众自顾自播放」）。

#### 四、测试

- [x] 新增 `test/player_core/room_sync_632_test.dart` 19 项：
      消息层（`extractMessageText` 存在 / 不再丢弃非 string / string+Uint8Array
      双路）、Dart 侧空消息不静默、心跳常发、状态应用前置、`paused` 透传、
      主动重请求、不误判解散、超时 20s。

#### 五、待真机验证

- [ ] 鸿蒙观众：房主暂停 → 观众暂停；房主恢复 → 观众恢复。
- [ ] 鸿蒙观众：房主播放中**中途进房** → 资源列表正常、不弹「已解散」。
- [ ] 鸿蒙观众：房主暂停时中途进房 → 观众起播后立即暂停。
- [ ] 反复暂停/播放 3 次，状态始终一致。

### Phase 2.51：房主离线判定加 3 秒复核（防网络抖动误踢）（1.5.53+633）

> 起因：632 打包真机测试后用户反馈「鸿蒙加入房间就自动退出」，补充说明
> 「进房间了，播报也显示进房了，但是几秒就退出了房间」（退回首页，非闪退），
> 房主是 Android。随后追问「windows 会有同样问题吗」「安卓是怎么处理的」。

#### 一、根因：632 修好消息层后暴露的既有隐患

| 时序 | 状态 |
|---|---|
| 632 之前 | 鸿蒙收不到 roomInfo → `_hostUserId` 永远是 `null` → Presence 离线判定被跳过 |
| **632 之后** | roomInfo 能收到了 → `_hostUserId` **首次被真正赋值** → Presence 判定**首次生效** |
| 真机表现 | RTM 网络抖动短暂上报 `remoteTimeout`（房主其实还在）→ 直接弹「房间已解散」→ **1.5s 后 `popUntil` 弹回首页** |

用户看到「播报显示进房了」正说明 roomInfo 已到、`_hostUserId` 已赋值，
精确命中这条路径。**所以这不是新 bug，而是消息修好后浮出的脆弱点。**

#### 二、三端对比：**完全同构，都会中招**

| 维度 | 安卓（官方 `agora_rtm`） | Windows（C++ 插件） | 鸿蒙（NAPI 直连） |
|---|---|---|---|
| `withPresence` | `true`（SDK 默认） | `true`（显式） | `true`（显式） |
| 事件 `type` 传递 | `event.type` 直接是枚举对象 | int 索引 → `values[i]` | ArkTS 字符串 → Dart 枚举 |
| 值语义 | `none=0/snapshot=1/interval=2/join=3/leave=4/timeout=5` | 同 | 同 |
| Presence 判定 | **共享 Dart `player_screen.dart`** | 同 | 同 |
| 误判后行为 | 弹框 + 1.5s `popUntil` | 同 | 同 |

三条路径最终都产出同一个 `RtmPresenceEventType`，判定逻辑**完全等价**。
之所以先由鸿蒙暴露，是**触发概率差异**（鸿蒙后台管控更严 + NAPI 直连
订阅返回更快，更容易踩中 presence 未同步/抖动的窗口），而非逻辑差异。

#### 三、修复（共享 Dart 层，三端同时生效）

- [x] 新增 `Timer? _hostOfflineTimer` 字段。
- [x] Presence 监听：房主 `leave`/`timeout` **不再直接弹解散框**，改为
      `_scheduleHostOfflineCheck()`；房主重新 `join` 则 `_cancelHostOfflineCheck()`。
- [x] 新增 `_scheduleHostOfflineCheck()`：**3 秒后**查 `whoNow`，
      在线 ≥2 人（房主 + 自己）视为抖动、忽略本次事件；否则确认离线才解散。
- [x] 新增 `_cancelHostOfflineCheck()`（带「房主已重新上线」日志）与
      `_clearHostOfflineCheck()`（静默版，解散流程 / dispose 用）。
- [x] `_handleRoomInfo`：`_hostUserId` 赋值排除**空串**与**自己**
      （`hostId != _myUserId`）——若拿到自己的 id，Presence 会把自己的
      leave 当成房主离线。
- [x] `dispose` / `_showRoomDestroyedDialog` 清理定时器（防重复触发）。
- [x] **保留** 1.5s 自动 `popUntil`（用户明确选择「保留自动退出」）。

#### 四、测试

- [x] 新增 `test/player_core/room_host_offline_debounce_test.dart` 13 项：
      Presence 不再直接判解散、房主 join 取消退出、3 秒复核、whoNow 二次确认、
      ≥2 人视为抖动、`_hostUserId` 排除自己、生命周期清理、
      **三端一致性锁**（复核逻辑内不得出现 `Platform.is*` 分支）、
      保留 1.5s 自动退回。

#### 五、待真机验证

- [ ] 鸿蒙观众进房后停留 ≥1 分钟，不因网络抖动被踢。
- [ ] 房主真正退出 → 3 秒后正确弹「房间已解散」并退回首页。
- [ ] 房主短暂断网后恢复 → 不误踢（`join` 取消待执行退出）。
- [ ] 安卓 / Windows 观众同样验证（改动在共享层，三端一致）。

### Phase 2.52：重进房消息流失效（插件静态监听标志未复位）（1.5.54+634）

> 起因：用户反馈「第一次进房正常，再重进房就不行了，会退到首页，人数和
> 播报都正常，但是列表是空的」，补充「房主重开房再邀请观众还是退回首页」，
> 最后要求「windows 也修复相同问题」。

#### 一、根因：插件静态标志 `_listening` 在释放时未复位

```dart
// plugins/himi_ohos_rtm/lib/himi_ohos_rtm.dart（634 前）
static bool _listening = false;

static void _ensureListening() {
  if (_listening) return;      // ← 一旦为 true，永不重新订阅
  _listening = true;
  _eventSubscription = eventChannel.receiveBroadcastStream().listen(...);
}

static Future<void> release() => _invoke('release');  // ← 不复位
```

**完整时序**：

| 步骤 | 状态 |
|---|---|
| 第一次进房 | `_ensureListening()` 设 `_listening = true`，EventChannel 已订阅 → 一切正常 |
| 退出播放页 | `RtmService.dispose()` → `backend.dispose()` → 插件 `release()`：取消 `_eventSubscription`，**但 `_listening` 仍为 true** |
| 第二次进房 / 房主重开房后加入 | `_ensureListening()` 看到 `_listening == true` → **直接 return** → EventChannel 永不重新订阅 |
| 结果 | **消息流 / presence 流永久失效** |

#### 二、为什么「人数和播报正常，列表为空」

| 数据 | 路径 | 是否受影响 |
|---|---|---|
| 在线人数 | `whoNow` **直调** MethodChannel | ❌ 不受影响 |
| 播报消息 | **本地** `_addBroadcastMessage()` | ❌ 不受影响 |
| **资源列表** | `messageStream` → EventChannel | ✅ **完全失效** |
| 房主离线检测 | `presenceStream` → EventChannel | ✅ **完全失效** |

**「退回首页」的真正原因**：消息流失效 → 收不到 roomInfo →
20 秒后 `_roomInfoTimeout` 触发 → 弹「房间已解散」→ 1.5s 后 `popUntil`。
（用户感知为「几秒」，实际是 20s 超时。）

#### 三、影响范围：鸿蒙 + Windows，安卓不受影响

| 平台 | 插件 | 是否有静态 `_listening` |
|---|---|---|
| 鸿蒙 | `himi_ohos_rtm` | ✅ 有 → **受影响** |
| **Windows** | `himi_windows_rtm` | ✅ 有 → **同样受影响** |
| 安卓 | 官方 `agora_rtm` | ❌ 无（每次新建 client）→ 不受影响 |

#### 四、修复

- [x] 两个插件均新增 `_resetListening()`：
      `cancel()` 订阅 → `_eventSubscription = null` → `_listening = false`。
- [x] 鸿蒙 `release()` 末尾调用 `_resetListening()`。
- [x] Windows `release()` 末尾调用 `_resetListening()`，并**移除**原先错误的
      `_ensureListening()`（释放时反而建立订阅是错的，且会掩盖未复位问题）。
- [x] 两个插件的 `_ensureListening()` 增加**订阅有效性自检**：
      `if (_listening && _eventSubscription != null) return;`
      防止「标志为 true 但订阅已被外部取消」的僵尸状态。
- [x] 鸿蒙 `debugReset()` 复用 `_resetListening()`（避免两套逻辑漂移）。
- [x] `RtmService.dispose()` 改用 `unawaited(_backend.dispose())`，
      显式表达「不阻塞同步 dispose」并确保 backend 一定被释放。

> 说明：ArkTS 侧 `RtmManager.release()` 里的 `this.sink = null` **无需改动**
> —— 只要 Dart 侧重新 `listen()`，EventChannel 的 `onListen` 会重新设置
> `eventSink` 与 `manager.setEventSink(...)`，自动自愈。

#### 五、测试

- [x] 新增 `test/services/rtm/rtm_relisten_test.dart` 12 项：
      两插件 `_resetListening` 存在且被 `release` 调用、Windows `release`
      不再调 `_ensureListening`、`_ensureListening` 订阅有效性自检、
      `RtmService.dispose` 调用 backend、回归锁（release 与
      `_ensureListening` 双向配对）。

#### 六、待真机验证

- [ ] 鸿蒙：进房 → 退出 → **再次进房**，资源列表正常、不被踢。
- [ ] 鸿蒙：房主解散重开房 → 邀请同一观众 → 正常进房。
- [ ] Windows：同上两项。
- [ ] 连续进出房 5 次，每次资源列表都正常。

### Phase 2.53：重进房仍失败的真根因（ArkTS sink 被清空）（1.5.55+635）

> 起因：634 打包后真机仍失败——「进房 → 退出 → 再次进房：资源列表空，
> 被踢；房主解散重开房 → 邀请同一观众：还是被踢」。

#### 一、634 的判断不完整

634 只修了 Dart 侧插件静态标志 `_listening` 的复位（**必要但不充分**），
真正的根因在 **ArkTS 侧**：

```typescript
// RtmManager.ets（635 前）—— 问题代码
release(): void {
  if (this.instanceId >= 0) {
    releaseRtmClient(this.instanceId);
    this.instanceId = -1;
  }
  this.sink = null;        // ← 清空了事件出口
}
```

**`initialize()` 开头若已有实例会先调 `release()` 重建 client**，重建后
**没有任何地方恢复 sink**：

```typescript
initialize(appId, userId) {
  if (this.instanceId >= 0) this.release();   // ← 这里把 sink 清成 null
  ...createRtmClient...
  this.attachListeners(id);                    // 只注册 SDK 监听，不设 sink
}
```

于是 `emit()` 里 `if (this.sink !== null)` 恒为假 → **所有事件被丢弃**。

#### 二、为什么 `onListen` 没能救回来

**关键事实**：`rtmServiceProvider` 是普通 `Provider`（非 `autoDispose`），
在 Riverpod 2.x 中**一旦创建就存活到 ProviderContainer 销毁**——不会因为
播放页退出、监听者消失而被回收。

因此真机实际路径是：

| 步骤 | 状态 |
|---|---|
| 第一次进房 | `RtmService` 创建；`_ensureListening()` 订阅 EventChannel → `onListen` 触发 → `setEventSink(cb)` |
| 退出播放页 | `RtmService` **不销毁**（Provider 常驻）；EventChannel 订阅**从未断开** |
| 第二次进房 | 复用同一 `RtmService`；`_ensureListening()` 因 `_listening == true` 直接 return；**`onListen` 不再触发** |
| 结果 | `RtmManager.release()` 清掉的 sink **无人恢复** → `emit()` 全部丢弃 |

也就是说，634 的 `_listening` 复位**根本不会被触发**（`dispose()` 从未调用），
所以 634 对本次现象无效——真正必须修的是 **ArkTS 侧 `sink` 被清空**。

#### 三、现象完全吻合

| 现象 | 原因 |
|---|---|
| 在线人数正常 | `whoNow` **直调** MethodChannel，不经 sink |
| 播报正常 | **本地** `_addBroadcastMessage`，不经 sink |
| **资源列表为空** | roomInfo 走 `emit()` → sink 为 null → 丢弃 |
| **约 20 秒后被踢** | 收不到 roomInfo → `_roomInfoTimeout` → 误判解散 → `popUntil` |

#### 四、修复

- [x] `RtmManager.release()`：**删除 `this.sink = null`**。
      sink 是 Plugin 提供的「事件出口」，与 client 实例生命周期无关；
      只在 Plugin `onDetachedFromEngine`（引擎真正销毁）时清空。
- [x] `HimiOhosRtmPlugin` 新增 `_attachSink()`，由两处调用：
      - `onListen`：Dart 侧首次/重新订阅时挂载；
      - `initialize` 分支：`RtmManager.initialize()` 内部会先 `release()`
        重建 client，重建后兜底重挂。
- [x] `onCancel`：**只清 `eventSink`，不主动清 `manager.sink`**——
      Dart 侧重新 listen 时 `onListen` 会立刻重挂，避免中间窗口丢事件。
- [x] `onDetachedFromEngine`：显式 `manager.setEventSink(null)` + 清 `eventSink`。

#### 五、Windows 不受影响（对照验证）

```cpp
// rtm_client.cpp —— Release 只清 client 指针
void RtmClient::Release() {
  IRtmClient* client = nullptr;
  { std::lock_guard<std::mutex> lock(mutex_);
    pending_.clear(); client = client_; client_ = nullptr;
    storage_ = nullptr; presence_ = nullptr; }
  if (client) client->release();
}
```

`event_sink_` 由 `StreamHandler` 管理，仅在 Dart 侧 `onCancel` 时
`event_sink_.reset()`，**Release 不触碰**。故 Windows 无此缺陷
（634 的 `_listening` 修复对 Windows 仍然有效且必要）。

#### 六、测试

- [x] 新增 `test/services/rtm/rtm_sink_reattach_test.dart` 10 项：
      `release` 不清 sink、`_attachSink` 双点调用、`onCancel` 不清
      `manager.sink`、`onDetachedFromEngine` 才清、Windows 对照验证、
      回归锁（sink 写入点仅 `setEventSink`）。

#### 七、待真机验证

- [ ] 鸿蒙：进房 → 退出 → **再次进房**，资源列表正常、不被踢。
- [ ] 鸿蒙：房主解散重开房 → 邀请同一观众 → 正常进房。
- [ ] 鸿蒙：连续进出房 5 次，每次资源列表都正常。

### Phase 2.54：iOS CI 失败——Erika 上游改名漏改 Apple 分支（1.5.56+636）

> 起因：打 `v1.5.55` 标签后 CI 失败。排查发现 Android / Windows / analyze
> 全部成功，只有 `build-ios` 失败。用户提示「前面遇到过相同问题，好像是换了
> 名字 liberika」。

#### 一、根因：609 轮次漏改了 Apple 分支

上游仓库 `AimesSoft/Erika` 已改名为 **`AimesSoft/liberika`**，旧地址全部
返回 404（实际下载到 9 字节 `"Not Found"`，SHA-256 校验必然失败）。

609 轮次已修过两处：

| 文件 | 609 状态 |
|---|---|
| `android/erika-native.gradle` | ✅ 已改 `liberika` |
| `windows/build_erika_runtime.cmake` | ✅ 已改 `liberika` |
| **`native/prepare_apple_prebuilt.sh`** | ❌ **漏改，仍是旧名** |

CI 报错：

```
Error (Xcode): failed to download Erika prebuilt v0.2.1
❌ iOS 构建失败，15 秒后重试（3/3）
```

#### 二、为什么 Android/Windows 没受影响

| 平台 | 构建时是否下载 Erika 预编译包 |
|---|---|
| Android | ✅ 会下载，但 609 已改好 URL → 成功 |
| Windows | ✅ 会下载，但 609 已改好 URL → 成功 |
| **iOS/tvOS/macOS** | ✅ 会下载，**URL 仍是旧名 → 404 失败** |

#### 三、验证（改前 / 改后）

| 产物 | 旧地址 `AimesSoft/Erika` | 新地址 `AimesSoft/liberika` |
|---|---|---|
| `erika-capi-ios.zip` | ❌ 404 | ✅ **200** |
| `erika-capi-tvos.zip` | ❌ 404 | ✅ **200** |
| `erika-capi-macos-arm64.zip` | ❌ 404 | ✅ **200** |
| `erika-capi-macos-x64.zip` | ❌ 404 | ✅ **200** |
| `erika-capi-macos-universal.zip` | ❌ 404 | ✅ **200** |

**SHA-256 完全一致**（本地 `native_artifacts.properties` 与上游
`SHA256SUMS` 逐项比对，5 个平台全部匹配），因此只需改 URL，无需改校验值。

#### 四、修复

- [x] `native/prepare_apple_prebuilt.sh`：URL 改为
      `https://github.com/AimesSoft/liberika/releases/download/...`，
      并补 609 根因注释（提醒从上游同步时不要回退）。
- [x] 全仓复查：所有 `AimesSoft/Erika/releases/download` 已无残留
      （`homepage` / `repository` 等元数据字段不影响构建，保持原样）。
- [x] 新增 `test/player_core/erika_prebuilt_url_test.dart` 11 项：
      三处下载地址都必须用 `liberika`、不得残留旧下载 URL、Apple 脚本
      保留 SHA 校验、版本清单未变。

#### 五、待验证

- [x] 重新打 `v1.5.56` 标签，确认 iOS job 通过、Release 正常发布。
      （2026-11-08 已验证：五个 job 全绿，Release 产出 3 个 APK + IPA +
      Windows setup/zip。）

### Phase 2.55：Windows 开播闪退 + 房间同步四连修（1.5.57+637）

> 起因：v1.5.56 真机反馈四条——
> ①「退出房间，人数未减」
> ②「win 端一播放就闪退」（事件查看器日志见下）
> ③「房主暂停后再播放，播放指令也要传递」（补充：观众会恢复但很慢）
> ④「观众中途加入后视频左上角标题显示错误或未显示」（补充：安卓不显示、
> 鸿蒙显示内容错）

#### 一、Windows 开播即闪退（最严重）

**事件查看器实证**：

```
错误应用程序: himi_syncwatch.exe  1.5.56.636
错误模块:     libmpv-2.dll  2.0.0.0
异常代码:     0xc0000005（访问违例）
错误偏移:     0x00000000001856fc
```

**定位过程**：下载 CI 的 `windows-libmpv` 产物（`libmpv-2.dll` 125MB），
按段表换算崩溃 RVA（`.text` VMA `0x3ba531000` + `0x1856fc`）后反汇编：

```
00000003ba64bb80 <mpv_render_context_render>:
3ba6b66a8:  movq (%rbx), %rcx
3ba6b66db:  testq %rcx, %rcx
3ba6b66de:  je   ...
3ba6b66ec:  callq ...
```

→ 崩溃点落在 **`mpv_render_context_render + 0x1ab7c`**，即 render context
失效后仍被渲染循环调用。

**根因**：`mpv_output_policy.dart` 里

```dart
if (windows && !userSet) return texture;   // ← Windows 默认 texture
```

Windows 默认走 **texture**（`vo=libmpv` + `VideoController`），必然创建
mpv render context；而 Android/鸿蒙默认 Surface（`gpu-next` + HWND），
根本不创建 render context —— 这解释了「只有 Windows 崩」。

**修复**：Windows 也默认 Surface（与 Android/鸿蒙一致）。
`windows` 参数保留（调用方语义不变），但不再改变默认值；用户仍可在设置里
显式选 texture（`userSet == true` 时尊重配置）。

#### 二、观众中途加入标题不显示/错位

**根因**：`_handleRoomInfo` 起播时**不传 `epIndex`**：

```dart
_playFromUrl(playUrl: playUrl, token: token ?? '');   // ← 无 epIndex
```

而 `_currentEpisodeIndex` 只在 `epIndex != null` 时更新 → 保持 `-1` →
`_currentEpisodeTitle`（`mediaTitleAt`）返回空串 → 原生标题栏空白（安卓）
或沿用旧值错位（鸿蒙）。

**修复**（三处）：

- `sendRoomInfo` 新增 `episodeIndex` 字段；
- 房主 `_broadcastRoomInfo` 带上 `_currentEpisodeIndex`；
- 观众起播改用 `PlayerScreen.resolveRoomInfoEpisodeIndex()`：
  优先显式 `episodeIndex`，旧版房主不带时按 `itemId` / `mediaItemId`
  在列表里反查兜底。

#### 三、房主暂停后再播放，观众恢复很慢

**根因**：房主发 `play` **不带位置**，观众只切状态，随后要等 5s 心跳把
位置硬拉回去 → 观感「恢复很慢」。

**修复**：

- 房主 `_togglePlayPause` 发 `actionPlay` 时带 `position`；
- 观众 `actionPlay` 分支先 `seek` 到该位置再起播。

#### 四、退出房间人数未减

**根因**：观众退出（`dispose`）只 `unsubscribe` + `logout`，**没发 `leave`**；
房主只能靠 Presence 的 `remoteLeaveChannel` 感知，而退订后立即登出，
事件常常来不及投递。

**修复**：`dispose` 里改为串行 `unawaited` 流程——
`sendJoinLeave(leave)` → 等 300ms（RTM 无 ACK）→ `unsubscribe` → `logout`。

#### 五、测试

- [x] `test/services/mpv_output_policy_test.dart`：更新为「Windows 未手动
      设置时默认 Surface」+ 新增「显式选 texture 仍尊重」「decision 是
      nativeSurface」两项。
- [x] 新增 `test/player_core/room_sync_637_test.dart` 12 项：roomInfo 带
      episodeIndex、观众起播传 epIndex、`resolveRoomInfoEpisodeIndex`
      四种输入、房主 play 带位置、观众先 seek 再起播、退出必发 leave 且
      在 unsubscribe 之前、仍会 logout、源码不再强制 Windows texture。

#### 六、待真机验证

- [ ] **Windows**：开播不再闪退（最关键）；显式选 texture 是否仍崩。
- [ ] 观众中途加入：标题正确（安卓 + 鸿蒙）。
- [ ] 房主暂停→播放：观众快速恢复。
- [ ] 观众退出：房主在线人数减少。
- [ ] 连续进出房 5 次。

### Phase 2.56：人数统计根因 + 离线复核二轮 + Windows 换官方 libmpv（1.5.58+638）

> 起因：637 打包后真机反馈——
> ①「房间人数问题仍在，观众退房，人数未减」
> ②「鸿蒙作为观众，房主未播放时加入房间就会自动退出，而房主播放时进入
>   正常」
> ③「windows 播放进了播放器加载会儿就灰屏闪退」（新日志：偏移 0x84e31）
> 另：用户澄清「鸿蒙创建房间刚进就弹解散面板是设备问题，换了鸿蒙设备又
> 正常」——该问题不再处理。

#### 一、人数未减：`totalOccupancy` 语义误用（仅鸿蒙）

**根因**（`RtmManager.ets` 的 `getOnlineUsers`）：

```typescript
const total: number = resp.totalOccupancy;
out.set('count', total !== undefined && total > 0 ? total : ids.length);
```

`totalOccupancy` 是服务端的**累计占用数**，观众离开后不一定立即回落；
而 `userStateList` 是本次查询的真实在线列表。

**三端对照**：

| 平台 | count 来源 | 离开后是否减少 |
|---|---|---|
| **Windows** | `rtm_client.cpp` 的 `event.online_count = count`（回调参数 = 列表长度） | ✅ |
| **安卓** | 官方 SDK 的 `userStateList.length` | ✅ |
| **鸿蒙** | `totalOccupancy` 优先 | ❌ **不减少** |

这解释了为什么只有鸿蒙有问题。637 加的「退出前发 leave」是对的但不充分
——房主收到 leave 后重查人数，拿到的仍是虚高的 `totalOccupancy`。

**修复**：`count` 改用 `ids.length`，不再读 `totalOccupancy`。

#### 二、房主未起播时观众进房被判解散

**根因**：`_scheduleHostOfflineCheck` 单次 `whoNow < 2` 即确认离线。
房主未起播时 presence 可能尚未同步，`whoNow` 只返回观众自己（count=1）
→ 误判；房主播放中进房则因 presence 已就绪而正常。

**修复**：改为**连续两轮**（3s + 3s）都 < 2 才确认解散；
首轮不足时打印日志并再等一轮。

#### 三、Windows 灰屏后闪退（新偏移）

新日志：

```
错误模块 libmpv-2.dll  异常代码 0xc0000005
错误偏移 0x0000000000084e31     （637 之前是 0x1856fc）
```

两次偏移不同说明 **texture 与 surface 两条渲染路径都会崩**，因此不是渲染
模式问题，而是**自建 `libmpv-2.dll` 本身**的问题
（`mpvbuild 1f8d2e76255` + `ffmpeg n9.0.2`）。

**修复**：CI 不再注入自建 libmpv，改走：

1. CMake 默认分支下载 **media_kit 官方**预编译
   （`mpv-dev-x86_64-20241021-git-0f78584.7z`，MD5 已内置校验）；
2. 随后由既有「替换为完整 libmpv（shinchiro）」步骤覆盖为完整版
   （补齐 PGS / 10bit / HDR，对齐 NipaPlay 做法）。

**改动**（`.github/workflows/release.yml`）：

- 移除 `Download self-built Windows libmpv`；
- 移除 `Normalize self-built Windows libmpv headers`；
- 移除 `Point media_kit to self-built Windows libmpv`（不再设
  `MEDIA_KIT_LIBMPV_DIR`）；
- 移除 shinchiro 步骤的 `if: env.MEDIA_KIT_LIBMPV_DIR == ''` 条件
  （现已恒定执行）；
- `build-windows` 的 `needs` 去掉 `kernels`（不再消费内核产物，
  `build-android` 仍需要）。

#### 四、测试

- [x] 新增 `test/player_core/room_count_638_test.dart` 10 项：
      count 来自 `ids.length`、不再读 `totalOccupancy`、离线复核二轮、
      CI 不再注入 `MEDIA_KIT_LIBMPV_DIR`、不再下载 `windows-libmpv`、
      `build-windows` 不依赖 kernels、仍保留 shinchiro 替换。
- [x] 更新 `room_host_offline_debounce_test.dart` 的方法签名锚点
      （新增 `isSecondRound` 参数）。

#### 五、待真机验证

- [ ] **鸿蒙观众退房 → 房主人数减少**（本次核心）。
- [ ] 鸿蒙观众在房主**未起播**时进房：不被判解散。
- [ ] **Windows 开播不闪退**（换官方 libmpv 后）。
- [ ] 连续进出房 5 次，人数始终正确。

### Phase 2.57：老 GPU 降级 + 人数改成员集合 + Windows 回退 texture（1.5.59+639）

> 起因：638 打包后真机反馈——
> ①「安卓 TV 模式 MPV 为什么走 surface 黑屏，还是之前的盒子」
>   （H96 Max RK3528 / Mali-450 MP / Android 13）
> ②「房间人数问题仍在，观众退房，人数未减」，且补充
>   「鸿蒙观众+安卓房主」与「鸿蒙房主+安卓观众」**两个方向都未减**
> ③「Windows MPV 灰屏有声」（截图：有字幕/进度/声音，画面全灰）
> ④「win 从播放页返回闪退」
> 另：用户明确「Windows 纹理模式实测正常，但后续需要走 surface 实现
> HDR 直出」，故本次先回退 texture。

#### 一、安卓 TV 盒子 surface 黑屏（Mali-450 / GLES 3.0）

**根因**：Android surface 路径用 `vo=gpu-next`，而 mpv 官方手册明确
`--target-colorspace-hint`（HDR 直出的唯一途径）**仅 `--vo=gpu-next`
支持**，且 `gpu-next` 需要 **OpenGL ES 3.1+**。Mali-450 MP 只支持
**GLES 3.0** → 渲染初始化失败 → 黑屏（有声音、无画面）。

**修复**（探测 + 分档）：

| GLES 版本 | `vo` | HDR 处理 |
|---|---|---|
| **≥ 3.1** | `gpu-next` | ✅ HDR 直出（`target-colorspace-hint=yes`） |
| **< 3.1** | **`gpu`** | ❌ 不支持直出 → **SDR tone mapping**（`spline` + `bt.709`/`srgb`） |

- [x] Kotlin `queryGlEsVersion`：用**无 surface 的 EGL 上下文**（1×1
      pbuffer）读 `GL_VERSION`/`GL_RENDERER` 后立即销毁，全程 try-catch，
      失败返回 0.0（调用方保持乐观默认）。
- [x] Dart `_probeGlSupport()`：进程内只探测一次，按
      `major > 3 || (major == 3 && minor >= 1)` 判定。
- [x] `vo` 改为 `useGpuNext ? 'gpu-next' : 'gpu'`。
- [x] HDR 直出参数只在 `useGpuNext` 时写入；老 GPU 改写 tone mapping
      参数，避免 HDR 内容过曝/发灰。

> 注：Mali-450 这类 2012 年 GPU 本身不支持 HDR 输出，故降级不影响实际体验。

#### 二、人数未减（两个方向都失败）

**关键判断**：`鸿蒙房主 + 安卓观众` 也失败 → **不是鸿蒙 `whoNow` 的问题**
（638 的 `totalOccupancy` 修复方向对但不充分），而是**房主侧的人数来源**。

**根因**：

```dart
// 旧实现
_onlineUserCount = PlayerScreen.resolveOnlineCount(
  current: _onlineUserCount,
  rtmCount: count,
);
// resolveOnlineCount: rtmCount > 0 ? rtmCount : current   ← 0 时保留旧值
```

观众退房后若 `whoNow` 返回 0（presence 未同步 / 查询失败 / 时序未到），
人数**永不下降**。

**修复**：改为**事件驱动成员集合 + `whoNow` 校准**。

- [x] 新增 `Set<String> _onlineUserIds`。
- [x] `_onUserJoined`：`join` 消息 / 心跳 / presence-join → 加入。
- [x] `_onUserLeft`：`leave` 消息 / presence-leave/timeout → 移除；
      **自己永不移除**（否则房主会出现 0 人）。
- [x] `_applyOnlineUsers`：`whoNow` 返回**非空列表**时覆盖校准，
      并始终把自己加回。
- [x] `_refreshOnlineCount` 改用 `getOnlineUserIds`（不再只取 count），
      空结果**不清空**集合（保留事件驱动的结果）。
- [x] 初始化时把自己加入集合。

#### 三、Windows 灰屏（有声音/字幕，画面全灰）

**根因**：637 让 Windows 默认 Surface（`gpu-next` + HWND），但**原生子
HWND 被 Flutter 不透明窗口遮挡**——`buildWindowsMpvTextureOptions` 的
注释早已写明 texture 路径正是为避开这个遮挡。项目里的透明化方案
（`dwm-blur` / `layered-alpha` / `region-hole`）目前只是
`setTransparencyProbe` 探测代码，**未在正常播放时启用**。

**修复**：`effectiveVideoOutput` 恢复 `if (windows && !userSet) return texture;`。
637 的崩溃（`libmpv-2.dll` + 0xc0000005）已在 638 通过换掉自建 libmpv
解决，**与渲染模式无关**，故回退 texture 不会带回崩溃。

> 后续要做 Surface + HDR 直出时，需先实现窗口挖洞（region-hole）。

#### 四、Windows 从播放页返回闪退

**根因**：`_disposePlayerAfterDelay` 固定延迟 **150ms** 才 dispose player。
该延迟是为 fvp/mdk 的 `surfaceDestroyed` 时序准备的；但 **Windows MPV
texture 路径下，Flutter 纹理随 widget 卸载立即销毁**，这 150ms 内 mpv
render context 仍在向已销毁的纹理渲染 → `libmpv-2.dll` 访问违例。

**修复**：Windows + MPV 时**不延迟**，立即 dispose。

#### 五、测试

- [x] 新增 `test/player_core/android_gpu_and_room_count_639_test.dart`
      16 项：GLES 探测与 3.1 阈值、`vo` 分档、HDR 直出/降级 tone map、
      成员集合增删、自己不移除、whoNow 校准、空结果保留、
      Windows 默认 texture、Windows 不延迟 dispose。
- [x] 更新 `mpv_output_policy_test.dart`（Windows 默认回 texture）、
      `gesture_and_room_push_test.dart`（人数改集合）、
      `room_sync_637_test.dart`（Windows 回 texture）。

#### 六、待真机验证

- [ ] **安卓 TV 盒子（Mali-450）surface 不再黑屏**。
- [ ] 现代手机（GLES 3.1+）仍走 `gpu-next` + HDR 直出。
- [ ] **观众退房 → 房主人数减少**（两个方向都验）。
- [ ] **Windows 画面正常**（不灰屏）+ 从播放页返回不闪退。

### Phase 2.58：surface 失败自动回退 + texture 时序死锁 + 硬解默认 + 文案（1.5.60+640）

> 起因：639 打包后真机反馈——
> ①「TV 盒子还是黑屏」
> ②「TV 不强制 texture，默认 Surface，毕竟有的盒子可以用 Surface」
> ③「MPV 的 texture 路径有问题：加载好久后出现加载失败重试后才正常播，
>   而且在 TV 盒子上音画不同步，手机音画正常」（补充：手机也复现加载慢）
> ④「MPV 默认解码模式为硬解」
> ⑤「设置里默认播放器文案和 MPV 的文案更新一下」（截图：仍写
>   「Android/Windows 使用 MDK」「HarmonyOS MPV / ohcodec 硬件解码」）
> 另要求：TV 模式切换引擎控件移到弹幕开关后面，遥控可进面板/选择/返回。

#### 一、为什么 MDK 能播、MPV surface 黑屏（关键结论）

| 引擎 | 渲染方式 | 是否经 GL/EGL |
|---|---|---|
| **MDK (fvp)** | `FvpSurfaceView` + `tunnel: true` → MediaCodec **直写 SurfaceView buffer queue** | ❌ **完全绕过 GL/EGL** |
| **MPV surface** | `vo=gpu-next` + `gpu-context=android` → mpv **自建 EGL 上下文** | ✅ 必须走 EGL |
| **MPV texture** | `VideoController` → **Flutter 引擎的 EGL** → 纹理 | ✅ 但由 Flutter 管理 |

Mali-450 的 EGL 驱动在这台盒子上无法满足 mpv 自建上下文的要求，而 MDK
的 tunnel 根本不创建 EGL、MPV texture 用的是 Flutter 已验证的 EGL。

**因此 639 的「GLES 版本探测」不足以判定**（驱动可能虚报版本号）→ 改为
**运行时检测渲染失败并自动回退**，同时保留 Surface 作为默认（部分盒子可用）。

#### 二、surface 渲染失败自动回退（双保险 + 持久化）

- [x] 新增 `_forceTexture` / `_textureFallbackTried` / `_voNotConfiguredTicks`。
- [x] `effectiveSurface = nativeSurface && !_forceTexture`，回退后整条链路
      按纹理处理（`vo`/`wid`/`hwdec`/HDR 分支全部改判）。
- [x] **最快信号**：mpv 日志匹配 `egl`+`fail/could not/error`、
      `could not create`、`failed to create`、`vo/* not supported`、
      `no video output` → 立即回退（1-2s）。
- [x] **兜底信号**：媒体打开后启动 `vo-configured` 轮询（500ms），
      连续 10 次（5s）非 `yes` → 回退。
      （`vo-configured` 依赖 VO 初始化，**无法在播放前检测**——mpv 手册：
      "Whether the VO is configured right now"。）
- [x] `_fallbackToTexture()`：设 `_forceTexture` → 通知 Dart 层 → 重建会话
      （保留地址与位置）。
- [x] Dart 层 `MpvPlayerAdapter.onSurfaceRenderFailed` →
      播放页 `_onSurfaceRenderFailed()` 持久化 `mpvVideoOutput=texture`
      （`userSet` 保持 false，用户仍可手动改回 surface）。

#### 三、texture 时序死锁（手机与 TV 都复现的「加载好久后失败」）

**根因**：`_ensurePlayer()` 在**打开媒体之前**就 `await _waitForTextureId`
（最长 20s），而纹理注册依赖 `VideoOutput.Resize` → 需要 mpv 已有视频输出
→ 需要媒体已打开。**时序死锁**：慢设备必然超时 → 抛异常 → 上层「播放失败」
→ 重试时媒体已开、纹理就绪 → 正常。

**修复**：改为先 `_openNow(media)`，纹理由 `_awaitTextureInBackground()`
后台等待（拿到即 `_emit('texture-id')`，超时只记日志**不抛异常**）。

#### 四、MPV 硬解默认生效

**根因（两处）**：

1. 设置默认 `decodeMode = 'auto'`；
2. `videoDecoders` setter **只认 `ohcodec`**（鸿蒙）——
   Android 的 `AMediaCodec`、Windows 的 `D3D11/DXVA`、Apple 的 `VT`
   全被判为「无硬解」→ `decodeMode='hw'` 静默退化成 `auto`。

**修复**：

- [x] `AppSettings.decodeMode` 默认 `'auto'` → **`'hw'`**（构造器 +
      `fromJson` 兜底 + `NativePlayerUiState` 默认值三处同步）。
- [x] `fromJson` 的 `decodeModeUserSet` 推断：`'hw'`（当前默认）与
      `'auto'`（历史默认）都**不算**用户手动设置，避免旧数据被误标为
      「已手动选过智能」而挡住 TV 自动识别迁移到硬解；`'sw'` 才算。
- [x] `videoDecoders` setter 改为**平台无关**识别（`hwDecoderHints`：
      `ohcodec` / `mediacodec` / `d3d11` / `dxva` / `vt` / `videotoolbox` /
      `vaapi` / `vdpau` / `nvdec` / `cuda`）。
- [x] 纯硬解映射为内部语义 `'hw'`，再由 `resolveWindowsHwdec` 转成
      **mpv 合法值** `auto-safe`（Windows 用 `auto-copy-safe`）——
      `'hw'` 不是 mpv 认的 `hwdec` 取值，直接传会导致解码器初始化失败。
- [x] `videoDecoders` getter 不再恒返回 `['ohcodec']`，改用
      `DecodeModeService.platformHwDecoderName`。

#### 五、弱 GPU 音画同步

- [x] `lowEndGpu = nativeSurface && !_glSupportsGpuNext` 时写入：
      `framedrop=vo`（渲染落后丢帧追赶）、`audio-buffer=0.2`、
      `vd-lavc-threads=2`。

#### 六、TV 模式引擎控件移到弹幕开关后

- [x] 顶栏：`showKernelButton: !settings.tvMode && !_switchingKernel`。
- [x] 底栏 `trailing`：弹幕开关之后插入引擎按钮（仅 TV），复用
      `_kernelButtonFocusNode` + `_toggleKernelMenu`。
- [x] 遥控链路已完整：OK → `_toggleKernelMenu` → `_openSelectorPanel`
      把焦点交给面板首项（`_selectorFirstFocusNode`）；面板内选项是
      `TvFocusable`；返回 → `_closeSelectorPanel` 把焦点还给
      `_selectorOpenerNode`。

#### 七、设置文案更新

- [x] 播放器设置页：「平台默认：**Android / Windows / 鸿蒙使用 MPV**，
      iOS 使用 Erika」（原写「Android/Windows 使用 MDK」）。
- [x] MPV 配置页：标题 `HarmonyOS MPV` → **`MPV`**；
      副标题改为「libmpv 内核（Android / Windows / 鸿蒙默认），支持
      平台硬件解码、ASS/PGS 字幕与网络缓存」。
- [x] 视频路径副标题：Windows「默认纹理；Surface 需先实现窗口挖洞，
      暂不可用」；其他平台「默认 Surface 直出（渲染失败自动回退纹理）」。
- [x] 同步修正 `player_settings_screen.dart` 的类注释。

#### 八、测试

- [x] 新增 `test/player_core/surface_fallback_640_test.dart` 17 项：
      回退字段、`effectiveSurface`、日志关键字、`vo-configured` 5s 兜底、
      媒体先开后监控、持久化回调、纹理后台等待不抛异常、
      默认 `decodeMode='hw'`、平台无关硬解器识别、`'hw'`→`auto-safe`
      映射、getter 不再恒 `ohcodec`、两处文案、TV 引擎控件位置。
- [x] 更新 `android_gpu_and_room_count_639_test.dart`（`nativeSurface`
      → `effectiveSurface`）。

#### 八点五、人数修复（本轮补做）

> 640 首版遗漏了这两项（上一轮只做了 639 的成员集合，未解决根因）。

**根因 1：观众端 `_myUserId` 与 RTM userId 不一致（人数多 1）**

```dart
_myUserId = 'user_${DateTime.now().millisecondsSinceEpoch}';  // 自造
rtmUserId = tokenData['tokenId'] as String;                    // RTM 实际
```

| 端 | 成员集合 | 人数 |
|---|---|---|
| 房主 | `{user_host, "1"}` | 2 ✅ |
| **观众** | `{user_自造, user_host, "1"}` | **3** ❌ |

**修复**：观众分支 `rtmUserId = tokenData['tokenId']` 之后立即
`_myUserId = rtmUserId;`。

**根因 2：观众退出时 `leave` 消息根本没发出（人数完全不变）**

`dispose()` 末尾的 `unawaited` 闭包里读 `ref.read(rtmServiceProvider)`，
组件销毁后该调用可能抛异常 → `sendJoinLeave` 被跳过。

**修复**：在 `dispose()` **开头**（`ref` 仍有效）捕获
`rtmForLeave` / `channelForLeave` / `nameForLeave`，末尾用捕获的引用
执行 `leave → 300ms → unsubscribe → logout`。

- [x] 新增测试 3 项（ID 统一、开头捕获、leave 顺序）。

#### 九、待真机验证

- [ ] **观众端人数正确**（不再多 1）。
- [ ] **观众退房 → 房主人数立即减少**（两个方向都验）。
- [ ] **Mali-450 盒子**：surface 黑屏后自动回退 texture，正常出画；
      下次启动直接走 texture（已持久化）。
- [ ] 可用 Surface 的盒子：仍走 Surface（HDR 直出）。
- [ ] **手机**：texture 路径不再「加载好久后失败重试」。
- [ ] **TV 盒子音画同步**恢复正常。
- [ ] 设置里默认解码模式显示「硬解」且实际生效（诊断面板
      `hwdec-current` 非 `no`）。
- [ ] TV 模式引擎按钮在弹幕开关之后，遥控可进面板/选择/返回。

### Phase 2.59：Windows 移除 MPV、默认改 media_kit（1.5.61+641）

> 起因：640 打包后 Windows 真机反馈——**从播放页返回仍然闪退**。
> 事件查看器（Windows Application Error，Event ID 1000）：
> ```
> 错误应用程序: himi_syncwatch.exe  版本: 1.5.59.639
> 错误模块:     flutter_windows.dll
> 异常代码:     0xc0000005（访问冲突）
> 错误偏移量:   0x000000000001551f
> ```
> 注意版本是 **639**，不是 640——即 639 的「Windows 回退 texture」已生效
> （崩溃点从 `libmpv-2.dll` 转移到 `flutter_windows.dll`），但问题没解决。

#### 一、为什么 639/640 的修法都不够

639 的判断是「texture 路径下 Flutter 纹理随 widget 卸载立即销毁，而 mpv
render context 仍在向已销毁纹理渲染」→ 于是 Windows 不延迟 dispose。
崩溃点确实从 `libmpv-2.dll` 移到了 `flutter_windows.dll`，但**根因仍在
Dart/Flutter 层**：

```dart
// player_screen.dart 视频层
ValueListenableBuilder<int?>(
  valueListenable: _player.textureId,   // ← 监听 adapter 的 ValueNotifier
  ...
)

// mpv_player_adapter.dart _disposeImpl()（异步）
...
_textureIdListenable.dispose();          // ← 最后销毁
```

而 `PlayerScreen.dispose()` 是**同步**的：

```dart
void dispose() {
  unawaited(_disposePlayerAfterDelay(player));  // 异步启动，立即返回
  super.dispose();                              // widget 树立即卸载
}
```

`super.dispose()` 卸载 widget 时 `ValueListenableBuilder` 会
`removeListener`，与 `_disposeImpl()` 里的 `_textureIdListenable.dispose()`
形成**生命周期竞态** → 访问已销毁的 `ChangeNotifier` → Flutter 引擎
访问违例（`0xc0000005 @ flutter_windows.dll+0x1551f`）。

另一条路（surface）也已证伪：Windows 上 mpv 用 `wid` 绑原生子 HWND，
而 Flutter 窗口是不透明合成层，**子窗口被整片遮挡** → 灰屏（有声音无画面）。

**结论：Windows 上 MPV 的两条渲染路径都不可用**，继续在 MPV 上打补丁
属于在错误的地基上修房子。

#### 二、改动：Windows 默认改 media_kit，移除 MPV

`lib/services/player/player_engine.dart`：

| 项 | 640 | 641 |
|---|---|---|
| `supportedEngines()` Windows | `[mdk, erika, mpv]` | **`[mdk, mediaKit, erika]`** |
| `defaultEngine()` Windows | `mpv` | **`mediaKit`** |

```dart
case TargetPlatform.windows:
  return const <PlayerEngine>[
    PlayerEngine.mdk,
    PlayerEngine.mediaKit,   // 641：默认（走 Flutter 纹理）
    PlayerEngine.erika,
    // MPV 移除：texture 返回崩溃、surface 灰屏
  ];
```

- [x] media_kit 走 `VideoController` → **Flutter 引擎纹理**，不创建原生
      子窗口、也不自己管 mpv render context 与纹理的销毁顺序。
- [x] **MDK 保留**为备选（Windows 上长期验证最稳的内核）。
- [x] **Erika 保留**（Rust 内核，原生位图字幕）。
- [x] **旧存档自动回退**：`resolveSelectedEngine()` 逻辑未改
      （`supportedEngines().contains(selected) ? selected : defaultEngine()`），
      存过 `mpv` 的用户升级后自动落到 `mediaKit`，无需迁移代码。
- [x] 设置页 tab 由 `supportedEngines()` 生成 → Windows 自动少一个 MPV 页，
      无需额外删 UI 代码。

#### 三、平台矩阵（641 后）

| 平台 | 默认 | 可选 |
|---|---|---|
| Android / Android TV | MPV | MDK、Erika、MPV |
| **Windows** | **media_kit** | **MDK、media_kit、Erika** |
| 鸿蒙 | MPV | 仅 MPV |
| iOS | Erika | 仅 Erika |
| Web | MDK | 仅 MDK |

#### 四、文案同步

- [x] `player_settings_screen.dart`：「平台默认：Android / 鸿蒙使用 MPV，
      **Windows 使用 media_kit**，iOS 使用 Erika」。
- [x] `engine_config_screen.dart`：MPV 页副标题去掉 Windows
      （「libmpv 内核（Android / 鸿蒙默认）」）；media_kit 页说明改为
      「**Windows 默认引擎（641 起）**，走 Flutter 纹理渲染」。
- [x] `player_adapter.dart` 枚举注释按 641 现状重写。

#### 五、测试

- [x] 新增 `test/player_core/windows_engine_641_test.dart`（10 项）：
      Windows 引擎矩阵/默认值/旧存档回退/其他平台不受影响/源码守卫。
- [x] 更新 `test/services/player_engine_test.dart` 4 处旧断言
      （Windows 矩阵、默认引擎、落盘回退、`isSupported`）。
- [x] 更新 `test/services/player_engine_mpv_test.dart`（Windows 段）。
- [x] 更新 `test/screens/player_kernel_panel_test.dart`（面板入口反转）。
- [x] 更新 `test/player_core/surface_fallback_640_test.dart` 文案断言。

#### 六、顺带修 CI：外部依赖下载加重试

641 之前的 `v1.5.60` CI 三平台里 Windows / iOS 双双失败，**都与代码无关**，
是外部依赖下载的瞬时故障：

| 平台 | 失败点 | 表象 |
|---|---|---|
| Windows | `fvp/cmake/deps.cmake:79` | `Failed to download "HTTP response code said error"` |
| iOS | `media_kit_libs_ios_video/ios/Makefile` | `Frameworks/` 为空 → Swift 报 `Cannot find 'mpv_error_string' in scope` |

两处原本都是「一次失败即 FATAL_ERROR」，把偶发网络抖动放大成整条流水线失败。
本轮补上重试：

- [x] `third_party/fvp/cmake/deps.cmake`：`_fvp_download_file()` 改为
      3 次重试 + 每次失败清残片 + `cmake -E sleep 5` 退避 + `TIMEOUT 600`。
      （`deps.cmake:79` 正是这个函数的 `FATAL_ERROR`。）
- [x] `media_kit_libs_ios_video/ios/Makefile`：`curl` 加
      `--fail --retry 5 --retry-delay 5 --retry-all-errors`。
      加 `--fail` 很关键——否则 4xx/5xx 会被当成成功写进文件，
      后面才在 `shasum` 或 Swift 编译处报错，掩盖真实原因。

#### 七、待真机验证

- [ ] **Windows 从播放页返回不再闪退**（关键）。
- [ ] Windows 播放画面正常（不灰屏、有画面有声音）。
- [ ] Windows 字幕（ASS/PGS）、音轨切换、seek 正常。
- [ ] Windows HDR 内容 tone map 正常（media_kit 走 `vo=gpu` 路径）。
- [ ] 旧存档选过 MPV 的用户：升级后设置页显示 media_kit，播放正常。

### Phase 2.60：TV 模式开关仅安卓 + TV 顶栏去返回/时钟网速换位（1.5.62+642）

> 起因（真机反馈三条）：
> ①「TV 模式只有安卓有，隐藏其他平台的 TV 模式开关」
> ②「安卓 TV 模式去掉播放器里左上角返回按钮」
> ③「系统时间移到留白处，然后网速显示改到原系统时间位置（都是只改 TV 模式）」

#### 一、TV 模式开关只在安卓

**问题**：`general_settings_screen.dart` 原条件 `if (!Platform.isWindows)`
只挡了 Windows —— **鸿蒙 / iOS 仍然显示**这个开关。但 TV 模式是
「遥控器 D-pad 适配」，只有安卓 TV/盒子有遥控；在鸿蒙/iOS 打开它只会把
布局切成 TV 观感却无法用遥控操作。

**改法**：

```dart
// general_settings_screen.dart
if (showTvModeSwitch()) ...[

@visibleForTesting
static bool showTvModeSwitch() =>
    debugPlatformIsAndroidOverride ?? Platform.isAndroid;
```

（`debugPlatformIsAndroidOverride` 是测试注入点：`flutter test` 跑在 Linux
上，`debugDefaultTargetPlatformOverride` 影响不到 `dart:io` 的
`Platform.isAndroid`，只能显式开覆盖。）

**连带必修：存档清理**（`settings_provider.dart` `applyTvAutoDetection`）：

```dart
// 原实现只强制关 Windows
if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows && next.tvMode)
// 改为非安卓一律强制关闭
final platformSupportsTv =
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
if (!platformSupportsTv && next.tvMode) {
  next = next.copyWith(tvMode: false, tvModeUserSet: true);
  changed = true;
}
```

⚠️ 这不是可选优化：只隐藏开关而不清理存档，鸿蒙老用户升级后会卡在
**「TV 布局 + 无法关闭」的死状态**（开关已不可见）。标记 `tvModeUserSet`
是为了防止后续 `isTelevision` 又把它自动打开。

#### 二、安卓 TV 去掉左上角返回按钮

**为什么可以直接去掉**——退出语义完好无损：

| 层 | 返回键链路 |
|---|---|
| Flutter | `TvBackConfirm` → 首按提示、2 秒内二按确认 → `_confirmLeaveRoom()` |
| Android 原生 | `AndroidNativePlayerHost` 拦 `KEYCODE_BACK` → `handleBack()` 三层语义（关面板 → 收控件 → 退出） |

改动：

- [x] `player_top_bar.dart`：新增 `showBack`（默认 `true`），false 时不渲染
      `playerBackButton`。
- [x] `player_screen.dart`：新增 `showTopBarBackButton(tvMode)` 纯函数，
      TV 传 `false`。
- [x] `NativePlayerScreenView.applyLayoutMode`：
      `backButton.visibility = if (tv) GONE else VISIBLE`
      （`GONE` 而非 `INVISIBLE`：让标题自然左移填充留白）。
- [x] `NativePlayerScreenView.applyFocusability`：TV 时把 `backButton`
      从焦点链排除（`if (tv) null else backButton`），避免遥控焦点落到
      不可见控件。
- [x] 鸿蒙原生 `HimiNativePlayerView.TopBar`：`if (!this.state().tvMode)`
      包裹返回按钮（鸿蒙已无 TV 开关，但存档强制关闭前若仍是 TV 态，
      行为与安卓一致）。

#### 三、TV 顶栏：时钟移到左侧留白、网速移到原时钟位置

**用户确认的两个细节**：
- 时钟默认是 `TopBarClockFormat.off` → **保持默认 off**，关闭时标题左移填充；
- 网速移到**最右**（原时钟位置）。

**Flutter 层**：

- [x] `PlayerClockLayer` 新增 `onLeft`：TV 时 `left: 12` + `Align.centerLeft`，
      非 TV 仍 `right: 12` + `Align.centerRight`（手机不变）。
- [x] `PlayerTopBar` 新增 `showNetworkSpeed`：TV 传 `false`，顶栏 Row 内不再
      渲染网速。
- [x] `player_screen.dart` 新增 TV 网速独立定位层（`ValueKey('playerTvNetworkSpeed')`）：
      与时钟同为 `Positioned`，`right: 12` + `width: 100`，样式与时钟一致
      （13sp white70、tabularFigures、黑色阴影），只在顶栏可见且未锁定时显示。
- [x] `reserveClockSpace` 改为恒 `false`：TV 时钟已在左贴边，尾部不需要
      再预留 100px。

**Android 原生层**（`configureTopBar` 顺序固定，靠 `visibility` 切换模式）：

| 位置 | 手机 | TV |
|---|---|---|
| 首项 | 返回按钮 | 时钟（`clockWrap`，跟随设置显隐） |
| 中间 | 标题 | 标题 |
| 尾部 | 网速 → 倍速/内核/… | 尾簇（无网速） |
| 最末 | — | 网速（`networkTextTv`） |

- [x] 新增 `networkTextTv` 视图（不复用 `networkText`，避免 LinearLayout
      子项跨父容器搬移）：手机用 `networkText`（尾簇首位）、TV 用
      `networkTextTv`（最右），`applyState` 里按 tvMode 二选一置 VISIBLE。
- [x] `clockWrap.visibility` 从「TV 恒显示」改为
      `if (tv && state.clockFormat != "off") VISIBLE else GONE`——
      原实现时钟关闭时左侧仍占 100dp 空白，标题无法左移填充。

#### 四、测试

- [x] 新增 `test/player_core/tv_ui_642_test.dart`（21 项）：
  - TV 开关仅安卓（源码守卫 + 非安卓强制关闭 + 安卓不误伤）
  - 返回按钮 TV 隐藏/手机保留（纯函数 + widget + Kotlin/ArkTS 源码守卫）
  - 时钟左移 / 网速最右（widget 位置断言 + Kotlin 顺序守卫）
- [x] 更新 `test/screens/settings_screen_test.dart` 2 处（加安卓覆盖）。

#### 五、待真机验证

- [ ] 安卓 TV：顶栏左上角**无返回按钮**，遥控返回键可退出（首按提示、
      二按确认）。
- [ ] 安卓 TV：时钟开启时在**左上角**，网速在**最右上角**。
- [ ] 安卓 TV：时钟关闭时标题从最左侧开始（无 100dp 空白）。
- [ ] 安卓手机：返回按钮、网速位置**完全不变**。
- [ ] 鸿蒙/iOS/Windows：设置里**无 TV 模式开关**；鸿蒙旧存档若开过 TV，
      升级后自动回到手机布局。

### Phase 2.61：Windows 退出播放页闪退真根因（双重 pop + 纹理时序）（1.5.63+643）

> 起因：642 发布后 Windows 真机仍反馈「播放视频 → 点返回 → 闪退」。
> 事件查看器两次崩溃（1.5.60.640 / 1.5.62.642）：
> ```
> 错误模块:   flutter_windows.dll
> 异常代码:   0xc0000005
> 错误偏移量: 0x000000000001551f   ← 两次完全相同
> ```
> 加上 639 那次，**三次偏移量一致**。

#### 一、关键判断：与播放器引擎无关

641 把 Windows 默认引擎从 MPV 换成 media_kit，崩溃**没有任何变化**。
真机补充信息更是决定性：**MPV 崩、MDK 也崩，偏移量还完全一样**。

三个引擎的共同点只有一个——**都走 Flutter `Texture` widget**
（MPV 走 `_player.textureId` 分支，media_kit 走 `video_texture.dart:420`，
MDK 走 fvp `updateTexture`）。偏移一致说明崩溃点在
**Flutter 引擎的纹理/路由清理路径**，不在任何播放器内部。

#### 二、根因 A：`_goBranch` 双重 pop（侧边栏切 tab）

`himi_runtime.log` 里崩溃前连续出现 **4 次**
`Bad state: Future already completed`，堆栈完全一致：

```
#1  ImperativeRouteMatch.complete   (go_router/match.dart:456)
#5  NavigatorState.pop
#6  NavigatorState.popUntil
#7  _MainShellState._goBranch       ← main_shell.dart:71
#8  ShellDesktopLayout._buildItem   ← shell_side_drawer.dart:118
#9  TapGestureRecognizer.handleTapUp  ← 点了侧边栏
```

原实现：

```dart
source.navigatorKey.currentState?.popUntil((r) => r.isFirst);  // ① complete
...
widget.shell.goBranch(index, ...);   // ② 内部又退栈 → 再次 complete
```

**同一条路由被 complete 两次**。若此时正处于播放页（`PlayerScreen.dispose`
中，纹理 / mpv ctx 正在释放），该异常会**打断清理流程** → 引擎状态不一致
→ `flutter_windows.dll` 访问违例。

修法：加 `canPop()` 守卫。

```dart
if (nav != null && nav.canPop()) {
  nav.popUntil((r) => r.isFirst);
}
```

#### 三、根因 B：`dispose` 与纹理注销竞态（播放页返回键）

```dart
void dispose() {
  unawaited(_disposePlayerAfterDelay(player));  // 异步启动，立即返回
  super.dispose();                              // widget 树卸载 → Texture 移除
}
```

150ms（MDK）或 0ms（MPV）后适配器才执行 `updateTexture(width: -1)` 注销
纹理 → **引擎已随 widget 释放纹理，随后又被注销** → 访问违例。

> 639 曾试图修这个，但只让 **MPV** 不延迟，**MDK 仍延迟 150ms**——
> 反而更危险（间隔越大，越确定撞上已释放资源）。

修法：退出前**先把视频层移出 widget 树**，等纹理真正释放落定，再 pop。

```dart
Future<void> _safePopPlayerPage({bool popUntilFirst = false}) async {
  if (!_videoLayerDetached) {
    setState(() => _videoLayerDetached = true);   // 视频层退场
    await WidgetsBinding.instance.endOfFrame;      // 等一帧（Texture.dispose）
    await Future<void>.delayed(const Duration(milliseconds: 50));  // 引擎落定
  }
  if (!mounted) return;
  popUntilFirst
      ? Navigator.of(context).popUntil((route) => route.isFirst)
      : Navigator.pop(context);
}
```

`build` 里：`_videoLayerDetached ? SizedBox.shrink() : (原视频层)`。

#### 四、改动清单

- [x] `main_shell.dart` `_goBranch`：`canPop()` 守卫，消除双重 pop。
- [x] `player_screen.dart` 新增 `_videoLayerDetached` + `_safePopPlayerPage`。
- [x] 覆盖**全部 4 条退出路径**：
      | 路径 | 处理 |
      |---|---|
      | 顶栏返回按钮 | `_safePopPlayerPage()` |
      | 遥控返回键确认 | `_safePopPlayerPage()` |
      | 原生 UI 关闭退出 | `_safePopPlayerPage()` |
      | 房间解散 | `_safePopPlayerPage(popUntilFirst: true)` |
- [x] `dispose()` 改 `try/finally`：路由异常时 `super.dispose()` 也必须执行，
      否则 widget 树永不卸载 → 原生资源泄漏。
- [x] Windows **全引擎**都不延迟（原只跳过 MPV）。
- [x] **日志改同步写**：`writeAsString` → `writeAsStringSync(flush: true)`。

#### 五、为什么日志要改同步写

真机日志暴露了取证能力缺陷：`20:38:23` → `21:53:53` 之间 **75 分钟只有
1 行日志**——因为 `writeAsString` 异步且不 await，原生访问违例让进程
**立即终止**，缓冲区里未落盘的日志全丢。

改法：
- `writeAsStringSync(..., flush: true)`；
- `getTemporaryDirectory()` 就绪前的日志先入 `_pendingRuntimeLines`，
  就绪后一次性补写（启动早期是最容易崩的阶段，不能丢）。

#### 六、测试

- [x] 新增 `test/player_core/windows_exit_crash_643_test.dart`（15 项）：
  - `_goBranch` canPop 守卫 + 守卫先于 popUntil + goBranch 不丢
  - `_safePopPlayerPage` 四步顺序（卸层 → 一帧 → 50ms → pop）
  - 4 条退出路径全部走安全退出
  - `dispose` try/finally
  - Windows 全引擎不延迟（`isWindowsMpv` 已移除）
  - 日志同步写 + 缓冲补写

#### 七、待真机验证

- [ ] **播放视频 → 点返回**：不闪退（原崩溃路径 B）。
- [ ] **播放视频 → 点侧边栏切 tab**：不闪退（原崩溃路径 A）。
- [ ] **播放视频 → 遥控/键盘返回**：不闪退。
- [ ] **房间内房主退出/房间解散**：不闪退。
- [ ] 若仍崩：`%TEMP%\himi_runtime.log` 现在应有**崩溃前完整现场**
      （同步写 + 补写），可直接定位。

> **结果：643 未修好。** 真机 1.5.63 复现「点返回闪退」与「切 MDK 闪退」。
> 但 643 的日志同步写生效了，直接定位到真正根因 → 见 Phase 2.62。

### Phase 2.62：Windows 闪退真正根因——media_kit 适配器缺 dispose 守卫（1.5.64+644）

> 起因：643 发布后真机仍崩（点返回 / 切 MDK 各崩一次）。
> 但 643 的**日志同步写**起了决定性作用，`himi_runtime.log` 保留了
> 崩溃前最后一行。

#### 一、日志实证：崩溃点在「切引擎」的第一行

```
[23:25:29.615] 启动 #2
[23:25:39.350] 纹理: 返回 2974389074560, textureId 2974389074560, tunnel false
[23:25:41.356] DV 检测(Emby API): isDV=false, hdrType=SDR
[23:25:41.671] 控件隐藏（点屏）
[23:25:42.528] 控件显示（点屏）
[23:25:45.001] 内容路由重建引擎: media_kit → MDK     ← 最后一行
        ↓ 日志彻底终止（无 dispose、无任何后续）
```

`_recreateEngineForLoad` 的代码紧接这行日志：

```dart
LogService().log('Player', '内容路由重建引擎: ...');   // ← 日志写到这
try {
  _player.state = AdapterPlaybackState.stopped;        // ← 💥 崩在这
} catch (_) {}
```

#### 二、崩溃链

```
_player.state = stopped
  → PlayerCoreBridge.state setter
  → NipaMediaKitAdapter.state setter          ← 无 _isDisposed 守卫
  → _player.stop()                            ← 无 await、无守卫
  → media_kit stop(): _command(['stop'])
                      _command(['playlist-clear'])
                      _command(['playlist-play-index', 'none'])
  → 访问已释放的 mpv ctx
  → 0xc0000005（Windows SEH）
```

**`try/catch` 抓不到**：`0xc0000005` 是 Windows 结构化异常（SEH），
不是 Dart 异常，进程直接终止。

#### 三、为什么「自编译 MPV 之前」不崩（关键问答）

项目里**有两个 media_kit 适配器**：

| 文件 | 大小 | 何时使用 |
|---|---|---|
| `lib/services/player/media_kit_player_adapter.dart` | 16 KB | **v1.3.0 之前 Windows 用的** |
| `lib/player_core/adapters/nipa_media_kit_adapter.dart` | 166 KB | v1.3.0 迁移 NipaPlay 后（现用） |

旧适配器的 `state` setter：

```dart
case AdapterPlaybackState.stopped:
  _player.pause();        // ← 只暂停，**全文从不调 _player.stop()**
```

新适配器的 `state` setter：

```dart
case PlayerPlaybackState.stopped:
  _player.stop();         // ← 执行 3 条 mpv 命令
```

时间线：

```
v1.1.x ~ v1.2.x    Windows 用旧 media_kit 适配器（stopped→pause）  → 不崩 ✅
v1.3.0 (1fe4bd2)   迁移 NipaPlay，换成 NipaMediaKitAdapter（stopped→stop）
                   但 Windows 默认仍是 MDK → 未暴露
3ca77fe (10/28)    Windows 默认改 MPV → 走 MPV 路径，仍未暴露
641 (本轮)         Windows 默认改回 media_kit → 首次走新适配器默认路径
                   → 💥 暴露 state setter 无守卫的缺口
```

**结论：不是「自编译 MPV」引入的**，而是 v1.3.0 换适配器时埋下，
641 把 media_kit 设为默认后才被触发。

#### 四、改动

- [x] `PlayerAdapter` 接口新增 `bool get isDisposed`（文档注明 SEH 不可捕获）。
- [x] 新增 `PlayerDisposableState` 接口（`lib/player_core/abstract_player.dart`）。
- [x] `NipaMediaKitAdapter` 实现 `PlayerDisposableState`，补 **10 处守卫**：
      | 位置 | 说明 |
      |---|---|
      | `state` setter | **崩溃直接点**（守卫在 switch 前，`_state` 仍更新） |
      | `volume` setter | `_requestedVolume` 仍更新 |
      | `playbackRate` setter | `_playbackRate` 仍更新 |
      | `activeAudioTracks` setter | 5 处 `setAudioTrack` |
      | `activeSubtitleTracks` setter | 5 处 `setSubtitleTrack` |
      | `_ensureDefaultTracksSelected` | 默认轨选择 |
      | `seekAndWait` | seek 入口 |
      | `playDirectly` / `pauseDirectly` | 直控入口 |
      | `stepBackward` | 逐帧后退 |
      | `_retryJellyfinPlayback` | 重试播放 |
- [x] `MdkPlayerAdapter` / `MpvPlayerAdapter` / `MediaKitPlayerAdapter`（旧）/
      `ErikaPlayerAdapter` / `PlayerCoreBridge` 均实现 `isDisposed`。

#### 五、测试

- [x] 新增 `test/player_core/media_kit_dispose_guard_644_test.dart`（17 项）：
  - 接口声明 + 5 个适配器实现
  - `state` setter 守卫位置 + `_state` 仍更新 + `stop()` 语义不变
  - 9 个入口逐个断言「守卫在原生调用之前」
  - **全量守卫审计**：扫描所有 `_player.xxx(` 原生调用，
    要求所在方法体内出现 `_isDisposed`（防止将来新增无守卫调用）
  - 对照测试：旧适配器全文无 `_player.stop()`（回归证据）

#### 六、待真机验证

- [ ] **播放视频 → 点返回**：不闪退。
- [ ] **播放视频 → 切 MDK**：不闪退。
- [ ] **播放视频 → 切 media_kit**：不闪退。
- [ ] 侧边栏切 tab、遥控返回、房间解散：不闪退。

> **结果：644 未修好。** 真机 1.5.64 仍然「点返回崩 + 切任何引擎都崩」。
> 但这次日志暴露了 644 推断的错误，并指向最终根因 → 见 Phase 2.63。

### Phase 2.63：Windows 闪退最终根因——stop() 与 dispose() 竞争 mpv ctx（1.5.65+645）

> 起因：644 发布后真机仍崩（点返回、切任何引擎都崩）。
> 用户提示「参考旧适配器」，对照后发现决定性差异。

#### 一、644 的推断错在哪

644 的判断是「dispose 后仍调用 `state=stopped`」→ 加 `_isDisposed` 守卫。
但**守卫在崩溃时不会触发**，因为 `_isDisposed` 当时还是 `false`：

```
_recreateEngineForLoad:
  _player.state = stopped      ← 此刻 Player 还活着（_isDisposed=false）
  ...
  await _disposeOldEngine()    ← 之后才 dispose
```

另外我当时用「日志里没有 `media_kit teardown`」推断「dispose 未执行」——
**这个推断也是错的**：那行是 `debugPrint`，release 版不输出，也不进
`himi_runtime.log`。

#### 二、对照旧适配器找到真正差异

| 维度 | 旧适配器（`media_kit_player_adapter.dart`，Windows 从不崩） | 新适配器（`nipa_media_kit_adapter.dart`，必崩） |
|---|---|---|
| `stopped` 分支 | **`_player.pause()`** | **`_player.stop()`** |

旧适配器全文**从不调用 `_player.stop()`**。

#### 三、竞争链（为什么 stop() 必崩）

media_kit 源码（`player/native/player/real.dart`）：

```dart
// stop()：排队进 lock
Future<void> stop({bool synchronized = true}) {
  Future<void> function() async {
    ...
    for (final command in [['stop'], ['playlist-clear'],
                           ['playlist-play-index','none']]) {
      await _command(command);      // ← 访问 mpv ctx
    }
  }
  if (synchronized) return lock.synchronized(function);
}

// dispose()：内部再调 stop，但**不加锁**
Future<void> dispose({bool synchronized = true}) {
  Future<void> function() async {
    await NativeReferenceHolder.instance.remove(ctx);
    await stop(notify: false, synchronized: false);   // ← 立即执行
    disposed = true;
    await super.dispose();
    await Initializer(mpv).dispose(ctx);              // ← ctx 销毁
    await _terminateNativePlayer(...);
  }
  if (synchronized) return lock.synchronized(function);
}
```

时序：

```
外部：_player.stop()            → 排队等 lock
紧接：_player.dispose()          → 进 lock，内部
                                  stop(synchronized:false) 立即跑完
                                  → ctx 销毁
外部 stop 续体这时才执行 _command(['stop'])  → 访问已销毁 ctx
                                             → 0xc0000005
```

**这解释了所有现象**：

| 现象 | 原因 |
|---|---|
| 点返回崩 | 退出路径同样「先 stop 再 dispose」 |
| 切任何引擎都崩 | 旧引擎只要是 media_kit 就中招（641 起 Windows 默认 media_kit） |
| 三次崩溃偏移完全一致（0x1551f） | 同一个 mpv ctx 访问违例 |
| 换引擎无效（641） | 崩溃在旧引擎的销毁竞争，与目标引擎无关 |
| 644 守卫无效 | 崩溃时 `_isDisposed` 仍为 false |

#### 四、改动

- [x] **核心**：`state` setter 的 `stopped` 分支
      `_player.stop()` → **`_player.pause()`**（对齐旧适配器）。
      `pause()` 只写 `pause` 属性，不参与 teardown 序列，完全避开竞争。
      语义无损：真正的资源释放由 `dispose()` 完成。
- [x] `debugPrint` 重定向到 `LogService`（`main.dart` `_installErrorHooks`）：
      本次误判的根源就是适配器内部诊断全走 `debugPrint`，release 不输出。
- [x] `_recreateEngineForLoad` 加 **7 步日志**（`[rebuild] 1/7` … `7/7`）。
- [x] `_disposeOldEngine` 加开始/完成/异常日志（`[dispose-old]`）。
- [x] 保留 643（`_safePopPlayerPage`、`_goBranch` 守卫、日志同步写）
      与 644（`isDisposed` 接口 + 10 处守卫）——防御性正确，无副作用。

#### 五、测试

- [x] 新增 `test/player_core/media_kit_stopped_uses_pause_645_test.dart`（12 项）：
  - `stopped` 分支用 `pause()` 而非 `stop()`（剥离注释后断言）
  - `_ticker?.stop()` 保留、playing/paused 分支不变、644 守卫仍在
  - 回归守卫：`state` setter 内不得出现 `_player.stop()`
  - 对照旧适配器：`stopped` 用 `pause()`、全文无 `_player.stop()`
  - `debugPrint` 已重定向、7 步日志齐全、`[dispose-old]` 日志齐全

#### 六、待真机验证

- [ ] **播放视频 → 点返回**：不闪退（核心）。
- [ ] **播放视频 → 切 MDK / media_kit / Erika**：不闪退（核心）。
- [ ] 侧边栏切 tab、遥控返回、房间解散：不闪退。
- [ ] 若仍崩：日志现在会包含 `[rebuild] N/7` 与 `[dispose-old]` 步骤，
      以及适配器内部 `debugPrint`，可直接定位到具体行。

> **结果：645 未修好。** 真机 1.5.65 仍崩。
> 用户补充关键线索：**v1.5.3 默认 MDK 正常，但 v1.5.3 切 media_kit 也闪退**
> → 说明 media_kit / MPV 在 Windows 上**从未可用**，只有 MDK 可用。
> 用户要求 Windows 也要 HDR 直出 → 转向「原生顶层窗口」方案，见 Phase 2.64。

### Phase 2.64：Windows 原生播放器（顶层窗口 + MPV HDR 直出）阶段 1（1.5.66+646）

> 起因：用户要求 Windows 像安卓/鸿蒙一样走原生播放器，以获得 **HDR 直出**。

#### 一、为什么 Windows 之前做不到（关键约束）

| 平台 | Flutter 渲染 | 原生视频层如何插入 |
|---|---|---|
| Android | PlatformView | SurfaceFlinger **分层合成**，视频层在 Flutter 层下方 ✅ |
| 鸿蒙 | ArkUI 布局 | 系统合成器分层 ✅ |
| **Windows** | **DirectComposition**（不透明顶层窗口） | 原生**子** HWND 不在合成树里 → **被整体遮挡** ❌ |

Flutter **不提供 Windows PlatformView**（`platform_views.dart` 无 windows
分支），所以「把原生视图嵌进 Flutter 布局」这条路在 Windows 上不存在。

真机实证：
- MPV **texture** 路径 → 崩 `flutter_windows.dll` `0x1551f`
- MPV **surface**（子 HWND）路径 → 灰屏（被 Flutter 遮挡）
- media_kit → 同 texture 路径，同崩溃

#### 二、方案：自建顶层窗口

```
Flutter 主窗口（播放页视频层退场，黑底）
    ↓ 之上
WS_POPUP 顶层窗口（WS_EX_TOPMOST）
├─ 渲染子窗口：MPV vo=gpu-next + wid → 真 HDR 直出
└─ UI 层（阶段 2+ 用 Direct2D 叠加，弹幕可覆盖画面）
```

关键：**顶层窗口**（`parent = nullptr`）不受 Flutter 的 DirectComposition
遮挡——这是与旧 `CreateSurface`（`WS_CHILD` 挂 Flutter 窗口下）的本质区别。

#### 三、阶段 1 改动（仅验证 HDR 能出图）

**C++（`himi_mpv_windows_plugin.cpp/.h`）**

- [x] `CreateHostWindow(x,y,w,h)`：`WS_POPUP | WS_EX_TOPMOST |
      WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW`，`parent = nullptr`。
- [x] `CreateRenderSurface()`：`WS_CHILD` 挂在 host 下、铺满客户区。
- [x] `UpdateHostWindow(x,y,w,h)`：`SetWindowPos` + `HWND_TOPMOST`。
- [x] `DestroyHostWindow()`：先销毁 render 再销毁 host。
- [x] `GetHostWindowInfo()`：诊断用。
- [x] `HostWndProc`：拦截 `WM_CLOSE`（窗口由 Dart 侧统一销毁，
      避免与播放器 session 释放顺序竞争）。
- [x] 析构函数调用 `DestroyHostWindow()`。
- [x] Channel 暴露 5 个方法。

**Dart（`himi_mpv_windows.dart`）**

- [x] `create(nativeUi: bool)`：`nativeUi` 时强制 `nativeSurface = true`。
- [x] `_start()`：`nativeUi` 下 `createHostWindow` + `createRenderSurface`，
      用 render HWND 作 `_surfaceHandle`（即 mpv 的 `wid`）。
- [x] `dispose()`：`nativeUi` 下 `destroyHostWindow`（否则 `destroySurface`）。
- [x] `updateHostGeometry(...)`：驱动窗口位置/尺寸。

**接口（`mpv_session.dart`）**

- [x] `MpvSession.updateHostGeometry(...)` 默认空实现（仅 Windows 覆写）。

**适配器（`mpv_player_adapter.dart`）**

- [x] `updateHostGeometry(...)` 转发给 session。

**门控（`native_player_gating.dart`）**

- [x] `supportedPlatforms` 加入 `'windows'`。

**播放页（`player_screen.dart`）**

- [x] 新增 `_videoAreaKey`（GlobalKey）与 `_syncNativeHostGeometry()`：
      按 `devicePixelRatio` 把视频区屏幕几何换算成物理像素同步给原生窗口。
- [x] `_buildVideoArea()` 原生接管分支挂 key 并 postFrame 触发同步。

**HDR 配置（已有，确认）**

```dart
'gpu-api': 'd3d11', 'gpu-context': 'd3d11',
'd3d11-output-format': hdr ? 'rgb10_a2' : 'auto',
'target-colorspace-hint': 'yes',   // 仅 vo=gpu-next 支持
'hdr-compute-peak': 'auto',
```

#### 四、测试

- [x] 新增 `test/player_core/windows_native_ui_646_test.dart`（20 项）：
  - C++ 顶层窗口（`WS_POPUP` 且实际 `CreateWindowEx` 调用无 `WS_CHILD`）
  - render 子窗口挂 host、销毁顺序、析构清理、channel 方法齐全
  - Dart `nativeUi` 贯通、`_start` 用 render HWND 作 wid、dispose 分支
  - HDR 配置（`target-colorspace-hint=yes`、`rgb10_a2`）
  - 门控（Windows 已支持）、会话工厂传参
  - 播放页几何同步（DPR 换算、key 挂载）
- [x] 更新 `test/services/native_player_gating_test.dart` 3 处旧断言。

#### 五、阶段规划（后续）

| 阶段 | 内容 | 预估 |
|---|---|---|
| 1 ✅ | 顶层窗口 + MPV HDR 渲染 | ~800 行 |
| 2 | Direct2D UI 框架（UiNode/布局/绘制） | ~1500 行 |
| 3 | 顶栏 + 底栏（复刻 Flutter） | ~1200 行 |
| 4 | 7 个选择器面板 | ~1500 行 |
| 5 | 弹幕层（Direct2D，覆盖画面） | ~800 行 |
| 6 | 房间 UI | ~900 行 |
| 7 | 手势/快捷键/HDR 元数据 | ~600 行 |

#### 六、待真机验证（阶段 1）

- [ ] **播放 HDR 视频 → 画面可见**（不灰屏、不黑屏）——本轮唯一目标。
- [ ] 系统 HDR 开启时亮度/色彩正确（真 HDR 直出）。
- [ ] 系统 HDR 关闭时自动 tone map，画面正常。
- [ ] 拖动/缩放窗口时画面跟随（几何同步生效）。
- [ ] 退出播放页后顶层窗口销毁、无残留。
- [ ] Flutter 主窗口播放页显示黑底（预期行为）。

> **结果：646 阶段 1 未生效。** 真机截图显示右上角内核胶囊是 **`libmpv`**
> （= `PlayerEngine.mediaKit.shortLabel`），说明当前引擎是 media_kit，
> 而原生 UI 门控要求 `engine == 'mpv'` → 顶层窗口代码从未执行。
> 根因与修复见 Phase 2.65。

### Phase 2.65：Windows 启用 MPV 原生 HDR（引擎矩阵 + 视频路径）（1.5.67+647）

> 起因：646 交付后真机截图显示 `libmpv`，原生 UI 未生效。

#### 一、两层根因

**第一层：默认引擎是 media_kit，不是 MPV**

```dart
// player_screen.dart
bool get _nativeUiActive {
  if (_currentEngine != PlayerEngine.mpv) return false;   // ← media_kit 直接返回 false
```

641 把 Windows 默认引擎从 MPV 改成 media_kit；而 646 的原生 UI 只对
MPV 生效 → 顶层窗口代码永远不执行。

**第二层：Windows 引擎列表里根本没有 MPV**

```dart
// 641 之后
case TargetPlatform.windows:
  return const <PlayerEngine>[
    PlayerEngine.mdk,
    PlayerEngine.mediaKit,   // ← 没有 mpv
    PlayerEngine.erika,
  ];
```

设置页 tab 由 `supportedEngines()` 生成 → **用户在设置里也选不到 MPV**。

#### 二、改动

- [x] `player_engine.dart` `supportedEngines()` Windows：
      `[mdk, mediaKit, erika]` → **`[mdk, mpv, erika]`**。
- [x] `defaultEngine()` Windows：`mediaKit` → **`mpv`**。
- [x] `app_settings.dart` `effectiveMpvVideoOutput()` Windows 默认：
      `texture` → **`surface`**（原生顶层窗口需要 `vo=gpu-next` + `wid`
      才能 HDR 直出；texture 路径在 Windows 必崩 `0x1551f`）。
- [x] 文案同步：
      - 播放器页：「平台默认：Android / **Windows** / 鸿蒙使用 **MPV**」
      - MPV 页：「libmpv 内核（Android / **Windows** / 鸿蒙默认）…
        Windows 走原生顶层窗口 + vo=gpu-next，支持 HDR 直出」
      - MPV 页视频路径：「Windows 默认 **Surface**（原生顶层窗口，
        HDR 直出）；纹理路径在 Windows 会闪退，请勿切换」
      - media_kit 页：「646.1 起 Windows 已移除该选项（纹理路径会崩在
        flutter_windows.dll 0x1551f）」

#### 三、修复后的完整链路

```
Windows 默认引擎 = MPV
    ↓
默认视频路径 = surface
    ↓
NativePlayerGating.shouldUse(engine='mpv', output='surface',
                             platform='windows') → true
    ↓
_nativeUiActive → true
    ↓
MpvSessionPlatform.create(nativeUi: true) → 创建 WS_POPUP 顶层窗口
    ↓
MPV vo=gpu-next + wid → 真 HDR 直出
    ↓
Flutter 播放页黑底退场
```

#### 四、测试

- [x] 新增 `test/player_core/windows_mpv_native_646_1_test.dart`（15 项）：
  - 引擎矩阵（列表/默认/设置页可见/旧存档回退）
  - 视频路径（surface 默认、userSet 尊重、Android 不受影响）
  - **门控全链路**（Windows+mpv+surface=true；media_kit/texture=false）
  - 源码守卫（引擎分支、defaultEngine、effectiveMpvVideoOutput、文案）
- [x] 重写 `windows_engine_641_test.dart` → `windows_engine_646_1_test.dart`。
- [x] 更新 `player_engine_test.dart`（4 处）、`player_engine_mpv_test.dart`（1 处）、
      `player_kernel_panel_test.dart`（1 处）、`app_settings_test.dart`（1 处）。

#### 五、待真机验证

- [ ] **播放页变为 Flutter 黑底**（视频在独立原生窗口）——本轮关键判据。
- [ ] 播放 HDR 视频 → 画面可见且亮度/色彩正确。
- [ ] 设置 → 播放器配置 → 能看到 **MPV** tab（不再是 media_kit）。

> **结果：647 部分成功。** 真机截图显示：
> - ✅ 内核胶囊已是 **MPV**（引擎对了）
> - ✅ 视频**通过原生窗口渲染出来了**（HDR 直出路线可行！）
> - ❌ 但窗口是 `WS_POPUP` 覆盖式，飘在左上角、尺寸不匹配播放页
> - ❌ Flutter 控件被原生窗口遮挡，用户看不到/点不到
> → 转向「独立标准窗口」方案，见 Phase 2.66。

### Phase 2.66：Windows 独立原生播放器窗口（标准窗口）（1.5.68+648）

> 起因：647 后真机截图显示视频已能通过原生窗口渲染，但窗口样式不对。

#### 一、问题

646/647 用 `WS_POPUP | WS_EX_TOPMOST | WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW`
创建「覆盖 Flutter 窗口」的无边框窗口：

| 问题 | 后果 |
|---|---|
| `WS_POPUP` 无标题栏/边框 | 用户无法拖动/缩放/关闭 |
| 依赖 Flutter 几何同步 | 坐标基准算错 → 窗口飘在左上角 |
| 无 UI 层 | Flutter 控件在原生窗口**后面**，完全不可见 |

#### 二、方案：独立标准窗口（像 PotPlayer）

```
独立窗口（WS_OVERLAPPEDWINDOW：标题栏/边框/最小化/最大化/关闭）
├─ 子窗口 A：MPV 渲染（vo=gpu-next + wid → HDR 直出）
└─ 子窗口 B：UI 叠加层（WS_EX_LAYERED 透明，阶段 3 画控件）
```

关键变化：

| 项 | 646/647 | 648 |
|---|---|---|
| 窗口样式 | `WS_POPUP` | **`WS_OVERLAPPEDWINDOW`** |
| 扩展样式 | TOPMOST/NOACTIVATE/TOOLWINDOW | **无**（普通窗口） |
| 尺寸 | 跟随 Flutter 几何 | **固定初始 1280×720，用户自由调整** |
| Flutter 播放页 | 退场但仍有控件层 | **整页退场** |
| 退出 | Flutter 接管 | **窗口关闭按钮 / ESC** |

#### 三、改动

**C++**

- [x] `CreateHostWindow`：`WS_OVERLAPPEDWINDOW | WS_VISIBLE`，
      扩展样式归零；`CW_USEDEFAULT` 初始位置。
- [x] `SetWindowLongPtrW(GWLP_USERDATA, this)`：让 `HostWndProc` 能访问实例
      （静态 wndproc 需要反查指针）。
- [x] `WM_SIZE`：渲染子窗口与 UI 层跟随客户区尺寸。
- [x] `WM_CLOSE`：先 `EmitHostEvent("window-close")` 通知 Dart 走离房确认，
      但**仍放行 `DefWindowProc`**——Dart 若未响应，用户仍需能关掉窗口。
- [x] `WM_KEYDOWN`：转发 ESC（关闭）/ 空格（播放暂停）/ 左右（seek）/
      F11（全屏）。
- [x] `WM_LBUTTONDOWN`：转发 `tap`（阶段 3 接控件显隐）。
- [x] `CreateUiOverlay()`：`WS_EX_LAYERED | WS_EX_TRANSPARENT` 透明子窗口，
      `SetLayeredWindowAttributes(0,255,LWA_ALPHA)`。
- [x] `createRenderSurface` 之后立即 `CreateUiOverlay()`（创建顺序决定 Z 序）。
- [x] `DestroyHostWindow`：UI 层 → 渲染层 → 主窗口。
- [x] `UpdateHostWindow`：去掉 `HWND_TOPMOST`（独立窗口普通 Z 序）。
- [x] `EmitHostEvent(type)`：通过 event_sink 把事件发给 Dart。

**Dart（`himi_mpv_windows.dart`）**

- [x] 新增 `_hostEvents` 流 + `hostEvents` getter。
- [x] `nativeUi` 分支订阅 surface 事件通道，把窗口事件转发到 `_hostEvents`。
- [x] `dispose` 关闭 `_hostEvents`。

**接口 / 适配器**

- [x] `MpvHostWindowSession.hostEvents` 声明。
- [x] `MpvPlayerAdapter.hostEvents` 转发（类型判断，非 Windows 返回空流）。

**播放页（`player_screen.dart`）**

- [x] 新增 `_attachHostWindowEvents()` 订阅并映射事件：
      `window-close` → `_safePopPlayerPage()`；
      `toggle-play` → `_togglePlayPause()`；
      `seek-backward/forward` → `_seekRelative(∓5000)`；
      `toggle-fullscreen` → 记录（原生窗口自管）；
      `tap` → 切换控件显隐。
- [x] `dispose` 取消 `_hostEventSub`。
- [x] **移除 `_syncNativeHostGeometry`**（独立窗口不再跟随 Flutter 布局）。

#### 四、测试

- [x] 新增 `test/player_core/windows_standalone_window_648_test.dart`（21 项）：
  - C++ 窗口样式（`WS_OVERLAPPEDWINDOW`、无 POPUP/TOPMOST/NOACTIVATE/TOOLWINDOW）
  - `WM_SIZE` 子窗口跟随、`WM_CLOSE` 放行、按键/点击转发
  - UI 叠加层（`WS_EX_LAYERED`、Z 序、销毁顺序）
  - Dart `hostEvents` 流、订阅转发、dispose 关闭
  - 接口/适配器声明、播放页事件映射与退场

#### 五、待真机验证

- [ ] 进播放页 → 弹出**独立标准窗口**（标题栏/边框/最小化/最大化/关闭）。
- [ ] 可拖动、缩放、最大化，画面跟随（`WM_SIZE`）。
- [ ] 播放视频正常（HDR 直出）。
- [ ] 点关闭按钮 / 按 ESC → 走离房确认 → 返回。
- [ ] 空格播放暂停、左右方向键 seek。
- [ ] **已知限制**：本轮**无控件 UI**（顶栏/底栏/弹幕），阶段 3~5 实现。
- [ ] 若仍是 Flutter 播放页（有控件）：发 `%TEMP%\himi_runtime.log` 里
      含 `nativeUi` / `session created` 的行。

> **结果：648 暴露两个问题。** 真机截图显示两个窗口：
> - `HIMI PROBE: layered-alpha`（Flutter 主窗口，**标题被改、全透明**）
> - `HIMI Player`（原生播放器，正常）
>
> 根因与修复见 Phase 2.67。

### Phase 2.67：两个窗口共存 + 删除透明探测调试代码（1.5.69+649）

#### 一、`HIMI PROBE` 窗口的根因（639 遗留调试代码）

639 时期为调试「子 HWND 被 Flutter 遮挡」，写了一套**自动运行的透明探测**：

```dart
// himi_mpv_windows.dart（已删）
if (!_transparencyProbeStarted && nativeSurface && hdr &&
    values['vo-configured'] == 'yes') {
  _transparencyProbeStarted = true;
  unawaited(_runTransparencyProbe());   // ← 原生 surface + HDR 时自动跑
}
```

```dart
// _runTransparencyProbe（已删）
for (final mode in ['dwm-blur', 'layered-alpha', 'region-hole']) {
  await setTransparencyProbe(mode);          // ← 把 Flutter 窗口设成全透明
  await Future.delayed(Duration(seconds: 8)); // ← 每种停留 8 秒
}
```

```cpp
// 插件把 Flutter 窗口标题改成 HIMI PROBE: <mode>（已删）
const std::wstring title = L"HIMI PROBE: " + mode;
```

648 改用**独立窗口**后，这套探测完全无用且有害（会改标题、全透明 30 秒）。

#### 二、改动

**删除探测代码**

- [x] Dart：删 `_transparencyProbeStarted`、`_runTransparencyProbe()`、
      诊断回调里的自动触发。
- [x] C++：删 `SetTransparencyProbe()` / `CaptureTransparencyState()` /
      `ClearTransparencyProbe()`、`setTransparencyProbe` channel 分支、
      `original_window_title_` / `original_view_ex_style_` /
      `original_view_region_` / `transparency_state_captured_` 字段、
      `HIMI PROBE:` 改标题逻辑（共约 5.8KB 代码）。

**两个窗口共存**

- [x] `player_screen.dart`：`_nativeUiActive && Windows` 时
      `return const SizedBox.shrink()`——播放页不渲染任何可见内容，
      但 State 保留在路由栈里，业务逻辑（房间/弹幕/进度上报/选集）继续运行。
      **守卫放在所有 `ref.watch`/`ref.listen` 之后**，否则会跳过设置监听。
- [x] `router.dart`：`/player/:id` 的 `CustomTransitionPage.opaque: true → false`
      ——详情页在下方透出。
- [x] `CreateHostWindow`：已存在时 `ShowWindow(SW_RESTORE)` +
      `SetForegroundWindow`（聚焦而非重复创建）。
- [x] 新增 channel `focusHostWindow` + Dart `HimiMpvWindowsSession.focusHostWindow()`
      + `MpvSessionPlatform.focusHostWindow()`。
- [x] 新增 `lib/providers/native_player_provider.dart`：
      `nativePlayerActiveProvider`（StateProvider<bool>）。
- [x] `player_screen.dart`：`_syncNativePlayerActiveFlag()` 同步该标志；
      `_safePopPlayerPage()` 里复位。
- [x] 7 处播放入口加守卫（窗口已开 → 只聚焦，不重复 push）：
      - `detail_screen.dart`：`_focusNativePlayerIfActive()` 辅助方法 + 3 处
        （剧集 / 电影 / 房间模式）
      - `room_screen.dart`：1 处（进入播放）
      - `room_menu_button.dart`：3 处（扫码加入 / 输码加入 / 创建房间）

#### 三、测试

- [x] 新增 `test/player_core/windows_coexist_649_test.dart`（15 项）：
  - 探测代码已删（Dart/C++/头文件，含 `HIMI PROBE` 断言）
  - 聚焦已有窗口（C++ `SetForegroundWindow` + channel + Dart 三层）
  - 全局 provider + 同步/复位
  - 7 处入口守卫（详情页 3 / 房间页 1 / 房间菜单 3）
  - 播放页不可见 + 守卫位置（在 ref.listen 之后）+ 路由 `opaque: false`

#### 四、待真机验证

- [ ] 进播放页 → **只弹出 `HIMI Player` 一个窗口**（不再有 `HIMI PROBE`）。
- [ ] Flutter 窗口显示**详情页**（不再黑屏/全透明）。
- [ ] 两窗口可互相切换；拖动/缩放播放器窗口画面跟随。
- [ ] 详情页**再次点播放** → 聚焦已有播放器窗口，不开第二个。
- [ ] 关闭播放器窗口 / ESC → 回详情页。
- [ ] **已知限制**：仍无控件 UI（顶栏/底栏/弹幕），阶段 3~5 实现。

### Phase 2.68：鸿蒙 HAP + APP 双产物构建（1.5.71+651）

> 起因：需要鸿蒙 `.app` 包（应用市场分发包），而非只有 `.hap`。

#### 一、HAP 与 APP 的区别

| 项 | HAP | APP |
|---|---|---|
| 本质 | 单模块安装包 | 完整应用包（含各模块 hap + pack.info） |
| 用途 | 设备调试安装（`hdc install`） | AppGallery / 企业分发 |
| 能否直接装设备 | ✅ | ❌（需经应用市场） |
| 构建命令 | `flutter build hap` | `hvigorw assembleApp` |

#### 二、关键技术点（实测确认）

- **`flutter build hap` 不产出 `.app`** —— 必须用 hvigor。
- **`assembleApp` 必须 `--mode project`**：用 `--mode module` 会报
  `Task ['assembleApp'] was not found in the project ohos`。
- **必须 JAVA 在 PATH**：否则 `spawn java ENOENT`（错误信息不直观）。
- 产物路径：`ohos/build/outputs/default/ohos-default-unsigned.app`。
- **签名命令与 HAP 相同**（`hap-sign-tool sign-app` + `verify-app`），
  实测 53MB app 签名与校验均成功。

#### 三、改动

**`scripts/ohos_pack.sh`**

- [x] 按扩展名识别输入：`*.app` → `IS_APP=1`。
- [x] `.app` **跳过 `app_packing_tool` 重打包**（hvigor 产物已含版本号
      与 pack.info），直接进入签名。
- [x] `.hap` 保持原流程（重打包写入 versionName/versionCode）。
- [x] 输出提示按类型区分（`HAP:` / `APP:`）。

**`scripts/build_ohos_local.sh`**

- [x] 新增 `build_app()`：`hvigorw assembleApp --mode project
      -p product=default --no-daemon`。
- [x] 构建前检查 `command -v java`（提前拦截，避免 `spawn java ENOENT`）。
- [x] 新增 `sign_one()`：hap 与 app 各签名一次并生成 `.sha256`。
- [x] 清理逻辑同时覆盖 `*-local-signed.hap` / `*.app` / `*.sha256`。

#### 四、产物

```
dist/ohos/local/
├── himi-sync-ohos-<ver>-<code>-local-signed.hap       # 设备调试
├── himi-sync-ohos-<ver>-<code>-local-signed.hap.sha256
├── himi-sync-ohos-<ver>-<code>-local-signed.app       # 应用市场分发
└── himi-sync-ohos-<ver>-<code>-local-signed.app.sha256
```

#### 五、测试

- [x] 新增 `test/ci/ohos_app_build_651_test.dart`（12 项）：
  - `build_app()` 存在、用 `--mode project`、构建前查 java
  - APP 产物路径、hap/app 各签名一次、清理覆盖两种格式
  - `ohos_pack.sh` 按扩展名识别、`.app` 跳过重打包、签名命令通用
  - 版本号 1.5.71+651

#### 六、注意事项

- **`.app` 不能直接安装到设备**，设备调试仍用 `.hap`。
- 当前用**自签证书**（`~/himi-signing/himi-release-linux.*`）；
  上架 AppGallery 需华为官方签发的发布证书。
- 构建时间增加约 2 分钟（`assembleApp` 会重新编译 ArkTS）。

#### 七、上架踩坑：AGC 校验 API Release 类型（651 后续）

> 提交 AppTest 邀请测试时 AGC 报：
> 「经检测发现，您的应用使用了 HarmonyOS **beta 版本**的 API」

**根因**：本机 Command Line Tools 是 **beta 渠道**：

```json
// 替换前 sdk/default/sdk-pkg.json
{ "version": "26.0.0.23", "releaseType": "Beta1", "stage": "Beta1" }
```

包内元数据随之变成 `apiReleaseType = Beta1` → AGC 拒绝。

**修复**：换成 Release 渠道的 Command Line Tools。

| 项 | 替换前（beta） | 替换后（release） |
|---|---|---|
| CLI 版本 | `26.0.0.461` | **`26.0.0.865`** |
| SDK 版本 | `26.0.0.23` Beta1 | **`26.0.0.105` Release** |
| `releaseType` | `beta` | **`release`** |
| hvigor | 6.26.1 | 6.26.9 |
| ohpm | 26.0.0.410 | 26.0.0.630 |
| 包内 `apiReleaseType` | `Beta1` | **`Release`** |

**替换时的两个坑**：

1. **目录层级不同**：新版解压后是 `command-line-tools/`，但仓库脚本与环境
   变量一直用 `harmonyos-clt/` 作为根（旧版是
   `harmonyos-clt/command-line-tools/`）。放置时需注意层级一致。
2. **`~/.config/flutter/settings` 硬编码旧路径**：
   ```json
   { "ohos-sdk": "/home/mojito/harmonyos-clt/command-line-tools/sdk" }
   ```
   目录层级变更后该路径失效 → Flutter-OH 报
   `No Hmos SDK found. Try setting the HOS_SDK_HOME environment variable.`
   需同步改为新路径。

**回滚方式**：

```bash
rm -rf /home/mojito/harmonyos-clt
mv /home/mojito/harmonyos-clt.beta.bak/command-line-tools /home/mojito/harmonyos-clt
# 并把 ~/.config/flutter/settings 的 ohos-sdk 改回 .../command-line-tools/sdk
```

**其他 AGC 权限校验坑**（同批遇到）：
AGC 会比对「隐私政策声明的 user_grant 权限」与「包内实际权限」。
本项目包内只有 `INTERNET` + `GET_NETWORK_INFO`（都是 system_grant），
所以隐私政策里**不应**声明 `READ_IMAGEVIDEO` / `WRITE_IMAGEVIDEO` /
`DISTRIBUTED_DATASYNC`——相册读写走 `photoAccessHelper.createAsset`
与系统文件选择器，无需显式权限声明。

#### 八、`.app` 云调试报「应用版本错误」（652）

> 现象：云调试 Mate 90 Pro（HarmonyOS 7.0.0.109）上
> **`.hap` 能装、`.app` 报「应用版本错误」**。

**根因：两个包的 `deviceTypes` 不一致**

| 包 | `deviceTypes` | 来源 |
|---|---|---|
| `.hap`（能装） | `['phone']` | `ohos_pack.sh` 重打包时强制改写 |
| `.app`（报错） | `['default', 'tablet']` | hvigor 原生产出，**跳过重打包故未改写** |

`ohos/entry/src/main/module.json5` 原本声明的是
`["default", "tablet"]`——`default` 不是有效设备类型，且**缺 `phone`**
→ 云机（phone 类型）判定「不适用此设备」→ 报「应用版本错误」。

**修复**：

- [x] `module.json5`：`["default","tablet"]` → **`["phone","tablet"]`**。
- [x] `ohos_pack.sh`：定义 `DEVICE_TYPES = ['phone','tablet']`，
      3 处硬编码 `['phone']`（module / pack.info 的 modules / packages）
      统一引用该常量，避免 `.hap` 与 `.app` 再次漂移。
- [x] 新增 `test/ci/ohos_device_types_652_test.dart`（5 项）：
      声明含 phone、不含 default、脚本用统一常量。

**验证**：重建后 `.app` 的 `pack.info`（modules + packages）与内部
`entry-default.hap` 的 `module.deviceTypes` 均为 `['phone','tablet']`。

**教训**：`.app` 走「跳过重打包」分支，**不经过 `ohos_pack.sh` 的任何
改写**。凡是在该脚本里对 `module.json` 做的修正，都必须同步到源头
`module.json5`，否则 `.app` 与 `.hap` 会漂移。

#### 九、Windows 原生窗口建了但播放页不退场（653）

> 现象：Windows 真机截图——**左侧 Flutter 窗口同时显示详情页与播放页
> 顶栏/底栏**（`末路兼职 – S01E03` + 进度条 + 控制按钮），右侧是原生
> `HIMI Player` 窗口。

**根因：门控链断在 `nativeUiPlatformName`**

```dart
// 修复前
static String? get nativeUiPlatformName {
  if (isOhos) return 'ohos';
  if (Platform.isAndroid) return 'android';
  return null;              // ← Windows 返回 null
}
```

调用链：

```
_openNativeUiIfNeeded()
  final platform = MpvSessionPlatform.nativeUiPlatformName;
  if (platform == null) return;      // ← Windows 在这里退出
  ...
  nativeUiActive.value = true;       // ← 永不执行
```

于是：

```
nativeUiActive == false
  → PlayerScreen._nativeUiActive == false
  → build() 的 `if (_nativeUiActive && Windows) return SizedBox.shrink();`
    守卫不生效
  → Flutter 播放页照常渲染（叠在详情页上）
```

**关键误判点**：原生窗口**是正常创建的**（走 `nativeUi: true` 会话路径，
`HimiMpvWindowsSession._start()` 里建 `WS_POPUP`）。所以「窗口建了 ≠
门控通过」——只看窗口是否出现会得出错误结论。

**修复**：

- [x] `mpv_session_platform.dart` `nativeUiPlatformName` 加 Windows 分支：
      `if (Platform.isWindows) return 'windows';`
- [x] 配套方法在 Windows 保持空实现（窗口由会话创建，无需 open/close）：
      `openNativeUi` / `closeNativeUi` / `pushNativeState` /
      `nativeUiCommandStream`。
- [x] 新增 `test/player_core/windows_native_ui_active_653_test.dart`（10 项）：
      平台名覆盖、门控顺序（active 在 platform 检查之后）、退场守卫、
      配套方法空实现。
- [x] `test/ci/ohos_device_types_652_test.dart` 的版本号断言改为格式校验
      （避免每轮都要改具体版本）。

**修复后的完整链路**：

```
Windows + MPV + surface
  → _nativeUiEnabled = true（会话创建时按实际 surface 算好）
  → _openNativeUiIfNeeded()
  → platform = 'windows'                ← 新增
  → nativeUiActive.value = true         ← 关键
  → _onNativeUiActiveChanged()
      ├─ setState（触发重建）
      ├─ _attachHostWindowEvents()（订阅关闭/按键/tap）
      └─ _syncNativePlayerActiveFlag()（详情页「已开则聚焦」）
  → build() 命中守卫 → SizedBox.shrink()
  → Flutter 窗口只剩详情页
```

**已知限制（阶段 3 处理）**：

`suspendNativeUi()` / `resumeNativeUi()` 在 Windows 上是空实现 →
原生播放器窗口会**盖住** Flutter 的离房确认框与房间资源搜索页。
需在阶段 3 实现原生 UI 后一并解决（或用 `ShowWindow(SW_HIDE)` 临时隐藏）。

#### 十、Windows 播放器 UI 方案：为什么最终选 Qt（654）

> 背景：653 之后 Windows 有了「能播放、能 HDR 直出、能拖动缩放」的原生
> 窗口，但**里面没有任何控件**（`ui_hwnd_` 只是个透明空壳）。要补齐底栏
> / 顶栏 / 面板 / 弹幕，必须先定 UI 技术方案。

**候选方案对比**

| 方案 | 工作量 | 观感还原 | 主要风险 |
|---|---|---|---|
| C++ 手绘 Direct2D + DirectComposition | ~2500 行 | ⭐⭐ | DComp 初始化复杂、逐像素调 |
| Dear ImGui | ~500 行 | ⭐⭐⭐ | 默认观感偏调试工具，主题定制量大 |
| Slint | ~300 行 | ⭐⭐⭐⭐ | 需引入 Rust 构建链 |
| WebView2 + HTML/CSS | ~400 行 | ⭐⭐⭐⭐⭐ | 依赖 Edge Runtime，+50MB 内存 |
| **Qt Quick / QML** | ~1200 行 | ⭐⭐⭐⭐⭐ | 引入 Qt 依赖（~1.5GB，仅 CI） |
| Flutter 多窗口（`desktop_multi_window`） | ~800 行 | ⭐⭐⭐⭐⭐ | **会重现 Z 序问题**，不可行 |

**选 Qt 的理由**：

- 仓库里**已有** `native/windows_qt_client/` 骨架（M0 完成），不是从零开始
- QML 与 Flutter 心智模型极近（声明式布局 + 属性绑定 + 动画）
- 圆角/渐变/阴影/透明度都是原生能力，观感可精确还原
- 本机没装 Qt **不构成障碍**——Windows C++ 代码本来只在 CI 编译

**决定性的技术约束（必须先说清）**

想让 QML 覆盖在视频上，就得把 mpv 渲染进 QML 场景
（`mpv_render_context`）。但 **libmpv 的 render API 只有 OpenGL 与软件
后端，没有 D3D11**：

```
OpenGL FBO 路径 → mpv 转成 SDR RGBA 交给 Qt → HDR 直出丢失
```

所以「QML 单窗覆盖视频」与「HDR 直出」**不可兼得**。用户选择保 HDR，
即路线 A：mpv 独占 HWND 直出，QML 用**独立透明窗口**叠加。

**职责边界（用户明确要求）**：Qt **只做播放器窗口**。RTM、房间同步、
Emby、弹幕拉取与匹配全部留在 Flutter——Flutter 是唯一逻辑权威。
推论：弹幕只能在 Qt 侧绘制（Flutter 窗口不覆盖视频区），Flutter 负责
拉取/匹配/算时间轴，通过 IPC 把 `{time, text, color, mode}` 推给 Qt。

**654 spike：先验证唯一的致命假设**

> mpv 用 `wid` 直出到 Qt 创建的 HWND 时，HDR 是否还在？

刻意保持最小（不接 Flutter / IPC / RTM，片源走命令行），因为假设不成立
的话前面写的 IPC 与 QML UI 全部白费。

同时内置**两种挂载模式**来隔离两类失败——这是本轮最关键的设计：

| 模式 | 形态 | 用途 |
|---|---|---|
| `Child`（默认） | mpv 子窗口挂在 Qt 窗口客户区 | 最终架构形态 |
| `TopLevel`（`--video-top-level`） | mpv 独立顶层窗口，跟随 Qt 几何 | 排除「Qt 遮挡子窗口」因素 |

判读表：

```
子窗有画面              → 最终架构可行，直接看 HDR 结论
子窗黑屏 / 顶层有画面   → Qt 遮挡子窗口（同 Flutter 灰屏根因），655 改覆盖层
两种都黑屏              → mpv 侧问题（片源/解码），与 Qt 无关
```

只做一种模式的话，一旦黑屏就分不清是「Qt 遮挡」还是「HDR 失败」，
结论会被带偏——Flutter 当年就栽在这个混淆上（`surface` 灰屏被误判为
渲染失败，实际是被 DirectComposition 遮挡）。

**HDR 判据（唯一权威来源）**

```cpp
// 观察两个属性，但只用 video-out-params 判定
mpv_observe_property(mpv_, 0, "video-out-params", MPV_FORMAT_NODE);
mpv_observe_property(mpv_, 0, "video-params", MPV_FORMAT_NODE);
```

| 属性 | 含义 | 误用后果 |
|---|---|---|
| `video-params` | **片源**参数（HDR 片源恒为 pq/bt.2020） | 会把「tone map 成 SDR」误判成直出成功 |
| `video-out-params` | mpv 真正交给 swapchain 的参数 | ✅ 直出 = pq/bt.2020；tone map = bt.1886/bt.709 |

辅助判据（截图法）：HDR 直出时 `Win+Shift+S` 截图会**明显过曝**
（屏幕 1000nit 被压到 100nit）；降成 SDR 时截图与屏幕基本一致。

**改动清单**

- [x] `CMakeLists.txt`：删除 M1 的声网 RTM 强制依赖（旧版缺
      `AGORA_RTM_SDK` 直接 `FATAL_ERROR`，spike 无法独立构建）；
      改为 `LIBMPV_DIR`，校验 `include/mpv/client.h`，兼容
      `libmpv.dll.a` 与 `libmpv.lib`，POST_BUILD 拷 `libmpv-2.dll`。
- [x] 新增 `src/mpv_window.{h,cpp}`（约 580 行）：子 HWND / 顶层 HWND
      双模式、`wid` 注入、HDR 选项、`video-out-params` 观测、
      显示器 HDR 探测（`IDXGIOutput6`）、标题栏状态摘要、按键交互。
- [x] `main.cpp`：去掉 `RtmEngine`，加 `QCommandLineParser`
      （`url` / `--no-hdr` / `--video-top-level`）。
- [x] `Main.qml`：黑底空壳 + 底部操作提示条（全屏隐藏）。
- [x] 删除 `src/rtm_engine.{h,cpp}`（RTM 留在 Flutter，不再需要）。
- [x] `.github/workflows/windows-qt-client.yml`：改手动触发、Qt 6.8.3
      `msvc2022_64`、下载 shinchiro dev 包提供 `LIBMPV_DIR`、
      `windeployqt --qmldir`、产物完整性校验。
- [x] 新增 `test/ci/windows_qt_spike_654_test.dart`（46 项）：构建配置、
      `wid` 时序、HDR 判据、选项一致性、验证辅助、事件泵、inset、
      「不接 RTM」、CI 工作流。

**关键实现细节（每条都有明确失败模式）**

| 细节 | 写错的后果 |
|---|---|
| `wid` 必须在 `mpv_initialize` **之前**设置 | mpv 自己开一个黑窗，视频不在 Qt 窗口里 |
| 原生 HWND 永远画在 QML 之上（Win32 硬规则） | 底部提示条被盖住 → 子窗口高度要减去 inset |
| 析构先 `mpv_terminate_destroy` 再 `DestroyWindow` | 反过来 mpv 会往已释放的 HWND 里画 |
| 必须 `mpv_request_log_messages` | 不请求则 `MPV_EVENT_LOG_MESSAGE` 永不到来 |
| 几何同步要做变化检测 | 20ms 泵一次，无条件 `SetWindowPos` 会持续触发重绘 |

**两个编译期坑（都已加测试锁定）**

1. **窗口类名必须是 `wchar_t`**：`WNDCLASSEX::lpszClassName` 与
   `CreateWindowEx` 第 2 参都是 `LPCWSTR`，写成 `char[]` 直接 C2664。
2. **raw string 必须用自定义分隔符**：验证文本里有
   `"HDR10 ✓ (BT.2020/PQ)"`，其中的 `)"` 会被默认终止符 `R"( ... )"`
   误判为结束 → 字符串提前截断 → C2001/C2143。改用
   `R"himi( ... )himi"`。

#### 十一、删除 Android surface→texture 自动回退，改为纯手动（655）

> 用户真机：「安卓 MPV surface 为啥之前手机播是好的，现在会自动回退到
> 纹理？」

**时间线对得上**：640（2026-11-08）引入自动回退，之后才出现该现象。

**640 原本要解决什么**：Mali-450 盒子（H96 Max RK3528）上
`vo=gpu-next` + `gpu-context=android` 的 EGL 初始化失败 → 有声音无画面。
而 MDK 能播是因为它走 `tunnel`（MediaCodec 直写 SurfaceView buffer
queue，**完全绕过 GL/EGL**）。640 于是加了「运行时检测失败并自动回退」。

**为什么必须删掉**——两个致命缺陷：

**缺陷 1：判据太宽，正常设备会误判**

```dart
final failed = (t.contains('egl') && (t.contains('fail') || ...)) ||
    t.contains('could not create') ||     // ← 没有前缀限定
    t.contains('failed to create') ||     // ← 没有前缀限定
    (t.contains('vo/') && t.contains('not supported')) ||
    t.contains('no video output');
```

`could not create` / `failed to create` 是通用短语，mpv 的 info 级日志里
音频设备、字幕字体、某个解码 profile 都会打。**命中一行就判定
「surface 渲染失败」**。

另一条 `vo-configured` 连续 5s 非 `yes` 同样误伤：网络转码起播慢、
4K HEVC 硬解初始化慢、片头黑场都满足条件。

**缺陷 2：误判被持久化后无法自愈（这才是「永久」的原因）**

640 提交说明写「持久化 `mpvVideoOutput=texture`（**userSet 保持
false**）」，但实际实现是：

```dart
// settings_provider.dart
mpvVideoOutput: mpvVideoOutput,
mpvVideoOutputUserSet: mpvVideoOutput != null ? true : null,  // ← 恒置 true
```

`update()` 无法区分「用户手动改」与「程序自动改」，一律置
`userSet = true`。而 `userSet == true` 是最高优先级：

```dart
static String effectiveVideoOutput({...}) {
  if (windows && !userSet) return texture;
  return normalizeVideoOutput(configured);   // userSet 时直接用 configured
}
```

→ **一次误判 = 该设备永久锁定纹理，重启也不恢复**。

**为什么测试没发现**：640 的测试只断言「回调被调用」，**从未断言
`userSet` 的值**。

**完整因果链**

```
Mali-450 盒子真黑屏（真实问题）
  → 640 加两条自动检测规则
  → 规则太宽（裸 could not create、5s vo-configured）
  → 普通手机播慢源/4K 时误命中
  → _fallbackToTexture() → onSurfaceRenderFailed()
  → notifier.update(mpvVideoOutput: 'texture')
  → settings_provider:148 把 userSet 置成 true   ← 违反 640 原意
  → 下次启动 effectiveVideoOutput 直接采用 texture，跳过平台默认
  → 「以前手机播是好的，现在自动回退到纹理」
```

**改动清单**

- [x] 删除插件侧全部自动回退：`_forceTexture` / `_textureFallbackTried` /
      `_voNotConfiguredTicks` 三个字段，以及 `_maybeFallbackOnLog` /
      `_startVoConfiguredWatch` / `_fallbackToTexture` 三个方法。
- [x] `effectiveSurface` 回归 `= nativeSurface`（只由设置决定）。
- [x] 日志订阅只记日志，不再触发任何回退（诊断能力保留）。
- [x] 删除 adapter 的 `onSurfaceRenderFailed` 字段与播放页的
      `_onSurfaceRenderFailed()`（不再自动写 `mpvVideoOutput`）。
- [x] 设置文案：`渲染失败自动回退纹理` → `若出现有声音无画面，请手动
      切到「纹理」`（Windows 文案不变）。
- [x] **一次性迁移**：`AppSettings.mpvTextureMigration()` 对
      「`texture` + `userSet=true` + 未迁移过」重置为 `surface` +
      `userSet=false`，并用新字段 `mpvTextureAutoMigrated` 保证**只跑
      一次**（之后用户手动选纹理不会被反复重置）。
- [x] 测试重构：`surface_fallback_640_test.dart` 改写为「验证自动回退已
      彻底删除」（18 项）；640 里**仍然有效**的修复（texture 时序死锁、
      硬解默认、人数修复、TV 控件位置）移到
      `surface_fallback_640_retained_test.dart`（13 项）；新增
      `mpv_texture_migration_655_test.dart`（12 项）。

**保留 vs 删除的边界**

| 640 内容 | 655 处置 |
|---|---|
| surface 失败自动回退 | **删除** |
| 回退后持久化 texture | **删除** |
| texture 时序死锁修复（先开媒体再等纹理） | 保留 |
| MPV 硬解默认生效（`decodeMode='hw'`） | 保留 |
| 人数修复（观众 ID 统一 + 退出必发 leave） | 保留 |
| TV 引擎控件位置 | 保留 |

**教训**：**自动判断不该变成永久设置**。`settings_provider.update()` 缺少
「用户手动改」与「程序自动改」的来源区分，是这个 bug 的根子。同类隐患
在 `videoOutput`（fvp/MDK 那套）上仍然存在，只是被
`eglFaultWriteBack` 的 `if (userSet) return null` 挡住了。

#### 十二、渲染器 `vo` 也改为手动选择（655 续）

> 用户追问：「GLES 版本探测准吗？」→ 不准。→ 「也该手动设置」。

**639 的探测做了什么**

```kotlin
// HimiMpvAndroidPlugin.kt: queryGlEsVersion()
display = EGL14.eglGetDisplay(EGL_DEFAULT_DISPLAY)
EGL14.eglInitialize(display, ...)
for (clientVersion in intArrayOf(3, 2)) {   // 试 ES 3.x，失败退 2.0
    eglCreateContext(...)                    // 1×1 pbuffer
}
val glVersion = GLES20.glGetString(GL_VERSION)   // "OpenGL ES 3.2 ..."
val match = Regex("OpenGL ES (\\d+)\\.(\\d+)").find(glVersion)
EGL14.eglTerminate(display)                  // ← finally 里
```

```dart
_glSupportsGpuNext = major > 3 || (major == 3 && minor >= 1);  // GLES ≥ 3.1
```

**三个缺陷**

| # | 缺陷 | 后果 |
|---|---|---|
| 1 | 版本号不能预测可用性 | `gpu-next` 需要的不只是版本号，还有扩展集、驱动实现质量、带宽。**640 提交说明自己就承认「驱动可能虚报版本」**——Mali-450 报 GLES 3.1/3.2，但 mpv 自建上下文仍失败 |
| 2 | 探测路径 ≠ 实际渲染路径 | 探测用 1×1 pbuffer（EGL 配置里最宽松的一种），mpv 实际用 ANativeWindow + 可能的 10bit 配置。pbuffer 成功不代表真实路径成功 |
| 3 | `eglTerminate` 风险 | `EGL_DEFAULT_DISPLAY` 是**进程级共享**的（Flutter 引擎可能正在用），在上面 terminate 会释放关联资源。而探测在 `_start()` 里同步 await，Flutter 正在跑 |

**还有一处逻辑是反的**：

```dart
static bool _glSupportsGpuNext = true;   // 默认 true
} catch (_) {
  // 查询失败：保持乐观默认。   ← 查不到能力时反而选激进值
}
```

**改动清单**

- [x] 删除 `_probeGlSupport()` / `_glSupportsGpuNext` / `_glProbed`。
- [x] **连带删除 Kotlin 侧 `queryGlEsVersion` 实现与 MethodChannel 分支**
      （死代码，Dart 已不再调用；顺带消除了 `eglTerminate` 的隐患）。
- [x] `_start()` 不再探测；`HimiMpvAndroidSession.create(vo:)` 接收渲染器。
- [x] 新增 `AppSettings.mpvRenderer`（`auto` / `gpu-next` / `gpu`，默认
      `auto`）+ `resolveMpvVo()` 解析。
- [x] 参数贯通：设置页 → `SettingsNotifier.update(mpvRenderer:)` →
      `MpvPlayerAdapter._mpvRenderer` → `MpvSessionPlatform.create(vo:)` →
      `HimiMpvAndroidSession._voOverride`。
- [x] 低端 GPU 的音画同步补偿（`framedrop=vo` / `audio-buffer=0.2` /
      `vd-lavc-threads=2`）改为跟随手动选择（选 `gpu` 时启用）。
- [x] 设置页新增「渲染器」项（**仅 Android 显示**），文案给出「黑屏/花屏
      时切 gpu（兼容）」的手动指引。
- [x] `resolveMpvVo` 保证**纹理路径恒为 `gpu`**（不受设置影响）——
      media_kit 的 AndroidVideoController 走 TextureRegistry Surface +
      wid + vo=gpu，传别的值会让 `VideoOutput.Resize` 永不触发 →
      纹理 id 恒 null → 超时。
- [x] 测试：新增 `mpv_renderer_manual_655_test.dart`（22 项）；
      `android_gpu_and_room_count_639_test.dart` 的探测断言改写为
      「验证探测已删除」（7 项）。

**手动设置清单（655 后 Android 的全部相关开关）**

| 设置项 | 位置 | 取值 | 默认 |
|---|---|---|---|
| 视频路径 | 播放器配置 → MPV | Surface / 纹理 | Surface |
| 渲染器 | 播放器配置 → MPV | 自动 / gpu-next / gpu（兼容） | 自动 |
| 解码方式 | 播放器配置 → MPV | 智能 / 硬解 / 软解 | 硬解 |

**仍未解决**：无。`queryGlEsVersion` 的 Kotlin 实现与调用分支已一并删除
（含 `eglTerminate(EGL_DEFAULT_DISPLAY)` 那个潜在隐患）。

#### 十三、Windows 播放器窗口改用 Qt（带完整控件）（656）

> 用户质问：「Qt 方案的初衷是给 Windows 播放器加控件，现在做成啥了？」

**盘点 654 的实际产出**：

| 项 | 状态 |
|---|---|
| 初衷 | 给 Windows 播放器加**控件**（底栏/顶栏/面板/弹幕） |
| 654 产出 | 877 行 C++，**零控件**（只有黑底窗口 + 一行提示文字） |
| 646 的 Win32 播放器窗口 | 也是空壳（`WS_EX_LAYERED` 透明窗，不画任何东西） |

**核心失误**：把「验证技术假设」当成了「交付功能」。spike 本身没错，但
没在 spike 之后立刻推进控件，中间还插了两轮无关的 Android 修复。

**架构决策（656）**

```
Flutter 进程（唯一逻辑权威）              Qt 进程（渲染 + 控件）
├─ Emby / 房间同步 / RTM / 弹幕拉取        ├─ mpv（wid 直出，HDR）
├─ 所有播放决策                            ├─ QML 顶栏/底栏/面板
└─ IPC 客户端 ←──── JSON 双向 ────────────→ └─ IPC 服务端
```

**为什么视频不能画进 QML**：libmpv 的 render API 只有 OpenGL 与软件
后端，没有 D3D11。画进 QML 就得走 OpenGL FBO → mpv 先转 SDR RGBA →
**HDR 直出必然丢失**。所以 mpv 自己拥有 HWND，QML 只做控件层，靠
`setOverlayInsets(48, 96)` 给顶栏/底栏让出区域（原生子 HWND 永远画在
QML 之上，这是 Win32 硬规则）。

**协议复用（不重新设计）**

| 层 | 内容 | 来源 |
|---|---|---|
| 状态 | `NativePlayerState`（87 字段） | ✅ 现有，安卓/鸿蒙也在用 |
| 命令 | `NativePlayerCommand`（35 种） | ✅ 现有 |
| 传输 | TCP localhost + token | 🆕 新增 |

**为什么不用命名管道**：最初设计用 `CreateNamedPipe`，但 **Dart 无法
连接 Windows 命名管道**——`Socket.connect` 的 `InternetAddressType.unix`
只支持 Unix domain socket；命名管道必须走 `CreateFile`（原生 API），
Dart 没有内置支持，得再写一个 Flutter 插件做桥接，不划算。改用 TCP
只绑 `127.0.0.1` + 一次性 token 校验，安全性等价。

**为什么 Qt 做服务端**：Flutter 先启动，再由它 `Process.start` 拉起 Qt。
若 Flutter 做服务端，Qt 必须在 Flutter 建好监听前就绪——启动竞态更难
处理。反过来：Qt 启动后立即监听，Flutter 拿到端口后再连，天然没竞态。
端口由 Flutter 选好（绑 0 让系统分配）通过 `--port` 传给 Qt。

**改动清单**

- [x] 删除 654 的 Qt spike（`native/windows_qt_client/`、旧 CI、旧测试）。
- [x] 新建 `native/windows_qt_player/`：
      - `mpv_window.{h,cpp}`：mpv `wid` 直出 + HDR 选项 + `setOverlayInsets`
      - `pipe_server.{h,cpp}`：QTcpServer + auth + NDJSON
      - `player_state.{h,cpp}`：解析 87 字段 JSON，只在变化时发信号
      - `main.cpp`：命令行（`--port` / `--token` / `--hdr` / `--hlg`）
      - QML：`Main.qml` / `TopBar.qml` / `BottomBar.qml` / `SeekBar.qml` /
        `ControlButton.qml` / `Panel.qml`
- [x] 新增 `lib/services/player/qt_player_pipe.dart`（Dart 侧 TCP 客户端）。
- [x] 新增 `lib/services/player/qt_player_adapter.dart`（实现 `PlayerAdapter`，
      把调用翻译成 IPC 命令；渲染相关全空实现）。
- [x] `AppSettings.useQtPlayer`（默认 false，Windows 设置页可见）。
- [x] `MpvSessionPlatform.launchQtPlayer` / `closeQtPlayer`。
- [x] CI：`.github/workflows/windows-qt-player.yml`（Ninja + vcvars64 +
      QT_ROOT_DIR + 捆绑 MSVC CRT + 产物校验）。
- [x] 新增 `test/player_core/windows_qt_player_656_test.dart`（30 项）。

**控件清单（复刻 Windows Flutter 播放器）**

| 区域 | 元素 |
|---|---|
| 顶栏 | 返回 / 标题 / 网速 / 内核 / 解码 / 画面比例 / 倍速 / 全屏 |
| 底栏 | 进度条+时间 / 音量 / 播放暂停 / 下一集 / 弹幕 / 字幕 / 音轨 / 选集 / 倍速 / 全屏 |
| 面板 | 选集（集数+标题）/ 音轨 / 字幕（含关闭）/ 倍速（0.5~3.0） |
| 快捷键 | 空格暂停 / ←→ 快退快进 10s / ↑↓ 音量 / F 全屏 / Esc 退出 |

**顺带修复（656）**

`MpvOutputPolicy.effectiveVideoOutput` 的 Windows 默认值 `texture` →
`surface`。647 只改了 `AppSettings.effectiveMpvVideoOutput`（设置页显示），
漏了这个（**实际播放判定**），导致「设置页显示 Surface、实际走 texture」
——新用户 HDR 永远用不上。646 真机验证能成功，是因为当时手动设置过。

**关键实现细节（每条都有明确失败模式）**

| 细节 | 写错的后果 |
|---|---|
| `wid` 必须在 `mpv_initialize` **之前**设置 | mpv 自己开一个黑窗 |
| 视频子窗口要让出 `insetTop + insetBottom` | 顶栏/底栏被原生窗口盖住，看不见 |
| 状态只在字段变化时发信号 | 20Hz 推送会让 QML 属性绑定反复重建 |
| 端口由 Flutter 选好传参 | 双方各自选端口会撞车 |
| 首帧必须 auth + token | 同机其他进程可误连并注入命令 |
| 析构先 `mpv_terminate_destroy` 再 `DestroyWindow` | mpv 往已释放 HWND 里画 |

#### 十四、真机回归：Qt 窗口没出现（657）

> 现象：开启「使用 Qt 播放器窗口」后播放视频，任务管理器里**只有
> `HIMI` 和 `HIMI Player`，没有 `himi_qt_player.exe`**；窗口仍是 646 的
> Win32 原生窗口（有标准标题栏）。

**三个独立 bug 叠加**：

**bug 1：单人播放路径没接 Qt**

`_startQtPlayer` 只挂在 `_playFromUrl`（房间观众路径）。而单人点「开始播放」
走的是 `_loadStream` —— 那里完全没有 Qt 分支 → 进程从不启动。

**bug 2：`detachedWithStdio` 的管道不读会阻塞子进程**

```dart
mode: ProcessStartMode.detachedWithStdio,   // 创建 stdout/stderr 管道
// 但从来没读 process.stdout / process.stderr
```

Qt 侧 `qInfo()` 往管道写（`[pipe] 监听...`、`[hdr] 实际输出...` 等），
Dart 从不消费 → 缓冲区（约 4KB）写满 → Qt 的 `qInfo` **阻塞主线程**
→ IPC 5 秒连不上 → Flutter 判定「启动失败」→ 静默回退 646。

改为 `ProcessStartMode.detached`（无管道，输出丢弃）。代价是看不到 Qt
日志，但关键状态都通过 IPC 回传。

**bug 3：`FramelessWindowHint` 导致无法拖动缩放**

QML 首版设了 `flags: Qt.Window | Qt.FramelessWindowHint` —— 无标题栏，
用户无法拖动/缩放/最小化，与 646 窗口观感不一致。改为 `flags: Qt.Window`。

**顺带修：HighDPI 下 inset 错位**

QML 的顶栏/底栏高度（48/96）是**逻辑像素**，而 `SetWindowPos` 用
**物理像素**。Qt 6 默认启用 HighDPI 缩放，150% 下视频窗口会少让出
24/48 像素 → 控件被视频盖住一半。

```cpp
const qreal dpr = host->devicePixelRatio();
mpv.setOverlayInsets(qRound(48 * dpr), qRound(96 * dpr));
```

**教训**：两个播放入口（`_loadStream` 单人 / `_playFromUrl` 房间观众）
必须同时接，否则「房间里能、单人不行」这种半残状态很难第一时间发现。

### Phase 3：Android 完整原生控件 + TV

- [x] 同 Phase 2 全部控件（`NativePlayerScreenView` 照 Flutter 观感重画）。
- [ ] **`TvKeyRouter` 焦点/按键路由**（~~已勾选~~ 系**假勾选**：全仓无该
      文件，实际只有 `makeFocusable` 焦点环，无 seek/音量/跨组跳焦/退出确认
      等按键语义）。本轮已识别，待补。
- [ ] 手机手势（单独一轮）。
- [x] overscan/焦点描边。
- [ ] 验收：手机 + TV 遥控器全部语义与 Flutter 一致（需真机）。

### Phase 4：弹幕

- [ ] 鸿蒙 Canvas 弹幕 + 设置面板。
- [ ] Android Compose Canvas 弹幕 + 设置面板。
- [ ] 时间轴分片、轨道、滚动/顶部/底部、透明度、字号、速度、屏蔽词。
- [ ] 验收：双端弹幕性能与时间轴正确。

> 说明：弹幕**开关与样式参数**已在 Phase 2.5 接通设置（`adjustDisplay`
> 的 danmakuSpeed/FontSize/Opacity 三个滑杆），但原生侧暂不绘制，
> 绘制层属 Phase 4。

### Phase 5：房间同步、截图、调试、片头片尾

- [ ] 房主/观众控制。
- [ ] 成员列表、聊天、同步状态。
- [ ] 截图回调与保存。
- [ ] 调试面板完整字段。
- [ ] 片头片尾标记。
- [ ] 验收：双端完整复刻现有 Flutter 播放页。

### Phase 6：切换与生命周期

- [ ] Texture ↔ Surface 切换。
- [ ] 内核切换。
- [ ] 前后台、旋转、全屏。
- [ ] 退出清理、窗口销毁、播放器释放。
- [ ] 返回键只由当前活跃层处理。
- [ ] 验收：连续切换 10 次无残留窗口/无黑屏/无泄漏。

### Phase 7：测试、构建与交付

- [x] Dart 单元测试（Phase 0 协议/门控/控制器 45 项 + 回归 107 项）。
- [x] 鸿蒙 ArkTS 编译（`hvigor CompileArkTS` 零错误）。
- [ ] 鸿蒙真机测试（SDR/HDR 出画、surface/vo 诊断）——需实机。
- [ ] Android CI signed APK——需 CI 触发（本机无 Android SDK）。
- [x] Android 本地编译校验（`android.jar` API 36 + Flutter 桩，全量零错误）
  与状态层 11 项 JVM 单测。
- [ ] TV 遥控器实测——需实机。
- [x] 全量测试与 `flutter analyze`（Flutter-OH 3.35.7：2468 项全通过、
  无任何 analyze 问题）。
- [x] 版本递增（1.5.3+532）、构建产物、签名校验
  （`himi-sync-ohos-1.5.3-532-local-signed.hap`，`verify-app` 通过）。

> 工具链要求：`flutter test` / `flutter analyze` 必须用 Flutter-OH SDK。
> 标准 Flutter 3.47 下 `test/services/ohos_hybrid_platform_view_test.dart`
> 因缺 `PlatformViewsService.initExpensiveOhosView` 无法编译，且 M3 的
> `InkSparkle` 会在测试环境尝试编译 `shaders/ink_sparkle.frag` 失败，
> 波及约 32 个 widget 测试文件——均为工具链差异，与本计划无关。

---

## 9. 测试矩阵

| 场景 | 鸿蒙 | Android 手机 | Android TV |
|---|---|---|---|
| SDR 播放 | ✅ | ✅ | ✅ |
| HDR10 | ✅ | ✅ | ✅ |
| HLG | ✅ | ✅ | ✅ |
| 播放/暂停 | ✅ | ✅ | ✅ |
| seek | ✅ | ✅ | ✅ |
| 音轨/字幕 | ✅ | ✅ | ✅ |
| 选集/版本 | ✅ | ✅ | ✅ |
| 弹幕 | ✅ | ✅ | ✅ |
| 房间同步 | ✅ | ✅ | ✅ |
| 截图 | ✅ | ✅ | ✅ |
| 调试面板 | ✅ | ✅ | ✅ |
| Texture 回归 | ✅ | ✅ | — |
| 旋转/后台 | ✅ | ✅ | — |
| 返回/退出 | ✅ | ✅ | ✅ |
| 遥控器焦点 | — | — | ✅ |

---

## 10. 构建与发布

### 10.1 鸿蒙

```bash
export OHOS_CLT=/home/mojito/harmonyos-clt/command-line-tools
export JAVA_HOME=...
export HOS_SDK_HOME=$OHOS_CLT/sdk
export OHOS_BASE_SDK_HOME=$HOS_SDK_HOME
export DEVECO_SDK_HOME=$HOS_SDK_HOME
export PATH=$JAVA_HOME/bin:/tmp/opencode/flutter_flutter/bin:$OHOS_CLT/tool/node/bin:$OHOS_CLT/bin:$OHOS_CLT/hvigor/bin:$PATH
bash scripts/build_ohos_local.sh
```

- 产物：`dist/ohos/local/himi-sync-ohos-<version>-<build>-local-signed.hap`
- 校验：`hap-sign-tool.jar verify-app`
- 更新两个 `main_pages.json` 后再构建。

**环境依赖（本机实测）**

- Flutter-OH SDK：`git clone --depth 1 -b oh-3.35.7-release
  https://gitcode.com/CPF-Flutter/flutter_flutter.git /tmp/opencode/flutter_flutter`
  → 版本 `3.35.7+ohos-1.0.5`，引擎 `f3113bb0309`，与 `ohos/oh-package-lock.json5`
  及 `ohos/local.properties` 的 `flutter.sdk` 路径一致。
- 首次需要 `flutter precache --ohos` 下载 `bin/cache/artifacts/engine/ohos-arm64-release`。
- 本仓库的 MPV hybrid 平台视图补丁（`tool/ohos_mpv_hybrid/*.patch`）必须应用：
  `framework_platform_views.patch` 直接 `git apply` 到 checkout；
  `engine_arkts.patch` 需解包 `flutter_embedding_release.har` 后用
  `patch -p9` 应用并重新打包（原包保留为 `.har.orig`）。
- `JAVA_HOME` 必须指向 JDK 17，否则 hvigor 打包阶段报 `spawn java ENOENT`
  （本机：`~/.local/share/mamba/pkgs/.../openjdk-17.0.18.../lib/jvm`）。

### 10.2 Android

- 走 GitHub Actions（`android-hdr-ci.yml` / release workflow）。
- 使用现有 Himi release keystore，保证可覆盖安装。
- 三个 ABI 全出。
- 需要同步检查 `scripts/patch_android_signing.sh`。

### 10.3 版本

- 每批交付递增 `pubspec.yaml` 的 `+N`。
- `major/minor/patch` 每段 0–99。
- 构建号单调递增。

---

## 11. 风险与回退

| # | 风险 | 影响 | 应对 |
|---|---|---|---|
| 1 | `createSubWindow` 在部分设备/时机不可用 | 鸿蒙无法全屏原生 | 回退到同窗口 ArkUI `Stack` 覆盖层（`Index` 叠在 FlutterPage 上） |
| 2 | entry 无法导入 HAR 组件 | 编译失败 | 在 `ohos/entry/oh-package.json5` 显式加 `himi_mpv_ohos` 依赖 |
| 3 | 子窗口页面路由缺失 | 白屏/加载失败 | 同时更新 entry 与 template 的 `main_pages.json`；无需重编 index |
| 4 | Android Compose 与 Flutter Gradle 冲突 | 构建失败 | 原生 UI 放 app 模块；插件只提供 Surface/JNI |
| 5 | Surface handle 中途变化 | 黑屏/无声 | 中途变化时重建播放器并恢复位置；正常路径先开宿主再建播放器 |
| 6 | 原生 UI 状态不同步 | 进度/控件错乱 | 250–500ms 快照 + 本地插值 + 事件立即推送 |
| 7 | mpv 本身不出帧 | 独立窗口也白屏 | 保留 `surfaceAttached` / `vo-configured` / `current-vo` / surface 尺寸诊断 |
| 8 | HDR 设备不支持 | 发白/黑屏 | 按显示能力 tone map；调试面板标明实际路径 |
| 9 | TV 遥控器语义遗漏 | 验收失败 | 以现有 Flutter TV 逻辑为唯一基准，逐项写测试 |
| 10 | 子窗口/弹窗残留 | 内存泄漏/悬浮窗 | 所有退出路径统一 `close`；幂等销毁 |

---

## 12. 新会话开工检查清单

1. 阅读本文件与 `docs/mpv_kernels.md`。
2. 检查工作区状态，确认上一批 Surface/诊断改动是否已提交。
3. 确认 `pubspec.yaml` 版本与 build 号。
4. 确认鸿蒙 SDK / Flutter-OH / Java 环境变量。
5. 确认 Android release keystore 与 CI 权限。
6. 从 Phase 0 开始，按阶段提交。
7. 每个阶段结束更新本文件中的勾选状态与实测结果。

---

## 13. 关键代码位置索引

| 位置 | 说明 |
|---|---|
| `plugins/himi_mpv_ohos/ohos/src/main/ets/components/plugin/HimiMpvOhosPlugin.ets` | 鸿蒙 mpv 会话、surface 绑定、通道 |
| `plugins/himi_mpv_ohos/ohos/src/main/ets/components/plugin/HimiMpvSurface.ets` | XComponent / surface 回调 |
| `plugins/himi_mpv_ohos/ohos/src/main/ets/components/plugin/HimiMpvPlatformView.ets` | 现有 PlatformView（Surface 模式将不再使用） |
| `plugins/himi_mpv_ohos/lib/himi_mpv_surface_view.dart` | 现有 Flutter 平台视图 |
| `plugins/himi_mpv_ohos/lib/himi_mpv_ohos.dart` | Dart 侧鸿蒙接口 |
| `plugins/himi_mpv_android/android/src/main/kotlin/com/himi/mpv/android/` | Android Surface/JNI |
| `plugins/himi_mpv_android/lib/himi_mpv_android.dart` | Android media_kit + Surface 会话 |
| `lib/services/player/mpv_session_platform.dart` | 平台会话工厂 |
| `lib/services/player/mpv_player_adapter.dart` | 统一 MPV 适配器、HDR 与诊断 |
| `lib/screens/player/player_screen.dart` | 播放页、Surface/Texture 分支 |
| `ohos/entry/src/main/ets/entryability/EntryAbility.ets` | 鸿蒙入口 |
| `ohos/entry/src/main/ets/pages/Index.ets` | 主页面 |
| `ohos/entry/src/main/resources/base/profile/main_pages.json` | 页面路由 |
| `ohos/template/resources/base/profile/main_pages.json` | 打包用页面路由 |
| `scripts/build_ohos_local.sh` | 鸿蒙本地构建与签名 |
| `scripts/ohos_pack.sh` | HAP 重打包 |
| `android/app/src/main/kotlin/com/himi/syncwatch/MainActivity.kt` | Android 通道注册 |
| `android/app/build.gradle` | Compose 与签名 |

---

## 14. 待新会话确认的少量开放项

1. 是否保留现有 PlatformView Surface 路径作为调试/回退开关（建议保留，默认关闭）。
2. 鸿蒙原生 UI 面板是否允许与 Flutter 视觉不完全一致（此前已确认允许半透明深色近似）。
3. Android 原生 UI 是否确认放 app 模块（建议是，避免插件 Gradle 冲突）。
4. Phase 1 是否必须同时包含调试面板（建议至少包含 Surface/vo/HDR 关键行）。

以上开放项不阻塞 Phase 0；开工时确认即可。

---

### Phase 766：iOS / Erika 全量补齐（erika_flutter 0.2.1 → 0.3.9）

**目标**：iOS 保持 Erika 单引擎（已拍板不换 MPV），把「引擎有能力但 HIMI 未接」的缺口全量补齐。

**阶段 0 升级**：vendored `third_party/erika_flutter` 同步 0.3.9（上游 AimesSoft/liberika）。
重打两处本地补丁（pubspec 裁 linux/ohos、android gradle 不打包 libc++_shared）；上游已原生修复
AimesSoft/Erika→liberika 下载地址，URL 补丁退役。`native_artifacts.properties` 换 0.3.9 SHA。
守卫测试：`test/services/erika_vendor_patch_guard_test.dart`。

**阶段 1 字幕三件套**：`NipaErikaAdapter.setProperty` 接 `subtitle.scale`/`subtitle.margin.y`/
`subtitle.delay`（纯映射 `erika_subtitle_mapping.dart`）；延迟改走 0.3.9 引擎级
`setSubtitleDelay`，并修掉 `_maybeApplySubtitleDelay` 在 MPV/MDK 遗留的「原生属性 + 重写轨」
双重偏移（`PlayerScreen.subtitleDelayViaFileRewrite` 收口）；位图字幕档只禁大小/位置、保留延迟行
（`SubtitleStylePanel.styleEnabled`）；`registerSubtitleMemoryFont` 接 `assets/subfont.ttf`。
测试：`test/player_core/erika_subtitle_*_test.dart`、`test/screens/subtitle_style_panel_test.dart`。

**阶段 2 状态与兜底**：`ErikaEventKind.ended` 事件驱动自动切集（关闭位置猜测兜底）；抽出
`DebugMetricsSource` 接口（`debug_metrics_source.dart`）解耦 `DebugMetricsCollector`，新增
`ErikaDebugSource` 让 iOS 首次出调试面板（Metal/EDR/PQ 输出实况）；`render_backend.dart` 加
Metal 后端（DV 支持）；解码胶囊确认恒 MPV-only。测试：`test/services/erika_debug_source_test.dart`。

**阶段 3 系统媒体集成**：`setMediaMetadata` + `setSystemMediaNavigation`（`ErikaSystemMediaCapable`
+ `himi.ErikaSystemMediaPlayer`），锁屏/控制中心显示片名/剧名/季集/封面、上/下集按钮经
`erika.systemMediaNavigation` 事件闭环；`allowBackgroundPlayback` 设置项（默认 true，
`erikaBackgroundPlayback`）。测试：`test/services/erika_system_media_test.dart`。

**阶段 4 iOS 体验优化**：画质增强 → Erika 原生超分（`resolveErikaUpscaler`：Anime4K CNN /
ArtCNN / MetalFX / VSR / FSR1，R8F64 桌面专用已规避）；续播 `open(startPosition:)`（false
回退 seek）；章节（`chapters()`）+ 当前台词（`subtitleText()`）进诊断快照（与「剧集选集」
语义分离）。测试：`test/services/erika_upscaler_test.dart`。

**注意**：Erika 仅 iOS（694 起 Android TV 已移除），本阶段改动只作用于 iOS 播放栈。

### Phase 767（待办）：iOS 倍速「电流声」= 上游 0.3.9 未在 iOS 走 tempo 阶段

**现象**：iOS（Erika 单引擎）倍速播放（rate≠1）时，音频有类似电流/点击的杂音；与片源无关，是 iOS 路径结构性问题。

**根因（上游 bug，已定位）**：

- 0.3.9 的 iOS AudioQueue 输出 `crates/erika/src/apple.rs`：`push()` 直接
  `buffer.push_frame(frame)`，`set_playback_rate` 仅 `buffer.set_playback_rate(rate)`
  （ring buffer 层简单变速），**没有时间伸缩（SoundTouch tempo）阶段** → 倍速时
  PCM 不连续/被简单重采样 → 电流声。
- 上游修复 `173b002 fix(audio): eliminate clicks and underruns during playback-rate
  changes`（2026-12-18，作者 MCDFSteve，**main 上、未发版**）：
  - iOS 引入 `AudioTempoStage`（SoundTouch），`push` 前 `tempo.process(frame)` →
    `push_prepared_frame`；
  - `set_playback_rate` 同步 tempo + buffer；新增 `can_accept_audio_frame` 背压；
  - 同改 `crates/erika/src/audio.rs`(+507/-49)、`playback.rs`、
    android/linux/ohos/windows。
- ⚠️ PR #306/#308 **仅 web 后端**（`media.wasm` 内编 SoundTouch），**不改 iOS**；
  PR 正文明确 `macOS/iOS/Windows/Android/OpenHarmony: untouched`，勿误判为已修。

**处理决定**：等上游发 **v0.3.10**（含 173b002 的预编译 artifact）再升级 vendored，
不自建源码构建（源码构建需 macOS + `xtask deps build --all` 编 ffmpeg/dav1d/libass…，
首编 0.5–2h，成本高且需验 ABI）。

**升级 SOP（v0.3.10 发布后执行）**：

1. 重新 vendored 上游 `erika_flutter` 0.3.10 到 `third_party/erika_flutter`
2. 重打两处本地补丁（`pubspec.yaml` 裁 linux/ohos 平台、android gradle 不打包
   `libc++_shared`；见 `erika_vendor_patch_guard_test`）
3. `third_party/erika_flutter/native_artifacts.properties`：
   `ERIKA_NATIVE_VERSION=0.3.10` + 更新各平台 SHA（尤其 `ERIKA_IOS_SHA256`）
4. 跑 `test/services/erika_vendor_patch_guard_test.dart` + 全量回归
5. 真机验证：iPhone 分别 1.25x / 1.5x / 2x 听电流声是否消失

**跟踪**：盯 https://github.com/AimesSoft/liberika/releases（现最新 v0.3.9，等 v0.3.10）。

### Phase 817：安装包瘦身（每端只装自己的引擎）

**动机**：安卓/TV APK 过大。根因是 pubspec 全局依赖 ⇒ 每个平台都打包了「别的引擎」的原生库。

**实测**：

- 旧安卓 arm64 包：`liberika_capi.so` 37MB（Erika，**安卓从不用**）、`libmdk+libfvp` ~3.3MB（TV 引擎）、`libbarhopper_v3` 4.9MB（MLKit 扫码）；其余为 MPV/ffmpeg、flutter、agora 等必需项。
- 旧 iOS ipa（未压缩解出 124MB）：`mdk.framework` 7.8MB + `fvp.framework` 220KB **完全无用**（iOS 只有 Erika），`erika_flutter.framework` 36MB 必需 → 裁 fvp ios 可省 ~8MB。

**做法**：
- `third_party/erika_flutter/pubspec.yaml` plugin.platforms 移除 **android / windows**（安卓、Windows 都不创建 Erika）→ 安卓不再打 `liberika_capi.so`（37MB/包），Windows 不再打 `erika_capi.dll`。
- `third_party/fvp/pubspec.yaml` plugin.platforms 移除 **ios**（iOS 只用 Erika）→ ipa 不再打 mdk-sdk；**android 保留**（TV 双引擎）。
- `lib/main.dart`：新增 `Platform.isIOS` 分支跳过 fvp/mdk 初始化（裁 fvp ios 后不能再 `fvp.registerWith`）。
- `android/app/build.gradle`：`androidComponents.onVariants` 按 flavor 排除 jniLibs——phone 排除 `libfvp.so`/`libmdk.so`；tv 排除 `libbarhopper_v3.so`（TV「加入房间」弹窗被 `ExcludeFocus` 屏蔽 D-pad，点不到扫码，安全）。
- `release.yml`：artifact 由一个大 `android-apk`（227MB）拆成 `android-phone` / `android-tv`；产物矩阵校验新增「瘦身断言」（phone 不得含 erika/fvp/mdk，tv 不得含 erika/barhopper），瘦身失效直接 CI 红。

**守卫**：`test/services/erika_vendor_patch_guard_test.dart` 增加 android/windows 裁剪断言 + fvp ios 裁剪断言。

**未做（留待验证 Windows 真机后）**：Windows 仍打包 fvp/mdk（Windows 只用 MPV，但 `fvp.registerWith` 目前仍在 Windows 调用，未验证运行时前不动）；如需再瘦，gate 后可移除 fvp windows 平台。

**验证**：出测试包，安卓手机 + TV 真机确认启动/播放/房间/扫码正常。

**817b 白屏事故与止血（重要）**：首版瘦身把手机包的 `libfvp.so`/`libmdk.so` 也删了，
安卓手机**启动白屏**——`lib/main.dart` 顶层（**不在 try 内**）会调
`fvp.registerWith` + `mdk.setLogHandler`，库被删后抛 `UnsatisfiedLinkError`
→ `main()` 中断 → `runApp` 未执行。`FvpPlugin` 静态块的 `catch
(UnsatisfiedLinkError)` 只能保护 C 侧 loadLibrary，护不住 Dart 直接调原生 API。
止血（方案 B）：CI 瘦身步**手机包不再删 fvp/mdk**（保留 erika 37MB 瘦身，安全），
仅 TV 包删扫码库。手机包体积 +约 3MB。
后续（方案 A，待评估）：`main.dart` 用 `kPhoneEdition` 门控手机跳过
`fvp.registerWith`/`mdk.setLogHandler`（仅留 `MediaKit.ensureInitialized`），
再恢复手机删 fvp/mdk。
