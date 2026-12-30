package com.hash.prism

import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Before
import org.junit.Test
import java.io.File
import java.io.IOException
import java.io.OutputStream
import java.net.InetAddress
import java.net.ServerSocket
import java.util.concurrent.atomic.AtomicInteger
import kotlin.concurrent.thread

internal class PrismImageTransferTest {
    private val body = ByteArray(4096) { it.toByte() }
    private val requests = AtomicInteger()
    private lateinit var server: ServerSocket
    private lateinit var file: File

    @Before
    fun setUp() {
        server = ServerSocket(0, 8, InetAddress.getLoopbackAddress())
        file = File.createTempFile("prism-transfer-", ".tmp")
    }

    @After
    fun tearDown() {
        server.close()
        file.delete()
    }

    /** Answers each request with [respond]: the attempt number, request headers, and raw socket output. */
    private fun serveWithHeaders(respond: (attempt: Int, headers: Map<String, String>, output: OutputStream) -> Unit): String {
        thread(isDaemon = true) {
            while (!server.isClosed) {
                val socket = try { server.accept() } catch (_: IOException) { return@thread }
                socket.use {
                    val reader = it.getInputStream().bufferedReader()
                    val headers = mutableMapOf<String, String>()
                    var firstLine = true
                    while (true) {
                        val line = reader.readLine() ?: break
                        if (line.isEmpty()) break
                        if (firstLine) {
                            firstLine = false
                            continue
                        }
                        val colon = line.indexOf(':')
                        if (colon > 0) {
                            headers[line.substring(0, colon).trim().lowercase()] = line.substring(colon + 1).trim()
                        }
                    }
                    respond(requests.incrementAndGet(), headers, it.getOutputStream())
                    it.getOutputStream().flush()
                }
            }
        }
        return "http://127.0.0.1:${server.localPort}/wall"
    }

    /** Answers each request with [respond]: the attempt number and the raw socket output. */
    private fun serve(respond: (attempt: Int, output: OutputStream) -> Unit): String =
        serveWithHeaders { attempt, _, output -> respond(attempt, output) }

    private fun OutputStream.head(status: String, length: Int, vararg headers: String) {
        val extra = headers.joinToString("") { "$it\r\n" }
        write("HTTP/1.1 $status\r\n${extra}Content-Length: $length\r\nConnection: close\r\n\r\n".toByteArray())
    }

    /** Drops the first response after 1000 bytes, answers the resume with [resume], then serves the full image. */
    private fun serveResume(resume: (output: OutputStream) -> Unit): String = serveWithHeaders { attempt, headers, output ->
        when (attempt) {
            1 -> {
                output.head("200 OK", body.size, "ETag: \"wall-v1\"")
                output.write(body.copyOf(1000))
            }
            2 -> resume(output)
            else -> {
                assertEquals(null, headers["range"])
                output.head("200 OK", body.size)
                output.write(body)
            }
        }
    }

    @Test
    fun `a dropped first response is downloaded on the second try (#547)`() {
        val link = serve { attempt, output ->
            output.head("200 OK", body.size)
            output.write(if (attempt == 1) body.copyOf(100) else body)
        }

        PrismImageTransfer.download(link, file)

        assertEquals(2, requests.get())
        assertArrayEquals(body, file.readBytes())
    }

    @Test
    fun `a server error is tried once more`() {
        val link = serve { attempt, output ->
            if (attempt == 1) {
                output.head("503 Service Unavailable", 0)
            } else {
                output.head("200 OK", body.size)
                output.write(body)
            }
        }

        PrismImageTransfer.download(link, file)

        assertEquals(2, requests.get())
    }

    @Test
    fun `a missing image is not requested again`() {
        val link = serve { _, output -> output.head("404 Not Found", 0) }

        assertThrows(IOException::class.java) { PrismImageTransfer.download(link, file) }
        assertEquals(1, requests.get())
    }

    @Test
    fun `a malformed redirect is not requested again`() {
        val link = serve { _, output ->
            output.write("HTTP/1.1 302 Found\r\nLocation: http://[invalid\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".toByteArray())
        }

        assertThrows(PermanentTransferException::class.java) { PrismImageTransfer.download(link, file) }
        assertEquals(1, requests.get())
    }

    @Test
    fun `a cancelled transfer does not open a connection`() {
        val link = serve { _, output ->
            output.head("200 OK", body.size)
            output.write(body)
        }
        Thread.currentThread().interrupt()
        try {
            assertThrows(PermanentTransferException::class.java) { PrismImageTransfer.download(link, file) }
            assertEquals(0, requests.get())
        } finally {
            Thread.interrupted()
        }
    }

    @Test
    fun `a retry truncates a longer partial response`() {
        val replacement = body.copyOf(50)
        val link = serve { attempt, output ->
            output.head("200 OK", if (attempt == 1) body.size else replacement.size)
            output.write(if (attempt == 1) body.copyOf(100) else replacement)
        }

        PrismImageTransfer.download(link, file)

        assertEquals(2, requests.get())
        assertArrayEquals(replacement, file.readBytes())
    }

    @Test
    fun `two dropped responses fail after one retry`() {
        val link = serve { _, output ->
            output.head("200 OK", body.size)
            output.write(body.copyOf(100))
        }

        assertThrows(IOException::class.java) { PrismImageTransfer.download(link, file) }
        assertEquals(2, requests.get())
    }

    @Test
    fun `resumes a dropped download using Range and If-Range on 206 Partial Content`() {
        var secondRangeHeader: String? = null
        var secondIfRangeHeader: String? = null
        val link = serveWithHeaders { attempt, headers, output ->
            if (attempt == 1) {
                output.write(
                    "HTTP/1.1 200 OK\r\nETag: \"wall-v1\"\r\nContent-Length: ${body.size}\r\nConnection: close\r\n\r\n"
                        .toByteArray()
                )
                output.write(body.copyOf(1000))
            } else {
                secondRangeHeader = headers["range"]
                secondIfRangeHeader = headers["if-range"]
                val remaining = body.copyOfRange(1000, body.size)
                val responseHead =
                    "HTTP/1.1 206 Partial Content\r\n" +
                        "ETag: \"wall-v1\"\r\n" +
                        "Content-Range: bytes 1000-${body.size - 1}/${body.size}\r\n" +
                        "Content-Length: ${remaining.size}\r\n" +
                        "Connection: close\r\n\r\n"
                output.write(responseHead.toByteArray())
                output.write(remaining)
            }
        }

        PrismImageTransfer.download(link, file)

        assertEquals(2, requests.get())
        assertEquals("bytes=1000-", secondRangeHeader)
        assertEquals("\"wall-v1\"", secondIfRangeHeader)
        assertArrayEquals(body, file.readBytes())
    }

    @Test
    fun `restarts from byte 0 when server returns 416 Range Not Satisfiable`() {
        val link = serveWithHeaders { attempt, headers, output ->
            when (attempt) {
                1 -> {
                    output.head("200 OK", body.size, "ETag: \"wall-v1\"")
                    output.write(body.copyOf(500))
                }
                2 -> {
                    assertEquals("bytes=500-", headers["range"])
                    output.head("416 Range Not Satisfiable", 0)
                }
                else -> {
                    assertEquals(null, headers["range"])
                    output.head("200 OK", body.size)
                    output.write(body)
                }
            }
        }

        PrismImageTransfer.download(link, file)

        assertEquals(3, requests.get())
        assertArrayEquals(body, file.readBytes())
    }

    @Test
    fun `a resumed range that ends early is downloaded again from the start`() {
        val link = serveResume { output ->
            output.head("206 Partial Content", 1000, "Content-Range: bytes 1000-1999/${body.size}")
            output.write(body.copyOfRange(1000, 2000))
        }

        PrismImageTransfer.download(link, file)

        assertEquals(3, requests.get())
        assertArrayEquals(body, file.readBytes())
    }

    @Test
    fun `a resumed range with no total is downloaded again from the start`() {
        val link = serveResume { output ->
            output.head("206 Partial Content", 1000, "Content-Range: bytes 1000-1999/*")
            output.write(body.copyOfRange(1000, 2000))
        }

        PrismImageTransfer.download(link, file)

        assertEquals(3, requests.get())
        assertArrayEquals(body, file.readBytes())
    }

    @Test
    fun `a dropped download without a validator starts again without a range`() {
        val ranges = mutableListOf<String?>()
        val link = serveWithHeaders { attempt, headers, output ->
            ranges.add(headers["range"])
            output.head("200 OK", body.size)
            output.write(if (attempt == 1) body.copyOf(1000) else body)
        }

        PrismImageTransfer.download(link, file)

        assertEquals(listOf<String?>(null, null), ranges)
        assertArrayEquals(body, file.readBytes())
    }

    @Test
    fun `every download asks for unencoded bytes`() {
        val encodings = mutableListOf<String?>()
        val link = serveWithHeaders { attempt, headers, output ->
            encodings.add(headers["accept-encoding"])
            output.head("200 OK", body.size, "ETag: \"wall-v1\"")
            output.write(if (attempt == 1) body.copyOf(1000) else body)
        }

        PrismImageTransfer.download(link, file)

        assertEquals(listOf<String?>("identity", "identity"), encodings)
    }

    @Test
    fun `a resumed range of another version is downloaded again from the start`() {
        val link = serveResume { output ->
            output.head("206 Partial Content", 3096, "ETag: \"wall-v2\"", "Content-Range: bytes 1000-4095/${body.size}")
            output.write(ByteArray(3096))
        }

        PrismImageTransfer.download(link, file)

        assertEquals(3, requests.get())
        assertArrayEquals(body, file.readBytes())
    }

    @Test
    fun `a retry that is redirected to an unsupported address leaves no partial file`() {
        val link = serveResume { output ->
            output.write("HTTP/1.1 302 Found\r\nLocation: ftp://example.com/x\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".toByteArray())
        }

        assertThrows(IllegalArgumentException::class.java) { PrismImageTransfer.download(link, file) }

        assertEquals(false, File(file.parentFile, "${file.name}.part").exists())
    }

    @Test
    fun `a changed date is noticed when the retry also adds an ETag`() {
        val first = "Last-Modified: Tue, 29 Dec 2026 10:00:00 GMT"
        val changed = "Last-Modified: Wed, 30 Dec 2026 10:00:00 GMT"
        val link = serve { attempt, output ->
            if (attempt == 2) {
                output.head("206 Partial Content", 3096, "ETag: \"wall-v2\"", changed, "Content-Range: bytes 1000-4095/4096")
                output.write(ByteArray(3096))
            } else {
                output.head("200 OK", body.size, first)
                output.write(if (attempt == 1) body.copyOf(1000) else body)
            }
        }

        PrismImageTransfer.download(link, file)

        assertEquals(3, requests.get())
        assertArrayEquals(body, file.readBytes())
    }

    @Test
    fun `a changed ETag that is not in quotes is never joined`() {
        val link = serveWithHeaders { attempt, headers, output ->
            if (headers.containsKey("range")) {
                output.head("206 Partial Content", 3096, "ETag: v2", "Content-Range: bytes 1000-4095/4096")
                output.write(ByteArray(3096))
            } else {
                output.head("200 OK", body.size, "ETag: v1")
                output.write(if (attempt == 1) body.copyOf(1000) else body)
            }
        }

        PrismImageTransfer.download(link, file)

        assertArrayEquals(body, file.readBytes())
    }

    @Test
    fun `a weak ETag never resumes, even with a date`() {
        val ranges = mutableListOf<String?>()
        val link = serveWithHeaders { attempt, headers, output ->
            ranges.add(headers["range"])
            output.head("200 OK", body.size, "ETag: W/\"wall-v1\"", "Last-Modified: Tue, 29 Dec 2026 10:00:00 GMT")
            output.write(if (attempt == 1) body.copyOf(1000) else body)
        }

        PrismImageTransfer.download(link, file)

        assertEquals(listOf<String?>(null, null), ranges)
        assertArrayEquals(body, file.readBytes())
    }
}
