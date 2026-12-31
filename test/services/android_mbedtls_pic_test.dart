import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 837 CI：Android libmpv 链接 mbedtls 静态库必须带 -fPIC。
///
/// 上游 mpv-android 的 `scripts/mbedtls.sh` 调 `make no_test` 未定义
/// `SHARED`，mbedtls 的 library/Makefile 只在 `ifdef SHARED` 时加
/// `-fPIC -fpic`。结果 ssl_tls13_keys.o 带非 PIC 重定位：
///   relocation R_AARCH64_ADR_PREL_PG_HI21 cannot be used against
///   symbol 'mbedtls_ssl_tls13_labels'; recompile with -fPIC
/// 链接 libmpv.so 直接失败。
///
/// build_android.sh 必须在构建前 patch mbedtls.sh 注入
/// `CFLAGS="-fPIC -O2"`，并在 patch 失败时 die。
void main() {
  final script =
      File('scripts/mpv/build_android.sh').readAsStringSync();

  test('patch mbedtls.sh 注入 -fPIC', () {
    expect(script, contains('CFLAGS="-fPIC -O2"'));
    expect(
      script,
      contains(r'make -j\$cores no_test/make -j$cores no_test CFLAGS="-fPIC -O2"'),
      reason: 'sed 必须把 mbedtls.sh 的 make no_test 改成带 -fPIC',
    );
  });

  test('patch 后断言 -fPIC 已生效，结构变化会 die', () {
    expect(script, contains('mbedtls.sh 结构已变，-fPIC 注入失败'));
    expect(script, contains('mbedtls.sh 未注入 -fPIC'));
  });
}
