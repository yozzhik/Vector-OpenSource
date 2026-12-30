const _months = [
  'янв',
  'фев',
  'мар',
  'апр',
  'мая',
  'июн',
  'июл',
  'авг',
  'сен',
  'окт',
  'ноя',
  'дек',
];

final _isoDay = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// Calendar days have no offset. Never reinterpret timestamps as local days.
String shortCalendarDate(String value, String today) {
  if (value.length != 10 || !_isoDay.hasMatch(value)) return value;
  final year = value.substring(0, 4);
  final month = int.parse(value.substring(5, 7));
  final day = int.parse(value.substring(8));
  final date = DateTime.utc(int.parse(year), month, day);
  if (date.month != month || date.day != day) return value;
  final suffix = today.startsWith('$year-') ? '' : ' $year';
  return '$day ${_months[month - 1]}$suffix';
}
