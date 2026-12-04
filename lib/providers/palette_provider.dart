import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 700（背景方案换代）：沉浸式氛围背景的**全局色源**——首页轮播当前项
/// （id+图）/ 详情页背景图；null = 未设置（纯 #0B0B0D 底）。
/// 全站所有页面透出同一层渐变背景（「其它页也用当前轮播色」）。
final ambientArtworkProvider =
    StateProvider<({String id, String? url})?>((ref) => null);

/// 698 N43：**当前氛围色**（沉浸式背景处理后的主色；取色完成写入）——
/// agora 配置页/指南书皮等组件跟随背景色用。
final heroToneProvider = StateProvider<Color?>((ref) => null);
