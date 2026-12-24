package test.voicerounds;

import android.content.Intent;
import android.os.*;
import android.speech.*;
import java.util.*;

/** Scripted recognizer. It never opens a microphone. */
public class Fake extends RecognitionService {
    /** One script per round, the last one repeats. Steps are "delay:action[:text]". */
    static volatile String[] script = {};
    static volatile int rounds;
    private final Handler handler = new Handler(Looper.getMainLooper());

    @Override protected void onStartListening(Intent intent, Callback out) {
        android.util.Log.i("ROUNDS", "start " + (rounds + 1));
        String steps = script[Math.min(rounds++, script.length - 1)];
        long at = 0;
        for (String step : steps.split(",")) {
            String[] part = step.split(":");
            at += Long.parseLong(part[0]);
            handler.postDelayed(() -> {
                try {
                    Bundle words = new Bundle();
                    if (part.length > 2) words.putStringArrayList(
                        SpeechRecognizer.RESULTS_RECOGNITION, new ArrayList<>(List.of(part[2])));
                    switch (part[1]) {
                        case "ready": out.readyForSpeech(new Bundle()); break;
                        case "begin": out.beginningOfSpeech(); break;
                        case "partial": out.partialResults(words); break;
                        case "end": out.endOfSpeech(); break;
                        case "result": out.results(words); break;
                        case "error": out.error(Integer.parseInt(part[2])); break;
                    }
                } catch (RemoteException ignored) {}
            }, at);
        }
    }
    @Override protected void onCancel(Callback out) { android.util.Log.i("ROUNDS", "cancel"); handler.removeCallbacksAndMessages(null); }
    @Override protected void onStopListening(Callback out) {}
}
