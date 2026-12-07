package com.flutterweibo.app

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.media.MediaRecorder
import android.os.Build
import android.os.SystemClock
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

class AudioRecorder(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "weibo/audio_recorder")
    private var recording: Recording? = null
    private var permission: Permission? = null
    private var permissionInFlight = false

    private data class Recording(
        val session: String,
        val file: File,
        val recorder: MediaRecorder,
        val startedAt: Long
    )
    private data class Permission(val session: String, val result: MethodChannel.Result)

    init { channel.setMethodCallHandler(::handle) }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (call.method !in setOf("start", "status", "stop", "cancel")) {
            result.notImplemented()
            return
        }
        val session = call.argument<String>("session")
        if (session == null || !session.matches(Regex("[a-f0-9]{8}"))) {
            result.error("recording_failed", null, null)
            return
        }
        when (call.method) {
            "start" -> requestStart(session, result)
            "status" -> {
                val active = recording?.takeIf { it.session == session }
                if (active == null) {
                    result.error("recording_interrupted", null, null)
                } else {
                    try {
                        result.success(mapOf(
                            "elapsedMs" to elapsed(active),
                            "peak" to (active.recorder.maxAmplitude / 32767.0).coerceIn(0.0, 1.0)
                        ))
                    } catch (_: Exception) {
                        cancel(session)
                        result.error("recording_interrupted", null, null)
                    }
                }
            }
            "stop" -> stop(session, result)
            "cancel" -> { cancel(session); result.success(null) }
        }
    }

    private fun requestStart(session: String, result: MethodChannel.Result) {
        if (recording != null || permissionInFlight) {
            result.error("recording_busy", null, null)
            return
        }
        if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
            start(session, result)
            return
        }
        permission = Permission(session, result)
        permissionInFlight = true
        try {
            activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), PERMISSION_CODE)
        } catch (_: Exception) {
            permissionInFlight = false
            permission = null
            result.error("microphone_permission", null, null)
        }
    }

    fun permissionResult(requestCode: Int, grants: IntArray): Boolean {
        if (requestCode != PERMISSION_CODE) return false
        permissionInFlight = false
        val pending = permission ?: return true
        permission = null
        if (grants.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
            start(pending.session, pending.result)
        } else {
            pending.result.error("microphone_permission", null, null)
        }
        return true
    }

    @Suppress("DEPRECATION")
    private fun start(session: String, result: MethodChannel.Result) {
        var file: File? = null
        var recorder: MediaRecorder? = null
        try {
            file = File.createTempFile("weibo-voice-", ".m4a", activity.cacheDir)
            val native = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                MediaRecorder(activity)
            } else {
                MediaRecorder()
            }
            recorder = native
            native.setAudioSource(MediaRecorder.AudioSource.MIC)
            native.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
            native.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
            native.setAudioChannels(1)
            native.setAudioSamplingRate(22050)
            native.setAudioEncodingBitRate(32000)
            native.setMaxDuration(MAX_DURATION_MS)
            native.setOnErrorListener { _, _, _ -> cancel(session) }
            native.setOnInfoListener { _, what, _ ->
                if (what == MediaRecorder.MEDIA_RECORDER_INFO_MAX_DURATION_REACHED) cancel(session)
            }
            native.setOutputFile(file.path)
            native.prepare()
            native.start()
            recording = Recording(session, file, native, SystemClock.elapsedRealtime())
            result.success(null)
        } catch (_: Exception) {
            runCatching { recorder?.release() }
            file?.delete()
            result.error("recording_failed", null, null)
        }
    }

    private fun elapsed(active: Recording): Long = SystemClock.elapsedRealtime() - active.startedAt

    private fun stop(session: String, result: MethodChannel.Result) {
        val active = recording?.takeIf { it.session == session }
        if (active == null) {
            result.error("recording_interrupted", null, null)
            return
        }
        recording = null
        val duration = elapsed(active)
        try {
            active.recorder.stop()
            if (duration < 350 || active.file.length() == 0L) {
                active.file.delete()
                result.error("recording_too_short", null, null)
            } else {
                result.success(mapOf("path" to active.file.path, "elapsedMs" to duration))
            }
        } catch (_: Exception) {
            active.file.delete()
            result.error(if (duration < 350) "recording_too_short" else "recording_failed", null, null)
        } finally {
            runCatching { active.recorder.release() }
        }
    }

    private fun cancel(session: String) {
        if (permission?.session == session) {
            val pending = permission
            permission = null
            pending?.result?.error("recording_interrupted", null, null)
        }
        val active = recording?.takeIf { it.session == session } ?: return
        recording = null
        runCatching { active.recorder.stop() }
        runCatching { active.recorder.release() }
        active.file.delete()
    }

    fun stopForBackground() {
        recording?.let { cancel(it.session) }
    }

    fun dispose() {
        stopForBackground()
        permission?.let { cancel(it.session) }
        channel.setMethodCallHandler(null)
    }

    companion object {
        private const val PERMISSION_CODE = 0x5763
        private const val MAX_DURATION_MS = 10 * 60 * 1000
    }
}
