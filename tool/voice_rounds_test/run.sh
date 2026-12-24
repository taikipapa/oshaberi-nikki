#!/bin/bash
# Usage: run.sh <output dir>. Needs one booted emulator (never a real phone).
# Force-stopping the test app makes Android go back to the real recognizer.
# Set voice_recognition_service again before starting it by hand.
set -e
cd "$(dirname "$0")/../.."; OUT=$1; mkdir -p "$OUT/c"
SDK=~/Library/Android/sdk; BT=$SDK/build-tools/36.0.0; AJ=$SDK/platforms/android-36/android.jar
export JAVA_HOME=${JAVA_HOME:-/Applications/Unity/Hub/Editor/6000.4.10f1/PlaybackEngines/AndroidPlayer/OpenJDK}; export PATH=$JAVA_HOME/bin:$PATH
M=~/.gradle/caches/modules-2/files-2.1; V=2.4.20
jar() { find "$M/$1" -name "$2" | head -1; }
STD=$(jar org.jetbrains.kotlin/kotlin-stdlib/$V "kotlin-stdlib-$V.jar")
CP=$(jar org.jetbrains.kotlin/kotlin-compiler-embeddable/$V "*$V.jar"):$STD:$(jar org.jetbrains.kotlin/kotlin-script-runtime/$V "*$V.jar"):$(jar org.jetbrains.kotlin/kotlin-daemon-embeddable/$V "*$V.jar"):$(jar org.jetbrains.kotlin/kotlin-reflect/1.6.10 "*.jar"):$(jar org.jetbrains.kotlinx/kotlinx-coroutines-core-jvm/1.8.0 "*1.8.0.jar"):$(jar org.jetbrains/annotations/13.0 "*13.0.jar")
java -cp "$CP" org.jetbrains.kotlin.cli.jvm.K2JVMCompiler -no-stdlib -no-reflect -jvm-target 17 -cp "$AJ:$STD" -d "$OUT/c" flutter_app/android/app/src/main/kotlin/com/daitaina/oshaberinikki/VoiceBridge.kt
javac -nowarn --release 17 -cp "$AJ:$OUT/c:$STD" -d "$OUT/c" tool/voice_rounds_test/*.java
$BT/d8 --lib "$AJ" --min-api 24 --output "$OUT" $(find "$OUT/c" -name '*.class') "$STD"
$BT/aapt2 link -I "$AJ" --manifest tool/voice_rounds_test/AndroidManifest.xml -o "$OUT/u.apk"; (cd "$OUT"; zip -qj u.apk classes*.dex); $BT/zipalign -f 4 "$OUT/u.apk" "$OUT/a.apk"
[ -f "$OUT/k.jks" ] || keytool -genkeypair -keystore "$OUT/k.jks" -storepass testonly -keypass testonly -alias t -keyalg RSA -validity 30 -dname CN=OfflineTest 2>/dev/null
$BT/apksigner sign --ks "$OUT/k.jks" --ks-pass pass:testonly --out "$OUT/t.apk" "$OUT/a.apk"
adb() { $SDK/platform-tools/adb -e "$@"; }
adb install -r -g "$OUT/t.apk" >/dev/null; adb shell settings put secure voice_recognition_service test.voicerounds/.Fake
adb logcat -c; adb shell am start -W -n test.voicerounds/.Rounds >/dev/null; sleep 27
adb logcat -d -s ROUNDS:I AndroidRuntime:E | tee "$OUT/result.txt"; grep -q "FINISHED failed=0" "$OUT/result.txt"
