# MuseDive for iPhone

**Tell Muse what you want to do. Watch it open apps, tap, swipe and type on your iPhone.**

[![Download on the App Store](https://img.shields.io/badge/App_Store-Download_Free-0D96F6?style=for-the-badge&logo=apple&logoColor=white)](https://apps.apple.com/app/musedive/id6848588987)

**Open-source release 0.1.3 (build 12)** lets you link your own Muse account by scanning a QR code from Muse Pair on Mac or Windows. [Set up MuseDive](#get-started)

[Get started](#get-started) · [Troubleshooting](#troubleshooting) · [Flash an ESP32](https://notef-neighbor.github.io/musedive-iphone/) · [日本語ガイド](README.ja.md) · [Agent tools](docs/API-REFERENCE.md) · [Performance benchmarks](docs/PERFORMANCE.md)

**For developers** · [Unsigned IPA](https://github.com/notef-neighbor/musedive-iphone/releases/download/ios-v0.1.3-build12/MuseDive-unsigned.ipa) · [SHA-256](https://github.com/notef-neighbor/musedive-iphone/releases/download/ios-v0.1.3-build12/MuseDive-unsigned.ipa.sha256) · [Windows test kit ZIP](https://github.com/notef-neighbor/musedive-iphone/releases/download/ios-v0.1.3-build12/MuseDive-Windows-test.zip) · [Windows installation (experimental)](docs/WINDOWS.md)

Sign the IPA before installing it. For a direct install on iPhone, use the App Store button above.

![Concept demo showing the AssistiveTouch button, Muse listening and the cursor moving across the Home Screen to open a ride app](docs/musedive.gif)

*Concept demo · Rendered animation. Follow the cursor as Muse opens the ride app.*

MuseDive connects your iPhone to your own Muse agent. A nearby ESP32 acts as a Bluetooth mouse and keyboard. After pairing, your iPhone and board work without a computer. No jailbreak required.

## Try a first task

1. Power on the paired board. In MuseDive, tap **Prepare and wait** → **Share Entire Screen**. Keep your iPhone unlocked and in portrait orientation.
2. When you see **Waiting for instructions**, open the main Settings screen. From a connected Muse client, ask **“Show me the Battery screen. Leave all settings unchanged.”**
3. Watch the pointer select **Battery**. Check that the Battery page opens, then return to MuseDive and tap **Stop**.

The project has tested Settings, Notes, the App Store, Japanese text and emoji input on an iPhone 14 running iOS 27.2.1. App layouts, permissions and the language of your phone can affect results.

> **Voice availability**
> The floating AssistiveTouch button can run the “Talk to Muse” shortcut. This requires Muse calling for your account. The project recorded a [community gadget calling issue](https://github.com/facebookincubator/muse-gadget-sdk/issues/310) on December 16, 2026. If the in-app voice check fails, use a connected Muse client to send the task.

## Get started

| What you need | Why |
| --- | --- |
| iPhone on iOS 27 or later | Runs MuseDive and shares the screen with your agent |
| ESP32, S3, C3 or C6 with Bluetooth LE | Sends mouse and keyboard input. The team tested an M5Stack CoreS3 |
| Bluetooth-enabled Mac or Windows PC, or a second phone | Links Muse once. Building from source requires Xcode on a Mac. |
| Muse account and [SDK token](https://gadgets.muse.ai/settings/sdk-tokens) | Links your agent. Check the [SDK terms](https://gadgets.muse.ai/sdk-terms) before use |

1. **Prepare your board.** Open the [firmware installer](https://notef-neighbor.github.io/musedive-iphone/) in Chrome or Edge on a computer. Flashing replaces the firmware on the board. Pair it with your iPhone over Bluetooth.
2. **Install MuseDive.** Use the [App Store](https://apps.apple.com/app/musedive/id6848588987) or sign and install the open-source IPA.
3. **Open Muse Pair** on [Mac](https://museearth.ai/download/muse-pair) or [Windows](https://museearth.ai/download/muse-pair-windows). Enter your SDK token. In the Muse app, go to **Settings → Devices** and add the device named by Muse Pair.
4. **Scan the QR code.** In MuseDive on iPhone, choose your computer platform and scan the code displayed by Muse Pair. The code contains account credentials. Keep it private and avoid screenshots.
5. **Finish setup.** Follow the in-app guide to enable AssistiveTouch and connect your board. Then [try a first task](#try-a-first-task).

Mac QR pairing has been tested on an iPhone. Windows pairing and Windows IPA signing are unverified on hardware. To pair with a second phone instead, start Bluetooth pairing in MuseDive and select `MG-ios` in the Muse app on the other phone.

### Optional Mac developer setup

Skip manual pairing if you already scanned the QR code.

1. **Build the iPhone app.** Run these commands on your Mac. Set your Apple team ID and device UDID in the local configuration before building.

   ```sh
   git clone https://github.com/notef-neighbor/musedive-iphone.git
   cd musedive-iphone
   cp -n Config/local.env.example Config/local.env
   # Edit Config/local.env before continuing.
   bash Scripts/device.sh build
   bash Scripts/device.sh install
   ```

2. **Pair manually if needed.** Save your SDK token in a private file outside the repository. Start the pairing helper on the Mac.

   ```sh
   bash Scripts/muse-pair.sh --token-file /path/to/sdk-token --out Config/muse-pairing.json
   ```

   In the Muse app, enable community devices under Settings → Devices → Developer mode. Add `MG-mac`. When pairing finishes, transfer the key to the iPhone.

   ```sh
   bash Scripts/device.sh muse-stage Config/muse-pairing.json
   ```

3. **Finish setup on iPhone.** Follow the in-app checklist. Enable AssistiveTouch, prepare the board and approve full-screen sharing when prompted. For voice control, assign the Muse shortcut to Settings → Accessibility → Touch → AssistiveTouch → Single-Tap.

## Troubleshooting

| Where it stops | What to check |
| --- | --- |
| The Muse app cannot find `MG-mac`, says "needs a firmware update", or drops with "Could not connect" | Keep the pairing helper running on the Mac with its default `name-and-service` advertisement (so both `MG-mac` and the setup service UUID are advertised) and enable **Allow community devices** in the Muse app. If iOS previously saw this Mac under another BLE name, it may briefly list the cached name or the Mac's hostname until Bluetooth refreshes. If the iPhone drops immediately with "Could not connect", open **iPhone Settings → Bluetooth**, forget any stale registration for this Mac, then toggle Bluetooth off/on on both devices and retry. |
| MuseDive is waiting for the board | Check the board’s power and Bluetooth connection to the iPhone. Pairing the board and linking your Muse account are separate steps. |
| Muse reports “iPhone not ready” | Return to MuseDive, tap **Prepare and wait**, and choose **Share Entire Screen**. Wait for the ready message before retrying. |
| The pointer works but voice does not | Finish any ongoing Muse call before running the in-app call check. The check can disconnect a call on another device. If it returns HTTP 404, see [SDK issue #310](https://github.com/facebookincubator/muse-gadget-sdk/issues/310). |

## What your agent can see and do

Muse can request a screenshot and text recognized on the phone. MuseDive sends these to your Muse VM. The latest screenshot can remain there until replaced. Voice requests also go to Muse. The ESP32 receives input commands.

**Stay with the device.** While waiting for instructions, MuseDive can accept actions even when you are silent. It does not block sending messages, payments or deletion. On-screen content can also mislead an agent. Use a test device without sensitive data for your first run.

**To stop control, open MuseDive and tap Stop.** Ending the voice conversation alone can leave the agent active. Read the [security notes](SECURITY.md) before connecting accounts.

## Explore the project

[Architecture](docs/architecture.svg) · [Agent guide](docs/AGENT-GUIDE.md) · [Board protocol](docs/BOARD-PROTOCOL.md) · [Firmware](Firmware/musedive-hid/README.md) · [Japanese setup and troubleshooting](README.ja.md)

Independent community project. No affiliation with or endorsement by Meta, Apple or M5Stack. [Apache 2.0](LICENSE) · [Credits](NOTICE) · [Third-party notices](THIRD_PARTY_NOTICES.md)
