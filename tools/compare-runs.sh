#!/bin/bash
# tools/compare-runs.sh: 자체 점검 결과 두 번을 견주어 동작이 그대로인지 본다(리팩토링 확인용).
#
# 사용: tools/compare-runs.sh <변경 전 결과> <변경 후 결과> [<변경 전 결과 2> …]
#   예: tools/compare-runs.sh build/selfcheck/20261208-2200 build/selfcheck/20261208-2230 build/selfcheck/20261208-2210
# 리팩토링 순서:
#   1. 변경 전에 tools/selfcheck.sh를 두 번 돌린다(두 번째는 찍을 때마다 달라지는 장면을 알아내는 기준).
#   2. 고친 뒤 tools/selfcheck.sh를 돌린다.
#   3. 이 도구로 견준다. 화면이 픽셀까지 같고 논리 점검 통과 개수가 같아야 한다.
# 자세한 규칙은 tools/compare-runs.swift 머리말.

set -u
cd "$(dirname "$0")/.."
BIN="build/compare-runs"
if [ ! -x "$BIN" ] || [ tools/compare-runs.swift -nt "$BIN" ]; then
    mkdir -p build
    swiftc -O tools/compare-runs.swift -o "$BIN" || exit 2
fi
exec "$BIN" "$@"
