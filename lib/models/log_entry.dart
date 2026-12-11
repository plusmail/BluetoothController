enum LogDir { tx, rx, info, error }

class LogEntry {
  LogEntry(this.dir, {this.data = const [], this.message}) : time = DateTime.now();

  final DateTime time;
  final LogDir dir;
  final List<int> data;
  final String? message;

  String get timeLabel {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(time.hour)}:${two(time.minute)}:${two(time.second)}.'
        '${time.millisecond.toString().padLeft(3, '0')}';
  }
}
