String formatDistance(double metres) =>
    metres < 1000 ? '${metres.round()} m' : '${(metres / 1000).toStringAsFixed(2)} km';

String formatDuration(Duration duration) {
  final hours = duration.inHours;
  final minutes = _two(duration.inMinutes.remainder(60));
  final seconds = _two(duration.inSeconds.remainder(60));
  return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
}

/// Local date and time, e.g. 2026-12-19 08:42.
String formatDateTime(DateTime time) {
  final local = time.toLocal();
  return '${local.year}-${_two(local.month)}-${_two(local.day)} ${_two(local.hour)}:${_two(local.minute)}';
}

String _two(int value) => value.toString().padLeft(2, '0');
