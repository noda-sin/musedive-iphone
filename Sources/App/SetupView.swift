#if !LAB_PAD
import SwiftUI
import AppIntents

struct SetupActions {
    var openMuseLink, requestPermissions, openAppSettings: () -> Void
    var findBoard: () -> Void = {}
    var openClickTest: () -> Void = {}
    var setUpRest: () -> Void = {}
    var stop: () -> Void = {}
    var finish: () -> Void = {}
}

/// Flat, single-level step-by-step onboarding wizard (no nested screens for Muse pairing).
/// Every page keeps Back + Next/Skip in the exact same bottom bar.
/// While MuseDive sets the phone up by itself, only the run's progress shows:
/// the pilot clicks MuseDive's link to Shortcuts on it, which must be the only one on screen.
struct SetupView: View {
    private enum PairMethod { case mac, windows, secondPhone, json }

    private enum Page: Hashable {
        case museMethod
        case macShareApp
        case macScanQR
        case windowsShareApp
        case windowsScanQR
        case secondPhoneBLE
        case pasteJSON
        case board
        case assistiveTouch
        case permissions
        case roundButton
        case keyboard
    }

    private static let checklistOrder: [SetupProgress.Item] = [
        .muse, .board, .assistiveTouch, .permissions, .roundButton, .keyboard,
    ]

    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var muse: MuseBridge
    let progress: SetupProgress
    var boardName = ""
    @ObservedObject var selfSetup: SelfSetupState
    /// What the session is doing, for the run's progress (the bring-up's hints included).
    var status = ""
    /// The session is at something else (waiting for Muse, a plan), which has to be stopped first.
    var busy = false
    /// Why the last run stopped, when it did.
    var problem: String?
    let actions: SetupActions

    @StateObject private var peripheral = MuseBLEPeripheral()
    @State private var pairMethod: PairMethod = .mac
    @State private var currentIndex = 0
    @State private var initializedStep = false
    @State private var showAllSteps = false
    @State private var copiedLink = false
    @State private var showQRScanner = false
    @State private var sdkToken = ""
    @State private var pairingJSON = ""
    @State private var importProblem: String?

    static var pasteHelp: String {
        let path = SystemPath.japanese ? "設定 › アプリ › そのアプリ › ほかの App からペースト" : "Settings › Apps › the app › Paste from Other Apps"
        return String(localized: "For each app text is pasted into (Notes, LINE and so on), set \(path) to “Allow”.")
    }

    private var pages: [Page] {
        var list: [Page] = [.museMethod]
        switch pairMethod {
        case .mac:
            list += [.macShareApp, .macScanQR]
        case .windows:
            list += [.windowsShareApp, .windowsScanQR]
        case .secondPhone:
            list += [.secondPhoneBLE]
        case .json:
            list += [.pasteJSON]
        }
        list += [.board, .assistiveTouch, .permissions, .roundButton, .keyboard]
        return list
    }

    private var safeIndex: Int {
        min(max(0, currentIndex), pages.count - 1)
    }

    private var currentPage: Page {
        pages[safeIndex]
    }

    var body: some View {
        GeometryReader { bounds in
            Group {
                if selfSetup.running {
                    SelfSetupRunPanel(selfSetup: selfSetup, status: status, stop: actions.stop)
                } else if showAllSteps {
                    checklist
                } else {
                    wizard
                }
            }
            .clipped()
            .overlay(alignment: .bottom) { Color.clear.frame(height: 0).scrollBoundary(Theme.paper) }
            .padding(.bottom, bounds.reservedBottom)
        }
        .background(Theme.paper)
        .navigationTitle(Text("Setup"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !selfSetup.running {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(showAllSteps ? LocalizedStringKey("Step-by-step") : LocalizedStringKey("All steps")) {
                        showAllSteps.toggle()
                    }
                    .font(.footnote.bold())
                }
            }
        }
        .onAppear {
            peripheral.onPaired = { record in
                muse.importPairingRecord(record)
            }
            guard !initializedStep else { return }
            initializedStep = true
            if progress.musePaired {
                if let boardIdx = pages.firstIndex(of: .board) {
                    if !progress.done(.board) { currentIndex = boardIdx }
                    else if !progress.done(.assistiveTouch), let i = pages.firstIndex(of: .assistiveTouch) { currentIndex = i }
                    else if !progress.done(.permissions), let i = pages.firstIndex(of: .permissions) { currentIndex = i }
                    else if !progress.done(.roundButton), let i = pages.firstIndex(of: .roundButton) { currentIndex = i }
                    else if !progress.done(.keyboard), let i = pages.firstIndex(of: .keyboard) { currentIndex = i }
                    else { currentIndex = 0 }
                }
            } else {
                currentIndex = 0
            }
        }
        .onDisappear { peripheral.stop() }
        .sheet(isPresented: $showQRScanner) {
            QRCodeScannerSheet { scanned in
                importProblem = muse.importPairingJSON(scanned)
                if importProblem == nil {
                    pairingJSON = ""
                    advancePastMusePairing()
                }
            }
        }
        .onChange(of: muse.paired) { _, paired in
            if paired && isMusePage(currentPage) {
                advancePastMusePairing()
            }
        }
        .onChange(of: progress.assistiveTouch) { _, ready in
            if ready && currentPage == .assistiveTouch,
               let nextIdx = pages.firstIndex(of: .permissions) {
                currentIndex = nextIdx
            }
        }
    }

    private func isMusePage(_ page: Page) -> Bool {
        switch page {
        case .museMethod, .macShareApp, .macScanQR, .windowsShareApp, .windowsScanQR, .secondPhoneBLE, .pasteJSON:
            return true
        case .board, .assistiveTouch, .permissions, .roundButton, .keyboard:
            return false
        }
    }

    private func advancePastMusePairing() {
        peripheral.stop()
        if let boardIdx = pages.firstIndex(of: .board) {
            currentIndex = boardIdx
        }
    }

    // MARK: - Flat Step-by-Step Wizard

    private var wizard: some View {
        let idx = safeIndex
        let page = pages[idx]
        let isLast = idx == pages.count - 1
        let pageReady = isPageDone(page)

        return VStack(spacing: 0) {
            // Single unified progress bar
            HStack(spacing: 4) {
                ForEach(0..<pages.count, id: \.self) { i in
                    let p = pages[i]
                    let done = isPageDone(p) || i < idx
                    Capsule()
                        .fill(i == idx ? Theme.hero : (done ? Theme.listen : Theme.ink.opacity(0.18)))
                        .frame(height: i == idx ? 7 : 5)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 6)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 14) {
                        FaceView(
                            face: HomeStage.face(for: pageReady || progress.allDone ? .ready : .idle),
                            size: 56,
                            still: true
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 12))

                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Text("Step \(idx + 1) of \(pages.count)")
                                    .font(Theme.mono)
                                    .foregroundStyle(Theme.ink2)
                                if pageReady {
                                    Text("Set")
                                        .font(.caption.bold())
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 2)
                                        .foregroundStyle(Theme.paper)
                                        .background(Theme.listen, in: Capsule())
                                }
                            }
                            Text(pageTitle(for: page))
                                .font(.title3.bold())
                        }
                    }

                    pageBody(for: page)

                    if pageReady && !isMusePage(page) {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(Theme.listen)
                            Text(isLast ? LocalizedStringKey("Everything is ready. Tap Start to return home.") : LocalizedStringKey("This step is ready. Tap Next to continue."))
                                .font(.footnote.bold())
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.listen.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                    }
                }
                .padding(20)
            }

            Divider()

            // Consistent bottom Back + Next/Start bar on EVERY page
            HStack(spacing: 12) {
                Button("Back") {
                    importProblem = nil
                    if currentIndex > 0 {
                        peripheral.stop()
                        currentIndex -= 1
                    }
                }
                .buttonStyle(InstrumentKey())
                .disabled(idx == 0)

                Spacer()

                if isLast {
                    Button {
                        actions.finish()
                        dismiss()
                    } label: {
                        Text("Start")
                            .font(.headline)
                            .frame(minWidth: 132)
                            .padding(.vertical, 11)
                            .padding(.horizontal, 18)
                            .foregroundStyle(.white)
                            .background(Theme.hero, in: RoundedRectangle(cornerRadius: 12))
                    }
                } else {
                    Button {
                        importProblem = nil
                        if page == .museMethod && progress.musePaired {
                            advancePastMusePairing()
                        } else if currentIndex < pages.count - 1 {
                            currentIndex += 1
                        }
                    } label: {
                        let highlight = pageReady || page == .museMethod || page == .macShareApp || page == .windowsShareApp
                        Text(nextButtonLabel(for: page, ready: pageReady))
                            .font(.headline)
                            .frame(minWidth: 132)
                            .padding(.vertical, 11)
                            .padding(.horizontal, 18)
                            .foregroundStyle(highlight ? .white : Theme.ink)
                            .background(highlight ? Theme.hero : Theme.surface, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(highlight ? Color.clear : Theme.ink.opacity(0.18), lineWidth: 1)
                            )
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .background(Theme.paper)
        }
        .foregroundStyle(Theme.ink)
    }

    private func isPageDone(_ page: Page) -> Bool {
        switch page {
        case .museMethod, .macShareApp, .macScanQR, .windowsShareApp, .windowsScanQR, .secondPhoneBLE, .pasteJSON:
            return progress.musePaired
        case .board: return progress.done(.board)
        case .assistiveTouch: return progress.done(.assistiveTouch)
        case .permissions: return progress.done(.permissions)
        case .roundButton: return progress.done(.roundButton)
        case .keyboard: return progress.done(.keyboard)
        }
    }

    private func nextButtonLabel(for page: Page, ready: Bool) -> LocalizedStringKey {
        if ready { return "Next" }
        switch page {
        case .museMethod, .macShareApp, .windowsShareApp:
            return "Next"
        default:
            return "Skip for now"
        }
    }

    private func pageTitle(for page: Page) -> LocalizedStringKey {
        switch page {
        case .museMethod: "Connect Muse"
        case .macShareApp: "Pair with Muse Pair on your Mac"
        case .macScanQR: "Scan the QR code on your Mac"
        case .windowsShareApp: "Pair with Muse Pair on Windows"
        case .windowsScanQR: "Scan the QR code on Windows"
        case .secondPhoneBLE: "Pair with a second phone"
        case .pasteJSON: "Paste pairing JSON"
        case .board: "Connect the board"
        case .assistiveTouch: "Turn on AssistiveTouch"
        case .permissions: "Microphone, notifications and Live Activities"
        case .roundButton: "Make the round button"
        case .keyboard: "Type Japanese without switching apps (recommended)"
        }
    }

    @ViewBuilder
    private func pageBody(for page: Page) -> some View {
        switch page {
        case .museMethod:
            if progress.musePaired {
                Text("Muse is already connected (\(muse.nodeId)). Tap Next to continue.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.ink2)
            } else {
                Text("Because an iPhone cannot pair with itself over Bluetooth, choose how to run the one-time 1-minute pairing, then tap Next.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.ink2)

                methodCard(
                    selected: pairMethod == .mac,
                    icon: "laptopcomputer",
                    title: "With a Mac (Recommended)",
                    subtitle: "Open Muse Pair on your Mac, pair once, and scan the QR code."
                ) { pairMethod = .mac }

                methodCard(
                    selected: pairMethod == .windows,
                    icon: "desktopcomputer",
                    title: "With Windows",
                    subtitle: "Open Muse Pair on Windows, pair once, and scan the QR code."
                ) { pairMethod = .windows }

                methodCard(
                    selected: pairMethod == .secondPhone,
                    icon: "iphone.gen3",
                    title: "With a second phone (No PC)",
                    subtitle: "Use another iPhone or Android with the official Muse app installed."
                ) { pairMethod = .secondPhone }

                methodCard(
                    selected: pairMethod == .json,
                    icon: "doc.text",
                    title: "Paste pairing JSON",
                    subtitle: "Already have pairing JSON? Paste it directly."
                ) { pairMethod = .json }
            }

        case .macShareApp:
            Text("Send the link below to your Mac (via AirDrop, Mail, or LINE) or open it directly on your Mac. Follow the steps in Muse Pair until the QR code appears, then tap Next.")
                .font(.subheadline)
                .foregroundStyle(Theme.ink2)

            Text(verbatim: "museearth.ai/download/muse-pair")
                .font(Theme.Typography.raw)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
                .textSelection(.enabled)

            ShareLink(item: MuseLinkView.macPairDownloadURL) {
                Label("Share Mac app link…", systemImage: "square.and.arrow.up")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .foregroundStyle(.white)
                    .background(Theme.hero, in: RoundedRectangle(cornerRadius: 14))
            }

            Button {
                UIPasteboard.general.string = MuseLinkView.macPairDownloadURL.absoluteString
                copiedLink = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { copiedLink = false }
            } label: {
                Text(copiedLink ? "Copied link" : "Copy link instead")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(InstrumentKey())

        case .macScanQR:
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

            if let importProblem {
                Text(importProblem).font(.caption).foregroundStyle(Theme.stop)
            }

        case .windowsShareApp:
            Text("Send the link below to your Windows PC (via Mail or LINE) or open it directly on Windows. Unzip and open Muse Pair, follow the steps until the QR code appears, then tap Next.")
                .font(.subheadline)
                .foregroundStyle(Theme.ink2)

            Text(verbatim: "museearth.ai/download/muse-pair-windows")
                .font(Theme.Typography.raw)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
                .textSelection(.enabled)

            ShareLink(item: MuseLinkView.windowsPairDownloadURL) {
                Label("Share Windows app link…", systemImage: "square.and.arrow.up")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .foregroundStyle(.white)
                    .background(Theme.hero, in: RoundedRectangle(cornerRadius: 14))
            }

            Button {
                UIPasteboard.general.string = MuseLinkView.windowsPairDownloadURL.absoluteString
                copiedLink = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { copiedLink = false }
            } label: {
                Text(copiedLink ? "Copied link" : "Copy link instead")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(InstrumentKey())

        case .windowsScanQR:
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

            if let importProblem {
                Text(importProblem).font(.caption).foregroundStyle(Theme.stop)
            }

        case .secondPhoneBLE:
            Text("Enter your Muse SDK token (mgst_…) and tap Start. On the other phone's Muse app, enable Allow community devices, select “MG-ios”, and tap “Use current connection”.")
                .font(.subheadline)
                .foregroundStyle(Theme.ink2)

            Link(destination: MuseLinkView.sdkTokensURL) {
                Text("Get SDK token (gadgets.muse.ai) ↗")
                    .font(.footnote.bold())
            }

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

        case .pasteJSON:
            TextEditor(text: $pairingJSON)
                .font(Theme.Typography.raw)
                .frame(minHeight: 140)
                .padding(8)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if let importProblem {
                Text(importProblem).font(.caption).foregroundStyle(Theme.stop)
            }
            Button {
                importProblem = muse.importPairingJSON(pairingJSON)
                if importProblem == nil {
                    pairingJSON = ""
                    advancePastMusePairing()
                }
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

        case .board:
            stepDetail(for: .board)
                .font(.subheadline).foregroundStyle(Theme.ink2)
            VStack(alignment: .leading, spacing: 10) {
                stepControls(for: .board)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .buttonStyle(InstrumentKey()).font(.subheadline.bold())

        case .assistiveTouch:
            stepDetail(for: .assistiveTouch)
                .font(.subheadline).foregroundStyle(Theme.ink2)
            VStack(alignment: .leading, spacing: 10) {
                stepControls(for: .assistiveTouch)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .buttonStyle(InstrumentKey()).font(.subheadline.bold())

        case .permissions:
            stepDetail(for: .permissions)
                .font(.subheadline).foregroundStyle(Theme.ink2)
            VStack(alignment: .leading, spacing: 10) {
                stepControls(for: .permissions)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .buttonStyle(InstrumentKey()).font(.subheadline.bold())

        case .roundButton:
            stepDetail(for: .roundButton)
                .font(.subheadline).foregroundStyle(Theme.ink2)
            VStack(alignment: .leading, spacing: 10) {
                stepControls(for: .roundButton)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .buttonStyle(InstrumentKey()).font(.subheadline.bold())
            SelfSetupModule(progress: progress, selfSetup: selfSetup, busy: busy, problem: problem, start: actions.setUpRest)

        case .keyboard:
            stepDetail(for: .keyboard)
                .font(.subheadline).foregroundStyle(Theme.ink2)
            VStack(alignment: .leading, spacing: 10) {
                stepControls(for: .keyboard)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .buttonStyle(InstrumentKey()).font(.subheadline.bold())
            SelfSetupModule(progress: progress, selfSetup: selfSetup, busy: busy, problem: problem, start: actions.setUpRest)
        }
    }

    private func methodCard(
        selected: Bool,
        icon: String,
        title: LocalizedStringKey,
        subtitle: LocalizedStringKey,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(selected ? Theme.hero : Theme.ink2)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(Theme.ink2)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Theme.hero : Theme.ink.opacity(0.25))
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(selected ? Theme.hero : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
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

    // MARK: - Shared Checklist Helpers

    private func stepTitle(for item: SetupProgress.Item) -> LocalizedStringKey {
        switch item {
        case .muse: "Connect Muse"
        case .board: "Connect the board"
        case .assistiveTouch: "Turn on AssistiveTouch"
        case .permissions: "Microphone, notifications and Live Activities"
        case .roundButton: "Make the round button"
        case .keyboard: "Type Japanese without switching apps (recommended)"
        }
    }

    private func stepDetail(for item: SetupProgress.Item) -> Text {
        switch item {
        case .muse:
            Text("Muse hears what you say and decides what to do on the iPhone.")
        case .board:
            Text("An ESP32 board (Cardputer, Stack-chan, …) running the MuseDive firmware is Muse's hands: it moves the pointer and types. Turn it on and choose it in \(SystemPath.text(.bluetooth)). It gets a ✓ once it has connected.")
        case .assistiveTouch:
            Text("On iPhone the board's pointer only moves while AssistiveTouch is on. Turn on \(SystemPath.text(.assistiveTouch)) and leave “\(SystemPath.name(.dwell))” on the same page off. It gets a ✓ when the click test passes or the pointer moves for Muse.")
        case .permissions:
            Text("Your voice goes to Muse, and one notice tells you when an operation ends. Nothing you say is kept on this iPhone. To talk with the round button, turn on \(SystemPath.text(.appLiveActivities)).")
        case .roundButton:
            Text("With MuseDive's shortcut on AssistiveTouch's \(SystemPath.name(.singleTap)), one press starts talking from any app. It gets a ✓ once MuseDive has set it or it has been used.")
        case .keyboard:
            Text("Muse then types Japanese without going back and forth between apps. In \(SystemPath.text(.appKeyboards)), turn on \(AppName.display) and “Allow Full Access”. \(Self.pasteHelp) It gets a ✓ once used.")
        }
    }

    @ViewBuilder
    private func stepControls(for item: SetupProgress.Item) -> some View {
        switch item {
        case .muse:
            Button(progress.musePaired ? LocalizedStringKey("Check") : LocalizedStringKey("Connect"), action: actions.openMuseLink)
        case .board:
            if !boardName.isEmpty { Text(verbatim: boardName).font(.footnote).foregroundStyle(Theme.ink2) }
            Button("Look for the board", action: actions.findBoard)
        case .assistiveTouch:
            Button("Click test", action: actions.openClickTest)
        case .permissions:
            if progress.microphone == .unknown || progress.notifications == .unknown {
                Button("Allow", action: actions.requestPermissions)
            }
            if progress.microphone == .denied || progress.notifications == .denied || !progress.liveActivities {
                Button("Open Settings", action: actions.openAppSettings)
            }
        case .roundButton:
            VStack(alignment: .leading, spacing: 8) {
                ManualSteps(task: .createShortcut)
                ManualSteps(task: .assignSingleTap)
                Text("It also fits in Control Center: add “Run Shortcut” and choose the same shortcut.")
            }
            .font(.footnote).foregroundStyle(Theme.ink2).frame(maxWidth: .infinity, alignment: .leading)
            ShortcutsLink()
        case .keyboard:
            Button("Open Settings", action: actions.openAppSettings)
        }
    }

    // MARK: - Full Checklist (optional overview)

    private var checklist: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                intro
                SelfSetupModule(progress: progress, selfSetup: selfSetup, busy: busy, problem: problem, start: actions.setUpRest)
                ForEach(Self.checklistOrder, id: \.self) { item in
                    row(item, stepTitle(for: item), stepDetail(for: item)) {
                        stepControls(for: item)
                    }
                }
                Text("When everything is ready, press “Prepare and wait” on the first screen. If something does not work, see Details › Troubleshooting.")
            }
            .padding(16)
        }
        .foregroundStyle(Theme.ink)
    }

    private var intro: some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 16)) : AnyLayout(HStackLayout(spacing: 16))
        return layout {
            FaceView(face: HomeStage.face(for: progress.allDone ? .ready : .idle), size: Theme.Size.setupFace, still: true)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: "setup \(progress.doneCount)/\(progress.total)").font(Theme.mono)
                HStack(spacing: 8) {
                    ForEach(Self.checklistOrder, id: \.self) { item in
                        LED(color: Theme.listen, lit: progress.done(item))
                    }
                }.accessibilityHidden(true)
                Text("\(AppName.full) lets Muse see this iPhone and operate it. Each step gets a ✓ when it is done.")
                    .font(.subheadline)
            }
        }
    }

    private func row<Control: View>(_ item: SetupProgress.Item, _ title: LocalizedStringKey, _ detail: Text,
                                    @ViewBuilder control: () -> Control) -> some View {
        let index = Self.checklistOrder.firstIndex(of: item)!
        let done = progress.done(item)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(verbatim: "0\(index + 1)").font(Theme.mono).padding(.horizontal, 5).padding(.vertical, 2)
                    .foregroundStyle(Theme.paper).background(Theme.ink, in: RoundedRectangle(cornerRadius: 4))
                Text(verbatim: item.tag).font(Theme.mono).lineLimit(1).minimumScaleFactor(0.65).foregroundStyle(Theme.ink2)
                Spacer()
                if done { Text(verbatim: "✓").font(Theme.mono).accessibilityHidden(true) }
                LED(color: Theme.listen, lit: done).accessibilityElement().accessibilityLabel(done ? Text("Set") : Text("Not set"))
            }
            Text(title).font(.headline)
            detail.font(.footnote).foregroundStyle(Theme.ink2)
            VStack(alignment: .trailing) { control() }.frame(maxWidth: .infinity, alignment: .trailing)
                .buttonStyle(InstrumentKey()).font(.subheadline.bold())
        }.module()
    }
}
#endif
