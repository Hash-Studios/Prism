package com.hash.prism

import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.net.HttpURLConnection
import java.net.MalformedURLException
import java.net.URL

/** A transfer failure that a second request cannot fix. */
internal class PermanentTransferException(message: String) : IOException(message)

/** The kept bytes cannot be completed, so the image must be downloaded again from the start. */
private class ResumeFailedException(message: String) : IOException(message)

internal object PrismImageTransfer {
    // ponytail: wallpaper transfers are capped at 100 MiB; raise this if supported image providers need more.
    const val MAX_IMAGE_BYTES = 100L * 1024 * 1024
    private const val MAX_REDIRECTS = 5
    private const val HTTPS = "https"
    private const val ACCEPT_ENCODING = "Accept-Encoding"
    private const val HTTP_RANGE_NOT_SATISFIABLE = 416
    private val redirectCodes = setOf(301, 302, 303, 307, 308)
    private val contentRangeRegex = Regex("^bytes\\s+(\\d+)-(\\d+)/(\\d+|\\*)$", RegexOption.IGNORE_CASE)

    fun validateFilename(name: String): String = validateLeaf(name, 200)

    fun validateStoredFilename(name: String): String = validateLeaf(name, 255)

    private fun validateLeaf(name: String, maxBytes: Int): String {
        require(name.isNotBlank() && name != "." && name != ".." && name.toByteArray(Charsets.UTF_8).size <= maxBytes) { "Invalid filename" }
        require(name.none { it == '/' || it == '\\' || it.isISOControl() }) { "Invalid filename" }
        return name
    }

    fun openConnection(link: String, headers: Map<String, String> = emptyMap()): HttpURLConnection {
        var url = URL(link)
        var requestHeaders = headers
        repeat(MAX_REDIRECTS + 1) { redirects ->
            if (Thread.currentThread().isInterrupted) throw PermanentTransferException("Transfer cancelled")
            require(url.protocol == "http" || url.protocol == HTTPS) { "Unsupported URL protocol" }
            require(url.host.isNotBlank() && url.userInfo == null) { "Invalid download URL" }
            val connection = url.openConnection() as HttpURLConnection
            var returned = false
            try {
                connection.connectTimeout = 10_000
                connection.readTimeout = 20_000
                connection.instanceFollowRedirects = false
                connection.setRequestProperty("User-Agent", "Prism Android")
                requestHeaders.forEach(connection::setRequestProperty)
                val code = connection.responseCode
                if (code !in redirectCodes) {
                    val hasRange = requestHeaders.keys.any { it.equals("Range", ignoreCase = true) }
                    if (hasRange && code == HTTP_RANGE_NOT_SATISFIABLE) throw ResumeFailedException("HTTP 416")
                    if (code in 400..499) throw PermanentTransferException("HTTP $code")
                    val accepted = code == HttpURLConnection.HTTP_OK || (hasRange && code == HttpURLConnection.HTTP_PARTIAL)
                    if (!accepted) throw IOException("HTTP $code")
                    returned = true
                    return connection
                }
                if (redirects == MAX_REDIRECTS) throw PermanentTransferException("Too many download redirects")
                val location = connection.getHeaderField("Location") ?: throw PermanentTransferException("Missing redirect location")
                val next = try {
                    URL(url, location)
                } catch (_: MalformedURLException) {
                    throw PermanentTransferException("Invalid redirect location")
                }
                if (url.protocol == HTTPS && next.protocol != HTTPS) throw PermanentTransferException("Insecure download redirect")
                if (url.host != next.host || url.port != next.port || url.protocol != next.protocol) {
                    requestHeaders = requestHeaders.filterKeys { it.equals(ACCEPT_ENCODING, ignoreCase = true) }
                }
                url = next
            } finally { if (!returned) connection.disconnect() }
        }
        throw PermanentTransferException("Too many download redirects")
    }

    /**
     * Tries once more after a dropped, stalled or server-failed transfer (#547), preserving the `.part` file across
     * retries and resuming with `Range: bytes=N-` + `If-Range` when partial bytes were already written.
     */
    fun download(link: String, file: File) {
        val partFile = File(file.parentFile, "${file.name}.part")
        partFile.delete()
        var validator: String? = null
        try {
            downloadOnce(link, partFile, allowRange = false, validator = null) { validator = it }
            commitPart(partFile, file)
        } catch (error: IOException) {
            if (error is PermanentTransferException || Thread.currentThread().isInterrupted) {
                partFile.delete()
                throw error
            }
            try {
                try {
                    downloadOnce(link, partFile, allowRange = true, validator = validator) { validator = it }
                } catch (_: ResumeFailedException) {
                    partFile.delete()
                    downloadOnce(link, partFile, allowRange = false, validator = null) {}
                }
                commitPart(partFile, file)
            } catch (retryError: IOException) {
                retryError.addSuppressed(error)
                throw retryError
            } finally {
                partFile.delete()
            }
        }
    }

    private fun commitPart(partFile: File, target: File) {
        if (target.exists()) target.delete()
        if (!partFile.renameTo(target)) {
            partFile.copyTo(target, overwrite = true)
            partFile.delete()
        }
    }

    private fun extractValidator(connection: HttpURLConnection): String? {
        val etag = connection.getHeaderField("ETag")?.trim()
        // `If-Range` takes only a strong ETag, which is always in quotes. With any other ETag it may not use the date
        // either (RFC 9110, 13.1.5), so there is no resume.
        if (!etag.isNullOrEmpty()) return etag.takeIf { it.startsWith('"') }
        val lastModified = connection.getHeaderField("Last-Modified")?.trim()
        return lastModified?.takeIf { it.isNotEmpty() }
    }

    /**
     * Whether a 206 is still the version that [kept] names, because a server can send a range without checking `If-Range`.
     * An ETag is compared with the ETag and a date with the date. A server may leave the header out of a 206.
     */
    private fun isSameVersion(kept: String, connection: HttpURLConnection): Boolean {
        val served = connection.getHeaderField(if (kept.startsWith('"')) "ETag" else "Last-Modified")?.trim()
        return served.isNullOrEmpty() || served == kept
    }

    /** The full image size from a `Content-Range` that starts at [expectedStart], or null when it does not prove one. */
    private fun contentRangeTotal(header: String?, expectedStart: Long): Long? {
        val match = contentRangeRegex.matchEntire(header?.trim().orEmpty()) ?: return null
        val start = match.groupValues[1].toLongOrNull() ?: return null
        val end = match.groupValues[2].toLongOrNull() ?: return null
        val total = match.groupValues[3].toLongOrNull() ?: return null
        return total.takeIf { start == expectedStart && end >= start && total > end && total <= MAX_IMAGE_BYTES }
    }

    private fun downloadOnce(
        link: String,
        partFile: File,
        allowRange: Boolean,
        validator: String?,
        onValidator: (String?) -> Unit,
    ) {
        val existingBytes = if (allowRange && partFile.isFile) partFile.length() else 0L
        // Without a validator the server cannot say that the image is still the one that the kept bytes came from.
        val resumeValidator = validator?.takeIf { it.isNotBlank() && existingBytes in 1L until MAX_IMAGE_BYTES }
        val headers = buildMap {
            // A range counts encoded bytes, so the kept bytes must never be decoded ones.
            put(ACCEPT_ENCODING, "identity")
            if (resumeValidator != null) {
                put("Range", "bytes=$existingBytes-")
                put("If-Range", resumeValidator)
            }
        }
        val connection = openConnection(link, headers)
        try {
            extractValidator(connection)?.let(onValidator)
            val isPartial = resumeValidator != null && connection.responseCode == HttpURLConnection.HTTP_PARTIAL
            if (isPartial && !isSameVersion(resumeValidator, connection)) {
                throw ResumeFailedException("The image changed since the kept bytes")
            }
            val expected = connection.contentLengthLong
            val resumedTotal = if (isPartial) {
                contentRangeTotal(connection.getHeaderField("Content-Range"), existingBytes)
                    ?: throw ResumeFailedException("Invalid Content-Range header")
            } else {
                null
            }
            if (resumedTotal == null && expected > MAX_IMAGE_BYTES) {
                throw PermanentTransferException("Image exceeds 100 MiB")
            }
            val maxRemaining = if (isPartial) MAX_IMAGE_BYTES - existingBytes else MAX_IMAGE_BYTES
            val written = connection.inputStream.use { input ->
                FileOutputStream(partFile, isPartial).use { output ->
                    copy(input, output, maxBytes = maxRemaining)
                }
            }
            val encoding = connection.contentEncoding
            val unencoded = encoding.isNullOrBlank() || encoding.equals("identity", true)
            if (unencoded && expected >= 0 && written != expected) {
                throw IOException("Incomplete image response")
            }
            if (resumedTotal != null && partFile.length() != resumedTotal) {
                throw ResumeFailedException("Resumed image is incomplete")
            }
        } finally {
            connection.disconnect()
        }
    }

    fun copy(input: InputStream, output: OutputStream, maxBytes: Long = MAX_IMAGE_BYTES): Long {
        val buffer = ByteArray(DEFAULT_BUFFER_SIZE)
        var bytes = 0L
        while (true) {
            if (Thread.currentThread().isInterrupted) throw PermanentTransferException("Transfer cancelled")
            val count = input.read(buffer)
            if (count < 0) break
            bytes += count
            if (bytes > maxBytes) throw PermanentTransferException("Image exceeds size limit")
            output.write(buffer, 0, count)
        }
        if (bytes == 0L) throw IOException("Image is empty")
        return bytes
    }
}
