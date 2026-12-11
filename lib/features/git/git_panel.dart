import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'package:simple_ide/features/git/git_service.dart';
import 'package:simple_ide/app/ide_controller.dart';
import 'package:simple_ide/features/explorer/workspace.dart';
import 'package:simple_ide/features/settings/toolchain_install_dialog.dart';
import 'package:simple_ide/features/settings/toolchain_installer.dart';
import 'package:simple_ide/shared/tokens.dart';
import 'package:simple_ide/shared/widgets.dart';

/**
 * Sidebar panel for Git & GitHub operations: status, stage/unstage, commit,
 * pull, push, and remote link.
 */
class GitPanel extends ConsumerStatefulWidget {
  const GitPanel({super.key});

  @override
  ConsumerState<GitPanel> createState() => _GitPanelState();
}

class _GitPanelState extends ConsumerState<GitPanel> {
  final _commitCtrl = TextEditingController();
  GitStatus? _status;
  bool _loading = true;
  bool _busy = false;
  String? _lastRoot;
  Workspace? _ws;
  Timer? _debounce;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ws = ref.read(ideProvider).workspace;
    if (!identical(ws, _ws)) {
      _ws?.removeListener(_scheduleRefresh);
      _ws = ws?..addListener(_scheduleRefresh);
    }
    final root = ws?.root;
    if (root != null && root != _lastRoot) {
      _lastRoot = root;
      _refresh();
    }
  }

  void _scheduleRefresh() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _refresh);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _ws?.removeListener(_scheduleRefresh);
    _commitCtrl.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final root = _lastRoot;
    if (root == null) return;
    if (mounted) setState(() => _loading = true);
    final st = await GitService.inspect(root);
    if (!mounted || root != _lastRoot) return;
    setState(() {
      _status = st;
      _loading = false;
    });
  }

  Future<void> _runAction(Future<GitResult> Function(String root) action) async {
    final root = _lastRoot;
    if (root == null || _busy) return;
    setState(() => _busy = true);
    final ide = ref.read(ideProvider);
    await ide.saveAll();
    final res = await action(root);
    if (!mounted) return;
    setState(() => _busy = false);
    ide.notify(res.message, error: !res.ok);
    await _refresh();
  }

  Future<void> _commit({bool andPush = false}) async {
    final msg = _commitCtrl.text.trim();
    if (msg.isEmpty) {
      ref.read(ideProvider).notify('Enter a commit message first.', error: true);
      return;
    }
    await _runAction((root) async {
      final r = await GitService.commit(root, msg);
      if (!r.ok) return r;
      if (mounted) _commitCtrl.clear();
      return andPush ? GitService.push(root) : r;
    });
  }

  Future<void> _setRemote() async {
    final url = await showTextPrompt(
      context,
      title: 'GitHub / Git Remote (origin)',
      action: 'Save',
      initial: _status?.remoteUrl ?? '',
      hint: 'https://github.com/user/repo.git',
      validate: (v) => v.trim().isEmpty ? 'Enter a repository URL' : null,
    );
    if (url == null) return;
    await _runAction((root) => GitService.setOrigin(root, url.trim()));
  }

  String? _browserUrl(String? remote) {
    if (remote == null) return null;
    if (remote.startsWith('https://') || remote.startsWith('http://')) {
      return remote.endsWith('.git') ? remote.substring(0, remote.length - 4) : remote;
    }
    final ssh = RegExp(r'^git@([^:]+):(.+?)(?:\.git)?$').firstMatch(remote);
    if (ssh != null) return 'https://${ssh[1]}/${ssh[2]}';
    return null;
  }

  void _openInBrowser(String url) {
    if (Platform.isWindows) {
      Process.run('cmd', ['/c', 'start', '', url]);
    }
  }

  Future<void> _showDiff(GitChange c) async {
    final root = _lastRoot;
    if (root == null) return;
    final ide = ref.read(ideProvider);
    await ide.saveAll();
    final diff = await GitService.fileDiff(
      root,
      c.path,
      staged: c.staged && c.workTreeStatus == ' ',
      untracked: c.untracked,
    );
    if (!mounted) return;
    final lines = diff.split('\n');
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black45,
      builder: (ctx) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820, maxHeight: 620),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DialogHeader(title: 'Diff — ${c.relativePath}', onClose: () => Navigator.pop(ctx)),
              Expanded(
                child: Container(
                  color: Tk.editor,
                  child: SelectionArea(
                    child: ListView.builder(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      itemCount: lines.length,
                      itemBuilder: (_, i) {
                        final line = lines[i];
                        final isAdd = line.startsWith('+') && !line.startsWith('+++');
                        final isDel = line.startsWith('-') && !line.startsWith('---');
                        final isHunk = line.startsWith('@@');
                        final isMeta = line.startsWith('diff ') ||
                            line.startsWith('index ') ||
                            line.startsWith('+++') ||
                            line.startsWith('---');
                        final bg = isAdd
                            ? Tk.success.withValues(alpha: 0.11)
                            : (isDel ? Tk.error.withValues(alpha: 0.12) : Colors.transparent);
                        final fg = isAdd
                            ? Tk.success
                            : (isDel ? Tk.error : (isHunk ? Tk.info : (isMeta ? Tk.textMuted : Tk.text)));
                        return Container(
                          color: bg,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 1),
                          child: Text(
                            line.isEmpty ? ' ' : line,
                            style: Tk.code.copyWith(fontSize: 12.5, height: 1.45, color: fg),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
              Container(
                height: 48,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: const BoxDecoration(border: Border(top: BorderSide(color: Tk.border))),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    GhostButton(
                      label: 'Open file',
                      onPressed: () {
                        Navigator.pop(ctx);
                        ide.openFile(c.path);
                      },
                    ),
                    const SizedBox(width: 8),
                    PrimaryButton(label: 'Close', onPressed: () => Navigator.pop(ctx)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _discard(GitChange c) async {
    final ok = await showConfirm(
      context,
      title: 'Discard changes in ${p.basename(c.relativePath)}?',
      message: 'Unstaged edits to ${c.relativePath} will be reverted to HEAD. This cannot be undone.',
      action: 'Discard',
      danger: true,
    );
    if (!ok) return;
    await _runAction((root) => GitService.discard(root, c.path));
    final ide = ref.read(ideProvider);
    for (final d in ide.docs) {
      if (p.equals(d.path, c.path)) await d.reloadIfClean();
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = _status;
    final webUrl = _browserUrl(st?.remoteUrl);
    return Container(
      color: Tk.sidebar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelHeader(
            title: 'Source Control',
            count: st?.changes.length,
            actions: [
              if (webUrl != null)
                IconBtn(
                  icon: Icons.open_in_new_rounded,
                  tooltip: 'Open on GitHub',
                  onPressed: () => _openInBrowser(webUrl),
                ),
              if (st?.isRepo == true) ...[
                IconBtn(
                  icon: Icons.south_rounded,
                  tooltip: 'Pull',
                  onPressed: _busy ? null : () => _runAction(GitService.pull),
                ),
                IconBtn(
                  icon: Icons.north_rounded,
                  tooltip: 'Push',
                  onPressed: _busy ? null : () => _runAction(GitService.push),
                ),
              ],
              IconBtn(icon: Icons.refresh_rounded, tooltip: 'Refresh', onPressed: _busy ? null : _refresh),
            ],
          ),
          Expanded(child: _body(st)),
        ],
      ),
    );
  }

  Widget _body(GitStatus? st) {
    if (_loading && st == null) {
      return Padding(
        padding: const EdgeInsets.all(14),
        child: Text('Checking Git status…', style: Tk.ui.copyWith(color: Tk.textMuted)),
      );
    }
    if (st == null || !st.gitAvailable) {
      final gitSpec = Platform.isWindows ? ToolchainInstaller.specFor('git') : null;
      return Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Git was not found on PATH. Install Git for Windows to manage repositories and push to GitHub.',
              style: Tk.ui.copyWith(color: Tk.textMuted, height: 1.5),
            ),
            if (gitSpec != null) ...[
              const SizedBox(height: 12),
              PrimaryButton(
                label: 'Install Git',
                onPressed: () async {
                  final ok = await showToolchainInstallDialog(context, ref.read(ideProvider), gitSpec);
                  if (ok && mounted) _refresh();
                },
              ),
            ],
          ],
        ),
      );
    }
    if (!st.isRepo) {
      return Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('This folder is not a Git repository yet.', style: Tk.ui.copyWith(color: Tk.textMuted, height: 1.5)),
            const SizedBox(height: 12),
            PrimaryButton(
              label: _busy ? 'Initializing…' : 'Initialize Repository',
              onPressed: _busy ? null : () => _runAction(GitService.init),
            ),
          ],
        ),
      );
    }

    final changes = st.changes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.call_split_rounded, size: 14, color: Tk.accent),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      st.branch ?? 'HEAD',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Tk.uiSmall.copyWith(color: Tk.textStrong, fontWeight: FontWeight.w600),
                    ),
                  ),
                  GestureDetector(
                    onTap: _busy ? null : _setRemote,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: Text(
                        st.remoteUrl == null ? 'Add remote…' : 'origin',
                        style: Tk.uiSmall.copyWith(color: Tk.info),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _commitCtrl,
                enabled: !_busy,
                style: Tk.ui,
                decoration: const InputDecoration(hintText: 'Commit message'),
                onSubmitted: (_) => _commit(),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: PrimaryButton(
                      label: _busy ? 'Working…' : 'Commit',
                      onPressed: _busy || changes.isEmpty ? null : () => _commit(),
                    ),
                  ),
                  if (st.remoteUrl != null) ...[
                    const SizedBox(width: 6),
                    GhostButton(
                      label: 'Commit & Push',
                      onPressed: _busy || changes.isEmpty ? null : () => _commit(andPush: true),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: Tk.border),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  changes.isEmpty ? 'Changes' : 'Changes (${changes.length})',
                  style: Tk.uiSmall.copyWith(color: Tk.textMuted, fontWeight: FontWeight.w600),
                ),
              ),
              if (changes.isNotEmpty)
                IconBtn(
                  icon: Icons.add_rounded,
                  tooltip: 'Stage all',
                  onPressed: _busy ? null : () => _runAction(GitService.stageAll),
                ),
            ],
          ),
        ),
        Expanded(
          child: changes.isEmpty
              ? Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.check_circle_outline_rounded, size: 15, color: Tk.success),
                      const SizedBox(width: 6),
                      Text('Working tree clean', style: Tk.uiSmall.copyWith(color: Tk.textMuted)),
                    ],
                  ),
                )
              : ListView.builder(
                  itemExtent: 24,
                  itemCount: changes.length,
                  itemBuilder: (context, i) => _ChangeRow(
                    change: changes[i],
                    onOpen: () => ref.read(ideProvider).openFile(changes[i].path),
                    onDiff: _busy ? null : () => _showDiff(changes[i]),
                    onDiscard: _busy || changes[i].untracked ? null : () => _discard(changes[i]),
                    onToggleStage: _busy
                        ? null
                        : () => _runAction(
                              (root) => changes[i].staged
                                  ? GitService.unstage(root, changes[i].path)
                                  : GitService.stage(root, changes[i].path),
                            ),
                  ),
                ),
        ),
      ],
    );
  }
}

class _ChangeRow extends StatefulWidget {
  const _ChangeRow({
    required this.change,
    required this.onOpen,
    required this.onDiff,
    required this.onDiscard,
    required this.onToggleStage,
  });
  final GitChange change;
  final VoidCallback onOpen;
  final VoidCallback? onDiff;
  final VoidCallback? onDiscard;
  final VoidCallback? onToggleStage;

  @override
  State<_ChangeRow> createState() => _ChangeRowState();
}

class _ChangeRowState extends State<_ChangeRow> {
  bool _hover = false;

  static Color _codeColor(String code) => switch (code) {
        'U' || 'A' => Tk.success,
        'D' => Tk.error,
        _ => Tk.warning,
      };

  @override
  Widget build(BuildContext context) {
    final c = widget.change;
    final color = _codeColor(c.code);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onOpen,
        child: Container(
          color: _hover ? Tk.hover : Colors.transparent,
          padding: const EdgeInsets.only(left: 12, right: 6),
          child: Row(
            children: [
              LangBadge(path: c.path),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  p.basename(c.relativePath),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Tk.ui.copyWith(color: color),
                ),
              ),
              if (_hover) ...[
                IconBtn(
                  icon: Icons.difference_outlined,
                  tooltip: 'View diff',
                  size: 14,
                  box: 20,
                  onPressed: widget.onDiff,
                ),
                if (!c.untracked)
                  IconBtn(
                    icon: Icons.undo_rounded,
                    tooltip: 'Discard changes',
                    size: 14,
                    box: 20,
                    onPressed: widget.onDiscard,
                  ),
                IconBtn(
                  icon: c.staged ? Icons.remove_rounded : Icons.add_rounded,
                  tooltip: c.staged ? 'Unstage' : 'Stage',
                  size: 14,
                  box: 20,
                  onPressed: widget.onToggleStage,
                ),
              ],
              const SizedBox(width: 4),
              Text(
                c.staged ? '${c.code}•' : c.code,
                style: Tk.uiSmall.copyWith(color: color, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
