import 'package:Prism/core/router/deep_link_action_entity.dart';
import 'package:Prism/core/router/deep_link_route_catalog.dart';
import 'package:Prism/core/router/short_link_resolver.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';

/// [folderInvite] needs an account. Guests can open the public ones.
enum WaitingLinkKind { wallpaper, profile, folder, folderInvite, invite }

/// What the welcome page says about the link that opened the app.
class WaitingLink {
  const WaitingLink(this.kind, {this.imageUrl = ''});

  final WaitingLinkKind kind;

  /// The shared wallpaper's preview. Empty when the link carries none that is safe to show.
  final String imageUrl;

  /// An invite pays out on sign-in and opens Rewards, so it does not cut onboarding short.
  bool get endsOnboarding => kind != WaitingLinkKind.invite;
}

/// Null for a link that the welcome page does not name, such as a settings page, or a short link that did not resolve.
/// That link still opens after onboarding.
Future<WaitingLink?> resolveWaitingLink(
  DeepLinkActionEntity? action, {
  ShortLinkResolver shortLinks = const ShortLinkResolver(),
}) async => switch (action) {
  // The dispatcher already asked for this code, so the answer comes from the resolver's cache.
  ShortCodeIntent(:final code) => switch (await shortLinks.resolve(code)) {
    ShortLinkResolved(:final action) => _named(action),
    ShortLinkFailed() => null,
  },
  _ => _named(action),
};

WaitingLink? _named(DeepLinkActionEntity? action) => switch (action) {
  ShareLinkIntent(:final source, :final thumbnailUrl) => WaitingLink(
    WaitingLinkKind.wallpaper,
    imageUrl: _isTrustedPreview(source, thumbnailUrl) ? thumbnailUrl : '',
  ),
  UserLinkIntent() => const WaitingLink(WaitingLinkKind.profile),
  ReferLinkIntent() => const WaitingLink(WaitingLinkKind.invite),
  PageLinkIntent(:final path) => switch (_pageTarget(path)) {
    DeepLinkPageTarget.wallpaperDetail => const WaitingLink(WaitingLinkKind.wallpaper),
    DeepLinkPageTarget.profile => const WaitingLink(WaitingLinkKind.profile),
    DeepLinkPageTarget.folder => const WaitingLink(WaitingLinkKind.folder),
    DeepLinkPageTarget.folderInvite => const WaitingLink(WaitingLinkKind.folderInvite),
    _ => null,
  },
  _ => null,
};

DeepLinkPageTarget? _pageTarget(String path) {
  final Uri? uri = Uri.tryParse(path);
  return uri == null ? null : DeepLinkRouteCatalog.match(uri)?.target;
}

/// Anyone can write a link, and this image fills the sign-in page. Only the hosts that serve Prism's walls may.
bool _isTrustedPreview(WallpaperSource source, String url) {
  if (url.isEmpty || url != url.trim()) return false;
  final Uri? uri = Uri.tryParse(url);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      (uri.hasPort && uri.port != 443) ||
      uri.hasFragment ||
      !uri.pathSegments.any((segment) => segment.isNotEmpty)) {
    return false;
  }
  return switch (source) {
    WallpaperSource.prism => isSafePrismThumbnailUrl(url),
    WallpaperSource.wallhaven => const <String>{'th.wallhaven.cc', 'w.wallhaven.cc'}.contains(uri.host),
    WallpaperSource.pexels => uri.host == 'images.pexels.com',
    _ => false,
  };
}
