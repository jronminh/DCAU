#!/bin/sh
# Build the DCAU installer APK on a Linux host. No Gradle or AndroidX needed.
# Tools can be overridden with ANDROID_TOOLS, AAPT2, ANDROID_JAR,
# BUILD_TOOLS_ZIP, KEYSTORE and OUT.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
tools=${ANDROID_TOOLS:-/home/jron/s21build/tools/android}
aapt2=${AAPT2:-$tools/aapt2}
android_jar=${ANDROID_JAR:-$tools/android.jar}
build_tools_zip=${BUILD_TOOLS_ZIP:-$tools/build-tools_r35.0.1_linux.zip}
out=${OUT:-$here/build/dcau-installer.apk}
keystore=${KEYSTORE:-$HOME/.cache/dcau-installer/debug.keystore}

work=$here/build/work
rm -rf "$work"
mkdir -p "$work/classes" "$work/dex" "$work/gen" "$work/tools" "$work/res"
mkdir -p "$(dirname "$out")" "$(dirname "$keystore")"

unzip -q "$build_tools_zip" \
    android-15/apksigner android-15/lib/apksigner.jar \
    android-15/zipalign android-15/lib/d8.jar \
    -d "$work/tools"
bt=$work/tools/android-15

"$aapt2" compile --dir "$here/res" -o "$work/res.zip"
"$aapt2" link -o "$work/unsigned.apk" -I "$android_jar" \
    --manifest "$here/AndroidManifest.xml" "$work/res.zip" \
    --java "$work/gen"

find "$here/src" "$work/gen" -name '*.java' >"$work/sources"
javac -source 8 -target 8 -Xlint:-options -classpath "$android_jar" \
    -d "$work/classes" @"$work/sources"

java -cp "$bt/lib/d8.jar" com.android.tools.r8.D8 \
    --lib "$android_jar" --min-api 26 --output "$work/dex" \
    $(find "$work/classes" -name '*.class')

cp "$work/unsigned.apk" "$work/unaligned.apk"
python3 - "$work/unaligned.apk" "$work/dex/classes.dex" <<'PY'
import sys, zipfile
apk, dex = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(apk, "a", zipfile.ZIP_DEFLATED) as z:
    z.write(dex, "classes.dex")
PY

LD_LIBRARY_PATH="$tools${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" \
    "$bt/zipalign" -f 4 "$work/unaligned.apk" "$work/aligned.apk"

if [ ! -f "$keystore" ]; then
    keytool -genkeypair -keystore "$keystore" -storepass android \
        -alias androiddebugkey -keypass android -keyalg RSA -keysize 2048 \
        -validity 10000 -dname 'CN=Android Debug,O=Android,C=US' >/dev/null 2>&1
fi
java -jar "$bt/lib/apksigner.jar" sign \
    --ks "$keystore" --ks-key-alias androiddebugkey \
    --ks-pass pass:android --key-pass pass:android \
    --out "$out" "$work/aligned.apk"
java -jar "$bt/lib/apksigner.jar" verify --print-certs "$out" >/dev/null
echo "Built $out"
