
import 'package:flutter/material.dart';

import 'package:himi_syncwatch/utils/asset_image.dart';
import 'package:himi_syncwatch/widgets/agora/agora_book_palette.dart';
import '../../core/ui_tokens.dart';

class AgoraGuideStep {
  const AgoraGuideStep({
    required this.title,
    required this.image,
    required this.description,
  });

  final String title;
  final String image;
  final String description;
}

const agoraGuideSteps = <AgoraGuideStep>[
  AgoraGuideStep(
    title: '注册登录并创建通用项目',
    image: 'assets/images/agora_step1.png',
    description: '访问 shengwang.cn 注册并登录\n'
        '创建项目时选择「通用项目」\n'
        '鉴权机制选择「APP ID + Token」',
  ),
  AgoraGuideStep(
    title: '开通体验版套餐包',
    image: 'assets/images/agora_step2.png',
    description: '套餐包 → RTM\n'
        '选择「体验版」（免费）',
  ),
  AgoraGuideStep(
    title: '开启 Presence 和 Storage',
    image: 'assets/images/agora_step3.png',
    description: '全部产品 → 实时消息 RTM → 基础配置\n'
        '启用「出席通知 (Presence)」\n'
        '启用「状态同步 (Storage)」\n'
        '数据存储区域选「中国」',
  ),
  AgoraGuideStep(
    title: '获取 APP ID 和证书',
    image: 'assets/images/agora_step4.png',
    description: '项目总览页 → 复制 APP ID\n'
        '展开查看主要证书 → 复制 APP Certificate\n'
        '翻到第 5 页 → 填入并保存',
  ),
];

class AgoraBookPaperPage extends StatelessWidget {
  const AgoraBookPaperPage({
    super.key,
    required this.index,
    required this.total,
    required this.palette,
    required this.kicker,
    required this.title,
    required this.child,
  });

  final int index;
  final int total;
  final AgoraBookPalette palette;
  final String kicker;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // 698 N67：中间纸张比玻璃封面/底面小一圈（缩进 8px——夹心层次）。
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Container(
      key: ValueKey('agoraBookPage_$index'),
      // 698 N68：白纸（参考图 1:1——横线格由 painter 画）。
      decoration: const BoxDecoration(color: Color(0xFFFFFFFF)),
      child: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _AgedPaperPainter(palette, seed: index),
              ),
            ),
          ),
          //（698 N65：书签飘带删除。）

          Padding(
            padding: const EdgeInsets.fromLTRB(17, 14, 17, 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: palette.ink,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: palette.foilDim,
                          width: 1.1,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.18),
                            blurRadius: 3,
                            offset: const Offset(0, 1),
                          ),
                        ],
                      ),
                      child: Center(
                        child: Text(
                          '${index + 1}',
                          style: TextStyle(
                            color: palette.paperLight,
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        kicker,
                        style: TextStyle(
                          color: palette.mutedInk,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.25,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    height: 1.2,
                    letterSpacing: 0.2,
                    shadows: [
                      Shadow(
                        color: palette.paperLight.withValues(alpha: 0.5),
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(child: child),
              ],
            ),
          ),
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 20,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      palette.ink.withValues(alpha: 0.18),
                      palette.ink.withValues(alpha: 0.04),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
    );
  }
}

class AgoraBookGuidePage extends StatelessWidget {
  const AgoraBookGuidePage({
    super.key,
    required this.index,
    required this.total,
    required this.step,
    required this.palette,
    required this.onImageTap,
  });

  final int index;
  final int total;
  final AgoraGuideStep step;
  final AgoraBookPalette palette;
  final ValueChanged<String>? onImageTap;

  @override
  Widget build(BuildContext context) {
    return AgoraBookPaperPage(
      index: index,
      total: total,
      palette: palette,
      kicker: '步骤 ${index + 1} / $total',
      title: step.title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: GestureDetector(
              key: ValueKey('agoraBookImage_$index'),
              behavior: HitTestBehavior.opaque,
              onTap: onImageTap == null ? null : () => onImageTap!(step.image),
              child: Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: Color.lerp(
                    palette.paperLight,
                    Colors.white,
                    0.55,
                  ),
                  borderRadius: BorderRadius.circular(UiTokens.radiusXs),
                  border: Border.all(
                    color: palette.paperEdge.withValues(alpha: 0.75),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: palette.ink.withValues(alpha: 0.14),
                      blurRadius: 7,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(UiTokens.radiusXs),
                  child: SizedBox.expand(
                    // 681：按**显示宽度**解码（原图分辨率同步解码会阻塞
                    // 首帧 → 切声网标签明显掉帧）。
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        return assetImage(
                          context,
                          step.image,
                          displayWidth: constraints.maxWidth,
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => Center(
                            child: Text(
                              '请将截图放到:\n${step.image}',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: palette.mutedInk,
                                fontSize: 11,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            step.description,
            maxLines: 5,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: palette.ink,
              fontSize: 12,
              height: 1.58,
            ),
          ),
          const SizedBox(height: 5),
          Row(
            children: [
              Text(
                '点击截图可放大',
                style: TextStyle(
                  color: palette.mutedInk.withValues(alpha: 0.8),
                  fontSize: 10,
                ),
              ),
              const Spacer(),
              Text(
                '${(index + 1).toString().padLeft(2, '0')} · '
                '${total.toString().padLeft(2, '0')}',
                style: TextStyle(
                  color: palette.mutedInk,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.8,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 698 N69：纯白纸页 painter。
class _AgedPaperPainter extends CustomPainter {
  const _AgedPaperPainter(this.palette, {required this.seed});

  final AgoraBookPalette palette;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    // 698 N69：纯白纸页（干净白纸）。
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFFFFFFFF));
  }

  @override
  bool shouldRepaint(covariant _AgedPaperPainter oldDelegate) =>
      oldDelegate.seed != seed;
}

