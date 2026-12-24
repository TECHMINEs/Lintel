#!/bin/zsh
# Builds Storey for Android phones and tablets (Android 8 or later), and a zip that can be downloaded onto the phone.
#
#   android/build.sh [folder]       into dist/ by default
#
# It needs Java 17 or later and four free, open source parts, which it fetches once into STOREY_TOOLS (default: ~/.cache/storey-android, about 230 MB):
# Google's aapt2 for the resources, R8 for the code and apksig for the signature, and Android 16's own framework, built by Robolectric.
# The key that signs the app is made once and kept outside the project, in ~/.storey. Android replaces an app only by one with the same key, so keep it:
# whoever loses it has to take the app off every phone, with its projects, before a new one can go on.
set -euo pipefail
cd "${0:A:h}/.."; out=${1:-dist}; mkdir -p "$out"; out=${out:A}; T=${STOREY_TOOLS:-$HOME/.cache/storey-android}; mkdir -p "$T"
G=https://dl.google.com/dl/android/maven2/com/android/tools; system=osx; [[ $(uname) == Linux ]] && system=linux
fetch() { [[ -s "$T/$1" ]] || { echo "Fetching $1"; curl -fsSL --retry 4 -o "$T/$1.part" "$2" && mv "$T/$1.part" "$T/$1"; }; }
fetch apksig.jar $G/build/apksig/9.5.3/apksig-9.5.3.jar; fetch r8.jar $G/r8/9.6.3/r8-9.6.3.jar; fetch aapt2.jar $G/build/aapt2/9.5.3-16666295/aapt2-9.5.3-16666295-$system.jar
fetch android.jar https://repo1.maven.org/maven2/org/robolectric/android-all/16-robolectric-13921718-2/android-all-16-robolectric-13921718-2.jar
work=$(mktemp -d "${TMPDIR:-/tmp}/storey-android.XXXXXX"); trap 'rm -rf "${work:?}"' EXIT; app=android/app; version=$(sed -n 's/^  "version": "\(.*\)",$/\1/p' planner/package.json); code=$(git rev-list --count HEAD)
unzip -qo "$T/aapt2.jar" -d "$work/bin"; chmod +x "$work/bin/aapt2"
# The rules of the library of projects, before anything is built on them.
mkdir "$work/test" "$work/classes" "$work/dex" "$work/assets"; javac -d "$work/test" $app/java/io/github/techmines/storey/Shelf.java android/tools/ShelfTest.java; java -cp "$work/test" io.github.techmines.storey.ShelfTest
cp Storey.html docs/licences/pdfjs.txt "$work/assets/"
"$work/bin/aapt2" compile --dir $app/res -o "$work/res.zip"
"$work/bin/aapt2" link -o "$work/app.apk" -I "$T/android.jar" --manifest $app/AndroidManifest.xml -A "$work/assets" --java "$work/names" --min-sdk-version 26 --target-sdk-version 36 --version-code $code --version-name $version ${STOREY_DEBUG:+--debug-mode} "$work/res.zip"
javac -nowarn -Xlint:-options -source 17 -target 17 -cp "$T/android.jar" -d "$work/classes" $app/java/io/github/techmines/storey/*.java "$work"/names/io/github/techmines/storey/R.java 2>&1 | grep -v "^Note:" || true
java -cp "$T/r8.jar" com.android.tools.r8.D8 --release --min-api 26 --lib "$T/android.jar" --output "$work/dex" "$work"/classes/io/github/techmines/storey/*.class
(cd "$work/dex" && zip -q "$work/app.apk" classes.dex)
K=${STOREY_KEYS:-$HOME/.storey}
if [[ ! -s "$K/android.keystore" ]]; then
  mkdir -p "$K"; chmod 700 "$K"; (umask 077; LC_ALL=C tr -dc 'A-Za-z0-9' < /dev/urandom | head -c 32 > "$K/android.word") || true
  WORD=$(cat "$K/android.word") keytool -genkeypair -keystore "$K/android.keystore" -storepass:env WORD -keypass:env WORD -alias storey -keyalg RSA -keysize 3072 -validity 12000 -dname "CN=Storey" 2>/dev/null; chmod 600 "$K"/*; echo "A new key lies in $K. Keep it."
fi
java -cp "$T/apksig.jar" android/tools/Sign.java "$work/app.apk" "$work/Storey.apk" "$K/android.keystore" "$K/android.word"
mkdir "$work/zip"; cp "$work/Storey.apk" "$work/zip/"; cp "android/How to install.txt" "$work/zip/"; (cd "$work/zip" && zip -q "$work/Storey-Android.zip" *)
mv -f "$work/Storey.apk" "$work/Storey-Android.zip" "$out/"; echo "Built $out/Storey.apk $version ($code), $(( $(stat -f %z "$out/Storey.apk" 2>/dev/null || stat -c %s "$out/Storey.apk") / 1024 )) KB, and $out/Storey-Android.zip"
