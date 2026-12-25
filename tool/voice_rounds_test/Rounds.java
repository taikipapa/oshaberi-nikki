package test.voicerounds;

import android.app.Activity;
import android.os.*;
import android.util.Log;
import com.daitaina.oshaberinikki.VoiceBridge;
import java.util.*;
import kotlin.Unit;

/** Drives the app's real VoiceBridge against the scripted recognizer. */
public class Rounds extends Activity {
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final List<Map<String, Object>> events = new ArrayList<>();
    private VoiceBridge bridge;
    private long began, ended;
    private int failed;

    /** Last piece of every round. The app joins them in Dart. */
    private String text() {
        Map<Object, String> last = new LinkedHashMap<>();
        for (Map<String, Object> e : events) if (e.get("piece") != null) last.put(e.get("round"), (String) e.get("piece"));
        return String.join("", last.values());
    }
    private int count(String key) {
        int n = 0;
        for (Map<String, Object> e : events) if (Boolean.TRUE.equals(e.get(key))) n++;
        return n;
    }
    private void check(String name, boolean ok) {
        if (!ok) failed++;
        Log.i("ROUNDS", (ok ? "ok   " : "FAIL ") + name + " rounds=" + Fake.rounds + " done=" + count("done")
            + " after=" + (ended - began) + " text=" + text());
    }
    private void run(int budget, String[] script) {
        events.clear(); ended = 0; Fake.rounds = 0; Fake.script = script;
        began = SystemClock.elapsedRealtime();
        bridge.start("t" + began, budget, false, List.of(), ok -> Unit.INSTANCE);
    }

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        bridge = new VoiceBridge(this, e -> {
            events.add(new HashMap<>(e));
            if (e.get("done") != null) ended = SystemClock.elapsedRealtime();
            return Unit.INSTANCE;
        });
        bridge.setLostResultMs(3000);
        final String quiet = "50:ready,900:error:7";
        String mode = getIntent().getStringExtra("mode");
        if ("repeat".equals(mode)) {
            for (int i = 0; i < 4; i++) handler.postDelayed(() -> {
                run(60000, new String[] {"50:ready,100:partial:あめ,900:error:7", "50:ready,100:partial:です,900:end"});
                handler.postDelayed(() -> {
                    Log.i("ROUNDS", "REPEAT rounds=" + Fake.rounds + " done=" + count("done") + " text=" + text());
                    bridge.cancel("t" + began);
                }, 7000);
            }, i * 7500L);
            return;
        }
        run(60000, new String[] {quiet, "50:ready,100:partial:今日は,800:end,100:result:今日は公園",
            "50:ready,900:end,50:error:6", "50:ready,100:partial:また明日,60000:end"});
        handler.postDelayed(() -> {
            check("silence keeps listening and joins words", count("done") == 0 && count("ending") == 0
                && count("ready") == 1 && Fake.rounds == 4 && text().equals("今日は公園また明日"));
            bridge.cancel("t" + began);
            check("a tap ends it at once", count("done") == 1 && ended - began < 6100);
            run(1500, new String[] {"50:ready,900:partial:あめ,60000:end"});
        }, 6000);
        handler.postDelayed(() -> {
            check("the time limit counts from the first words", count("done") == 1 && ended - began >= 3700 && ended - began < 4800);
            run(60000, new String[] {"20:ready,20:error:8"});
        }, 11000);
        handler.postDelayed(() -> {
            check("a broken recognizer gives up", count("done") == 1 && count("error") == 1 && Fake.rounds == 4);
            run(60000, new String[] {"50:ready,900:error:2"});
        }, 15000);
        handler.postDelayed(() -> {
            check("no network ends it", count("done") == 1 && count("error") == 1 && Fake.rounds == 1);
            run(60000, new String[] {"50:ready,100:partial:あめ,900:error:7", "50:ready,100:partial:です,900:end"});
        }, 18000);
        handler.postDelayed(() -> {
            // One extra round is a refused start that was retried after 250 ms.
            check("unconfirmed words stay and a missing result is replaced", count("done") == 0
                && Fake.rounds >= 3 && Fake.rounds <= 4 && text().startsWith("あめです"));
            bridge.cancel("t" + began);
            // Google's recognizer stays open and sends only the new sentence.
            run(60000, new String[] {"50:ready,50:begin,100:partial:今日は公園に行った,300:end,1500:begin,100:partial: とても,60000:end"});
        }, 25000);
        handler.postDelayed(() -> {
            Object last = null;
            for (Map<String, Object> e : events) if (e.get("piece") != null) last = e.get("utterance");
            check("a new sentence in the same round is marked", count("done") == 0 && Fake.rounds == 1
                && Integer.valueOf(1).equals(last) && text().equals(" とても"));
            bridge.cancel("t" + began);
            Log.i("ROUNDS", "FINISHED failed=" + failed);
        }, 28000);
    }
}
