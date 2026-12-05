#!/bin/zsh
# 아이폰 6.9" 원본 캡처 — 1320×2868 을 docs/screenshots/raw/<앱 언어>/0N-….png 에 둔다(올라가지 않는다).
# 달력 · 스캔 두 장은 헤더 · 검색 결과 그림도 쓰므로 docs/screenshots/raw/creative/<앱 언어>/ 에도 같이 둔다.
# 찍은 뒤: python3 scripts/make_marketing_screenshots.py && python3 scripts/make_creative_assets.py
#
# 사용법: zsh scripts/capture_iphone.sh <iPhone 6.9" 시뮬레이터 UDID> [앱 언어 ...]   (언어를 안 주면 25개 모두)
#   - Debug 빌드가 build/dd/Build/Products/Debug-iphonesimulator/CalendarSnap.app 에 있어야 한다
#     (-demoLang · -demoScreen 은 DEBUG 전용, 켤 때마다 가상의 두 아이 일정을 그 언어로 새로 채운다).
#   - 일부만 다시: ONLY="calendar" zsh scripts/capture_iphone.sh <UDID> de
set -u
cd "$(dirname "$0")/.."

DEV=$1; shift
APP=build/dd/Build/Products/Debug-iphonesimulator/CalendarSnap.app
BUNDLE=com.devkoan.CalendarSnap
ALL=(ko en en-GB zh-Hans zh-Hant ja ru es de fr it pt-BR th vi cs da el fi id nb nl pl sv tr ar)
if (( $# )); then LANGS=($@); else LANGS=($ALL); fi
# 장면(-demoScreen, ContentView.swift 의 ScreenshotDemo) → 파일 이름
SCENES=(scan events calendar settings)
NAMES=(01-scan 02-events 03-calendar 04-reminders)
typeset -A CREATIVE=(calendar 01-calendar scan 02-scan)

t() { perl -e 'alarm shift; exec @ARGV' "$@"; }   # 시뮬레이터가 멈추면 기다리지 않는다

locale_of() {   # 아랍어는 앱 안 날짜도 그레고리력 · 0-9
  case $1 in
    ko) echo ko_KR ;; en) echo en_US ;; en-GB) echo en_GB ;; zh-Hans) echo zh_CN ;; zh-Hant) echo zh_TW ;;
    ja) echo ja_JP ;; ru) echo ru_RU ;; es) echo es_ES ;; de) echo de_DE ;; fr) echo fr_FR ;; it) echo it_IT ;;
    pt-BR) echo pt_BR ;; th) echo "th_TH@calendar=gregorian" ;; vi) echo vi_VN ;; cs) echo cs_CZ ;; da) echo da_DK ;; el) echo el_GR ;;
    fi) echo fi_FI ;; id) echo id_ID ;; nb) echo nb_NO ;; nl) echo nl_NL ;; pl) echo pl_PL ;; sv) echo sv_SE ;;
    tr) echo tr_TR ;; ar) echo "ar_SA@calendar=gregorian;numbers=latn" ;; *) echo en_US ;;
  esac
}

t 120 xcrun simctl boot $DEV 2>/dev/null
t 300 xcrun simctl bootstatus $DEV -b >/dev/null
t 30 xcrun simctl ui $DEV appearance light
t 60 xcrun simctl status_bar $DEV override --time 9:41 --dataNetwork wifi --wifiMode active --wifiBars 3 \
  --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100 >/dev/null 2>&1
t 60 xcrun simctl uninstall $DEV $BUNDLE >/dev/null 2>&1   # 새로 깐다 — 쌓인 실행 횟수 · 설치 날 때문에 뜨는 LeeoKit 물음 창이 찍히지 않게
t 300 xcrun simctl install $DEV $APP || { echo "설치 실패"; exit 1; }
t 30 xcrun simctl privacy $DEV grant all $BUNDLE >/dev/null 2>&1   # 권한 창이 찍히지 않게

for lang in $LANGS; do
  echo "── $lang"
  out=docs/screenshots/raw/$lang; mkdir -p $out
  for i in {1..$#SCENES}; do
    scene=$SCENES[$i]
    [[ -n ${ONLY:-} && " $ONLY " != *" $scene "* ]] && continue
    file=$out/$NAMES[$i].png
    ok=0
    for try in 1 2 3; do
      # 첫 실행 인사(LeeoKit 축하) · 할인 띠는 끈다. 새 화면 짜임(미리 써 보기)은 켜지 않는다 — 기본 화면을 찍는다.
      t 180 xcrun simctl launch --terminate-running-process $DEV $BUNDLE \
        -demoLang $lang -demoScreen $scene -AppleLanguages "($lang)" -AppleLocale "$(locale_of $lang)" \
        -leeo.celebration.done "(welcome)" -LeeoSaleOff YES >/dev/null 2>&1 || continue
      sleep 6
      tmp=${TMPDIR:-/tmp}/calendarsnap-shot-$$.png
      t 90 xcrun simctl io $DEV screenshot $tmp >/dev/null 2>&1 && mv -f $tmp $file && { ok=1; break; }
    done
    if (( ok )); then
      echo "  $file"
      if [[ -n ${CREATIVE[$scene]:-} ]]; then
        mkdir -p docs/screenshots/raw/creative/$lang && cp -f $file docs/screenshots/raw/creative/$lang/$CREATIVE[$scene].png
      fi
    else
      echo "  ✗ $file"
    fi
  done
done
