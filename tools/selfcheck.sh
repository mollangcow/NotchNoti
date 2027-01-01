#!/bin/bash
# tools/selfcheck.sh: NotchNoti 자체 점검. 배포 전이나 큰 변경 뒤에 단계별로 돌려 버그를 찾는다.
#
# 사용: tools/selfcheck.sh            모든 단계
#       tools/selfcheck.sh 3 4        고른 단계만
#       tools/selfcheck.sh 4 --scene demo,voice --config notch,island30   고른 장면과 설정만(작은 수정 뒤)
# 단계:
#   1 빌드     오류 없이 빌드되고 새 경고가 없는지
#   2 정적     코드 규칙: 로그에 알림 내용과 이름을 남기는 곳, UI 문구의 가운뎃점(·), 고정 좌표 기준, 커밋하면 안 되는 파일,
#              번역(한글 문구가 모두 번역 자리인지, 언어 표에 빠진 키가 없는지: tools/check-strings.swift)
#   3 논리     앱 안 계산과 판정 규칙(SelfTest.swift, --selftest)
#   4 화면     노치와 아일랜드(메뉴 막대 24, 30, 37pt) 데모를 찍어 모양 범위를 픽셀로 확인(tools/check-frames.swift).
#              겹친 동작(전환 중에 다른 일이 잇달아 오는 장면)도 0.04초마다 찍어 본다. 오래 걸리는 장면부터 넷씩 동시에 돌리고,
#              장면 목록표의 그림 수, 검사 수와 다르면 실패로 본다(빠진 것을 놓치지 않게).
#              앱 언어는 한국어로 고정하고(-AppleLanguages), 영어, 일본어로 몇 장면을 더 찍는다(notch-en, island30-en, notch-ja, island30-ja).
#   5 로그     데모 로그에 알림 내용이 새지 않았는지, 오류가 없는지
# 3, 4단계는 시스템 언어와 상관없이 앱을 한국어로 띄운다(점검 기준 글자가 한국어다).
# 결과와 스냅숏은 build/selfcheck/<시각>/에 남는다(build/는 커밋하지 않음). 실패가 하나라도 있으면 1로 끝난다.
# 데모는 창을 띄우지만 디스코드, 음악 앱, 시스템 설정은 건드리지 않는다.

set -u
cd "$(dirname "$0")/.."
ROOT=$(pwd)
SRC=$(find Sources -name '*.swift' | sort)   # 앱 소스(정적 점검 대상)
OUT="${SELFCHECK_OUT:-$ROOT/build/selfcheck/$(date +%Y%m%d-%H%M%S)}"
mkdir -p "$OUT"
APP="$ROOT/build/NotchNoti.app"
STAGES=(); ONLY_SCENE=""; ONLY_CONFIG=""
while [ $# -gt 0 ]; do
    case $1 in
        --scene) ONLY_SCENE=${2:-}; shift ;;
        --config) ONLY_CONFIG=${2:-}; shift ;;
        [1-5]) STAGES+=("$1") ;;
        *) echo "모르는 옵션: $1" >&2; exit 2 ;;
    esac
    shift
done
[ ${#STAGES[@]} -eq 0 ] && STAGES=(1 2 3 4 5)
# 장면 하나만 맡은 실행(4단계가 스스로를 부른 것)은 다른 단계를 돌지 않는다
[ -n "${SELFCHECK_SCENE:-}" ] && STAGES=(scene)
FAILED=()

want() { for s in "${STAGES[@]}"; do [ "$s" = "$1" ] && return 0; done; return 1; }
title() { echo; echo "━━ $1 ━━"; }
fail() { echo "  ✗ $1"; FAILED+=("$1"); }
pass() { echo "  ✓ $1"; }

# ── 1 빌드 ─────────────────────────────────────────────
if want 1; then
    title "1단계: 빌드"
    ./build.sh > "$OUT/build.log" 2>&1
    if grep -q "빌드 완료" "$OUT/build.log" && ! grep -q "error:" "$OUT/build.log"; then
        pass "빌드 성공"
    else
        fail "빌드 실패(build/selfcheck의 build.log 참고)"; grep "error:" "$OUT/build.log" | head -5 | sed 's/^/    /'
    fi
    # 앱 코드의 경고(도구가 내는 알림은 빼고)
    warns=$(grep -E "^Sources/[^:]+\.swift:[0-9]+:[0-9]+: warning" "$OUT/build.log" | sort -u)
    if [ -z "$warns" ]; then pass "앱 코드 경고 없음"; else
        fail "앱 코드 경고 $(echo "$warns" | wc -l | tr -d ' ')개"; echo "$warns" | head -8 | sed 's/^/    /'; fi
fi

# ── 2 정적 ─────────────────────────────────────────────
if want 2; then
    title "2단계: 정적 점검(코드 규칙)"
    # 로그에 알림 제목, 본문, 보낸 사람을 그대로 넣는 곳(글자 수만 남기는 lenOnly, .count는 괜찮다)
    leak=$(grep -nE 'log\(.*\\\([^)]*(\.title|\.body|\.subtitle|displayTitle|displayBody|\.artist)\b' $SRC \
           | grep -vE 'lenOnly|\.count|isEmpty|Bool' )
    if [ -z "$leak" ]; then pass "로그에 알림 내용, 이름, 곡 정보를 그대로 넣는 곳 없음"; else
        fail "로그에 내용을 넣는 곳 있음"; echo "$leak" | head -8 | sed 's/^/    /'; fi
    # UI 문구(문자열 안)의 가운뎃점. 주석은 괜찮다.
    # (배너 글자에서 가운뎃점을 찾아내는 구분자 표처럼 "가운뎃점"이라고 이름 붙인 줄은 괜찮다)
    dot=$(grep -nE '"[^"]*·[^"]*"' $SRC | grep -vE '^\S+:[0-9]+:\s*//' | grep -v '"가운뎃점"')
    if [ -z "$dot" ]; then pass "UI 문구에 가운뎃점(·) 없음"; else
        fail "UI 문구에 가운뎃점 있음"; echo "$dot" | head -8 | sed 's/^/    /'; fi
    # 화면 배치를 고정 좌표로 판단하던 기준(외장 모니터 배치에 따라 틀린다)
    fixed=$(grep -nE 'hiddenY|minY *[<>] *-?[0-9]{3,}' Sources/App/*.swift Sources/Notch/*.swift Sources/Notifications/*.swift Sources/Support/*.swift)
    if [ -z "$fixed" ]; then pass "고정 좌표로 화면 밖을 판단하는 곳 없음"; else
        fail "고정 좌표 기준 있음"; echo "$fixed" | head -5 | sed 's/^/    /'; fi
    # 커밋하면 안 되는 파일이 추적되고 있지 않은지
    tracked=$(git ls-files | grep -E '(^build/|\.log$|\.DS_Store$|\.p12$|\.pem$)')
    if [ -z "$tracked" ]; then pass "build/, 로그, 인증서 파일이 저장소에 없음"; else
        fail "커밋하면 안 되는 파일이 추적됨"; echo "$tracked" | sed 's/^/    /'; fi
    # 최소 macOS: Info.plist의 LSMinimumSystemVersion과 컴파일 대상(-target …macosXX)이 같아야 한다
    plistMin=$(grep -o 'LSMinimumSystemVersion</key><string>[0-9.]*' build.sh | grep -o '[0-9.]*$')
    targets=$(grep -o 'apple-macos[0-9.]*' build.sh | sed 's/apple-macos//' | sort -u | tr '\n' ' ')
    if [ "$targets" = "$plistMin " ]; then pass "최소 macOS $plistMin(Info.plist와 컴파일 대상 같음)"; else
        fail "최소 macOS 불일치: Info.plist $plistMin, 컴파일 대상 $targets"; fi
    # 실행 옵션: 앱 코드는 args를 직접 보지 않고 LaunchOptions(Sources/App/Options.swift)에서만 읽는다(점검, 데모, 진단 코드는 Dev/)
    rawopt=$(grep -nE 'args\.contains\("--|optionValues\("--' $SRC | grep -vE '^Sources/(App/Options\.swift|Dev/)')
    if [ -z "$rawopt" ]; then pass "실행 옵션을 LaunchOptions에서만 읽음"; else
        fail "실행 옵션을 직접 읽는 곳 있음"; echo "$rawopt" | head -5 | sed 's/^/    /'; fi
    # 소스 자리: 앱 소스는 모두 Sources/ 아래에 두고 build.sh가 폴더를 통째로 빌드한다(빠지는 파일이 없게)
    stray=$(git ls-files '*.swift' | grep -vE '^(Sources|tools)/')
    if [ -z "$stray" ] && grep -q "find Sources -name '\*.swift'" build.sh; then pass "앱 소스가 모두 Sources/ 아래에 있고 통째로 빌드됨"; else
        fail "Sources/ 밖의 소스 또는 build.sh 목록 문제"; echo "$stray" | head -5 | sed 's/^/    /'; fi
    # 번역: 빌드가 남긴 번역 자리(build/strings)와 언어 표(Resources/Localization)를 견준다(1단계 빌드 뒤에)
    SCHK="build/check-strings"
    if [ ! -x "$SCHK" ] || [ tools/check-strings.swift -nt "$SCHK" ]; then swiftc -O tools/check-strings.swift -o "$SCHK" 2> "$OUT/check-strings-build.log"; fi
    if [ ! -d build/strings ]; then fail "번역 자리 목록 없음(build/strings): 1단계를 함께 돌리세요"
    elif [ ! -x "$SCHK" ]; then fail "번역 점검 도구 컴파일 실패"
    else
        sres=$("$SCHK" build/strings Sources Resources/Localization 2>&1); scode=$?
        echo "$sres" > "$OUT/strings.txt"
        echo "$sres" | head -24
        [ $scode -eq 0 ] || FAILED+=("번역 점검(build/selfcheck의 strings.txt 참고)")
    fi
fi

# ── 3 논리 ─────────────────────────────────────────────
if want 3; then
    title "3단계: 논리 점검(--selftest)"
    "$APP/Contents/MacOS/NotchNoti" --selftest -noti.stay 5 --no-move --no-voice --no-music --log "$OUT/selftest.log" -AppleLanguages "(ko)" > /dev/null 2>&1
    code=$?
    grep "\[점검\] 실패" "$OUT/selftest.log" | sed 's/^\[[^]]*\] \[점검\] 실패 /  ✗ /'
    summary=$(grep "논리 점검 끝" "$OUT/selftest.log" | sed 's/^.*\] \[점검\] //')
    if [ $code -eq 0 ] && [ -n "$summary" ]; then pass "$summary"; else
        fail "논리 점검 실패(${summary:-앱이 점검을 끝내지 못함, 종료 코드 $code})"; fi
fi

# ── 4 화면 ─────────────────────────────────────────────
# 장면 목록표: 장면마다 실행 옵션(flags), 검사(chk), 나와야 할 그림 수(pngs)와 검사 줄 수(lines), 걸리는 시간(cost, 초).
# 그림이나 검사가 하나라도 모자라거나 남으면 실패로 본다. 장면이나 그림을 더하고 빼면 여기 숫자도 고친다.
scene_info() {
    flags=(); chk=(); room=()
    case $1 in
        # 인라인만 보는 장면은 창 위쪽 80pt만 찍어 빠르게(--snap-top)
        demo) flags=(--snap-top 80); pngs=11 lines=31 cost=12
            chk=("inline=d1-music,d1b-track,d2-kakao,d3-discord,d4-volume,d4b-muted,d5-brightness,d5b-input-ko,d5c-input-en,d7-back-to-music" "dash=d6-dashboard") ;;
        # 살짝 펼침 알림: 두 줄, 한 줄, 볼륨이 끼어든 뒤, 알림 센터를 연 때, 끝나고 음악으로
        peek) flags=(--noti-peek --frames-peek --snap-top 140); pngs=7 lines=23 cost=6
            chk=("peek=a-long,a-x,b-short,d-again" "inline=c-volume,f-music" "dash=e-dash") ;;
        # 인라인 알림에 마우스를 올려 ×가 나온 모습
        notix) flags=(--frames-noti-x --snap-top 80); pngs=2 lines=6 cost=3
            chk=("inline=a-long,b-short") ;;
        # 타이머: 혼자, 통화와 함께, 음악과 함께, 알림 센터 카드, 끝남 카드, 취소 뒤. 스톱워치: 혼자, 음악과 함께, 알림 센터 카드
        timer) flags=(--frames-timer); pngs=11 lines=30 cost=11
            chk=("inline=a0-stopwatch,a-timer,b-voice,c-all,c-muted,c-music,f-music,g-stopwatch" "peek=e-done" "dash=d-dash,h-stopwatch-dash") ;;
        voice) flags=(--frames-voice --snap-top 80); pngs=12 lines=16 cost=9
            chk=("inline=v1-connected,v2-muted,v3-deafened,v4-music-voice,v5-music-voice-unmuted" "dash=v6-dashboard") ;;
        track) flags=(--frames-track --frames-track-art --frames-track-voice --snap-top 80); pngs=18 lines=9 cost=8
            chk=("inline=before,track7,after") ;;
        # 겹친 동작: 전환이 끝나기 전에 음악, 알림, 볼륨, 밝기, 통화, 한/A, 집중 모드가 잇달아(0.04초마다 70장)
        stress) flags=(--frames-stress --snap-top 80); pngs=70 lines=140 cost=5
            chk=("inline=s*" "edges=off") ;;
        dashnoti) flags=(--frames-dash-noti); pngs=3 lines=3 cost=6
            chk=("same=a-before,b-noti" "dash=a-before,b-noti") ;;
        # 겹친 동작: 대시보드가 열리는 중과 열린 동안 알림, 볼륨, 곡 바뀜, 통화, 닫히는 중에 또 알림
        stressdash) flags=(--frames-stress-dash); pngs=31 lines=81 cost=6
            chk=("dash=open*" "inline=after*") ;;
        # 입력 소스 칸이 켜 둔 목록에 맞게 바뀜(영/일, 세 칸, 네 칸, 이름 표시, 긴 이름, 한/A)
        inputs) flags=(--frames-input-layouts --snap-top 80); pngs=7 lines=21 cost=10
            chk=("inline=*") ;;
        # 웹 재생: 영상이 바뀌어도 곡 정보 없이, 미리보기에서 이름과 커버를 가림, 대시보드는 그대로
        web) flags=(--frames-web); pngs=5 lines=13 cost=7
            chk=("inline=a-web,b-next,c-masked,e-closed" "dash=d-dash") ;;
        # 통화 카드의 눈 버튼으로 노치 통화 표시를 숨기고, 마이크를 꺼 잠깐 보이고, 연결이 끊긴 뒤 다시 들어간 장면
        voicehide) flags=(--frames-voice-hide); pngs=7 lines=17 cost=10
            chk=("dash=b-dash,c-dash-hidden" "inline=a-closed,d-closed-hidden,e-peek,f-peek-end,g-closed-rejoin") ;;
    esac
}
# 설정: 노치, 아일랜드(메뉴 막대 24/30/37pt), 언어, 메뉴 막대 아이콘을 피하는 좁은 자리(side: 오른쪽만 좁음)
config_info() {
    extra=(); lang="(ko)"
    case $1 in island*) extra=(--fake-no-notch --fake-menubar "$(echo "${1#island}" | cut -d- -f1)") ;; esac
    case $1 in *-en) lang="(en)" ;; *-ja) lang="(ja)" ;; esac
    case $1 in
        island*-side) extra+=(--fake-bar-room 292,47) ;;
        notch-side) extra+=(--fake-bar-room 292,180) ;;   # 옆 칸(148pt)은 들어가고 오른쪽 타이머 알약(208pt)은 안 들어가는 자리
    esac
}
ALL="demo peek notix timer voice track stress dashnoti stressdash voicehide inputs web"
# 영어, 일본어: 글이 길어지는 장면(알림, 알림 센터, 통화 카드)만 같은 기준으로 본다
TABLE="notch: $ALL
island24: $ALL
island30: $ALL
island37: $ALL
notch-en: demo peek timer dashnoti voicehide
island30-en: demo peek timer dashnoti voicehide
notch-ja: demo peek timer dashnoti voicehide
island30-ja: demo peek timer dashnoti voicehide
island30-side: demo peek notix voice timer
notch-side: timer"

# 장면 하나를 찍고 검사해 결과를 result.txt 한 줄로 남긴다(이 스크립트가 스스로를 동시에 여러 번 부른다)
run_scene() {
    local cfg=$1 sc=$2 D="$OUT/frames/$1/$2" slot k n got
    mkdir -p "$D"
    scene_info "$sc"; config_info "$cfg"
    case $cfg in island*-side)   # 오른쪽이 좁은 자리: 인라인마다 자리 검사 한 줄씩 더
        chk+=("room=292,47"); case $sc in demo) lines=$((lines + 10)) ;; voice) lines=$((lines + 5)) ;; peek) lines=$((lines + 6)) ;; notix) lines=$((lines + 2)) ;; timer) lines=$((lines + 9)) ;; esac ;; esac
    # 창이 서로 겹치지 않게 빈자리 하나를 맡는다
    while :; do for k in 0 1 2 3; do mkdir "$OUT/slot$k" 2>/dev/null && { slot=$k; break 2; }; done; sleep 0.1; done
    # 알림 가리기는 사용자 설정 대신 늘 "표시"로 찍는다(비공개로 둔 앱은 본문이 짧아져 두 줄 장면을 보지 못했다, 2026-12-29)
    open -n -W "$APP" --args -noti.defaultRule '{}' -noti.appRules '{}' -kakao.photo YES -noti.stay 5 --demo --no-voice --no-move --demo-still --demo-slot "$slot" --snap "$D" --log "$D/demo.log" -AppleLanguages "$lang" \
        ${extra[@]+"${extra[@]}"} ${flags[@]+"${flags[@]}"}
    rmdir "$OUT/slot$slot"
    "$OUT/check-frames" "$D" "$D/demo.log" "${chk[@]}" > "$D/check.txt" 2>&1
    grep "\[장면\] 실패" "$D/demo.log" | sed 's/^.*\[장면\]/[화면]/' >> "$D/check.txt"
    n=$(ls "$D" | grep -c '\.png$'); got=$(grep -cE "^\[화면\]" "$D/check.txt")
    [ "$n" -eq "$pngs" ] || echo "[화면] 실패 그림 수: ${n}장(목록표 ${pngs}장)" >> "$D/check.txt"
    [ "$got" -eq "$lines" ] || echo "[화면] 실패 검사 수: ${got}개(목록표 ${lines}개)" >> "$D/check.txt"
    echo "$(grep -c "\] 통과" "$D/check.txt") $(grep -c "\] 실패" "$D/check.txt")" > "$D/result.txt"
}
# 고른 이름 목록($1, 쉼표로 나눔, 비었으면 모두)에 $2가 있는지
picked() { [ -z "$1" ] && return 0; case ",$1," in *",$2,"*) return 0 ;; esac; return 1; }
if [ -n "${SELFCHECK_SCENE:-}" ]; then run_scene $SELFCHECK_SCENE; exit 0; fi

if want 4; then
    title "4단계: 화면 점검(노치, 아일랜드 24/30/37pt, 겹친 동작 포함)"
    # 픽셀 점검 도구는 한 번만 컴파일한다(스크립트로 매번 해석하면 장면마다 몇 초씩 걸렸다)
    CHECKER="$OUT/check-frames"
    swiftc -O tools/check-frames.swift -o "$CHECKER" 2> "$OUT/checker-build.log" || { fail "픽셀 점검 도구 컴파일 실패"; }
    if [ -x "$CHECKER" ]; then
        jobs=$(echo "$TABLE" | while IFS=: read -r cfg scs; do
            picked "$ONLY_CONFIG" "$cfg" || continue
            for sc in $scs; do
                picked "$ONLY_SCENE" "$sc" || continue
                scene_info "$sc"; echo "$cost $cfg $sc"
            done
        done)
        if [ -z "$jobs" ]; then fail "고른 장면이 목록표에 없음"; fi
        # 오래 걸리는 장면부터, 동시에 4개까지. 더 많이 돌리면 부하가 커져 겹친 동작 장면의 순서가 밀린다(2026-12-10).
        echo "$jobs" | sort -rn | cut -d' ' -f2- | OUT="$OUT" xargs -P 4 -I{} env SELFCHECK_OUT="$OUT" SELFCHECK_SCENE="{}" "$ROOT/tools/selfcheck.sh"
        while read -r _ cfg sc; do
            [ -n "$sc" ] || continue
            r="$OUT/frames/$cfg/$sc/result.txt"
            if [ ! -f "$r" ]; then fail "$cfg/$sc: 결과 없음"; continue; fi
            read -r n_ok n_bad < "$r"
            if [ "$n_bad" -eq 0 ] && [ "$n_ok" -gt 0 ]; then pass "$cfg/$sc: $n_ok개 통과"; else
                fail "$cfg/$sc: 실패 $n_bad개"
                grep "실패" "$OUT/frames/$cfg/$sc/check.txt" | head -6 | sed 's/^\[화면\] 실패 /    /'
            fi
        done <<< "$jobs"
        pass "장면 $(echo "$jobs" | grep -c .)개를 모두 찍고 검사함"
    fi
fi

# ── 5 로그 ─────────────────────────────────────────────
if want 5; then
    title "5단계: 로그 점검"
    logs=$(find "$OUT" -name "*.log" ! -name build.log)
    if [ -z "$logs" ]; then
        fail "점검할 로그가 없음(3, 4단계를 함께 돌리세요)"
    else
        # 데모 알림의 보낸 사람과 본문이 로그에 그대로 남으면 실제 알림 내용도 남는다는 뜻이다
        leaked=""
        for s in "내일 회의 3시로 옮겨도 될까요" "오늘 배포는 6시에 진행합니다" "개발팀 프로젝트 공지방" "홍길동" "노치 알림 테스트 메시지"; do
            hit=$(grep -l "$s" $logs 2>/dev/null | head -1)
            [ -n "$hit" ] && leaked="$leaked [$s → ${hit#$OUT/}]"
        done
        if [ -z "$leaked" ]; then pass "로그에 알림 내용과 이름이 새지 않음($(echo "$logs" | wc -l | tr -d ' ')개 로그)"; else
            fail "로그에 알림 내용이 남음:$leaked"; fi
        errs=$(grep -hE "Fatal error|fatalError|EXC_|Thread [0-9]+ Crashed|precondition" $logs | head -5)
        if [ -z "$errs" ]; then pass "로그에 치명적 오류 없음"; else fail "로그에 치명적 오류"; echo "$errs" | sed 's/^/    /'; fi
    fi
fi

echo
if [ ${#FAILED[@]} -eq 0 ]; then
    echo "자체 점검 통과(단계 ${STAGES[*]}). 결과: ${OUT#$ROOT/}"
    exit 0
else
    echo "자체 점검 실패 ${#FAILED[@]}건(단계 ${STAGES[*]}). 결과: ${OUT#$ROOT/}"
    for f in "${FAILED[@]}"; do echo "  - $f"; done
    exit 1
fi
