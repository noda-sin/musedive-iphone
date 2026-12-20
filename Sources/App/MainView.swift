#if !LAB_PAD
import SwiftUI

enum HomeRoute: Hashable { case details, setup, clickTest, museLink, bridge, planEditor }

@MainActor
struct MainView: View {
    @ObservedObject var session: PilotSession
    @ObservedObject private var link: AdvLink
    @ObservedObject private var muse: MuseBridge
    @ObservedObject private var keyboard: KeyboardBridgeServer
    @ObservedObject private var talker: TalkController
    @ObservedObject private var bubble: AgentBubble
    @ObservedObject private var selfSetup: SelfSetupState
    @ObservedObject private var showAgent = ShowAgentRequests.shared
    @StateObject private var watcher = SetupWatcher()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(SetupProgress.Key.seen) private var seen = false
    @AppStorage(SetupProgress.Key.roundButtonUsed) private var roundButtonUsed = false
    @AppStorage(SetupProgress.Key.pointerSeen) private var pointerSeen = false
    @State private var route: [HomeRoute] = []
    @State private var launched = false
    @State private var setupRefreshPending = false

    init(session: PilotSession) {
        self.session = session
        MuseDisplay.shared.session = session
        link = session.link
        muse = session.muse
        keyboard = session.keyboard
        talker = session.talker
        bubble = session.bubble
        selfSetup = session.selfSetup
    }

    private var active: Bool { session.phase != .idle && session.phase != .ready }

    var body: some View {
        NavigationStack(path: $route) {
            HomeStage(snapshot: snapshot, actions: actions)
                .navigationDestination(for: HomeRoute.self, destination: destination)
        }
        .overlay(alignment: .bottomTrailing) {
            if bubble.active {
                AgentBubbleView(bubble: bubble)
                    .frame(width: 120, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .padding(12)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityHidden(talker.state != .idle)
        .overlay {
            if talker.state != .idle {
                TalkView(session: session, talker: talker).transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : Theme.fade, value: talker.state != .idle)
        .overlay(alignment: .top) {
            if FinishNotice.showsToast(foreground: scenePhase == .active, screenBusy: session.workSignal.screenBusy,
                                       phase: talker.state) {
                let overlay = session.workSignal.overlay
                ZStack {
                    if case .result(let ok) = overlay {
                        FinishToast(ok: ok, reply: session.workSignal.finishReply)
                            .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                    }
                }
                .animation(Theme.fade, value: overlay)
            }
        }
        .onChange(of: scenePhase == .active && showAgent.pending, initial: true) { _, requested in
            guard requested else { return }
            showAgent.pending = false
            guard AgentBubble.offered else { return }
            Task { await bubble.show() }
        }
        .onChange(of: [muse.paired, link.hid, keyboard.extensionSeen], initial: true) { _, _ in
            watcher.update(paired: muse.paired, hid: link.hid, keyboard: keyboard.extensionSeen)
        }
        .onChange(of: roundButtonUsed) { refreshSetup() }
        .onChange(of: pointerSeen) { refreshSetup() }
        .onChange(of: selfSetup.running) {
            // The run clicks the link to Shortcuts on the setup screen, so that screen is up while it runs.
            if selfSetup.running, route.last != .setup { route = [.setup] }
            if !selfSetup.running { refreshSetup() }
        }
        .onChange(of: scenePhase) { if scenePhase == .active { refreshSetup() } }
        .onReceive(NotificationCenter.default.publisher(for: UIAccessibility.assistiveTouchStatusDidChangeNotification)) { _ in
            pointerSeen = false
            refreshSetup()
        }
        .onAppear {
            guard !launched else { return }
            launched = true
            refreshSetup()
            watcher.update(paired: muse.paired, hid: link.hid, keyboard: keyboard.extensionSeen)
            let env = ProcessInfo.processInfo.environment
            let automated = env["ADVPILOT_AUTORUN"] != nil || env["ADVPILOT_GALLERY"] != nil
            if watcher.progress.shouldOpenOnLaunch(seen: seen, automated: automated) { route = [.setup] }
        }
    }

    /// Not while the pilot reads the screen: the setup row and the home hint would change under it.
    private func refreshSetup() {
        guard session.screenInUse else { watcher.refresh(); return }
        guard !setupRefreshPending else { return }
        setupRefreshPending = true
        Task {
            while session.screenInUse { try? await Task.sleep(for: .milliseconds(500)) }
            setupRefreshPending = false
            watcher.refresh()
        }
    }

    @ViewBuilder private func destination(_ page: HomeRoute) -> some View {
        switch page {
        case .details: DetailsView(session: session, progress: watcher.progress, route: $route)
        case .setup:
            SetupView(muse: muse, progress: watcher.progress, boardName: link.boardName, selfSetup: selfSetup,
                      status: selfSetup.running ? phaseText : "", busy: session.busy && !selfSetup.running,
                      problem: session.noteIsProblem ? session.note : nil,
                      actions: .init(openMuseLink: { route.append(.museLink) }, requestPermissions: watcher.requestPermissions,
                                     openAppSettings: SetupWatcher.openSettings, findBoard: { link.find() },
                                     openClickTest: { route.append(.clickTest) },
                                     setUpRest: { session.setUpByItself() }, stop: { session.stop() },
                                     finish: { seen = true }))
        case .clickTest: ClickTestView(session: session)
        case .museLink: MuseLinkView(muse: muse, busy: active)
        case .bridge: BridgeView(bridge: session.bridge, busy: active)
        case .planEditor: PlanEditorView(session: session, route: $route)
        }
    }

    private var snapshot: HomeSnapshot {
        HomeSnapshot(face: session.displayFace, talkStatus: talker.status,
                     heard: talker.heard, reply: talker.reply, phaseText: phaseText, note: session.note,
                     noteIsProblem: session.noteIsProblem, bridgeProblem: session.bridgeProblem,
                     hint: session.phase == .idle ? watcher.progress.homeHint : nil,
                     bubbleActive: bubble.active, bubbleStatus: bubble.status,
                     showPrepareAgain: bubble.active && !talker.preparedHere && !session.busy, active: active,
                     expiry: session.phase == .waiting ? session.waitEnds?.formatted(date: .omitted, time: .standard) : nil)
    }

    private var actions: HomeActions {
        HomeActions(talk: { talker.talk() }, primary: {
            if active { session.stop() } else {
                Task {
                    await FinishNotifier.shared.askIfNeeded()
                    session.prepareAndWait()
                }
            }
        }, bubble: {
            if bubble.active { bubble.hide() } else {
                Task {
                    await FinishNotifier.shared.askIfNeeded()
                    await bubble.show()
                }
            }
        }, prepareAgain: { Task { await bubble.prepareAgain() } }, openSetup: { route.append(.setup) }, details: { route.append(.details) })
    }

    private var phaseText: String {
        switch session.phase {
        case .idle: String(localized: "Idle")
        case .preparing(let what): what
        case .ready: String(localized: "Ready")
        case .waiting:
            String(localized: "Waiting for instructions")
        case .running(let what): String(localized: "Running: \(what)")
        }
    }
}
#endif
