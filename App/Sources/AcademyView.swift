// SPDX-License-Identifier: GPL-3.0-or-later
import KymataCore
import SwiftUI

struct AcademyView: View {
    @Environment(OperatorSettings.self) private var settings
    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                NavigationLink { PracticeView() } label: {
                    HStack(spacing: 16) {
                        Image(systemName: "dot.radiowaves.forward").font(.largeTitle).foregroundStyle(Color.foam)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Practice contact").font(.title3.bold())
                            Text("Make a full contact with a simulated station, from CQ to 73.").font(.subheadline).foregroundStyle(.white.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.forward")
                    }
                    .multilineTextAlignment(.leading).foregroundStyle(.white).padding(18)
                    .background(Color.abyss, in: .rect(cornerRadius: 26, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Color.midAegean.opacity(0.6)) }
                }
                .buttonStyle(.plain).accessibilityIdentifier("practice-link")

                VStack(spacing: 10) {
                    SectionTitle("Lessons")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12)], spacing: 12) {
                        ForEach(Lesson.all) { lesson in
                            NavigationLink { LessonView(lesson: lesson) } label: { row(lesson) }
                                .buttonStyle(.plain).accessibilityIdentifier("lesson-\(lesson.id)")
                        }
                    }
                }
                CQCard()
                PhoneticCard()
            }
            .padding(20).frame(maxWidth: 900).frame(maxWidth: .infinity)
        }
        .screen().navigationTitle("Academy").navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
    }
    private func row(_ lesson: Lesson) -> some View {
        let done = settings.values.finishedLessons.contains(lesson.id)
        return HStack(spacing: 14) {
            Image(systemName: lesson.symbol).font(.title3).foregroundStyle(Color.accent).frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(lesson.title).font(.body.weight(.semibold)).foregroundStyle(Color.ink)
                Text(lesson.summary).font(.subheadline).foregroundStyle(Color.inkSoft).fixedSize(horizontal: false, vertical: true)
            }.multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: done ? "checkmark.circle.fill" : "chevron.forward").foregroundStyle(done ? Color.accent : Color.inkSoft)
                .accessibilityLabel(done ? Text("Finished") : Text(verbatim: ""))
        }
        .frame(minHeight: 48).card(padding: 14)
    }
}

struct LessonView: View {
    let lesson: Lesson
    @Environment(OperatorSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0
    @State private var choice: Int?
    private var isQuiz: Bool { page == lesson.steps.count }
    private var passed: Bool { choice == lesson.quiz.answer }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ProgressView(value: Double(page + 1), total: Double(lesson.steps.count + 1)).tint(.midAegean)
                    .accessibilityLabel(Text("Step \(page + 1) of \(lesson.steps.count + 1)"))
                if isQuiz { quiz } else {
                    let step = lesson.steps[page]
                    VStack(alignment: .leading, spacing: 14) {
                        Image(systemName: step.symbol).font(.system(.largeTitle, weight: .medium)).foregroundStyle(Color.accent)
                        Text(step.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        Text(step.body).font(.body).lineSpacing(3)
                    }
                    .foregroundStyle(Color.ink).card(padding: 22)
                }
            }
            .padding(20).frame(maxWidth: 640).frame(maxWidth: .infinity)
        }
        .screen()
        .safeAreaBar(edge: .bottom) {
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    // Always in place, so that Next never moves under a finger.
                    Button("Back") { page -= 1; choice = nil }.buttonStyle(.glass).disabled(page == 0).accessibilityIdentifier("lesson-back")
                    Button(isQuiz ? "Finish" : "Next") {
                        if isQuiz { settings.values.finishedLessons.insert(lesson.id); Haptics.success(); dismiss() } else { page += 1 }
                    }
                    .buttonStyle(.glassProminent).tint(.deepAegean).disabled(isQuiz && !passed).accessibilityIdentifier("lesson-next")
                }.controlSize(.extraLarge)
            }.padding(.bottom, 10)
        }
        .navigationTitle(Text(lesson.title)).navigationBarTitleDisplayMode(.inline)
        .animation(.snappy, value: page)
    }
    private var quiz: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(lesson.quiz.question).font(.title3.bold()).accessibilityAddTraits(.isHeader)
            ForEach(lesson.quiz.options.indices, id: \.self) { i in
                Button { choice = i; i == lesson.quiz.answer ? Haptics.success() : Haptics.failure() } label: {
                    HStack {
                        Text(lesson.quiz.options[i]).multilineTextAlignment(.leading)
                        Spacer()
                        if choice == i { Image(systemName: passed ? "checkmark.circle.fill" : "xmark.circle.fill") }
                    }
                    .padding(14).frame(minHeight: 48)
                    .background(choice == i ? Color.foam.opacity(0.25) : Color.canvas, in: .rect(cornerRadius: 14, style: .continuous))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityIdentifier("option-\(i)")
            }
            if let choice { Text(choice == lesson.quiz.answer ? "Correct." : "Not quite. Try again.").font(.subheadline.weight(.semibold)) }
        }
        .foregroundStyle(Color.ink).card(padding: 22)
    }
}

// MARK: - Script and phonetics

struct CQCard: View {
    @Environment(OperatorSettings.self) private var settings
    @Environment(RadioModel.self) private var radio
    private var channel: String { [.dmr, .m17].contains(settings.values.mode) && !radio.isEcho ? radio.channelName : "TG 235" }
    var body: some View {
        let me = settings.scriptCallsign, other = me == "SV9DEMO" ? "2E0DEMO" : "SV9DEMO"
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Your First CQ Call")
            script("1. Call", CQScript.call(callsign: me, talkgroup: channel)).accessibilityIdentifier("cq-script")
            script("2. Answer", CQScript.answer(mine: me, theirs: other))
            script("3. Sign off", CQScript.signOff(mine: me, theirs: other))
            if !settings.callsignIsValid { Text("Add your callsign in Settings and these fill in by themselves.").font(.footnote).foregroundStyle(Color.inkSoft) }
            ShareLink(item: [CQScript.call(callsign: me, talkgroup: channel), CQScript.answer(mine: me, theirs: other), CQScript.signOff(mine: me, theirs: other)].joined(separator: "\n\n")) {
                Label("Share script", systemImage: "square.and.arrow.up")
            }.font(.subheadline)
        }.card()
    }
    private func script(_ title: LocalizedStringKey, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.footnote.weight(.semibold)).foregroundStyle(Color.accent)
            Text(verbatim: text).foregroundStyle(Color.ink).textSelection(.enabled).environment(\.locale, Locale(identifier: "en"))
        }
        .accessibilityElement(children: .combine)
    }
}

struct PhoneticCard: View {
    @Environment(OperatorSettings.self) private var settings
    @State private var text = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Phonetic alphabet")
            TextField("Type a callsign or word", text: $text)
                .textInputAutocapitalization(.characters).autocorrectionDisabled()
                .padding(12).background(Color.canvas, in: .rect(cornerRadius: 12, style: .continuous))
                .accessibilityIdentifier("phonetic-field")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 8)], spacing: 8) {
                ForEach(Phonetics.letters(text.isEmpty ? settings.scriptCallsign : text)) { l in
                    VStack(spacing: 2) {
                        Text(verbatim: String(l.character)).font(.title2.bold())
                        Text(verbatim: l.word).font(.caption).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(Color.ink).frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background(Color.canvas, in: .rect(cornerRadius: 12, style: .continuous))
                    .accessibilityElement(children: .combine)
                }
            }
        }.card()
    }
}

// MARK: - Practice

struct PracticeView: View {
    @Environment(OperatorSettings.self) private var settings
    @Environment(RadioModel.self) private var radio
    @Environment(\.dismiss) private var dismiss
    @State private var session = PracticeSession()
    @GestureState private var touching = false
    private static let station = "SV9DEMO"
    private var clock: TimeInterval { ProcessInfo.processInfo.systemUptime }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { _ in
            let now = clock
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ProgressView(value: Double(session.step.rawValue), total: Double(PracticeSession.Step.done.rawValue)).tint(.midAegean)
                        .accessibilityLabel(Text("Step \(min(session.step.rawValue + 1, 5)) of 5"))
                    VStack(alignment: .leading, spacing: 8) {
                        Text(title).font(.title2.bold()).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader).accessibilityIdentifier("practice-title")
                        Text(instruction).foregroundStyle(Color.ink)
                    }.card()
                    if [.callCQ, .report, .signOff].contains(session.step) { channel(now) }
                    if let f = session.feedback { Notice(text: message(f), symbol: f == .good ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").accessibilityIdentifier("practice-feedback") }
                }
                .padding(20).frame(maxWidth: 640).frame(maxWidth: .infinity)
            }
            .safeAreaBar(edge: .bottom) { dock(now).padding(.horizontal, 16).padding(.bottom, 10) }
        }
        .screen().navigationTitle("Practice contact").navigationBarTitleDisplayMode(.inline)
        .onAppear { radio.disconnect() }
        .onChange(of: session.feedback) { _, f in
            switch f { case .good: Haptics.success(); case nil: break; default: Haptics.failure() }
        }
    }

    private func channel(_ now: TimeInterval) -> some View {
        let talking = session.remoteIsTalking(at: now), pending = now < session.remoteStarts, gap = session.gapProgress(at: now)
        return VStack(alignment: .leading, spacing: 10) {
            Text(talking ? "Channel busy" : pending || gap < 1 ? "Carrier dropped. Wait a second..." : "Channel clear")
                .font(.headline).foregroundStyle(talking ? Color.onAir : .foam).accessibilityIdentifier("practice-channel")
            ProgressView(value: talking || pending ? 0 : gap).tint(.foam).accessibilityHidden(true)
            if let line = remoteLine, talking || session.step != .callCQ { if !pending { Text(verbatim: line).font(.body) } }
        }
        .foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading).padding(18)
        .background(Color.abyss, in: .rect(cornerRadius: 22, style: .continuous))
    }

    @ViewBuilder private func dock(_ now: TimeInterval) -> some View {
        switch session.step {
        case .tune, .unlink:
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach([91, 235, 4000], id: \.self) { tg in
                        GlassChip { session.select(talkgroup: tg, at: clock) } label: { Text(verbatim: "TG \(tg)") }.accessibilityIdentifier("practice-tg-\(tg)")
                    }
                }
            }
        case .done:
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Button("Again") { session = PracticeSession() }.buttonStyle(.glass)
                    Button("Done") { dismiss() }.buttonStyle(.glassProminent).tint(.deepAegean).accessibilityIdentifier("practice-done")
                }.controlSize(.extraLarge)
            }
        default:
            let down = session.pressedAt != nil, onAir = session.isOnAir(at: now)
            Text(onAir ? "ON AIR • SPEAK NOW" : down ? "LINKING SLOTS..." : "Hold to talk")
                .font(.headline).foregroundStyle(.white).multilineTextAlignment(.center).padding(8).frame(maxWidth: 620, minHeight: 76).contentShape(.rect(cornerRadius: 26))
                .glassEffect(.regular.tint(onAir ? .onAirDeep : down ? .midAegean : .deepAegean).interactive(), in: .rect(cornerRadius: 26, style: .continuous))
                .gesture(DragGesture(minimumDistance: 0).updating($touching) { _, t, _ in t = true })
                .onChange(of: touching) { _, t in if t { Haptics.key(); session.press(at: clock) } else { session.release(at: clock) } }
                .accessibilityElement().accessibilityLabel(onAir ? "ON AIR • SPEAK NOW" : down ? "LINKING SLOTS..." : "Hold to talk")
                .accessibilityAddTraits(.isButton).accessibilityIdentifier("practice-ptt")
                .accessibilityAction { down ? session.release(at: clock) : session.press(at: clock) }
        }
    }

    private var title: LocalizedStringResource {
        switch session.step {
        case .tune: "Choose TG 235"; case .callCQ: "Call CQ"; case .report: "Answer with a report"
        case .signOff: "Sign off with 73"; case .unlink: "Disconnect with TG 4000"; case .done: "Contact complete. 73!"
        }
    }
    private var instruction: LocalizedStringResource {
        let me = settings.scriptCallsign
        return switch session.step {
        case .tune: "This is a rehearsal. Nothing is transmitted. Start by opening the UK Wide talkgroup."
        case .callCQ: "Two stations are finishing. Wait for the carrier to drop, leave a second, then hold the key and read: \(CQScript.call(callsign: me, talkgroup: "TG 235"))"
        case .report: "Someone answered. Let them finish, leave a gap, then read: \(CQScript.answer(mine: me, theirs: Self.station))"
        case .signOff: "Time to end. Wait for the gap, then read: \(CQScript.signOff(mine: me, theirs: Self.station))"
        case .unlink: "Leave the talkgroup open and its traffic keeps coming to your hotspot. Send TG 4000 to close it."
        case .done: "You listened, left gaps, gave a report, signed off with 73 and closed the talkgroup. You are ready for the air once you hold a licence."
        }
    }
    private var remoteLine: String? {
        let me = settings.scriptCallsign
        return switch session.step {
        case .callCQ: "…thanks Ann, 73 to you and the family. 2E0DEMO, clear."
        case .report: "\(me), this is \(Self.station), \(Phonetics.spell(Self.station)). You are five and nine here in Crete."
        case .signOff: "\(me), \(Self.station). Great first contact. I have to go now, so 73 from me."
        default: nil
        }
    }
    private func message(_ f: PracticeSession.Feedback) -> LocalizedStringResource {
        switch f {
        case .wrongTalkgroup: "That is not the talkgroup you need here."
        case .doubled: "You keyed over another station. On the air, neither of you would be heard."
        case .tooSoon: "Too soon. Leave a full second after the carrier drops."
        case .tooBrief: "Let go too early. Wait for ON AIR and read the whole line."
        case .good: "Well done."
        }
    }
}
