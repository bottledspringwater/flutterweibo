package com.flutterweibo.app

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.chromium.net.CronetEngine
import org.chromium.net.CronetException
import org.chromium.net.NetworkException
import org.chromium.net.UploadDataProviders
import org.chromium.net.UrlRequest
import org.chromium.net.UrlResponseInfo
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.SocketTimeoutException
import java.net.URL
import java.net.UnknownHostException
import java.nio.ByteBuffer
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import javax.net.ssl.SSLException

/**
 * `weibo/native_http`: executes Dart-built requests on an embedded Chromium
 * network stack (HTTP/2, QUIC, Brotli, Chrome TLS fingerprint).
 *
 * Cookies are deliberately stateless here: Cronet has no cookie store
 * configured and HttpURLConnection runs without a CookieHandler, so the
 * Dart-side WebSession stays the only cookie authority.
 */
class NativeHttpBridge(context: Context, messenger: BinaryMessenger) {
    private val appContext = context.applicationContext
    private val channel = MethodChannel(messenger, CHANNEL)
    private val active = ConcurrentHashMap<String, Call>()

    init {
        channel.setMethodCallHandler(::onMethodCall)
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        for (call in active.values) call.cancel()
        active.clear()
    }

    private fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "request" -> startRequest(call, result)
            "abort" -> {
                val id = call.argument<Any>("requestId")?.toString()
                if (id != null) active.remove(id)?.cancel()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun startRequest(call: MethodCall, result: MethodChannel.Result) {
        val spec = try {
            RequestSpec.from(call)
        } catch (e: IllegalArgumentException) {
            result.error("bad_arguments", e.message, null)
            return
        }
        val reply = Reply(result)
        val handle = Call(spec, reply) { active.remove(spec.id) }
        if (spec.id != null) active[spec.id] = handle
        executor.execute { handle.start(appContext) }
    }

    /** Delivers exactly one MethodChannel result on the platform thread. */
    private class Reply(private val result: MethodChannel.Result) {
        private val done = AtomicBoolean(false)
        val isDone get() = done.get()

        fun success(value: Map<String, Any?>) {
            if (done.compareAndSet(false, true)) mainHandler.post { result.success(value) }
        }

        fun error(code: String, message: String?) {
            if (done.compareAndSet(false, true)) {
                mainHandler.post { result.error(code, message, null) }
            }
        }
    }

    private class RequestSpec(
        val id: String?,
        val method: String,
        val url: String,
        val headers: List<Pair<String, String>>,
        val body: ByteArray?,
        val bodyFile: File?,
        val timeoutMs: Long,
        val followRedirects: Boolean,
        val maxRedirects: Int,
    ) {
        val hasBody get() = body != null || bodyFile != null

        companion object {
            fun from(call: MethodCall): RequestSpec {
                val url = call.argument<String>("url")
                    ?: throw IllegalArgumentException("Missing url")
                if (!url.startsWith("https://") && !url.startsWith("http://")) {
                    throw IllegalArgumentException("Unsupported URL")
                }
                val method = (call.argument<String>("method") ?: "GET").uppercase()
                val headers = mutableListOf<Pair<String, String>>()
                when (val raw = call.argument<Any>("headers")) {
                    is List<*> -> for (entry in raw) {
                        val pair = entry as? List<*> ?: continue
                        val name = pair.getOrNull(0) as? String ?: continue
                        val value = pair.getOrNull(1) as? String ?: continue
                        headers += name to value
                    }
                    is Map<*, *> -> for ((key, values) in raw) {
                        val name = key as? String ?: continue
                        when (values) {
                            is List<*> -> values.filterIsInstance<String>()
                                .forEach { headers += name to it }
                            is String -> headers += name to values
                        }
                    }
                }
                val filtered = headers.filter { (name, _) ->
                    name.isNotBlank() && name.lowercase() !in ENGINE_OWNED_HEADERS
                }
                val path = call.argument<String>("bodyFilePath")
                val file = path?.let(::File)?.takeIf { it.isFile }
                if (path != null && file == null) {
                    throw IllegalArgumentException("Body file is unavailable")
                }
                val timeout = (call.argument<Number>("timeoutMs")?.toLong() ?: DEFAULT_TIMEOUT_MS)
                    .coerceIn(1_000L, MAX_TIMEOUT_MS)
                return RequestSpec(
                    id = call.argument<Any>("requestId")?.toString(),
                    method = method,
                    url = url,
                    headers = filtered,
                    body = call.argument<ByteArray>("body"),
                    bodyFile = file,
                    timeoutMs = timeout,
                    followRedirects = call.argument<Boolean>("followRedirects") ?: true,
                    maxRedirects = call.argument<Number>("maxRedirects")?.toInt() ?: 5,
                )
            }
        }
    }

    private class Call(
        private val spec: RequestSpec,
        private val reply: Reply,
        private val onFinished: () -> Unit,
    ) {
        @Volatile private var cronetRequest: UrlRequest? = null
        @Volatile private var connection: HttpURLConnection? = null
        @Volatile private var cancelled = false
        private val timeout = Runnable {
            fail("timeout", "Request timed out")
            cancelTransport()
        }

        fun start(context: Context) {
            if (cancelled) return
            mainHandler.postDelayed(timeout, spec.timeoutMs)
            val engine = engine(context)
            try {
                if (engine != null) startCronet(engine) else runUrlConnection()
            } catch (e: Exception) {
                fail(errorCode(e), e.message ?: e.javaClass.simpleName)
            }
        }

        fun cancel() {
            cancelled = true
            fail("cancelled", "Request has been aborted")
            cancelTransport()
        }

        private fun cancelTransport() {
            runCatching { cronetRequest?.cancel() }
            runCatching { connection?.disconnect() }
        }

        private fun finish(
            status: Int,
            reason: String?,
            protocol: String?,
            headers: List<List<String>>,
            body: ByteArray,
            url: String?,
        ) {
            mainHandler.removeCallbacks(timeout)
            onFinished()
            reply.success(
                mapOf(
                    "statusCode" to status,
                    "reasonPhrase" to (reason ?: ""),
                    "protocol" to (protocol ?: ""),
                    "headers" to headers,
                    "body" to body,
                    "url" to (url ?: spec.url),
                ),
            )
        }

        private fun fail(code: String, message: String) {
            mainHandler.removeCallbacks(timeout)
            onFinished()
            reply.error(code, message)
        }

        private fun startCronet(engine: CronetEngine) {
            val builder = engine.newUrlRequestBuilder(spec.url, CronetCallback(), executor)
                .setHttpMethod(spec.method)
                .disableCache()
            var hasContentType = false
            for ((name, value) in spec.headers) {
                if (name.equals("content-type", ignoreCase = true)) hasContentType = true
                builder.addHeader(name, value)
            }
            if (spec.hasBody) {
                // Cronet rejects uploads without an explicit content type.
                if (!hasContentType) builder.addHeader("Content-Type", "application/octet-stream")
                val provider = spec.bodyFile?.let { UploadDataProviders.create(it) }
                    ?: UploadDataProviders.create(spec.body!!)
                builder.setUploadDataProvider(provider, executor)
            }
            val request = builder.build()
            cronetRequest = request
            if (cancelled) return
            request.start()
        }

        private inner class CronetCallback : UrlRequest.Callback() {
            private val received = ByteArrayOutputStream()
            private var redirects = 0

            override fun onRedirectReceived(
                request: UrlRequest,
                info: UrlResponseInfo,
                newLocationUrl: String,
            ) {
                if (reply.isDone) {
                    request.cancel()
                    return
                }
                if (spec.followRedirects && redirects++ < spec.maxRedirects) {
                    request.followRedirect()
                    return
                }
                // Hand the 3xx (Location + every Set-Cookie) back untouched.
                finish(
                    info.httpStatusCode,
                    info.httpStatusText,
                    info.negotiatedProtocol,
                    headersOf(info),
                    ByteArray(0),
                    info.url,
                )
                request.cancel()
            }

            override fun onResponseStarted(request: UrlRequest, info: UrlResponseInfo) {
                if (reply.isDone) {
                    request.cancel()
                    return
                }
                request.read(ByteBuffer.allocateDirect(READ_BUFFER_BYTES))
            }

            override fun onReadCompleted(
                request: UrlRequest,
                info: UrlResponseInfo,
                byteBuffer: ByteBuffer,
            ) {
                if (reply.isDone) {
                    request.cancel()
                    return
                }
                byteBuffer.flip()
                if (received.size() + byteBuffer.remaining() > MAX_BODY_BYTES) {
                    fail("protocol", "Response body is too large")
                    request.cancel()
                    return
                }
                val chunk = ByteArray(byteBuffer.remaining())
                byteBuffer.get(chunk)
                received.write(chunk)
                byteBuffer.clear()
                request.read(byteBuffer)
            }

            override fun onSucceeded(request: UrlRequest, info: UrlResponseInfo) {
                finish(
                    info.httpStatusCode,
                    info.httpStatusText,
                    info.negotiatedProtocol,
                    headersOf(info),
                    received.toByteArray(),
                    info.url,
                )
            }

            override fun onFailed(
                request: UrlRequest,
                info: UrlResponseInfo?,
                error: CronetException,
            ) {
                fail(cronetErrorCode(error), error.message ?: "Network request failed")
            }

            override fun onCanceled(request: UrlRequest, info: UrlResponseInfo?) {
                fail("cancelled", "Request has been aborted")
            }
        }

        /** Used only when Cronet cannot load on this device/ABI. */
        private fun runUrlConnection() {
            var target = URL(spec.url)
            var method = spec.method
            var sendBody = spec.hasBody
            var hops = 0
            while (true) {
                if (cancelled) return
                val conn = target.openConnection() as HttpURLConnection
                connection = conn
                try {
                    conn.instanceFollowRedirects = false
                    conn.useCaches = false
                    conn.connectTimeout = spec.timeoutMs.toInt()
                    conn.readTimeout = spec.timeoutMs.toInt()
                    conn.requestMethod = method
                    for ((name, value) in spec.headers) conn.addRequestProperty(name, value)
                    if (sendBody) {
                        conn.doOutput = true
                        val bytes = spec.body
                        if (bytes != null) {
                            conn.setFixedLengthStreamingMode(bytes.size)
                            conn.outputStream.use { it.write(bytes) }
                        } else {
                            val file = spec.bodyFile!!
                            conn.setFixedLengthStreamingMode(file.length())
                            conn.outputStream.use { out -> file.inputStream().use { it.copyTo(out) } }
                        }
                    }
                    val status = conn.responseCode
                    val headers = mutableListOf<List<String>>()
                    for ((name, values) in conn.headerFields) {
                        if (name == null) continue
                        for (value in values) headers += listOf(name, value)
                    }
                    val location = conn.getHeaderField("Location")
                    if (status in 300..399 && location != null &&
                        spec.followRedirects && hops++ < spec.maxRedirects
                    ) {
                        target = URL(target, location)
                        if (status == 303 || ((status == 301 || status == 302) && method == "POST")) {
                            method = "GET"
                            sendBody = false
                        }
                        conn.disconnect()
                        continue
                    }
                    val body = if (status in 300..399 || method == "HEAD") {
                        ByteArray(0)
                    } else {
                        val stream: InputStream? = if (status >= 400) conn.errorStream else conn.inputStream
                        stream?.use(::readLimited) ?: ByteArray(0)
                    }
                    finish(status, conn.responseMessage, "http/1.1", headers, body, target.toString())
                    return
                } finally {
                    conn.disconnect()
                }
            }
        }
    }

    companion object {
        const val CHANNEL = "weibo/native_http"
        private const val TAG = "NativeHttpBridge"
        private const val DEFAULT_TIMEOUT_MS = 120_000L
        private const val MAX_TIMEOUT_MS = 300_000L
        private const val READ_BUFFER_BYTES = 32 * 1024
        private const val MAX_BODY_BYTES = 64 * 1024 * 1024
        private val ENGINE_OWNED_HEADERS = setOf(
            "host", "content-length", "connection", "transfer-encoding",
            "accept-encoding", "keep-alive", "te", "upgrade",
        )

        private val mainHandler = Handler(Looper.getMainLooper())
        private val executor: ExecutorService = Executors.newCachedThreadPool { runnable ->
            Thread(runnable, "weibo-native-http").apply { isDaemon = true }
        }

        private val engineLock = Any()
        @Volatile private var engineAttempted = false
        @Volatile private var cronet: CronetEngine? = null

        /** Process-wide engine shared by the UI and headless Flutter engines. */
        private fun engine(context: Context): CronetEngine? {
            if (engineAttempted) return cronet
            synchronized(engineLock) {
                if (!engineAttempted) {
                    cronet = try {
                        CronetEngine.Builder(context.applicationContext)
                            .enableHttp2(true)
                            .enableQuic(true)
                            .enableBrotli(true)
                            .enableHttpCache(CronetEngine.Builder.HTTP_CACHE_DISABLED, 0)
                            .build()
                    } catch (t: Throwable) {
                        Log.w(TAG, "Cronet unavailable; using HttpURLConnection", t)
                        null
                    }
                    engineAttempted = true
                }
            }
            return cronet
        }

        private fun headersOf(info: UrlResponseInfo): List<List<String>> =
            info.allHeadersAsList.map { listOf(it.key, it.value) }

        private fun readLimited(stream: InputStream): ByteArray {
            val out = ByteArrayOutputStream()
            val buffer = ByteArray(READ_BUFFER_BYTES)
            while (true) {
                val read = stream.read(buffer)
                if (read < 0) break
                if (out.size() + read > MAX_BODY_BYTES) throw IOException("Response body is too large")
                out.write(buffer, 0, read)
            }
            return out.toByteArray()
        }

        private fun cronetErrorCode(error: CronetException): String {
            if (error is NetworkException) {
                if (error.errorCode == NetworkException.ERROR_TIMED_OUT) return "timeout"
                val internal = error.cronetInternalErrorCode
                // net_error_list.h: -107..-199 TLS handshake, -200..-299 certificates.
                if (internal in -299..-200 || internal == -107 || internal == -113 ||
                    internal == -123 || internal == -125 || internal == -129 ||
                    internal == -141 || internal == -148 || internal == -172
                ) {
                    return "tls"
                }
                return "network"
            }
            return "protocol"
        }

        private fun errorCode(e: Exception): String = when (e) {
            is SocketTimeoutException -> "timeout"
            is SSLException -> "tls"
            is UnknownHostException, is IOException -> "network"
            else -> "protocol"
        }
    }
}
