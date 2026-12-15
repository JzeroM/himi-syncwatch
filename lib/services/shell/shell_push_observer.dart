import 'dart:async';

import 'package:flutter/widgets.dart';

/// 786：push 覆盖态观察者——挂到 go_router 根与各分支 Navigator 上。
///
/// 【问题】shell 的悬浮胶囊（服务器/搜索/内容/工具/房间）常驻在根部，
/// 而详情页、搜索结果页、设置子页等 push 路由是**透明背景**（背景层
/// 透出）——胶囊会从它们底下「串」出来，看起来像目标页自己的标题栏。
///
/// 【做法】数当前被非弹窗、非分支根路由覆盖的层数，暴露 [visibility]
/// （true = 有 push 页盖着）：桌面壳据此把胶囊按手机同款 `SlideHide`
/// 收起；pop 回来后自动恢复。
///
/// 【787】同时挂根与分支 Navigator（分支内 push 如设置子页也要收起）；
/// 分支栈可能在 shell build 期间推送路由——notify 一律 scheduleMicrotask
/// 延迟（对齐 [ShellNavRouteObserver] 的既有先例，防 build 期间 setState）。
/// 计数器为类级共享：多 Navigator 实例共用一个深度。
class ShellPushObserver extends NavigatorObserver {
  ShellPushObserver();

  /// 当前是否有 push 页覆盖 shell（true = 覆盖中 → 胶囊收起）。
  static final ValueNotifier<bool> visibility = ValueNotifier<bool>(false);

  /// 覆盖层深度（根 + 所有分支共享——任一 Navigator 上的 push 都算）。
  static int _depth = 0;

  /// 是否计入「覆盖层」：弹窗类不计；分支根路由（`isFirst`，= 首页/
  /// 收藏/设置等 tab 根，本就属于 shell）也不计——只有真正的 push 子页
  /// （详情/搜索/设置子页…）才把胶囊收起。
  bool _counts(Route<dynamic>? route) {
    if (route == null) return false;
    if (route is PopupRoute) return false;
    return !route.isFirst;
  }

  void _update() {
    // 787：延迟到 build 之后再 notify（分支路由可能在 shell build 中推送）。
    scheduleMicrotask(() {
      final covered = _depth > 0;
      if (visibility.value != covered) visibility.value = covered;
    });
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
    _depth = 0;
  }
}
