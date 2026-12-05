package com.example.my_alt_generator

import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL_NAME = "com.example.my_alt_generator/image_normalizer"
        private const val METHOD_NORMALIZE_TO_WEBP = "normalizeToWebp"
    }

    private val workerExecutor: ExecutorService = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_NAME)
            .setMethodCallHandler { call, result ->
                if (call.method != METHOD_NORMALIZE_TO_WEBP) {
                    result.notImplemented()
                    return@setMethodCallHandler
                }

                val path = call.argument<String>("path")
                val maxDimension = call.argument<Number>("maxDimension")?.toInt()
                val quality = call.argument<Number>("quality")?.toInt()
                if (path.isNullOrBlank() || maxDimension == null || quality == null) {
                    result.error(
                        "INVALID_ARGUMENTS",
                        "Expected non-empty path, maxDimension, and quality",
                        null,
                    )
                    return@setMethodCallHandler
                }

                val cacheDir = applicationContext.cacheDir
                workerExecutor.execute {
                    try {
                        val normalizedBytes = ImageNormalizer.normalizeToWebp(
                            sourcePath = path,
                            cacheDir = cacheDir,
                            maxDimension = maxDimension,
                            quality = quality,
                        )
                        mainHandler.post { result.success(normalizedBytes) }
                    } catch (t: Throwable) {
                        mainHandler.post {
                            result.error(
                                "IMAGE_NORMALIZATION_FAILED",
                                t.message ?: "Failed to normalize image",
                                null,
                            )
                        }
                    }
                }
            }
    }

    override fun onDestroy() {
        workerExecutor.shutdownNow()
        mainHandler.removeCallbacksAndMessages(null)
        super.onDestroy()
    }
}
