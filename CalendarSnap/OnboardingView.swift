//
//  OnboardingView.swift
//  CalendarSnap (아이일정)
//
//  처음 연 사람이 한 번 해 본다 — 공감 · 예시 알림장 읽어 오기 · 전날 저녁 알림.
//  예시 알림장은 코드로 그린 그림이고, 읽기는 앱이 실제로 쓰는 처리(OCRService → 파서) 그대로다.
//  읽어 온 예시 일정은 저장하지 않는다. 같은 화면에서 받은 아이 이름은 설정에 남겨 저장할 때 다시 묻지 않는다.
//  알림 허용은 마지막 장에서, 무엇을 언제 알려 주는지 보여 준 뒤에 묻는다. 캘린더 권한은 지금처럼 저장할 때 묻는다.
//  저장한 일정이 없는 첫 실행에만 뜬다 (→ ContentView.needsOnboarding).
//

import SwiftUI

struct OnboardingView: View {
    /// 안내를 어떻게 끝냈는가 — 닫힌 뒤 무엇을 열지.
    enum Outcome {
        case skipped, camera, photos, later
    }

    @Binding var settings: ReminderSettings
    var onFinish: (Outcome) -> Void

    @State private var page = 0
    @State private var trial = SampleTrial()
    @State private var childName = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let pageCount = 3

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                if page < pageCount - 1 {
                    Button("건너뛰기") { finish(.skipped) }
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: 44)
            .padding(.horizontal)

            ScrollView {
                Group {
                    switch page {
                    case 0: EmpathyStep()
                    case 1: TryStep(trial: trial, childName: $childName)
                    default: ReminderStep(settings: $settings)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 8)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .id(page)
            .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                                              removal: .move(edge: .leading).combined(with: .opacity)))

            footer
        }
        .background(Color(.systemGroupedBackground))
    }

    // MARK: - 아래 단추

    private var footer: some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                ForEach(0..<pageCount, id: \.self) { index in
                    Capsule()
                        .fill(index == page ? Color.accentColor : Color.secondary.opacity(0.3))
                        .frame(width: index == page ? 22 : 8, height: 8)
                }
            }
            .animation(reduceMotion ? nil : .spring(duration: 0.4), value: page)
            .accessibilityHidden(true)

            switch page {
            case 0:
                primaryButton { next() } label: {
                    Label("사진 한 장이면 끝나요", systemImage: "arrow.forward")
                        .labelStyle(TrailingIconLabelStyle())
                }
            case 1:
                if trial.isDone {
                    primaryButton { next() } label: { Text("다음") }
                } else {
                    primaryButton { Task { await trial.read(reduceMotion: reduceMotion) } } label: {
                        Label("읽어 오기", systemImage: "text.viewfinder")
                    }
                    .disabled(trial.isReading)
                }
            default:
                primaryButton { finishAfterAskingNotifications(.camera) } label: {
                    Label("내 알림장 찍기", systemImage: "camera")
                }
                Button { finishAfterAskingNotifications(.photos) } label: {
                    Label("앨범에서 고르기", systemImage: "photo.on.rectangle")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                Button("나중에") { finishAfterAskingNotifications(.later) }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: 520)
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 16)
    }

    private func primaryButton(action: @escaping () -> Void,
                               @ViewBuilder label: () -> some View) -> some View {
        Button(action: action) {
            label()
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }

    // MARK: - 넘기기 · 끝내기

    private func next() {
        if page == 1 { keepChildName() }
        withAnimation(reduceMotion ? nil : .spring(duration: 0.5)) { page += 1 }
    }

    private func finish(_ outcome: Outcome) {
        keepChildName()
        onFinish(outcome)
    }

    /// 마지막 장의 단추는 무엇을 고르든, 알림을 하나라도 켜 두었으면 먼저 알림 허용을 묻는다.
    private func finishAfterAskingNotifications(_ outcome: Outcome) {
        Task {
            if !settings.options.isEmpty,
               await NotificationManager.authorizationStatus() == .notDetermined {
                _ = await NotificationManager.requestAuthorization()
            }
            finish(outcome)
        }
    }

    /// 적은 아이 이름을 등록한다 — 저장할 때 "누구의 일정인가요?" 를 다시 묻지 않게.
    private func keepChildName() {
        let name = childName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !settings.childNames.contains(name) else { return }
        settings.childNames.append(name)
    }
}

/// 글 뒤에 아이콘 (→).
private struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.title
            configuration.icon
        }
    }
}

// MARK: - 한 장의 틀

private struct StepTitle: View {
    let title: LocalizedStringKey
    var message: LocalizedStringKey?

    var body: some View {
        VStack(spacing: 10) {
            Text(title)
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            if let message {
                Text(message)
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - 1. 공감 — 냉장고에 붙은 한 달 일정표

private struct EmpathyStep: View {
    var body: some View {
        VStack(spacing: 28) {
            FridgeIllustration()
                .frame(height: 300)
                .padding(.top, 12)
                .accessibilityHidden(true)
            StepTitle(title: "어린이집 달력, 붙여만 두고 또 놓치셨죠?",
                      message: "한 달 일정표를 찍어 두면 대신 기억하고 챙겨 드려요.")
        }
    }
}

/// 냉장고 문에 자석으로 붙여 둔 한 달 일정표. 동그라미 친 날 몇 개는 이미 지나 버렸다.
private struct FridgeIllustration: View {
    var body: some View {
        ZStack(alignment: .top) {
            // 냉장고 문
            RoundedRectangle(cornerRadius: 28)
                .fill(LinearGradient(colors: [Color(white: 0.96), Color(white: 0.88)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: 28).stroke(Color(white: 0.78), lineWidth: 1))
                .frame(width: 220)
            // 손잡이
            Capsule()
                .fill(Color(white: 0.75))
                .frame(width: 8, height: 90)
                .offset(x: -88, y: 60)

            // 일정표 한 장
            MonthSheet()
                .frame(width: 150, height: 180)
                .rotationEffect(.degrees(-3))
                .shadow(color: .black.opacity(0.15), radius: 4, x: 1, y: 3)
                .offset(x: 14, y: 46)
            // 자석
            Circle()
                .fill(Color.red.gradient)
                .frame(width: 22, height: 22)
                .shadow(color: .black.opacity(0.2), radius: 1, y: 1)
                .offset(x: 14, y: 36)
        }
        .environment(\.colorScheme, .light)
    }
}

private struct MonthSheet: View {
    private let circled: Set<Int> = [8, 15, 22]
    private let missed: Set<Int> = [8, 15]

    var body: some View {
        VStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2)
                .fill(Color.accentColor.opacity(0.7))
                .frame(width: 60, height: 8)
            Grid(horizontalSpacing: 3, verticalSpacing: 3) {
                ForEach(0..<5, id: \.self) { row in
                    GridRow {
                        ForEach(0..<7, id: \.self) { column in
                            let day = row * 7 + column + 1
                            ZStack {
                                RoundedRectangle(cornerRadius: 2).fill(Color(white: 0.93))
                                if circled.contains(day) {
                                    Circle()
                                        .stroke(missed.contains(day) ? Color.orange : Color.accentColor, lineWidth: 1.5)
                                        .padding(2)
                                }
                            }
                            .aspectRatio(1, contentMode: .fit)
                        }
                    }
                }
            }
        }
        .padding(10)
        .background(Color(red: 0.99, green: 0.98, blue: 0.95), in: RoundedRectangle(cornerRadius: 4))
    }
}

// MARK: - 2. 해 보기 — 예시 알림장을 실제로 읽어 온다

private struct TryStep: View {
    var trial: SampleTrial
    @Binding var childName: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 22) {
            StepTitle(title: "알림장 사진에서 일정을 읽어 와요",
                      message: "예시 알림장으로 해 볼게요. 예시는 저장하지 않아요.")

            if let image = trial.image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 260)
                    .overlay {
                        if trial.isReading {
                            ProgressView()
                                .controlSize(.large)
                                .padding(18)
                                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                        }
                    }
                    .accessibilityLabel(Text("예시 알림장"))
            }

            if !trial.found.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Text("찾은 일정")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 8)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(trial.found) { event in
                        FoundRow(event: event)
                            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if trial.isDone {
                VStack(alignment: .leading, spacing: 8) {
                    Text("누구의 일정인가요?")
                        .font(.headline)
                    TextField("아이 이름 (예: 지호)", text: $childName)
                        .textContentType(.givenName)
                        .submitLabel(.done)
                        .padding(12)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                }
                .transition(.opacity)
            }
        }
    }
}

private struct FoundRow: View {
    let event: ScannedEvent

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .accessibilityHidden(true)
            Text(event.date.formatted(Date.FormatStyle().month(.abbreviated).day().weekday(.abbreviated).inApp))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
            Text(event.title)
                .font(.subheadline)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
        .padding(.bottom, 6)
        .accessibilityElement(children: .combine)
    }
}

/// 예시 알림장 한 장과, 그것을 앱의 읽기 처리에 태운 결과.
@MainActor @Observable
private final class SampleTrial {
    let image: UIImage? = SampleNotice.render()
    /// 화면에 하나씩 나타나는 찾은 일정.
    var found: [ScannedEvent] = []
    var isReading = false
    var isDone = false

    func read(reduceMotion: Bool) async {
        guard !isReading, !isDone else { return }
        isReading = true
        let events = await SampleNotice.read(image)
        isReading = false
        for event in events {
            if !reduceMotion { try? await Task.sleep(for: .milliseconds(350)) }
            withAnimation(reduceMotion ? nil : .spring(duration: 0.4)) { found.append(event) }
        }
        withAnimation { isDone = true }
        AccessibilityNotification.Announcement(String(localized: "일정을 찾았어요")).post()
    }
}

/// 다음 달 행사 네 개를 적은 예시 알림장.
private enum SampleNotice {
    private static let days = [10, 15, 22, 27]

    private static var titles: [String] {[
        NSLocalizedString("소풍 · 도시락", comment: "Onboarding sample daycare notice: picnic, bring a packed lunch"),
        NSLocalizedString("체육복 입는 날", comment: "Onboarding sample daycare notice: wear gym clothes day"),
        NSLocalizedString("생일잔치", comment: "Onboarding sample daycare notice: birthday party"),
        NSLocalizedString("부모 상담", comment: "Onboarding sample daycare notice: parent-teacher meeting"),
    ]}

    /// 다음 달 1일 — 알림장의 날짜는 이 달의 날짜로 읽는다.
    private static var nextMonth: Date {
        let cal = Calendar.app
        let start = cal.date(from: cal.dateComponents([.year, .month], from: Date())) ?? Date()
        return cal.date(byAdding: .month, value: 1, to: start) ?? start
    }

    /// 알림장에 적힌 줄. 날짜는 앱이 읽는 순서로 적는다(아랍어는 일/월).
    static var lines: [String] {
        let month = Calendar.app.component(.month, from: nextMonth)
        return zip(days, titles).map { day, title in
            AppLocale.isArabic ? "\(day)/\(month) \(title)" : "\(month)/\(day) \(title)"
        }
    }

    /// 앱이 실제로 쓰는 처리로 읽는다(사진 글자 읽기 → 달력 칸 / 줄 단위 파서).
    /// 한국어 · 영어처럼 사진 글자 읽기가 잘 되는 언어는 그 결과를 그대로 보여 준다.
    /// 읽기가 덜 되는 글자(일본어 · 아랍어 등)나 악센트가 빠진 경우에는 적힌 글을 같은 파서로 읽은 결과를 보여 준다.
    static func read(_ image: UIImage?) async -> [ScannedEvent] {
        let printed = EventParser.parse(lines: lines, referenceDate: nextMonth)
        guard let image, let recognized = try? await OCRService.recognizeLines(in: image) else { return printed }
        var read = CalendarGridParser.parse(lines: recognized, referenceDate: nextMonth)
        if read.isEmpty { read = EventParser.parse(recognized: recognized, referenceDate: nextMonth) }
        let fold = { (s: String) in s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let sameAsPrinted = read.map(\.date) == printed.map(\.date)
            && zip(read, printed).allSatisfy { fold($0.title) == fold($1.title) }
        return sameAsPrinted ? read : printed
    }

    @MainActor static func render() -> UIImage? {
        let view = VStack(alignment: .leading, spacing: 18) {
            Text(NSLocalizedString("햇살반 행사 안내", comment: "Onboarding sample daycare notice heading (Sunshine class events)"))
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(Color(red: 0.2, green: 0.4, blue: 0.2))
                .frame(maxWidth: .infinity)
                .padding(.bottom, 6)
            ForEach(lines, id: \.self) { line in
                Text(line)
                    .font(.system(size: 17))
                    .foregroundStyle(.black.opacity(0.85))
            }
            Spacer(minLength: 0)
        }
        .padding(28)
        .frame(width: 340, height: 300)
        .background(Color(red: 0.99, green: 0.98, blue: 0.95))
        .environment(\.colorScheme, .light)
        .environment(\.layoutDirection, AppLocale.isArabic ? .rightToLeft : .leftToRight)

        let renderer = ImageRenderer(content: view)
        renderer.scale = 3
        return renderer.uiImage
    }
}

// MARK: - 3. 전날 저녁 알림 → 내 알림장

private struct ReminderStep: View {
    @Binding var settings: ReminderSettings

    /// 무료로 쓰는 하루 단위 알림(전날 저녁 · 당일 아침)만 고르게 한다. 나머지는 설정에서.
    private let choices = ReminderOption.allCases.filter(\.appliesToAllDay)

    var body: some View {
        VStack(spacing: 28) {
            Image(systemName: "moon.stars.fill")
                .font(.system(size: 56))
                .foregroundStyle(Color.accentColor.gradient)
                .padding(.top, 24)
                .accessibilityHidden(true)

            StepTitle(title: "전날 저녁 8시에 준비물을 알려 드릴게요",
                      message: "언제 알려 드릴까요? 설정에서 언제든 바꿀 수 있어요.")

            VStack(spacing: 0) {
                ForEach(choices) { option in
                    Toggle(isOn: binding(for: option)) {
                        Label(option.title, systemImage: option.systemImage)
                    }
                    .padding(.vertical, 12)
                    .padding(.horizontal, 16)
                    if option != choices.last { Divider().padding(.leading, 16) }
                }
            }
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private func binding(for option: ReminderOption) -> Binding<Bool> {
        Binding(
            get: { settings.options.contains(option) },
            set: { isOn in
                if isOn { settings.options.insert(option) } else { settings.options.remove(option) }
            })
    }
}
