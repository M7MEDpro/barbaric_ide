import 'package:flutter/material.dart';

import 'package:simple_ide/features/welcome/app_mark.dart';
import 'package:simple_ide/shared/tokens.dart';
import 'package:simple_ide/shared/widgets.dart';

/**
 * Editor area when a folder is open but no file tab is active.
 */
class EmptyEditor extends StatelessWidget {
  const EmptyEditor({
    super.key,
    this.onNewFile,
    this.onQuickOpen,
    this.onCommandPalette,
    this.onSearch,
    this.onExtensions,
    this.onSettings,
  });

  final VoidCallback? onNewFile;
  final VoidCallback? onQuickOpen;
  final VoidCallback? onCommandPalette;
  final VoidCallback? onSearch;
  final VoidCallback? onExtensions;
  final VoidCallback? onSettings;

  @override
  Widget build(BuildContext context) {
    final rows = [
      ('Go to File', 'Ctrl+P', onQuickOpen),
      ('Search in Project', 'Ctrl+Shift+F', onSearch),
      ('Show All Commands', 'Ctrl+Shift+P', onCommandPalette),
      ('New File', 'Ctrl+N', onNewFile),
      ('Extensions', 'Ctrl+Shift+X', onExtensions),
      ('Run Commands & Settings', 'Ctrl+,', onSettings),
    ];
    return Container(
      color: Tk.editor,
      alignment: Alignment.center,
      child: LayoutBuilder(
        builder: (context, box) {
          final compact = box.maxWidth < 330;
          return SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Opacity(opacity: 0.25, child: AppMark(size: 42)),
                const SizedBox(height: 20),
                for (final (label, keys, onTap) in rows)
                  _EmptyActionRow(label: label, keys: keys, onTap: onTap, compact: compact),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _EmptyActionRow extends StatefulWidget {
  const _EmptyActionRow({required this.label, required this.keys, this.onTap, this.compact = false});

  final String label;
  final String keys;
  final VoidCallback? onTap;
  final bool compact;

  @override
  State<_EmptyActionRow> createState() => _EmptyActionRowState();
}

class _EmptyActionRowState extends State<_EmptyActionRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: widget.onTap != null ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
          decoration: BoxDecoration(
            color: _hover && widget.onTap != null ? Tk.hover : Colors.transparent,
            borderRadius: Tk.radius,
          ),
          child: widget.compact
              ? Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: Tk.ui.copyWith(color: _hover ? Tk.textStrong : Tk.textMuted),
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 170,
                      child: Text(
                        widget.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: Tk.ui.copyWith(color: _hover ? Tk.textStrong : Tk.textMuted),
                      ),
                    ),
                    const SizedBox(width: 14),
                    SizedBox(
                      width: 110,
                      child: Align(alignment: Alignment.centerLeft, child: KeyHint(widget.keys)),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
