import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// A phone photo is many MB; what we need to read on it fits in a few hundred KB.
Future<Uint8List> itcShrink(Uint8List bytes) => compute(_shrink, bytes);

Uint8List _shrink(Uint8List bytes) {
  try {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return bytes;
    final photo = img.bakeOrientation(decoded);
    const most = 1600;
    final small = photo.width <= most && photo.height <= most
        ? photo
        : photo.width >= photo.height
            ? img.copyResize(photo,
                width: most, interpolation: img.Interpolation.average)
            : img.copyResize(photo,
                height: most, interpolation: img.Interpolation.average);
    return img.encodeJpg(small, quality: 80);
  } catch (_) {
    return bytes; // our site checks it again and says so if it is not a photo
  }
}
