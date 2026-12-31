import "package:intl/intl.dart";



extension DateTimeExtension on DateTime {

  /// create Metar timesting hhmmz
  String toTimeString() {
    final f = NumberFormat("00");
    return "${f.format(hour)}:${f.format(minute)}${isUtc ? "z" : ""}";
  }

  /// The date of a `ddhhmm` group nearest to [reference], in the month of
  /// [reference], the one before or the one after: reports only give the day,
  /// so `0112` read on 31 December is 1 January of the next year. With
  /// [notBefore] only dates from [reference] on count, with [latest] only
  /// dates up to it. Hour 24 is midnight at the end of the day.
  static DateTime nearestDay(int day, int hour, int minute, DateTime reference,
      {bool notBefore = false, DateTime? latest}) {
    final ref = reference.toUtc();
    DateTime? best;
    for (final m in const [-1, 0, 1]) {
      final midnight = DateTime.utc(ref.year, ref.month + m, day);
      if (midnight.day != day) continue; // no 31st in this month
      final d = midnight.add(Duration(hours: hour, minutes: minute));
      if (notBefore && d.isBefore(ref)) continue;
      if (latest != null && d.isAfter(latest)) continue;
      if (best == null || d.difference(ref).abs() < best.difference(ref).abs()) best = d;
    }
    return best ?? DateTime.utc(ref.year, ref.month, day, hour, minute);
  }

  /// parse issue time of a report, format "ddhhmmZ": the date nearest to
  /// [now] that is at most a day ahead of it (month and year come from it).
  ///
  /// A TAF without issue time and validity ("TAF EDXX NIL", cancelled TAFs)
  /// has no such group; then the current time stands in instead of failing.
  static DateTime parseIssueTime(String issueTimeString, {DateTime? now}) {
    now = (now ?? DateTime.now()).toUtc();
    final match = RegExp(r'^(\d{2})(\d{2})(\d{2})').firstMatch(issueTimeString.trim());
    if (match == null) return DateTime.utc(now.year, now.month, now.day, now.hour, now.minute);
    return nearestDay(int.parse(match.group(1)!), int.parse(match.group(2)!), int.parse(match.group(3)!), now,
        latest: now.add(const Duration(days: 1)));
  }

  /// parse valid date from/to string, format "ddhh/ddhh": the start nearest
  /// to [reference] (the issue time; now if not given), the end the first
  /// date from the start on.
  static List<DateTime> parseValidTimes(String endurance, {DateTime? reference}) {
    final ref = (reference ?? DateTime.now()).toUtc();
    final fromDay = int.parse(endurance.substring(0, 2));
    final fromHour = int.parse(endurance.substring(2, 4));
    final toDay = int.parse(endurance.substring(5, 7));
    final toHour = int.parse(endurance.substring(7, 9));
    final validTimeFrom = nearestDay(fromDay, fromHour, 0, ref);
    final validTimeTo = nearestDay(toDay, toHour, 0, validTimeFrom, notBefore: true);
    return [validTimeFrom, validTimeTo];
  }

}