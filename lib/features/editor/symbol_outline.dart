/**
 * Structural symbol category shown in the Outline view and Go to Symbol popup.
 */
enum SymbolKind { classType, interfaceType, struct, enumType, function, method }

/**
 * A named declaration extracted from a source file.
 */
class CodeSymbol {
  const CodeSymbol({required this.name, required this.kind, required this.line});

  final String name;
  final SymbolKind kind;
  final int line;

  String get tag => switch (kind) {
        SymbolKind.classType => 'C',
        SymbolKind.interfaceType => 'I',
        SymbolKind.struct => 'S',
        SymbolKind.enumType => 'E',
        SymbolKind.function => 'fn',
        SymbolKind.method => 'm',
      };
}

final _classRe = RegExp(r'^\s*(?:abstract\s+|final\s+|sealed\s+|base\s+|public\s+|private\s+|export\s+|static\s+)*(class|mixin|extension)\s+([A-Za-z_]\w*)');
final _ifaceRe = RegExp(r'^\s*(?:export\s+|public\s+)?interface\s+([A-Za-z_]\w*)');
final _enumRe = RegExp(r'^\s*(?:export\s+|public\s+)?enum\s+([A-Za-z_]\w*)');
final _structRe = RegExp(r'^\s*(?:pub\s+)?(?:typedef\s+)?(struct|namespace|trait|impl)\s+([A-Za-z_]\w*)');
final _pyDefRe = RegExp(r'^(\s*)(?:async\s+)?def\s+([A-Za-z_]\w*)\s*\(');
final _jsFnRe = RegExp(r'^\s*(?:export\s+(?:default\s+)?)?(?:async\s+)?function\s+([A-Za-z_$][\w$]*)\s*\(');
final _jsArrowRe = RegExp(r'^\s*(?:export\s+)?(?:const|let|var)\s+([A-Za-z_$][\w$]*)\s*=\s*(?:async\s*)?(?:\([^)]*\)|[A-Za-z_$][\w$]*)\s*=>');
final _goFuncRe = RegExp(r'^\s*func\s+(?:\([^)]+\)\s+)?([A-Za-z_]\w*)\s*\(');
final _goTypeRe = RegExp(r'^\s*type\s+([A-Za-z_]\w*)\s+(struct|interface)\b');
final _rustFnRe = RegExp(r'^\s*(?:pub(?:\([^)]+\))?\s+)?(?:async\s+)?fn\s+([A-Za-z_]\w*)\s*[<(]');
final _cLikeFnRe = RegExp(r'^(\s*)(?:(?:static|inline|virtual|override|public|private|protected|final|async|extern|constexpr)\s+)*(?:[\w:<>\[\],*&?\s]+?)\s+([A-Za-z_~]\w*(?:::[A-Za-z_~]\w*)?)\s*\([^;]*$');

const _nonFnKeywords = {
  'if',
  'for',
  'while',
  'switch',
  'catch',
  'return',
  'else',
  'sizeof',
  'typeof',
  'new',
  'throw',
  'await',
  'yield',
};

/**
 * Extracts classes, structs, enums, interfaces, and functions from [text]
 * using a fast single-pass scan (capped at 2000 lines / 300 symbols).
 */
List<CodeSymbol> extractSymbols(String text, String languageId) {
  if (text.isEmpty) return const [];
  final lines = text.split('\n');
  return extractSymbolsIndexed(lines.length, (i) => lines[i], languageId);
}

/**
 * Zero-join symbol extraction over an indexed line source such as `CodeLines`.
 */
List<CodeSymbol> extractSymbolsIndexed(int lineCount, String Function(int) lineAt, String languageId) {
  if (lineCount == 0) return const [];
  final out = <CodeSymbol>[];
  final limit = lineCount < 2000 ? lineCount : 2000;

  for (var i = 0; i < limit && out.length < 300; i++) {
    final raw = lineAt(i);
    final trimmed = raw.trimLeft();
    if (trimmed.isEmpty || trimmed.startsWith('//') || trimmed.startsWith('#') || trimmed.startsWith('/*') || trimmed.startsWith('*')) {
      continue;
    }

    final lineNum = i + 1;

    if (languageId == 'python') {
      final cls = _classRe.firstMatch(raw);
      if (cls != null) {
        out.add(CodeSymbol(name: cls.group(2)!, kind: SymbolKind.classType, line: lineNum));
        continue;
      }
      final defM = _pyDefRe.firstMatch(raw);
      if (defM != null) {
        final indented = defM.group(1)!.isNotEmpty;
        out.add(CodeSymbol(
          name: defM.group(2)!,
          kind: indented ? SymbolKind.method : SymbolKind.function,
          line: lineNum,
        ));
      }
      continue;
    }

    if (languageId == 'go') {
      final gt = _goTypeRe.firstMatch(raw);
      if (gt != null) {
        out.add(CodeSymbol(
          name: gt.group(1)!,
          kind: gt.group(2) == 'interface' ? SymbolKind.interfaceType : SymbolKind.struct,
          line: lineNum,
        ));
        continue;
      }
      final gf = _goFuncRe.firstMatch(raw);
      if (gf != null) {
        out.add(CodeSymbol(
          name: gf.group(1)!,
          kind: raw.contains(') ') && raw.trimLeft().startsWith('func (') ? SymbolKind.method : SymbolKind.function,
          line: lineNum,
        ));
      }
      continue;
    }

    if (languageId == 'rust') {
      final rs = _structRe.firstMatch(raw);
      if (rs != null) {
        final kw = rs.group(1);
        final kind = kw == 'trait' ? SymbolKind.interfaceType : SymbolKind.struct;
        out.add(CodeSymbol(name: rs.group(2)!, kind: kind, line: lineNum));
        continue;
      }
      final re = _enumRe.firstMatch(raw);
      if (re != null) {
        out.add(CodeSymbol(name: re.group(1)!, kind: SymbolKind.enumType, line: lineNum));
        continue;
      }
      final rf = _rustFnRe.firstMatch(raw);
      if (rf != null) {
        out.add(CodeSymbol(
          name: rf.group(1)!,
          kind: raw.length > trimmed.length ? SymbolKind.method : SymbolKind.function,
          line: lineNum,
        ));
      }
      continue;
    }

    final cls = _classRe.firstMatch(raw);
    if (cls != null) {
      out.add(CodeSymbol(name: cls.group(2)!, kind: SymbolKind.classType, line: lineNum));
      continue;
    }

    final iface = _ifaceRe.firstMatch(raw);
    if (iface != null) {
      out.add(CodeSymbol(name: iface.group(1)!, kind: SymbolKind.interfaceType, line: lineNum));
      continue;
    }

    final en = _enumRe.firstMatch(raw);
    if (en != null) {
      out.add(CodeSymbol(name: en.group(1)!, kind: SymbolKind.enumType, line: lineNum));
      continue;
    }

    final st = _structRe.firstMatch(raw);
    if (st != null) {
      out.add(CodeSymbol(name: st.group(2)!, kind: SymbolKind.struct, line: lineNum));
      continue;
    }

    if (languageId == 'javascript' || languageId == 'typescript') {
      final jf = _jsFnRe.firstMatch(raw);
      if (jf != null) {
        out.add(CodeSymbol(name: jf.group(1)!, kind: SymbolKind.function, line: lineNum));
        continue;
      }
      final ja = _jsArrowRe.firstMatch(raw);
      if (ja != null) {
        out.add(CodeSymbol(name: ja.group(1)!, kind: SymbolKind.function, line: lineNum));
        continue;
      }
    }

    if (trimmed.contains('(') && !trimmed.endsWith(';') && !trimmed.contains('=')) {
      final fn = _cLikeFnRe.firstMatch(raw);
      if (fn != null) {
        final name = fn.group(2)!;
        if (!_nonFnKeywords.contains(name)) {
          final indented = fn.group(1)!.isNotEmpty;
          out.add(CodeSymbol(
            name: name,
            kind: indented ? SymbolKind.method : SymbolKind.function,
            line: lineNum,
          ));
        }
      }
    }
  }
  return out;
}
