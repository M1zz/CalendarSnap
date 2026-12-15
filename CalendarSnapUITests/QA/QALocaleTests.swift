import XCTest

/// 언어마다 주요 화면을 돌며 ① 번역 안 된 글 ② 키가 그대로 보이는 글 ③ 그 언어에서만 죽는 것을 잡는다.
/// 문구가 아니라 자리 · 아이콘 식별자로 화면을 연다.
final class QALocaleTests: QABase {
    var issues: [String] = []

    override func setUp() { continueAfterFailure = true }

    /// 화면 계층 글에서 label · value · placeholder 를 뽑는다(키보드 · 상태 막대는 뺀다).
    func texts() -> [String] {
        let dump = app.debugDescription
        var out: [String] = []
        let re = try! NSRegularExpression(pattern: "(?:label|placeholderValue): '([^']*)'|value: ([^,\\n]+)")
        for line in dump.split(separator: "\n") {
            let l = String(line)
            if l.contains("Keyboard") && !l.contains("Keyboard Focused") { continue }
            for m in re.matches(in: l, range: NSRange(l.startIndex..., in: l)) {
                for g in 1...2 { if let r = Range(m.range(at: g), in: l) { out.append(String(l[r])) } }
            }
        }
        return out
    }

    func check(_ screen: String, _ lang: String) {
        XCTAssertEqual(app.state, .runningForeground, "[\(lang)] \(screen) 에서 앱이 죽었다")
        guard app.state == .runningForeground else { return }
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = "\(lang)-\(screen)"; a.lifetime = .keepAlways; add(a)
        let all = Set(texts())
        let keyRe = try! NSRegularExpression(pattern: "^[a-z][a-zA-Z0-9]*([._][a-zA-Z0-9]+){1,}$")
        for t in all.sorted() {
            if keyRe.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil, !t.contains("@"), !t.hasSuffix(".com") {
                issues.append("[\(lang)] \(screen): 키가 그대로 보임 '\(t)'")
            }
            if lang != "ko", t.range(of: "\\p{Hangul}", options: .regularExpression) != nil, !t.contains("한국어") {
                issues.append("[\(lang)] \(screen): 한글이 보임 '\(t.prefix(80))'")
            }
        }
        print("=== TEXTS \(lang) \(screen) ===\n" + all.sorted().joined(separator: "\n") + "\n=== END ===")
    }

    func back() {
        sleep(1)
        let top = app.buttons.allElementsBoundByIndex.filter { $0.exists && $0.frame.minY < 140 && $0.frame.minY > 40 && $0.frame.minX < 120 && $0.isHittable }
        if let b = top.first { b.tap() } else { app.swipeDown(velocity: .fast) }
        sleep(1)
    }

    func sweep(_ lang: String) {
        launch(lang, extra: ["-demoLang", lang, "-demoScreen", "calendar"])
        sleep(2)
        check("calendar-week", lang)
        let expand = app.buttons["chevron.compact.down"]
        if expand.exists {
            expand.tap(); sleep(1); check("calendar-month", lang)
            let fold = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chevron.compact'")).firstMatch
            if fold.exists { fold.tap(); sleep(1) }
        }

        app.tabBars.buttons.element(boundBy: 0).tap(); sleep(1)
        check("scan-home", lang)
        app.buttons["doc.on.clipboard"].tap(); sleep(2); check("paste-sheet", lang); back()
        let manual = app.buttons.containing(.image, identifier: "plus.circle.fill").firstMatch
        if manual.exists { manual.tap(); sleep(2); check("manual-add", lang); back() }

        app.buttons["gearshape"].firstMatch.tap(); sleep(2)
        check("settings-1", lang)
        app.swipeUp(); sleep(1); check("settings-2", lang)
        app.swipeUp(); sleep(1); check("settings-3", lang)
        app.swipeDown(); app.swipeDown(); sleep(1)
        back()

        app.terminate()
        launch(lang, extra: ["-demoLang", lang, "-demoScreen", "events"])
        sleep(2); check("scan-events", lang)
        app.terminate()
        launch(lang, extra: ["-demoLang", lang, "-demoScreen", "settings"])
        sleep(2); check("demo-settings", lang)

        for i in issues { XCTFail(i) }
    }

    /// 요금제 화면(시험 자료 없이 — 무료 상태). '구매 복원' 은 누르지 않는다.
    /// 새로 깐 상태에서 돌린다 — 앞의 한국어 데모가 남긴 아이 이름(지호 · 서아)이 뒤 설정 화면에 비쳐 '한글이 보임' 으로 잡힌다.
    func paywall(_ lang: String) {
        launch(lang)
        app.buttons["gearshape"].firstMatch.tap(); sleep(2)
        let plan = app.cells.element(boundBy: 2).buttons.firstMatch
        guard plan.exists, !plan.label.contains("복원"), !plan.label.contains("Restore") else { XCTFail("[\(lang)] 요금제 보기 버튼을 찾지 못했다: \(plan.label)"); return }
        plan.tap(); sleep(3); check("paywall-1", lang)
        app.swipeUp(); sleep(1); check("paywall-2", lang)
        app.swipeUp(); sleep(1); check("paywall-3", lang)
        for i in issues { XCTFail(i) }
    }
    func testPaywall_ko() { paywall("ko") }
    func testPaywall_en() { paywall("en") }

    func testLocale_ko() { sweep("ko") }
    func testLocale_en() { sweep("en") }

    /// 새로 깐 상태의 첫 실행 화면(영어). 스크립트가 앱을 지운 뒤에만 돌린다.
    func testOnboarding_en() throws {
        launch("en", skipIntro: false)
        guard app.staticTexts.count > 0 else { throw XCTSkip("") }
        for i in 1...6 {
            check("onboarding-\(i)", "en")
            let name = app.textFields.firstMatch
            if name.exists, ((name.value as? String) ?? "") == (name.placeholderValue ?? "") { name.tap(); name.typeText("Mia"); hideKeyboard() }
            let candidates = app.buttons.allElementsBoundByIndex.filter { $0.exists && $0.isHittable && $0.frame.width > 300 }
            guard let b = candidates.first(where: { $0.frame.minY > 400 }) else { break }
            b.tap(); sleep(2)
            dismissSystemAlerts()
        }
        for i in issues { XCTFail(i) }
    }
}
