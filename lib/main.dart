import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import 'services/pdf_compressor.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const PdfCompressorApp());
}

class PdfCompressorApp extends StatelessWidget {
  const PdfCompressorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PDF Compressor',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      home: const PdfCompressorHomePage(),
    );
  }
}

class PdfCompressorHomePage extends StatefulWidget {
  const PdfCompressorHomePage({super.key});

  @override
  State<PdfCompressorHomePage> createState() => _PdfCompressorHomePageState();
}

class _PdfCompressorHomePageState extends State<PdfCompressorHomePage> {
  final PdfCompressorService _compressor = PdfCompressorService();
  final Map<PdfCompressionLevel, String> _levelLabels = const {
    PdfCompressionLevel.best: 'Best (smallest size)',
    PdfCompressionLevel.aboveNormal: 'Above normal',
    PdfCompressionLevel.normal: 'Normal',
    PdfCompressionLevel.belowNormal: 'Below normal',
    PdfCompressionLevel.bestSpeed: 'Best speed',
    PdfCompressionLevel.none: 'No compression',
  };

  PdfCompressionLevel _selectedLevel = PdfCompressionLevel.best;
  bool _recompressImages = true;
  bool _resizeImages = false;
  double _jpegQuality = 75;
  double _imageScalePercent = 80;
  File? _selectedFile;
  PdfCompressionResult? _result;
  bool _isBusy = false;
  String? _error;


  Future<void> _pickPdf() async {
    setState(() {
      _error = null;
    });
    final FilePickerResult? pickerResult = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
    );
    if (pickerResult == null || pickerResult.files.single.path == null) {
      return;
    }
    final File file = File(pickerResult.files.single.path!);
    setState(() {
      _selectedFile = file;
      _result = null;
    });
  }

  Future<void> _compressSelectedFile() async {
    final File? file = _selectedFile;
    if (file == null) {
      setState(() {
        _error = 'Select a PDF first.';
      });
      return;
    }

    setState(() {
      _isBusy = true;
      _error = null;
    });

    try {
      final PdfCompressionResult result = await _compressor.compress(
        file,
        options: PdfCompressionOptions(
          compressionLevel: _selectedLevel,
          jpegQuality: _recompressImages ? _jpegQuality.round() : null,
          imageScale: _recompressImages && _resizeImages
              ? (_imageScalePercent / 100).clamp(0.3, 1.0)
              : 1,
        ),
      );
      setState(() {
        _result = result;
      });
    } catch (error) {
      setState(() {
        _error = 'Failed to compress PDF: $error';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
        });
      }
    }
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) {
      return '$bytes B';
    }
    const List<String> suffixes = ['KB', 'MB', 'GB', 'TB'];
    double size = bytes / 1024;
    int suffixIndex = 0;
    while (size >= 1024 && suffixIndex < suffixes.length - 1) {
      size /= 1024;
      suffixIndex++;
    }
    return '${size.toStringAsFixed(2)} ${suffixes[suffixIndex]}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('PDF Compressor'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Compress PDF files without rasterising text or images.',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 24),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '1. Select a PDF file',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: _isBusy ? null : _pickPdf,
                        icon: const Icon(Icons.upload_file),
                        label: const Text('Choose PDF'),
                      ),
                      if (_selectedFile != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          'Selected: ${_selectedFile!.path.split(Platform.pathSeparator).last}',
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Original size: ${_formatBytes(_selectedFile!.lengthSync())}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '2. Compression settings',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 12),
                      DropdownMenu<PdfCompressionLevel>(
                        enabled: !_isBusy,
                        initialSelection: _selectedLevel,
                        label: const Text('Compression level'),
                        dropdownMenuEntries: _levelLabels.entries
                            .map(
                              (entry) => DropdownMenuEntry(
                                value: entry.key,
                                label: entry.value,
                              ),
                            )
                            .toList(),
                        onSelected: (level) {
                          if (level != null) {
                            setState(() {
                              _selectedLevel = level;
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _isBusy ? null : _compressSelectedFile,
                        icon: const Icon(Icons.compress),
                        label: const Text('Compress PDF'),
                      ),
                      if (_isBusy) ...[
                        const SizedBox(height: 16),
                        const LinearProgressIndicator(),
                        const SizedBox(height: 4),
                        const Text('Compressing, please wait...'),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '3. Image optimisation',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Recompress embedded JPEG images'),
                        subtitle: const Text(
                          'Lowers JPEG quality while keeping text and vector layers untouched.',
                        ),
                        value: _recompressImages,
                        onChanged: _isBusy
                            ? null
                            : (value) {
                                setState(() {
                                  _recompressImages = value;
                                  if (!value) {
                                    _resizeImages = false;
                                  }
                                });
                              },
                      ),
                      if (_recompressImages) ...[
                        const SizedBox(height: 12),
                        Text(
                          'JPEG quality: ${_jpegQuality.round()}',
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                        Slider(
                          value: _jpegQuality,
                          min: 30,
                          max: 95,
                          divisions: 13,
                          label: _jpegQuality.round().toString(),
                          onChanged: _isBusy
                              ? null
                              : (value) {
                                  setState(() {
                                    _jpegQuality = value;
                                  });
                                },
                        ),
                        const SizedBox(height: 12),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Resize large images'),
                          subtitle: const Text(
                            'Scales wide images before recompressing to reduce file size further.',
                          ),
                          value: _resizeImages,
                          onChanged: _isBusy
                              ? null
                              : (value) {
                                  setState(() {
                                    _resizeImages = value;
                                  });
                                },
                        ),
                        if (_resizeImages) ...[
                          const SizedBox(height: 8),
                          Text(
                            'Scale images to ${_imageScalePercent.round()}% of original size',
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                          Slider(
                            value: _imageScalePercent,
                            min: 30,
                            max: 100,
                            divisions: 14,
                            label: _imageScalePercent.round().toString(),
                            onChanged: _isBusy
                                ? null
                                : (value) {
                                    setState(() {
                                      _imageScalePercent = value;
                                    });
                                  },
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 16),
                Card(
                  color: Theme.of(context).colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                ),
              ],
              if (_result != null) ...[
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '4. Compression result',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 12),
                        _ResultRow(
                          label: 'Compressed file path',
                          value: _result!.compressedFile.path,
                        ),
                        _ResultRow(
                          label: 'Compressed size',
                          value: _formatBytes(_result!.compressedBytes),
                        ),
                        _ResultRow(
                          label: 'Savings',
                          value:
                              '${_result!.percentSaved.clamp(0, 100).toStringAsFixed(2)} %',
                        ),
                        if (_result!.compressedBytes >=
                            _result!.originalBytes) ...[
                          const SizedBox(height: 12),
                          const Text(
                            'Tip: Try a different compression level for further size reduction.',
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium,
          ),
          const SizedBox(height: 2),
          SelectableText(value),
        ],
      ),
    );
  }
}
