import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/services/player/dv_fel/dv_fel_manager.dart';

/// 699：杜比视界 P7 FEL 增强层合成——守卫/状态/字段名/构建钉子测试。
///
/// 【机制】mpv 0.42 `dovi_split` 把 P7 NALU 交织流拆出虚拟 EL dependent
/// 轨（`track-list/N/dependent`），gpu-next 合成；开关 = `track-list/N/
/// selected` 选中/取消该轨。**默认关**（逐帧合成占 GPU）。
void main() {
  group('① EL 轨定位（dependent 的 video 轨）', () {
    test('找到 dependent 轨', () {
      final idx = DvFelGuard.findElTrackIndex(const [
        DvFelTrack(index: 0, dependent: false, selected: true),
        DvFelTrack(index: 1, dependent: true, selected: true),
      ]);
      expect(idx, 1);
    });

    test('无 dependent 轨（旧内核/非交织 P7）→ null', () {
      final idx = DvFelGuard.findElTrackIndex(const [
        DvFelTrack(index: 0, dependent: false, selected: true),
      ]);
      expect(idx, isNull);
    });

    test('双轨 P7 启发：profile7 非当前轨即 EL（分组放弃场景）', () {
      final idx = DvFelGuard.findElTrackIndex(const [
        DvFelTrack(index: 0, dependent: false, selected: true, dolbyVisionProfile: 7, isCurrent: true),
        DvFelTrack(index: 1, dependent: false, selected: false, dolbyVisionProfile: 7),
      ]);
      expect(idx, 1);
    });

    test('EL 被 mpv 自动选中（selected=true）仍识别（三端「未合成」真因）', () {
      // 【真因】mpv 把 EL 与 BL 连带自动选中——旧 !selected 判据把真 EL
      // 排除。判 BL 用 isCurrent，不用 selected。
      final idx = DvFelGuard.findElTrackIndex(const [
        DvFelTrack(index: 0, dependent: false, selected: true, dolbyVisionProfile: 7, isCurrent: true),
        DvFelTrack(index: 1, dependent: false, selected: true, dolbyVisionProfile: 7),
      ]);
      expect(idx, 1);
    });

    test('封面/图片轨排除（image/albumart 干扰 BL/EL 判定）', () {
      final idx = DvFelGuard.findElTrackIndex(const [
        DvFelTrack(index: 0, dependent: false, selected: true, dolbyVisionProfile: 7, isCurrent: true),
        DvFelTrack(index: 1, dependent: false, selected: false, dolbyVisionProfile: 7, image: true),
        DvFelTrack(index: 2, dependent: false, selected: false, albumart: true),
      ]);
      expect(idx, isNull, reason: 'image/albumart 轨不是 EL');
    });

    test('title 启发：profile 读不到时 Enhancement/EL 标题即 EL', () {
      final idx = DvFelGuard.findElTrackIndex(const [
        DvFelTrack(index: 0, dependent: false, selected: true),
        DvFelTrack(
            index: 1,
            dependent: false,
            selected: false,
            title: 'Dolby Vision enhancement layer'),
      ]);
      expect(idx, 1, reason: 'dovi_split 虚拟轨固定标题命中');
      final idx2 = DvFelGuard.findElTrackIndex(const [
        DvFelTrack(index: 0, dependent: false, selected: true),
        DvFelTrack(index: 1, dependent: false, selected: false, title: 'EL'),
      ]);
      expect(idx2, 1);
    });

    test('title 启发要求非当前轨（BL 不能被误判）', () {
      final idx = DvFelGuard.findElTrackIndex(const [
        DvFelTrack(
            index: 0,
            dependent: false,
            selected: true,
            title: 'EL 版本',
            isCurrent: true),
      ]);
      expect(idx, isNull);
    });

    test('dependent 判据优先于双轨启发', () {
      final idx = DvFelGuard.findElTrackIndex(const [
        DvFelTrack(index: 0, dependent: false, selected: true, dolbyVisionProfile: 7),
        DvFelTrack(index: 1, dependent: true, selected: true, dolbyVisionProfile: 7),
        DvFelTrack(index: 2, dependent: false, selected: false, dolbyVisionProfile: 7),
      ]);
      expect(idx, 1);
    });

    test('扫描上限防御（maxScanTracks）', () {
      expect(DvFelGuard.maxScanTracks, 32);
    });
  });

  group('①B 三源 P7 判定（699 修「资源是 P7 却显示非 P7」）', () {
    test('mpv 实测权威：读到 7 → P7；读到 5/8 → 非 P7（Emby 声明也不信）', () {
      final a = DvFelGuard.judgeP7(
          mpvProfileStr: '7', embyProfile: 0, elTrackPresent: false);
      expect(a.isP7, isTrue);
      expect(a.source, DvFelP7Source.mpv);
      final b = DvFelGuard.judgeP7(
          mpvProfileStr: '5', embyProfile: 7, elTrackPresent: false);
      expect(b.isP7, isFalse, reason: 'mpv 实测 5 是 P5，Emby 声明 7 不采信');
    });

    test('EL 轨实测兜底：mpv 读不到 + 有 dependent 轨 → P7（检出增强层）', () {
      final r = DvFelGuard.judgeP7(
          mpvProfileStr: null, embyProfile: 0, elTrackPresent: true);
      expect(r.isP7, isTrue);
      expect(r.source, DvFelP7Source.elTrack);
    });

    test('Emby 元数据兜底：mpv 读不到 + 无 EL 轨 + Emby 声明 7 → P7', () {
      final r = DvFelGuard.judgeP7(
          mpvProfileStr: '', embyProfile: 7, elTrackPresent: false);
      expect(r.isP7, isTrue);
      expect(r.source, DvFelP7Source.emby);
    });

    test('轨级 profile 兜底：current-tracks 读不到但轨上有 7 → P7', () {
      final r = DvFelGuard.judgeP7(
        mpvProfileStr: '',
        embyProfile: 0,
        elTrackPresent: false,
        anyTrackProfile7: true,
      );
      expect(r.isP7, isTrue);
      expect(r.source, DvFelP7Source.mpv);
    });

    test('三源皆无 → 非 P7', () {
      final r = DvFelGuard.judgeP7(
          mpvProfileStr: '0', embyProfile: 0, elTrackPresent: false);
      expect(r.isP7, isFalse);
    });

    test('布尔属性串兼容（yes/true/1——MpvLib 各端格式差异免疫）', () {
      expect(DvFelGuard.parseFlag('yes'), isTrue);
      expect(DvFelGuard.parseFlag('true'), isTrue);
      expect(DvFelGuard.parseFlag('1'), isTrue);
      expect(DvFelGuard.parseFlag('no'), isFalse);
      expect(DvFelGuard.parseFlag(null), isFalse);
    });

    test('来源标注：非 P7 不标注；兜底命中带后缀', () {
      expect(DvFelGuard.statusLabel(DvFelState.notP7), '— 非 P7');
      expect(DvFelGuard.statusLabel(DvFelState.on), '✓ 已合成（P7 FEL）');
      expect(DvFelGuard.statusLabel(DvFelState.on, DvFelP7Source.emby),
          '✓ 已合成（P7 FEL）· Emby 元数据');
      expect(DvFelGuard.statusLabel(DvFelState.on, DvFelP7Source.elTrack),
          '✓ 已合成（P7 FEL）· 检出增强层');
      // Emby 声明 P7 但流里无增强层（转码剥掉/旧内核）
      expect(
          DvFelGuard.statusLabel(
              DvFelState.engineUnsupported, DvFelP7Source.emby),
          '⚠ 未检测到增强层轨（合成默认开，开关未生效）· Emby 元数据');
    });
  });

  group('② 生效状态判定', () {
    test('P7 + 开 + gpu-next + 有 EL + EL 在解码 → ✓ 已合成', () {
      // 【700】「已合成」= EL 解码器真跑起来（track-list/N/decoder 非空）
      // ——合成态取证，不再盲信。
      expect(
        DvFelGuard.resolve(
            enabled: true,
            isP7: true,
            gpuNext: true,
            elTrackIndex: 1,
            elDecoding: true),
        DvFelState.on,
      );
    });

    test('开 + 有 EL 但 EL 未解码 → ⚠ EL 未在解码（合成未生效）', () {
      // 【700 诊断去盲区】开关开、EL 轨也在，但解码器没跑（创建失败/
      // 晚就绪/被降级）——报 elIdle 而非假「已合成」；补扫继续等它起来。
      expect(
        DvFelGuard.resolve(
            enabled: true, isP7: true, gpuNext: true, elTrackIndex: 1),
        DvFelState.elIdle,
      );
      expect(DvFelState.elIdle.label, contains('EL 未在解码'));
    });

    test('EL 轨 decoder 字段 = 真合成证据（非空才信）', () {
      const t = DvFelTrack(
          index: 1, dependent: true, selected: true, decoder: 'hevc');
      expect(t.decoder, isNotEmpty);
      expect(const DvFelTrack(index: 0, dependent: false, selected: true)
          .decoder, isEmpty);
    });

    test('开关关 → ✗ 开关关（默认态）', () {
      expect(
        DvFelGuard.resolve(
            enabled: false, isP7: true, gpuNext: true, elTrackIndex: 1),
        DvFelState.off,
      );
    });

    test('vo 非 gpu-next → ✗ 未合成（texture 档场景）', () {
      expect(
        DvFelGuard.resolve(
            enabled: true, isP7: true, gpuNext: false, elTrackIndex: 1),
        DvFelState.voUnsupported,
      );
    });

    test('引擎不支持（无 EL 轨，mpv<0.42）→ ✗ 引擎不支持', () {
      expect(
        DvFelGuard.resolve(
            enabled: true, isP7: true, gpuNext: true, elTrackIndex: null),
        DvFelState.engineUnsupported,
      );
    });

    test('非 P7 → — 非 P7（开关不下发）', () {
      expect(
        DvFelGuard.resolve(
            enabled: true, isP7: false, gpuNext: true, elTrackIndex: null),
        DvFelState.notP7,
      );
    });
  });

  group('③ 设置（dvFel 默认关）', () {
    test('默认关 + 序列化往返 + 旧存档回退关', () {
      const s = AppSettings();
      expect(s.dvFel, isFalse, reason: '默认关（逐帧合成占 GPU）');
      final back = AppSettings.fromJson(const AppSettings(dvFel: true).toJson());
      expect(back.dvFel, isTrue);
      final legacy = AppSettings.fromJson(const <String, Object?>{});
      expect(legacy.dvFel, isFalse);
    });

    test('copyWith', () {
      const s = AppSettings();
      expect(s.copyWith(dvFel: true).dvFel, isTrue);
    });
  });

  group('④ mpv 字段名固化（697 教训：不凭印象，防改名回归）', () {
    test('实现使用的字段与 mpv 0.42 真实字段一致', () {
      // 出处（mpv v0.42.0 源码/文档）：
      // - track-list/N/{type,dependent,selected} → player/command.c
      //   track_list 项字段（SUB_PROP_*）
      // - current-tracks/video/dolby-vision-profile → DOCS/man/input.rst
      // - current-vo → 标准属性
      // - --show-dependent-tracks → DOCS/man/options.rst
      final screen =
          File('lib/screens/player/player_screen.dart').readAsStringSync();
      for (final field in const [
        'track-list/\$n/type',
        'track-list/\$n/dependent',
        'track-list/\$n/selected',
        'track-list/\$elIndex/selected',
        'current-tracks/video/dolby-vision-profile',
        'current-vo',
      ]) {
        expect(screen, contains(field), reason: '缺少字段 $field');
      }
      // 播放页应用入口存在
      expect(screen, contains('_applyDvFel()'));
    });
  });

  group('⑤ 构建钉子固化（P7 FEL 依赖 mpv 0.42 / libplacebo ≥7.387）', () {
    test('versions.env 钉 mpv 0.42 线 + libplacebo 7.387', () {
      final env = File('scripts/mpv/versions.env').readAsStringSync();
      // mpv v0.42.0 tag commit（P7 FEL 首个正式版）
      expect(env, contains('b985c3634ef056b185e3f13c7ac597b3611f5774'));
      // 鸿蒙 feat-ohos-fel（0.42-dev + ohos 适配）
      expect(env, contains('OHOS_MPV_BRANCH=feat-ohos-fel'));
      // libplacebo v7.387.0^{}（mpv 0.42 要求 ≥7.387）
      expect(env, contains('275f7dea27924cdd34ab2e6c20e448b6bc4fab65'));
    });

    test('鸿蒙补丁改用 patch -F3 容错（7.387 hunk 偏移，git apply 会挂）', () {
      final sh = File('scripts/mpv/build_ohos.sh').readAsStringSync();
      expect(sh, contains('patch -d "libmpv/\$dep" -p1 --dry-run -F3'));
      expect(sh, isNot(contains('./patch.sh')));
    });

    test('Windows 换钉 libplacebo GIT_TAG（mpv 0.42 要求）', () {
      final sh = File('scripts/mpv/build_windows.sh').readAsStringSync();
      expect(sh, contains('retag('));
      expect(sh, contains('libplacebo.cmake'));
    });

    test('tick 短路/补扫终止 = resolved（活干完），不是 P7 判定命中', () {
      // 【回归（12:59 日志）】以「P7 判定命中」为终止 → emby 兜底早于
      // mpv 轨就绪命中 → 补扫掐死在 tracks=0 窗口 → EL 永远找不到。
      final screen =
          File('lib/screens/player/player_screen.dart').readAsStringSync();
      expect(
          screen,
          contains(
              '_dvFelResolved && _dvFelAppliedSwitch == settings.dvFel'));
      expect(screen, contains('if (_dvFelResolved) return;'));
      expect(screen, isNot(contains('_dvFelP7Determined')));
    });

    test('合成态取证钉住：decoder 读取 + resolved 等 EL 真解码 + 省双流标注', () {
      final screen =
          File('lib/screens/player/player_screen.dart').readAsStringSync();
      // 扫描读 track-list/N/decoder（真合成证据）
      expect(screen, contains("track-list/\$n/decoder"));
      expect(screen, contains('elDecoding: elDecoding'));
      // 开关开：EL 解码器真跑起来才算活干完（elIdle 继续补扫）
      expect(screen, contains('_dvFelResolved = !settings.dvFel || elDecoding'));
      // 诊断行每轨带 dec=
      expect(screen, contains('dec='));
    });

    test('鸿蒙 EL 撤下等上游（700 拍板）：短路不下发 + 专属文案', () {
      // 【700 拍板】鸿蒙只播基础层等上游：EL 轨/解码器不建、不下发
      // vf/selected/dovi-el-split（内核默认不编 dovi_split）。
      final screen =
          File('lib/screens/player/player_screen.dart').readAsStringSync();
      expect(screen, contains('鸿蒙 EL 等上游（现播基础层）'));
      expect(screen, isNot(contains("'dovi-el-split', settings.dvFel")));
      // 短路分支不再走到双管下发（ohos 判定在前）
      final iOhos = screen.indexOf('} else if (MpvSessionPlatform.isOhos) {');
      final iDual = screen.indexOf("'vf', DvFelGuard.enhancementVf(settings.dvFel)");
      expect(iOhos, greaterThan(0));
      expect(iOhos, lessThan(iDual));
    });

    test('内核开关：EL 补丁默认不打（OHOS_ENABLE_DV_EL=1 才打）', () {
      final sh = File('scripts/mpv/build_ohos.sh').readAsStringSync();
      expect(sh, contains('OHOS_ENABLE_DV_EL'));
      expect(sh, contains('OHOS_ENABLE_DV_EL:-0'));
      // 默认分支清理半应用残留（开过又关不留毒）
      expect(sh, contains('跳过 DV P7 EL 链路'));
    });

    test('开关双管齐下：vf enhancement-layer + EL 轨 selected 成对下发', () {
      // 一个管「混不混」（vf=format=enhancement-layer），一个管
      // 「干不干活」（track-list/N/selected）。
      expect(DvFelGuard.enhancementVf(true), 'format=enhancement-layer=yes');
      expect(DvFelGuard.enhancementVf(false), 'format=enhancement-layer=no');
      final screen =
          File('lib/screens/player/player_screen.dart').readAsStringSync();
      expect(screen, contains("'vf', DvFelGuard.enhancementVf(settings.dvFel)"));
      expect(screen, contains("DvFelGuard.enhancementVf(settings.dvFel));"));
    });

    test('FEL 行无条件渲染（不再 profile==7 才显示）+ dvContent 补设', () {
      final collector =
          File('lib/services/debug/debug_metrics_collector.dart')
              .readAsStringSync();
      expect(collector, contains("'P7 FEL'"));
      expect(collector, isNot(contains('if (profile == 7)')));
      final screen =
          File('lib/screens/player/player_screen.dart').readAsStringSync();
      expect(
          screen,
          contains('p0.dvContent = _embyVideoStream?.isDolbyVision == true'));
    });

    test('Emby 兜底现算（免疫赋值时机断链）+ _refreshHdrContent 补设', () {
      final screen =
          File('lib/screens/player/player_screen.dart').readAsStringSync();
      // 现算：_applyDvFel 直接从 _embyVideoStream 取，不读适配器缓存
      expect(screen, contains('_embyDoviProfileFrom(_embyVideoStream)'));
      // 补设：详情数据到达后刷新
      expect(
          screen,
          contains(
              'p0.embyDoviProfile = _embyDoviProfileFrom(_embyVideoStream)'));
    });

    test('show-dependent-tracks 显形：扫描前下发 + 四端创建期 options', () {
      final screen =
          File('lib/screens/player/player_screen.dart').readAsStringSync();
      expect(screen, contains("_setMpvProperty('show-dependent-tracks', 'yes')"));
      const files = [
        'native/windows_qt_player/src/mpv_window.cpp',
        'plugins/himi_mpv_android/lib/himi_mpv_android.dart',
        'plugins/himi_mpv_windows/lib/himi_mpv_windows.dart',
        'plugins/himi_mpv_ohos/ohos/src/main/ets/components/plugin/HimiMpvOhosPlugin.ets',
      ];
      for (final f in files) {
        expect(File(f).readAsStringSync(), contains('show-dependent-tracks'),
            reason: f);
      }
    });

    test('dovi_split BSF 断言（P7 增强层拆出的硬依赖）', () {
      final sh = File('scripts/mpv/build_android.sh').readAsStringSync();
      expect(sh, contains("'dovi_split'"));
    });

    test('状态行必须过 buildNativePlayerState 拷贝（586 坑防复发）', () {
      // 【真机回归】值随 extras 下发但序列化读 state 顶层——builder 漏
      // 拷贝则面板恒显默认值（「— 非 P7」卡死案）。
      final adapter =
          File('lib/services/player/mpv_player_adapter.dart').readAsStringSync();
      for (final field in const [
        'anime4kStatus: _nativeUiExtras.anime4kStatus',
        'sdrToHdrStatus: _nativeUiExtras.sdrToHdrStatus',
        'dynamicBrightnessStatus: _nativeUiExtras.dynamicBrightnessStatus',
        'dvFelStatus: _nativeUiExtras.dvFelStatus',
      ]) {
        expect(adapter, contains(field), reason: 'builder 漏拷贝 $field');
      }
    });

    test('UaImage 保比解码（desiredSize 强拉变形修复）+ logo 居中', () {
      final ua = File(
              'plugins/himi_mpv_ohos/ohos/src/main/ets/components/native/UaImage.ets')
          .readAsStringSync();
      expect(ua, contains('getImageInfo()'));
      expect(ua, contains('Math.min(dw / iw, dh / ih)'));
      // ImageInfo = { size: Size }（SDK d.ts 实证；直接 .width/.height 编译错）
      expect(ua, contains('info.size.width'));
      // ArkTS Image 无 alignment——对齐走 Stack alignContent + 内容自适应
      expect(ua, contains('alignContent: this.imageAlign'));
      expect(ua, contains('constraintSize'));
      final view = File(
              'plugins/himi_mpv_ohos/ohos/src/main/ets/components/native/HimiNativePlayerView.ets')
          .readAsStringSync();
      // 836：logo 居中（对齐 MDK EmbyImage 默认 center）：fill=false 自适应
      expect(view, contains('imageAlign: Alignment.Center'));
      expect(view, contains('fill: false'));
    });

    test('P7 判定重放（属性/轨晚到补判）+ 换媒清零', () {
      final screen =
          File('lib/screens/player/player_screen.dart').readAsStringSync();
      expect(screen, contains('_armDvFelRetry()'));
      expect(screen, contains('_dvFelRetryCount >= 15'));
      // 换媒重启重放
      expect(screen, contains('_dvFelRetryCount = 0;'));
    });

    test('鸿蒙 FFmpeg dovi_split BSF 移植补丁接入（n8.0 缺 BSF 根因）', () {
      // 【699 真因】鸿蒙 FFmpeg（feat-ohos-n8.0）无 dovi_split BSF →
      // 单轨交织 P7 的虚拟 EL 轨永不创建。补丁 = n9.0.2 单文件移植
      // （bsf/dovi_split.c + extern + Makefile OBJS 两行注册）。
      final patch =
          File('scripts/mpv/patches/ohos-ffmpeg-dovi-split.patch').readAsStringSync();
      expect(patch, contains('bsf/dovi_split.c'));
      expect(patch, contains('ff_dovi_split_bsf'));
      expect(patch, contains('OBJS-\$(CONFIG_DOVI_SPLIT_BSF)'));
      // n8.0 缺 AV_PKT_DATA_HEVC_CONF（n9 枚举）——dovi_split.c 引用它，
      // 不移植枚举编译必挂（构建实测）。必须同补丁带过去。
      expect(patch, contains('AV_PKT_DATA_HEVC_CONF'));
      // mpv 侧合一补丁 el-guard（原 hvce-gate 已并入——两补丁同改
      // demux_mkv.c，合并根除 apply 恢复分支静默互抹）：hvcE 门控放开 +
      // EL 强制软解 + dovi-el-split 总闸。
      final guard =
          File('scripts/mpv/patches/ohos-mpv-el-guard.patch').readAsStringSync();
      expect(guard, contains('#if 1'));
      expect(guard, contains('track->hvce.len > 0'));
      // EL 强制软解（ohcodec 双路挂起 = 两态全冻真因；EL 仅 BL/2，软解便宜）
      expect(guard, contains('force_swdec = true'));
      expect(guard, contains('.force_swdec = sinfo->force_swdec'));
      // dovi-el-split 总闸：关=EL 不 dispatch 不配对（真省双流）
      expect(guard, contains('dovi-el-split'));
      expect(guard, contains('dovi_el_split'));
      expect(guard, contains('update_vo_chain_el_pair(mpctx)'));
      // 旧独立补丁必须不存在（防止 build 脚本引用幽灵文件）
      expect(File('scripts/mpv/patches/ohos-mpv-hvce-gate.patch').existsSync(),
          isFalse);
      final sh = File('scripts/mpv/build_ohos.sh').readAsStringSync();
      // 必须在 checkout 后显式应用。幂等三段式（699 实测踩坑）：
      // 完整应用→跳过；干净→应用；半应用残留→清理再应用
      //（checkout_ref 重置 tracked 注册文件但留下 untracked dovi_split.c
      // ——半应用态让 git apply 与 reverse check 双失败）。
      expect(sh, contains('apply --check --reverse'));
      expect(sh, contains('清理补丁半应用残留'));
      expect(sh, contains('ohos-ffmpeg-dovi-split.patch'));
      expect(sh, contains('ohos-mpv-el-guard.patch'));
      expect(sh, contains('apply_kernel_patch'));
      expect(sh, contains('git -C "\$tree" apply'));
      expect(sh, isNot(contains('ohos-mpv-hvce-gate.patch')));
    });

    test('libmpv 侧 dovi_split 断言（libavcodec 有 BSF ≠ mpv 会用）', () {
      // 【699 安卓真因】旧内核 libavcodec 有 BSF 但 libmpv 零 dovi_split
      // 集成（旧 mpv）→ EL 轨永不创建，而旧断言只查 libavcodec 漏检。
      // 两侧都断言才闭环（真机实证：新内核 libmpv 含 dovi_split ×8）。
      final sh = File('scripts/mpv/build_android.sh').readAsStringSync();
      expect(sh, contains("grep_binary \"\$OUT/libmpv.so\" 'dovi_split'"));
    });

    test('release.yml 内核查找不钉死 branch=main（旧内核复用真因）', () {
      // 【699 真因】查找条件 branch=main → feat 分支新构建的内核
      //（含 dovi_split 集成）永远被忽略，release 一直复用 main 旧内核。
      // 改为当前分支优先、main 兜底。
      final yml = File('.github/workflows/release.yml').readAsStringSync();
      expect(yml, contains('find_run "\$WORKFLOW_REF"'));
      expect(yml, contains('WORKFLOW_REF: \${{ github.ref_name }}'));
      expect(yml, isNot(contains('runs?branch=main&status=completed')));
    });

    test('vulkan.pc 版本声明过 mpv 0.42 关卡（>= 1.4.309）', () {
      // 【真机坑】mpv 0.42 meson `dependency('vulkan', version: '>= 1.4.309')`
      // ——pc 版本串如实写 1.3 会**静默禁用** mpv 侧 vulkan 上下文 →
      // libmpv 无 Vulkan 后端（构建期断言抓到）。
      final android = File('scripts/mpv/build_android.sh').readAsStringSync();
      expect(android, contains('Version: 1.4.309'));
      final ohos = File('scripts/mpv/build_ohos.sh').readAsStringSync();
      expect(ohos, contains('Version: 1.4.309'));
    });
  });
}
