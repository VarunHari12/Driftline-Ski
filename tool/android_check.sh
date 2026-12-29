#!/usr/bin/env bash
# For a fresh, disposable Android emulator, not a personal device.
set -euo pipefail
cd "$(dirname "$0")/.."
test "$(adb shell getprop ro.kernel.qemu | tr -d '\r')" = 1
mkdir -p evidence
adb shell input keyevent 82
adb install -r Driftline-Android-base.apk
adb logcat -c
activity=com.maxkendall.skitracker.MainActivity
adb shell am start -W -n "org.driftline.baker26/$activity" | tee evidence/start.txt
grep -q 'Status: ok' evidence/start.txt
sleep 14
adb shell pidof org.driftline.baker26
adb exec-out screencap -p > evidence/launch.png
adb logcat -d > evidence/start.log
if grep -Eq 'FATAL EXCEPTION|Unhandled Exception|ANR in org.driftline' evidence/start.log; then exit 1;fi
adb install -r smoke.apk
adb logcat -c
adb shell am start -W -n "org.driftline.baker26.smoke/$activity"
for ((i=0;i<100;i++)); do
 sleep 4
 adb logcat -d -s flutter:I > evidence/probe.log
 if grep -Eq 'DRIFT_TEST (PASS|FAILED)' evidence/probe.log;then break;fi
done
sleep 8
adb exec-out screencap -p > evidence/baker.png
grep DRIFT_TEST evidence/probe.log
grep -q 'DRIFT_TEST PASS' evidence/probe.log
