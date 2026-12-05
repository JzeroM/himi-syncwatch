import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// TV 遥控器方向键意图：焦点移动 + 滚动贯通。
///
/// 默认框架行为中方向键只做焦点移动（[DirectionalFocusAction]），而
/// `ListView.builder` 等懒构建列表视口外没有焦点节点，焦点走到边缘后
/// 方向键失效、无法继续翻屏。本意图在焦点移动失败时滚动最近的同轴
/// [Scrollable]（视口 60%），再重试焦点移动，直到焦点落位或到达边界。
class TvDirectionalIntent extends Intent {
  const TvDirectionalIntent(this.direction);

  final TraversalDirection direction;
}

/// 作用域落焦意图：焦点停在 [FocusScopeNode]（冷启动无焦点 / Dialog 刚
/// 打开未落焦）时按 OK（Enter/Select）把焦点落进该作用域第一个可聚焦项。
///
/// 仅在焦点为作用域节点时启用；焦点在普通控件上时返回禁用，事件继续
/// 沿默认链处理（按钮激活等行为不受影响）。
class TvScopeEnterIntent extends Intent {
  const TvScopeEnterIntent();
}

class TvDirectionalAction extends ContextAction<TvDirectionalIntent> {
  TvDirectionalAction();

  /// 单次滚动步长：视口的 60%。
  static const double _stepFactor = 0.6;

  /// 至多「滚→移」循环次数（跨多屏未构建区域时连续滚几段）。
  static const int _maxAttempts = 4;

  static bool _isTextInput(BuildContext context) =>
      context.findAncestorWidgetOfExactType<EditableText>() != null;

  @override
  bool isEnabled(TvDirectionalIntent intent, [BuildContext? context]) {
    if (context == null) return false;
    // 文本编辑中：方向键让位给光标/选择移动（DefaultTextEditingShortcuts）
    if (_isTextInput(context)) return false;
    return true;
  }

  @override
  Object? invoke(TvDirectionalIntent intent, [BuildContext? context]) {
    final node = FocusManager.instance.primaryFocus;
    if (node == null) return null;

    // 冷启动/路由切换后焦点停在页面 scope（focusedChild=null）：数据未
    // 加载时 scope 内无候选，原生 focusInDirection 返回 true（仍聚自身）
    // → 按键石沉大海、屏幕上不出现焦点。与 OK 键一致，方向键在 scope 态
    // 先落壳层 topmost（顶栏）。Dialog 等无祖先 route scope → 候选为空，
    // 回退原生 findFirst（Dialog 内第一项）。
    if (node is FocusScopeNode) {
      // 顶层弹窗/面板 scope：先落其自身第一个可聚焦项。绝不能走
      // _findShellTopmost——弹窗压在分支路由上时祖先链含 shell route，
      // 焦点会被抢到壳层顶栏，表现为「弹窗焦点进不去」。
      if (_isTopModalScope(node)) {
        _landFirst(node);
        return null;
      }
      final shell = TvScopeEnterAction._findShellTopmost(node);
      if (shell != null) {
        shell.requestFocus();
        return null;
      }
    }

    // 焦点在顶层弹窗内部：方向键不跨出弹窗（防止焦点逃到壳层顶栏/
    // 背后页面），滚动也仅限弹窗自身的滚动容器。
    final inTopModal = _insideTopModal(node);

    final moved = node.focusInDirection(intent.direction);
    if (moved) {
      _rejectEmptyScopeLanding(node);
      // 700（补充 D#9）：焦点落位后**边缘预滚**——新焦点贴近视口边缘时提前
      // 平滑滚动留出余量（减少遥控器连续按键的跳动感）。只在焦点确实移动后
      // 触发，不影响既有「移动失败→滚动重试」链路。
      _preScrollHeadroom(node.context, intent.direction);
      return null;
    }

    // 跨祖先 scope 兜底：Flutter inDirection 只在 nearestScope 内找候选，
    // 而 GoRouter 嵌套 Navigator 的页面 ModalScope 不含壳层顶栏——内容区
    // 到达 scope 边界（首/末项）时上/下键找不到顶栏 → 失败 → 落到滚动
    // 边界吞键，焦点再也回不到顶栏。仅纵向（问题场景），横向保持原滚动。
    if (!inTopModal &&
        (intent.direction == TraversalDirection.up ||
            intent.direction == TraversalDirection.down)) {
      final cross = _findCrossScope(node, intent.direction);
      if (cross != null) {
        cross.requestFocus();
        _rejectEmptyScopeLanding(node);
        return null;
      }
    }

    for (var attempt = 0; attempt < _maxAttempts; attempt++) {
      if (node.focusInDirection(intent.direction)) {
        _rejectEmptyScopeLanding(node);
        return null;
      }
      if (node.context == null) return null;
      final scrollable = _matchingScrollable(node.context, intent.direction);
      if (scrollable == null) return null;
      // 弹窗打开时只允许滚动弹窗自身的列表，不滚动其后面的页面
      if (inTopModal && !_sameModalRoute(node.context, scrollable.context)) {
        return null;
      }
      final pos = scrollable.position;
      final delta = _stepFor(intent.direction, pos.viewportDimension);
      final target =
          (pos.pixels + delta).clamp(pos.minScrollExtent, pos.maxScrollExtent);
      if (target == pos.pixels) return null; // 已到边界：吞键
      pos.jumpTo(target);
    }
    return null;
  }

  /// scope 是「压在页面之上的顶层弹窗/面板」（Dialog/BottomSheet 等
  /// ModalRoute：isCurrent 且非栈底）。分支路由自身（isFirst）不算。
  static bool _isTopModalScope(FocusScopeNode scope) {
    final ctx = scope.context;
    if (ctx == null) return false;
    final route = ModalRoute.of(ctx);
    return route != null && route.isCurrent && !route.isFirst;
  }

  /// 普通焦点节点是否位于顶层弹窗内部（跨 scope/滚动兜底的开关）。
  static bool _insideTopModal(FocusNode node) {
    final ctx = node.context;
    if (ctx == null) return false;
    final route = ModalRoute.of(ctx);
    return route != null && route.isCurrent && !route.isFirst;
  }

  static bool _sameModalRoute(BuildContext? a, BuildContext? b) {
    if (a == null || b == null) return false;
    final ra = ModalRoute.of(a);
    return ra != null && identical(ra, ModalRoute.of(b));
  }

  /// 确定性落焦：取 scope 遍历序中第一个可聚焦后代并聚焦。
  /// 返回是否落焦成功（空内容弹窗返回 false）。
  static bool _landFirst(FocusScopeNode scope) {
    for (final n in scope.traversalDescendants) {
      if (n.canRequestFocus && n.context != null) {
        n.requestFocus();
        return true;
      }
    }
    return false;
  }

  /// 落点是「空 scope」时回退到原节点。空数据时页面 ModalScope 是方向
  /// 遍历的唯一候选，scope 获得焦点但无焦点子 → 屏幕上没有焦点环，用户
  /// 感知仍是按键无反应；回退保持原节点的可见焦点。
  static void _rejectEmptyScopeLanding(FocusNode from) {
    // focusInDirection/_findCrossScope 的 requestFocus 是异步应用的，
    // 先同步 flush 才能读到真实落点（MenuAnchor 同款公开 API 用法）。
    FocusManager.instance.applyFocusChangesIfNeeded();
    final landed = FocusManager.instance.primaryFocus;
    if (landed is FocusScopeNode &&
        !identical(landed, from) &&
        landed.focusedChild == null) {
      from.requestFocus();
    }
  }

  /// 沿 nearestScope 的祖先 scope 链收集候选，复刻 Flutter 方向带算法挑
  /// 最近节点（跨页面 ModalScope 与壳层之间的查找）。
  static FocusNode? _findCrossScope(
    FocusNode node,
    TraversalDirection direction,
  ) {
    final target = node.rect;
    final seen = <FocusNode>{node};
    final candidates = <FocusNode>[];
    FocusNode? scope = node.nearestScope;
    while (scope != null) {
      if (scope is FocusScopeNode) {
        for (final n in scope.traversalDescendants) {
          if (seen.add(n) && n.canRequestFocus && n.context != null) {
            candidates.add(n);
          }
        }
      }
      scope = scope.parent;
    }

    bool inDirection(FocusNode n) {
      if (n.rect == target) return false;
      switch (direction) {
        case TraversalDirection.up:
          return n.rect.center.dy <= target.top;
        case TraversalDirection.down:
          return n.rect.center.dy >= target.bottom;
        case TraversalDirection.left:
          return n.rect.center.dx <= target.left;
        case TraversalDirection.right:
          return n.rect.center.dx >= target.right;
      }
    }

    final eligible = candidates.where(inDirection).toList();
    if (eligible.isEmpty) return null;

    final vertical = direction == TraversalDirection.up ||
        direction == TraversalDirection.down;
    // 方向带：与源在垂直（up/down）或水平（left/right）投影重叠
    final band = vertical
        ? Rect.fromLTRB(
            target.left, double.negativeInfinity, target.right, double.infinity)
        : Rect.fromLTRB(double.negativeInfinity, target.top, double.infinity,
            target.bottom);
    final inBand =
        eligible.where((n) => !n.rect.intersect(band).isEmpty).toList();

    double mainDistance(FocusNode n) => vertical
        ? (n.rect.center.dy - target.center.dy).abs()
        : (n.rect.center.dx - target.center.dx).abs();
    double edgeDistance(FocusNode n) => vertical
        ? (direction == TraversalDirection.up
                ? target.top - n.rect.bottom
                : n.rect.top - target.bottom)
            .abs()
        : (direction == TraversalDirection.left
                ? target.left - n.rect.right
                : n.rect.left - target.right)
            .abs();
    int crossDistance(FocusNode a, FocusNode b) => vertical
        ? (a.rect.center.dx - target.center.dx)
            .abs()
            .compareTo((b.rect.center.dx - target.center.dx).abs())
        : (a.rect.center.dy - target.center.dy)
            .abs()
            .compareTo((b.rect.center.dy - target.center.dy).abs());

    if (inBand.isNotEmpty) {
      inBand.sort((a, b) {
        final c = mainDistance(a).compareTo(mainDistance(b));
        return c != 0 ? c : crossDistance(a, b);
      });
      return inBand.first;
    }
    eligible.sort((a, b) {
      final c = edgeDistance(a).compareTo(edgeDistance(b));
      return c != 0 ? c : crossDistance(a, b);
    });
    return eligible.first;
  }

  /// 从焦点节点向上找**轴匹配**的最近祖先滚动容器。
  ///
  /// 横滑区（horizontal）按上下键时跳过横滑、继续向上找外层竖列表；
  /// 找遍祖先仍无匹配则返回 null（交由默认焦点行为）。
  static ScrollableState? _matchingScrollable(
    BuildContext? context,
    TraversalDirection direction,
  ) {
    final wantVertical = direction == TraversalDirection.up ||
        direction == TraversalDirection.down;
    var ctx = context;
    while (ctx != null) {
      final scrollable = Scrollable.maybeOf(ctx);
      if (scrollable == null) return null;
      if ((scrollable.position.axis == Axis.vertical) == wantVertical) {
        return scrollable;
      }
      // 从该 Scrollable 继续向上（findAncestorStateOfType 不含自身）
      ctx = scrollable.context;
    }
    return null;
  }

  /// 700（补充 D#9）：焦点落位后边缘预滚——新焦点贴近视口边缘（外侧 25%）
  /// 时平滑滚动留出余量，减少遥控器连续按键的跳动感。
  ///
  /// 只在焦点确实移动后调用；用 [ScrollPosition.animateTo] 平滑而非
  /// `jumpTo`（后者瞬跳正是「跳动感」来源）。失败静默（不影响焦点）。
  static void _preScrollHeadroom(
      BuildContext? context, TraversalDirection direction) {
    if (context == null) return;
    final scrollable = _matchingScrollable(context, direction);
    if (scrollable == null) return;
    final pos = scrollable.position;
    if (!pos.hasPixels || !pos.hasContentDimensions) return;
    final focused = FocusManager.instance.primaryFocus;
    final rect = focused?.rect;
    if (rect == null || rect.isEmpty) return;
    // 焦点 rect 是全局坐标；转到滚动视口局部坐标判断是否贴边。
    final renderBox = scrollable.context.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.hasSize) return;
    final local = MatrixUtils.transformRect(
      renderBox.getTransformTo(null),
      rect,
    );
    final viewportH = pos.viewportDimension;
    // 焦点在视口纵向位置（0~viewportH）。贴上/下边缘 25% 内才预滚。
    final topGap = local.top;
    final bottomGap = viewportH - local.bottom;
    const edgeRatio = 0.25;
    double target = pos.pixels;
    if (direction == TraversalDirection.down && bottomGap < viewportH * edgeRatio) {
      target = pos.pixels + (viewportH * edgeRatio - bottomGap);
    } else if (direction == TraversalDirection.up && topGap < viewportH * edgeRatio) {
      target = pos.pixels - (viewportH * edgeRatio - topGap);
    } else {
      return; // 不贴边：不动
    }
    target = target.clamp(pos.minScrollExtent, pos.maxScrollExtent);
    if ((target - pos.pixels).abs() < 1.0) return; // 幅度太小不值得动
    pos.animateTo(target,
        duration: const Duration(milliseconds: 180), curve: Curves.easeOut);
  }

  static double _stepFor(TraversalDirection direction, double viewport) {
    final step = viewport * _stepFactor;
    switch (direction) {
      case TraversalDirection.down:
      case TraversalDirection.right:
        return step;
      case TraversalDirection.up:
      case TraversalDirection.left:
        return -step;
    }
  }
}

class TvScopeEnterAction extends ContextAction<TvScopeEnterIntent> {
  TvScopeEnterAction();

  @override
  bool isEnabled(TvScopeEnterIntent intent, [BuildContext? context]) =>
      FocusManager.instance.primaryFocus is FocusScopeNode;

  @override
  Object? invoke(TvScopeEnterIntent intent, [BuildContext? context]) {
    final scope = FocusManager.instance.primaryFocus;
    if (scope is! FocusScopeNode) return null;
    // 顶层弹窗/面板 scope：OK 直接落其第一个可聚焦项（同方向键），
    // 不得走 _findShellTopmost——否则焦点被抢到壳层顶栏，弹窗进不去。
    if (TvDirectionalAction._isTopModalScope(scope)) {
      if (!TvDirectionalAction._landFirst(scope)) {
        scope.focusInDirection(TraversalDirection.down);
        scope.focusInDirection(TraversalDirection.up);
      }
      return null;
    }
    // 壳层优先：GoRouter 嵌套 Navigator 下页面 ModalScope 不含壳层顶栏，
    // 冷启动 OK 若走原生 findFirst 只会落页面第一项——先在祖先 route scope
    // （壳层）里取 topmost 落焦。Dialog 无祖先 route scope → 候选为空，
    // 自动回退原生两段式（Dialog 内先落主按钮）。
    final shell = _findShellTopmost(scope);
    if (shell != null) {
      shell.requestFocus();
      return null;
    }
    if (scope.focusInDirection(TraversalDirection.down)) return null;
    scope.focusInDirection(TraversalDirection.up);
    return null;
  }

  /// 取严格祖先 route scope 内、topmost 的可聚焦节点（如顶栏）。
  static FocusNode? _findShellTopmost(FocusScopeNode scope) {
    final ancestorRoutes = <ModalRoute>{};
    FocusNode? p = scope.parent;
    while (p != null) {
      if (p is FocusScopeNode) {
        final r = _routeOf(p);
        if (r != null) ancestorRoutes.add(r);
      }
      p = p.parent;
    }
    if (ancestorRoutes.isEmpty) return null;

    FocusNode? parent = scope.parent;
    while (parent != null && parent is! FocusScopeNode) {
      parent = parent.parent;
    }
    if (parent is! FocusScopeNode) return null;

    final candidates = <FocusNode>[];
    for (final n in parent.traversalDescendants) {
      if (n.context == null || !n.canRequestFocus) continue;
      final r = _nearestRoute(n);
      if (r != null && ancestorRoutes.contains(r)) candidates.add(n);
    }
    if (candidates.isEmpty) return null;
    candidates.sort((a, b) {
      final c = a.rect.top.compareTo(b.rect.top);
      return c != 0 ? c : a.rect.left.compareTo(b.rect.left);
    });
    return candidates.first;
  }

  /// 节点所属的最近 ModalRoute（无则 null）。
  static ModalRoute? _nearestRoute(FocusNode n) {
    FocusNode? p = n is FocusScopeNode ? n : n.parent;
    while (p != null) {
      if (p is FocusScopeNode) {
        final r = _routeOf(p);
        if (r != null) return r;
      }
      p = p.parent;
    }
    return null;
  }

  static ModalRoute? _routeOf(FocusScopeNode s) {
    final ctx = s.context;
    return ctx == null ? null : ModalRoute.of(ctx);
  }
}

/// TV 遥控器按键挂载层：覆盖方向键映射（焦点移动+滚动贯通）与
/// 作用域落焦（OK 键）。应包在 Navigator 之上，使所有页面与 Dialog
/// 的焦点事件先经过本层；未匹配或禁用时事件继续沿默认链处理。
class TvRemoteShortcuts extends StatelessWidget {
  const TvRemoteShortcuts({super.key, required this.child});

  final Widget child;

  static final Map<ShortcutActivator, Intent> _shortcuts =
      <ShortcutActivator, Intent>{
    const SingleActivator(LogicalKeyboardKey.arrowUp):
        const TvDirectionalIntent(TraversalDirection.up),
    const SingleActivator(LogicalKeyboardKey.arrowDown):
        const TvDirectionalIntent(TraversalDirection.down),
    const SingleActivator(LogicalKeyboardKey.arrowLeft):
        const TvDirectionalIntent(TraversalDirection.left),
    const SingleActivator(LogicalKeyboardKey.arrowRight):
        const TvDirectionalIntent(TraversalDirection.right),
    const SingleActivator(LogicalKeyboardKey.enter): const TvScopeEnterIntent(),
    const SingleActivator(LogicalKeyboardKey.numpadEnter):
        const TvScopeEnterIntent(),
    const SingleActivator(LogicalKeyboardKey.select):
        const TvScopeEnterIntent(),
  };

  @override
  Widget build(BuildContext context) {
    return Actions(
      actions: <Type, Action<Intent>>{
        TvDirectionalIntent: TvDirectionalAction(),
        TvScopeEnterIntent: TvScopeEnterAction(),
      },
      child: Shortcuts(
        shortcuts: _shortcuts,
        child: child,
      ),
    );
  }
}
