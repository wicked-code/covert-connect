import 'dart:io';
import 'dart:ui';

import 'package:covert_connect/src/services/app_storage.dart';
import 'package:flutter_acrylic/flutter_acrylic.dart';

Brightness? _lastBrightness;
Future<void> updateEffect(Brightness? brightness) async {
  final useBrightness = brightness ?? _lastBrightness;
  if (useBrightness == null) return;

  _lastBrightness = useBrightness;
  await Window.setEffect(effect: Platform.isLinux ? WindowEffect.solid : WindowEffect.mica, dark: useBrightness == Brightness.dark);
}

class WindowState {
  const WindowState({this.position, this.size});

  static const String windowPositionXKey = 'window_position_x';
  static const String windowPositionYKey = 'window_position_y';
  static const String windowSizeXKey = 'window_size_x';
  static const String windowSizeYKey = 'window_size_y';

  static WindowState load() {
    final prefs = AppStorage.prefs;
    final posX = prefs.read<double>(windowPositionXKey);
    final posY = prefs.read<double>(windowPositionYKey);
    final position = posX != null && posY != null ? Offset(posX, posY) : null;
    final sizeX = prefs.read<double>(windowSizeXKey);
    final sizeY = prefs.read<double>(windowSizeYKey);
    final size = sizeX != null && sizeY != null ? Size(sizeX, sizeY) : null;
    return WindowState(position: position, size: size);
  }

  static Future<void> savePosition(Offset position) async {
    await AppStorage.prefs.writeAll({windowPositionXKey: position.dx, windowPositionYKey: position.dy});
  }

  static Future<void> saveSize(Size size) async {
    await AppStorage.prefs.writeAll({windowSizeXKey: size.width, windowSizeYKey: size.height});
  }

  final Offset? position;
  final Size? size;
}
