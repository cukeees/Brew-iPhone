#!/bin/bash
mkdir -p shots
adb install -r -g "$(find apk -name 'app-debug.apk' | head -1)" && adb install -r -g "$(find apk -name '*androidTest*.apk' | head -1)"
adb logcat -c; adb logcat -G 16M
for t in $2; do adb shell am instrument -w -e who "$1" -e class "com.cukees.brew.WalkTest#$t" com.cukees.brew.test/androidx.test.runner.AndroidJUnitRunner | tee -a shots/test.txt; done
adb logcat -d -v brief > shots/log.txt
adb pull /sdcard/Android/data/com.cukees.brew/files/shots shots/ || true
grep -A40 "FATAL EXCEPTION\|Fatal signal" shots/log.txt | head -120
[ "$(grep -c "^OK (" shots/test.txt)" = "$(echo $2 | wc -w)" ]
