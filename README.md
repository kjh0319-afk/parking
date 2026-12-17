# parking

차량 주차 위치를 층·구역·GPS·기압·사진·메모와 함께 휴대폰에 저장하는 Flutter 앱입니다.

## 고정 정보

- 표시 이름 / 프로젝트 이름: `parking`
- 조직: `com.parking`
- Android applicationId / iOS bundle ID: `com.parking.parking`
- Flutter: GitHub Actions 실행 시점 최신 stable, Dart null safety
- 상태 관리: ChangeNotifier + ListenableBuilder
- 로컬 저장: shared_preferences (기록), 앱 documents 폴더 (사진)
- Firebase는 적용하지 않았습니다. 서버 설정이나 로그인 없이 동작하며 서버로 업로드하지 않습니다.

## 사용하기

1. 층(예: B2), 구역(예: A 23번 기둥)을 입력합니다.
2. 원하면 GPS 측정, 기압 측정, 사진 촬영을 누릅니다.
3. 주차 위치 저장을 누릅니다. 기존 기록이 있으면 한 건을 덮어씁니다.
4. 저장 카드에서 지도를 열거나 주차 위치 알림을 표시합니다.
5. 기록 삭제는 확인 창을 거쳐 삭제합니다.

GPS 권한 거부, 지하 GPS 수신 실패, 기압계 없는 기기, 카메라 취소에도 수동 저장은 가능합니다. GPS와 사진은 새 저장마다 새로 선택합니다. 기압은 hPa 원시값이며 자동 층수 추정이 아닙니다. 알림은 사용자가 누르는 즉시 표시하는 로컬 알림입니다. 예약 알림/주차 자동 감지/백그라운드 추적은 없습니다.

위치는 Google Maps를 열 때 지도 서비스로 전달됩니다. GPS는 실내에서 오차가 크므로 층·기둥 번호·사진을 우선 참고하세요. 기압계 탑재 여부는 휴대폰마다 다릅니다. 앱 삭제 시 로컬 기록이 사라집니다. shared_preferences는 금융 정보처럼 손실이 절대 허용되지 않는 데이터를 위한 저장소가 아니므로 중요한 위치는 사진도 따로 보관하세요.

## PC에 Flutter 없이 빌드

이 ZIP은 Flutter 앱 소스와 **CI에서 네이티브 프로젝트를 생성하는 빌드 키트**입니다. android/ios 네이티브 폴더는 GitHub Actions에서 최신 Flutter 템플릿으로 생성합니다. 로컬 Flutter 설치가 필요하지 않습니다.

1. ZIP을 압축 해제합니다.
2. GitHub에서 새 비공개 저장소를 만듭니다.
3. `parking` 폴더 **안의 내용 전체**를 저장소 루트로 업로드합니다. 특히 `.github/workflows/build.yml`을 빠뜨리지 마세요. 웹 업로드에서 숨김 폴더가 누락되면 `Add file → Create new file`에서 `.github/workflows/build.yml`을 만들고 같은 파일 내용을 붙여 넣으세요.
4. `Actions → Build parking APK and unsigned IPA`에서 실행 결과를 확인합니다. push 시 자동 실행되며 `Run workflow` 수동 실행도 가능합니다.
5. 성공한 실행의 Artifacts에서 `parking-android-apk`, `parking-ios-unsigned`를 다운로드합니다.
6. Android ZIP 안 `app-release.apk`를 휴대폰으로 옮겨 설치합니다. 설치 출처 허용은 휴대폰에서 직접 설정합니다.

한 워크플로 안에서 Ubuntu Android / macOS iOS 작업을 병렬 실행합니다. 비공개 저장소의 Actions 사용량 및 macOS 실행 비용은 본인 GitHub 요금제에 따릅니다. 저장소가 연결되지 않아 이 전달본의 실제 Actions 빌드는 아직 실행하지 않았습니다. 코드 생성 스크립트의 구성 검증과 정적 검토를 했으며, Flutter 분석/테스트/플랫폼 컴파일 결과는 첫 Actions 실행에서 확인해야 합니다.

## Android 서명

기본 APK는 Flutter가 제공하는 디버그 키로 서명한 release 모드 테스트용 APK입니다. 실행마다 키가 달라질 수 있어 기존 설치 위에 업데이트가 안 될 수 있습니다. 삭제 후 재설치하면 로컬 주차 데이터가 사라집니다.

동일 키로 업데이트하려면 GitHub 저장소 Settings → Secrets and variables → Actions에 다음 4개를 등록하세요.

- `KEYSTORE_BASE64`: 본인 JKS 키 파일의 base64 값
- `KEYSTORE_PASSWORD`: 키 저장소 비밀번호
- `KEY_ALIAS`: 키 이름
- `KEY_PASSWORD`: 키 비밀번호

이 비밀키는 소스/아티팩트에 포함하지 않으며 runner 임시 경로에만 복원됩니다. 키를 잃으면 같은 앱으로 업데이트할 수 없으므로 별도 안전 보관이 필요합니다. Play Store 제출용 AAB는 이 워크플로의 기본 출력이 아닙니다.

## iOS

`flutter build ios --release --no-codesign`으로 Runner.app를 생성하고 `Payload/Runner.app` 구조로 ZIP하여 `parking-unsigned.ipa`를 만듭니다. **서명 없는 IPA는 아이폰에 바로 설치되지 않습니다.** 설치/배포하려면 Apple 인증서·프로비저닝으로 별도 서명해야 합니다.

빌드 중 Info.plist에 위치/카메라/사진/동작 센서 사용 목적을 자동 주입합니다. 알림 권한은 UNUserNotificationCenter 런타임 요청으로 처리하며 임의의 Info.plist 알림 권한 키를 넣지 않습니다. iOS 사용 목적 문자열은 해당 기능에 접근하기 전에 필요하며 누락이 언제나 앱 시작 즉시 종료를 의미하는 것은 아닙니다.

## Android 권한 / 릴리스

- 위치: ACCESS_COARSE_LOCATION, ACCESS_FINE_LOCATION 및 실행 시 요청
- 알림: POST_NOTIFICATIONS 및 Android 13 이상 실행 시 요청
- 사진: image_picker 외부 카메라 인텐트 사용. 광범위한 저장소/사진 접근 권한 없이 앱 내부에 복사
- 카메라와 기압계는 optional hardware로 선언
- 백그라운드 위치 및 정확한 알람 권한 미사용
- WorkManager/home_widget 미사용. proguard-rules.pro를 포함·연결하며 현재 릴리스 난독화/리소스 축소는 비활성화

기압과 즉시 알림은 네이티브 플랫폼 채널로 구현합니다. 최신 알림 플러그인의 Android Gradle 버전 강제를 피하고 시스템 API를 사용합니다.

## 구조

- lib/main.dart: 화면, 상태, 기록 모델, 로컬 저장, 센서/GPS/카메라 연동
- native/MainActivity.kt: Android 기압·알림
- native/DeviceBridge.swift: iOS 기압·알림
- tool/configure.py: 플랫폼 권한/식별자/아이콘/서명 자동 설정
- test/parking_test.dart: 기록 직렬화, 복원, 쓰기 실패, 손상 데이터 처리 테스트
- .github/workflows/build.yml: Flutter stable 설치, 플랫폼 생성, 분석/테스트, APK+IPA 빌드

의존 패키지와 Flutter stable은 시간이 지나면 바뀔 수 있습니다. 첫 성공 빌드의 메타데이터(pubspec.lock)를 참고해 버전을 고정하면 재현성이 향상됩니다. Flutter 템플릿의 예상 구조가 바뀌면 configure.py가 빌드를 실패시켜 잘못된 권한이나 식별자로 빌드되는 일을 방지합니다.
