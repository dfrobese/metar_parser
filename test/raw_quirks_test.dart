import 'package:metar_parser_dart/metar_parser_dart.dart';
import 'package:metar_parser_dart/src/raw_parser/metar_raw_parser.dart';
import 'package:metar_parser_dart/src/raw_parser/raw_groups.dart';
import 'package:test/test.dart';

/// Real reports with errors made by the stations, military groups and
/// national appendices. Each one used to lose groups or crash the reading.
void main() {
  String? unread(MetarRaw m) => m.unknownGroups;

  group('METAR quirks', () {
    test('variable wind and a report without wind', () {
      expect(MetarRaw.parse('METAR EDDV 281150Z VRB03KT 9999 FEW030 05/01 Q1020').wind?.variable, true);
      final noWind = MetarRaw.parse('METAR KQFX 281155Z 10SM CLR 10/02 A3001');
      expect(noWind.wind, isNull);
      expect(noWind.flightCategory, FlightCategory.VFR);
    });

    test('9999NDV is read, the clouds after it are kept (ENLA)', () {
      final m = MetarRaw.parse('METAR ENLA 210750Z AUTO 25014KT 9999NDV OVC008 06/05 Q0998');
      expect(m.visibility?.minVisibility, 9999);
      expect(m.lowestSignificantCloudBase, 800);
      expect(m.flightCategory, FlightCategory.IFR);
      expect(unread(m), isNull);
    });

    test('COR AUTO in any order (EGLL)', () {
      final m = MetarRaw.parse('METAR COR EGLL 210750Z AUTO 22008KT 9999 OVC025 09/07 Q1003');
      expect(m.station_id, 'EGLL');
      expect(m.lowestSignificantCloudBase, 2500);
      expect(m.flightCategory, FlightCategory.MVFR);
    });

    test('RVR with trend, vertical visibility, runway state, two altimeters', () {
      final m = MetarRaw.parse('METAR UUEE 210800Z 00000MPS 0150 R11/M0200N FG VV001 M02/M02 Q1024 A3026 R30/390126 NOSIG');
      expect(m.rvr, isNotEmpty);
      expect(m.lowestSignificantCloudBase, 100);
      expect(m.flightCategory, FlightCategory.LIFR);
      expect(m.data[RawGroups.runwayStateKey], 'R30/390126');
      expect(m.data[MetarTafRawElement.altimeter.name], 'Q1024 A3026');
      expect(unread(m), isNull);
    });

    test('visibility in km, recent weather, sea state, colour code', () {
      final m = MetarRaw.parse('METAR EHJR 210725Z AUTO 30016KT 13KM -SHRA FEW011 08/06 Q1004 RERA W11/H20 GRN');
      expect(m.visibility?.minVisibility, 13000);
      expect(m.data[RawGroups.recentWeatherKey], 'RERA');
      expect(m.data[RawGroups.seaStateKey], 'W11/H20');
      expect(m.data[RawGroups.colourKey], 'GRN');
      expect(unread(m), isNull);
    });

    test('missing groups stay missing, nothing is made up', () {
      final m = MetarRaw.parse('METAR EHQW 210725Z AUTO 31009KT //// // ///////// ///TCU 09/06 Q1004 RE// W///S4');
      expect(m.visibility, isNull);
      expect(m.sky_condition, isNull);
      expect(m.flightCategory, FlightCategory.NONE);
      expect(unread(m), isNull);
      final us = MetarRaw.parse('SPECI K1HM 210745Z AUTO 00000KT 7/8SM BR VV005 M05/M05 M RMK AO2');
      expect(unread(us), isNull);
      expect(us.flightCategory, FlightCategory.LIFR);
    });

    test('groups run together or split by the station', () {
      expect(MetarRaw.parse('METAR XXXX 210800Z 04015KT9999 FEW020 10/05 Q1010').wind?.speed, 15);
      expect(MetarRaw.parse('METAR XXXX 210800Z AUTO18025G34KT 9999 FEW020 10/05 Q1010').wind?.gust, 34);
      expect(MetarRaw.parse('METAR XXXX 210800Z 09010 9999 FEW020 10/05 Q1010').wind?.speed, 10);
      expect(MetarRaw.parse('METAR MMGA 211249Z E00000KT 10SM FEW015 A3020').wind?.speed, 0);
      final split = MetarRaw.parse('METAR PLCH 210800Z 08005KT 9999 FEW016 CB OVC 100 28/26 Q 1008');
      expect(split.lowestSignificantCloudBase, 10000);
      expect(split.data[MetarTafRawElement.altimeter.name], 'Q1008');
      expect(unread(split), isNull);
      expect(unread(MetarRaw.parse('METAR KTAH 211335Z AUTO VRB03KT 1 1/4SM BR OVC019 19/18A3007 RMK A01')), isNull);
    });

    test('a clear sky with a leading slash and QFE groups', () {
      final m = MetarRaw.parse('METAR MGQZ 211200Z 00000KT 9999 /CLR 06/06 QFE 773.0');
      expect(m.sky_condition, isNotNull);
      expect(m.flightCategory, FlightCategory.VFR);
      expect(unread(m), isNull);
    });

    test('weather with intensity and vicinity together', () {
      final m = MetarRaw.parse('METAR KGYF 210955Z AUTO 10027KT 7SM -VCTSRA SCT009 BKN100 A2994 +RETSRA');
      expect(unread(m), isNull);
    });
  });

  group('TAF quirks', () {
    test('US military groups and appendix do not cut the TAF', () {
      final taf = TafRaw.parse('TAF AMD KRIV 210830Z 2108/2210 16009KT 9999 SCT030 BKN040 520608 QNH2988INS '
          'BECMG 2110/2111 16009KT 9999 -RA FEW010 BKN020 OVC040 620707 540009 QNH2984INS WND 230V300 '
          'TEMPO 2111/2116 15010G15KT 8000 -RA BR SCT005 BKN015 TX10/2120Z FS30255 '
          'BECMG 2118/2119 27010G15KT 9999 NSW FEW030 BKN060 AUTOMATED SENSOR METWATCH 2200 TIL 2208');
      expect(taf.forecasts.length, 4);
      expect(taf.forecasts[1].lowestSignificantCloudBase, 2000);
      expect(taf.forecasts[2].lowestSignificantCloudBase, 1500);
      expect(taf.forecasts[3].lowestSignificantCloudBase, 6000);
      for (final f in taf.forecasts) {
        expect(f.data[RawGroups.unknownKey], isNull, reason: f.raw);
      }
    });

    test('grid winds of Antarctic and Pacific bases', () {
      final taf = TafRaw.parse('TAF NZSP 210855Z 2109/2209 03007KT 4800 IC BR SCT007 OVC030 QNH2880INS ALL WINDS GRID '
          'TEMPO 2109/2112 0800 -SG FZFG OVC007 BECMG 2112/2114 08009KT 9000 IC SCT010 BKN030 QNH2878INS GRID26009KT');
      expect(taf.forecasts.length, 3);
      expect(taf.forecasts[2].lowestSignificantCloudBase, 3000);
    });

    test('change groups glued, split or misspelt by the station', () {
      final taf = TafRaw.parse('TAF VIAW 220930Z 2218/2312 08005KT 2000 BR SCT010 OVC080 BECMG2302/2304 10010KT 4000 BR BKN080 '
          'FM 230600 12010KT 9999 SCT030 BEMCG 2308/2310 VRB03KT 6000 HZ/BR SCT030 TEMPO2310/2312 3000 VC SH BKN020');
      expect(taf.forecasts.length, 5);
      expect(taf.forecasts[4].lowestSignificantCloudBase, 2000);
      for (final f in taf.forecasts) {
        expect(f.data[RawGroups.unknownKey], isNull, reason: f.raw);
      }
    });

    test('groups without wind, visibility or clouds do not crash', () {
      final taf = TafRaw.parse('TAF EDDV 280500Z 2806/2906 26009KT 9999 BKN020 TEMPO 2806/2810 BKN008 BECMG 2810/2812 4000 BR');
      expect(taf.forecasts[1].wind, isNull);
      expect(taf.forecasts[1].visibility, isNull);
      expect(taf.forecasts[2].sky_condition, isNull);
    });

    test('Australian forecast lists end the reading', () {
      final taf = TafRaw.parse('TAF AYPY 212140Z 2200/2224 32006KT 9999 -SHRA SCT018 BKN040 INTER 2202/2208 3000 +SHRA BKN010 '
          'T 27 25 26 26 Q 1008 1007 1005 1006');
      expect(taf.forecasts.length, 2);
      expect(taf.forecasts[1].lowestSignificantCloudBase, 1000);
      expect(taf.forecasts[1].data[RawGroups.unknownKey], isNull);
    });
  });
}
