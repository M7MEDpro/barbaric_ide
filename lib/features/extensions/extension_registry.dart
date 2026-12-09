import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:simple_ide/features/extensions/project_profile.dart';
import 'package:simple_ide/features/runner/build_tools.dart';

/**
 * Built-in language extension identifiers.
 */
enum ExtensionId { flutter, dart, cpp, python, node, java, rust, go }

/**
 * Describes a language-specific IDE capability bundle that activates only when
 * the open workspace matches its [activationRule].
 */
class IdeExtension {
  const IdeExtension({
    required this.id,
    required this.name,
    required this.shortTag,
    required this.description,
    required this.activationRule,
    required this.capabilities,
    required this.matches,
    required this.tasksBuilder,
  });

  final ExtensionId id;
  final String name;
  final String shortTag;
  final String description;
  final String activationRule;
  final List<String> capabilities;
  final bool Function(ProjectProfile profile) matches;
  final List<BuildTask> Function(ProjectProfile profile, String root) tasksBuilder;
}

/**
 * Resolved activation status of an [IdeExtension] for the current workspace.
 */
class ExtensionState {
  const ExtensionState({
    required this.extension,
    required this.compatible,
    required this.userDisabled,
  });

  final IdeExtension extension;
  final bool compatible;
  final bool userDisabled;

  bool get active => compatible && !userDisabled;
}

List<BuildTask> _noTasks(ProjectProfile _, String _) => const [];

List<BuildTask> _flutterTasks(ProjectProfile profile, String root) {
  if (!profile.isFlutter) return const [];
  return const [
    BuildTask(tool: 'Flutter', label: 'Pub get', command: 'flutter pub get'),
    BuildTask(tool: 'Flutter', label: 'Analyze', command: 'flutter analyze'),
    BuildTask(tool: 'Flutter', label: 'Test', command: 'flutter test'),
    BuildTask(tool: 'Flutter', label: 'Build Windows (Release)', command: 'flutter build windows --release'),
    BuildTask(tool: 'Flutter', label: 'Build APK (Release)', command: 'flutter build apk --release'),
    BuildTask(tool: 'Flutter', label: 'Build Web', command: 'flutter build web'),
    BuildTask(tool: 'Flutter', label: 'Clean', command: 'flutter clean'),
    BuildTask(tool: 'Flutter', label: 'Doctor', command: 'flutter doctor'),
  ];
}

List<BuildTask> _dartTasks(ProjectProfile profile, String root) {
  if (profile.isFlutter || !profile.isDart) return const [];
  return const [
    BuildTask(tool: 'Dart', label: 'Pub get', command: 'dart pub get'),
    BuildTask(tool: 'Dart', label: 'Analyze', command: 'dart analyze'),
    BuildTask(tool: 'Dart', label: 'Format', command: 'dart format .'),
  ];
}

List<BuildTask> _pythonTasks(ProjectProfile profile, String root) {
  if (!profile.isPython) return const [];
  return const [
    BuildTask(tool: 'Python', label: 'Pytest', command: 'pytest'),
    BuildTask(tool: 'Python', label: 'Create .venv', command: 'python -m venv .venv'),
    BuildTask(tool: 'Python', label: 'Pip list', command: 'pip list'),
  ];
}

List<BuildTask> _nodeTasks(ProjectProfile profile, String root) {
  if (!profile.isNode) return const [];
  final hasPkg = File(p.join(root, 'package.json')).existsSync();
  if (!hasPkg) return const [];
  final pm = File(p.join(root, 'bun.lockb')).existsSync() || File(p.join(root, 'bun.lock')).existsSync()
      ? 'bun'
      : File(p.join(root, 'pnpm-lock.yaml')).existsSync()
          ? 'pnpm'
          : File(p.join(root, 'yarn.lock')).existsSync()
              ? 'yarn'
              : 'npm';
  return [
    for (final name in profile.npmScripts.keys)
      BuildTask(tool: pm, label: name, command: '$pm run $name'),
    BuildTask(tool: pm, label: 'Install', command: '$pm install'),
  ];
}

List<BuildTask> _rustTasks(ProjectProfile profile, String root) {
  if (!profile.isRust || !File(p.join(root, 'Cargo.toml')).existsSync()) return const [];
  return const [
    BuildTask(tool: 'Cargo', label: 'Check', command: 'cargo check'),
    BuildTask(tool: 'Cargo', label: 'Clippy', command: 'cargo clippy'),
    BuildTask(tool: 'Cargo', label: 'Build Release', command: 'cargo build --release'),
  ];
}

List<BuildTask> _goTasks(ProjectProfile profile, String root) {
  if (!profile.isGo || !File(p.join(root, 'go.mod')).existsSync()) return const [];
  return const [
    BuildTask(tool: 'Go', label: 'Mod Tidy', command: 'go mod tidy'),
  ];
}

/**
 * All built-in language extensions supported by Barbaric IDE.
 */
final List<IdeExtension> builtInExtensions = [
  IdeExtension(
    id: ExtensionId.flutter,
    name: 'Flutter & Emulator Manager',
    shortTag: 'Flutter',
    description: 'Device & Android emulator manager, Hot Reload/Restart, and Flutter build commands.',
    activationRule: 'pubspec.yaml with sdk: flutter',
    capabilities: const [
      'Device & Emulator Manager',
      'Hot Reload (Ctrl+\\) & Hot Restart',
      'Flutter Build & Pub Commands',
    ],
    matches: (p) => p.isFlutter,
    tasksBuilder: _flutterTasks,
  ),
  IdeExtension(
    id: ExtensionId.dart,
    name: 'Dart SDK',
    shortTag: 'Dart',
    description: 'Dart package runner, analyzer, formatter, and pub tasks.',
    activationRule: 'pubspec.yaml or .dart files',
    capabilities: const ['Dart Run & Test', 'Dart Analyze & Format', 'Pub Get'],
    matches: (p) => p.isDart,
    tasksBuilder: _dartTasks,
  ),
  IdeExtension(
    id: ExtensionId.cpp,
    name: 'C / C++ Tools',
    shortTag: 'C/C++',
    description: 'Fast header/source switching and CMake/Make project tasks.',
    activationRule: 'CMakeLists.txt, Makefile, or .c/.cpp files',
    capabilities: const ['Header/Source Switch (Alt+O)', 'CMake & Make Tasks'],
    matches: (p) => p.isCpp,
    tasksBuilder: _noTasks,
  ),
  IdeExtension(
    id: ExtensionId.python,
    name: 'Python Environment',
    shortTag: 'Python',
    description: 'Automatic .venv activation in runs and Python test/env commands.',
    activationRule: 'pyproject.toml, requirements.txt, or .py files',
    capabilities: const ['Virtualenv Auto-Activation (.venv)', 'Create .venv & Pytest'],
    matches: (p) => p.isPython,
    tasksBuilder: _pythonTasks,
  ),
  IdeExtension(
    id: ExtensionId.node,
    name: 'Node.js & Scripts',
    shortTag: 'Node',
    description: 'Auto-discovers npm/pnpm/yarn/bun scripts from package.json.',
    activationRule: 'package.json or .js/.ts files',
    capabilities: const ['Auto-detected package.json Scripts', 'Dependency Install'],
    matches: (p) => p.isNode,
    tasksBuilder: _nodeTasks,
  ),
  IdeExtension(
    id: ExtensionId.java,
    name: 'Java / Gradle / Maven',
    shortTag: 'Java',
    description: 'Gradle & Maven wrapper integration and JVM project commands.',
    activationRule: 'build.gradle, pom.xml, or .java files',
    capabilities: const ['Gradle & Maven Runner', 'Build & Test Tasks'],
    matches: (p) => p.isJava,
    tasksBuilder: _noTasks,
  ),
  IdeExtension(
    id: ExtensionId.rust,
    name: 'Rust / Cargo',
    shortTag: 'Rust',
    description: 'Cargo check, Clippy linting, and release build presets.',
    activationRule: 'Cargo.toml or .rs files',
    capabilities: const ['Cargo Run / Release Build', 'Clippy & Check'],
    matches: (p) => p.isRust,
    tasksBuilder: _rustTasks,
  ),
  IdeExtension(
    id: ExtensionId.go,
    name: 'Go Modules',
    shortTag: 'Go',
    description: 'Go module build, test, and tidy commands.',
    activationRule: 'go.mod or .go files',
    capabilities: const ['Go Run / Build / Test', 'Go Mod Tidy'],
    matches: (p) => p.isGo,
    tasksBuilder: _goTasks,
  ),
];
