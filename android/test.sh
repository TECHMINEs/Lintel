#!/bin/zsh
# Tries the Android app on Android 16's own framework, on any computer with Java and without a phone (Robolectric, about 100 MB more than build.sh fetches).
set -euo pipefail
cd "${0:A:h}/.."; T=${STOREY_TOOLS:-$HOME/.cache/storey-android}; [[ -s $T/android.jar ]] || { echo "Run android/build.sh first."; exit 1; }
[[ -s $T/cs ]] || { curl -fsSL -o $T/cs.part https://github.com/coursier/launchers/raw/master/coursier && mv $T/cs.part $T/cs; }
[[ -s $T/libs.txt ]] || COURSIER_CACHE=$T/libs java -jar $T/cs fetch -q -r central -r google org.robolectric:robolectric:4.16.1 junit:junit:4.13.2 > $T/libs.txt
for p in monitor/1.8.0/monitor-1.8.0 espresso/espresso-idling-resource/3.7.0/espresso-idling-resource-3.7.0; do n=${p:t}; [[ -s $T/$n.jar ]] || { curl -fsSL -o $T/$n.aar https://dl.google.com/dl/android/maven2/androidx/test/$p.aar; unzip -qp $T/$n.aar classes.jar > $T/$n.jar; }; done
work=$(mktemp -d "${TMPDIR:-/tmp}/storey-android-test.XXXXXX"); trap 'rm -rf "${work:?}"' EXIT; app=android/app; libs=""
for j in ${(f)"$(<$T/libs.txt)"} $T/monitor-1.8.0.jar $T/espresso-idling-resource-3.7.0.jar; do [[ $j == *.jar ]] && libs+=":$j"; done
unzip -qo $T/aapt2.jar -d $work/bin; chmod +x $work/bin/aapt2; mkdir -p $work/assets $work/classes $work/set/com/android/tools $work/frame; cp Storey.html $work/assets/
$work/bin/aapt2 compile --dir $app/res -o $work/res.zip
$work/bin/aapt2 link -o $work/app.apk -I $T/android.jar --manifest $app/AndroidManifest.xml -A $work/assets --java $work/names --min-sdk-version 26 --target-sdk-version 36 $work/res.zip
printf 'android_merged_manifest=%s\nandroid_resource_apk=%s\nandroid_merged_assets=%s\nandroid_custom_package=io.github.techmines.storey\n' $PWD/$app/AndroidManifest.xml $work/app.apk $work/assets > $work/set/com/android/tools/test_config.properties
# Robolectric looks for the first edition of the framework by name. This is a later one of the same.
cp $T/android.jar $work/frame/android-all-16-robolectric-13921718.jar
javac -nowarn -Xlint:none -d $work/classes -cp "$T/android.jar$libs" $app/java/io/github/techmines/storey/*.java $work/names/io/github/techmines/storey/R.java android/tools/AppTest.java 2>&1 | grep -v "^Note" || true
java -Xmx3g ${(s: :)"$(for p in lang io util nio net; do printf -- '--add-opens=java.base/java.%s=ALL-UNNAMED ' $p; done)"} -Drobolectric.offline=true -Drobolectric.usePreinstrumentedJars=false -Drobolectric.dependency.dir=$work/frame -cp "$work/classes:$work/set$libs:$T/android.jar" org.junit.runner.JUnitCore io.github.techmines.storey.AppTest 2>&1 | grep -vE "^\s+at (org.junit|java.base|jdk|org.robolectric)" | tail -${LINES_SHOWN:-30}
