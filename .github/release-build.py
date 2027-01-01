"""The two release builds from this run."""
smoke = [a for a in glob.glob("apk/**/*.apk", recursive=True) if "smoke" in a][0]; rel = [a for a in glob.glob("apk/**/*.apk", recursive=True) if "release" in a][0]
print(sh(f"adb install -r -g '{smoke}' 2>&1")); sh("adb logcat -G 16M; adb logcat -c"); go("Home", 10); until("songs", lambda: "Made for you" in dump() or "Liked Songs" in dump(), 200); shot("home")
go("Library"); tap("Liked Songs"); shot("liked"); tap("Play"); until("plays", lambda: re.search(r"com.cukees.brew[\s\S]{0,900}state=(PLAYING|3)", sh("adb shell dumpsys media_session")) is not None); shot("playing")
sh("adb shell input tap 480 2090"); time.sleep(3); shot("player"); tap("Lyrics", False); time.sleep(2); shot("lyrics"); tap("Close", False)
for p in ["Friends", "Search", "Settings"] + ["full:" + x for x in ["Recap", "Calendar", "Smart", "ImportList", "Computer", "Update", "Clock", "Trash", "Check"]] + ["sheet:news", "game"]: go(p); shot(p.split(":")[-1]); (":" in p or p == "game") and go("close", 1)
go("Friends"); tap("Start a session", False); time.sleep(8); alive("session"); shot("session")
sh("adb shell cmd statusbar expand-notifications"); time.sleep(3); shot("notification"); sh("adb shell cmd statusbar collapse")
sh(f"adb shell am force-stop {PK}"); go("Home", 8); shot("home-again")
sh(f"adb uninstall {PK}"); tools = sorted(glob.glob(os.environ["ANDROID_HOME"] + "/build-tools/*"))[-1]; key = os.path.expanduser("~/t.jks")
sh(f"keytool -genkeypair -keystore {key} -storepass pretend -alias t -keyalg RSA -validity 9 -dname CN=test"); print(subprocess.run(f"{tools}/zipalign -p -f 4 '{rel}' r.apk && {tools}/apksigner sign --ks {key} --ks-pass pass:pretend r.apk && adb install -r -g r.apk", shell=True, capture_output=True, text=True))
sh("adb logcat -c"); sh(f"adb shell am start -n {PK}/.MainActivity --es demo own"); time.sleep(9); alive("the release itself"); x = dump(); shot("release-itself")
if "Sign in" not in x: bad.append("the release itself doesn't show the sign-in page")
