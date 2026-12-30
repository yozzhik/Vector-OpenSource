import '../../data/vector_document.dart' show JsonObject;

/// Only geometry belongs in local-tabs. Never serialize queries or note text.
class LabLayout {
  static const normal = 264.0;
  double width = normal;
  bool hidden = false;
  LabLayout();
  LabLayout.read(JsonObject prefs) {
    final raw = prefs['width'];
    if (raw is num && raw.isFinite) width = raw.clamp(212, 440).toDouble();
    hidden = prefs['hidden'] == true;
  }
  JsonObject encode() => {
    if (width != normal) 'width': width.round(),
    if (hidden) 'hidden': true,
  };
}
