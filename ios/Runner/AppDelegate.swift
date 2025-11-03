import Flutter
import PDFKit
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if let controller = window?.rootViewController as? FlutterViewController {
      let channel = FlutterMethodChannel(
        name: "pdf_compressor/native",
        binaryMessenger: controller.binaryMessenger
      )

      channel.setMethodCallHandler { [weak self] call, result in
        guard call.method == "compressPdf" else {
          result(FlutterMethodNotImplemented)
          return
        }

        guard
          let arguments = call.arguments as? [String: Any],
          let inputPath = arguments["inputPath"] as? String,
          let outputPath = arguments["outputPath"] as? String
        else {
          result(
            FlutterError(
              code: "invalid_args",
              message: "Input or output path missing",
              details: nil
            )
          )
          return
        }

        let enableImageRecompress = arguments["enableImageRecompress"] as? Bool ?? false
        let jpegQuality = arguments["jpegQuality"] as? Int ?? 100
        let imageScale = arguments["imageScale"] as? Double ?? 1.0
        let onlyIfSmaller = arguments["onlyIfSmaller"] as? Bool ?? true

        DispatchQueue.global(qos: .userInitiated).async {
          guard let self else { return }

          do {
            try self.compressPdfNative(
              inputPath: inputPath,
              outputPath: outputPath,
              enableImageRecompress: enableImageRecompress,
              jpegQuality: jpegQuality,
              imageScale: imageScale,
              onlyIfSmaller: onlyIfSmaller
            )
            DispatchQueue.main.async {
              result(outputPath)
            }
          } catch {
            DispatchQueue.main.async {
              result(
                FlutterError(
                  code: "native_error",
                  message: error.localizedDescription,
                  details: nil
                )
              )
            }
          }
        }
      }
    }

    GeneratedPluginRegistrant.register(with: self)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private func compressPdfNative(
    inputPath: String,
    outputPath: String,
    enableImageRecompress: Bool,
    jpegQuality: Int,
    imageScale: Double,
    onlyIfSmaller: Bool
  ) throws {
    let fileManager = FileManager.default
    let inputURL = URL(fileURLWithPath: inputPath)
    let outputURL = URL(fileURLWithPath: outputPath)

    guard fileManager.fileExists(atPath: inputURL.path) else {
      throw NSError(
        domain: "PdfCompressor",
        code: 404,
        userInfo: [NSLocalizedDescriptionKey: "Input file not found"]
      )
    }

    if fileManager.fileExists(atPath: outputURL.path) {
      try fileManager.removeItem(at: outputURL)
    }

    guard enableImageRecompress else {
      try fileManager.copyItem(at: inputURL, to: outputURL)
      return
    }

    guard let document = PDFDocument(url: inputURL) else {
      throw NSError(
        domain: "PdfCompressor",
        code: 400,
        userInfo: [NSLocalizedDescriptionKey: "Unable to open input PDF document"]
      )
    }

    let pageCount = document.pageCount
    if pageCount == 0 {
      try fileManager.copyItem(at: inputURL, to: outputURL)
      return
    }

    let tempURL = outputURL
      .deletingLastPathComponent()
      .appendingPathComponent(UUID().uuidString + ".pdf")

    guard UIGraphicsBeginPDFContextToFile(tempURL.path, .zero, nil) else {
      throw NSError(
        domain: "PdfCompressor",
        code: 500,
        userInfo: [NSLocalizedDescriptionKey: "Failed to create PDF context"]
      )
    }

    defer {
      UIGraphicsEndPDFContext()
    }

    for index in 0..<pageCount {
      guard let page = document.page(at: index) else {
        continue
      }

      let pageBounds = page.bounds(for: .mediaBox)
      UIGraphicsBeginPDFPageWithInfo(pageBounds, nil)
      guard let context = UIGraphicsGetCurrentContext() else {
        continue
      }

      drawPage(
        page,
        in: context,
        bounds: pageBounds,
        jpegQuality: jpegQuality,
        scaleFactor: imageScale
      )
    }

    let originalSize = try fileSize(at: inputURL)
    let compressedSize = try fileSize(at: tempURL)

    if onlyIfSmaller, compressedSize >= originalSize {
      try fileManager.removeItem(at: tempURL)
      try fileManager.copyItem(at: inputURL, to: outputURL)
    } else {
      if fileManager.fileExists(atPath: outputURL.path) {
        try fileManager.removeItem(at: outputURL)
      }
      try fileManager.moveItem(at: tempURL, to: outputURL)
    }
  }

  private func drawPage(
    _ page: PDFPage,
    in context: CGContext,
    bounds: CGRect,
    jpegQuality: Int,
    scaleFactor: Double
  ) {
    let clampedQuality = max(0, min(100, jpegQuality))
    let renderScale = CGFloat(max(0.1, min(1.0, scaleFactor)))
    let shouldRasterize = renderScale < 0.999 || clampedQuality < 100

    guard shouldRasterize else {
      context.saveGState()
      context.translateBy(x: 0, y: bounds.height)
      context.scaleBy(x: 1.0, y: -1.0)
      if let pageRef = page.pageRef {
        context.drawPDFPage(pageRef)
      } else {
        page.draw(with: .mediaBox, to: context)
      }
      context.restoreGState()
      return
    }

    guard
      let rasterImage = rasterizePage(
        page,
        bounds: bounds,
        scale: renderScale
      ),
      let jpegData = rasterImage.jpegData(
        compressionQuality: CGFloat(clampedQuality) / 100.0
      ),
      let provider = CGDataProvider(data: jpegData as CFData),
      let jpegImage = CGImage(
        jpegDataProviderSource: provider,
        decode: nil,
        shouldInterpolate: true,
        intent: .defaultIntent
      )
    else {
      // Fallback to drawing the original page if rasterization fails.
      context.saveGState()
      context.translateBy(x: 0, y: bounds.height)
      context.scaleBy(x: 1.0, y: -1.0)
      if let pageRef = page.pageRef {
        context.drawPDFPage(pageRef)
      } else {
        page.draw(with: .mediaBox, to: context)
      }
      context.restoreGState()
      return
    }

    context.saveGState()
    context.translateBy(x: 0, y: bounds.height)
    context.scaleBy(x: 1.0, y: -1.0)
    context.draw(jpegImage, in: CGRect(origin: .zero, size: bounds.size))
    context.restoreGState()
  }

  private func rasterizePage(
    _ page: PDFPage,
    bounds: CGRect,
    scale: CGFloat
  ) -> UIImage? {
    let basePixelsPerPoint: CGFloat = 3.0
    let pixelsPerPoint = max(1.0, basePixelsPerPoint * scale)
    let pixelWidth = max(1, Int(bounds.width * pixelsPerPoint))
    let pixelHeight = max(1, Int(bounds.height * pixelsPerPoint))
    guard
      let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
      let bitmapContext = CGContext(
        data: nil,
        width: pixelWidth,
        height: pixelHeight,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      )
    else {
      return nil
    }

    bitmapContext.interpolationQuality = .high
    bitmapContext.setFillColor(UIColor.white.cgColor)
    bitmapContext.fill(CGRect(x: 0, y: 0, width: CGFloat(pixelWidth), height: CGFloat(pixelHeight)))
    bitmapContext.saveGState()
    bitmapContext.scaleBy(x: pixelsPerPoint, y: pixelsPerPoint)
    bitmapContext.translateBy(x: 0, y: bounds.height)
    bitmapContext.scaleBy(x: 1.0, y: -1.0)

    if let pageRef = page.pageRef {
      bitmapContext.drawPDFPage(pageRef)
    } else {
      page.draw(with: .mediaBox, to: bitmapContext)
    }

    bitmapContext.restoreGState()

    guard let cgImage = bitmapContext.makeImage() else {
      return nil
    }
    return UIImage(cgImage: cgImage)
  }

  private func fileSize(at url: URL) throws -> Int {
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    let sizeValue = attributes[.size] as? NSNumber
    return sizeValue?.intValue ?? 0
  }
}
