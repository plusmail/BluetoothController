import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../services/ble_service.dart';

const _knownNames = <String, String>{
  '00001800-0000-1000-8000-00805f9b34fb': 'Generic Access',
  '00001801-0000-1000-8000-00805f9b34fb': 'Generic Attribute',
  '0000180a-0000-1000-8000-00805f9b34fb': 'Device Information',
  '0000180f-0000-1000-8000-00805f9b34fb': 'Battery',
  '0000ffe0-0000-1000-8000-00805f9b34fb': 'HM-10 UART',
  '6e400001-b5a3-f393-e0a9-e50e24dcca9e': 'Nordic UART Service',
  '6e400002-b5a3-f393-e0a9-e50e24dcca9e': 'NUS RX (앱→장치)',
  '6e400003-b5a3-f393-e0a9-e50e24dcca9e': 'NUS TX (장치→앱)',
  '49535343-fe7d-4ae5-8fa9-9fafd205e455': 'Microchip Transparent UART',
};

/// GATT 서비스/특성 탐색 및 TX·RX 특성 수동 선택
class ServicesTab extends StatelessWidget {
  const ServicesTab({super.key});

  @override
  Widget build(BuildContext context) {
    final ble = BleService.instance;
    return ListenableBuilder(
      listenable: ble,
      builder: (context, _) {
        if (!ble.isConnected) {
          return const Center(child: Text('연결된 장치가 없습니다'));
        }
        final cs = Theme.of(context).colorScheme;
        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            Card(
              margin: const EdgeInsets.all(12),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(children: [
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.upload),
                    title: const Text('TX (앱 → 장치)'),
                    subtitle: Text(ble.txChar?.uuid.str128 ?? '선택 안 됨'),
                  ),
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.download),
                    title: const Text('RX (장치 → 앱, 알림)'),
                    subtitle: Text(ble.rxChar?.uuid.str128 ?? '선택 안 됨'),
                  ),
                  SwitchListTile(
                    dense: true,
                    secondary: const Icon(Icons.speed),
                    title: const Text('Write Without Response 우선'),
                    subtitle: const Text('빠른 전송. 데이터 유실 시 끄세요'),
                    value: ble.preferWithoutResponse,
                    onChanged: ble.setPreferWithoutResponse,
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(children: [
                      Text('MTU ${ble.mtu}  ·  패킷당 최대 ${ble.mtu - 3} B',
                          style: TextStyle(color: cs.outline)),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: () => ble.discover(),
                        icon: const Icon(Icons.refresh),
                        label: const Text('서비스 다시 검색'),
                      ),
                    ]),
                  ),
                ]),
              ),
            ),
            for (final s in ble.services) _buildService(context, ble, s),
          ],
        );
      },
    );
  }

  Widget _buildService(BuildContext context, BleService ble, BluetoothService s) {
    final id = uuid128(s.uuid);
    return ExpansionTile(
      key: PageStorageKey(id),
      initiallyExpanded: s.characteristics.contains(ble.txChar),
      title: Text(_knownNames[id] ?? '서비스'),
      subtitle: Text(s.uuid.str128, style: const TextStyle(fontSize: 11)),
      children: [for (final c in s.characteristics) _buildChar(context, ble, c)],
    );
  }

  Widget _buildChar(BuildContext context, BleService ble, BluetoothCharacteristic c) {
    final p = c.properties;
    final props = [
      if (p.read) 'READ',
      if (p.write) 'WRITE',
      if (p.writeWithoutResponse) 'WRITE_NR',
      if (p.notify) 'NOTIFY',
      if (p.indicate) 'INDICATE',
    ];
    final canWrite = p.write || p.writeWithoutResponse;
    final canNotify = p.notify || p.indicate;
    final isTx = c == ble.txChar;
    final isRx = c == ble.rxChar;
    final cs = Theme.of(context).colorScheme;

    return ListTile(
      contentPadding: const EdgeInsets.only(left: 32, right: 8),
      title: Text(
        _knownNames[uuid128(c.uuid)] ?? c.uuid.str,
        style: const TextStyle(fontSize: 14),
      ),
      subtitle: Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          for (final t in props) _Tag(t, cs.secondaryContainer),
          if (isTx) _Tag('TX 사용중', cs.primaryContainer),
          if (isRx) _Tag('RX 사용중', Colors.green.shade200),
        ],
      ),
      trailing: PopupMenuButton<String>(
        onSelected: (v) {
          switch (v) {
            case 'tx':
              ble.setTx(c);
            case 'rx':
              ble.setRx(c);
            case 'read':
              ble.readCharacteristic(c);
          }
        },
        itemBuilder: (_) => [
          PopupMenuItem(value: 'tx', enabled: canWrite, child: const Text('TX 로 사용 (쓰기)')),
          PopupMenuItem(value: 'rx', enabled: canNotify, child: const Text('RX 로 사용 (알림 구독)')),
          PopupMenuItem(value: 'read', enabled: p.read, child: const Text('값 읽기 → 터미널')),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, this.color);
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
        child: Text(text, style: const TextStyle(fontSize: 10, color: Colors.black87)),
      );
}
