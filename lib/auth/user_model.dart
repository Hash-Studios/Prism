import 'package:Prism/auth/badge_model.dart';
import 'package:Prism/auth/transaction_model.dart';
import 'package:Prism/core/purchases/subscription_tier.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:json_annotation/json_annotation.dart';

part 'user_model.g.dart';

Map<String, dynamic> _mapData(Object? data) {
  if (data is Map<String, dynamic>) {
    return data;
  }
  if (data is Map) {
    return data.map((key, value) => MapEntry(key.toString(), value));
  }
  return <String, dynamic>{};
}

List<String> _toStringList(Object? value) {
  if (value is List) {
    return value.whereType<Object?>().map((Object? e) => e?.toString() ?? '').where((e) => e.isNotEmpty).toList();
  }
  return <String>[];
}

Map<String, String> _toStringMap(Object? value) {
  if (value is Map) {
    final Map<String, String> out = <String, String>{};
    for (final MapEntry<Object?, Object?> e in value.entries) {
      final String key = e.key?.toString() ?? '';
      if (key.isEmpty || e.value == null) continue;
      out[key] = e.value.toString();
    }
    return out;
  }
  return <String, String>{};
}

List<Badge> _toBadgeList(Object? value) {
  if (value is! List) return <Badge>[];
  return value
      .whereType<Map>()
      .map((Map e) => e.map((k, v) => MapEntry(k.toString(), v)))
      .map(Badge.fromJson)
      .toList(growable: false);
}

List<PrismTransaction> _toTransactionList(Object? value) {
  if (value is! List) return <PrismTransaction>[];
  return value
      .whereType<Map>()
      .map((Map e) => e.map((k, v) => MapEntry(k.toString(), v)))
      .map(PrismTransaction.fromJson)
      .toList(growable: false);
}

String _resolveTierValue({required bool premium, required Object? raw}) {
  final SubscriptionTier parsed = SubscriptionTier.fromValue(raw?.toString());
  if (parsed != SubscriptionTier.free) {
    return parsed.name;
  }
  return premium ? SubscriptionTier.pro.name : SubscriptionTier.free.name;
}

/// Usernames drop spaces and punctuation, the same rule edit profile enforces.
String sanitizeUsername(String raw) => raw.replaceAll(RegExp(r'(?: |[^\w\s])+'), '');

@JsonSerializable(explicitToJson: true)
class PrismUsersV2 {
  String username;
  String email;
  String id;
  String createdAt;
  bool premium;
  String lastLoginAt;
  Map<String, String> links;
  List<String> followers;
  List<String> following;
  String profilePhoto;
  String bio;
  bool loggedIn;

  /// The account the app made by itself. The person has not signed in with Google or Apple.
  bool nameless;
  List<Badge> badges;
  List<String> subPrisms;
  int coins;
  List<PrismTransaction> transactions;
  String name;
  String? coverPhoto;
  String subscriptionTier;
  String uploadsWeekStart;
  int uploadsThisWeek;

  PrismUsersV2({
    required this.username,
    required this.email,
    required this.id,
    required this.createdAt,
    required this.premium,
    required this.lastLoginAt,
    required this.links,
    required this.followers,
    required this.following,
    required this.profilePhoto,
    required this.bio,
    required this.loggedIn,
    this.nameless = false,
    required this.badges,
    required this.subPrisms,
    required this.coins,
    required this.transactions,
    required this.name,
    this.coverPhoto,
    this.subscriptionTier = 'free',
    this.uploadsWeekStart = '',
    this.uploadsThisWeek = 0,
  });

  /// Signed in with Google, Apple or email. What other people see, and what moves coins between people, needs this.
  @JsonKey(includeToJson: false, includeFromJson: false)
  bool get hasAccount => loggedIn && !nameless;

  factory PrismUsersV2.fromJson(Map<String, dynamic> json) => _$PrismUsersV2FromJson(json);
  factory PrismUsersV2.fromMapWithUser(Map<String, dynamic> raw, User user) {
    final data = _mapData(raw);
    final bool rawPremium = data['premium'] as bool? ?? false;
    final String tierValue = _resolveTierValue(premium: rawPremium, raw: data['subscriptionTier']);
    final bool premium = SubscriptionTier.fromValue(tierValue).isPaid || rawPremium;
    return PrismUsersV2(
      name: (data['name'] ?? user.displayName ?? '').toString(),
      username: sanitizeUsername((data['username'] ?? user.displayName ?? '').toString()),
      email: (data['email'] ?? user.email ?? '').toString(),
      // The doc is keyed by the auth uid; its own "id" field can be blank or missing.
      id: user.uid,
      createdAt: data['createdAt'].toString(),
      premium: premium,
      lastLoginAt: data['lastLoginAt']?.toString() ?? DateTime.now().toUtc().toIso8601String(),
      links: _toStringMap(data['links']),
      followers: _toStringList(data['followers']),
      following: _toStringList(data['following']),
      profilePhoto: (data['profilePhoto'] ?? user.photoURL ?? '').toString(),
      bio: (data['bio'] ?? '').toString(),
      loggedIn: true,
      nameless: user.isAnonymous,
      badges: _toBadgeList(data['badges']),
      subPrisms: _toStringList(data['subPrisms']),
      coins: data['coins'] as int? ?? 0,
      transactions: _toTransactionList(data['transactions']),
      coverPhoto: data['coverPhoto']?.toString(),
      subscriptionTier: tierValue,
      uploadsWeekStart: data['uploadsWeekStart']?.toString() ?? '',
      uploadsThisWeek: data['uploadsThisWeek'] as int? ?? 0,
    );
  }
  Map<String, dynamic> toJson() => _$PrismUsersV2ToJson(this);
}
