package com.nihonlist.app.util

import java.io.File
import java.io.FileOutputStream
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL

/** 资源 CDN 根地址（对应 iOS Services/ResourceHost.swift）。 */
object ResourceHost {
    const val base = "https://pub-1500481c387a49d59a8950657081f383.r2.dev"

    fun audio(path: String): String = "$base/$path"

    /** 试卷缓存：<tag>/<examID>.json.gz */
    const val exams = "$base/exams/"

    const val USER_AGENT = "NihonList-Android"
}

/** 轻量 HTTP 工具（HttpURLConnection），返回 null 表示失败。 */
object Net {
    fun open(url: String, timeoutMs: Int = 15000, userAgent: String = ResourceHost.USER_AGENT): HttpURLConnection? {
        return try {
            val conn = URL(url).openConnection() as HttpURLConnection
            conn.connectTimeout = timeoutMs
            conn.readTimeout = timeoutMs
            conn.instanceFollowRedirects = true
            conn.useCaches = false
            conn.setRequestProperty("User-Agent", userAgent)
            conn
        } catch (_: Throwable) {
            null
        }
    }

    fun getBytes(url: String, timeoutMs: Int = 15000): ByteArray? {
        val conn = open(url, timeoutMs) ?: return null
        return try {
            val code = conn.responseCode
            if (code !in 200..299) return null
            conn.inputStream.use { it.readBytes() }
        } catch (_: Throwable) {
            null
        } finally {
            conn.disconnect()
        }
    }

    /**
     * 下载到 dest（先写 .part 再改名，保证原子）。返回 true 表示成功。
     * onProgress 以 1% 为步进回调 0..1；服务端无长度时回调 -1。
     */
    fun download(url: String, dest: File, timeoutMs: Int = 30000, onProgress: ((Double) -> Unit)? = null): Boolean {
        val conn = open(url, timeoutMs) ?: return false
        var out: FileOutputStream? = null
        val part = File(dest.parentFile, dest.name + ".part")
        return try {
            val code = conn.responseCode
            if (code !in 200..299) return false
            val total = conn.contentLengthLong
            dest.parentFile?.mkdirs()
            out = FileOutputStream(part)
            conn.inputStream.use { input: InputStream ->
                val buf = ByteArray(64 * 1024)
                var written = 0L
                var last = -1
                while (true) {
                    if (Thread.currentThread().isInterrupted) return false
                    val n = input.read(buf)
                    if (n < 0) break
                    out.write(buf, 0, n)
                    written += n
                    if (onProgress != null) {
                        if (total > 0) {
                            val pct = ((written * 100) / total).toInt()
                            if (pct != last) {
                                last = pct
                                onProgress(written.toDouble() / total)
                            }
                        } else {
                            onProgress(-1.0)
                        }
                    }
                }
            }
            out.close()
            out = null
            if (part.length() <= 0L) {
                part.delete()
                false
            } else {
                if (dest.exists()) dest.delete()
                part.renameTo(dest)
            }
        } catch (_: Throwable) {
            runCatching { out?.close() }
            part.delete()
            false
        } finally {
            conn.disconnect()
        }
    }
}