/// 763：自渲染模板缩略图——官方示例图缺失时的占位（**导入即带图**兜底）。
///
/// 用本项目渲染器渲模板自身（背景/形状/裁切/文字保真；海报图位无素材时
/// 留背景色），产出 1920×1080 PNG 作卡片缩略——每张模板卡必有图。
library;

import 'dart:typed_data';

import 'cover_renderer.dart';
import 'fabric_template.dart';

class CoverPreviewThumb {
  CoverPreviewThumb._();

  /// 渲染 [tpl] 的占位缩略图（PNG bytes）。
  static Future<Uint8List> render(FabricCoverTemplate tpl) {
    return CoverRenderer.exportPngFromDrawables(
      drawables: tpl.toDrawables(
        // 留空 = 保留模板原文（示例图同款文案）。
        primaryTitle: tpl.defaultPrimaryTitle,
        secondaryTitle: tpl.defaultSecondaryTitle,
      ),
      images: const [],
      background: tpl.backgroundFor(0),
      sourceWidth: tpl.canvasWidth,
      sourceHeight: tpl.canvasHeight,
    );
  }
}
