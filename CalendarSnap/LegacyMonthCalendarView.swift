//
//  LegacyMonthCalendarView.swift
//  CalendarSnap (아이일정)
//
//  지금 달력 탭 — 설정 ▸ 앞으로 만들 기능 ▸ 새 디자인을 켜지 않았을 때 보이는 화면.
//  ⚠️ 새 디자인을 모두에게 내는 배포에서 이 파일을 지운다.
//

import SwiftUI
import LeeoKit

/// 추출·저장된 일정을 월간 달력 그리드로 보여주는 화면 (달력 탭).
/// 일정이 있는 날에는 점이 표시되고, 날짜를 누르면 아래에 그날 일정이 나옵니다.
struct LegacyMonthCalendarView: View {
    let events: [ScannedEvent]
    let children: [String]
    /// 선택한 날짜에 일정 직접 추가 (달력 탭 → "이 날 일정 추가")
    var onAddEvent: ((Date) -> Void)?
    /// 저장된 일정 삭제 (행을 밀어서)
    var onDelete: ((ScannedEvent) -> Void)?

    @State private var displayedMonth = Date.appNow
    @State private var selectedDay: Date? = Calendar.app.startOfDay(for: .appNow)
    @State private var childFilter: String?          // nil = 통합(전체)
    @State private var typeFilter: MonthCalendarTypeFilter = .all
    /// true면 선택한 주만 보이는 접힌 상태.
    /// 달력 탭의 본래 목적이 "오늘 무슨 일정이 있는지" 보는 것이라,
    /// 기본은 주간으로 접어 오늘 일정에 화면을 내준다. (핸들·스와이프로 월간 펼침)
    @State private var isWeekMode = true
    @State private var lastListOffset: CGFloat = 0
    private let router = ScanRouter.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.dynamicTypeSize) private var typeSize

    private var calendar: Calendar { .app }

    private typealias TypeFilter = MonthCalendarTypeFilter

    var body: some View {
        VStack(spacing: 0) {
            monthHeader
                .padding(.horizontal)
                .padding(.vertical, 8)
            if registeredChildren.count >= 2 {
                childAvatarBar
                    .padding(.horizontal)
                    .padding(.bottom, 10)
            }
            Group {
                weekdayHeader
                Group {
                    if isWeekMode {
                        weekGrid.leeoPan(weekPanIndex)
                    } else {
                        monthGrid.leeoPan(monthPanIndex)
                    }
                }
                .padding(.horizontal, 8)
            }
            // 일곱 칸 격자는 폭이 정해져 있어 더 키우면 날짜가 잘린다 — 큰 글씨에서도 여기까지만.
            // (날짜·일정 수는 VoiceOver 와 아래 목록이 큰 글씨로 다시 알려 준다)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            // 달력 영역을 위로 쓸면 주간으로 접고, 아래로 쓸면 월간으로 펼침
            .gesture(
                DragGesture(minimumDistance: 15)
                    .onEnded { value in
                        if value.translation.height < -20 {
                            setWeekMode(true)
                        } else if value.translation.height > 20 {
                            setWeekMode(false)
                        }
                    }
            )
            collapseHandle
            Divider()
            eventList
        }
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

    // MARK: - 아이 프로필 필터

    private var childAvatarBar: some View {
        HStack(spacing: 18) {
            ChildAvatarButton(name: nil, label: String(localized: "전체"),
                              children: registeredChildren,
                              isSelected: childFilter == nil) {
                withAnimation { childFilter = nil }
            }
            ForEach(registeredChildren, id: \.self) { name in
                ChildAvatarButton(name: name, label: name,
                                  children: registeredChildren,
                                  isSelected: childFilter == name) {
                    withAnimation { childFilter = name }
                }
            }
            Spacer()
        }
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

    private var monthHeader: some View {
        HStack {
            Button { moveMonth(-1) } label: { Image(systemName: "chevron.backward") }
                .accessibilityLabel(isWeekMode ? Text("이전 주") : Text("이전 달"))
            Spacer()
            Text(displayedMonth, format: .dateTime.year().month(.wide).inApp)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button("오늘") {
                displayedMonth = .appNow
                selectedDay = calendar.startOfDay(for: .appNow)
            }
            .font(.body)
            Button { moveMonth(1) } label: { Image(systemName: "chevron.forward") }
                .accessibilityLabel(isWeekMode ? Text("다음 주") : Text("다음 달"))
        }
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
                    .foregroundStyle(restDayColor(weekday).map(AnyShapeStyle.init) ?? AnyShapeStyle(.secondary))
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.bottom, 4)
        .accessibilityHidden(true)   // 요일은 날짜 칸마다 읽어 준다
    }

    /// 쉬는 날 색: 일요일 빨강 · 토요일 파랑.
    /// 아랍어(걸프)는 금 · 토가 주말이고 금요일이 일요일 자리라 금요일 빨강 · 토요일 파랑.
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
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 3)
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
                    Color.clear.frame(height: 44)
                }
            }
        }
    }

    private func dayCell(_ date: Date) -> some View {
        let day = calendar.component(.day, from: date)
        let weekday = calendar.component(.weekday, from: date)
        let isToday = dayOffset(date) == 0
        let isSelected = selectedDay.map { calendar.isDate($0, inSameDayAs: date) } ?? false
        let dayEvents = eventsByDay[calendar.startOfDay(for: date)] ?? []

        return Button {
            selectedDay = date
        } label: {
            VStack(spacing: 3) {
                Text("\(day)")
                    .font(.callout.weight(isToday || isSelected ? .bold : .regular))
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(isSelected ? AnyShapeStyle(.white)
                                     : restDayColor(weekday).map(AnyShapeStyle.init) ?? AnyShapeStyle(.primary))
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
                            .frame(width: 5, height: 5)
                    }
                }
                .frame(height: 6)
            }
            .frame(height: 44)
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

    private var eventList: some View {
        List {
            // 스크롤 오프셋 마커: 목록을 위로 스크롤하면 달력을 주간으로 접음
            Color.clear
                .frame(height: 0)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                .background(
                    GeometryReader { geo in
                        Color.clear.preference(key: LegacyListScrollOffsetKey.self,
                                               value: geo.frame(in: .global).minY)
                    }
                )

            if let selectedDay {
                Section {
                    dayHeadline(selectedDay)
                        .listRowSeparator(.hidden)
                    if selectedDayEvents.isEmpty {
                        emptyDayRow(selectedDay)
                            .listRowSeparator(.hidden)
                    } else {
                        ForEach(selectedDayEvents) { event in
                            eventRow(event)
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
                }

                if onAddEvent != nil || !selectedDayEvents.isEmpty {
                    Section {
                        if let onAddEvent {
                            Button {
                                onAddEvent(selectedDay)
                            } label: {
                                Label("이 날 일정 추가", systemImage: "plus.circle.fill")
                            }
                        }
                        // 선택한 날 일정을 카카오톡 등으로 텍스트 공유
                        if !selectedDayEvents.isEmpty {
                            ShareLink(item: EventSharing.daySummary(for: selectedDayEvents, on: selectedDay)) {
                                Label("이 날 일정 공유하기", systemImage: "square.and.arrow.up")
                            }
                        }
                    }
                }

                // 선택한 날에 일정이 없으면 다음 일정을 미리 보여줌
                if selectedDayEvents.isEmpty, let next = nextEvent(after: selectedDay) {
                    Section("다음 일정") {
                        rowLayout {
                            Text(next.date, format: .dateTime.month().day().weekday().inApp)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.tint)
                                .frame(width: typeSize.isAccessibilitySize ? nil : 64, alignment: .leading)
                                .padding(.top, 1)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(next.title)
                                    .font(.body.weight(.medium))
                                if !next.notes.isEmpty {
                                    Text(next.notes)
                                        .font(.body)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .padding(.vertical, 2)
                        .accessibilityElement(children: .combine)
                    }
                }
            } else {
                Text("날짜를 선택하면 일정이 표시됩니다")
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 1)   // 마커 행이 공간을 차지하지 않도록
        .onPreferenceChange(LegacyListScrollOffsetKey.self) { y in
            defer { lastListOffset = y }
            guard lastListOffset != 0 else { return }
            let delta = y - lastListOffset
            // 목록을 위로 스크롤(내용이 올라감) → 주간으로 접기
            if delta < -6, !isWeekMode {
                lastListOffset = 0   // 접히면서 생기는 레이아웃 변화 무시
                setWeekMode(true)
            }
        }
    }

    /// 선택한 날(기본 오늘)을 큼지막하게 알려주는 머리글.
    private func dayHeadline(_ day: Date) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        // 큰 글씨가 요일이면 옆 글씨는 날짜만 — 요일을 두 번 말하지 않는다.
        let monthDay = Date.FormatStyle.dateTime.month().day()
        let dateFormat = dayLabelIsWeekday(day) ? monthDay.inApp : monthDay.weekday(.wide).inApp
        return layout {
            Text(dayLabel(day))
                .font(.largeTitle.bold())
                .foregroundStyle(dayOffset(day) == 0 ? AnyShapeStyle(.tint)
                                                             : AnyShapeStyle(.primary))
            Text(day, format: dateFormat)
                .font(.body)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer()
        }
        .padding(.top, 4)
        .padding(.bottom, 2)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// 시간 | 내용 두 칸 — 손쉬운 사용 글자 크기에서는 시간을 위에 얹는다
    private func rowLayout<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        return layout { content() }
    }

    /// "오늘"·"내일"·"어제"는 그대로, 나머지는 요일로.
    private func dayLabel(_ day: Date) -> String {
        if dayOffset(day) == 0 { return String(localized: "오늘") }
        if dayOffset(day) == 1 { return String(localized: "내일") }
        if dayOffset(day) == -1 { return String(localized: "어제") }
        return day.formatted(.dateTime.weekday(.wide).inApp)
    }

    /// 오늘에서 며칠 떨어진 날인가 (어제 -1 · 오늘 0 · 내일 1)
    private func dayOffset(_ day: Date) -> Int? {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: .appNow), to: calendar.startOfDay(for: day)).day
    }

    private func dayLabelIsWeekday(_ day: Date) -> Bool {
        !(-1...1).contains(dayOffset(day) ?? .max)
    }

    private func emptyDayRow(_ day: Date) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle")
                .font(.title2)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(dayOffset(day) == 0 ? String(localized: "오늘은 챙길 일정이 없어요") : String(localized: "이 날은 일정이 없어요"))
                .font(.title3)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 8)
    }

    private func eventRow(_ event: ScannedEvent) -> some View {
        rowLayout {
            Text(event.isAllDay ? String(localized: "종일") : event.date.formatted(.dateTime.hour().minute().inApp))
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.6)   // "Ganztägig"·"Весь день" 같은 긴 말도 한 줄로
                .foregroundStyle(.tint)
                .frame(width: typeSize.isAccessibilitySize ? nil : 76, alignment: .leading)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if !event.childName.isEmpty {
                        Text(event.childName)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(registeredChildren.contains(event.childName) ? Palette.kidInk : Palette.paper)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(event.color(children: registeredChildren), in: Capsule())
                    }
                    Text(event.title)
                        .font(.title3.weight(.semibold))
                    if event.isRecurring {
                        Image(systemName: "repeat")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel(Text("반복"))
                    }
                }
                if !event.notes.isEmpty {
                    Text(event.notes)
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

/// 일정 목록 스크롤 감지용 (위로 스크롤 시 달력 접기).
private struct LegacyListScrollOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

#Preview {
    LegacyMonthCalendarView(events: [
        ScannedEvent(title: "현장체험 \"송도숲\"", date: .now, isAllDay: true,
                     notes: "자연 생태교육 동물체험", childName: "지호", rawText: ""),
        ScannedEvent(title: "생일파티", date: .now.addingTimeInterval(3600),
                     childName: "서연", rawText: ""),
    ], children: ["지호", "서연"])
}
