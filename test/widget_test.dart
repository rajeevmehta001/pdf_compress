// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter_test/flutter_test.dart';

import 'package:pdf_compressor/main.dart';

void main() {
  testWidgets('loads compressor home page', (WidgetTester tester) async {
    await tester.pumpWidget(const PdfCompressorApp());

    expect(find.text('PDF Compressor'), findsWidgets);
    expect(
      find.text('Compress PDF files without rasterising text or images.'),
      findsOneWidget,
    );
  });
}
