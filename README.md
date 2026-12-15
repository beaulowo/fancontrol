# FanControl

Apple Silicon Mac용 메뉴 막대 팬 제어 앱입니다. SMC로 팬 속도를 직접 설정하고, CPU·GPU 온도와 전력을 보면서 팬을 조절합니다. SwiftUI로 만들었습니다.

> [!WARNING]
> 하드웨어를 직접 제어하는 개인 프로젝트입니다. MacBook Pro (14-inch, M5 Pro, `Mac17,9`)에서만 테스트했습니다. 다른 기종에서는 SMC 키나 팬 구성이 다를 수 있습니다. 사용에 따른 책임은 본인에게 있습니다.

## 기능

- **프리셋**: `자동`(macOS 기본 제어), `조용함`·`균형`·`성능`(적응형 제어), `최대 냉각`, 그리고 직접 그리는 `사용자 설정` 커브
- **적응형 제어**: CPU 평균·최고 온도, GPU 최고 온도, 패키지 전력을 함께 보고 목표 RPM을 정합니다. 급격한 감속은 제한합니다.
- **고온 보호**: 사용자 커브에서도 CPU·GPU 고온 구간에서는 팬 속도를 자동으로 올립니다. macOS 열 상태가 `serious`·`critical`이면 앱이 제어하는 팬을 최대로 돌립니다.
- **자동 전환**: 전원 어댑터, 배터리, 저전력 모드, 실행 중인 앱에 따라 프리셋을 바꿉니다.
- **모니터링**: 센서 목록, 실시간 온도·RPM 추이 차트, 메뉴 막대 표시(아이콘, 온도, RPM, 두 줄)
- **충돌 감지**: Macs Fan Control이 실행 중이면 알리고 그동안 설정을 적용하지 않습니다.

## 안전장치

- 팬 쓰기는 별도 권한 도우미(`FanControlHelper`, LaunchDaemon)만 합니다. 앱과는 XPC로 통신하고, 같은 팀 ID로 서명된 앱의 연결만 받습니다.
- 앱이 응답하지 않으면 도우미의 워치독이 기본 12초 후 모든 팬을 macOS 자동 제어로 되돌립니다.
- 앱을 종료하면 팬을 자동 제어로 되돌립니다(설정에서 끌 수 있음).

## 요구 사항

- macOS 26 이상, Apple Silicon
- Xcode 16 이상, [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)
- Apple Developer 서명 인증서 (권한 도우미 등록에 필요)

## 빌드

이 저장소의 서명 설정은 작성자의 팀 ID로 되어 있습니다. 직접 빌드하려면 먼저 아래 값을 본인 것으로 바꿔야 합니다. 팀 ID가 앱과 도우미에서 다르면 도우미가 앱의 연결을 거부합니다.

| 파일 | 바꿀 값 |
| --- | --- |
| `project.yml` | `DEVELOPMENT_TEAM`, 필요하면 `bundleIdPrefix`와 각 `PRODUCT_BUNDLE_IDENTIFIER` |
| `Sources/FanControlContracts/XPCProtocol.swift` | `teamIdentifier`, 번들 ID를 바꿨다면 `bundleIdentifier`·`helperMachServiceName` |
| `Resources/dev.hyd.fancontrol.helper.plist` | 번들 ID를 바꿨다면 `Label`·`MachServices`·`AssociatedBundleIdentifiers`와 파일 이름 |

```bash
./scripts/build-app.sh          # Release
./scripts/build-app.sh Debug
```

결과물은 `build/DerivedData/Build/Products/<구성>/FanControl.app`입니다. `/Applications`로 옮긴 뒤 실행하고, 설정 탭에서 도우미를 등록합니다. 등록 후 **시스템 설정 → 일반 → 로그인 항목 및 확장 프로그램**에서 허용해야 할 수 있습니다.

### 테스트

```bash
swift test
```

### 진단 도구

`FanControlProbe`는 팬 프로토콜, 팬별 RPM 범위·목표·듀티, 센서 그룹별 최고 온도를 출력합니다. 팬에 쓰지 않고 읽기만 합니다.

```bash
swift run FanControlProbe
```

## 구조

```
Sources/
  FanControlContracts/  모델, 기본 프리셋, XPC 프로토콜, UI 미리보기용 목업 서비스
  FanControlCore/       SMC·IOHID 읽기/쓰기, 센서 집계, 적응형 제어, 자동화 엔진
  FanControlHelper/     권한 도우미 (XPC 서버, 워치독)
  FanControlUI/         대시보드와 메뉴 막대 팝오버
  FanControlApp/        앱 진입점
  FanControlProbe/      읽기 전용 진단 CLI
```

설정은 `~/Library/Application Support/FanControl/config.json`에 저장됩니다.

## 기종별 참고

- `최대 냉각`과 미리보기의 최대 RPM 7826은 테스트한 기종의 값입니다.
- `Mac17,9`에서는 오른쪽 팬 목표를 1.08배로 둡니다(실측한 macOS 자동 제어의 좌우 비율 기준).
- 센서 이름 중 일부(예: `팜레스트 (추정)`)는 공개 자료 없이 붙인 추정입니다.

## 라이선스

[MIT](LICENSE)
