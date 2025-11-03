import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Result returned after compressing a PDF file.
class PdfCompressionResult {
  PdfCompressionResult({
    required this.originalFile,
    required this.compressedFile,
    required this.originalBytes,
    required this.compressedBytes,
  });

  final File originalFile;
  final File compressedFile;
  final int originalBytes;
  final int compressedBytes;

  /// Compression ratio (0-1) between the compressed and original sizes.
  double get compressionRatio =>
      originalBytes == 0 ? 1 : compressedBytes / originalBytes;

  /// Percent of size saved (0-100).
  double get percentSaved => (1 - compressionRatio) * 100;
}

/// Handles PDF compression via native platform implementations.
///
/// Android uses pdfbox-android and iOS uses PDFKit. When no native
/// implementation is registered (e.g. on desktop or web) the service throws.
class PdfCompressorService {
  static const MethodChannel _channel = MethodChannel('pdf_compressor/native');

  /// Compress [source] with the given [options].
  Future<PdfCompressionResult> compress(
    File source, {
    PdfCompressionOptions options = const PdfCompressionOptions(),
  }) async {
    final int originalSize = await source.length();
    final Directory tempDir = await getTemporaryDirectory();
    final String outputPath = p.join(
      tempDir.path,
      '${p.basenameWithoutExtension(source.path)}_compressed.pdf',
    );
    final File compressedFile = File(outputPath);

    final bool nativeSucceeded = await _tryNativeCompression(
      source,
      compressedFile,
      options,
    );

    if (nativeSucceeded) {
      if (options.recompressOnlyIfSmaller &&
          await compressedFile.length() >= originalSize) {
        await compressedFile.delete();
        await source.copy(compressedFile.path);
      }
    } else {
      throw StateError(
        'Native PDF compression is not available on this platform.',
      );
    }

    return PdfCompressionResult(
      originalFile: source,
      compressedFile: compressedFile,
      originalBytes: originalSize,
      compressedBytes: await compressedFile.length(),
    );
  }

  Future<bool> _tryNativeCompression(
    File source,
    File destination,
    PdfCompressionOptions options,
  ) async {
    try {
      if (destination.existsSync()) {
        destination.deleteSync();
      }
      final Map<String, dynamic> args = <String, dynamic>{
        'inputPath': source.path,
        'outputPath': destination.path,
        'jpegQuality': options.jpegQuality ?? 100,
        'imageScale': options.imageScale,
        'onlyIfSmaller': options.recompressOnlyIfSmaller,
        'enableImageRecompress':
            options.jpegQuality != null || options.imageScale < 0.999,
      };
      await _channel.invokeMethod<String>('compressPdf', args);
      return destination.existsSync() && destination.lengthSync() > 0;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}

/// Compression presets to mirror the earlier Syncfusion options for UI parity.
enum PdfCompressionLevel {
  best,
  aboveNormal,
  normal,
  belowNormal,
  bestSpeed,
  none,
}

/// Settings to control compression strategy.
class PdfCompressionOptions {
  const PdfCompressionOptions({
    this.compressionLevel = PdfCompressionLevel.best,
    this.jpegQuality,
    this.recompressOnlyIfSmaller = true,
    this.imageScale = 1.0,
  }) : assert(
          jpegQuality == null || (jpegQuality >= 0 && jpegQuality <= 100),
          'JPEG quality must be null or between 0-100.',
        ),
        assert(
          imageScale > 0 && imageScale <= 1,
          'Image scale must be within (0, 1].',
        );

  final PdfCompressionLevel compressionLevel;

  /// JPEG quality to use for recompressing embedded JPEG images.
  /// If null, images are left untouched.
  final int? jpegQuality;

  /// Whether to keep the original stream if recompression produces a larger file.
  final bool recompressOnlyIfSmaller;

  /// Factor used to scale down raster images, 1 leaves the size untouched.
  final double imageScale;

  PdfCompressionOptions copyWith({
    PdfCompressionLevel? compressionLevel,
    int? jpegQuality,
    bool? recompressOnlyIfSmaller,
    double? imageScale,
  }) {
    return PdfCompressionOptions(
      compressionLevel: compressionLevel ?? this.compressionLevel,
      jpegQuality: jpegQuality ?? this.jpegQuality,
      recompressOnlyIfSmaller:
          recompressOnlyIfSmaller ?? this.recompressOnlyIfSmaller,
      imageScale: imageScale ?? this.imageScale,
    );
  }
}
