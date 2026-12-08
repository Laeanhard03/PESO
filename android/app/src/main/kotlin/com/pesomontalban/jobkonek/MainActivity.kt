package com.pesomontalban.jobkonek

import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val pdfWorker = Executors.newSingleThreadExecutor()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Shows the applicant's own Resume / PESO Form PDF inside the app.
        // Pages are drawn by Android's built-in PdfRenderer; the file stays
        // in the app's private cache and is deleted right after.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "jobkonek/pdf")
            .setMethodCallHandler { call, result ->
                if (call.method != "render") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val bytes = call.argument<ByteArray>("bytes")
                val width = (call.argument<Int>("width") ?: 1080).coerceIn(320, 2000)
                val maxPages = (call.argument<Int>("maxPages") ?: 20).coerceIn(1, 40)
                if (bytes == null || bytes.isEmpty()) {
                    result.error("pdf_empty", "No PDF to show.", null)
                    return@setMethodCallHandler
                }
                val main = Handler(Looper.getMainLooper())
                pdfWorker.execute {
                    try {
                        val pages = renderPdf(bytes, width, maxPages)
                        main.post { result.success(pages) }
                    } catch (error: Exception) {
                        main.post { result.error("pdf_unreadable", "This PDF could not be shown.", null) }
                    }
                }
            }
    }

    private fun renderPdf(bytes: ByteArray, width: Int, maxPages: Int): List<ByteArray> {
        val file = File.createTempFile("preview", ".pdf", cacheDir)
        try {
            file.writeBytes(bytes)
            ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY).use { descriptor ->
                PdfRenderer(descriptor).use { renderer ->
                    val pages = ArrayList<ByteArray>()
                    for (index in 0 until minOf(renderer.pageCount, maxPages)) {
                        renderer.openPage(index).use { page ->
                            val height = (width.toDouble() * page.height / page.width).toInt().coerceAtLeast(1)
                            val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
                            bitmap.eraseColor(Color.WHITE)
                            page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                            val out = ByteArrayOutputStream()
                            bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)
                            bitmap.recycle()
                            pages.add(out.toByteArray())
                        }
                    }
                    return pages
                }
            }
        } finally {
            file.delete()
        }
    }

    override fun onDestroy() {
        pdfWorker.shutdown()
        super.onDestroy()
    }
}
