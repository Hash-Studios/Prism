import 'package:Prism/core/router/app_router.dart';

/// Who can open a route. `PlatformAccountGuard` reads [routeAccess] for guarded stack navigation.
enum RouteAccess {
  /// Anyone, also when guest browsing is off: startup, sign-in and legal pages.
  open,

  /// Guests can view it while `guestBrowsingAllowed` is on. The content is public or stays on this device. Actions that
  /// need an account still ask for sign-in with `requireSignedInAction`.
  public,

  /// Anyone with a session, also a nameless one (`NamelessSession`). The guard makes one when there is none.
  session,

  /// An account from Google, Apple or email: the page is about what other people see.
  account,

  /// The person's own data. The guard needs a session; the rules and the page check the owner.
  owner,

  /// Admins only. The route also keeps its `AdminGuard`.
  admin,
}

/// The access rule of every page route in [AppRouter], by route name. A route that is not here needs an account, and
/// `test/core/router/route_access_test.dart` fails until it gets a row.
///
/// A [RouteAccess.public] row needs firestore.rules to let a signed-out user read what the page shows.
const Map<String, RouteAccess> routeAccess = <String, RouteAccess>{
  SplashWidgetRoute.name: RouteAccess.open,
  OnboardingV2ShellRoute.name: RouteAccess.open,
  AboutRoute.name: RouteAccess.open,
  NotFoundRoute.name: RouteAccess.open,

  DashboardRoute.name: RouteAccess.public,
  HomeTabRoute.name: RouteAccess.public,
  SearchTabRoute.name: RouteAccess.public,
  SearchRoute.name: RouteAccess.public,
  CollectionTabRoute.name: RouteAccess.public,
  WallpaperDetailRoute.name: RouteAccess.public,
  WotdArchiveRoute.name: RouteAccess.public,
  ShareInRoute.name: RouteAccess.public,
  PremiumRoute.name: RouteAccess.public,
  ClockPreviewRoute.name: RouteAccess.public,
  SettingsRoute.name: RouteAccess.public,
  LayoutSettingsRoute.name: RouteAccess.public,
  ThemeViewRoute.name: RouteAccess.public,
  CollectionViewRoute.name: RouteAccess.public,
  MoodRoute.name: RouteAccess.public,
  EditorsChoiceRoute.name: RouteAccess.public,
  GalleryRoute.name: RouteAccess.public,
  WallRequestsRoute.name: RouteAccess.public,
  WeeklyChallengeRoute.name: RouteAccess.public,
  DropsRoute.name: RouteAccess.public,
  PlaceRoute.name: RouteAccess.public,
  DropDetailRoute.name: RouteAccess.public,
  DropPreviewRoute.name: RouteAccess.public,
  // Creator search shows its own sign-in prompt to a guest. Profiles and usernames are public reads.
  UserSearchRoute.name: RouteAccess.public,
  ProfileRoute.name: RouteAccess.public,
  // creatorDirectory, folderTrending and publicFolders are public reads.
  CreatorsRoute.name: RouteAccess.public,
  FoldersDiscoverRoute.name: RouteAccess.public,
  // A guest sees a public folder only. A private folder stays owner or member only (rules and page check it).
  FolderRoute.name: RouteAccess.public,
  // A guest sees the favourites and history on this device. The Folders and Downloads tabs show a sign-in prompt.
  LibraryRoute.name: RouteAccess.public,

  // profiles/*/followers and profiles/*/following need a session.
  FollowersRoute.name: RouteAccess.session,
  FollowingListRoute.name: RouteAccess.session,
  FolderInviteRoute.name: RouteAccess.account,
  AiTabRoute.name: RouteAccess.session,
  DownloadWallpaperRoute.name: RouteAccess.session,
  WallpaperFilterRoute.name: RouteAccess.session,
  DeepLinkInputRoute.name: RouteAccess.session,
  ReviewPhotoPreviewRoute.name: RouteAccess.account,
  UploadWallRoute.name: RouteAccess.account,
  QuickTileSettingsRoute.name: RouteAccess.session,
  AutoRotateRoute.name: RouteAccess.session,
  IosShortcutsGuideRoute.name: RouteAccess.session,
  WallpaperPositionRoute.name: RouteAccess.session,
  LiveWallpaperRoute.name: RouteAccess.session,
  DailyMomentRoute.name: RouteAccess.session,
  DailyChestRoute.name: RouteAccess.session,
  SpinWheelRoute.name: RouteAccess.session,
  ShopRoute.name: RouteAccess.session,
  LeaderboardRoute.name: RouteAccess.session,
  DrawRoute.name: RouteAccess.account,

  RewardsTabRoute.name: RouteAccess.owner,
  RewardsRoute.name: RouteAccess.owner,
  CoinHistoryRoute.name: RouteAccess.owner,
  EditProfilePanelRoute.name: RouteAccess.account,
  SharePrismRoute.name: RouteAccess.account,
  BlockedAccountsRoute.name: RouteAccess.account,
  FavouriteWallpaperRoute.name: RouteAccess.owner,
  DownloadRoute.name: RouteAccess.owner,
  EditWallRoute.name: RouteAccess.account,
  CreatorStatsRoute.name: RouteAccess.account,
  ReviewRoute.name: RouteAccess.account,
  NotificationRoute.name: RouteAccess.owner,
  PrismWrappedRoute.name: RouteAccess.owner,

  AdminReviewRoute.name: RouteAccess.admin,
  SwipeReviewRoute.name: RouteAccess.admin,
  FullScreenImageRoute.name: RouteAccess.admin,
  FirestoreTelemetryRoute.name: RouteAccess.admin,
  PromoCodesAdminRoute.name: RouteAccess.admin,
  DebugPanelRoute.name: RouteAccess.admin,
};
