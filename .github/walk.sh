#!/bin/bash
mkdir -p shots
adb install -r -g "$(find apk -name 'app-debug.apk' | head -1)" && adb install -r -g "$(find apk -name '*androidTest*.apk' | head -1)"
adb logcat -c
adb shell am instrument -w -e who "$1" com.cukees.brew.test/androidx.test.runner.AndroidJUnitRunner | tee shots/test.txt
adb logcat -d -v brief > shots/log.txt
adb pull /sdcard/Android/data/com.cukees.brew/files/shots shots/ || true
grep -A30 "FATAL EXCEPTION" shots/log.txt | head -80
grep -q "^OK (" shots/test.txt
