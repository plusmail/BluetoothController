import 'package:bt_controller/models/control_item.dart';
import 'package:bt_controller/utils/codec.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseHex', () {
    test('다양한 구분자', () {
      expect(Codec.parseHex('01 02 ff'), [1, 2, 255]);
      expect(Codec.parseHex('0x01,0x02,0xFF'), [1, 2, 255]);
      expect(Codec.parseHex('0102FF'), [1, 2, 255]);
      expect(Codec.parseHex('01-02:ff'), [1, 2, 255]);
    });
    test('잘못된 입력', () {
      expect(() => Codec.parseHex('0G'), throwsFormatException);
      expect(() => Codec.parseHex('012'), throwsFormatException);
    });
  });

  test('텍스트 이스케이프', () {
    expect(Codec.encodeText(r'A\nB'), [65, 10, 66]);
    expect(Codec.encodeText(r'\r\t\0'), [13, 9, 0]);
    expect(Codec.encodeText(r'\x41\xff'), [0x41, 0xFF]);
    expect(Codec.encodeText(r'a\\n'), [97, 92, 110]);
    expect(Codec.encodeText(r'\xZZ'), r'\xZZ'.codeUnits);
    expect(Codec.encodeText('가'), [0xEA, 0xB0, 0x80]);
  });

  test('줄바꿈 추가', () {
    expect(Codec.encode('A', DataFormat.text, LineEnding.crlf), [65, 13, 10]);
    expect(Codec.encode('0A', DataFormat.hex, LineEnding.none), [10]);
  });

  test('표시 변환', () {
    expect(Codec.toHex([1, 171, 255]), '01 AB FF');
    expect(Codec.toDisplayText([72, 105, 13, 10]), 'Hi↵');
  });

  test('슬라이더 값 치환', () {
    final text = ControlItem(id: '1', type: ControlType.slider, label: 's', payload: 'P{v}');
    expect(text.encode('P{v}', value: 128), [...'P128'.codeUnits, 10]);
    final hex = ControlItem(
      id: '2',
      type: ControlType.slider,
      label: 's',
      format: DataFormat.hex,
      lineEnding: LineEnding.none,
      payload: 'A0 {v}',
    );
    expect(hex.encode('A0 {v}', value: 255), [0xA0, 0xFF]);
    expect(hex.encode('A0 {v}', value: 500), [0xA0, 0x01, 0xF4]);
  });

  test('레이아웃 JSON 왕복', () {
    final items = ControlStore.defaults();
    final back = ControlStore.decode(ControlStore.encode(items));
    expect(back.length, items.length);
    expect(back.last.type, ControlType.slider);
    expect(back[1].releasePayload, 'S');
  });
}
