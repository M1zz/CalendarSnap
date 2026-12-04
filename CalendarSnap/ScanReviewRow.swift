import SwiftUI

// MARK: - 준비물 쪽지

/// 준비물은 어디서나 같은 노란 쪽지 모양이다.
struct NoteChip: View {
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: "backpack.fill")
                .imageScale(.small)
                .accessibilityHidden(true)
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Palette.noteInk)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Palette.note, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

// MARK: - 단추

/// 화면에 하나뿐인 주요 단추. 남색 바탕에 흰 글자.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Palette.navyButton, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .opacity(configuration.isPressed || !isEnabled ? 0.6 : 1)
            .contentShape(Rectangle())
    }
}

/// 주요 단추 곁의 작은 단추. 옅은 칸에 본문 글자.
struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(Palette.chip, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle())
    }
}

// MARK: - 읽어 온 일정 한 줄

/// 읽어 온 일정 한 줄. 날짜 · 제목 · 시간 · 준비물 쪽지 · 아이가 한눈에 보이고,
/// 누르면 그 자리에서 펼쳐져 고치는 칸이 나온다.
struct ScanReviewRow: View {
    @Binding var event: ScannedEvent
    let children: [String]
    let isExpanded: Bool
    let onToggle: () -> Void

    @ScaledMetric(relativeTo: .title2) private var dateWidth: CGFloat = 44
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: onToggle) { summary }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityValue(event.childName.isEmpty ? Text(verbatim: "") : Text(verbatim: event.childName))
                .accessibilityHint(Text("고칠 칸을 펼칩니다"))
                .accessibilityAddTraits(isExpanded ? .isSelected : [])
            if isExpanded {
                editor
            }
        }
        .padding(.vertical, 4)
    }

    // 접힌 한 줄: 날짜 | 제목 · 시간 · 준비물 | 아이
    private var summary: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Text(event.date, format: .dateTime.day().inApp)
                    .font(.title2.bold())
                    .foregroundStyle(Palette.ink)
                Text(event.date, format: .dateTime.weekday(.abbreviated).inApp)
                    .font(.caption)
                    .foregroundStyle(Palette.inkSub)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(width: dateWidth)
            // 날짜 · 요일은 한 번에 읽는다
            .accessibilityElement()
            .accessibilityLabel(Text(event.date, format: .dateTime.month().day().weekday(.wide).inApp))

            VStack(alignment: .leading, spacing: 3) {
                Text(event.title)
                    .font(.headline)
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.leading)
                Text(event.isAllDay ? String(localized: "종일")
                     : event.date.formatted(.dateTime.hour().minute().inApp))
                    .font(.subheadline)
                    .foregroundStyle(Palette.inkSub)
                if event.supplies.isEmpty {
                    Text("준비물 없음")
                        .font(.subheadline)
                        .foregroundStyle(Palette.inkSub)
                } else {
                    NoteChip(text: event.supplies)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if !children.isEmpty {
                ChildAvatarView(name: event.childName.isEmpty ? nil : event.childName,
                                children: children, size: 28)
            }
        }
        .frame(minHeight: 44, alignment: .top)
        .contentShape(Rectangle())
    }

    // 펼친 칸: 지금까지의 고치기 칸 그대로 (제목 · 종일 · 일시 · 준비물 · 아이)
    private var editor: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("제목", text: $event.title, axis: .vertical)
                .font(.body.weight(.semibold))
                .modifier(FieldBox())

            Toggle("종일", isOn: $event.isAllDay)
                .tint(Palette.navyButton)

            DatePicker("일시", selection: $event.date,
                       displayedComponents: event.isAllDay ? [.date] : [.date, .hourAndMinute])

            TextField("준비물·메모 (예: 도시락 지참)", text: $event.notes, axis: .vertical)
                .lineLimit(1...3)
                .modifier(FieldBox())

            if !children.isEmpty {
                Picker("아이", selection: $event.childName) {
                    ForEach(children, id: \.self) { name in
                        Text(name).tag(name)
                    }
                    Text("공통").tag("")
                }
                .pickerStyle(.menu)
                .frame(minHeight: 44)
            }

            if !event.rawText.isEmpty {
                Text(event.rawText)
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSub)
                    .lineLimit(typeSize.isAccessibilitySize ? 3 : 2)
            }
        }
        .font(.body)
        .foregroundStyle(Palette.ink)
        .padding(.leading, typeSize.isAccessibilitySize ? 0 : dateWidth + 12)
    }
}

private struct FieldBox: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .background(Palette.chip, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
