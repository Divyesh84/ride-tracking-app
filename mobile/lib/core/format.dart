String formatDistance(double metres) =>
    metres < 1000 ? '${metres.round()} m' : '${(metres / 1000).toStringAsFixed(2)} km';

String formatDuration(Duration duration) {
  final hours = duration.inHours;
  final minutes = _two(duration.inMinutes.remainder(60));
  final seconds = _two(duration.inSeconds.remainder(60));
  return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
}

String formatSpeed(double kmh) => '${kmh.toStringAsFixed(kmh < 10 ? 1 : 0)} km/h';

/// Local date and time, e.g. 2026-12-19 08:42.
String formatDateTime(DateTime time) {
  final local = time.toLocal();
  return '${local.year}-${_two(local.month)}-${_two(local.day)} ${_two(local.hour)}:${_two(local.minute)}';
}

/// Local time of day, e.g. 08:42.
String formatTime(DateTime time) {
  final local = time.toLocal();
  return '${_two(local.hour)}:${_two(local.minute)}';
}

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// Today, Yesterday, or a short date such as Mon 15 Dec.
String formatDay(DateTime time, {DateTime? now}) {
  final local = time.toLocal();
  final today = (now ?? DateTime.now()).toLocal();
  final daysAgo = DateTime(today.year, today.month, today.day)
      .difference(DateTime(local.year, local.month, local.day))
      .inDays;
  if (daysAgo == 0) return 'Today';
  if (daysAgo == 1) return 'Yesterday';
  return '${_weekdays[local.weekday - 1]} ${local.day} ${_months[local.month - 1]}';
}

String _two(int value) => value.toString().padLeft(2, '0');
