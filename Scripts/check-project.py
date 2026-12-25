import re
import plistlib
from pathlib import Path
from xml.etree import ElementTree as ET
root = Path(__file__).resolve().parents[1]
assert plistlib.loads((root/'Config/Info.plist').read_bytes())['UIBackgroundModes'] == ['audio','bluetooth-central','screen-capture']
assert plistlib.loads((root/'Config/ScreenRecording.entitlements').read_bytes())['com.apple.developer.screen-recording']
kb_plist = plistlib.loads((root/'KeyboardExtension/Info.plist').read_bytes())
assert kb_plist['NSExtension']['NSExtensionPointIdentifier'] == 'com.apple.keyboard-service'
assert kb_plist['NSExtension']['NSExtensionAttributes']['RequestsOpenAccess'] is True
assert kb_plist['NSAppTransportSecurity']['NSAllowsLocalNetworking'] is True
project=(root/'AdvPilot.xcodeproj/project.pbxproj').read_text()
for plist in ['Config/Info.plist', 'WidgetExtension/Info.plist']:
    configs = [line for line in project.splitlines() if f'INFOPLIST_FILE = {plist};' in line]
    assert len(configs) == 2 and all('SWIFT_OBJC_BRIDGING_HEADER = Sources/App/MuseBridge.h;' in line for line in configs)
defs=re.findall(r'(?m)^  ([0-9A-F]{24}) =', project)
assert len(defs)==len(set(defs))>15
assert set(re.findall(r'\b[0-9A-F]{24}\b',project)) == set(defs)
# Sources/ is one synchronized folder: every Swift file under it is compiled without a per-file reference.
synced=re.search(r'([0-9A-F]{24}) = \{isa = PBXFileSystemSynchronizedRootGroup;[^}]*path = Sources;', project)
assert synced and f'fileSystemSynchronizedGroups = ({synced.group(1)})' in project
assert list((root/'Sources').rglob('*.swift'))
# Core must stay buildable on macOS for Scripts/test.sh: no UI or device frameworks.
for source in (root/'Sources/Core').glob('*.swift'):
    for line in source.read_text().splitlines():
        m=re.match(r'\s*(?:@preconcurrency\s+)?import\s+(\w+)', line)
        assert not m or m.group(1) in ('Foundation','CoreGraphics','CryptoKit'), f'{source.name}: import {m.group(1)}'
scheme=ET.parse(root/'AdvPilot.xcodeproj/xcshareddata/xcschemes/AdvPilot.xcscheme')
for ref in scheme.iter('BuildableReference'):
    assert ref.attrib['BlueprintIdentifier'] in defs
names = {plistlib.loads((root/p).read_bytes())['CFBundleDisplayName'] for p in ('Config/Info.plist', 'WidgetExtension/Info.plist', 'KeyboardExtension/Info.plist')}
assert names == {'$(ADVPILOT_DISPLAY_NAME)'}, f'display names differ: {names}'
xcconfig = (root/'Config/AdvPilot.xcconfig').read_text()
display = re.search(r'static let defaultDisplay = "([^"]+)"', (root/'Sources/Core/AppName.swift').read_text()).group(1)
assert re.search(r'(?m)^ADVPILOT_DISPLAY_NAME = (.*)$', xcconfig).group(1) == display, 'xcconfig display name != AppName'
assert re.fullmatch(r'[A-Z][A-Za-z0-9]{2,11}', display), display  # Spotlight: typed over HID as ASCII, read back by OCR
# Release bundle IDs come from one prefix (a local xcconfig may set it); the default stays the shipped one, and the
# extensions sit under the app's ID as App Store Connect requires.
assert re.search(r'(?m)^ADVPILOT_BUNDLE_ID_PREFIX = com\.neighbor$', xcconfig)
assert xcconfig.rstrip().endswith('#include? "AdvPilot.local.xcconfig"')
for info, suffix in [('Config/Info.plist', ''), ('KeyboardExtension/Info.plist', '.keyboard'), ('WidgetExtension/Info.plist', '.widgets')]:
    configs = [line for line in project.splitlines() if f'INFOPLIST_FILE = {info};' in line]
    release = [line for line in configs if 'name = Release;' in line]
    assert len(configs) == 2 and len(release) == 1, info
    assert all('baseConfigurationReference = 01AA0000000000000000001A;' in line for line in configs), info
    assert f'PRODUCT_BUNDLE_IDENTIFIER = "$(ADVPILOT_BUNDLE_ID_PREFIX).musedive{suffix}";' in release[0], info
assert 'DEVELOPMENT_TEAM' not in project  # signing team comes from the local xcconfig or the command line
assert project.count('ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;') == 2
# Simulator stand-ins are picked by #if in the sources, so the build settings stay the same for both SDKs.
assert 'EXCLUDED_SOURCE_FILE_NAMES' not in project
assert (root/'Sources/App/Assets.xcassets/AppIcon.appiconset/AppIcon.png').exists()
print('App permissions, synchronized sources, Core imports and scheme: PASS')
# English is the source language and Japanese is kept: every string in every catalog has a Japanese translation with the
# same placeholders. Each extension is its own bundle, so it carries its own catalog.
import json
spec = re.compile(r'%(?:\d+\$)?(@|lld|ld|d|lf|f)')
catalogs = {'Sources/App/Localizable.xcstrings', 'Sources/App/InfoPlist.xcstrings', 'Sources/App/AppShortcuts.xcstrings',
            'WidgetExtension/Localizable.xcstrings', 'KeyboardExtension/Localizable.xcstrings'}
assert {str(p.relative_to(root)) for p in root.glob('**/*.xcstrings') if 'build' not in p.parts} == catalogs
for path in catalogs:
    catalog = json.loads((root/path).read_text())
    assert catalog['sourceLanguage'] == 'en', path
    for key, entry in catalog['strings'].items():
        ja = entry.get('localizations', {}).get('ja', {}).get('stringUnit', {}).get('value', '')
        assert ja.strip(), f'{path}: no Japanese for {key!r}'
        assert sorted(spec.findall(key)) == sorted(spec.findall(ja)), f'{path}: placeholders differ for {key!r}'
        assert '完了' not in ja, f'{path}: {key!r}'  # the owner's rule: 「完了」 never appears in the UI
for plist in ['Config/Info.plist', 'WidgetExtension/Info.plist', 'KeyboardExtension/Info.plist']:
    assert plistlib.loads((root/plist).read_bytes())['CFBundleDevelopmentRegion'] == 'en', plist
def entry(object_id):
    return re.search(r'%s = \{[^}]*\}' % object_id, project).group(0)
for target, folder in [('AgentFlickKeyboard', 'KeyboardExtension'), ('AdvPilotWidgets', 'WidgetExtension')]:
    group = re.search(r'\{isa = PBXGroup; path = %s; children = \(([^)]*)\)' % folder, project).group(1)
    refs = [f for f in re.findall(r'[0-9A-F]{24}', group) if 'path = Localizable.xcstrings;' in entry(f)]
    assert len(refs) == 1, folder
    build = re.search(r'([0-9A-F]{24}) = \{isa = PBXBuildFile; fileRef = %s; \};' % refs[0], project).group(1)
    phases = re.search(r'buildPhases = \(([^)]*)\);[^}]*name = %s;' % target, project).group(1)
    assert any('PBXResourcesBuildPhase' in entry(p) and build in entry(p) for p in re.findall(r'[0-9A-F]{24}', phases)), target
info = plistlib.loads((root/'Config/Info.plist').read_bytes())
usage = {k for k in info if k.endswith('UsageDescription')}
assert usage == set(json.loads((root/'Sources/App/InfoPlist.xcstrings').read_text())['strings']), usage
assert all(info[k].isascii() for k in usage), 'usage descriptions are the English source'
# The library shortcut made from the talk App Shortcut is named after its first phrase; the setup looks for it by name.
intent = (root/'Sources/App/TalkIntent.swift').read_text()
assert re.search(r'phrases: \["Talk to \\\(\.applicationName\)"', intent)
phrases = json.loads((root/'Sources/App/AppShortcuts.xcstrings').read_text())['strings']
assert phrases['Talk to ${applicationName}']['localizations']['ja']['stringUnit']['value'] == '${applicationName}に話しかける'
tasks = (root/'Sources/Core/SetupScript+Tasks.swift').read_text()
assert 'AppName.display + "に話しかける"' in tasks and '"Talk to " + AppName.display' in tasks
# Made by hand from the action, it is named after the intent's title instead.
assert 'static let title: LocalizedStringResource = "Talk to Muse"' in intent and '"Museに話しかける", "Talk to Muse"' in tasks
assert json.loads((root/'Sources/App/Localizable.xcstrings').read_text())['strings']['Talk to Muse']['localizations']['ja']['stringUnit']['value'].replace(' ', '') == 'Museに話しかける'
print('String Catalogs: English source, Japanese for every string: PASS')
