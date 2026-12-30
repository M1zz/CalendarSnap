import AppIntents
import SwiftUI
import PhotosUI
import LeeoKit

/// 챙긴 일정이 이만큼 쌓였을 때 응원을 부탁한다. 큰 것부터.
enum CalendarSnapTipMoments {
    static let events = [200, 100, 30]

    static func reached(events total: Int) -> [LeeoTipMoment] {
        events.filter { total >= $0 }.map { threshold in
            LeeoTipMoment(id: "events.\(threshold)",
                          message: String(localized: "지금까지 아이 일정 \(total)개를 챙겼어요",
                                          locale: AppLocale.locale,
                                          comment: "Tip ask card: number of child schedule entries saved in the app"))
        }
    }
}

struct ContentView: View {
    @State private var pickedItems: [PhotosPickerItem] = []
    /// 이번 스캔 세션에서 올린 사진들 (페이지 스와이프로 확인)
    @State private var scannedImages: [UIImage] = []
    @State private var showPhotoViewer = false
    @State private var photoViewerIndex = 0
    /// 저장된 일정 (첫 화면 달력·위젯·공유의 원본)
    @State private var savedEvents: [ScannedEvent] = EventStore.load()
    /// 이번에 추가한 사진에서 추출된 일정 원본 (반 필터 적용 전)
    @State private var scannedAll: [ScannedEvent] = []
    /// 읽어 온 일정 확인 화면에 표시되는 일정 (아이 반에 맞게 필터됨 — 저장하면 비워짐)
    @State private var scanned: [ScannedEvent] = []
    @State private var settings: ReminderSettings = ReminderSettingsStore.load()
    @State private var isProcessing = false
    @State private var showCamera = false
    /// Siri · 단축어로 들어온 스캔 요청 (→ ScanNoticeIntent.swift)
    @Bindable private var scanRouter = ScanRouter.shared
    @State private var showPasteText = false
    @State private var showSettings = false
    @State private var errorMessage: String?
    @State private var resultMessage: String?
    @State private var savedBanner = false
    /// 읽어 온 일정 확인에서 펼쳐 고치는 줄 (한 번에 하나)
    @State private var expandedEventID: ScannedEvent.ID?
    /// 닫기를 누르면 읽어 온 것을 버릴지 묻는다
    @State private var showDiscardScan = false
    // 이번 스캔이 어느 아이의 달력인지
    @State private var selectedChild = ""
    // 다른 아이일정 사용자에게 받은 데이터 가져오기 결과
    @State private var importMessage: String?
    // 일정 직접 추가
    @State private var showAddEvent = false
    @State private var addEventDate = Date()
    // 아이 미등록 상태에서 저장 시 이름을 물어보는 팝업
    @State private var showAskChild = false
    @State private var newChildName = ""
    // 자동 아이 추정으로 인한 선택 변경 시, 전체 재배정을 건너뛰기 위한 플래그
    @State private var suppressRestamp = false
    // 가족 공유 상태 (참여/종료 안내 메시지 표시용)
    @ObservedObject private var syncManager = FamilySyncManager.shared
    // 저장된 일정 중 다른 반 전용으로 보이는 것 정리 제안
    @State private var otherClassEvents: [ScannedEvent] = []
    @State private var otherClassNames: Set<String> = []
    @State private var showClassCleanup = false
    // 아이폰 듀오: 펴면 찍기 · 읽어 온 일정이 왼쪽(세로면 아래), 달력이 오른쪽(위) 판에 선다 (LeeoKit Fold)
    @Environment(\.foldLayout) private var fold
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // 요금제 (→ PurchaseManager). 위젯 · 두 달째 · 구독 졸업 제안이 여기서 뜬다.
    @State private var purchases = PurchaseManager.shared
    @State private var paywall: PaywallRequest?
    @State private var showGraduation = false
    /// 첫 실행 안내(→ OnboardingView). 끝에서 고른 대로 닫힌 뒤 카메라나 앨범을 연다.
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding = false
    @State private var showOnboarding = false
    @State private var afterOnboarding = OnboardingView.Outcome.skipped
    @State private var showPhotoPicker = false
    @Environment(\.scenePhase) private var scenePhase
    /// 설정 ▸ 앞으로 만들 기능 ▸ 새 디자인. 꺼져 있으면(기본) 지금 화면(스캔 · 달력 탭)을 그린다.
    @AppStorage(LeeoPreview.key("design.new")) private var newDesign = false
    // 지금 화면(탭): 이미 저장된 일정이 있으면 달력 탭으로 시작
    @State private var selectedTab = EventStore.load().isEmpty ? 0 : 1
    /// 지금 화면(탭): 펼치면서 달력 탭을 스캔 탭으로 돌렸다. 접으면 달력 탭으로 돌아간다.
    @State private var foldMovedCalendar = false

    var body: some View {
        Group {
            if !newDesign {
                legacyTabs
            } else if fold.isUnfolded {
                // 펴면 왼쪽(세로면 아래) 찍기 · 읽어 온 일정 | 오른쪽(위) 달력 — 저장한 일정이 바로 옆 달력에 선다.
                FoldSplitView {
                    if isReviewing { reviewScreen } else { scanPane }
                } result: {
                    homeScreen(showsScanBar: false)
                        .environment(\.foldLayout, .single)
                }
            } else {
                // 달력이 첫 화면이다. 알림장을 읽으면 확인 화면이 그 위를 덮고, 저장하거나 닫으면 달력으로 돌아온다.
                ZStack {
                    homeScreen(showsScanBar: true)
                        .accessibilityHidden(isReviewing)
                    if isReviewing {
                        reviewScreen
                            .transition(.move(edge: .bottom))
                    }
                }
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: isReviewing)
        // LeeoKit 화면(지원 · 의견 · 할인 창)도 같은 색으로. 단추 글자가 흰색이라 accent 는 단추 남색을 준다.
        .leeoStyle(LeeoStyle(accent: Palette.navyButton, bg: Palette.paper, surface: Palette.card,
                             surfaceAlt: Palette.chip, text: Palette.ink, textMuted: Palette.inkSub))
        .overlay { if isProcessing { processingOverlay } }
        .sheet(isPresented: $showCamera) {
            CameraPicker { photo in
                Task {
                    let captured = await decodedOffMain(photo)
                    scannedImages.append(captured)
                    if await runOCR(on: captured) == 0 {
                        errorMessage = String(localized: "일정으로 인식할 텍스트를 찾지 못했습니다.\n글씨가 선명하게 나오도록 다시 찍어보세요.")
                    }
                }
            }
            .ignoresSafeArea()
        }
        // 어린이집 문자·카카오톡 메시지를 붙여넣어 일정으로 추출
        .sheet(isPresented: $showPasteText) {
            PasteTextView { text in
                Task { await runParse(on: text) }
            }
        }
        // 확인 화면에서 아이를 바꾸면 읽어 온 일정 전체를 그 아이로 재배정하고 반 필터도 다시 적용
        .onChange(of: selectedChild) { _, newChild in
            // 자동 추정에 의한 변경은 해당 사진 분량만 배정되므로 전체 재배정 생략
            if suppressRestamp {
                suppressRestamp = false
                refreshScanned()
                return
            }
            guard !newChild.isEmpty, !scannedAll.isEmpty else { return }
            scannedAll = scannedAll.map { event in
                var e = event
                e.childName = newChild
                return e
            }
            refreshScanned()
        }
        // 목록에서의 편집(제목·시간·아이 등)을 원본에도 반영
        .onChange(of: scanned) { _, edited in
            for event in edited {
                if let i = scannedAll.firstIndex(where: { $0.id == event.id }) {
                    scannedAll[i] = event
                }
            }
        }
        // 읽어 온 것이 다 없어지면(저장 · 버리기 · 마지막 줄 지우기) 사진과 펼친 줄도 치운다
        .onChange(of: isReviewing) { _, reviewing in
            if !reviewing {
                scannedImages = []
                expandedEventID = nil
            }
        }
        .onChange(of: pickedItems) { _, items in
            guard !items.isEmpty else { return }
            Task {
                // 여러 장(통신문 I/II, 달력 등)을 한 번에 스캔해 일정 누적
                var added = 0
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let picked = UIImage(data: data) {
                        let uiImage = await decodedOffMain(picked)
                        scannedImages.append(uiImage)
                        added += await runOCR(on: uiImage)
                    }
                }
                pickedItems = []
                if added == 0 {
                    errorMessage = String(localized: "일정으로 인식할 텍스트를 찾지 못했습니다.\n글씨가 선명하게 나오도록 다시 찍어보세요.")
                }
            }
        }
        // 저장 결과 · 아이 추정 안내는 작은 글로만 나오니 VoiceOver 에는 말로 알린다
        .onChange(of: resultMessage) { _, message in
            if let message, !message.isEmpty { AccessibilityNotification.Announcement(message).post() }
        }
        #if DEBUG
        .onAppear { applyScreenshotDemo() }
        #endif
        .onAppear { if needsOnboarding { showOnboarding = true } }
        .fullScreenCover(isPresented: $showOnboarding, onDismiss: {
            switch afterOnboarding {
            case .camera: showCamera = true
            case .photos: showPhotoPicker = true
            case .skipped, .later: break
            }
        }) {
            OnboardingView(settings: $settings) { outcome in
                // 처음 한 번만 뜬다 (needsOnboarding) — 허브 품질 탭의 온보딩 칸
                LeeoAnalyticsCenter.track(.custom(name: outcome == .skipped ? "onboarding_skipped" : "onboarding_completed",
                                                  parameters: [:]))
                hasSeenOnboarding = true
                ReminderSettingsStore.save(settings)   // 적은 아이 이름 · 고른 알림 시점
                if selectedChild.isEmpty, let first = registeredChildren.first { selectedChild = first }
                afterOnboarding = outcome
                showOnboarding = false
            }
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $pickedItems, maxSelectionCount: 10, matching: .images)
        // 다른 사용자가 보낸 .aischedule 파일을 열면 일정을 채워줌
        .onOpenURL { url in
            // 잠긴 위젯을 누르면 Pro 페이월 (→ ScheduleWidget)
            if url == Plan.paywallURL {
                paywall = PaywallRequest(highlight: .widget)
                return
            }
            // 제어 센터 · 잠금 화면의 '알림장 찍기' 단추 (→ ScheduleWidget 의 NoticeCameraControl)
            if url == ScanRouter.cameraURL {
                showCamera = true
                return
            }
            handleIncomingFile(url)
        }
        // 영수증을 읽어 칸을 정한다. 켤 때와 돌아올 때마다.
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await purchases.refresh()
            offerGraduationIfDue()
        }
        // 할인 기간이면 앱을 연 뒤 한 번 할인 배너를 띄운다. 단추는 요금제를 연다 (LeeoKit).
        .leeoSaleBanner { if paywall == nil { paywall = PaywallRequest() } }
        .sheet(item: $paywall) { request in
            PaywallView(highlight: request.highlight, headline: request.headline)
        }
        .sheet(isPresented: $showGraduation) {
            LeeoGraduationOfferView(graduate: purchases.product(PurchaseManager.graduateID)) {
                await purchases.refresh()
            }
        }
        .onChange(of: scanRouter.cameraRequest) { showCamera = true }
        // 단축어가 넘긴 글은 붙여넣기와 같은 길로 읽는다 (→ AddEventsFromTextIntent)
        .onChange(of: scanRouter.text, initial: true) { _, text in
            guard let text else { return }
            scanRouter.text = nil
            selectedTab = 0   // 읽어 온 일정 확인은 스캔 탭에 선다
            Task { await runParse(on: text) }
        }
        // Siri · Spotlight 에서 연 일정은 첫 화면 달력이 그 날로 간다 (→ MonthCalendarView)
        // 지금 화면(탭)에서는 달력 탭으로 옮겨야 달력이 그 날로 간다
        .onChange(of: scanRouter.eventDay, initial: true) { _, day in
            if day != nil { selectedTab = 1 }
        }
        .onChange(of: scanRouter.images.count, initial: true) { _, count in
            guard count > 0 else { return }
            let images = scanRouter.images
            scanRouter.images = []
            selectedTab = 0   // 읽어 온 일정 확인은 스캔 탭에 선다
            Task {
                var added = 0
                for photo in images {
                    let image = await decodedOffMain(photo)
                    scannedImages.append(image)
                    added += await runOCR(on: image)
                }
                if added == 0 {
                    errorMessage = String(localized: "일정으로 인식할 텍스트를 찾지 못했습니다.\n글씨가 선명하게 나오도록 다시 찍어보세요.")
                }
            }
        }
        // 가족 공유로 받은 원격 변경을 화면·알림·캘린더에 반영
        .onReceive(NotificationCenter.default.publisher(for: .familyDataDidChange)) { _ in
            applyFamilyDataChange()
        }
        // 공유 참여/종료 등 일정 공유 안내
        .alert("일정 공유", isPresented: .constant(syncManager.infoMessage != nil)) {
            Button("확인") { syncManager.infoMessage = nil }
        } message: {
            Text(syncManager.infoMessage ?? "")
        }
        // 앱 시작 시 이미 저장돼 있는 다른 반 일정을 발견하면 정리 제안
        .onAppear {
            offerOtherClassCleanup()
        }
        .confirmationDialog("다른 반 일정 정리", isPresented: $showClassCleanup, titleVisibility: .visible) {
            Button("일정 \(otherClassEvents.count)개 삭제", role: .destructive) {
                removeOtherClassEvents()
            }
            Button("남겨두기", role: .cancel) {
                otherClassEvents = []
                otherClassNames = []
            }
        } message: {
            Text("등록된 아이의 반이 아닌 \(otherClassSummary) 일정 \(otherClassEvents.count)개가 저장돼 있어요. 삭제할까요?")
        }
        // 설정 시트와 오류 알림은 첫 화면 · 확인 화면 어디서든 열리도록 맨 바깥에 부착
        .sheet(isPresented: $showSettings, onDismiss: {
            settings.childNames = settings.childNames
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            ReminderSettingsStore.save(settings)
            adoptOrphanEventsIfPossible()
            refreshScanned()   // 반이 바뀌었을 수 있으니 필터 재적용
            offerOtherClassCleanup()   // 반 입력/변경 시 기존 저장분도 정리 제안
        }) {
            SettingsView(settings: $settings,
                         childEventCount: { name in
                             savedEvents.filter { $0.childName == name }.count
                         },
                         onDeleteChild: { name in
                             deleteChild(name)
                         })
        }
        .alert("오류", isPresented: .constant(errorMessage != nil)) {
            Button("확인") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
        .alert("가져오기 완료", isPresented: .constant(importMessage != nil)) {
            Button("확인") { importMessage = nil }
        } message: {
            Text(importMessage ?? "")
        }
        // 올린 사진 크게 보기 (스와이프 + 핀치 줌)
        .fullScreenCover(isPresented: $showPhotoViewer) {
            PhotoViewerView(images: scannedImages, index: photoViewerIndex)
                .foldConfined()
        }
        .sheet(isPresented: $showAddEvent) {
            AddEventView(children: registeredChildren,
                         initialDate: addEventDate,
                         initialChild: selectedChild.isEmpty ? (registeredChildren.first ?? "") : selectedChild) { newEvent in
                addManualEvent(newEvent)
            }
        }
        // 아이가 등록돼 있지 않으면 저장 전에 누구의 일정인지 물어봄
        .alert("누구의 일정인가요?", isPresented: $showAskChild) {
            TextField("아이 이름 (예: 지호)", text: $newChildName)
            Button("저장") {
                let name = newChildName.trimmingCharacters(in: .whitespaces)
                newChildName = ""
                guard !name.isEmpty else { return }
                settings.childNames.append(name)
                ReminderSettingsStore.save(settings)
                selectedChild = name
                Task { await addAllEvents() }
            }
            Button("취소", role: .cancel) { newChildName = "" }
        } message: {
            Text("아이를 등록하면 일정이 아이별로 관리되고 알림에도 이름이 함께 표시돼요.")
        }
    }

    /// 직접 추가한 일정은 즉시 저장 + 위젯 갱신 + (권한 있으면) 알림 예약.
    /// 새 아이 이름이 입력됐다면 아이도 함께 등록.
    private func addManualEvent(_ event: ScannedEvent) {
        let name = event.childName.trimmingCharacters(in: .whitespaces)
        if !name.isEmpty, !settings.childNames.contains(name) {
            settings.childNames.append(name)
            ReminderSettingsStore.save(settings)
        }
        if selectedChild.isEmpty { selectedChild = name }

        savedEvents = (savedEvents + [event]).sorted { $0.date < $1.date }
        EventStore.save(savedEvents)
        Task {
            if await NotificationManager.authorizationStatus() == .authorized {
                await NotificationManager.schedule(for: savedEvents, settings: settings)
            }
        }
    }

    /// 주인 없는(공통) 일정 복구: 등록된 아이가 정확히 1명이면 그 아이에게 자동 배정.
    /// (아이 없이 일정을 만들었다가 나중에 아이를 등록한 경우,
    ///  통합에는 보이는데 아이 필터에는 없는 모순을 방지)
    private func adoptOrphanEventsIfPossible() {
        let names = registeredChildren
        guard names.count == 1, savedEvents.contains(where: { $0.childName.isEmpty }) else { return }
        savedEvents = savedEvents.map { event in
            var e = event
            if e.childName.isEmpty { e.childName = names[0] }
            return e
        }
        EventStore.save(savedEvents)
    }

    // MARK: - 다른 반 일정 정리

    /// 저장된 일정 중 "OO반" 표기가 명시된, 등록된 아이들 반이 아닌 일정을 찾아 삭제를 제안.
    private func offerOtherClassCleanup() {
        let myClasses = registeredChildren.compactMap { settings.childClasses[$0] }
        guard !myClasses.isEmpty else { return }
        let found = EventParser.otherClassEvents(in: savedEvents, myClasses: myClasses)
        guard !found.events.isEmpty else { return }
        otherClassEvents = found.events
        otherClassNames = found.classes
        showClassCleanup = true
    }

    private var otherClassSummary: String {
        otherClassNames.sorted().prefix(3).map { String(localized: "\($0)반") }.joined(separator: "·")
    }

    private func removeOtherClassEvents() {
        let ids = Set(otherClassEvents.map(\.id))
        otherClassEvents = []
        otherClassNames = []
        guard !ids.isEmpty else { return }
        savedEvents.removeAll { ids.contains($0.id) }
        EventStore.save(savedEvents)
        Task {
            if await NotificationManager.authorizationStatus() == .authorized {
                await NotificationManager.schedule(for: savedEvents, settings: settings)
            }
        }
    }

    /// 가족 공유 원격 변경 반영: 로컬 스토어를 다시 읽고 알림·캘린더 미러링을 갱신.
    private func applyFamilyDataChange() {
        savedEvents = EventStore.load()
        settings = ReminderSettingsStore.load()
        refreshScanned()
        Task {
            if await NotificationManager.authorizationStatus() == .authorized {
                await NotificationManager.schedule(for: savedEvents, settings: settings)
            }
            if settings.mirrorToCalendar, await CalendarService.requestAccess() {
                _ = try? await CalendarService.addEventsInBackground(savedEvents)   // 기존 중복 제외 로직 활용
            }
        }
    }

    /// 다른 아이일정 사용자가 공유한 데이터 파일 가져오기.
    private func handleIncomingFile(_ url: URL) {
        guard url.pathExtension.lowercased() == EventSharing.packageExtension else { return }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        do {
            let package = try EventSharing.importPackage(from: try Data(contentsOf: url))

            // 아이 목록 병합
            for name in package.children where !name.isEmpty && !settings.childNames.contains(name) {
                settings.childNames.append(name)
            }
            ReminderSettingsStore.save(settings)

            // 일정 병합 (중복 제외)
            let fresh = newEvents(package.events, excluding: savedEvents)
            savedEvents = (savedEvents + fresh).sorted { $0.date < $1.date }
            EventStore.save(savedEvents)

            selectedTab = 1   // 지금 화면(탭)에서는 가져온 일정이 보이는 달력 탭으로
            let skipped = package.events.count - fresh.count
            importMessage = String(localized: "일정 \(fresh.count)개를 가져왔어요.", locale: AppLocale.locale)
                + (skipped > 0 ? String(localized: " (이미 있는 \(skipped)개 제외)", locale: AppLocale.locale) : "")

            // 알림 권한이 이미 있으면 가져온 일정까지 포함해 재예약
            Task {
                if await NotificationManager.authorizationStatus() == .authorized {
                    await NotificationManager.schedule(for: savedEvents, settings: settings)
                }
            }
        } catch {
            errorMessage = String(localized: "일정 데이터를 가져오지 못했습니다.\n아이일정 앱에서 내보낸 파일인지 확인해주세요.")
        }
    }

    // MARK: - 화면

    /// 읽어 온 일정이 남아 있는 동안 확인 화면을 띄운다.
    private var isReviewing: Bool { !scannedAll.isEmpty }

    /// 첫 화면: 챙길 것 쪽지 · 달력 · 고른 날 일정. 아래에 알림장 찍기.
    private func homeScreen(showsScanBar: Bool) -> some View {
        NavigationStack {
            MonthCalendarView(events: savedEvents, children: settings.childNames,
                              onAddEvent: { date in
                                  addEventDate = date
                                  showAddEvent = true
                              },
                              onDelete: { event in
                                  savedEvents.removeAll { $0.id == event.id }
                                  EventStore.save(savedEvents)
                              }) {
                // 방금 일정을 저장한 자리. 쌓인 일정이 숫자로 보일 때만, 드물게 응원을 부탁한다.
                // 응원 부탁은 이미 Pro 를 가진 사람에게만.
                if savedBanner, purchases.tier == .pro {
                    LeeoTipAskSlot<CalendarSnapSpec>(tipJar: CalendarSnapSpec.tipJar,
                                                     reached: CalendarSnapTipMoments.reached(events: savedEvents.count))
                }
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel(Text("설정"))
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if showsScanBar { scanBar }
            }
        }
    }

    /// 펼친 화면의 왼쪽 판(읽어 온 일정이 없을 때): 안내와 찍기 단추.
    private var scanPane: some View {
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
        }
        .multilineTextAlignment(.center)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.paper)
        .safeAreaInset(edge: .bottom, spacing: 0) { scanBar }
    }

    /// 아래 고정: 큰 "알림장 찍기" 하나, 그 밑에 앨범 · 문자 붙여넣기.
    private var scanBar: some View {
        VStack(spacing: 8) {
            if savedBanner {
                VStack(spacing: 2) {
                    Label(String(localized: "저장 완료! 달력·위젯에서 확인하세요"), systemImage: "checkmark.circle.fill")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Palette.ink)
                    if let resultMessage {
                        Text(resultMessage)
                            .font(.body)
                            .foregroundStyle(Palette.inkSub)
                    }
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
            Button {
                showCamera = true
                // Siri 가 "알림장 찍기" 를 이 앱의 일로 배우게
                IntentDonationManager.shared.donate(intent: ScanNoticeIntent())
            } label: {
                Label("알림장 찍기", systemImage: "camera.fill")
            }
            .buttonStyle(PrimaryButtonStyle())

            HStack(spacing: 8) {
                // 통신문·달력 여러 장을 한 번에 선택 가능
                PhotosPicker(selection: $pickedItems, maxSelectionCount: 10, matching: .images) {
                    Label("앨범에서", systemImage: "photo.on.rectangle")
                }
                // 문자·카카오톡 메시지 붙여넣기
                Button {
                    showPasteText = true
                } label: {
                    Label("문자 붙여넣기", systemImage: "doc.on.clipboard")
                }
            }
            .buttonStyle(QuietButtonStyle())
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
        // 늘 떠 있는 띠라 아주 큰 글씨에서 화면을 다 덮지 않게 여기까지만 키운다 (그 위는 길게 눌러 크게 보기)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .background(Palette.paper)
        .overlay(alignment: .top) {
            Rectangle().fill(Palette.chip).frame(height: 1)
        }
    }

    // MARK: - 읽어 온 일정 확인

    /// 읽어 온 일정이 걸친 달들 (달이 바뀌면 머리글을 단다)
    private var reviewMonths: [Date] {
        var seen = Set<Date>()
        return scanned.sorted { $0.date < $1.date }.compactMap { event in
            let month = monthStart(event.date)
            return seen.insert(month).inserted ? month : nil
        }
    }

    private func monthStart(_ date: Date) -> Date {
        let calendar = Calendar.app
        return calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
    }

    private var reviewScreen: some View {
        NavigationStack {
            List {
                Text("틀린 곳만 눌러서 고치세요. 필요 없는 일정은 밀어서 지웁니다.")
                    .font(.body)
                    .foregroundStyle(Palette.inkSub)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))

                childPickerSection

                ForEach(reviewMonths, id: \.self) { month in
                    Section {
                        ForEach($scanned) { $event in
                            if monthStart(event.date) == month {
                                ScanReviewRow(event: $event, children: registeredChildren,
                                              isExpanded: expandedEventID == event.id) {
                                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
                                        expandedEventID = expandedEventID == event.id ? nil : event.id
                                    }
                                }
                                // 카메라 기법 · 초점 이동: 한 줄을 펼쳐 고치는 동안 나머지 줄이 물러난다
                                .leeoFocus(expandedEventID == event.id, active: expandedEventID != nil)
                                .listRowBackground(Palette.card)
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) {
                                        removeScanned(event.id)
                                    } label: {
                                        Label("삭제", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    } header: {
                        Text(month, format: .dateTime.year().month(.wide).inApp)
                            .font(.body.weight(.heavy))
                            .foregroundStyle(Palette.navy)
                            .textCase(nil)
                    }
                }

                photoStrip
                reminderSummarySection
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(.compact)
            .scrollContentBackground(.hidden)
            .background(Palette.paper)
            .navigationTitle(Text("읽어 온 일정 \(scanned.count)개"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showDiscardScan = true
                    } label: {
                        Label("닫기", systemImage: "xmark")
                    }
                }
            }
            // 닫으면 읽어 온 것이 사라지니 한 번 묻는다 (예전의 휴지통)
            .confirmationDialog("스캔 결과 지우기", isPresented: $showDiscardScan) {
                Button("스캔 결과 지우기", role: .destructive) { discardScan() }
                Button("취소", role: .cancel) {}
            }
            // 저장을 놓치지 않도록 화면 하단에 항상 보이는 저장 바
            .safeAreaInset(edge: .bottom, spacing: 0) { saveBar }
        }
        .background(Palette.paper)
    }

    private func removeScanned(_ id: ScannedEvent.ID) {
        scanned.removeAll { $0.id == id }
        scannedAll.removeAll { $0.id == id }
    }

    private func discardScan() {
        scannedAll = []
        scanned = []
        scannedImages = []
        resultMessage = nil
        savedBanner = false
    }

    // MARK: - Sections

    /// 이번에 올린 사진들. 누르면 크게 본다 (스와이프 + 핀치 줌).
    @ViewBuilder
    private var photoStrip: some View {
        if !scannedImages.isEmpty {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(scannedImages.indices, id: \.self) { i in
                            Button {
                                photoViewerIndex = i
                                showPhotoViewer = true
                            } label: {
                                Image(uiImage: scannedImages[i])
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 64, height: 64)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("사진 크게 보기"))
                        }
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
            }
        }
    }

    @ViewBuilder
    private var childPickerSection: some View {
        let names = registeredChildren
        if names.count >= 2 {
            Section {
                HStack(spacing: 18) {
                    ForEach(names, id: \.self) { name in
                        ChildAvatarButton(name: name, label: name,
                                          children: names,
                                          isSelected: selectedChild == name,
                                          size: 40) {
                            withAnimation { selectedChild = name }
                        }
                    }
                    Spacer()
                }
                .padding(.vertical, 4)
                .onAppear {
                    if selectedChild.isEmpty { selectedChild = names[0] }
                }
            } header: {
                Text("누구의 일정인가요?")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Palette.inkSub)
                    .textCase(nil)
            }
            .listRowBackground(Palette.card)
        }
    }

    /// 저장한 일정이 하나도 없는 새 설치에서만 안내를 띄운다. 이미 쓰던 사람은 본 것으로 둔다.
    private var needsOnboarding: Bool {
        #if DEBUG
        // `-ForceOnboarding`: 쓰던 사람이어도 안내를 띄운다. 출시 빌드에는 없다.
        if ProcessInfo.processInfo.arguments.contains("-ForceOnboarding") { return !hasSeenOnboarding }
        #endif
        guard !hasSeenOnboarding else { return false }
        #if DEBUG
        if ScreenshotDemo.isOn { return false }
        #endif
        guard savedEvents.isEmpty else {
            hasSeenOnboarding = true
            return false
        }
        return true
    }

    private var registeredChildren: [String] {
        settings.childNames.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private var reminderSummarySection: some View {
        Section("알림 설정") {
            Button {
                showSettings = true
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        if !registeredChildren.isEmpty {
                            Text(registeredChildren.joined(separator: " · "))
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Palette.ink)
                        }
                        Text(reminderSummaryText)
                            .font(.body)
                            .foregroundStyle(Palette.inkSub)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer()
                    Image(systemName: "chevron.forward")
                        .font(.caption)
                        .foregroundStyle(Palette.inkSub)
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(.plain)
        }
        .listRowBackground(Palette.card)
    }

    /// 하단 고정 저장 바 — 읽어 온 일정을 저장해야 알림·달력에 반영된다는 것을 놓치지 않게.
    private var saveBar: some View {
        VStack(spacing: 6) {
            // 아이 추정 안내 등 ("…의 문서로 인식했어요")
            if let resultMessage {
                Text(resultMessage)
                    .font(.body)
                    .foregroundStyle(Palette.inkSub)
                    .multilineTextAlignment(.center)
            }
            Button {
                if registeredChildren.isEmpty {
                    showAskChild = true   // 아이부터 물어보고 저장
                } else {
                    Task { await addAllEvents() }
                }
            } label: {
                Label(String(localized: "일정 \(scanned.count)개 저장 + 알림 받기", locale: AppLocale.locale),
                      systemImage: "calendar.badge.plus")
                    .leeoRolling(scanned.count)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(scanned.isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
        // 늘 떠 있는 띠라 아주 큰 글씨에서 화면을 다 덮지 않게 여기까지만 키운다 (그 위는 길게 눌러 크게 보기)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .background(Palette.paper)
        .overlay(alignment: .top) {
            Rectangle().fill(Palette.chip).frame(height: 1)
        }
    }

    private var reminderSummaryText: String {
        let selected = ReminderOption.allCases.filter { settings.options.contains($0) }
        let times = selected.isEmpty ? String(localized: "알림 없음") : selected.map(\.title).joined(separator: AppLocale.isArabic ? "، " : ", ")
        let cal = settings.mirrorToCalendar ? String(localized: " · 캘린더에도 추가") : ""
        return times + cal
    }

    private var processingOverlay: some View {
        ZStack {
            LeeoScrim()
            VStack(spacing: 12) {
                ProgressView()
                Text("처리 중…")
                    .font(.body)
            }
            .padding(24)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: - Actions

    /// 사진 한 장을 OCR → 파싱해 현재 목록에 누적. 추가된 일정 수를 반환.
    @discardableResult
    /// 사진은 처음 그릴 때 메인에서 풀린다 — 큰 사진이면 화면이 멈춘다. 미리 메인 밖에서 풀어 둔다.
    private func decodedOffMain(_ image: UIImage) async -> UIImage {
        await image.byPreparingForDisplay() ?? image
    }

    private func runOCR(on image: UIImage) async -> Int {
        isProcessing = true
        savedBanner = false
        resultMessage = nil
        defer { isProcessing = false }
        do {
            let recognized = try await OCRService.recognizeLines(in: image)

            // 달력 격자 사진이면 셀 위치 기반 파싱, 아니면 줄 단위(통신문·안내문) 파싱으로 폴백
            var parsed = CalendarGridParser.parse(lines: recognized)
            if parsed.isEmpty {
                parsed = EventParser.parse(recognized: recognized)
            }
            let added = ingest(parsed)
            // 아무것도 못 읽은 사진은 남기지 않는다 (확인 화면이 뜨지 않으니 볼 곳이 없다)
            if scannedAll.isEmpty { scannedImages = [] }
            return added
        } catch {
            if scannedAll.isEmpty { scannedImages = [] }
            errorMessage = error.localizedDescription
            return 0
        }
    }

    /// 붙여넣은 문자·카카오톡 메시지를 파싱해 현재 목록에 누적. 추가된 일정 수를 반환.
    @discardableResult
    private func runParse(on text: String) async -> Int {
        isProcessing = true
        savedBanner = false
        resultMessage = nil
        defer { isProcessing = false }

        let parsed = EventParser.parseMessage(text)
        let added = ingest(parsed)
        if added == 0 {
            errorMessage = String(localized: "이 문자에서 날짜가 있는 일정을 찾지 못했습니다.\n날짜(예: 7월 12일)나 '내일·금요일' 같은 표현이 있는지 확인해주세요.")
        }
        return added
    }

    /// 파싱된 일정을 아이 자동추정·중복제거 후 이번 스캔 목록에 누적. 추가된 개수 반환.
    /// (사진 OCR·문자 붙여넣기 두 입력 경로가 공통으로 사용)
    @discardableResult
    private func ingest(_ parsed: [ScannedEvent]) -> Int {
        // 과거 일정 패턴(반 이름·고유 어휘)으로 어느 아이의 문서인지 자동 추정
        if registeredChildren.count >= 2,
           let guessed = EventParser.guessChild(for: parsed,
                                                history: savedEvents,
                                                children: registeredChildren,
                                                classes: settings.childClasses),
           guessed != selectedChild {
            suppressRestamp = true
            selectedChild = guessed
            resultMessage = String(localized: "일정 패턴을 보고 '\(guessed)'의 문서로 인식했어요. 아니라면 위에서 바꿔주세요.")
        }

        // 선택된 아이(미선택이면 첫 아이)로 표시 후 이번 스캔 목록에 누적
        // (이미 저장돼 있거나 이번 스캔에 있는 일정은 중복 제외)
        let assignChild = selectedChild.isEmpty ? (registeredChildren.first ?? "") : selectedChild
        let stamped = parsed.map { event -> ScannedEvent in
            var e = event.movingSuppliesOutOfTitle()
            if e.childName.isEmpty { e.childName = assignChild }
            return e
        }
        let fresh = newEvents(stamped, excluding: savedEvents + scannedAll)
        scannedAll = (scannedAll + fresh).sorted { $0.date < $1.date }
        refreshScanned()
        return fresh.count
    }

    /// 이번 스캔 결과를 저장소에 병합 + 알림 예약 + (옵션) 애플 캘린더 미러링.
    /// 저장이 끝나면 스캔 작업 공간(사진·추출 목록)은 비워짐.
    private func addAllEvents() async {
        guard !scanned.isEmpty else { return }
        isProcessing = true
        savedBanner = false
        defer { isProcessing = false }

        ReminderSettingsStore.save(settings)

        // 아이 미지정 일정은 현재 선택된 아이(미선택이면 첫 아이)로 표시
        let assignChild = selectedChild.isEmpty ? (registeredChildren.first ?? "") : selectedChild
        let stamped = scanned.map { event in
            var e = event
            if e.childName.isEmpty { e.childName = assignChild }
            return e
        }

        // 저장소에 병합 (중복 제외)
        let fresh = newEvents(stamped, excluding: savedEvents)
        savedEvents = (savedEvents + fresh).sorted { $0.date < $1.date }
        EventStore.save(savedEvents)   // 위젯 갱신
        if !fresh.isEmpty {
            LeeoAnalyticsCenter.track(.custom(name: "scan_events_saved", parameters: [:]))
        }

        // 스캔 작업 공간 비우기 — 확인 화면이 닫히고 첫 화면 달력으로 돌아간다
        scannedAll = []
        scanned = []
        scannedImages = []

        var messages: [String] = []

        // 1) 로컬 알림 — 앱이 직접 알림을 담당
        if settings.options.isEmpty {
            messages.append(String(localized: "알림 시점이 꺼져 있어요"))
        } else {
            let granted = await NotificationManager.requestAuthorization()
            if granted {
                let n = await NotificationManager.schedule(for: savedEvents, settings: settings)
                messages.append(String(localized: "알림 \(n)개 예약", locale: AppLocale.locale))
            } else {
                messages.append(String(localized: "알림 권한이 필요해요 (설정에서 허용)"))
            }
        }

        // 2) 애플 캘린더 미러링 (선택)
        if settings.mirrorToCalendar {
            let calGranted = await CalendarService.requestAccess()
            if calGranted {
                do {
                    let result = try await CalendarService.addEventsInBackground(savedEvents)
                    var msg = String(localized: "캘린더 \(result.added)개 추가", locale: AppLocale.locale)
                    if result.skipped > 0 { msg += String(localized: " (중복 \(result.skipped)개 제외)", locale: AppLocale.locale) }
                    if result.removed > 0 { msg += String(localized: " · 쌓여 있던 중복 \(result.removed)개 정리", locale: AppLocale.locale) }
                    messages.append(msg)
                } catch {
                    messages.append(String(localized: "캘린더 추가 실패"))
                    errorMessage = error.localizedDescription
                }
            } else {
                messages.append(String(localized: "캘린더 권한이 필요해요"))
            }
        }

        resultMessage = messages.joined(separator: " · ")
        withAnimation { savedBanner = true }
        await offerAfterSecondMonth()
    }

    // MARK: - 요금제 제안

    private static let secondMonthOfferedKey = "plan.secondMonthOffered"

    /// 두 번째 달 알림장을 넣은 직후 한 번. 첫 달로 이미 편함을 겪은 사람에게 '두 달째' 를 짚어 준다.
    private func offerAfterSecondMonth() async {
        let defaults = UserDefaults.standard
        guard purchases.isKnown, purchases.tier == .free,
              !defaults.bool(forKey: Self.secondMonthOfferedKey) else { return }
        let months = Set(savedEvents.map { Calendar.app.dateComponents([.year, .month], from: $0.date) })
        guard months.count >= 2 else { return }
        defaults.set(true, forKey: Self.secondMonthOfferedKey)
        try? await Task.sleep(for: .seconds(1.2))   // 저장 결과 줄을 먼저 보게
        guard paywall == nil, !showSettings else { return }
        paywall = PaywallRequest(headline: String(localized: "두 달째 일정을 넣었어요"))
    }

    /// 구독 6개월째 · 연 갱신 7일 전에 한 번씩 '구독 졸업' 평생가.
    private func offerGraduationIfDue() {
        guard purchases.graduationIsDue, paywall == nil, !showSettings else { return }
        purchases.markGraduationOffered()
        showGraduation = true
    }

    /// `candidates` 중 `existing`이나 앞선 후보와 중복(`ScannedEvent.isDuplicate`)이 아닌 것만.
    private func newEvents(_ candidates: [ScannedEvent], excluding existing: [ScannedEvent]) -> [ScannedEvent] {
        var kept = existing
        var fresh: [ScannedEvent] = []
        for event in candidates where !kept.contains(where: { $0.isDuplicate(of: event) }) {
            kept.append(event)
            fresh.append(event)
        }
        return fresh
    }

    /// 아이 삭제 확정 시 연쇄 정리: 그 아이의 일정·프로필 사진 삭제 + 알림 재예약.
    private func deleteChild(_ name: String) {
        savedEvents.removeAll { $0.childName == name }
        EventStore.save(savedEvents)
        scannedAll.removeAll { $0.childName == name }
        scanned.removeAll { $0.childName == name }
        ChildAvatarStore.delete(for: name)
        if selectedChild == name {
            selectedChild = registeredChildren.first ?? ""
        }
        Task {
            if await NotificationManager.authorizationStatus() == .authorized {
                await NotificationManager.schedule(for: savedEvents, settings: settings)
            }
        }
    }

    #if DEBUG
    /// 스토어 스크린샷용 예시 화면 (실행 인자 -demoScreen)
    private func applyScreenshotDemo() {
        guard ScreenshotDemo.isOn else { return }
        switch ScreenshotDemo.screen {
        case "scan", "events", "review", "reviewOpen":
            selectedTab = 0
            suppressRestamp = true
            selectedChild = registeredChildren.first ?? ""
            if let image = ScreenshotDemo.noticeImage() { scannedImages = [image] }
            scannedAll = ScreenshotDemo.scannedEvents()
            scanned = scannedAll
            if ScreenshotDemo.screen == "reviewOpen" { expandedEventID = scanned.first?.id }
        case "settings":
            selectedTab = 1
            showSettings = true
        case "paywall":
            selectedTab = 1
            paywall = PaywallRequest()
        default:
            selectedTab = 1
        }
    }
    #endif

    /// 선택된 아이의 반에 맞게 추출 목록 필터 (다른 반 전용 견학 등 제외).
    /// 아이가 1명이라 선택 UI가 없는 경우에도 첫 아이의 반으로 필터.
    private func refreshScanned() {
        let effectiveChild = selectedChild.isEmpty
            ? (registeredChildren.first ?? "")
            : selectedChild
        let className = settings.className(for: effectiveChild)
        scanned = className.isEmpty
            ? scannedAll
            : EventParser.filterForClass(scannedAll, className: className)
    }
}

// MARK: - 지금 화면 (새 디자인을 켜지 않았을 때)
//
// 스캔 · 달력 두 탭. 설정 ▸ 앞으로 만들 기능 ▸ 새 디자인을 켜면 위의 달력 첫 화면으로 바뀐다.
// ⚠️ 새 디자인을 모두에게 내는 배포에서 이 묶음과 LegacyMonthCalendarView.swift 를 지운다
//    (`newDesign` · `selectedTab` · `foldMovedCalendar` 와 그것을 쓰는 줄도 함께).

extension ContentView {
    fileprivate var legacyTabs: some View {
        TabView(selection: $selectedTab) {
            // 펴면 왼쪽(세로면 아래) 스캔 | 오른쪽(위) 달력 — 찍고 저장한 일정이 바로 옆 달력에 선다.
            // 접혀 있거나 보통 아이폰이면 스캔만 그린다. 두 쪽이 다 보이니 탭바는 숨긴다.
            FoldSplitView {
                legacyScanTab
            } result: {
                legacyCalendarTab
                    .environment(\.foldLayout, .single)
            }
            .toolbar(fold.isUnfolded ? .hidden : .automatic, for: .tabBar)
            .tabItem { Label("스캔", systemImage: "camera.viewfinder") }
            .tag(0)

            legacyCalendarTab
                .tabItem { Label("달력", systemImage: "calendar") }
                .tag(1)
        }
        // 펼친 화면에는 달력 탭이 따로 서지 않는다 — 달력은 오른쪽 판에 있다.
        .onChange(of: fold.isUnfolded, initial: true) { _, _ in legacyFoldRedirectTab() }
        .onChange(of: selectedTab) { _, _ in legacyFoldRedirectTab() }
    }

    /// 펼친 화면에서 달력 탭으로 가려 하면 스캔 탭에 남기고, 접으면 달력 탭으로 돌려 놓는다.
    private func legacyFoldRedirectTab() {
        if fold.isUnfolded, selectedTab == 1 {
            foldMovedCalendar = true
            selectedTab = 0
        } else if !fold.isUnfolded, foldMovedCalendar {
            foldMovedCalendar = false
            selectedTab = 1
        }
    }

    private var legacyScanTab: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            List {
                // 방금 일정을 저장한 자리. 쌓인 일정이 숫자로 보일 때만, 드물게 응원을 부탁한다.
                // 응원 부탁은 이미 Pro 를 가진 사람에게만.
                if savedBanner, purchases.tier == .pro {
                    LeeoTipAskSlot<CalendarSnapSpec>(tipJar: CalendarSnapSpec.tipJar,
                                                     reached: CalendarSnapTipMoments.reached(events: savedEvents.count))
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                childPickerSection
                legacyImageSection
                legacyEventsSection
            }
            .scrollContentBackground(.hidden)
            .background(Palette.paper)
            // 카메라 기법 · 피사계 심도: 붙여넣기 · 일정 추가 · 설정 · 요금제 창이 뜬 동안 뒤 화면이 물러난다
            .leeoDepth(showPasteText || showAddEvent || showSettings || paywall != nil)
            #if DEBUG
            .task(id: scanned.isEmpty) {
                guard ScreenshotDemo.screen == "events", let first = scanned.first?.id else { return }
                try? await Task.sleep(for: .milliseconds(600))
                proxy.scrollTo(first, anchor: .top)
            }
            #endif
            }
            // 스캔 후 저장을 놓치지 않도록 화면 하단에 항상 보이는 저장 바
            .safeAreaInset(edge: .bottom) {
                if !scanned.isEmpty || savedBanner {
                    legacySaveBar
                }
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { legacyToolbarContent }
        }
    }

    private var legacyCalendarTab: some View {
        NavigationStack {
            LegacyMonthCalendarView(events: savedEvents, children: settings.childNames,
                                    onAddEvent: { date in
                                        addEventDate = date
                                        showAddEvent = true
                                    },
                                    onDelete: { event in
                                        savedEvents.removeAll { $0.id == event.id }
                                        EventStore.save(savedEvents)
                                    })
                .navigationTitle("달력")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showSettings = true
                        } label: {
                            Image(systemName: "gearshape")
                        }
                        .accessibilityLabel(Text("설정"))
                    }
                }
        }
    }

    @ViewBuilder
    private var legacyImageSection: some View {
        if scannedImages.isEmpty {
            // 문자 붙여넣기로 추출된 일정만 있을 땐 안내 카드를 숨김
            if scanned.isEmpty {
                Section {
                    // ContentUnavailableView 는 목록 칸 안에서 제목을 한 줄로 줄여 잘라 낸다 —
                    // 같은 모양을 직접 세워 제목이 줄을 넘겨 끝까지 보이게 한다.
                    VStack(spacing: 12) {
                        Image(systemName: "calendar.badge.plus")
                            .font(.largeTitle)
                            .foregroundStyle(Palette.inkSub)
                            .accessibilityHidden(true)
                        Text("어린이집 알림장을 찍거나 문자를 붙여넣어 보세요")
                            .font(.title3.bold())
                            .foregroundStyle(Palette.ink)
                            .accessibilityAddTraits(.isHeader)
                        Text("한 달 일정을 자동으로 추출해\n캘린더에 한 번에 추가하고 알림을 보내드려요.")
                            .font(.body)
                            .foregroundStyle(Palette.inkSub)
                    }
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                    .accessibilityElement(children: .combine)
                }
                .listRowBackground(Palette.card)
            }
        } else {
            Section {
                // 올린 사진들을 좌우 스와이프로 넘겨보고, 탭하면 크게 보기
                TabView(selection: $photoViewerIndex) {
                    ForEach(scannedImages.indices, id: \.self) { i in
                        Image(uiImage: scannedImages[i])
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .padding(.bottom, scannedImages.count > 1 ? 24 : 0)
                            .contentShape(Rectangle())
                            .onTapGesture { showPhotoViewer = true }
                            // VoiceOver·음성 명령에서도 사진을 열 수 있게 버튼으로 알린다
                            .accessibilityElement()
                            .accessibilityLabel(Text("사진 크게 보기"))
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction { showPhotoViewer = true }
                            .tag(i)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: scannedImages.count > 1 ? .always : .never))
                .indexViewStyle(.page(backgroundDisplayMode: .always))
                .frame(height: 250)
                .listRowInsets(EdgeInsets())
            } footer: {
                Text(scannedImages.count > 1
                     ? String(localized: "사진 \(scannedImages.count)장. 좌우로 넘겨보고, 탭하면 크게 볼 수 있어요.", locale: AppLocale.locale)
                     : String(localized: "사진을 탭하면 크게 볼 수 있어요."))
            }
            .listRowBackground(Palette.card)
        }
    }

    @ViewBuilder
    private var legacyEventsSection: some View {
        if !scanned.isEmpty {
            Section {
                ForEach($scanned) { $event in
                    LegacyEventRow(event: $event, children: registeredChildren)
                }
                .onDelete { offsets in
                    let ids = offsets.map { scanned[$0].id }
                    scanned.remove(atOffsets: offsets)
                    scannedAll.removeAll { ids.contains($0.id) }
                }
            } header: {
                Text("이번 사진에서 추출된 일정 \(scanned.count)개")
                    .leeoRolling(scanned.count)
            } footer: {
                Text("제목·시간·준비물을 확인하고, 동그라미를 눌러 아이를 바꾸거나 필요 없는 일정은 밀어서 삭제하세요. 저장하면 달력으로 이동합니다.")
            }
            .listRowBackground(Palette.card)

            reminderSummarySection
        }
        Section {
            Button {
                addEventDate = Date()
                showAddEvent = true
            } label: {
                Label("일정 직접 추가", systemImage: "plus.circle.fill")
            }
        }
        .listRowBackground(Palette.card)
    }

    /// 하단 고정 저장 바 — 스캔 결과를 저장해야 알림·달력에 반영된다는 것을 놓치지 않게.
    private var legacySaveBar: some View {
        VStack(spacing: 6) {
            Button {
                if registeredChildren.isEmpty {
                    showAskChild = true   // 아이부터 물어보고 저장
                } else {
                    Task { await addAllEvents() }
                }
            } label: {
                HStack(spacing: 8) {
                    LeeoPhaseIcon(savedBanner ? .done : .idle, idle: "calendar.badge.plus")
                    Text(savedBanner ? String(localized: "저장 완료! 달력·위젯에서 확인하세요")
                         : String(localized: "일정 \(scanned.count)개 저장 + 알림 받기", locale: AppLocale.locale))
                        .fontWeight(.semibold)
                        .leeoRolling(scanned.count)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
            .tint(savedBanner ? .green : Palette.navyButton)

            if let resultMessage {
                Text(resultMessage)
                    .font(.body)
                    .foregroundStyle(Palette.inkSub)
            }
        }
        .padding(.horizontal)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .background(.ultraThinMaterial)
    }

    @ToolbarContentBuilder
    private var legacyToolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarLeading) {
            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape")
            }
            .accessibilityLabel(Text("설정"))
            if !scanned.isEmpty {
                Button(role: .destructive) {
                    discardScan()
                } label: {
                    Image(systemName: "trash")
                }
                .accessibilityLabel(Text("스캔 결과 지우기"))
            }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            // 문자·카카오톡 메시지 붙여넣기
            Button {
                showPasteText = true
            } label: {
                Image(systemName: "doc.on.clipboard")
            }
            .accessibilityLabel(Text("문자로 일정 추가"))
            Button {
                showCamera = true
                // Siri 가 "알림장 찍기" 를 이 앱의 일로 배우게
                IntentDonationManager.shared.donate(intent: ScanNoticeIntent())
            } label: {
                Image(systemName: "camera")
            }
            .accessibilityLabel(Text("사진 찍기"))
            // 통신문·달력 여러 장을 한 번에 선택 가능
            PhotosPicker(selection: $pickedItems, maxSelectionCount: 10, matching: .images) {
                Image(systemName: "photo.on.rectangle")
            }
            .accessibilityLabel(Text("사진 선택"))
        }
    }
}

/// 지금 화면의 읽어 온 일정 한 줄 (모든 칸이 늘 펼쳐져 있다).
private struct LegacyEventRow: View {
    @Binding var event: ScannedEvent
    let children: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                // 아이 변경 메뉴 (아바타 탭)
                if !children.isEmpty {
                    Menu {
                        Picker("아이", selection: $event.childName) {
                            ForEach(children, id: \.self) { name in
                                Text(name).tag(name)
                            }
                            Text("공통").tag("")
                        }
                    } label: {
                        ChildAvatarView(name: event.childName.isEmpty ? nil : event.childName,
                                        children: children, size: 30, isSelected: false)
                    }
                    .accessibilityLabel(Text("아이"))
                    .accessibilityValue(event.childName.isEmpty ? Text("공통") : Text(verbatim: event.childName))
                }
                TextField("제목", text: $event.title)
                    .font(.headline)
            }

            Toggle(isOn: $event.isAllDay) {
                Text("종일")
                    .font(.body)
            }
            .toggleStyle(.button)
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .fixedSize()

            DatePicker(
                "일시",
                selection: $event.date,
                displayedComponents: event.isAllDay ? [.date] : [.date, .hourAndMinute])
                .font(.body)

            TextField("준비물·메모 (예: 도시락 지참)", text: $event.notes, axis: .vertical)
                .font(.body)
                .foregroundStyle(Palette.inkSub)
                .lineLimit(1...3)

            if !event.rawText.isEmpty {
                Text(event.rawText)
                    .font(.body)
                    .foregroundStyle(Palette.inkSub)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - 문자 붙여넣기

/// 어린이집 문자·카카오톡 메시지를 붙여넣어 일정으로 추출하는 시트.
struct PasteTextView: View {
    var onExtract: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    private var isEmpty: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            TextEditor(text: $text)
                .focused($focused)
                .font(.body)
                .padding(.horizontal, 12)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("여기에 어린이집 문자·카카오톡 메시지를 붙여넣으세요.\n예) 내일은 비가 예정된 만큼 장화, 우의, 우산에 이름을 적어 보내주세요.")
                            .foregroundStyle(Palette.inkSub)
                            .padding(.horizontal, 17)
                            .padding(.vertical, 10)
                            .allowsHitTesting(false)
                    }
                }
                .navigationTitle("문자로 일정 추가")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { dismiss() } label: { Label("취소", systemImage: "xmark") }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            let captured = text
                            dismiss()
                            onExtract(captured)
                        } label: {
                            Label("일정 추출", systemImage: "text.viewfinder")
                        }
                        .fontWeight(.semibold)
                        .disabled(isEmpty)
                    }
                    ToolbarItemGroup(placement: .keyboard) {
                        Button {
                            if let clip = UIPasteboard.general.string { text = clip }
                        } label: {
                            Label("클립보드에서 붙여넣기", systemImage: "doc.on.clipboard")
                        }
                        .disabled(!UIPasteboard.general.hasStrings)
                        Spacer()
                        Button("지우기") { text = "" }
                            .disabled(text.isEmpty)
                    }
                }
                .onAppear { focused = true }
        }
    }
}

// MARK: - 카메라 래퍼

struct CameraPicker: UIViewControllerRepresentable {
    var onCapture: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage {
                parent.onCapture(image)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

#Preview {
    ContentView()
}

extension Date {
    /// 화면이 "오늘"로 보는 때. 출시 빌드는 언제나 지금이다.
    /// DEBUG 스크린샷 장면만 고정한 날(ScreenshotDemo.today)을 오늘로 본다 — 찍는 날과 상관없이 같은 그림이 나오게.
    static var appNow: Date {
        #if DEBUG
        if let today = ScreenshotDemo.today { return today }
        #endif
        return Date()
    }
}

#if DEBUG
// MARK: - 스토어 스크린샷용 예시 화면 (DEBUG 빌드 전용 · 출시 빌드에는 들어가지 않는다)
//
// 실행 인자: -demoLang <언어> -demoScreen calendar|review|reviewOpen|empty|settings|paywall  (scan · events = review)
// 가상의 두 아이 이름·반·일정을 그 언어로 채우고, 알림장 사진 대신 그 언어로 그린 안내문을 보여 준다.
enum ScreenshotDemo {
    static var language: String? { UserDefaults.standard.string(forKey: "demoLang") }
    static var screen: String? { UserDefaults.standard.string(forKey: "demoScreen") }
    static var isOn: Bool { language != nil && screen != nil }

    /// 예시 일정의 기준 날(2026-10-14 수요일 9:41). 가을 학기 중 평범한 주라,
    /// 이 달의 숲 체험 · 다음 달 안내문(가을 운동회 · 김장 체험)과 계절이 맞는다.
    static var today: Date? {
        isOn ? cal.date(from: DateComponents(year: 2026, month: 10, day: 14, hour: 9, minute: 41)) : nil
    }

    struct Content {
        var children: (String, String)
        var classes: (String, String)
        var nursery: String
        /// {M} = 그 언어의 달 이름(LLLL)
        var noticeTitle: String
        /// 안내문 네 줄: 11/5 종일 · 11/12 10시 · 11/18 종일 · 11/26 15시
        var notice: [String]
        var footnote: String
        var todayTitle: String
        var todayNotes: String
        var recurringTitle: String
        var others: [String]
    }

    static let contents: [String: Content] = [
        "ko": .init(children: ("지호", "서아"), classes: ("햇살", "무지개"), nursery: "해바라기 어린이집",
                    noticeTitle: "햇살반 {M} 행사 안내",
                    notice: ["가을 운동회 (도시락, 운동화)", "인형극 관람", "김장 체험 (앞치마 지참)", "생일잔치"],
                    footnote: "가정에서도 아이와 함께 일정을 확인해 주세요.",
                    todayTitle: "숲 체험", todayNotes: "편한 운동화, 물병", recurringTitle: "영어 특별활동",
                    others: ["도서관 가는 날", "수영", "건강검진", "현장학습", "음악 수업", "부모 상담"]),
        "en": .init(children: ("Liam", "Emma"), classes: ("Sunflowers", "Rainbows"), nursery: "Little Acorns Daycare",
                    noticeTitle: "Sunflower Class · {M} Events",
                    notice: ["Fall sports day (lunch, sneakers)", "Puppet show", "Cookie baking (bring an apron)", "Birthday party"],
                    footnote: "Please go over the schedule with your child at home.",
                    todayTitle: "Nature walk", todayNotes: "comfy sneakers, water bottle", recurringTitle: "Spanish club",
                    others: ["Library day", "Swimming", "Picture day", "Field trip", "Music class", "Parent meeting"]),
        "en-GB": .init(children: ("Oliver", "Amelia"), classes: ("Sunflowers", "Rainbows"), nursery: "Little Acorns Nursery",
                    noticeTitle: "Sunflower Class · {M} Events",
                    notice: ["Autumn sports day (packed lunch, trainers)", "Puppet show", "Biscuit baking (bring an apron)", "Birthday party"],
                    footnote: "Please go through the schedule with your child at home.",
                    todayTitle: "Forest school walk", todayNotes: "wellies, water bottle", recurringTitle: "French club",
                    others: ["Library day", "Swimming", "School photos", "Farm visit", "Music class", "Parents’ evening"]),
        "zh-Hans": .init(children: ("小宇", "朵朵"), classes: ("向日葵", "彩虹"), nursery: "阳光幼儿园",
                    noticeTitle: "向日葵班 {M}活动安排",
                    notice: ["秋季运动会（带午餐、运动鞋）", "观看木偶剧", "烘焙体验（带围裙）", "生日会"],
                    footnote: "请在家中和孩子一起确认日程。",
                    todayTitle: "森林探索", todayNotes: "舒适运动鞋、水壶", recurringTitle: "英语兴趣班",
                    others: ["图书日", "游泳课", "体检", "郊游", "音乐课", "家长会"]),
        "zh-Hant": .init(children: ("小宇", "朵朵"), classes: ("向日葵", "彩虹"), nursery: "陽光幼兒園",
                    noticeTitle: "向日葵班 {M}活動安排",
                    notice: ["秋季運動會（帶午餐、運動鞋）", "觀賞布偶劇", "烘焙體驗（帶圍裙）", "慶生會"],
                    footnote: "請在家中和孩子一起確認行程。",
                    todayTitle: "森林探索", todayNotes: "舒適運動鞋、水壺", recurringTitle: "英語才藝課",
                    others: ["圖書日", "游泳課", "健康檢查", "戶外教學", "音樂課", "親師座談會"]),
        "ja": .init(children: ("はると", "ゆい"), classes: ("ひまわり", "にじ"), nursery: "たんぽぽ保育園",
                    noticeTitle: "ひまわり組 {M}の行事予定",
                    notice: ["秋の運動会（お弁当・運動靴）", "人形劇鑑賞", "クッキー作り（エプロン持参）", "お誕生日会"],
                    footnote: "ご家庭でもお子さまと予定をご確認ください。",
                    todayTitle: "森のおさんぽ", todayNotes: "運動靴・水筒", recurringTitle: "英語あそび",
                    others: ["絵本の日", "プール", "健康診断", "遠足", "リトミック", "保護者会"]),
        "ru": .init(children: ("Миша", "Аня"), classes: ("Солнышко", "Радуга"), nursery: "Детский сад «Ромашка»",
                    noticeTitle: "Группа «Солнышко»: план на {M}",
                    notice: ["Осенний спортивный праздник (обед, кроссовки)", "Кукольный театр", "Печём печенье (взять фартук)", "День рождения"],
                    footnote: "Пожалуйста, обсудите расписание с ребёнком дома.",
                    todayTitle: "Прогулка в лесу", todayNotes: "удобная обувь, бутылка воды", recurringTitle: "Английский кружок",
                    others: ["День библиотеки", "Бассейн", "Медосмотр", "Экскурсия", "Музыкальное занятие", "Родительское собрание"]),
        "es": .init(children: ("Mateo", "Lucía"), classes: ("Girasoles", "Arcoíris"), nursery: "Escuela Infantil Los Pinos",
                    noticeTitle: "Clase Girasoles · Actividades de {M}",
                    notice: ["Fiesta deportiva de otoño (almuerzo, zapatillas)", "Teatro de títeres", "Taller de galletas (traer delantal)", "Fiesta de cumpleaños"],
                    footnote: "Repasad el calendario con vuestro peque en casa.",
                    todayTitle: "Paseo por el bosque", todayNotes: "zapatillas cómodas, botella de agua", recurringTitle: "Inglés extraescolar",
                    others: ["Día de la biblioteca", "Natación", "Revisión médica", "Excursión", "Música", "Reunión de familias"]),
        "de": .init(children: ("Paul", "Mia"), classes: ("Sonnenblumen", "Regenbogen"), nursery: "Kita Kleine Strolche",
                    noticeTitle: "Sonnenblumen-Gruppe · Termine im {M}",
                    notice: ["Herbstsportfest (Brotdose, Turnschuhe)", "Puppentheater", "Plätzchen backen (Schürze mitbringen)", "Geburtstagsfeier"],
                    footnote: "Bitte besprechen Sie die Termine zu Hause mit Ihrem Kind.",
                    todayTitle: "Waldtag", todayNotes: "feste Schuhe, Trinkflasche", recurringTitle: "Englisch-AG",
                    others: ["Büchereitag", "Schwimmen", "Vorsorgeuntersuchung", "Ausflug", "Musikstunde", "Elternabend"]),
        "fr": .init(children: ("Léo", "Jade"), classes: ("Tournesols", "Arc-en-ciel"), nursery: "Crèche Les Petits Loups",
                    noticeTitle: "Section des Tournesols · Programme de {M}",
                    notice: ["Fête du sport d’automne (pique-nique, baskets)", "Spectacle de marionnettes", "Atelier biscuits (apporter un tablier)", "Fête des anniversaires"],
                    footnote: "Merci de consulter le programme avec votre enfant à la maison.",
                    todayTitle: "Balade en forêt", todayNotes: "baskets confortables, gourde", recurringTitle: "Éveil à l’anglais",
                    others: ["Journée bibliothèque", "Piscine", "Visite médicale", "Sortie scolaire", "Éveil musical", "Réunion des parents"]),
        "it": .init(children: ("Leonardo", "Sofia"), classes: ("Girasoli", "Arcobaleno"), nursery: "Asilo Nido Il Girotondo",
                    noticeTitle: "Sezione Girasoli · Appuntamenti di {M}",
                    notice: ["Festa dello sport (pranzo al sacco, scarpe da ginnastica)", "Spettacolo di burattini", "Laboratorio di biscotti (portare il grembiule)", "Festa di compleanno"],
                    footnote: "Vi preghiamo di rivedere il calendario a casa con il vostro bambino.",
                    todayTitle: "Passeggiata nel bosco", todayNotes: "scarpe comode, borraccia", recurringTitle: "Inglese",
                    others: ["Giornata in biblioteca", "Piscina", "Visita pediatrica", "Gita", "Musica", "Colloqui con i genitori"]),
        "pt-BR": .init(children: ("Miguel", "Helena"), classes: ("Girassol", "Arco-íris"), nursery: "Escolinha Pequeno Príncipe",
                    noticeTitle: "Turma Girassol · Agenda de {M}",
                    notice: ["Gincana da primavera (lanche, tênis)", "Teatro de fantoches", "Oficina de biscoitos (levar avental)", "Festa de aniversário"],
                    footnote: "Confira a agenda com seu filho em casa.",
                    todayTitle: "Passeio no bosque", todayNotes: "tênis confortável, garrafinha de água", recurringTitle: "Aula de inglês",
                    others: ["Dia da biblioteca", "Natação", "Consulta médica", "Passeio escolar", "Musicalização", "Reunião de pais"]),
        "th": .init(children: ("ภูมิ", "มะปราง"), classes: ("ทานตะวัน", "สายรุ้ง"), nursery: "โรงเรียนอนุบาลบ้านรัก",
                    noticeTitle: "ห้องทานตะวัน · กิจกรรมเดือน{M}",
                    notice: ["กีฬาสีประจำปี (ข้าวกล่อง รองเท้าผ้าใบ)", "ชมละครหุ่น", "ทำคุกกี้ (นำผ้ากันเปื้อนมา)", "งานวันเกิด"],
                    footnote: "ผู้ปกครองโปรดทบทวนตารางกิจกรรมกับบุตรหลานที่บ้าน",
                    todayTitle: "เดินชมธรรมชาติ", todayNotes: "รองเท้าผ้าใบ ขวดน้ำ", recurringTitle: "ชมรมภาษาอังกฤษ",
                    others: ["วันห้องสมุด", "ว่ายน้ำ", "ตรวจสุขภาพ", "ทัศนศึกษา", "ดนตรี", "ประชุมผู้ปกครอง"]),
        "vi": .init(children: ("Bin", "Na"), classes: ("Hướng Dương", "Cầu Vồng"), nursery: "Trường Mầm non Hoa Sen",
                    noticeTitle: "Lớp Hướng Dương · Lịch hoạt động {M}",
                    notice: ["Hội thao mùa thu (cơm hộp, giày thể thao)", "Xem múa rối", "Làm bánh quy (mang tạp dề)", "Tiệc sinh nhật"],
                    footnote: "Phụ huynh vui lòng cùng bé xem lại lịch ở nhà.",
                    todayTitle: "Dạo chơi trong rừng", todayNotes: "giày thoải mái, bình nước", recurringTitle: "Câu lạc bộ tiếng Anh",
                    others: ["Ngày thư viện", "Bơi lội", "Khám sức khỏe", "Dã ngoại", "Âm nhạc", "Họp phụ huynh"]),
        "cs": .init(children: ("Jakub", "Ema"), classes: ("Slunečnice", "Duha"), nursery: "Mateřská škola Sluníčko",
                    noticeTitle: "Třída Slunečnice · Plán na {M}",
                    notice: ["Podzimní sportovní den (svačina, tenisky)", "Loutkové divadlo", "Pečení sušenek (s sebou zástěru)", "Oslava narozenin"],
                    footnote: "Projděte si prosím plán doma s dítětem.",
                    todayTitle: "Vycházka do lesa", todayNotes: "pohodlné boty, láhev s vodou", recurringTitle: "Angličtina",
                    others: ["Den v knihovně", "Plavání", "Prohlídka u lékaře", "Výlet", "Hudební výchova", "Třídní schůzka"]),
        "da": .init(children: ("William", "Ida"), classes: ("Solsikkerne", "Regnbuen"), nursery: "Børnehaven Mælkebøtten",
                    noticeTitle: "Solsikkestuen · Plan for {M}",
                    notice: ["Efterårets idrætsdag (madpakke, kondisko)", "Dukketeater", "Vi bager småkager (medbring forklæde)", "Fødselsdagsfest"],
                    footnote: "Gennemgå gerne planen med dit barn derhjemme.",
                    todayTitle: "Tur i skoven", todayNotes: "gode sko, drikkedunk", recurringTitle: "Engelsk",
                    others: ["Biblioteksdag", "Svømning", "Sundhedstjek", "Udflugt", "Musik", "Forældremøde"]),
        "el": .init(children: ("Γιώργος", "Μαρία"), classes: ("Ηλιοτρόπια", "Ουράνιο Τόξο"), nursery: "Παιδικός Σταθμός «Τα Χαμόγελα»",
                    noticeTitle: "Τμήμα Ηλιοτρόπια · Πρόγραμμα: {M}",
                    notice: ["Φθινοπωρινή γιορτή αθλητισμού (φαγητό, αθλητικά)", "Κουκλοθέατρο", "Φτιάχνουμε μπισκότα (φέρτε ποδιά)", "Πάρτι γενεθλίων"],
                    footnote: "Παρακαλούμε δείτε το πρόγραμμα μαζί με το παιδί σας στο σπίτι.",
                    todayTitle: "Βόλτα στο δάσος", todayNotes: "άνετα παπούτσια, μπουκάλι νερό", recurringTitle: "Αγγλικά",
                    others: ["Ημέρα βιβλιοθήκης", "Κολύμβηση", "Ιατρικός έλεγχος", "Εκδρομή", "Μουσική", "Συνάντηση γονέων"]),
        "fi": .init(children: ("Eino", "Aino"), classes: ("Auringonkukat", "Sateenkaaret"), nursery: "Päiväkoti Satakieli",
                    noticeTitle: "Auringonkukat · Tapahtumat: {M}",
                    notice: ["Syysliikuntapäivä (eväät, lenkkarit)", "Nukketeatteri", "Pipareiden leivonta (ota esiliina)", "Synttärijuhlat"],
                    footnote: "Käykää aikataulu läpi kotona yhdessä lapsen kanssa.",
                    todayTitle: "Metsäretki", todayNotes: "hyvät kengät, juomapullo", recurringTitle: "Englannin kerho",
                    others: ["Kirjastopäivä", "Uinti", "Terveystarkastus", "Retki", "Musiikkihetki", "Vanhempainilta"]),
        "id": .init(children: ("Raka", "Kirana"), classes: ("Matahari", "Pelangi"), nursery: "TK Ceria",
                    noticeTitle: "Kelas Matahari · Agenda {M}",
                    notice: ["Lomba olahraga (bekal, sepatu olahraga)", "Pertunjukan boneka", "Membuat kue (bawa celemek)", "Pesta ulang tahun"],
                    footnote: "Mohon tinjau jadwal ini bersama anak di rumah.",
                    todayTitle: "Jalan-jalan ke hutan", todayNotes: "sepatu nyaman, botol minum", recurringTitle: "Klub bahasa Inggris",
                    others: ["Hari perpustakaan", "Berenang", "Pemeriksaan kesehatan", "Karyawisata", "Kelas musik", "Pertemuan orang tua"]),
        "nb": .init(children: ("Jakob", "Nora"), classes: ("Solsikkene", "Regnbuen"), nursery: "Barnehagen Løvetann",
                    noticeTitle: "Solsikkene · Plan for {M}",
                    notice: ["Høstidrettsdag (matpakke, joggesko)", "Dukketeater", "Vi baker kjeks (ta med forkle)", "Bursdagsfeiring"],
                    footnote: "Gå gjerne gjennom planen sammen med barnet hjemme.",
                    todayTitle: "Tur i skogen", todayNotes: "gode sko, drikkeflaske", recurringTitle: "Engelsk",
                    others: ["Biblioteksdag", "Svømming", "Helsekontroll", "Utflukt", "Musikk", "Foreldremøte"]),
        "nl": .init(children: ("Daan", "Julia"), classes: ("Zonnebloemen", "Regenboog"), nursery: "Kinderopvang De Speeltuin",
                    noticeTitle: "Groep Zonnebloem · Planning {M}",
                    notice: ["Herfstsportdag (lunchpakket, gymschoenen)", "Poppenkast", "Koekjes bakken (schort meenemen)", "Verjaardagsfeest"],
                    footnote: "Neem de planning thuis samen met uw kind door.",
                    todayTitle: "Boswandeling", todayNotes: "stevige schoenen, drinkfles", recurringTitle: "Engelse les",
                    others: ["Bibliotheekdag", "Zwemmen", "Consultatiebureau", "Uitstapje", "Muziekles", "Ouderavond"]),
        "pl": .init(children: ("Antek", "Zosia"), classes: ("Słoneczniki", "Tęcza"), nursery: "Przedszkole Słoneczko",
                    noticeTitle: "Grupa Słoneczniki · Plan na {M}",
                    notice: ["Jesienny dzień sportu (drugie śniadanie, trampki)", "Teatrzyk kukiełkowy", "Pieczenie ciasteczek (fartuszek)", "Urodziny w grupie"],
                    footnote: "Prosimy przejrzeć plan razem z dzieckiem w domu.",
                    todayTitle: "Spacer do lasu", todayNotes: "wygodne buty, bidon", recurringTitle: "Zajęcia z angielskiego",
                    others: ["Dzień w bibliotece", "Basen", "Bilans zdrowia", "Wycieczka", "Rytmika", "Zebranie z rodzicami"]),
        "sv": .init(children: ("Elias", "Alice"), classes: ("Solrosen", "Regnbågen"), nursery: "Förskolan Smultronstället",
                    noticeTitle: "Avdelning Solrosen · Planering för {M}",
                    notice: ["Höstens idrottsdag (matsäck, gympaskor)", "Dockteater", "Vi bakar kakor (ta med förkläde)", "Kalas"],
                    footnote: "Gå gärna igenom planeringen med ditt barn hemma.",
                    todayTitle: "Skogsutflykt", todayNotes: "bra skor, vattenflaska", recurringTitle: "Engelska",
                    others: ["Biblioteksdag", "Simning", "Hälsokontroll", "Utflykt", "Musik", "Föräldramöte"]),
        "tr": .init(children: ("Ege", "Elif"), classes: ("Ayçiçeği", "Gökkuşağı"), nursery: "Neşeli Adımlar Anaokulu",
                    noticeTitle: "Ayçiçeği Sınıfı · {M} Etkinlikleri",
                    notice: ["Sonbahar spor şenliği (beslenme, spor ayakkabı)", "Kukla gösterisi", "Kurabiye atölyesi (önlük getirin)", "Doğum günü kutlaması"],
                    footnote: "Lütfen programı evde çocuğunuzla birlikte gözden geçirin.",
                    todayTitle: "Orman yürüyüşü", todayNotes: "rahat ayakkabı, su matarası", recurringTitle: "İngilizce kulübü",
                    others: ["Kütüphane günü", "Yüzme", "Sağlık taraması", "Gezi", "Müzik", "Veli toplantısı"]),
        "ar": .init(children: ("سارة", "عمر"), classes: ("عباد الشمس", "قوس قزح"), nursery: "حضانة البراعم الصغيرة",
                    noticeTitle: "فصل عباد الشمس · فعاليات {M}",
                    notice: ["اليوم الرياضي (وجبة غداء، حذاء رياضي)", "عرض مسرح العرائس", "ورشة خَبز الكعك (أحضروا مريلة)", "يوم التراث"],
                    footnote: "نرجو مراجعة الجدول مع طفلكم في المنزل.",
                    todayTitle: "نزهة في الحديقة", todayNotes: "حذاء مريح، قارورة ماء", recurringTitle: "نادي اللغة الإنجليزية",
                    others: ["يوم المكتبة", "السباحة", "الفحص الصحي", "رحلة ميدانية", "حصة الموسيقى", "اجتماع أولياء الأمور"]),
    ]

    static var content: Content? { language.flatMap { contents[$0] } }

    private static var cal: Calendar { .app }

    /// 다음 달 n일 (hour 가 있으면 그 시각)
    private static func nextMonth(_ day: Int, hour: Int? = nil) -> Date {
        let start = cal.date(from: cal.dateComponents([.year, .month], from: Date.appNow))!
        let next = cal.date(byAdding: .month, value: 1, to: start)!
        var c = cal.dateComponents([.year, .month], from: next)
        c.day = day; c.hour = hour ?? 0
        return cal.date(from: c)!
    }

    private static func thisMonth(_ day: Int, hour: Int? = nil) -> Date {
        var c = cal.dateComponents([.year, .month], from: Date.appNow)
        c.day = day; c.hour = hour ?? 0
        return cal.date(from: c)!
    }

    /// 앱 실행 직후, 화면이 저장소를 읽기 전에 부른다.
    static func seedIfRequested() {
        guard isOn, let c = content else { return }
        var settings = ReminderSettings()
        settings.childNames = [c.children.0, c.children.1]
        settings.childClasses = [c.children.0: c.classes.0, c.children.1: c.classes.1]
        settings.mirrorToCalendar = false
        ReminderSettingsStore.save(settings)

        let today = cal.component(.day, from: Date.appNow)
        let lastDay = cal.range(of: .day, in: .month, for: Date.appNow)!.count
        // 처음 상태(일정 없음)
        if screen == "empty" {
            EventStore.save([])
            return
        }
        var events: [ScannedEvent] = [
            ScannedEvent(title: c.todayTitle, date: thisMonth(today), isAllDay: true, notes: c.todayNotes,
                         childName: c.children.0, rawText: c.todayTitle),
            ScannedEvent(title: c.recurringTitle, date: thisMonth(today, hour: 11), childName: c.children.1,
                         isRecurring: true, rawText: c.recurringTitle),
        ]
        // 내일은 준비물이 있는 날 — 첫 화면 "내일 챙길 것" 쪽지에 선다
        if let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: Date.appNow)) {
            var packed = ScannedEvent(title: c.notice[2], date: tomorrow, isAllDay: true,
                                      childName: c.children.1, rawText: c.notice[2]).movingSuppliesOutOfTitle()
            packed.rawText = packed.title
            events.append(packed)
        }
        let tomorrowDay = today + 1
        // 달 전체에 고르게 흩는다 (오늘 · 내일 뺀 날)
        let days = [1, 2, 7, 9, 14, 15, 16, 21, 22, 27, 29, 30].filter { $0 != today && $0 != tomorrowDay && $0 <= lastDay }
        for (i, day) in days.enumerated() {
            let child = i % 2 == 0 ? c.children.0 : c.children.1
            let title = c.others[i % c.others.count]
            events.append(ScannedEvent(title: title, date: thisMonth(day), isAllDay: true,
                                       childName: child, rawText: title))
        }
        EventStore.save(events)
    }

    /// 읽어 온 일정 확인에 띄울 안내문 일정
    static func scannedEvents() -> [ScannedEvent] {
        guard let c = content else { return [] }
        let specs: [(Int, Int?)] = [(5, nil), (12, 10), (18, nil), (26, 15)]
        return zip(c.notice, specs).map { title, spec in
            ScannedEvent(title: title, date: nextMonth(spec.0, hour: spec.1), isAllDay: spec.1 == nil,
                         childName: c.children.0, rawText: line(title, spec.0, spec.1))
                .movingSuppliesOutOfTitle()
        }
    }

    private static func line(_ title: String, _ day: Int, _ hour: Int?) -> String {
        let f = DateFormatter()
        f.locale = AppLocale.locale
        f.calendar = cal
        f.setLocalizedDateFormatFromTemplate(hour == nil ? "MMMMd" : "MMMMdjmm")
        return "\(f.string(from: nextMonth(day, hour: hour))) \(title)"
    }

    /// 어린이집에서 받은 안내문 사진 대신, 그 언어로 쓴 안내문을 그린다.
    @MainActor static func noticeImage() -> UIImage? {
        guard let c = content else { return nil }
        let monthName: String = {
            let f = DateFormatter(); f.locale = AppLocale.locale; f.calendar = cal; f.dateFormat = "LLLL"
            return f.string(from: nextMonth(1))
        }()
        let specs: [(Int, Int?)] = [(5, nil), (12, 10), (18, nil), (26, 15)]
        let lines = zip(c.notice, specs).map { line($0, $1.0, $1.1) }
        let view = ZStack {
            Color(red: 0.80, green: 0.77, blue: 0.71)
            VStack(alignment: .leading, spacing: 14) {
                Text(c.noticeTitle.replacingOccurrences(of: "{M}", with: monthName))
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Color(red: 0.2, green: 0.4, blue: 0.2))
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                Text(c.nursery)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 14)
                ForEach(lines, id: \.self) { l in
                    Text(l).font(.system(size: 15)).foregroundStyle(.black.opacity(0.85))
                }
                Spacer().frame(height: 24)
                Text(c.footnote).font(.system(size: 11)).foregroundStyle(.black.opacity(0.55))
                Spacer()
            }
            .padding(28)
            .frame(width: 400, height: 560)
            .background(Color(red: 0.99, green: 0.98, blue: 0.95))
            .shadow(color: .black.opacity(0.25), radius: 8, x: 2, y: 4)
            .rotationEffect(.degrees(-1.2))
        }
        .frame(width: 520, height: 680)
        .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3
        return renderer.uiImage
    }
}
#endif
