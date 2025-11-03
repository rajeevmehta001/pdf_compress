import 'dart:io';

import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';
// ignore: implementation_imports
import 'package:syncfusion_flutter_pdf/src/pdf/implementation/io/object_info.dart';
// ignore: implementation_imports
import 'package:syncfusion_flutter_pdf/src/pdf/implementation/io/pdf_constants.dart';
// ignore: implementation_imports
import 'package:syncfusion_flutter_pdf/src/pdf/implementation/pdf_document/pdf_document.dart'
    show PdfDocumentHelper;
// ignore: implementation_imports
import 'package:syncfusion_flutter_pdf/src/pdf/implementation/primitives/pdf_array.dart';
// ignore: implementation_imports
import 'package:syncfusion_flutter_pdf/src/pdf/implementation/primitives/pdf_name.dart';
// ignore: implementation_imports
import 'package:syncfusion_flutter_pdf/src/pdf/implementation/primitives/pdf_number.dart';
// ignore: implementation_imports
import 'package:syncfusion_flutter_pdf/src/pdf/implementation/primitives/pdf_reference_holder.dart';
// ignore: implementation_imports
import 'package:syncfusion_flutter_pdf/src/pdf/implementation/primitives/pdf_stream.dart';
// ignore: implementation_imports
import 'package:syncfusion_flutter_pdf/src/pdf/interfaces/pdf_interface.dart';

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

/// Handles PDF compression while keeping the document contents intact.
///
/// The service first attempts to invoke a native platform compressor (Android
/// uses pdfbox-android via a method channel). If no native implementation is
/// available, it falls back to a pure Dart/Syncfusion pipeline.
class PdfCompressorService {
  static const MethodChannel _channel = MethodChannel('pdf_compressor/native');

  /// Compress [source] with the given [options].
  /// Compress [source] using the given [level], keeping existing text/images.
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
      final PdfCompressionOptions structuralOptions = PdfCompressionOptions(
        compressionLevel: options.compressionLevel,
        recompressOnlyIfSmaller: options.recompressOnlyIfSmaller,
        jpegQuality: null,
        imageScale: 1.0,
      );
      await _compressWithSyncfusion(
        compressedFile,
        compressedFile,
        structuralOptions,
      );
    } else {
      await _compressWithSyncfusion(source, compressedFile, options);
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

  Future<void> _compressWithSyncfusion(
    File source,
    File destination,
    PdfCompressionOptions options,
  ) async {
    final List<int> inputBytes = await source.readAsBytes();
    final PdfDocument document = PdfDocument(inputBytes: inputBytes);
    document.compressionLevel = options.compressionLevel;
    document.fileStructure.incrementalUpdate = false;
    document.fileStructure.crossReferenceType =
        PdfCrossReferenceType.crossReferenceStream;

    _optimizeDocument(document, options);

    final List<int> outputBytes = await document.save();
    document.dispose();
    await destination.writeAsBytes(outputBytes, flush: true);
  }

  void _optimizeDocument(
    PdfDocument document,
    PdfCompressionOptions options,
  ) {
    final bool shouldRecompress =
        options.jpegQuality != null || options.imageScale < 0.999;
    if (!shouldRecompress) {
      return;
    }
    final int quality = options.jpegQuality ?? 80;
    _recompressJpegStreams(
      document,
      quality: quality,
      onlyIfSmaller: options.recompressOnlyIfSmaller,
      scale: options.imageScale,
    );
  }

  void _recompressJpegStreams(
    PdfDocument document, {
    required int quality,
    bool onlyIfSmaller = true,
    double scale = 1.0,
  }) {
    final List<PdfObjectInfo>? objects =
        PdfDocumentHelper.getHelper(document).objects.objectCollection;
    if (objects == null) {
      return;
    }
    for (final PdfObjectInfo objectInfo in objects) {
      final IPdfPrimitive? primitive = objectInfo.object;
      if (primitive is! PdfStream) {
        continue;
      }

      final String? subtype = _readName(primitive[PdfDictionaryProperties.subtype]);
      if (subtype != PdfDictionaryProperties.image) {
        continue;
      }

      final Set<String> filters = _readFilters(primitive[PdfDictionaryProperties.filter]);
      if (!filters.contains(PdfDictionaryProperties.dctDecode)) {
        continue;
      }

      final List<int>? data = primitive.dataStream;
      if (data == null || data.isEmpty) {
        continue;
      }

      final Uint8List sourceBytes =
          data is Uint8List ? data : Uint8List.fromList(data);
      img.Image? bitmap = img.decodeJpg(sourceBytes);
      if (bitmap == null) {
        continue;
      }

      if (scale < 0.999) {
        final int targetWidth = (bitmap.width * scale).floor();
        final int targetHeight = (bitmap.height * scale).floor();
        if (targetWidth > 0 && targetHeight > 0) {
          bitmap = img.copyResize(
            bitmap,
            width: targetWidth,
            height: targetHeight,
            interpolation: img.Interpolation.average,
          );
        }
      }

      final Uint8List encoded = img.encodeJpg(bitmap, quality: quality);
      if (onlyIfSmaller && encoded.length >= data.length) {
        continue;
      }

      primitive.data = encoded;
      primitive.remove(PdfDictionaryProperties.decodeParms);
      primitive[PdfDictionaryProperties.filter] =
          PdfName(PdfDictionaryProperties.dctDecode);
      primitive[PdfDictionaryProperties.length] = PdfNumber(encoded.length);
      primitive.compress = false;
    }
  }

  String? _readName(IPdfPrimitive? primitive) {
    if (primitive is PdfName) {
      return primitive.name;
    }
    if (primitive is PdfReferenceHolder) {
      return _readName(primitive.object);
    }
    return null;
  }

  Set<String> _readFilters(IPdfPrimitive? primitive) {
    if (primitive is PdfName) {
      return {primitive.name ?? ''};
    }
    if (primitive is PdfArray) {
      final Set<String> values = <String>{};
      for (int i = 0; i < primitive.count; i++) {
        final String? name = _readName(primitive[i]);
        if (name != null) {
          values.add(name);
        }
      }
      return values;
    }
    if (primitive is PdfReferenceHolder) {
      return _readFilters(primitive.object);
    }
    return <String>{};
  }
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
