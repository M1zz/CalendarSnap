import WidgetKit
import AppIntents
import SwiftUI

// MARK: - Timeline

struct ScheduleEntry: TimelineEntry {
    let date: Date
    let events: [ScannedEvent]
}

struct ScheduleProvider: TimelineProvider {
    func placeholder(in context: Context) -> ScheduleEntry {
        ScheduleEntry(date: .now, events: Self.sampleEvents)
    }

    func getSnapshot(in context: Context, completion: @escaping (ScheduleEntry) -> Void) {
        let events = context.isPreview ? Self.sampleEvents : EventStore.upcoming()
        completion(ScheduleEntry(date: .now, events: events))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ScheduleEntry>) -> Void) {
        let events = EventStore.upcoming()
        let entry = ScheduleEntry(date: .now, events: events)

        // 다음 일정 시각 또는 30분 후 중 빠른 시점에 갱신
        let nextRefresh = min(
            // 오늘의 종일 · 지난 일정 시각은 이미 지났다 — 지난 시각으로 잡으면 위젯이 쉬지 않고 다시 불린다
            events.first(where: { $0.date > .now })?.date ?? .now.addingTimeInterval(1800),
            .now.addingTimeInterval(1800))
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }

    static let sampleEvents: [ScannedEvent] = [
        ScannedEvent(title: "치과 예약", date: .now.addingTimeInterval(3600), rawText: ""),
        ScannedEvent(title: "팀 미팅", date: .now.addingTimeInterval(7200), rawText: ""),
        ScannedEvent(title: "발표 준비", date: .now.addingTimeInterval(86400), rawText: "")
    ]
}

// MARK: - Views

struct ScheduleWidgetEntryView: View {
    var entry: ScheduleEntry
    @Environment(\.widgetFamily) private var family

    /// 아이별 색상 구분용 (설정에 등록된 아이 순서 기준)
    private var children: [String] { ReminderSettingsStore.load().childNames }

    var body: some View {
        // 위젯은 Pro 다. 앱이 App Group 에 적은 칸이 Pro 아래로 확실할 때만 잠근다(아직 모르면 연다).
        if Plan.surelyLacks(.widget) {
            lockedView
        } else if entry.events.isEmpty {
            emptyView
        } else {
            switch family {
            case .systemSmall: smallView
            default: mediumView
            }
        }
    }

    /// 누르면 앱이 Pro 페이월을 연다 (→ ContentView.onOpenURL).
    /// **맛보기**: 자물쇠 한 줄만 두지 않고 내 다음 일정의 제목 한 줄을 보여 준다.
    /// 언제인지 · 누구 일정인지 · 그다음 일정은 Pro 에서 열린다.
    ///
    /// 맛보기는 열린 위젯의 일정 줄처럼 색 막대를 세워 머리말 바로 아래에 두고, 잠금 문구는 옅은 글로 바닥에 둔다.
    /// 둘을 같은 굵기로 붙여 쓰면 "숲 체험 아이일정 Pro에서 열려요" 한 덩어리로 읽힌다.
    private var lockedView: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            if let next = entry.events.first {
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Palette.navy)
                        .frame(width: 3, height: 22)
                        .accessibilityHidden(true)
                    Text(next.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            // 자물쇠를 글 안에 넣는다. 옆 칸에 따로 세우면 작은 위젯에서 글 칸이 좁아져 세 줄로 끊긴다.
            (Text(Image(systemName: "lock.fill")) + Text(verbatim: " ") + Text("아이일정 Pro에서 열려요"))
                .font(.body)
                .foregroundStyle(Palette.inkSub)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(Text("아이일정 Pro에서 열려요"))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(Plan.paywallURL)
    }

    private var emptyView: some View {
        VStack(spacing: 6) {
            Image(systemName: "camera.viewfinder")
                .font(.title2)
                .foregroundStyle(Palette.inkSub)
                .accessibilityHidden(true)
            Text("달력을 찍어\n일정을 등록하세요")
                .font(.body)
                .multilineTextAlignment(.center)
                .foregroundStyle(Palette.inkSub)
        }
    }

    private var smallView: some View {
        VStack(alignment: .leading, spacing: 4) {
            header
            if let next = entry.events.first {
                Spacer(minLength: 2)
                if !next.childName.isEmpty {
                    // 아이 색은 점으로, 이름은 읽히는 글자색으로
                    HStack(spacing: 4) {
                        Circle()
                            .fill(next.color(children: children))
                            .frame(width: 8, height: 8)
                            .accessibilityHidden(true)
                        Text(next.childName)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Palette.ink)
                    }
                }
                // 글자가 본문 크기라 아이 이름이 있으면 제목은 한 줄만 들어간다.
                Text(next.title)
                    .font(.headline)
                    .lineLimit(next.childName.isEmpty ? 2 : 1)
                Text(next.date, format: .dateTime.month().day().hour().minute().inApp)
                    .font(.body)
                    .foregroundStyle(Palette.inkSub)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var mediumView: some View {
        // 모든 글자가 본문 크기라 일정은 가장 가까운 둘만 보인다(셋이면 칸을 넘친다).
        VStack(alignment: .leading, spacing: 5) {
            header
            ForEach(entry.events.prefix(2)) { event in
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(event.color(children: children))
                        .frame(width: 3, height: 38)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            if !event.childName.isEmpty {
                                Text(event.childName)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Palette.ink)
                                    .lineLimit(1)
                                    .layoutPriority(1)
                            }
                            Text(event.title)
                                .font(.body.weight(.medium))
                                .lineLimit(1)
                        }
                        Text(event.date, format: .dateTime.month().day().weekday().hour().minute().inApp)
                            .font(.body)
                            .foregroundStyle(Palette.inkSub)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var header: some View {
        HStack(spacing: 4) {
            Image(systemName: "calendar.badge.clock")
                .accessibilityHidden(true)
            Text("다가오는 일정")
                // 머리말이 긴 언어는 작은 위젯에서 잘리지 않게 조금만 줄인다.
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .font(.body.weight(.semibold))
        .foregroundStyle(Palette.navy)
    }
}

// MARK: - Widget

struct ScheduleWidget: Widget {
    let kind = "ScheduleWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ScheduleProvider()) { entry in
            ScheduleWidgetEntryView(entry: entry)
                .appLocale()
                .containerBackground(Palette.card, for: .widget)
        }
        .configurationDisplayName("아이 일정")
        .description("어린이집 달력에서 추출한 다가오는 일정을 보여줍니다.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - 제어 센터 · 잠금 화면 단추

/// 한 번 누르면 아이일정이 알림장 카메라로 열린다. 사진 읽기는 무료 칸이라 잠그지 않는다.
@available(iOS 18.0, *)
struct OpenNoticeCameraIntent: AppIntent {
    static let title = LocalizedStringResource("알림장 찍기", comment: "Control: open the camera to photograph a notice")
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult & OpensIntent {
        // 앱의 ScanRouter.cameraURL 과 같은 주소 — 받으면 카메라를 연다.
        .result(opensIntent: OpenURLIntent(URL(string: "calendarsnap://scan")!))
    }
}

@available(iOS 18.0, *)
struct NoticeCameraControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.devkoan.CalendarSnap.ScanNotice") {
            ControlWidgetButton(action: OpenNoticeCameraIntent()) {
                Label("알림장 찍기", systemImage: "camera.viewfinder")
            }
        }
        .displayName("알림장 찍기")
        .description("카메라를 열어 알림장을 바로 찍습니다.")
    }
}

@main
struct ScheduleWidgetBundle: WidgetBundle {
    var body: some Widget {
        ScheduleWidget()
        if #available(iOS 18.0, *) {
            NoticeCameraControl()
        }
    }
}

#Preview(as: .systemMedium) {
    ScheduleWidget()
} timeline: {
    ScheduleEntry(date: .now, events: ScheduleProvider.sampleEvents)
}
