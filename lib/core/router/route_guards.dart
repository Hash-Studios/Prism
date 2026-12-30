import 'package:Prism/auth/nameless_session.dart';
import 'package:Prism/core/auth/guest_browsing_policy.dart';
import 'package:Prism/core/router/auth_navigation_continuation.dart';
import 'package:Prism/core/router/route_access.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:auto_route/auto_route.dart';

/// Needs an account from Google, Apple or email. Asks for sign-in, then opens the page.
class SignedInGuard extends AutoRouteGuard {
  const SignedInGuard();

  @override
  void onNavigation(NavigationResolver resolver, StackRouter router) {
    if (app_state.prismUser.hasAccount) {
      resolver.next();
      return;
    }
    final continuation = AuthNavigationContinuation.of(router);
    if (!continuation.isResuming && !continuation.isCancelled(resolver.route)) {
      continuation.defer(resolver, router: router);
    }
    resolver.next(false);
  }
}

/// Needs a session, also a nameless one. Makes one when there is none, and asks for sign-in only when that fails.
class SessionGuard extends AutoRouteGuard {
  const SessionGuard();

  static const Duration _wait = Duration(seconds: 6);

  @override
  Future<void> onNavigation(NavigationResolver resolver, StackRouter router) async {
    if (app_state.prismUser.loggedIn ||
        (NamelessSession.canStart &&
            await NamelessSession.ensure(source: 'route').timeout(_wait, onTimeout: () => false))) {
      resolver.next();
      return;
    }
    const SignedInGuard().onNavigation(resolver, router);
  }
}

/// Applies [routeAccess] to guarded stack navigation. Tab navigation may bypass guards; guest handling there is page-level.
class PlatformAccountGuard extends AutoRouteGuard {
  const PlatformAccountGuard();

  @override
  void onNavigation(NavigationResolver resolver, StackRouter router) {
    switch (routeAccess[resolver.route.name] ?? RouteAccess.account) {
      case RouteAccess.open:
      case RouteAccess.public when guestBrowsingAllowed:
        resolver.next();
      case RouteAccess.public || RouteAccess.session || RouteAccess.owner:
        const SessionGuard().onNavigation(resolver, router);
      case RouteAccess.account || RouteAccess.admin:
        const SignedInGuard().onNavigation(resolver, router);
    }
  }
}

class AdminGuard extends AutoRouteGuard {
  const AdminGuard();

  @override
  void onNavigation(NavigationResolver resolver, StackRouter router) {
    if (!app_state.prismUser.hasAccount) {
      const SignedInGuard().onNavigation(resolver, router);
      return;
    }
    if (app_state.isAdminUser()) {
      resolver.next();
      return;
    }
    router.pushPath('/not-found');
    resolver.next(false);
  }
}
