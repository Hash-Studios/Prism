import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/app_analytics.dart';
import 'package:Prism/core/analytics/events/analytics_user_properties.dart';
import 'package:Prism/logger/logger.dart';
import 'package:flutter/foundation.dart';

class AnalyticsIdentitySync {
  factory AnalyticsIdentitySync({AppAnalytics? analytics}) {
    if (analytics == null) {
      return _default;
    }
    return AnalyticsIdentitySync._(analytics);
  }

  AnalyticsIdentitySync._(this._fixedAnalytics);

  static final AnalyticsIdentitySync _default = AnalyticsIdentitySync._(null);

  /// Optional callback invoked whenever the identified user changes (sign-in, sign-out, or account switch) so
  /// downstream property sync caches can invalidate and re-send attributes after Mixpanel `reset()`.
  static void Function()? onIdentityChanged;

  static void resetDefault() {
    _default._pending = null;
    _default._generation++;
    _default._lastAppliedState = null;
    _default._lastAppliedTo = null;
    onIdentityChanged = null;
  }

  final AppAnalytics? _fixedAnalytics;
  Future<void>? _pending;
  int _generation = 0;
  _AnalyticsIdentityState? _lastAppliedState;
  AppAnalytics? _lastAppliedTo;

  Future<void> sync({
    required bool loggedIn,
    required String userId,
    required String subscriptionTier,
    required bool isPremium,
    required String sourceTag,
    bool nameless = false,
    bool Function()? isCurrent,
  }) {
    final _AnalyticsIdentityState state = _AnalyticsIdentityState.fromRaw(
      loggedIn: loggedIn,
      userId: userId,
      subscriptionTier: subscriptionTier,
      isPremium: isPremium,
      nameless: nameless,
    );

    final int generation = _generation;
    Future<void> apply() =>
        generation == _generation ? _apply(state, sourceTag, generation, isCurrent) : Future<void>.value();
    final Future<void> operation = _pending?.then((_) => apply()) ?? Future<void>.sync(apply);
    late final Future<void> settled;
    settled = operation.catchError((Object _) {}).whenComplete(() {
      if (identical(_pending, settled)) {
        _pending = null;
      }
    });
    _pending = settled;
    return operation;
  }

  Future<void> _apply(
    _AnalyticsIdentityState state,
    String sourceTag,
    int generation,
    bool Function()? isCurrent,
  ) async {
    bool aborted() => generation != _generation || (isCurrent != null && !isCurrent());
    if (aborted()) return;

    final AppAnalytics analytics = _fixedAnalytics ?? AnalyticsRuntime.instance;

    if (_lastAppliedState == state && identical(_lastAppliedTo, analytics)) {
      _logIdentitySync(
        message: 'Analytics identity sync skipped; state unchanged.',
        sourceTag: sourceTag,
        action: 'noop',
        state: state,
      );
      return;
    }

    final _AnalyticsIdentityState? previousState = _lastAppliedState;
    final bool identityChanged =
        previousState != null &&
        (previousState.isIdentified != state.isIdentified || previousState.userId != state.userId);
    // Invalidate before the first write so an aborted sync can never leave stale cached state behind.
    _lastAppliedState = null;
    _lastAppliedTo = null;

    if (!state.isIdentified) {
      await analytics.setUserId(null);
      // Mixpanel may have called reset() even if previousState was null or this sync later aborts.
      onIdentityChanged?.call();
      if (aborted()) return;
      await analytics.setUserProperty(
        name: AnalyticsUserProperty.subscriptionTier.wireName,
        value: state.subscriptionTier,
      );
      if (aborted()) return;
      await analytics.setUserProperty(
        name: AnalyticsUserProperty.isPremium.wireName,
        value: state.isPremium ? '1' : '0',
      );
      if (aborted()) return;
      await analytics.setUserProperty(name: AnalyticsUserProperty.loggedIn.wireName, value: '0');
      if (aborted()) return;
      _lastAppliedState = state;
      _lastAppliedTo = analytics;
      _logIdentitySync(
        message: 'Analytics identity reset applied.',
        sourceTag: sourceTag,
        action: 'reset',
        state: state,
      );
      return;
    }

    if ((previousState?.isIdentified ?? false) && previousState!.userId != state.userId) {
      await analytics.setUserId(null);
      onIdentityChanged?.call();
      if (aborted()) return;
    }
    await analytics.setUserId(state.userId);
    if (identityChanged || previousState == null) {
      onIdentityChanged?.call();
    }
    if (aborted()) return;
    await analytics.setUserProperty(
      name: AnalyticsUserProperty.subscriptionTier.wireName,
      value: state.subscriptionTier,
    );
    if (aborted()) return;
    await analytics.setUserProperty(name: AnalyticsUserProperty.isPremium.wireName, value: state.isPremium ? '1' : '0');
    if (aborted()) return;
    await analytics.setUserProperty(name: AnalyticsUserProperty.loggedIn.wireName, value: state.nameless ? '0' : '1');
    if (aborted()) return;
    _lastAppliedState = state;
    _lastAppliedTo = analytics;
    _logIdentitySync(
      message: 'Analytics identity identify applied.',
      sourceTag: sourceTag,
      action: 'identify',
      state: state,
    );
  }

  void _logIdentitySync({
    required String message,
    required String sourceTag,
    required String action,
    required _AnalyticsIdentityState state,
  }) {
    if (kReleaseMode) {
      return;
    }
    logger.d(
      message,
      tag: 'AnalyticsIdentity',
      fields: <String, Object?>{
        'source_tag': sourceTag,
        'action': action,
        'identified': state.isIdentified,
        if (state.isIdentified) 'user_id': state.userId,
        'subscription_tier': state.subscriptionTier,
        'is_premium': state.isPremium ? 1 : 0,
        'logged_in': state.isIdentified && !state.nameless ? 1 : 0,
      },
    );
  }
}

class _AnalyticsIdentityState {
  const _AnalyticsIdentityState({
    required this.isIdentified,
    required this.userId,
    required this.subscriptionTier,
    required this.isPremium,
    this.nameless = false,
  });

  final bool isIdentified;
  final String userId;
  final String subscriptionTier;
  final bool isPremium;

  /// Has an id, but the person has not signed in, so `logged_in` stays 0.
  final bool nameless;

  factory _AnalyticsIdentityState.fromRaw({
    required bool loggedIn,
    required String userId,
    required String subscriptionTier,
    required bool isPremium,
    bool nameless = false,
  }) {
    final String normalizedUserId = userId.trim();
    final String normalizedTier = subscriptionTier.trim().isEmpty ? 'free' : subscriptionTier.trim();
    final bool shouldIdentify = loggedIn && normalizedUserId.isNotEmpty;

    if (!shouldIdentify) {
      return _AnalyticsIdentityState(
        isIdentified: false,
        userId: '',
        subscriptionTier: normalizedTier,
        isPremium: isPremium,
      );
    }

    return _AnalyticsIdentityState(
      isIdentified: true,
      userId: normalizedUserId,
      subscriptionTier: normalizedTier,
      isPremium: isPremium,
      nameless: nameless,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is _AnalyticsIdentityState &&
        other.isIdentified == isIdentified &&
        other.userId == userId &&
        other.subscriptionTier == subscriptionTier &&
        other.isPremium == isPremium &&
        other.nameless == nameless;
  }

  @override
  int get hashCode => Object.hash(isIdentified, userId, subscriptionTier, isPremium, nameless);
}
