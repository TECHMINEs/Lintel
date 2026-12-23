#!/bin/zsh
# Packs the Android app: the signed test APK, source, Gradle wrapper, samples, tests and guide.
#
#   Scripts/package-android.sh [folder]       writes Lintel-Android.zip and its checksum there (dist by default)
#
# Only what is committed goes in. The source is unpacked somewhere else, tested there, and the APK is the one built from that copy.
set -euo pipefail
cd "${0:A:h}/.."; out=${1:-dist}; mkdir -p "$out"; out=${out:A}
[[ -z "$(git status --porcelain)" ]] || { echo "There are changes that aren't committed. Commit them first, so that the zip can be made again."; exit 1; }
work=$(mktemp -d -t lintel-android); trap 'rm -rf "${work:?}"' EXIT
name=Lintel-Android; mkdir "$work/pack" "$work/check"
git archive --format=tar --prefix=$name/ HEAD android Sources/Resources Scripts/exam.py Scripts/package-android.sh VERSION | tar -x -C "$work/pack"
cp "$work/pack/$name/android/INSTALL.md" "$work/pack/$name/android/NOTICES.md" "$work/pack/$name/"
echo "Version $(cat VERSION), $(git rev-parse --short HEAD), packed $(TZ=Asia/Kolkata date '+%d %B %Y %H:%M IST')" > "$work/pack/$name/BUILD.txt"
if grep -rIlE "/Users/[a-z]|BEGIN (RSA|EC|OPENSSH) PRIVATE|[A-Za-z0-9._]+@gmail" "$work/pack/$name" | grep -v "Scripts/package-android.sh"; then echo "The files above hold something private."; exit 1; fi

ditto -c -k --keepParent "$work/pack/$name" "$work/source.zip"; ditto -x -k "$work/source.zip" "$work/check"
cd "$work/check/$name/android"; chmod +x gradlew
echo "Testing the unpacked copy and building the APK from it"
# Gradle fetches about 1 GB the first time, into ~/.gradle or wherever GRADLE_USER_HOME says.
perl -e 'alarm 560; exec @ARGV' ./gradlew --no-daemon --console=plain :core:test :desk:test :apk:test :apk:apk > "$work/build.log" 2>&1 || { grep -E "^e: |FAILED|What went wrong" -A2 "$work/build.log" | head -30; echo "Failed. Nothing was written."; exit 1; }
python3 - <<'P'
import glob, re
n = f = 0
for x in glob.glob('*/build/test-results/test/*.xml'):
    m = re.search(r'<testsuite [^>]*tests="(\d+)"[^>]*failures="(\d+)" errors="(\d+)"', open(x).read()); n += int(m[1]); f += int(m[2]) + int(m[3])
print(f"{n} tests, {f} failed")
P
grep -h "signature checked" "$work/build.log" | sed 's/.*Lintel.apk/Lintel.apk/'
cp apk/build/Lintel.apk "$work/pack/$name/Lintel.apk"
ditto -c -k --sequesterRsrc --keepParent "$work/pack/$name" "$work/$name.zip"
if unzip -l "$work/$name.zip" | grep -E "\.keystore|local\.properties|/build/|\.gradle/"; then echo "Something is packed that shouldn't be."; exit 1; fi
mv "$work/$name.zip" "$out/$name.zip"; cd "$out"; shasum -a 256 $name.zip > $name.zip.sha256
echo "$out/$name.zip, $(du -h $name.zip | cut -f1 | tr -d ' ')"
