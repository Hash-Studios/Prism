import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/constants/app_constants.dart';
import 'package:Prism/core/network/prism_http_client.dart';
import 'package:Prism/core/platform/share_service.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/share/share_text.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/data/offline/bundled_wallpapers.dart';
import 'package:Prism/features/public_profile/domain/creator_label.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

const String _shareDomain = 'prismwalls.com';

String safeWallpaperShareThumbnail(String id, WallpaperSource source, String thumbUrl) {
  if (BundledWallpapers.isStarterIdentity(id, source)) return thumbUrl;
  if (source == WallpaperSource.wallhaven || source == WallpaperSource.pexels) return thumbUrl;
  if (source != WallpaperSource.prism || !isSafePrismThumbnailUrl(thumbUrl)) return '';
  return thumbUrl;
}

class _CanonicalLinkBuilder {
  const _CanonicalLinkBuilder();

  Uri wallpaper({required String id, required WallpaperSource source, required String thumbUrl}) {
    return Uri.https(_shareDomain, '/share', <String, String>{
      'id': id,
      'source': source.wireValue,
      'provider': source.legacyProviderString,
      'thumb': thumbUrl,
    });
  }

  Uri user({required String identifier}) {
    return Uri.https(_shareDomain, '/user/${Uri.encodeComponent(identifier)}');
  }

  Uri refer({required String userId}) {
    return Uri.https(_shareDomain, '/refer/${Uri.encodeComponent(userId)}');
  }
}

class _ShortLinkService {
  const _ShortLinkService();

  static const int _maxMemoEntries = 128;
  static final Expando<_ShortLinkMemoStore> _stores = Expando<_ShortLinkMemoStore>('prism_short_link_memo');

  static _ShortLinkMemoStore _storeFor(http.Client client) {
    final _ShortLinkMemoStore? existing = _stores[client];
    if (existing != null) return existing;
    final _ShortLinkMemoStore created = _ShortLinkMemoStore();
    _stores[client] = created;
    return created;
  }

  static Object? _canonicalize(Object? value) {
    if (value is Map) {
      final List<String> keys = value.keys.map((Object? k) => k.toString()).toList()..sort();
      return <String, Object?>{for (final String key in keys) key: _canonicalize(value[key])};
    }
    if (value is List) {
      return value.map(_canonicalize).toList(growable: false);
    }
    return value;
  }

  static String _memoKey({
    required String type,
    required Uri canonicalUri,
    Map<String, dynamic>? payload,
    Map<String, dynamic>? preview,
  }) => jsonEncode(
    _canonicalize(<String, Object?>{
      'type': type,
      'canonical_url': canonicalUri.toString(),
      'payload': payload ?? const <String, dynamic>{},
      'preview': preview ?? const <String, dynamic>{},
    }),
  );

  Future<Uri> createShortLink({
    required String type,
    required Uri canonicalUri,
    Map<String, dynamic>? payload,
    Map<String, dynamic>? preview,
  }) {
    final http.Client client = PrismHttpClient.client;
    final _ShortLinkMemoStore store = _storeFor(client);
    final String key = _memoKey(type: type, canonicalUri: canonicalUri, payload: payload, preview: preview);
    final Uri? cached = store.read(key);
    if (cached != null) return Future<Uri>.value(cached);

    final Future<Uri>? existing = store.inFlight[key];
    if (existing != null) return existing;

    late final Future<Uri> request;
    request =
        _postShortLink(
          client: client,
          store: store,
          key: key,
          type: type,
          canonicalUri: canonicalUri,
          payload: payload,
          preview: preview,
        ).whenComplete(() {
          if (identical(store.inFlight[key], request)) {
            store.inFlight.remove(key);
          }
        });
    store.inFlight[key] = request;
    return request;
  }

  Future<Uri> _postShortLink({
    required http.Client client,
    required _ShortLinkMemoStore store,
    required String key,
    required String type,
    required Uri canonicalUri,
    Map<String, dynamic>? payload,
    Map<String, dynamic>? preview,
  }) async {
    final Uri endpoint = Uri.parse(shortLinkApiUrl);
    try {
      Future<http.Response> post() => client
          .post(
            endpoint,
            headers: const <String, String>{'Content-Type': 'application/json', 'Accept': 'application/json'},
            body: jsonEncode(<String, dynamic>{
              'type': type,
              'payload': payload ?? const <String, dynamic>{},
              'canonical_url': canonicalUri.toString(),
              'preview': preview ?? const <String, dynamic>{},
            }),
          )
          .timeout(const Duration(seconds: 6));
      http.Response response = await post();
      // The fallback link has a plain preview without the sender's name, so give a busy server one more try.
      if (response.statusCode >= 500) response = await post();

      if (response.statusCode < 200 || response.statusCode >= 300) {
        logger.w(
          'Short-link API non-success status',
          fields: <String, Object?>{
            'status': response.statusCode,
            'body': response.body,
            'canonical': canonicalUri.toString(),
          },
        );
        return canonicalUri;
      }

      final Object? decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        final Object? shortUrl = decoded['short_url'];
        if (shortUrl is String && shortUrl.isNotEmpty) {
          final Uri? parsed = Uri.tryParse(shortUrl);
          if (parsed != null) {
            store.write(key, parsed, maxEntries: _maxMemoEntries);
            return parsed;
          }
        }
      }
    } catch (error, stackTrace) {
      logger.w(
        'Short-link API request failed; falling back to canonical URL.',
        error: error,
        stackTrace: stackTrace,
        fields: <String, Object?>{'canonical': canonicalUri.toString()},
      );
    }

    return canonicalUri;
  }
}

class _ShortLinkMemoStore {
  final LinkedHashMap<String, Uri> entries = LinkedHashMap<String, Uri>();
  final Map<String, Future<Uri>> inFlight = <String, Future<Uri>>{};

  Uri? read(String key) {
    final Uri? found = entries[key];
    if (found == null) return null;
    entries.remove(key);
    entries[key] = found;
    return found;
  }

  void write(String key, Uri uri, {required int maxEntries}) {
    entries.remove(key);
    if (entries.length >= maxEntries) {
      entries.remove(entries.keys.first);
    }
    entries[key] = uri;
  }
}

const _CanonicalLinkBuilder _canonicalLinkBuilder = _CanonicalLinkBuilder();
const _ShortLinkService _shortLinkService = _ShortLinkService();

String canonicalWallpaperLink({
  required String id,
  required WallpaperSource source,
  String? url,
  required String thumbUrl,
}) => BundledWallpapers.isStarterIdentity(id, source)
    ? Uri.https(_shareDomain, '/').toString()
    : _canonicalLinkBuilder
          .wallpaper(id: id, source: source, thumbUrl: safeWallpaperShareThumbnail(id, source, thumbUrl))
          .toString();

void _trackDynamicLinkCreateResult({
  required ShareTypeValue shareType,
  required EventResultValue result,
  AnalyticsReasonValue? reason,
}) {
  try {
    unawaited(analytics.track(DynamicLinkCreateResultEvent(shareType: shareType, result: result, reason: reason)));
  } catch (error, stackTrace) {
    logger.w('Dynamic link analytics failed', error: error, stackTrace: stackTrace);
  }
}

Future<String> _buildShareableLink({
  required String type,
  required Uri canonicalUri,
  Map<String, dynamic>? payload,
  Map<String, dynamic>? preview,
}) async {
  final Uri resolved = await _shortLinkService.createShortLink(
    type: type,
    canonicalUri: canonicalUri,
    payload: payload,
    preview: preview,
  );
  return resolved.toString();
}

/// Creator and size for the link preview card. The worker reads the view and download counts itself.
Map<String, String> _wallpaperCardPreview(WallpaperCore? core) {
  final String? creator = shareSafeText(core?.authorName);
  final String photo = core?.authorPhoto?.trim() ?? '';
  final String resolution = core?.resolution?.trim() ?? '';
  return <String, String>{
    if (creator != null) 'creator_name': creator,
    if (photo.isNotEmpty) 'creator_photo_url': photo,
    if (resolution.isNotEmpty) 'resolution': resolution,
  };
}

/// Builds a share link for a wallpaper. It has no side effects besides analytics.
/// Returns null when the link cannot be created, so callers choose how to tell the user.
Future<String?> createDynamicLink(
  String id,
  WallpaperSource source,
  String? url,
  String thumbUrl, {
  String? title,
  WallpaperCore? core,
  required AppLocalizations l10n,
}) async {
  try {
    thumbUrl = safeWallpaperShareThumbnail(id, source, thumbUrl);
    final Uri canonical = Uri.parse(canonicalWallpaperLink(id: id, source: source, url: url, thumbUrl: thumbUrl));
    if (BundledWallpapers.isStarterIdentity(id, source)) {
      _trackDynamicLinkCreateResult(shareType: ShareTypeValue.wallpaper, result: EventResultValue.success);
      return canonical.toString();
    }
    final String link = await _buildShareableLink(
      type: 'share',
      canonicalUri: canonical,
      payload: <String, dynamic>{
        'id': id,
        'source': source.wireValue,
        'provider': source.legacyProviderString,
        'thumb': thumbUrl,
      },
      preview: <String, dynamic>{
        'title': shareSafeText(title) ?? l10n.coreWallpaperPreviewTitle,
        'description': l10n.coreWallpaperPreviewDescription,
        'image_source_url': thumbUrl,
        'provider': source.legacyProviderString,
        'wall_id': id,
        ..._wallpaperCardPreview(core),
      },
    );
    _trackDynamicLinkCreateResult(shareType: ShareTypeValue.wallpaper, result: EventResultValue.success);
    return link;
  } catch (error, stackTrace) {
    logger.e('Failed to create wallpaper dynamic link.', error: error, stackTrace: stackTrace);
    _trackDynamicLinkCreateResult(
      shareType: ShareTypeValue.wallpaper,
      result: EventResultValue.failure,
      reason: AnalyticsReasonValue.error,
    );
    return null;
  }
}

/// Creates the wallpaper link, copies it to the clipboard and shows a toast. Never throws.
Future<bool> copyWallpaperLink(
  String id,
  WallpaperSource source,
  String? url,
  String thumbUrl, {
  String? title,
  WallpaperCore? core,
  BuildContext? context,
  required AppLocalizations l10n,
}) async {
  if (context == null) {
    if (!app_state.prismUser.loggedIn) return false;
  } else if (!await requireSignedInAction(context) || !context.mounted) {
    return false;
  }
  final String userId = app_state.prismUser.id;
  final String? link = await createDynamicLink(id, source, url, thumbUrl, title: title, core: core, l10n: l10n);
  if (!app_state.prismUser.loggedIn || app_state.prismUser.id != userId || (context != null && !context.mounted)) {
    return false;
  }
  if (link == null) {
    toasts.error(l10n.coreWallpaperLinkCreateFailed);
    return false;
  }
  try {
    await Clipboard.setData(ClipboardData(text: l10n.coreShareWallpaperClipboard(link)));
  } catch (error, stackTrace) {
    logger.w('Failed to copy the wallpaper link.', error: error, stackTrace: stackTrace);
    toasts.error(l10n.coreWallpaperLinkCopyFailed);
    return false;
  }
  toasts.success(l10n.coreShareLinkCopied);
  return true;
}

/// Shares a link to the profile. [email] is unused: a link never holds an email address. Without a username it
/// opens the edit panel instead. The counts and up to 4 [gallery] thumbnails go on the link preview card.
/// Returns whether the link was made and handed to the share sheet. False when sign-in or a username is missing first.
Future<bool> createUserDynamicLink(
  String name,
  String username,
  String email,
  String bio,
  String userPhoto, {
  BuildContext? context,
  int? followerCount,
  int? wallpaperCount,
  List<String> gallery = const <String>[],
  required AppLocalizations l10n,
}) async {
  if (context == null) {
    if (!app_state.prismUser.loggedIn) return false;
  } else if (!await requireSignedInAction(context) || !context.mounted) {
    return false;
  }
  final String userId = app_state.prismUser.id;
  final String userIdentifier = username.trim();
  if (userIdentifier.isEmpty) {
    toasts.info(l10n.coreUsernameRequiredToShareProfile);
    if (context != null && context.mounted) unawaited(context.router.root.push(const EditProfilePanelRoute()));
    return false;
  }
  try {
    final Uri canonical = _canonicalLinkBuilder.user(identifier: userIdentifier);
    final String label = creatorLabel(name: name, username: userIdentifier, fallback: l10n.accountCreatorFallback);
    final String link = await _buildShareableLink(
      type: 'user',
      canonicalUri: canonical,
      payload: <String, dynamic>{'username': userIdentifier},
      preview: <String, dynamic>{
        'title': '$label (@$userIdentifier)',
        'description': bio.isNotEmpty ? bio : l10n.coreCreatorPreviewDescription,
        'image_source_url': userPhoto,
        'username': userIdentifier,
        'creator_name': label,
        'follower_count': ?followerCount,
        'wallpaper_count': ?wallpaperCount,
        if (gallery.isNotEmpty) 'gallery': gallery.take(4).toList(),
      },
    );

    if (!app_state.prismUser.loggedIn || app_state.prismUser.id != userId || (context != null && !context.mounted)) {
      return false;
    }
    await ShareService.shareText(text: l10n.coreShareProfileClipboard(link), context: context);
    _trackDynamicLinkCreateResult(shareType: ShareTypeValue.user, result: EventResultValue.success);
    return true;
  } catch (error, stackTrace) {
    logger.e('Failed to create user dynamic link.', error: error, stackTrace: stackTrace);
    _trackDynamicLinkCreateResult(
      shareType: ShareTypeValue.user,
      result: EventResultValue.failure,
      reason: AnalyticsReasonValue.error,
    );
    rethrow;
  }
}

/// A short link to a public folder. The preview shows the folder name and its 4-wall share image when the server
/// has made one, or the newest cover otherwise. Falls back to the canonical URL when the short-link service is down.
Future<String> createFolderLink({
  required String folderId,
  required String name,
  required String description,
  String shareImage = '',
  String coverImage = '',
}) => _buildShareableLink(
  type: 'page',
  canonicalUri: Uri.https(_shareDomain, '/folder/$folderId'),
  preview: <String, dynamic>{
    'title': name,
    'description': description,
    if (shareImage.isNotEmpty || coverImage.isNotEmpty)
      'image_source_url': shareImage.isNotEmpty ? shareImage : coverImage,
  },
);

/// A short link to a folder invite. It opens the join page in the app.
Future<String> createFolderInviteLink({
  required Uri canonicalLink,
  required String title,
  required String description,
  String coverImage = '',
}) => _buildShareableLink(
  type: 'page',
  canonicalUri: canonicalLink,
  preview: <String, dynamic>{
    'title': title,
    'description': description,
    if (coverImage.isNotEmpty) 'image_source_url': coverImage,
  },
);

/// Creates the invite link. The preview reads "Name invited you to Prism" and shows the inviter's photo.
Future<String> createSharingPrismLink(
  String userID, {
  String? inviterName,
  String? inviterPhoto,
  required AppLocalizations l10n,
}) async {
  final String? who = shareSafeText(inviterName);
  final String photo = inviterPhoto?.trim() ?? '';
  try {
    final Uri canonical = _canonicalLinkBuilder.refer(userId: userID);
    final String link = await _buildShareableLink(
      type: 'refer',
      canonicalUri: canonical,
      payload: <String, dynamic>{'userID': userID},
      preview: <String, dynamic>{
        'title': who == null ? l10n.coreJoinPrismPreviewTitle : l10n.coreInvitedToPrismTitle(who),
        'description': l10n.coreDownloadPrismPreviewDescription,
        'creator_name': ?who,
        if (who != null && photo.isNotEmpty) 'image_source_url': photo,
      },
    );

    _trackDynamicLinkCreateResult(shareType: ShareTypeValue.refer, result: EventResultValue.success);
    return link;
  } catch (error, stackTrace) {
    logger.e('Failed to create referral dynamic link.', error: error, stackTrace: stackTrace);
    _trackDynamicLinkCreateResult(
      shareType: ShareTypeValue.refer,
      result: EventResultValue.failure,
      reason: AnalyticsReasonValue.error,
    );
    rethrow;
  }
}
