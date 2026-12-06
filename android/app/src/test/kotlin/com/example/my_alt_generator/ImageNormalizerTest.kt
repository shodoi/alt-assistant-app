package com.example.my_alt_generator

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorSpace
import android.graphics.Paint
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
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.roundToInt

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

    @Test
    fun reencodesAndStripsSmallWebpWithUnknownRiffChunks() {
        val cacheDir = tempFolder.newFolder("cache")
        val baseChunks = buildGradientWebpChunks(width = 128, height = 128, quality = 10)
        val unknownChunks = listOf(
            "JUNK" to "junk".toByteArray(Charsets.US_ASCII),
            "INFO" to "CameraInfo".toByteArray(Charsets.US_ASCII),
            "LIST" to "INFOINAM\u0004\u0000\u0000\u0000test".toByteArray(Charsets.US_ASCII),
        )

        for ((index, extraChunk) in unknownChunks.withIndex()) {
            val webpBytes = buildWebpContainer(
                listOf("VP8X" to buildVp8xPayload(128, 128, flags = 0x00)) +
                    baseChunks +
                    listOf(extraChunk),
            )
            val file = File(cacheDir, "unknown_chunk_$index.webp")
            file.writeBytes(webpBytes)

            val normalized = ImageNormalizer.normalizeToWebp(
                sourcePath = file.absolutePath,
                cacheDir = cacheDir,
                maxDimension = 1536,
                quality = 100,
            )

            assertTrue(isValidWebpContainer(normalized))
            assertTrue(
                "Unexpected or metadata chunk remained for ${extraChunk.first}",
                hasOnlyWhitelistedStaticWebpChunks(normalized),
            )
            assertFalse(
                "WebP with unknown chunk ${extraChunk.first} must not pass through",
                webpBytes.contentEquals(normalized),
            )
            val decoded = BitmapFactory.decodeByteArray(normalized, 0, normalized.size)
            assertNotNull(decoded)
            assertEquals(128, decoded.width)
            assertEquals(128, decoded.height)
        }
    }

    @Test
    fun reencodesAndStripsSmallWebpWithVp8xMetadataOrReservedFlagsOnly() {
        val cacheDir = tempFolder.newFolder("cache")
        val baseChunks = buildGradientWebpChunks(width = 128, height = 128, quality = 10)
        val disallowedFlags = listOf(
            0x04, // XMP flag only
            0x20, // ICCP flag only
            0x08, // EXIF flag only
            0x01, // Reserved bit 0
            0x40, // Reserved bit 6
        )

        for (flag in disallowedFlags) {
            val webpBytes = buildWebpContainer(
                listOf("VP8X" to buildVp8xPayload(128, 128, flags = flag)) + baseChunks,
            )
            val file = File(cacheDir, "vp8x_flag_$flag.webp")
            file.writeBytes(webpBytes)

            val normalized = ImageNormalizer.normalizeToWebp(
                sourcePath = file.absolutePath,
                cacheDir = cacheDir,
                maxDimension = 1536,
                quality = 100,
            )

            assertTrue(isValidWebpContainer(normalized))
            assertTrue(
                "Disallowed VP8X flag 0x${flag.toString(16)} remained after normalization",
                hasOnlyWhitelistedStaticWebpChunks(normalized),
            )
            assertFalse(
                "WebP with VP8X flag 0x${flag.toString(16)} must not pass through",
                webpBytes.contentEquals(normalized),
            )
            val decoded = BitmapFactory.decodeByteArray(normalized, 0, normalized.size)
            assertNotNull(decoded)
            assertEquals(128, decoded.width)
            assertEquals(128, decoded.height)
        }
    }

    @Test
    fun rejectsVp8xWithoutImageChunkAndInvalidRiffSizeFromPassthrough() {
        val cacheDir = tempFolder.newFolder("cache")

        // 1. VP8X header without any VP8 / VP8L image bitstream chunk must be rejected.
        val vp8xOnlyBytes = buildWebpContainer(
            listOf("VP8X" to buildVp8xPayload(32, 32, flags = 0x00)),
        )
        val vp8xOnlyFile = File(cacheDir, "vp8x_only.webp")
        vp8xOnlyFile.writeBytes(vp8xOnlyBytes)

        var vp8xOnlyThrew = false
        try {
            ImageNormalizer.normalizeToWebp(
                sourcePath = vp8xOnlyFile.absolutePath,
                cacheDir = cacheDir,
                maxDimension = 1536,
                quality = 80,
            )
        } catch (_: IOException) {
            vp8xOnlyThrew = true
        }
        assertTrue("VP8X-only WebP without image bitstream must be rejected", vp8xOnlyThrew)

        // 2. Declared RIFF size smaller than actual file size (trailing bytes) must not pass through.
        val baseChunks = buildGradientWebpChunks(width = 128, height = 128, quality = 10)
        val validSmallWebp = buildWebpContainer(baseChunks)
        val trailingGarbageWebp = validSmallWebp + byteArrayOf(0xDE.toByte(), 0xAD.toByte(), 0xBE.toByte(), 0xEF.toByte())
        val trailingFile = File(cacheDir, "trailing_garbage.webp")
        trailingFile.writeBytes(trailingGarbageWebp)

        val normalizedTrailing = ImageNormalizer.normalizeToWebp(
            sourcePath = trailingFile.absolutePath,
            cacheDir = cacheDir,
            maxDimension = 1536,
            quality = 100,
        )
        assertTrue(isValidWebpContainer(normalizedTrailing))
        assertTrue(hasOnlyWhitelistedStaticWebpChunks(normalizedTrailing))
        assertFalse(
            "WebP with inconsistent RIFF size (trailing bytes) must not pass through",
            trailingGarbageWebp.contentEquals(normalizedTrailing),
        )

        // 3. Declared RIFF size larger than actual file size must never pass through.
        val oversizedRiffWebp = buildWebpContainer(baseChunks, riffSizeOverride = validSmallWebp.size + 100)
        val oversizedRiffFile = File(cacheDir, "oversized_riff.webp")
        oversizedRiffFile.writeBytes(oversizedRiffWebp)

        try {
            val normalizedOversized = ImageNormalizer.normalizeToWebp(
                sourcePath = oversizedRiffFile.absolutePath,
                cacheDir = cacheDir,
                maxDimension = 1536,
                quality = 100,
            )
            assertTrue(hasOnlyWhitelistedStaticWebpChunks(normalizedOversized))
            assertFalse(oversizedRiffWebp.contentEquals(normalizedOversized))
        } catch (_: IOException) {
            // Also acceptable: decoder rejects truncated RIFF container.
        }
    }

    @Test
    fun handlesExtremeAspectRatioWithoutCrashingOrZeroDimension() {
        val cacheDir = tempFolder.newFolder("cache")

        val wideFile = File(cacheDir, "extreme_wide.png")
        writeSolidBitmap(4000, 2, Color.RED, Bitmap.CompressFormat.PNG, wideFile)
        val wideOut = ImageNormalizer.normalizeToWebp(
            sourcePath = wideFile.absolutePath,
            cacheDir = cacheDir,
            maxDimension = 1536,
            quality = 80,
        )
        assertTrue(isValidWebpContainer(wideOut))
        val decodedWide = BitmapFactory.decodeByteArray(wideOut, 0, wideOut.size)
        assertNotNull(decodedWide)
        assertEquals(1536, decodedWide.width)
        assertTrue(decodedWide.height >= 1)
        assertEquals(1, decodedWide.height)

        val tallFile = File(cacheDir, "extreme_tall.png")
        writeSolidBitmap(2, 4000, Color.BLUE, Bitmap.CompressFormat.PNG, tallFile)
        val tallOut = ImageNormalizer.normalizeToWebp(
            sourcePath = tallFile.absolutePath,
            cacheDir = cacheDir,
            maxDimension = 1536,
            quality = 80,
        )
        assertTrue(isValidWebpContainer(tallOut))
        val decodedTall = BitmapFactory.decodeByteArray(tallOut, 0, tallOut.size)
        assertNotNull(decodedTall)
        assertTrue(decodedTall.width >= 1)
        assertEquals(1, decodedTall.width)
        assertEquals(1536, decodedTall.height)
    }

    @Test
    fun handlesUndefinedExifOrientationSameAsNormal() {
        val cacheDir = tempFolder.newFolder("cache")
        val file = File(cacheDir, "undefined_orientation.jpg")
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
        exif.setAttribute(
            ExifInterface.TAG_ORIENTATION,
            ExifInterface.ORIENTATION_UNDEFINED.toString(),
        )
        exif.setAttribute(ExifInterface.TAG_MAKE, "TestCamera")
        exif.saveAttributes()

        val webpBytes = ImageNormalizer.normalizeToWebp(
            sourcePath = file.absolutePath,
            cacheDir = cacheDir,
            maxDimension = 1536,
            quality = 80,
        )

        assertTrue(hasOnlyWhitelistedStaticWebpChunks(webpBytes))
        val decoded = BitmapFactory.decodeByteArray(webpBytes, 0, webpBytes.size)
        assertNotNull(decoded)
        assertEquals(40, decoded.width)
        assertEquals(20, decoded.height)
        val topLeftPixel = decoded.getPixel(5, 5)
        assertTrue(Color.red(topLeftPixel) > 180 && Color.blue(topLeftPixel) < 80)
    }

    @Test
    fun normalizesWideGamutDisplayP3ImageToSrgbWithoutIccpChunk() {
        val cacheDir = tempFolder.newFolder("cache")
        val displayP3 = ColorSpace.get(ColorSpace.Named.DISPLAY_P3)
        val srgb = ColorSpace.get(ColorSpace.Named.SRGB)

        val src = Bitmap.createBitmap(64, 64, Bitmap.Config.ARGB_8888, false, displayP3)
        val p3Color = Color.pack(0.35f, 0.75f, 0.20f, 1.0f, displayP3)
        src.eraseColor(p3Color)
        val p3File = File(cacheDir, "display_p3.png")
        p3File.outputStream().use { out ->
            src.compress(Bitmap.CompressFormat.PNG, 100, out)
        }
        src.recycle()

        val probe = BitmapFactory.decodeFile(p3File.absolutePath)
        assertNotNull(probe)
        assertEquals(displayP3, probe.colorSpace)
        probe.recycle()

        val webpBytes = ImageNormalizer.normalizeToWebp(
            sourcePath = p3File.absolutePath,
            cacheDir = cacheDir,
            maxDimension = 1536,
            quality = 100,
        )

        assertTrue(isValidWebpContainer(webpBytes))
        assertTrue(hasOnlyWhitelistedStaticWebpChunks(webpBytes))

        val decoded = BitmapFactory.decodeByteArray(webpBytes, 0, webpBytes.size)
        assertNotNull(decoded)
        assertEquals(srgb, decoded.colorSpace)

        val expectedSrgb = ColorSpace.connect(displayP3, srgb).transform(0.35f, 0.75f, 0.20f)
        val expectedR = (expectedSrgb[0].coerceIn(0f, 1f) * 255f).roundToInt()
        val expectedG = (expectedSrgb[1].coerceIn(0f, 1f) * 255f).roundToInt()
        val expectedB = (expectedSrgb[2].coerceIn(0f, 1f) * 255f).roundToInt()

        val pixel = decoded.getPixel(32, 32)
        assertTrue(
            "Expected sRGB-converted R near $expectedR (< 55) but got ${Color.red(pixel)}",
            abs(Color.red(pixel) - expectedR) <= 25 && Color.red(pixel) < 55,
        )
        assertTrue(
            "Expected sRGB-converted G near $expectedG but got ${Color.green(pixel)}",
            abs(Color.green(pixel) - expectedG) <= 25,
        )
        assertTrue(
            "Expected sRGB-converted B near $expectedB but got ${Color.blue(pixel)}",
            abs(Color.blue(pixel) - expectedB) <= 25,
        )
        decoded.recycle()
    }

    @Test
    fun doesNotPassthroughSmallNonWebpWhenSmallerThanEncodedWebp() {
        val cacheDir = tempFolder.newFolder("cache")
        val minimalGif = byteArrayOf(
            0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0x01, 0x00, 0x01, 0x00, 0x80.toByte(), 0x00,
            0x00, 0x00, 0x00, 0x00, 0xFF.toByte(), 0xFF.toByte(), 0xFF.toByte(), 0x21,
            0xF9.toByte(), 0x04, 0x01, 0x00, 0x00, 0x00, 0x00, 0x2C, 0x00, 0x00, 0x00,
            0x00, 0x01, 0x00, 0x01, 0x00, 0x00, 0x02, 0x01, 0x44, 0x00, 0x3B,
        )
        val gifFile = File(cacheDir, "tiny.gif")
        gifFile.writeBytes(minimalGif)

        val out = ImageNormalizer.normalizeToWebp(
            sourcePath = gifFile.absolutePath,
            cacheDir = cacheDir,
            maxDimension = 1536,
            quality = 100,
        )

        assertTrue(isValidWebpContainer(out))
        assertTrue(hasOnlyWhitelistedStaticWebpChunks(out))
        assertFalse(minimalGif.contentEquals(out))
    }

    @Test
    fun normalizesSubsampledRotatedHighResImageAndSafelyRecyclesIntermediateBitmaps() {
        val cacheDir = tempFolder.newFolder("cache")
        val highResFile = File(cacheDir, "high_res_rotated.jpg")
        // 3200x1600 triggers inSampleSize = 2; ROTATE_90 creates distinct oriented & scaled bitmaps.
        val src = Bitmap.createBitmap(3200, 1600, Bitmap.Config.ARGB_8888)
        src.eraseColor(Color.BLUE)
        val redPaint = Paint().apply { color = Color.RED }
        Canvas(src).drawRect(0f, 0f, 1600f, 800f, redPaint)
        highResFile.outputStream().use { out ->
            src.compress(Bitmap.CompressFormat.JPEG, 95, out)
        }
        src.recycle()

        val exif = ExifInterface(highResFile.absolutePath)
        exif.setAttribute(
            ExifInterface.TAG_ORIENTATION,
            ExifInterface.ORIENTATION_ROTATE_90.toString(),
        )
        exif.saveAttributes()

        val webpBytes = ImageNormalizer.normalizeToWebp(
            sourcePath = highResFile.absolutePath,
            cacheDir = cacheDir,
            maxDimension = 1536,
            quality = 80,
        )

        assertTrue(isValidWebpContainer(webpBytes))
        assertTrue(hasOnlyWhitelistedStaticWebpChunks(webpBytes))
        val decoded = BitmapFactory.decodeByteArray(webpBytes, 0, webpBytes.size)
        assertNotNull(decoded)
        assertEquals(768, decoded.width)
        assertEquals(1536, decoded.height)
        val rotatedTopRight = decoded.getPixel(600, 200)
        assertTrue(Color.red(rotatedTopRight) > 180 && Color.blue(rotatedTopRight) < 80)
        decoded.recycle()
    }

    @Test
    fun throwsIoExceptionAndCleansUpEmptyOrTruncatedFilesInCacheDir() {
        val cacheDir = tempFolder.newFolder("cache")

        val emptyFile = File(cacheDir, "empty.jpg").apply { writeBytes(ByteArray(0)) }
        var emptyThrew = false
        try {
            ImageNormalizer.normalizeToWebp(
                sourcePath = emptyFile.absolutePath,
                cacheDir = cacheDir,
                maxDimension = 1536,
                quality = 80,
            )
        } catch (_: IOException) {
            emptyThrew = true
        }
        assertTrue(emptyThrew)
        assertFalse(emptyFile.exists())

        val truncatedHeaderFile = File(cacheDir, "truncated.webp").apply {
            writeBytes("RIFF\u0004\u0000\u0000\u0000WEB".toByteArray(Charsets.US_ASCII))
        }
        var truncatedThrew = false
        try {
            ImageNormalizer.normalizeToWebp(
                sourcePath = truncatedHeaderFile.absolutePath,
                cacheDir = cacheDir,
                maxDimension = 1536,
                quality = 80,
            )
        } catch (_: IOException) {
            truncatedThrew = true
        }
        assertTrue(truncatedThrew)
        assertFalse(truncatedHeaderFile.exists())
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

    private fun hasOnlyWhitelistedStaticWebpChunks(bytes: ByteArray): Boolean {
        if (!isValidWebpContainer(bytes)) return false
        val riffSize = ByteBuffer.wrap(bytes, 4, 4)
            .order(ByteOrder.LITTLE_ENDIAN)
            .int
            .toLong() and 0xFFFFFFFFL
        if (riffSize < 4L || riffSize + 8L != bytes.size.toLong()) return false

        var offset = 12
        var hasImageChunk = false
        while (offset <= bytes.size - 8) {
            val fourCc = String(bytes, offset, 4, Charsets.US_ASCII)
            val size = ByteBuffer.wrap(bytes, offset + 4, 4)
                .order(ByteOrder.LITTLE_ENDIAN)
                .int
                .toLong() and 0xFFFFFFFFL
            val padded = size + (size and 1L)
            val payloadStart = offset + 8
            if (payloadStart.toLong() + padded > bytes.size.toLong()) return false

            when (fourCc) {
                "VP8 ", "VP8L" -> hasImageChunk = true
                "ALPH" -> Unit
                "VP8X" -> {
                    if (offset != 12 || size != 10L) return false
                    val flags = bytes[payloadStart].toInt() and 0xFF
                    if ((flags and 0xEF) != 0) return false
                }
                else -> return false
            }
            offset = (payloadStart.toLong() + padded).toInt()
        }
        return hasImageChunk && offset == bytes.size
    }

    private fun buildGradientWebpChunks(
        width: Int,
        height: Int,
        quality: Int,
    ): List<Pair<String, ByteArray>> {
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        for (x in 0 until width) {
            for (y in 0 until height) {
                bitmap.setPixel(
                    x,
                    y,
                    Color.rgb((x * 2) and 0xFF, (y * 2) and 0xFF, ((x + y) * 2) and 0xFF),
                )
            }
        }
        val out = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.WEBP_LOSSY, quality, out)
        bitmap.recycle()
        return extractNonVp8xWebpChunks(out.toByteArray())
    }

    private fun extractNonVp8xWebpChunks(webpBytes: ByteArray): List<Pair<String, ByteArray>> {
        val chunks = mutableListOf<Pair<String, ByteArray>>()
        var offset = 12
        while (offset <= webpBytes.size - 8) {
            val fourCc = String(webpBytes, offset, 4, Charsets.US_ASCII)
            val size = ByteBuffer.wrap(webpBytes, offset + 4, 4)
                .order(ByteOrder.LITTLE_ENDIAN)
                .int
            val payload = webpBytes.copyOfRange(offset + 8, offset + 8 + size)
            if (fourCc != "VP8X") {
                chunks.add(fourCc to payload)
            }
            val padded = size + (size and 1)
            offset += 8 + padded
        }
        return chunks
    }

    private fun buildVp8xPayload(width: Int, height: Int, flags: Int): ByteArray {
        val w = width - 1
        val h = height - 1
        return byteArrayOf(
            flags.toByte(),
            0x00,
            0x00,
            0x00,
            (w and 0xFF).toByte(),
            ((w shr 8) and 0xFF).toByte(),
            ((w shr 16) and 0xFF).toByte(),
            (h and 0xFF).toByte(),
            ((h shr 8) and 0xFF).toByte(),
            ((h shr 16) and 0xFF).toByte(),
        )
    }

    private fun buildWebpContainer(
        chunks: List<Pair<String, ByteArray>>,
        riffSizeOverride: Int? = null,
    ): ByteArray {
        val body = ByteArrayOutputStream()
        for ((fourCc, payload) in chunks) {
            require(fourCc.length == 4)
            body.write(fourCc.toByteArray(Charsets.US_ASCII))
            body.write(
                ByteBuffer.allocate(4)
                    .order(ByteOrder.LITTLE_ENDIAN)
                    .putInt(payload.size)
                    .array(),
            )
            body.write(payload)
            if ((payload.size and 1) != 0) {
                body.write(0)
            }
        }
        val bodyBytes = body.toByteArray()
        val riffSize = riffSizeOverride ?: (4 + bodyBytes.size)
        val out = ByteArrayOutputStream()
        out.write("RIFF".toByteArray(Charsets.US_ASCII))
        out.write(
            ByteBuffer.allocate(4)
                .order(ByteOrder.LITTLE_ENDIAN)
                .putInt(riffSize)
                .array(),
        )
        out.write("WEBP".toByteArray(Charsets.US_ASCII))
        out.write(bodyBytes)
        return out.toByteArray()
    }

    private data class Quad(val w: Int, val h: Int, val x: Int, val y: Int)
}
