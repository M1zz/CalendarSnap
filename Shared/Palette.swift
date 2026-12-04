import SwiftUI

/// 앱의 색. 규칙은 셋이다.
///
/// 1. 밝은 색은 아이에게만 준다(아이마다 한 색). 동그라미 · 점의 바탕으로만 쓰고 글자색으로는 쓰지 않는다.
/// 2. 앱 자체의 색은 아이콘 달력 고리의 남색 하나(`AccentColor` · `navyButton`).
/// 3. 준비물은 어디서나 노란 쪽지(`note` 바탕 + `noteInk` 글자).
///
/// 값은 `Shared/Palette.xcassets` 에 있다(기본 · 고대비 · 다크 · 다크 고대비). 앱과 위젯이 함께 쓴다.
enum Palette {
    /// 화면 바탕
    static let paper = Color("Paper")
    /// 카드 바탕
    static let card = Color("Card")
    /// 옅은 칸(작은 단추 · 입력칸 바탕)
    static let chip = Color("Chip")
    /// 글자
    static let ink = Color("Ink")
    /// 보조 글자
    static let inkSub = Color("InkSub")
    /// 남색 글자 · 선 (= AccentColor)
    static let navy = Color("AccentColor")
    /// 주요 단추 바탕. 위 글자는 늘 흰색이다.
    static let navyButton = Color("NavyButton")
    /// 준비물 쪽지 바탕
    static let note = Color("Note")
    /// 준비물 쪽지 글자
    static let noteInk = Color("NoteInk")
    /// 달력의 쉬는 날(일요일) 글자
    static let sunday = Color("SundayRed")
    /// 아이 색 위에 얹는 글자
    static let kidInk = Color("KidInk")
    /// 아이 색. 등록한 순서대로 돌아가며 쓴다.
    static let kids: [Color] = (1...6).map { Color("Kid\($0)") }
}
