import '../data/vector_document.dart';

/// Both local sources use the same explicit condition, states and atomic
/// rule replacement. Source addressing and task receipts remain source-specific.
abstract class LocalProposals {
  LocalProposals(this.data, this._field) : space = data['activeWs'];
  final JsonObject data;
  final String _field;
  final Object? space;
  static const markers = ['#задача', '#дело'];

  static bool accepts(String marker, String text) =>
      markers.contains(marker) &&
      text.startsWith(marker) &&
      text.length > marker.length &&
      text[marker.length].trim().isEmpty &&
      text.substring(marker.length).trim().isNotEmpty;

  bool readable(JsonObject current);
  JsonObject get scope;
  List<JsonObject> get pending;

  List get _rows => data[_field] as List? ?? const [];
  Iterable<JsonObject> get _rules {
    final address = scope;
    return _rows.whereType<JsonObject>().where(
      (r) =>
          r['space'] == space &&
          address.entries.every((e) => r[e.key] == e.value),
    );
  }

  JsonObject? get rule => _rules.singleOrNull;
  bool get available {
    if (!readable(data) || data[_field] != null && data[_field] is! List) {
      return false;
    }
    final row = rule;
    return row == null
        ? _rules.isEmpty
        : markers.contains(row['marker']) &&
              row['enabled'] is bool &&
              row['items'] is List;
  }

  String get marker => rule?['marker'] ?? markers.first;
  bool get enabled => available && rule?['enabled'] == true;
  Iterable<JsonObject> get items => available
      ? (rule?['items'] as List? ?? const []).whereType<JsonObject>()
      : const [];

  void Function() configure(String value, {required bool enable}) {
    if (!available || !markers.contains(value)) {
      throw StateError('Правило недоступно.');
    }
    return replaceRule({
      ...?rule,
      'space': space,
      ...scope,
      'enabled': enable,
      'marker': value,
      'items': rule?['items'] ?? [],
    });
  }

  void Function() decide(JsonObject item, {required bool dismiss}) {
    if (!pending.contains(item)) throw StateError('Предложение уже разобрано.');
    final next = List<dynamic>.of(rule!['items']);
    next[next.indexOf(item)] = {
      ...item,
      'state': dismiss
          ? 'dismissed'
          : item['state'] == 'new'
          ? 'later'
          : 'new',
    };
    return replaceRule({...rule!, 'items': next});
  }

  void Function() replaceRule(JsonObject rule) {
    final previous = data[_field];
    final old = this.rule;
    final next = List<dynamic>.of(_rows);
    if (old == null) {
      next.add(rule);
    } else {
      next[next.indexOf(old)] = rule;
    }
    data[_field] = next;
    return () {
      if (!identical(next, data[_field])) return;
      if (previous == null) {
        data.remove(_field);
      } else {
        data[_field] = previous;
      }
    };
  }
}

String textRevision(String body) {
  var value = 0xcbf29ce484222325;
  for (final unit in body.codeUnits) {
    value = (value ^ unit) * 0x100000001b3;
  }
  return '${body.length}:${value.toRadixString(16)}';
}
