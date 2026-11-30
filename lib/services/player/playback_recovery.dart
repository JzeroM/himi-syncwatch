/// 699：假 EOF（流中断）恢复策略——「视频卡住不动，重新播放才可以」根治。
///
/// 【问题】网络流（尤其转码流）会**中途报 EOF**：服务器掐线 / 转码停止 /
/// HTTP 连接断，mpv `eof-reached` + `keep-open` → 定格最后一帧。旧实现
/// 「时长未知一律忽略」防住了误切集，但**没有任何恢复动作**——画面永久
/// 定格，按播放无效，只能重新播放重新加载流（真机日志 16:37:44 现场）。
///
/// 【策略】EOF 到达时分流三态：
/// - **真播完**（时长已知且位置贴近尾部）→ 自动下一集/完播提示；
/// - **假 EOF**（位置远离尾部 或 时长未知）→ 自动重载恢复；
/// - **恢复预算耗尽**（重载后位置推进不足又连续 EOF）→ 时长已知时判
///   「播放中断」（**不误切集**），时长未知时按播完处理（无法区分）。
///
/// 【快败链】恢复后播放推进 ≥ [minHealthyProgressMs] 即视为恢复健康、
/// 重置预算（中场掉线永不累积）；重载后很快又 EOF 视为快败，累计超限
/// 即放弃。`noteProgress` 由播放位置 tick 驱动，覆盖「用户手动回拖后
/// 播了一段又在同一位置断」这类场景。
library;

/// 对一次 EOF 的处置动作。
enum EofAction {
  /// 真播完：走自动下一集/完播提示。
  finish,

  /// 假 EOF：自动重载恢复。
  recover,

  /// 恢复失败但**确知没播完**（时长已知）：提示中断，不误切集。
  interrupt,
}

/// EOF 恢复策略（纯逻辑，无平台依赖，可单测）。
class EofRecoveryPolicy {
  EofRecoveryPolicy();

  /// 位置距结尾该值以内视为「真播完」（10s：容 seek/容器时长误差）。
  static const int realEndToleranceMs = 10000;

  /// 恢复后播放推进超过该值即视为恢复健康（30s：短于一集片头/广告，
  /// 长于任何重载后的瞬时假推进）。
  static const int minHealthyProgressMs = 30000;

  /// 快败链内最多自动恢复次数（`_quickFails < 2` 时允许恢复）。
  static const int maxQuickFails = 2;

  /// 快败计数（重载后位置推进不足又 EOF 即累计）。
  int _quickFails = 0;

  /// 最近一次 EOF 位置（健康推进判定基准；-1 = 无链）。
  int _anchorPosMs = -1;

  /// 本次 EOF 怎么处理。[positionMs] 用**真实引擎**位置（Qt 接管时
  /// `_player.position` 恒 0，会把「贴近尾部」判定带偏）。
  EofAction onEof({required int positionMs, required int durationMs}) {
    // 真播完：时长已知且位置贴近尾部。
    if (durationMs > 0 && positionMs >= durationMs - realEndToleranceMs) {
      return EofAction.finish;
    }
    // 快败链：距上次 EOF 位置推进不足 → 累计；推进足够 → 新链。
    if (_anchorPosMs >= 0 &&
        positionMs - _anchorPosMs < minHealthyProgressMs) {
      _quickFails++;
    } else {
      _quickFails = 0;
    }
    _anchorPosMs = positionMs;
    if (_quickFails < maxQuickFails) return EofAction.recover;
    // 恢复预算耗尽：
    // - 时长已知 → 确知没播完，判「中断」（绝不误切集）；
    // - 时长未知 → 真播完与硬断无法区分，按播完处理（对齐自动下一集）。
    return durationMs > 0 ? EofAction.interrupt : EofAction.finish;
  }

  /// 播放位置推进（播放 tick 调用）：推进超过 [minHealthyProgressMs]
  /// 即视为恢复健康，重置快败链。
  void noteProgress(int positionMs) {
    if (_anchorPosMs < 0) return;
    if (positionMs - _anchorPosMs >= minHealthyProgressMs) {
      _quickFails = 0;
      _anchorPosMs = -1;
    }
  }

  /// 换集/换媒/手动重播：清空快败链。
  void reset() {
    _quickFails = 0;
    _anchorPosMs = -1;
  }
}
