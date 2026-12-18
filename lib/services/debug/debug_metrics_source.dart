/// 调试指标数据源（引擎无关接口）。
///
/// 766：`DebugMetricsCollector` 此前硬绑 `MpvPlayerAdapter`，非 MPV 引擎
/// （Erika/iOS）整个调试面板不渲染。抽出本接口后 MPV 与 Erika 各自实现，
/// 面板行格式四端一致。
///
/// 【命名说明】`mpvXxx` 成员名沿用 `MpvPlayerAdapter` 的既有公共面
/// （改名会波及其它消费点），语义取引擎对应物——如 `mpvHdrOutputStatus`
/// 对 Erika 即「输出路径结论」（Metal · EDR/HDR10 等）。
library;

abstract interface class DebugMetricsSource {
  /// 按名读调试属性（键值对，读不到返回空 map/缺键，行显 '-'）。
  Future<Map<String, String>> readDebugProperties(List<String> names);

  /// 媒体是否杜比视界（Emby 声明/上层判定，引擎无关）。
  bool get isDvContent;

  /// 输出路径结论（一行文案，如 `Surface · HDR 直出` / `Metal · EDR`）。
  String get mpvHdrOutputStatus;

  /// 显示端 HDR 能力；null = 尚未查询。
  bool? get mpvDisplayHdr;

  /// Emby 元数据声明的 DV Profile（0 = 非 DV/未知）。
  int get embyDoviProfile;

  /// 实际 vo（读不到为 null，行显 '-'）。
  String? get mpvCurrentVo;

  /// 视频输出路径（纹理 / Surface 等结论文案）。
  String get mpvActualVideoOutput;

  /// 原生 surface 标识/错误（无则 null）。
  String? get mpvSurfaceId;
  String? get mpvSurfaceError;

  /// 实际 gpu-context（Metal / Vulkan / D3D11 …）。
  String? get mpvGpuContext;

  /// 弹幕统计（总数/屏蔽/采样/在屏）。
  ({int total, int blocked, int sampled, int onscreen}) get danmakuStats;
}
