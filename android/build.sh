#!/bin/sh
# Build the DCAU app on a Linux host. No Gradle or AndroidX needed.
# PAYLOAD names the dcau.tar.gz to put in the app. Tools can be overridden with
# ANDROID_TOOLS, AAPT2, ANDROID_JAR, BUILD_TOOLS_ZIP (or BUILD_TOOLS for an
# unpacked copy), KEYSTORE and OUT. APP_ID builds a copy that can be installed
# beside the released app.
set -eu
: "${PAYLOAD:?set PAYLOAD to the dcau.tar.gz to include}"
here=$(cd "$(dirname "$0")" && pwd)
tools=${ANDROID_TOOLS:-/home/jron/s21build/tools/android}
aapt2=${AAPT2:-$tools/aapt2}
android_jar=${ANDROID_JAR:-$tools/android.jar}
build_tools_zip=${BUILD_TOOLS_ZIP:-$tools/build-tools_r35.0.1_linux.zip}
out=${OUT:-$here/build/dcau-installer.apk}
keystore=${KEYSTORE:-$HOME/.cache/dcau-installer/debug.keystore}

work=$here/build/work
rm -rf "$work"
mkdir -p "$work/classes" "$work/dex" "$work/gen" "$work/tools" "$work/assets"
mkdir -p "$(dirname "$out")" "$(dirname "$keystore")"

bt=${BUILD_TOOLS:-}
if [ -z "$bt" ]; then
    unzip -q "$build_tools_zip" android-15/lib/apksigner.jar android-15/lib/d8.jar \
        -d "$work/tools"
    bt=$work/tools/android-15
fi

# aapt2 would unpack a name ending in .gz.
cp "$PAYLOAD" "$work/assets/payload.bin"
tar -xzf "$PAYLOAD" -C "$work/assets" launch payload.info
mkdir "$work/assets/script"
cp -r "$here/../script/setup" "$here/../script/manage" "$work/assets/script/"
version=$(sed -n 's/^DCAU_VERSION=//p' "$work/assets/payload.info")
code=$(echo "$version" | awk -F'[.-]' '{ print $1 * 10000 + $2 * 100 + $3 }')

"$aapt2" compile --dir "$here/res" -o "$work/res.zip"
"$aapt2" link -o "$work/unsigned.apk" -I "$android_jar" \
    --manifest "$here/AndroidManifest.xml" "$work/res.zip" \
    --java "$work/gen" -A "$work/assets" -0 bin \
    --version-code "$code" --version-name "$version" \
    ${APP_ID:+--rename-manifest-package "$APP_ID"}

find "$here/src" "$work/gen" -name '*.java' >"$work/sources"
javac -source 8 -target 8 -Xlint:-options -classpath "$android_jar" \
    -d "$work/classes" @"$work/sources"

java -cp "$bt/lib/d8.jar" com.android.tools.r8.D8 \
    --lib "$android_jar" --min-api 26 --output "$work/dex" \
    $(find "$work/classes" -name '*.class')

# Add the code. Android needs stored entries aligned to 4 bytes.
python3 -I - "$work/unsigned.apk" "$work/dex/classes.dex" "$work/aligned.apk" <<'PY'
import sys, zipfile
source, dex, target = sys.argv[1:]
with zipfile.ZipFile(source) as old, zipfile.ZipFile(target, "w") as new:
    def add(name, data, method):
        info = zipfile.ZipInfo(name)
        info.compress_type = method
        if method == zipfile.ZIP_STORED:
            info.extra = bytes(-(new.fp.tell() + 30 + len(name.encode())) % 4)
        new.writestr(info, data)
    for item in old.infolist():
        add(item.filename, old.read(item), item.compress_type)
    with open(dex, "rb") as f:
        add("classes.dex", f.read(), zipfile.ZIP_DEFLATED)
PY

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
