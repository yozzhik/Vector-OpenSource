import '../../data/vector_document.dart';
import '../../domain/daily_tasks.dart';

/// Local to one route in a working tab. A draft can survive a round trip
/// through search, but is never serialized into preferences or task data.
class DailyViewState {
  DailyViewState();

  DailyViewState.read(JsonObject data, {required bool home}) {
    filter =
        DailyFilter.values.where((f) => f.name == data['filter']).firstOrNull ??
        DailyFilter.all;
    byPriority = data['byPriority'] == true;
    if (home) {
      panelHidden = data['panelHidden'] == true;
      if (data['panelWidth'] case final num width when width.isFinite) {
        panelWidth = width.toDouble().clamp(176.0, 310.0);
      }
    }
    if (data['member'] case final String id when home && id.isNotEmpty) {
      member = id;
    }
    if (data['folded'] case final List rows) {
      folded.clear();
      for (final row in rows) {
        if (row case [String filterId, String groupId]) {
          final period = DailyFilter.values
              .where((f) => f.name == filterId)
              .firstOrNull;
          final group = DailyGroup.values
              .where((g) => g.name == groupId)
              .firstOrNull;
          if (period != null && group != null) folded.add((period, group));
        }
      }
    }
  }

  DailyFilter filter = DailyFilter.all;
  bool byPriority = false;
  bool panelHidden = false;
  double panelWidth = 212;
  DailyGroup? group;
  String? member;
  final folded = <(DailyFilter, DailyGroup)>{
    (DailyFilter.all, DailyGroup.archive),
  };
  double scroll = 0;
  String draft = '';
  String? due, priority;

  bool isFolded(DailyGroup group) => folded.contains((filter, group));

  JsonObject encode() => {
    if (filter != DailyFilter.all) 'filter': filter.name,
    if (member != null) 'member': member,
    if (byPriority) 'byPriority': true,
    if (panelHidden) 'panelHidden': true,
    if (panelWidth != 212) 'panelWidth': panelWidth,
    if (folded.length != 1 ||
        !folded.contains((DailyFilter.all, DailyGroup.archive)))
      'folded': [
        for (final (period, group) in folded) [period.name, group.name],
      ],
  };
}
