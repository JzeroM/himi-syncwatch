#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
. "$SCRIPT_DIR/common.sh"

# mpv-winbuild-cmake 的补丁步骤会在容器内 git commit；Arch 容器默认没有
# user.name/user.email，导致 openssl/spirv-cross patch 以 128 失败。
export GIT_AUTHOR_NAME="${GIT_AUTHOR_NAME:-HIMI Build}"
export GIT_AUTHOR_EMAIL="${GIT_AUTHOR_EMAIL:-build@himi.local}"
export GIT_COMMITTER_NAME="${GIT_COMMITTER_NAME:-HIMI Build}"
export GIT_COMMITTER_EMAIL="${GIT_COMMITTER_EMAIL:-build@himi.local}"

MODE="${1:-all}"
case "$MODE" in
  toolchain|mpv|all) ;;
  *) die "用法: $0 [toolchain|mpv|all]" ;;
esac

for cmd in git cmake ninja python3 file; do require_cmd "$cmd"; done

WORK="$MPV_BUILD_ROOT/windows"
SRC="$WORK/mpv-winbuild-cmake"
BUILD="$WORK/build-x86_64-v3"
OUT="$MPV_OUT_ROOT/windows"
mkdir -p "$WORK" "$OUT"

clone_at https://github.com/shinchiro/mpv-winbuild-cmake "$SRC" "$WINDOWS_MPVBUILD"

python3 - "$SRC/packages/mpv.cmake" "$SRC/packages/ffmpeg.cmake" \
  "$SRC/packages/libplacebo.cmake" \
  "$WINDOWS_MPV_COMMIT" "$WINDOWS_FFMPEG_TAG" "$WINDOWS_LIBPLACEBO_COMMIT" <<'PY'
import pathlib
import re
import sys

def pin(path, repo, tag):
    p = pathlib.Path(path)
    text = p.read_text()
    head = text.split('ExternalProject_Add_Step')[0]
    if 'GIT_TAG' in head:
        return
    text = text.replace(
        f'    GIT_REPOSITORY {repo}\n',
        f'    GIT_REPOSITORY {repo}\n    GIT_TAG {tag}\n',
        1,
    )
    p.write_text(text)

def retag(path, tag):
    # 699：libplacebo.cmake 自带 GIT_TAG（shinchiro 钉某版本）——直接换钉，
    # mpv 0.42 要求 libplacebo ≥7.387（P7 FEL 合成）。
    p = pathlib.Path(path)
    text = p.read_text()
    parts = text.split('ExternalProject_Add_Step', 1)
    head = parts[0]
    if 'GIT_TAG' in head:
        head = re.sub(r'GIT_TAG\s+\S+', f'GIT_TAG {tag}', head, count=1)
    else:
        head = head.replace(
            '    GIT_REPOSITORY https://code.videolan.org/videolan/libplacebo.git\n',
            '    GIT_REPOSITORY https://code.videolan.org/videolan/libplacebo.git\n'
            f'    GIT_TAG {tag}\n',
            1,
        )
    tail = 'ExternalProject_Add_Step' + parts[1] if len(parts) > 1 else ''
    p.write_text(head + tail)

pin(sys.argv[1], 'https://github.com/mpv-player/mpv.git', sys.argv[4])
pin(sys.argv[2], 'https://github.com/FFmpeg/FFmpeg.git', sys.argv[5])
retag(sys.argv[3], sys.argv[6])
PY

# 【837 新头文件根因】Arch 容器 vulkan-headers 已把 VK_KHR_portability_subset
# 标为 permanently disabled 并从头文件删除，而 FFmpeg n9.0.2 的
# libavutil/hwcontext_vulkan.c 无条件引用 VK_KHR_PORTABILITY_SUBSET_EXTENSION_NAME
# → 编译失败。用 ifdef 包住该可选扩展条目（头文件不提供就跳过，Windows 不需要）。
cat >"$SRC/patch_ffmpeg_portability.sh" <<'EOS'
#!/bin/sh
set -e
f=libavutil/hwcontext_vulkan.c
[ -f "$f" ] || { echo "找不到 $f" >&2; exit 1; }
if grep -q '#ifdef VK_KHR_PORTABILITY_SUBSET_EXTENSION_NAME' "$f"; then
  exit 0
fi
python3 - "$f" <<'PY'
import pathlib
import re
import sys

p = pathlib.Path(sys.argv[1])
s = p.read_text()
line = next((l for l in s.splitlines(True)
             if 'VK_KHR_PORTABILITY_SUBSET_EXTENSION_NAME' in l
             and 'FF_VK_EXT_PORTABILITY_SUBSET' in l), None)
if line is None:
    raise SystemExit("hwcontext_vulkan.c 结构已变，portability 补丁失败")
indent = re.match(r'\s*', line).group(0)
block = (f"{indent}#ifdef VK_KHR_PORTABILITY_SUBSET_EXTENSION_NAME\n"
         f"{line}{indent}#endif\n")
s = s.replace(line, block, 1)
p.write_text(s)
PY
EOS
if ! grep -q 'patch_ffmpeg_portability' "$SRC/packages/ffmpeg.cmake"; then
  sed -i "/GIT_TAG/a\    PATCH_COMMAND \${EXEC} sh $SRC/patch_ffmpeg_portability.sh" \
    "$SRC/packages/ffmpeg.cmake"
fi

sed -i '/-Dsubrandr=enabled/d; /-Dlibcurl=enabled/d; s/-Dvapoursynth=enabled/-Dvapoursynth=disabled/' "$SRC/packages/mpv.cmake"
# HIMI 不使用 mpv JS 脚本；mujs 在 Arch 容器里构建不稳定，直接关闭。
# Lua/OSC 仍保留（luajit 不受影响）。
sed -i 's/-Djavascript=enabled/-Djavascript=disabled/' "$SRC/packages/mpv.cmake"
sed -i '/^[[:space:]]*mujs[[:space:]]*$/d' "$SRC/packages/mpv.cmake"
cat >"$SRC/patch_mpv_angle.sh" <<'EOS'
#!/bin/sh
set -e
f=video/out/opengl/context_angle.c
sed -i 's/EGL_PLATFORM_ANGLE_TYPE_D3D9_ANGLE/EGL_PLATFORM_ANGLE_TYPE_D3D11_ANGLE/' "$f"
EOS
if ! grep -q 'patch_mpv_angle' "$SRC/packages/mpv.cmake"; then
  sed -i "/GIT_TAG/a\    PATCH_COMMAND \${EXEC} sh $SRC/patch_mpv_angle.sh" \
    "$SRC/packages/mpv.cmake"
fi
sed -i '/^[[:space:]]*curl$/d' "$SRC/packages/mpv.cmake"
sed -i 's/autoupdate -f && //' "$SRC/packages/lame.cmake"
sed -i '/PATCH_COMMAND.*luajit-\*\.patch/d; /PATCH_COMMAND.*mujs-\*\.patch/d' "$SRC/packages/luajit.cmake" "$SRC/packages/mujs.cmake"
# 【跳过过时补丁】上游依赖更新后多个补丁无法应用
# （sha1 information is lacking + stale rebase），且这些补丁非必需。
# 与 luajit/mujs 同理。逐个检查，缺失时跳过。
for _pkg in fontconfig libvpl libass libplacebo; do
  if [ -f "$SRC/packages/${_pkg}.cmake" ]; then
    sed -i '/PATCH_COMMAND/d' "$SRC/packages/${_pkg}.cmake"
  fi
done
# 清理残留的 git rebase 状态（补丁应用中断会留下，导致后续 git apply 失败）
find "$WORK" -name 'rebase-apply' -type d -exec rm -rf {} + 2>/dev/null || true
find "$WORK" -name 'rebase-merge' -type d -exec rm -rf {} + 2>/dev/null || true

if [ ! -f "$BUILD/build.ninja" ]; then
  log "配置 Windows 交叉工具链"
  cmake -G Ninja -S "$SRC" -B "$BUILD" \
    -DTARGET_ARCH=x86_64-w64-mingw32 \
    -DGCC_ARCH="$WINDOWS_GCC_ARCH" \
    -DSINGLE_SOURCE_LOCATION="$WORK/packages"
fi

if [ "$MODE" = "toolchain" ] || [ "$MODE" = "all" ]; then
  log "构建 Windows GCC 工具链"
  ninja -C "$BUILD" gcc
fi

if [ "$MODE" = "mpv" ] || [ "$MODE" = "all" ]; then
  log "构建 Windows libmpv"
  # ExternalProject 用 git 克隆 mpv/FFmpeg（partial clone），CI 偶发网络中断。
  # ninja 会从失败步骤继续，重试不会重复已完成依赖。
  ok=0
  for i in 1 2 3; do
    if ninja -C "$BUILD" mpv; then
      ok=1
      break
    fi
    log "Windows libmpv 构建失败，15 秒后重试（$i/3）"
    sleep 15
  done
  if [ "$ok" -ne 1 ]; then
    log "最近的 ExternalProject 构建日志："
    while IFS= read -r -d '' f; do
      if [ -s "$f" ] && grep -qiE 'error|fatal|failed|undefined|cannot find|no such' "$f"; then
        log "== $f"
        tail -60 "$f" >&2
      fi
    done < <(find "$BUILD" -path '*-stamp/*-build-*.log' -type f -mmin -120 -print0)
    die "Windows libmpv 构建失败"
  fi
  DEV_DIR=$(find "$BUILD" -maxdepth 1 -type d -name "mpv-dev-x86_64-v3-*" | head -1)
  if [ -z "$DEV_DIR" ]; then
    DEV_DIR=$(find "$BUILD" -maxdepth 1 -type d -name "mpv-dev-x86_64-*" | head -1)
  fi
  [ -n "$DEV_DIR" ] || die "找不到 mpv-dev 输出目录"
  rm -rf "$OUT"/*
  require_file "$DEV_DIR/libmpv-2.dll"
  require_file "$DEV_DIR/libmpv.dll.a"
  cp -f "$DEV_DIR/libmpv-2.dll" "$OUT/"
  cp -f "$DEV_DIR/libmpv.dll.a" "$OUT/"
  mkdir -p "$OUT/include/mpv"
  cp -f "$DEV_DIR/include/mpv/"*.h "$OUT/include/mpv/"
  # media_kit_video 的 Windows CMake 以 <client.h> 形式包含头文件。
  cp -f "$DEV_DIR/include/mpv/"*.h "$OUT/include/"
  file "$OUT/libmpv-2.dll" | grep -q 'PE32+' || die "libmpv-2.dll 不是 64 位 PE"
  sha256sum "$OUT/libmpv-2.dll" "$OUT/libmpv.dll.a" | tee "$OUT/SHA256SUMS"
  log "Windows 内核完成: $OUT/libmpv-2.dll"
fi
