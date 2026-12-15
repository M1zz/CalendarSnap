import XCTest

/// QA 시험 공통: 언어 고정 실행 · 첫 실행 화면 넘기기 · 시스템 물음 거절 · 실패 시 화면 남기기.
class QABase: XCTestCase {
    var app: XCUIApplication!
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    /// 이 실행에서만 쓰는 표식 — 앞 시험이 만든 자료와 섞이지 않게.
    let tag = String(Int(Date().timeIntervalSince1970 * 10) % 1_000_000)

    override func setUp() {
        continueAfterFailure = false
    }

    override func tearDown() {
        if let run = testRun, run.failureCount > 0, let app {
            print("=== FAIL SCREEN \(name) ===\n\(app.debugDescription)\n=== END ===")
            let a = XCTAttachment(screenshot: app.screenshot())
            a.name = "fail-\(name)"; a.lifetime = .keepAlways; add(a)
        }
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }

    static func args(_ lang: String) -> [String] {
        let locale = lang == "ko" ? "ko_KR" : "en_US"
        return ["-AppleLanguages", "(\(lang))", "-AppleLocale", locale,
                "-leeo.celebration.done", "(welcome)", "-LeeoSaleOff", "YES"]
    }

    @discardableResult
    func launch(_ lang: String = "ko", extra: [String] = [], skipIntro: Bool = true) -> XCUIApplication {
        app = XCUIApplication()
        app.launchArguments = Self.args(lang) + extra
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
        sleep(2)
        if skipIntro { skipOnboarding() }
        return app
    }

    func relaunch(_ lang: String = "ko") {
        app.terminate()
        launch(lang)
    }

    func skipOnboarding() {
        for label in ["건너뛰기", "Skip", "나중에", "Later", "Not Now"] where app.buttons[label].exists && app.buttons[label].isHittable {
            app.buttons[label].tap(); sleep(1)
        }
    }

    /// 시스템 권한 물음(알림 · 캘린더 · 카메라)은 거절한다 — 기기의 다른 자료를 건드리지 않게.
    func dismissSystemAlerts() {
        for _ in 0..<3 {
            let alert = springboard.alerts.firstMatch
            guard alert.waitForExistence(timeout: 2) else { return }
            print("SYSTEM ALERT: \(alert.label)")
            let deny = ["허용 안 함", "Don’t Allow", "Don't Allow", "허용하지 않음"].map { alert.buttons.matching(identifier: $0).firstMatch }.first { $0.exists }
            (deny ?? alert.buttons.element(boundBy: 0)).tap()
            sleep(1)
        }
    }

    /// '애플 캘린더에도 추가' 를 끈다 — 기기의 실제 캘린더에 시험 일정이 들어가지 않게.
    func turnOffAppleCalendar() {
        app.buttons["설정"].firstMatch.tap(); sleep(1)
        let sw = app.switches["애플 캘린더에도 추가"]
        for _ in 0..<5 where !(sw.exists && sw.isHittable) { app.swipeUp() }
        XCTAssertTrue(sw.exists, "설정에 '애플 캘린더에도 추가' 가 없다")
        if (sw.value as? String) == "1" { sw.switches.firstMatch.tap(); sleep(1) }
        XCTAssertEqual(sw.value as? String, "0")
        app.buttons["완료"].tap(); sleep(1)
    }

    // MARK: 날짜 · 달력

    func koDayLabel(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "ko_KR"); f.dateFormat = "M월 d일 EEEE"
        return f.string(from: d)
    }
    func koShort(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "ko_KR"); f.dateFormat = "M월 d일"
        return f.string(from: d)
    }
    func pickerValue(_ d: Date) -> String {   // 날짜 선택기 값: 2026. 12. 24.
        let f = DateFormatter(); f.locale = Locale(identifier: "ko_KR"); f.dateFormat = "yyyy. M. d."
        return f.string(from: d)
    }
    func day(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: Date())! }

    /// 달력 탭에서 그 날을 고른다(주간 보기 기준, 일요일 시작).
    func openCalendar(on date: Date) {
        hideKeyboard()
        app.tabBars.buttons.element(boundBy: 1).tap(); sleep(1)
        if app.buttons["오늘"].exists { app.buttons["오늘"].tap(); sleep(1) }
        var cal = Calendar(identifier: .gregorian); cal.firstWeekday = 1
        let w0 = cal.dateInterval(of: .weekOfYear, for: Date())!.start
        let w1 = cal.dateInterval(of: .weekOfYear, for: date)!.start
        let weeks = cal.dateComponents([.day], from: w0, to: w1).day! / 7
        for _ in 0..<abs(weeks) { app.buttons[weeks > 0 ? "다음 주" : "이전 주"].tap(); usleep(600_000) }
        let b = app.buttons[koDayLabel(date)]
        XCTAssertTrue(b.waitForExistence(timeout: 3), "달력에 \(koDayLabel(date)) 칸이 없다")
        b.tap(); sleep(1)
    }

    func textExists(containing s: String, timeout: TimeInterval = 3) -> Bool {
        app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", s)).firstMatch.waitForExistence(timeout: timeout)
            || app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", s)).firstMatch.exists
    }

    // MARK: 문자로 일정 추가

    func pasteMessage(_ text: String) {
        app.tabBars.buttons.element(boundBy: 0).tap(); sleep(1)
        app.buttons["문자로 일정 추가"].tap()
        let tv = app.textViews.firstMatch
        XCTAssertTrue(tv.waitForExistence(timeout: 5))
        tv.typeText(text)
        app.buttons["일정 추출"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH '일정 ' AND label CONTAINS '저장'")).firstMatch.waitForExistence(timeout: 15),
                      "일정 추출 뒤 저장 버튼이 나오지 않는다")
    }

    func hideKeyboard() {
        guard app.keyboards.count > 0 else { return }
        let ret = app.keyboards.buttons.matching(NSPredicate(format: "identifier IN {'Return', 'Done'} OR label IN {'완료', 'return', 'Done', 'done'}")).firstMatch
        if ret.exists { ret.tap() } else { app.swipeDown() }
        sleep(1)
    }

    /// 아이가 아직 없으면 앱이 '누구의 일정인가요?' 를 묻는다 — 이름을 넣고 진행한다.
    func answerChildAlertIfAsked(_ name: String = "하나") {
        let a = app.alerts.firstMatch
        guard a.waitForExistence(timeout: 3) else { return }
        print("=== APP ALERT ===\n\(a.debugDescription)\n=== END ===")
        if a.textFields.count > 0 { a.textFields.firstMatch.tap(); a.textFields.firstMatch.typeText(name) }
        let ok = a.buttons.allElementsBoundByIndex.last { !["취소", "Cancel"].contains($0.label) }
        ok?.tap(); sleep(1)
    }

    func saveExtracted() {
        hideKeyboard()
        let save = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '일정 ' AND label CONTAINS '저장'")).firstMatch
        save.tap(); sleep(1)
        answerChildAlertIfAsked()
        dismissSystemAlerts()
        sleep(1)
    }

    func field(containing s: String) -> XCUIElement {
        app.textFields.matching(NSPredicate(format: "value CONTAINS %@", s)).firstMatch
    }
}
