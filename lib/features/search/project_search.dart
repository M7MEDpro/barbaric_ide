import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

/**
 * Single match inside a file returned by [searchInProject].
 */
class SearchMatch {
  const SearchMatch({
    required this.path,
    required this.line,
    required this.column,
    required this.lineText,
    required this.matchStart,
    required this.matchLength,
  });

  final String path;
  final int line;
  final int column;
  final String lineText;
  final int matchStart;
  final int matchLength;
}

/**
 * All matches within a single file.
 */
class FileSearchGroup {
  const FileSearchGroup({required this.path, required this.matches});

  final String path;
  final List<SearchMatch> matches;
}

const _binaryExts = {
  '.png', '.jpg', '.jpeg', '.gif', '.bmp', '.ico', '.webp', '.exe', '.dll',
  '.so', '.dylib', '.o', '.obj', '.a', '.lib', '.pdb', '.zip', '.tar', '.gz',
  '.7z', '.rar', '.pdf', '.woff', '.woff2', '.ttf', '.otf', '.class', '.jar',
  '.pyc', '.mp3', '.mp4', '.wav', '.avi', '.mkv', '.db', '.sqlite',
};

List<FileSearchGroup> _searchSync(
  List<String> files,
  String query,
  bool caseSensitive,
  int maxMatches,
) {
  final needle = caseSensitive ? query : query.toLowerCase();
  final groups = <FileSearchGroup>[];
  var total = 0;

  for (final path in files) {
    if (total >= maxMatches) break;
    if (_binaryExts.contains(p.extension(path).toLowerCase())) continue;
    final file = File(path);
    if (!file.existsSync()) continue;
    try {
      final stat = file.statSync();
      if (stat.size > 1024 * 1024) continue;
      final bytes = file.readAsBytesSync();
      final probeLen = bytes.length < 1024 ? bytes.length : 1024;
      var binary = false;
      for (var i = 0; i < probeLen; i++) {
        if (bytes[i] == 0) {
          binary = true;
          break;
        }
      }
      if (binary) continue;

      final text = utf8.decode(bytes, allowMalformed: true);
      final fullHay = caseSensitive ? text : text.toLowerCase();
      if (!fullHay.contains(needle)) continue;
      final lines = text.split('\n');
      final matches = <SearchMatch>[];

      for (var i = 0; i < lines.length && total < maxMatches; i++) {
        final rawLine = lines[i].endsWith('\r') ? lines[i].substring(0, lines[i].length - 1) : lines[i];
        final hay = caseSensitive ? rawLine : rawLine.toLowerCase();
        var start = 0;
        while (total < maxMatches) {
          final idx = hay.indexOf(needle, start);
          if (idx < 0) break;
          matches.add(
            SearchMatch(
              path: path,
              line: i + 1,
              column: idx + 1,
              lineText: rawLine,
              matchStart: idx,
              matchLength: query.length,
            ),
          );
          total++;
          start = idx + needle.length;
        }
      }

      if (matches.isNotEmpty) {
        groups.add(FileSearchGroup(path: path, matches: matches));
      }
    } catch (_) {
      // Unreadable files are skipped silently.
    }
  }
  return groups;
}

/**
 * Scans [files] in a background isolate for [query], skipping binary or
 * oversized files (> 1 MB) so the UI thread stays responsive.
 */
Future<List<FileSearchGroup>> searchInProject(
  List<String> files,
  String query, {
  bool caseSensitive = false,
  int maxMatches = 500,
}) async {
  if (query.isEmpty || files.isEmpty) return const [];
  final list = List<String>.of(files, growable: false);
  return Isolate.run(() => _searchSync(list, query, caseSensitive, maxMatches));
}

/**
 * Replaces all occurrences of [query] with [replacement] across the matched
 * files and invokes [onFileUpdated] for each modified path.
 *
 * @return total number of replacements written
 */
Future<int> replaceInFiles(
  List<FileSearchGroup> groups,
  String query,
  String replacement, {
  bool caseSensitive = false,
  Future<void> Function(String path)? onFileUpdated,
}) async {
  if (query.isEmpty) return 0;
  final pattern = RegExp(RegExp.escape(query), caseSensitive: caseSensitive);
  var count = 0;

  for (final group in groups) {
    final file = File(group.path);
    if (!file.existsSync()) continue;
    try {
      final text = await file.readAsString();
      var localCount = 0;
      final updated = text.replaceAllMapped(pattern, (_) {
        localCount++;
        return replacement;
      });
      if (localCount > 0) {
        await file.writeAsString(updated);
        count += localCount;
        if (onFileUpdated != null) await onFileUpdated(group.path);
      }
    } catch (_) {}
  }
  return count;
}

/**
 * Formats a file path relative to [root] with forward slashes for display.
 */
String relativeDisplayPath(String root, String filePath) {
  return p.relative(filePath, from: root).replaceAll('\\', '/');
}
