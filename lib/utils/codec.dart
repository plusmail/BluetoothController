import 'dart:convert';

/// 전송 데이터 입력 형식
enum DataFormat { text, hex }

extension DataFormatX on DataFormat {
  String get label => this == DataFormat.text ? '텍스트' : 'HEX';
}

/// 전송 시 끝에 붙일 줄바꿈 문자
enum LineEnding { none, cr, lf, crlf }

extension LineEndingX on LineEnding {
  String get label => switch (this) {
        LineEnding.none => '없음',
        LineEnding.cr => 'CR',
        LineEnding.lf => 'LF',
        LineEnding.crlf => 'CR+LF',
      };

  List<int> get bytes => switch (this) {
        LineEnding.none => const [],
        LineEnding.cr => const [13],
        LineEnding.lf => const [10],
        LineEnding.crlf => const [13, 10],
      };
}

/// 텍스트/HEX 문자열 <-> 바이트 변환 유틸리티
class Codec {
  Codec._();

  static final _hexSeparators = RegExp(r'0[xX]|[\s,;:\-]');
  static final _hexOnly = RegExp(r'^[0-9a-fA-F]*$');

  /// "01 02 FF", "0x01,0x02", "0102FF" 등을 바이트 배열로 변환
  static List<int> parseHex(String input) {
    final clean = input.replaceAll(_hexSeparators, '');
    if (!_hexOnly.hasMatch(clean)) {
      throw const FormatException('HEX 형식이 올바르지 않습니다 (0-9, A-F만 사용)');
    }
    if (clean.length.isOdd) {
      throw const FormatException('HEX 자릿수가 홀수입니다 (1바이트 = 2자리)');
    }
    return [
      for (var i = 0; i < clean.length; i += 2)
        int.parse(clean.substring(i, i + 2), radix: 16),
    ];
  }

  /// UTF-8 텍스트를 바이트로 변환. 이스케이프 지원: \n \r \t \0 \\ \xHH
  static List<int> encodeText(String input) {
    final out = <int>[];
    final buf = StringBuffer();
    void flush() {
      if (buf.isNotEmpty) {
        out.addAll(utf8.encode(buf.toString()));
        buf.clear();
      }
    }

    for (var i = 0; i < input.length; i++) {
      final ch = input[i];
      if (ch != r'\' || i + 1 >= input.length) {
        buf.write(ch);
        continue;
      }
      final next = input[i + 1];
      switch (next) {
        case 'n':
          flush();
          out.add(10);
          i++;
        case 'r':
          flush();
          out.add(13);
          i++;
        case 't':
          flush();
          out.add(9);
          i++;
        case '0':
          flush();
          out.add(0);
          i++;
        case r'\':
          buf.write(r'\');
          i++;
        case 'x':
          final hh = i + 3 < input.length ? input.substring(i + 2, i + 4) : '';
          if (hh.length == 2 && _hexOnly.hasMatch(hh)) {
            flush();
            out.add(int.parse(hh, radix: 16));
            i += 3;
          } else {
            buf.write(ch);
          }
        default:
          buf.write(ch);
      }
    }
    flush();
    return out;
  }

  static List<int> encode(String input, DataFormat format, LineEnding ending) => [
        ...(format == DataFormat.hex ? parseHex(input) : encodeText(input)),
        ...ending.bytes,
      ];

  static String toHex(List<int> data) => data
      .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
      .join(' ');

  /// 수신 바이트를 화면 표시용 텍스트로 변환 (제어문자는 기호로 표시)
  static String toDisplayText(List<int> data) {
    final runes = utf8.decode(data, allowMalformed: true).runes.toList();
    final sb = StringBuffer();
    for (var i = 0; i < runes.length; i++) {
      final r = runes[i];
      if (r == 13) {
        // CR+LF 는 ↵ 하나로 표시
        if (i + 1 < runes.length && runes[i + 1] == 10) continue;
        sb.write('␍');
      } else if (r == 10) {
        sb.write('↵');
      } else if (r == 9) {
        sb.write('\t');
      } else if (r < 32 || r == 127) {
        sb.write('·');
      } else {
        sb.writeCharCode(r);
      }
    }
    return sb.toString();
  }
}
