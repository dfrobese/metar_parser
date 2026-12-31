import 'package:metar_parser_dart/metar_parser_dart.dart';
import 'package:metar_parser_dart/src/extension/date_time.dart';
import 'package:metar_parser_dart/src/present_weather.dart';
import 'package:test/expect.dart';
import 'package:test/scaffolding.dart';


void main () {
 test('Present weather test', () async {
  var weather = PresentWeather.parse("RERA");
    expect(weather.text.toString(), 'recent rain');
    print(weather.text);
    weather = PresentWeather.parse("RETSGR");
    expect(weather.text.toString(), 'recent thunderstorms hail');
    print(weather.text);
    weather = PresentWeather.parse("-FZRA");
    expect(weather.text.toString(), 'light freezing rain');
    print(weather.text);
    weather = PresentWeather.parse("+SHRA");
    expect(weather.text.toString(), 'heavy showers rain');
    print(weather.text);
    weather = PresentWeather.parse("-SN BR");
    expect(weather.text.toString(), 'light snow mist');
    print(weather.text);
  });

  test('several groups, unknown codes and odd spacing always end', () {
    expect(PresentWeather.parse('-RADZ BR').text, 'light rain drizzle mist');
    expect(PresentWeather.parse('  +TSRA  FG ').text, 'heavy thunderstorms rain fog');
    expect(PresentWeather.parse('NSW').text, 'NSW');
    expect(PresentWeather.parse('-RAXX BR').text, 'light rain XX mist');
    expect(PresentWeather.parse('').text, '');
    expect(PresentWeather.parse('-RADZ BR').symbol, contains('🌧'));
  });



  test('days are dated across the end of the month and year', () {
    final dec31 = DateTime.utc(2026, 12, 31, 11);
    expect(DateTimeExtension.parseIssueTime('311100Z', now: dec31), dec31);
    // issued just before midnight, read just after it
    expect(DateTimeExtension.parseIssueTime('312330Z', now: DateTime.utc(2027, 1, 1, 0, 10)), DateTime.utc(2026, 12, 31, 23, 30));
    expect(DateTimeExtension.parseValidTimes('3112/0112', reference: dec31),
        [DateTime.utc(2026, 12, 31, 12), DateTime.utc(2027, 1, 1, 12)]);
    expect(DateTimeExtension.parseValidTimes('0105/0112', reference: dec31),
        [DateTime.utc(2027, 1, 1, 5), DateTime.utc(2027, 1, 1, 12)]);
    expect(DateTimeExtension.parseValidTimes('3018/0124', reference: DateTime.utc(2026, 11, 30, 17)),
        [DateTime.utc(2026, 11, 30, 18), DateTime.utc(2026, 12, 2)]);
    // February has no 30th: a TAF of 28 Feb runs into March
    expect(DateTimeExtension.parseValidTimes('2818/0118', reference: DateTime.utc(2027, 2, 28, 17)),
        [DateTime.utc(2027, 2, 28, 18), DateTime.utc(2027, 3, 1, 18)]);
  });

  test('a TAF across the turn of the year keeps its periods in order (EDDV 311100Z)', () {
    final taf = TafRaw.parse('TAF EDDV 311100Z 3112/0112 21012KT 9999 BKN030 PROB30 TEMPO 3112/0105 22015G25KT SHRA BKN015CB '
        'PROB30 TEMPO 0105/0112 22015G25KT FM010800 23010KT 9999 SCT030');
    for (final f in taf.forecasts) {
      expect(f.fcstTimeTo.isAfter(f.fcstTimeFrom), true, reason: f.raw);
    }
    // the issue time is dated near now, the periods follow it
    final y = taf.issueTime.year, m = taf.issueTime.month;
    expect(taf.forecasts.last.fcstTimeFrom, DateTime.utc(m == 12 ? y + 1 : y, m == 12 ? 1 : m + 1, 1, 8));
  });

  test('a TAF issue time that is no ddhhmm group does not throw', () {
    final now = DateTime.now().toUtc();
    expect(DateTimeExtension.parseIssueTime('101700Z', now: DateTime.utc(2026, 11, 20)), DateTime.utc(2026, 11, 10, 17));
    expect(DateTimeExtension.parseIssueTime(' 00').year, now.year);
    expect(DateTimeExtension.parseIssueTime('').year, now.year);
  });
}
