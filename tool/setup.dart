// Android / iOS 플랫폼 폴더를 생성하고 블루투스 권한을 자동으로 추가하는 스크립트.
// 프로젝트 루트에서 실행:  dart run tool/setup.dart
import 'dart:io';

Future<void> main() async {
  if (!File('pubspec.yaml').existsSync()) {
    stderr.writeln('프로젝트 루트(pubspec.yaml 위치)에서 실행하세요.');
    exit(1);
  }

  if (!Directory('android').existsSync() || !Directory('ios').existsSync()) {
    print('▶ flutter create (android, ios 폴더 생성)');
    final p = await Process.start(
      'flutter',
      ['create', '--org', 'com.example', '--project-name', 'bt_controller', '--platforms=android,ios', '.'],
      runInShell: true,
      mode: ProcessStartMode.inheritStdio,
    );
    if (await p.exitCode != 0) exit(1);
  }

  // flutter create 가 만든 기본 카운터 앱 테스트는 이 앱과 맞지 않으므로 삭제
  final widgetTest = File('test/widget_test.dart');
  if (widgetTest.existsSync() && widgetTest.readAsStringSync().contains('MyApp')) {
    widgetTest.deleteSync();
  }

  _patchAndroid();
  _patchIos();

  print('▶ flutter pub get');
  final p = await Process.start('flutter', ['pub', 'get'], runInShell: true, mode: ProcessStartMode.inheritStdio);
  exit(await p.exitCode);
}

void _patchAndroid() {
  final f = File('android/app/src/main/AndroidManifest.xml');
  var xml = f.readAsStringSync();
  if (xml.contains('BLUETOOTH_SCAN')) {
    print('✔ AndroidManifest.xml 권한 이미 있음');
    return;
  }
  const perms = '''
    <!-- Bluetooth LE (Android 12+) -->
    <uses-permission android:name="android.permission.BLUETOOTH_SCAN" android:usesPermissionFlags="neverForLocation" />
    <uses-permission android:name="android.permission.BLUETOOTH_CONNECT" />
    <!-- Android 11 이하 -->
    <uses-permission android:name="android.permission.BLUETOOTH" android:maxSdkVersion="30" />
    <uses-permission android:name="android.permission.BLUETOOTH_ADMIN" android:maxSdkVersion="30" />
    <uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" android:maxSdkVersion="30" />
    <uses-feature android:name="android.hardware.bluetooth_le" android:required="true" />

''';
  final idx = xml.indexOf('<application');
  // '<application' 앞 들여쓰기는 그대로 두고, 권한 블록 뒤에 같은 들여쓰기를 붙인다
  xml = xml.replaceRange(idx, idx, '${perms.trimLeft()}    ');
  f.writeAsStringSync(xml);
  print('✔ AndroidManifest.xml 블루투스 권한 추가');
}

void _patchIos() {
  final f = File('ios/Runner/Info.plist');
  var plist = f.readAsStringSync();
  if (plist.contains('NSBluetoothAlwaysUsageDescription')) {
    print('✔ Info.plist 블루투스 설명 이미 있음');
    return;
  }
  const keys = '''
	<key>NSBluetoothAlwaysUsageDescription</key>
	<string>블루투스 장치를 검색하고 연결하여 데이터를 주고받기 위해 사용합니다.</string>
	<key>NSBluetoothPeripheralUsageDescription</key>
	<string>블루투스 장치를 검색하고 연결하여 데이터를 주고받기 위해 사용합니다.</string>
''';
  final idx = plist.lastIndexOf('</dict>');
  plist = plist.replaceRange(idx, idx, keys);
  f.writeAsStringSync(plist);
  print('✔ Info.plist 블루투스 사용 설명 추가');
}
