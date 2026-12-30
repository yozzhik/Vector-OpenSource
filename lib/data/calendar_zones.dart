import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

// Only IANA identifiers with an explicit Windows mapping are accepted.
// UTC works on every platform. No local machine default for floating dates.
const calendarZones = {
  'UTC': 'UTC',
  'Europe/Moscow': 'Russian Standard Time',
  'Europe/Berlin': 'W. Europe Standard Time',
  'Europe/London': 'GMT Standard Time',
  'America/New_York': 'Eastern Standard Time',
  'Asia/Tokyo': 'Tokyo Standard Time',
};

// Windows SDK timezoneapi.h, DYNAMIC_TIME_ZONE_INFORMATION. The prefix is
// the 172-byte TIME_ZONE_INFORMATION, followed by key name and disabled bit.
final class _WinZone extends Struct {
  @Array(43)
  external Array<Int32> info;
  @Array(128)
  external Array<Uint16> name;
  @Uint8()
  external int disabled;
}

typedef _EnumNative = Uint32 Function(Uint32, Pointer<_WinZone>);
typedef _ConvertNative = Int32 Function(
  Pointer<_WinZone>,
  Pointer<Uint16>,
  Pointer<Uint16>,
);
final _dll = DynamicLibrary.open('api-ms-win-core-timezone-l1-1-0.dll');
final _enumerate = _dll
    .lookupFunction<_EnumNative, int Function(int, Pointer<_WinZone>)>(
      'EnumDynamicTimeZoneInformation',
    );
final _convert = _dll
    .lookupFunction<
      _ConvertNative,
      int Function(Pointer<_WinZone>, Pointer<Uint16>, Pointer<Uint16>)
    >('SystemTimeToTzSpecificLocalTimeEx');

/// Worker-scoped handles. Civil dates use UTC containers for arithmetic
/// only. A fold or a gap must not silently resolve to a different instant.
class CalendarZones {
  final _zones = <String, Pointer<_WinZone>>{};
  late final Pointer<Uint16> _scratch = calloc<Uint16>(16);
  bool _allocated = false;

  // Enumeration can touch the registry. Never restart at zone zero
  // for every additional TZID in the same file.
  int _next = 0;
  bool _exhausted = false;
  static final _supported = {
    for (final e in calendarZones.entries) e.value: e.key,
  };

  Pointer<_WinZone> _resolve(String zone) {
    if (!Platform.isWindows || !calendarZones.containsKey(zone)) {
      throw FormatException('Неизвестный пояс $zone');
    }
    if (!_dll.providesSymbol('EnumDynamicTimeZoneInformation') ||
        !_dll.providesSymbol('SystemTimeToTzSpecificLocalTimeEx')) {
      throw const FormatException('Нет системных правил пояса');
    }
    var ptr = calloc<_WinZone>();
    while (!_exhausted && _enumerate(_next++, ptr) == 0) {
      final name = ptr.ref.name;
      final id =
          _supported[String.fromCharCodes([
            for (int j = 0; j < 128 && name[j] != 0; j++) name[j],
          ])];
      if (id == null || _zones.containsKey(id)) continue;
      ptr.ref.disabled = 0;
      _zones[id] = ptr;
      if (id == zone) return ptr;
      ptr = calloc<_WinZone>();
    }
    _exhausted = true;
    calloc.free(ptr);
    throw FormatException('Пояс $zone недоступен');
  }

  DateTime civil(DateTime instant, String zone) {
    if (zone == 'UTC') return instant;
    final zonePtr = _zones[zone] ?? _resolve(zone);
    // SYSTEMTIME: year, month, dayOfWeek, day, hour, minute, second, ms.
    final input = _scratch;
    _allocated = true;
    input[0] = instant.year;
    input[1] = instant.month;
    input[3] = instant.day;
    input[4] = instant.hour;
    input[5] = instant.minute;
    input[6] = instant.second;
    final result = input + 8;
    if (_convert(zonePtr, input, result) == 0) {
      throw const FormatException('Дата вне диапазона пояса');
    }
    return DateTime.utc(
      result[0],
      result[1],
      result[3],
      result[4],
      result[5],
      result[6],
    );
  }

  // One review only. The rule, the derived DTEND and the final row can
  // all request the same verified local slot. Cache no failures.
  final _instants = <(String, DateTime), DateTime>{};
  DateTime instant(DateTime wall, String zone) {
    if (zone == 'UTC') return wall;
    return _instants[(zone, wall)] ??= _instant(wall, zone);
  }

  DateTime _instant(DateTime wall, String zone) {
    // Sample both sides of any transition in this supported zone set,
    // then verify each candidate by converting it back to wall time.
    final offsets = <Duration>{};
    for (final n in [-1, 0, 1]) {
      final sample = wall.add(Duration(days: n));
      offsets.add(civil(sample, zone).difference(sample));
    }
    final matches = offsets
        .map(wall.subtract)
        .where((candidate) => civil(candidate, zone) == wall)
        .toList();
    if (matches.isEmpty) {
      throw const FormatException('Несуществующее время при переводе часов');
    }
    if (matches.length > 1) {
      throw const FormatException('Неоднозначное время при переводе часов');
    }
    return matches.single;
  }

  void close() {
    for (final ptr in _zones.values) {
      calloc.free(ptr);
    }
    if (_allocated) calloc.free(_scratch);
  }
}
