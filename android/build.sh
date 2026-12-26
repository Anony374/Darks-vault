#!/bin/bash
set -eu
cd "$(dirname "$0")"
export PATH="$ANDROID_TOOLS:$PATH"
out=$(mktemp -d)
mkdir "$out/classes"
java -jar "$ECJ" -proc:none -8 -classpath "$ANDROID_JAR" -d "$out/classes" Main.java
d8 --min-api 26 --lib "$ANDROID_JAR" --output "$out" "$out/classes/app/codexyl/rollcall/"*.class
aapt package -f -M AndroidManifest.xml -A ../app -S res -I "$ANDROID_JAR" -F "$out/raw.apk"
(cd "$out" && zip -q raw.apk classes.dex)
zipalign -f 4 "$out/raw.apk" "$out/aligned.apk"
apksigner sign --ks "$KEYSTORE" --ks-pass env:STOREPASS --out Rollcall.apk "$out/aligned.apk"
apksigner verify --verbose Rollcall.apk
aapt dump badging Rollcall.apk | head -7
