package com.daitaina.oshaberinikki

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer

class VoiceBridge(private val activity: Activity, private val emit: (Map<String, Any>) -> Unit) {
    private var token: String? = null
    private var recognizer: SpeechRecognizer? = null
    private var pending: ((Boolean) -> Unit)? = null
    private val handler = Handler(Looper.getMainLooper())
    private var timer: Runnable? = null
    private var committed = ""
    private var preview = ""
    private var speaking = false
    private var stopping = false
    private var segmented = false
    private var quiet: Runnable? = null

    private fun activityChanged(id: String, active: Boolean) {
        if (token != id || stopping) return
        quiet?.let { handler.removeCallbacks(it) }
        quiet = null
        if (speaking != active) {
            speaking = active
            emit(mapOf("token" to id, "speaking" to active))
        }
        if (active) {
            quiet = Runnable { activityChanged(id, false) }.also { handler.postDelayed(it, 340) }
        }
    }

    private var longForm = false
    private var remainingMs = 60000L
    private var ready = false

    private fun ready(id: String) {
        if (token != id || stopping || ready) return
        ready = true
        timer?.let { handler.removeCallbacks(it) }
        timer = Runnable { stop(id) }.also { handler.postDelayed(it, remainingMs) }
        emit(mapOf("token" to id, "ready" to true))
    }

    fun start(id: String, budget: Int, extended: Boolean, complete: (Boolean) -> Unit) {
        if (token != null || !SpeechRecognizer.isRecognitionAvailable(activity)) { complete(false); return }
        token = id
        ready = false
        longForm = extended && Build.VERSION.SDK_INT >= 33
        remainingMs = budget.coerceIn(1, if (extended) 300000 else 60000).toLong()
        if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            pending = complete
            activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 4319)
        } else { listen(id, complete) }
    }
    fun permissions(requestCode: Int, grantResults: IntArray) {
        if (requestCode != 4319) return
        val complete = pending ?: return
        pending = null
        val id = token
        if (id == null || grantResults.isEmpty() || grantResults[0] != PackageManager.PERMISSION_GRANTED) {
            if (id != null) finish(id, true)
            complete(false)
        } else { listen(id, complete) }
    }
    private fun listen(id: String, complete: (Boolean) -> Unit) {
        if (token != id) { complete(false); return }
        try {
            committed = ""
            preview = ""
            stopping = false
            segmented = false
            speaking = false
            val instance = SpeechRecognizer.createSpeechRecognizer(activity)
            recognizer = instance
            instance.setRecognitionListener(object : RecognitionListener {
                override fun onReadyForSpeech(params: Bundle?) { ready(id) }
                private var inSpeech = false
                override fun onBeginningOfSpeech() {
                    ready(id)
                    inSpeech = true
                    activityChanged(id, true)
                }
                override fun onRmsChanged(rmsdB: Float) {
                    if (inSpeech && rmsdB > 2f) activityChanged(id, true)
                }
                override fun onBufferReceived(buffer: ByteArray?) {}
                override fun onEndOfSpeech() {
                    inSpeech = false
                    activityChanged(id, false)
                    if (token == id && !longForm) ending(id)
                }
                override fun onEvent(eventType: Int, params: Bundle?) {}
                override fun onError(error: Int) { if (token == id) finish(id, true) }
                override fun onPartialResults(results: Bundle?) { result(id, results, false) }
                override fun onSegmentResults(segmentResults: Bundle) {
                    if (token != id) return
                    segmented = true
                    result(id, segmentResults, true)
                }
                override fun onEndOfSegmentedSession() {
                    if (token != id) return
                    if (preview.isEmpty() && committed.isNotEmpty()) {
                        emit(mapOf("token" to id, "text" to committed, "final" to true))
                    }
                    finish(id)
                }
                override fun onResults(results: Bundle?) {
                    if (token != id) return
                    // The ordinary final callback is a whole-request result.
                    // Never append it to an already delivered segment stream.
                    if (!segmented) result(id, results, true)
                    finish(id)
                }
            })
            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, "ja-JP")
                putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
                // A provider may ignore these hints or provide only one result.
                putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS, 6000)
                if (longForm && Build.VERSION.SDK_INT >= 33) {
                    putExtra(RecognizerIntent.EXTRA_SEGMENTED_SESSION,
                        RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS)
                }
            }
            timer = Runnable { finish(id, true) }.also { handler.postDelayed(it, 15000) }
            instance.startListening(intent)
            complete(true)
        } catch (_: Exception) { finish(id, true); complete(false) }
    }
    private fun result(id: String, results: Bundle?, isFinal: Boolean) {
        if (token != id) return
        val text = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull() ?: return
        if (text.isBlank()) return
        ready(id)
        if (isFinal) {
            committed += text
            preview = ""
        } else {
            preview = text
        }
        emit(mapOf("token" to id, "text" to committed + preview, "final" to isFinal))
    }
    private fun ending(id: String) {
        if (token != id || stopping) return
        activityChanged(id, false)
        stopping = true
        emit(mapOf("token" to id, "ending" to true))
        timer?.let { handler.removeCallbacks(it) }
        timer = Runnable { finish(id) }.also { handler.postDelayed(it, 4500) }
    }
    fun stop(id: String) {
        if (token != id) return
        if (pending != null) { val reply = pending; pending = null; finish(id); reply?.invoke(false); return }
        if (stopping) return
        ending(id)
        try { recognizer?.stopListening() } catch (_: Exception) { finish(id, true) }
    }
    fun cancel(id: String) { if (token == id) finish(id) }
    fun interrupt() { token?.let { finish(it, true) } }
    private fun finish(id: String, error: Boolean = false) {
        if (token != id) return
        token = null
        quiet?.let { handler.removeCallbacks(it) }
        quiet = null
        committed = ""
        preview = ""
        timer?.let { handler.removeCallbacks(it) }; timer = null
        val reply = pending; pending = null
        recognizer?.cancel(); recognizer?.destroy(); recognizer = null
        reply?.invoke(false)
        emit(mapOf("token" to id, "done" to true, "error" to error))
    }
}
