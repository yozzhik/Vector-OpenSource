import 'vector_document.dart';

/// Civil dates and the literal clock inputs, including incomplete text.
/// An unconfirmed interval is never an occurrence on the calendar.
class EventDraft {
  const EventDraft({
    required this.start,
    required this.end,
    required this.allDay,
    required this.begin,
    required this.finish,
    required this.zone,
    required this.availability,
    required this.editingTime,
  });
  final String start, end, begin, finish;
  final String? zone, availability;
  final bool allDay, editingTime;

  JsonObject encode() => {
    'start': start,
    'end': end,
    'begin': begin,
    'finish': finish,
    'allDay': allDay,
    'zone': zone,
    'availability': availability,
    'editingTime': editingTime,
  };

  static EventDraft? read(Object? raw) {
    if (raw case {
      'start': final String start,
      'end': final String end,
      'begin': final String begin,
      'finish': final String finish,
      'allDay': final bool allDay,
      'zone': final String? zone,
      'availability': final String? availability,
      'editingTime': final bool editingTime,
    }) {
      bool day(String value) {
        final d = DateTime.tryParse('${value}T00:00:00Z');
        return d != null &&
            value.length == 10 &&
            d.toIso8601String().split('T').first == value;
      }

      if (!day(start) || !day(end) || begin.length > 5 || finish.length > 5) {
        return null;
      }
      return EventDraft(
        start: start,
        end: end,
        begin: begin,
        finish: finish,
        zone: zone,
        allDay: allDay,
        availability: availability,
        editingTime: editingTime,
      );
    }
    return null;
  }
}
