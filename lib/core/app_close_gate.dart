/// 713（H1）：应用关闭门闩——窗口关闭链开始时 [seal]，此后一切
/// 「异步通道调用」类操作必须短路。
///
/// 根因（真机 1000 事件 ×3）：关闭时在途异步链（secure storage 通道写、
/// RTM 通道调用）与引擎拆除（WM_DESTROY → flutter_controller_ 销毁）赛跑，
/// 应答打到已释放引擎 → flutter_windows.dll 0xc0000005（固定偏移）。
/// 门闩让「关闭开始之后」不再发起新的通道调用；已发出的由 G2 串行化闸
/// 收敛尾部。普通文件写（原子写、零通道）不受限——关闭链只允许这类。
class AppCloseGate {
  AppCloseGate._();

  static bool _sealed = false;

  /// 关闭是否已开始。true 后禁止发起任何平台通道调用。
  static bool get isSealed => _sealed;

  /// 关闭链入口（onWindowClose 第一件事）调用；幂等。
  static void seal() => _sealed = true;

  /// 测试复位。
  static void resetForTest() => _sealed = false;
}
