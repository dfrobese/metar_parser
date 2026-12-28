import 'metar_raw_parser.dart';

/// Group by group reading of raw METAR and TAF text.
///
/// Every group is recognised on its own, in any order: real reports carry
/// groups the format does not foresee (a second altimeter, runway state, sea
/// state, military colour codes, national appendices) or put known ones in
/// another order (`COR AUTO`). A group that is not recognised is set aside
/// under [unknownKey] and reading goes on, so one odd group never loses the
/// rest of the report. Nothing is made up: a missing group stays missing.
///
/// The result uses the keys of [MetarTafRawElement] (space-separated groups
/// per key, in the order of the report) plus the extra keys below.
class RawGroups {
  /// Groups that were not recognised.
  static const unknownKey = 'unknown';
  static const recentWeatherKey = 'recentWeather';
  static const runwayStateKey = 'runwayState';
  static const seaStateKey = 'seaState';
  static const colourKey = 'colour';
  /// Groups sent as missing (`//`, `////SM`, `//////`, `M`, `R/////////`).
  static const missingKey = 'missing';
  /// Notes inside a group that are not part of the format (US military
  /// `WND 230V300 AFT 2210`, `GRID28009KT`, `ALL WINDS GRID`, `LIMITED METWATCH`).
  static const noteKey = 'note';

  static final _space = RegExp(r'\s+');

  static final _mode = RegExp(r'^(COR|AUTO|NIL|CNL|AMD|RTD|CC[A-Z]|AA[A-Z]|RR[A-Z])$');
  static final _station = RegExp(r'^[A-Z][A-Z0-9]{3}$');
  static final _time = RegExp(r'^\d{6}Z$');
  static final _validity = RegExp(r'^\d{4}/\d{4}$');

  static final _wind = RegExp(r'^(\d{3}|VRB|/{3})(P?\d{2,3}|//)(G(P?\d{2,3}|//))?(KT|MPS|KMH)$');
  static final _windVariation = RegExp(r'^\d{3}V\d{3}$');
  static final _visMetric = RegExp(r'^\d{4}(NDV|[NESW]{1,2}|//)?$');
  static final _visMiles = RegExp(r'^[PM]?(\d{1,2}|\d{1,2}/\d{1,2})SM$');
  static final _visWholeMiles = RegExp(r'^\d$');
  static final _visFractionMiles = RegExp(r'^\d/\d{1,2}SM$');
  static final _visKm = RegExp(r'^\d{1,2}KM$');
  static final _visMissing = RegExp(r'^/{4}(NDV)?$');
  static final _rvr = RegExp(r'^R\d{2}[LRC]?/([PM]?\d{4}(V[PM]?\d{4})?(FT)?(/?[UDN])?|/{4,5}[UDN]?)$');
  static final _runwayState =
      RegExp(r'^(R\d{2}[LRC]?/([0-9/]{6}|CLRD[0-9/]{2}|SNOCLO)|R/SNOCLO|SNOCLO|R\d{2}[LRC]?/{6}|\d{8})$');
  static final _cloud = RegExp(r'^/?(FEW|SCT|BKN|OVC|VV|///)(\d{3}|///)(CB|TCU|///)?$|^///(CB|TCU)$');
  static final _skyClear = RegExp(r'^/?(SKC|CLR|NSC|NCD)$');
  // Wind without unit (`09010`, knots), only where the wind belongs.
  static final _windNoUnit = RegExp(r'^(\d{3}|VRB)\d{2}(G\d{2})?$');
  static final _temperature = RegExp(r'^(M?\d{2}|//)/(M?\d{2}|//)?$');
  static final _altimeter = RegExp(
      r'^((Q|A)(\d{4}|////)|Q\d{4}\.\d|A\d{2}\.\d{2}|QNH\d{3,4}(INS|HPA)?|QFE\d{3,4}(\.\d)?(/\d{3,4})?)$');
  static final _colour = RegExp(r'^(BLACK)?(BLU|WHT|GRN|YLO1|YLO2|YLO|AMB|RED)\+?$');
  static final _seaState = RegExp(r'^W(M?\d{2}|//)(/(S[0-9/]|H[0-9/]{1,3})|///)$');
  static final _windShearGroup = RegExp(r'^WS\d{3}/\d{5,6}(KT|MPS)$');
  static final _windShearRunway = RegExp(r'^(R|RWY)\d{2}[LRC]?$');
  static final _icingTurbulence = RegExp(r'^[56]\d{5}$');
  static final _temperatureForecast = RegExp(r'^T[XN]?M?\d{2}/\d{4}Z?$');
  static final _friction = RegExp(r'^FS\d{5}$');

  static const _codes = 'DZ|RA|SN|SG|IC|PL|GR|GS|UP|BR|FG|FU|DU|SA|HZ|PY|VA|PO|SQ|FC|SS|DS';
  static final _weather = RegExp(
      '^(\\+|-)?(VC)?(MI|BC|DR|BL|FZ|PR|SH|TS){0,2}(($_codes){1,4})\$|^(\\+|-)?(VC)?(TS|SH|FZ|BL|DR)\$');
  static final _recentWeather = RegExp('^(\\+|-)?RE(MI|BC|DR|BL|FZ|PR|SH|TS)?(($_codes){0,4}|//)\$');
  static final _missing = RegExp(r'^(/{2,}(SM|KT)?|M|MM|R/+|RE//)$');
  static final _estimatedWind = RegExp(r'^E((\d{3}|VRB)\d{2,3}(G\d{2,3})?(KT|MPS|KMH))$');
  static final _cloudAmount = RegExp(r'^(FEW|SCT|BKN|OVC)$');

  /// Words that start an appendix to the end of the report: what follows is
  /// kept as remark, not read as groups.
  static const _appendixStart = {
    'RMK', 'AUTOMATED', 'LAST', 'NXT', 'NEXT', 'AMD', 'COR', 'BY', 'TIL', 'OBS', // US military
    'T', 'Q', // Australian forecast lists: T 29 28 27 26 Q 1009 1007
    'TAF', // a second TAF run on to the first
  };

  // ------------------------------------------------------------------ METAR

  /// The groups of a METAR or SPECI.
  static Map<String, String?> metar(String text) {
    final out = <String, String?>{'raw': text.trim()};
    final t = text.trim().split(_space).where((s) => s.isNotEmpty).toList();
    var i = _header(t, out, metar: true);
    while (i < t.length) {
      final g = t[i];
      if (g == 'RMK') {
        out[MetarTafRawElement.remark.name] = t.sublist(i).join(' ');
        break;
      }
      if (g == 'NOSIG' || g == 'BECMG' || g == 'TEMPO') {
        // Trend up to the remarks.
        var end = t.indexOf('RMK', i);
        if (end < 0) end = t.length;
        out[MetarTafRawElement.changeMetar.name] = t.sublist(i, end).join(' ');
        i = end;
        continue;
      }
      i = _group(t, i, out, metar: true);
    }
    return out;
  }

  // ------------------------------------------------------------------ TAF

  /// The groups of a TAF, one map per forecast group: first the header with
  /// the base forecast, then each change group (`BECMG`, `TEMPO`, `PROB30`,
  /// `PROB40 TEMPO`, `FM281200`, `INTER`) under the key `change_indicator`.
  static List<Map<String, String?>> taf(String text) {
    final t = text.trim().split(_space).where((s) => s.isNotEmpty).toList();
    if (t.isEmpty || t.first != 'TAF') t.insert(0, 'TAF');
    _repairTaf(t);
    final segments = <List<String>>[];
    var appendix = -1; // index of the first appendix word, -1 none yet
    var current = <String>[];
    for (var i = 0; i < t.length; i++) {
      final g = t[i];
      if (appendix < 0 && i > 0 && _startsAppendix(t, i)) appendix = i;
      final startsGroup = appendix < 0 &&
          i > 1 &&
          (g == 'BECMG' ||
              g == 'INTER' ||
              (g == 'TEMPO' && !(current.length == 1 && current.first.startsWith('PROB'))) ||
              RegExp(r'^PROB\d{2}$').hasMatch(g) ||
              RegExp(r'^FM\d{6}$').hasMatch(g));
      if (startsGroup && current.isNotEmpty) {
        segments.add(current);
        current = <String>[];
      }
      current.add(g);
    }
    if (current.isNotEmpty) segments.add(current);

    final result = <Map<String, String?>>[];
    for (var s = 0; s < segments.length; s++) {
      final seg = segments[s];
      final out = <String, String?>{'raw': seg.join(' ')};
      var i = 0;
      if (s == 0) {
        i = _header(seg, out, metar: false);
      } else {
        // Change indicator, then the validity of the group.
        var indicator = seg[0];
        i = 1;
        if (indicator.startsWith('PROB') && i < seg.length && (seg[i] == 'TEMPO' || seg[i] == 'INTER')) {
          indicator = '$indicator ${seg[i]}';
          i++;
        }
        out[MetarTafRawElement.change_indicator.name] = indicator;
        if (i < seg.length && _validity.hasMatch(seg[i])) {
          out[MetarTafRawElement.endurance.name] = seg[i];
          i++;
        }
      }
      while (i < seg.length) {
        if (_startsAppendix(seg, i)) {
          final rest = seg.sublist(i);
          final m = RegExp(r'^(COR|AMD) (\d{4})$').firstMatch(rest.take(2).join(' '));
          if (m != null) {
            out[MetarTafRawElement.correctionAt.name] = m[0];
            if (rest.length > 2) out[MetarTafRawElement.remark.name] = rest.sublist(2).join(' ');
          } else {
            out[MetarTafRawElement.remark.name] = rest.join(' ');
          }
          break;
        }
        i = _group(seg, i, out, metar: false);
      }
      result.add(out);
    }
    return result;
  }

  /// Station errors in the change groups, repaired in place: `BECMG2302/2304`,
  /// `TEMPO2213/2217`, `FM 211800`, `?BECMG`, `BECMF 2114/2116`.
  static void _repairTaf(List<String> t) {
    final glued = RegExp(r'^(BECMG|TEMPO|INTER|PROB\d{2})(\d{4}/\d{4})$');
    for (var i = 0; i < t.length; i++) {
      final g = t[i].replaceAll(RegExp(r'^\?+'), '');
      if (g.isEmpty) {
        t[i] = '//';
        continue;
      }
      t[i] = g;
      final m = glued.firstMatch(g);
      if (m != null) {
        t.replaceRange(i, i + 1, [m[1]!, m[2]!]);
      } else if (g == 'FM' && i + 1 < t.length && RegExp(r'^\d{6}$').hasMatch(t[i + 1])) {
        t.replaceRange(i, i + 2, ['FM${t[i + 1]}']);
      } else if (RegExp(r'^B[BECMG]{3,4}$').hasMatch(g) &&
          g != 'BECMG' &&
          i + 1 < t.length &&
          _validity.hasMatch(t[i + 1])) {
        t[i] = 'BECMG';
      }
    }
  }

  static bool _startsAppendix(List<String> t, int i) {
    final g = t[i];
    if (!_appendixStart.contains(g)) return false;
    if (g == 'TAF' && i <= 1) return false;
    if ((g == 'T' || g == 'Q') && !(i + 1 < t.length && RegExp(r'^M?\d{2,4}$').hasMatch(t[i + 1]))) return false;
    // AMD and COR are header words in front of the station.
    if ((g == 'AMD' || g == 'COR') && i <= 2) return false;
    return true;
  }

  // ------------------------------------------------------------------ shared

  /// Report type, modifiers, station, issue time and (TAF) validity; returns
  /// the index of the first group after them.
  static int _header(List<String> t, Map<String, String?> out, {required bool metar}) {
    var i = 0;
    void modes() {
      while (i < t.length && _mode.hasMatch(t[i])) {
        _add(out, MetarTafRawElement.mode.name, t[i]);
        i++;
      }
    }

    if (i < t.length && (t[i] == 'METAR' || t[i] == 'SPECI' || t[i] == 'TAF')) {
      out[metar ? MetarTafRawElement.typeMetar.name : MetarTafRawElement.typeTaf.name] = t[i];
      i++;
    }
    modes();
    if (i < t.length && _station.hasMatch(t[i]) && !_mode.hasMatch(t[i])) {
      out[MetarTafRawElement.station.name] = t[i];
      i++;
    }
    modes();
    if (i < t.length && (_time.hasMatch(t[i]) || RegExp(r'^[0-3]\d[0-2]\d[0-5]\d$').hasMatch(t[i]))) {
      out[MetarTafRawElement.published.name] = t[i];
      i++;
    }
    modes();
    if (!metar && i < t.length && _validity.hasMatch(t[i])) {
      out[MetarTafRawElement.endurance.name] = t[i];
      i++;
    }
    modes();
    return i;
  }

  /// Reads the group at [i] into [out]; returns the index after it.
  static int _group(List<String> t, int i, Map<String, String?> out, {required bool metar}) {
    final g = t[i];
    final next = i + 1 < t.length ? t[i + 1] : null;
    final weatherKey = metar ? MetarTafRawElement.weatherMetar.name : MetarTafRawElement.weatherTaf.name;
    final windKey = MetarTafRawElement.windGusts.name;

    // Groups run together by the station (`04015KT9999`, `AUTO18025G34KT`):
    // split where both parts are groups of their own.
    if (!_known(g)) {
      final split = _splitGlued(g);
      if (split != null) {
        t.replaceRange(i, i + 1, split);
        return i; // read the parts on the next calls
      }
    }
    final estimated = _estimatedWind.firstMatch(g);
    if (estimated != null) {
      t[i] = estimated[1]!; // Mexico: E00000KT, estimated wind
      return i;
    }
    // Groups split by the station: `OVC 080`, `FEW018 CB`, `VC SH`, `QFE 988.4`.
    if (_cloudAmount.hasMatch(g) && next != null && RegExp(r'^\d{3}(CB|TCU)?$').hasMatch(next)) {
      t.replaceRange(i, i + 2, ['$g$next']);
      return i;
    }
    if ((g == 'CB' || g == 'TCU') && out[MetarTafRawElement.clouds.name] != null) {
      final clouds = out[MetarTafRawElement.clouds.name]!;
      if (RegExp(r'(FEW|SCT|BKN|OVC)\d{3}$').hasMatch(clouds)) {
        out[MetarTafRawElement.clouds.name] = '$clouds$g';
        return i + 1;
      }
    }
    if (g == 'VC' && next != null && _weather.hasMatch('VC$next')) {
      t.replaceRange(i, i + 2, ['VC$next']);
      return i;
    }
    if (g == 'QFE' && next != null && RegExp(r'^\d{3,4}(\.\d)?$').hasMatch(next)) {
      t.replaceRange(i, i + 2, ['QFE$next']);
      return i;
    }
    // Military notes inside a group.
    if (g == 'WND' || g == 'METWATCH' || (g.startsWith('GRID') && g.length > 4)) {
      var j = i + 1;
      if (g == 'WND') {
        while (j < t.length &&
            (_wind.hasMatch(t[j]) || _windVariation.hasMatch(t[j]) || t[j] == 'AFT' || RegExp(r'^\d{4}Z?$').hasMatch(t[j]))) {
          j++;
        }
      }
      _add(out, noteKey, t.sublist(i, j).join(' '));
      return j;
    }
    if (g == 'LIMITED' && next == 'METWATCH') {
      _add(out, noteKey, 'LIMITED METWATCH');
      return i + 2;
    }
    if (g == 'ALL' && next == 'WINDS' && i + 2 < t.length && t[i + 2] == 'GRID') {
      _add(out, noteKey, 'ALL WINDS GRID');
      return i + 3;
    }
    // QNH split by the station: Q 1008, Q10 09, Q1 009.
    final q = RegExp(r'^Q(\d{0,3})$').firstMatch(g);
    if (q != null && next != null && RegExp(r'^\d{1,4}$').hasMatch(next) && q[1]!.length + next.length == 4) {
      t.replaceRange(i, i + 2, ['Q${q[1]}$next']);
      return i;
    }
    // Temperature run together with the altimeter: 19/18A3007.
    final ta = RegExp(r'^((M?\d{2})/(M?\d{2}))((Q|A)\d{4})$').firstMatch(g);
    if (ta != null) {
      t.replaceRange(i, i + 1, [ta[1]!, ta[4]!]);
      return i;
    }
    // Weather run together with a slash: BR/HZ.
    if (g.contains('/') && g.split('/').every((p) => p.isNotEmpty && _weather.hasMatch(p))) {
      for (final p in g.split('/')) {
        _add(out, weatherKey, p);
      }
      return i + 1;
    }
    if (_windNoUnit.hasMatch(g) && !out.containsKey(windKey) && !out.containsKey(MetarTafRawElement.visibility.name)) {
      out[windKey] = '${g}KT';
      return i + 1;
    }

    if (_mode.hasMatch(g)) {
      _add(out, MetarTafRawElement.mode.name, g);
    } else if (_wind.hasMatch(g) && !out.containsKey(MetarTafRawElement.windGusts.name)) {
      out[MetarTafRawElement.windGusts.name] = g;
    } else if (_windVariation.hasMatch(g)) {
      out[MetarTafRawElement.windVaries.name] = g;
    } else if (g == 'CAVOK') {
      _add(out, MetarTafRawElement.clouds.name, g);
    } else if (_visWholeMiles.hasMatch(g) && next != null && _visFractionMiles.hasMatch(next)) {
      _add(out, MetarTafRawElement.visibility.name, '$g $next'); // 1 1/2SM
      return i + 2;
    } else if (_visMetric.hasMatch(g) || _visMiles.hasMatch(g) || _visKm.hasMatch(g)) {
      _add(out, MetarTafRawElement.visibility.name, g);
    } else if (_visMissing.hasMatch(g)) {
      out[MetarTafRawElement.visibility.name] ??= '////';
    } else if (_rvr.hasMatch(g)) {
      _add(out, MetarTafRawElement.rvr.name, g);
    } else if (_runwayState.hasMatch(g)) {
      _add(out, runwayStateKey, g);
    } else if (_missing.hasMatch(g) && g != '//') {
      if (g == '////SM') out[MetarTafRawElement.visibility.name] ??= '////';
      _add(out, missingKey, g);
    } else if (g == '//' || g == 'NSW' || _weather.hasMatch(g)) {
      _add(out, weatherKey, g);
    } else if (_recentWeather.hasMatch(g)) {
      _add(out, recentWeatherKey, g);
    } else if (_cloud.hasMatch(g) || _skyClear.hasMatch(g)) {
      _add(out, MetarTafRawElement.clouds.name, g.startsWith('/') && !g.startsWith('///') ? g.substring(1) : g);
    } else if (_temperature.hasMatch(g) && metar) {
      out[MetarTafRawElement.temperature.name] = g;
    } else if (_altimeter.hasMatch(g)) {
      _add(out, MetarTafRawElement.altimeter.name, g);
    } else if (g.endsWith('INS') && RegExp(r'^QNH\d{4}INS$').hasMatch(g)) {
      _add(out, MetarTafRawElement.altimeter.name, g);
    } else if (_colour.hasMatch(g)) {
      _add(out, colourKey, g);
    } else if (_seaState.hasMatch(g)) {
      _add(out, seaStateKey, g);
    } else if (_windShearGroup.hasMatch(g) || g == 'WSCONDS') {
      _add(out, MetarTafRawElement.windSheer.name, g);
    } else if (g == 'WS' && next != null) {
      // WS R07 / WS RWY07 / WS ALL RWY
      if (next == 'ALL' && i + 2 < t.length && t[i + 2] == 'RWY') {
        _add(out, MetarTafRawElement.windSheer.name, 'WS ALL RWY');
        return i + 3;
      }
      if (_windShearRunway.hasMatch(next)) {
        _add(out, MetarTafRawElement.windSheer.name, 'WS $next');
        return i + 2;
      }
      _add(out, unknownKey, g);
    } else if (!metar && _icingTurbulence.hasMatch(g)) {
      _add(out, MetarTafRawElement.icingTurboGroup.name, g);
    } else if (!metar && _temperatureForecast.hasMatch(g)) {
      _add(out, MetarTafRawElement.temperatureChange.name, g);
    } else if (_friction.hasMatch(g)) {
      _add(out, MetarTafRawElement.frictionState.name, g);
    } else {
      _add(out, unknownKey, g);
    }
    return i + 1;
  }

  static bool _known(String g) =>
      _wind.hasMatch(g) ||
      _windVariation.hasMatch(g) ||
      g == 'CAVOK' ||
      _visMetric.hasMatch(g) ||
      _visMiles.hasMatch(g) ||
      _visKm.hasMatch(g) ||
      _rvr.hasMatch(g) ||
      _weather.hasMatch(g) ||
      _cloud.hasMatch(g) ||
      _skyClear.hasMatch(g) ||
      _temperature.hasMatch(g) ||
      _altimeter.hasMatch(g) ||
      _mode.hasMatch(g);

  static final _gluedWind = RegExp(r'^(.*?)((\d{3}|VRB)\d{2,3}(G\d{2,3})?(KT|MPS))(.*)$');

  /// Parts of a run-together group, or null.
  static List<String>? _splitGlued(String g) {
    final m = _gluedWind.firstMatch(g);
    if (m == null) return null;
    final before = m[1]!, wind = m[2]!, after = m[6]!;
    if (before.isEmpty && after.isEmpty) return null;
    if (before.isNotEmpty && !_mode.hasMatch(before)) return null;
    if (after.isNotEmpty && !_known(after)) return null;
    return [if (before.isNotEmpty) before, wind, if (after.isNotEmpty) after];
  }

  static void _add(Map<String, String?> out, String key, String group) {
    final old = out[key];
    out[key] = old == null || old.isEmpty ? group : '$old $group';
  }
}
