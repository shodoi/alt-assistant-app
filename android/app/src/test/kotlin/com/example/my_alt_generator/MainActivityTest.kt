package com.example.my_alt_generator

import android.graphics.Bitmap
import android.graphics.Color
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.io.File
import java.nio.Buffer
import java.nio.ByteBuffer
import java.util.concurrent.AbstractExecutorService
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34])
class MainActivityTest {
    @get:Rule
    val tempFolder = TemporaryFolder()

    @Test
    fun returnsNotImplementedForUnknownMethod() {
        val executor = DirectExecutorService()
        val handler = ImageNormalizerChannelHandler(
            cacheDirProvider = { tempFolder.root },
            workerExecutor = executor,
            mainHandler = Handler(Looper.getMainLooper()),
        )
        val result = RecordingResult()

        handler.onMethodCall(MethodCall("unknownMethod", null), result)

        assertEquals(1, result.notImplementedCount)
        assertNull(result.successValue)
        assertNull(result.errorCode)
        assertEquals(0, executor.submittedCount.get())
    }

    @Test
    fun returnsInvalidArgumentsWhenRequiredArgumentsAreMissingOrInvalid() {
        val executor = DirectExecutorService()
        val handler = ImageNormalizerChannelHandler(
            cacheDirProvider = { tempFolder.root },
            workerExecutor = executor,
            mainHandler = Handler(Looper.getMainLooper()),
        )

        val invalidArgumentCases: List<Any?> = listOf(
            null,
            "not-a-map",
            mapOf("maxDimension" to 1536, "quality" to 80),
            mapOf("path" to "   ", "maxDimension" to 1536, "quality" to 80),
            mapOf("path" to 123, "maxDimension" to 1536, "quality" to 80),
            mapOf("path" to "/tmp/source.jpg", "quality" to 80),
            mapOf("path" to "/tmp/source.jpg", "maxDimension" to 0, "quality" to 80),
            mapOf("path" to "/tmp/source.jpg", "maxDimension" to -10, "quality" to 80),
            mapOf("path" to "/tmp/source.jpg", "maxDimension" to 1536),
            mapOf("path" to "/tmp/source.jpg", "maxDimension" to 1536, "quality" to -1),
            mapOf("path" to "/tmp/source.jpg", "maxDimension" to 1536, "quality" to 101),
        )

        for (arguments in invalidArgumentCases) {
            val result = RecordingResult()
            handler.onMethodCall(
                MethodCall(ImageNormalizerChannelHandler.METHOD_NORMALIZE_TO_WEBP, arguments),
                result,
            )
            assertEquals(
                "Expected INVALID_ARGUMENTS for args=$arguments",
                ImageNormalizerChannelHandler.ERROR_INVALID_ARGUMENTS,
                result.errorCode,
            )
            assertNull(result.successValue)
            assertEquals(0, result.notImplementedCount)
        }
        assertEquals(0, executor.submittedCount.get())
    }

    @Test
    fun attachesAndDetachesMethodCallHandlerOnChannelLifecycle() {
        val executor = DirectExecutorService()
        val handler = ImageNormalizerChannelHandler(
            cacheDirProvider = { tempFolder.root },
            workerExecutor = executor,
            mainHandler = Handler(Looper.getMainLooper()),
        )
        val messenger = RecordingBinaryMessenger()

        handler.attach(messenger)

        val registeredHandler = messenger.handlers[ImageNormalizerChannelHandler.CHANNEL_NAME]
        assertNotNull(registeredHandler)
        assertEquals(
            listOf(ImageNormalizerChannelHandler.CHANNEL_NAME to true),
            messenger.registrations,
        )

        val encodedCall = StandardMethodCodec.INSTANCE.encodeMethodCall(MethodCall("unknownMethod", null))
        (encodedCall as Buffer).flip()
        var replyReceived = false
        var replyBuffer: ByteBuffer? = ByteBuffer.allocate(1)
        registeredHandler!!.onMessage(encodedCall) { reply ->
            replyReceived = true
            replyBuffer = reply
        }
        assertTrue(replyReceived)
        assertNull(replyBuffer)

        handler.detach()

        assertNull(messenger.handlers[ImageNormalizerChannelHandler.CHANNEL_NAME])
        assertEquals(
            listOf(
                ImageNormalizerChannelHandler.CHANNEL_NAME to true,
                ImageNormalizerChannelHandler.CHANNEL_NAME to false,
            ),
            messenger.registrations,
        )
    }

    @Test
    fun normalizesValidImageOnWorkerAndPostsSuccessAndErrorOnFailure() {
        val cacheDir = tempFolder.newFolder("cache")
        val sourceFile = File(cacheDir, "input.jpg")
        val bitmap = Bitmap.createBitmap(120, 80, Bitmap.Config.ARGB_8888)
        bitmap.eraseColor(Color.BLUE)
        sourceFile.outputStream().use { out ->
            bitmap.compress(Bitmap.CompressFormat.JPEG, 90, out)
        }
        bitmap.recycle()

        val executor = DirectExecutorService()
        val handler = ImageNormalizerChannelHandler(
            cacheDirProvider = { cacheDir },
            workerExecutor = executor,
            mainHandler = Handler(Looper.getMainLooper()),
        )

        val successResult = RecordingResult()
        handler.onMethodCall(
            MethodCall(
                ImageNormalizerChannelHandler.METHOD_NORMALIZE_TO_WEBP,
                mapOf(
                    "path" to sourceFile.absolutePath,
                    "maxDimension" to 1536,
                    "quality" to 80,
                ),
            ),
            successResult,
        )
        Shadows.shadowOf(Looper.getMainLooper()).idle()

        val outputBytes = successResult.successValue as? ByteArray
        assertNotNull(outputBytes)
        assertTrue(outputBytes!!.size >= 12)
        assertEquals("RIFF", String(outputBytes, 0, 4, Charsets.US_ASCII))
        assertEquals("WEBP", String(outputBytes, 8, 4, Charsets.US_ASCII))
        assertNull(successResult.errorCode)

        val errorResult = RecordingResult()
        handler.onMethodCall(
            MethodCall(
                ImageNormalizerChannelHandler.METHOD_NORMALIZE_TO_WEBP,
                mapOf(
                    "path" to File(cacheDir, "missing.jpg").absolutePath,
                    "maxDimension" to 1536,
                    "quality" to 80,
                ),
            ),
            errorResult,
        )
        Shadows.shadowOf(Looper.getMainLooper()).idle()

        assertEquals(
            ImageNormalizerChannelHandler.ERROR_IMAGE_NORMALIZATION_FAILED,
            errorResult.errorCode,
        )
        assertNull(errorResult.successValue)
    }

    @Test
    fun rejectsCallsAndPreventsReattachAfterDestroy() {
        val executor = DirectExecutorService()
        val handler = ImageNormalizerChannelHandler(
            cacheDirProvider = { tempFolder.root },
            workerExecutor = executor,
            mainHandler = Handler(Looper.getMainLooper()),
        )
        val messenger = RecordingBinaryMessenger()
        handler.attach(messenger)

        handler.destroy()
        handler.destroy()

        assertTrue(handler.isDestroyed)
        assertTrue(executor.isShutdown)
        assertNull(messenger.handlers[ImageNormalizerChannelHandler.CHANNEL_NAME])

        handler.attach(messenger)
        assertNull(messenger.handlers[ImageNormalizerChannelHandler.CHANNEL_NAME])

        val result = RecordingResult()
        handler.onMethodCall(
            MethodCall(
                ImageNormalizerChannelHandler.METHOD_NORMALIZE_TO_WEBP,
                mapOf(
                    "path" to "/tmp/image.jpg",
                    "maxDimension" to 1536,
                    "quality" to 80,
                ),
            ),
            result,
        )
        Shadows.shadowOf(Looper.getMainLooper()).idle()

        assertEquals(
            ImageNormalizerChannelHandler.ERROR_ACTIVITY_DESTROYED,
            result.errorCode,
        )
        assertNull(result.successValue)
        assertEquals(0, executor.submittedCount.get())
    }

    @Test
    fun guardsRejectedExecutionExceptionWhenExecutorIsAlreadyShutDown() {
        val executor = DirectExecutorService()
        executor.shutdownNow()
        val handler = ImageNormalizerChannelHandler(
            cacheDirProvider = { tempFolder.root },
            workerExecutor = executor,
            mainHandler = Handler(Looper.getMainLooper()),
        )
        val result = RecordingResult()

        handler.onMethodCall(
            MethodCall(
                ImageNormalizerChannelHandler.METHOD_NORMALIZE_TO_WEBP,
                mapOf(
                    "path" to "/tmp/image.jpg",
                    "maxDimension" to 1536,
                    "quality" to 80,
                ),
            ),
            result,
        )

        assertFalse(handler.isDestroyed)
        assertEquals(
            ImageNormalizerChannelHandler.ERROR_IMAGE_NORMALIZATION_FAILED,
            result.errorCode,
        )
        assertNull(result.successValue)
    }

    @Test
    fun suppressesSuccessCallbackWhenDestroyedWhileWorkerIsInFlight() {
        val workerStarted = CountDownLatch(1)
        val allowWorkerFinish = CountDownLatch(1)
        val workerExecutor = Executors.newSingleThreadExecutor()
        val handler = ImageNormalizerChannelHandler(
            cacheDirProvider = { tempFolder.root },
            workerExecutor = workerExecutor,
            mainHandler = Handler(Looper.getMainLooper()),
            normalizer = { _, _, _, _ ->
                workerStarted.countDown()
                try {
                    allowWorkerFinish.await(2, TimeUnit.SECONDS)
                } catch (_: InterruptedException) {
                    // Simulate worker completing normally right after shutdownNow().
                }
                byteArrayOf(1, 2, 3, 4)
            },
        )
        val result = RecordingResult()

        handler.onMethodCall(
            MethodCall(
                ImageNormalizerChannelHandler.METHOD_NORMALIZE_TO_WEBP,
                mapOf(
                    "path" to "/tmp/image.jpg",
                    "maxDimension" to 1536,
                    "quality" to 80,
                ),
            ),
            result,
        )

        assertTrue(workerStarted.await(2, TimeUnit.SECONDS))
        handler.destroy()
        allowWorkerFinish.countDown()
        assertTrue(workerExecutor.awaitTermination(2, TimeUnit.SECONDS))
        Shadows.shadowOf(Looper.getMainLooper()).idle()

        assertNull(result.successValue)
        assertNull(result.errorCode)
        assertEquals(0, result.notImplementedCount)
    }

    @Test
    fun suppressesErrorCallbackWhenDestroyedWhileWorkerFails() {
        val workerStarted = CountDownLatch(1)
        val workerExecutor = Executors.newSingleThreadExecutor()
        val handler = ImageNormalizerChannelHandler(
            cacheDirProvider = { tempFolder.root },
            workerExecutor = workerExecutor,
            mainHandler = Handler(Looper.getMainLooper()),
            normalizer = { _, _, _, _ ->
                workerStarted.countDown()
                Thread.sleep(2_000)
                byteArrayOf(1, 2, 3, 4)
            },
        )
        val result = RecordingResult()

        handler.onMethodCall(
            MethodCall(
                ImageNormalizerChannelHandler.METHOD_NORMALIZE_TO_WEBP,
                mapOf(
                    "path" to "/tmp/image.jpg",
                    "maxDimension" to 1536,
                    "quality" to 80,
                ),
            ),
            result,
        )

        assertTrue(workerStarted.await(2, TimeUnit.SECONDS))
        handler.destroy()
        assertTrue(workerExecutor.awaitTermination(2, TimeUnit.SECONDS))
        Shadows.shadowOf(Looper.getMainLooper()).idle()

        assertNull(result.successValue)
        assertNull(result.errorCode)
        assertEquals(0, result.notImplementedCount)
    }

    @Test
    fun suppressesQueuedMainThreadResultWhenDestroyedBeforeLooperDrains() {
        val executor = DirectExecutorService()
        val handler = ImageNormalizerChannelHandler(
            cacheDirProvider = { tempFolder.root },
            workerExecutor = executor,
            mainHandler = Handler(Looper.getMainLooper()),
            normalizer = { _, _, _, _ -> byteArrayOf(5, 6, 7, 8) },
        )
        val result = RecordingResult()

        handler.onMethodCall(
            MethodCall(
                ImageNormalizerChannelHandler.METHOD_NORMALIZE_TO_WEBP,
                mapOf(
                    "path" to "/tmp/image.jpg",
                    "maxDimension" to 1536,
                    "quality" to 80,
                ),
            ),
            result,
        )

        // Destroy before the posted main-thread callback executes.
        handler.destroy()
        Shadows.shadowOf(Looper.getMainLooper()).idle()

        assertNull(result.successValue)
        assertNull(result.errorCode)
        assertEquals(0, result.notImplementedCount)
    }

    private class RecordingResult : MethodChannel.Result {
        var successValue: Any? = null
        var errorCode: String? = null
        var errorMessage: String? = null
        var errorDetails: Any? = null
        var notImplementedCount: Int = 0

        override fun success(result: Any?) {
            successValue = result
        }

        override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) {
            this.errorCode = errorCode
            this.errorMessage = errorMessage
            this.errorDetails = errorDetails
        }

        override fun notImplemented() {
            notImplementedCount += 1
        }
    }

    private class RecordingBinaryMessenger : BinaryMessenger {
        val handlers = mutableMapOf<String, BinaryMessenger.BinaryMessageHandler?>()
        val registrations = mutableListOf<Pair<String, Boolean>>()

        override fun send(channel: String, message: ByteBuffer?) = Unit

        override fun send(
            channel: String,
            message: ByteBuffer?,
            callback: BinaryMessenger.BinaryReply?,
        ) = Unit

        override fun setMessageHandler(
            channel: String,
            handler: BinaryMessenger.BinaryMessageHandler?,
        ) {
            handlers[channel] = handler
            registrations.add(channel to (handler != null))
        }
    }

    private class DirectExecutorService : AbstractExecutorService() {
        private var shutdown = false
        val submittedCount = AtomicInteger(0)

        override fun shutdown() {
            shutdown = true
        }

        override fun shutdownNow(): List<Runnable> {
            shutdown = true
            return emptyList()
        }

        override fun isShutdown(): Boolean = shutdown

        override fun isTerminated(): Boolean = shutdown

        override fun awaitTermination(timeout: Long, unit: TimeUnit): Boolean = shutdown

        override fun execute(command: Runnable) {
            if (shutdown) {
                throw java.util.concurrent.RejectedExecutionException("Executor is shut down")
            }
            submittedCount.incrementAndGet()
            command.run()
        }
    }
}
