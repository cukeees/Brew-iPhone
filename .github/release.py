"""Starts the version that goes out: shrunk by R8. First with the pretend cukees.com inside, then exactly the release file."""
import glob, os, re, subprocess, sys, time
bad = []; n = 0; os.makedirs("shots/shots", exist_ok=True); PK = "com.cukees.brew"
def sh(c, **k): return subprocess.run(c, shell=True, capture_output=True, text=True, **k).stdout
def shot(name):
    global n; n += 1; open(f"shots/shots/release-{n:02d}-{name}.png", "wb").write(subprocess.run("adb exec-out screencap -p", shell=True, capture_output=True).stdout)
def alive(what):
    log = sh("adb logcat -d -v brief"); m = re.search(r"FATAL EXCEPTION[\s\S]{0,1800}|Fatal signal.{0,200}", log)
    if m or not sh("adb shell pidof " + PK).strip(): bad.append(f"{what}: not running. {m.group(0) if m else ''}"); sh("adb logcat -c"); return False
    return True
def go(where, wait=3): sh(f"adb shell am start -f 0x30000000 -n {PK}/.MainActivity --es demo own --es go {where}"); time.sleep(wait); alive(where)
def dump(): sh("adb shell uiautomator dump /sdcard/u.xml"); return sh("adb shell cat /sdcard/u.xml")
def tap(text, must=True):
    for _ in range(4):
        x = dump()
        for m in re.finditer(r"<node [^>]*>", x):
            t = m.group(0)
            if f'text="{text}"' in t or f'content-desc="{text}"' in t:
                a = list(map(int, re.findall(r"\d+", t.split('bounds="')[1].split('"')[0]))); sh(f"adb shell input tap {(a[0]+a[2])//2} {(a[1]+a[3])//2}"); time.sleep(2); return True
        time.sleep(2)
    if must: bad.append("not found: " + text); shot("MISSING")
    return False
def until(what, f, s=60):
    e = time.time() + s
    while time.time() < e:
        if f(): return True
        time.sleep(1)
    bad.append("never: " + what); shot("TROUBLE"); return False
if len(sys.argv) > 1:   # the file people get: downloaded from cukees.com, as it is
    import hashlib, json
    said = json.loads(sh("curl -s https://cukees.com/api/android")); sh("curl -sL -o site.apk https://cukees.com/download/android"); got = hashlib.sha256(open("site.apk", "rb").read()).hexdigest(); print(said, got)
    if got != said["sha256"]: bad.append("the download isn't the file it should be")
    print(sh("adb install -r site.apk 2>&1")); sh("adb logcat -c"); sh(f"adb shell am start -n {PK}/.MainActivity"); time.sleep(10); tap("Allow", False); alive("the download"); shot("download"); print(sh(f"adb shell dumpsys package {PK} | grep -iE 'versionName|signatures|cukees.com' | head"))
else:
    exec(open(".github/release-build.py").read())
# the real cukees.com, without an account: its three sample songs
if tap("Play the sample collection"):
    until("the real cukees.com answers", lambda: "Made for you" in dump() or "Jump back in" in dump() or "New in Brew" in dump() or "Library" in dump(), 60); time.sleep(4); alive("sample"); shot("sample-home"); tap("Library"); tap("Songs"); time.sleep(3); shot("sample-songs")
    sh("adb shell input tap 400 760"); until("a real song plays", lambda: re.search(r"com.cukees.brew[\s\S]{0,900}state=(PLAYING|3)", sh("adb shell dumpsys media_session")) is not None, 40); time.sleep(6); shot("sample-playing"); sh("adb shell input tap 480 2090"); time.sleep(4); tap("Lyrics", False); time.sleep(6); alive("sample lyrics"); shot("sample-lyrics")
open("shots/log.txt", "w").write(sh("adb logcat -d -v brief")); open("shots/shots/release-result.txt", "w").write("\n".join(bad) or "all fine"); print(bad or "all fine"); sys.exit(1 if bad else 0)
