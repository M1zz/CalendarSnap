import SwiftUI
import PhotosUI
import LeeoKit

/// 아이 프로필(이름·사진·반) · 알림 시점 · 캘린더 미러링 설정 화면.
struct SettingsView: View {
    @Binding var settings: ReminderSettings
    /// 해당 아이의 저장된 일정 수 (삭제 확인 문구용)
    var childEventCount: (String) -> Int = { _ in 0 }
    /// 아이 삭제 확정 시 호출 — 일정·프로필 사진 등 연쇄 삭제
    var onDeleteChild: (String) -> Void = { _ in }

    @Environment(\.dismiss) private var dismiss
    @State private var avatarTargetIndex: Int?
    @State private var showAvatarPicker = false
    @State private var avatarItem: PhotosPickerItem?
    @State private var avatarRefresh = 0   // 사진 변경 후 아바타 다시 그리기용
    @State private var pendingDeleteIndex: Int?   // 삭제 확인 대기 중인 아이
    @State private var classEditIndex: Int?       // 반 입력 중인 아이
    @State private var classEditText = ""
    @State private var purchases = PurchaseManager.shared
    @ObservedObject private var syncManager = FamilySyncManager.shared
    @State private var paywall: PaywallRequest?
    @State private var showGraduation = false
    @State private var showManageSubscriptions = false

    var body: some View {
        NavigationStack {
            Form {
                Group {
                planSection

                Section {
                    ForEach(settings.childNames.indices, id: \.self) { i in
                        HStack(spacing: 12) {
                            Button {
                                guard unlocked(.childPhoto) else {
                                    paywall = PaywallRequest(highlight: .childPhoto)
                                    return
                                }
                                avatarTargetIndex = i
                                showAvatarPicker = true
                            } label: {
                                ChildAvatarView(name: settings.childNames[i],
                                                children: settings.childNames,
                                                size: 40, isSelected: false)
                                    .id(avatarRefresh)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("\(settings.childNames[i]) 프로필 사진"))
                            VStack(alignment: .leading, spacing: 4) {
                                TextField("이름 (예: 지호)", text: $settings.childNames[i])
                                    .textInputAutocapitalization(.never)
                                classButton(for: i)
                            }
                        }
                    }
                    .onDelete { offsets in
                        // 바로 지우지 않고 확인부터 (일정도 함께 삭제되므로)
                        pendingDeleteIndex = offsets.first
                    }
                    Button {
                        if needsPlusForAnotherChild {
                            paywall = PaywallRequest(highlight: .moreChildren)
                        } else {
                            settings.childNames.append("")
                        }
                    } label: {
                        HStack {
                            Label("아이 추가", systemImage: "plus.circle.fill")
                            if needsPlusForAnotherChild {
                                Spacer()
                                PlanLockBadge(feature: .moreChildren)
                            }
                        }
                    }
                } header: {
                    Text("아이")
                }

                if !sharingBelowReminders {
                    familySharing
                }

                Section {
                    ForEach(ReminderOption.allCases) { option in
                        Toggle(isOn: binding(for: option)) {
                            Label {
                                HStack(spacing: 6) {
                                    Text(option.title)
                                    // 켜려고 누르면 Plus 페이월이 뜬다.
                                    if let feature = PlanFeature.required(for: option), !unlocked(feature) {
                                        PlanLockBadge(feature: feature)
                                    }
                                }
                            } icon: {
                                Image(systemName: option.systemImage)
                            }
                        }
                        .tint(Palette.navyButton)

                    }
                } header: {
                    Text("알림 시점")
                } footer: {
                    Text("종일 일정(소풍·현장학습 등)은 ‘전날 저녁’과 ‘당일 아침’ 알림만 울립니다.")
                }

                Section {
                    Toggle(isOn: $settings.mirrorToCalendar) {
                        Label("애플 캘린더에도 추가", systemImage: "calendar")
                    }
                    .tint(Palette.navyButton)
                } footer: {
                    Text("켜면 \(calendarNamesDescription) 달력에 일정이 등록돼요. iOS 캘린더 앱에서 해당 달력을 ‘공유’하면 배우자·가족과 자동으로 동기화됩니다.")
                }

                if sharingBelowReminders {
                    familySharing
                }

                Section {
                    // 피드백 보내기 + 리뷰 남기기 + 버전(7탭→개발자 모드→인박스). 전부 LeeoKit 제공.
                    LeeoSupportSection<CalendarSnapSpec>()
                    NavigationLink(LeeoRoadmapText.entry) { RoadmapScreen() }
                    LeeoShareAppLink<CalendarSnapSpec>()
                } header: {
                    Text("지원")
                }
                }
                .listRowBackground(Palette.card)
            }
            .scrollContentBackground(.hidden)
            .background(Palette.paper)
            .navigationTitle("알림 설정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: { Label("완료", systemImage: "checkmark") }
                        .tint(Palette.navyButton)   // 꽉 찬 단추의 흰 체크가 다크에서도 읽히게
                }
            }
            // 반 입력 팝업
            .alert(classAlertTitle, isPresented: .constant(classEditIndex != nil)) {
                TextField("반 이름 (예: 무궁화)", text: $classEditText)
                Button("저장") {
                    if let i = classEditIndex, settings.childNames.indices.contains(i) {
                        settings.childClasses[settings.childNames[i]] =
                            classEditText.trimmingCharacters(in: .whitespaces)
                    }
                    classEditIndex = nil
                    classEditText = ""
                }
                Button("취소", role: .cancel) {
                    classEditIndex = nil
                    classEditText = ""
                }
            } message: {
                Text("반을 입력하면 통신문에서 다른 반 전용 일정을 자동으로 걸러줘요.")
            }
            .confirmationDialog(deleteDialogTitle,
                                isPresented: .constant(pendingDeleteIndex != nil),
                                titleVisibility: .visible) {
                Button("삭제", role: .destructive) {
                    confirmDeleteChild()
                }
                Button("취소", role: .cancel) { pendingDeleteIndex = nil }
            } message: {
                Text(deleteDialogMessage)
            }
            .sheet(item: $paywall) { request in
                PaywallView(highlight: request.highlight, headline: request.headline)
            }
            .sheet(isPresented: $showGraduation) {
                LeeoGraduationOfferView(graduate: purchases.product(PurchaseManager.graduateID)) {
                    await purchases.refresh()
                }
            }
            .manageSubscriptionsSheet(isPresented: $showManageSubscriptions)
            .photosPicker(isPresented: $showAvatarPicker, selection: $avatarItem, matching: .images)
            .onChange(of: avatarItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let uiImage = UIImage(data: data),
                       let index = avatarTargetIndex,
                       settings.childNames.indices.contains(index) {
                        // 원본 사진을 풀고 줄이는 일은 메인 밖에서 (큰 사진에서 화면이 멈췄다)
                        let name = settings.childNames[index]
                        await Task.detached { ChildAvatarStore.save(uiImage, for: name) }.value
                        avatarRefresh += 1
                    }
                    avatarItem = nil
                }
            }
        }
    }

    /// 스토어 스크린샷(-demoScreen settings)은 알림 시점이 주인공이라, 일정 공유 섹션을 그 아래로 내린다.
    private var sharingBelowReminders: Bool {
        #if DEBUG
        return ScreenshotDemo.isOn && ScreenshotDemo.screen == "settings"
        #else
        return false
        #endif
    }

    private var calendarNamesDescription: String {
        let names = settings.childNames
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        // 아랍어는 «» 와 ، 로 묶는다 (‘’ 는 오른쪽에서 왼쪽 글 속에서 짝이 어긋나 보인다)
        let (open, close, comma) = AppLocale.isArabic ? ("«", "»", "، ") : ("‘", "’", ", ")
        guard !names.isEmpty else { return open + CalendarService.calendarName(for: "") + close }
        return names.map { open + CalendarService.calendarName(for: $0) + close }.joined(separator: comma)
    }

    // MARK: - 아이 삭제 확인

    private var pendingDeleteName: String {
        guard let i = pendingDeleteIndex, settings.childNames.indices.contains(i) else { return "" }
        return settings.childNames[i].trimmingCharacters(in: .whitespaces)
    }

    private var deleteDialogTitle: String {
        pendingDeleteName.isEmpty ? String(localized: "아이 삭제") : String(localized: "'\(pendingDeleteName)' 삭제")
    }

    private var deleteDialogMessage: String {
        let name = pendingDeleteName
        guard !name.isEmpty else { return String(localized: "이 아이를 삭제할까요?") }
        let count = childEventCount(name)
        return count > 0
            ? String(localized: "\(name)의 일정 \(count)개와 프로필 사진이 함께 삭제됩니다. 되돌릴 수 없어요.", locale: AppLocale.locale)
            : String(localized: "\(name)의 프로필이 삭제됩니다. 되돌릴 수 없어요.")
    }

    private func confirmDeleteChild() {
        defer { pendingDeleteIndex = nil }
        guard let i = pendingDeleteIndex, settings.childNames.indices.contains(i) else { return }
        let rawName = settings.childNames[i]
        let name = rawName.trimmingCharacters(in: .whitespaces)
        settings.childClasses[rawName] = nil
        settings.childNames.remove(at: i)
        if !name.isEmpty {
            onDeleteChild(name)   // 일정·프로필 사진 연쇄 삭제
        }
    }

    // MARK: - 반 입력

    /// 반이 없으면 "반을 추가해주세요" 버튼, 있으면 "OO반 ✏️" 표시.
    private func classButton(for index: Int) -> some View {
        let className = (settings.childNames.indices.contains(index)
                         ? settings.childClasses[settings.childNames[index]] ?? "" : "")
            .trimmingCharacters(in: .whitespaces)
        return Button {
            classEditIndex = index
            classEditText = className
        } label: {
            if className.isEmpty {
                Label("반을 추가해주세요", systemImage: "plus.circle")
                    .font(.caption)
                    .foregroundStyle(.tint)
            } else {
                HStack(spacing: 4) {
                    Text(className.hasSuffix("반") ? className : String(localized: "\(className)반"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Palette.chip, in: Capsule())
                    Image(systemName: "pencil")
                        .font(.caption2)
                        .foregroundStyle(Palette.inkSub)
                        .accessibilityHidden(true)
                }
                .accessibilityHint(Text("반 입력"))
            }
        }
        .buttonStyle(.plain)
    }

    private var classAlertTitle: String {
        guard let i = classEditIndex, settings.childNames.indices.contains(i),
              !settings.childNames[i].trimmingCharacters(in: .whitespaces).isEmpty
        else { return String(localized: "반 입력") }
        return String(localized: "\(settings.childNames[i])의 반")
    }

    /// 잠긴 알림 시점은 켜려고 할 때 페이월을 띄운다. 끄는 일은 언제나 된다.
    /// 칸이 내려가 잠긴 시점은 켜져 있어도 울리지 않으므로(→ NotificationManager) 꺼진 것으로 보인다.
    private func binding(for option: ReminderOption) -> Binding<Bool> {
        let feature = PlanFeature.required(for: option)
        return Binding(
            get: { settings.options.contains(option) && feature.map(unlocked) ?? true },
            set: { isOn in
                if isOn, let feature, !unlocked(feature) {
                    paywall = PaywallRequest(highlight: feature)
                } else if isOn {
                    settings.options.insert(option)
                } else {
                    settings.options.remove(option)
                }
            })
    }

    // MARK: - 요금제

    /// 이 기능을 지금 써도 되는가.
    /// 남이 공유한 가족 일정에 참여한 사람은 그 집 아이들을 그대로 다룬다 — 초대받은 사람은 무료다.
    private func unlocked(_ feature: PlanFeature) -> Bool {
        if purchases.allows(feature) { return true }
        return syncManager.role == .participant && (feature == .moreChildren || feature == .childPhoto)
    }

    /// 무료 한도(아이 1명)를 채웠는가. 이미 넣은 아이는 칸과 상관없이 그대로 보이고 지울 수 있다.
    private var needsPlusForAnotherChild: Bool {
        guard !unlocked(.moreChildren) else { return false }
        return settings.childNames.count >= Plan.freeChildLimit
    }

    /// 공유를 새로 만드는 주인만 Pro 를 확인한다. 이미 공유 중이거나 초대받은 사람은 그대로 쓴다.
    private var familySharing: some View {
        FamilySharingSection(canStartSharing: purchases.allows(.familySharing)) {
            paywall = PaywallRequest(highlight: .familySharing)
        }
    }

    private var planSection: some View {
        Section {
            if purchases.isKnown {
                // 산 사람은 눌러서 내 회원 카드로 들어간다
                LeeoPlanLink<CalendarSnapSpec>(purchases.tier.plan) {
                    LabeledContent("지금 쓰는 칸", value: purchases.tier.title)
                } plans: {
                    PaywallView()
                }
            }
            if purchases.tier < .pro {
                Button {
                    paywall = PaywallRequest()
                } label: {
                    Label("요금제 보기", systemImage: "sparkles")
                }
            }
            if purchases.subscription != nil {
                Button {
                    showManageSubscriptions = true
                } label: {
                    Label("구독 관리", systemImage: "creditcard")
                }
                // 구독 중인 사람이 언제든 평생으로 옮겨 갈 길. 산 뒤 해지 화면으로 바로 안내한다.
                if purchases.product(PurchaseManager.graduateID) != nil, !purchases.ownsLifetime(.pro) {
                    Button {
                        showGraduation = true
                    } label: {
                        Label(LeeoLadderText.switchToLifetimeEntry, systemImage: "graduationcap")
                    }
                }
            }
            LeeoTipJarLink<CalendarSnapSpec>(tipJar: CalendarSnapSpec.tipJar)
            if let first = purchases.store.gifts.first, let last = purchases.store.gifts.last {
                GiftLink(first: first, last: last, gifts: purchases.store.gifts)
            }
            Button {
                Task { await purchases.restore() }
            } label: {
                Label("구매 복원", systemImage: "arrow.clockwise")
            }
            .disabled(purchases.isWorking)
            // 복원할 것을 찾지 못하면 살짝 흔든다 (이유는 아래 작은 글에)
            .leeoShake(trigger: purchases.failureMessage, when: purchases.failureMessage != nil)
        } header: {
            Text(LeeoTipText.planSection)
        } footer: {
            if purchases.isEarlyUser {
                Text("요금제가 생기기 전부터 쓰신 분이라 Pro가 그대로 열려 있어요.")
            } else if let message = purchases.failureMessage, purchases.tier == .free {
                Text(message)
            }
        }
    }
}

#Preview {
    SettingsView(settings: .constant(.default))
}

// MARK: - 선물하기

/// 설정 ▸ 선물하기. 들어가면 칸 · 기간(Plus · Pro 1개월 · 1년)을 고르고 선물하는 한 화면이다(LeeoKit `LeeoGiftPickerView`).
/// ⚠️ 상품이 App Store 에서 와야 줄이 선다(`isAvailable`). 이미 보냈거나 결제만 되고 코드를 못 받은 선물이 있으면 늘 선다.
/// ⚠️ 선물 엔진은 따로 지켜본다 — 상품은 앱이 뜬 뒤에 온다. 적힌 순서대로 불러오므로 마지막이 오면 다 온 것이다.
/// ⚠️ 선물 화면 문구는 LeeoKit 카탈로그(`LeeoGiftText`)에 있다. 설정 줄 "선물하기" 만 앱 카탈로그에 있다.
private struct GiftLink: View {
    @ObservedObject var first: LeeoGiftStore
    @ObservedObject var last: LeeoGiftStore
    let gifts: [LeeoGiftStore]
    @State private var showSupport = false

    private var senders: [LeeoGiftStore] {
        gifts.filter { $0.isAvailable || $0.pendingCount > 0 || !$0.sentGifts.isEmpty }
    }

    var body: some View {
        let senders = self.senders
        if !senders.isEmpty {
            NavigationLink {
                LeeoGiftPickerView<CalendarSnapSpec>(gifts: senders, showsRedeemLink: false,
                                                     onContactSupport: { showSupport = true })
                    .sheet(isPresented: $showSupport) {
                        NavigationStack {
                            LeeoFeedbackView<CalendarSnapSpec>(initialType: .bug,
                                                               extraInfo: gifts.flatMap(\.supportLines),
                                                               initialCategory: .purchase)
                        }
                    }
            } label: {
                Label("선물하기", systemImage: "gift")
            }
        }
    }
}
