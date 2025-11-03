# PDF Compressor

Flutter application for compressing existing PDF files while preserving their original text and vector content. The app keeps the document structure intact and avoids rasterising pages into images.

## Features
- Pick any PDF from the local filesystem using a native file chooser.
- Choose the compression level that best matches your quality/size needs.
- Optional JPEG recompression with adjustable quality and image down-scaling to significantly shrink image-heavy PDFs.
- Android builds call into native code (via pdfbox-android) through a Flutter platform channel so compression can leverage device-optimised routines. Other platforms fall back to a pure Dart pipeline.
- Compresses in-place using Syncfusion's PDF engine so text, images, and vectors remain searchable and selectable.
- Provides file size statistics before and after compression along with the output file path.

## Requirements
- Flutter 3.19+ (SDK constraint set to Dart 3.9.2).
- macOS, Windows, or Linux desktop platforms; Android and iOS also supported provided file access permissions are configured.
- Syncfusion Flutter PDF dependency (`syncfusion_flutter_pdf`). A free community licence is available from Syncfusion for eligible users.

## Running the app
```bash
cd pdf_compressor
flutter run
```

When you launch the app:
1. Select a PDF file.
2. Adjust the compression level and (optionally) tweak image settings:
   - Lower the JPEG quality slider for stronger compression.
   - Enable "Resize large images" to shrink raster pages before encoding.
3. Tap **Compress PDF** and wait for the progress indicator to complete.
4. Copy the generated file path or open it from your file manager.

The compressed file is written to the platform's temporary directory with a `_compressed.pdf` suffix so the source file remains untouched.

## Testing
```bash
flutter test
```
