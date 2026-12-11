import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:path/path.dart' as p;
import 'package:re_editor/re_editor.dart';

import 'package:simple_ide/features/runner/build_tools.dart';
import 'package:simple_ide/features/runner/console.dart';
import 'package:simple_ide/features/agent/agent_service.dart';
import 'package:simple_ide/features/diagnostics/diagnostics.dart';
import 'package:simple_ide/features/editor/code_formatter.dart';
import 'package:simple_ide/features/editor/document.dart';
import 'package:simple_ide/features/editor/line_actions.dart';
import 'package:simple_ide/features/extensions/extension_registry.dart';
import 'package:simple_ide/features/extensions/flutter_service.dart';
import 'package:simple_ide/features/extensions/project_profile.dart';
import 'package:simple_ide/features/project/project_config.dart';
import 'package:simple_ide/features/runner/runner.dart';
import 'package:simple_ide/features/settings/settings.dart';
import 'package:simple_ide/features/explorer/workspace.dart';

enum BottomTab { console, problems }

enum SidebarTab { explorer, search, git, agent, extensions, flutter }

class Notice {
  Notice(this.message, {this.error = false});
  final String message;
  final bool error;
  final DateTime at = DateTime.now();
}

/**
 * Application state: the workspace, open documents, auto-save, and the run
 * pipeline. Widgets listen to this for structure (tabs, layout) and to the
 * individual [EditorDocument]s, [Runner] and [ConsoleBuffer] for detail.
 */
class IdeController extends ChangeNotifier {
  IdeController(this.settings) {
    runner = Runner(console);
    console.onDiagnostic = diagnostics.add;
    _rebuildExtensionCache();
  }

  final Settings settings;
  final ConsoleBuffer console = ConsoleBuffer();

  /** Which tab the bottom panel shows. */
  final ValueNotifier<BottomTab> bottomTab = ValueNotifier(BottomTab.console);

  /** Which panel the left sidebar shows. */
  SidebarTab sidebarTab = SidebarTab.explorer;

  /**
   * Switches the sidebar to [tab], or toggles it closed when already active.
   */
  void selectSidebar(SidebarTab tab) {
    if (settings.sidebarVisible && sidebarTab == tab) {
      settings.sidebarVisible = false;
    } else {
      sidebarTab = tab;
      settings.sidebarVisible = true;
    }
    _persist();
    notifyListeners();
  }

  /** Opens the bottom panel on the Problems tab. */
  void showProblems() {
    bottomTab.value = BottomTab.problems;
    showConsole();
  }

  /** Problems from the last run and from syntax checks after each save. */
  final DiagnosticsStore diagnostics = DiagnosticsStore();
  final AgentController agent = AgentController();
  final FlutterController flutter = FlutterController();
  final SyntaxChecker _checker = SyntaxChecker();
  late final Runner runner;
  final ValueNotifier<Notice?> notice = ValueNotifier(null);

  /**
   * Bumped to ask the console input to take focus.
   */
  final ValueNotifier<int> focusConsoleRequest = ValueNotifier(0);

  /**
   * Bumped to ask the active editor to take focus.
   */
  final ValueNotifier<int> focusEditorRequest = ValueNotifier(0);

  Workspace? workspace;
  ProjectProfile _rootProfile = const ProjectProfile.generic();
  ProjectProfile projectProfile = const ProjectProfile.generic();
  List<BuildTask> _rootBuildTasks = const [];
  List<BuildTask> buildTasks = const [];
  ProjectRunConfig projectConfig = const ProjectRunConfig();
  final List<EditorDocument> docs = [];
  final List<String> _closedTabHistory = [];
  final List<({String path, int line, int column})> _navHistory = [];
  int _navIndex = -1;
  bool _navigating = false;
  int _active = -1;
  final Map<EditorDocument, Timer> _saveTimers = {};
  Timer? _persistTimer;
  String? shellCwd;

  EditorDocument? get active => _active >= 0 && _active < docs.length ? docs[_active] : null;
  int get activeIndex => _active;
  bool get canNavigateBack => _navIndex > 0;
  bool get canNavigateForward => _navIndex >= 0 && _navIndex < _navHistory.length - 1;

  // --- Workspace -----------------------------------------------------------

  Future<void> openFolder(String path, {bool restoreTabs = false}) async {
    if (!Directory(path).existsSync()) {
      notify('That folder no longer exists: $path', error: true);
      settings.recentFolders.remove(path);
      settings.save();
      notifyListeners();
      return;
    }
    await saveAll();
    await runner.stop(silent: true);
    diagnostics.clear();
    for (final d in List.of(docs)) {
      _disposeDoc(d);
    }
    docs.clear();
    _navHistory.clear();
    _navIndex = -1;
    _active = -1;
    workspace?.dispose();
    final ws = Workspace(p.normalize(path));
    ws.onFilesChanged = _onDiskChange;
    workspace = ws;
    projectConfig = ProjectRunConfig.load(ws.root);
    shellCwd = ws.root;
    console.cwd = ws.root;
    settings
      ..lastFolder = ws.root
      ..pushRecent(ws.root);
    if (restoreTabs) {
      for (final f in settings.lastOpenFiles) {
        if (File(f).existsSync()) await openFile(f, persist: false);
      }
      final idx = docs.indexWhere((d) => d.path == settings.lastActiveFile);
      if (idx >= 0) _active = idx;
    }
    refreshProjectProfile(rescanDisk: true);
    _persistNow();
    notifyListeners();
  }

  Future<void> closeFolder() async {
    await saveAll();
    await runner.stop(silent: true);
    diagnostics.clear();
    for (final d in List.of(docs)) {
      _disposeDoc(d);
    }
    docs.clear();
    _navHistory.clear();
    _navIndex = -1;
    _active = -1;
    workspace?.dispose();
    workspace = null;
    _rootProfile = const ProjectProfile.generic();
    projectProfile = const ProjectProfile.generic();
    _rootBuildTasks = const [];
    buildTasks = const [];
    projectConfig = const ProjectRunConfig();
    _closedTabHistory.clear();
    _navHistory.clear();
    _navIndex = -1;
    flutter.clear();
    if (sidebarTab == SidebarTab.flutter) sidebarTab = SidebarTab.explorer;
    settings.lastFolder = null;
    _rebuildExtensionCache();
    _persistNow();
    notifyListeners();
  }

  void removeRecent(String folder) {
    settings.recentFolders.removeWhere((f) => p.equals(f, folder));
    settings.save();
    notifyListeners();
  }

  Future<void> restoreSession() async {
    final last = settings.lastFolder;
    if (last != null && Directory(last).existsSync()) {
      await openFolder(last, restoreTabs: true);
    }
  }

  void _onDiskChange(Set<String> paths) {
    for (final d in docs) {
      if (paths.any((x) => p.equals(x, d.path))) d.reloadIfClean();
    }
  }

  // --- Documents -----------------------------------------------------------

  void _pushNavEntry(String path, int line, int column) {
    if (_navIndex < _navHistory.length - 1) {
      _navHistory.removeRange(_navIndex + 1, _navHistory.length);
    }
    if (_navHistory.isNotEmpty) {
      final last = _navHistory.last;
      if (p.equals(last.path, path) && (last.line - line).abs() <= 2) {
        _navHistory[_navHistory.length - 1] = (path: path, line: line, column: column);
        _navIndex = _navHistory.length - 1;
        return;
      }
    }
    _navHistory.add((path: path, line: line, column: column));
    if (_navHistory.length > 50) _navHistory.removeAt(0);
    _navIndex = _navHistory.length - 1;
  }

  void _recordLocation() {
    final cur = active;
    if (cur == null || cur.binary) return;
    final sel = cur.controller.selection;
    _pushNavEntry(cur.path, sel.extentIndex + 1, sel.extentOffset + 1);
  }

  /**
   * Navigates backward in the editor location history.
   */
  Future<void> navigateBack() async {
    if (_navIndex <= 0) return;
    final cur = active;
    if (cur != null && !cur.binary && _navIndex == _navHistory.length - 1) {
      final sel = cur.controller.selection;
      final line = sel.extentIndex + 1;
      final tail = _navHistory[_navIndex];
      if (!p.equals(tail.path, cur.path) || (tail.line - line).abs() > 2) {
        _pushNavEntry(cur.path, line, sel.extentOffset + 1);
      }
    }
    _navIndex--;
    final target = _navHistory[_navIndex];
    _navigating = true;
    try {
      await openFile(target.path, line: target.line, column: target.column);
    } finally {
      _navigating = false;
    }
    notifyListeners();
  }

  /**
   * Navigates forward in the editor location history.
   */
  Future<void> navigateForward() async {
    if (!canNavigateForward) return;
    _navIndex++;
    final target = _navHistory[_navIndex];
    _navigating = true;
    try {
      await openFile(target.path, line: target.line, column: target.column);
    } finally {
      _navigating = false;
    }
    notifyListeners();
  }

  /**
   * Jumps to the next (`delta > 0`) or previous (`delta < 0`) diagnostic in the
   * active file, or across files with problems when the active file is clean.
   *
   * @param delta direction (+1 for next, -1 for previous)
   */
  Future<void> jumpToDiagnostic(int delta) async {
    if (diagnostics.isEmpty) {
      notify('No problems found.');
      return;
    }
    final cur = active;
    if (cur != null) {
      final list = diagnostics.forFile(cur.path);
      if (list.isNotEmpty) {
        final sel = cur.controller.selection;
        final curLine = sel.extentIndex + 1;
        final curCol = sel.extentOffset + 1;
        Diagnostic? target;
        if (delta >= 0) {
          for (final d in list) {
            if (d.line > curLine || (d.line == curLine && d.column > curCol)) {
              target = d;
              break;
            }
          }
          target ??= list.first;
        } else {
          for (final d in list.reversed) {
            if (d.line < curLine || (d.line == curLine && d.column < curCol)) {
              target = d;
              break;
            }
          }
          target ??= list.last;
        }
        await openFile(target.path, line: target.line, column: target.column);
        return;
      }
    }
    final files = diagnostics.files;
    if (files.isEmpty) return;
    final list = diagnostics.forFile(delta >= 0 ? files.first : files.last);
    if (list.isEmpty) return;
    final target = delta >= 0 ? list.first : list.last;
    await openFile(target.path, line: target.line, column: target.column);
  }

  /**
   * Opens a file in a tab, or switches to its tab if already open.
   *
   * @param path    absolute path of the file
   * @param line    1-based line to reveal, if any
   * @param column  1-based column to place the cursor at
   * @param persist whether to record the change in the saved session
   * @return the document, or null when the file couldn't be read
   */
  Future<EditorDocument?> openFile(String path, {int? line, int? column, bool persist = true}) async {
    var idx = docs.indexWhere((d) => p.equals(d.path, path));
    final switchingOrJumping = idx != _active || line != null;
    if (!_navigating && persist && switchingOrJumping) {
      _recordLocation();
    }
    if (idx < 0) {
      final EditorDocument doc;
      try {
        doc = await EditorDocument.open(path);
      } catch (e) {
        notify("Couldn't open ${p.basename(path)}: ${_reason(e)}", error: true);
        return null;
      }
      doc.onTextChanged = () {
        diagnostics.markStale(doc.path);
        _scheduleAutoSave(doc);
      };
      doc.onSaved = () => checkSyntax(doc);
      doc.addListener(notifyListeners);
      checkSyntax(doc);
      idx = _active < 0 ? docs.length : _active + 1;
      docs.insert(idx, doc);
    }
    _active = idx;
    final doc = docs[idx];
    if (line != null) revealLine(doc, line, column ?? 1);
    if (!_navigating && persist && !doc.binary) {
      final sel = doc.controller.selection;
      _pushNavEntry(doc.path, line ?? (sel.extentIndex + 1), column ?? (sel.extentOffset + 1));
    }
    refreshProjectProfile(probeFlutter: false);
    if (persist) _persist();
    notifyListeners();
    focusEditorRequest.value++;
    return doc;
  }

  void revealLine(EditorDocument doc, int line, int column) {
    final c = doc.controller;
    final index = (line - 1).clamp(0, c.lineCount - 1);
    final offset = (column - 1).clamp(0, c.codeLines[index].text.length);
    c.selection = CodeLineSelection.collapsed(index: index, offset: offset);
    // The editor for this doc may not be mounted yet; wait two frames.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        try {
          c.makePositionCenterIfInvisible(CodeLinePosition(index: index, offset: offset));
        } catch (_) {}
      });
    });
  }

  /**
   * Runs the language's syntax-only check on the saved file and replaces
   * that file's problems with the result. No-op for languages without one.
   *
   * @param doc the document that was just saved or opened
   */
  void checkSyntax(EditorDocument doc) {
    if (doc.binary || doc.isDirty) return;
    final path = doc.path;
    _checker.check(path, (found) {
      if (docs.contains(doc) && !doc.isDirty) diagnostics.replaceFile(path, found);
    }, extraEnv: settings.pathEnv);
  }

  void activate(int index) {
    if (index < 0 || index >= docs.length || index == _active) return;
    if (!_navigating) _recordLocation();
    _active = index;
    final doc = docs[index];
    if (!_navigating && !doc.binary) {
      final sel = doc.controller.selection;
      _pushNavEntry(doc.path, sel.extentIndex + 1, sel.extentOffset + 1);
    }
    refreshProjectProfile(probeFlutter: false);
    _persist();
    notifyListeners();
    focusEditorRequest.value++;
  }

  void activateTabByNumber(int oneBased) {
    if (docs.isEmpty) return;
    final target = oneBased == 9 ? docs.length - 1 : oneBased - 1;
    if (target >= 0 && target < docs.length) activate(target);
  }

  void cycleTabs(int delta) {
    if (docs.length < 2) return;
    activate((_active + delta) % docs.length);
  }

  void moveTab(int from, int to) {
    if (from == to) return;
    final activeDoc = active;
    final d = docs.removeAt(from);
    docs.insert(to.clamp(0, docs.length), d);
    _active = activeDoc == null ? -1 : docs.indexOf(activeDoc);
    _persist();
    notifyListeners();
  }

  /**
   * Closes a tab. Unsaved changes are written first unless discarded;
   * if that save fails, the tab stays open.
   *
   * @param index   position of the tab
   * @param discard close without saving
   */
  Future<void> closeTab(int index, {bool discard = false}) async {
    if (index < 0 || index >= docs.length) return;
    final doc = docs[index];
    if (!discard && doc.isDirty) {
      final ok = await doc.save();
      if (!ok) {
        notify("Couldn't save ${doc.name}, so it stayed open: ${doc.lastError}", error: true);
        return;
      }
    }
    docs.removeAt(index);
    _closedTabHistory.removeWhere((p0) => p.equals(p0, doc.path));
    _closedTabHistory.add(doc.path);
    if (_closedTabHistory.length > 20) _closedTabHistory.removeAt(0);
    _disposeDoc(doc);
    if (_active >= docs.length) _active = docs.length - 1;
    if (index < _active) _active--;
    refreshProjectProfile(probeFlutter: false);
    _persist();
    notifyListeners();
  }

  Future<void> reopenClosedTab() async {
    while (_closedTabHistory.isNotEmpty) {
      final path = _closedTabHistory.removeLast();
      if (File(path).existsSync()) {
        await openFile(path);
        return;
      }
    }
    notify('No recently closed tab to reopen.');
  }

  Future<void> closeWhere(bool Function(EditorDocument d) test) async {
    for (var i = docs.length - 1; i >= 0; i--) {
      if (test(docs[i])) await closeTab(i);
    }
  }

  void _disposeDoc(EditorDocument d) {
    _saveTimers.remove(d)?.cancel();
    d.removeListener(notifyListeners);
    d.dispose();
  }

  // --- Saving --------------------------------------------------------------

  void _scheduleAutoSave(EditorDocument doc) {
    if (!doc.isDirty) return;
    _saveTimers[doc]?.cancel();
    _saveTimers[doc] = Timer(Duration(milliseconds: settings.autoSaveDelayMs), () async {
      _saveTimers.remove(doc);
      if (!docs.contains(doc)) return;
      final ok = await doc.save();
      if (!ok) notify("Auto-save couldn't write ${doc.name}: ${doc.lastError}", error: true);
    });
  }

  Future<void> saveActive() async {
    final d = active;
    if (d == null) return;
    _saveTimers.remove(d)?.cancel();
    final ok = await d.save(force: true);
    if (!ok) notify("Couldn't save ${d.name}: ${d.lastError}", error: true);
  }

  /**
   * Flushes every modified buffer to disk.
   *
   * @return false if any write failed
   */
  Future<bool> saveAll() async {
    var ok = true;
    for (final d in List.of(docs)) {
      _saveTimers.remove(d)?.cancel();
      if (d.isDirty && !await d.save()) {
        ok = false;
        notify("Couldn't save ${d.name}: ${d.lastError}", error: true);
      }
    }
    return ok;
  }

  int get dirtyCount => docs.where((d) => d.isDirty).length;

  // --- Extensions & Adaptive Tooling --------------------------------------

  List<ExtensionState> _extensionStates = const [];
  Set<ExtensionId> _activeExtensions = const {};

  void _rebuildExtensionCache() {
    final disabled = settings.disabledExtensions.toSet();
    final states = <ExtensionState>[];
    final activeSet = <ExtensionId>{};
    for (final ext in builtInExtensions) {
      final compatible = workspace != null && ext.matches(projectProfile);
      final st = ExtensionState(
        extension: ext,
        compatible: compatible,
        userDisabled: disabled.contains(ext.id.name),
      );
      states.add(st);
      if (st.active) activeSet.add(ext.id);
    }
    _extensionStates = List.unmodifiable(states);
    _activeExtensions = Set.unmodifiable(activeSet);
  }

  List<ExtensionState> get extensionStates => _extensionStates;

  bool isExtensionActive(ExtensionId id) => _activeExtensions.contains(id);

  void toggleExtension(ExtensionId id) {
    final key = id.name;
    if (settings.disabledExtensions.contains(key)) {
      settings.disabledExtensions.remove(key);
    } else {
      settings.disabledExtensions.add(key);
    }
    refreshProjectProfile(probeFlutter: id == ExtensionId.flutter);
    _persist();
    notifyListeners();
  }

  void refreshProjectProfile({bool probeFlutter = true, bool rescanDisk = false}) {
    final ws = workspace;
    if (ws == null) {
      _rootProfile = const ProjectProfile.generic();
      projectProfile = const ProjectProfile.generic();
      _rootBuildTasks = const [];
      buildTasks = const [];
      _rebuildExtensionCache();
      flutter.clear();
      if (sidebarTab == SidebarTab.flutter) sidebarTab = SidebarTab.explorer;
      return;
    }

    if (rescanDisk || _rootProfile.primaryKind == ProjectKind.generic && _rootProfile.kinds.isEmpty) {
      _rootProfile = ProjectProfile.detect(ws.root);
      _rootBuildTasks = detectBuildTasks(ws.root);
    }
    projectProfile = _rootProfile.withActiveFile(active?.path);
    _rebuildExtensionCache();

    final combined = <BuildTask>[..._rootBuildTasks];
    final seen = combined.map((t) => t.command).toSet();
    for (final st in _extensionStates) {
      if (!st.active) continue;
      for (final t in st.extension.tasksBuilder(projectProfile, ws.root)) {
        if (seen.add(t.command)) combined.add(t);
      }
    }
    buildTasks = combined;

    if (!isExtensionActive(ExtensionId.flutter)) {
      flutter.clear();
      if (sidebarTab == SidebarTab.flutter) sidebarTab = SidebarTab.explorer;
    } else if (probeFlutter && flutter.devices.isEmpty && !flutter.loading) {
      unawaited(flutter.refresh(extraEnv: settings.pathEnv));
    }
  }

  void trimResources() {
    workspace?.trimCache();
    console.trimMemory();
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    notify('Trimmed workspace and console caches');
  }

  // --- Run -----------------------------------------------------------------

  Map<String, String> get _runEnv {
    final base = <String, String>{...settings.pathEnv, ...projectConfig.env};
    final venv = projectProfile.pythonVenvPath;
    if (venv != null && isExtensionActive(ExtensionId.python)) {
      final sep = Platform.isWindows ? ';' : ':';
      final current = base['PATH'] ?? Platform.environment['PATH'] ?? '';
      base['PATH'] = current.isEmpty ? venv : '$venv$sep$current';
    }
    return base;
  }

  Future<void> saveProjectConfig(ProjectRunConfig cfg) async {
    final ws = workspace;
    if (ws == null) return;
    await cfg.save(ws.root);
    projectConfig = cfg;
    notifyListeners();
  }

  /**
   * Launches the open Flutter project on the selected device/emulator in
   * interactive mode so Hot Reload (`r`) and Hot Restart (`R`) work live.
   */
  Future<void> runFlutterApp() async {
    final ws = workspace;
    if (ws == null) return;
    if (!await saveAll()) {
      console.writeln('Run cancelled: some files could not be saved.', LineKind.failure);
      return;
    }
    showConsole();
    bottomTab.value = BottomTab.console;
    focusConsoleRequest.value++;
    if (settings.clearConsoleOnRun) console.clear();

    final deviceId = flutter.selectedDevice?.id;
    final cmd = deviceId != null ? 'flutter run -d "$deviceId"' : 'flutter run';
    console.writeln('Flutter: Launching on ${flutter.selectedDevice?.name ?? 'default device'}', LineKind.system);
    console.writeln('> $cmd', LineKind.system);
    await runner.runShell(cmd, projectConfig.resolveCwd(ws.root), extraEnv: _runEnv, flutterRun: true);
  }

  Future<void> flutterHotReload() async {
    if (!runner.isFlutterRun || !runner.acceptsInput) {
      notify('Start a Flutter app first to Hot Reload.');
      return;
    }
    await saveAll();
    runner.sendRawKey('r', echoLabel: '⚡ Performing Hot Reload…');
  }

  Future<void> flutterHotRestart() async {
    if (!runner.isFlutterRun || !runner.acceptsInput) {
      notify('Start a Flutter app first to Hot Restart.');
      return;
    }
    await saveAll();
    runner.sendRawKey('R', echoLabel: '↻ Performing Hot Restart…');
  }

  String? findCppSibling(String filePath) {
    final ext = p.extension(filePath).toLowerCase();
    const headers = {'.h', '.hpp', '.hh', '.hxx'};
    const sources = {'.cpp', '.cc', '.cxx', '.c'};
    final candidates = headers.contains(ext)
        ? sources
        : (sources.contains(ext) ? headers : const <String>{});
    if (candidates.isEmpty) return null;
    final dir = p.dirname(filePath);
    final stem = p.basenameWithoutExtension(filePath);
    for (final targetExt in candidates) {
      final f = File(p.join(dir, '$stem$targetExt'));
      if (f.existsSync()) return f.path;
    }
    return null;
  }

  Future<void> switchCppHeaderSource() async {
    final d = active;
    if (d == null) return;
    final sibling = findCppSibling(d.path);
    if (sibling == null) {
      notify('No matching header/source file found next to ${d.name}.');
      return;
    }
    await openFile(sibling);
  }

  Future<void> formatActive() async {
    final d = active;
    if (d == null || d.binary || d.readOnly) {
      notify('Open an editable file to format it.');
      return;
    }
    final saved = await d.save(force: true);
    if (!saved) {
      notify('Could not save ${d.name} before formatting.', error: true);
      return;
    }
    final res = await CodeFormatter.formatFile(d.path, extraEnv: _runEnv);
    if (res.ok) {
      await d.reloadIfClean();
      notify(res.message);
    } else {
      notify(res.message, error: true);
    }
  }

  void moveActiveLine(int delta) {
    final d = active;
    if (d == null || d.binary || d.readOnly) return;
    moveLine(d.controller, delta);
  }

  void duplicateActiveLine() {
    final d = active;
    if (d == null || d.binary || d.readOnly) return;
    duplicateLine(d.controller);
  }

  /**
   * Deletes the current line in the active editor buffer.
   */
  void deleteActiveLine() {
    final d = active;
    if (d == null || d.binary || d.readOnly) return;
    deleteLine(d.controller);
  }

  /**
   * One-click run: flush all buffers to disk, then run the project's custom
   * command if configured, launch Flutter if the Flutter extension is active,
   * or hand the active file to its external compiler or interpreter.
   */
  Future<void> runActive() async {
    final customRun = projectConfig.runCommand?.trim();
    if (customRun != null && customRun.isNotEmpty && workspace != null) {
      if (!await saveAll()) {
        console.writeln('Run cancelled: some files could not be saved.', LineKind.failure);
        return;
      }
      showConsole();
      bottomTab.value = BottomTab.console;
      focusConsoleRequest.value++;
      if (settings.clearConsoleOnRun) console.clear();
      final cwd = projectConfig.resolveCwd(workspace!.root);
      console.writeln('> $customRun', LineKind.system);
      await runner.runShell(customRun, cwd, extraEnv: _runEnv);
      return;
    }

    final d = active;
    final ws = workspace;
    final ext = d == null ? '' : p.extension(d.path).toLowerCase();
    if (ws != null &&
        isExtensionActive(ExtensionId.flutter) &&
        (d == null || (p.isWithin(ws.root, d.path) && ext == '.dart' && !settings.runOverrides.containsKey(ext)))) {
      await runFlutterApp();
      return;
    }

    if (d == null) {
      notify('Open a file to run it.');
      return;
    }
    if (!d.language.runnable && !settings.runOverrides.containsKey(ext)) {
      notify('${d.language.name} files have no run command. Add one in Settings.');
      return;
    }
    if (!await saveAll()) {
      console.writeln('Run cancelled: some files could not be saved.', LineKind.failure);
      return;
    }
    showConsole();
    bottomTab.value = BottomTab.console;
    focusConsoleRequest.value++;
    diagnostics.replaceFile(d.path, const []);
    await runner.runFile(
      d.path,
      overrides: settings.runOverrides,
      clear: settings.clearConsoleOnRun,
      extraEnv: _runEnv,
    );
  }

  Future<void> stopRun() => runner.stop();

  /**
   * Executes a detected project-level build task (Gradle, CMake, Cargo, etc.)
   * in the workspace root directory.
   */
  Future<void> runBuildTask(BuildTask task) async {
    final ws = workspace;
    if (ws == null) return;
    if (!await saveAll()) {
      console.writeln('Build cancelled: some files could not be saved.', LineKind.failure);
      return;
    }
    showConsole();
    bottomTab.value = BottomTab.console;
    focusConsoleRequest.value++;
    if (settings.clearConsoleOnRun) console.clear();
    console.writeln('${task.tool}: ${task.label}', LineKind.system);
    console.writeln('> ${task.command}', LineKind.system);
    await runner.runShell(task.command, projectConfig.resolveCwd(ws.root), extraEnv: _runEnv);
  }

  Future<void> runPrimaryBuild() async {
    final customBuild = projectConfig.buildCommand?.trim();
    if (customBuild != null && customBuild.isNotEmpty && workspace != null) {
      await runBuildTask(BuildTask(tool: 'Project', label: 'Custom build', command: customBuild));
      return;
    }
    if (buildTasks.isEmpty) {
      notify('No build tool (Gradle, Maven, CMake, Cargo, npm, etc.) found in this folder.');
      return;
    }
    await runBuildTask(buildTasks.first);
  }

  /**
   * Handles a line typed into the console: goes to the running program's
   * stdin, or runs as a command when nothing is running.
   *
   * @param line the text the user entered
   */
  Future<void> submitConsole(String line) async {
    if (runner.acceptsInput) {
      runner.sendInput(line);
      return;
    }
    final cmd = line.trim();
    final cwd = shellCwd ?? workspace?.root ?? Directory.current.path;
    if (cmd.isEmpty) return;
    console.writeln('${_promptFor(cwd)}$cmd', LineKind.input);
    if (cmd == 'cls' || cmd == 'clear') {
      console.clear();
      return;
    }
    final cd = RegExp(r'^cd(?:\s+/d)?\s*(.*)$', caseSensitive: false).firstMatch(cmd);
    if (cd != null) {
      final arg = cd[1]!.trim().replaceAll('"', '');
      if (arg.isEmpty) {
        console.writeln(cwd, LineKind.stdout);
        return;
      }
      final target = p.normalize(p.isAbsolute(arg) ? arg : p.join(cwd, arg));
      if (Directory(target).existsSync()) {
        shellCwd = target;
        console.cwd = target;
        notifyListeners();
      } else {
        console.writeln('The system cannot find the path specified: $target', LineKind.stderr);
      }
      return;
    }
    await saveAll();
    await runner.runShell(cmd, cwd, extraEnv: settings.pathEnv);
  }

  String get shellPrompt => _promptFor(shellCwd ?? workspace?.root ?? Directory.current.path);
  String _promptFor(String cwd) => '$cwd> ';

  // --- Workspace file operations that touch open tabs ----------------------

  Future<void> renameEntry(FsEntry e, String newName) async {
    final ws = workspace;
    if (ws == null) return;
    try {
      // Save first so the rename carries the latest text.
      await saveAll();
      final target = await ws.rename(e, newName);
      if (!e.isDir) {
        diagnostics.replaceFile(e.path, const []);
      } else {
        for (final f in diagnostics.files) {
          if (p.isWithin(e.path, f)) diagnostics.replaceFile(f, const []);
        }
      }
      for (final d in docs) {
        if (p.equals(d.path, e.path)) {
          d.path = target;
          checkSyntax(d);
        } else if (e.isDir && p.isWithin(e.path, d.path)) {
          d.path = p.join(target, p.relative(d.path, from: e.path));
          checkSyntax(d);
        }
      }
      _persist();
      notifyListeners();
    } catch (err) {
      notify("Couldn't rename ${e.name}: ${_reason(err)}", error: true);
    }
  }

  Future<void> deleteEntry(FsEntry e) async {
    final ws = workspace;
    if (ws == null) return;
    await closeWhere((d) => p.equals(d.path, e.path) || (e.isDir && p.isWithin(e.path, d.path)));
    try {
      await ws.delete(e);
      if (!e.isDir) diagnostics.replaceFile(e.path, const []);
    } catch (err) {
      notify("Couldn't delete ${e.name}: ${_reason(err)}", error: true);
    }
  }

  Future<void> createEntry(String dir, String name, {required bool folder}) async {
    final ws = workspace;
    if (ws == null) return;
    try {
      if (folder) {
        await ws.createFolder(dir, name);
      } else {
        final path = await ws.createFile(dir, name);
        await openFile(path);
      }
    } catch (err) {
      notify("Couldn't create $name: ${_reason(err)}", error: true);
    }
  }

  // --- Layout & preferences ------------------------------------------------

  void toggleSidebar() {
    settings.sidebarVisible = !settings.sidebarVisible;
    _persist();
    notifyListeners();
  }

  void toggleConsole() {
    settings.consoleVisible = !settings.consoleVisible;
    _persist();
    notifyListeners();
    if (settings.consoleVisible) focusConsoleRequest.value++;
  }

  void showConsole() {
    if (settings.consoleVisible) return;
    settings.consoleVisible = true;
    _persist();
    notifyListeners();
  }

  void setSidebarWidth(double w) {
    settings.sidebarWidth = w.clamp(170, 560);
    notifyListeners();
    _persist();
  }

  void setConsoleHeight(double h) {
    settings.consoleHeight = h.clamp(90, 900);
    notifyListeners();
    _persist();
  }

  void zoom(double delta) {
    settings.fontSize = (settings.fontSize + delta).clamp(9, 32);
    _persist();
    notifyListeners();
  }

  void resetZoom() {
    settings.fontSize = 14;
    _persist();
    notifyListeners();
  }

  void toggleWordWrap() {
    settings.wordWrap = !settings.wordWrap;
    _persist();
    notifyListeners();
  }

  void updateSettings(void Function(Settings s) change) {
    change(settings);
    _persist();
    notifyListeners();
  }

  void notify(String message, {bool error = false}) => notice.value = Notice(message, error: error);

  void _persist() {
    settings
      ..lastOpenFiles = docs.map((d) => d.path).toList()
      ..lastActiveFile = active?.path;
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(milliseconds: 400), settings.save);
  }

  void _persistNow() {
    _persistTimer?.cancel();
    settings
      ..lastOpenFiles = docs.map((d) => d.path).toList()
      ..lastActiveFile = active?.path
      ..save();
  }

  /**
   * Synchronous flush used on app exit.
   */
  Future<void> shutdown() async {
    await saveAll();
    await runner.stop(silent: true);
    _persistTimer?.cancel();
    settings
      ..lastOpenFiles = docs.map((d) => d.path).toList()
      ..lastActiveFile = active?.path
      ..save();
  }

  static String _reason(Object e) {
    if (e is FileSystemException) {
      return e.osError?.message.trim().isNotEmpty == true ? e.osError!.message.trim() : e.message;
    }
    return e.toString();
  }

  @override
  void dispose() {
    for (final t in _saveTimers.values) {
      t.cancel();
    }
    workspace?.dispose();
    flutter.dispose();
    agent.dispose();
    runner.dispose();
    diagnostics.dispose();
    console.dispose();
    super.dispose();
  }
}

/**
 * Root Riverpod provider for the application's [IdeController].
 */
final ideProvider = ChangeNotifierProvider<IdeController>((ref) => IdeController(Settings.load()));

/**
 * Riverpod provider for the active [Runner] instance.
 */
final runnerProvider = ChangeNotifierProvider<Runner>((ref) => ref.read(ideProvider).runner);

/**
 * Riverpod provider for the integrated [ConsoleBuffer].
 */
final consoleProvider = ChangeNotifierProvider<ConsoleBuffer>((ref) => ref.read(ideProvider).console);

/**
 * Riverpod provider for the [DiagnosticsStore].
 */
final diagnosticsProvider = ChangeNotifierProvider<DiagnosticsStore>((ref) => ref.read(ideProvider).diagnostics);
