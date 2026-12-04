# CLI Proxy API Status Bar

macOS 메뉴바에서 EasyCLIProxyAPI의 계정과 사용량을 확인합니다. [Codex LB Status Bar](https://github.com/sm1ee/codex-lb-statusbar)의 AppKit 패널, 배지, 차트, 메뉴 구조를 재사용합니다.

## 설치

macOS 13 이상에서 사용할 수 있습니다. [GitHub Releases](https://github.com/sm1ee/CLIProxyAPI-Statusbar/releases/latest)에서 DMG를 내려받아 앱을 응용 프로그램 폴더로 옮기세요. DMG는 Apple Silicon과 Intel Mac을 지원합니다.

앱은 임시 서명되어 있으며 Apple 공증은 받지 않았습니다. 앱을 실행한 뒤 메뉴바의 CLI Proxy API 항목을 열고 **Settings...**에서 EasyCLIProxyAPI 웹 대시보드 주소와 비밀번호를 입력하세요. 기본 주소는 `http://127.0.0.1:9317`입니다. 다른 기기에서 EasyCLIProxyAPI를 실행 중이면 해당 대시보드 주소를 입력하세요.

## 기능

- **사용량** — 24시간, 7일, 30일의 요청 수, 토큰, 오류율, 추정 비용과 막대·선·영역 차트. 요금 정보가 등록된 요청만 추정 비용에 포함됩니다.
- **계정** — Claude, Codex, Copilot 및 플러그인에서 제공하는 한도, 리셋 시각, 소진 페이스. 카드의 우클릭 메뉴에서 상세 정보, 복사, 일시정지·재개, 메모, 라우팅 우선순위, 지원 제공자 재인증을 엽니다.
- **메뉴바** — 평균 또는 계정별 한도 막대, 토큰 차트, 정렬, 확인이 필요한 계정 필터. 테마·밝기·로그인 시 실행·단축키(⌥⌘P)를 설정할 수 있습니다.
- **새로고침** — 계정과 사용량은 30초, 제공자 한도는 5분마다 갱신됩니다. 수동 새로고침은 둘 다 갱신합니다. 연결이 끊기면 마지막 계정 정보와 갱신 시각을 표시합니다.
- **알림과 버전** — 지원 한도 및 계정 상태 알림, EasyCLIProxyAPI 서버 버전 확인. 알림은 macOS 권한을 부여한 경우에 표시됩니다.

## 빌드

macOS 13 이상과 Xcode 명령줄 도구가 필요합니다.

```bash
./build.sh
xcrun swiftc StatusBarLogic.swift StatusBarLogicTests.swift -o build/logic-tests
./build/logic-tests
```

빌드 결과는 `build/CLIProxyAPIStatusBar.app`입니다. `./build-dmg.sh`로 두 아키텍처를 포함한 DMG와 SHA-256 체크섬을 `dist/`에 만들 수 있습니다.

앱은 대시보드의 `/api/auth/*`, `/api/rpc/*` 엔드포인트를 사용합니다. 비밀번호는 대시보드 인증에만 보내며 macOS 키체인에 저장합니다. 서버가 원격이라면 연결 전에 신뢰할 수 있는 LAN 또는 HTTPS 경로를 사용하세요.
