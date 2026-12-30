import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';

const _dylibName = 'libamusic_engine.dylib';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) {
      return;
    }

    final codeConfig = input.config.code;
    // Apple platforms use this build hook; Android, Windows, and Linux still
    // build the Rust crate through their existing platform build scripts.
    final os = codeConfig.targetOS;
    if (os != OS.iOS && os != OS.macOS) {
      return;
    }

    final target = _rustTarget(codeConfig);
    final crateDir = input.packageRoot.resolve('rust/');
    final manifestPath = crateDir.resolve('Cargo.toml').toFilePath();
    final targetDir = crateDir.resolve('target/').toFilePath();
    final home = Platform.environment['HOME'] ?? '';
    final pathEnv = [
      if (home.isNotEmpty) '$home/.cargo/bin',
      '/opt/homebrew/bin',
      '/usr/local/bin',
      Platform.environment['PATH'] ?? '',
    ].where((p) => p.isNotEmpty).join(':');

    final env = <String, String>{
      ...Platform.environment,
      'PATH': pathEnv,
      'CARGO_TARGET_DIR': targetDir,
      if (os == OS.iOS)
        'IPHONEOS_DEPLOYMENT_TARGET': _formatVersion(
          codeConfig.iOS.deploymentVersion,
        )
      else
        'MACOSX_DEPLOYMENT_TARGET': _formatVersion(
          codeConfig.macOS.deploymentVersion,
        ),
    };

    final cargo = await _findExecutable('cargo', env);
    if (cargo == null) {
      throw ProcessException(
        'cargo',
        const [],
        'cargo not found. Install Rust from https://rustup.rs',
      );
    }

    final rustup = await _findExecutable('rustup', env);
    if (rustup != null) {
      final installed = await Process.run(
        rustup,
        const ['target', 'list', '--installed'],
        environment: env,
      );
      if (installed.exitCode == 0) {
        final targets = installed.stdout
            .toString()
            .split('\n')
            .map((line) => line.trim());
        if (!targets.contains(target)) {
          throw ProcessException(
            'rustup',
            ['target', 'add', target],
            'Rust target $target is missing. Run: rustup target add $target',
          );
        }
      }
    }

    final result = await Process.run(
      cargo,
      [
        'build',
        '--release',
        '--manifest-path',
        manifestPath,
        '--target',
        target,
      ],
      environment: env,
    );
    if (result.exitCode != 0) {
      throw ProcessException(
        cargo,
        ['build', '--release', '--manifest-path', manifestPath, '--target', target],
        '${result.stdout}\n${result.stderr}'.trim(),
        result.exitCode,
      );
    }

    final builtDylib = File(
      crateDir.resolve('target/$target/release/$_dylibName').toFilePath(),
    );
    if (!await builtDylib.exists()) {
      throw FileSystemException(
        'Expected Rust dylib not found after cargo build',
        builtDylib.path,
      );
    }

    // Copy into the hook output directory as libamusic_engine.dylib so Flutter
    // packages it as amusic_engine.framework/amusic_engine, matching
    // AmusicNative.openDefault().
    final outFile = File.fromUri(input.outputDirectory.resolve(_dylibName));
    await outFile.parent.create(recursive: true);
    await builtDylib.copy(outFile.path);

    _addDependencies(crateDir, output);

    output.assets.code.add(
      CodeAsset(
        package: input.packageName,
        name: _dylibName,
        file: outFile.uri,
        linkMode: DynamicLoadingBundled(),
      ),
    );
  });
}

String _formatVersion(AppleVersion version) =>
    '${version.major}.${version.minor}';

String _rustTarget(CodeConfig codeConfig) {
  final arch = codeConfig.targetArchitecture;
  if (codeConfig.targetOS == OS.macOS) {
    if (arch == Architecture.arm64) return 'aarch64-apple-darwin';
    if (arch == Architecture.x64) return 'x86_64-apple-darwin';
    throw UnsupportedError('Unsupported macOS target: $arch');
  }
  final sdk = codeConfig.iOS.targetSdk;
  if (sdk == IOSSdk.iPhoneOS && arch == Architecture.arm64) {
    return 'aarch64-apple-ios';
  }
  if (sdk == IOSSdk.iPhoneSimulator && arch == Architecture.arm64) {
    return 'aarch64-apple-ios-sim';
  }
  if (sdk == IOSSdk.iPhoneSimulator && arch == Architecture.x64) {
    return 'x86_64-apple-ios';
  }
  throw UnsupportedError('Unsupported iOS target: $sdk / $arch');
}

Future<String?> _findExecutable(String name, Map<String, String> env) async {
  final dirs = (env['PATH'] ?? '').split(':').where((p) => p.isNotEmpty);
  for (final dir in dirs) {
    final file = File('$dir/$name');
    if (await file.exists()) {
      return file.path;
    }
  }
  return null;
}

void _addDependencies(Uri crateDir, BuildOutputBuilder output) {
  for (final file in const ['Cargo.toml', 'Cargo.lock', 'build.rs']) {
    final uri = crateDir.resolve(file);
    if (File.fromUri(uri).existsSync()) {
      output.dependencies.add(uri);
    }
  }
  for (final dirName in const ['src', 'include']) {
    final dir = Directory.fromUri(crateDir.resolve('$dirName/'));
    if (!dir.existsSync()) continue;
    for (final entity in dir.listSync(recursive: true, followLinks: false)) {
      if (entity is File) {
        output.dependencies.add(entity.uri);
      }
    }
  }
}
