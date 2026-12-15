import XCTest

/// 스토어가 약속한 핵심 기능을 첫 화면부터 결과가 보일 때까지 따라간다. (한국어 고정)
final class QACoreTests: QABase {

    /// 처음 열면 예시 알림장으로 바로 써 볼 수 있다 — 그리고 예시는 저장되지 않는다.
    /// 새로 깐 상태에서만 뜻이 있다(스크립트가 앱을 지우고 이 시험을 먼저 돌린다).
    func test01_OnboardingSampleReadsEvents() throws {
        launch(skipIntro: false)
        guard app.buttons["건너뛰기"].waitForExistence(timeout: 5) else { throw XCTSkip("첫 실행 화면이 없다(새로 깐 상태가 아님)") }
        app.buttons["사진 한 장이면 끝나요"].tap(); sleep(1)
        XCTAssertTrue(app.buttons["읽어 오기"].waitForExistence(timeout: 5))
        app.buttons["읽어 오기"].tap()
        XCTAssertTrue(app.staticTexts["찾은 일정"].waitForExistence(timeout: 15), "예시 알림장에서 일정을 찾지 못했다")
        let rows = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "^[0-9]+월 [0-9]+일 \\(.\\), .+"))
        for _ in 0..<10 where rows.count < 2 { sleep(1) }   // 하나씩 나타난다
        XCTAssertGreaterThanOrEqual(rows.count, 2, "찾은 일정이 2개 미만")
        shot("onboarding-sample")
        let firstRow = rows.element(boundBy: 0).label   // 예: 1월 10일 (일), 소풍 도시락
        let title = String(firstRow.split(separator: ",", maxSplits: 1)[1]).trimmingCharacters(in: .whitespaces)
        // 남은 단계(아이 이름 · 알림 시점)를 끝까지 넘긴다
        for _ in 0..<5 where !app.buttons["나중에"].exists {
            let name = app.textFields["아이 이름 (예: 지호)"]
            if name.exists && ((name.value as? String) ?? "").hasPrefix("아이 이름") { name.tap(); name.typeText("하나"); hideKeyboard() }
            let next = ["다음", "읽어 오기"].map { app.buttons[$0] }.first { $0.exists && $0.isHittable }
            next?.tap(); sleep(2)
            dismissSystemAlerts()
        }
        XCTAssertTrue(app.buttons["나중에"].waitForExistence(timeout: 5), "첫 실행 화면이 알림 시점 단계까지 가지 않았다")
        app.buttons["나중에"].tap(); sleep(1)
        XCTAssertTrue(app.buttons["문자로 일정 추가"].waitForExistence(timeout: 5), "첫 실행 화면을 마친 뒤 첫 화면으로 오지 않았다")

        // 예시는 저장하지 않는다고 했다 → 그 날 달력에 예시 일정이 없어야 한다
        let parts = firstRow.split(separator: " ")
        let m = Int(parts[0].dropLast())!, d = Int(parts[1].dropLast())!
        var comps = Calendar.current.dateComponents([.year], from: Date()); comps.month = m; comps.day = d
        var date = Calendar.current.date(from: comps)!
        if date < Calendar.current.startOfDay(for: Date()) { date = Calendar.current.date(byAdding: .year, value: 1, to: date)! }
        openCalendar(on: date)
        XCTAssertFalse(textExists(containing: title, timeout: 2), "예시 일정 '\(title)' 이 달력에 저장돼 있다")
    }

    /// 문자를 붙여 넣으면 날짜를 찾아 일정으로 — '내일' 같은 말도 날짜로. 저장하면 달력에 보이고, 다시 켜도 남는다.
    func test02_PasteMessageCreatesEvents() {
        launch()
        turnOffAppleCalendar()
        let later = day(8)
        pasteMessage("내일 Q\(tag)A 체육복 입고 등원해 주세요.\n\(koShort(later)) Q\(tag)B 크리스마스 행사, 산타 모자 지참")
        shot("paste-result")
        let a = field(containing: "Q\(tag)A"), b = field(containing: "Q\(tag)B")
        XCTAssertTrue(a.exists, "'내일' 문장이 일정으로 나오지 않았다")
        XCTAssertTrue(b.exists, "날짜 있는 문장이 일정으로 나오지 않았다")
        // 각 일정 칸의 날짜 확인
        let cells = app.cells
        let cellA = cells.containing(NSPredicate(format: "label CONTAINS %@", "Q\(tag)A")).firstMatch
        let cellB = cells.containing(NSPredicate(format: "label CONTAINS %@", "Q\(tag)B")).firstMatch
        XCTAssertTrue(cellA.buttons.matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", pickerValue(day(1)), pickerValue(day(1)))).firstMatch.exists,
                      "'내일' 이 \(pickerValue(day(1))) 로 바뀌지 않았다")
        XCTAssertTrue(cellB.buttons.matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", pickerValue(later), pickerValue(later))).firstMatch.exists,
                      "\(koShort(later)) 이 날짜로 읽히지 않았다")
        saveExtracted()

        openCalendar(on: day(1))
        XCTAssertTrue(textExists(containing: "Q\(tag)A"), "저장한 '내일' 일정이 달력 그 날에 없다")
        openCalendar(on: later)
        XCTAssertTrue(textExists(containing: "Q\(tag)B"), "저장한 일정이 달력 그 날에 없다")

        relaunch()
        openCalendar(on: later)
        XCTAssertTrue(textExists(containing: "Q\(tag)B"), "강제로 끄고 다시 켜니 저장한 일정이 사라졌다")
    }

    /// 저장 전에 제목을 고치고, 필요 없는 일정은 밀어서 지운다 — 고친 대로만 저장된다.
    func test03_EditAndSwipeDeleteBeforeSave() {
        launch()
        turnOffAppleCalendar()
        let d1 = day(9), d2 = day(10)
        pasteMessage("\(koShort(d1)) E\(tag)K 현장학습\n\(koShort(d2)) E\(tag)X 재롱잔치")
        let keepCell = app.cells.containing(NSPredicate(format: "label CONTAINS %@", "E\(tag)K")).firstMatch
        XCTAssertTrue(keepCell.exists, "날짜 있는 첫 문장이 일정으로 나오지 않았다")
        let keep = keepCell.textFields.firstMatch
        keep.tap()
        // 글자 전부 지우고 새 제목
        let old = (keep.value as? String) ?? ""
        keep.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count + 2))
        keep.typeText("고친제목 E\(tag)Z")
        hideKeyboard()
        let drop = app.cells.containing(NSPredicate(format: "label CONTAINS %@", "E\(tag)X")).firstMatch
        XCTAssertTrue(drop.exists)
        drop.swipeLeft(); sleep(1)
        let del = app.buttons.matching(NSPredicate(format: "label IN {'삭제', 'Delete'}")).firstMatch
        if del.exists { del.tap() }
        sleep(1)
        XCTAssertFalse(app.cells.containing(NSPredicate(format: "label CONTAINS %@", "E\(tag)X")).firstMatch.exists, "밀어서 지운 일정이 목록에 남아 있다")
        shot("edit-before-save")
        saveExtracted()

        openCalendar(on: d1)
        XCTAssertTrue(textExists(containing: "고친제목 E\(tag)Z"), "고친 제목으로 저장되지 않았다")
        XCTAssertFalse(textExists(containing: "E\(tag)K", timeout: 1), "고치기 전 제목이 저장됐다")
        openCalendar(on: d2)
        XCTAssertFalse(textExists(containing: "E\(tag)X", timeout: 1), "지운 일정이 저장됐다")
    }

    /// 일정 직접 추가 → 달력에 보이고, 다시 켜도 남고, 지우면 다시 켜도 없다.
    func test04_ManualAddPersistsAndDelete() {
        launch()
        turnOffAppleCalendar()
        app.tabBars.buttons.element(boundBy: 0).tap(); sleep(1)
        app.buttons["일정 직접 추가"].firstMatch.tap()
        let child = app.textFields["아이 이름 (예: 지호)"]
        if child.waitForExistence(timeout: 2) { child.tap(); child.typeText("하나") }
        let title = app.textFields["제목 (예: 소풍, 준비물의 날)"]
        XCTAssertTrue(title.waitForExistence(timeout: 3))
        title.tap(); title.typeText("직접 M\(tag)")
        let memo = app.textFields["예: 도시락, 물통 지참"]
        memo.tap(); memo.typeText("물통 M\(tag)memo")
        XCTAssertTrue(app.buttons["추가"].isEnabled, "제목을 넣었는데 추가 버튼이 꺼져 있다")
        app.buttons["추가"].tap(); sleep(2)
        dismissSystemAlerts()

        openCalendar(on: Date())
        XCTAssertTrue(textExists(containing: "직접 M\(tag)"), "직접 추가한 일정이 오늘 달력에 없다")
        relaunch()
        openCalendar(on: Date())
        let row = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "직접 M\(tag)")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 3), "다시 켜니 직접 추가한 일정이 사라졌다")

        // 지우기: 밀어서 → 없으면 눌러 들어가 삭제
        row.swipeLeft(); sleep(1)
        var del = app.buttons.matching(NSPredicate(format: "label CONTAINS '삭제'")).firstMatch
        if !del.exists {
            if app.buttons["취소"].exists { app.buttons["취소"].tap() }
            row.tap(); sleep(2); shot("event-detail")
            del = app.buttons.matching(NSPredicate(format: "label CONTAINS '삭제'")).firstMatch
            for _ in 0..<3 where !del.exists { app.swipeUp() }
        }
        XCTAssertTrue(del.exists, "일정을 지울 방법(삭제 버튼)을 찾지 못했다")
        del.tap(); sleep(1)
        let confirm = app.buttons.matching(NSPredicate(format: "label CONTAINS '삭제'")).firstMatch
        if confirm.exists && (app.alerts.count > 0 || app.sheets.count > 0) { confirm.tap(); sleep(1) }
        XCTAssertFalse(textExists(containing: "직접 M\(tag)", timeout: 1), "지운 일정이 달력에 남아 있다")
        relaunch()
        openCalendar(on: Date())
        XCTAssertFalse(textExists(containing: "직접 M\(tag)", timeout: 2), "지운 일정이 다시 켜니 돌아왔다")
    }

    /// 알림 시점 설정을 바꾸면 다시 켜도 남는다.
    func test05_SettingPersists() {
        launch()
        app.buttons["설정"].firstMatch.tap(); sleep(1)
        let sw = app.switches["당일 아침"]
        for _ in 0..<3 where !sw.isHittable { app.swipeUp() }
        let before = sw.value as? String
        sw.switches.firstMatch.tap(); sleep(1)
        let changed = sw.value as? String
        XCTAssertNotEqual(before, changed, "스위치를 눌렀는데 바뀌지 않았다")
        app.buttons["완료"].tap(); sleep(1)
        relaunch()
        app.buttons["설정"].firstMatch.tap(); sleep(1)
        let sw2 = app.switches["당일 아침"]
        for _ in 0..<3 where !sw2.isHittable { app.swipeUp() }
        XCTAssertEqual(sw2.value as? String, changed, "다시 켜니 '당일 아침' 설정이 되돌아갔다")
        sw2.switches.firstMatch.tap(); sleep(1)   // 원래대로
        app.buttons["완료"].tap()
    }

    /// 아이 이름을 바꾸면 다시 켜도 남는다.
    func test06_ChildNamePersists() {
        launch()
        app.buttons["설정"].firstMatch.tap(); sleep(1)
        let name = app.textFields["이름 (예: 지호)"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 3), "설정에 아이 이름 칸이 없다")
        name.tap()
        let old = (name.value as? String) ?? ""
        let isPlaceholder = old == "이름 (예: 지호)"
        if !isPlaceholder { name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count + 2)) }
        name.typeText("아이C\(tag)")
        app.buttons["완료"].tap(); sleep(2)
        relaunch()
        app.buttons["설정"].firstMatch.tap(); sleep(1)
        XCTAssertTrue(app.textFields.matching(NSPredicate(format: "value CONTAINS %@", "아이C\(tag)")).firstMatch.waitForExistence(timeout: 3),
                      "다시 켜니 아이 이름이 바뀐 값으로 남아 있지 않다")
        app.buttons["완료"].tap()
    }

    /// '이번 주 금요일' 같은 말도 날짜로 바뀐다.
    func test07_RelativeWeekdayPhrase() {
        launch()
        var cal = Calendar(identifier: .gregorian); cal.firstWeekday = 1
        let start = cal.dateInterval(of: .weekOfYear, for: Date())!.start
        let friday = cal.date(byAdding: .day, value: 5, to: start)!
        pasteMessage("이번 주 금요일 W\(tag) 숲체험, 우비 지참")
        let cell = app.cells.containing(NSPredicate(format: "label CONTAINS %@", "W\(tag)")).firstMatch
        XCTAssertTrue(cell.exists, "'이번 주 금요일' 문장이 일정으로 나오지 않았다")
        XCTAssertTrue(cell.buttons.matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", pickerValue(friday), pickerValue(friday))).firstMatch.exists,
                      "'이번 주 금요일' 이 \(pickerValue(friday)) 로 바뀌지 않았다")
        shot("relative-friday")
        app.buttons["스캔 결과 지우기"].tap(); sleep(1)
        let confirm = app.buttons.matching(NSPredicate(format: "label CONTAINS '지우기' OR label CONTAINS '삭제'")).allElementsBoundByIndex.last
        if app.alerts.count > 0 || app.sheets.count > 0 { confirm?.tap() }
    }
}
