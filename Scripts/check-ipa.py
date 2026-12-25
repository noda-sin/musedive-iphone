"""Validate the device payload before handing it to a signing tool."""
import plistlib
import re
import sys
from pathlib import PurePosixPath
from zipfile import ZipFile

# Usage: check-ipa.py <ipa> [bundle ID prefix]. The prefix is ADVPILOT_BUNDLE_ID_PREFIX (default: the shipped one).
prefix = sys.argv[2] if len(sys.argv) > 2 else "com.neighbor"
if not re.fullmatch(r"[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*", prefix):
    sys.exit("Bad bundle ID prefix")
app_id = prefix + ".musedive"
root = "Payload/AdvPilot.app/"
targets = {
    root: app_id,
    root + "PlugIns/AdvPilotWidgets.appex/": app_id + ".widgets",
    root + "PlugIns/AgentFlickKeyboard.appex/": app_id + ".keyboard",
}
with ZipFile(sys.argv[1]) as archive:
    names = archive.namelist()
    if len(names) != len(set(names)) or archive.testzip():
        sys.exit("Corrupt or duplicate ZIP entries")
    for name in names:
        path = PurePosixPath(name)
        if name != "Payload/" and not name.startswith(root):
            sys.exit("Unexpected payload root")
        if ".." in path.parts or "\\" in name or archive.getinfo(name).is_dir() is False and (
            name.lower().endswith((".mobileprovision", ".p12", ".p8", ".pem", ".xcconfig", ".env", "pairing.json"))
            or archive.getinfo(name).external_attr >> 28 == 10
        ):
            sys.exit("Unsafe or private payload entry")
    display_names = set()
    for folder, identifier in targets.items():
        info = plistlib.loads(archive.read(folder + "Info.plist"))
        if info["CFBundleIdentifier"] != identifier or info["CFBundleSupportedPlatforms"] != ["iPhoneOS"]:
            sys.exit("Unexpected bundle or platform")
        # App Store Connect rejects an extension whose ID is not under the app's.
        if folder != root and not identifier.startswith(targets[root] + "."):
            sys.exit("Extension bundle ID is not under the app's")
        display_names.add(info.get("CFBundleDisplayName"))
        if not archive.getinfo(folder + info["CFBundleExecutable"]).file_size:
            sys.exit("Empty executable")
        print(identifier, info["MinimumOSVersion"])
    # One display name for the app and both extensions, which Spotlight typing (AppName.display) can use.
    if len(display_names) != 1 or not re.fullmatch(r"[A-Z][A-Za-z0-9]{2,11}", next(iter(display_names)) or ""):
        sys.exit("Unexpected display name")
    print("display name", next(iter(display_names)))
