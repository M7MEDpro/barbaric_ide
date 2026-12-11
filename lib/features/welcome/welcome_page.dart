import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'package:simple_ide/app/ide_controller.dart';
import 'package:simple_ide/features/settings/settings_dialog.dart';
import 'package:simple_ide/features/settings/toolchain_install_dialog.dart';
import 'package:simple_ide/features/settings/toolchain_installer.dart';
import 'package:simple_ide/features/settings/toolchains.dart';
import 'package:simple_ide/features/welcome/app_mark.dart';
import 'package:simple_ide/shared/tokens.dart';
import 'package:simple_ide/shared/widgets.dart';

export 'package:simple_ide/features/welcome/app_mark.dart';
export 'package:simple_ide/features/welcome/empty_editor.dart';

/**
 * Start view shown when no folder is open: brand header, quick actions,
 * recent folders, and host toolchains available on PATH.
 */
class WelcomePage extends ConsumerStatefulWidget {
  const WelcomePage({super.key, required this.onOpenFolder, required this.onNewProject});

  final VoidCallback onOpenFolder;
  final VoidCallback onNewProject;

  @override
  ConsumerState<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends ConsumerState<WelcomePage> {
  Future<List<Toolchain>>? _tools;
  String _lastPathKey = '';

  void _ensureTools(IdeController ide) {
    final key = ide.settings.extraPath.join(';');
    if (_tools == null || key != _lastPathKey) {
      _lastPathKey = key;
      _tools = detectToolchains(extraPath: ide.settings.extraPath);
    }
  }

  void _rescanTools(IdeController ide) {
    setState(() {
      _lastPathKey = ide.settings.extraPath.join(';');
      _tools = detectToolchains(extraPath: ide.settings.extraPath);
    });
  }

  @override
  Widget build(BuildContext context) {
    final ide = ref.watch(ideProvider);
    _ensureTools(ide);
    final recents = ide.settings.recentFolders.where((f) => Directory(f).existsSync()).toList();
    return Container(
      color: Tk.editor,
      alignment: Alignment.topLeft,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(48, 36, 48, 40),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const AppMark(size: 28),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Barbaric IDE',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Tk.ui.copyWith(fontSize: 18, fontWeight: FontWeight.w600, color: Tk.textStrong),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 28),
              const _Section('Start'),
              _Row(
                icon: Icons.create_new_folder_outlined,
                label: 'New Project…',
                trailing: 'Ctrl+Shift+N',
                isShortcut: true,
                onTap: widget.onNewProject,
              ),
              _Row(
                icon: Icons.folder_open_outlined,
                label: 'Open Folder…',
                trailing: 'Ctrl+O',
                isShortcut: true,
                onTap: widget.onOpenFolder,
              ),
              const SizedBox(height: 28),
              const _Section('Recent'),
              if (recents.isEmpty)
                const _Note('No recent folders')
              else
                for (final f in recents.take(8))
                  _Row(
                    icon: Icons.folder_outlined,
                    label: p.basename(f),
                    trailing: p.dirname(f),
                    onTap: () => ide.openFolder(f, restoreTabs: f == ide.settings.lastFolder),
                    onRemove: () => ide.removeRecent(f),
                  ),
              const SizedBox(height: 28),
              _Section(
                'Toolchains',
                trailing: GestureDetector(
                  onTap: () => showSettings(context),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: Text('Edit PATH…', style: Tk.uiSmall.copyWith(color: Tk.info)),
                  ),
                ),
              ),
              FutureBuilder<List<Toolchain>>(
                future: _tools,
                builder: (context, snap) {
                  if (!snap.hasData) return const _Note('Checking PATH…');
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final t in snap.data!)
                        _ToolRow(
                          t,
                          onInstall: Platform.isWindows && t.found != true && ToolchainInstaller.specFor(t.command) != null
                              ? () async {
                                  final spec = ToolchainInstaller.specFor(t.command)!;
                                  final ok = await showToolchainInstallDialog(context, ide, spec);
                                  if (ok && mounted) _rescanTools(ide);
                                }
                              : null,
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.text, {this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.only(bottom: 6),
      margin: const EdgeInsets.only(bottom: 4),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Tk.border))),
      child: Row(
        children: [
          Text(text, style: Tk.uiSmall.copyWith(fontWeight: FontWeight.w600, color: Tk.textMuted)),
          const Spacer(),
          ?trailing,
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(text, style: Tk.ui.copyWith(color: Tk.textFaint)),
      );
}

class _Row extends StatefulWidget {
  const _Row({
    required this.label,
    required this.onTap,
    this.icon,
    this.trailing,
    this.isShortcut = false,
    this.onRemove,
  });

  final String label;
  final IconData? icon;
  final String? trailing;
  final bool isShortcut;
  final VoidCallback onTap;
  final VoidCallback? onRemove;

  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          height: widget.icon != null ? 32 : 28,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: _hover ? Tk.hover : Colors.transparent,
            borderRadius: Tk.radius,
          ),
          child: Row(
            children: [
              if (widget.icon != null) ...[
                Icon(widget.icon, size: 16, color: Tk.accent),
                const SizedBox(width: 9),
              ],
              Text(widget.label, style: Tk.ui.copyWith(color: Tk.info)),
              const SizedBox(width: 16),
              if (widget.trailing != null && widget.isShortcut) ...[
                const Spacer(),
                KeyHint(widget.trailing!),
              ] else if (widget.trailing != null)
                Expanded(
                  child: Text(
                    widget.trailing!,
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Tk.uiSmall.copyWith(color: Tk.textFaint),
                  ),
                )
              else
                const Spacer(),
              if (widget.onRemove != null && _hover) ...[
                const SizedBox(width: 6),
                IconBtn(icon: Icons.close_rounded, tooltip: 'Remove from recent', size: 13, box: 20, onPressed: widget.onRemove),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ToolRow extends StatelessWidget {
  const _ToolRow(this.t, {this.onInstall});

  final Toolchain t;
  final VoidCallback? onInstall;

  static String _sampleFile(String command) => switch (command) {
        'gcc' => 'a.c',
        'g++' => 'a.cpp',
        'python' => 'a.py',
        'java' => 'A.java',
        'node' => 'a.js',
        'dart' || 'flutter' => 'a.dart',
        'go' => 'a.go',
        'rustc' => 'a.rs',
        _ => 'a.txt',
      };

  @override
  Widget build(BuildContext context) {
    final ok = t.found == true;
    return SizedBox(
      height: 28,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            StatusDot(color: ok ? Tk.success : Tk.textFaint.withValues(alpha: 0.5)),
            const SizedBox(width: 10),
            Opacity(
              opacity: ok ? 1 : 0.45,
              child: LangBadge(path: _sampleFile(t.command)),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 100,
              child: Text(t.languages, style: Tk.ui.copyWith(color: ok ? Tk.textStrong : Tk.textFaint)),
            ),
            SizedBox(
              width: 70,
              child: Text(t.command, style: Tk.code.copyWith(fontSize: 12, color: ok ? Tk.info : Tk.textFaint)),
            ),
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Flexible(
                    child: Text(
                      ok ? t.version ?? 'installed' : 'not on PATH',
                      textAlign: TextAlign.right,
                      overflow: TextOverflow.ellipsis,
                      style: Tk.uiSmall.copyWith(color: ok ? Tk.success : Tk.textFaint),
                    ),
                  ),
                  if (onInstall != null) ...[
                    const SizedBox(width: 8),
                    OptionPill(label: 'Install', active: false, onTap: onInstall!),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
