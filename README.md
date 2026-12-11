# BT 컨트롤러 (Android / iOS)

Flutter로 만든 **Bluetooth LE 장치 제어 앱**입니다. 코드 하나로 Android와 iPhone에서 함께 동작합니다.

| 기능 | 내용 |
|---|---|
| **검색 / 연결 / 해제** | BLE 장치 검색(RSSI 신호 세기 표시, 이름/주소 필터), 연결, 연결 해제, 재연결, 끊김 감지 |
| **터미널** | 텍스트·HEX 전송, 줄바꿈 선택(없음/CR/LF/CR+LF), 이스케이프(`\n \r \t \0 \xHH`), 수신 화면을 TEXT/HEX/둘 다로 표시, 시간 표시, 반복 전송(ms 간격), 전송 기록, 송수신 바이트 수, 로그 복사 |
| **컨트롤 패널** | 직접 만드는 **버튼**(누를 때/뗄 때 각각 전송), **토글**(ON/OFF 전송), **슬라이더**(`P{v}`처럼 값 치환), 색상, 순서 변경, 자동 저장, 클립보드로 레이아웃 내보내기/가져오기 |
| **서비스** | GATT 서비스·특성 목록, TX/RX 특성 직접 지정, 값 읽기, Write Without Response 설정, MTU 표시 |

연결하면 많이 쓰는 BLE UART 모듈을 자동으로 인식하고 TX/RX 특성을 잡아줍니다.
- Nordic UART Service (nRF52, ESP32 예제 등)
- HM-10 / HC-08 / JDY-08 / AT-09 (서비스 `FFE0` / 특성 `FFE1`)
- Microchip Transparent UART (RN4870, BM70 등)

목록에 없는 장치는 첫 번째 쓰기 가능 특성과 첫 번째 알림 특성을 고릅니다. 다른 특성을 쓰려면 **[서비스] 탭**에서 바꾸면 됩니다.

> ⚠️ **iPhone에서는 클래식 블루투스(SPP)를 쓸 수 없습니다.**
> HC-05, HC-06 같은 클래식 SPP 모듈은 iOS가 일반 앱에 열어주지 않기 때문입니다. Android와 iPhone을 모두 지원하려면
> **BLE 모듈**(HM-10, ESP32, nRF52 등)을 사용하세요.

---

## 1. 준비

- Flutter SDK 3.24 이상 ([설치 안내](https://docs.flutter.dev/get-started/install))
- Android: Android Studio (Android SDK)
- iOS: macOS + Xcode + CocoaPods

## 2. 프로젝트 설정 (처음 한 번만)

이 저장소에는 앱 소스(`lib/`)만 있습니다. 아래 명령을 실행하면 `android/`, `ios/` 폴더가 생성되고 블루투스 권한도 자동으로 추가됩니다.

```bash
cd BluetoothController
dart run tool/setup.dart
```

스크립트가 하는 일:
1. `flutter create --platforms=android,ios .` 를 실행합니다.
2. `android/app/src/main/AndroidManifest.xml`에 `BLUETOOTH_SCAN`, `BLUETOOTH_CONNECT` 권한과 Android 11 이하용 위치 권한을 추가합니다.
3. `ios/Runner/Info.plist`에 `NSBluetoothAlwaysUsageDescription`(블루투스 사용 설명)을 추가합니다.
4. `flutter pub get` 을 실행합니다.

> 패키지 이름(`com.example.bt_controller`)을 바꾸려면 `tool/setup.dart`의 `--org` 값을 고치고 실행하세요.

## 3. 실행

```bash
flutter devices          # 연결된 폰 확인
flutter run              # 디버그 실행
flutter build apk        # Android APK → build/app/outputs/flutter-apk/
flutter build ipa        # iOS (Xcode에서 서명 팀 지정 필요)
```

> 블루투스는 **에뮬레이터나 시뮬레이터에서 동작하지 않습니다.** 실제 폰으로 테스트하세요.
> iOS는 처음 실행할 때 Xcode에서 `ios/Runner.xcworkspace`를 열고 *Signing & Capabilities* > Team을 지정해야 합니다.

## 4. 사용법

1. **검색 화면**: 앱을 열면 자동으로 15초 동안 검색합니다. 아래로 당기거나 [검색]을 누르면 다시 검색합니다. 원하는 장치에서 [연결]을 누르세요.
2. **터미널 탭**
   - `형식`: 텍스트 또는 HEX(`01 02 FF`, `0x01,0x02`, `0102FF` 모두 입력 가능)
   - `끝`: 전송할 때 끝에 붙일 줄바꿈. Arduino에서 `readStringUntil('\n')`을 쓰면 **LF**를 고르세요.
   - `반복 시작`: 입력한 데이터를 정해진 간격(ms)으로 계속 보냅니다(부하·안정성 테스트).
   - 로그 한 줄을 길게 누르면 복사되고, 상단 아이콘을 누르면 전체 로그가 복사됩니다.
3. **컨트롤 탭**: [편집]에서 버튼·토글·슬라이더를 추가하거나 수정하고 순서를 바꿀 수 있습니다(길게 눌러 끌기). 바꾼 내용은 자동으로 저장됩니다.
   - 버튼의 "뗄 때 전송"에 정지 명령(예: `S`)을 넣으면 RC카처럼 **누르고 있는 동안만** 동작하게 할 수 있습니다.
   - 슬라이더는 `{v}` 자리에 현재 값이 들어갑니다. 예: `P{v}` → `P128`. HEX 형식에서는 16진수(`A0 {v}` → `A0 80`)로 바뀝니다.
4. **서비스 탭**: 자동으로 잡힌 TX/RX가 맞지 않으면 특성 오른쪽 메뉴(⋮)에서 직접 지정하세요.

## 5. 테스트용 펌웨어 (ESP32)

[firmware/esp32_ble_uart/esp32_ble_uart.ino](firmware/esp32_ble_uart/esp32_ble_uart.ino)를 Arduino IDE로 ESP32에 올리면 **ESP32-BLE-UART**라는 이름으로 검색됩니다.
이 펌웨어는 컨트롤 탭 기본 레이아웃의 명령(`1`/`0` LED, `R1`/`R0` 릴레이, `P0~255` PWM, `F B L R S` 이동)을 처리합니다. 그 밖의 데이터를 받으면 `ECHO:`를 붙여 되돌려 보내므로, 터미널 송수신 테스트를 바로 해볼 수 있습니다.

## 6. 프로젝트 구조

```
lib/
├── main.dart                    앱 진입점, 테마
├── services/ble_service.dart    BLE 연결·TX/RX 자동 감지·MTU 분할 전송·로그 (싱글톤)
├── models/
│   ├── control_item.dart        버튼/토글/슬라이더 모델, 저장(SharedPreferences), 기본 레이아웃
│   └── log_entry.dart           송수신 로그 항목
├── utils/codec.dart             텍스트/HEX/이스케이프 ↔ 바이트 변환
└── screens/
    ├── scan_screen.dart         검색·연결 화면
    ├── device_screen.dart       연결된 장치 (하단 탭: 터미널/컨트롤/서비스)
    ├── terminal_tab.dart        터미널
    ├── control_tab.dart         컨트롤 패널
    ├── control_item_editor.dart 컨트롤 추가/수정
    └── services_tab.dart        GATT 서비스/특성 탐색
tool/setup.dart                  플랫폼 폴더 생성 + 권한 추가 스크립트
test/codec_test.dart             변환 로직 단위 테스트 (flutter test)
firmware/esp32_ble_uart/         ESP32 테스트 펌웨어
```

## 참고

- BLE 라이브러리 [flutter_blue_plus](https://pub.dev/packages/flutter_blue_plus)는 API가 바뀐 1.35 이후 버전을 피하려고 `1.34.5`로 고정했습니다. 이 라이브러리의 라이선스 조건(상업적 사용 등)은 pub.dev 페이지에서 확인하세요.
- 보내는 데이터가 `MTU - 3` 바이트보다 길면 자동으로 나눠서 보냅니다. Android는 연결할 때 MTU 512를 요청하고, iOS는 시스템이 자동으로 정합니다.
