/// Owned by one global calendar tab. Only the presentation and filter index
/// are safe to persist. A search and its scroll position stay in memory.
class CalendarDayView {
  bool expanded = false;
  int filter = 0;
  String query = '';
  double offset = 0;

  void reset() {
    expanded = false;
    filter = 0;
    query = '';
    offset = 0;
  }
}
