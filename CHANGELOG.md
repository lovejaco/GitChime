# Changelog

GitChime의 주요 변경 이력을 날짜별로 정리합니다.

## [Unreleased]

### 2026-12-03

#### 추가 (Added)
- **멘션·댓글 알림 코멘트 위치 바로 이동** (`NotificationURLResolver`, `GitHubAPIClient`, `NotificationStore`):
  - `mention` / `team_mention` / `comment` 사유 알림에서 `latest_comment_url`을 웹 앵커(`#issuecomment-`, `#discussion_r`, `#pullrequestreview-`, `#commitcomment-`, `#discussioncomment-`)로 변환해 해당 코멘트 위치로 바로 이동 (`b049e78`)
  - `latest_comment_url`이 누락되거나 본문 URL과 동일한 PR·Issue 알림은 GraphQL 배치 조회로 백그라운드 프리페치·캐시하며, 알림 사유에 따라 `@username` 멘션·`@owner/team` 팀 멘션·최신 코멘트를 우선 선택하고 macOS 배너 클릭에도 반영 (`b049e78`)
- **토큰 `repo` 스코프 안내 및 상태 표시** (`OnboardingView`, `SettingsView`, `TokenValidationResult`):
  - 온보딩 및 설정의 토큰 발급 링크에 `notifications,repo` 스코프 프리셋을 적용하고, 설정 화면에서 토큰 검증 오류 메시지 및 `repo` 권한 보유 여부(`hasRepoScope`) 상태 표시 (`b049e78`)
- **클릭 시 자동 읽음 처리 설정 토글** (`Settings` > `시스템 연동`): 기본값은 켜짐이며, 끄면 알림 항목 또는 macOS 배너 클릭 시 브라우저로 열기만 하고 목록에서 자동 제거하지 않음 (`05b2ee5`)

#### 변경 (Changed)
- **레포별 이벤트 타입 필터 4종 정리** (`NotificationSubjectFilter.repositoryFilterCases`, `RepositoryFilterSettingsSection`, `RepositoryGroupView`): 레포별 필터 선택지를 `PR`, `Issue`, `Release`, `Discussion` 4종으로 단순화하고, 기존 저장 규칙의 `commit`·`other` 및 퇴역 값(`ci`, `security`, `invitation`)은 안전하게 정규화 (`b049e78`)

### 2026-12-02

#### 추가 (Added)
- **macOS Native + GitHub Primer 디자인 시스템** (`Sources/GitChime/DesignSystem/`): Light/Dark 동적 컬러·Spacing·Radius·Typography 토큰 도입 및 전체 9개 뷰 리디자인 (`23e250b`)
- **전역·레포별 이벤트 타입 필터** (`NotificationFilterEngine`, `SubjectFilterBarView`, `RepositoryFilterSettingsSection`):
  - 6종 타입(`PR`, `Issue`, `Release`, `Discussion`, `Commit`, `기타`) 상단 칩 바(`GCFlowLayout` 자동 줄바꿈) 및 탭별 카운트
  - 레포별 허용 이벤트 타입 규칙(`UserDefaults` JSON 영속 저장), 레포 메뉴(`⋯`) 서브메뉴 및 헤더 필터 배지
  - 설정 화면 접기/펼치기 편집기, `+ 레포 추가`(알려진 레포 추천 + `owner/repo` 수동 입력), `등록된 레포만 표시` 화이트리스트 토글(목록·카운트·메뉴바 배지·macOS 배너 연동)
  - 레포 필터로 모든 알림이 숨겨졌을 때 빈 상태 안내 및 `필터 설정 열기` 버튼 (`f71a249`, `ba3b0fd`)
- **인라인 레포 음소거 및 플로팅 호버 액션 트레이**:
  - 목록 레포 헤더에서 `알림 끄기/켜기` ON/OFF 토글(`bell.fill` / `bell.slash.fill`) 제공
  - 알림 행 호버 시 우측 플로팅 액션 트레이(`checkmark` 읽음 · `tray.and.arrow.down` 보관 · `bell.slash` 스레드 음소거) 및 고대비 다크 빠른 툴팁(`0.22s`), AppKit 손모양 커서(`GCCursorTrackingNSView`) 적용 (`ba3b0fd`)
- **디스플레이 비례 리사이즈 팝오버** (`PopoverSizePolicy`, `ResizablePopoverModifier`):
  - 모니터 해상도 비율 기반 기본 창 크기 자동 계산(대형 모니터 `460 × 560`, 노트북 화면 비례 축소)
  - 가장자리/모서리 드래그 리사이즈(`390~760 × 400~860`) 및 설정 `자동 크기` 초기화 버튼 (`f71a249`, `ba3b0fd`)

#### 변경 (Changed)
- 설정 화면의 별도 숨긴 레포 목록을 제거하고 메인 목록 레포 헤더의 인라인 음소거 토글로 통합 (`ba3b0fd`)
- 설정 화면에 `ⓘ` 호버 도움말 추가 및 하단 종료 버튼 문구(`앱 종료`)·색상 정비 (`ba3b0fd`)

#### 수정 (Fixed)
- 화이트리스트 ON 상태에서 레포의 모든 타입을 허용하거나 마지막 타입을 해제할 때 레포 등록이 사라지던 문제 수정 (`f71a249`)
- `owner/repo` 대소문자·공백 차이로 인한 필터/음소거/접힘 상태 불일치 수정 (`f71a249`)
- 특정 타입 칩 선택 시 음소거 레포 항목이 목록에 남아 칩 카운트와 어긋나던 불일치 수정 (`f71a249`)
- `UserDefaults` 레포 필터 JSON 중 개별 규칙 손상 시 정상 규칙을 보존하도록 격리 디코딩 및 퇴역 타입(`ci`, `security`, `invitation` → `기타`) 호환 매핑 추가 (`f71a249`)
- 팝오버 한 축만 드래그할 때 건드리지 않은 축까지 고정되지 않도록 축별 영속화 및 `NaN`/`Infinity` 방어 (`f71a249`, `ba3b0fd`)
- 필터 전환 시 이전 스크롤 위치 잔류, `NSScrollView` 호버 커서 깜빡임·윈도우 종료 시 커서 스택 잔류, 설정 `< 뒤로` 아이콘 영역 클릭 불가 문제 수정 (`ba3b0fd`)

---

## [1.0.0] - 2026-12-02

### 추가 (Added)
- 초기 릴리즈: 순수 Swift + SwiftUI 기반 macOS 메뉴바 GitHub 알림 앱 (`710bc32`, `fdb7fc4`)
  - 레포별 알림 그룹핑, 클릭 시 웹 이동 및 자동 읽음, Read/Done/Ignore + 3초 Undo, `If-Modified-Since` 조건부 폴링, macOS 무음 배너, 로그인 자동 실행, 키체인 PAT 저장
