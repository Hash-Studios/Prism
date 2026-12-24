import 'package:flutter/widgets.dart';

/// Keeps links that Android pushes before the app router exists.
///
/// When Prism's task is in Recents but its process was killed, a widget or tile tap recreates the old Activity from
/// its first intent and sends the new link with `onNewIntent`. Flutter pushes that link while `main` still starts up,
/// before any Router listens, so the binding drops it. Install this right after the binding, then [drain] it once the
/// deep link dispatcher exists.
class LaunchLinkBuffer with WidgetsBindingObserver {
  final List<Uri> _links = <Uri>[];
  bool _drained = false;
  bool _initialLinkHandled = false;

  /// True once a tapped link opened the app or arrived while it started.
  bool get hasLink => _initialLinkHandled;

  /// True when a tapped link has already been seen or is waiting in [defaultRouteName] before the router builds.
  bool hasLaunchLink({String? defaultRouteName}) {
    if (_initialLinkHandled) return true;
    final String raw = (defaultRouteName ?? '').trim();
    if (raw.isEmpty) return false;
    final Uri? uri = Uri.tryParse(raw);
    return uri == null || isLaunchLink(uri);
  }

  /// True when [link] is a deep link rather than the default root launcher route.
  static bool isLaunchLink(Uri link) {
    if (link.query.isNotEmpty) return true;
    if (link.path == '/') return false;
    if (link.path.isEmpty) {
      final String scheme = link.scheme.toLowerCase();
      return scheme.isNotEmpty && scheme != 'http' && scheme != 'https';
    }
    return true;
  }

  void install() => WidgetsBinding.instance.addObserver(this);

  /// Records that a link arrived through the router after [drain].
  void markLinkReceived() {
    _initialLinkHandled = true;
  }

  bool claimInitialLink(Uri link) {
    if (!isLaunchLink(link)) return false;
    if (_initialLinkHandled) return false;
    _initialLinkHandled = true;
    return true;
  }

  @override
  Future<bool> didPushRouteInformation(RouteInformation routeInformation) async {
    if (_drained) return false;
    _initialLinkHandled = true;
    _links.add(routeInformation.uri);
    return true;
  }

  /// Gives each kept link to [open] in arrival order. Later links go to the router.
  void drain(void Function(Uri link) open) {
    if (_drained) return;
    _drained = true;
    WidgetsBinding.instance.removeObserver(this);
    final List<Uri> links = List<Uri>.of(_links);
    _links.clear();
    links.forEach(open);
  }
}
