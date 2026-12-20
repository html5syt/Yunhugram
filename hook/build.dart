import 'dart:convert';
import 'dart:io';
import 'package:hooks/hooks.dart';
import 'package:code_assets/code_assets.dart';
import 'package:native_toolchain_rust/native_toolchain_rust.dart';

/// 准备并打包 yhlib；本机非默认 Rust 目录由忽略的设置文件提供。
Future<void> main(List<String> args) async {
  await build(args, (input, output) async {
    final settings = File.fromUri(
      input.packageRoot.resolve('.dart_tool/yhlib_environment.json'),
    );
    final environment = <String, String>{};
    if (settings.existsSync()) {
      final data =
          jsonDecode(settings.readAsStringSync()) as Map<String, dynamic>;
      for (final key in ['CARGO_HOME', 'RUSTUP_HOME']) {
        if (data[key] is String) environment[key] = data[key] as String;
      }
      output.dependencies.add(settings.uri);
    }
    if (input.config.code.targetOS == OS.android) {
      // Android 15+ 的 16 KB 内存页设备需要共享库按 16 KB 对齐；
      // 同时静态链接 C++ 运行库，避免运行期找不到未随包分发的 libc++_shared.so。
      environment['CXXSTDLIB'] = 'c++_static';
      environment['RUSTFLAGS'] =
          '-C link-arg=-Wl,-z,max-page-size=16384 '
          '-C link-arg=-lc++abi '
          '-C link-arg=-Wl,--exclude-libs,libc++_static.a '
          '-C link-arg=-Wl,--exclude-libs,libc++abi.a';
    } else if (input.config.code.targetOS == OS.iOS) {
      environment['IPHONEOS_DEPLOYMENT_TARGET'] = '13.0';
    } else if (input.config.code.targetOS == OS.macOS) {
      environment['MACOSX_DEPLOYMENT_TARGET'] = '10.15';
    }
    await RustBuilder(
      assetName: 'core/bindings.dart',
      extraCargoBuildArgs: const ['--locked', '--jobs', '4'],
      extraCargoEnvironmentVariables: environment,
    ).run(input: input, output: output);
  });
}
