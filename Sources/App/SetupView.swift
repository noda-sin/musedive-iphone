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

/// Step-by-step onboarding wizard (with an optional full-checklist view).
/// While MuseDive sets the phone up by itself, only the run's progress shows:
/// the pilot clicks MuseDive's link to Shortcuts on it, which must be the only one on screen.
struct SetupView: View {
    private static let wizardOrder: [SetupProgress.Item] = [
        .muse, .board, .assistiveTouch, .permissions, .roundButton, .keyboard,
    ]

    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.dismiss) private var dismiss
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

    @State private var currentIndex = 0
    @State private var initializedStep = false
    @State private var showAllSteps = false

    static var pasteHelp: String {
        let path = SystemPath.japanese ? "設定 › アプリ › そのアプリ › ほかの App からペースト" : "Settings › Apps › the app › Paste from Other Apps"
        return String(localized: "For each app text is pasted into (Notes, LINE and so on), set \(path) to “Allow”.")
    }

    private var currentItem: SetupProgress.Item {
        Self.wizardOrder[min(max(0, currentIndex), Self.wizardOrder.count - 1)]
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
            guard !initializedStep else { return }
            initializedStep = true
            if let firstIncomplete = Self.wizardOrder.firstIndex(where: { !progress.done($0) }) {
                currentIndex = firstIncomplete
            } else {
                currentIndex = 0
            }
        }
    }

    // MARK: - Step-by-Step Wizard

    private var wizard: some View {
        let item = currentItem
        let done = progress.done(item)
        let isLast = currentIndex == Self.wizardOrder.count - 1

        return VStack(spacing: 0) {
            stepHeader
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 14) {
                        FaceView(
                            face: HomeStage.face(for: done || progress.allDone ? .ready : .idle),
                            size: 64,
                            still: true
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 14))

                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Text("Step \(currentIndex + 1) of \(Self.wizardOrder.count)")
                                    .font(Theme.mono)
                                    .foregroundStyle(Theme.ink2)
                                if done {
                                    Text("Set")
                                        .font(.caption.bold())
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 2)
                                        .foregroundStyle(Theme.paper)
                                        .background(Theme.listen, in: Capsule())
                                }
                            }
                            Text(stepTitle(for: item))
                                .font(.title3.bold())
                        }
                    }

                    stepDetail(for: item)
                        .font(.subheadline)
                        .foregroundStyle(Theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(alignment: .leading, spacing: 10) {
                        stepControls(for: item)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .buttonStyle(InstrumentKey())
                    .font(.subheadline.bold())

                    if item == .roundButton || item == .keyboard {
                        SelfSetupModule(progress: progress, selfSetup: selfSetup, busy: busy, problem: problem, start: actions.setUpRest)
                    }

                    if done {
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

            HStack(spacing: 12) {
                Button("Back") {
                    if currentIndex > 0 { currentIndex -= 1 }
                }
                .buttonStyle(InstrumentKey())
                .disabled(currentIndex == 0)

                Spacer()

                if isLast {
                    Button {
                        actions.finish()
                        dismiss()
                    } label: {
                        Text("Start")
                            .font(.headline)
                            .frame(minWidth: 130)
                            .padding(.vertical, 10)
                            .padding(.horizontal, 18)
                            .foregroundStyle(.white)
                            .background(Theme.hero, in: RoundedRectangle(cornerRadius: 12))
                    }
                } else {
                    Button {
                        currentIndex += 1
                    } label: {
                        Text(done ? LocalizedStringKey("Next") : LocalizedStringKey("Skip for now"))
                            .font(.headline)
                            .frame(minWidth: 130)
                            .padding(.vertical, 10)
                            .padding(.horizontal, 18)
                            .foregroundStyle(done ? .white : Theme.ink)
                            .background(done ? Theme.hero : Theme.surface, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(done ? Color.clear : Theme.ink.opacity(0.18), lineWidth: 1)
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

    private var stepHeader: some View {
        HStack(spacing: 6) {
            ForEach(Array(Self.wizardOrder.enumerated()), id: \.offset) { idx, item in
                let done = progress.done(item)
                let isCurrent = idx == currentIndex
                Button {
                    currentIndex = idx
                } label: {
                    Capsule()
                        .fill(isCurrent ? Theme.hero : (done ? Theme.listen : Theme.ink.opacity(0.18)))
                        .frame(height: isCurrent ? 8 : 6)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(stepTitle(for: item))
            }
        }
    }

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
                ForEach(Self.wizardOrder, id: \.self) { item in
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
                    ForEach(Self.wizardOrder, id: \.self) { item in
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
        let index = Self.wizardOrder.firstIndex(of: item)!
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
