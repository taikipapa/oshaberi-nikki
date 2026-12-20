package com.daitaina.oshaberinikki;

import android.app.Activity;
import android.database.sqlite.SQLiteDatabase;
import android.database.sqlite.SQLiteOpenHelper;
import android.os.Bundle;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;
import org.json.JSONObject;

/** Disposable, offline emulator fixture only. Never include in a release. */
public final class Seed extends Activity {
    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        if (getDatabasePath("RKStorage").exists()) throw new IllegalStateException("Not a fresh fixture");
        String mode = getIntent().getStringExtra("mode");
        String day = new SimpleDateFormat("yyyy-MM-dd", Locale.ROOT).format(new Date());
        SQLiteOpenHelper helper = new SQLiteOpenHelper(this, "RKStorage", null, 1) {
            public void onCreate(SQLiteDatabase db) {
                db.execSQL("CREATE TABLE catalystLocalStorage (key TEXT PRIMARY KEY, value TEXT NOT NULL)");
            }
            public void onUpgrade(SQLiteDatabase db, int from, int to) { throw new IllegalStateException(); }
        };
        if ("wal".equals(mode)) helper.setWriteAheadLoggingEnabled(true);
        SQLiteDatabase db = helper.getWritableDatabase();
        db.setMaximumSize(6 * 1024 * 1024);
        try {
            write(db, "diary_" + day, entry(day, 83, "旧版からの引き継ぎ確認🌸"));
            write(db, "diary_2026-01-02", entry("2026-01-02", 0, ""));
            String extra = "missing".equals(mode) ? ",\"2026-01-03\"" : "";
            write(db, "diary_all_ids", "[\"" + day + "\"" +
                    ("unindexed".equals(mode) ? "" : ",\"2026-01-02\"") + extra + "]");
            write(db, "app_settings", "{\"scoreInputMethod\":\"voice\",\"contentInputMethod\":\"manual\","
                    + "\"selectedCharacterId\":\"leon\",\"unlockedCharacterIds\":[\"leon\",\"miria\",\"himari\",\"chiyobaa\"]}");
            write(db, "interstitial_last_date", day);
        } catch (Exception e) { throw new IllegalStateException(e); }
        if (!"wal".equals(mode)) {
            helper.close();
            finish();
        }
    }

    private static String entry(String day, int score, String text) throws Exception {
        String time = day + "T04:00:00.000Z";
        return new JSONObject().put("id", "diary_" + day + "_aabbccd").put("targetDate", day)
                .put("score", score).put("content", text).put("characterId", "leon")
                .put("characterComment", "旧コメント").put("createdAt", time)
                .put("updatedAt", time).toString();
    }

    private static void write(SQLiteDatabase db, String key, String value) {
        db.beginTransaction();
        try {
            db.execSQL("INSERT INTO catalystLocalStorage VALUES (?,?)", new Object[]{key, value});
            db.setTransactionSuccessful();
        } finally { db.endTransaction(); }
    }
}
