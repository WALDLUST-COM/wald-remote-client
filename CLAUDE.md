# CLAUDE.md

@AGENTS.md

**Waldlust 원격지원 앱**(Windows·macOS·Android·iOS)이다. RustDesk 1.4.8을 고친 저장소이고 **공개**돼 있다. 위의 `AGENTS.md`는 업스트림(RustDesk)의 코드 규칙이라 고치지 않는다. 이 파일에는 우리 규칙만 둔다. 설명은 한국어로 한다.

## 먼저 읽을 문서

명세와 작업 기록은 비공개 저장소 `wald-remote-docs`에 있고, 이 작업 폴더의 `docs/`에 링크로 보인다. 링크가 없으면 그 저장소 README의 설정을 따른다.

| 작업 | 문서 |
|---|---|
| 요구와 결정 | `docs/HANDOVER_SPEC.md`. 통째로 읽지 않는다. §0을 읽고 맡은 요구 ID를 grep해 그 절만 연다. 관련 Q가 차단(★)이면 시작하지 않는다 |
| 빌드 | 슬래시 명령 `/build-<os>-<변형>`(시험), `/wald-release`(정식). GitHub Actions는 꺼져 있다 |
| 빌드 변형, 브랜드, API 서버, 앱 안 업데이트 | `src/wald_variant.rs`, `wald_brand.rs`, `wald_api.rs`, `wald_update.rs`의 머리 주석 |

## 절대 규칙

### 공개 저장소

- **명세, 인계 문서, Claude 메모리, 서버와 기기 정보, 보안 점검 내용을 커밋하지 않는다.** 커밋 메시지, PR, 코드 주석도 같다. 커밋하기 전에 `git remote get-url origin`과 `git diff --cached --stat`을 본다. 메모가 올라간 적이 있고, 되돌려도 이력에 남는다.
- 비밀번호, 해시, 키, 토큰은 파일에 적지 않는다. 빌드 환경변수로만 넘기고, 대화와 로그에도 원문을 쓰지 않는다. GitHub Secret으로도 두지 않는다.
- 공개 고지(`NOTICE`)의 소스 주소는 AGPL 의무다. 저장소를 옮기거나 이름을 바꾸면 함께 고친다.

### 빌드

- **시험 빌드는 슬래시 명령의 `mock`이나 `dummy`로 한다.** `WALDLUST_HEARTBEAT_URL`을 주지 않고 빌드하면 운영 어드민에 기기로 등록된다. `WALDLUST_PRESET_PASSWORD`는 시험 빌드에 주지 않는다.
- `WALDLUST_API_SERVER`가 없으면 계정 기능을 끄는 처리(`wald_api.rs`)를 빼지 않는다. 빼면 로그인 정보가 RustDesk 공식 서버로 간다. 로그인 토큰을 hbbs로 보내지 않는 처리(`rendezvous_token`)도 빼지 않는다. 보내면 로그인한 상태에서 모든 접속이 실패한다.
- Flutter는 3.24.5다(`flutter/.fvmrc`). 매장 앱의 공용 버전에 맞춰 올리지 않는다.
- Android 패키지 이름 세 개(`co.kr.waldlust.remote`와 `.helper`, `.inject`)와 서명 키를 바꾸지 않는다. 이미 깔린 앱을 업데이트할 수 없게 된다. 도우미의 버전은 `wald-helper/version.properties`에서 따로 올리고 낮추지 않는다.
- `res/wald-build/`는 릴리즈 때 비공개 저장소에서 복사되는 사본이다. 여기서 고치지 않는다.

### 업스트림 코드

- 업스트림 파일은 최소한으로 고치고, 새 기능은 `wald_` 파일로 나눈다. 우리 변경은 `git diff --submodule=diff origin/master...HEAD`로 본다. `origin/master`가 업스트림 분기점이다. `git diff 1.4.8`은 업스트림 변경이 섞이니 쓰지 않는다.
- `libs/hbb_common`은 서브모듈(`WALDLUST-COM/hbb_common`의 `waldlust`)이고 역시 공개다. 고치면 그 저장소에 먼저 push한 뒤 여기서 커밋 위치를 올린다. 순서가 바뀌면 다른 PC에서 받지 못한다.

## 절차

한 사람이 개발하는 저장소라 가벼운 절차를 쓴다. 두 번째 사람이 커밋하기 시작하면 팀 흐름(`platform-dev-workflow`) 전체로 바꾼다.

1. **작업 폴더**: 기준 브랜치는 `waldlust`다. 여러 세션이 이 폴더를 함께 쓰므로 여기서 브랜치를 바꾸지 않는다. 앱 작업은 `git worktree add ~/wald-build/wt-<작업> -b <type>/<요구 ID>-<설명> origin/waldlust`로 따로 한다. 내가 만들지 않은 수정은 커밋, 스태시, 되돌리기를 하지 않고, `git add <경로>`로 내 파일만 올린다.
2. **PR**: 앱 코드, 의존성, 빌드 설정은 PR로 한다. `gh`에는 `--repo WALDLUST-COM/wald-remote-client`를 준다. 빼면 `upstream` 원격으로 간다. 본문에 무엇을 왜 바꿨는지, 돌린 검사, 남은 실기 확인을 적는다. 문서와 릴리즈 스크립트의 버전 커밋은 `waldlust`에 직접 넣는다.
3. **검사**: 고친 쪽을 돌린다. Rust는 `cargo test --locked --lib wald_`(빌드 스크립트의 환경 필요), Flutter는 `~/fvm/versions/3.24.5/bin/flutter test --no-pub`다. 마지막 확인은 실기에서 한다.
4. **push와 머지**: 사용자가 시킬 때만 한다. 커밋을 마치면 push할지 그 자리에서 묻는다. 범위가 하나면 squash로, 커밋마다 `Release-Scope`가 다르면 merge 커밋으로 머지한다. force push를 하지 않고 태그를 옮기지 않는다. 머지한 날 브랜치와 워크트리를 지운다.
5. **태그와 릴리즈**: `wald-v<버전>-r<N>`만 쓰고 `/wald-release`로만 만든다.

커밋과 PR 제목은 `<type>(<요구 ID>): <요약>`이다. 예: `feat(DSK-08): 로컬 파일 더블클릭 열기`

변경 커밋의 본문 끝, `Co-Authored-By` 바로 위에 `Release-Scope:`를 적는다. **squash할 때도 최종 커밋 본문에 남긴다.** 릴리즈가 이 값으로 낼 설치 파일을 정한다. 값은 `control`(접속을 거는 쪽), `controlled`(받는 쪽), `all`(양쪽, 또는 헷갈릴 때), `none`(문서, 시험, 스크립트)이고, `controlled:android`처럼 OS를 좁힐 수 있다. 자세한 것은 `docs/handover/RELEASE_SCOPE.md` 3절에 있다.
