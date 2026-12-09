import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

enum FlutterDeviceCategory { mobile, desktop, web }

/**
 * Connected physical device, emulator, or desktop/web target reported by
 * `flutter devices --machine`.
 */
class FlutterDevice {
  const FlutterDevice({
    required this.id,
    required this.name,
    required this.platform,
    required this.isEmulator,
    required this.category,
  });

  final String id;
  final String name;
  final String platform;
  final bool isEmulator;
  final FlutterDeviceCategory category;
}

/**
 * Available Android/mobile emulator reported by `flutter emulators`.
 */
class FlutterEmulator {
  const FlutterEmulator({
    required this.id,
    required this.name,
    required this.manufacturer,
    required this.platform,
  });

  final String id;
  final String name;
  final String manufacturer;
  final String platform;
}

/**
 * Manages Flutter devices, Android emulators, and target device selection.
 */
class FlutterController extends ChangeNotifier {
  List<FlutterDevice> devices = const [];
  List<FlutterEmulator> emulators = const [];
  String? selectedDeviceId;
  bool loading = false;
  String? launchingEmulatorId;
  String? error;
  bool _disposed = false;

  FlutterDevice? get selectedDevice {
    if (selectedDeviceId == null) return devices.firstOrNull;
    return devices.where((d) => d.id == selectedDeviceId).firstOrNull ?? devices.firstOrNull;
  }

  /**
   * Parses JSON output from `flutter devices --machine`, tolerating banner
   * text that may precede the opening `[` bracket.
   */
  static List<FlutterDevice> parseDevicesJson(String raw) {
    final start = raw.indexOf('[');
    final end = raw.lastIndexOf(']');
    if (start < 0 || end <= start) return const [];
    try {
      final decoded = jsonDecode(raw.substring(start, end + 1));
      if (decoded is! List) return const [];
      final out = <FlutterDevice>[];
      for (final item in decoded) {
        if (item is! Map) continue;
        final id = item['id']?.toString().trim() ?? '';
        final name = item['name']?.toString().trim() ?? '';
        final platform = item['targetPlatform']?.toString().trim() ?? '';
        final isEmu = item['emulator'] == true;
        if (id.isEmpty || name.isEmpty) continue;
        final lower = platform.toLowerCase();
        final cat = lower.contains('web')
            ? FlutterDeviceCategory.web
            : (lower.contains('windows') || lower.contains('linux') || lower.contains('darwin') || lower.contains('macos'))
                ? FlutterDeviceCategory.desktop
                : FlutterDeviceCategory.mobile;
        out.add(FlutterDevice(id: id, name: name, platform: platform, isEmulator: isEmu, category: cat));
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  /**
   * Parses human-readable rows from `flutter emulators`.
   */
  static List<FlutterEmulator> parseEmulatorsOutput(String raw) {
    final out = <FlutterEmulator>[];
    for (final line in raw.split(RegExp(r'[\r\n]+'))) {
      if (!line.contains('•')) continue;
      final parts = line.split('•').map((s) => s.trim()).toList();
      if (parts.length < 4) continue;
      final id = parts[0];
      final name = parts[1];
      if (id.isEmpty || id.startsWith('Id')) continue;
      out.add(FlutterEmulator(
        id: id,
        name: name.isEmpty ? id : name,
        manufacturer: parts[2],
        platform: parts[3],
      ));
    }
    return out;
  }

  Future<void> refresh({Map<String, String> extraEnv = const {}}) async {
    if (_disposed) return;
    loading = true;
    error = null;
    notifyListeners();

    final env = extraEnv.isEmpty ? null : extraEnv;
    try {
      final results = await Future.wait([
        Process.run('flutter', ['devices', '--machine'], environment: env, runInShell: Platform.isWindows)
            .timeout(const Duration(seconds: 12)),
        Process.run('flutter', ['emulators'], environment: env, runInShell: Platform.isWindows)
            .timeout(const Duration(seconds: 12)),
      ]);
      if (_disposed) return;

      final devRes = results[0];
      final emuRes = results[1];
      devices = parseDevicesJson('${devRes.stdout}');
      emulators = parseEmulatorsOutput('${emuRes.stdout}');

      if (devRes.exitCode != 0 && devices.isEmpty) {
        final msg = '${devRes.stderr}'.trim();
        error = msg.isEmpty ? 'Flutter SDK not found on PATH.' : msg.split('\n').first.trim();
      }

      if (selectedDeviceId == null || !devices.any((d) => d.id == selectedDeviceId)) {
        final emu = devices.where((d) => d.isEmulator).firstOrNull;
        final win = devices.where((d) => d.id == 'windows').firstOrNull;
        selectedDeviceId = (emu ?? win ?? devices.firstOrNull)?.id;
      }
    } catch (_) {
      if (_disposed) return;
      error = 'Could not query Flutter devices.';
    } finally {
      if (!_disposed) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> launchEmulator(String emulatorId, {Map<String, String> extraEnv = const {}}) async {
    if (_disposed) return false;
    launchingEmulatorId = emulatorId;
    error = null;
    notifyListeners();
    try {
      final env = extraEnv.isEmpty ? null : extraEnv;
      final r = await Process.run(
        'flutter',
        ['emulators', '--launch', emulatorId],
        environment: env,
        runInShell: Platform.isWindows,
      ).timeout(const Duration(seconds: 20));
      if (_disposed) return false;
      if (r.exitCode == 0) {
        unawaited(Future<void>.delayed(const Duration(seconds: 3), () {
          if (!_disposed) refresh(extraEnv: extraEnv);
        }));
      }
      return r.exitCode == 0;
    } catch (_) {
      return false;
    } finally {
      if (!_disposed) {
        launchingEmulatorId = null;
        notifyListeners();
      }
    }
  }

  void selectDevice(String id) {
    selectedDeviceId = id;
    notifyListeners();
  }

  void clear() {
    devices = const [];
    emulators = const [];
    selectedDeviceId = null;
    loading = false;
    launchingEmulatorId = null;
    error = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
