
import 'package:metar_parser_dart/src/rvr.dart';
import '../../metar_parser_dart.dart';
import '../cloud_stack.dart';
import '../present_weather.dart';
import '../tds_parser/forecast_tds.dart';
import '../units/distance_unit.dart';
import '../visibility.dart';
import '../wind.dart';
import 'metar_raw_parser.dart';
import 'raw_groups.dart';
import '../extension/date_time.dart';

class MetarRaw implements FlightCategoryRelated {

  String station_id;
  DateTime observation_time; //2022-11-10T15:04:00Z
  final Map<String, String?> data;

  MetarRaw._(this.station_id, this.observation_time, this.data);

  /// create TafRaw object from given list of maps
  factory MetarRaw._fromMap(Map<String, String?> data) {
    // first entry includes the taf header followed bei forecast groups
    final metardata = data;
    final stationId = metardata[MetarTafRawElement.station.name] ?? '';
    // published time set ore reconstructed from endurance start
    final issueTimeString = metardata[MetarTafRawElement.published.name] ?? DateTime.now().toString();
    final issueTime = DateTimeExtension.parseIssueTime(issueTimeString);
    // look for Taf appendix

    return MetarRaw._(stationId, issueTime, metardata);
  }
  /// Parse a raw Taf string and give back a TafRaw object
  factory MetarRaw.parse(String rawText) {
    final mapFromRaw = MetarRaw._parseMetarRawText(rawText);
    return MetarRaw._fromMap(mapFromRaw);
  }

  /// Parese a raw Metar text and give back a map of items found
  static Map<String, String?> _parseMetarRawText(String metar) => RawGroups.metar(metar);

  /// Groups that were not recognised (station or national additions), or
  /// null when every group was read.
  String? get unknownGroups => data[RawGroups.unknownKey];

  /// raw string in whole
  String get raw => (data["raw"] ?? "").trim();

  /// get wind parameters
  /// null when the report has no (readable) wind group.
  late final Wind? wind = data[MetarTafRawElement.windGusts.name] == null
      ? null
      : Wind.tryParse("${data[MetarTafRawElement.windGusts.name]} ${data[MetarTafRawElement.windVaries.name] ?? ""}");
  /// weather text
  late final List<String>? _wx_list = data[MetarTafRawElement.weatherMetar.name]?.split(" ");
  /// Decoded weather or null if not reported
  late final List<PresentWeather>? weather = _wx_list != null ? _wx_list!.map((e) =>  PresentWeather.parse(e)).toList() : null;
  /// cloud information
  /// null when the report has no cloud group: unknown, not clear.
  late final CloudStack ?sky_condition = data[MetarTafRawElement.clouds.name] == null
      ? null
      : _stackOrNull(CloudStack.fromRaw(data[MetarTafRawElement.clouds.name]!));
  // `///TCU`, `BKN///`: cloud groups without a height say nothing usable.
  static CloudStack? _stackOrNull(CloudStack s) => s.isEmpty ? null : s;
  /// Horizontal visibility
  late final Visibility ?visibility =  _parseVisibility(data[MetarTafRawElement.visibility.name]);
  ///  RVR
  late final List<RVR?>? rvr = RVR.parseRVR(data[MetarTafRawElement.rvr.name]);
  /// parse visibilty
  Visibility? _parseVisibility(String? raw) {
    if  (raw == "////")  {
      return null;
    } else if(raw != null) {
      try {
        return Visibility.parse(raw);
      } on ArgumentError {
        return null;
      }
    } else if ((data[MetarTafRawElement.clouds.name] ?? '').contains('CAVOK')) {
      // CAVOK: 10 km or more, as P6SM
      return Visibility(6.0, DistanceUnit.SM, true);
    }
    // no visibility group: unknown
    return null;
  }

  /// Flightcategory related
  /// base AGL of lowest significant cloud in feet
  late final int? lowestSignificantCloudBase = this.sky_condition?.lowestSignificantCloudBase??null;
  /// lowest visibility in miles
  late final double? lowestVisibility =  this.visibility?.minInMiles ??null;
  /// flight category, preset is calcutalion based on current values
  late FlightCategory flightCategory = FlightCategory.calc(this);

  ChangeIndicator get changeIndicator => ChangeIndicator.METAR;
}