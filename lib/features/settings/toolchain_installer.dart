import 'dart:io';

import 'package:path/path.dart' as p;

/**
 * Installation recipe for a compiler, runtime, SDK, or CLI tool on Windows.
 */
class ToolchainInstallSpec {
  const ToolchainInstallSpec({
    required this.id,
    required this.name,
    required this.command,
    required this.summary,
    this.wingetId,
    this.isFlutterScript = false,
  });

  final String id;
  final String name;
  final String command;
  final String summary;
  final String? wingetId;
  final bool isFlutterScript;

  String get sourceLabel => isFlutterScript ? 'Official Flutter stable release' : 'winget · $wingetId';
}

/**
 * Resolves verified Windows installation commands and discovers newly added
 * PATH directories after installation so the IDE detects tools immediately.
 */
abstract final class ToolchainInstaller {
  static const _winlibsSpec = ToolchainInstallSpec(
    id: 'winlibs',
    name: 'GCC / G++ (WinLibs MinGW-w64)',
    command: 'gcc',
    summary: 'Installs GCC, G++, and MinGW-w64 UCRT C/C++ compilers.',
    wingetId: 'BrechtSanders.WinLibs.POSIX.UCRT',
  );

  static const _specsByCommand = <String, ToolchainInstallSpec>{
    'gcc': _winlibsSpec,
    'g++': _winlibsSpec,
    'python': ToolchainInstallSpec(
      id: 'python',
      name: 'Python 3.13',
      command: 'python',
      summary: 'Installs Python 3.13 and pip.',
      wingetId: 'Python.Python.3.13',
    ),
    'java': ToolchainInstallSpec(
      id: 'java',
      name: 'Java JDK 21 (Temurin)',
      command: 'java',
      summary: 'Installs Eclipse Temurin OpenJDK 21.',
      wingetId: 'EclipseAdoptium.Temurin.21.JDK',
    ),
    'node': ToolchainInstallSpec(
      id: 'node',
      name: 'Node.js LTS',
      command: 'node',
      summary: 'Installs Node.js LTS and npm.',
      wingetId: 'OpenJS.NodeJS.LTS',
    ),
    'dart': ToolchainInstallSpec(
      id: 'dart',
      name: 'Dart SDK',
      command: 'dart',
      summary: 'Installs the standalone Dart SDK.',
      wingetId: 'Google.DartSDK',
    ),
    'flutter': ToolchainInstallSpec(
      id: 'flutter',
      name: 'Flutter SDK (Stable)',
      command: 'flutter',
      summary: 'Downloads the official Flutter Windows stable archive into %USERPROFILE%\\flutter and adds it to User PATH.',
      isFlutterScript: true,
    ),
    'go': ToolchainInstallSpec(
      id: 'go',
      name: 'Go',
      command: 'go',
      summary: 'Installs the Go programming language toolchain.',
      wingetId: 'GoLang.Go',
    ),
    'rustc': ToolchainInstallSpec(
      id: 'rust',
      name: 'Rust (rustup)',
      command: 'rustc',
      summary: 'Installs rustup, rustc, and Cargo.',
      wingetId: 'Rustlang.Rustup',
    ),
    'git': ToolchainInstallSpec(
      id: 'git',
      name: 'Git for Windows',
      command: 'git',
      summary: 'Installs Git CLI and credential manager.',
      wingetId: 'Git.Git',
    ),
  };

  /**
   * Returns the installation recipe for [command] (e.g. `python`, `flutter`,
   * `gcc`, `dart`, `git`), or null if unsupported.
   */
  static ToolchainInstallSpec? specFor(String command) => _specsByCommand[command];

  static const String _flutterInstallScript = r'''
$ErrorActionPreference = 'Stop'
$metaUrl = 'https://storage.googleapis.com/flutter_infra_release/releases/releases_windows.json'
Write-Host 'Fetching Flutter Windows release manifest...'
$meta = Invoke-RestMethod -Uri $metaUrl
$stableHash = $meta.current_release.stable
$rel = $meta.releases | Where-Object { $_.hash -eq $stableHash } | Select-Object -First 1
if (-not $rel) { throw 'Could not resolve latest stable Flutter release.' }
$url = "$($meta.base_url)/$($rel.archive)"
$zip = Join-Path $env:TEMP 'flutter_windows_stable.zip'
Write-Host "Downloading Flutter $($rel.version) from $url ..."
& curl.exe -L --fail --silent --show-error -o $zip $url
if ($LASTEXITCODE -ne 0) { throw "Download failed with exit code $LASTEXITCODE" }
Write-Host "Extracting to $env:USERPROFILE\flutter ..."
& tar.exe -xf $zip -C $env:USERPROFILE
if ($LASTEXITCODE -ne 0) { throw "Extraction failed with exit code $LASTEXITCODE" }
Remove-Item -Force $zip -ErrorAction SilentlyContinue
$binDir = Join-Path $env:USERPROFILE 'flutter\bin'
$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
$parts = @()
if ($userPath) { $parts = $userPath -split ';' | Where-Object { $_.Trim() -ne '' } }
if (-not ($parts | Where-Object { $_.TrimEnd('\').ToLower() -eq $binDir.ToLower() })) {
  $next = (@($parts) + $binDir) -join ';'
  [Environment]::SetEnvironmentVariable('Path', $next, 'User')
  Write-Host "Added $binDir to User PATH."
}
Write-Host "Flutter SDK installed at $binDir"
''';

  /**
   * Builds the Windows executable and argument list that installs [spec].
   */
  static ({String executable, List<String> arguments}) buildCommand(ToolchainInstallSpec spec) {
    if (spec.isFlutterScript) {
      return (
        executable: 'powershell',
        arguments: ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', _flutterInstallScript],
      );
    }
    return (
      executable: 'winget',
      arguments: [
        'install',
        '--id',
        spec.wingetId!,
        '-e',
        '--accept-package-agreements',
        '--accept-source-agreements',
      ],
    );
  }

  /**
   * Reads Machine + User Windows `Path` entries and checks common SDK folders
   * so tools installed during the current IDE session work immediately without
   * restarting the app.
   */
  static Future<List<String>> discoverFreshPathEntries(List<String> currentExtra) async {
    if (!Platform.isWindows) return const [];
    final candidates = <String>[];
    try {
      final res = await Process.run(
        'powershell',
        ['-NoProfile', '-Command', "[Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')"],
      ).timeout(const Duration(seconds: 8));
      if (res.exitCode == 0) {
        for (final entry in '${res.stdout}'.split(';')) {
          final clean = entry.trim().replaceAll('"', '');
          if (clean.isNotEmpty) candidates.add(clean);
        }
      }
    } catch (_) {}

    final home = Platform.environment['USERPROFILE'];
    final localAppData = Platform.environment['LOCALAPPDATA'];
    if (home != null) {
      candidates.add(p.join(home, 'flutter', 'bin'));
      candidates.add(p.join(home, '.cargo', 'bin'));
    }
    if (localAppData != null) {
      candidates.add(p.join(localAppData, 'Microsoft', 'WinGet', 'Links'));
    }

    final existing = <String>{
      for (final item in (Platform.environment['PATH'] ?? '').split(';'))
        if (item.trim().isNotEmpty) p.normalize(item.trim()).toLowerCase(),
      for (final item in currentExtra)
        if (item.trim().isNotEmpty) p.normalize(item.trim()).toLowerCase(),
    };

    final fresh = <String>[];
    final seenFresh = <String>{};
    for (final dir in candidates) {
      final norm = p.normalize(dir);
      final key = norm.toLowerCase();
      if (existing.contains(key) || !seenFresh.add(key)) continue;
      if (Directory(norm).existsSync()) fresh.add(norm);
    }
    return fresh;
  }
}
