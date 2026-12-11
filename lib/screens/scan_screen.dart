import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

import '../services/ble_service.dart';
import 'device_screen.dart';

/// 블루투스(BLE) 장치 검색 및 연결 화면
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  final ble = BleService.instance;
  final _subs = <StreamSubscription>[];

  List<ScanResult> _results = [];
  bool _scanning = false;
  BluetoothAdapterState _adapter = BluetoothAdapterState.unknown;
  bool _supported = true;
  bool _autoScanned = false;
  String _filter = '';
  bool _hideUnnamed = true;
  String? _connectingId;

  @override
  void initState() {
    super.initState();
    FlutterBluePlus.isSupported.then((v) {
      if (mounted) setState(() => _supported = v);
    });
    _subs.add(FlutterBluePlus.scanResults.listen(
      (r) => setState(() => _results = r),
      onError: (e) => _snack('검색 오류: ${BleService.errorText(e)}'),
    ));
    _subs.add(FlutterBluePlus.isScanning.listen((s) => setState(() => _scanning = s)));
    _subs.add(FlutterBluePlus.adapterState.listen((s) {
      setState(() => _adapter = s);
      if (s == BluetoothAdapterState.on && !_autoScanned) {
        _autoScanned = true;
        _startScan();
      }
    }));
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _requestPermissions() async {
    if (!Platform.isAndroid) return; // iOS 는 최초 사용 시 시스템이 자동으로 권한을 묻는다
    // Android 12+ : BLUETOOTH_SCAN/CONNECT, Android 11 이하 : 위치 권한 필요
    await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.locationWhenInUse,
    ].request();
  }

  Future<void> _startScan() async {
    await _requestPermissions();
    if (_adapter != BluetoothAdapterState.on) {
      _snack('블루투스를 먼저 켜주세요');
      return;
    }
    try {
      await FlutterBluePlus.startScan(timeout: const Duration(seconds: 15));
    } catch (e) {
      _snack('검색 시작 실패: ${BleService.errorText(e)}');
    }
  }

  Future<void> _stopScan() async {
    try {
      await FlutterBluePlus.stopScan();
    } catch (_) {}
  }

  Future<void> _connect(BluetoothDevice d) async {
    await _stopScan();
    setState(() => _connectingId = d.remoteId.str);
    try {
      await ble.connect(d);
      if (!mounted) return;
      _openDevice();
    } catch (e) {
      _snack('연결 실패: ${BleService.errorText(e)}');
    } finally {
      if (mounted) setState(() => _connectingId = null);
    }
  }

  void _openDevice() {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DeviceScreen()));
  }

  List<ScanResult> get _filtered {
    final f = _filter.trim().toLowerCase();
    return _results.where((r) {
      final name = _nameOf(r);
      if (_hideUnnamed && name.isEmpty) return false;
      if (f.isEmpty) return true;
      return name.toLowerCase().contains(f) || r.device.remoteId.str.toLowerCase().contains(f);
    }).toList();
  }

  static String _nameOf(ScanResult r) => r.advertisementData.advName.isNotEmpty
      ? r.advertisementData.advName
      : r.device.platformName;

  @override
  Widget build(BuildContext context) {
    final list = _filtered;
    return Scaffold(
      appBar: AppBar(
        title: const Text('블루투스 장치 검색'),
        actions: [
          if (_scanning)
            IconButton(
              tooltip: '검색 중지',
              icon: const Icon(Icons.stop_circle_outlined),
              onPressed: _stopScan,
            )
          else
            IconButton(
              tooltip: '다시 검색',
              icon: const Icon(Icons.refresh),
              onPressed: _startScan,
            ),
        ],
      ),
      body: Column(
        children: [
          if (!_supported)
            _Banner(
              icon: Icons.error_outline,
              text: '이 기기는 Bluetooth LE 를 지원하지 않습니다',
              color: Theme.of(context).colorScheme.errorContainer,
            )
          else if (_adapter != BluetoothAdapterState.on)
            _Banner(
              icon: Icons.bluetooth_disabled,
              text: _adapter == BluetoothAdapterState.unauthorized
                  ? '블루투스 권한이 없습니다. 설정에서 허용해주세요.'
                  : '블루투스가 꺼져 있습니다',
              color: Theme.of(context).colorScheme.errorContainer,
              action: Platform.isAndroid && _adapter == BluetoothAdapterState.off
                  ? TextButton(
                      onPressed: () => FlutterBluePlus.turnOn().catchError((_) {}),
                      child: const Text('켜기'),
                    )
                  : _adapter == BluetoothAdapterState.unauthorized
                      ? TextButton(onPressed: openAppSettings, child: const Text('설정'))
                      : null,
            ),
          ListenableBuilder(
            listenable: ble,
            builder: (context, _) {
              if (!ble.isConnected) return const SizedBox.shrink();
              return _Banner(
                icon: Icons.bluetooth_connected,
                text: '연결됨: ${ble.deviceName}',
                color: Theme.of(context).colorScheme.primaryContainer,
                action: Row(mainAxisSize: MainAxisSize.min, children: [
                  TextButton(onPressed: ble.disconnect, child: const Text('해제')),
                  FilledButton(onPressed: _openDevice, child: const Text('열기')),
                ]),
              );
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    decoration: const InputDecoration(
                      isDense: true,
                      prefixIcon: Icon(Icons.search),
                      hintText: '이름 / 주소 필터',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (v) => setState(() => _filter = v),
                  ),
                ),
                const SizedBox(width: 8),
                FilterChip(
                  label: const Text('이름 있는 장치만'),
                  selected: _hideUnnamed,
                  onSelected: (v) => setState(() => _hideUnnamed = v),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 4,
            child: _scanning ? const LinearProgressIndicator() : null,
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _startScan,
              child: list.isEmpty
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        const SizedBox(height: 120),
                        Icon(Icons.bluetooth_searching,
                            size: 64, color: Theme.of(context).colorScheme.outline),
                        const SizedBox(height: 12),
                        Text(
                          _scanning ? '장치를 찾는 중...' : '발견된 장치가 없습니다\n아래로 당기거나 [검색]을 눌러주세요',
                          textAlign: TextAlign.center,
                        ),
                      ],
                    )
                  : ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      itemCount: list.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (context, i) => _buildTile(list[i]),
                    ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _scanning ? _stopScan : _startScan,
        icon: Icon(_scanning ? Icons.stop : Icons.bluetooth_searching),
        label: Text(_scanning ? '중지' : '검색'),
      ),
    );
  }

  Widget _buildTile(ScanResult r) {
    final name = _nameOf(r);
    final id = r.device.remoteId.str;
    final connecting = _connectingId == id;
    final connectable = r.advertisementData.connectable;
    final hasUart = r.advertisementData.serviceUuids.any(
      (u) => knownUartProfiles.any((p) => uuid128(u) == p.service),
    );
    return ListTile(
      leading: _RssiIndicator(rssi: r.rssi),
      title: Text(name.isEmpty ? '(이름 없음)' : name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [id, if (hasUart) 'UART', if (!connectable) '연결 불가(비콘)'].join(' · '),
        style: const TextStyle(fontSize: 12),
      ),
      trailing: connecting
          ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
          : FilledButton.tonal(
              onPressed: connectable && _connectingId == null ? () => _connect(r.device) : null,
              child: const Text('연결'),
            ),
      onTap: connectable && _connectingId == null ? () => _connect(r.device) : null,
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.icon, required this.text, required this.color, this.action});
  final IconData icon;
  final String text;
  final Color color;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: color,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(children: [
        Icon(icon),
        const SizedBox(width: 12),
        Expanded(child: Text(text)),
        if (action != null) action!,
      ]),
    );
  }
}

class _RssiIndicator extends StatelessWidget {
  const _RssiIndicator({required this.rssi});
  final int rssi;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (rssi) {
      >= -60 => (Icons.signal_cellular_alt, Colors.green),
      >= -75 => (Icons.signal_cellular_alt_2_bar, Colors.orange),
      _ => (Icons.signal_cellular_alt_1_bar, Colors.red),
    };
    return SizedBox(
      width: 44,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: color, size: 20),
          Text('$rssi', style: const TextStyle(fontSize: 11)),
        ],
      ),
    );
  }
}
