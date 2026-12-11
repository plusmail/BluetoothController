import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../utils/codec.dart';

enum ControlType { button, toggle, slider }

extension ControlTypeX on ControlType {
  String get label => switch (this) {
        ControlType.button => '버튼',
        ControlType.toggle => '토글',
        ControlType.slider => '슬라이더',
      };
}

/// 버튼 팔레트 (ARGB)
const controlPalette = <int>[
  0xFF3F51B5, // indigo
  0xFF1E88E5, // blue
  0xFF00897B, // teal
  0xFF43A047, // green
  0xFFFB8C00, // orange
  0xFFE53935, // red
  0xFFD81B60, // pink
  0xFF8E24AA, // purple
  0xFF546E7A, // blue grey
  0xFF6D4C41, // brown
];

/// 컨트롤 패널의 위젯 하나 (버튼 / 토글 / 슬라이더)
///
/// - button : [payload] 누를 때 전송, [releasePayload] 뗄 때 전송(선택)
/// - toggle : [payload] ON 전송, [releasePayload] OFF 전송
/// - slider : [payload] 템플릿, `{v}` 가 현재 값으로 치환됨 (예: "P{v}")
class ControlItem {
  ControlItem({
    required this.id,
    required this.type,
    required this.label,
    this.color = 0xFF3F51B5,
    this.format = DataFormat.text,
    this.lineEnding = LineEnding.lf,
    this.payload = '',
    this.releasePayload = '',
    this.min = 0,
    this.max = 255,
  });

  final String id;
  final ControlType type;
  final String label;
  final int color;
  final DataFormat format;
  final LineEnding lineEnding;
  final String payload;
  final String releasePayload;
  final int min;
  final int max;

  static String newId() => DateTime.now().microsecondsSinceEpoch.toString();

  /// 전송할 바이트 생성. 슬라이더는 [value] 로 `{v}` 치환
  /// (텍스트: 10진수, HEX: 2자리/4자리 16진수)
  List<int> encode(String template, {int? value}) {
    var p = template;
    if (value != null) {
      final v = format == DataFormat.hex
          ? value.toRadixString(16).padLeft(value > 0xFF ? 4 : 2, '0').toUpperCase()
          : value.toString();
      p = p.replaceAll('{v}', v);
    }
    return Codec.encode(p, format, lineEnding);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.name,
        'label': label,
        'color': color,
        'format': format.name,
        'lineEnding': lineEnding.name,
        'payload': payload,
        'releasePayload': releasePayload,
        'min': min,
        'max': max,
      };

  factory ControlItem.fromJson(Map<String, dynamic> j) {
    T byName<T extends Enum>(List<T> values, Object? name, T fallback) {
      for (final v in values) {
        if (v.name == name) return v;
      }
      return fallback;
    }

    return ControlItem(
      id: (j['id'] as String?) ?? newId(),
      type: byName(ControlType.values, j['type'], ControlType.button),
      label: (j['label'] as String?) ?? '',
      color: (j['color'] as num?)?.toInt() ?? controlPalette.first,
      format: byName(DataFormat.values, j['format'], DataFormat.text),
      lineEnding: byName(LineEnding.values, j['lineEnding'], LineEnding.lf),
      payload: (j['payload'] as String?) ?? '',
      releasePayload: (j['releasePayload'] as String?) ?? '',
      min: (j['min'] as num?)?.toInt() ?? 0,
      max: (j['max'] as num?)?.toInt() ?? 255,
    );
  }
}

/// 컨트롤 레이아웃 저장/불러오기
class ControlStore {
  ControlStore._();
  static const _key = 'control_items_v1';

  static Future<List<ControlItem>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return defaults();
    try {
      return decode(raw);
    } catch (_) {
      return defaults();
    }
  }

  static Future<void> save(List<ControlItem> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, encode(items));
  }

  static String encode(List<ControlItem> items) =>
      const JsonEncoder.withIndent('  ').convert(items.map((e) => e.toJson()).toList());

  static List<ControlItem> decode(String raw) => (jsonDecode(raw) as List)
      .map((e) => ControlItem.fromJson(Map<String, dynamic>.from(e as Map)))
      .toList();

  /// 기본 예제 레이아웃 (3열 그리드 기준: 1행 LED/전진, 2행 방향키, 3행 릴레이/후진/HEX)
  static List<ControlItem> defaults() {
    var n = 0;
    String id() => 'default_${n++}';
    ControlItem btn(String label, String press, int color, {String release = ''}) =>
        ControlItem(
          id: id(),
          type: ControlType.button,
          label: label,
          color: color,
          payload: press,
          releasePayload: release,
        );
    return [
      btn('LED ON', '1', 0xFF43A047),
      btn('▲\n전진', 'F', 0xFF1E88E5, release: 'S'),
      btn('LED OFF', '0', 0xFF546E7A),
      btn('◀\n좌회전', 'L', 0xFF1E88E5, release: 'S'),
      btn('■\n정지', 'S', 0xFFE53935),
      btn('▶\n우회전', 'R', 0xFF1E88E5, release: 'S'),
      ControlItem(
        id: id(),
        type: ControlType.toggle,
        label: '릴레이',
        color: 0xFFFB8C00,
        payload: 'R1',
        releasePayload: 'R0',
      ),
      btn('▼\n후진', 'B', 0xFF1E88E5, release: 'S'),
      ControlItem(
        id: id(),
        type: ControlType.button,
        label: 'HEX 전송',
        color: 0xFF8E24AA,
        format: DataFormat.hex,
        lineEnding: LineEnding.none,
        payload: 'AA 01 02 FF',
      ),
      ControlItem(
        id: id(),
        type: ControlType.slider,
        label: '밝기 (PWM)',
        color: 0xFF00897B,
        payload: 'P{v}',
        min: 0,
        max: 255,
      ),
    ];
  }
}
