import 'package:flutter/material.dart';

/**
 * Design tokens for Barbaric IDE.
 *
 * Deep slate-obsidian surfaces, crisp neutral text, amber accent for primary
 * run/focus states, and cool blue reserved for Flutter tooling controls.
 */
abstract final class Tk {
  // Surfaces, darkest to lightest.
  static const chrome = Color(0xFF0F1117);
  static const sidebar = Color(0xFF13161F);
  static const editor = Color(0xFF171A24);
  static const raised = Color(0xFF1E2230);
  static const hover = Color(0xFF252A3A);
  static const pressed = Color(0xFF2D3347);
  static const border = Color(0xFF242938);
  static const borderStrong = Color(0xFF343B50);

  // Text.
  static const text = Color(0xFFD8DEE9);
  static const textStrong = Color(0xFFF0F4FC);
  static const textMuted = Color(0xFF8892A8);
  static const textFaint = Color(0xFF565F75);

  // Signal colors.
  static const accent = Color(0xFFF2B44B);
  static const accentInk = Color(0xFF1A1407);
  static const success = Color(0xFF5ED494);
  static const error = Color(0xFFF26D78);
  static const warning = Color(0xFFF2A663);
  static const info = Color(0xFF73A7FF);
  static const flutterBlue = Color(0xFF54C5F8);

  static const selection = Color(0xFF2B4268);
  static const activeLine = Color(0xFF1F2433);
  static const listActive = Color(0xFF252D40);

  // Type.
  static const uiFont = 'Segoe UI Variable Text';
  static const uiFallback = ['Segoe UI', 'Arial'];
  static const codeFont = 'JetBrains Mono';
  static const codeFallback = ['Cascadia Code', 'Cascadia Mono', 'Fira Code', 'Consolas', 'Courier New'];

  static const ui = TextStyle(
    fontFamily: uiFont,
    fontFamilyFallback: uiFallback,
    fontSize: 13,
    height: 1.3,
    color: text,
  );
  static const uiSmall = TextStyle(
    fontFamily: uiFont,
    fontFamilyFallback: uiFallback,
    fontSize: 12,
    height: 1.3,
    color: textMuted,
  );
  static const code = TextStyle(
    fontFamily: codeFont,
    fontFamilyFallback: codeFallback,
    fontSize: 13,
    height: 1.58,
    letterSpacing: 0.15,
    color: text,
  );

  static const radius = BorderRadius.all(Radius.circular(4));
  static const radiusLg = BorderRadius.all(Radius.circular(6));
}

/**
 * Syntax palette tuned against [Tk.editor].
 */
const Map<String, TextStyle> kSyntaxTheme = {
  'root': TextStyle(color: Tk.text),
  'keyword': TextStyle(color: Color(0xFFC792EA), fontWeight: FontWeight.w500),
  'built_in': TextStyle(color: Color(0xFF65BCFF)),
  'type': TextStyle(color: Color(0xFF4FD6BE)),
  'class': TextStyle(color: Color(0xFF4FD6BE)),
  'title': TextStyle(color: Color(0xFF82AAFF)),
  'title.class': TextStyle(color: Color(0xFF4FD6BE)),
  'title.class_': TextStyle(color: Color(0xFF4FD6BE)),
  'title.function': TextStyle(color: Color(0xFF82AAFF)),
  'title.function_': TextStyle(color: Color(0xFF82AAFF)),
  'title.function.invoke__': TextStyle(color: Color(0xFF82AAFF)),
  'function': TextStyle(color: Color(0xFF82AAFF)),
  'literal': TextStyle(color: Color(0xFFFF9E64)),
  'number': TextStyle(color: Color(0xFFFF9E64)),
  'string': TextStyle(color: Color(0xFFC3E88D)),
  'char.escape': TextStyle(color: Color(0xFFFF9E64)),
  'regexp': TextStyle(color: Color(0xFFC3E88D)),
  'symbol': TextStyle(color: Color(0xFFFF9E64)),
  'comment': TextStyle(color: Color(0xFF636D88), fontStyle: FontStyle.italic),
  'doctag': TextStyle(color: Color(0xFF8996B8), fontStyle: FontStyle.italic, fontWeight: FontWeight.w500),
  'meta': TextStyle(color: Color(0xFFF7768E)),
  'meta keyword': TextStyle(color: Color(0xFFF7768E)),
  'meta string': TextStyle(color: Color(0xFFC3E88D)),
  'meta-keyword': TextStyle(color: Color(0xFFF7768E)),
  'meta-string': TextStyle(color: Color(0xFFC3E88D)),
  'attr': TextStyle(color: Color(0xFF7DCFFF)),
  'attribute': TextStyle(color: Color(0xFF7DCFFF)),
  'variable': TextStyle(color: Color(0xFFE0E6F2)),
  'variable.language': TextStyle(color: Color(0xFFF7768E), fontStyle: FontStyle.italic),
  'variable.constant_': TextStyle(color: Color(0xFFFF9E64)),
  'params': TextStyle(color: Color(0xFFE2B887)),
  'property': TextStyle(color: Color(0xFF7DCFFF)),
  'operator': TextStyle(color: Color(0xFF89DDFF)),
  'punctuation': TextStyle(color: Color(0xFF8B95B0)),
  'tag': TextStyle(color: Color(0xFFF7768E)),
  'name': TextStyle(color: Color(0xFFF7768E)),
  'selector-tag': TextStyle(color: Color(0xFFC792EA), fontWeight: FontWeight.w500),
  'selector-class': TextStyle(color: Color(0xFF82AAFF)),
  'selector-id': TextStyle(color: Color(0xFF82AAFF)),
  'section': TextStyle(color: Color(0xFF82AAFF), fontWeight: FontWeight.w600),
  'bullet': TextStyle(color: Color(0xFFFF9E64)),
  'emphasis': TextStyle(fontStyle: FontStyle.italic),
  'strong': TextStyle(fontWeight: FontWeight.w600),
  'link': TextStyle(color: Tk.info),
  'addition': TextStyle(color: Tk.success),
  'deletion': TextStyle(color: Tk.error),
  'subst': TextStyle(color: Tk.text),
};

ThemeData buildTheme() {
  final base = ThemeData(
    brightness: Brightness.dark,
    useMaterial3: true,
    fontFamily: Tk.uiFont,
    fontFamilyFallback: Tk.uiFallback,
    scaffoldBackgroundColor: Tk.editor,
    canvasColor: Tk.sidebar,
    colorScheme: const ColorScheme.dark(
      primary: Tk.accent,
      onPrimary: Tk.accentInk,
      secondary: Tk.info,
      surface: Tk.raised,
      onSurface: Tk.text,
      error: Tk.error,
      outline: Tk.borderStrong,
    ),
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    hoverColor: Tk.hover,
    focusColor: Tk.hover,
    dividerColor: Tk.border,
    visualDensity: VisualDensity.compact,
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: Tk.text, displayColor: Tk.textStrong),
    tooltipTheme: const TooltipThemeData(
      waitDuration: Duration(milliseconds: 500),
      textStyle: TextStyle(fontFamily: Tk.uiFont, fontSize: 12, color: Tk.textStrong),
      decoration: BoxDecoration(
        color: Tk.raised,
        borderRadius: Tk.radius,
        border: Border.fromBorderSide(BorderSide(color: Tk.borderStrong)),
      ),
      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStatePropertyAll(Tk.textFaint.withValues(alpha: 0.5)),
      thickness: const WidgetStatePropertyAll(8),
      radius: const Radius.circular(4),
    ),
    menuTheme: const MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(Tk.raised),
        surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
        padding: WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 4)),
        minimumSize: WidgetStatePropertyAll(Size(240, 0)),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(
          borderRadius: Tk.radiusLg,
          side: BorderSide(color: Tk.borderStrong),
        )),
        elevation: WidgetStatePropertyAll(8),
      ),
    ),
    menuButtonTheme: MenuButtonThemeData(
      style: ButtonStyle(
        textStyle: const WidgetStatePropertyAll(Tk.ui),
        foregroundColor: const WidgetStatePropertyAll(Tk.text),
        minimumSize: const WidgetStatePropertyAll(Size(0, 28)),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 10)),
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.hovered) || s.contains(WidgetState.focused)
              ? Tk.listActive
              : Colors.transparent,
        ),
        shape: const WidgetStatePropertyAll(RoundedRectangleBorder()),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
    ),
    menuBarTheme: const MenuBarThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(Colors.transparent),
        elevation: WidgetStatePropertyAll(0),
        padding: WidgetStatePropertyAll(EdgeInsets.zero),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder()),
      ),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: Tk.raised,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: Tk.radiusLg,
        side: BorderSide(color: Tk.borderStrong),
      ),
    ),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: Tk.accent,
      selectionColor: Tk.selection,
    ),
    inputDecorationTheme: const InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: Tk.editor,
      hintStyle: TextStyle(color: Tk.textFaint),
      contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      border: OutlineInputBorder(borderRadius: Tk.radius, borderSide: BorderSide(color: Tk.borderStrong)),
      enabledBorder: OutlineInputBorder(borderRadius: Tk.radius, borderSide: BorderSide(color: Tk.borderStrong)),
      focusedBorder: OutlineInputBorder(borderRadius: Tk.radius, borderSide: BorderSide(color: Tk.accent)),
    ),
  );
}
