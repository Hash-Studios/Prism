import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/router/route_access.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Set<RouteAccess>> _pageAccess(List<AutoRoute> routes, [String parent = '']) {
  final result = <String, Set<RouteAccess>>{};
  for (final route in routes.where((route) => route is! RedirectRoute)) {
    final path = route.path.startsWith('/')
        ? route.path
        : route.path.isEmpty
        ? parent
        : '$parent/${route.path}';
    result.putIfAbsent(path, () => {}).add(routeAccess[route.page.name]!);
    for (final entry in _pageAccess(route.children ?? [], path).entries) {
      result.putIfAbsent(entry.key, () => {}).addAll(entry.value);
    }
  }
  return result;
}

void main() {
  test('every page path has exactly one access value', () {
    for (final entry in _pageAccess(AppRouter().routes).entries) {
      expect(entry.value, hasLength(1), reason: entry.key);
    }
  });
}
