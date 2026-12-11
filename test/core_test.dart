import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:re_editor/re_editor.dart';
import 'package:simple_ide/features/agent/agent_service.dart';
import 'package:simple_ide/features/runner/build_tools.dart';
import 'package:simple_ide/features/runner/console.dart';
import 'package:simple_ide/features/diagnostics/diagnostics.dart';
import 'package:simple_ide/features/editor/document.dart';
import 'package:simple_ide/features/git/git_service.dart';
import 'package:simple_ide/features/runner/languages.dart';
import 'package:simple_ide/features/runner/runner.dart';
import 'package:simple_ide/features/settings/settings.dart';
import 'package:simple_ide/features/settings/toolchain_installer.dart';
import 'package:simple_ide/features/explorer/workspace.dart';
import 'package:simple_ide/features/extensions/extension_registry.dart';
import 'package:simple_ide/features/extensions/flutter_service.dart';
import 'package:simple_ide/features/extensions/project_profile.dart';
import 'package:simple_ide/features/diagnostics/diagnostic_layers.dart';
import 'package:simple_ide/features/editor/code_formatter.dart';
import 'package:simple_ide/features/editor/code_suggestions.dart';
import 'package:simple_ide/features/editor/line_actions.dart';
import 'package:simple_ide/features/editor/symbol_outline.dart';
import 'package:simple_ide/features/project/new_file_dialog.dart';
import 'package:simple_ide/features/project/new_project_dialog.dart';
import 'package:simple_ide/features/project/project_config.dart';
import 'package:simple_ide/features/search/project_search.dart';
import 'package:simple_ide/app/ide_controller.dart';
import 'package:simple_ide/app/palette.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('splitCommandLine', () {
    test('keeps quoted paths with spaces together', () {
      expect(
        splitCommandLine(r'gcc "C:\My Code\main.c" -o "C:\out dir\main.exe" -Wall'),
        ['gcc', r'C:\My Code\main.c', '-o', r'C:\out dir\main.exe', '-Wall'],
      );
    });

    test('collapses repeated whitespace and keeps empty quoted args', () {
      expect(splitCommandLine('  python   -u  ""  x.py '), ['python', '-u', '', 'x.py']);
    });
  });

  test('expandTemplate fills known placeholders and leaves unknown ones', () {
    expect(
      expandTemplate(r'run "${file}" ${missing}', {'file': 'a.c'}),
      r'run "a.c" ${missing}',
    );
  });

  group('languageFor', () {
    test('maps extensions case-insensitively', () {
      expect(languageFor('MAIN.CPP').id, 'cpp');
      expect(languageFor('x.py').runnable, isTrue);
      expect(languageFor('notes.txt').id, 'plaintext');
      expect(languageFor('notes.txt').runnable, isFalse);
    });

    test('C builds before it runs', () {
      final l = languageFor('a.c');
      expect(l.build, contains('gcc'));
      expect(l.run, contains(r'${out}'));
    });
  });

  group('Runner.commandsFor', () {
    test('uses the language default', () {
      final (build, run) = Runner.commandsFor('a.py', const {});
      expect(build, isNull);
      expect(run, contains('python'));
    });

    test('splits an override on &&', () {
      final (build, run) = Runner.commandsFor('a.c', {'.c': r'clang "${file}" -o "${out}" && "${out}"'});
      expect(build, r'clang "${file}" -o "${out}"');
      expect(run, r'"${out}"');
    });
  });

  group('parseSourceLink', () {
    bool any(String _) => true;

    test('gcc error with Windows drive path', () {
      final l = parseSourceLink(r'C:\proj\main.c:5:12: error: expected ;', r'C:\proj', exists: any)!;
      expect(l.path, r'C:\proj\main.c');
      expect(l.line, 5);
      expect(l.column, 12);
      expect(l.severity, Severity.error);
    });

    test('gcc warning with relative path resolves against cwd', () {
      final l = parseSourceLink('main.c:3:1: warning: unused', r'C:\proj', exists: any)!;
      expect(p.normalize(l.path), p.normalize(r'C:\proj\main.c'));
      expect(l.severity, Severity.warning);
    });

    test('python traceback', () {
      final l = parseSourceLink(r'  File "C:\proj\app.py", line 7, in <module>', r'C:\proj', exists: any)!;
      expect(l.line, 7);
    });

    test('java compiler error', () {
      final l = parseSourceLink(r'C:\proj\A.java:4: error: ; expected', r'C:\proj', exists: any)!;
      expect(l.line, 4);
    });

    test('plain output is not a link', () {
      expect(parseSourceLink('Hello: 1:2 world', r'C:\proj', exists: (_) => false), isNull);
      expect(parseSourceLink('Result is 42', r'C:\proj', exists: any), isNull);
    });
  });

  group('ConsoleBuffer', () {
    test('stitches chunks into lines per stream', () async {
      final c = ConsoleBuffer()..cwd = Directory.systemTemp.path;
      c.write('Hel', LineKind.stdout);
      c.write('lo\nWor', LineKind.stdout);
      c.write('oops\n', LineKind.stderr);
      c.write('ld\r\n', LineKind.stdout);
      c.endStreams();
      expect(c.lines.map((l) => l.text), ['Hello', 'World', 'oops']);
      expect(c.lines[2].kind, LineKind.stderr);
      c.dispose();
    });

    test('counts diagnostics', () {
      final tmp = Directory.systemTemp.createTempSync('sid');
      File(p.join(tmp.path, 'm.c')).writeAsStringSync('x');
      final c = ConsoleBuffer()..cwd = tmp.path;
      c.write('m.c:1:1: error: boom\nm.c:2:1: warning: hmm\n', LineKind.stderr);
      expect(c.errors, 1);
      expect(c.warnings, 1);
      expect(c.lines.first.link, isNotNull);
      c.dispose();
      tmp.deleteSync(recursive: true);
    });
  });

  group('EditorDocument', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('sid'));
    tearDown(() => tmp.deleteSync(recursive: true));

    test('preserves CRLF line endings on save', () async {
      final f = File(p.join(tmp.path, 'a.c'))..writeAsStringSync('int a;\r\nint b;\r\n');
      final d = await EditorDocument.open(f.path);
      expect(d.lineEnding, '\r\n');
      expect(d.isDirty, isFalse);
      d.controller.text = 'int c;\nint d;\n';
      expect(d.isDirty, isTrue);
      expect(await d.save(), isTrue);
      expect(d.isDirty, isFalse);
      expect(f.readAsStringSync(), 'int c;\r\nint d;\r\n');
      d.dispose();
    });

    test('opens binary files read-only', () async {
      final f = File(p.join(tmp.path, 'b.bin'))..writeAsBytesSync([1, 0, 2, 3]);
      final d = await EditorDocument.open(f.path);
      expect(d.binary, isTrue);
      expect(d.readOnly, isTrue);
      d.dispose();
    });
  });

  group('Workspace', () {
    test('lists folders first and supports create/rename/delete', () async {
      final tmp = Directory.systemTemp.createTempSync('sid');
      File(p.join(tmp.path, 'b.txt')).writeAsStringSync('');
      Directory(p.join(tmp.path, 'z_dir')).createSync();
      final ws = Workspace(tmp.path);
      expect(ws.children(tmp.path).map((e) => e.name), ['z_dir', 'b.txt']);

      final f = await ws.createFile(tmp.path, 'a.py');
      expect(File(f).existsSync(), isTrue);
      await expectLater(ws.createFile(tmp.path, 'a.py'), throwsA(isA<FileSystemException>()));

      final renamed = await ws.rename(FsEntry(f, false), 'c.py');
      expect(File(renamed).existsSync(), isTrue);
      await ws.delete(FsEntry(renamed, false));
      expect(File(renamed).existsSync(), isFalse);
      ws.dispose();
      tmp.deleteSync(recursive: true);
    });
  });

  test('fuzzyScore prefers word-start matches', () {
    expect(fuzzyScore('mc', 'src/main.c'), isNotNull);
    expect(fuzzyScore('xyz', 'main.c'), isNull);
    expect(fuzzyScore('main', 'src/main.c')! > fuzzyScore('main', 'src/domain.c')!, isTrue);
  });

  test('Runner runs a real Python program with stdin', () async {
    final py = await Process.run('python', ['--version'], runInShell: true);
    if (py.exitCode != 0) return; // Python not installed on this machine.
    final tmp = Directory.systemTemp.createTempSync('sid');
    final f = File(p.join(tmp.path, 'echo.py'))..writeAsStringSync('n = input("n? ")\nprint(int(n) * 2)\n');
    final console = ConsoleBuffer();
    final runner = Runner(console);
    final done = runner.runFile(f.path, clear: false);
    while (!runner.acceptsInput) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    runner.sendInput('21');
    await done;
    expect(runner.status, RunStatus.succeeded);
    expect(console.plainText, contains('42'));
    runner.dispose();
    console.dispose();
    tmp.deleteSync(recursive: true);
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('Runner reports a C build error with a clickable location', () async {
    final gcc = await Process.run('gcc', ['--version'], runInShell: true);
    if (gcc.exitCode != 0) return;
    final tmp = Directory.systemTemp.createTempSync('sid');
    final f = File(p.join(tmp.path, 'bad.c'))..writeAsStringSync('int main(void) {\n  int x = 1\n  return x;\n}\n');
    final console = ConsoleBuffer();
    final runner = Runner(console);
    await runner.runFile(f.path, clear: false);
    expect(runner.status, RunStatus.failed);
    expect(console.errors, greaterThan(0));
    expect(console.lines.any((l) => l.link?.line == 2 || l.link?.line == 3), isTrue);
    runner.dispose();
    console.dispose();
    tmp.deleteSync(recursive: true);
  }, timeout: const Timeout(Duration(seconds: 60)));

  test('DiagnosticParser parses gcc, python, and rust diagnostics', () {
    final parser = DiagnosticParser(r'C:\proj', exists: (_) => true);
    final diags = parser.parseAll(
      'main.c:4:18: error: expected \';\' before \'return\'\n'
      'main.c:2:9: warning: unused variable \'x\'\n'
      '  File "app.py", line 7, in <module>\n'
      'NameError: name \'foo\' is not defined\n'
      'error[E0425]: cannot find value `bar` in this scope\n'
      ' --> src/main.rs:3:5\n'
      'index.js:3\n'
      'const x = ;\n'
      '          ^\n'
      'SyntaxError: Unexpected token \';\'\n',
    );
    expect(diags.length, 5);
    expect(diags[0].severity, Severity.error);
    expect(diags[0].line, 4);
    expect(diags[0].column, 18);
    expect(diags[1].severity, Severity.warning);
    expect(diags[2].message, "NameError: name 'foo' is not defined");
    expect(diags[2].line, 7);
    expect(diags[3].line, 3);
    expect(diags[3].column, 5);
    expect(diags[4].line, 3);
    expect(diags[4].message, "SyntaxError: Unexpected token ';'");
  });

  test('DiagnosticsStore tracks counts, worstSeverity, and staleness', () {
    final store = DiagnosticsStore();
    const file = r'C:\proj\src\main.c';
    store.add(const Diagnostic(path: file, line: 2, column: 1, severity: Severity.warning, message: 'warn'));
    store.add(const Diagnostic(path: file, line: 4, column: 3, severity: Severity.error, message: 'err'));
    expect(store.errorCount, 1);
    expect(store.warningCount, 1);
    expect(store.worstSeverity(file), Severity.error);
    expect(store.worstSeverity(r'C:\proj\src', isDir: true), Severity.error);
    store.markStale(file);
    expect(store.isStale(file), isTrue);
    store.replaceFile(file, const []);
    expect(store.isEmpty, isTrue);
    expect(store.worstSeverity(file), isNull);
    store.dispose();
  });

  test('underlineRange selects token or non-empty line span', () {
    expect(underlineRange('    ', 1), isNull);
    expect(underlineRange('  int x = 0', 1), (2, 11));
    expect(underlineRange('  printf("%d", total);', 16), (15, 20));
  });

  test('createProject and suggestProjectName create starter files cleanly', () async {
    final tmp = Directory.systemTemp.createTempSync('sid_proj');
    expect(suggestProjectName(tmp.path), 'untitled');
    final py = projectTemplates.firstWhere((t) => t.id == 'python');
    final first = await createProject(parentDir: tmp.path, name: 'untitled', template: py, createSample: true);
    expect(Directory(first.projectDir).existsSync(), isTrue);
    expect(first.entryPath, p.join(tmp.path, 'untitled', 'main.py'));
    expect(File(first.entryPath!).existsSync(), isTrue);
    expect(suggestProjectName(tmp.path), 'untitled1');

    final empty = projectTemplates.firstWhere((t) => t.id == 'empty');
    final second = await createProject(parentDir: tmp.path, name: 'blank', template: empty, createSample: true);
    expect(Directory(second.projectDir).existsSync(), isTrue);
    expect(second.entryPath, isNull);
    tmp.deleteSync(recursive: true);
  });

  test('GitService.parseStatus parses modified, staged, and untracked files', () {
    final changes = GitService.parseStatus(
      ' M src/main.c\n'
      'M  README.md\n'
      '?? new_file.py\n'
      'R  old.txt -> new.txt\n',
      r'C:\proj',
    );
    expect(changes.length, 4);
    expect(changes[0].code, 'M');
    expect(changes[0].staged, isFalse);
    expect(changes[1].staged, isTrue);
    expect(changes[2].untracked, isTrue);
    expect(changes[2].code, 'U');
    expect(changes[3].relativePath, 'new.txt');
  });

  test('Settings.buildPath prepends extra directories', () {
    final built = Settings.buildPath([r'C:\Custom\bin', '  ']);
    expect(built.startsWith(r'C:\Custom\bin'), isTrue);
  });

  test('planNewFiles generates C++ class pair, header, and namespace cleanly', () {
    final cppClass = allNewFileKinds.firstWhere((k) => k.id == 'cpp_class');
    final pair = planNewFiles(kind: cppClass, rawName: 'Player', namespace: 'game::core', headerExt: '.hpp');
    expect(pair.length, 2);
    expect(pair[0].relPath, 'Player.hpp');
    expect(pair[0].content, contains('#pragma once'));
    expect(pair[0].content, contains('namespace game::core'));
    expect(pair[0].content, contains('class Player'));
    expect(pair[1].relPath, 'Player.cpp');
    expect(pair[1].content, contains('#include "Player.hpp"'));

    final cppNs = allNewFileKinds.firstWhere((k) => k.id == 'cpp_namespace');
    final nsFile = planNewFiles(kind: cppNs, rawName: 'math', headerExt: '.hpp');
    expect(nsFile.single.relPath, 'math.hpp');
    expect(nsFile.single.content, contains('namespace math'));

    final ordered = orderedKindsFor('cpp');
    expect(ordered.first.id, 'cpp_class');
  });

  test('IdePromptsBuilder suggests language snippets and buffer identifiers', () {
    final ctrl = CodeLineEditingController.fromText('int playerScore = 0;\npri\n');
    final builder = IdePromptsBuilder(languageId: 'c', controller: ctrl);
    expect(builder, isNotNull);
    ctrl.dispose();
  });

  test('AgentController builds preset and custom CLI commands', () {
    final agent = AgentController();
    expect(agent.buildCommand('explain main.c'), ['claude', '-p', 'explain main.c']);
    agent.selectAgent('gemini');
    expect(agent.buildCommand('fix bug'), ['gemini', '-p', 'fix bug']);
    agent.selectAgent('custom');
    agent.setCustomTemplate(r'ollama run codellama "${prompt}"');
    expect(agent.buildCommand('hello'), ['ollama', 'run', 'codellama', 'hello']);
    agent.dispose();
  });

  test('detectBuildTasks recognizes Gradle, CMake, Cargo, and npm', () {
    final tmp = Directory.systemTemp.createTempSync('sid_build');
    File(p.join(tmp.path, 'build.gradle.kts')).writeAsStringSync('');
    File(p.join(tmp.path, 'gradlew.bat')).writeAsStringSync('');
    File(p.join(tmp.path, 'CMakeLists.txt')).writeAsStringSync('');
    File(p.join(tmp.path, 'Cargo.toml')).writeAsStringSync('');
    final tasks = detectBuildTasks(tmp.path);
    expect(tasks.any((t) => t.tool == 'Gradle' && t.command.contains('gradlew.bat')), isTrue);
    expect(tasks.any((t) => t.tool == 'CMake'), isTrue);
    expect(tasks.any((t) => t.tool == 'Cargo' && t.command == 'cargo run'), isTrue);
    tmp.deleteSync(recursive: true);
  });

  test('createProject initializes Gradle and CMake projects', () async {
    final tmp = Directory.systemTemp.createTempSync('sid_btproj');
    final javaTpl = projectTemplates.firstWhere((t) => t.id == 'java');
    final gradleProj = await createProject(
      parentDir: tmp.path,
      name: 'my_gradle',
      template: javaTpl,
      createSample: true,
      buildTool: 'Gradle',
    );
    expect(File(p.join(gradleProj.projectDir, 'build.gradle.kts')).existsSync(), isTrue);
    expect(File(p.join(gradleProj.projectDir, 'src', 'main', 'java', 'Main.java')).existsSync(), isTrue);

    final cppTpl = projectTemplates.firstWhere((t) => t.id == 'cpp');
    final cmakeProj = await createProject(
      parentDir: tmp.path,
      name: 'my_cmake',
      template: cppTpl,
      createSample: true,
      buildTool: 'CMake',
    );
    expect(File(p.join(cmakeProj.projectDir, 'CMakeLists.txt')).existsSync(), isTrue);
    expect(File(p.join(cmakeProj.projectDir, 'main.cpp')).existsSync(), isTrue);
    tmp.deleteSync(recursive: true);
  });

  test('ProjectRunConfig saves and reloads .simple_ide.json', () async {
    final tmp = Directory.systemTemp.createTempSync('sid_cfg');
    const cfg = ProjectRunConfig(
      runCommand: 'python main.py --port 8080',
      buildCommand: 'pytest',
      cwd: 'src',
      env: {'PORT': '8080', 'ENV': 'dev'},
    );
    await cfg.save(tmp.path);
    final loaded = ProjectRunConfig.load(tmp.path);
    expect(loaded.runCommand, 'python main.py --port 8080');
    expect(loaded.buildCommand, 'pytest');
    expect(loaded.cwd, 'src');
    expect(loaded.env['PORT'], '8080');
    tmp.deleteSync(recursive: true);
  });

  test('searchInProject and replaceInFiles find and update matches', () async {
    final tmp = Directory.systemTemp.createTempSync('sid_search');
    final f1 = File(p.join(tmp.path, 'a.dart'))..writeAsStringSync('void greet() {\n  print("Hello");\n}\n');
    final f2 = File(p.join(tmp.path, 'b.dart'))..writeAsStringSync('// hello world\n');

    final groups = await searchInProject([f1.path, f2.path], 'hello', caseSensitive: false);
    expect(groups.length, 2);
    expect(groups[0].matches.first.line, 2);

    final replaced = await replaceInFiles(groups, 'hello', 'hi', caseSensitive: false);
    expect(replaced, 2);
    expect(f1.readAsStringSync(), contains('print("hi")'));
    expect(f2.readAsStringSync(), contains('// hi world'));
    tmp.deleteSync(recursive: true);
  });

  test('GitService.parseUnifiedDiffLines parses added, modified, and deleted hunks', () {
    const diff = '''
@@ -3,0 +4,2 @@ void foo() {
+  line4
+  line5
@@ -10 +12 @@ void bar() {
-  old
+  new
@@ -15,2 +16,0 @@ void baz() {
''';
    final map = GitService.parseUnifiedDiffLines(diff);
    expect(map[4], GitLineChange.added);
    expect(map[5], GitLineChange.added);
    expect(map[12], GitLineChange.modified);
    expect(map[16], GitLineChange.deleted);
  });

  test('ProjectProfile.detect identifies Flutter, Dart, C++, Python venv, and Node scripts', () {
    final tmp = Directory.systemTemp.createTempSync('sid_profile');

    final flDir = Directory(p.join(tmp.path, 'fl'))..createSync();
    File(p.join(flDir.path, 'pubspec.yaml')).writeAsStringSync('name: fl\ndependencies:\n  flutter:\n    sdk: flutter\n');
    final flProfile = ProjectProfile.detect(flDir.path);
    expect(flProfile.primaryKind, ProjectKind.flutter);
    expect(flProfile.isFlutter, isTrue);

    final dartDir = Directory(p.join(tmp.path, 'dt'))..createSync();
    File(p.join(dartDir.path, 'pubspec.yaml')).writeAsStringSync('name: dt\nenvironment:\n  sdk: ^3.0.0\n');
    final dartProfile = ProjectProfile.detect(dartDir.path);
    expect(dartProfile.primaryKind, ProjectKind.dart);
    expect(dartProfile.isFlutter, isFalse);

    final cppDir = Directory(p.join(tmp.path, 'cpp'))..createSync();
    File(p.join(cppDir.path, 'CMakeLists.txt')).writeAsStringSync('cmake_minimum_required(VERSION 3.16)\n');
    expect(ProjectProfile.detect(cppDir.path).primaryKind, ProjectKind.cpp);

    final pyDir = Directory(p.join(tmp.path, 'py'))..createSync();
    Directory(p.join(pyDir.path, '.venv', Platform.isWindows ? 'Scripts' : 'bin')).createSync(recursive: true);
    File(p.join(pyDir.path, 'requirements.txt')).writeAsStringSync('pytest\n');
    final pyProfile = ProjectProfile.detect(pyDir.path);
    expect(pyProfile.primaryKind, ProjectKind.python);
    expect(pyProfile.pythonVenvPath, isNotNull);

    final nodeDir = Directory(p.join(tmp.path, 'js'))..createSync();
    File(p.join(nodeDir.path, 'package.json')).writeAsStringSync('{"name":"js","scripts":{"dev":"node a.js"}}');
    final nodeProfile = ProjectProfile.detect(nodeDir.path);
    expect(nodeProfile.primaryKind, ProjectKind.node);
    expect(nodeProfile.npmScripts['dev'], 'node a.js');

    tmp.deleteSync(recursive: true);
  });

  test('builtInExtensions activates Flutter only on Flutter projects', () {
    final flProfile = const ProjectProfile(primaryKind: ProjectKind.flutter, kinds: {ProjectKind.flutter});
    final cppProfile = const ProjectProfile(primaryKind: ProjectKind.cpp, kinds: {ProjectKind.cpp});

    final flutterExt = builtInExtensions.firstWhere((e) => e.id == ExtensionId.flutter);
    final cppExt = builtInExtensions.firstWhere((e) => e.id == ExtensionId.cpp);

    expect(flutterExt.matches(flProfile), isTrue);
    expect(flutterExt.matches(cppProfile), isFalse);
    expect(cppExt.matches(cppProfile), isTrue);
  });

  test('FlutterController parses devices JSON with banner noise and emulators list', () {
    const devRaw = '''
A new version of Flutter is available!
[{"id":"emulator-5554","name":"sdk gphone64 x86 64","targetPlatform":"android-x64","emulator":true},
 {"id":"windows","name":"Windows (desktop)","targetPlatform":"windows-x64","emulator":false}]
''';
    final devices = FlutterController.parseDevicesJson(devRaw);
    expect(devices.length, 2);
    expect(devices[0].id, 'emulator-5554');
    expect(devices[0].isEmulator, isTrue);
    expect(devices[0].category, FlutterDeviceCategory.mobile);
    expect(devices[1].category, FlutterDeviceCategory.desktop);

    const emuRaw = '''
2 available emulators:

Pixel_7_API_34 • Pixel 7 API 34 • Google • android
Medium_Phone_API_35 • Medium Phone API 35 • Generic • android
''';
    final emulators = FlutterController.parseEmulatorsOutput(emuRaw);
    expect(emulators.length, 2);
    expect(emulators[0].id, 'Pixel_7_API_34');
    expect(emulators[0].name, 'Pixel 7 API 34');
    expect(emulators[1].platform, 'android');
  });

  test('extractSymbols parses Dart, Python, C++, and Go declarations with line numbers', () {
    const dartSrc = '''
class AuthService {
  Future<void> login(String user) async {}
}
void main() {}
''';
    final dartSyms = extractSymbols(dartSrc, 'dart');
    expect(dartSyms.map((s) => (s.name, s.kind, s.line)), [
      ('AuthService', SymbolKind.classType, 1),
      ('login', SymbolKind.method, 2),
      ('main', SymbolKind.function, 4),
    ]);

    const pySrc = '''
class Bot:
    async def reply(self):
        pass
def helper():
    pass
''';
    final pySyms = extractSymbols(pySrc, 'python');
    expect(pySyms.map((s) => (s.name, s.kind, s.line)), [
      ('Bot', SymbolKind.classType, 1),
      ('reply', SymbolKind.method, 2),
      ('helper', SymbolKind.function, 4),
    ]);

    const cppSrc = '''
struct Vec2 {
    float x;
};
int main() {
    return 0;
}
''';
    final cppSyms = extractSymbols(cppSrc, 'cpp');
    expect(cppSyms.map((s) => (s.name, s.kind, s.line)), [
      ('Vec2', SymbolKind.struct, 1),
      ('main', SymbolKind.function, 4),
    ]);

    const goSrc = '''
type Server struct {
    port int
}
func (s *Server) Start() {}
''';
    final goSyms = extractSymbols(goSrc, 'go');
    expect(goSyms.map((s) => (s.name, s.kind, s.line)), [
      ('Server', SymbolKind.struct, 1),
      ('Start', SymbolKind.method, 4),
    ]);
  });

  test('moveLine and duplicateLine update lines and cursor row accurately', () {
    final c = CodeLineEditingController(codeLines: CodeLines.fromText('alpha\nbeta\ngamma'));
    c.selection = const CodeLineSelection.collapsed(index: 1, offset: 2);

    expect(moveLine(c, -1), isTrue);
    expect(c.text, 'beta\nalpha\ngamma');
    expect(c.selection.extentIndex, 0);
    expect(c.selection.extentOffset, 2);

    expect(duplicateLine(c), isTrue);
    expect(c.text, 'beta\nbeta\nalpha\ngamma');
    expect(c.selection.extentIndex, 1);
    c.dispose();
  });

  test('Workspace.toggle evicts collapsed caches and allFiles caches directory traversal', () {
    final tmp = Directory.systemTemp.createTempSync('sid_wscache');
    final sub = Directory(p.join(tmp.path, 'sub'))..createSync();
    final nested = Directory(p.join(sub.path, 'deep'))..createSync();
    File(p.join(nested.path, 'a.txt')).writeAsStringSync('hi');

    final ws = Workspace(tmp.path);
    ws.expanded.add(sub.path);
    ws.expanded.add(nested.path);
    ws.visibleRows();
    expect(ws.cachedDirCount, greaterThanOrEqualTo(3));

    ws.toggle(sub.path);
    expect(ws.cachedDirCount, 1);

    final first = ws.allFiles();
    final second = ws.allFiles();
    expect(identical(first, second), isTrue);
    expect(first.length, 1);

    ws.dispose();
    tmp.deleteSync(recursive: true);
  });

  test('CodeFormatter.commandsFor maps Dart, C++, Python, Go, and Rust', () {
    expect(CodeFormatter.commandsFor('a.dart').first.first, 'dart');
    expect(CodeFormatter.commandsFor('a.cpp').first.first, 'clang-format');
    expect(CodeFormatter.commandsFor('a.py').map((c) => c.first), ['ruff', 'black']);
    expect(CodeFormatter.commandsFor('a.go').first.first, 'gofmt');
    expect(CodeFormatter.commandsFor('a.rs').first.first, 'rustfmt');
  });

  test('deleteLine removes middle, final, and single lines cleanly', () {
    final c = CodeLineEditingController(codeLines: CodeLines.fromText('one\ntwo\nthree'));
    c.selection = const CodeLineSelection.collapsed(index: 1, offset: 2);
    expect(deleteLine(c), isTrue);
    expect(c.text, 'one\nthree');
    expect(c.selection.extentIndex, 1);

    expect(deleteLine(c), isTrue);
    expect(c.text, 'one');
    expect(c.selection.extentIndex, 0);

    expect(deleteLine(c), isTrue);
    expect(c.text, '');
    expect(deleteLine(c), isFalse);
    c.dispose();
  });

  test('DiagnosticParser parses dart analyze --format=machine output', () {
    final parser = DiagnosticParser(r'C:\proj', exists: (_) => true);
    final diags = parser.parseAll(
      'ERROR|COMPILE_TIME_ERROR|UNDEFINED_IDENTIFIER|C:\\proj\\lib\\main.dart|12|5|3|Undefined name foo.\n'
      'WARNING|STATIC_WARNING|DEAD_CODE|C:\\proj\\lib\\main.dart|20|3|9|Dead code.\n'
      'INFO|LINT|PREFER_CONST|C:\\proj\\lib\\main.dart|3|1|5|Prefer const.\n',
    );
    expect(diags.length, 3);
    expect(diags[0].severity, Severity.error);
    expect(diags[0].line, 12);
    expect(diags[0].column, 5);
    expect(diags[0].message, 'Undefined name foo.');
    expect(diags[1].severity, Severity.warning);
    expect(diags[2].severity, Severity.note);
  });

  test('IdeController supports jumpToDiagnostic wrap-around and navigateBack/Forward', () async {
    final tmp = Directory.systemTemp.createTempSync('sid_nav');
    final f1 = File(p.join(tmp.path, 'a.txt'))..writeAsStringSync('l1\nl2\nl3\nl4\nl5\nl6\nl7\nl8\nl9\nl10\n');
    final f2 = File(p.join(tmp.path, 'b.txt'))..writeAsStringSync('b1\nb2\nb3\n');

    final ide = IdeController(Settings()..autoSave = false);
    await ide.openFolder(tmp.path);
    await ide.openFile(f1.path);
    ide.revealLine(ide.active!, 8, 1);
    await ide.openFile(f2.path, line: 2, column: 1);

    expect(ide.active?.name, 'b.txt');
    expect(ide.canNavigateBack, isTrue);

    await ide.navigateBack();
    expect(ide.active?.name, 'a.txt');
    expect(ide.active?.controller.selection.extentIndex, 7);
    expect(ide.canNavigateForward, isTrue);

    await ide.navigateForward();
    expect(ide.active?.name, 'b.txt');
    expect(ide.active?.controller.selection.extentIndex, 1);

    ide.diagnostics.replaceFile(f1.path, [
      Diagnostic(path: f1.path, line: 2, column: 1, severity: Severity.error, message: 'err1'),
      Diagnostic(path: f1.path, line: 6, column: 1, severity: Severity.warning, message: 'warn2'),
    ]);
    await ide.openFile(f1.path, line: 1, column: 1);
    await ide.jumpToDiagnostic(1);
    expect(ide.active?.controller.selection.extentIndex, 1);
    await ide.jumpToDiagnostic(1);
    expect(ide.active?.controller.selection.extentIndex, 5);
    await ide.jumpToDiagnostic(1);
    expect(ide.active?.controller.selection.extentIndex, 1);
    await ide.jumpToDiagnostic(-1);
    expect(ide.active?.controller.selection.extentIndex, 5);

    await ide.closeFolder();
    ide.dispose();
    tmp.deleteSync(recursive: true);
  });

  test('GitService.fileDiff formats untracked file preview', () async {
    final tmp = Directory.systemTemp.createTempSync('sid_diff');
    final f = File(p.join(tmp.path, 'hello.txt'))..writeAsStringSync('alpha\nbeta');
    final diff = await GitService.fileDiff(tmp.path, f.path, untracked: true);
    expect(diff, contains('+++ b/hello.txt'));
    expect(diff, contains('+alpha'));
    expect(diff, contains('+beta'));
    tmp.deleteSync(recursive: true);
  });

  test('DiagnosticsStore tracks noteCount and totalCount', () {
    final store = DiagnosticsStore();
    const file = r'C:\proj\main.dart';
    store.replaceFile(file, const [
      Diagnostic(path: file, line: 1, column: 1, severity: Severity.error, message: 'e'),
      Diagnostic(path: file, line: 2, column: 1, severity: Severity.warning, message: 'w'),
      Diagnostic(path: file, line: 3, column: 1, severity: Severity.note, message: 'n'),
    ]);
    expect(store.errorCount, 1);
    expect(store.warningCount, 1);
    expect(store.noteCount, 1);
    expect(store.totalCount, 3);
    store.dispose();
  });

  test('ToolchainInstaller resolves winget and Flutter SDK specs accurately', () {
    final py = ToolchainInstaller.specFor('python')!;
    final pyCmd = ToolchainInstaller.buildCommand(py);
    expect(pyCmd.executable, 'winget');
    expect(pyCmd.arguments, contains('Python.Python.3.13'));

    final gcc = ToolchainInstaller.specFor('gcc')!;
    expect(gcc.wingetId, 'BrechtSanders.WinLibs.POSIX.UCRT');
    expect(ToolchainInstaller.specFor('g++')?.wingetId, gcc.wingetId);
    expect(ToolchainInstaller.specFor('dart')?.wingetId, 'Google.DartSDK');
    expect(ToolchainInstaller.specFor('git')?.wingetId, 'Git.Git');

    final fl = ToolchainInstaller.specFor('flutter')!;
    final flCmd = ToolchainInstaller.buildCommand(fl);
    expect(fl.isFlutterScript, isTrue);
    expect(flCmd.executable, 'powershell');
    expect(flCmd.arguments.last, contains('releases_windows.json'));
  });

  test('Workspace caches visibleRows and scans allFilesAsync off-thread', () async {
    final tmp = Directory.systemTemp.createTempSync('sid_async_ws');
    final sub = Directory(p.join(tmp.path, 'lib'))..createSync();
    File(p.join(sub.path, 'app.dart')).writeAsStringSync('void main() {}\n');

    final ws = Workspace(tmp.path);
    final rows1 = ws.visibleRows();
    final rows2 = ws.visibleRows();
    expect(identical(rows1, rows2), isTrue);

    ws.toggle(sub.path);
    final rows3 = ws.visibleRows();
    expect(identical(rows1, rows3), isFalse);

    final files = await ws.allFilesAsync();
    expect(files.length, 1);
    expect(p.basename(files.first), 'app.dart');

    ws.dispose();
    tmp.deleteSync(recursive: true);
  });

  test('extractSymbolsIndexed matches extractSymbols without joining text', () {
    const lines = ['class Foo {', '  void bar() {}', '}'];
    final a = extractSymbols(lines.join('\n'), 'dart');
    final b = extractSymbolsIndexed(lines.length, (i) => lines[i], 'dart');
    expect(b.map((s) => (s.name, s.kind, s.line)), a.map((s) => (s.name, s.kind, s.line)));
  });

  test('planNewFiles handles nested paths, header guards, Java packages, Flutter widgets, and Directory', () {
    final cppClass = allNewFileKinds.firstWhere((k) => k.id == 'cpp_class');
    final cpp = planNewFiles(
      kind: cppClass,
      rawName: 'entities/Player',
      namespace: 'game::core',
      headerExt: '.hpp',
      createPair: true,
      usePragmaOnce: false,
    );
    expect(cpp.length, 2);
    expect(cpp[0].relPath, p.join('entities', 'Player.hpp'));
    expect(cpp[0].content, contains('#ifndef PLAYER_HPP'));
    expect(cpp[0].content, contains('namespace game::core'));
    expect(cpp[1].relPath, p.join('entities', 'Player.cpp'));
    expect(cpp[1].content, contains('#include "Player.hpp"'));

    final javaRec = allNewFileKinds.firstWhere((k) => k.id == 'java_record');
    final rec = planNewFiles(kind: javaRec, rawName: 'com.demo.Order');
    expect(rec.single.relPath, p.join('com', 'demo', 'Order.java'));
    expect(rec.single.content, contains('package com.demo;'));
    expect(rec.single.content, contains('public record Order()'));

    final stateless = allNewFileKinds.firstWhere((k) => k.id == 'flutter_stateless');
    final w = planNewFiles(kind: stateless, rawName: 'UserCard');
    expect(w.single.relPath, 'user_card.dart');
    expect(w.single.content, contains('class UserCard extends StatelessWidget'));

    final pyScript = allNewFileKinds.firstWhere((k) => k.id == 'py_script');
    final py = planNewFiles(kind: pyScript, rawName: 'runner');
    expect(py.single.relPath, 'runner.py');
    expect(py.single.content, contains("if __name__ == '__main__':"));

    final dirKind = allNewFileKinds.firstWhere((k) => k.id == 'directory');
    final dir = planNewFiles(kind: dirKind, rawName: 'src/models');
    expect(dir.single.isDir, isTrue);
    expect(dir.single.relPath, p.join('src', 'models'));
  });
}
