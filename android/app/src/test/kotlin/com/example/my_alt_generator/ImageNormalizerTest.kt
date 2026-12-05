package com.example.my_alt_generator

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import androidx.exifinterface.media.ExifInterface
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.io.ByteArrayInputStream
import java.io.File
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.ByteOrder

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34])
class ImageNormalizerTest {
    @get:Rule
    val tempFolder = TemporaryFolder()

    @Test
    fun downscalesOversizedLandscapeJpegTo1536WebpWithoutUpscalingSmallImages() {
        val cacheDir = tempFolder.newFolder("cache")
        val largeFile = File(cacheDir, "large.jpg")
        writeSolidBitmap(2400, 1200, Color.BLUE, Bitmap.CompressFormat.JPEG, largeFile)

        val normalizedLarge = ImageNormalizer.normalizeToWebp(
            sourcePath = largeFile.absolutePath,
            cacheDir = cacheDir,
            maxDimension = 1536,
            quality = 80,
        )

        assertTrue(isValidWebpContainer(normalizedLarge))
        val decodedLarge = BitmapFactory.decodeByteArray(normalizedLarge, 0, normalizedLarge.size)
        assertNotNull(decodedLarge)
        assertEquals(1536, decodedLarge.width)
        assertEquals(768, decodedLarge.height)

        val smallFile = File(cacheDir, "small.jpg")
        writeSolidBitmap(800, 600, Color.GREEN, Bitmap.CompressFormat.JPEG, smallFile)

        val normalizedSmall = ImageNormalizer.normalizeToWebp(
            sourcePath = smallFile.absolutePath,
            cacheDir = cacheDir,
            maxDimension = 1536,
            quality = 80,
        )

        assertTrue(isValidWebpContainer(normalizedSmall))
        val decodedSmall = BitmapFactory.decodeByteArray(normalizedSmall, 0, normalizedSmall.size)
        assertNotNull(decodedSmall)
        assertEquals(800, decodedSmall.width)
        assertEquals(600, decodedSmall.height)
    }

    @Test
    fun preservesAlphaChannelWhenConvertingTransparentPngToWebp() {
        val cacheDir = tempFolder.newFolder("cache")
        val pngFile = File(cacheDir, "transparent.png")
        val bitmap = Bitmap.createBitmap(40, 40, Bitmap.Config.ARGB_8888)
        bitmap.eraseColor(Color.TRANSPARENT)
        for (x in 20 until 40) {
            for (y in 20 until 40) {
                bitmap.setPixel(x, y, Color.RED)
            }
        }
        pngFile.outputStream().use { out ->
            bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)
        }
        bitmap.recycle()

        val webpBytes = ImageNormalizer.normalizeToWebp(
            sourcePath = pngFile.absolutePath,
            cacheDir = cacheDir,
            maxDimension = 1536,
            quality = 80,
        )

        assertTrue(isValidWebpContainer(webpBytes))
        val decoded = BitmapFactory.decodeByteArray(webpBytes, 0, webpBytes.size)
        assertNotNull(decoded)
        assertEquals(0, Color.alpha(decoded.getPixel(5, 5)))
        assertEquals(255, Color.alpha(decoded.getPixel(30, 30)))
    }

    @Test
    fun appliesExifOrientationToPixelsAndStripsAllMetadataFromOutput() {
        val cacheDir = tempFolder.newFolder("cache")
        val orientations = listOf(
            ExifInterface.ORIENTATION_ROTATE_90,
            ExifInterface.ORIENTATION_ROTATE_180,
            ExifInterface.ORIENTATION_ROTATE_270,
            ExifInterface.ORIENTATION_FLIP_HORIZONTAL,
            ExifInterface.ORIENTATION_FLIP_VERTICAL,
            ExifInterface.ORIENTATION_TRANSPOSE,
            ExifInterface.ORIENTATION_TRANSVERSE,
        )

        for (orientation in orientations) {
            val file = File(cacheDir, "oriented_$orientation.jpg")
            // Asymmetric 40x20 image: top-left quadrant (0..19, 0..9) is RED; rest is BLUE.
            val src = Bitmap.createBitmap(40, 20, Bitmap.Config.ARGB_8888)
            src.eraseColor(Color.BLUE)
            for (x in 0 until 20) {
                for (y in 0 until 10) {
                    src.setPixel(x, y, Color.RED)
                }
            }
            file.outputStream().use { out ->
                src.compress(Bitmap.CompressFormat.JPEG, 100, out)
            }
            src.recycle()

            val exif = ExifInterface(file.absolutePath)
            exif.setAttribute(ExifInterface.TAG_ORIENTATION, orientation.toString())
            exif.setAttribute(ExifInterface.TAG_MAKE, "TestCamera")
            exif.setAttribute(ExifInterface.TAG_DATETIME, "2026:12:05 19:00:00")
            exif.setLatLong(35.6812, 139.7671)
            exif.saveAttributes()

            val webpBytes = ImageNormalizer.normalizeToWebp(
                sourcePath = file.absolutePath,
                cacheDir = cacheDir,
                maxDimension = 1536,
                quality = 80,
            )

            assertFalse(
                "Metadata chunk remained for orientation=$orientation",
                hasMetadataOrAnimationChunks(webpBytes),
            )
            val outputExif = ExifInterface(ByteArrayInputStream(webpBytes))
            assertEquals(null, outputExif.getAttribute(ExifInterface.TAG_MAKE))
            assertEquals(null, outputExif.getAttribute(ExifInterface.TAG_DATETIME))
            assertEquals(null, outputExif.getAttribute(ExifInterface.TAG_GPS_LATITUDE))

            val decoded = BitmapFactory.decodeByteArray(webpBytes, 0, webpBytes.size)
            assertNotNull(decoded)
            val (expectedW, expectedH, probeX, probeY) = when (orientation) {
                ExifInterface.ORIENTATION_ROTATE_90 -> Quad(20, 40, 15, 5)
                ExifInterface.ORIENTATION_ROTATE_180 -> Quad(40, 20, 35, 15)
                ExifInterface.ORIENTATION_ROTATE_270 -> Quad(20, 40, 5, 35)
                ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> Quad(40, 20, 35, 5)
                ExifInterface.ORIENTATION_FLIP_VERTICAL -> Quad(40, 20, 5, 15)
                ExifInterface.ORIENTATION_TRANSPOSE -> Quad(20, 40, 5, 5)
                ExifInterface.ORIENTATION_TRANSVERSE -> Quad(20, 40, 15, 35)
                else -> Quad(40, 20, 5, 5)
            }
            assertEquals(expectedW, decoded.width)
            assertEquals(expectedH, decoded.height)
            val pixel = decoded.getPixel(probeX, probeY)
            assertTrue(
                "Expected red-dominant pixel at ($probeX,$probeY) for orientation=$orientation",
                Color.red(pixel) > 180 && Color.blue(pixel) < 80,
            )
        }
    }

    @Test
    fun keepsOriginalBytesForPureSmallStaticWebpWhenReencodeIsLargerButReencodesMetadataWebp() {
        val cacheDir = tempFolder.newFolder("cache")
        // Minimal valid 1x1 lossless WebP (38 bytes) — re-encoding as lossy produces a larger container.
        val minimalPureWebp = byteArrayOf(
            0x52, 0x49, 0x46, 0x46, 0x1E, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50,
            0x56, 0x50, 0x38, 0x4C, 0x11, 0x00, 0x00, 0x00, 0x2F, 0x00, 0x00, 0x00,
            0x00, 0x07, 0xD0.toByte(), 0xFF.toByte(), 0xFE.toByte(), 0xF7.toByte(),
            0xBF.toByte(), 0xFF.toByte(), 0x81.toByte(), 0x88.toByte(), 0xE8.toByte(),
            0x7F, 0x00, 0x00,
        )

        val pureFile = File(cacheDir, "pure.webp")
        pureFile.writeBytes(minimalPureWebp)

        val pureOut = ImageNormalizer.normalizeToWebp(
            sourcePath = pureFile.absolutePath,
            cacheDir = cacheDir,
            maxDimension = 1536,
            quality = 80,
        )
        assertArrayEquals(minimalPureWebp, pureOut)

        // Now attach an EXIF chunk via ExifInterface onto a small WebP and verify re-encoding strips it.
        val webpWithExifFile = File(cacheDir, "with_exif.webp")
        writeSolidBitmap(32, 32, Color.CYAN, Bitmap.CompressFormat.WEBP_LOSSY, webpWithExifFile)
        val exif = ExifInterface(webpWithExifFile.absolutePath)
        exif.setAttribute(ExifInterface.TAG_MAKE, "SecretDevice")
        exif.saveAttributes()

        val strippedOut = ImageNormalizer.normalizeToWebp(
            sourcePath = webpWithExifFile.absolutePath,
            cacheDir = cacheDir,
            maxDimension = 1536,
            quality = 80,
        )
        assertFalse(hasMetadataOrAnimationChunks(strippedOut))

        // Oversized pure static WebP (3072x2048) must STILL be downscaled to 1536px even if
        // the solid-color source WebP is smaller than re-encoded bytes.
        val oversizedWebpFile = File(cacheDir, "oversized.webp")
        writeSolidBitmap(3072, 2048, Color.DKGRAY, Bitmap.CompressFormat.WEBP_LOSSY, oversizedWebpFile)
        val downscaledOut = ImageNormalizer.normalizeToWebp(
            sourcePath = oversizedWebpFile.absolutePath,
            cacheDir = cacheDir,
            maxDimension = 1536,
            quality = 80,
        )
        val decodedOversized = BitmapFactory.decodeByteArray(downscaledOut, 0, downscaledOut.size)
        assertNotNull(decodedOversized)
        assertEquals(1536, decodedOversized.width)
        assertEquals(1024, decodedOversized.height)
    }

    @Test
    fun normalizesAnimatedWebpToStaticWebp() {
        val cacheDir = tempFolder.newFolder("cache")
        val animatedWebp = byteArrayOf(
            0x52, 0x49, 0x46, 0x46, 0x56, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50,
            0x56, 0x50, 0x38, 0x58, 0x0A, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00,
            0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x41, 0x4E, 0x49, 0x4D, 0x06, 0x00,
            0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x41, 0x4E, 0x4D, 0x46,
            0x2A, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
            0x00, 0x00, 0x00, 0x00, 0x64, 0x00, 0x00, 0x00, 0x56, 0x50, 0x38, 0x4C,
            0x11, 0x00, 0x00, 0x00, 0x2F, 0x00, 0x00, 0x00, 0x00, 0x07, 0xD0.toByte(),
            0xFF.toByte(), 0xFE.toByte(), 0xF7.toByte(), 0xBF.toByte(), 0xFF.toByte(),
            0x81.toByte(), 0x88.toByte(), 0xE8.toByte(), 0x7F, 0x00, 0x00,
        )
        val animFile = File(cacheDir, "anim.webp")
        animFile.writeBytes(animatedWebp)

        val staticOut = ImageNormalizer.normalizeToWebp(
            sourcePath = animFile.absolutePath,
            cacheDir = cacheDir,
            maxDimension = 1536,
            quality = 80,
        )
        assertTrue(isValidWebpContainer(staticOut))
        assertFalse(hasMetadataOrAnimationChunks(staticOut))
    }

    @Test
    fun normalizesGifToStaticWebp() {
        val cacheDir = tempFolder.newFolder("cache")
        val minimalGif = byteArrayOf(
            0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0x01, 0x00, 0x01, 0x00, 0x80.toByte(), 0x00,
            0x00, 0x00, 0x00, 0x00, 0xFF.toByte(), 0xFF.toByte(), 0xFF.toByte(), 0x21,
            0xF9.toByte(), 0x04, 0x01, 0x00, 0x00, 0x00, 0x00, 0x2C, 0x00, 0x00, 0x00,
            0x00, 0x01, 0x00, 0x01, 0x00, 0x00, 0x02, 0x01, 0x44, 0x00, 0x3B,
        )
        val gifFile = File(cacheDir, "anim.gif")
        gifFile.writeBytes(minimalGif)

        val webpBytes = ImageNormalizer.normalizeToWebp(
            sourcePath = gifFile.absolutePath,
            cacheDir = cacheDir,
            maxDimension = 1536,
            quality = 80,
        )
        assertTrue(isValidWebpContainer(webpBytes))
    }

    @Test
    fun cleansUpSourceFileInsideCacheDirOnSuccessAndFailureButNeverOutsideCacheDir() {
        val cacheDir = tempFolder.newFolder("cache")
        val pickerSubDir = File(cacheDir, "uuid-1234").apply { mkdirs() }
        val cachedValid = File(pickerSubDir, "picked.jpg")
        writeSolidBitmap(100, 100, Color.YELLOW, Bitmap.CompressFormat.JPEG, cachedValid)

        ImageNormalizer.normalizeToWebp(
            sourcePath = cachedValid.absolutePath,
            cacheDir = cacheDir,
            maxDimension = 1536,
            quality = 80,
        )
        assertFalse(cachedValid.exists())
        assertFalse(pickerSubDir.exists())
        assertTrue(cacheDir.exists())

        val cachedCorrupt = File(cacheDir, "corrupt.jpg")
        cachedCorrupt.writeBytes(byteArrayOf(1, 2, 3, 4))
        var threw = false
        try {
            ImageNormalizer.normalizeToWebp(
                sourcePath = cachedCorrupt.absolutePath,
                cacheDir = cacheDir,
                maxDimension = 1536,
                quality = 80,
            )
        } catch (_: IOException) {
            threw = true
        }
        assertTrue(threw)
        assertFalse(cachedCorrupt.exists())

        var missingThrew = false
        try {
            ImageNormalizer.normalizeToWebp(
                sourcePath = File(cacheDir, "does_not_exist.jpg").absolutePath,
                cacheDir = cacheDir,
                maxDimension = 1536,
                quality = 80,
            )
        } catch (_: IOException) {
            missingThrew = true
        }
        assertTrue(missingThrew)

        val outsideDir = tempFolder.newFolder("outside")
        val outsideFile = File(outsideDir, "user_photo.jpg")
        writeSolidBitmap(64, 64, Color.MAGENTA, Bitmap.CompressFormat.JPEG, outsideFile)
        ImageNormalizer.normalizeToWebp(
            sourcePath = outsideFile.absolutePath,
            cacheDir = cacheDir,
            maxDimension = 1536,
            quality = 80,
        )
        assertTrue(outsideFile.exists())
    }

    private fun writeSolidBitmap(
        width: Int,
        height: Int,
        color: Int,
        format: Bitmap.CompressFormat,
        dest: File,
    ) {
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        bitmap.eraseColor(color)
        dest.outputStream().use { out ->
            bitmap.compress(format, 95, out)
        }
        bitmap.recycle()
    }

    private fun isValidWebpContainer(bytes: ByteArray): Boolean {
        if (bytes.size < 12) return false
        val riff = String(bytes, 0, 4, Charsets.US_ASCII)
        val webp = String(bytes, 8, 4, Charsets.US_ASCII)
        return riff == "RIFF" && webp == "WEBP"
    }

    private fun hasMetadataOrAnimationChunks(bytes: ByteArray): Boolean {
        if (!isValidWebpContainer(bytes)) return true
        var offset = 12
        while (offset + 8 <= bytes.size) {
            val fourCc = String(bytes, offset, 4, Charsets.US_ASCII)
            val size = ByteBuffer.wrap(bytes, offset + 4, 4)
                .order(ByteOrder.LITTLE_ENDIAN)
                .int
                .toLong() and 0xFFFFFFFFL
            val padded = size + (size and 1L)
            if (fourCc in setOf("EXIF", "XMP ", "ICCP", "ANIM", "ANMF")) return true
            if (fourCc == "VP8X" && offset + 8 < bytes.size) {
                val flags = bytes[offset + 8].toInt() and 0xFF
                if ((flags and 0x2E) != 0) return true
            }
            offset = (offset + 8L + padded).toInt()
        }
        return false
    }

    private data class Quad(val w: Int, val h: Int, val x: Int, val y: Int)
}
