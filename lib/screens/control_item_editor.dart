import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/control_item.dart';
import '../utils/codec.dart';

/// 버튼 / 토글 / 슬라이더 추가 및 수정 화면
class ControlItemEditor extends StatefulWidget {
  const ControlItemEditor({super.key, this.item});
  final ControlItem? item;

  @override
  State<ControlItemEditor> createState() => _ControlItemEditorState();
}

class _ControlItemEditorState extends State<ControlItemEditor> {
  late ControlType _type;
  late int _color;
  late DataFormat _format;
  late LineEnding _ending;
  late final TextEditingController _label;
  late final TextEditingController _payload;
  late final TextEditingController _release;
  late final TextEditingController _min;
  late final TextEditingController _max;
  String? _error;

  @override
  void initState() {
    super.initState();
    final it = widget.item;
    _type = it?.type ?? ControlType.button;
    _color = it?.color ?? controlPalette.first;
    _format = it?.format ?? DataFormat.text;
    _ending = it?.lineEnding ?? LineEnding.lf;
    _label = TextEditingController(text: it?.label ?? '');
    _payload = TextEditingController(text: it?.payload ?? '');
    _release = TextEditingController(text: it?.releasePayload ?? '');
    _min = TextEditingController(text: '${it?.min ?? 0}');
    _max = TextEditingController(text: '${it?.max ?? 255}');
  }

  @override
  void dispose() {
    for (final c in [_label, _payload, _release, _min, _max]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final label = _label.text.trim();
    if (label.isEmpty) return setState(() => _error = '이름을 입력하세요');
    if (_payload.text.isEmpty) return setState(() => _error = '전송 데이터를 입력하세요');
    final min = int.tryParse(_min.text) ?? 0;
    final max = int.tryParse(_max.text) ?? 255;
    if (_type == ControlType.slider && min >= max) {
      return setState(() => _error = '최솟값은 최댓값보다 작아야 합니다');
    }
    final item = ControlItem(
      id: widget.item?.id ?? ControlItem.newId(),
      type: _type,
      label: label,
      color: _color,
      format: _format,
      lineEnding: _ending,
      payload: _payload.text,
      releasePayload: _type == ControlType.slider ? '' : _release.text,
      min: min,
      max: max,
    );
    try {
      item.encode(item.payload, value: _type == ControlType.slider ? max : null);
      if (item.releasePayload.isNotEmpty) item.encode(item.releasePayload);
    } on FormatException catch (e) {
      return setState(() => _error = e.message);
    }
    Navigator.of(context).pop(item);
  }

  @override
  Widget build(BuildContext context) {
    final isHex = _format == DataFormat.hex;
    final (payloadLabel, releaseLabel) = switch (_type) {
      ControlType.button => ('누를 때 전송', '뗄 때 전송 (선택, 예: 정지 명령)'),
      ControlType.toggle => ('ON 일 때 전송', 'OFF 일 때 전송'),
      ControlType.slider => ('전송 형식  ({v} = 슬라이더 값)', ''),
    };
    final formatHelp = isHex
        ? '예: 01 02 FF  /  0x01,0x02  (슬라이더 {v} 는 16진수로 치환)'
        : r'이스케이프: \n \r \t \0 \xHH  (예: LED\x01)';

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.item == null ? '컨트롤 추가' : '컨트롤 수정'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(onPressed: _save, child: const Text('저장')),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const _Section('종류'),
          SegmentedButton<ControlType>(
            segments: [
              for (final t in ControlType.values) ButtonSegment(value: t, label: Text(t.label)),
            ],
            selected: {_type},
            onSelectionChanged: (s) => setState(() => _type = s.first),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _label,
            maxLines: 2,
            minLines: 1,
            decoration: const InputDecoration(
              labelText: '이름 (버튼에 표시)',
              helperText: '줄바꿈 가능',
              border: OutlineInputBorder(),
            ),
          ),
          const _Section('색상'),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final c in controlPalette)
                GestureDetector(
                  onTap: () => setState(() => _color = c),
                  child: CircleAvatar(
                    radius: 18,
                    backgroundColor: Color(c),
                    child: _color == c ? const Icon(Icons.check, color: Colors.white) : null,
                  ),
                ),
            ],
          ),
          const _Section('데이터'),
          Row(children: [
            Expanded(
              child: SegmentedButton<DataFormat>(
                segments: [
                  for (final f in DataFormat.values) ButtonSegment(value: f, label: Text(f.label)),
                ],
                selected: {_format},
                onSelectionChanged: (s) => setState(() {
                  _format = s.first;
                  if (_format == DataFormat.hex) _ending = LineEnding.none;
                }),
              ),
            ),
            const SizedBox(width: 12),
            DropdownButton<LineEnding>(
              value: _ending,
              items: [
                for (final e in LineEnding.values)
                  DropdownMenuItem(value: e, child: Text('끝: ${e.label}')),
              ],
              onChanged: (v) => setState(() => _ending = v ?? _ending),
            ),
          ]),
          const SizedBox(height: 16),
          TextField(
            controller: _payload,
            style: const TextStyle(fontFamily: 'monospace', fontFamilyFallback: ['Menlo']),
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: payloadLabel,
              helperText: formatHelp,
              helperMaxLines: 2,
              border: const OutlineInputBorder(),
            ),
          ),
          if (_type != ControlType.slider) ...[
            const SizedBox(height: 16),
            TextField(
              controller: _release,
              style: const TextStyle(fontFamily: 'monospace', fontFamilyFallback: ['Menlo']),
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(labelText: releaseLabel, border: const OutlineInputBorder()),
            ),
          ],
          if (_type == ControlType.slider) ...[
            const SizedBox(height: 16),
            Row(children: [
              Expanded(child: _numberField(_min, '최솟값')),
              const SizedBox(width: 12),
              Expanded(child: _numberField(_max, '최댓값')),
            ]),
          ],
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ],
      ),
    );
  }

  Widget _numberField(TextEditingController c, String label) => TextField(
        controller: c,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^-?\d*'))],
        decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      );
}

class _Section extends StatelessWidget {
  const _Section(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 8),
        child: Text(title, style: Theme.of(context).textTheme.titleSmall),
      );
}
