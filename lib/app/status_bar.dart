import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'package:simple_ide/app/ide_controller.dart';
import 'package:simple_ide/app/shell_actions.dart';
import 'package:simple_ide/features/editor/document.dart';
import 'package:simple_ide/features/extensions/extension_registry.dart';
import 'package:simple_ide/features/runner/console_panel.dart';
import 'package:simple_ide/features/runner/runner.dart';
import 'package:simple_ide/shared/tokens.dart';
import 'package:simple_ide/shared/widgets.dart';

/**
 * Bottom status bar showing run state, problem counts, cursor position, and
 * document metadata.
 */
class StatusBar extends ConsumerWidget {
  const StatusBar({super.key, required this.actions});

  final ShellActions actions;

  static const _s = TextStyle(
    fontFamily: Tk.uiFont,
    fontFamilyFallback: Tk.uiFallback,
    fontSize: 12,
    color: Tk.textMuted,
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ide = ref.watch(ideProvider);
    final doc = ide.active;
    return Container(
      height: 24,
      decoration: const BoxDecoration(
        color: Tk.chrome,
        border: Border(top: BorderSide(color: Tk.border)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: box.maxWidth),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (ide.workspace != null) ...[
                      _Seg(
                        onTap: () => ide.selectSidebar(SidebarTab.extensions),
                        tooltip: 'Manage project extensions (Ctrl+Shift+X)',
                        child: Row(
                          children: [
                            const Icon(Icons.extension_outlined, size: 12.5, color: Tk.textMuted),
                            const SizedBox(width: 5),
                            Text(
                              '${ide.projectProfile.displayLabel} · ${ide.extensionStates.where((s) => s.active).length} ext',
                              style: _s,
                            ),
                          ],
                        ),
                      ),
                      if (ide.isExtensionActive(ExtensionId.flutter))
                        ListenableBuilder(
                          listenable: ide.flutter,
                          builder: (context, _) => _Seg(
                            onTap: () => ide.selectSidebar(SidebarTab.flutter),
                            tooltip: 'Flutter Devices & Emulators (Ctrl+Shift+D)',
                            child: Row(
                              children: [
                                const Icon(Icons.devices_rounded, size: 12.5, color: Tk.flutterBlue),
                                const SizedBox(width: 5),
                                Text(ide.flutter.selectedDevice?.name ?? 'No device', style: _s.copyWith(color: Tk.text)),
                              ],
                            ),
                          ),
                        ),
                    ],
                    ListenableBuilder(
                      listenable: ide.runner,
                      builder: (context, _) => ide.runner.status == RunStatus.idle
                          ? const SizedBox.shrink()
                          : _Seg(
                              onTap: ide.showConsole,
                              tooltip: 'Show console',
                              child: RunStateChip(runner: ide.runner, compact: true),
                            ),
                    ),
                    ListenableBuilder(
                      listenable: ide.diagnostics,
                      builder: (context, _) {
                        final c = ide.diagnostics;
                        if (c.isEmpty) return const SizedBox.shrink();
                        return _Seg(
                          onTap: ide.showProblems,
                          tooltip: 'Show problems',
                          child: Row(
                            children: [
                              const Icon(Icons.error_outline_rounded, size: 13, color: Tk.error),
                              const SizedBox(width: 3),
                              Text('${c.errorCount}', style: _s),
                              const SizedBox(width: 8),
                              const Icon(Icons.warning_amber_rounded, size: 13, color: Tk.warning),
                              const SizedBox(width: 3),
                              Text('${c.warningCount}', style: _s),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (doc != null) ...[
                      _SaveState(doc: doc),
                      FrameSafeBuilder(
                        listenable: doc.controller,
                        builder: (context) {
                          final sel = doc.controller.selection;
                          final selected = sel.isCollapsed ? 0 : doc.controller.selectedText.length;
                          return _Seg(
                            onTap: actions.goToLine,
                            tooltip: 'Go to line (Ctrl+G)',
                            child: Text(
                              'Ln ${sel.extentIndex + 1}, Col ${sel.extentOffset + 1}${selected > 0 ? '  ($selected selected)' : ''}',
                              style: _s,
                            ),
                          );
                        },
                      ),
                      _Seg(
                        onTap: () => ide.updateSettings((s) => s.tabSize = s.tabSize == 2 ? 4 : 2),
                        tooltip: 'Toggle indentation width (2 / 4 spaces)',
                        child: Text('Spaces: ${ide.settings.tabSize}', style: _s),
                      ),
                      _Seg(child: Text(doc.lineEnding == '\r\n' ? 'CRLF' : 'LF', style: _s)),
                      _Seg(child: Text('UTF-8', style: _s)),
                      _Seg(child: Text(doc.language.name, style: _s)),
                    ],
                    const _Seg(
                      tooltip: 'Auto-save is always enabled',
                      child: Row(
                        children: [
                          Icon(Icons.cloud_done_outlined, size: 13, color: Tk.textMuted),
                          SizedBox(width: 5),
                          Text('Auto-save', style: _s),
                        ],
                      ),
                    ),
                    _MemorySegment(ide: ide),
                    if (ide.workspace != null)
                      _Seg(
                        tooltip: ide.workspace!.root,
                        child: Text(p.basename(ide.workspace!.root), style: _s),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SaveState extends StatelessWidget {
  const _SaveState({required this.doc});
  final EditorDocument doc;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: doc,
      builder: (context, _) {
        final (label, color) = switch (doc.state) {
          SaveState.saved => (doc.readOnly ? 'Read-only' : 'Saved', Tk.textMuted),
          SaveState.dirty => ('Unsaved', Tk.accent),
          SaveState.saving => ('Saving…', Tk.textMuted),
          SaveState.failed => ('Save failed', Tk.error),
        };
        return _Seg(
          tooltip: doc.lastError ?? doc.path,
          child: Text(label, style: StatusBar._s.copyWith(color: color)),
        );
      },
    );
  }
}

class _Seg extends StatefulWidget {
  const _Seg({required this.child, this.onTap, this.tooltip});

  final Widget child;
  final VoidCallback? onTap;
  final String? tooltip;

  @override
  State<_Seg> createState() => _SegState();
}

class _SegState extends State<_Seg> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    Widget w = MouseRegion(
      cursor: widget.onTap != null ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          height: 24,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          alignment: Alignment.center,
          color: widget.onTap != null && _hover ? Tk.hover : Colors.transparent,
          child: widget.child,
        ),
      ),
    );
    if (widget.tooltip != null) w = Tooltip(message: widget.tooltip!, child: w);
    return w;
  }
}

class _MemorySegment extends StatefulWidget {
  const _MemorySegment({required this.ide});

  final IdeController ide;

  @override
  State<_MemorySegment> createState() => _MemorySegmentState();
}

class _MemorySegmentState extends State<_MemorySegment> {
  late int _rssMb = (ProcessInfo.currentRss / (1024 * 1024)).round();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted) return;
      final next = (ProcessInfo.currentRss / (1024 * 1024)).round();
      if (next != _rssMb) setState(() => _rssMb = next);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _showStats() {
    final ide = widget.ide;
    final box = context.findRenderObject() as RenderBox?;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
    final position = (box != null && overlay != null)
        ? RelativeRect.fromRect(
            Rect.fromPoints(
              box.localToGlobal(Offset.zero, ancestor: overlay),
              box.localToGlobal(box.size.bottomRight(Offset.zero), ancestor: overlay),
            ),
            Offset.zero & overlay.size,
          )
        : const RelativeRect.fromLTRB(900, 600, 12, 28);
    showMenu<String>(
      context: context,
      color: Tk.raised,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(borderRadius: Tk.radiusLg, side: BorderSide(color: Tk.borderStrong)),
      position: position,
      items: [
        PopupMenuItem(
          enabled: false,
          height: 28,
          child: Text('Process RAM: $_rssMb MB', style: Tk.uiSmall.copyWith(color: Tk.textStrong)),
        ),
        PopupMenuItem(
          enabled: false,
          height: 26,
          child: Text('Open tabs: ${ide.docs.length}', style: Tk.uiSmall.copyWith(color: Tk.textMuted)),
        ),
        PopupMenuItem(
          enabled: false,
          height: 26,
          child: Text(
            'Cached explorer dirs: ${ide.workspace?.cachedDirCount ?? 0}',
            style: Tk.uiSmall.copyWith(color: Tk.textMuted),
          ),
        ),
        PopupMenuItem(
          enabled: false,
          height: 26,
          child: Text('Console lines: ${ide.console.lines.length}', style: Tk.uiSmall.copyWith(color: Tk.textMuted)),
        ),
        const PopupMenuDivider(height: 8),
        PopupMenuItem(
          value: 'trim',
          height: 30,
          child: Text('Trim Caches', style: Tk.uiSmall.copyWith(color: Tk.accent, fontWeight: FontWeight.w600)),
        ),
      ],
    ).then((val) {
      if (val == 'trim') ide.trimResources();
    });
  }

  @override
  Widget build(BuildContext context) {
    return _Seg(
      onTap: _showStats,
      tooltip: 'IDE memory usage (click to inspect or trim caches)',
      child: Row(
        children: [
          const Icon(Icons.memory_rounded, size: 12.5, color: Tk.textMuted),
          const SizedBox(width: 4),
          Text('$_rssMb MB', style: StatusBar._s),
        ],
      ),
    );
  }
}
