/*
 * 动态亮度增强 / Dynamic Brightness Boost (mpv GLSL)
 * (ported from HDR Dynamic Up-Mapping)
 *
 * 移植自 MiyakoIsland/HDR-Dynamic-Up-Mapping-PQ 的 ReShade 着色器
 * （hdr_dynamic_up_mapping_pq.fx），Copyright (C) 2026 Miyako Island。
 *
 * 本文件为衍生作品，按 GPL-3.0 发布（见上级目录 LICENSE）。
 *
 * 【移植差异】
 *  - 原 .fx 在 PQ 空间做映射（PQ2Nits/Nits2PQ/ICtCp），多 pass + compute
 *    + 时域峰值检测；mpv glsl-shaders 为单 pass、无法跨帧持久化。
 *  - 本版改在 mpv shader 的**源/线性光空间**做等效「高光扩展 + 亮度拉伸 +
 *    色度增强」，PQ 编码由 mpv 的 target-trc=pq 负责（映射在前、编码在后）。
 *  - 峰值检测用固定参考峰值（SDR 名义峰值 ≈ 203.5 nits，对应原
 *    UI_MappingPeakFloorPQ = 0.500）。
 *
 * 【观感】真机 HDR 屏实测为准（Windows HDR 显示器 / Android OLED / 鸿蒙
 * HDR 屏）；默认关闭。
 *
 * 【生效（699）】跟随「输出是否 HDR」：HDR 片源（自动直出）或开
 * 「SDR→HDR 直出」后生效；SDR 输出不应用。片源 SDR/HDR 通用。
 */

//!DESC Dynamic Brightness (ported from HDR Dynamic Up-Mapping, GPL-3.0)
//!HOOK MAIN
//!BIND HOOKED

// ---- 常量（取自上游 ReShade 默认档「Dark Room - Movies」）----
const float SDR_PEAK_NITS = 203.5;      // SDR 名义峰值（PQ 0.500）
const float TARGET_PEAK_NITS = 1000.0;  // 目标峰值（对齐应用默认 1000 nits）
const float MAX_EXPANSION_DELTA = 0.20; // PQ 域加性扩展上限
const float GAIN_CURVE_STRENGTH = 40.0; // 增益曲线弯折强度
const float CURVE_PIVOT = 0.90;         // 增益曲线拐点（暗室-电影档）
const float COLOR_EXPANSION_STRENGTH = 0.5; // 高光色度增强强度
const float DARK_PROTECT = 0.001;       // 暗部保护阈值（PQ CV）

// BT.2020 亮度权重。
const vec3 LUMA_W = vec3(0.2627, 0.6780, 0.0593);

// ST 2084 PQ 编解码（nits <-> PQ code value）。
float nitsToPq(float nits) {
    float Ym1 = pow(clamp(nits / 10000.0, 0.0, 1.0), 0.1593017578125);
    float num = 0.8359375 + 18.8515625 * Ym1;
    float den = 1.0 + 18.6875 * Ym1;
    return pow(num / den, 78.84375);
}

float pqToNits(float pq) {
    pq = clamp(pq, 0.0, 1.0);
    float pN = pow(pq, 1.0 / 78.84375);
    float num = max(pN - 0.8359375, 0.0);
    float den = 18.8515625 - 18.6875 * pN;
    return pow(num / den, 1.0 / 0.1593017578125) * 10000.0;
}

// 增益曲线（二次贝塞尔，保留上游语义）：输入归一化亮度 t -> 输出 [0,1]。
float gainCurve(float t) {
    float Px = clamp(CURVE_PIVOT, 0.05, 0.95);
    float k = (GAIN_CURVE_STRENGTH - 50.0) / 50.0;
    float mult = 1.5;
    float Py = (k >= 0.0)
        ? mix(Px, Px + (1.0 - Px) * mult, k)
        : mix(Px, Px - Px * mult, -k);
    float A = 1.0 - 2.0 * Px;
    float B = 2.0 * Px;
    float C = -t;
    float s;
    if (abs(A) < 0.0001) {
        s = t;
    } else {
        float disc = max(0.0, B * B - 4.0 * A * C);
        s = (-2.0 * C) / (B + sqrt(disc));
    }
    s = clamp(s, 0.0, 1.0);
    return 2.0 * (1.0 - s) * s * Py + s * s;
}

vec4 hook() {
    vec3 col = HOOKED_tex(HOOKED_pos).rgb;

    // 输入为 mpv shader 空间的线性光 SDR（1.0 ≈ SDR 白）。换算成「虚拟 nits」
    // 跑 PQ 域映射（与上游 1:1 对齐），再换回线性；绝对亮度由 mpv 的
    // target-peak 在色彩管理阶段决定。
    float y = dot(col, LUMA_W);
    if (y <= 1e-5) return vec4(col, 1.0);

    float yNits = y * SDR_PEAK_NITS;
    float origPq = nitsToPq(yNits);

    // 暗部保护：低于阈值的像素不动。
    if (origPq <= DARK_PROTECT) return vec4(col, 1.0);

    float mappingPeakPq = nitsToPq(SDR_PEAK_NITS);
    float M = nitsToPq(TARGET_PEAK_NITS);
    if (mappingPeakPq >= M) return vec4(col, 1.0);

    // 扩展量（PQ 域加性）。
    float effectiveDelta = min(M - mappingPeakPq, MAX_EXPANSION_DELTA);

    // 归一化到 [暗部保护, 参考峰值]。
    float safeRange = max(mappingPeakPq - DARK_PROTECT, 1e-5);
    float normPq = clamp((origPq - DARK_PROTECT) / safeRange, 0.0, 1.0);

    // 增益曲线驱动的加性扩展：越亮扩展越多（高光补偿）。
    float curved = gainCurve(normPq);
    float newPq = min(origPq + curved * effectiveDelta, M);
    float targetY = pqToNits(newPq);

    // 按目标亮度等比缩放线性 RGB（保色相）。
    float scaleY = targetY / max(yNits, 1e-5);
    vec3 expanded = col * scaleY;

    // 高光色度增强（ICtCp 语义的简化：对亮部提升彩度）。
    if (COLOR_EXPANSION_STRENGTH > 0.0 && curved > 0.0) {
        float luma = dot(expanded, LUMA_W);
        vec3 chroma = expanded - luma;
        float gain = 1.0 + COLOR_EXPANSION_STRENGTH * curved * 0.5;
        expanded = luma + chroma * gain;
    }

    return vec4(clamp(expanded, 0.0, 10000.0), 1.0);
}
