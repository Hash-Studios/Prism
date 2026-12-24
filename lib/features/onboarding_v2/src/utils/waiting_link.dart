import 'package:Prism/core/router/deep_link_action_entity.dart';
import 'package:Prism/core/router/deep_link_route_catalog.dart';
import 'package:Prism/core/router/short_link_resolver.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';

enum WaitingLinkKind { wallpaper, profile, folder, invite }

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
  PageLinkIntent(:final path) => switch (DeepLinkRouteCatalog.match(Uri.parse(path))?.target) {
    DeepLinkPageTarget.wallpaperDetail => const WaitingLink(WaitingLinkKind.wallpaper),
    DeepLinkPageTarget.profile => const WaitingLink(WaitingLinkKind.profile),
    DeepLinkPageTarget.folder || DeepLinkPageTarget.folderInvite => const WaitingLink(WaitingLinkKind.folder),
    _ => null,
  },
  _ => null,
};

/// Anyone can write a link, and this image fills the sign-in page. Only the hosts that serve Prism's walls may.
bool _isTrustedPreview(WallpaperSource source, String url) {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'https' || uri.userInfo.isNotEmpty) return false;
  return switch (source) {
    WallpaperSource.prism => isSafePrismThumbnailUrl(url),
    WallpaperSource.wallhaven => uri.host == 'wallhaven.cc' || uri.host.endsWith('.wallhaven.cc'),
    WallpaperSource.pexels => uri.host == 'images.pexels.com',
    _ => false,
  };
}
