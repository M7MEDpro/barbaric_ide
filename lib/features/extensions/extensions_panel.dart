import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:simple_ide/app/ide_controller.dart';
import 'package:simple_ide/features/extensions/extension_registry.dart';
import 'package:simple_ide/shared/tokens.dart';
import 'package:simple_ide/shared/widgets.dart';

/**
 * Sidebar view showing language-specific extensions that automatically enable
 * or disable based on the active workspace's [ProjectProfile].
 */
class ExtensionsPanel extends ConsumerWidget {
  const ExtensionsPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ide = ref.watch(ideProvider);
    final states = ide.extensionStates;
    final compatible = states.where((s) => s.compatible).toList();
    final incompatible = states.where((s) => !s.compatible).toList();

    return Container(
      color: Tk.sidebar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeader(ide),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 16),
              children: [
                _ProjectBanner(ide: ide),
                const SizedBox(height: 12),
                if (compatible.isNotEmpty) ...[
                  const _GroupHeading(title: 'ACTIVE FOR THIS PROJECT'),
                  const SizedBox(height: 6),
                  for (final st in compatible)
                    _ExtensionCard(
                      state: st,
                      onToggle: () => ide.toggleExtension(st.extension.id),
                      onOpenFlutter: st.extension.id == ExtensionId.flutter && st.active
                          ? () => ide.selectSidebar(SidebarTab.flutter)
                          : null,
                    ),
                  const SizedBox(height: 12),
                ],
                const _GroupHeading(title: 'INACTIVE (OTHER LANGUAGES)'),
                const SizedBox(height: 6),
                for (final st in incompatible)
                  _ExtensionCard(
                    state: st,
                    onToggle: null,
                    onOpenFlutter: null,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(IdeController ide) {
    return PanelHeader(
      title: 'Extensions',
      actions: [
        IconBtn(
          icon: Icons.refresh_rounded,
          tooltip: 'Re-detect workspace extensions',
          onPressed: () {
            ide.refreshProjectProfile(rescanDisk: true);
            ide.notify('Detected ${ide.projectProfile.displayLabel} project');
          },
        ),
      ],
    );
  }
}

class _ProjectBanner extends StatelessWidget {
  const _ProjectBanner({required this.ide});

  final IdeController ide;

  @override
  Widget build(BuildContext context) {
    final profile = ide.projectProfile;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Tk.editor,
        borderRadius: Tk.radiusLg,
        border: Border.all(color: Tk.borderStrong),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_awesome_outlined, size: 15, color: Tk.accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Detected: ${profile.displayLabel}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Tk.uiSmall.copyWith(color: Tk.textStrong, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Extensions activate automatically based on your project files and active language.',
            style: Tk.uiSmall.copyWith(fontSize: 11.5, color: Tk.textMuted),
          ),
          if (profile.pythonVenvPath != null) ...[
            const SizedBox(height: 6),
            Text(
              'venv active: ${profile.pythonVenvPath}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Tk.code.copyWith(fontSize: 11, color: Tk.success),
            ),
          ],
        ],
      ),
    );
  }
}

class _ExtensionCard extends StatelessWidget {
  const _ExtensionCard({
    required this.state,
    required this.onToggle,
    required this.onOpenFlutter,
  });

  final ExtensionState state;
  final VoidCallback? onToggle;
  final VoidCallback? onOpenFlutter;

  @override
  Widget build(BuildContext context) {
    final ext = state.extension;
    final compatible = state.compatible;
    final active = state.active;

    return Opacity(
      opacity: compatible ? 1.0 : 0.62,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Tk.editor,
          borderRadius: Tk.radiusLg,
          border: Border.all(
            color: active
                ? (ext.id == ExtensionId.flutter ? Tk.flutterBlue.withValues(alpha: 0.45) : Tk.borderStrong)
                : Tk.border,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                StatusDot(color: active ? Tk.success : (compatible ? Tk.warning : Tk.textFaint)),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    ext.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Tk.ui.copyWith(
                      fontWeight: FontWeight.w600,
                      color: compatible ? Tk.textStrong : Tk.textMuted,
                    ),
                  ),
                ),
                if (onToggle != null)
                  OptionPill(
                    label: active ? 'Enabled' : 'Disabled',
                    active: active,
                    onTap: onToggle!,
                  ),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              ext.description,
              style: Tk.uiSmall.copyWith(color: Tk.textMuted, height: 1.35),
            ),
            const SizedBox(height: 6),
            if (compatible)
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final cap in ext.capabilities)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Tk.sidebar,
                        borderRadius: Tk.radius,
                        border: Border.all(color: Tk.border),
                      ),
                      child: Text(cap, style: Tk.uiSmall.copyWith(fontSize: 11, color: Tk.textMuted)),
                    ),
                ],
              )
            else
              Text(
                'Requires: ${ext.activationRule}',
                style: Tk.uiSmall.copyWith(fontSize: 11, color: Tk.textFaint),
              ),
            if (onOpenFlutter != null) ...[
              const SizedBox(height: 8),
              GhostButton(label: 'Open Flutter & Devices →', onPressed: onOpenFlutter),
            ],
          ],
        ),
      ),
    );
  }
}

class _GroupHeading extends StatelessWidget {
  const _GroupHeading({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 0.8, color: Tk.textMuted),
    );
  }
}
