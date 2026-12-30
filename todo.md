# CalendarSnap TODO

## 작은 글자 · 줄표 훑기 (2026-12-31, iOS 빌드 통과 · 위젯과 화면 4개 찍어 확인)
- [x] 앱과 위젯의 작은 글자 52곳을 본문 크기로
- [x] 위젯: 중간 칸은 가까운 일정 둘만(전에는 셋), 작은 칸은 아이 이름이 있으면 제목 한 줄
- [x] 번역 25개 언어와 스토어 글의 줄표를 걷어 냄. 러시아어 부제: Фото объявления: план месяца
- [ ] 위젯 머리말("다가오는 일정")의 minimumScaleFactor(0.8) 은 그대로. 긴 언어에서 작은 칸에 안 들어가면 아이콘을 뺄지 정해야 한다

## 유료 순간 고치기 (2026-12-28, 빌드 확인 전)
- [x] 잠긴 위젯 맛보기: "아이일정 Pro에서 열려요" 위에 내 다음 일정 제목 한 줄을 보인다. 언제 · 누구 · 그다음 일정은 Pro. 새 문자열 없음
- [x] 스토어 설명(25개 언어)에 무료 · Plus · Pro 선을 적었다. 함께 보기와 위젯이 Pro, 아이 여러 명이 Plus 임을 말한다
- [ ] 릴리즈노트는 쓰지 않았다(위젯 맛보기 한 줄뿐). 다음 기능과 함께 낼 때 "잠긴 위젯에서도 다음 일정 제목이 보여요" 를 넣는다
- [ ] `gateBlocked` 는 아직 안 남긴다(`paywallShown(reason:)` 은 이미 문턱별로 남는다)
- [x] 스토어 프로모션 문구(25개 언어)를 무료 핵심(사진 한 장으로 한 달 일정과 준비물 알림) 중심으로 다시 쓰고, 함께 보기와 위젯은 Pro 라고 말한다 (사용자 결정)

## 아이폰 듀오 대응 (2026-10-30, 듀오 시뮬레이터 빌드 성공 · `-FoldPretend` 세로 화면 · 접힌 바깥 화면 확인 · 실기기 확인 안 함)
- [x] 앱 루트에 `.foldAware()` (LeeoKit Fold) — 시트 · 알림창이 접힌 선을 비킨다
- [x] 펴면 왼쪽(세로면 아래) 스캔 | 오른쪽(위) 달력. 찍고 저장한 일정이 바로 옆 달력에 선다 (`ContentView` 의 `FoldSplitView`)
- [x] 펼친 화면은 두 쪽이 다 보이므로 탭바를 숨기고, 달력 탭으로 가려 하면(저장 뒤 이동 포함) 스캔에 남긴다. 접으면 달력 탭으로 돌려 놓는다 (`foldRedirectTab`)
- [x] 사진 크게 보기(fullScreenCover)는 `.foldConfined()`
- [x] 툴바 글자 버튼에 아이콘: 취소 · 추가 · 완료 · 일정 추출 (새 문자열 없음)
- [ ] 오른쪽 판 달력과 달력 탭은 다른 뷰라, 펴고 접으면 달력에서 고른 날 · 보던 달이 오늘로 돌아간다
- [ ] 가로로 편 화면 · 실기기 확인
- 확인: `xcrun simctl create … iPhone-Duo` 에 설치하고 `-demoScreen events -FoldPretend` 로 실행, 바깥 화면은 `simctl io … screenshot --display=<바깥 화면 UUID>`

## 애플 캘린더 중복 등록
- [x] 중복 판정 강화 (EventDuplicate): 같은 날 같은 제목(공백·기호 무시) 또는 같은 시각에 비슷한 제목이면 중복
- [x] 캘린더에 이미 쌓인 중복 사본은 먼저 만든 것 하나만 남기고 정리 (반복 일정 제외)
- [x] 앱 내 저장·스캔 병합·파일 가져오기도 같은 규칙 적용
- [ ] 실기기: 같은 달력 사진 두 번 스캔해서 캘린더에 중복이 안 생기는지 확인

## 달력 탭
- [x] 기본 주간 접힘 + 오늘 일정 큼지막하게 (오늘/내일/어제 라벨, 큰 제목·시각, 빈 날 안내)

## v1.0.4
- [x] 버전 1.0.4 / 빌드 3으로 상향 (앱·위젯 4개 빌드 설정)
- [x] origin/main(1.0.3) 머지 — LeeoKit 피드백·리뷰, OCR 방향 개선과 가족 공유 통합
- [x] feat/family-share 브랜치 머지 — 구 구현(FamilyShareService/View)은 제외하고 문서(개인정보 처리방침·README)만 반영
- [ ] 확인 필요: 파일 내보내기("아이일정 사용자에게 보내기") 제거 유지 여부 — 머지에서 로컬(제거) 쪽 채택
- [ ] 수동: 실기기 2대 초대·수락 테스트 (아래 가족 공유 항목 참고)

## v1.0.1
- [x] 버전 1.0.1로 상향 (앱·위젯)
- [x] 달력 탭 공유 메뉴 제거 → "이 날 일정 공유하기"(하루치 텍스트)만 유지

## 반 필터
- [x] 아이 1명일 때 반 필터 미작동 버그 수정 (selectedChild 폴백)
- [x] rawText에만 남은 반 표기 감지
- [x] 저장된 다른 반 일정 정리 제안 (앱 시작·설정 변경 시)

## 가족 공유 (CloudKit CKShare)
- [x] Capability 설정 (entitlements·Info.plist·AppDelegate/SceneDelegate)
- [x] 동기화 코어 (RecordMapper·SyncStateStore·FamilySyncManager, CKSyncEngine)
- [x] 스토어 훅 + UI 연결 (EventStore/ReminderSettings/ChildAvatarStore 훅, 설정 화면 가족 공유 섹션)
- [x] pbxproj 새 파일 등록 + 빌드·시뮬레이터 실행 검증 (미로그인 상태 UI 확인)
- [ ] 수동: Xcode에서 iCloud(CloudKit)·Push Notifications capability 추가 확인 (팀 QGAQ3AY3R3 — entitlements는 이미 반영됨, Xcode가 포털에 컨테이너 등록하는지 확인 필요)
- [ ] 수동(필수, 공유 실패 1순위 원인): CloudKit Console에서 Event·Child 스키마 Development → Production 배포
- [x] 초대 링크를 눌러도 데이터가 안 들어오는 문제 수정
      - CKShare.publicPermission을 .none → .readWrite (링크만 받은 사람도 수락 가능)
      - 기존에 .none으로 만들어진 공유는 재사용 시 자동 승격
      - accept()의 조용한 early return 제거 → 실패/거절 사유를 항상 안내
      - 수락 직후 공유 존 노출 지연 대비 fetch 재시도(최대 4회)
      - AppDelegate에도 userDidAcceptCloudKitShareWith 안전망 추가
- [x] 아내 기기 공유 실패 원인 분석 후 코드 수정
      - 공유 시작 시 지문 무시하고 전체 강제 업로드 (개발→운영 빌드 전환 시 서버가 비어도 안 올라가던 문제)
      - 업로드 실패(스키마 미배포 등)를 조용히 넘기지 않고 안내
      - 공유 중지 시 역할 초기화, 아무도 수락 안 한 내 공유는 초대 수락 시 자동으로 접고 참여
      - 공유 생성 실패 시 소유자 역할 되돌림
      - 카카오톡 링크는 Safari로 열라고 안내, 참여자 상태 caption 폰트 제거
      - 원격 일정 병합에도 새 중복 규칙 적용
- [ ] 이번 수정 + 링크 권한 수정을 새 버전으로 배포 후 두 기기 모두 업데이트
- [ ] 실기기 2대(서로 다른 Apple ID)로 초대→수락→양방향 동기화 테스트
- [ ] 확인 필요: 두 기기가 같은 CloudKit 환경인지 (Xcode 설치=Development / TestFlight=Production은 서로 안 보임)
