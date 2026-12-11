import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:simple_ide/features/runner/languages.dart';

/**
 * Template kind shown in the JetBrains-style New File popup.
 */
class NewFileKind {
  const NewFileKind({
    required this.id,
    required this.label,
    required this.badgePath,
    required this.extHint,
    this.langId,
    this.supportsNamespace = false,
    this.supportsGuard = false,
    this.isCppClass = false,
    this.isDirectory = false,
  });

  final String id;
  final String label;
  final String badgePath;
  final String extHint;
  final String? langId;
  final bool supportsNamespace;
  final bool supportsGuard;
  final bool isCppClass;
  final bool isDirectory;
}

/**
 * Planned filesystem entry generated from a [NewFileKind] template.
 */
typedef PlannedFile = ({String relPath, String content, bool isDir});

const List<NewFileKind> allNewFileKinds = [
  NewFileKind(
    id: 'cpp_class',
    label: 'C++ Class',
    badgePath: 'x.cpp',
    extHint: '.h + .cpp',
    langId: 'cpp',
    supportsNamespace: true,
    supportsGuard: true,
    isCppClass: true,
  ),
  NewFileKind(
    id: 'cpp_header',
    label: 'C++ Header',
    badgePath: 'x.hpp',
    extHint: '.h',
    langId: 'cpp',
    supportsNamespace: true,
    supportsGuard: true,
  ),
  NewFileKind(
    id: 'cpp_source',
    label: 'C++ Source',
    badgePath: 'x.cpp',
    extHint: '.cpp',
    langId: 'cpp',
    supportsNamespace: true,
  ),
  NewFileKind(
    id: 'cpp_namespace',
    label: 'C++ Namespace',
    badgePath: 'x.hpp',
    extHint: '.h',
    langId: 'cpp',
    supportsNamespace: true,
    supportsGuard: true,
  ),
  NewFileKind(id: 'c_source', label: 'C Source', badgePath: 'x.c', extHint: '.c', langId: 'c'),
  NewFileKind(id: 'c_header', label: 'C Header', badgePath: 'x.h', extHint: '.h', langId: 'c'),
  NewFileKind(id: 'py_file', label: 'Python File', badgePath: 'x.py', extHint: '.py', langId: 'python'),
  NewFileKind(id: 'py_script', label: 'Python Script', badgePath: 'x.py', extHint: '.py', langId: 'python'),
  NewFileKind(id: 'py_pkg', label: 'Python Package', badgePath: 'x.py', extHint: '__init__.py', langId: 'python'),
  NewFileKind(id: 'java_class', label: 'Java Class', badgePath: 'x.java', extHint: '.java', langId: 'java'),
  NewFileKind(id: 'java_interface', label: 'Java Interface', badgePath: 'x.java', extHint: '.java', langId: 'java'),
  NewFileKind(id: 'java_record', label: 'Java Record', badgePath: 'x.java', extHint: '.java', langId: 'java'),
  NewFileKind(id: 'java_enum', label: 'Java Enum', badgePath: 'x.java', extHint: '.java', langId: 'java'),
  NewFileKind(id: 'dart_file', label: 'Dart File', badgePath: 'x.dart', extHint: '.dart', langId: 'dart'),
  NewFileKind(id: 'dart_class', label: 'Dart Class', badgePath: 'x.dart', extHint: '.dart', langId: 'dart'),
  NewFileKind(id: 'flutter_stateless', label: 'Flutter StatelessWidget', badgePath: 'x.dart', extHint: '.dart', langId: 'dart'),
  NewFileKind(id: 'flutter_stateful', label: 'Flutter StatefulWidget', badgePath: 'x.dart', extHint: '.dart', langId: 'dart'),
  NewFileKind(id: 'js_file', label: 'JavaScript File', badgePath: 'x.js', extHint: '.js', langId: 'javascript'),
  NewFileKind(id: 'ts_file', label: 'TypeScript File', badgePath: 'x.ts', extHint: '.ts', langId: 'typescript'),
  NewFileKind(id: 'html_file', label: 'HTML File', badgePath: 'x.html', extHint: '.html', langId: 'html'),
  NewFileKind(id: 'css_file', label: 'CSS File', badgePath: 'x.css', extHint: '.css', langId: 'css'),
  NewFileKind(id: 'json_file', label: 'JSON File', badgePath: 'x.json', extHint: '.json', langId: 'json'),
  NewFileKind(id: 'md_file', label: 'Markdown File', badgePath: 'x.md', extHint: '.md', langId: 'markdown'),
  NewFileKind(id: 'go_file', label: 'Go File', badgePath: 'x.go', extHint: '.go', langId: 'go'),
  NewFileKind(id: 'rust_mod', label: 'Rust File', badgePath: 'x.rs', extHint: '.rs', langId: 'rust'),
  NewFileKind(id: 'directory', label: 'Directory', badgePath: 'dir', extHint: 'dir', isDirectory: true),
  NewFileKind(id: 'empty', label: 'Empty File', badgePath: 'x.txt', extHint: 'any'),
];

/**
 * Infers the dominant language id for a workspace/directory from its files
 * and the currently active document.
 */
String? detectProjectLanguage(String dir, {String? activeFilePath, List<String> workspaceFiles = const []}) {
  if (activeFilePath != null) {
    final lang = languageFor(activeFilePath);
    if (lang.id != 'plaintext') return lang.id;
  }
  final counts = <String, int>{};
  final candidates = workspaceFiles.isNotEmpty
      ? workspaceFiles
      : (Directory(dir).existsSync()
          ? Directory(dir).listSync(followLinks: false).whereType<File>().map((f) => f.path).toList()
          : const <String>[]);
  for (final f in candidates.take(200)) {
    final id = languageFor(f).id;
    if (id != 'plaintext') counts[id] = (counts[id] ?? 0) + 1;
  }
  if (counts.isEmpty) return null;
  return (counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
}

/**
 * Orders [allNewFileKinds] so templates for [projectLangId] appear first,
 * followed by Directory and Empty File, then the remaining templates.
 */
List<NewFileKind> orderedKindsFor(String? projectLangId) {
  if (projectLangId == null) return allNewFileKinds;
  final primary = allNewFileKinds.where((k) => k.langId == projectLangId);
  final general = allNewFileKinds.where((k) => k.id == 'directory' || k.id == 'empty');
  final rest = allNewFileKinds.where((k) => k.langId != projectLangId && k.id != 'directory' && k.id != 'empty');
  return [...primary, ...general, ...rest];
}

String _toSnakeCase(String name) {
  final step1 = name.replaceAllMapped(RegExp(r'([A-Z]+)([A-Z][a-z])'), (m) => '${m[1]}_${m[2]}');
  final step2 = step1.replaceAllMapped(RegExp(r'([a-z0-9])([A-Z])'), (m) => '${m[1]}_${m[2]}');
  return step2.toLowerCase();
}

String _toPascalCase(String name) {
  final parts = name.split(RegExp(r'[_\-\s]+')).where((s) => s.isNotEmpty).toList();
  if (parts.isEmpty) return 'Example';
  return parts.map((s) => s[0].toUpperCase() + s.substring(1)).join();
}

String _headerGuard(String relHeaderPath) {
  final leaf = p.posix.basename(relHeaderPath);
  final sanitized = leaf.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '_');
  return sanitized.isEmpty ? 'HEADER_H' : sanitized;
}

String _wrapHeaderGuard(String relHeaderPath, String body, {required bool usePragmaOnce}) {
  if (usePragmaOnce) return '#pragma once\n\n$body';
  final guard = _headerGuard(relHeaderPath);
  final trimmed = body.endsWith('\n') ? body : '$body\n';
  return '#ifndef $guard\n#define $guard\n\n$trimmed\n#endif // $guard\n';
}

({String subDir, String packageName, String typeName, String fileName}) _parseJavaTarget(String normalized) {
  if (!normalized.contains('/') && normalized.contains('.') && !normalized.endsWith('.java')) {
    final segments = normalized.split('.').where((s) => s.isNotEmpty).toList();
    if (segments.length > 1) {
      final cls = segments.last;
      final pkgParts = segments.sublist(0, segments.length - 1);
      return (
        subDir: pkgParts.join('/'),
        packageName: pkgParts.join('.'),
        typeName: cls,
        fileName: '$cls.java',
      );
    }
  }
  final dir = p.posix.dirname(normalized);
  final leaf = p.posix.basename(normalized);
  final cls = p.posix.basenameWithoutExtension(leaf);
  final fileName = p.posix.extension(leaf).isEmpty ? '$leaf.java' : leaf;
  return (
    subDir: dir == '.' ? '' : dir,
    packageName: dir == '.' ? '' : dir.replaceAll('/', '.'),
    typeName: cls,
    fileName: fileName,
  );
}

String _joinRel(String subDir, String fileName) => subDir.isEmpty ? fileName : p.join(subDir, fileName);

/**
 * Computes the relative file paths and contents to generate for [kind].
 *
 * Supports nested subpaths (e.g. `entities/Player`) across all templates,
 * Java dot-package names (e.g. `com.app.User`), C++ header guard mode
 * (`#pragma once` vs `#ifndef`), and Directory creation.
 *
 * @param kind           chosen template kind
 * @param rawName        name or subpath entered by the user
 * @param namespace      optional C++ namespace (e.g. `app::core`)
 * @param headerExt      `.h` or `.hpp` for C++ class/header
 * @param createPair     whether `C++ Class` also creates a `.cpp` file
 * @param usePragmaOnce  whether C++ headers emit `#pragma once` instead of `#ifndef`
 * @return list of planned files/directories; first item is opened in editor
 */
List<PlannedFile> planNewFiles({
  required NewFileKind kind,
  required String rawName,
  String namespace = '',
  String headerExt = '.h',
  bool createPair = true,
  bool usePragmaOnce = true,
}) {
  final normalized = rawName.trim().replaceAll('\\', '/').replaceAll(RegExp(r'^/+|/+$'), '');
  final dirPosix = p.posix.dirname(normalized);
  final subDir = dirPosix == '.' ? '' : dirPosix.replaceAll('/', Platform.pathSeparator);
  final leaf = p.posix.basename(normalized);
  final base = p.posix.basenameWithoutExtension(leaf);
  final ns = namespace.trim();

  String wrapNs(String body) {
    if (ns.isEmpty) return body;
    return 'namespace $ns {\n\n$body\n} // namespace $ns\n';
  }

  switch (kind.id) {
    case 'directory':
      final dirRel = normalized.replaceAll('/', Platform.pathSeparator);
      return [(relPath: dirRel, content: '', isDir: true)];

    case 'cpp_class':
      final hLeaf = '$base$headerExt';
      final hRel = _joinRel(subDir, hLeaf);
      final hBody = wrapNs(
        'class $base {\n'
        'public:\n'
        '    $base();\n'
        '    ~$base();\n'
        '};\n',
      );
      final header = _wrapHeaderGuard(hLeaf, hBody, usePragmaOnce: usePragmaOnce);
      if (!createPair) return [(relPath: hRel, content: header, isDir: false)];
      final cppRel = _joinRel(subDir, '$base.cpp');
      final cppBody = wrapNs(
        '$base::$base() = default;\n\n'
        '$base::~$base() = default;\n',
      );
      final cpp = '#include "$hLeaf"\n\n$cppBody';
      return [
        (relPath: hRel, content: header, isDir: false),
        (relPath: cppRel, content: cpp, isDir: false),
      ];

    case 'cpp_header':
      final hLeaf = p.posix.extension(leaf).isEmpty ? '$leaf$headerExt' : leaf;
      final hRel = _joinRel(subDir, hLeaf);
      final body = ns.isEmpty ? '// TODO: declarations\n' : wrapNs('// TODO: declarations\n');
      return [(relPath: hRel, content: _wrapHeaderGuard(hLeaf, body, usePragmaOnce: usePragmaOnce), isDir: false)];

    case 'cpp_source':
      final cppLeaf = p.posix.extension(leaf).isEmpty ? '$leaf.cpp' : leaf;
      final cppRel = _joinRel(subDir, cppLeaf);
      final body = ns.isEmpty ? '' : wrapNs('');
      return [(relPath: cppRel, content: body, isDir: false)];

    case 'cpp_namespace':
      final hLeaf = p.posix.extension(leaf).isEmpty ? '$leaf$headerExt' : leaf;
      final hRel = _joinRel(subDir, hLeaf);
      final targetNs = ns.isEmpty ? base : ns;
      return [
        (
          relPath: hRel,
          content: _wrapHeaderGuard(
            hLeaf,
            'namespace $targetNs {\n\n// TODO: declarations\n\n} // namespace $targetNs\n',
            usePragmaOnce: usePragmaOnce,
          ),
          isDir: false,
        ),
      ];

    case 'c_source':
      final cLeaf = p.posix.extension(leaf).isEmpty ? '$leaf.c' : leaf;
      return [(relPath: _joinRel(subDir, cLeaf), content: '#include <stdio.h>\n', isDir: false)];

    case 'c_header':
      final hLeaf = p.posix.extension(leaf).isEmpty ? '$leaf.h' : leaf;
      final guard = _headerGuard(hLeaf);
      return [
        (
          relPath: _joinRel(subDir, hLeaf),
          content: '#ifndef $guard\n#define $guard\n\n#endif // $guard\n',
          isDir: false,
        ),
      ];

    case 'py_file':
      final pyLeaf = p.posix.extension(leaf).isEmpty ? '$leaf.py' : leaf;
      return [(relPath: _joinRel(subDir, pyLeaf), content: '', isDir: false)];

    case 'py_script':
      final pyLeaf = p.posix.extension(leaf).isEmpty ? '$leaf.py' : leaf;
      return [
        (
          relPath: _joinRel(subDir, pyLeaf),
          content: 'def main() -> None:\n    pass\n\n\nif __name__ == \'__main__\':\n    main()\n',
          isDir: false,
        ),
      ];

    case 'py_pkg':
      final pkgRel = _joinRel(subDir, base);
      return [(relPath: p.join(pkgRel, '__init__.py'), content: '', isDir: false)];

    case 'java_class':
    case 'java_interface':
    case 'java_record':
    case 'java_enum':
      final jt = _parseJavaTarget(normalized);
      final pkgPrefix = jt.packageName.isEmpty ? '' : 'package ${jt.packageName};\n\n';
      final decl = switch (kind.id) {
        'java_interface' => 'public interface ${jt.typeName} {\n    \n}\n',
        'java_record' => 'public record ${jt.typeName}() {\n}\n',
        'java_enum' => 'public enum ${jt.typeName} {\n    \n}\n',
        _ => 'public class ${jt.typeName} {\n    \n}\n',
      };
      final javaSub = jt.subDir.replaceAll('/', Platform.pathSeparator);
      return [(relPath: _joinRel(javaSub, jt.fileName), content: '$pkgPrefix$decl', isDir: false)];

    case 'dart_file':
      final dLeaf = p.posix.extension(leaf).isEmpty ? '$leaf.dart' : leaf;
      return [(relPath: _joinRel(subDir, dLeaf), content: '', isDir: false)];

    case 'dart_class':
      final dLeaf = p.posix.extension(leaf).isEmpty ? '${_toSnakeCase(base)}.dart' : leaf;
      final cls = _toPascalCase(base);
      return [(relPath: _joinRel(subDir, dLeaf), content: 'class $cls {\n  const $cls();\n}\n', isDir: false)];

    case 'flutter_stateless':
      final dLeaf = p.posix.extension(leaf).isEmpty ? '${_toSnakeCase(base)}.dart' : leaf;
      final cls = _toPascalCase(base);
      return [
        (
          relPath: _joinRel(subDir, dLeaf),
          content:
              "import 'package:flutter/material.dart';\n\n"
              'class $cls extends StatelessWidget {\n'
              '  const $cls({super.key});\n\n'
              '  @override\n'
              '  Widget build(BuildContext context) {\n'
              '    return const SizedBox.shrink();\n'
              '  }\n'
              '}\n',
          isDir: false,
        ),
      ];

    case 'flutter_stateful':
      final dLeaf = p.posix.extension(leaf).isEmpty ? '${_toSnakeCase(base)}.dart' : leaf;
      final cls = _toPascalCase(base);
      return [
        (
          relPath: _joinRel(subDir, dLeaf),
          content:
              "import 'package:flutter/material.dart';\n\n"
              'class $cls extends StatefulWidget {\n'
              '  const $cls({super.key});\n\n'
              '  @override\n'
              '  State<$cls> createState() => _${cls}State();\n'
              '}\n\n'
              'class _${cls}State extends State<$cls> {\n'
              '  @override\n'
              '  Widget build(BuildContext context) {\n'
              '    return const SizedBox.shrink();\n'
              '  }\n'
              '}\n',
          isDir: false,
        ),
      ];

    case 'js_file':
      final jsLeaf = p.posix.extension(leaf).isEmpty ? '$leaf.js' : leaf;
      return [(relPath: _joinRel(subDir, jsLeaf), content: '', isDir: false)];

    case 'ts_file':
      final tsLeaf = p.posix.extension(leaf).isEmpty ? '$leaf.ts' : leaf;
      return [(relPath: _joinRel(subDir, tsLeaf), content: '', isDir: false)];

    case 'html_file':
      final hLeaf = p.posix.extension(leaf).isEmpty ? '$leaf.html' : leaf;
      return [
        (
          relPath: _joinRel(subDir, hLeaf),
          content:
              '<!DOCTYPE html>\n'
              '<html lang="en">\n'
              '<head>\n'
              '  <meta charset="UTF-8">\n'
              '  <title>$base</title>\n'
              '</head>\n'
              '<body>\n'
              '  \n'
              '</body>\n'
              '</html>\n',
          isDir: false,
        ),
      ];

    case 'css_file':
      final cLeaf = p.posix.extension(leaf).isEmpty ? '$leaf.css' : leaf;
      return [(relPath: _joinRel(subDir, cLeaf), content: '', isDir: false)];

    case 'json_file':
      final jLeaf = p.posix.extension(leaf).isEmpty ? '$leaf.json' : leaf;
      return [(relPath: _joinRel(subDir, jLeaf), content: '{\n  \n}\n', isDir: false)];

    case 'md_file':
      final mLeaf = p.posix.extension(leaf).isEmpty ? '$leaf.md' : leaf;
      return [(relPath: _joinRel(subDir, mLeaf), content: '# $base\n\n', isDir: false)];

    case 'go_file':
      final goLeaf = p.posix.extension(leaf).isEmpty ? '$leaf.go' : leaf;
      return [(relPath: _joinRel(subDir, goLeaf), content: 'package main\n', isDir: false)];

    case 'rust_mod':
      final rsLeaf = p.posix.extension(leaf).isEmpty ? '$leaf.rs' : leaf;
      return [(relPath: _joinRel(subDir, rsLeaf), content: '', isDir: false)];

    default:
      final rel = normalized.replaceAll('/', Platform.pathSeparator);
      return [(relPath: rel, content: '', isDir: false)];
  }
}
