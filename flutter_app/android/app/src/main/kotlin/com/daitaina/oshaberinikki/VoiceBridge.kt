package com.daitaina.oshaberinikki

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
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
    fun start(id: String, complete: (Boolean) -> Unit) {
        if (token != null || !SpeechRecognizer.isRecognitionAvailable(activity)) { complete(false); return }
        token = id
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
            val instance = SpeechRecognizer.createSpeechRecognizer(activity)
            recognizer = instance
            instance.setRecognitionListener(object : RecognitionListener {
                override fun onReadyForSpeech(params: Bundle?) { if (token == id) emit(mapOf("token" to id, "ready" to true)) }
                override fun onBeginningOfSpeech() {}
                override fun onRmsChanged(rmsdB: Float) {}
                override fun onBufferReceived(buffer: ByteArray?) {}
                override fun onEndOfSpeech() {} // microphone stopped; results may still arrive
                override fun onEvent(eventType: Int, params: Bundle?) {}
                override fun onError(error: Int) { if (token == id) finish(id, true) }
                override fun onPartialResults(results: Bundle?) { result(id, results, false) }
                override fun onResults(results: Bundle?) { result(id, results, true); finish(id) }
            })
            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, "ja-JP")
                putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
            }
            instance.startListening(intent)
            val timeout = Runnable { stop(id) }
            timer = timeout
            handler.postDelayed(timeout, 55000)
            complete(true)
        } catch (_: Exception) { finish(id, true); complete(false) }
    }
    private fun result(id: String, results: Bundle?, isFinal: Boolean) {
        if (token != id) return
        val text = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull() ?: return
        emit(mapOf("token" to id, "text" to text, "final" to isFinal))
    }
    fun stop(id: String) {
        if (token != id) return
        if (pending != null) { val reply = pending; pending = null; finish(id); reply?.invoke(false); return }
        timer?.let { handler.removeCallbacks(it) }
        val finalTimeout = Runnable { finish(id) }
        timer = finalTimeout
        handler.postDelayed(finalTimeout, 2000)
        try { recognizer?.stopListening() } catch (_: Exception) { finish(id, true) }
    }
    fun cancel(id: String) { if (token == id) finish(id) }
    fun interrupt() { token?.let { finish(it, true) } }
    private fun finish(id: String, error: Boolean = false) {
        if (token != id) return
        token = null
        timer?.let { handler.removeCallbacks(it) }; timer = null
        val reply = pending; pending = null
        recognizer?.cancel(); recognizer?.destroy(); recognizer = null
        reply?.invoke(false)
        emit(mapOf("token" to id, "done" to true, "error" to error))
    }
}
