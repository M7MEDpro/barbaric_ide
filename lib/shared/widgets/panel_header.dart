import 'package:flutter/material.dart';

import 'package:simple_ide/shared/tokens.dart';

/**
 * Unified top header strip shared by all sidebar panels.
 */
class PanelHeader extends StatelessWidget {
  const PanelHeader({
    super.key,
    required this.title,
    this.icon,
    this.iconColor = Tk.textMuted,
    this.count,
    this.actions = const [],
  });

  final String title;
  final IconData? icon;
  final Color iconColor;
  final int? count;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 36,
      padding: const EdgeInsets.only(left: 14, right: 6),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Tk.border)),
      ),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 15, color: iconColor),
            const SizedBox(width: 7),
          ],
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Tk.ui.copyWith(fontSize: 12.5, fontWeight: FontWeight.w600, color: Tk.textStrong),
                  ),
                ),
                if (count != null && count! > 0) ...[
                  const SizedBox(width: 7),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                      color: Tk.editor,
                      borderRadius: Tk.radius,
                      border: Border.all(color: Tk.borderStrong),
                    ),
                    child: Text(
                      '$count',
                      style: Tk.uiSmall.copyWith(fontSize: 11, color: Tk.textMuted),
                    ),
                  ),
                ],
              ],
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}
