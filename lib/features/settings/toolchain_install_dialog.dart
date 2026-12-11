import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import 'package:simple_ide/app/ide_controller.dart';
import 'package:simple_ide/features/settings/toolchain_installer.dart';
import 'package:simple_ide/shared/tokens.dart';
import 'package:simple_ide/shared/widgets.dart';

/**
 * Streams a one-click toolchain installation inside an IDE modal and updates
 * `extraPath` automatically when installation succeeds.
 *
 * @return true when installation completed with exit code 0
 */
Future<bool> showToolchainInstallDialog(
  BuildContext context,
  IdeController ide,
  ToolchainInstallSpec spec,
) async {
  final installed = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black54,
    builder: (_) => _ToolchainInstallDialog(ide: ide, spec: spec),
  );
  return installed == true;
}

class _ToolchainInstallDialog extends StatefulWidget {
  const _ToolchainInstallDialog({required this.ide, required this.spec});

  final IdeController ide;
  final ToolchainInstallSpec spec;

  @override
  State<_ToolchainInstallDialog> createState() => _ToolchainInstallDialogState();
}

enum _InstallPhase { running, succeeded, failed }

class _ToolchainInstallDialogState extends State<_ToolchainInstallDialog> {
  final List<String> _lines = [];
  final ScrollController _scroll = ScrollController();
  Process? _process;
  StreamSubscription<String>? _outSub;
  StreamSubscription<String>? _errSub;
  _InstallPhase _phase = _InstallPhase.running;
  int? _exitCode;
  bool _cancelled = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _outSub?.cancel();
    _errSub?.cancel();
    _killProcess();
    _scroll.dispose();
    super.dispose();
  }

  void _killProcess() {
    final proc = _process;
    if (proc == null) return;
    _process = null;
    if (Platform.isWindows) {
      Process.run('taskkill', ['/PID', '${proc.pid}', '/T', '/F']).catchError((_) => ProcessResult(0, 1, '', ''));
    } else {
      proc.kill();
    }
  }

  void _append(String text) {
    if (!mounted) return;
    final clean = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final parts = clean.split('\n');
    setState(() {
      for (final p in parts) {
        if (p.trim().isEmpty) continue;
        _lines.add(p);
        if (_lines.length > 500) _lines.removeAt(0);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  Future<void> _start() async {
    final cmd = ToolchainInstaller.buildCommand(widget.spec);
    _append('> ${cmd.executable} ${cmd.arguments.length > 4 ? '${cmd.arguments.take(3).join(' ')} ...' : cmd.arguments.join(' ')}');
    try {
      final proc = await Process.start(cmd.executable, cmd.arguments);
      if (!mounted || _cancelled) {
        _process = proc;
        _killProcess();
        return;
      }
      _process = proc;
      _outSub = proc.stdout.transform(const Utf8Decoder(allowMalformed: true)).listen(_append);
      _errSub = proc.stderr.transform(const Utf8Decoder(allowMalformed: true)).listen(_append);
      final code = await proc.exitCode;
      _process = null;
      if (!mounted) return;
      _exitCode = code;
      if (code == 0) {
        _append('Refreshing PATH…');
        final fresh = await ToolchainInstaller.discoverFreshPathEntries(widget.ide.settings.extraPath);
        if (fresh.isNotEmpty) {
          widget.ide.updateSettings((s) => s.extraPath.addAll(fresh));
          _append('Added ${fresh.length} PATH folder(s) to Barbaric IDE.');
        }
        widget.ide.refreshProjectProfile(rescanDisk: true);
        if (mounted) {
          setState(() => _phase = _InstallPhase.succeeded);
          widget.ide.notify('${widget.spec.name} installed');
        }
      } else {
        setState(() => _phase = _InstallPhase.failed);
      }
    } catch (e) {
      _process = null;
      _append('Failed to launch installer: $e');
      if (mounted) setState(() => _phase = _InstallPhase.failed);
    }
  }

  void _cancelOrClose() {
    if (_phase == _InstallPhase.running) {
      _cancelled = true;
      _killProcess();
      Navigator.of(context).pop(false);
    } else {
      Navigator.of(context).pop(_phase == _InstallPhase.succeeded);
    }
  }

  @override
  Widget build(BuildContext context) {
    final (statusLabel, statusColor) = switch (_phase) {
      _InstallPhase.running => ('Installing ${widget.spec.name}…', Tk.accent),
      _InstallPhase.succeeded => ('Installed successfully', Tk.success),
      _InstallPhase.failed => ('Installation failed (exit code ${_exitCode ?? -1})', Tk.error),
    };

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680, maxHeight: 480),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DialogHeader(title: 'Install ${widget.spec.name}', onClose: _cancelOrClose),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(widget.spec.summary, style: Tk.ui.copyWith(color: Tk.text)),
                  const SizedBox(height: 4),
                  Text(widget.spec.sourceLabel, style: Tk.code.copyWith(fontSize: 11.5, color: Tk.textFaint)),
                ],
              ),
            ),
            Expanded(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 20),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Tk.editor,
                  borderRadius: Tk.radius,
                  border: Border.all(color: Tk.borderStrong),
                ),
                child: SelectionArea(
                  child: ListView.builder(
                    controller: _scroll,
                    itemCount: _lines.length,
                    itemBuilder: (_, i) => Text(
                      _lines[i],
                      style: Tk.code.copyWith(fontSize: 12, height: 1.4, color: Tk.textMuted),
                    ),
                  ),
                ),
              ),
            ),
            Container(
              height: 52,
              margin: const EdgeInsets.only(top: 12),
              padding: const EdgeInsets.symmetric(horizontal: 20),
              decoration: const BoxDecoration(border: Border(top: BorderSide(color: Tk.border))),
              child: Row(
                children: [
                  StatusDot(color: statusColor),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      statusLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Tk.uiSmall.copyWith(color: statusColor),
                    ),
                  ),
                  if (_phase == _InstallPhase.running)
                    GhostButton(label: 'Cancel', onPressed: _cancelOrClose)
                  else
                    PrimaryButton(
                      label: 'Done',
                      onPressed: () => Navigator.of(context).pop(_phase == _InstallPhase.succeeded),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
