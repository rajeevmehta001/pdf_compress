package com.example.pdf_compressor

import android.graphics.Bitmap
import android.util.Log
import com.tom_roush.pdfbox.android.PDFBoxResourceLoader
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.PDPage
import com.tom_roush.pdfbox.pdmodel.graphics.image.JPEGFactory
import com.tom_roush.pdfbox.pdmodel.graphics.image.PDImageXObject
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import kotlin.math.max
import kotlin.math.roundToInt

class MainActivity : FlutterActivity() {
    private val channelName = "pdf_compressor/native"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        PDFBoxResourceLoader.init(applicationContext)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            channelName
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "compressPdf" -> handleCompress(call, result)
                else -> result.notImplemented()
            }
        }
    }

    private fun handleCompress(call: MethodCall, result: MethodChannel.Result) {
        val inputPath = call.argument<String>("inputPath")
        val outputPath = call.argument<String>("outputPath")
        if (inputPath.isNullOrEmpty() || outputPath.isNullOrEmpty()) {
            result.error("invalid_args", "Input or output path missing", null)
            return
        }
        val enableImageRecompress = call.argument<Boolean>("enableImageRecompress") ?: false
        val jpegQuality = call.argument<Int>("jpegQuality") ?: 100
        val scaleFactor = call.argument<Double>("imageScale") ?: 1.0
        val recompressOnlyIfSmaller = call.argument<Boolean>("onlyIfSmaller") ?: true

        val inputFile = File(inputPath)
        if (!inputFile.exists()) {
            result.error("missing_input", "Input file not found at $inputPath", null)
            return
        }

        Thread {
            try {
                val outputFile = File(outputPath)
                outputFile.parentFile?.mkdirs()
                compressPdfNative(
                    inputFile,
                    outputFile,
                    enableImageRecompress,
                    jpegQuality.coerceIn(0, 100),
                    scaleFactor,
                    recompressOnlyIfSmaller
                )
                runOnUiThread {
                    result.success(outputFile.absolutePath)
                }
            } catch (e: Exception) {
                Log.e("PdfCompressor", "Native compression failed", e)
                runOnUiThread {
                    result.error("native_error", e.localizedMessage, null)
                }
            }
        }.start()
    }

    private fun compressPdfNative(
        input: File,
        output: File,
        enableImageRecompress: Boolean,
        jpegQuality: Int,
        scaleFactor: Double,
        onlyIfSmaller: Boolean
    ) {
        val safeScale = scaleFactor.coerceIn(0.1, 1.0)
        PDDocument.load(input).use { document ->
            for (page in document.pages) {
                recompressImagesOnPage(
                    page,
                    document,
                    enableImageRecompress,
                    jpegQuality,
                    safeScale,
                    onlyIfSmaller
                )
            }
            document.save(output)
        }
    }

    private fun recompressImagesOnPage(
        page: PDPage,
        document: PDDocument,
        enableImageRecompress: Boolean,
        jpegQuality: Int,
        scaleFactor: Double,
        onlyIfSmaller: Boolean
    ) {
        if (!enableImageRecompress) {
            return
        }
        val resources = page.resources ?: return
        for (name in resources.xObjectNames) {
            val xObject = try {
                resources.getXObject(name)
            } catch (io: IOException) {
                Log.w("PdfCompressor", "Failed to load XObject", io)
                null
            } ?: continue
            if (xObject !is PDImageXObject) {
                continue
            }
            // skip if image already highly compressed and no scaling requested
            val targetQuality = jpegQuality.coerceIn(0, 100)
            val shouldScale = scaleFactor < 0.999
            val shouldReencode = targetQuality < 100 || shouldScale
            if (!shouldReencode) {
                continue
            }
            val originalLength = xObject.stream.length
            val bitmap = try {
                xObject.image
            } catch (io: IOException) {
                Log.w("PdfCompressor", "Unable to decode bitmap", io)
                null
            } ?: continue
            val scaledBitmap = if (shouldScale) {
                val width = max(1, (bitmap.width * scaleFactor).roundToInt())
                val height = max(1, (bitmap.height * scaleFactor).roundToInt())
                Bitmap.createScaledBitmap(bitmap, width, height, true)
            } else {
                bitmap
            }
            val newImage = try {
                val qualityAsFloat = (targetQuality.coerceIn(0, 100)) / 100f
                JPEGFactory.createFromImage(document, scaledBitmap, qualityAsFloat)
            } catch (io: IOException) {
                Log.w("PdfCompressor", "Failed to encode JPEG", io)
                continue
            }
            val shouldReplace = if (onlyIfSmaller) {
                val newStreamLength = newImage.stream.length
                newStreamLength < originalLength
            } else {
                true
            }
            if (shouldScale && scaledBitmap !== bitmap && !scaledBitmap.isRecycled) {
                scaledBitmap.recycle()
            }
            if (shouldReplace) {
                resources.put(name, newImage)
            }
        }
    }
}
