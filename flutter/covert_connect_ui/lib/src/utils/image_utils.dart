import 'dart:developer';
import 'dart:typed_data';
import 'dart:ui' as ui;

Future<Uint8List?> resizeIcon(Uint8List bytes, {int size = 64}) async {
  try {
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: size, targetHeight: size);
    final frame = await codec.getNextFrame();
    codec.dispose();
    final data = await frame.image.toByteData(format: ui.ImageByteFormat.png);
    frame.image.dispose();
    return data?.buffer.asUint8List();
  } catch (e) {
    log('Failed to resize icon: $e');
    return null;
  }
}