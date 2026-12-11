import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/control_item.dart';
import '../services/ble_service.dart';
import '../utils/codec.dart';
import 'control_item_editor.dart';

/// 컨트롤 패널: 사용자가 만든 버튼/토글/슬라이더로 장치 제어
class ControlTab extends StatefulWidget {
  const ControlTab({super.key});

  @override
  State<ControlTab> createState() => _ControlTabState();
}

class _ControlTabState extends State<ControlTab> {
  final ble = BleService.instance;
  List<ControlItem> _items = [];
  bool _loading = true;
  bool _editing = false;

  final Map<String, bool> _toggleState = {};
  final Map<String, double> _sliderState = {};
  final Map<String, DateTime> _lastSliderSend = {};

  @override
  void initState() {
    super.initState();
    ControlStore.load().then((items) {
      if (mounted) setState(() {
        _items = items;
        _loading = false;
      });
    });
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 2)));
  }

  Future<void> _setItems(List<ControlItem> items) async {
    setState(() => _items = items);
    await ControlStore.save(items);
  }

  // ───────────────────────── 전송 ─────────────────────────

  Future<void> _sendPayload(ControlItem item, String payload, {int? value}) async {
    if (payload.isEmpty) return;
    if (!ble.canSend) {
      _snack('장치가 연결되어 있지 않습니다');
      return;
    }
    final List<int> bytes;
    try {
      bytes = item.encode(payload, value: value);
    } on FormatException catch (e) {
      _snack('[${item.label}] ${e.message}');
      return;
    }
    await ble.send(bytes);
  }

  void _onSlider(ControlItem item, double v, {bool force = false}) {
    setState(() => _sliderState[item.id] = v);
    final now = DateTime.now();
    final last = _lastSliderSend[item.id];
    // 드래그 중에는 80ms 간격으로만 전송, 손을 떼면 최종값 전송
    if (!force && last != null && now.difference(last).inMilliseconds < 80) return;
    _lastSliderSend[item.id] = now;
    _sendPayload(item, item.payload, value: v.round());
  }

  // ───────────────────────── 편집 ─────────────────────────

  Future<void> _edit([ControlItem? item]) async {
    final result = await Navigator.of(context).push<ControlItem>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => ControlItemEditor(item: item)),
    );
    if (result == null) return;
    final items = [..._items];
    final idx = items.indexWhere((e) => e.id == result.id);
    if (idx >= 0) {
      items[idx] = result;
    } else {
      items.add(result);
    }
    await _setItems(items);
  }

  Future<void> _delete(ControlItem item) async {
    final ok = await _confirm('삭제', "'${item.label.replaceAll('\n', ' ')}' 항목을 삭제할까요?");
    if (ok) await _setItems(_items.where((e) => e.id != item.id).toList());
  }

  Future<bool> _confirm(String title, String message) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('확인')),
        ],
      ),
    );
    return r ?? false;
  }

  Future<void> _menu(String action) async {
    switch (action) {
      case 'export':
        await Clipboard.setData(ClipboardData(text: ControlStore.encode(_items)));
        _snack('레이아웃(JSON)을 클립보드에 복사했습니다');
      case 'import':
        final data = await Clipboard.getData(Clipboard.kTextPlain);
        try {
          final items = ControlStore.decode(data?.text ?? '');
          if (await _confirm('가져오기', '클립보드의 ${items.length}개 항목으로 교체할까요?')) {
            await _setItems(items);
          }
        } catch (_) {
          _snack('클립보드에 올바른 레이아웃 JSON 이 없습니다');
        }
      case 'reset':
        if (await _confirm('초기화', '기본 예제 레이아웃으로 되돌릴까요?')) {
          await _setItems(ControlStore.defaults());
        }
    }
  }

  // ───────────────────────── UI ─────────────────────────

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
          child: Row(
            children: [
              Text(_editing ? '편집 모드 · 길게 눌러 순서 변경' : '컨트롤 패널',
                  style: Theme.of(context).textTheme.titleSmall),
              const Spacer(),
              if (_editing)
                IconButton(tooltip: '추가', icon: const Icon(Icons.add), onPressed: () => _edit()),
              PopupMenuButton<String>(
                onSelected: _menu,
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'export', child: Text('레이아웃 내보내기 (클립보드)')),
                  PopupMenuItem(value: 'import', child: Text('레이아웃 가져오기 (클립보드)')),
                  PopupMenuItem(value: 'reset', child: Text('기본값으로 초기화')),
                ],
              ),
              _editing
                  ? FilledButton.icon(
                      onPressed: () => setState(() => _editing = false),
                      icon: const Icon(Icons.check),
                      label: const Text('완료'),
                    )
                  : OutlinedButton.icon(
                      onPressed: () => setState(() => _editing = true),
                      icon: const Icon(Icons.edit),
                      label: const Text('편집'),
                    ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(child: _editing ? _buildEditList() : _buildPanel()),
      ],
    );
  }

  Widget _buildPanel() {
    if (_items.isEmpty) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('컨트롤이 없습니다'),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: () => _edit(),
            icon: const Icon(Icons.add),
            label: const Text('컨트롤 추가'),
          ),
        ]),
      );
    }
    return LayoutBuilder(builder: (context, c) {
      const pad = 12.0, gap = 10.0;
      final cols = c.maxWidth > 600 ? 4 : 3;
      final full = c.maxWidth - pad * 2;
      final cell = (full - gap * (cols - 1)) / cols;
      return SingleChildScrollView(
        padding: const EdgeInsets.all(pad),
        child: Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final item in _items)
              SizedBox(
                width: item.type == ControlType.slider ? full : cell,
                child: _buildControl(item),
              ),
          ],
        ),
      );
    });
  }

  Widget _buildControl(ControlItem item) {
    final color = Color(item.color);
    switch (item.type) {
      case ControlType.button:
        return _PushButton(
          label: item.label,
          color: color,
          onDown: () {
            HapticFeedback.lightImpact();
            _sendPayload(item, item.payload);
          },
          onUp: () => _sendPayload(item, item.releasePayload),
        );
      case ControlType.toggle:
        final on = _toggleState[item.id] ?? false;
        void setToggle(bool v) {
          HapticFeedback.selectionClick();
          setState(() => _toggleState[item.id] = v);
          _sendPayload(item, v ? item.payload : item.releasePayload);
        }
        return Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: color, width: on ? 2 : 1),
          ),
          child: InkWell(
            onTap: () => setToggle(!on),
            child: SizedBox(
              height: 80,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(item.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                  Switch(value: on, activeTrackColor: color, onChanged: setToggle),
                ],
              ),
            ),
          ),
        );
      case ControlType.slider:
        final v = (_sliderState[item.id] ?? item.min.toDouble())
            .clamp(item.min.toDouble(), item.max.toDouble()).toDouble();
        final range = item.max - item.min;
        return Card(
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: color),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: Column(
              children: [
                Row(children: [
                  Expanded(child: Text(item.label)),
                  Text(
                    '${v.round()}  →  ${_previewSlider(item, v.round())}',
                    style: TextStyle(color: color, fontWeight: FontWeight.bold),
                  ),
                ]),
                Slider(
                  value: v,
                  min: item.min.toDouble(),
                  max: item.max.toDouble(),
                  divisions: range > 0 && range <= 1000 ? range : null,
                  activeColor: color,
                  onChanged: (nv) => _onSlider(item, nv),
                  onChangeEnd: (nv) => _onSlider(item, nv, force: true),
                ),
              ],
            ),
          ),
        );
    }
  }

  String _previewSlider(ControlItem item, int value) {
    try {
      final bytes = item.encode(item.payload, value: value);
      return item.format == DataFormat.hex ? Codec.toHex(bytes) : Codec.toDisplayText(bytes);
    } catch (_) {
      return '형식 오류';
    }
  }

  Widget _buildEditList() {
    return ReorderableListView.builder(
      padding: const EdgeInsets.only(bottom: 80),
      itemCount: _items.length,
      onReorder: (oldIndex, newIndex) {
        if (newIndex > oldIndex) newIndex--;
        final items = [..._items];
        items.insert(newIndex, items.removeAt(oldIndex));
        _setItems(items);
      },
      footer: Padding(
        padding: const EdgeInsets.all(16),
        child: OutlinedButton.icon(
          onPressed: () => _edit(),
          icon: const Icon(Icons.add),
          label: const Text('컨트롤 추가'),
        ),
      ),
      itemBuilder: (context, i) {
        final item = _items[i];
        final icon = switch (item.type) {
          ControlType.button => Icons.smart_button,
          ControlType.toggle => Icons.toggle_on_outlined,
          ControlType.slider => Icons.linear_scale,
        };
        final detail = switch (item.type) {
          ControlType.button => '누름: ${item.payload}'
              '${item.releasePayload.isNotEmpty ? ' / 뗌: ${item.releasePayload}' : ''}',
          ControlType.toggle => 'ON: ${item.payload} / OFF: ${item.releasePayload}',
          ControlType.slider => '${item.payload}  (${item.min}~${item.max})',
        };
        return ListTile(
          key: ValueKey(item.id),
          leading: CircleAvatar(
            backgroundColor: Color(item.color),
            foregroundColor: Colors.white,
            child: Icon(icon),
          ),
          title: Text(item.label.replaceAll('\n', ' ')),
          subtitle: Text(
            '${item.type.label} · ${item.format.label} · 끝:${item.lineEnding.label}\n$detail',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          isThreeLine: true,
          onTap: () => _edit(item),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(icon: const Icon(Icons.edit_outlined), onPressed: () => _edit(item)),
            IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => _delete(item)),
          ]),
        );
      },
    );
  }
}

/// 누르는 순간 / 떼는 순간을 모두 감지하는 버튼 (RC카 등 "누르는 동안 동작" 제어용)
class _PushButton extends StatefulWidget {
  const _PushButton({required this.label, required this.color, required this.onDown, required this.onUp});
  final String label;
  final Color color;
  final VoidCallback onDown;
  final VoidCallback onUp;

  @override
  State<_PushButton> createState() => _PushButtonState();
}

class _PushButtonState extends State<_PushButton> {
  bool _down = false;

  void _release() {
    if (!_down) return;
    setState(() => _down = false);
    widget.onUp();
  }

  @override
  Widget build(BuildContext context) {
    final base = widget.color;
    final fg = ThemeData.estimateBrightnessForColor(base) == Brightness.dark ? Colors.white : Colors.black;
    return Listener(
      onPointerDown: (_) {
        setState(() => _down = true);
        widget.onDown();
      },
      onPointerUp: (_) => _release(),
      onPointerCancel: (_) => _release(),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 80),
        height: 80,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(6),
        transform: Matrix4.translationValues(0, _down ? 2 : 0, 0),
        decoration: BoxDecoration(
          color: _down ? Color.lerp(base, Colors.black, 0.3) : base,
          borderRadius: BorderRadius.circular(14),
          boxShadow: _down
              ? const []
              : const [BoxShadow(color: Colors.black26, blurRadius: 4, offset: Offset(0, 2))],
        ),
        child: Text(
          widget.label,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: fg, fontWeight: FontWeight.bold, fontSize: 15, height: 1.2),
        ),
      ),
    );
  }
}
