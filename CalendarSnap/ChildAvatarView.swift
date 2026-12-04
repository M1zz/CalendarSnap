import SwiftUI

/// 아이 프로필 원형 아바타.
/// 사진이 있으면 사진, 없으면 이름 첫 글자 + 아이 색. name이 nil이면 "전체(통합)" 아바타.
struct ChildAvatarView: View {
    let name: String?
    let children: [String]
    var size: CGFloat = 44
    var isSelected = false
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        avatar
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay {
                Circle()
                    .inset(by: -3)
                    .stroke(isSelected ? Color.accentColor : .clear, lineWidth: 2.5)
            }
            // 밝은 아이 색은 흰 바탕과 대비가 낮다 — 대비 증가에서는 테두리를 둘러 동그라미가 또렷이 보이게 한다
            .overlay {
                if contrast == .increased {
                    Circle().strokeBorder(Palette.ink, lineWidth: 1)
                }
            }
            .animation(.easeOut(duration: 0.15), value: isSelected)
            // 이름은 곁에 쓰인 글이나 부르는 쪽 라벨이 말한다 — 첫 글자·사람 모양은 읽지 않는다
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var avatar: some View {
        if let name, let uiImage = ChildAvatarStore.image(for: name) {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFill()
        } else if let name, let initial = name.first {
            Circle()
                .fill(children.contains(name) ? ScannedEvent.color(for: name, children: children) : Palette.chip)
                .overlay {
                    // 아이 색 위 글자는 늘 짙은 색 (모든 아이 색과 7:1 이상)
                    Text(String(initial))
                        .font(.system(size: size * 0.42, weight: .bold))
                        .foregroundStyle(children.contains(name) ? Palette.kidInk : Palette.ink)
                }
        } else {
            Circle()
                .fill(Palette.chip)
                .overlay {
                    Image(systemName: "person.2.fill")
                        .font(.system(size: size * 0.36))
                        .foregroundStyle(Palette.inkSub)
                }
        }
    }
}

/// 아바타 + 이름 라벨 버튼 (달력 필터·스캔 아이 선택에 공용).
struct ChildAvatarButton: View {
    let name: String?
    let label: String
    let children: [String]
    let isSelected: Bool
    var size: CGFloat = 44
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                ChildAvatarView(name: name, children: children, size: size, isSelected: isSelected)
                Text(label)
                    .font(.caption2.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Palette.ink : Palette.inkSub)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
