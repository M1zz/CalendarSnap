import XCTest

/// 주요 화면의 누를 수 있는 것을 하나씩 눌러 반응 없음 · 죽음 · 막다른 화면을 잡는다. (한국어 고정)
/// 결제 확정 · 구매 복원 · 바깥 링크(리뷰 · 개인정보 · 지원 페이지)는 누르지 않는다.
final class QAButtonTests: QABase {

    override func setUp() { continueAfterFailure = true }

    func norm() -> String {
        app.debugDescription.replacingOccurrences(of: "0x[0-9a-f]+", with: "", options: .regularExpression)
            .replacingOccurrences(of: "t = .*", with: "", options: .regularExpression)
    }

    /// 눌러서 화면이 바뀌는지, 앱이 살아 있는지, 원래 자리로 돌아올 수 있는지.
    func press(_ el: XCUIElement, _ name: String, anchor: XCUIElement, close: (() -> Void)? = nil) {
        guard el.waitForExistence(timeout: 3) else { XCTFail("'\(name)' 를 찾지 못했다"); return }
        let before = norm()
        el.tap(); sleep(2)
        if ["사진 찍기", "사진 선택"].contains(name) { dismissSystemAlerts() }
        XCTAssertEqual(app.state, .runningForeground, "'\(name)' 를 누르니 앱이 꺼졌다")
        let after = norm()
        if before == after { XCTFail("'\(name)' 를 눌러도 아무 반응이 없다"); shot("noresponse-\(name)"); return }
        print("=== PRESSED \(name) ===\n\(app.debugDescription)\n=== END ===")
        if let close { close() } else { goBack() }
        if !anchor.waitForExistence(timeout: 3) || !anchor.isHittable {
            shot("deadend-\(name)")
            XCTFail("'\(name)' 화면에서 돌아올 길을 찾지 못했다")
            // 다음 검사를 위해 앱을 다시 켠다
            relaunch()
        }
    }

    func goBack() {
        if app.alerts.count > 0 {
            let a = app.alerts.firstMatch
            let c = a.buttons.matching(NSPredicate(format: "label IN {'취소', 'Cancel'}")).firstMatch
            (c.exists ? c : a.buttons.firstMatch).tap(); sleep(1); return
        }
        let cancelId = app.buttons.matching(identifier: "Cancel").firstMatch
        if cancelId.exists && cancelId.isHittable { cancelId.tap(); sleep(2); return }
        for label in ["나중에", "닫기", "완료", "취소", "Close", "Done", "Cancel"] {
            let b = app.buttons[label]
            if b.exists && b.isHittable && b.frame.minY < 160 { b.tap(); sleep(1); return }
        }
        let nav = app.navigationBars.buttons.element(boundBy: 0)
        if nav.exists && nav.isHittable && nav.frame.minX < 100 { nav.tap(); sleep(1); return }
        let sbClose = springboard.buttons["닫기"]
        if sbClose.exists { sbClose.tap(); sleep(1); return }
        app.swipeDown(velocity: .fast); sleep(1)
    }

    func testCalendarButtons() {
        launch()
        app.tabBars.buttons.element(boundBy: 1).tap(); sleep(1)
        let header = app.buttons["오늘"]
        press(app.buttons["다음 주"], "다음 주", anchor: header, close: {})
        press(app.buttons["이전 주"], "이전 주", anchor: header, close: {})
        app.buttons["다음 주"].tap(); sleep(1)
        press(app.buttons["오늘"], "오늘", anchor: header, close: {})
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label == %@ AND selected == true", koDayLabel(Date()))).firstMatch.exists,
                      "'오늘' 을 눌러도 오늘이 골라지지 않았다")
        press(app.buttons["월간 달력으로 펼치기"], "월간 달력으로 펼치기", anchor: header, close: {})
        let dayButtons = app.buttons.matching(NSPredicate(format: "label MATCHES %@", "^[0-9]+월 [0-9]+일 .요일$"))
        XCTAssertGreaterThan(dayButtons.count, 20, "펼쳐도 한 달 칸이 보이지 않는다")
        let fold = app.buttons.matching(NSPredicate(format: "label CONTAINS '접기' OR label CONTAINS '주간'")).firstMatch
        if fold.exists { fold.tap(); sleep(1) }
        press(app.buttons["일정 유형"], "일정 유형", anchor: header, close: { self.app.tap() ; sleep(1); if !header.isHittable { self.goBack() } })
        press(app.buttons["이 날 일정 추가"], "이 날 일정 추가", anchor: header)
        let share = app.buttons["이 날 일정 공유하기"]
        if share.exists { press(share, "이 날 일정 공유하기", anchor: header) }
    }

    func testScanButtons() {
        launch()
        app.tabBars.buttons.element(boundBy: 0).tap(); sleep(1)
        let anchor = app.buttons["문자로 일정 추가"]
        press(app.buttons["사진 선택"], "사진 선택", anchor: anchor)
        press(app.buttons["사진 찍기"], "사진 찍기", anchor: anchor)
        press(anchor, "문자로 일정 추가", anchor: anchor)
        press(app.buttons["일정 직접 추가"].firstMatch, "일정 직접 추가", anchor: anchor)
    }

    func testSettingsButtons() {
        launch()
        let gear = app.buttons["설정"].firstMatch
        gear.tap(); sleep(1)
        let anchor = app.staticTexts["알림 설정"]
        press(app.buttons["요금제 보기"], "요금제 보기", anchor: anchor)
        let lockedChild = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '아이 추가'")).firstMatch
        press(lockedChild, "아이 추가(잠김)", anchor: anchor)
        press(app.buttons.matching(NSPredicate(format: "label BEGINSWITH '초대해서 함께 보기'")).firstMatch, "초대해서 함께 보기(잠김)", anchor: anchor)
        press(app.buttons["반을 추가해주세요"], "반을 추가해주세요", anchor: anchor)
        let hour = app.switches.matching(NSPredicate(format: "label BEGINSWITH '1시간 전'")).firstMatch
        for _ in 0..<3 where !hour.isHittable { app.swipeUp() }
        press(hour.switches.count > 0 ? hour.switches.firstMatch : hour, "1시간 전(잠김)", anchor: anchor)
        for name in ["피드백 보내기", "Siri와 단축어", "백업 및 복원"] {
            let b = app.buttons[name]
            for _ in 0..<3 where !(b.exists && b.isHittable) { app.swipeUp() }
            press(b, name, anchor: anchor)
        }
        press(app.buttons["완료"], "설정 완료", anchor: gear, close: {})
    }

    func testPaywallButtons() {
        launch()
        app.buttons["설정"].firstMatch.tap(); sleep(1)
        app.buttons["요금제 보기"].tap(); sleep(3)
        let anchor = app.staticTexts["요금제"].firstMatch
        XCTAssertTrue(anchor.waitForExistence(timeout: 5), "요금제 화면이 뜨지 않았다")
        press(app.buttons["평생, $4.99"].exists ? app.buttons["평생, $4.99"] : app.buttons.matching(NSPredicate(format: "label BEGINSWITH '평생'")).firstMatch,
              "Plus 평생 고르기", anchor: anchor, close: {})
        press(app.buttons["주 · 월 구독"].firstMatch, "주 · 월 구독", anchor: anchor, close: {})
        print("=== PAYWALL AFTER ===\n\(app.debugDescription)\n=== END ===")
        XCTAssertTrue(app.buttons["나중에"].exists, "요금제 화면에 닫는 버튼이 없다")
        app.buttons["나중에"].tap(); sleep(1)
        XCTAssertTrue(app.staticTexts["알림 설정"].waitForExistence(timeout: 3), "요금제 화면을 닫아도 설정으로 돌아오지 않았다")
    }
}
