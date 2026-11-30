# HDR Dynamic Up-Mapping (PQ)

## 来源

`glsl/sdr_to_hdr.glsl` 是对 **MiyakoIsland/HDR-Dynamic-Up-Mapping-PQ** 的
ReShade 着色器（`hdr_dynamic_up_mapping_pq.fx`）的 **mpv GLSL 移植版**，
用于把 SDR 片源在 HDR 屏上向上映射到更高亮度。

- 上游仓库：https://github.com/MiyakoIsland/HDR-Dynamic-Up-Mapping-PQ
- 原始文件：`hdr_dynamic_up_mapping_pq.fx`（ReShade `.fx`，HLSL + ReShade 宏）
- 上游 Copyright (C) 2026 Miyako Island

## 许可

本组件为 GPL-3.0 授权的**衍生作品**（GPL-3.0 license）。
完整许可文本见本目录 `LICENSE`。

衍生/移植需保持 GPL-3.0：本目录下 `glsl/sdr_to_hdr.glsl` 同样按
**GPL-3.0** 发布，保留上游版权声明。

## 移植说明（与原 `.fx` 的差异）

- **格式**：ReShade `.fx`（HLSL + ReShade.fxh，多 pass + compute + 时域峰值）
  → mpv `glsl-shaders` GLSL（单 pass，`//!HOOK MAIN`）。
- **色域**：原 `.fx` 在 **PQ 空间**做映射（PQ2Nits / Nits2PQ / ICtCp）；
  mpv user shader 在**色彩管理之前的源空间**运行（`target-trc=pq` 转换在
  着色器之后），故移植版改在**线性光域**做等效的「高光扩展 + 亮度拉伸 +
  色度增强」，PQ 编码由 mpv 的 `target-trc=pq` 负责。
- **峰值检测**：原 `.fx` 有逐帧峰值检测 + 时域平滑（`TexPeakDataA/B`、
  compute 归约）；mpv glsl-shaders 无法跨帧持久化 → 移植版用**固定参考峰值**
  203.5 nits（对应原 `UI_MappingPeakFloorPQ = 0.500`），即「SDR 名义峰值」。
- **曲线**：保留原「暗部保护 + 增益曲线（二次贝塞尔）+ 高光加性扩展」语义，
  数值按线性光域重算。

观感以真机（Windows HDR 显示器 / Android OLED / 鸿蒙 HDR 屏）实测为准，
移植版默认关闭，供用户按需开启。
