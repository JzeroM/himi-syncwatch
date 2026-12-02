#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export PIP_BREAK_SYSTEM_PACKAGES=1
# shellcheck source=common.sh
. "$SCRIPT_DIR/common.sh"

require_cmd git
require_cmd tar
require_cmd wget
require_cmd curl
require_cmd readelf

WORK="$MPV_BUILD_ROOT/ohos"
SRC="$WORK/libmpv-ohos-build"
OUT="$MPV_OUT_ROOT/ohos"
mkdir -p "$WORK" "$OUT"

log "同步 libmpv-ohos-build"
clone_at https://github.com/mpv-ohos/libmpv-ohos-build "$SRC" "$OHOS_BUILD_REPO"

cat >"$SRC/download/deps-version.sh" <<EOF
#!/bin/bash
set -eu
V_SDK=$OHOS_SDK
V_MBEDTLS=$OHOS_MBEDTLS
V_DAV1D=$OHOS_DAV1D
V_LIBXML2=$OHOS_LIBXML2
V_FRIBIDI=$OHOS_FRIBIDI
V_FREETYPE=$OHOS_FREETYPE
V_HARFBUZZ=$OHOS_HARFBUZZ
V_FONTCONFIG=$OHOS_FONTCONFIG
V_DOVI_TOOLS=$OHOS_DOVI_TOOLS
V_LCMS=$OHOS_LCMS
V_SHADERC=$OHOS_SHADERC
V_FFMPEG=$OHOS_FFMPEG_BRANCH
V_LIBASS=$OHOS_LIBASS
V_LIBPLACEBO=$OHOS_LIBPLACEBO_BRANCH
V_LUA=$OHOS_LUA
V_MPV=$OHOS_MPV_BRANCH
EOF
chmod +x "$SRC/download/deps-version.sh"

SDK_DIR="${OHOS_SDK_DIR:-/sdk}"

ensure_ohos_sdk() {
  local archive="$WORK/ohos-sdk.tar.gz"
  if [ ! -d "$SDK_DIR/linux" ]; then
    if [ ! -f "$archive" ]; then
      log "下载 OpenHarmony SDK $OHOS_SDK"
      wget -q --show-progress -O "$archive" \
        "https://repo.huaweicloud.com/openharmony/os/$OHOS_SDK/ohos-sdk-windows_linux-public.tar.gz"
    fi
  fi
  if [ -w "$(dirname "$SDK_DIR")" ]; then
    mkdir -p "$SDK_DIR"
    tar -C "$SDK_DIR" -zxf "$archive"
    rm -rf "$SDK_DIR/windows"
  else
    sudo mkdir -p "$SDK_DIR"
    sudo tar -C "$SDK_DIR" -zxf "$archive"
    sudo rm -rf "$SDK_DIR/windows"
  fi
  shopt -s nullglob
  for z in "$SDK_DIR/linux"/*.zip; do
    unzip -q -o "$z" -d "$SDK_DIR/linux"
    rm -f "$z"
  done
  shopt -u nullglob
}

ensure_ohos_sdk

sed -i "s|/sdk|$SDK_DIR|g" "$SRC/env.sh" "$SRC/crossfiles/arm64-crossfile-linux.ini"

mkdir -p "$SRC/libmpv/arm64-build"
ln -sf ../crossfiles/arm64-crossfile-linux.ini "$SRC/libmpv/arm64-crossfile.ini"

log "下载 HarmonyOS 依赖"
(
  cd "$SRC"
  ./download/download-deps.sh
)

log "锁定依赖提交"
checkout_ref "$SRC/libmpv/mpv" "$OHOS_MPV"
checkout_ref "$SRC/libmpv/ffmpeg" "$OHOS_FFMPEG"
checkout_ref "$SRC/libmpv/libplacebo" "$OHOS_LIBPLACEBO"

DOVI_SPLIT_PATCH="$SCRIPT_DIR/patches/ohos-ffmpeg-dovi-split.patch"
# 【700】P7 冻结根治（安卓/Windows 不动，仅鸿蒙）+ hvcE 门控放开（原
# 独立 hvce-gate 补丁，已并入——两补丁同改 demux_mkv.c，合并根除
# apply 恢复分支静默互抹的隐患）：
# - EL 解码器强制软解（ohcodec 双路零拷贝第二实例挂起 = 两态全冻真因；
#   EL 仅 BL/2 分辨率，软解开销可忽略）
# - dovi-el-split 总闸（关=EL 不 dispatch 不配对，真省双流）
# - demux_mkv hvcE 挂载版本门控放开（EL extradata 进 dovi_split BSF）
EL_GUARD_PATCH="$SCRIPT_DIR/patches/ohos-mpv-el-guard.patch"
# 【700 音频直通】ao_ohaudio E-AC-3 直通（API 19+）：spdif 格式喂法
# 双模式（1=IEC61937 原样 / 2=裸帧剥离，默认 2）。与 EL 链路无关，恒打。
PASSTHROUGH_PATCH="$SCRIPT_DIR/patches/ohos-mpv-ohaudio-passthrough.patch"
# 通用幂等三段式：完整应用→跳过；干净→应用；半应用残留→还原再应用
# （checkout_ref 会重置 tracked 文件但留下 untracked 新文件——半应用态
# 会让 git apply 与 reverse check 双失败）。
apply_kernel_patch() {
  local tree="$1" patch="$2" name restore
  name=$(basename "$patch")
  shift 2
  restore=("$@")
  if git -C "$tree" apply --check --reverse "$patch" 2>/dev/null; then
    echo "已应用，跳过: $name"
    return 0
  fi
  if ! git -C "$tree" apply --check "$patch" 2>/dev/null; then
    echo "清理补丁半应用残留: $name"
    for f in "${restore[@]}"; do
      if git -C "$tree" ls-files --error-unmatch "$f" >/dev/null 2>&1; then
        git -C "$tree" checkout -- "$f"
      else
        rm -f "$tree/$f"
      fi
    done
  fi
  git -C "$tree" apply "$patch" || {
    echo "补丁无法应用: $name" >&2
    return 1
  }
  echo "已应用: $name"
}
# 【700 拍板】鸿蒙 DV P7 EL 链路**默认不启用**——EL 双路解码在鸿蒙
# ohcodec 上有冻结风险（真机实证），EL 线等上游（mpv-ohos / mpv）解决
# 后再开。默认 = 只播基础层（Kazumi 同款稳定行为）：FFmpeg 无 dovi_split
# → EL 虚拟轨不创建 → 不建 EL 解码器 → 天然不冻结。
# 显式重启：OHOS_ENABLE_DV_EL=1 bash scripts/mpv/build_ohos.sh
# 【700 音频直通】ao_ohaudio E-AC-3 直通补丁（**恒打**，与 EL 开关无关
# ——注意调用必须在 OHOS_ENABLE_DV_EL 门之外，勿再挪进 if 块）。
apply_kernel_patch "$SRC/libmpv/mpv" "$PASSTHROUGH_PATCH" \
  audio/out/ao_ohaudio.c

OHOS_ENABLE_DV_EL="${OHOS_ENABLE_DV_EL:-0}"
if [ "$OHOS_ENABLE_DV_EL" = "1" ]; then
  log "启用 DV P7 EL 链路（OHOS_ENABLE_DV_EL=1）"
  # 【700 音频直通】ao_ohaudio E-AC-3 直通补丁（恒打，与 EL 开关无关）。
# 【699 P7 FEL】鸿蒙 FFmpeg（feat-ohos-n8.0，n8.0 基线）缺 dovi_split BSF
  # ——单轨 NALU 交织 P7 的虚拟 EL 轨由它拆出。移植 n9.0.2 的
  # bsf/dovi_split.c 单文件 + AV_PKT_DATA_HEVC_CONF 枚举 + 两行注册。
  apply_kernel_patch "$SRC/libmpv/ffmpeg" "$DOVI_SPLIT_PATCH" \
    libavcodec/bsf/dovi_split.c libavcodec/bitstream_filters.c libavcodec/bsf/Makefile
  # mpv 侧：EL 软解 + dovi-el-split 总闸 + hvcE 门控放开（合一补丁，见上）。
  apply_kernel_patch "$SRC/libmpv/mpv" "$EL_GUARD_PATCH" \
    demux/demux.c demux/demux.h demux/demux_mkv.c filters/f_decoder_wrapper.c \
    filters/f_enhancement_pair.c player/loadfile.c player/playloop.c
else
  log "跳过 DV P7 EL 链路（默认；等上游）——只播基础层"
  # 半应用残留清理（之前开过 EL 又关：untracked dovi_split.c 等要还原，
  # 否则下次开 EL 时补丁双向失败）。
  rm -f "$SRC/libmpv/ffmpeg/libavcodec/bsf/dovi_split.c"
  git -C "$SRC/libmpv/ffmpeg" checkout -- \
    libavcodec/bitstream_filters.c libavcodec/bsf/Makefile 2>/dev/null || true
  git -C "$SRC/libmpv/mpv" checkout -- \
    demux/demux.c demux/demux.h demux/demux_mkv.c filters/f_decoder_wrapper.c \
    filters/f_enhancement_pair.c player/loadfile.c player/playloop.c 2>/dev/null || true
fi

log "准备 Rust OHOS 工具链"
# PATH 前置：rustup/cargo-c 常装在 ~/.cargo/bin，先入 PATH 再判缺失
# （顺序反了会误判未装 → 走 curl 下载，离线/被墙时无谓失败）。
export PATH="$HOME/.cargo/bin:$PATH"
if ! command -v rustup >/dev/null 2>&1; then
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | \
    sh -s -- -y --no-modify-path
fi
rustup target add aarch64-unknown-linux-ohos
if ! command -v cargo-cinstall >/dev/null 2>&1; then
  cargo install cargo-c --features=vendored-openssl
fi

log "兜底 vulkan.pc（mpv 0.42 要求 version >= 1.4.309）"
# 【699】mpv 0.42 meson: dependency('vulkan', version: '>= 1.4.309')——
# SDK 自带 vulkan.pc 版本不达标时 mpv 侧 vulkan 被**静默禁用** →
# libmpv 无 Vulkan 后端（android 侧构建期断言已实证此坑）。编译期实际
# 只用 Vulkan 1.3 API，版本串按 mpv 关卡声明。写到 DEST 的 pkgconfig
# （PKG_CONFIG_PATH 优先于 SDK 的 PKG_CONFIG_LIBDIR，env.sh 已设）。
OHOS_SYSROOT="${OHOS_SDK_DIR:-/sdk}/linux/native/sysroot"
[ -d "$OHOS_SYSROOT/usr/include/vulkan" ] || die "SDK 缺少 Vulkan 头文件: $OHOS_SYSROOT/usr/include/vulkan"
VULKAN_PC="$SRC/libmpv/arm64-build/lib/pkgconfig/vulkan.pc"
mkdir -p "$(dirname "$VULKAN_PC")"
cat > "$VULKAN_PC" <<VULKANPC
prefix=$OHOS_SYSROOT/usr
includedir=\${prefix}/include
libdir=\${prefix}/lib

Name: Vulkan
Description: Vulkan Graphics API (OpenHarmony SDK sysroot)
Version: 1.4.309
Cflags: -I\${includedir}
Libs: -L\${libdir}/aarch64-linux-ohos -L\${libdir} -lvulkan
VULKANPC

log "应用 HarmonyOS 补丁"
(
  cd "$SRC"
  # 699 P7 FEL：不调上游 patch.sh（其 git apply 严格上下文——libplacebo
  # 7.387 上两补丁 hunk 偏移 8 行会失败）。等价语义改用 `patch -F3` 容错
  # 应用（实测 v7.387.0 均过）；幂等：已应用则跳过，打不上才报错。
  for dep_path in patches/*/; do
    dep=$(basename "$dep_path")
    [ -d "libmpv/$dep" ] || continue
    echo "Patching $dep..."
    for p in "$dep_path"*.patch; do
      [ -f "$p" ] || continue
      echo "Applying $p..."
      if patch -d "libmpv/$dep" -p1 --dry-run -F3 < "$p" >/dev/null 2>&1; then
        patch -d "libmpv/$dep" -p1 -F3 < "$p"
      elif patch -d "libmpv/$dep" -p1 --dry-run -F3 --reverse < "$p" >/dev/null 2>&1; then
        echo "已应用，跳过: $p"
      else
        echo "补丁无法应用: $p" >&2
        exit 1
      fi
    done
  done
)

log "构建 HarmonyOS libmpv"
# 700 音频直通兜底：lavcac3enc 需要 ac3/eac3 编码器（默认只留 png,mjpeg）。
if ! grep -q -- '--enable-encoder=png,mjpeg,ac3,eac3' "$SRC/scripts/ffmpeg.sh"; then
  sed -i 's/--enable-encoder=png,mjpeg/--enable-encoder=png,mjpeg,ac3,eac3/' \
    "$SRC/scripts/ffmpeg.sh"
fi
(
  cd "$SRC"
  ./build.sh
)

LIBMPV="$SRC/libmpv/arm64-build/libmpv.so"
# 上游 mpv.sh 的 `mv libmpv.so ../../libmpv.so` 移走的是**相对断链**
# （soversion 三件套：libmpv.so → libmpv.so.2 → libmpv.so.2.5.0，
# 实体留在 mpv/lib/）——断链时就地取实体。
if [ ! -f "$LIBMPV" ]; then
  real=$(find "$SRC/libmpv/arm64-build/mpv/lib" -name 'libmpv.so.*' -type f 2>/dev/null | head -1)
  [ -n "$real" ] || die "libmpv.so 未产出（arm64-build 与 mpv/lib 均无）"
  log "libmpv.so 为断链，取实体: $real"
  LIBMPV="$real"
fi
require_file "$LIBMPV"
cp -f "$LIBMPV" "$OUT/libmpv.so"

machine=$(LC_ALL=C readelf -h "$OUT/libmpv.so" | awk '/Machine:/{print $2}')
[ "$machine" = "AArch64" ] || die "libmpv.so 架构错误: $machine"
grep_binary "$OUT/libmpv.so" 'ohosvk' || die "libmpv.so 缺少 ohosvk"
grep_binary "$OUT/libmpv.so" 'ohcodec_yuv_vk16' || die "libmpv.so 缺少 OHCodec Vulkan 16bit 互操作"
grep_binary "$OUT/libmpv.so" 'DOVI_RPU_BUFFER' || die "libmpv.so 缺少 DoVi RPU side data"
# 699 P7 FEL：dovi_split 集成断言——仅 EL 链路启用时检查（默认关时
# libmpv 无 dovi_split 是**预期**：只播基础层，等上游）。
if [ "$OHOS_ENABLE_DV_EL" = "1" ]; then
  grep_binary "$OUT/libmpv.so" 'dovi_split' || die "libmpv.so 缺少 dovi_split 集成（P7 FEL EL 轨永不创建）"
else
  # 【判据要选对】libmpv.so 恒含 'dovi_split' 字样（mpv fork 源码里
  # av_bsf_get_by_name("dovi_split") 的查找串，与 BSF 编没编入无关）——
  # 用 BSF 本体独有的 AVOption 帮助文本判残留（只在 dovi_split.c 编入时
  # 存在；mpv 侧查不到 BSF 就静默只播基础层，正是默认态想要的）。
  if grep_binary "$OUT/libmpv.so" 'Base layer with the RPU NAL'; then
    die "EL 链路未启用但 FFmpeg dovi_split BSF 已编入（补丁残留？先清 build/mpv/ohos 重建）"
  fi
fi

sha256sum "$OUT/libmpv.so" | tee "$OUT/libmpv.so.sha256"
log "HarmonyOS 内核完成: $OUT/libmpv.so"
