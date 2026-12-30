import 'app_page.dart';

/// One visited destination.
typedef AppRoute = ({AppPage page, String? id});

/// Where the user has been: a linear history with a position, as in a
/// browser. A new destination drops the forward branch.
class NavigationHistory {
  NavigationHistory({AppRoute? start})
    : _routes = [start ?? (page: AppPage.overview, id: null)];

  final List<AppRoute> _routes;
  static const limit = 40;
  List<AppRoute> get routes => List.unmodifiable(_routes);

  NavigationHistory.restore(List<AppRoute> routes, int position)
    : _routes = routes.take(limit).toList() {
    if (_routes.isEmpty) reset();
    _position = position.clamp(0, _routes.length - 1);
  }
  int _position = 0;

  AppRoute get current => _routes[_position];
  int get position => _position;
  bool get canBack => _position > 0;
  bool get canForward => _position + 1 < _routes.length;

  /// Remember where to return within this page without adding a Back step.
  void replaceCurrent(AppRoute route) => _routes[_position] = route;

  /// Visits [route]. Returns false when it is already the current one.
  bool go(AppRoute route) {
    if (route == current) return false;
    _routes
      ..removeRange(_position + 1, _routes.length)
      ..add(route);
    if (_routes.length > limit) _routes.removeAt(0);
    _position = _routes.length - 1;
    return true;
  }

  bool back() {
    if (!canBack) return false;
    _position--;
    return true;
  }

  bool forward() {
    if (!canForward) return false;
    _position++;
    return true;
  }

  /// A different space is another world: start over at the overview.
  void reset() {
    _routes
      ..clear()
      ..add((page: AppPage.overview, id: null));
    _position = 0;
  }
}
