"""Build the per-target Release signing configuration on a temporary macOS runner."""
import datetime
import hashlib
import pathlib
import plistlib
import re
import sys

def load_profile(root, stem, bundle):
    p = plistlib.loads((root / (stem+'.plist')).read_bytes())
    team, uuid = p["TeamIdentifier"][0], p["UUID"]
    if not re.fullmatch("[A-Z0-9]{10}", team) or not re.fullmatch("[A-Fa-f0-9-]{36}", uuid):
        raise ValueError("Invalid Apple team or profile identifier")
    rights = p["Entitlements"]
    if rights["application-identifier"].split(".",1)[-1] != bundle:
        raise ValueError(f"Expected an App Store Connect profile for {bundle}")
    if rights.get("get-task-allow") or p.get("ProvisionsAllDevices") or "ProvisionedDevices" in p or not rights.get("beta-reports-active"):
        raise ValueError(f"{bundle} needs an App Store Connect distribution profile")
    if p["ExpirationDate"] <= datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None):
        raise ValueError(f"Expired profile for {bundle}")
    return team,uuid,{hashlib.sha1(c).hexdigest().upper() for c in p["DeveloperCertificates"]},rights

GROUP = "group.com.cukees.brew"

def groups(project, rights, path, name):
    """Keep the shared App Group (widgets with your music) only if the profile has it; otherwise build without it."""
    if GROUP in rights.get("com.apple.security.application-groups", []):
        return project
    block = "    entitlements:\n      path: " + path + "\n      properties:\n        com.apple.security.application-groups: [" + GROUP + "]\n"
    if project.count(block) != 1:
        raise ValueError("Missing App Group block for " + name)
    print(f"::warning::The {name} profile has no App Group {GROUP}. Building without it: the music widgets will show 'Open Brew'. See BREW-IOS-0.7.1.md, part 4.")
    return project.replace(block, "")

def prepare(root,with_widgets):
    project = pathlib.Path("project.yml").read_text()
    # (1.0.1) the button tests only run in the simulator: they don't belong in the App Store project
    start = project.index("  BrewUITests:\n"); project = project[:start] + project[project.index("\nschemes:",start) + 1:]
    project = project.replace("    test:\n      targets: [BrewUITests]\n","")
    if "BrewUITests" in project:
        raise ValueError("The test target is still in the release project")
    bundle = "com.cukees.brew"
    team,uuid,prints,rights = load_profile(root,"profile",bundle)
    project = groups(project,rights,"Generated/Brew.entitlements","Brew")
    ids = {bundle:uuid}
    if with_widgets:
        widget = bundle + ".widgets"
        widget_team, uid, available, widget_rights = load_profile(root,"widget",widget)
        project = groups(project,widget_rights,"Generated/Widgets.entitlements","Brew Widgets")
        if widget_team != team:
            raise ValueError("Both profiles must belong to the same team")
        prints &= available
        ids[widget] = uid
    else:
        # without widgets: drop the widget target, keep the WebRTC library (live sound, build 27)
        project = project[:project.index("    dependencies:")] + "    dependencies:\n      - package: WebRTC" + project[project.index("\nschemes:"):]
    if not prints:
        raise ValueError("Choose the same Apple Distribution certificate for both profiles")
    for app,profile in ids.items():
        key = "        PRODUCT_BUNDLE_IDENTIFIER: "+app+"\n"
        if project.count(key) != 1:
            raise ValueError(f"Missing project target for {app}")
        project = project.replace(key,key+f'        PROVISIONING_PROFILE_SPECIFIER: "{profile}"\n')
    (root/"team").write_text(team)
    (root/"uuids").write_text("".join(value+"\n" for value in ids.values()))
    (root/"fingerprints").write_text("".join(value+"\n" for value in prints))
    options = dict(method="app-store-connect",destination="export",teamID=team,signingStyle="manual",
        signingCertificate="Apple Distribution",provisioningProfiles=ids,manageAppVersionAndBuildNumber=False,
        testFlightInternalTestingOnly=False)
    (root/"ExportOptions.plist").write_bytes(plistlib.dumps(options))
    pathlib.Path("BrewRelease.yml").write_text(project)

if __name__ == "__main__":
    prepare(pathlib.Path(sys.argv[1]),sys.argv[2] == "true")
