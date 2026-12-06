package com.example.my_alt_generator

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ColorSpace
import android.graphics.Matrix
import android.os.Build
import androidx.exifinterface.media.ExifInterface
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.IOException
import kotlin.math.roundToInt

/**
 * Normalizes source images into metadata-free Lossy WebP bytes on Android.
 *
 * Applies EXIF orientation to pixels, downscales images whose longer side
 * exceeds [maxDimension] using bilinear filtering, strips all container
 * metadata, and deletes the picked temporary file when it resides inside the
 * app cache directory.
 */
object ImageNormalizer {
    /**
     * Converts [sourcePath] into a metadata-free Lossy WebP byte array.
     *
     * Always attempts best-effort cleanup of [sourcePath] when it is located
     * inside [cacheDir], even if normalization fails.
     */
    fun normalizeToWebp(
        sourcePath: String,
        cacheDir: File,
        maxDimension: Int,
        quality: Int,
    ): ByteArray {
        require(sourcePath.isNotBlank()) { "sourcePath must not be blank" }
        require(maxDimension > 0) { "maxDimension must be positive" }
        require(quality in 0..100) { "quality must be in 0..100" }

        val sourceFile = File(sourcePath)
        try {
            if (!sourceFile.isFile) {
                throw IOException("Source image file does not exist: $sourcePath")
            }

            val sourceLength = sourceFile.length()
            if (sourceLength <= 0L) {
                throw IOException("Source image file is empty: $sourcePath")
            }

            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(sourcePath, bounds)
            if (bounds.outWidth <= 0 || bounds.outHeight <= 0) {
                throw IOException("Failed to decode image bounds")
            }

            val orientation = readExifOrientation(sourcePath)
            val decodeOptions = BitmapFactory.Options().apply {
                inSampleSize = calculateInSampleSize(
                    bounds.outWidth,
                    bounds.outHeight,
                    maxDimension,
                )
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    inPreferredColorSpace = ColorSpace.get(ColorSpace.Named.SRGB)
                }
            }
            val decoded = BitmapFactory.decodeFile(sourcePath, decodeOptions)
                ?: throw IOException("Failed to decode image bitmap")

            var oriented: Bitmap? = null
            var scaled: Bitmap? = null
            try {
                oriented = applyOrientationIfNeeded(decoded, orientation)
                if (oriented !== decoded && !decoded.isRecycled) {
                    decoded.recycle()
                }
                val (targetW, targetH) = calculateTargetSize(
                    oriented.width,
                    oriented.height,
                    maxDimension,
                )
                scaled = if (targetW != oriented.width || targetH != oriented.height) {
                    Bitmap.createScaledBitmap(oriented, targetW, targetH, true)
                } else {
                    oriented
                }
                if (scaled !== oriented && scaled !== decoded && !oriented.isRecycled) {
                    oriented.recycle()
                }

                val encodedBytes = encodeLossyWebp(scaled, quality)
                val originalLongSide = maxOf(bounds.outWidth, bounds.outHeight)
                val isNormalOrientation =
                    orientation == ExifInterface.ORIENTATION_NORMAL ||
                        orientation == ExifInterface.ORIENTATION_UNDEFINED
                if (isNormalOrientation &&
                    originalLongSide <= maxDimension &&
                    isPassthroughCandidate(sourceFile, sourceLength, encodedBytes.size)
                ) {
                    val sourceBytes = sourceFile.readBytes()
                    if (encodedBytes.size > sourceBytes.size && isPureStaticWebp(sourceBytes)) {
                        return sourceBytes
                    }
                }
                return encodedBytes
            } finally {
                if (scaled != null &&
                    scaled !== oriented &&
                    scaled !== decoded &&
                    !scaled.isRecycled
                ) {
                    scaled.recycle()
                }
                if (oriented != null && oriented !== decoded && !oriented.isRecycled) {
                    oriented.recycle()
                }
                if (!decoded.isRecycled) {
                    decoded.recycle()
                }
            }
        } finally {
            cleanupSourceFileIfInCache(sourceFile, cacheDir)
        }
    }

    private fun readExifOrientation(sourcePath: String): Int {
        return runCatching {
            ExifInterface(sourcePath).getAttributeInt(
                ExifInterface.TAG_ORIENTATION,
                ExifInterface.ORIENTATION_NORMAL,
            )
        }.getOrDefault(ExifInterface.ORIENTATION_NORMAL)
    }

    private fun calculateInSampleSize(
        width: Int,
        height: Int,
        maxDimension: Int,
    ): Int {
        var sampleSize = 1
        val longSide = maxOf(width, height)
        while ((longSide / 2) / sampleSize >= maxDimension) {
            sampleSize *= 2
        }
        return sampleSize
    }

    private fun applyOrientationIfNeeded(bitmap: Bitmap, orientation: Int): Bitmap {
        val matrix = Matrix()
        when (orientation) {
            ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> matrix.postScale(-1f, 1f)
            ExifInterface.ORIENTATION_ROTATE_180 -> matrix.postRotate(180f)
            ExifInterface.ORIENTATION_FLIP_VERTICAL -> matrix.postScale(1f, -1f)
            ExifInterface.ORIENTATION_TRANSPOSE -> {
                matrix.postRotate(90f)
                matrix.postScale(-1f, 1f)
            }
            ExifInterface.ORIENTATION_ROTATE_90 -> matrix.postRotate(90f)
            ExifInterface.ORIENTATION_TRANSVERSE -> {
                matrix.postRotate(270f)
                matrix.postScale(-1f, 1f)
            }
            ExifInterface.ORIENTATION_ROTATE_270 -> matrix.postRotate(270f)
            else -> return bitmap
        }
        return Bitmap.createBitmap(
            bitmap,
            0,
            0,
            bitmap.width,
            bitmap.height,
            matrix,
            true,
        )
    }

    private fun calculateTargetSize(
        width: Int,
        height: Int,
        maxDimension: Int,
    ): Pair<Int, Int> {
        val longSide = maxOf(width, height)
        if (longSide <= maxDimension) {
            return width to height
        }
        return if (width >= height) {
            val targetH = (height * maxDimension.toDouble() / width)
                .roundToInt()
                .coerceAtLeast(1)
            maxDimension to targetH
        } else {
            val targetW = (width * maxDimension.toDouble() / height)
                .roundToInt()
                .coerceAtLeast(1)
            targetW to maxDimension
        }
    }

    private fun encodeLossyWebp(bitmap: Bitmap, quality: Int): ByteArray {
        val out = ByteArrayOutputStream()
        val format = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Bitmap.CompressFormat.WEBP_LOSSY
        } else {
            @Suppress("DEPRECATION")
            Bitmap.CompressFormat.WEBP
        }
        if (!bitmap.compress(format, quality, out)) {
            throw IOException("Failed to encode bitmap as Lossy WebP")
        }
        val bytes = out.toByteArray()
        if (bytes.isEmpty()) {
            throw IOException("Encoded WebP byte array is empty")
        }
        return bytes
    }

    private fun isPassthroughCandidate(
        sourceFile: File,
        sourceLength: Long,
        encodedSize: Int,
    ): Boolean {
        if (sourceLength < 12L || sourceLength >= encodedSize.toLong()) {
            return false
        }
        return hasRiffWebpHeader(sourceFile)
    }

    private fun hasRiffWebpHeader(sourceFile: File): Boolean {
        val header = ByteArray(12)
        val bytesRead = FileInputStream(sourceFile).use { input ->
            var total = 0
            while (total < header.size) {
                val read = input.read(header, total, header.size - total)
                if (read == -1) break
                total += read
            }
            total
        }
        if (bytesRead < header.size) return false
        return matchesAscii(header, 0, "RIFF") && matchesAscii(header, 8, "WEBP")
    }

    /**
     * Returns true only when [bytes] is a valid RIFF WebP container whose
     * declared RIFF size matches [bytes.size], contains at least one image
     * bitstream chunk (`VP8 ` or `VP8L`), and uses only whitelisted static
     * chunks (`VP8 `, `VP8L`, `ALPH`, `VP8X`) with no `VP8X` flags other than
     * Alpha (`0x10`).
     */
    private fun isPureStaticWebp(bytes: ByteArray): Boolean {
        if (bytes.size < 12) return false
        if (!matchesAscii(bytes, 0, "RIFF") || !matchesAscii(bytes, 8, "WEBP")) {
            return false
        }
        val riffSize = readUint32Le(bytes, 4)
        if (riffSize < 4L || riffSize + 8L != bytes.size.toLong()) {
            return false
        }

        var offset = 12
        var hasImageChunk = false
        while (offset <= bytes.size - 8) {
            val fourCc = String(bytes, offset, 4, Charsets.US_ASCII)
            val chunkSize = readUint32Le(bytes, offset + 4)
            val paddedSize = chunkSize + (chunkSize and 1L)
            val payloadStart = offset + 8
            if (payloadStart.toLong() + paddedSize > bytes.size.toLong()) {
                return false
            }

            when (fourCc) {
                "VP8 ", "VP8L" -> hasImageChunk = true
                "ALPH" -> Unit
                "VP8X" -> {
                    if (offset != 12 || chunkSize != 10L) return false
                    val flags = bytes[payloadStart].toInt() and 0xFF
                    // Only Alpha (0x10) is permitted; reject Animation (0x02),
                    // XMP (0x04), EXIF (0x08), ICCP (0x20), and reserved bits.
                    if ((flags and 0xEF) != 0) return false
                }
                else -> return false
            }

            offset = (payloadStart.toLong() + paddedSize).toInt()
        }

        return hasImageChunk && offset == bytes.size
    }

    private fun matchesAscii(bytes: ByteArray, offset: Int, ascii: String): Boolean {
        if (offset + ascii.length > bytes.size) return false
        for (i in ascii.indices) {
            if (bytes[offset + i].toInt() != ascii[i].code) return false
        }
        return true
    }

    private fun readUint32Le(bytes: ByteArray, offset: Int): Long {
        return (bytes[offset].toLong() and 0xFFL) or
            ((bytes[offset + 1].toLong() and 0xFFL) shl 8) or
            ((bytes[offset + 2].toLong() and 0xFFL) shl 16) or
            ((bytes[offset + 3].toLong() and 0xFFL) shl 24)
    }

    private fun cleanupSourceFileIfInCache(sourceFile: File, cacheDir: File) {
        runCatching {
            val canonicalCache = cacheDir.canonicalFile
            val canonicalSource = sourceFile.canonicalFile
            val cachePath = canonicalCache.toPath()
            val sourcePath = canonicalSource.toPath()
            if (sourcePath.startsWith(cachePath) && sourcePath != cachePath) {
                canonicalSource.delete()
                val parent = canonicalSource.parentFile
                if (parent != null) {
                    val parentPath = parent.toPath()
                    if (parentPath.startsWith(cachePath) && parentPath != cachePath) {
                        // Succeeds only when the temporary subdirectory is now empty.
                        parent.delete()
                    }
                }
            }
        }
    }
}
