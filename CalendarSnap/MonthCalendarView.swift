import SwiftUI
import LeeoKit

/// 추출·저장된 일정을 월간 달력 그리드로 보여주는 화면.
/// 일정이 있는 날에는 점이 표시되고, 날짜를 누르면 아래에 그날 일정이 나옵니다.
struct MonthCalendarView<Header: View>: View {
    let events: [ScannedEvent]
    let children: [String]
    /// 선택한 날짜에 일정 직접 추가 (목록 머리의 ＋)
    var onAddEvent: ((Date) -> Void)?
    /// 저장된 일정 삭제 (행을 밀어서)
    var onDelete: ((ScannedEvent) -> Void)?
    /// 목록 맨 위에 얹는 줄 (저장 뒤 응원 부탁 등). 없으면 `EmptyView`.
    @ViewBuilder var header: () -> Header

    @State private var displayedMonth = Date()
    @State private var selectedDay: Date? = Calendar.app.startOfDay(for: Date())
    @State private var childFilter: String?          // nil = 통합(전체)
    @State private var typeFilter: MonthCalendarTypeFilter = .all
    /// true면 선택한 주만 보이는 접힌 상태.
    /// 첫 화면의 본래 목적이 "오늘 · 내일 무엇을 챙기는지" 보는 것이라,
    /// 기본은 주간으로 접어 일정에 화면을 내준다. (핸들로 월간 펼침)
    @State private var isWeekMode = true
    private let router = ScanRouter.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorSchemeContrast) private var contrast

    private var calendar: Calendar { .app }
    private typealias TypeFilter = MonthCalendarTypeFilter

    var body: some View {
        List {
            Group {
                header()
                if registeredChildren.count >= 2, !events.isEmpty {
                    childFilterBar
                }
                if let packing {
                    packingCard(day: packing.day, events: packing.events)
                }
            }
            .cardRow()

            if events.isEmpty {
                intro.cardRow()
            } else {
                calendarCard.cardRow()
                daySection
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Palette.paper)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: isWeekMode)
        // Siri · Spotlight 에서 연 일정: 그 날로 가서 거르개 없이 보여 준다
        .onChange(of: router.eventDay, initial: true) { _, day in
            guard let day else { return }
            router.eventDay = nil
            childFilter = nil
            typeFilter = .all
            displayedMonth = day
            selectedDay = calendar.startOfDay(for: day)
        }
        .toolbar {
            // 1회성/반복 필터는 우측 상단 메뉴로
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("일정 유형", selection: $typeFilter) {
                        ForEach(TypeFilter.allCases) { type in
                            Label(type.title, systemImage: type.icon).tag(type)
                        }
                    }
                } label: {
                    Image(systemName: typeFilter == .all
                          ? "line.3.horizontal.decrease.circle"
                          : "line.3.horizontal.decrease.circle.fill")
                }
                .accessibilityLabel(Text("일정 유형"))
                .accessibilityValue(Text(typeFilter.title))
            }
        }
    }

    // MARK: - 처음 (일정이 하나도 없을 때)

    private var intro: some View {
        VStack(spacing: 12) {
            Image(systemName: "calendar.badge.plus")
                .font(.largeTitle)
                .foregroundStyle(Palette.navy)
                .accessibilityHidden(true)
            Text("어린이집 알림장을 찍거나 문자를 붙여넣어 보세요")
                .font(.title3.bold())
                .foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)
            Text("한 달 일정을 자동으로 추출해\n캘린더에 한 번에 추가하고 알림을 보내드려요.")
                .font(.body)
                .foregroundStyle(Palette.inkSub)
            if let onAddEvent {
                Button {
                    onAddEvent(Date())
                } label: {
                    Label("일정 직접 추가", systemImage: "plus.circle.fill")
                        .font(.body.weight(.semibold))
                        .frame(minHeight: 44)
                }
                .buttonStyle(.borderless)
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 16)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - 챙길 것 (노란 쪽지)

    /// 내일 준비물이 있으면 내일, 없으면 오늘부터 가장 가까운 날의 준비물.
    private var packing: (day: Date, events: [ScannedEvent])? {
        let today = calendar.startOfDay(for: Date())
        let byDay = Dictionary(grouping: filteredEvents.filter { !$0.supplies.isEmpty && $0.isUpcoming }) {
            calendar.startOfDay(for: $0.date)
        }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)
        let day = tomorrow.flatMap { byDay[$0] == nil ? nil : $0 } ?? byDay.keys.filter { $0 >= today }.min()
        guard let day, let list = byDay[day] else { return nil }
        return (day, list.sorted { $0.date < $1.date })
    }

    private func packingCard(day: Date, events: [ScannedEvent]) -> some View {
        let title: String = if calendar.isDateInTomorrow(day) {
            String(localized: "내일 챙길 것")
        } else if calendar.isDateInToday(day) {
            String(localized: "오늘 챙길 것")
        } else {
            String(localized: "챙길 것")
        }
        // 누르면 달력이 그 날로 간다
        return Button {
            displayedMonth = day
            selectedDay = day
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                Text(title)
                    .font(.body.weight(.heavy))
                    .accessibilityAddTraits(.isHeader)
                ForEach(events) { event in
                    HStack(alignment: .top, spacing: 10) {
                        if !registeredChildren.isEmpty {
                            ChildAvatarView(name: event.childName.isEmpty ? nil : event.childName,
                                            children: registeredChildren, size: 30)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(event.supplies)
                                .font(.title3.bold())
                            Text(packingLine(event, day: day))
                                .font(.body)
                        }
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .foregroundStyle(Palette.noteInk)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Palette.note, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    /// "지호 · 숲 체험 · 종일" — 내일 · 오늘이 아니면 날짜를 앞에 붙인다.
    private func packingLine(_ event: ScannedEvent, day: Date) -> String {
        var parts: [String] = []
        if !(calendar.isDateInTomorrow(day) || calendar.isDateInToday(day)) {
            parts.append(day.formatted(.dateTime.month().day().weekday().inApp))
        }
        if !event.childName.isEmpty { parts.append(event.childName) }
        parts.append(event.title)
        parts.append(timeText(event))
        return parts.joined(separator: " · ")
    }

    private func timeText(_ event: ScannedEvent) -> String {
        event.isAllDay ? String(localized: "종일") : event.date.formatted(.dateTime.hour().minute().inApp)
    }

    // MARK: - 아이 프로필 필터

    /// 전체 · 아이별 고르기. 작은 동그라미와 이름을 한 줄로 (넘치면 옆으로 민다).
    private var childFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                childFilterChip(name: nil, label: String(localized: "전체"))
                ForEach(registeredChildren, id: \.self) { name in
                    childFilterChip(name: name, label: name)
                }
            }
        }
    }

    private func childFilterChip(name: String?, label: String) -> some View {
        let isSelected = childFilter == name
        return Button {
            withAnimation(reduceMotion ? nil : .default) { childFilter = name }
        } label: {
            HStack(spacing: 6) {
                ChildAvatarView(name: name, children: registeredChildren, size: 22)
                Text(label)
                    .font(.body.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Palette.ink : Palette.inkSub)
            }
            .padding(.leading, 6)
            .padding(.trailing, 12)
            .padding(.vertical, 5)
            .background(isSelected ? Palette.chip : .clear, in: Capsule())
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var registeredChildren: [String] {
        children.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private var filteredEvents: [ScannedEvent] {
        events.filter { event in
            if let childFilter, event.childName != childFilter { return false }
            switch typeFilter {
            case .all: return true
            case .oneTime: return !event.isRecurring
            case .recurring: return event.isRecurring
            }
        }
    }

    // MARK: - 데이터

    private var eventsByDay: [Date: [ScannedEvent]] {
        Dictionary(grouping: filteredEvents) { calendar.startOfDay(for: $0.date) }
    }

    /// 앞쪽 빈칸 포함 달력 셀 (nil = 빈칸)
    private var monthCells: [Date?] {
        guard let interval = calendar.dateInterval(of: .month, for: displayedMonth),
              let dayCount = calendar.range(of: .day, in: .month, for: interval.start)?.count
        else { return [] }
        // 주 시작 요일은 기기 설정을 따른다 (주간 보기의 dateInterval(.weekOfYear) 와 같은 기준)
        let leading = (calendar.component(.weekday, from: interval.start) - calendar.firstWeekday + 7) % 7
        var cells: [Date?] = Array(repeating: nil, count: leading)
        for offset in 0..<dayCount {
            cells.append(calendar.date(byAdding: .day, value: offset, to: interval.start))
        }
        return cells
    }

    private var selectedDayEvents: [ScannedEvent] {
        guard let selectedDay else { return [] }
        return (eventsByDay[calendar.startOfDay(for: selectedDay)] ?? [])
            .sorted { $0.date < $1.date }
    }

    private func nextEvent(after day: Date) -> ScannedEvent? {
        let dayEnd = calendar.startOfDay(for: day).addingTimeInterval(24 * 60 * 60)
        return filteredEvents.filter { $0.date >= dayEnd }.min { $0.date < $1.date }
    }

    // MARK: - 헤더

    /// 달력 띠: 달 이름 · 오늘 · 앞뒤 이동, 요일, 주(펼치면 월) 격자, 펼침 손잡이.
    private var calendarCard: some View {
        VStack(spacing: 0) {
            monthHeader
            Group {
                weekdayHeader
                if isWeekMode {
                    weekGrid.leeoPan(weekPanIndex)
                } else {
                    monthGrid.leeoPan(monthPanIndex)
                }
            }
            // 일곱 칸 격자는 폭이 정해져 있어 더 키우면 날짜가 잘린다 — 큰 글씨에서도 여기까지만.
            // (날짜·일정 수는 VoiceOver 와 아래 목록이 큰 글씨로 다시 알려 준다)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            collapseHandle
        }
        .padding(.horizontal, 8)
        .padding(.top, 4)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var monthHeader: some View {
        HStack(spacing: 0) {
            Text(displayedMonth, format: .dateTime.year().month(.wide).inApp)
                .font(.headline)
                .foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)
                .padding(.leading, 8)
            Spacer(minLength: 8)
            Button("오늘") {
                displayedMonth = Date()
                selectedDay = calendar.startOfDay(for: Date())
            }
            .font(.body.weight(.semibold))
            .frame(minWidth: 44, minHeight: 44)
            Button { moveMonth(-1) } label: {
                Image(systemName: "chevron.backward").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel(isWeekMode ? Text("이전 주") : Text("이전 달"))
            Button { moveMonth(1) } label: {
                Image(systemName: "chevron.forward").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel(isWeekMode ? Text("다음 주") : Text("다음 달"))
        }
        .buttonStyle(.borderless)
    }

    private func moveMonth(_ delta: Int) {
        if isWeekMode {
            // 주간 모드에서는 한 주씩 이동
            let anchor = selectedDay ?? displayedMonth
            if let next = calendar.date(byAdding: .weekOfYear, value: delta, to: anchor) {
                selectedDay = calendar.startOfDay(for: next)
                displayedMonth = next
            }
        } else if let next = calendar.date(byAdding: .month, value: delta, to: displayedMonth) {
            displayedMonth = next
            selectedDay = nil
        }
    }

    private var weekdayHeader: some View {
        HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { column in
                let weekday = (calendar.firstWeekday - 1 + column) % 7 + 1
                Text(calendar.veryShortStandaloneWeekdaySymbols[weekday - 1])
                    .font(.body.weight(.semibold))
                    .foregroundStyle(restDayColor(weekday) ?? Palette.inkSub)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.bottom, 4)
        .accessibilityHidden(true)   // 요일은 날짜 칸마다 읽어 준다
    }

    /// 쉬는 날 색: 일요일 빨강 · 토요일 남색.
    /// 아랍어(걸프)는 금 · 토가 주말이고 금요일이 일요일 자리라 금요일 빨강 · 토요일 남색.
    private func restDayColor(_ weekday: Int) -> Color? {
        switch weekday {
        case AppLocale.isArabic ? 6 : 1: return Palette.sunday
        case 7: return Palette.navy
        default: return nil
        }
    }

    // MARK: - 접이식 (월간 ↔ 주간)

    private func setWeekMode(_ collapsed: Bool) {
        guard isWeekMode != collapsed else { return }
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { isWeekMode = collapsed }
    }

    /// 접힘/펼침 핸들 (탭으로도 전환 가능)
    private var collapseHandle: some View {
        Button {
            setWeekMode(!isWeekMode)
        } label: {
            Image(systemName: isWeekMode ? "chevron.compact.down" : "chevron.compact.up")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Palette.inkSub)
                .frame(maxWidth: .infinity, minHeight: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isWeekMode ? String(localized: "월간 달력으로 펼치기") : String(localized: "주간 달력으로 접기"))
    }

    /// 선택한 날(없으면 오늘)이 속한 주.
    private var weekDays: [Date] {
        let anchor = selectedDay ?? displayedMonth
        guard let interval = calendar.dateInterval(of: .weekOfYear, for: anchor) else { return [] }
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: interval.start) }
    }

    // 카메라 기법 · 옆으로 돌리기: 앞뒤 주 · 달은 같은 달력의 옆자리다. 뒤로 가면 뒤쪽에서 들어온다.
    private var weekPanIndex: Int {
        let weeks = calendar.dateComponents([.weekOfYear], from: Date(timeIntervalSinceReferenceDate: 0),
                                            to: weekDays.first ?? displayedMonth).weekOfYear ?? 0
        return layoutDirection == .rightToLeft ? -weeks : weeks
    }

    private var monthPanIndex: Int {
        let parts = calendar.dateComponents([.year, .month], from: displayedMonth)
        let months = (parts.year ?? 0) * 12 + (parts.month ?? 0)
        return layoutDirection == .rightToLeft ? -months : months
    }

    private var weekGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 4) {
            ForEach(weekDays, id: \.self) { date in
                dayCell(date)
            }
        }
    }

    // MARK: - 그리드

    private var monthGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 4) {
            ForEach(Array(monthCells.enumerated()), id: \.offset) { _, date in
                if let date {
                    dayCell(date)
                } else {
                    Color.clear.frame(height: 46)
                }
            }
        }
    }

    private func dayCell(_ date: Date) -> some View {
        let day = calendar.component(.day, from: date)
        let weekday = calendar.component(.weekday, from: date)
        let isToday = calendar.isDateInToday(date)
        let isSelected = selectedDay.map { calendar.isDate($0, inSameDayAs: date) } ?? false
        let dayEvents = eventsByDay[calendar.startOfDay(for: date)] ?? []

        return Button {
            selectedDay = date
        } label: {
            VStack(spacing: 3) {
                Text("\(day)")
                    .font(.callout.weight(isToday || isSelected ? .bold : .regular))
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(isSelected ? .white : restDayColor(weekday) ?? Palette.ink)
                    .frame(width: 32, height: 32)
                    .background {
                        if isSelected {
                            Circle().fill(Palette.navyButton)
                        } else if isToday {
                            Circle().stroke(Palette.navy, lineWidth: 1.5)
                        }
                    }
                HStack(spacing: 2) {
                    // 아이별 색으로 일정 점 표시 (통합 보기에서 구분)
                    ForEach(dayEvents.prefix(3)) { event in
                        Circle()
                            .fill(event.color(children: registeredChildren))
                            // 밝은 아이 색 점은 흰 바탕에서 옅다 — 대비 증가에서는 테두리를 두른다
                            .overlay {
                                if contrast == .increased {
                                    Circle().strokeBorder(Palette.ink, lineWidth: 1)
                                }
                            }
                            .frame(width: 6, height: 6)
                    }
                }
                .frame(height: 7)
            }
            .frame(height: 46)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // "5" 만 읽히지 않게 — 날짜·요일, 오늘인지, 일정 수까지
        .accessibilityLabel(Text(date, format: .dateTime.month().day().weekday(.wide).inApp))
        .accessibilityValue(dayEvents.isEmpty ? Text(verbatim: "") : Text("일정 \(dayEvents.count)개"))
        .accessibilityHint(isToday ? Text("오늘") : Text(verbatim: ""))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - 선택한 날 일정

    /// 고른 날의 머리글과 일정들. 일정이 없으면 다음 일정을 미리 보여 준다.
    @ViewBuilder
    private var daySection: some View {
        if let selectedDay {
            dayHeadline(selectedDay)
                .plainRow(separator: false)
            if selectedDayEvents.isEmpty {
                emptyDayRow(selectedDay)
                    .plainRow(separator: false)
                if let next = nextEvent(after: selectedDay) {
                    nextEventRow(next)
                        .plainRow(separator: false)
                }
            } else {
                ForEach(selectedDayEvents) { event in
                    eventRow(event)
                        .plainRow(separator: true)
                        .swipeActions(edge: .trailing) {
                            if let onDelete {
                                Button(role: .destructive) {
                                    onDelete(event)
                                } label: {
                                    Label("삭제", systemImage: "trash")
                                }
                            }
                        }
                }
            }
        } else {
            Text("날짜를 선택하면 일정이 표시됩니다")
                .foregroundStyle(Palette.inkSub)
                .plainRow(separator: false)
        }
    }

    /// 고른 날 머리글. 오른쪽에 이 날 일정 추가(＋) · 공유 단추.
    private func dayHeadline(_ day: Date) -> some View {
        let date = day.formatted(.dateTime.month().day().weekday(.wide).inApp)
        let text = dayLabelIsWeekday(day) ? date : "\(dayLabel(day)) · \(date)"
        return HStack(spacing: 4) {
            Text(text)
                .font(.headline)
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let onAddEvent {
                Button {
                    onAddEvent(day)
                } label: {
                    headIcon("plus")
                }
                .accessibilityLabel(Text("이 날 일정 추가"))
            }
            // 선택한 날 일정을 카카오톡 등으로 텍스트 공유
            if !selectedDayEvents.isEmpty {
                ShareLink(item: EventSharing.daySummary(for: selectedDayEvents, on: day)) {
                    headIcon("square.and.arrow.up")
                }
                .accessibilityLabel(Text("이 날 일정 공유하기"))
            }
        }
        .buttonStyle(.plain)
    }

    /// 목록 머리의 작은 단추 (보이는 크기는 36, 누르는 자리는 44)
    private func headIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.body.weight(.semibold))
            .foregroundStyle(Palette.navy)
            .frame(width: 36, height: 36)
            .background(Palette.chip, in: Circle())
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }

    private func nextEventRow(_ next: ScannedEvent) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("다음 일정")
                .font(.body.weight(.semibold))
                .foregroundStyle(Palette.inkSub)
                .accessibilityAddTraits(.isHeader)
            HStack(alignment: .top, spacing: 12) {
                if !registeredChildren.isEmpty {
                    ChildAvatarView(name: next.childName.isEmpty ? nil : next.childName,
                                    children: registeredChildren, size: 28)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(next.title)
                        .font(.headline)
                        .foregroundStyle(Palette.ink)
                    Text(next.date, format: .dateTime.month().day().weekday().inApp)
                        .font(.body)
                        .foregroundStyle(Palette.inkSub)
                    if !next.supplies.isEmpty {
                        NoteChip(text: next.supplies)
                    }
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityValue(Text(verbatim: next.childName))
        }
        .padding(.top, 8)
    }

    /// "오늘"·"내일"·"어제"는 그대로, 나머지는 요일로.
    private func dayLabel(_ day: Date) -> String {
        if calendar.isDateInToday(day) { return String(localized: "오늘") }
        if calendar.isDateInTomorrow(day) { return String(localized: "내일") }
        if calendar.isDateInYesterday(day) { return String(localized: "어제") }
        return day.formatted(.dateTime.weekday(.wide).inApp)
    }

    private func dayLabelIsWeekday(_ day: Date) -> Bool {
        !(calendar.isDateInToday(day) || calendar.isDateInTomorrow(day) || calendar.isDateInYesterday(day))
    }

    private func emptyDayRow(_ day: Date) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle")
                .font(.title3)
                .accessibilityHidden(true)
            Text(calendar.isDateInToday(day) ? String(localized: "오늘은 챙길 일정이 없어요") : String(localized: "이 날은 일정이 없어요"))
                .font(.body)
        }
        .foregroundStyle(Palette.inkSub)
        .padding(.vertical, 6)
    }

    /// 일정 한 줄: 아이 색 동그라미 + 제목 + 시간, 준비물은 그 아래 노란 쪽지.
    private func eventRow(_ event: ScannedEvent) -> some View {
        HStack(alignment: .top, spacing: 12) {
            if !registeredChildren.isEmpty {
                ChildAvatarView(name: event.childName.isEmpty ? nil : event.childName,
                                children: registeredChildren, size: 28)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(event.title)
                        .font(.headline)
                        .foregroundStyle(Palette.ink)
                    if event.isRecurring {
                        Image(systemName: "repeat")
                            .font(.caption)
                            .foregroundStyle(Palette.inkSub)
                            .accessibilityLabel(Text("반복"))
                    }
                }
                Text(timeText(event))
                    .font(.body)
                    .foregroundStyle(Palette.inkSub)
                if !event.supplies.isEmpty {
                    NoteChip(text: event.supplies)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        // 동그라미는 읽지 않으니 누구의 일정인지 말로 알린다
        .accessibilityValue(Text(verbatim: event.childName))
    }
}

private extension View {
    /// 카드가 놓이는 줄: 줄 바탕 · 구분선 없이 좌우 16.
    func cardRow() -> some View {
        listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
    }

    /// 종이 바탕 위에 바로 놓이는 줄.
    func plainRow(separator: Bool) -> some View {
        listRowBackground(Color.clear)
            .listRowSeparator(separator ? .visible : .hidden)
            .listRowSeparatorTint(Palette.chip)
            .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 16))
    }
}

/// 달력에 보일 일정 유형 (오른쪽 위 메뉴).
enum MonthCalendarTypeFilter: String, CaseIterable, Identifiable {
    case all = "전체"
    case oneTime = "1회성"
    case recurring = "반복"
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .all: return "전체"
        case .oneTime: return "1회성"
        case .recurring: return "반복"
        }
    }

    var icon: String {
        switch self {
        case .all: return "list.bullet"
        case .oneTime: return "1.circle"
        case .recurring: return "repeat"
        }
    }
}

#Preview {
    NavigationStack {
        MonthCalendarView(events: [
            ScannedEvent(title: "현장체험 \"송도숲\"", date: .now, isAllDay: true,
                         notes: "편한 운동화, 물병", childName: "지호", rawText: ""),
            ScannedEvent(title: "생일파티", date: .now.addingTimeInterval(3600),
                         childName: "서연", rawText: ""),
        ], children: ["지호", "서연"]) { EmptyView() }
    }
}
