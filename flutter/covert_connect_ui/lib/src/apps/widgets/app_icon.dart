import 'dart:io';
import 'dart:typed_data';

import 'package:covert_connect/src/utils/utils.dart';
import 'package:flutter/material.dart';

class AppIcon extends StatelessWidget {
  const AppIcon(this.bytes, {super.key});

  final Uint8List bytes;

  @override
  Widget build(BuildContext context) {
    final layoutSize = isDesktop ? 18.0 : 25.0;
    final visualSize = Platform.isMacOS ? 22.0 : layoutSize;

    final image = Image.memory(
      bytes,
      width: visualSize,
      height: visualSize,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );

    return SizedBox.square(
      dimension: layoutSize,
      child: Platform.isMacOS ? OverflowBox(maxWidth: visualSize, maxHeight: visualSize, child: image) : image,
    );
  }
}
