#!/usr/bin/env python3
"""700：拉取 ASR 听译模型（随包分发；不入 git）。

ReazonSpeech k2 v2 ja-en（sherpa-onnx int8 导出，Apache-2.0）：
  https://huggingface.co/csukuangfj/reazonspeech-k2-v2-ja-en
文件名 2026-12 经 hf-mirror API 在线核实（勿凭印象改）。

产出（两份，供随包分发）：
  android/app/src/main/assets/models/      （APK assets，构建时不压缩）
  build/asr_models/                        （Windows：打包时拷到 exe 旁 models/）

用法：
  python3 scripts/fetch_asr_models.py            # 官方源 + hf-mirror 兜底
  python3 scripts/fetch_asr_models.py --force    # 重新下载
"""
import argparse
import sys

# Windows 控制台默认 cp1252：中文/箭头直接 UnicodeEncodeError（实测挂过）。
if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    sys.stderr.reconfigure(encoding="utf-8", errors="replace")
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

# 实际尺寸（CI 下载实证）：encoder 70.9MB / decoder 1.3MB / joiner 1.0MB
# ——decoder 的 1.3MB 是 int8 版（simul 文档 5.2MB 为非 int8），下限按
# 实测的 ~1/3 取，防截断也防误杀。
FILES = {
    "encoder-epoch-35-avg-1.int8.onnx": 20_000_000,
    "decoder-epoch-35-avg-1.int8.onnx": 400_000,
    "joiner-epoch-35-avg-1.int8.onnx": 300_000,
    "tokens.txt": 1_000,
}
REPO = "csukuangfj/reazonspeech-k2-v2-ja-en"
SOURCES = [
    f"https://huggingface.co/{REPO}/resolve/main",
    f"https://hf-mirror.com/{REPO}/resolve/main",
]
TARGETS = [
    ROOT / "android/app/src/main/assets/models",
    ROOT / "build/asr_models",
]


def fetch(name: str, min_bytes: int, dest: Path, force: bool) -> bool:
    out = dest / name
    if out.exists() and not force:
        size = out.stat().st_size
        if size >= min_bytes:
            print(f"  [skip] {name} 已就绪（{size / 1e6:.1f}MB）")
            return True
        out.unlink()  # 截断件重下
    for base in SOURCES:
        url = f"{base}/{name}"
        try:
            print(f"  [get] {url}")
            with urllib.request.urlopen(url, timeout=120) as resp:
                data = resp.read()
            if len(data) < min_bytes:
                print(f"  [warn] {name} 太小（{len(data)}B < {min_bytes}B），换源")
                continue
            out.write_bytes(data)
            print(f"  [ok] {name} -> {out}（{len(data) / 1e6:.1f}MB）")
            return True
        except (urllib.error.URLError, TimeoutError, OSError) as e:
            print(f"  [warn] {url} 失败: {e}")
    return False


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--force", action="store_true", help="重新下载已有文件")
    args = ap.parse_args()

    ok = True
    for target in TARGETS:
        target.mkdir(parents=True, exist_ok=True)
        print(f"[{target}]")
        for name, min_bytes in FILES.items():
            if not fetch(name, min_bytes, target, args.force):
                ok = False
    if not ok:
        print(
            "\n[失败] 部分模型未拉到——检查网络/镜像；文件名以仓库实际为准"
            f"（{REPO}）。修复后重跑本脚本再构建。",
            file=sys.stderr,
        )
        return 1
    print("\n[完成] 模型就绪（安卓 assets/models + build/asr_models）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
