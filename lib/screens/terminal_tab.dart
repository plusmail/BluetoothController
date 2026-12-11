import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/log_entry.dart';
import '../services/ble_service.dart';
import '../utils/codec.dart';

enum DisplayMode { text, hex, both }

const _mono = TextStyle(fontFamily: 'monospace', fontFamilyFallback: ['Menlo', 'Courier'], fontSize: 13);

/// 터미널: 텍스트/HEX 송수신, 줄바꿈 선택, 반복 전송, 히스토리
class TerminalTab extends StatefulWidget {
  const TerminalTab({super.key});

  @override
  State<TerminalTab> createState() => _TerminalTabState();
}

class _TerminalTabState extends State<TerminalTab> {
  final ble = BleService.instance;
  final _input = TextEditingController();
  final _intervalCtrl = TextEditingController(text: '1000');
  final _scroll = ScrollController();
  final _focus = FocusNode();

  DataFormat _format = DataFormat.text;
  LineEnding _ending = LineEnding.lf;
  DisplayMode _display = DisplayMode.text;
  bool _showTime = true;
  bool _autoScroll = true;
  bool _clearAfterSend = true;
  final List<String> _history = [];

  Timer? _repeatTimer;
  bool _repeatBusy = false;
  int _repeatCount = 0;

  @override
  void initState() {
    super.initState();
    ble.addListener(_onBleChanged);
  }

  @override
  void dispose() {
    ble.removeListener(_onBleChanged);
    _repeatTimer?.cancel();
    _input.dispose();
    _intervalCtrl.dispose();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onBleChanged() {
    if (_repeatTimer != null && !ble.canSend) _stopRepeat();
    if (_autoScroll) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
      });
    }
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 2)));
  }

  List<int>? _encodeInput() {
    try {
      final bytes = Codec.encode(_input.text, _format, _ending);
      if (bytes.isEmpty) {
        _snack('보낼 데이터가 없습니다');
        return null;
      }
      return bytes;
    } on FormatException catch (e) {
      _snack(e.message);
      return null;
    }
  }

  Future<void> _send() async {
    final bytes = _encodeInput();
    if (bytes == null) return;
    final text = _input.text;
    final ok = await ble.send(bytes);
    if (!ok) return;
    if (text.isNotEmpty) {
      _history
        ..remove(text)
        ..insert(0, text);
      if (_history.length > 30) _history.removeLast();
    }
    if (_clearAfterSend && _repeatTimer == null) _input.clear();
    _focus.requestFocus();
  }

  void _toggleRepeat() {
    if (_repeatTimer != null) {
      _stopRepeat();
      return;
    }
    if (!ble.canSend) {
      _snack('장치가 연결되어 있지 않습니다');
      return;
    }
    final ms = int.tryParse(_intervalCtrl.text) ?? 0;
    if (ms < 20) {
      _snack('반복 간격은 20ms 이상이어야 합니다');
      return;
    }
    final bytes = _encodeInput();
    if (bytes == null) return;
    setState(() => _repeatCount = 0);
    _repeatTimer = Timer.periodic(Duration(milliseconds: ms), (_) async {
      if (_repeatBusy) return; // 이전 전송이 아직 진행 중이면 건너뜀
      _repeatBusy = true;
      final ok = await ble.send(bytes);
      _repeatBusy = false;
      if (!mounted) return;
      if (ok) {
        setState(() => _repeatCount++);
      } else {
        _stopRepeat();
      }
    });
    setState(() {});
  }

  void _stopRepeat() {
    _repeatTimer?.cancel();
    _repeatTimer = null;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      children: [
        _buildToolbar(cs),
        const Divider(height: 1),
        Expanded(
          child: Container(
            color: cs.surfaceContainerLowest,
            child: ListenableBuilder(
              listenable: ble,
              builder: (context, _) {
                final logs = ble.logs;
                if (logs.isEmpty) {
                  return Center(
                    child: Text('송수신 로그가 여기에 표시됩니다', style: TextStyle(color: cs.outline)),
                  );
                }
                return ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  itemCount: logs.length,
                  itemBuilder: (context, i) => _buildLogLine(logs[i], cs),
                );
              },
            ),
          ),
        ),
        const Divider(height: 1),
        _buildSendOptions(),
        _buildInputRow(cs),
      ],
    );
  }

  Widget _buildToolbar(ColorScheme cs) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          SegmentedButton<DisplayMode>(
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: DisplayMode.text, label: Text('TEXT')),
              ButtonSegment(value: DisplayMode.hex, label: Text('HEX')),
              ButtonSegment(value: DisplayMode.both, label: Text('둘다')),
            ],
            selected: {_display},
            onSelectionChanged: (s) => setState(() => _display = s.first),
          ),
          IconButton(
            tooltip: '시간 표시',
            isSelected: _showTime,
            icon: const Icon(Icons.schedule),
            onPressed: () => setState(() => _showTime = !_showTime),
          ),
          IconButton(
            tooltip: '자동 스크롤',
            isSelected: _autoScroll,
            icon: const Icon(Icons.vertical_align_bottom),
            onPressed: () => setState(() => _autoScroll = !_autoScroll),
          ),
          IconButton(
            tooltip: '로그 전체 복사',
            icon: const Icon(Icons.copy_all),
            onPressed: () {
              final text = ble.logs.map(_plainLine).join('\n');
              Clipboard.setData(ClipboardData(text: text));
              _snack('로그를 클립보드에 복사했습니다');
            },
          ),
          IconButton(
            tooltip: '로그 지우기',
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: ble.clearLogs,
          ),
          const SizedBox(width: 8),
          ListenableBuilder(
            listenable: ble,
            builder: (context, _) => Text(
              'TX ${ble.txBytes} B\nRX ${ble.rxBytes} B',
              style: _mono.copyWith(fontSize: 11, color: cs.outline),
            ),
          ),
        ],
      ),
    );
  }

  String _dataText(List<int> data) => switch (_display) {
        DisplayMode.text => Codec.toDisplayText(data),
        DisplayMode.hex => Codec.toHex(data),
        DisplayMode.both => '${Codec.toDisplayText(data)}\n${Codec.toHex(data)}',
      };

  String _plainLine(LogEntry e) {
    final tag = e.dir.name.toUpperCase();
    final body = '${e.message ?? ''}${e.data.isNotEmpty ? _dataText(e.data) : ''}';
    return '${_showTime ? '${e.timeLabel} ' : ''}$tag $body';
  }

  Widget _buildLogLine(LogEntry e, ColorScheme cs) {
    final (tag, color) = switch (e.dir) {
      LogDir.tx => ('TX →', cs.primary),
      LogDir.rx => ('RX ←', Colors.green.shade600),
      LogDir.info => ('INFO', cs.outline),
      LogDir.error => ('ERR ', cs.error),
    };
    final isData = e.dir == LogDir.tx || e.dir == LogDir.rx;
    return InkWell(
      onLongPress: () {
        Clipboard.setData(ClipboardData(text: _plainLine(e)));
        _snack('복사했습니다');
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        child: Text.rich(
          TextSpan(style: _mono, children: [
            if (_showTime)
              TextSpan(text: '${e.timeLabel} ', style: TextStyle(color: cs.outline, fontSize: 11)),
            TextSpan(text: '$tag ', style: TextStyle(color: color, fontWeight: FontWeight.bold)),
            if (e.message != null)
              TextSpan(text: e.message, style: TextStyle(color: isData ? null : color)),
            if (e.data.isNotEmpty) TextSpan(text: _dataText(e.data)),
          ]),
        ),
      ),
    );
  }

  Widget _buildSendOptions() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _OptionMenu<DataFormat>(
              icon: Icons.data_object,
              label: '형식: ${_format.label}',
              values: DataFormat.values,
              labelOf: (v) => v.label,
              onSelected: (v) => setState(() => _format = v),
            ),
            const SizedBox(width: 6),
            _OptionMenu<LineEnding>(
              icon: Icons.keyboard_return,
              label: '끝: ${_ending.label}',
              values: LineEnding.values,
              labelOf: (v) => v.label,
              onSelected: (v) => setState(() => _ending = v),
            ),
            const SizedBox(width: 6),
            FilterChip(
              label: const Text('전송 후 지우기'),
              selected: _clearAfterSend,
              onSelected: (v) => setState(() => _clearAfterSend = v),
            ),
            const SizedBox(width: 12),
            const Icon(Icons.repeat, size: 18),
            const SizedBox(width: 4),
            SizedBox(
              width: 70,
              child: TextField(
                controller: _intervalCtrl,
                enabled: _repeatTimer == null,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(isDense: true, suffixText: 'ms'),
              ),
            ),
            const SizedBox(width: 6),
            _repeatTimer == null
                ? OutlinedButton(onPressed: _toggleRepeat, child: const Text('반복 시작'))
                : FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
                    onPressed: _toggleRepeat,
                    child: Text('중지 ($_repeatCount회)'),
                  ),
          ],
        ),
      ),
    );
  }

  Widget _buildInputRow(ColorScheme cs) {
    final hint = _format == DataFormat.hex ? '예: 01 02 0A FF' : r'텍스트 입력 (\n \r \t \xHH 지원)';
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
        child: Row(
          children: [
            PopupMenuButton<String>(
              tooltip: '전송 기록',
              icon: const Icon(Icons.history),
              enabled: _history.isNotEmpty,
              onSelected: (v) {
                _input.text = v;
                _input.selection = TextSelection.collapsed(offset: v.length);
              },
              itemBuilder: (_) => [
                for (final h in _history)
                  PopupMenuItem(value: h, child: Text(h, maxLines: 1, overflow: TextOverflow.ellipsis)),
              ],
            ),
            Expanded(
              child: TextField(
                controller: _input,
                focusNode: _focus,
                style: _mono.copyWith(fontSize: 15),
                textInputAction: TextInputAction.send,
                autocorrect: false,
                enableSuggestions: false,
                onSubmitted: (_) => _send(),
                decoration: InputDecoration(
                  hintText: hint,
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 6),
            ListenableBuilder(
              listenable: ble,
              builder: (context, _) => IconButton.filled(
                tooltip: '전송',
                icon: const Icon(Icons.send),
                onPressed: ble.canSend ? _send : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OptionMenu<T> extends StatelessWidget {
  const _OptionMenu({
    required this.icon,
    required this.label,
    required this.values,
    required this.labelOf,
    required this.onSelected,
  });

  final IconData icon;
  final String label;
  final List<T> values;
  final String Function(T) labelOf;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<T>(
      onSelected: onSelected,
      itemBuilder: (_) => [for (final v in values) PopupMenuItem(value: v, child: Text(labelOf(v)))],
      child: Chip(avatar: Icon(icon, size: 18), label: Text(label)),
    );
  }
}
