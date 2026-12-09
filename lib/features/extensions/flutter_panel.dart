import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:simple_ide/app/ide_controller.dart';
import 'package:simple_ide/features/extensions/flutter_service.dart';
import 'package:simple_ide/features/runner/build_tools.dart';
import 'package:simple_ide/shared/tokens.dart';
import 'package:simple_ide/shared/widgets.dart';

/**
 * Flutter sidebar workspace: target device selector, Android emulator
 * launcher, interactive Hot Reload / Hot Restart controls, and Flutter build
 * commands.
 */
class FlutterPanel extends ConsumerWidget {
  const FlutterPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ide = ref.watch(ideProvider);
    final hasWs = ide.workspace != null;

    return Container(
      color: Tk.sidebar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeader(ide),
          Expanded(
            child: ListenableBuilder(
              listenable: Listenable.merge([ide.flutter, ide.runner]),
              builder: (context, _) => ListView(
                padding: const EdgeInsets.fromLTRB(10, 4, 10, 16),
                children: [
                  _LiveSessionCard(ide: ide, enabled: hasWs),
                  const SizedBox(height: 14),
                  _SectionLabel(
                    title: 'DEVICES',
                    trailing: ide.flutter.devices.isEmpty ? null : '${ide.flutter.devices.length}',
                  ),
                  const SizedBox(height: 6),
                  _DevicesSection(ide: ide),
                  const SizedBox(height: 14),
                  _SectionLabel(
                    title: 'EMULATOR MANAGER',
                    trailing: ide.flutter.emulators.isEmpty ? null : '${ide.flutter.emulators.length}',
                  ),
                  const SizedBox(height: 6),
                  _EmulatorsSection(ide: ide),
                  const SizedBox(height: 14),
                  const _SectionLabel(title: 'FLUTTER COMMANDS'),
                  const SizedBox(height: 6),
                  _CommandsSection(ide: ide, enabled: hasWs),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(IdeController ide) {
    return PanelHeader(
      title: 'Flutter',
      icon: Icons.flutter_dash,
      iconColor: Tk.flutterBlue,
      actions: [
        IconBtn(
          icon: Icons.refresh_rounded,
          tooltip: 'Refresh devices & emulators',
          onPressed: () => ide.flutter.refresh(extraEnv: ide.settings.pathEnv),
        ),
      ],
    );
  }
}

class _LiveSessionCard extends StatelessWidget {
  const _LiveSessionCard({required this.ide, required this.enabled});

  final IdeController ide;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final r = ide.runner;
    final liveFlutter = r.isFlutterRun && r.acceptsInput;
    final busy = r.busy;
    final targetName = ide.flutter.selectedDevice?.name ?? 'Default device';

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Tk.editor,
        borderRadius: Tk.radiusLg,
        border: Border.all(color: liveFlutter ? Tk.flutterBlue.withValues(alpha: 0.5) : Tk.borderStrong),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              StatusDot(color: liveFlutter ? Tk.success : (busy ? Tk.accent : Tk.textFaint)),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  liveFlutter ? 'Running on $targetName' : 'Target: $targetName',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Tk.uiSmall.copyWith(color: Tk.textStrong, fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: PrimaryButton(
                  label: liveFlutter ? 'Stop' : 'Run',
                  onPressed: !enabled ? null : (busy ? ide.stopRun : ide.runFlutterApp),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _ActionPillButton(
                  icon: Icons.bolt_rounded,
                  label: 'Reload',
                  tooltip: 'Hot Reload (Ctrl+\\)',
                  color: Tk.accent,
                  onTap: liveFlutter ? ide.flutterHotReload : null,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _ActionPillButton(
                  icon: Icons.restart_alt_rounded,
                  label: 'Restart',
                  tooltip: 'Hot Restart (Ctrl+Shift+\\)',
                  color: Tk.success,
                  onTap: liveFlutter ? ide.flutterHotRestart : null,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ActionPillButton extends StatelessWidget {
  const _ActionPillButton({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final active = onTap != null;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: Tk.radius,
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: active ? color.withValues(alpha: 0.14) : Tk.sidebar,
            borderRadius: Tk.radius,
            border: Border.all(color: active ? color.withValues(alpha: 0.55) : Tk.border),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 15, color: active ? color : Tk.textFaint),
              const SizedBox(width: 3),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Tk.uiSmall.copyWith(
                    color: active ? color : Tk.textFaint,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DevicesSection extends StatelessWidget {
  const _DevicesSection({required this.ide});

  final IdeController ide;

  IconData _iconFor(FlutterDevice d) => switch (d.category) {
        FlutterDeviceCategory.desktop => Icons.desktop_windows_rounded,
        FlutterDeviceCategory.web => Icons.language_rounded,
        FlutterDeviceCategory.mobile => d.isEmulator ? Icons.phonelink_setup_rounded : Icons.phone_android_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final f = ide.flutter;
    if (f.loading && f.devices.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))),
      );
    }
    if (f.error != null && f.devices.isEmpty) {
      return Text(f.error!, style: Tk.uiSmall.copyWith(color: Tk.warning));
    }
    if (f.devices.isEmpty) {
      return Text('No active devices detected. Launch an emulator below.', style: Tk.uiSmall.copyWith(color: Tk.textFaint));
    }

    return Column(
      children: [
        for (final d in f.devices)
          _DeviceRow(
            icon: _iconFor(d),
            name: d.name,
            subtitle: '${d.id} · ${d.platform}',
            selected: f.selectedDevice?.id == d.id,
            onTap: () => f.selectDevice(d.id),
          ),
      ],
    );
  }
}

class _DeviceRow extends StatelessWidget {
  const _DeviceRow({
    required this.icon,
    required this.name,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String name;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: Tk.radius,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        margin: const EdgeInsets.only(bottom: 4),
        decoration: BoxDecoration(
          color: selected ? Tk.listActive : Colors.transparent,
          borderRadius: Tk.radius,
          border: Border.all(color: selected ? Tk.flutterBlue.withValues(alpha: 0.6) : Tk.border),
        ),
        child: Row(
          children: [
            Icon(icon, size: 15, color: selected ? Tk.flutterBlue : Tk.textMuted),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Tk.uiSmall.copyWith(color: selected ? Tk.textStrong : Tk.text, fontWeight: FontWeight.w500),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Tk.uiSmall.copyWith(fontSize: 11, color: Tk.textFaint),
                  ),
                ],
              ),
            ),
            if (selected) const StatusDot(color: Tk.flutterBlue),
          ],
        ),
      ),
    );
  }
}

class _EmulatorsSection extends StatelessWidget {
  const _EmulatorsSection({required this.ide});

  final IdeController ide;

  @override
  Widget build(BuildContext context) {
    final f = ide.flutter;
    if (f.loading && f.emulators.isEmpty) {
      return const SizedBox.shrink();
    }
    if (f.emulators.isEmpty) {
      return Text(
        'No emulators installed. Create one via Android Studio AVD Manager.',
        style: Tk.uiSmall.copyWith(color: Tk.textFaint),
      );
    }

    return Column(
      children: [
        for (final emu in f.emulators)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            margin: const EdgeInsets.only(bottom: 4),
            decoration: BoxDecoration(
              color: Tk.editor,
              borderRadius: Tk.radius,
              border: Border.all(color: Tk.border),
            ),
            child: Row(
              children: [
                const Icon(Icons.phone_android_rounded, size: 15, color: Tk.textMuted),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        emu.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Tk.uiSmall.copyWith(color: Tk.textStrong),
                      ),
                      Text(
                        '${emu.manufacturer} · ${emu.platform}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Tk.uiSmall.copyWith(fontSize: 11, color: Tk.textFaint),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                if (f.launchingEmulatorId == emu.id)
                  const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                else
                  GhostButton(
                    label: 'Launch',
                    onPressed: f.launchingEmulatorId != null
                        ? null
                        : () async {
                            final ok = await f.launchEmulator(emu.id, extraEnv: ide.settings.pathEnv);
                            ide.notify(ok ? 'Launching ${emu.name}…' : 'Could not launch ${emu.name}', error: !ok);
                          },
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _CommandsSection extends StatelessWidget {
  const _CommandsSection({required this.ide, required this.enabled});

  final IdeController ide;
  final bool enabled;

  static const _commands = [
    BuildTask(tool: 'Flutter', label: 'Pub Get', command: 'flutter pub get'),
    BuildTask(tool: 'Flutter', label: 'Analyze', command: 'flutter analyze'),
    BuildTask(tool: 'Flutter', label: 'Run Tests', command: 'flutter test'),
    BuildTask(tool: 'Flutter', label: 'Build Windows (Release)', command: 'flutter build windows --release'),
    BuildTask(tool: 'Flutter', label: 'Build APK (Release)', command: 'flutter build apk --release'),
    BuildTask(tool: 'Flutter', label: 'Build Web', command: 'flutter build web'),
    BuildTask(tool: 'Flutter', label: 'Clean', command: 'flutter clean'),
    BuildTask(tool: 'Flutter', label: 'Doctor', command: 'flutter doctor'),
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final task in _commands)
          InkWell(
            onTap: enabled ? () => ide.runBuildTask(task) : null,
            borderRadius: Tk.radius,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                children: [
                  const Icon(Icons.play_arrow_rounded, size: 15, color: Tk.flutterBlue),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      task.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Tk.uiSmall.copyWith(color: enabled ? Tk.text : Tk.textFaint),
                    ),
                  ),
                  Text(
                    task.command.replaceFirst('flutter ', ''),
                    style: Tk.code.copyWith(fontSize: 11, color: Tk.textFaint),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.title, this.trailing});

  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 0.8, color: Tk.textMuted),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 6),
          Text(trailing!, style: Tk.uiSmall.copyWith(color: Tk.textFaint)),
        ],
      ],
    );
  }
}
