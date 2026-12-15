import 'package:flutter/widgets.dart';

/// 786：push 页覆盖态观察者——挂到 go_router 的 `observers` 上。
///
/// 【问题】shell 的悬浮胶囊（服务器/搜索/内容/工具/房间）常驻在根部，
/// 而详情页、搜索结果页等 push 路由是**透明背景**（背景层透出）——胶囊
/// 会从它们底下「串」出来，看起来像目标页自己的标题栏。
///
/// 【做法】数当前被非弹窗 PageRoute 覆盖的层数，暴露 [visibility]
/// （true = 有 push 页盖着）：桌面壳据此把胶囊按手机同款 `SlideHide`
/// 收起；pop 回来后自动恢复。对话框（`dialog`/`bottomSheet`/`opaque=false`
/// 的 NoBarrierPage 之外的弹层）不计入——它们本来就要浮在胶囊之上。
class ShellPushObserver extends NavigatorObserver {
  ShellPushObserver();

  /// 当前是否有 push 页覆盖 shell（true = 覆盖中 → 胶囊收起）。
  static final ValueNotifier<bool> visibility = ValueNotifier<bool>(false);

  int _depth = 0;

  /// 是否计入「覆盖层」：弹窗类不计；分支根路由（`isFirst`，= 首页/
  /// 收藏/设置等 tab 根，本就属于 shell）也不计——只有真正的 push 子页
  /// （详情/搜索/设置子页…）才把胶囊收起。
  bool _counts(Route<dynamic>? route) {
    if (route == null) return false;
    if (route is PopupRoute) return false;
    return !route.isFirst;
  }

  void _update() {
    final covered = _depth > 0;
    if (visibility.value != covered) visibility.value = covered;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_counts(route)) {
      _depth++;
      _update();
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_counts(route) && _depth > 0) {
      _depth--;
      _update();
    }
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_counts(route) && _depth > 0) {
      _depth--;
      _update();
    }
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final had = _counts(oldRoute);
    final next = _counts(newRoute);
    if (had == next) return;
    if (next && !had) {
      _depth++;
    } else if (!next && had && _depth > 0) {
      _depth--;
    }
    _update();
  }

  @visibleForTesting
  static void resetForTest() {
    visibility.value = false;
  }
}
