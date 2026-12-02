# GitChime

가볍고 빠른 macOS 메뉴바(Task Bar) 전용 GitHub 알림 앱입니다.  
외부 라이브러리 없이 순수 Swift + SwiftUI로 작성되어 앱 번들 용량이 매우 작고 메모리 점유가 낮습니다.

## 주요 기능

- **레포지토리별 알림 그룹핑**: 읽지 않은(`unread`) GitHub 알림을 레포별로 정리해 표시합니다.
- **클릭 즉시 웹 이동 & 자동 읽음**: 알림을 클릭하면 추가 API 지연 없이 해당 PR/Issue/Commit/Release/Discussion URL로 바로 이동하고 읽음 처리됩니다.
- **Read / Done / Ignore**:
  - **Read**: 읽음으로 표시 (`PATCH /notifications/threads/{id}`)
  - **Done**: 인박스에서 완료 제거 (`DELETE /notifications/threads/{id}`)
  - **Ignore**: 해당 스레드 영구 음소거 + 인박스에서 완료 제거 (`PUT .../subscription` + `DELETE`)
- **레포 일괄 정리 & 숨기기**: 레포 헤더에서 일괄 Read / 일괄 Done, 시끄러운 레포 로컬 숨김 지원
- **3초 실행 취소(Undo)**: Read / Done / Ignore 시 즉시 목록에서 정리되고 3초간 Undo 토스트가 표시됩니다. 실수했을 때 3초 내에 취소하면 API 요청을 보내지 않습니다.
- **조건부 폴링 (`If-Modified-Since`)**: 변경 사항이 없을 때는 `304 Not Modified`로 응답해 GitHub API Rate Limit을 소모하지 않습니다. (`X-Poll-Interval` 헤더 준수, 1/2/5분 선택, 일시정지, 잠자기 깨어남/네트워크 복구 시 즉시 갱신)
- **macOS 네이티브 연동**: 새 알림 도착 시 무음 배너 표시, 로그인 시 자동 실행(`SMAppService`), macOS 키체인에 PAT 안전 저장.

## 요구 사항

- macOS 13 (Ventura) 이상
- Swift 6 / Xcode Command Line Tools (`xcode-select --install`)
- `notifications` 권한이 부여된 GitHub Personal Access Token (Classic)

## 빌드 및 설치

```bash
# 1. 유닛 테스트 실행
swift test

# 2. .app 번들 빌드 (dist/GitChime.app 생성)
./scripts/build-app.sh

# 3. /Applications 에 바로 설치까지 진행
./scripts/build-app.sh --install
```

빌드 후 바로 실행하려면:

```bash
open dist/GitChime.app
```

## GitHub PAT 발급 방법

1. 앱 첫 실행 시 **"GitHub에서 토큰 발급받기"** 버튼을 누르거나 [GitHub Token 생성 페이지](https://github.com/settings/tokens/new?scopes=notifications&description=GitChime)로 이동합니다.
2. `notifications` 스코프만 체크되어 있는지 확인한 뒤 토큰을 생성합니다.
3. 생성된 `ghp_...` 토큰을 GitChime에 붙여넣고 **연결하기**를 누릅니다.

## 라이선스

이 프로젝트는 [MIT License](LICENSE)를 따릅니다.
