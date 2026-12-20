#if !LAB_PAD
import SwiftUI

extension MuseBridge {
    var summaryText: LocalizedStringKey {
        connected ? "Connected" : paired ? "Connects only while waiting or talking" : "Not connected yet"
    }
}

struct MuseLinkView: View {
    static var nameNotice: String { String(localized: "Muse sees this iPhone as “\(MuseBridge.displayName)”.") }
    static let macPairDownloadURL = URL(string: "https://museearth.ai/download/muse-pair")!
    @ObservedObject var muse: MuseBridge
    /// Waiting or at work: the link may be looked at but not undone or replaced until "止める".
    let busy: Bool
    @StateObject private var peripheral = MuseBLEPeripheral()
    @State private var sdkToken = ""
    @State private var pairingJSON = ""
    @State private var problem: String?
    @State private var copiedLink = false
    @State private var showQRScanner = false
    @State private var confirmCall = false
    @State private var confirmForget = false

    var body: some View {
        Form {
            Group {
                Section {
                    Text(muse.summaryText)
                    DisclosureGroup("Details") {
                        Group {
                            Text(muse.status)
                            if !muse.nodeId.isEmpty { Text(verbatim: "Node ID: \(muse.nodeId)") }
                            if !muse.lastCommand.isEmpty { Text("Last command: \(muse.lastCommand)") }
                        }.font(Theme.Typography.raw).foregroundStyle(Theme.ink2)
                    }
                } header: { SectionHeading(code: "01  status", title: "Right now") }
                Section {
                    if muse.paired {
                        Button { muse.connect() } label: { ActionRow("Check the connection") }
                        Group {
                            Button("Unlink…", role: .destructive) { confirmForget = true }
                            DisclosureGroup("Pair again with a Mac (QR)") { macPairSection }
                            DisclosureGroup("Pair again with another phone (MG-ios)") { blePairer }
                            DisclosureGroup("Paste the link details again") { editor }
                        }.disabled(busy || muse.probingCall)
                    } else {
                        macPairSection.disabled(busy)
                        DisclosureGroup("Pair with another phone without a Mac (MG-ios)") { blePairer.disabled(busy) }
                        DisclosureGroup("Paste JSON manually") { editor.disabled(busy) }
                    }
                } header: {
                    if !muse.paired { SectionHeading(code: "02  link", title: "Connect with the Muse app") }
                } footer: { Text(busy ? String(localized: "Until “Stop” is pressed, the link cannot be undone or replaced.") + "\n" + Self.nameNotice : Self.nameNotice).foregroundStyle(Theme.ink2) }
                Section {
                    Button {
                        confirmCall = true
                    } label: {
                        if muse.probingCall { ProgressView("Checking calls…") }
                        else { ActionRow("Check whether Muse calls work") }
                    }
                    .disabled(!muse.paired || busy || muse.probingCall)
                    .confirmationDialog("A call with Muse on another device will be cut off. Check anyway?", isPresented: $confirmCall, titleVisibility: .visible) {
                        Button("Check") { Task { _ = await muse.probeCall() } }
                        Button("Not now", role: .cancel) {}
                    }
                    if let callResult = muse.lastCallProbe { Text(callResult.text).font(.footnote) }
                } header: {
                    SectionHeading(code: "03  call", title: "Calls (trial)")
                } footer: {
                    Text("A call with Muse on another device is cut off. No voice or screen is sent, and the call is hung up as soon as it starts.").foregroundStyle(Theme.ink2)
                }
            }.listRowBackground(Theme.surface)
        }
        .navigationTitle("Connect Muse")
        .tint(Theme.ink).scrollContentBackground(.hidden).background(Theme.paper)
        .onAppear {
            peripheral.onPaired = { record in
                muse.importPairingRecord(record)
            }
        }
        .onDisappear { peripheral.stop() }
        .sheet(isPresented: $showQRScanner) {
            QRCodeScannerSheet { scanned in
                problem = muse.importPairingJSON(scanned)
                if problem == nil { pairingJSON = "" }
            }
        }
        .confirmationDialog("Once unlinked, Muse cannot use this iPhone until the link details are imported again", isPresented: $confirmForget, titleVisibility: .visible) {
            Button("Unlink", role: .destructive) { muse.forget() }
            Button("Not now", role: .cancel) {}
        }
    }

    @ViewBuilder private var macPairSection: some View {
        Text("1. Send the Muse Pair link to your Mac via AirDrop, open Muse Pair, and choose the MuseDive tab.\n2. Pair MG-mac in the iPhone Muse app and tap “Use current connection” (no Wi-Fi password needed).\n3. Scan the QR code shown on your Mac.")
            .font(.footnote)
        ShareLink(item: Self.macPairDownloadURL) {
            ActionRow("Send Mac app link (AirDrop…)")
        }
        Button {
            UIPasteboard.general.string = Self.macPairDownloadURL.absoluteString
            copiedLink = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { copiedLink = false }
        } label: {
            Text(copiedLink ? "Copied Mac app link" : "Copy Mac app link")
        }
        Button {
            showQRScanner = true
        } label: {
            ActionRow("Scan QR code from Mac")
        }
        if let problem {
            Text(problem).font(.caption).foregroundStyle(Theme.caution)
        }
    }

    @ViewBuilder private var blePairer: some View {
        Text("With a second phone (another iPhone or Android), enter your Muse SDK token (mgst_…) and tap Start. In the official Muse app on the other phone, enable Allow community devices, choose MG-ios, and tap “Use current connection” on the Wi-Fi screen (no password needed).")
            .font(.footnote)
        SecureField("Muse SDK token (mgst_…)", text: $sdkToken)
            .font(Theme.Typography.raw)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .disabled(peripheral.isRunning)
        if peripheral.isRunning {
            Button("Stop Bluetooth pairing", role: .destructive) { peripheral.stop() }
        } else {
            Button {
                peripheral.start(sdkToken: sdkToken)
            } label: {
                ActionRow("Start Bluetooth pairing (MG-ios)")
            }
            .disabled(sdkToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        switch peripheral.phase {
        case .idle:
            EmptyView()
        case .starting:
            ProgressView("Starting Bluetooth…")
        case .advertising:
            VStack(alignment: .leading, spacing: 6) {
                ProgressView("Waiting for the Muse app to select MG-ios…")
                if peripheral.showRecoveryHint {
                    Text("If it disconnects right away, open Settings → Bluetooth on the other phone, forget any old entry for this device, toggle Bluetooth off and on, and retry.")
                        .font(.caption)
                        .foregroundStyle(Theme.caution)
                }
            }
        case .connected:
            ProgressView("Connected. Tap “Use current connection” in the Muse app…")
        case .paired(let nodeId):
            Text("Linked to Muse (\(nodeId)).")
                .font(.footnote)
                .foregroundStyle(Theme.ink2)
        case .failed(let message):
            Text(message)
                .font(.caption)
                .foregroundStyle(Theme.caution)
        }
    }

    @ViewBuilder private var editor: some View {
        Text("On a Mac, run Scripts/muse-pair.sh (advertises MG-mac with the setup UUID), choose MG-mac in the iPhone Muse app, and tap “Use current connection” on the Wi-Fi screen (no password needed). If it drops right away, forget this Mac in iPhone Settings → Bluetooth and retry. Paste the saved JSON below.")
            .font(.footnote)
        TextEditor(text: $pairingJSON).font(Theme.Typography.raw).frame(minHeight: 110)
            .textInputAutocapitalization(.never).autocorrectionDisabled()
        if let problem { Text(problem).font(.caption).foregroundStyle(Theme.caution) }
        Button("Import") {
            problem = muse.importPairingJSON(pairingJSON)
            if problem == nil { pairingJSON = "" }
        }.disabled(pairingJSON.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
}
#endif
