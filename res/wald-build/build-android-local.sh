#!/bin/zsh
# Waldlust(wald-remote-client) Android APK 로컬 빌드 — macOS(arm64) 호스트.
# 2026-09-29 에 재현한 절차를 한 파일로 모은 것이다(명세 docs/HANDOVER_SPEC.md F-46).
# CI 원본: .github/workflows/wald-android.yml, .github/workflows/bridge.yml
#
# 사용:  zsh ~/wald-build/build-android-local.sh [커밋·브랜치] [bidirectional|incoming|outgoing] [dummy|mock|prodtest|release]   (기본 waldlust, bidirectional, dummy)
# 결과:  ~/wald-build/waldlust-<버전>-android-localtest[-incoming|-mobile].apk(prodtest 는 -android-prodtest), 로그는 ~/wald-build/logs/
#        + ~/wald-build/dist/<버전>-<sha9>-<대상>/waldlust-remote[-incoming|-mobile]-<버전>-android[-<대상>].apk 와 manifest-android-<변형>.txt
#        (설치 파일 이름 규칙 — 결정 D36: release 는 '-<대상>' 을 붙이지 않는다. 예 waldlust-remote-incoming-1.5.0-android.apk)
#        브랜드 전용 빌드(DSK-01, 결정 D53·D54): 수신 전용(incoming)만 — 어느 자리에든 --brand <별칭>. 양방향·발신 전용(outgoing)에
#        주면 빌드 전에 멈춘다(D54 — 브랜드 빌드는 수신 전용만, 나머지는 일반 빌드 하나 + 계정 로그인으로 범위를 정한다).
#        ~/wald-build/brand-<별칭>.env(저장소 밖, 600)에서
#        WALDLUST_BRAND=<코드> 를 읽고, 그 파일의 브랜드 비밀번호·솔트를 쓴다(없으면 멈춘다 — 공통 비밀번호 파일로
#        떨어지지 않는다. 공통 비밀번호와 같은 값이어도 멈춘다. set-incoming-password.sh --brand <별칭> 이 만든다).
#        메인 APK 이름에 -<코드> 가 붙고(waldlust-remote-incoming-<코드>-<버전>-android…), manifest-android-<변형>-<코드>.txt 에
#        brand: 줄이 들어간다. 도우미·입력 플러그인은 브랜드와 무관해 이름이 그대로다. 빌드 뒤 ABI 마다 표식
#        wald-brand-build:<코드>(일반 빌드는 …:none)를 확인한다. --brand 가 없으면 WALDLUST_BRAND 를 지운다.
#        같은 파일의 WALDLUST_BRAND_NAME=<화면에 보일 브랜드 이름>(선택)은 수신 전용 앱바와 정보 창의 '브랜드' 줄에 보인다.
#        수신 전용이면 도우미 앱(wald-helper — 부록 A-44, 결정 D39·D40)도 같은 버전·같은 서명으로 먼저 만들어 메인 APK 의
#        assets/wald-helper.apk 로 넣고(앱이 설치한다 — D40), 따로도 남긴다:
#        dist 의 waldlust-remote-helper-<버전>-android[-<대상>].apk 와 manifest-android-helper.txt. wald-helper 가 없는 옛 ref 는 건너뛴다.
#        수신 전용은 보드 플랫폼 키(WALD_PLATFORM_KEY, 기본 keys/platform-rk3568)가 있으면 입력 플러그인(wald-inject — 부록 A-69, 결정 D47)도
#        메인 APK 보다 먼저 만들어 assets/wald-inject.apk·wald-inject.cert 로 넣고(앱이 그 플랫폼 키 기기에만 설치를 권한다 — D48), 따로도
#        남긴다: dist 의 waldlust-remote-inject-<버전>-android[-<대상>].apk 와 manifest-android-inject.txt.
#        outgoing = 모바일(발신 전용 — 직원 개인 폰, DSK-12·결정 D43): WALDLUST_VARIANT=outgoing 을 Rust(conn-type outgoing 프리셋)와
#        Gradle(targetSdk 34·BuildConfig.WALD_OUTGOING·src/waldOutgoing 매니페스트 — 피제어 권한·구성요소 없음)이 함께 읽는다.
#        heartbeat 는 그대로 보낸다(폰 ID 확인용). 설치 파일 이름은 '-mobile'(D43 (5)), manifest 는 manifest-android-outgoing.txt.
#        verify 가 targetSdk 34 와 피제어 권한·구성요소가 빠졌는지 본다(build-android-local.ps1 과 같은 목록).
#
# 원칙
# - 비관리 빌드: WALDLUST_PRESET_PASSWORD 를 넣지 않는다(무인 기본값·기기별 비밀번호 없음).
#   업그레이드 시험처럼 관리 빌드가 필요할 때만 WALD_TEST_MANAGED=1 로 표식(값은 표식일 뿐 비밀번호 아님)을 넣는다.
# - 운영 어드민에 보고하지 않는다: WALDLUST_HEARTBEAT_URL 을 컴파일 때 넣는다.
#   dummy: http://127.0.0.1:9/api/heartbeat. heartbeat 내용을 볼 때만 WALD_TEST_HEARTBEAT_URL 로 바꾼다.
#          WALDLUST_API_SERVER 는 호출자가 준 값을 그대로 쓴다.
#   mock:  http://127.0.0.1:8787/api/heartbeat + WALDLUST_API_SERVER=http://127.0.0.1:8787/rd(rd-mock, build-windows-local.ps1 -Target 과 같다).
#          기기에서는 `adb reverse tcp:8787 tcp:8787` 로 이 Mac 의 목업에 닿는다.
#   prodtest: 운영 서버로 보내는 시험 빌드(계획 ADMIN_LOCAL_PLAN C4, 결정 D16 — 2026-10-14 사용자). heartbeat = https://remote.waldpay.co.kr/api/heartbeat,
#          WALDLUST_API_SERVER = https://remote.waldpay.co.kr/rd. 비관리·ad-hoc 서명 그대로이고 현장 배포용이 아니다(저장소 이전 전 — REPO_TRANSITION).
#          시험 기기는 운영 목록에 '미지정'으로 올라간다. 결과 이름이 localtest 가 아니라 prodtest 라 dummy·mock 시험본을 덮지 않는다.
#          기기는 인터넷으로 운영에 닿는다(adb reverse 필요 없음). 수신 전용 비밀번호는 여전히 테스트 값이 기본이다.
#   release: 정식 배포본(계획 ADMIN_LOCAL_PLAN 4-1, 결정 D33~D35 — 2026-10-14 사용자). 주소는 prodtest 와 같다.
#          ref 는 WALDLUST-COM(origin)에 푸시된 wald-v<버전>-r<N> 태그만 받는다(태그 버전 = 소스 버전이어야 한다 — D36).
#          수신 전용은 운영 공통 비밀번호(incoming-prod.env)만 받는다.
#          서명 = 릴리즈 키(~/wald-build/keys/android-release.properties — make-android-release-key.sh 가 만든다, debug 치환 안 함),
#          서명 지문은 ~/wald-build/keys/android-release.sha256 과 같아야 한다. versionCode 는 태그에서 계산한다(D36):
#          M×1,000,000 + m×10,000 + p×100 + r — wald-v1.5.0-r1 = 1050001(옛 규칙 2100+r 의 r3 = 2103 보다 크다).
#          WALD_VERSION_CODE 를 주면 계산값과 같아야 한다. 패키지 = co.kr.waldlust.remote(D35).
#          같은 버전 재게시(배포 공지 전 사내 시험 단계만 — 2026-10-20 사용자, 부록 A-44): WALD_REUSE_VCODE_OF=<같은 버전의 앞 태그>
#          (예 wald-v1.5.3-r1)를 주면 그 태그의 versionCode 를 그대로 쓴다. 이미 깐 기기는 같은 versionCode 라 덮어 설치된다.
#          dist 에 NOTICE·LICENCE·THIRD_PARTY_NOTICES-android.txt.
#          cargo-about 0.6.4(cargo install cargo-about --version 0.6.4 --locked)가 있어야 한다.
# - 수신 전용(DSK-01): ~/wald-build/incoming-test.env(git 밖, 권한 600)의 테스트 비밀번호·솔트
#   (WALDLUST_INCOMING_PASSWORD·WALDLUST_INCOMING_SALT — 운영 값 아님)를 preset_hash.py 로 해시해 넣는다. 값은 출력하지 않는다.
#   지문(저장 해시의 SHA-256 앞 5자)만 찍는다 — Windows set-incoming-env.ps1·build-windows-local.ps1 과 같은 값이어야 한다.
#   운영 공통 비밀번호로 빌드할 때만 WALD_INCOMING_ENV=~/wald-build/incoming-prod.env(set-incoming-password.sh 가 만든다)를 준다.
# - 공용 작업 폴더는 건드리지 않는다(다른 세션이 macOS 빌드를 할 수 있다). 모든 작업은 별도 git worktree 에서 하고,
#   vcpkg 루트(~/vcpkg-android)와 cargo target(~/wald-build/target-android)도 분리한다.
#   vcpkg 매니페스트 모드는 설치 루트를 트리플렛 하나가 차지해서, 같은 루트에 다른 트리플렛을 설치하면 기존 설치분이 purge 된다.
#
# 전제(한 번 설치해 둔 것):
#   rustup + 1.75(타깃 aarch64-linux-android, armv7-linux-androideabi),
#   cargo-ndk 3.1.2 / cargo-expand 1.0.95 / flutter_rust_bridge_codegen 1.80.1(--features uuid),
#   ~/flutter-sdks/3.22.3, ~/flutter-sdks/3.24.5(.github/patches/flutter_3.24.4_dropdown_menu_enableFilter.diff 적용),
#   ~/vcpkg-android(120deac3062162151622ca4860575a33844ba10b, bootstrap 완료), Android SDK + NDK r28c(28.2.13676358),
#   JDK 17(brew openjdk@17), Xcode Command Line Tools, brew: nasm pkgconf autoconf automake libtool
#   xcode-select 가 Xcode.app 이어도 된다: 브리지(ffigen, CLT libclang)가 CLT SDK 를 쓰도록 DEVELOPER_DIR 기본값을 CLT 로 둔다.
set -u
# --brand <별칭> 을 먼저 떼어 낸다. 나머지는 자리 인자 그대로다.
BRAND=""; ARGS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --brand) [ $# -ge 2 ] || { echo "FAIL: --brand 뒤에 별칭이 없다"; exit 1; }; BRAND="$2"; shift 2 ;;
    --brand=*) BRAND="${1#--brand=}"; shift ;;
    *) ARGS+=("$1"); shift ;;
  esac
done
set -- "${ARGS[@]}"
R=/Users/kimsungchun/Documents/GitHub/wald-remote-client
OUT="$HOME/wald-build"
W="$OUT/wt-android"
LOG="$OUT/logs"; mkdir -p "$LOG"
BASE="${1:-waldlust}"
VARIANT="${2:-bidirectional}"
case "$VARIANT" in
  bidirectional) SUFFIX="" ;;
  incoming) SUFFIX="-incoming" ;;
  outgoing) SUFFIX="-mobile" ;;   # 모바일(D43 (5) — 설치 파일 이름), 변형 이름은 outgoing 그대로
  *) echo "FAIL: 변형은 bidirectional·incoming·outgoing"; exit 1 ;;
esac
# 결정 D54: 브랜드 전용 빌드는 수신 전용만 둔다 — 다른 변형에 --brand 가 오면 아무것도 하기 전에 멈춘다.
if [ -n "$BRAND" ] && [ "$VARIANT" != incoming ]; then
  echo "FAIL: D54: 양방향·발신 전용은 브랜드 빌드를 만들지 않는다(브랜드 빌드는 수신 전용만 — 일반 빌드 하나 + 계정 로그인으로 범위를 정한다). --brand 를 빼고 다시 돌린다 (변형 $VARIANT)"; exit 1
fi
TARGET="${3:-dummy}"
case "$TARGET" in dummy|mock|prodtest|release) ;; *) echo "FAIL: 대상은 dummy·mock·prodtest·release"; exit 1 ;; esac
KIND=localtest; [ "$TARGET" = prodtest ] && KIND=prodtest; [ "$TARGET" = release ] && KIND=release
PROD=""; { [ "$TARGET" = prodtest ] || [ "$TARGET" = release ]; } && PROD=1   # 운영 주소로 빌드한다
TSUF="-$TARGET"; [ "$TARGET" = release ] && TSUF=""   # dist 설치 파일 이름 끝(D36 — 정식본은 대상 이름 없음)
KEYS="$OUT/keys"

export PATH="$HOME/.cargo/bin:$PATH"
# Xcode 27 SDK 를 CLT libclang 이 못 읽어 브리지가 깨진다(uint8_t → Pointer<Int>). CLT SDK 를 쓰게 한다.
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Library/Developer/CommandLineTools}"
export RUSTUP_TOOLCHAIN=1.75               # CI(wald-android.yml)와 같은 Rust
export VCPKG_ROOT="$HOME/vcpkg-android"
export CARGO_TARGET_DIR="$OUT/target-android"
export ANDROID_NDK_HOME="$HOME/Library/Android/sdk/ndk/28.2.13676358"
export ANDROID_NDK_ROOT="$ANDROID_NDK_HOME" ANDROID_NDK="$ANDROID_NDK_HOME"
export WALDLUST_HEARTBEAT_URL="${WALD_TEST_HEARTBEAT_URL:-http://127.0.0.1:9/api/heartbeat}"
if [ "$TARGET" = mock ]; then
  export WALDLUST_HEARTBEAT_URL="http://127.0.0.1:8787/api/heartbeat"
  export WALDLUST_API_SERVER="http://127.0.0.1:8787/rd"
fi
if [ -n "$PROD" ]; then
  export WALDLUST_HEARTBEAT_URL="https://remote.waldpay.co.kr/api/heartbeat"
  export WALDLUST_API_SERVER="https://remote.waldpay.co.kr/rd"
fi
unset WALDLUST_PRESET_PASSWORD WALDLUST_VARIANT WALDLUST_INCOMING_PW_STORAGE WALDLUST_INCOMING_PW_SALT WALDLUST_BRAND WALDLUST_BRAND_NAME
[ "${WALD_TEST_MANAGED:-}" = 1 ] && export WALDLUST_PRESET_PASSWORD=local-test-marker
[ "$VARIANT" = outgoing ] && export WALDLUST_VARIANT=outgoing   # build.rs·wald_variant.rs·app/build.gradle 이 읽는다
# macOS: bindgen(kcp-sys, scrap 등)이 Android 헤더를 찾도록 NDK sysroot 를 준다. Linux CI 는 호스트 /usr/include 로 넘어간다.
export LIBCLANG_PATH=/Library/Developer/CommandLineTools/usr/lib
NDKSYS="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/darwin-x86_64/sysroot"
export BINDGEN_EXTRA_CLANG_ARGS_aarch64_linux_android="--sysroot=$NDKSYS"
export BINDGEN_EXTRA_CLANG_ARGS_armv7_linux_androideabi="--sysroot=$NDKSYS"

step() { echo "== $1 $(date +%T)"; }
die() { echo "FAIL: $1 (로그: $LOG)"; exit 1; }

# 브랜드 전용 빌드(DSK-01, 결정 D53). 머리 주석 참고. 코드는 비밀이 아니고, 비밀번호는 읽어서 견주기만 한다(찍지 않는다).
CODE=""
if [ -n "$BRAND" ]; then
  print -r -- "$BRAND" | LC_ALL=C grep -Eqx '[A-Za-z0-9][A-Za-z0-9_-]*' || die "--brand 별칭은 영문·숫자·-·_ 만 쓴다"
  BRAND_ENV="${WALD_BRAND_ENV:-$OUT/brand-$BRAND.env}"
  [ -f "$BRAND_ENV" ] || die "$BRAND_ENV 이 없다(WALDLUST_BRAND=<코드>, 브랜드 비밀번호·솔트)"
  CODE=$(sed -n 's/^[[:space:]]*WALDLUST_BRAND=//p' "$BRAND_ENV" | tail -1 | tr -d '[:space:]')
  print -r -- "$CODE" | LC_ALL=C grep -Eqx '[a-z0-9]{8,12}' || die "$BRAND_ENV: WALDLUST_BRAND 는 소문자·숫자 8~12자여야 한다"
  if [ "$VARIANT" = incoming ]; then
    bpw=$(sed -n 's/^WALDLUST_INCOMING_PASSWORD=//p' "$BRAND_ENV" | tail -1)
    bsalt=$(sed -n 's/^WALDLUST_INCOMING_SALT=//p' "$BRAND_ENV" | tail -1)
    [ -n "$bpw" ] && [ -n "$bsalt" ] || die "$BRAND_ENV: 브랜드 수신 전용 빌드에는 WALDLUST_INCOMING_PASSWORD·WALDLUST_INCOMING_SALT 가 있어야 한다(set-incoming-password.sh --brand $BRAND)"
    for shared in incoming-prod.env incoming-test.env; do
      [ -f "$OUT/$shared" ] || continue
      [ "$(sed -n 's/^WALDLUST_INCOMING_PASSWORD=//p' "$OUT/$shared" | tail -1)" != "$bpw" ] || die "$BRAND_ENV: 브랜드 비밀번호가 공통 비밀번호($shared)와 같다 — 다른 비밀번호를 쓴다"
    done
    unset bpw bsalt
    WALD_INCOMING_ENV="$BRAND_ENV"   # 아래 '수신 전용' 단계가 이 파일을 읽는다(공통 비밀번호 파일로 떨어지지 않는다)
  fi
  export WALDLUST_BRAND="$CODE"
  # 화면에 보이는 브랜드 이름(선택 — WALDLUST_BRAND_NAME, 30자 이하). 형식은 build.rs 가 검사한다.
  BRAND_NAME=$(sed -n 's/^[[:space:]]*WALDLUST_BRAND_NAME=//p' "$BRAND_ENV" | tail -1 | tr -d '\r')
  [ -z "$BRAND_NAME" ] || export WALDLUST_BRAND_NAME="$BRAND_NAME"
  echo "brand $CODE, 화면 이름 ${BRAND_NAME:-(없음)}"
fi
BTAG=""; [ -n "$CODE" ] && BTAG="-$CODE"

# release: origin(WALDLUST-COM)에 있는 wald-v* 태그·릴리즈 키·versionCode·운영 비밀번호를 빌드 전에 확인한다.
if [ "$TARGET" = release ]; then
  [[ "$BASE" =~ '^wald-v[0-9]+\.[0-9]+\.[0-9]+-r[0-9]+$' ]] || die "release 는 wald-v<버전>-r<N> 태그만 받는다(받은 값: $BASE)"
  rc=$(git -C "$R" ls-remote origin "refs/tags/$BASE^{}" | awk '{print $1}')
  [ -n "$rc" ] || rc=$(git -C "$R" ls-remote origin "refs/tags/$BASE" | awk '{print $1}')
  lc=$(git -C "$R" rev-parse -q --verify "$BASE^{commit}")
  [ -n "$rc" ] && [ "$rc" = "$lc" ] || die "태그 $BASE 가 origin 에 없거나 로컬과 다르다(origin ${rc:-없음}, 로컬 ${lc:-없음})"
  [ -f "$KEYS/android-release.properties" ] && [ -s "$KEYS/android-release.sha256" ] || die "릴리즈 키가 없다($KEYS — make-android-release-key.sh)"
  TAG_VER=${${BASE#wald-v}%-r*}; TAG_PARTS=(${(s:.:)TAG_VER}); TAG_R=${BASE##*-r}
  VCODE=$(( TAG_PARTS[1]*1000000 + TAG_PARTS[2]*10000 + TAG_PARTS[3]*100 + TAG_R ))   # D36
  if [ -n "${WALD_REUSE_VCODE_OF:-}" ]; then
    REUSE_R=${WALD_REUSE_VCODE_OF##*-r}
    [[ "$WALD_REUSE_VCODE_OF" =~ "^wald-v${TAG_VER//./\\.}-r[0-9]+\$" ]] && (( REUSE_R < TAG_R )) \
      || die "WALD_REUSE_VCODE_OF 는 같은 버전의 앞 태그여야 한다(받은 값: $WALD_REUSE_VCODE_OF, 이번 $BASE)"
    git -C "$R" ls-remote --exit-code origin "refs/tags/$WALD_REUSE_VCODE_OF" >/dev/null || die "태그 $WALD_REUSE_VCODE_OF 가 origin 에 없다"
    VCODE=$(( VCODE - TAG_R + REUSE_R ))
    echo "versionCode 재사용: $WALD_REUSE_VCODE_OF 와 같은 값(같은 버전 재게시)"
  fi
  [ -z "${WALD_VERSION_CODE:-}" ] || [ "$WALD_VERSION_CODE" = "$VCODE" ] || die "WALD_VERSION_CODE($WALD_VERSION_CODE)가 태그에서 계산한 값($VCODE)과 다르다 — 빼고 돌린다"
  [ "$VCODE" -ge 2100 ] || die "versionCode $VCODE 는 2100 이상이어야 한다(옛 현장 설치본 2066)"
  echo "versionCode $VCODE ($BASE)"
  [ "$VARIANT" != incoming ] || [ -n "$CODE" ] || [ "${${WALD_INCOMING_ENV:-}:t}" = incoming-prod.env ] || die "release 수신 전용은 WALD_INCOMING_ENV=$OUT/incoming-prod.env 만 받는다"
  [ -x "$HOME/.cargo/bin/cargo-about" ] || die "cargo-about 이 없다(cargo install cargo-about --version 0.6.4 --locked)"
fi

# 0) worktree 를 새로 만든다(공용 작업 폴더와 분리).
step "worktree $BASE"
[ -d "$W" ] && git -C "$R" worktree remove --force "$W"
git -C "$R" worktree add --detach "$W" "$BASE" >/dev/null || die worktree
# 서브모듈 hbb_common 은 Rust 빌드와 Gradle(app/build.gradle 의 `cargo metadata`, protos)이 쓴다. 공용 폴더의 체크아웃을 복사한다.
want=$(git -C "$R" ls-tree "$BASE" libs/hbb_common | awk '{print $3}')
have=$(git -C "$R/libs/hbb_common" rev-parse HEAD)
[ "$want" = "$have" ] || die "hbb_common 커밋 불일치(기준 $want, 공용 폴더 $have) — 공용 폴더에서 submodule update 필요"
rsync -a --exclude .git "$R/libs/hbb_common/" "$W/libs/hbb_common/" || die "submodule 복사"
cd "$W" || die cd
if [ "$TARGET" = release ]; then
  SRC_VER=$(grep -E '^version:' flutter/pubspec.yaml | awk '{print $2}' | cut -d+ -f1)
  CARGO_VER=$(grep -m1 -E '^version *=' Cargo.toml | cut -d'"' -f2)
  [ "$TAG_VER" = "$SRC_VER" ] && [ "$TAG_VER" = "$CARGO_VER" ] || die "태그 버전($TAG_VER)과 소스 버전(pubspec $SRC_VER, Cargo.toml $CARGO_VER)이 다르다"
fi
[ -z "$CODE" ] || [ -f src/wald_brand.rs ] || die "$BASE 에는 브랜드 빌드 지원이 없다(src/wald_brand.rs)"
[ "$VARIANT" != outgoing ] || [ -f res/wald-variant/outgoing.json ] || die "$BASE 에 발신 전용 변형(res/wald-variant/outgoing.json)이 없다"

# 수신 전용: 테스트 비밀번호를 해시로 바꿔 넣는다(평문은 하위 셸에만 있고 빌드 환경에는 들어가지 않는다).
if [ "$VARIANT" = incoming ]; then
  step "variant incoming"
  ENVF="${WALD_INCOMING_ENV:-$OUT/incoming-test.env}"   # 운영 값: WALD_INCOMING_ENV=$OUT/incoming-prod.env
  [ -f "$ENVF" ] || die "$ENVF 가 없다(WALDLUST_INCOMING_PASSWORD·WALDLUST_INCOMING_SALT)"
  [ -f res/wald-variant/preset_hash.py ] || die "$BASE 에 수신 전용 변형(res/wald-variant)이 없다"
  # 셸 해석 없이 한 줄씩 읽는다(비밀번호에 $ " 공백 등이 있어도 안전). 평문은 이 하위 셸에만 있다.
  hash_out=$( while IFS= read -r line || [ -n "$line" ]; do
                case "$line" in WALDLUST_INCOMING_PASSWORD=*|WALDLUST_INCOMING_SALT=*) export "${line%%=*}=${line#*=}" ;; esac
              done < "$ENVF"
              python3 res/wald-variant/preset_hash.py ) || die "비밀번호 해시(preset_hash.py)"
  export WALDLUST_VARIANT=incoming
  # 수신 전용 아이콘(오른쪽 위 ↓ 배지, DSK-10). 이 기능이 없는 옛 ref 는 건너뛴다(build.rs 도 확인하지 않는다).
  if [ -f res/wald-variant/apply_icons.py ]; then
    python3 res/wald-variant/apply_icons.py || die "수신 전용 아이콘(apply_icons.py)"
  fi
  export WALDLUST_INCOMING_PW_STORAGE="${${(f)hash_out}[1]#*=}"
  export WALDLUST_INCOMING_PW_SALT="${${(f)hash_out}[2]#*=}"
  unset hash_out
  # 지문 = 저장 해시 문자열의 SHA-256 앞 5자(Windows 와 대조용). 비밀번호·해시 값은 찍지 않는다.
  FP=$(printf %s "$WALDLUST_INCOMING_PW_STORAGE" | shasum -a 256 | cut -c1-5)
  echo "incoming password fingerprint $FP ($ENVF)"
fi

# 1) 브리지 생성(bridge.yml 재현: Flutter 3.22.3 + extended_text 13 임시 다운그레이드).
#    macOS: ffigen 에 CLT libclang 경로와 SDK sysroot 를 넘겨야 한다(값이 '-' 로 시작하므로 '=' 형식).
step bridge
SDK=$(xcrun --show-sdk-path)
sed -i '' -e 's/extended_text: 14.0.0/extended_text: 13.0.0/g' flutter/pubspec.yaml
( export PATH="$HOME/flutter-sdks/3.22.3/bin:$PATH"
  (cd flutter && flutter pub get) &&
  flutter_rust_bridge_codegen --rust-input ./src/flutter_ffi.rs --dart-output ./flutter/lib/generated_bridge.dart \
    --c-output ./flutter/macos/Runner/bridge_generated.h \
    --llvm-path /Library/Developer/CommandLineTools/usr "--llvm-compiler-opts=-isysroot $SDK"
) > "$LOG/bridge.log" 2>&1 || die bridge
cp flutter/macos/Runner/bridge_generated.h flutter/ios/Runner/bridge_generated.h
git checkout -- flutter/pubspec.yaml flutter/pubspec.lock

# 2) 네이티브 라이브러리: CI 처럼 ABI 마다 의존성 → Rust 순서로 번갈아 한다(9dc8c7c). 다음 트리플렛 설치가 앞 설치분을 지우기 때문이다.
step deps-arm64; ./flutter/build_android_deps.sh arm64-v8a  > "$LOG/deps-arm64.log" 2>&1 || die deps-arm64
# hwcodec·scrap·magnum-opus(opus — 2026-11-17 API 21 전환 때 9월 rlib 이 남아 stderr(API 23) 참조 발견)는 vcpkg 정적 라이브러리(FFmpeg 등)를 자기 rlib 에 묶는데 그 파일 변경은 감시하지 않는다. 공용 target 에 남은 옛 rlib 이
# 패치 전 FFmpeg 를 그대로 링크한다(2026-10-21 발견 — res/vcpkg/ffmpeg 패치가 APK 에 안 들어감). 매번 세 크레이트를 다시 빌드한다.
cargo clean -q -p hwcodec -p scrap -p magnum-opus --release --target aarch64-linux-android || die "cargo clean arm64"
step rust-arm64; ./flutter/ndk_arm64.sh                      > "$LOG/rust-arm64.log" 2>&1 || die rust-arm64
# build_android_deps.sh 는 installed/arm-neon-android 를 arm-android 로 mv 한다. arm-android 가 이미 있으면 그 안에 중첩되고
# armv7 Rust 는 옛 arm-android/{include,lib} 를 링크한다(2026-10-21 발견 — 09-29 설치분이 그대로 쓰였다). 그래서 통째로 지우고
# mv 가 이름을 바꾸게 한다(vcpkg 가 관리하는 트리플렛 폴더가 아니라 지워도 된다).
rm -rf "$VCPKG_ROOT/installed/arm-android"
step deps-armv7; ./flutter/build_android_deps.sh armeabi-v7a > "$LOG/deps-armv7.log" 2>&1 || die deps-armv7
[ -f "$VCPKG_ROOT/installed/arm-android/lib/libavcodec.a" ] && [ ! -d "$VCPKG_ROOT/installed/arm-android/arm-neon-android" ] \
  || die "deps-armv7 설치 위치(installed/arm-android)"
cargo clean -q -p hwcodec -p scrap -p magnum-opus --release --target armv7-linux-androideabi || die "cargo clean armv7"
step rust-armv7; ./flutter/ndk_arm.sh                        > "$LOG/rust-armv7.log" 2>&1 || die rust-armv7

# 2b) 수신 전용: 도우미 앱(wald-helper — 부록 A-44 1단계, 결정 D39·D40). 메인 앱과 같은 버전(정식은 태그의 versionCode)·같은 서명
#     (release = 릴리즈 키, 그 밖 = debug 키)으로 메인 APK 보다 먼저 만들어 메인 APK 의 assets/wald-helper.apk 로 넣는다(앱이 도우미를
#     설치한다 — D40). Flutter·Rust 없이 Gradle 만 쓴다. wald-helper 가 없는 옛 ref 는 건너뛴다.
export JAVA_HOME="$(/usr/libexec/java_home -v 17)"
VER=$(grep -E '^version:' flutter/pubspec.yaml | awk '{print $2}' | cut -d+ -f1)
HAPK=""
if [ "$VARIANT" = incoming ] && [ -d wald-helper ]; then
  step helper
  HVCODE="${VCODE:-$(grep -E '^version:' flutter/pubspec.yaml | awk '{print $2}' | cut -d+ -f2)}"
  # 도우미 버전은 wald-helper/version.properties(원격 앱 버전과 따로 — D47 후속). 없는 옛 ref 는 메인 앱 버전.
  [ -f wald-helper/version.properties ] && HVCODE=$(grep -E '^versionCode=' wald-helper/version.properties | cut -d= -f2 | tr -d ' \r')
  echo "sdk.dir=$HOME/Library/Android/sdk" > wald-helper/local.properties
  [ "$TARGET" != release ] || cp "$KEYS/android-release.properties" wald-helper/key.properties || die "도우미 키 설정 복사"
  ( cd wald-helper && ./gradlew --no-daemon -q :app:assembleRelease -PwaldVersionCode="$HVCODE" -PwaldVersionName="$VER"
  ) > "$LOG/helper.log" 2>&1; hrc=$?
  rm -f wald-helper/key.properties   # release 에서 복사한 키 설정
  [ $hrc -eq 0 ] || die helper
  HAPK="$OUT/waldlust-$VER-android-$KIND-helper.apk"
  cp wald-helper/app/build/outputs/apk/release/app-release.apk "$HAPK" || die "도우미 APK 복사"
  mkdir -p flutter/android/app/src/main/assets
  cp "$HAPK" flutter/android/app/src/main/assets/wald-helper.apk || die "도우미를 메인 앱 assets 에 넣기"   # git 제외 파일(flutter/android/.gitignore)
fi

# 2c) 수신 전용: 입력 플러그인(wald-inject — 부록 A-69, 결정 D47). 터치 패널 없는 보드에서는 Android 11+ 가 접근성 제스처를 취소하므로
#     INJECT_EVENTS(signature)로 터치를 직접 넣는다 → 보드 플랫폼 키로 서명한다. 키 폴더는 WALD_PLATFORM_KEY(기본 keys/platform-rk3568,
#     platform.pk8 + platform.x509.pem — 저장소·CI·로그에 넣지 않는다). 플러그인은 메인 앱 서명만 받도록 빌드 때 고정한다
#     (-PwaldCallerCerts) — 메인 앱과 같은 키인 도우미 서명을 쓰고 4) 에서 메인 APK 서명과 대조한다. 메인 APK 보다 먼저 만들어
#     assets/wald-inject.apk 와 assets/wald-inject.cert(플랫폼 인증서 SHA-256)로 넣는다 — 앱은 이 값이 기기 플랫폼 키와 같을 때만
#     설치를 권한다(D48). 키 폴더가 없으면 건너뛴다(넣지 않음). build-android-local.ps1 과 같은 단계.
IAPK=""; IPIN=""
PLATFORM_KEY="${WALD_PLATFORM_KEY:-$KEYS/platform-rk3568}"
rm -f flutter/android/app/src/main/assets/wald-inject.apk flutter/android/app/src/main/assets/wald-inject.cert
if [ "$VARIANT" = incoming ] && [ -d wald-inject ]; then
  if [ ! -f "$PLATFORM_KEY/platform.pk8" ] || [ ! -f "$PLATFORM_KEY/platform.x509.pem" ]; then
    echo "inject plugin: skipped (no platform.pk8 / platform.x509.pem in $PLATFORM_KEY)"
  elif [ -z "$HAPK" ]; then
    echo "inject plugin: skipped (no helper to take the main app signer from)"
  else
    step inject
    BT=$(ls -d "$HOME/Library/Android/sdk/build-tools/"* | tail -1)
    IPIN=$("$BT/apksigner" verify --print-certs "$HAPK" | grep -E "Signer #1 certificate SHA-256" | awk '{print $NF}')
    [ -n "$IPIN" ] || die "플러그인에 고정할 도우미 서명을 읽지 못했다(apksigner)"
    echo "sdk.dir=$HOME/Library/Android/sdk" > wald-inject/local.properties
    ( cd wald-inject && ./gradlew --no-daemon -q :app:assembleRelease -PwaldCallerCerts="$IPIN"
    ) > "$LOG/inject.log" 2>&1 || die "inject plugin"
    IAPK="$OUT/waldlust-$VER-android-$KIND-inject.apk"
    "$BT/zipalign" -f -p 4 wald-inject/app/build/outputs/apk/release/app-release-unsigned.apk "$IAPK.aligned" || die "inject plugin zipalign"
    "$BT/apksigner" sign --key "$PLATFORM_KEY/platform.pk8" --cert "$PLATFORM_KEY/platform.x509.pem" --out "$IAPK" "$IAPK.aligned" \
      >> "$LOG/inject.log" 2>&1; src=$?
    rm -f "$IAPK.aligned"
    [ $src -eq 0 ] || die "inject plugin signing (apksigner)"
    IBADGING=$("$BT/aapt2" dump badging "$IAPK")
    IPKG_LINE=$(echo "$IBADGING" | grep -E '^package:')
    echo "inject $IPKG_LINE"
    echo "$IPKG_LINE" | grep -q "name='co.kr.waldlust.remote.inject'" || die "플러그인 패키지가 co.kr.waldlust.remote.inject 가 아니다"
    IVCODE=$(grep -E '^versionCode=' wald-inject/version.properties | cut -d= -f2 | tr -d ' \r')
    echo "$IPKG_LINE" | grep -q "versionCode='$IVCODE'" || die "플러그인 versionCode 가 $IVCODE 가 아니다"
    echo "$IBADGING" | grep -q "uses-permission: name='android.permission.INJECT_EVENTS'" || die "플러그인이 INJECT_EVENTS 를 요청하지 않는다"
    ICERTS=$("$BT/apksigner" verify --print-certs "$IAPK")
    ISIGNER=$(echo "$ICERTS" | grep -E "(Signer #1|V[0-9.]+ Signer:?) certificate SHA-256" | head -1 | awk '{print $NF}')
    ISHA1=$(echo "$ICERTS" | grep -E "(Signer #1|V[0-9.]+ Signer:?) certificate SHA-1" | head -1 | awk '{print $NF}')
    [ -n "$ISIGNER" ] || die "플러그인 서명을 읽지 못했다(apksigner)"
    [ "$ISIGNER" != "$IPIN" ] || die "플러그인이 플랫폼 키가 아니라 메인 앱 키로 서명됐다"
    pin=$(python3 -c "import sys,zipfile;z=zipfile.ZipFile(sys.argv[1]);print(sum(z.read(n).count(sys.argv[2].encode()) for n in z.namelist() if n.endswith('.dex')))" "$IAPK" "$IPIN")
    [ "${pin:-0}" -ge 1 ] || die "플러그인이 메인 앱 서명을 고정하지 않았다"
    mkdir -p flutter/android/app/src/main/assets
    cp "$IAPK" flutter/android/app/src/main/assets/wald-inject.apk || die "플러그인을 메인 앱 assets 에 넣기"   # git 제외 파일(flutter/android/.gitignore)
    echo "$ISIGNER" | tr 'A-F' 'a-f' > flutter/android/app/src/main/assets/wald-inject.cert || die "플러그인 인증서 값을 assets 에 넣기"
    echo "inject plugin: platform cert SHA-1 ${ISHA1[1,5]}..., pins the main app signer, bundled"
    echo "done: $IAPK"
  fi
fi

# 3) APK(Flutter 3.24.5). macOS: libc++_shared 는 darwin-x86_64 경로에서 가져오고, Gradle 7.6.4 는 JDK 17 로 고정한다.
#    Flutter 가 JAVA_HOME 보다 Android Studio JBR(21)을 우선하므로 worktree 의 gradle.properties 로 지정한다(전역 flutter config 는 건드리지 않는다).
step apk
J=flutter/android/app/src/main/jniLibs; L="$NDKSYS/usr/lib"
mkdir -p "$J/arm64-v8a" "$J/armeabi-v7a"
cp "$L/aarch64-linux-android/libc++_shared.so" "$J/arm64-v8a/" || die "libc++ arm64"
cp "$L/arm-linux-androideabi/libc++_shared.so" "$J/armeabi-v7a/" || die "libc++ armv7"
cp "$CARGO_TARGET_DIR/aarch64-linux-android/release/liblibrustdesk.so" "$J/arm64-v8a/librustdesk.so" || die "arm64 .so"
cp "$CARGO_TARGET_DIR/armv7-linux-androideabi/release/liblibrustdesk.so" "$J/armeabi-v7a/librustdesk.so" || die "armv7 .so"
sed -i '' 's/org.gradle.jvmargs=-Xmx1024M/org.gradle.jvmargs=-Xmx2g/g' flutter/android/gradle.properties   # CI 와 같은 임시 수정
BUILD_NUMBER=()
if [ "$TARGET" = release ]; then
  cp "$KEYS/android-release.properties" flutter/android/key.properties || die "릴리즈 키 설정 복사"   # worktree 안(git 제외 파일)
  BUILD_NUMBER=(--build-number="$VCODE")
else
  sed -i '' 's/signingConfigs.release/signingConfigs.debug/g' flutter/android/app/build.gradle              # CI 와 같은 debug 서명
fi
echo "org.gradle.java.home=$JAVA_HOME" >> flutter/android/gradle.properties
( export PATH="$JAVA_HOME/bin:$HOME/flutter-sdks/3.24.5/bin:$PATH"
  cd flutter && flutter build apk --release --target-platform android-arm,android-arm64 "${BUILD_NUMBER[@]}"
) > "$LOG/apk.log" 2>&1 || die apk
rm -f flutter/android/key.properties   # release 에서 복사한 키 설정(그 밖 대상에는 없다)
VER=$(grep -E '^version:' flutter/pubspec.yaml | awk '{print $2}' | cut -d+ -f1)
APK="$OUT/waldlust-$VER-android-$KIND$SUFFIX$BTAG.apk"
cp flutter/build/app/outputs/flutter-apk/app-release.apk "$APK" || die "APK 복사"


# 4) 확인: 정체·ABI·서명, ABI 마다 heartbeat 주소(기대값 1 이상, 운영 0 — prodtest 는 기대값이 곧 운영)와 API 서버를 넣었으면 그 값(1 이상).
step verify
BT=$(ls -d "$HOME/Library/Android/sdk/build-tools/"* | tail -1)
BADGING=$("$BT/aapt2" dump badging "$APK")
echo "$BADGING" | grep -E "^package:|application-label:|native-code"
SIGNER=$("$BT/apksigner" verify --print-certs "$APK" | grep -E "Signer #1 certificate SHA-256" | awk '{print $NF}')
echo "Signer #1 certificate SHA-256: $SIGNER"
HB_NEEDLE="${WALDLUST_HEARTBEAT_URL#*://}"
API_URL="${WALDLUST_API_SERVER:-}"; API_URL="${API_URL%/}"; API_NEEDLE="${API_URL#*://}"
# 브랜드 표식(결정 D53): 브랜드 빌드는 wald-brand-build:<코드>, 일반 빌드는 …:none. 브랜드 지원 전의 기준에는 표식이 없다.
MARK_NEEDLE=""; [ -f src/wald_brand.rs ] && MARK_NEEDLE="wald-brand-build:${CODE:-none}"
CHECK=""; BAD=""
for abi in arm64-v8a armeabi-v7a; do
  unzip -p "$APK" "lib/$abi/librustdesk.so" > "$LOG/check.so"
  hb=$(strings -a "$LOG/check.so" | grep -cF "$HB_NEEDLE")
  prod=$(strings -a "$LOG/check.so" | grep -c 'remote.waldpay.co.kr/api/heartbeat')
  api=-1; [ -n "$API_NEEDLE" ] && api=$(strings -a "$LOG/check.so" | grep -cF "$API_NEEDLE")
  mark=-1; [ -n "$MARK_NEEDLE" ] && mark=$(strings -a "$LOG/check.so" | grep -cF "$MARK_NEEDLE")
  line="$abi heartbeat $HB_NEEDLE=$hb production=$prod / api-server ${API_NEEDLE:--}=$api / brand ${MARK_NEEDLE:--}=$mark"
  echo "$line"; CHECK="${CHECK:+$CHECK; }$line"
  { [ "$hb" -ge 1 ] && { [ "$prod" -eq 0 ] || [ -n "$PROD" ]; } && { [ -z "$API_NEEDLE" ] || [ "$api" -ge 1 ]; } && { [ -z "$MARK_NEEDLE" ] || [ "$mark" -ge 1 ]; }; } || BAD=1
done
rm -f "$LOG/check.so"
[ -z "$BAD" ] || die "heartbeat·API 주소·브랜드 표식 확인 실패 — 이 APK 는 설치하지 않는다"
# 모바일(발신 전용, DSK-12): targetSdk 34, 피제어 권한·구성요소 없음(build-android-local.ps1 과 같은 목록).
if [ "$VARIANT" = outgoing ]; then
  echo "$BADGING" | grep -q "^targetSdkVersion:'34'" || die "발신 전용 APK 의 targetSdk 가 34 가 아니다"
  PERMS=$("$BT/aapt2" dump permissions "$APK")
  LEFT=""
  for p in QUERY_ALL_PACKAGES SYSTEM_ALERT_WINDOW REQUEST_IGNORE_BATTERY_OPTIMIZATIONS RECEIVE_BOOT_COMPLETED WRITE_SECURE_SETTINGS \
           REQUEST_INSTALL_PACKAGES UPDATE_PACKAGES_WITHOUT_USER_ACTION FOREGROUND_SERVICE INPUT_BRIDGE CAMERA; do
    echo "$PERMS" | grep -qE "\.$p\b" && LEFT="$LEFT $p"
  done
  XML=$("$BT/aapt2" dump xmltree --file AndroidManifest.xml "$APK")
  for c in android.accessibilityservice BootReceiver MainService FloatingWindowService WaldWakeActivity WaldSelfUpdate WaldUpdatedReceiver; do
    echo "$XML" | grep -qF "$c" && LEFT="$LEFT $c"
  done
  [ -z "$LEFT" ] || die "발신 전용 APK 에 아직 있다:$LEFT"
  echo "outgoing-only: targetSdk 34, controlled-side permissions and components removed"
fi
# 수신 전용(부록 A-83): 원격 앱에 접근성 서비스가 없어야 한다 — 있으면 파일 앱·브라우저 설치를 Play 프로텍트 사기 방지 강화가
# 우회 없이 막는다(입력은 도우미). src/waldIncoming 매니페스트가 없는 옛 ref 는 건너뛴다.
if [ "$VARIANT" = incoming ] && [ -f flutter/android/app/src/waldIncoming/AndroidManifest.xml ]; then
  IXML=$("$BT/aapt2" dump xmltree --file AndroidManifest.xml "$APK")
  echo "$IXML" | grep -qF 'android.accessibilityservice' \
    && die "수신 전용 원격 앱에 접근성 서비스가 있다(부록 A-83 — src/waldIncoming 매니페스트가 적용되지 않음)"
  echo "incoming-only: no accessibility service in the main app (input via helper)"
fi
PKG_LINE=$(echo "$BADGING" | grep -E '^package:')
if [ "$TARGET" = release ]; then
  [ "$SIGNER" = "$(tr -d ' \n' < "$KEYS/android-release.sha256")" ] || die "서명 지문이 릴리즈 키와 다르다 — 이 APK 는 배포하지 않는다"
  echo "$PKG_LINE" | grep -q "name='co.kr.waldlust.remote'" || die "패키지가 co.kr.waldlust.remote 가 아니다(D35)"
  echo "$PKG_LINE" | grep -q "versionCode='$VCODE'" || die "versionCode 가 $VCODE 가 아니다"
fi
echo "done: $APK"
if [ -n "$HAPK" ]; then
  HBADGING=$("$BT/aapt2" dump badging "$HAPK")
  HPKG_LINE=$(echo "$HBADGING" | grep -E '^package:')
  echo "helper $HPKG_LINE"
  HSIGNER=$("$BT/apksigner" verify --print-certs "$HAPK" | grep -E "Signer #1 certificate SHA-256" | awk '{print $NF}')
  [ -n "$HSIGNER" ] && [ "$HSIGNER" = "$SIGNER" ] || die "도우미 서명이 메인 앱과 다르다 — 이 APK 는 배포하지 않는다"
  echo "$HPKG_LINE" | grep -q "name='co.kr.waldlust.remote.helper'" || die "도우미 패키지가 co.kr.waldlust.remote.helper 가 아니다"
  echo "$HPKG_LINE" | grep -q "versionCode='$HVCODE'" || die "도우미 versionCode 가 $HVCODE 가 아니다"
  # 2단계(부록 A-44, 결정 D41): 도우미가 입력 제어(접근성)·입력 브리지를 갖췄는지, 메인 앱이 브리지 서명 권한을 쓰는지.
  # 1단계 도우미(옛 ref)는 브리지가 없다 — 그때는 표시만 한다.
  HXML=$("$BT/aapt2" dump xmltree --file AndroidManifest.xml "$HAPK")
  if echo "$HXML" | grep -q 'co.kr.waldlust.remote.helper.INPUT_BRIDGE'; then
    echo "$HXML" | grep -q 'android.accessibilityservice' || die "도우미에 입력 브리지는 있는데 접근성 서비스가 없다"
    "$BT/aapt2" dump permissions "$APK" | grep -q 'co.kr.waldlust.remote.permission.INPUT_BRIDGE' \
      || die "메인 앱이 도우미 입력 브리지 권한(INPUT_BRIDGE)을 쓰지 않는다"
    echo "helper input control: accessibility + INPUT_BRIDGE"
  else
    echo "helper input control: none (stage-1 helper)"
  fi
  # 메인 APK 안 사본(assets/wald-helper.apk — 앱이 설치하는 것, D40)이 이 도우미와 같은 파일인지
  [ "$(unzip -p "$APK" assets/wald-helper.apk | shasum -a 256 | awk '{print $1}')" = "$(shasum -a 256 "$HAPK" | awk '{print $1}')" ] \
    || die "메인 APK 의 assets/wald-helper.apk 가 도우미 APK 와 다르다"
  echo "helper bundled in main APK: assets/wald-helper.apk"
  echo "done: $HAPK"
fi
# 입력 플러그인(2c — D48): 고정한 서명이 메인 앱 것이고, 메인 APK 에 이 플러그인과 그 인증서 값이 들어 있는지.
if [ -n "$IAPK" ]; then
  [ "$IPIN" = "$SIGNER" ] || die "플러그인이 메인 앱이 아닌 서명을 고정했다 — 이 APK 는 배포하지 않는다"
  [ "$(unzip -p "$APK" assets/wald-inject.apk | shasum -a 256 | awk '{print $1}')" = "$(shasum -a 256 "$IAPK" | awk '{print $1}')" ] \
    || die "메인 APK 의 assets/wald-inject.apk 가 플러그인 APK 와 다르다"
  [ "$(unzip -p "$APK" assets/wald-inject.cert | tr -d ' \n')" = "$(echo "$ISIGNER" | tr 'A-F' 'a-f')" ] \
    || die "메인 APK 의 assets/wald-inject.cert 가 플러그인 플랫폼 인증서가 아니다"
  echo "inject plugin bundled in main APK: assets/wald-inject.apk + wald-inject.cert"
fi

# 5) dist/<버전>-<sha9>-<대상>/ 에 APK 와 manifest 를 모은다. 시험본은 이름에 대상을 붙인다(build-windows-local.ps1 -Inno 와 같은 규칙 — D36).
step dist
COMMIT=$(git rev-parse HEAD)
DIST="$OUT/dist/$VER-${COMMIT[1,9]}-$TARGET"
mkdir -p "$DIST"
DAPK="$DIST/waldlust-remote$SUFFIX$BTAG-$VER-android$TSUF.apk"
cp "$APK" "$DAPK" || die "dist 복사"
{
  echo "ref: $BASE ($COMMIT)"
  echo "platform: android (arm64-v8a, armeabi-v7a)"
  echo "variant: $VARIANT"
  echo "target: $TARGET"
  [ -n "$CODE" ] && echo "brand: $CODE"
  echo "api-server: ${WALDLUST_API_SERVER:-(none - account features disabled)}"
  echo "heartbeat: $WALDLUST_HEARTBEAT_URL"
  echo "check: $CHECK"
  [ "$VARIANT" = incoming ] && echo "incoming password fingerprint: $FP"
  [ "$VARIANT" = outgoing ] && echo "outgoing: targetSdk 34, controlled-side permissions removed"
  echo "package: $(echo "$BADGING" | grep -E '^package:' | sed -E "s/.*name='([^']*)'.*versionCode='([^']*)'.*versionName='([^']*)'.*/\1 versionCode=\2 versionName=\3/")"
  echo "signer sha256: $SIGNER"
  [ "$TARGET" = release ] && echo "signing: release key ($KEYS/android-release.properties)"
  [ -n "${WALD_REUSE_VCODE_OF:-}" ] && echo "versionCode reused from: $WALD_REUSE_VCODE_OF (same-version republish)"
  echo "apk: ${DAPK:t}"
  echo "size: $(stat -f %z "$DAPK")"
  echo "sha256: $(shasum -a 256 "$DAPK" | awk '{print $1}')"
  echo "built: $(date '+%Y-%m-%d %H:%M:%S')"
} > "$DIST/manifest-android-$VARIANT$BTAG.txt"
if [ -n "$HAPK" ]; then
  HDAPK="$DIST/waldlust-remote-helper-$VER-android$TSUF.apk"
  cp "$HAPK" "$HDAPK" || die "dist 도우미 복사"
  {
    echo "ref: $BASE ($COMMIT)"
    echo "platform: android (no native code)"
    echo "variant: helper"
    echo "target: $TARGET"
    echo "package: $(echo "$HPKG_LINE" | sed -E "s/.*name='([^']*)'.*versionCode='([^']*)'.*versionName='([^']*)'.*/\1 versionCode=\2 versionName=\3/")"
    echo "signer sha256: $HSIGNER"
    [ "$TARGET" = release ] && echo "signing: release key ($KEYS/android-release.properties)"
    echo "apk: ${HDAPK:t}"
    echo "size: $(stat -f %z "$HDAPK")"
    echo "sha256: $(shasum -a 256 "$HDAPK" | awk '{print $1}')"
    echo "built: $(date '+%Y-%m-%d %H:%M:%S')"
  } > "$DIST/manifest-android-helper.txt"
fi
if [ -n "$IAPK" ]; then
  IDAPK="$DIST/waldlust-remote-inject-$VER-android$TSUF.apk"
  cp "$IAPK" "$IDAPK" || die "dist 플러그인 복사"
  {
    echo "ref: $BASE ($COMMIT)"
    echo "platform: android (no native code)"
    echo "variant: inject"
    echo "target: $TARGET"
    echo "package: $(echo "$IPKG_LINE" | sed -E "s/.*name='([^']*)'.*versionCode='([^']*)'.*versionName='([^']*)'.*/\1 versionCode=\2 versionName=\3/")"
    echo "signer sha256: $ISIGNER"
    echo "signer sha1: $ISHA1"
    echo "signing: platform key (${PLATFORM_KEY:t})"
    echo "caller pin (main app signer sha256): $SIGNER"
    echo "apk: ${IDAPK:t}"
    echo "size: $(stat -f %z "$IDAPK")"
    echo "sha256: $(shasum -a 256 "$IDAPK" | awk '{print $1}')"
    echo "built: $(date '+%Y-%m-%d %H:%M:%S')"
  } > "$DIST/manifest-android-inject.txt"
fi
# 6) release: 오픈소스 고지(D35)를 dist 에 둔다. APK 안의 Flutter NOTICES 와 vcpkg(arm-android — 마지막 ABI, 포트 구성은 두 ABI 가 같다).
if [ "$TARGET" = release ]; then
  step notices
  python3 res/wald-build/collect-notices.py --platform android --out "$DIST/THIRD_PARTY_NOTICES-android.txt" --release "$BASE" \
    --flutter-notices "$DAPK" --vcpkg-share "$VCPKG_ROOT/installed/arm-android/share" --cargo-about "$HOME/.cargo/bin/cargo-about" \
    > "$LOG/notices-android.log" 2>&1 || die notices
  cp NOTICE "$DIST/NOTICE.txt" && cp LICENCE "$DIST/LICENCE.txt" || die "dist 고지 복사"
fi
echo "dist: $DAPK"
[ -n "$HAPK" ] && echo "dist: $HDAPK"
[ -n "$IAPK" ] && echo "dist: $IDAPK"
if [ "$TARGET" = release ]; then
  echo "주의: 앱 ID 가 co.kr.waldlust.remote 로 바뀌었다(D35) — 옛 앱(com.carriez.flutter_hbb)은 따로 지운다. 새 설치는 ID 가 새로 생긴다."
else
  echo "주의: versionCode 는 pubspec 값(현재 66)이다. 기존 설치(2066)는 제자리 업데이트가 안 되고 지웠다 깔아야 한다 — 명세 F-46."
fi
