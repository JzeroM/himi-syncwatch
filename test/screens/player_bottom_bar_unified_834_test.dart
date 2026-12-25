import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/services/player/native/native_player_theme.dart';

/// 834：底栏纵向节奏三端统一（含房间模式 / 锁定态底栏）。
///
/// 统一规格：底 padding 8 · 控件行 38 · 控件行↔进度行 8 · 进度行 28 ·
/// 进度行↔徽章行 4。
/// 不变式：进度条中心距底 = 8+38+8+14 = 68；
/// 徽章胶囊下缘距底 = 8+38+8+28+4 = 86。
void main() {
  final dartTheme = File(
    'lib/services/player/native/native_player_theme.dart',
  ).readAsStringSync();
  final playerScreen = File(
    'lib/screens/player/player_screen.dart',
  ).readAsStringSync();
  final badgeRow = File(
    'lib/widgets/media_badge_row.dart',
  ).readAsStringSync();
  final kotlinUi = File(
    'android/app/src/main/kotlin/com/himi/syncwatch/nativeplayer/'
    'NativePlayerUi.kt',
  ).readAsStringSync();
  final kotlinScreen = File(
    'android/app/src/main/kotlin/com/himi/syncwatch/nativeplayer/'
    'NativePlayerScreenView.kt',
  ).readAsStringSync();
  final ohosView = File(
    'plugins/himi_mpv_ohos/ohos/src/main/ets/components/native/'
    'HimiNativePlayerView.ets',
  ).readAsStringSync();

  int ohosConst(String name) {
    final m = RegExp('const $name = (\\d+);').firstMatch(ohosView);
    expect(m, isNotNull, reason: '鸿蒙缺少常量 $name');
    return int.parse(m!.group(1)!);
  }

  group('834 底栏纵向节奏三端同值', () {
    test('Dart NativePlayerTheme 为唯一真相源', () {
      expect(NativePlayerTheme.barPadBottom, 8);
      expect(NativePlayerTheme.bottomControlRowHeight, 38);
      expect(NativePlayerTheme.bottomRowGap, 8);
      expect(NativePlayerTheme.bottomProgressRowHeight, 28);
      expect(NativePlayerTheme.bottomBadgeGap, 4);
      // 不变式守卫（进度条中心 68 / 徽章下缘 86）。
      final progressCenter = NativePlayerTheme.barPadBottom +
          NativePlayerTheme.bottomControlRowHeight +
          NativePlayerTheme.bottomRowGap +
          NativePlayerTheme.bottomProgressRowHeight / 2;
      expect(progressCenter, 68);
      final badgeBottom = NativePlayerTheme.barPadBottom +
          NativePlayerTheme.bottomControlRowHeight +
          NativePlayerTheme.bottomRowGap +
          NativePlayerTheme.bottomProgressRowHeight +
          NativePlayerTheme.bottomBadgeGap;
      expect(badgeBottom, 86);
      expect(dartTheme, contains('barPadBottom = 8'));
    });

    test('安卓 NPTheme 镜像同名常量同值', () {
      expect(kotlinUi, contains('const val BAR_PAD_BOTTOM = 8'));
      expect(kotlinUi, contains('const val CONTROL_ROW_HEIGHT = 38'));
      expect(kotlinUi, contains('const val CONTROL_PROGRESS_GAP = 8'));
      expect(kotlinUi, contains('const val PROGRESS_ROW_HEIGHT = 28'));
      expect(kotlinUi, contains('const val PROGRESS_BADGE_GAP = 4'));
    });

    test('鸿蒙常量同值', () {
      expect(ohosConst('BOTTOM_BAR_PAD_BOTTOM'), 8);
      expect(ohosConst('BOTTOM_CONTROL_ROW_HEIGHT'), 38);
      expect(ohosConst('BOTTOM_ROW_GAP'), 8);
      expect(ohosConst('BOTTOM_PROGRESS_ROW_HEIGHT'), 28);
      expect(ohosConst('BOTTOM_BADGE_GAP'), 4);
    });
  });

  group('Flutter / MDK 使用统一 token', () {
    test('控制条与锁定态底栏都用 barPadBottom（含安全区）', () {
      final count = RegExp(
        r'NativePlayerTheme\.barPadBottom',
      ).allMatches(playerScreen).length;
      expect(count, greaterThanOrEqualTo(2),
          reason: '正常底栏与锁定态底栏都要用 barPadBottom');
      expect(playerScreen, contains('NativePlayerTheme.barPadTop'));
      expect(playerScreen, contains('NativePlayerTheme.barPadH'));
    });

    test('控件行固定 38、间距 8、进度行 28、徽章间距 4', () {
      expect(
          playerScreen, contains('NativePlayerTheme.bottomControlRowHeight'));
      expect(playerScreen, contains('NativePlayerTheme.bottomRowGap'));
      expect(
        playerScreen,
        contains('NativePlayerTheme.bottomProgressRowHeight'),
      );
      expect(badgeRow, contains('NativePlayerTheme.bottomBadgeGap'));
    });
  });

  group('安卓本地控制层使用统一 token', () {
    test('底栏 padding / 控件行 / 间距 / 进度行 / 徽章间距', () {
      expect(kotlinScreen, contains('dp(NPTheme.BAR_PAD_BOTTOM)'));
      expect(kotlinScreen, contains('dp(NPTheme.CONTROL_ROW_HEIGHT)'));
      expect(kotlinScreen, contains('dp(NPTheme.CONTROL_PROGRESS_GAP)'));
      expect(kotlinScreen, contains('dp(NPTheme.PROGRESS_ROW_HEIGHT)'));
      expect(kotlinScreen, contains('NPTheme.PROGRESS_BADGE_GAP'));
      // 徽章行必须用 LinearLayout.LayoutParams 才能保留 bottomMargin。
      expect(
        kotlinScreen,
        matches(RegExp(
          r'LinearLayout\.LayoutParams\(LayoutParams\.MATCH_PARENT, '
          r'LayoutParams\.WRAP_CONTENT\)\s*\.also \{ it\.bottomMargin = '
          r'dp\(NPTheme\.PROGRESS_BADGE_GAP\) \}',
        )),
      );
    });

    test('控件行 38 与传输按钮 44 容器：clipChildren=false 防裁字形', () {
      expect(kotlinScreen, contains('clipChildren = false'));
      expect(kotlinScreen, contains('TRANSPORT_PLAY + 8'),
          reason: '传输按钮容器（字形+8 余量）仍须保留，只收控件行高度');
    });
  });

  group('鸿蒙本地控制层使用统一 token', () {
    test('底栏壳 / 锁定态底栏 / 控件行 / 进度行 / 间距', () {
      expect(ohosView, contains('bottom: BOTTOM_BAR_PAD_BOTTOM +'));
      expect(ohosView, contains('bottom: BOTTOM_BAR_PAD_BOTTOM })'),
          reason: 'LockOnlyBar 同样收到底 8');
      expect(ohosView, contains('.height(BOTTOM_CONTROL_ROW_HEIGHT)'));
      expect(ohosView, contains('.height(BOTTOM_PROGRESS_ROW_HEIGHT)'));
      expect(ohosView, contains('.margin({ top: BOTTOM_ROW_GAP })'));
      expect(ohosView, contains('.margin({ bottom: BOTTOM_BADGE_GAP })'));
      // 传输字形 36 + 上下各 1 = 38（正好落进控件行）。
      expect(ohosView,
          contains('.padding({ left: 4, right: 4, top: 1, bottom: 1 })'));
    });
  });

  group('房间模式同样适配（共享同一底栏路径）', () {
    test('Flutter 房间模式只隐藏徽章/Logo，底栏纵向 token 不变', () {
      expect(playerScreen,
          contains('widget.roomCode == null && _mediaBadges.isNotEmpty'));
      expect(playerScreen, contains('PlayerScreen.showLogoInControls('));
      // 底栏 padding/行高是共享 Column，无 room 分支覆盖。
      expect(
          playerScreen, contains('NativePlayerTheme.bottomControlRowHeight'));
    });

    test('安卓房间模式徽章行 GONE，底栏/进度行 token 共享', () {
      expect(
        kotlinScreen,
        contains(
            'if (lastState.isRoom || badges.isEmpty() || lastState.locked)'),
      );
      expect(kotlinScreen, contains('mediaBadgeRow.visibility = View.GONE'));
      expect(kotlinScreen, contains('dp(NPTheme.PROGRESS_ROW_HEIGHT)'));
    });

    test('鸿蒙房间模式徽章行 Visibility.None，底栏/进度行 token 共享', () {
      expect(
        ohosView,
        contains(
            '.visibility(this.state().isRoom ? Visibility.None : Visibility.Visible)'),
      );
      expect(ohosView, contains('.height(BOTTOM_PROGRESS_ROW_HEIGHT)'));
    });
  });
}
