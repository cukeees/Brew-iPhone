"""Brew 0.9 · put Discord Rich Presence into the iPhone build when the Discord Social SDK is available.

  python3 discord_sdk.py fetch <folder>   unpack the SDK download (a GitHub release called "discord-sdk") into Vendor/
  python3 discord_sdk.py apply <spec>     add the SDK, the Discord sign-in link and the Application ID to project.yml / BrewRelease.yml

TestFlight requires an iOS SDK and the application ID. Simulator builds can omit Discord."""
import plistlib, tempfile
import pathlib, re, shutil, subprocess, sys

ROOT = pathlib.Path(__file__).resolve().parent
SDK = ROOT / "Vendor" / "discord_partner_sdk.xcframework"


DEVICE = SDK.with_suffix(".framework")


def device_framework(path):
    if not all((path / f).is_file() for f in (
            "Info.plist", "discord_partner_sdk", "Headers/discordpp.h", "Headers/cdiscord.h")):
        return False
    info = plistlib.loads((path / "Info.plist").read_bytes())
    return info.get("DTPlatformName") == "iphoneos"


def fetch(folder):
    folder = pathlib.Path(folder)
    # Unzip everything (the download may hold more zips inside), keeping framework symlinks intact.
    for _ in range(3):
        for z in list(folder.rglob("*.zip")):
            if z.with_suffix("").exists():
                continue
            out = z.with_suffix("")
            subprocess.run(["unzip", "-q", "-o", str(z), "-d", str(out)], check=True)
    found = [p for p in folder.rglob("discord_partner_sdk.xcframework") if p.is_dir()]
    dest = SDK
    if not found:
        dest = DEVICE
        found = [p for p in folder.rglob(DEVICE.name) if device_framework(p)]
    if not found:
        print("::warning::No supported Discord iOS framework found.")
        return
    SDK.parent.mkdir(exist_ok=True)
    for old in (SDK, DEVICE):
        if old.exists():
            shutil.rmtree(old)
    shutil.copytree(found[0], dest, symlinks=True)
    if dest == DEVICE:
        (dest / "discord_partner_sdk").chmod(0o755)
    print("Discord SDK ready:", dest.name)


def app_id():
    f = ROOT / "DISCORD_APP_ID.txt"
    if not f.exists():
        return ""
    for line in f.read_text().splitlines():
        digits = re.sub(r"\D", "", line)
        if 15 <= len(digits) <= 22:
            return digits
    return ""


def apply(spec):
    spec = pathlib.Path(spec)
    app = app_id()
    # The optional release fetch can succeed without downloading any SDK.
    local = ROOT / "discord_partner_sdk.framework.zip"
    if spec.name == "BrewRelease.yml" and local.is_file():
        print("Using iPhone SDK from repository root:", local.name)
        with tempfile.TemporaryDirectory() as tmp:
            shutil.copy2(local, tmp)
            fetch(tmp)
        if not device_framework(DEVICE):
            raise SystemExit("::error::Expected an iPhone framework inside discord_partner_sdk.framework.zip")
    chosen = SDK if SDK.is_dir() else DEVICE
    if spec.name == "project.yml" and (chosen == DEVICE or not app):
        print("Simulator preview without Discord (no simulator SDK or app ID).")
        return
    if not app:
        raise SystemExit("::error::Missing Discord application ID in DISCORD_APP_ID.txt")
    if chosen == DEVICE and not device_framework(DEVICE):
        raise SystemExit("::error::Missing Discord iPhone SDK. Check the discord-sdk release asset and Actions read permissions.")
    text = spec.read_text()
    head, sep, tail = text.partition("  BrewWidgets:\n")   # the Brew app target comes first

    def put(anchor, extra, after=True):
        nonlocal head
        if head.count(anchor) != 1:
            raise SystemExit(f"discord_sdk.py: can't find {anchor.strip()!r} in {spec}")
        head = head.replace(anchor, anchor + extra if after else extra + anchor)

    put("        UIBackgroundModes: [audio]\n",
        f'        BrewDiscordAppID: "{app}"\n'
        "        LSApplicationQueriesSchemes: [discord]\n"
        "        NSMicrophoneUsageDescription: \"Brew never records you. Discord's sign-in kit includes voice chat, which Brew doesn't use.\"\n")
    put("            CFBundleURLSchemes: [cukeesbrew]\n",
        "          - CFBundleURLName: com.cukees.brew.discord\n"
        f"            CFBundleURLSchemes: [discord-{app}]\n")
    settings = ('        CLANG_CXX_LANGUAGE_STANDARD: "c++17"\n'
                '        CLANG_CXX_LIBRARY: libc++\n')
    if chosen == DEVICE:
        settings += '        FRAMEWORK_SEARCH_PATHS: ["$(inherited)", "$(PROJECT_DIR)/Vendor"]\n'
    put('        SWIFT_VERSION: "5.0"\n', settings)
    dep = f"      - framework: Vendor/{chosen.name}\n        embed: true\n        codeSign: true\n"
    if "    dependencies:\n" in head:
        put("    dependencies:\n", dep)
    else:
        put("    sources: [Sources, Shared]\n", "    dependencies:\n" + dep)
    spec.write_text(head + sep + tail)
    print(f"Discord Rich Presence is in this build (Application ID {app}).")


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] not in ("fetch", "apply"):
        raise SystemExit(__doc__)
    fetch(sys.argv[2]) if sys.argv[1] == "fetch" else apply(sys.argv[2])
