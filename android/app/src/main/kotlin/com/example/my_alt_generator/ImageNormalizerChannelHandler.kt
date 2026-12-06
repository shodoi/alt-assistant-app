package com.example.my_alt_generator

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Handles MethodChannel calls for normalizing source images to metadata-free WebP bytes
 * while guarding against activity/engine lifecycle races and post-destroy callbacks.
 */
class ImageNormalizerChannelHandler(
    private val cacheDirProvider: () -> File,
    private val workerExecutor: ExecutorService = Executors.newSingleThreadExecutor(),
    private val mainHandler: Handler = Handler(Looper.getMainLooper()),
    private val normalizer: (
        sourcePath: String,
        cacheDir: File,
        maxDimension: Int,
        quality: Int,
    ) -> ByteArray = { sourcePath, cacheDir, maxDimension, quality ->
        ImageNormalizer.normalizeToWebp(
            sourcePath = sourcePath,
            cacheDir = cacheDir,
            maxDimension = maxDimension,
            quality = quality,
        )
    },
) : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL_NAME = "com.example.my_alt_generator/image_normalizer"
        const val METHOD_NORMALIZE_TO_WEBP = "normalizeToWebp"
        const val ERROR_INVALID_ARGUMENTS = "INVALID_ARGUMENTS"
        const val ERROR_IMAGE_NORMALIZATION_FAILED = "IMAGE_NORMALIZATION_FAILED"
        const val ERROR_ACTIVITY_DESTROYED = "ACTIVITY_DESTROYED"
    }

    private val destroyed = AtomicBoolean(false)
    private val channelLock = Any()
    private var channel: MethodChannel? = null

    val isDestroyed: Boolean
        get() = destroyed.get()

    /**
     * Registers this handler on [messenger]. Does nothing if [destroy] has already been called.
     */
    fun attach(messenger: BinaryMessenger) {
        synchronized(channelLock) {
            if (destroyed.get()) {
                return
            }
            channel?.setMethodCallHandler(null)
            val newChannel = MethodChannel(messenger, CHANNEL_NAME)
            newChannel.setMethodCallHandler(this)
            channel = newChannel
        }
    }

    /**
     * Unregisters the MethodChannel handler so the detached FlutterEngine does not retain it.
     */
    fun detach() {
        synchronized(channelLock) {
            channel?.setMethodCallHandler(null)
            channel = null
        }
    }

    /**
     * Marks this handler as destroyed, detaches the channel, shuts down the worker executor,
     * and clears pending main-thread callbacks. Idempotent and thread-safe.
     */
    fun destroy() {
        if (!destroyed.compareAndSet(false, true)) {
            return
        }
        detach()
        workerExecutor.shutdownNow()
        mainHandler.removeCallbacksAndMessages(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (destroyed.get()) {
            result.error(
                ERROR_ACTIVITY_DESTROYED,
                "Activity has been destroyed",
                null,
            )
            return
        }

        if (call.method != METHOD_NORMALIZE_TO_WEBP) {
            result.notImplemented()
            return
        }

        val args = call.arguments as? Map<*, *>
        val path = args?.get("path") as? String
        val maxDimension = (args?.get("maxDimension") as? Number)?.toInt()
        val quality = (args?.get("quality") as? Number)?.toInt()
        if (path.isNullOrBlank() ||
            maxDimension == null ||
            maxDimension <= 0 ||
            quality == null ||
            quality !in 0..100
        ) {
            result.error(
                ERROR_INVALID_ARGUMENTS,
                "Expected non-empty path, positive maxDimension, and quality in 0..100",
                null,
            )
            return
        }

        val cacheDir = try {
            cacheDirProvider()
        } catch (t: Throwable) {
            if (!destroyed.get()) {
                result.error(
                    ERROR_IMAGE_NORMALIZATION_FAILED,
                    t.message ?: "Failed to resolve cache directory",
                    null,
                )
            }
            return
        }

        try {
            workerExecutor.execute {
                if (destroyed.get()) {
                    return@execute
                }
                try {
                    val normalizedBytes = normalizer(path, cacheDir, maxDimension, quality)
                    postIfActive { result.success(normalizedBytes) }
                } catch (t: Throwable) {
                    postIfActive {
                        result.error(
                            ERROR_IMAGE_NORMALIZATION_FAILED,
                            t.message ?: "Failed to normalize image",
                            null,
                        )
                    }
                }
            }
        } catch (_: RejectedExecutionException) {
            if (destroyed.get()) {
                result.error(
                    ERROR_ACTIVITY_DESTROYED,
                    "Activity has been destroyed",
                    null,
                )
            } else {
                result.error(
                    ERROR_IMAGE_NORMALIZATION_FAILED,
                    "Image normalization worker is unavailable",
                    null,
                )
            }
        }
    }

    private inline fun postIfActive(crossinline block: () -> Unit) {
        if (destroyed.get()) {
            return
        }
        mainHandler.post {
            if (!destroyed.get()) {
                block()
            }
        }
    }
}
