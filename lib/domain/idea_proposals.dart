part of 'ideas.dart';

/// Schema 1 prepends strings. An offset from the tail locates the source
/// without walking old text on capture. Only removal shifts older offsets.
/// Identity is (idea, workspace, ideaId), never the text or the offset.
class IdeaProposals extends LocalProposals {
  IdeaProposals(JsonObject data) : super(data, 'ideaProposals');

  @override
  JsonObject get scope => const {'type': 'idea'};

  @override
  bool readable(JsonObject current) =>
      identical(current, data) &&
      space is String &&
      space != '' &&
      current['activeWs'] == space &&
      (current['workspaces'] as List)
              .whereType<Map>()
              .where((s) => s['id'] == space)
              .length ==
          1 &&
      current['ideas'] is List;

  @override
  bool get available {
    if (!super.available) return false;
    final links = data['ideaTaskIds'];
    final size = (data['ideas'] as List).length;
    if (links != null && (links is! List || links.length != size)) return false;
    final row = rule;
    return row == null || row['size'] == size;
  }

  @override
  void Function() configure(String value, {required bool enable}) {
    final undo = super.configure(value, enable: enable);
    rule!['size'] = (data['ideas'] as List).length;
    return undo;
  }

  int? _index(JsonObject item) {
    final offset = item['offset'];
    final length = (data['ideas'] as List).length;
    return offset is int && offset >= 0 && offset < length
        ? length - 1 - offset
        : null;
  }

  @override
  List<JsonObject> get pending {
    final links = data['ideaTaskIds'];
    final result = <JsonObject>[];
    for (final item in items) {
      if (item['state'] != 'new' && item['state'] != 'later') continue;
      final index = _index(item);
      // A manual task or a partially confirmed review is also a receipt.
      if (index != null && (links == null || links[index] == null)) {
        result.add(item);
      }
    }
    return result;
  }

  /// Validate a snapshot in two passes, including collisions with receipts.
  Iterable<({JsonObject item, int index})> get resolved sync* {
    final ids = <Object?>{}, offsets = <Object?>{};
    final repeatedIds = <Object?>{}, repeatedOffsets = <Object?>{};
    for (final item in items) {
      if (!ids.add(item['ideaId'])) repeatedIds.add(item['ideaId']);
      if (!offsets.add(item['offset'])) repeatedOffsets.add(item['offset']);
    }
    for (final item in pending) {
      if (repeatedIds.contains(item['ideaId']) ||
          repeatedOffsets.contains(item['offset'])) {
        continue;
      }
      final index = _verifiedIndex(item);
      if (index != null) yield (item: item, index: index);
    }
  }

  int? resolveIndex(JsonObject item) {
    if (!pending.contains(item)) return null;
    final single = items
        .where(
          (e) => e['ideaId'] == item['ideaId'] || e['offset'] == item['offset'],
        )
        .singleOrNull;
    return identical(single, item) ? _verifiedIndex(item) : null;
  }

  int? _verifiedIndex(JsonObject item) {
    if (item['invalidated'] == true ||
        item['ideaId'] is! String ||
        item['ideaId'] == '' ||
        !LocalProposals.markers.contains(item['marker'])) {
      return null;
    }
    final index = _index(item)!;
    final text = data['ideas'][index];
    return text is String &&
            LocalProposals.accepts(item['marker'], text) &&
            textRevision(text) == item['revision']
        ? index
        : null;
  }

  /// Called once inside the same mutation as the string and its task links.
  /// A later edit can invalidate a proposal, never enqueue an old thought.
  void Function()? change(int? index, String? text, String Function()? nextId) {
    final rules = data['ideaProposals'];
    if (rules == null || rules is List && rules.isEmpty) return null;
    if (!available || rule == null) {
      throw StateError('Проверьте правило и связи мыслей в этом пространстве.');
    }
    final current = rule!;
    final size = (data['ideas'] as List).length;
    final previous = current['items'] as List;
    if (index == null) {
      final match = enabled && LocalProposals.accepts(marker, text!);
      List next = previous;
      if (match) {
        final id = nextId?.call();
        if (id == null || id.isEmpty || items.any((i) => i['ideaId'] == id)) {
          throw StateError(
            'Не удалось определить новую мысль. Повторите сохранение.',
          );
        }
        next = [
          <String, dynamic>{
            'ideaId': id,
            'offset': size,
            'state': 'new',
            'marker': marker,
            'revision': textRevision(text),
          },
          ...previous,
        ];
      }
      return replaceRule({...current, 'size': size + 1, 'items': next});
    }
    final offset = size - index - 1;
    if (text != null) {
      final position = previous.indexWhere(
        (e) => e is Map && e['offset'] == offset,
      );
      if (position < 0 || data['ideas'][index] == text) return null;
      final next = List<dynamic>.of(previous);
      next[position] = <String, dynamic>{
        ...next[position] as Map,
        'invalidated': true,
      };
      return replaceRule({...current, 'items': next});
    }
    final next = <dynamic>[];
    for (final item in previous) {
      if (item is! JsonObject || item['offset'] is! int) {
        throw StateError('Проверьте связи мыслей.');
      }
      if (item['offset'] == offset) continue;
      next.add(
        item['offset'] < offset
            ? item
            : <String, dynamic>{...item, 'offset': item['offset'] - 1},
      );
    }
    return replaceRule({...current, 'size': size - 1, 'items': next});
  }
}
