import 'package:re_editor/re_editor.dart';

/**
 * Moves the line at the cursor up (`delta = -1`) or down (`delta = 1`),
 * preserving the horizontal offset on the moved line.
 */
bool moveLine(CodeLineEditingController controller, int delta) {
  final count = controller.lineCount;
  if (count < 2 || delta == 0) return false;
  final sel = controller.selection;
  final row = sel.extentIndex.clamp(0, count - 1);
  final target = row + delta;
  if (target < 0 || target >= count) return false;

  final lines = [for (var i = 0; i < count; i++) controller.codeLines[i].text];
  final moving = lines[row];
  lines[row] = lines[target];
  lines[target] = moving;

  final nextCol = sel.extentOffset.clamp(0, moving.length);
  controller.value = CodeLineEditingValue(
    codeLines: CodeLines.fromText(lines.join('\n')),
    selection: CodeLineSelection.collapsed(index: target, offset: nextCol),
  );
  return true;
}

/**
 * Duplicates the line at the cursor directly below and moves the cursor to the
 * newly inserted copy.
 */
bool duplicateLine(CodeLineEditingController controller) {
  final count = controller.lineCount;
  if (count == 0) return false;
  final sel = controller.selection;
  final row = sel.extentIndex.clamp(0, count - 1);

  final lines = [for (var i = 0; i < count; i++) controller.codeLines[i].text];
  final current = lines[row];
  lines.insert(row + 1, current);

  final nextCol = sel.extentOffset.clamp(0, current.length);
  controller.value = CodeLineEditingValue(
    codeLines: CodeLines.fromText(lines.join('\n')),
    selection: CodeLineSelection.collapsed(index: row + 1, offset: nextCol),
  );
  return true;
}

/**
 * Deletes the line at the cursor and keeps the cursor on the same visual row
 * (or the new last row when deleting the final line).
 *
 * @param controller the active editor controller
 * @return true if the buffer was modified
 */
bool deleteLine(CodeLineEditingController controller) {
  final count = controller.lineCount;
  if (count == 0) return false;
  final sel = controller.selection;
  final row = sel.extentIndex.clamp(0, count - 1);
  if (count == 1) {
    if (controller.codeLines[0].text.isEmpty) return false;
    controller.value = CodeLineEditingValue(
      codeLines: CodeLines.fromText(''),
      selection: const CodeLineSelection.collapsed(index: 0, offset: 0),
    );
    return true;
  }

  final lines = [for (var i = 0; i < count; i++) controller.codeLines[i].text]..removeAt(row);
  final nextRow = row.clamp(0, lines.length - 1);
  final nextCol = sel.extentOffset.clamp(0, lines[nextRow].length);
  controller.value = CodeLineEditingValue(
    codeLines: CodeLines.fromText(lines.join('\n')),
    selection: CodeLineSelection.collapsed(index: nextRow, offset: nextCol),
  );
  return true;
}
