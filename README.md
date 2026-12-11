# Barbaric IDE

A lightweight desktop IDE for Windows built with Flutter and Riverpod (typical memory footprint ~50–100 MB). It delegates compiling, running, formatting, and tooling to the compilers and build systems already installed on your machine (`gcc`, `g++`, `python`, `java`, `dart`, `flutter`, `node`, `go`, `rustc`, `cmake`, `gradle`, `cargo`, etc.), with zero native Windows plugin dependencies.

## Features

### Adaptive Language Extensions (`Ctrl+Shift+X`)
Extensions activate automatically based on your workspace files and active language, and stay inactive when not needed:
- **Flutter & Emulator Manager (`Ctrl+Shift+D`)**: Connected device switcher (`flutter devices --machine`), Android Emulator Launcher (`flutter emulators --launch`), one-click **Hot Reload (`Ctrl+\`)** & **Hot Restart (`Ctrl+Shift+\`)**, and Flutter build/pub commands (`pub get`, `analyze`, `test`, `build windows/apk/web`, `clean`, `doctor`).
- **Dart SDK**: Package runner, analyzer, formatter, and pub tasks.
- **C / C++ Tools**: Fast Header/Source pair switching (`Alt+O`) and CMake/Make tasks.
- **Python Environment**: Automatic `.venv` / `venv` activation in runs and pytest/pip commands.
- **Node.js & Scripts**: Auto-discovers `npm` / `pnpm` / `yarn` / `bun` scripts from `package.json`.
- **Java / Rust / Go**: Gradle, Maven, Cargo, and Go module tasks.

### Code Editor
- **Syntax highlighting & folding**: 20+ languages via `re_editor` and `re_highlight`, non-ligature `Cascadia Mono` typography, line numbers, code folding, zoom (`Ctrl+=` / `Ctrl+-` / `Ctrl+0`), and word wrap (`Alt+Z`). Automatic plain-text fallback for files > 256 KB.
- **Code suggestions**: Context-aware autocomplete combining language snippets and identifiers from the active buffer.
- **Inline diagnostics & Problems filter**: Real-time syntax checks (C, C++, Python, JavaScript, Dart) and compiler error/warning squiggles with gutter markers, **Next/Previous Problem (`F8` / `Shift+F8`)**, and an interactive **Problems** tab (`All`, `Errors`, `Warnings`).
- **Git gutter diff**: Live vertical indicators in the line-number gutter showing added, modified, and deleted lines relative to `HEAD`.
- **Developer editing actions**: Symbol Outline & **Go to Symbol (`Ctrl+Shift+O` / `@`)**, **Navigate Back/Forward (`Alt+Left` / `Alt+Right`)**, **Format Document (`Shift+Alt+F`)**, **Move/Duplicate/Delete Line (`Alt+Up`/`Alt+Down`, `Shift+Alt+Down`, `Ctrl+Shift+K`)**, Find & Replace (`Ctrl+F` / `Ctrl+H`), Go to Line (`Ctrl+G`), and Toggle Line Comment (`Ctrl+/`).

### Project Search & Navigation
- **Global search & replace (`Ctrl+Shift+F`)**: Background-isolate workspace search with case-sensitive toggle (`Aa`), grouped results, click-to-jump, and **Replace All**.
- **Quick Open & Command Palette**: Fuzzy file finder (`Ctrl+P`), Go to Symbol (`@`), Go to Line (`:`), and Command Palette (`Ctrl+Shift+P`).
- **Multi-document tabs**: Drag to reorder, middle-click or `Ctrl+W`/`Ctrl+F4` to close, `Ctrl+Shift+T` reopen closed tab, `Ctrl+1..9` & `Ctrl+Tab` switching, and per-tab scroll memory.

### Project & File Management
- **File explorer (`Ctrl+B`) & Outline**: Live file-system watcher, collapsible Symbol Outline, keyboard navigation, rename (`F2`), delete, copy path, and reveal in Windows File Explorer.
- **New Project wizard (`Ctrl+Shift+N`)**: Presets for `C`, `C++`, `Python`, `Java`, `Dart`, `Flutter`, `JavaScript`, `Go`, `Rust`, and `Empty Project` with build-tool scaffolding, live `PATH` checks, and one-click toolchain installation.
- **One-Click Toolchain Installer**: Install missing compilers & SDKs (`Python`, `Flutter`, `Dart`, `GCC`/`G++`, `Java`, `Node.js`, `Go`, `Rust`, `Git`) directly from Welcome, New Project, Settings, or Source Control with live streaming logs and automatic `PATH` refresh (no IDE restart required).
- **Smart New File popup (`Ctrl+N`)**: Context-aware templates (e.g., `C++ Class` `.h`/`.hpp` + `.cpp` pair with optional `namespace`, Java classes/interfaces/enums, Python packages).
- **Always-on Auto-Save**: Automatically saves after idle debounce, on window focus loss, before every run, and on exit while preserving `CRLF`/`LF` line endings.

### Build, Run, Console & Resource Monitor
- **One-click Run (`F5`) & Stop (`Shift+F5`)**: Saves buffers, builds if needed, runs in the console, or launches interactive Flutter sessions.
- **Per-project run configuration (`.barbaric_ide.json`)**: Override `runCommand`, `buildCommand`, working directory (`cwd`), and environment variables (`env`) via **Run → Project run config…**.
- **Interactive console (`Ctrl+J` / `` Ctrl+` ``)**: Streams `stdout`/`stderr`, forwards `stdin` (`Ctrl+Z` EOF), clickable compiler errors, and shell mode with `cd` & history.
- **Live Resource Monitor & Performance**: Status bar RAM readout with one-click cache trimming (**Trim Caches**), bounded image cache, cached workspace tree/symbol scans, isolate-backed file indexing & search, and zero-allocation dirty checks.

### Source Control & Agent CLI
- **Source Control (`Ctrl+Shift+G`)**: Branch & working-tree status, in-IDE unified **diff preview**, **discard changes**, stage/unstage, commit, commit & push, pull/push, remote `origin` setup, and GitHub browser link.
- **Agent CLI Chat (`Ctrl+Shift+A`)**: Side-panel chat for local CLI coding agents (`claude`, `gemini`, `codex`, `aider`, or custom CLI) with active-file context attachment and quick starter prompts.

## Default Run Commands

Editable globally in **Settings → Run commands**, or overridden per project in `.barbaric_ide.json`:

| Language / Extension | Default Command |
|---|---|
| C (`.c`) | `gcc "${file}" -o "${out}"` → `"${out}"` |
| C++ (`.cpp`) | `g++ -std=c++17 "${file}" -o "${out}"` → `"${out}"` |
| Python (`.py`) | `python -u "${file}"` |
| Java (`.java`) | `java "${file}"` |
| Dart (`.dart`) | `dart run "${file}"` |
| JavaScript (`.js`) | `node "${file}"` |
| Go (`.go`) | `go run "${file}"` |
| Rust (`.rs`) | `rustc "${file}" -o "${out}"` → `"${out}"` |

C and C++ builds inject a small `stdout` unbuffering helper so interactive prompts appear immediately.

## Build & Test

```powershell
flutter pub get
flutter analyze
flutter test
flutter build windows --release
```

The release executable is output to `build\windows\x64\runner\Release\barbaric_ide.exe`. Because the project uses only pure-Dart packages, Windows Developer Mode is not required.

## Architecture

The codebase follows a feature-first SOLID layout:

```text
lib/
  app/                  Application shell, controller, top/status bars, activity rail, palette
  features/
    agent/              Local CLI agent runner and chat panel
    diagnostics/        Compiler output parser, syntax checker, inline & gutter layers, problems view
    editor/             Document model, editor pane, code suggestions, formatter, outline, line actions, git gutter, tabs
    explorer/           Workspace tree, file watcher, explorer & outline panel
    extensions/         Project detector, extension registry, Flutter device/emulator controller & panels
    git/                Git CLI service and source control panel
    project/            New project/file wizards, template planners, folder picker, .barbaric_ide.json
    runner/             Process runner, language & build-tool detectors, console buffer & UI
    search/             Isolate-backed workspace search/replace engine and sidebar panel
    settings/           Persistent IDE settings, toolchain detection, settings dialog
    welcome/            Start page and empty editor state
  shared/
    tokens.dart         Design tokens (colors, typography, syntax theme)
    widgets/            Reusable UI primitives (panel headers, buttons, dialogs, splitters, badges, status dots)
test/
  core_test.dart        Unit and compiler/git integration tests
  widget_test.dart      Widget and layout overflow tests
```

## Project Report & Demo

The written project report (including layered architecture, sequence, diagnostics, and toolchain installer diagrams, OS concepts, verification summary, and team members) and walkthrough demo are available in:
- [Barbaric_IDE_Project_Report.docx](docs/Barbaric_IDE_Project_Report.docx)
- [Barbaric_IDE_Project_Report.pdf](docs/Barbaric_IDE_Project_Report.pdf)
- [Barbaric_IDE_Demo.mp4](docs/Barbaric_IDE_Demo.mp4)
