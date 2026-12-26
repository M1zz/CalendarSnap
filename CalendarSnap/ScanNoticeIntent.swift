//
//  ScanNoticeIntent.swift
//  CalendarSnap
//
//  "아이일정으로 알림장 찍어줘" — 카메라를 바로 연다.
//  단축어 앱에서 사진을 넘기면(예: 사진 공유 → 단축어) 그 사진에서 바로 일정을 뽑는다.
//  "아이일정 내일 준비물 뭐야" · "아이일정 이번 주 일정" — 앱을 열지 않고 답한다(글 · 일정으로 다음 동작에 넘어간다).
//  "아이일정으로 문자에서 일정 넣기" — 다른 앱이 넘긴 글을 붙여넣기와 같은 길로 읽는다(저장 전 확인은 화면에서).
//  저장한 일정은 Spotlight 에 색인해 Siri 가 찾게 한다. 누르면 달력이 그 날로 간다.
//  색인(IndexedEntity) · 카메라 자리(CameraCaptureIntent)는 iOS 18 부터라 그 부분만 나눠 둔다.
//

import AppIntents
import CoreSpotlight
import UIKit
import CoreTransferable

@MainActor @Observable
final class ScanRouter {
    static let shared = ScanRouter()
    /// 제어 센터 단추가 여는 주소. 받으면 카메라를 연다 (위젯 확장과 같은 값).
    nonisolated static let cameraURL = URL(string: "calendarsnap://scan")!
    /// 늘어날 때마다 첫 화면이 카메라를 연다.
    var cameraRequest = 0
    /// 단축어가 넘긴 사진. 첫 화면이 읽어 들이고 비운다.
    var images: [UIImage] = []
    /// 단축어가 넘긴 글(문자 · 메시지). 첫 화면이 붙여넣기처럼 읽고 비운다.
    var text: String?
    /// 열어 달라는 일정의 날. 달력이 그 날로 가고 비운다.
    var eventDay: Date?
}

struct ScanNoticeIntent: AppIntent {
    static let title = LocalizedStringResource("알림장 스캔", comment: "Siri: scan a daycare notice to extract events")
    static let description = IntentDescription(
        LocalizedStringResource("알림장 사진에서 일정을 뽑습니다. 사진을 넘기지 않으면 카메라를 엽니다.", comment: "Siri: scan notice description")
    )
    static let openAppWhenRun = true

    /// 그림이 아닌 파일은 읽지 못해 걸러진다 (iOS 17 은 형식 제한을 걸 수 없다).
    @Parameter(title: LocalizedStringResource("사진", comment: "Siri: photos parameter"),
               description: LocalizedStringResource("일정을 뽑을 알림장 사진. 비워 두면 카메라를 엽니다.", comment: "Siri: photos parameter description"))
    var photos: [IntentFile]?

    @MainActor
    func perform() async throws -> some IntentResult {
        let images = (photos ?? []).compactMap { UIImage(data: $0.data) }
        if images.isEmpty {
            ScanRouter.shared.cameraRequest &+= 1
        } else {
            ScanRouter.shared.images = images
        }
        return .result()
    }
}

// MARK: - 저장한 일정

struct EventEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(
        name: LocalizedStringResource("일정", comment: "Siri/Spotlight: one saved event")
    )
    static let defaultQuery = EventQuery()

    let id: UUID
    @Property(title: LocalizedStringResource("event.title", defaultValue: "제목", comment: "Shortcuts: event title property"))
    var title: String
    @Property(title: LocalizedStringResource("event.date", defaultValue: "날짜", comment: "Shortcuts: event date property"))
    var date: Date
    @Property(title: LocalizedStringResource("event.supplies", defaultValue: "준비물", comment: "Shortcuts: things to bring for the event"))
    var supplies: String
    let isAllDay: Bool
    let childName: String
    let notes: String

    init(_ event: ScannedEvent) {
        id = event.id
        isAllDay = event.isAllDay
        childName = event.childName
        notes = event.notes
        self.title = event.title
        self.date = event.date
        self.supplies = event.supplies
    }

    /// 날짜(종일이 아니면 시각까지) · 아이 이름.
    var subtitle: String {
        let when = date.formatted(Date.FormatStyle(date: .abbreviated, time: isAllDay ? .omitted : .shortened).inApp)
        return childName.isEmpty ? when : "\(when) · \(childName)"
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(subtitle)")
    }

    /// 글을 받는 다음 동작(메모 · 메시지)에 넘길 한 줄: "날짜 · 아이 · 제목 (준비물)".
    var line: String {
        let base = "\(subtitle) \(title)"
        return supplies.isEmpty ? base : "\(base) (\(supplies))"
    }

    static func all() -> [EventEntity] { EventStore.load().map(EventEntity.init) }
}

extension EventEntity: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation(exporting: \.line)
    }
}

@available(iOS 18.0, *)
extension EventEntity: IndexedEntity {
    var attributeSet: CSSearchableItemAttributeSet {
        let set = defaultAttributeSet
        set.textContent = [childName, notes].filter { !$0.isEmpty }.joined(separator: "\n")
        return set
    }
}

struct EventQuery: EntityStringQuery {
    func entities(for identifiers: [UUID]) async throws -> [EventEntity] {
        let wanted = Set(identifiers)
        return EventEntity.all().filter { wanted.contains($0.id) }
    }

    /// 제목 · 아이 이름 · 준비물 메모에서 찾는다(대소문자 · 악센트 무시).
    func entities(matching string: String) async throws -> [EventEntity] {
        let query = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        func matches(_ s: String) -> Bool { s.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        return EventEntity.all().filter { matches($0.title) || matches($0.childName) || matches($0.notes) }
    }

    /// 다가오는 일정부터.
    func suggestedEntities() async throws -> [EventEntity] {
        EventStore.upcoming(limit: 20).map(EventEntity.init)
    }
}

/// 일정을 연다. Spotlight · Siri 결과를 누르면 여기로 온다.
struct OpenEventIntent: OpenIntent {
    static let title = LocalizedStringResource("일정 열기", comment: "Siri/Spotlight: open a saved event")
    static let description = IntentDescription(
        LocalizedStringResource("저장한 일정을 달력에서 그 날로 엽니다.", comment: "Siri: open event description")
    )

    @Parameter(title: LocalizedStringResource("일정", comment: "Siri: event parameter"),
               description: LocalizedStringResource("열어 볼 저장한 일정", comment: "Siri: event parameter description"))
    var target: EventEntity

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        ScanRouter.shared.eventDay = target.date
        return .result()
    }
}

// MARK: - 준비물 · 일정 묻기

/// 묻는 기간. 오늘 · 내일 · 이번 주(오늘부터 이번 주 끝까지) · 다음 주.
enum ScheduleSpan: String, AppEnum {
    case today, tomorrow, thisWeek, nextWeek

    static let typeDisplayRepresentation = TypeDisplayRepresentation(
        name: LocalizedStringResource("span.type", defaultValue: "기간", comment: "Siri: which days to ask about (today, tomorrow, this week…)")
    )
    static let caseDisplayRepresentations: [ScheduleSpan: DisplayRepresentation] = [
        .today: DisplayRepresentation(title: LocalizedStringResource("span.today", defaultValue: "오늘", comment: "Siri: span option, title case")),
        .tomorrow: DisplayRepresentation(title: LocalizedStringResource("span.tomorrow", defaultValue: "내일", comment: "Siri: span option, title case")),
        .thisWeek: DisplayRepresentation(title: LocalizedStringResource("span.thisWeek", defaultValue: "이번 주", comment: "Siri: span option, title case")),
        .nextWeek: DisplayRepresentation(title: LocalizedStringResource("span.nextWeek", defaultValue: "다음 주", comment: "Siri: span option, title case"))
    ]

    /// 문장 가운데 들어가는 말 (영어 'tomorrow' · 독일어 'für morgen' 처럼 소문자 · 전치사까지).
    var inline: String {
        switch self {
        case .today: String(localized: LocalizedStringResource("span.inline.today", defaultValue: "오늘", comment: "Siri: span inside a sentence, e.g. 'Nothing to bring today'"))
        case .tomorrow: String(localized: LocalizedStringResource("span.inline.tomorrow", defaultValue: "내일", comment: "Siri: span inside a sentence, e.g. 'Nothing to bring tomorrow'"))
        case .thisWeek: String(localized: LocalizedStringResource("span.inline.thisWeek", defaultValue: "이번 주", comment: "Siri: span inside a sentence, e.g. 'Nothing to bring this week'"))
        case .nextWeek: String(localized: LocalizedStringResource("span.inline.nextWeek", defaultValue: "다음 주", comment: "Siri: span inside a sentence, e.g. 'Nothing to bring next week'"))
        }
    }

    /// 이 기간의 [시작, 끝). 이번 주는 오늘부터 센다 — 지난 날 일정은 묻는 뜻이 아니다.
    func interval(now: Date = Date(), calendar: Calendar = .app) -> DateInterval {
        let today = calendar.startOfDay(for: now)
        let day: TimeInterval = 24 * 60 * 60
        func days(_ n: Int, from date: Date) -> Date { calendar.date(byAdding: .day, value: n, to: date) ?? date.addingTimeInterval(Double(n) * day) }
        switch self {
        case .today: return DateInterval(start: today, end: days(1, from: today))
        case .tomorrow: return DateInterval(start: days(1, from: today), end: days(2, from: today))
        case .thisWeek:
            let week = calendar.dateInterval(of: .weekOfYear, for: today) ?? DateInterval(start: today, duration: 7 * day)
            return DateInterval(start: today, end: week.end)
        case .nextWeek:
            let week = calendar.dateInterval(of: .weekOfYear, for: today) ?? DateInterval(start: today, duration: 7 * day)
            return calendar.dateInterval(of: .weekOfYear, for: week.end) ?? DateInterval(start: week.end, duration: 7 * day)
        }
    }

    var isOneDay: Bool { self == .today || self == .tomorrow }

    /// 이 기간의 일정, 이른 것부터.
    func events(in all: [ScannedEvent], now: Date = Date()) -> [ScannedEvent] {
        let range = interval(now: now)
        return all.filter { $0.date >= range.start && $0.date < range.end }.sorted { $0.date < $1.date }
    }

    /// 말로 읽을 때 일정 앞에 붙는 때: 하루면 시각(종일이면 없음), 한 주면 요일(+시각).
    func when(_ event: ScannedEvent) -> String? {
        let time = Date.FormatStyle(date: .omitted, time: .shortened).inApp
        let weekday = Date.FormatStyle().weekday(.abbreviated).inApp
        if isOneDay { return event.isAllDay ? nil : event.date.formatted(time) }
        return event.isAllDay ? event.date.formatted(weekday) : "\(event.date.formatted(weekday)) \(event.date.formatted(time))"
    }
}

/// "아이일정 내일 준비물 뭐야" — 그 기간 일정의 준비물을 말해 주고 글로 돌려준다.
struct SuppliesIntent: AppIntent {
    static let title = LocalizedStringResource("준비물 확인", comment: "Siri: ask what to bring for the kids")
    static let description = IntentDescription(
        LocalizedStringResource("오늘 · 내일 · 이번 주 일정에 챙길 준비물을 알려 줍니다.", comment: "Siri: supplies intent description")
    )

    @Parameter(title: LocalizedStringResource("span.param", defaultValue: "언제", comment: "Siri: which days parameter"), default: .tomorrow)
    var span: ScheduleSpan

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$span) 준비물 확인")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let events = span.events(in: EventStore.load()).filter { !$0.supplies.isEmpty }
        guard !events.isEmpty else {
            return .result(value: "", dialog: IntentDialog(LocalizedStringResource(
                "\(span.inline) 챙길 준비물이 없어요.", comment: "Siri: nothing to bring. Argument is the span inside a sentence (e.g. 'tomorrow')")))
        }
        let items = events.map { event in
            let label = [span.isOneDay ? nil : span.when(event), event.title].compactMap { $0 }.joined(separator: " ")
            return "\(event.supplies) (\(label))"
        }
        let spoken = items.formatted(.list(type: .and).locale(AppLocale.locale))
        let value = events.map { "\(span.when($0).map { $0 + " " } ?? "")\($0.title): \($0.supplies)" }.joined(separator: "\n")
        return .result(value: value, dialog: IntentDialog(LocalizedStringResource(
            "\(span.inline) 챙길 것: \(spoken)", comment: "Siri: things to bring. Arguments: span inside a sentence, the list of supplies with the event in brackets")))
    }
}

/// "아이일정 이번 주 일정" — 그 기간 일정을 말해 주고 일정 목록으로 돌려준다.
struct UpcomingEventsIntent: AppIntent {
    static let title = LocalizedStringResource("일정 확인", comment: "Siri: ask the kids' schedule")
    static let description = IntentDescription(
        LocalizedStringResource("오늘 · 내일 · 이번 주 · 다음 주 일정을 알려 줍니다.", comment: "Siri: upcoming events intent description")
    )

    @Parameter(title: LocalizedStringResource("span.param", defaultValue: "언제", comment: "Siri: which days parameter"), default: .thisWeek)
    var span: ScheduleSpan

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$span) 일정 확인")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<[EventEntity]> & ProvidesDialog {
        let events = span.events(in: EventStore.load())
        guard !events.isEmpty else {
            return .result(value: [], dialog: IntentDialog(LocalizedStringResource(
                "\(span.inline) 일정이 없어요.", comment: "Siri: no events. Argument is the span inside a sentence (e.g. 'this week')")))
        }
        let spoken = events.map { event in
            [span.when(event), event.title].compactMap { $0 }.joined(separator: " ")
        }.formatted(.list(type: .and).locale(AppLocale.locale))
        return .result(value: events.map(EventEntity.init), dialog: IntentDialog(LocalizedStringResource(
            "\(span.inline) 일정: \(spoken)", comment: "Siri: list of events. Arguments: span inside a sentence, the events")))
    }
}

// MARK: - 글에서 일정 넣기

/// 다른 앱이 넘긴 문자 · 메시지를 붙여넣기와 같은 길로 읽는다. 저장 전 확인은 화면에서 한다.
struct AddEventsFromTextIntent: AppIntent {
    static let title = LocalizedStringResource("문자에서 일정 넣기", comment: "Siri: read events from a text message")
    static let description = IntentDescription(
        LocalizedStringResource("어린이집 문자나 메시지에서 날짜와 준비물을 찾아 일정으로 만듭니다. 저장 전에 확인할 수 있어요.", comment: "Siri: add events from text description")
    )
    static let openAppWhenRun = true

    @Parameter(title: LocalizedStringResource("text.param", defaultValue: "문자", comment: "Siri: the message text parameter"),
               requestValueDialog: IntentDialog(LocalizedStringResource("어떤 문자에서 일정을 찾을까요?", comment: "Siri: ask for the message text")))
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$text)에서 일정 넣기")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        ScanRouter.shared.text = text
        return .result()
    }
}

// MARK: - 카메라 자리

#if os(iOS) && !targetEnvironment(macCatalyst)
/// 시스템이 '카메라 앱' 으로 부르는 자리(동작 버튼 · 카메라 컨트롤)에 알림장 카메라를 알린다.
/// 단축어 목록에는 위 '알림장 스캔' 하나만 보이게 숨긴다.
/// Apple 의 카메라 스키마(.camera.startCapture)는 촬영 모드 · 렌즈를 받아야 해서 맞지 않아 쓰지 않는다.
@available(iOS 18.0, *)
struct StartNoticeCaptureIntent: CameraCaptureIntent {
    static let title = LocalizedStringResource("알림장 찍기", comment: "Siri: open the camera to photograph a notice")
    static let isDiscoverable = false

    @MainActor
    func perform() async throws -> some IntentResult {
        ScanRouter.shared.cameraRequest &+= 1
        return .result()
    }
}
#endif

enum EventIndex {
    /// 앱을 열 때 · 뒤로 보낼 때 부른다. 지운 일정이 남지 않게 비우고 다시 싣는다.
    static func reindex() async {
        guard #available(iOS 18.0, *) else { return }
        let index = CSSearchableIndex.default()
        try? await index.deleteAppEntities(ofType: EventEntity.self)
        try? await index.indexAppEntities(EventEntity.all())
    }
}

// MARK: - Siri 문구

struct CalendarSnapShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ScanNoticeIntent(),
            phrases: [
                "Take a photo of a school notice with \(.applicationName)",
                "Scan a notice with \(.applicationName)",
                "Add events from a photo with \(.applicationName)"
            ],
            shortTitle: "Scan a Notice",
            systemImageName: "camera.viewfinder"
        )
        AppShortcut(
            intent: SuppliesIntent(),
            phrases: [
                "What should my kids bring in \(.applicationName)",
                "What to bring \(\.$span) in \(.applicationName)",
                "Check supplies for \(\.$span) in \(.applicationName)",
                "What do my kids need in \(.applicationName)"
            ],
            shortTitle: "What to Bring",
            systemImageName: "backpack"
        )
        AppShortcut(
            intent: UpcomingEventsIntent(),
            phrases: [
                "What’s on the kids’ schedule in \(.applicationName)",
                "\(.applicationName) schedule for \(\.$span)",
                "What's on \(\.$span) in \(.applicationName)",
                "Check the schedule in \(.applicationName)"
            ],
            shortTitle: "Schedule",
            systemImageName: "calendar"
        )
        AppShortcut(
            intent: AddEventsFromTextIntent(),
            phrases: [
                "Turn a message into events with \(.applicationName)",
                "Add events from a message with \(.applicationName)"
            ],
            shortTitle: "Add from Message",
            systemImageName: "text.bubble"
        )
    }
}
