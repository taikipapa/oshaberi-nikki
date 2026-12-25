package com.daitaina.oshaberinikki

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer

class VoiceBridge(private val activity: Activity, private val emit: (Map<String, Any>) -> Unit) {
    private var token: String? = null
    private var recognizer: SpeechRecognizer? = null
    private var pending: ((Boolean) -> Unit)? = null
    private val handler = Handler(Looper.getMainLooper())
    private var timer: Runnable? = null
    private var stopping = false
    private var segmented = false
    private var extended = false
    private var remainingMs = 60000L
    private var ready = false
    private var heard = false
    private var hints = emptyList<String>()
    // The time counts from the first words. Dart ends a silent wait after 60
    // seconds, and this is only the backstop.
    var silentMs = 65000L
    // The recognizer ends by itself after a short silence. Only the person or
    // the time limit ends the session, so another round starts in its place.
    private var round = 0
    private var roundAt = 0L
    private var quickEnds = 0
    private var watch: Runnable? = null
    // Some recognizers stay open after a sentence and say nothing while it is
    // quiet. Only a much longer silence means that the result was lost.
    var lostResultMs = 20000L
    // Counts sentences, so words of a new one never replace the last one.
    private var utterance = 0
    private var ended = false

    private fun watch(id: String, delay: Long) {
        unwatch()
        val current = round
        watch = Runnable { if (token == id && round == current) again(id) }
            .also { handler.postDelayed(it, delay) }
    }
    private fun unwatch() { watch?.let { handler.removeCallbacks(it) }; watch = null }

    private fun again(id: String) {
        if (token != id) return
        if (stopping) { finish(id); return }
        // Right after a stop the recognizer can still be busy, even before the
        // first round is ready. A few short retries cover that.
        quickEnds = if (SystemClock.elapsedRealtime() - roundAt < 700) quickEnds + 1 else 0
        if (quickEnds > 3) { finish(id, true); return }
        unwatch()
        round++
        val next = round
        val old = recognizer
        recognizer = null
        old?.cancel(); old?.destroy()
        handler.postDelayed({
            if (token == id && round == next && !stopping) {
                try { openRound(id) } catch (_: Exception) { finish(id, true) }
            }
        }, if (quickEnds == 0) 0L else 250L)
    }

    private fun ready(id: String) {
        if (token != id || stopping || ready) return
        ready = true
        limit(id, silentMs)
        emit(mapOf("token" to id, "ready" to true))
    }
    private fun limit(id: String, delay: Long) {
        timer?.let { handler.removeCallbacks(it) }
        timer = Runnable { stop(id) }.also { handler.postDelayed(it, delay) }
    }

    fun start(id: String, budget: Int, long: Boolean, words: List<String>, complete: (Boolean) -> Unit) {
        if (token != null || !SpeechRecognizer.isRecognitionAvailable(activity)) { complete(false); return }
        token = id
        ready = false
        heard = false
        extended = long
        hints = words
        remainingMs = budget.coerceIn(1, if (long) 300000 else 60000).toLong()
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
            stopping = false
            quickEnds = 0
            timer = Runnable { finish(id, true) }.also { handler.postDelayed(it, 15000) }
            openRound(id)
            complete(true)
        } catch (_: Exception) { finish(id, true); complete(false) }
    }
    private fun openRound(id: String) {
        segmented = false
        ended = false
        roundAt = SystemClock.elapsedRealtime()
        val mine = round
        fun live() = token == id && round == mine
        val instance = SpeechRecognizer.createSpeechRecognizer(activity)
        recognizer = instance
        instance.setRecognitionListener(object : RecognitionListener {
            override fun onReadyForSpeech(params: Bundle?) { if (live()) { unwatch(); ready(id) } }
            override fun onBeginningOfSpeech() {
                if (!live()) return
                unwatch()
                if (ended) { utterance++; ended = false }
                ready(id)
            }
            override fun onRmsChanged(rmsdB: Float) {
                if (!live() || stopping || !ready || !rmsdB.isFinite()) return
                val level = ((rmsdB - 2.0) / 10.0).coerceIn(0.0, 1.0)
                emit(mapOf("token" to id, "level" to level))
            }
            override fun onBufferReceived(buffer: ByteArray?) {}
            override fun onEndOfSpeech() {
                // The result normally follows. Do not wait forever for it.
                if (live() && !stopping) { ended = true; watch(id, lostResultMs) }
            }
            override fun onEvent(eventType: Int, params: Bundle?) {}
            override fun onError(error: Int) {
                if (!live()) return
                when (error) {
                    SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT,
                    SpeechRecognizer.ERROR_CLIENT, SpeechRecognizer.ERROR_RECOGNIZER_BUSY,
                    SpeechRecognizer.ERROR_SERVER, 11 /* ERROR_SERVER_DISCONNECTED */ -> again(id)
                    else -> finish(id, true)
                }
            }
            override fun onPartialResults(results: Bundle?) { if (live()) result(id, results, false) }
            override fun onSegmentResults(segmentResults: Bundle) {
                if (!live()) return
                segmented = true
                result(id, segmentResults, true)
            }
            override fun onEndOfSegmentedSession() {
                if (!live()) return
                again(id)
            }
            override fun onResults(results: Bundle?) {
                if (!live()) return
                // The ordinary final callback is a whole-request result.
                // Never append it to an already delivered segment stream.
                if (!segmented) result(id, results, true)
                again(id)
            }
        })
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, "ja-JP")
            putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
            putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
            // A provider may ignore these hints or provide only one result.
            putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS,
                if (extended) 300000 else 60000)
            if (Build.VERSION.SDK_INT >= 33) {
                if (hints.isNotEmpty()) {
                    putStringArrayListExtra(RecognizerIntent.EXTRA_BIASING_STRINGS, ArrayList(hints))
                }
                putExtra(RecognizerIntent.EXTRA_SEGMENTED_SESSION,
                    RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS)
            }
        }
        if (ready) watch(id, 8000)
        instance.startListening(intent)
    }
    private fun result(id: String, results: Bundle?, isFinal: Boolean) {
        if (token != id) return
        val text = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull() ?: return
        if (text.isBlank()) return
        ready(id)
        if (!heard && !stopping) { heard = true; limit(id, remainingMs) }
        // Dart joins the rounds, and keeps words a recognizer forgets.
        emit(mapOf("token" to id, "piece" to text, "round" to round,
            "utterance" to utterance, "final" to isFinal))
    }
    private fun ending(id: String) {
        if (token != id || stopping) return
        stopping = true
        unwatch()
        emit(mapOf("token" to id, "ending" to true))
        timer?.let { handler.removeCallbacks(it) }
        timer = Runnable { finish(id) }.also { handler.postDelayed(it, 1500) }
    }
    fun stop(id: String) {
        if (token != id) return
        if (pending != null) { val reply = pending; pending = null; finish(id); reply?.invoke(false); return }
        if (stopping) return
        ending(id)
        // Between two rounds there is nothing left to wait for.
        if (recognizer == null) { finish(id); return }
        try { recognizer?.stopListening() } catch (_: Exception) { finish(id, true) }
    }
    fun cancel(id: String) { if (token == id) finish(id) }
    fun interrupt() { token?.let { finish(it, true) } }
    private fun finish(id: String, error: Boolean = false) {
        if (token != id) return
        token = null
        round++
        unwatch()
        timer?.let { handler.removeCallbacks(it) }; timer = null
        val reply = pending; pending = null
        recognizer?.cancel(); recognizer?.destroy(); recognizer = null
        reply?.invoke(false)
        emit(mapOf("token" to id, "done" to true, "error" to error))
    }
}
