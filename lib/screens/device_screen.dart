import 'package:flutter/material.dart';

import '../services/ble_service.dart';
import 'control_tab.dart';
import 'services_tab.dart';
import 'terminal_tab.dart';

/// 연결된 장치 화면: 터미널 / 컨트롤 / 서비스 탭
class DeviceScreen extends StatefulWidget {
  const DeviceScreen({super.key});

  @override
  State<DeviceScreen> createState() => _DeviceScreenState();
}

class _DeviceScreenState extends State<DeviceScreen> {
  final ble = BleService.instance;
  int _tab = 0;

  Future<void> _reconnect() async {
    try {
      await ble.reconnect();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('재연결 실패: ${BleService.errorText(e)}')));
    }
  }

  Future<void> _onBack() async {
    if (!ble.isConnected && !ble.connecting) {
      Navigator.of(context).pop();
      return;
    }
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('나가기'),
        content: const Text('장치 연결을 해제하고 나갈까요?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('취소')),
          TextButton(onPressed: () => Navigator.pop(ctx, 'keep'), child: const Text('연결 유지')),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'disconnect'), child: const Text('연결 해제')),
        ],
      ),
    );
    if (result == null || !mounted) return;
    if (result == 'disconnect') await ble.disconnect();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: Scaffold(
        appBar: AppBar(
          title: ListenableBuilder(
            listenable: ble,
            builder: (context, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(ble.deviceName, maxLines: 1, overflow: TextOverflow.ellipsis),
                Text(
                  ble.connecting
                      ? '연결 중...'
                      : ble.isConnected
                          ? '연결됨 · MTU ${ble.mtu}${ble.profileName != null ? ' · ${ble.profileName}' : ''}'
                          : '연결 끊김',
                  style: Theme.of(context).textTheme.bodySmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          actions: [
            ListenableBuilder(
              listenable: ble,
              builder: (context, _) {
                if (ble.connecting) {
                  return const Padding(
                    padding: EdgeInsets.all(16),
                    child: SizedBox(
                        width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                  );
                }
                return ble.isConnected
                    ? IconButton(
                        tooltip: '연결 해제',
                        icon: const Icon(Icons.link_off),
                        onPressed: ble.disconnect,
                      )
                    : IconButton(
                        tooltip: '재연결',
                        icon: const Icon(Icons.link),
                        onPressed: _reconnect,
                      );
              },
            ),
          ],
        ),
        body: Column(
          children: [
            ListenableBuilder(
              listenable: ble,
              builder: (context, _) {
                if (ble.isConnected || ble.connecting) return const SizedBox.shrink();
                return MaterialBanner(
                  content: const Text('장치와 연결되어 있지 않습니다'),
                  leading: const Icon(Icons.bluetooth_disabled),
                  actions: [TextButton(onPressed: _reconnect, child: const Text('재연결'))],
                );
              },
            ),
            Expanded(
              child: IndexedStack(
                index: _tab,
                children: const [TerminalTab(), ControlTab(), ServicesTab()],
              ),
            ),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.terminal), label: '터미널'),
            NavigationDestination(icon: Icon(Icons.gamepad_outlined), label: '컨트롤'),
            NavigationDestination(icon: Icon(Icons.account_tree_outlined), label: '서비스'),
          ],
        ),
      ),
    );
  }
}
