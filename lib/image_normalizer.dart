import 'package:flutter/services.dart';

import 'config.dart';

/// Invokes the Android native image normalizer over a [MethodChannel] to
/// convert a picked source image into metadata-free Lossy WebP bytes.
class ImageNormalizer {
  static const MethodChannel _channel = MethodChannel(
    'com.example.my_alt_generator/image_normalizer',
  );

  /// Normalizes [sourcePath] into Lossy WebP bytes bounded by [maxDimension]
  /// and [quality]. Throws if the platform call fails or returns empty bytes.
  static Future<Uint8List> normalizeToWebp(
    String sourcePath, {
    int maxDimension = AppConfig.imageMaxDimension,
    int quality = AppConfig.imageQuality,
  }) async {
    final bytes = await _channel.invokeMethod<Uint8List>(
      'normalizeToWebp',
      <String, Object>{
        'path': sourcePath,
        'maxDimension': maxDimension,
        'quality': quality,
      },
    );
    if (bytes == null || bytes.isEmpty) {
      throw const FormatException('Normalized image bytes are empty');
    }
    return bytes;
  }
}
