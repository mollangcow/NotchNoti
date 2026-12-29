#!/bin/bash
# tools/compare-runs.sh: 자체 점검 결과 두 번을 견주어 동작이 그대로인지 본다(리팩토링 확인용).
#
# 사용: tools/compare-runs.sh <변경 전 결과> <변경 후 결과> [<변경 전 결과 2> …]
#   예: tools/compare-runs.sh build/selfcheck/20261208-2200 build/selfcheck/20261208-2230 build/selfcheck/20261208-2210
# 리팩토링 순서:
#   1. 변경 전에 tools/selfcheck.sh를 두 번 돌린다(찍을 때마다 조금씩 달라, 가까운 쪽과 견준다).
#   2. 고친 뒤 tools/selfcheck.sh를 돌린다.
#   3. 이 도구로 견준다. 정지 장면이 같고(차이의 기준은 swift 파일 머리말) 논리 점검 통과 개수가 같아야 한다.
# 자세한 규칙은 tools/compare-runs.swift 머리말.

set -u
cd "$(dirname "$0")/.."
BIN="build/compare-runs"
if [ ! -x "$BIN" ] || [ tools/compare-runs.swift -nt "$BIN" ]; then
    mkdir -p build
    swiftc -O tools/compare-runs.swift -o "$BIN" || exit 2
fi
exec "$BIN" "$@"
