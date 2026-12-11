import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:re_editor/re_editor.dart';

import 'package:simple_ide/features/runner/console.dart';
import 'package:simple_ide/app/ide_controller.dart';
import 'package:simple_ide/features/explorer/workspace.dart';
import 'package:simple_ide/shared/tokens.dart';
import 'package:simple_ide/features/diagnostics/diagnostic_layers.dart';
import 'package:simple_ide/features/editor/document.dart';
import 'package:simple_ide/features/editor/symbol_outline.dart';
import 'package:simple_ide/features/project/new_file_dialog.dart';
import 'package:simple_ide/shared/widgets.dart';

const _rowH = 22.0;
const _indent = 12.0;

/**
 * Sidebar directory tree for the open folder.
 */
class ExplorerPanel extends ConsumerStatefulWidget {
  const ExplorerPanel({super.key});

  @override
  ConsumerState<ExplorerPanel> createState() => _ExplorerPanelState();
}

class _ExplorerPanelState extends ConsumerState<ExplorerPanel> {
  final _focus = FocusNode(debugLabel: 'explorer');
  final _scroll = ScrollController();
  String? _selected;
  bool _outlineOpen = true;

  @override
  void dispose() {
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ide = ref.watch(ideProvider);
    final ws = ide.workspace!;
    return Container(
      color: Tk.sidebar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelHeader(
            title: 'Explorer',
            actions: [
              IconBtn(icon: Icons.note_add_outlined, tooltip: 'New file', onPressed: () => _newEntry(context, folder: false)),
              IconBtn(icon: Icons.create_new_folder_outlined, tooltip: 'New folder', onPressed: () => _newEntry(context, folder: true)),
              IconBtn(
                icon: Icons.my_location_rounded,
                tooltip: 'Reveal active file',
                onPressed: ide.active != null && p.isWithin(ws.root, ide.active!.path)
                    ? () {
                        final target = ide.active!.path;
                        ws.reveal(target);
                        setState(() => _selected = target);
                      }
                    : null,
              ),
              IconBtn(icon: Icons.refresh_rounded, tooltip: 'Refresh', onPressed: () => ws.refresh()),
              IconBtn(icon: Icons.unfold_less_rounded, tooltip: 'Collapse folders', onPressed: ws.collapseAll),
            ],
          ),
          _RootRow(name: ws.name, path: ws.root),
          Expanded(
            child: ListenableBuilder(
              listenable: Listenable.merge([ws, ide.diagnostics]),
              builder: (context, _) {
                final rows = ws.visibleRows();
                if (rows.isEmpty) return _EmptyFolder(onCreate: () => _newEntry(context, folder: false));
                final dirtyPaths = {
                  for (final d in ide.docs)
                    if (d.isDirty) p.normalize(d.path).toLowerCase(),
                };
                final hasDiags = !ide.diagnostics.isEmpty;
                return Focus(
                  focusNode: _focus,
                  onKeyEvent: (node, e) => _onKey(e, rows, ide),
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: () => _focus.requestFocus(),
                    onSecondaryTapUp: (d) => _rootMenu(context, d.globalPosition),
                    child: RepaintBoundary(
                      child: Scrollbar(
                        controller: _scroll,
                        child: ListView.builder(
                          controller: _scroll,
                          padding: const EdgeInsets.only(bottom: 24),
                          itemExtent: _rowH,
                          itemCount: rows.length,
                          itemBuilder: (context, i) => _TreeRowView(
                            row: rows[i],
                            selected: _selected == rows[i].entry.path,
                            activeFile: ide.active?.path,
                            dirty: dirtyPaths.contains(p.normalize(rows[i].entry.path).toLowerCase()),
                            severity: hasDiags
                                ? ide.diagnostics.worstSeverity(rows[i].entry.path, isDir: rows[i].entry.isDir)
                                : null,
                            onTap: () => _activate(rows[i], ide),
                            onMenu: (pos) => _entryMenu(context, rows[i].entry, pos),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          if (ide.active != null && !ide.active!.binary)
            LayoutBuilder(
              builder: (context, _) {
                final tall = MediaQuery.sizeOf(context).height >= 480;
                return _OutlineSection(
                  doc: ide.active!,
                  expanded: tall && _outlineOpen,
                  onToggle: () => setState(() => _outlineOpen = !_outlineOpen),
                  onJump: (sym) {
                    ide.revealLine(ide.active!, sym.line, 1);
                    ide.focusEditorRequest.value++;
                  },
                );
              },
            ),
        ],
      ),
    );
  }

  void _activate(TreeRow row, IdeController ide) {
    setState(() => _selected = row.entry.path);
    _focus.requestFocus();
    if (row.entry.isDir) {
      ide.workspace!.toggle(row.entry.path);
    } else {
      ide.openFile(row.entry.path);
    }
  }

  KeyEventResult _onKey(KeyEvent e, List<TreeRow> rows, IdeController ide) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    var i = rows.indexWhere((r) => r.entry.path == _selected);
    final k = e.logicalKey;
    void select(int n) {
      if (rows.isEmpty) return;
      n = n.clamp(0, rows.length - 1);
      setState(() => _selected = rows[n].entry.path);
      final top = n * _rowH;
      final view = _scroll.position.viewportDimension;
      if (top < _scroll.offset) {
        _scroll.jumpTo(top);
      } else if (top + _rowH > _scroll.offset + view) {
        _scroll.jumpTo(top + _rowH - view);
      }
    }

    if (k == LogicalKeyboardKey.arrowDown) {
      select(i + 1);
    } else if (k == LogicalKeyboardKey.arrowUp) {
      select(i < 0 ? 0 : i - 1);
    } else if (i < 0) {
      return KeyEventResult.ignored;
    } else if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.space) {
      _activate(rows[i], ide);
    } else if (k == LogicalKeyboardKey.arrowRight) {
      final r = rows[i];
      if (r.entry.isDir && !r.expanded) {
        ide.workspace!.toggle(r.entry.path);
      } else {
        select(i + 1);
      }
    } else if (k == LogicalKeyboardKey.arrowLeft) {
      final r = rows[i];
      if (r.entry.isDir && r.expanded) {
        ide.workspace!.toggle(r.entry.path);
      } else {
        final parent = p.dirname(r.entry.path);
        final pi = rows.indexWhere((x) => x.entry.path == parent);
        if (pi >= 0) select(pi);
      }
    } else if (k == LogicalKeyboardKey.f2) {
      _rename(context, rows[i].entry);
    } else if (k == LogicalKeyboardKey.delete) {
      _delete(context, rows[i].entry);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  String _targetDir(IdeController ide) {
    final sel = _selected;
    if (sel == null) return ide.workspace!.root;
    if (FileSystemEntity.isDirectorySync(sel)) return sel;
    return p.dirname(sel);
  }

  static String? _validName(String v) {
    if (v.isEmpty) return 'Enter a name';
    if (RegExp(r'[<>:"|?*]').hasMatch(v)) return 'Names can\'t contain < > : " | ? *';
    return null;
  }

  Future<void> _newEntry(
    BuildContext context, {
    required bool folder,
    String? dir,
    String? initialKindId,
  }) async {
    final ide = ref.read(ideProvider);
    final target = dir ?? _targetDir(ide);
    if (!folder || initialKindId != null) {
      final created = await showNewFileDialog(
        context,
        ide,
        targetDir: target,
        initialKindId: initialKindId ?? (folder ? 'directory' : null),
      );
      if (created != null && mounted) setState(() => _selected = created);
      return;
    }
    final rel = p.relative(target, from: p.dirname(ide.workspace!.root));
    final name = await showTextPrompt(
      context,
      title: 'New folder in $rel',
      action: 'Create',
      hint: 'folder name',
      validate: _validName,
    );
    if (name == null) return;
    await ide.createEntry(target, name, folder: true);
    if (mounted) setState(() => _selected = p.join(target, name));
  }

  List<NewFileKind> _quickTemplates(IdeController ide, String dir) {
    final ws = ide.workspace;
    final lang = detectProjectLanguage(
      dir,
      activeFilePath: ide.active?.path,
      workspaceFiles: ws?.allFiles(limit: 200) ?? const [],
    );
    if (lang == null) return const [];
    return allNewFileKinds.where((k) => k.langId == lang).take(2).toList();
  }

  Future<void> _rename(BuildContext context, FsEntry e) async {
    final ide = ref.read(ideProvider);
    final ext = p.extension(e.name);
    final name = await showTextPrompt(
      context,
      title: 'Rename ${e.isDir ? 'folder' : 'file'}',
      action: 'Rename',
      initial: e.name,
      selection: TextSelection(baseOffset: 0, extentOffset: e.isDir || ext.isEmpty ? e.name.length : e.name.length - ext.length),
      validate: _validName,
    );
    if (name == null || name == e.name) return;
    await ide.renameEntry(e, name);
    setState(() => _selected = p.join(p.dirname(e.path), name));
  }

  Future<void> _delete(BuildContext context, FsEntry e) async {
    final ide = ref.read(ideProvider);
    final ok = await showConfirm(
      context,
      title: 'Delete ${e.name}?',
      message: e.isDir
          ? 'The folder and everything inside it will be permanently deleted from disk. This can\'t be undone.'
          : 'The file will be permanently deleted from disk. This can\'t be undone.',
      action: 'Delete',
      danger: true,
    );
    if (ok) await ide.deleteEntry(e);
  }

  void _rootMenu(BuildContext context, Offset pos) {
    final ide = ref.read(ideProvider);
    final root = ide.workspace!.root;
    final quick = _quickTemplates(ide, root);
    showContextMenu(context, pos, [
      ContextItem('New…', () => _newEntry(context, folder: false, dir: root), shortcut: 'Alt+Insert'),
      for (final k in quick)
        ContextItem('New ${k.label}…', () => _newEntry(context, folder: false, dir: root, initialKindId: k.id)),
      ContextItem('New Directory…', () => _newEntry(context, folder: true, dir: root, initialKindId: 'directory')),
      const ContextItem.divider(),
      ContextItem('Reveal in File Explorer', () => Process.run('explorer.exe', [root])),
      ContextItem('Refresh', () => ide.workspace!.refresh()),
    ]);
  }

  void _entryMenu(BuildContext context, FsEntry e, Offset pos) {
    setState(() => _selected = e.path);
    final ide = ref.read(ideProvider);
    final dir = e.isDir ? e.path : p.dirname(e.path);
    final quick = _quickTemplates(ide, dir);
    showContextMenu(context, pos, [
      if (!e.isDir) ContextItem('Open', () => ide.openFile(e.path)),
      if (!e.isDir) ContextItem('Run', () async {
        await ide.openFile(e.path);
        await ide.runActive();
      }, shortcut: 'F5'),
      if (!e.isDir) const ContextItem.divider(),
      ContextItem('New…', () => _newEntry(context, folder: false, dir: dir), shortcut: 'Alt+Insert'),
      for (final k in quick)
        ContextItem('New ${k.label}…', () => _newEntry(context, folder: false, dir: dir, initialKindId: k.id)),
      ContextItem('New Directory…', () => _newEntry(context, folder: true, dir: dir, initialKindId: 'directory')),
      const ContextItem.divider(),
      ContextItem('Rename…', () => _rename(context, e), shortcut: 'F2'),
      ContextItem('Delete', () => _delete(context, e), shortcut: 'Del', danger: true),
      const ContextItem.divider(),
      ContextItem('Copy path', () => Clipboard.setData(ClipboardData(text: e.path))),
      ContextItem('Copy relative path', () => Clipboard.setData(ClipboardData(text: p.relative(e.path, from: ide.workspace!.root)))),
      ContextItem('Reveal in File Explorer', () => Process.run('explorer.exe', ['/select,', e.path])),
      if (e.isDir) ContextItem('Open in console', () {
        ide.shellCwd = e.path;
        ide.console.cwd = e.path;
        ide.showConsole();
        ide.focusConsoleRequest.value++;
      }),
    ]);
  }
}

class _RootRow extends StatelessWidget {
  const _RootRow({required this.name, required this.path});
  final String name;
  final String path;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: path,
      child: Container(
        height: 24,
        padding: const EdgeInsets.only(left: 14, right: 10),
        alignment: Alignment.centerLeft,
        child: Text(
          name,
          overflow: TextOverflow.ellipsis,
          style: Tk.uiSmall.copyWith(color: Tk.textMuted, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

class _TreeRowView extends StatefulWidget {
  const _TreeRowView({
    required this.row,
    required this.selected,
    required this.activeFile,
    required this.dirty,
    this.severity,
    required this.onTap,
    required this.onMenu,
  });

  final TreeRow row;
  final bool selected;
  final String? activeFile;
  final bool dirty;
  final Severity? severity;
  final VoidCallback onTap;
  final ValueChanged<Offset> onMenu;

  @override
  State<_TreeRowView> createState() => _TreeRowViewState();
}

class _TreeRowViewState extends State<_TreeRowView> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final e = widget.row.entry;
    final isActive = widget.activeFile != null && p.equals(widget.activeFile!, e.path);
    final bg = widget.selected
        ? Tk.listActive
        : isActive
            ? Tk.hover
            : _hover
                ? Tk.hover.withValues(alpha: 0.6)
                : Colors.transparent;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onSecondaryTapUp: (d) => widget.onMenu(d.globalPosition),
        child: Container(
          decoration: BoxDecoration(
            color: bg,
            border: Border(
              left: BorderSide(
                color: isActive && !widget.selected ? Tk.accent : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          child: Stack(
            children: [
              // Indent guides.
              for (var d = 0; d < widget.row.depth; d++)
                Positioned(
                  left: 20 + d * _indent,
                  top: 0,
                  bottom: 0,
                  child: Container(width: 1, color: Tk.border),
                ),
              Padding(
                padding: EdgeInsets.only(left: 8 + widget.row.depth * _indent, right: 10),
                child: Row(
                  children: [
                    SizedBox(
                      width: 16,
                      child: e.isDir
                          ? Icon(
                              widget.row.expanded ? Icons.keyboard_arrow_down_rounded : Icons.keyboard_arrow_right_rounded,
                              size: 16,
                              color: Tk.textMuted,
                            )
                          : null,
                    ),
                    const SizedBox(width: 2),
                    LangBadge(path: e.path, isDir: e.isDir, open: widget.row.expanded),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        e.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Tk.ui.copyWith(
                          color: widget.severity != null && widget.severity != Severity.note
                              ? severityColor(widget.severity!)
                              : (e.hidden ? Tk.textMuted : (isActive ? Tk.textStrong : Tk.text)),
                        ),
                      ),
                    ),
                    if (widget.dirty) const StatusDot(color: Tk.accent, size: 7),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyFolder extends StatelessWidget {
  const _EmptyFolder({required this.onCreate});
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('This folder is empty.', style: Tk.ui.copyWith(color: Tk.textMuted)),
          const SizedBox(height: 12),
          GhostButton(label: 'Create a file', onPressed: onCreate),
        ],
      ),
    );
  }
}

class _OutlineSection extends StatefulWidget {
  const _OutlineSection({
    required this.doc,
    required this.expanded,
    required this.onToggle,
    required this.onJump,
  });

  final EditorDocument doc;
  final bool expanded;
  final VoidCallback onToggle;
  final ValueChanged<CodeSymbol> onJump;

  @override
  State<_OutlineSection> createState() => _OutlineSectionState();
}

class _OutlineSectionState extends State<_OutlineSection> {
  CodeLines? _cachedLines;
  String? _cachedLangId;
  List<CodeSymbol> _cachedSymbols = const [];

  List<CodeSymbol> _symbolsFor(EditorDocument doc) {
    final lines = doc.controller.codeLines;
    final langId = doc.language.id;
    if (identical(lines, _cachedLines) && langId == _cachedLangId) {
      return _cachedSymbols;
    }
    _cachedLines = lines;
    _cachedLangId = langId;
    return _cachedSymbols = extractSymbolsIndexed(lines.length, (i) => lines[i].text, langId);
  }

  @override
  Widget build(BuildContext context) {
    final doc = widget.doc;
    final expanded = widget.expanded;
    return Container(
      decoration: const BoxDecoration(
        color: Tk.sidebar,
        border: Border(top: BorderSide(color: Tk.border)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: widget.onToggle,
            child: SizedBox(
              height: 28,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    Icon(
                      expanded ? Icons.expand_more_rounded : Icons.chevron_right_rounded,
                      size: 16,
                      color: Tk.textMuted,
                    ),
                    const SizedBox(width: 4),
                    const Text(
                      'OUTLINE',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 0.8, color: Tk.textMuted),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        doc.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: Tk.uiSmall.copyWith(fontSize: 11, color: Tk.textFaint),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (expanded)
            FrameSafeBuilder(
              listenable: doc.controller,
              builder: (context) {
                final symbols = _symbolsFor(doc);
                if (symbols.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(14, 2, 14, 10),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text('No symbols found', style: Tk.uiSmall.copyWith(color: Tk.textFaint)),
                    ),
                  );
                }
                final cursorLine = doc.controller.selection.extentIndex + 1;
                var activeIdx = -1;
                for (var i = 0; i < symbols.length; i++) {
                  if (symbols[i].line <= cursorLine) activeIdx = i;
                }
                return ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 160),
                  child: RepaintBoundary(
                    child: ListView.builder(
                      shrinkWrap: true,
                      padding: const EdgeInsets.only(bottom: 6),
                      itemExtent: 22,
                      itemCount: symbols.length,
                      itemBuilder: (context, i) {
                        final sym = symbols[i];
                        return _OutlineRow(
                          sym: sym,
                          active: i == activeIdx,
                          onTap: () => widget.onJump(sym),
                        );
                      },
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

class _OutlineRow extends StatefulWidget {
  const _OutlineRow({required this.sym, required this.active, required this.onTap});

  final CodeSymbol sym;
  final bool active;
  final VoidCallback onTap;

  @override
  State<_OutlineRow> createState() => _OutlineRowState();
}

class _OutlineRowState extends State<_OutlineRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final sym = widget.sym;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          color: widget.active ? Tk.listActive : (_hover ? Tk.hover : Colors.transparent),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              SizedBox(
                width: 22,
                child: Text(
                  sym.tag,
                  style: Tk.code.copyWith(
                    fontSize: 10.5,
                    color: sym.kind == SymbolKind.classType || sym.kind == SymbolKind.struct ? Tk.warning : Tk.info,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  sym.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Tk.uiSmall.copyWith(color: widget.active || _hover ? Tk.textStrong : Tk.text),
                ),
              ),
              Text('${sym.line}', style: Tk.code.copyWith(fontSize: 10.5, color: Tk.textFaint)),
            ],
          ),
        ),
      ),
    );
  }
}
