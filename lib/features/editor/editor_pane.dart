import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:re_editor/re_editor.dart';

import 'package:simple_ide/app/ide_controller.dart';
import 'package:simple_ide/features/diagnostics/diagnostic_layers.dart';
import 'package:simple_ide/features/diagnostics/diagnostics.dart';
import 'package:simple_ide/features/editor/code_suggestions.dart';
import 'package:simple_ide/features/editor/document.dart';
import 'package:simple_ide/features/editor/find_panel.dart';
import 'package:simple_ide/features/editor/git_gutter.dart';
import 'package:simple_ide/features/editor/go_to_line_dialog.dart';
import 'package:simple_ide/features/extensions/extension_registry.dart';
import 'package:simple_ide/features/git/git_service.dart';
import 'package:simple_ide/features/runner/languages.dart';
import 'package:simple_ide/features/settings/settings.dart';
import 'package:simple_ide/shared/tokens.dart';
import 'package:simple_ide/shared/widgets.dart';

export 'package:simple_ide/features/editor/go_to_line_dialog.dart';

final _themeModes = {for (final e in highlightModes.entries) e.key: CodeHighlightThemeMode(mode: e.value)};

/**
 * Editor area for the active document: breadcrumb plus the code editor.
 */
class EditorPane extends ConsumerWidget {
  const EditorPane({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ide = ref.watch(ideProvider);
    final doc = ide.active!;
    final cppSibling = ide.isExtensionActive(ExtensionId.cpp) ? ide.findCppSibling(doc.path) : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Breadcrumb(
          doc: doc,
          root: ide.workspace?.root,
          cppSwitchLabel: cppSibling == null ? null : p.basename(cppSibling),
          onSwitchCppPair: cppSibling == null ? null : ide.switchCppHeaderSource,
        ),
        Expanded(
          child: doc.binary ? const _BinaryNotice() : CodeView(key: ObjectKey(doc), doc: doc),
        ),
      ],
    );
  }
}

class _Breadcrumb extends StatelessWidget {
  const _Breadcrumb({
    required this.doc,
    required this.root,
    this.cppSwitchLabel,
    this.onSwitchCppPair,
  });

  final EditorDocument doc;
  final String? root;
  final String? cppSwitchLabel;
  final VoidCallback? onSwitchCppPair;

  @override
  Widget build(BuildContext context) {
    final rel = root != null && p.isWithin(root!, doc.path) ? p.relative(doc.path, from: root) : doc.path;
    final parts = p.split(rel);
    return Container(
      height: 26,
      decoration: BoxDecoration(
        color: Tk.editor,
        border: Border(bottom: BorderSide(color: Tk.border.withValues(alpha: 0.6))),
      ),
      padding: const EdgeInsets.only(left: 14, right: 12),
      child: Row(
        children: [
          LangBadge(path: doc.path),
          const SizedBox(width: 6),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var i = 0; i < parts.length; i++) ...[
                    if (i > 0) const Icon(Icons.chevron_right_rounded, size: 14, color: Tk.textFaint),
                    Text(parts[i], style: Tk.uiSmall.copyWith(color: i == parts.length - 1 ? Tk.text : Tk.textMuted)),
                  ],
                ],
              ),
            ),
          ),
          if (onSwitchCppPair != null && cppSwitchLabel != null) ...[
            const SizedBox(width: 8),
            Tooltip(
              message: 'Switch to $cppSwitchLabel (Alt+O)',
              child: OptionPill(
                label: '⇄ $cppSwitchLabel',
                active: false,
                onTap: onSwitchCppPair!,
              ),
            ),
          ],
          if (doc.isLargeFile) ...[
            const SizedBox(width: 10),
            Text('Large file (plain text)', style: Tk.uiSmall.copyWith(color: Tk.textFaint)),
          ],
          if (doc.readOnly && !doc.binary) ...[
            const SizedBox(width: 12),
            Text('Read-only: file is larger than 8 MB', style: Tk.uiSmall.copyWith(color: Tk.warning)),
          ],
        ],
      ),
    );
  }
}

class _BinaryNotice extends StatelessWidget {
  const _BinaryNotice();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Tk.editor,
      alignment: Alignment.center,
      child: Text(
        'This file is binary, so it isn\'t shown in the text editor.',
        style: Tk.ui.copyWith(color: Tk.textMuted),
      ),
    );
  }
}

/**
 * Wraps [CodeEditor] with the IDE's theme, find panel, autocomplete,
 * context menu, and per-document scroll restoration.
 */
class CodeView extends ConsumerStatefulWidget {
  const CodeView({super.key, required this.doc});

  final EditorDocument doc;

  @override
  ConsumerState<CodeView> createState() => _CodeViewState();
}

class _CodeViewState extends ConsumerState<CodeView> {
  late final CodeScrollController _scroll;
  late final CodeFindController _find;
  late final IdePromptsBuilder _prompts;
  final _focus = FocusNode(debugLabel: 'code');
  final _stackKey = GlobalKey();
  final _gutterKey = GlobalKey();
  CodeIndicatorValueNotifier? _indicator;
  IdeController? _ide;
  Map<int, GitLineChange> _gitChanges = const {};
  Timer? _gitTimer;
  List<Diagnostic> _cachedProblems = const [];
  Map<int, Diagnostic> _worstByLine = const {};
  bool _cachedStale = false;

  @override
  void initState() {
    super.initState();
    final d = widget.doc;
    d.decorateLine = _decorate;
    d.addListener(_scheduleGitDiff);
    _scroll = CodeScrollController(
      verticalScroller: ScrollController(initialScrollOffset: d.scrollTop),
      horizontalScroller: ScrollController(initialScrollOffset: d.scrollLeft),
    );
    _scroll.verticalScroller.addListener(_remember);
    _scroll.horizontalScroller.addListener(_remember);
    _find = CodeFindController(d.controller);
    _prompts = IdePromptsBuilder(languageId: d.language.id, controller: d.controller);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ide = ref.read(ideProvider);
    if (!identical(ide, _ide)) {
      _ide?.focusEditorRequest.removeListener(_takeFocus);
      _ide?.diagnostics.removeListener(_onProblems);
      _ide = ide
        ..focusEditorRequest.addListener(_takeFocus)
        ..diagnostics.addListener(_onProblems);
      _syncProblems();
      _refreshGitDiff();
    }
  }

  bool get _hasGitRepo {
    final root = _ide?.workspace?.root;
    return root != null && Directory(p.join(root, '.git')).existsSync();
  }

  void _scheduleGitDiff() {
    if (widget.doc.isDirty || widget.doc.state != SaveState.saved) return;
    if (!_hasGitRepo) return;
    _gitTimer?.cancel();
    _gitTimer = Timer(const Duration(milliseconds: 500), _refreshGitDiff);
  }

  Future<void> _refreshGitDiff() async {
    final root = _ide?.workspace?.root;
    if (root == null || !_hasGitRepo) return;
    final map = await GitService.diffLines(root, widget.doc.path);
    if (!mounted) return;
    setState(() => _gitChanges = map);
  }

  void _syncProblems() {
    final store = _ide?.diagnostics;
    final list = store?.forFile(widget.doc.path) ?? const [];
    _cachedProblems = list;
    _cachedStale = store?.isStale(widget.doc.path) ?? false;
    if (list.isEmpty) {
      _worstByLine = const {};
      return;
    }
    final map = <int, Diagnostic>{};
    for (final d in list) {
      final row = d.line - 1;
      final cur = map[row];
      if (cur == null || d.severity.index < cur.severity.index) map[row] = d;
    }
    _worstByLine = map;
  }

  void _onProblems() {
    if (!mounted) return;
    _syncProblems();
    widget.doc.repaintLines();
    setState(() {});
  }

  TextSpan _decorate(int index, String text, TextSpan span, TextStyle style) {
    final worst = _worstByLine[index];
    if (worst == null) return span;
    final range = underlineRange(text, worst.column);
    if (range == null) return span;
    final color = severityColor(worst.severity).withValues(alpha: _cachedStale ? 0.45 : 1);
    return underlineSpan(span, style, range, color);
  }

  Offset _gutterOrigin() {
    final g = _gutterKey.currentContext?.findRenderObject() as RenderBox?;
    final s = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (g == null || s == null || !g.attached || !s.attached) return Offset.zero;
    return g.localToGlobal(Offset(g.size.width, 0), ancestor: s);
  }

  void _takeFocus() {
    if (mounted) _focus.requestFocus();
  }

  void _remember() {
    final v = _scroll.verticalScroller;
    final h = _scroll.horizontalScroller;
    if (v.hasClients) widget.doc.scrollTop = v.offset;
    if (h.hasClients) widget.doc.scrollLeft = h.offset;
  }

  @override
  void dispose() {
    _gitTimer?.cancel();
    widget.doc.removeListener(_scheduleGitDiff);
    _ide?.focusEditorRequest.removeListener(_takeFocus);
    _ide?.diagnostics.removeListener(_onProblems);
    if (widget.doc.decorateLine == _decorate) widget.doc.decorateLine = null;
    _scroll.verticalScroller.removeListener(_remember);
    _scroll.horizontalScroller.removeListener(_remember);
    _scroll.verticalScroller.dispose();
    _scroll.horizontalScroller.dispose();
    _find.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ide = ref.watch(ideProvider);
    final s = ide.settings;
    final lang = widget.doc.language;
    final codeStyle = Tk.code.copyWith(fontSize: s.fontSize);
    final indicator = _indicator;
    return RepaintBoundary(
      child: Stack(
        key: _stackKey,
        children: [
          _editor(ide, s, lang, codeStyle),
          if (indicator != null)
            Positioned.fill(
              child: InlineDiagnostics(
                notifier: indicator,
                problems: _cachedProblems,
                stale: _cachedStale,
                textLeft: () => _gutterOrigin().dx + 1,
                top: () => _gutterOrigin().dy,
                fontSize: s.fontSize,
                repaint: _scroll.horizontalScroller,
              ),
            ),
        ],
      ),
    );
  }

  Widget _editor(IdeController ide, Settings s, Language lang, TextStyle codeStyle) {
    final editor = CodeEditor(
      controller: widget.doc.controller,
      scrollController: _scroll,
      findController: _find,
      focusNode: _focus,
      autofocus: true,
      readOnly: widget.doc.readOnly,
      wordWrap: s.wordWrap,
      padding: const EdgeInsets.only(left: 10, right: 16, top: 8, bottom: 120),
      style: CodeEditorStyle(
        fontSize: s.fontSize,
        fontFamily: Tk.codeFont,
        fontFamilyFallback: Tk.codeFallback,
        fontHeight: 1.58,
        textColor: Tk.text,
        hintTextColor: Tk.textFaint,
        backgroundColor: Tk.editor,
        selectionColor: Tk.selection,
        highlightColor: Tk.accent.withValues(alpha: 0.22),
        cursorColor: Tk.accent,
        cursorWidth: 2,
        cursorLineColor: Tk.activeLine,
        chunkIndicatorColor: Tk.textFaint,
        codeTheme: CodeHighlightTheme(
          languages: lang.mode == null || widget.doc.isLargeFile
              ? const {}
              : {lang.id: _themeModes[lang.id]!},
          theme: kSyntaxTheme,
        ),
      ),
      commentFormatter: DefaultCodeCommentFormatter(
        singleLinePrefix: lang.lineComment ?? '//',
        multiLinePrefix: lang.blockComment?.$1 ?? '/*',
        multiLineSuffix: lang.blockComment?.$2 ?? '*/',
      ),
      indicatorBuilder: (context, editing, chunk, notifier) {
        if (!identical(notifier, _indicator)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) setState(() => _indicator = notifier);
          });
        }
        return Container(
          key: _gutterKey,
          padding: const EdgeInsets.only(right: 4),
          decoration: BoxDecoration(
            border: Border(right: BorderSide(color: Tk.border.withValues(alpha: 0.7))),
          ),
          child: Row(
            children: [
              DiagnosticGutter(notifier: notifier, problems: () => _cachedProblems, stale: () => _cachedStale),
              DefaultCodeLineNumber(
                controller: editing,
                notifier: notifier,
                minNumberCount: 3,
                textStyle: codeStyle.copyWith(color: Tk.textFaint, height: 1.58),
                focusedTextStyle: codeStyle.copyWith(color: Tk.text, height: 1.58),
              ),
              GitGutter(notifier: notifier, changes: () => _gitChanges),
              DefaultCodeChunkIndicator(width: 18, controller: chunk, notifier: notifier),
            ],
          ),
        );
      },
      findBuilder: (context, controller, readOnly) => FindPanel(controller: controller, readOnly: readOnly),
      toolbarController: _EditorMenu(
        onRun: ide.runActive,
        onFormat: ide.formatActive,
        onGoToLine: () => showGoToLine(context, ide, widget.doc),
        onNextProblem: () => ide.jumpToDiagnostic(1),
      ),
      shortcutOverrideActions: {
        CodeShortcutSaveIntent: CallbackAction<CodeShortcutSaveIntent>(onInvoke: (_) => ide.saveActive()),
      },
      scrollbarBuilder: (context, child, details) =>
          Scrollbar(controller: details.controller, thickness: 10, child: child),
    );
    if (widget.doc.readOnly) return editor;
    return CodeAutocomplete(
      promptsBuilder: _prompts,
      viewBuilder: (context, notifier, onSelected) => AutocompletePopup(
        notifier: notifier,
        onSelected: onSelected,
        languageId: lang.id,
      ),
      child: editor,
    );
  }
}

class _EditorMenu implements SelectionToolbarController {
  _EditorMenu({
    required this.onRun,
    required this.onFormat,
    required this.onGoToLine,
    required this.onNextProblem,
  });

  final VoidCallback onRun;
  final VoidCallback onFormat;
  final VoidCallback onGoToLine;
  final VoidCallback onNextProblem;

  @override
  void hide(BuildContext context) {}

  @override
  void show({
    required BuildContext context,
    required CodeLineEditingController controller,
    required TextSelectionToolbarAnchors anchors,
    Rect? renderRect,
    required LayerLink layerLink,
    required ValueNotifier<bool> visibility,
  }) {
    final hasSel = !controller.selection.isCollapsed;
    showContextMenu(context, anchors.primaryAnchor, [
      ContextItem('Cut', hasSel ? controller.cut : null, shortcut: 'Ctrl+X'),
      ContextItem('Copy', hasSel ? controller.copy : null, shortcut: 'Ctrl+C'),
      ContextItem('Paste', controller.paste, shortcut: 'Ctrl+V'),
      const ContextItem.divider(),
      ContextItem('Select all', controller.selectAll, shortcut: 'Ctrl+A'),
      ContextItem('Toggle line comment', () {
        Actions.maybeInvoke(context, const CodeShortcutCommentIntent(true));
      }, shortcut: 'Ctrl+/'),
      ContextItem('Format document', onFormat, shortcut: 'Shift+Alt+F'),
      ContextItem('Go to line…', onGoToLine, shortcut: 'Ctrl+G'),
      ContextItem('Next problem', onNextProblem, shortcut: 'F8'),
      const ContextItem.divider(),
      ContextItem('Run file', onRun, shortcut: 'F5'),
    ]);
  }
}
