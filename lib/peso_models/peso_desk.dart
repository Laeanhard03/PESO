import 'package:flutter/foundation.dart';

import '../peso_services/peso_api_client.dart';

/// The PESO Walk-in & LRA Desk details. IT Admin edits them in
/// Admin → Job Postings → PESO Desk; job seekers see them in the Job Feed
/// and Settings.
@immutable
class PesoDeskInfo {
  const PesoDeskInfo({
    required this.name,
    required this.location,
    required this.days,
    required this.opensAt,
    required this.closesAt,
    required this.mode,
    required this.notice,
  });

  /// The details shown before IT Admin saves any change.
  static const fallback = PesoDeskInfo(
    name: 'PESO Walk-in & LRA Desk',
    location: '2nd Flr, Montalban Municipal Hall',
    days: [1, 2, 3, 4, 5],
    opensAt: '08:00',
    closesAt: '17:00',
    mode: 'schedule',
    notice: '',
  );

  factory PesoDeskInfo.fromJson(Object? raw) {
    if (raw is! Map) return fallback;
    final days = raw['days'] is List
        ? (raw['days'] as List)
              .map((day) => int.tryParse(day.toString()) ?? 0)
              .where((day) => day >= 1 && day <= 7)
              .toSet()
              .toList()
        : <int>[];
    days.sort();
    String text(String key, String or) {
      final value = raw[key]?.toString().trim() ?? '';
      return value.isEmpty ? or : value;
    }

    final time = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$');
    final opens = raw['opensAt']?.toString() ?? '';
    final closes = raw['closesAt']?.toString() ?? '';
    return PesoDeskInfo(
      name: text('name', fallback.name),
      location: text('location', fallback.location),
      days: days.isEmpty ? fallback.days : days,
      opensAt: time.hasMatch(opens) ? opens : fallback.opensAt,
      closesAt: time.hasMatch(closes) ? closes : fallback.closesAt,
      mode: const {'schedule', 'open', 'closed'}.contains(raw['mode'])
          ? raw['mode'].toString()
          : fallback.mode,
      notice: raw['notice']?.toString().trim() ?? '',
    );
  }

  final String name;
  final String location;

  /// ISO weekdays: 1 = Monday … 7 = Sunday.
  final List<int> days;
  final String opensAt;
  final String closesAt;

  /// 'schedule' follows the days and hours; 'open' or 'closed' overrides them.
  final String mode;
  final String notice;

  Map<String, dynamic> toJson() => {
    'name': name,
    'location': location,
    'days': days,
    'opensAt': opensAt,
    'closesAt': closesAt,
    'mode': mode,
    'notice': notice,
  };

  PesoDeskInfo copyWith({
    String? name,
    String? location,
    List<int>? days,
    String? opensAt,
    String? closesAt,
    String? mode,
    String? notice,
  }) => PesoDeskInfo(
    name: name ?? this.name,
    location: location ?? this.location,
    days: days ?? this.days,
    opensAt: opensAt ?? this.opensAt,
    closesAt: closesAt ?? this.closesAt,
    mode: mode ?? this.mode,
    notice: notice ?? this.notice,
  );

  static const _dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  /// e.g. "Mon–Fri" or "Mon, Wed, Fri".
  String get daysLabel {
    final runs = <String>[];
    var index = 0;
    while (index < days.length) {
      var end = index;
      while (end + 1 < days.length && days[end + 1] == days[end] + 1) {
        end++;
      }
      final first = _dayNames[days[index] - 1];
      final last = _dayNames[days[end] - 1];
      runs.add(
        end - index >= 2
            ? '$first–$last'
            : end == index
            ? first
            : '$first, $last',
      );
      index = end + 1;
    }
    return runs.join(', ');
  }

  static String formatTime(String value) {
    final parts = value.split(':');
    final hour = int.tryParse(parts.first) ?? 0;
    final minute = parts.length > 1 ? parts[1] : '00';
    final suffix = hour < 12 ? 'AM' : 'PM';
    final twelve = hour % 12 == 0 ? 12 : hour % 12;
    return '$twelve:$minute $suffix';
  }

  /// e.g. "Mon–Fri, 8:00 AM–5:00 PM".
  String get hoursLabel =>
      '$daysLabel, ${formatTime(opensAt)}–${formatTime(closesAt)}';

  /// Whether the desk is open at [now], in Philippine time (UTC+8).
  bool isOpenAt(DateTime now) {
    if (mode == 'open') return true;
    if (mode == 'closed') return false;
    final manila = now.toUtc().add(const Duration(hours: 8));
    if (!days.contains(manila.weekday)) return false;
    final minutes = manila.hour * 60 + manila.minute;
    int parse(String value) {
      final parts = value.split(':');
      return int.parse(parts[0]) * 60 + int.parse(parts[1]);
    }

    return minutes >= parse(opensAt) && minutes < parse(closesAt);
  }

  @override
  bool operator ==(Object other) =>
      other is PesoDeskInfo &&
      other.name == name &&
      other.location == location &&
      listEquals(other.days, days) &&
      other.opensAt == opensAt &&
      other.closesAt == closesAt &&
      other.mode == mode &&
      other.notice == notice;

  @override
  int get hashCode => Object.hash(
    name,
    location,
    Object.hashAll(days),
    opensAt,
    closesAt,
    mode,
    notice,
  );
}

/// The desk details shared by the Job Feed and Settings. Shows the fallback
/// until [load] succeeds, so a slow or failed request never hides the desk.
class PesoDeskStore {
  PesoDeskStore._();

  static final ValueNotifier<PesoDeskInfo> current =
      ValueNotifier<PesoDeskInfo>(PesoDeskInfo.fallback);

  static Future<void> load() async {
    try {
      final result = await PesoApiClient.publicGetPesoDesk();
      current.value = PesoDeskInfo.fromJson(result['desk']);
    } catch (_) {
      // Keep the details already shown.
    }
  }
}
