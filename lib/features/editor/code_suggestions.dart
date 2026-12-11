import 'package:flutter/material.dart';
import 'package:re_editor/re_editor.dart';

import 'package:simple_ide/shared/tokens.dart';

const Map<String, List<String>> _languageSnippets = {
  'c': [
    'include', 'define', 'printf', 'scanf', 'fprintf', 'sprintf', 'malloc', 'calloc',
    'realloc', 'free', 'sizeof', 'struct', 'typedef', 'enum', 'union', 'return',
    'switch', 'case', 'default', 'break', 'continue', 'while', 'for', 'const',
    'static', 'extern', 'void', 'int', 'char', 'float', 'double', 'long', 'size_t',
    'NULL', 'stdin', 'stdout', 'stderr',
  ],
  'cpp': [
    'include', 'define', 'namespace', 'using', 'class', 'struct', 'public', 'private',
    'protected', 'virtual', 'override', 'template', 'typename', 'auto', 'constexpr',
    'const', 'nullptr', 'return', 'switch', 'case', 'break', 'continue', 'while',
    'for', 'std::cout', 'std::cin', 'std::endl', 'std::string', 'std::vector',
    'std::map', 'std::unordered_map', 'std::unique_ptr', 'std::shared_ptr',
    'size_t', 'void', 'bool', 'true', 'false',
  ],
  'python': [
    'def', 'class', 'return', 'import', 'from', 'as', 'if', 'elif', 'else', 'for',
    'while', 'break', 'continue', 'pass', 'try', 'except', 'finally', 'raise',
    'with', 'async', 'await', 'lambda', 'yield', 'True', 'False', 'None',
    'print', 'input', 'len', 'range', 'enumerate', 'zip', 'list', 'dict', 'set',
    'tuple', 'str', 'int', 'float', 'bool', 'isinstance', 'open',
  ],
  'java': [
    'public', 'private', 'protected', 'class', 'interface', 'enum', 'extends',
    'implements', 'static', 'final', 'void', 'return', 'new', 'this', 'super',
    'import', 'package', 'try', 'catch', 'finally', 'throw', 'throws', 'if',
    'else', 'for', 'while', 'switch', 'case', 'break', 'continue', 'true', 'false',
    'null', 'String', 'Scanner', 'System.out.println', 'ArrayList', 'HashMap',
  ],
  'javascript': [
    'const', 'let', 'var', 'function', 'return', 'async', 'await', 'class',
    'extends', 'import', 'export', 'default', 'if', 'else', 'for', 'while',
    'switch', 'case', 'break', 'continue', 'try', 'catch', 'finally', 'throw',
    'true', 'false', 'null', 'undefined', 'console.log', 'Promise', 'Array', 'Object',
  ],
  'typescript': [
    'const', 'let', 'function', 'return', 'async', 'await', 'interface', 'type',
    'class', 'implements', 'extends', 'import', 'export', 'default', 'enum',
    'public', 'private', 'readonly', 'string', 'number', 'boolean', 'void',
    'unknown', 'never', 'console.log', 'Promise',
  ],
  'dart': [
    'class', 'extends', 'implements', 'with', 'mixin', 'abstract', 'final', 'const',
    'var', 'late', 'void', 'return', 'async', 'await', 'Future', 'Stream', 'if',
    'else', 'for', 'while', 'switch', 'case', 'break', 'continue', 'try', 'catch',
    'import', 'package', 'required', 'override', 'Widget', 'BuildContext', 'print',
  ],
  'go': [
    'package', 'import', 'func', 'return', 'var', 'const', 'type', 'struct',
    'interface', 'if', 'else', 'for', 'range', 'switch', 'case', 'default',
    'defer', 'go', 'chan', 'select', 'map', 'make', 'len', 'append', 'fmt.Println',
    'nil', 'true', 'false', 'error',
  ],
  'rust': [
    'fn', 'let', 'mut', 'const', 'struct', 'enum', 'impl', 'trait', 'pub', 'use',
    'mod', 'crate', 'match', 'if', 'else', 'for', 'in', 'while', 'loop', 'break',
    'continue', 'return', 'Some', 'None', 'Ok', 'Err', 'Option', 'Result', 'Vec',
    'String', 'println!', 'true', 'false',
  ],
};

/**
 * Lightweight, allocation-conscious autocomplete prompts builder. Combines
 * language keywords/builtins with identifiers sampled from the open buffer.
 */
class IdePromptsBuilder implements CodeAutocompletePromptsBuilder {
  IdePromptsBuilder({required this.languageId, required this.controller});

  final String languageId;
  final CodeLineEditingController controller;

  List<(String word, String lower)> _pool = const [];
  DateTime _lastScan = DateTime.fromMillisecondsSinceEpoch(0);
  CodeLines? _lastCodeLines;

  static final _wordTail = RegExp(r'([A-Za-z_][\w:]*)$');
  static final _ident = RegExp(r'\b[A-Za-z_]\w{2,}\b');

  void _refreshDocWordsIfStale() {
    final lines = controller.codeLines;
    if (identical(lines, _lastCodeLines)) return;
    final now = DateTime.now();
    if (_pool.isNotEmpty && now.difference(_lastScan).inMilliseconds < 800) return;
    _lastScan = now;
    _lastCodeLines = lines;

    final seen = <String>{...?_languageSnippets[languageId]};
    final count = lines.length;
    final limit = count < 400 ? count : 400;
    for (var i = 0; i < limit; i++) {
      final text = lines[i].text;
      for (final m in _ident.allMatches(text)) {
        seen.add(m.group(0)!);
        if (seen.length >= 300) break;
      }
      if (seen.length >= 300) break;
    }
    _pool = [for (final w in seen) (w, w.toLowerCase())];
  }

  @override
  CodeAutocompleteEditingValue? build(
    BuildContext context,
    CodeLine codeLine,
    CodeLineSelection selection,
  ) {
    if (!selection.isCollapsed) return null;
    final offset = selection.extentOffset.clamp(0, codeLine.text.length);
    final before = codeLine.text.substring(0, offset);
    final match = _wordTail.firstMatch(before);
    if (match == null) return null;
    final input = match.group(1)!;
    if (input.length < 2) return null;

    _refreshDocWordsIfStale();
    final lower = input.toLowerCase();

    final prefixHits = <String>[];
    final containsHits = <String>[];
    for (final (word, wl) in _pool) {
      if (word == input) continue;
      if (wl.startsWith(lower)) {
        prefixHits.add(word);
      } else if (wl.contains(lower)) {
        containsHits.add(word);
      }
    }
    prefixHits.sort((a, b) => a.length.compareTo(b.length));
    final suggestions = [...prefixHits, ...containsHits].take(10).toList(growable: false);
    if (suggestions.isEmpty) return null;

    return CodeAutocompleteEditingValue(
      input: input,
      prompts: [for (final s in suggestions) CodeKeywordPrompt(word: s)],
      index: 0,
    );
  }
}

/**
 * Compact dark-themed popup listing autocomplete suggestions under the cursor
 * with matched-prefix highlighting, keyboard auto-scroll, and mouse hover.
 */
class AutocompletePopup extends StatefulWidget implements PreferredSizeWidget {
  const AutocompletePopup({
    super.key,
    required this.notifier,
    required this.onSelected,
    this.languageId = '',
  });

  final ValueNotifier<CodeAutocompleteEditingValue> notifier;
  final ValueChanged<CodeAutocompleteResult> onSelected;
  final String languageId;

  static const _rowH = 26.0;
  static const _width = 250.0;

  @override
  Size get preferredSize {
    final count = notifier.value.prompts.length.clamp(1, 8);
    return Size(_width, count * _rowH + 8);
  }

  @override
  State<AutocompletePopup> createState() => _AutocompletePopupState();
}

class _AutocompletePopupState extends State<AutocompletePopup> {
  final _scroll = ScrollController();
  late final Set<String> _keywords = {...?_languageSnippets[widget.languageId]};
  int _hoverIdx = -1;

  @override
  void initState() {
    super.initState();
    widget.notifier.addListener(_syncScroll);
  }

  @override
  void didUpdateWidget(AutocompletePopup old) {
    super.didUpdateWidget(old);
    if (!identical(old.notifier, widget.notifier)) {
      old.notifier.removeListener(_syncScroll);
      widget.notifier.addListener(_syncScroll);
    }
  }

  @override
  void dispose() {
    widget.notifier.removeListener(_syncScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _syncScroll() {
    if (!_scroll.hasClients) return;
    final idx = widget.notifier.value.index;
    final top = idx * AutocompletePopup._rowH;
    final bottom = top + AutocompletePopup._rowH;
    final viewTop = _scroll.offset;
    final viewBottom = viewTop + _scroll.position.viewportDimension;
    if (top < viewTop) {
      _scroll.jumpTo(top);
    } else if (bottom > viewBottom) {
      _scroll.jumpTo(bottom - _scroll.position.viewportDimension);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<CodeAutocompleteEditingValue>(
      valueListenable: widget.notifier,
      builder: (context, value, _) {
        final prompts = value.prompts;
        final query = value.input.toLowerCase();
        return Material(
          color: Tk.raised,
          elevation: 10,
          shadowColor: Colors.black,
          shape: const RoundedRectangleBorder(
            borderRadius: Tk.radius,
            side: BorderSide(color: Tk.borderStrong),
          ),
          child: SizedBox(
            width: AutocompletePopup._width,
            height: (prompts.length.clamp(1, 8)) * AutocompletePopup._rowH + 8,
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.symmetric(vertical: 4),
              itemExtent: AutocompletePopup._rowH,
              itemCount: prompts.length,
              itemBuilder: (context, i) {
                final word = prompts[i].word;
                final active = i == value.index;
                final hovered = i == _hoverIdx;
                final isKw = _keywords.contains(word);
                final matchAt = query.isEmpty ? -1 : word.toLowerCase().indexOf(query);
                final baseStyle = Tk.code.copyWith(fontSize: 12.5, color: active ? Tk.textStrong : Tk.text);

                return MouseRegion(
                  cursor: SystemMouseCursors.click,
                  onEnter: (_) => setState(() => _hoverIdx = i),
                  onExit: (_) {
                    if (_hoverIdx == i) setState(() => _hoverIdx = -1);
                  },
                  child: GestureDetector(
                    onTap: () => widget.onSelected(
                      CodeAutocompleteResult(
                        input: value.input,
                        word: word,
                        selection: TextSelection.collapsed(offset: word.length - value.input.length),
                      ),
                    ),
                    child: Container(
                      color: active ? Tk.listActive : (hovered ? Tk.hover : Colors.transparent),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      alignment: Alignment.centerLeft,
                      child: Row(
                        children: [
                          Expanded(
                            child: matchAt >= 0
                                ? Text.rich(
                                    TextSpan(
                                      style: baseStyle,
                                      children: [
                                        if (matchAt > 0) TextSpan(text: word.substring(0, matchAt)),
                                        TextSpan(
                                          text: word.substring(matchAt, matchAt + query.length),
                                          style: const TextStyle(color: Tk.accent, fontWeight: FontWeight.w700),
                                        ),
                                        if (matchAt + query.length < word.length)
                                          TextSpan(text: word.substring(matchAt + query.length)),
                                      ],
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  )
                                : Text(word, maxLines: 1, overflow: TextOverflow.ellipsis, style: baseStyle),
                          ),
                          const SizedBox(width: 8),
                          Text(isKw ? 'kw' : 'id', style: Tk.uiSmall.copyWith(fontSize: 10.5, color: Tk.textFaint)),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}
