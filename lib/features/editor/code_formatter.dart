import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:simple_ide/features/runner/languages.dart';

/**
 * Outcome of formatting a file via an external host formatter.
 */
class FormatResult {
  const FormatResult({required this.ok, required this.message});

  final bool ok;
  final String message;
}

/**
 * Delegates formatting of saved source files to installed host formatters
 * (`dart format`, `clang-format`, `ruff`/`black`, `prettier`, `gofmt`, `rustfmt`).
 */
abstract final class CodeFormatter {
  /**
   * Returns candidate command invocations (program + args) for [path], in
   * preference order, or empty if no built-in formatter is mapped.
   */
  static List<List<String>> commandsFor(String path) {
    switch (languageFor(path).id) {
      case 'dart':
        return [
          ['dart', 'format', path],
        ];
      case 'c':
      case 'cpp':
        return [
          ['clang-format', '-i', path],
        ];
      case 'python':
        return [
          ['ruff', 'format', path],
          ['black', '-q', path],
        ];
      case 'javascript':
      case 'typescript':
      case 'json':
      case 'html':
      case 'css':
        return [
          ['prettier', '--write', path],
        ];
      case 'go':
        return [
          ['gofmt', '-w', path],
        ];
      case 'rust':
        return [
          ['rustfmt', path],
        ];
      default:
        return const [];
    }
  }

  /**
   * Runs the host formatter in-place on [path].
   */
  static Future<FormatResult> formatFile(
    String path, {
    Map<String, String> extraEnv = const {},
  }) async {
    final candidates = commandsFor(path);
    if (candidates.isEmpty) {
      return FormatResult(ok: false, message: 'No formatter configured for ${languageFor(path).name}');
    }
    final env = extraEnv.isEmpty ? null : extraEnv;
    String? lastErr;
    for (final cmd in candidates) {
      try {
        final r = await Process.run(
          cmd.first,
          cmd.sublist(1),
          workingDirectory: p.dirname(path),
          environment: env,
          runInShell: Platform.isWindows,
        ).timeout(const Duration(seconds: 8));
        if (r.exitCode == 0) {
          return FormatResult(ok: true, message: 'Formatted with ${cmd.first}');
        }
        final err = '${r.stderr}'.trim();
        lastErr = err.isEmpty ? '${cmd.first} exited with code ${r.exitCode}' : err.split('\n').first.trim();
      } catch (e) {
        lastErr = '${cmd.first} not found on PATH';
      }
    }
    return FormatResult(ok: false, message: lastErr ?? 'Formatter unavailable');
  }
}
