#!/usr/bin/env bash
# Build the POS Thermal Printer Android print-service plugin without Gradle.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}}"
BUILD_TOOLS="${BUILD_TOOLS_VERSION:-35.0.0}"
PLATFORM="${ANDROID_PLATFORM:-android-34}"
BT="$SDK/build-tools/$BUILD_TOOLS"
ANDROID_JAR="$SDK/platforms/$PLATFORM/android.jar"

for tool in aapt2 aidl d8 zipalign apksigner; do
    if [ ! -x "$BT/$tool" ]; then
        echo "Missing build tool: $BT/$tool" >&2
        exit 1
    fi
done
if [ ! -f "$ANDROID_JAR" ]; then
    echo "Missing platform jar: $ANDROID_JAR" >&2
    exit 1
fi

OUT="$SCRIPT_DIR/build"
rm -rf "$OUT"
mkdir -p "$OUT/gen" "$OUT/aidl-gen" "$OUT/classes" "$OUT/dex"

# 1. Compile resources
"$BT/aapt2" compile --dir res -o "$OUT/res.zip"

# 2. Link resources + manifest -> base APK (generates R.java)
"$BT/aapt2" link \
    -o "$OUT/app-unsigned.apk" \
    -I "$ANDROID_JAR" \
    --manifest AndroidManifest.xml \
    --java "$OUT/gen" \
    --min-sdk-version 23 \
    --target-sdk-version 30 \
    "$OUT/res.zip"

# 3. Generate AIDL binder interfaces
for aidl_file in $(find aidl -name '*.aidl'); do
    "$BT/aidl" -I aidl -p "$SDK/platforms/$PLATFORM/framework.aidl" -o "$OUT/aidl-gen" "$aidl_file"
done

# 4. Compile Java
mapfile -d '' JAVA_SOURCES < <(find src "$OUT/gen" "$OUT/aidl-gen" -name '*.java' -print0)
javac \
    -source 1.8 -target 1.8 \
    -Xlint:-options \
    -bootclasspath "$ANDROID_JAR:$BT/core-lambda-stubs.jar" \
    -d "$OUT/classes" \
    "${JAVA_SOURCES[@]}"

# 5. Dex
mapfile -d '' CLASS_FILES < <(find "$OUT/classes" -name '*.class' -print0)
"$BT/d8" --lib "$ANDROID_JAR" --output "$OUT/dex" "${CLASS_FILES[@]}"

# 6. Add classes.dex into APK
(cd "$OUT/dex" && zip -q -j "$OUT/app-unsigned.apk" classes.dex)

# 7. Align
"$BT/zipalign" -f 4 "$OUT/app-unsigned.apk" "$OUT/app-aligned.apk"

# 8. Sign (debug-style keystore kept outside build/ so rebuilds keep the same signature)
KEYSTORE="$SCRIPT_DIR/keystore/posprinter.jks"
mkdir -p "$(dirname "$KEYSTORE")"
if [ ! -f "$KEYSTORE" ]; then
    keytool -genkeypair \
        -keystore "$KEYSTORE" \
        -alias posprinter \
        -keyalg RSA -keysize 2048 -validity 10000 \
        -storepass android -keypass android \
        -dname "CN=Highlink POS Printer, O=Highlink ISGC, C=TZ"
fi
"$BT/apksigner" sign \
    --ks "$KEYSTORE" \
    --ks-key-alias posprinter \
    --ks-pass pass:android \
    --key-pass pass:android \
    --out "$OUT/pos-printer.apk" \
    "$OUT/app-aligned.apk"

"$BT/apksigner" verify --verbose "$OUT/pos-printer.apk" >/dev/null
echo "Built: $OUT/pos-printer.apk"
