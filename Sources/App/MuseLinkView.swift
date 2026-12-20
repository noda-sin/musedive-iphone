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
    static let windowsPairDownloadURL = URL(string: "https://museearth.ai/download/muse-pair-windows")!
    static let sdkTokensURL = URL(string: "https://gadgets.muse.ai/settings/sdk-tokens")!

    private enum WizardStep: Equatable {
        case chooseMethod
        case macSendLink
        case macScanQR
        case windowsSendLink
        case windowsScanQR
        case secondPhoneBLE
        case pasteJSON
    }

    @ObservedObject var muse: MuseBridge
    /// Waiting or at work: the link may be looked at but not undone or replaced until "止める".
    let busy: Bool
    @Environment(\.dismiss) private var dismiss
    @StateObject private var peripheral = MuseBLEPeripheral()
    @State private var step: WizardStep = .chooseMethod
    @State private var sdkToken = ""
    @State private var pairingJSON = ""
    @State private var problem: String?
    @State private var copiedLink = false
    @State private var showQRScanner = false
    @State private var confirmCall = false
    @State private var confirmForget = false
    @State private var startedUnpaired = false

    var body: some View {
        Group {
            if muse.paired {
                pairedManagementView
            } else {
                unpairedWizardView
            }
        }
        .navigationTitle(muse.paired ? Text("Connect Muse") : Text("Pair with Muse"))
        .navigationBarTitleDisplayMode(.inline)
        .tint(Theme.ink)
        .onAppear {
            startedUnpaired = !muse.paired
            peripheral.onPaired = { record in
                muse.importPairingRecord(record)
            }
        }
        .onDisappear { peripheral.stop() }
        .onChange(of: muse.paired) { _, isPaired in
            if isPaired && startedUnpaired {
                dismiss()
            }
        }
        .sheet(isPresented: $showQRScanner) {
            QRCodeScannerSheet { scanned in
                problem = muse.importPairingJSON(scanned)
                if problem == nil { pairingJSON = "" }
            }
        }
        .confirmationDialog("Once unlinked, Muse cannot use this iPhone until the link details are imported again", isPresented: $confirmForget, titleVisibility: .visible) {
            Button("Unlink", role: .destructive) {
                step = .chooseMethod
                muse.forget()
            }
            Button("Not now", role: .cancel) {}
        }
    }

    // MARK: - Unpaired: 1-page-per-step Wizard

    private var wizardProgressIndex: Int {
        switch step {
        case .chooseMethod: return 0
        case .macSendLink, .windowsSendLink, .secondPhoneBLE, .pasteJSON: return 1
        case .macScanQR, .windowsScanQR: return 2
        }
    }

    private var wizardTotalSteps: Int {
        switch step {
        case .secondPhoneBLE, .pasteJSON: return 2
        default: return 3
        }
    }

    private var unpairedWizardView: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                ForEach(0..<wizardTotalSteps, id: \.self) { idx in
                    Capsule()
                        .fill(idx == wizardProgressIndex ? Theme.hero : (idx < wizardProgressIndex ? Theme.listen : Theme.ink.opacity(0.18)))
                        .frame(height: idx == wizardProgressIndex ? 8 : 6)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    switch step {
                    case .chooseMethod: chooseMethodPage
                    case .macSendLink: macSendLinkPage
                    case .macScanQR: macScanQRPage
                    case .windowsSendLink: windowsSendLinkPage
                    case .windowsScanQR: windowsScanQRPage
                    case .secondPhoneBLE: secondPhonePage
                    case .pasteJSON: pasteJSONPage
                    }
                }
                .padding(24)
            }

            if step != .chooseMethod {
                Divider()
                HStack(spacing: 12) {
                    Button("Back") { goBack() }
                        .buttonStyle(InstrumentKey())
                    Spacer()
                    if let nextTitle = primaryNextLabel {
                        Button { goNext() } label: {
                            Text(nextTitle)
                                .font(.headline)
                                .padding(.vertical, 11)
                                .padding(.horizontal, 20)
                                .foregroundStyle(.white)
                                .background(Theme.hero, in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 14)
                .background(Theme.paper)
            }
        }
        .background(Theme.paper.ignoresSafeArea())
        .foregroundStyle(Theme.ink)
    }

    private var primaryNextLabel: LocalizedStringKey? {
        switch step {
        case .macSendLink, .windowsSendLink: return "I see the QR code"
        default: return nil
        }
    }

    private func goBack() {
        problem = nil
        switch step {
        case .chooseMethod: break
        case .macSendLink, .windowsSendLink, .secondPhoneBLE, .pasteJSON:
            peripheral.stop()
            step = .chooseMethod
        case .macScanQR:
            step = .macSendLink
        case .windowsScanQR:
            step = .windowsSendLink
        }
    }

    private func goNext() {
        problem = nil
        switch step {
        case .macSendLink: step = .macScanQR
        case .windowsSendLink: step = .windowsScanQR
        default: break
        }
    }

    // Page 1: Choose method
    @ViewBuilder private var chooseMethodPage: some View {
        Text("How would you like to pair?")
            .font(.title2.bold())
        Text("Because an iPhone cannot pair with itself over Bluetooth, use a Mac, Windows PC, or a second phone for a one-time 1-minute setup.")
            .font(.subheadline)
            .foregroundStyle(Theme.ink2)

        Button {
            step = .macSendLink
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: "laptopcomputer")
                        .font(.title3)
                        .foregroundStyle(Theme.hero)
                    Text("With a Mac (Recommended)")
                        .font(.headline)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(Theme.ink2)
                }
                Text("Send the Muse Pair app via AirDrop, pair once, and scan the QR code.")
                    .font(.footnote)
                    .foregroundStyle(Theme.ink2)
                    .multilineTextAlignment(.leading)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)

        Button {
            step = .windowsSendLink
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: "desktopcomputer")
                        .font(.title3)
                        .foregroundStyle(Theme.hero)
                    Text("With Windows")
                        .font(.headline)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(Theme.ink2)
                }
                Text("Open Muse Pair on Windows, pair once, and scan the QR code.")
                    .font(.footnote)
                    .foregroundStyle(Theme.ink2)
                    .multilineTextAlignment(.leading)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)

        Button {
            step = .secondPhoneBLE
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: "iphone.gen3")
                        .font(.title3)
                        .foregroundStyle(Theme.listen)
                    Text("With a second phone (No PC)")
                        .font(.headline)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(Theme.ink2)
                }
                Text("Use another iPhone or Android with the official Muse app installed.")
                    .font(.footnote)
                    .foregroundStyle(Theme.ink2)
                    .multilineTextAlignment(.leading)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)

        Button("Already have pairing JSON? Paste it") {
            step = .pasteJSON
        }
        .font(.footnote)
        .foregroundStyle(Theme.ink2)
        .padding(.top, 8)
    }

    // Page 2 (Mac): Share link to Mac
    @ViewBuilder private var macSendLinkPage: some View {
        Text("Pair with Muse Pair on your Mac")
            .font(.title2.bold())
        Text("Send the link below to your Mac (via AirDrop, Mail, or LINE) or open it directly on your Mac. Follow the steps in Muse Pair until the QR code appears, then tap Next.")
            .font(.subheadline)
            .foregroundStyle(Theme.ink2)

        Text(verbatim: "museearth.ai/download/muse-pair")
            .font(Theme.Typography.raw)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
            .textSelection(.enabled)

        ShareLink(item: Self.macPairDownloadURL) {
            Label("Share Mac app link…", systemImage: "square.and.arrow.up")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .foregroundStyle(.white)
                .background(Theme.hero, in: RoundedRectangle(cornerRadius: 14))
        }

        Button {
            UIPasteboard.general.string = Self.macPairDownloadURL.absoluteString
            copiedLink = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { copiedLink = false }
        } label: {
            Text(copiedLink ? "Copied link" : "Copy link instead")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(InstrumentKey())
    }

    // Page 3 (Mac): Scan QR
    @ViewBuilder private var macScanQRPage: some View {
        Text("Scan the QR code on your Mac")
            .font(.title2.bold())
        Text("Point this iPhone's camera at the QR code shown in Muse Pair. MuseDive will link automatically.")
            .font(.subheadline)
            .foregroundStyle(Theme.ink2)

        Button {
            showQRScanner = true
        } label: {
            Label("Open Camera & Scan QR", systemImage: "qrcode.viewfinder")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .foregroundStyle(.white)
                .background(Theme.hero, in: RoundedRectangle(cornerRadius: 14))
        }

        if let problem {
            Text(problem)
                .font(.caption)
                .foregroundStyle(Theme.stop)
        }
    }

    // Page 2 (Windows): Share link to Windows
    @ViewBuilder private var windowsSendLinkPage: some View {
        Text("Pair with Muse Pair on Windows")
            .font(.title2.bold())
        Text("Send the link below to your Windows PC (via Mail or LINE) or open it directly on Windows. Unzip and open Muse Pair, follow the steps until the QR code appears, then tap Next.")
            .font(.subheadline)
            .foregroundStyle(Theme.ink2)

        Text(verbatim: "museearth.ai/download/muse-pair-windows")
            .font(Theme.Typography.raw)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
            .textSelection(.enabled)

        ShareLink(item: Self.windowsPairDownloadURL) {
            Label("Share Windows app link…", systemImage: "square.and.arrow.up")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .foregroundStyle(.white)
                .background(Theme.hero, in: RoundedRectangle(cornerRadius: 14))
        }

        Button {
            UIPasteboard.general.string = Self.windowsPairDownloadURL.absoluteString
            copiedLink = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { copiedLink = false }
        } label: {
            Text(copiedLink ? "Copied link" : "Copy link instead")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(InstrumentKey())
    }

    // Page 3 (Windows): Scan QR
    @ViewBuilder private var windowsScanQRPage: some View {
        Text("Scan the QR code on Windows")
            .font(.title2.bold())
        Text("Point this iPhone's camera at the QR code shown in Muse Pair. MuseDive will link automatically.")
            .font(.subheadline)
            .foregroundStyle(Theme.ink2)

        Button {
            showQRScanner = true
        } label: {
            Label("Open Camera & Scan QR", systemImage: "qrcode.viewfinder")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .foregroundStyle(.white)
                .background(Theme.hero, in: RoundedRectangle(cornerRadius: 14))
        }

        if let problem {
            Text(problem)
                .font(.caption)
                .foregroundStyle(Theme.stop)
        }
    }

    // 2nd phone path: MG-ios BLE peripheral
    @ViewBuilder private var secondPhonePage: some View {
        Text("Pair with a second phone")
            .font(.title2.bold())
        Text("Enter your Muse SDK token (mgst_…) and tap Start. On the other phone's Muse app, enable Allow community devices, select “MG-ios”, and tap “Use current connection”.")
            .font(.subheadline)
            .foregroundStyle(Theme.ink2)

        SecureField("Muse SDK token (mgst_…)", text: $sdkToken)
            .font(Theme.Typography.raw)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding(12)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
            .disabled(peripheral.isRunning)

        if peripheral.isRunning {
            Button("Stop Bluetooth pairing", role: .destructive) { peripheral.stop() }
                .buttonStyle(InstrumentKey())
        } else {
            Button {
                peripheral.start(sdkToken: sdkToken)
            } label: {
                Text("Start Bluetooth pairing (MG-ios)")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .foregroundStyle(.white)
                    .background(
                        sdkToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Theme.socket : Theme.hero,
                        in: RoundedRectangle(cornerRadius: 14)
                    )
            }
            .disabled(sdkToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }

        switch peripheral.phase {
        case .idle: EmptyView()
        case .starting: ProgressView("Starting Bluetooth…")
        case .advertising:
            VStack(alignment: .leading, spacing: 8) {
                ProgressView("Waiting for the Muse app to select MG-ios…")
                if peripheral.showRecoveryHint {
                    Text("If it disconnects right away, open Settings → Bluetooth on the other phone, forget any old entry for this device, toggle Bluetooth off and on, and retry.")
                        .font(.caption)
                        .foregroundStyle(Theme.ink2)
                }
            }
        case .connected:
            ProgressView("Connected. Tap “Use current connection” in the Muse app…")
        case .paired(let nodeId):
            Text("Linked to Muse (\(nodeId)).").font(.footnote).foregroundStyle(Theme.listen)
        case .failed(let message):
            Text(message).font(.caption).foregroundStyle(Theme.stop)
        }
    }

    // Manual JSON paste fallback
    @ViewBuilder private var pasteJSONPage: some View {
        Text("Paste pairing JSON")
            .font(.title2.bold())
        TextEditor(text: $pairingJSON)
            .font(Theme.Typography.raw)
            .frame(minHeight: 140)
            .padding(8)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
        if let problem {
            Text(problem).font(.caption).foregroundStyle(Theme.stop)
        }
        Button {
            problem = muse.importPairingJSON(pairingJSON)
            if problem == nil { pairingJSON = "" }
        } label: {
            Text("Import")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .foregroundStyle(.white)
                .background(
                    pairingJSON.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Theme.socket : Theme.hero,
                    in: RoundedRectangle(cornerRadius: 14)
                )
        }
        .disabled(pairingJSON.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    private func numberedRow(_ number: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(Theme.mono.bold())
                .frame(width: 24, height: 24)
                .foregroundStyle(.white)
                .background(Theme.hero, in: Circle())
            Text(text)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Paired: Status & Management

    private var pairedManagementView: some View {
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
                    Button { muse.connect() } label: { ActionRow("Check the connection") }
                    Button("Unlink…", role: .destructive) { confirmForget = true }
                        .disabled(busy || muse.probingCall)
                } footer: {
                    Text(busy ? String(localized: "Until “Stop” is pressed, the link cannot be undone or replaced.") + "\n" + Self.nameNotice : Self.nameNotice)
                        .foregroundStyle(Theme.ink2)
                }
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
        .scrollContentBackground(.hidden)
        .background(Theme.paper)
    }
}
#endif
