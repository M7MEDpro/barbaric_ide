import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:simple_ide/features/runner/languages.dart';

/**
 * Coarse technology category detected for a workspace.
 */
enum ProjectKind { flutter, dart, cpp, python, node, java, rust, go, dotnet, generic }

/**
 * Detected language ecosystems and environment metadata for the open workspace.
 */
class ProjectProfile {
  const ProjectProfile({
    required this.primaryKind,
    required this.kinds,
    this.pythonVenvPath,
    this.npmScripts = const {},
  });

  const ProjectProfile.generic()
      : primaryKind = ProjectKind.generic,
        kinds = const {},
        pythonVenvPath = null,
        npmScripts = const {};

  final ProjectKind primaryKind;
  final Set<ProjectKind> kinds;
  final String? pythonVenvPath;
  final Map<String, String> npmScripts;

  bool get isFlutter => kinds.contains(ProjectKind.flutter);
  bool get isDart => kinds.contains(ProjectKind.dart) || isFlutter;
  bool get isCpp => kinds.contains(ProjectKind.cpp);
  bool get isPython => kinds.contains(ProjectKind.python);
  bool get isNode => kinds.contains(ProjectKind.node);
  bool get isJava => kinds.contains(ProjectKind.java);
  bool get isRust => kinds.contains(ProjectKind.rust);
  bool get isGo => kinds.contains(ProjectKind.go);
  bool get isDotnet => kinds.contains(ProjectKind.dotnet);

  String get displayLabel => switch (primaryKind) {
        ProjectKind.flutter => 'Flutter',
        ProjectKind.dart => 'Dart',
        ProjectKind.cpp => 'C / C++',
        ProjectKind.python => 'Python',
        ProjectKind.node => 'Node.js',
        ProjectKind.java => 'Java',
        ProjectKind.rust => 'Rust',
        ProjectKind.go => 'Go',
        ProjectKind.dotnet => '.NET',
        ProjectKind.generic => 'Generic',
      };

  static const _priority = [
    ProjectKind.flutter,
    ProjectKind.dart,
    ProjectKind.cpp,
    ProjectKind.python,
    ProjectKind.node,
    ProjectKind.java,
    ProjectKind.rust,
    ProjectKind.go,
    ProjectKind.dotnet,
  ];

  /**
   * Returns a copy of this profile merged with the language of [activeFilePath]
   * without touching the filesystem.
   */
  ProjectProfile withActiveFile(String? activeFilePath) {
    if (activeFilePath == null) return this;
    final extra = _kindForLanguage(languageFor(activeFilePath).id);
    if (extra == null || kinds.contains(extra)) return this;
    if (extra == ProjectKind.dart && isFlutter) return this;
    final merged = {...kinds, extra};
    return ProjectProfile(
      primaryKind: _pickPrimary(merged),
      kinds: Set.unmodifiable(merged),
      pythonVenvPath: pythonVenvPath,
      npmScripts: npmScripts,
    );
  }

  static ProjectKind? _kindForLanguage(String langId) => switch (langId) {
        'dart' => ProjectKind.dart,
        'c' || 'cpp' => ProjectKind.cpp,
        'python' => ProjectKind.python,
        'javascript' || 'typescript' => ProjectKind.node,
        'java' => ProjectKind.java,
        'rust' => ProjectKind.rust,
        'go' => ProjectKind.go,
        _ => null,
      };

  static ProjectKind _pickPrimary(Set<ProjectKind> kinds) {
    for (final k in _priority) {
      if (kinds.contains(k)) return k;
    }
    return ProjectKind.generic;
  }

  /**
   * Inspects [workspaceRoot] (non-recursively) and [activeFilePath] to
   * determine which languages, frameworks, and tools belong to this project.
   */
  static ProjectProfile detect(String workspaceRoot, {String? activeFilePath}) {
    final kinds = <ProjectKind>{};
    String? pythonVenv;
    var npmScripts = const <String, String>{};

    final dir = Directory(workspaceRoot);
    if (dir.existsSync()) {
      final names = <String>{};
      try {
        for (final entry in dir.listSync(followLinks: false)) {
          names.add(p.basename(entry.path).toLowerCase());
        }
      } catch (_) {}

      if (names.contains('pubspec.yaml')) {
        try {
          final pub = File(p.join(workspaceRoot, 'pubspec.yaml')).readAsStringSync();
          if (RegExp(r'sdk:\s*flutter').hasMatch(pub)) {
            kinds.add(ProjectKind.flutter);
          } else {
            kinds.add(ProjectKind.dart);
          }
        } catch (_) {
          kinds.add(ProjectKind.dart);
        }
      }

      if (names.contains('cmakelists.txt') ||
          names.contains('makefile') ||
          names.contains('gnumakefile') ||
          names.any((n) => n.endsWith('.c') || n.endsWith('.cpp') || n.endsWith('.cc') || n.endsWith('.h') || n.endsWith('.hpp'))) {
        kinds.add(ProjectKind.cpp);
      }

      if (names.contains('pyproject.toml') ||
          names.contains('requirements.txt') ||
          names.any((n) => n.endsWith('.py'))) {
        kinds.add(ProjectKind.python);
      }
      pythonVenv = _findPythonVenv(workspaceRoot);
      if (pythonVenv != null) kinds.add(ProjectKind.python);

      if (names.contains('package.json')) {
        kinds.add(ProjectKind.node);
        npmScripts = _readNpmScripts(p.join(workspaceRoot, 'package.json'));
      } else if (names.any((n) => n.endsWith('.js') || n.endsWith('.ts'))) {
        kinds.add(ProjectKind.node);
      }

      if (names.contains('build.gradle') ||
          names.contains('build.gradle.kts') ||
          names.contains('pom.xml') ||
          names.any((n) => n.endsWith('.java'))) {
        kinds.add(ProjectKind.java);
      }

      if (names.contains('cargo.toml') || names.any((n) => n.endsWith('.rs'))) {
        kinds.add(ProjectKind.rust);
      }

      if (names.contains('go.mod') || names.any((n) => n.endsWith('.go'))) {
        kinds.add(ProjectKind.go);
      }

      if (names.any((n) => n.endsWith('.csproj') || n.endsWith('.sln'))) {
        kinds.add(ProjectKind.dotnet);
      }
    }

    if (activeFilePath != null) {
      final langId = languageFor(activeFilePath).id;
      switch (langId) {
        case 'dart':
          if (!kinds.contains(ProjectKind.flutter)) kinds.add(ProjectKind.dart);
        case 'c':
        case 'cpp':
          kinds.add(ProjectKind.cpp);
        case 'python':
          kinds.add(ProjectKind.python);
        case 'javascript':
        case 'typescript':
          kinds.add(ProjectKind.node);
        case 'java':
          kinds.add(ProjectKind.java);
        case 'rust':
          kinds.add(ProjectKind.rust);
        case 'go':
          kinds.add(ProjectKind.go);
      }
    }

    var primary = ProjectKind.generic;
    for (final k in _priority) {
      if (kinds.contains(k)) {
        primary = k;
        break;
      }
    }

    return ProjectProfile(
      primaryKind: primary,
      kinds: Set.unmodifiable(kinds),
      pythonVenvPath: pythonVenv,
      npmScripts: Map.unmodifiable(npmScripts),
    );
  }

  static String? _findPythonVenv(String root) {
    final binDir = Platform.isWindows ? 'Scripts' : 'bin';
    for (final folder in const ['.venv', 'venv']) {
      final candidate = Directory(p.join(root, folder, binDir));
      if (candidate.existsSync()) return candidate.path;
    }
    return null;
  }

  static Map<String, String> _readNpmScripts(String packageJsonPath) {
    try {
      final decoded = jsonDecode(File(packageJsonPath).readAsStringSync());
      if (decoded is! Map<String, dynamic>) return const {};
      final scripts = decoded['scripts'];
      if (scripts is! Map) return const {};
      final out = <String, String>{};
      for (final entry in scripts.entries) {
        final k = entry.key.toString().trim();
        final v = entry.value?.toString().trim() ?? '';
        if (k.isNotEmpty && v.isNotEmpty) out[k] = v;
      }
      return out;
    } catch (_) {
      return const {};
    }
  }
}
