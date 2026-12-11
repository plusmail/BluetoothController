import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../models/log_entry.dart';

/// 널리 쓰이는 BLE 시리얼(UART) 프로파일. 연결 시 자동으로 TX/RX 특성을 찾는다.
class UartProfile {
  const UartProfile(this.name, this.service, this.tx, this.rx);
  final String name;
  final String service;
  final String tx; // 앱 -> 장치 (write)
  final String rx; // 장치 -> 앱 (notify)
}

const knownUartProfiles = [
  UartProfile(
    'Nordic UART (NUS)',
    '6e400001-b5a3-f393-e0a9-e50e24dcca9e',
    '6e400002-b5a3-f393-e0a9-e50e24dcca9e',
    '6e400003-b5a3-f393-e0a9-e50e24dcca9e',
  ),
  UartProfile(
    'HM-10 / HC-08 / JDY (FFE0)',
    '0000ffe0-0000-1000-8000-00805f9b34fb',
    '0000ffe1-0000-1000-8000-00805f9b34fb',
    '0000ffe1-0000-1000-8000-00805f9b34fb',
  ),
  UartProfile(
    'Microchip Transparent UART',
    '49535343-fe7d-4ae5-8fa9-9fafd205e455',
    '49535343-8841-43f4-a8d4-ecbe34729bb3',
    '49535343-1e4d-4bd9-ba61-23c647249616',
  ),
];

const _genericServicePrefixes = ['00001800-', '00001801-', '0000180a-'];

String uuid128(Guid g) => g.str128.toLowerCase();

/// BLE 연결 상태, TX/RX 특성, 송수신 로그를 관리하는 싱글톤
class BleService extends ChangeNotifier {
  BleService._();
  static final instance = BleService._();

  static const maxLogs = 3000;

  BluetoothDevice? device;
  BluetoothConnectionState connectionState = BluetoothConnectionState.disconnected;
  bool connecting = false;
  List<BluetoothService> services = [];
  BluetoothCharacteristic? txChar;
  BluetoothCharacteristic? rxChar;
  String? profileName;

  /// 특성이 둘 다 지원하면 Write Without Response(빠름)를 우선 사용
  bool preferWithoutResponse = true;

  final List<LogEntry> logs = [];
  int txBytes = 0;
  int rxBytes = 0;

  StreamSubscription<BluetoothConnectionState>? _connSub;
  StreamSubscription<List<int>>? _rxSub;
  Future<void> _sendChain = Future.value();
  bool _userDisconnect = false;

  bool get isConnected => connectionState == BluetoothConnectionState.connected;
  bool get canSend => isConnected && txChar != null;
  int get mtu => device?.mtuNow ?? 23;
  String get deviceName => device == null ? '' : displayName(device!);

  static String displayName(BluetoothDevice d) {
    final n = d.platformName.isNotEmpty ? d.platformName : d.advName;
    return n.isNotEmpty ? n : d.remoteId.str;
  }

  // ───────────────────────── 로그 ─────────────────────────

  void log(LogDir dir, {List<int> data = const [], String? message}) {
    logs.add(LogEntry(dir, data: List.unmodifiable(data), message: message));
    if (logs.length > maxLogs) logs.removeRange(0, logs.length - maxLogs);
    notifyListeners();
  }

  void clearLogs() {
    logs.clear();
    txBytes = 0;
    rxBytes = 0;
    notifyListeners();
  }

  // ───────────────────────── 연결 / 해제 ─────────────────────────

  Future<void> connect(BluetoothDevice d) async {
    if (device != null && device!.remoteId != d.remoteId && isConnected) {
      await disconnect();
    }
    device = d;
    connecting = true;
    _userDisconnect = false;
    notifyListeners();

    await _connSub?.cancel();
    _connSub = d.connectionState.listen(_onConnectionState);

    try {
      log(LogDir.info, message: '${displayName(d)} (${d.remoteId.str}) 연결 중...');
      await d.connect(timeout: const Duration(seconds: 15), autoConnect: false);
      await discover();
      log(LogDir.info, message: '연결됨 · MTU $mtu');
    } catch (e) {
      log(LogDir.error, message: '연결 실패: ${errorText(e)}');
      rethrow;
    } finally {
      connecting = false;
      notifyListeners();
    }
  }

  Future<void> reconnect() async {
    final d = device;
    if (d != null && !connecting) await connect(d);
  }

  Future<void> disconnect() async {
    final d = device;
    if (d == null) return;
    _userDisconnect = true;
    try {
      await d.disconnect();
    } catch (e) {
      log(LogDir.error, message: '연결 해제 실패: ${errorText(e)}');
    }
  }

  void _onConnectionState(BluetoothConnectionState s) {
    final wasConnected = isConnected;
    connectionState = s;
    if (s == BluetoothConnectionState.disconnected && wasConnected) {
      _rxSub?.cancel();
      _rxSub = null;
      services = [];
      txChar = null;
      rxChar = null;
      profileName = null;
      if (_userDisconnect) {
        log(LogDir.info, message: '연결 해제됨');
      } else {
        log(LogDir.error, message: '연결이 끊어졌습니다 (장치 전원/거리 확인)');
      }
    }
    notifyListeners();
  }

  // ───────────────────────── 서비스 / 특성 ─────────────────────────

  Future<void> discover() async {
    final d = device;
    if (d == null || !d.isConnected) return;
    services = await d.discoverServices();
    await _autoSelect();
    notifyListeners();
  }

  Future<void> _autoSelect() async {
    BluetoothCharacteristic? find(String svc, String chr) {
      for (final s in services) {
        if (uuid128(s.uuid) != svc) continue;
        for (final c in s.characteristics) {
          if (uuid128(c.uuid) == chr) return c;
        }
      }
      return null;
    }

    for (final p in knownUartProfiles) {
      final tx = find(p.service, p.tx);
      if (tx == null) continue;
      final rx = find(p.service, p.rx);
      profileName = p.name;
      setTx(tx);
      if (rx != null) await setRx(rx);
      log(LogDir.info, message: 'UART 프로파일 자동 감지: ${p.name}');
      return;
    }

    // 알려진 프로파일이 없으면: 첫 번째 쓰기 가능 특성 / 알림 가능 특성
    BluetoothCharacteristic? tx;
    BluetoothCharacteristic? rx;
    for (final s in services) {
      final id = uuid128(s.uuid);
      if (_genericServicePrefixes.any(id.startsWith)) continue;
      for (final c in s.characteristics) {
        final p = c.properties;
        if (tx == null && (p.write || p.writeWithoutResponse)) tx = c;
        if (rx == null && (p.notify || p.indicate)) rx = c;
      }
    }
    profileName = null;
    if (tx != null) setTx(tx);
    if (rx != null) await setRx(rx);
    log(
      LogDir.info,
      message: tx == null
          ? '쓰기 가능한 특성을 찾지 못했습니다. [서비스] 탭에서 직접 선택하세요.'
          : '알 수 없는 프로파일 – 첫 번째 쓰기/알림 특성을 사용합니다. 필요하면 [서비스] 탭에서 변경하세요.',
    );
  }

  void setTx(BluetoothCharacteristic c) {
    txChar = c;
    log(LogDir.info, message: 'TX 특성: ${c.uuid.str}');
  }

  Future<void> setRx(BluetoothCharacteristic c) async {
    final old = rxChar;
    await _rxSub?.cancel();
    if (old != null && old != c && isConnected) {
      try {
        await old.setNotifyValue(false);
      } catch (_) {}
    }
    rxChar = c;
    _rxSub = c.onValueReceived.listen((v) {
      rxBytes += v.length;
      log(LogDir.rx, data: v);
    });
    try {
      if (!c.isNotifying) await c.setNotifyValue(true);
      log(LogDir.info, message: 'RX 특성(알림 구독): ${c.uuid.str}');
    } catch (e) {
      log(LogDir.error, message: '알림 구독 실패: ${errorText(e)}');
    }
    notifyListeners();
  }

  Future<void> readCharacteristic(BluetoothCharacteristic c) async {
    try {
      final v = await c.read();
      // rxChar 는 onValueReceived 로 이미 RX 로그가 남으므로 중복 기록하지 않음
      if (c != rxChar) log(LogDir.rx, data: v, message: 'READ ${c.uuid.str}: ');
    } catch (e) {
      log(LogDir.error, message: '읽기 실패: ${errorText(e)}');
    }
  }

  void setPreferWithoutResponse(bool v) {
    preferWithoutResponse = v;
    notifyListeners();
  }

  // ───────────────────────── 전송 ─────────────────────────

  /// 데이터를 순서대로 전송 (MTU 크기로 자동 분할). 성공 여부 반환.
  Future<bool> send(List<int> data) {
    final result = _sendChain.then((_) => _doSend(data));
    _sendChain = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<bool> _doSend(List<int> data) async {
    final c = txChar;
    if (!isConnected || c == null) {
      log(LogDir.error, message: '전송 불가: 연결되지 않았거나 TX 특성이 없습니다');
      return false;
    }
    if (data.isEmpty) return false;

    final p = c.properties;
    final withoutResponse = p.writeWithoutResponse && (preferWithoutResponse || !p.write);
    final chunk = min(512, max(20, mtu - 3));
    try {
      for (var i = 0; i < data.length; i += chunk) {
        await c.write(
          data.sublist(i, min(i + chunk, data.length)),
          withoutResponse: withoutResponse,
        );
      }
      txBytes += data.length;
      log(LogDir.tx, data: data);
      return true;
    } catch (e) {
      log(LogDir.error, message: '전송 실패: ${errorText(e)}');
      return false;
    }
  }

  static String errorText(Object e) {
    if (e is FlutterBluePlusException) return e.description ?? e.toString();
    return e.toString();
  }
}
