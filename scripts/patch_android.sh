#!/usr/bin/env bash
set -euo pipefail

MANIFEST=android/app/src/main/AndroidManifest.xml

# ===== 1. AndroidManifest：权限 + usesCleartextTraffic =====
python3 - "$MANIFEST" <<'PYEOF'
import sys
manifest = sys.argv[1]
perms = [
    '    <uses-permission android:name="android.permission.INTERNET" />',
    '    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />',
    '    <uses-permission android:name="android.permission.RECORD_AUDIO" />',
    '    <uses-permission android:name="android.permission.CAMERA" />',
    '    <uses-permission android:name="android.permission.READ_MEDIA_IMAGES" />',
    '    <uses-permission android:name="android.permission.WAKE_LOCK" />',
]
with open(manifest) as f:
    content = f.read()
idx = content.find('>')
if idx == -1:
    sys.exit('manifest 根标签格式异常')
insert_at = idx + 1
if '<uses-permission android:name="android.permission.INTERNET"' not in content:
    content = content[:insert_at] + '\n' + '\n'.join(perms) + content[insert_at:]
app_idx = content.find('<application')
if app_idx != -1 and 'usesCleartextTraffic' not in content:
    if content.find('>', app_idx) != -1:
        attr_insert = app_idx + len('<application')
        content = content[:attr_insert] + ' android:usesCleartextTraffic="true"' + content[attr_insert:]
with open(manifest, 'w') as f:
    f.write(content)
print('manifest 补丁完成')
PYEOF

# ===== 2. gradle.properties：抑制 metadata + 关 R8 相关 =====
python3 - <<'PYEOF'
import os
gp = 'android/gradle.properties'
if os.path.exists(gp):
    with open(gp) as f:
        txt = f.read()
    add = []
    if 'suppressUnsupportedCompileSdk' not in txt:
        add.append('android.suppressUnsupportedCompileSdk=36')
    if 'android.enableR8.fullMode' not in txt:
        add.append('android.enableR8.fullMode=false')
    if add:
        with open(gp, 'a') as f:
            f.write('\n' + '\n'.join(add) + '\n')
        print('gradle.properties 已追加:', add)
PYEOF

# ===== 3. app 模块：compileSdk/minSdk + release 关闭 minify =====
python3 - <<'PYEOF'
import glob, re

def patch_app(path):
    is_kts = path.endswith('.kts')
    with open(path) as f:
        t = f.read()
    changed = False

    def rep(pat, repl):
        nonlocal t, changed
        t2 = re.sub(pat, repl, t)
        if t2 != t:
            t, changed = t2, True

    # applicationId（flutter create 生成的可能是 com.himi.himi_syncwatch，需统一）
    rep(r'applicationId\s*=\s*"[^"]*"', 'applicationId = "com.himi.syncwatch"')
    # namespace 必须与仓库 Kotlin 包名一致：manifest 里的 `.MainActivity`
    # 是相对 namespace 解析的。flutter create 生成的模板是
    # com.himi.himi_syncwatch，若不同步就会绑到模板那个空 MainActivity，
    # 仓库实现（含 com.himi/dolby_vision 通道注册）永远不生效，
    # 真机上 DV 探测报 MissingPluginException。
    rep(r'namespace\s*=\s*"[^"]*"', 'namespace = "com.himi.syncwatch"')
    # compileSdk / minSdk（minSdk 26：erika_flutter 要求 Android 8.0）
    rep(r'compileSdk\s*=\s*flutter\.compileSdkVersion', 'compileSdk = 36')
    rep(r'minSdk\s*=\s*flutter\.minSdkVersion', 'minSdk = 26')
    # 兜底：无论当前值，强制 release 关闭 minify/shrink
    if is_kts:
        rep(r'isMinifyEnabled\s*=\s*true', 'isMinifyEnabled = false')
        rep(r'isShrinkResources\s*=\s*true', 'isShrinkResources = false')
        disable_block = ['isMinifyEnabled = false', 'isShrinkResources = false']
    else:
        rep(r'minifyEnabled\s+true', 'minifyEnabled false')
        rep(r'shrinkResources\s+true', 'shrinkResources false')
        disable_block = ['minifyEnabled false', 'shrinkResources false']

    # 若 release 块中尚无关闭语句，则在 release { 行后插入
    missing = [l for l in disable_block if l not in t]
    if missing and 'release {' in t:
        anchor = 'release {'
        pos = t.find(anchor)
        line_end = t.find('\n', pos)
        if line_end == -1:
            line_end = len(t)
        # 计算 release 行的缩进
        line_start = t.rfind('\n', 0, pos) + 1
        indent = t[line_start:pos]
        inner = '\n' + indent + '    ' + ('\n' + indent + '    ').join(missing)
        t = t[:line_end] + inner + t[line_end:]
        changed = True

    # 709：注入 TV/手机 flavor（幂等）——phone=arm64+Impeller、
    # tv=32+64+Impeller 关（回落 Skia）。仓库 build.gradle 被 flutter create
    # 模板覆盖后靠这里补回，Manifest 的 ${enableImpeller} 占位符由它解析。
    if 'flavorDimensions' not in t and 'flavorDimensions' not in t.replace(' ', ''):
        flavor_groovy = '''
    # [himi] 709 TV/手机分离：phone=arm64+Impeller开；tv=32+64+Impeller关(Skia)
    # [himi] 711 abiFilters 条件化：--split-per-abi 的 splits.abi 与
    # ndk.abiFilters 互斥（AGP Conflicting configuration 报错），split 时
    # 改由 flutter 的 --target-platform 控制 ABI。
    flavorDimensions = ["edition"]
    productFlavors {
        phone {
            dimension "edition"
            manifestPlaceholders = [enableImpeller: "true"]
            if (!project.hasProperty("split-per-abi")) {
                ndk { abiFilters "arm64-v8a" }
            }
        }
        tv {
            dimension "edition"
            manifestPlaceholders = [enableImpeller: "false"]
            if (!project.hasProperty("split-per-abi")) {
                ndk { abiFilters "armeabi-v7a", "arm64-v8a" }
            }
        }
    }
'''
        flavor_kts = '''
    // [himi] 709 TV/手机分离：phone=arm64+Impeller开；tv=32+64+Impeller关(Skia)
    // [himi] 711 abiFilters 条件化：split-per-abi 时禁用（splits 互斥）
    flavorDimensions += "edition"
    productFlavors {
        create("phone") {
            dimension = "edition"
            manifestPlaceholders["enableImpeller"] = "true"
            if (!project.hasProperty("split-per-abi")) {
                ndk { abiFilters += listOf("arm64-v8a") }
            }
        }
        create("tv") {
            dimension = "edition"
            manifestPlaceholders["enableImpeller"] = "false"
            if (!project.hasProperty("split-per-abi")) {
                ndk { abiFilters += listOf("armeabi-v7a", "arm64-v8a") }
            }
        }
    }
'''
        flavor = flavor_kts if is_kts else flavor_groovy
        # 插到 buildTypes { 之前（defaultConfig 之后）
        anchor = 'buildTypes {'
        pos = t.find(anchor)
        if pos == -1:
            print(f'{path}: 未找到 buildTypes 锚点，flavor 注入跳过', file=sys.stderr)
        else:
            line_start = t.rfind('\n', 0, pos) + 1
            indent = t[line_start:pos]
            block = '\n'.join((indent + ln if ln.strip() else ln) for ln in flavor.strip('\n').split('\n'))
            t = t[:line_start] + block + '\n' + t[line_start:]
            changed = True

    with open(path, 'w') as f:
        f.write(t)
    print(f'{path}: {"已修改" if changed else "no-op"}')

for g in glob.glob('android/app/build.gradle*'):
    patch_app(g)
PYEOF

# ===== 4. 根 build 文件：强制所有 subproject compileSdk 36 并关 minify =====
python3 - <<'PYEOF'
import glob, os
marker = '// [himi] force compileSdk'
target = None
for g in glob.glob('android/build.gradle*'):
    target = g
    break
if not target:
    print('未找到根 build.gradle 文件')
    raise SystemExit(0)

with open(target) as f:
    t = f.read()

if marker in t:
    print('根 build 已包含覆盖，跳过')
else:
    is_kts = target.endswith('.kts')
    if is_kts:
        # .kts 的 compileSdk 由 Gradle init script 统一强制（避免 afterEvaluate 与 evaluationDependsOn 冲突）
        print(f'{target}: 跳过 .kts root patch（使用 init script）')
    else:
        block = (
            marker + '\n'
            'subprojects {\n'
            '    afterEvaluate { project ->\n'
            '        if (project.hasProperty("android")) {\n'
            '            project.android {\n'
            '                compileSdkVersion 36\n'
            '            }\n'
            '        }\n'
            '    }\n'
            '}\n'
        )
        with open(target, 'a') as f:
            f.write('\n' + block)
        print(f'{target}: 已追加 subprojects compileSdk=36 覆盖')

print('=== 根 build.gradle 尾部 ===')
with open(target) as f:
    print(f.read())
PYEOF

echo "=== Android 补丁全部完成 ==="

# ===== 5. Gradle init script：强制所有 android 子项目 compileSdk=36 =====
INIT_DIR="$HOME/.gradle/init.d"
mkdir -p "$INIT_DIR"
cat > "$INIT_DIR/force-compilesdk.gradle.kts" <<'INITEOF'
allprojects {
    afterEvaluate {
        extensions.findByName("android")?.let { ext ->
            try {
                ext.javaClass.getMethod("compileSdkVersion", Int::class.java)
                    .invoke(ext, 36)
            } catch (_: Throwable) {}
        }
    }
}
INITEOF
echo "已写入 Gradle init script: $INIT_DIR/force-compilesdk.gradle.kts"
cat "$INIT_DIR/force-compilesdk.gradle.kts"
