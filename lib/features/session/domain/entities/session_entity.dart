class SessionEntity {
  const SessionEntity({
    required this.userId,
    required this.loggedIn,
    this.nameless = false,
    required this.premium,
    required this.subscriptionTier,
  });

  final String userId;
  final bool loggedIn;
  final bool nameless;
  final bool premium;
  final String subscriptionTier;

  /// See `PrismUsersV2.hasAccount`.
  bool get hasAccount => loggedIn && !nameless;

  static const SessionEntity guest = SessionEntity(
    userId: '',
    loggedIn: false,
    premium: false,
    subscriptionTier: 'free',
  );
}
