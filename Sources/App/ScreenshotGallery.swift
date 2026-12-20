#if DEBUG && !LAB_PAD
import SwiftUI

struct ScreenshotGallery: View {
    let name: String
    let session: PilotSession
    @State private var activity = TalkActivity()
    private let progress = SetupProgress(musePaired: true, boardSeen: true, assistiveTouch: true,
                                         microphone: .granted, notifications: .unknown, liveActivities: true)

    var body: some View {
        if name.hasPrefix("talk-") {
            TalkStage(snapshot: talk, actions: .init(talk: {}, cancel: {}, stopAll: {}))
        } else if name == "cover" {
            Cover().ignoresSafeArea()
        } else if name == "la-listening" {
            Text(verbatim: "Muse").task {
                if activity.begin() {
                    activity.show(.listening)
                    try? await Task.sleep(for: .milliseconds(1100))
                    activity.level(0.8)
                }
            }
        } else {
            NavigationStack {
                page.navigationBarTitleDisplayMode(.inline)
            }
            .overlay(alignment: .top) {
                if name == "home-result" { FinishToast(ok: true) }
            }
        }
    }

    @ViewBuilder private var page: some View {
        switch name {
        case "setup":
            SetupView(muse: session.muse, progress: progress, selfSetup: session.selfSetup, actions: .init(openMuseLink: {}, requestPermissions: {}, openAppSettings: {}))
        case "details": DetailsView(session: session, progress: progress, route: .constant([]))
        case "muse": MuseLinkView(muse: session.muse, busy: false)
        case "bridge": BridgeView(bridge: session.bridge, busy: false)
        case "plan": PlanEditorView(session: session, route: .constant([]))
        case "click-test": ClickTestView(session: session)
        default:
            HomeStage(snapshot: home, actions: .init(talk: {}, primary: {}, bubble: {}, prepareAgain: {}, openSetup: {}))
        }
    }

    private static var sampleHeard: String { String(localized: "Open the Battery screen") }
    private static var sampleReply: String { String(localized: "Opening the Battery screen") }

    private var home: HomeSnapshot {
        var shot = HomeSnapshot(face: HomeStage.face(for: .idle),
                                talkStatus: TalkController.restingStatus,
                                phaseText: String(localized: "Idle"), note: session.note, bubbleStatus: AgentBubble.restingStatus)
        switch name {
        case "home-first": shot.hint = .museNotPaired
        case "home-failed":
            shot.noteIsProblem = true
            shot.note = PilotSession.pointerMissing
            shot.hint = .assistiveTouchOff
        case "home-preparing":
            shot.active = true
            shot.phaseText = String(localized: "Connecting to the board")
            shot.face = HomeStage.face(for: .preparing(shot.phaseText))
        case "home-ready":
            shot.phaseText = String(localized: "Ready")
            shot.face = HomeStage.face(for: .ready)
            shot.note = String(localized: "Ready")
        case "home-waiting", "home-working", "home-result", "home-bubble":
            shot.active = true
            shot.phaseText = String(localized: "Waiting for instructions")
            shot.expiry = "14:05:30"
            shot.note = PilotSession.waitingNote
            shot.face = HomeStage.face(for: .waiting)
            if name == "home-working" {
                shot.face = .working
                shot.face.ring = 2.0 / 3
                shot.phaseText = String(localized: "Running: \(PilotSession.stepText(2, of: 3))")
                shot.talkStatus = String(localized: "Muse answered")
                shot.heard = Self.sampleHeard
                shot.reply = Self.sampleReply
                shot.note = String(localized: "Muse at work: \(MuseActivity.verb(for: "phone.tap") ?? "")")
            }
            if name == "home-bubble" {
                shot.bubbleActive = true
                shot.bubbleStatus = AgentBubble.floatingStatus
            }
        default: break
        }
        return shot
    }

    private var talk: TalkSnapshot {
        let phase = TalkPhase(rawValue: String(name.dropFirst(5))) ?? .preparing
        let heard = phase == .thinking || phase == .answering ? Self.sampleHeard : ""
        return TalkSnapshot(phase: phase, detail: phase == .preparing ? String(localized: "Checking that the pointer shows") : phase.hint,
                            heard: heard, reply: phase == .answering ? Self.sampleReply : "",
                            level: 0.65, canStopAll: phase != .preparing)
    }

    private struct Cover: UIViewRepresentable {
        func makeUIView(context: Context) -> UIView { PointerCalibrator.makeCover(reached: 2) }
        func updateUIView(_ uiView: UIView, context: Context) {}
    }
}
#endif
