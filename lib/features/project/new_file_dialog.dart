import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'package:simple_ide/app/ide_controller.dart';
import 'package:simple_ide/features/project/file_template.dart';
import 'package:simple_ide/shared/tokens.dart';
import 'package:simple_ide/shared/widgets.dart';

export 'package:simple_ide/features/project/file_template.dart';

/**
 * Opens the JetBrains-style New File / Directory popup for [targetDir]
 * and opens the primary created file in the editor.
 *
 * @param targetDir      directory in which the entry will be created
 * @param initialKindId  optional template id to pre-select (e.g. `directory`)
 * @return absolute path of the primary created file or directory, or null if cancelled
 */
Future<String?> showNewFileDialog(
  BuildContext context,
  IdeController ide, {
  required String targetDir,
  String? initialKindId,
}) async {
  final ws = ide.workspace;
  final lang = detectProjectLanguage(
    targetDir,
    activeFilePath: ide.active?.path,
    workspaceFiles: ws?.allFiles(limit: 200) ?? const [],
  );
  final kinds = orderedKindsFor(lang);
  final result = await showDialog<({List<String> paths, bool isDir})>(
    context: context,
    barrierColor: Colors.black38,
    builder: (ctx) => _NewFileDialog(
      targetDir: targetDir,
      relDir: ws == null ? targetDir : p.relative(targetDir, from: p.dirname(ws.root)),
      kinds: kinds,
      projectLangId: lang,
      initialKindId: initialKindId,
    ),
  );
  if (result == null || result.paths.isEmpty) return null;
  ws?.expanded.add(targetDir);
  if (result.isDir) {
    ws?.expanded.add(result.paths.first);
  }
  ws?.refresh(targetDir);
  if (!result.isDir) {
    await ide.openFile(result.paths.first);
  }
  return result.paths.first;
}

typedef _ListEntry = ({String? header, NewFileKind? kind});

class _NewFileDialog extends StatefulWidget {
  const _NewFileDialog({
    required this.targetDir,
    required this.relDir,
    required this.kinds,
    this.projectLangId,
    this.initialKindId,
  });

  final String targetDir;
  final String relDir;
  final List<NewFileKind> kinds;
  final String? projectLangId;
  final String? initialKindId;

  @override
  State<_NewFileDialog> createState() => _NewFileDialogState();
}

class _NewFileDialogState extends State<_NewFileDialog> {
  static const _headerH = 24.0;
  static const _rowH = 28.0;

  final _name = TextEditingController();
  final _namespace = TextEditingController();
  final _listScroll = ScrollController();

  late final List<_ListEntry> _entries = _buildEntries();
  late NewFileKind _selected = _pickInitial();
  String _headerExt = '.h';
  bool _createPair = true;
  bool _usePragmaOnce = true;
  int _previewTab = 0;
  String? _error;

  NewFileKind _pickInitial() {
    if (widget.initialKindId != null) {
      for (final k in widget.kinds) {
        if (k.id == widget.initialKindId) return k;
      }
    }
    return widget.kinds.first;
  }

  List<_ListEntry> _buildEntries() {
    final lang = widget.projectLangId;
    if (lang == null) {
      return [for (final k in widget.kinds) (header: null, kind: k)];
    }
    final recommended = widget.kinds.where((k) => k.langId == lang).toList();
    final others = widget.kinds.where((k) => k.langId != lang).toList();
    return [
      if (recommended.isNotEmpty) (header: 'Recommended', kind: null),
      for (final k in recommended) (header: null, kind: k),
      if (others.isNotEmpty) (header: 'All Templates', kind: null),
      for (final k in others) (header: null, kind: k),
    ];
  }

  @override
  void dispose() {
    _name.dispose();
    _namespace.dispose();
    _listScroll.dispose();
    super.dispose();
  }

  void _selectKind(NewFileKind kind) {
    setState(() {
      _selected = kind;
      _previewTab = 0;
      _error = null;
    });
    _scrollToKind(kind);
  }

  void _moveSelection(int delta) {
    final idx = widget.kinds.indexOf(_selected);
    final next = (idx + delta).clamp(0, widget.kinds.length - 1);
    _selectKind(widget.kinds[next]);
  }

  void _scrollToKind(NewFileKind kind) {
    if (!_listScroll.hasClients) return;
    var y = 6.0;
    for (final entry in _entries) {
      final h = entry.header != null ? _headerH : _rowH;
      if (entry.kind?.id == kind.id) {
        final view = _listScroll.position.viewportDimension;
        if (y < _listScroll.offset) {
          _listScroll.jumpTo((y - 4).clamp(0.0, _listScroll.position.maxScrollExtent));
        } else if (y + h > _listScroll.offset + view) {
          _listScroll.jumpTo((y + h - view + 4).clamp(0.0, _listScroll.position.maxScrollExtent));
        }
        return;
      }
      y += h;
    }
  }

  List<PlannedFile> _planFor(String rawName) {
    return planNewFiles(
      kind: _selected,
      rawName: rawName,
      namespace: _namespace.text.trim(),
      headerExt: _headerExt,
      createPair: _createPair,
      usePragmaOnce: _usePragmaOnce,
    );
  }

  String _sampleNameFor(NewFileKind k) => switch (k.id) {
        'directory' => 'models',
        'py_pkg' => 'utils',
        'py_file' || 'py_script' => 'app',
        'c_source' || 'c_header' => 'math_utils',
        'java_class' || 'java_interface' || 'java_record' || 'java_enum' => 'com.app.User',
        'dart_file' || 'dart_class' => 'UserModel',
        'flutter_stateless' || 'flutter_stateful' => 'UserCard',
        'html_file' => 'index',
        'css_file' => 'styles',
        'json_file' => 'config',
        'md_file' => 'NOTES',
        'go_file' => 'main',
        'rust_mod' => 'mod',
        'empty' => 'notes.txt',
        _ => 'Player',
      };

  String _hintFor(NewFileKind k) => switch (k.id) {
        'directory' => 'models or src/models',
        'java_class' || 'java_interface' || 'java_record' || 'java_enum' => 'User or com.app.User',
        'flutter_stateless' || 'flutter_stateful' || 'dart_class' => 'UserCard or widgets/UserCard',
        'py_pkg' => 'utils or core/utils',
        'empty' => 'main.c, notes.txt, src/util.cpp',
        _ => 'Player or entities/Player',
      };

  Future<void> _submit() async {
    final raw = _name.text.trim();
    if (raw.isEmpty) {
      setState(() => _error = 'Enter a name');
      return;
    }
    if (RegExp(r'[<>:"|?*]').hasMatch(raw)) {
      setState(() => _error = 'Names can\'t contain < > : " | ? *');
      return;
    }
    final ns = _namespace.text.trim();
    if (_selected.supportsNamespace && ns.isNotEmpty && !RegExp(r'^[A-Za-z_]\w*(::[A-Za-z_]\w*)*$').hasMatch(ns)) {
      setState(() => _error = 'Namespace must look like app or app::core');
      return;
    }
    final planned = _planFor(raw);
    for (final item in planned) {
      final full = p.join(widget.targetDir, item.relPath);
      if (File(full).existsSync() || Directory(full).existsSync()) {
        setState(() => _error = '${item.relPath} already exists');
        return;
      }
    }
    try {
      final paths = <String>[];
      var createdDir = false;
      for (final item in planned) {
        final full = p.join(widget.targetDir, item.relPath);
        if (item.isDir) {
          await Directory(full).create(recursive: true);
          createdDir = true;
        } else {
          await File(full).create(recursive: true);
          if (item.content.isNotEmpty) await File(full).writeAsString(item.content);
        }
        paths.add(full);
      }
      if (mounted) Navigator.of(context).pop((paths: paths, isDir: createdDir));
    } catch (e) {
      if (mounted) setState(() => _error = 'Couldn\'t create: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final raw = _name.text.trim();
    final previewPlanned = _planFor(raw.isEmpty ? _sampleNameFor(_selected) : raw);
    final activeTab = _previewTab.clamp(0, previewPlanned.length - 1);
    final livePlanned = raw.isEmpty ? const <PlannedFile>[] : previewPlanned;
    final outputSummary = livePlanned.map((e) => e.relPath).join(' + ');

    return Dialog(
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.arrowDown): () => _moveSelection(1),
          const SingleActivator(LogicalKeyboardKey.arrowUp): () => _moveSelection(-1),
          const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).pop(),
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680, maxHeight: 460),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(),
              _buildSpotlightInput(outputSummary),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final compact = box.maxWidth < 490;
                    if (compact) {
                      return _buildKindList(width: box.maxWidth);
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildKindList(width: 224),
                        Expanded(child: _buildPreviewAndOptions(previewPlanned, activeTab, isPlaceholder: raw.isEmpty)),
                      ],
                    );
                  },
                ),
              ),
              _buildFooter(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      height: 40,
      padding: const EdgeInsets.only(left: 16, right: 10),
      decoration: const BoxDecoration(
        color: Tk.sidebar,
        border: Border(bottom: BorderSide(color: Tk.border)),
      ),
      child: Row(
        children: [
          Text(
            'New ${_selected.label}',
            style: Tk.ui.copyWith(fontSize: 13.5, fontWeight: FontWeight.w600, color: Tk.textStrong),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'in ${widget.relDir}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Tk.uiSmall.copyWith(color: Tk.textFaint),
            ),
          ),
          IconBtn(icon: Icons.close_rounded, tooltip: 'Close', onPressed: () => Navigator.of(context).pop()),
        ],
      ),
    );
  }

  Widget _buildSpotlightInput(String outputSummary) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: const BoxDecoration(
        color: Tk.editor,
        border: Border(bottom: BorderSide(color: Tk.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _name,
            autofocus: true,
            style: Tk.code.copyWith(fontSize: 13.5, color: Tk.textStrong),
            decoration: InputDecoration(
              hintText: _hintFor(_selected),
              prefixIcon: Padding(
                padding: const EdgeInsets.only(left: 10, right: 8),
                child: _selected.isDirectory
                    ? const Icon(Icons.folder_rounded, size: 16, color: Tk.accent)
                    : LangBadge(path: _selected.badgePath),
              ),
              prefixIconConstraints: const BoxConstraints(minWidth: 32, minHeight: 20),
              suffixIcon: outputSummary.isEmpty
                  ? null
                  : Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Align(
                        widthFactor: 1,
                        alignment: Alignment.centerRight,
                        child: Container(
                          constraints: const BoxConstraints(maxWidth: 210),
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: Tk.editor,
                            borderRadius: Tk.radius,
                            border: Border.all(color: Tk.borderStrong),
                          ),
                          child: Text(
                            outputSummary,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Tk.code.copyWith(fontSize: 11, color: Tk.accent),
                          ),
                        ),
                      ),
                    ),
              suffixIconConstraints: const BoxConstraints(maxHeight: 28),
              errorText: _error,
              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            ),
            onChanged: (_) => setState(() => _error = null),
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
    );
  }

  Widget _buildKindList({required double width}) {
    return Container(
      width: width,
      decoration: const BoxDecoration(
        color: Tk.sidebar,
        border: Border(right: BorderSide(color: Tk.border)),
      ),
      child: ListView.builder(
        controller: _listScroll,
        padding: const EdgeInsets.symmetric(vertical: 6),
        itemCount: _entries.length,
        itemBuilder: (context, i) {
          final entry = _entries[i];
          if (entry.header != null) {
            return SizedBox(
              height: _headerH,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 10, 2),
                child: Text(
                  entry.header!.toUpperCase(),
                  style: Tk.uiSmall.copyWith(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.6,
                    color: Tk.textFaint,
                  ),
                ),
              ),
            );
          }
          final k = entry.kind!;
          return SizedBox(
            height: _rowH,
            child: _KindRow(
              kind: k,
              selected: k.id == _selected.id,
              onTap: () => _selectKind(k),
            ),
          );
        },
      ),
    );
  }

  Widget _buildPreviewAndOptions(List<PlannedFile> planned, int activeTab, {required bool isPlaceholder}) {
    final activeFile = planned[activeTab];
    final hasOptions = _selected.supportsNamespace || _selected.isCppClass || _selected.supportsGuard;
    return Container(
      color: Tk.editor,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hasOptions) ...[
            _buildOptionsStrip(),
            const SizedBox(height: 10),
          ],
          Row(
            children: [
              Text(
                isPlaceholder ? 'Template Preview' : 'Output Preview',
                style: Tk.uiSmall.copyWith(color: Tk.textMuted, fontWeight: FontWeight.w600),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (var i = 0; i < planned.length; i++) ...[
                        if (i > 0) const SizedBox(width: 4),
                        OptionPill(
                          label: p.basename(planned[i].relPath),
                          active: i == activeTab,
                          onTap: () => setState(() => _previewTab = i),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Expanded(
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Tk.chrome,
                borderRadius: Tk.radius,
                border: Border.all(color: Tk.border),
              ),
              child: SingleChildScrollView(
                child: activeFile.isDir
                    ? Row(
                        children: [
                          const Icon(Icons.folder_open_rounded, size: 15, color: Tk.accent),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '${widget.relDir}${Platform.pathSeparator}${activeFile.relPath}${Platform.pathSeparator}',
                              style: Tk.code.copyWith(fontSize: 12, color: Tk.text),
                            ),
                          ),
                        ],
                      )
                    : Text(
                        activeFile.content.isEmpty ? '// Empty file: ${activeFile.relPath}' : activeFile.content,
                        style: Tk.code.copyWith(
                          fontSize: 11.5,
                          height: 1.45,
                          color: activeFile.content.isEmpty ? Tk.textFaint : Tk.text,
                        ),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOptionsStrip() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_selected.supportsNamespace)
          TextField(
            controller: _namespace,
            style: Tk.code.copyWith(fontSize: 12),
            decoration: const InputDecoration(
              labelText: 'Namespace (optional)',
              hintText: 'app::core',
              isDense: true,
              contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            ),
            onChanged: (_) => setState(() => _error = null),
            onSubmitted: (_) => _submit(),
          ),
        if (_selected.isCppClass || _selected.supportsGuard) ...[
          if (_selected.supportsNamespace) const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (_selected.isCppClass) ...[
                InkWell(
                  onTap: () => setState(() {
                    _createPair = !_createPair;
                    _previewTab = 0;
                  }),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 16,
                        height: 16,
                        child: Checkbox(
                          value: _createPair,
                          onChanged: (v) => setState(() {
                            _createPair = v ?? true;
                            _previewTab = 0;
                          }),
                          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text('Create .cpp', style: Tk.uiSmall.copyWith(color: Tk.text)),
                    ],
                  ),
                ),
                OptionPill(label: '.h', active: _headerExt == '.h', onTap: () => setState(() => _headerExt = '.h')),
                OptionPill(label: '.hpp', active: _headerExt == '.hpp', onTap: () => setState(() => _headerExt = '.hpp')),
              ],
              if (_selected.supportsGuard) ...[
                OptionPill(
                  label: '#pragma once',
                  active: _usePragmaOnce,
                  onTap: () => setState(() => _usePragmaOnce = true),
                ),
                OptionPill(
                  label: '#ifndef',
                  active: !_usePragmaOnce,
                  onTap: () => setState(() => _usePragmaOnce = false),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildFooter() {
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: const BoxDecoration(
        color: Tk.sidebar,
        border: Border(top: BorderSide(color: Tk.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Up/Down Kind · Enter Create · Esc Close',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Tk.uiSmall.copyWith(color: Tk.textFaint),
            ),
          ),
          const SizedBox(width: 8),
          GhostButton(label: 'Cancel', onPressed: () => Navigator.of(context).pop()),
          const SizedBox(width: 8),
          PrimaryButton(label: 'Create', onPressed: _submit),
        ],
      ),
    );
  }
}

class _KindRow extends StatefulWidget {
  const _KindRow({required this.kind, required this.selected, required this.onTap});

  final NewFileKind kind;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_KindRow> createState() => _KindRowState();
}

class _KindRowState extends State<_KindRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final k = widget.kind;
    final sel = widget.selected;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: sel ? Tk.listActive : (_hover ? Tk.hover : Colors.transparent),
            border: Border(left: BorderSide(color: sel ? Tk.accent : Colors.transparent, width: 2)),
          ),
          child: Row(
            children: [
              k.isDirectory
                  ? const SizedBox(
                      width: 18,
                      child: Icon(Icons.folder_rounded, size: 15, color: Color(0xFF8A9BB8)),
                    )
                  : LangBadge(path: k.badgePath),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  k.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Tk.ui.copyWith(
                    fontSize: 12.5,
                    color: sel || _hover ? Tk.textStrong : Tk.text,
                    fontWeight: sel ? FontWeight.w500 : FontWeight.w400,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                k.extHint,
                style: Tk.code.copyWith(
                  fontSize: 10.5,
                  color: sel ? Tk.accent : Tk.textFaint,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
