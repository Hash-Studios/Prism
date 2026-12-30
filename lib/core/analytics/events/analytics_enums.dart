import 'package:Prism/core/coins/coin_action.dart';
import 'package:Prism/core/platform/wallpaper_service.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_charge_mode.dart';
import 'package:Prism/features/hints/domain/feature_hint.dart';
import 'package:Prism/features/layout_prefs/domain/entities/layout_prefs.dart';
import 'package:Prism/features/personalized_feed/domain/entities/home_feed_chip.dart';
import 'package:Prism/features/public_profile/domain/entities/user_relation_kind.dart';
import 'package:Prism/features/readability/domain/readability.dart';
import 'package:Prism/features/wall_remix/domain/wall_remix.dart';
import 'package:Prism/features/wallpaper_detail/domain/entities/crop_spec.dart';
import 'package:Prism/features/watch_set/domain/entities/watch_format.dart';

extension WallpaperTargetWire on WallpaperTarget {
  String get wireValue => _snakeCase(name);
}

extension HintIdWire on HintId {
  String get wireValue => key;
}

extension HintDismissMethodWire on HintDismissMethod {
  String get wireValue => _snakeCase(name);
}

extension UserRelationKindWire on UserRelationKind {
  String get wireValue => _snakeCase(name);
}

extension ReadabilityZoneWire on ReadabilityZone {
  String get wireValue => _snakeCase(name);
}

extension ReadabilityFixKindWire on ReadabilityFixKind {
  String get wireValue => _snakeCase(name);
}

extension WallGridDensityWire on WallGridDensity {
  String get wireValue => _snakeCase(name);
}

extension HomeFeedChipWire on HomeFeedChip {
  String get wireValue => _snakeCase(name);
}

extension CoinEarnActionWire on CoinEarnAction {
  String get wireValue => _snakeCase(name);
}

extension CoinSpendActionWire on CoinSpendAction {
  String get wireValue => switch (this) {
    CoinSpendAction.wallpaperDownload => 'wallpaper_download',
    CoinSpendAction.premiumWallpaperDownload => 'premium_wallpaper_download',
    CoinSpendAction.aiGeneration => 'ai_generation',
    CoinSpendAction.premiumFilter => 'premium_filter',
    CoinSpendAction.premiumPreview24h => 'premium_preview_24h',
    CoinSpendAction.streakFreeze => 'streak_freeze',
    CoinSpendAction.liveWallpaperStyle => 'live_wallpaper_style',
    CoinSpendAction.autoRotatePass7d => 'auto_rotate_pass_7d',
    CoinSpendAction.dropWall => 'drop_wall',
    CoinSpendAction.dropPack => 'drop_pack',
    CoinSpendAction.boostWall => 'boost_wall',
    CoinSpendAction.giftPremiumPass => 'gift_premium_pass',
    CoinSpendAction.tipCreator => 'tip_creator',
    CoinSpendAction.creatorWallUnlock => 'creator_wall_unlock',
    CoinSpendAction.drawTicket => 'draw_ticket',
    CoinSpendAction.shopItem => 'shop_item',
    CoinSpendAction.spinWheel => 'spin_wheel',
    CoinSpendAction.questChest => 'quest_chest',
  };
}

extension AiChargeModeWire on AiChargeMode {
  String get wireValue => value;
}

extension RemixSourceTypeWire on RemixSourceType {
  String get wireValue => name;
}

extension CropPresetWire on CropPreset {
  String get wireValue => _snakeCase(name);
}

extension WatchFormatWire on WatchFormat {
  String get wireValue => id;
}

enum WatchGuideSourceValue {
  afterSave,
  sheet;

  String get wireValue => _snakeCase(name);
}

enum CommentRoleValue {
  author,
  creator,
  admin;

  String get wireValue => _snakeCase(name);
}

enum CoinPackOutcomeValue {
  granted,
  pending,
  cancelled,
  failed;

  String get wireValue => _snakeCase(name);
}

enum BinaryResultValue {
  success,
  failure;

  String get wireValue => _snakeCase(name);
}

enum AiApplyFromValue {
  hero,
  strip;

  String get wireValue => _snakeCase(name);
}

enum AiStylePickSource {
  row,
  sheet,
  onboarding;

  String get wireValue => _snakeCase(name);
}

enum PhotoJobModeValue {
  extend,
  upscale,
  restyle;

  String get wireValue => _snakeCase(name);
}

enum PhotoRestyleOutcomeValue {
  succeeded,
  failed;

  String get wireValue => _snakeCase(name);
}

enum SharedItemKindValue {
  prismLink,
  image,
  url;

  String get wireValue => _snakeCase(name);
}

enum ShareActionValue {
  set,
  fit,
  upload,
  save,
  failed,
  dismissed;

  String get wireValue => _snakeCase(name);
}

enum PhotoJobTargetValue {
  phone,
  desktop;

  String get wireValue => _snakeCase(name);
}

enum ImmersiveToggleSourceValue {
  tap,
  semantics;

  String get wireValue => _snakeCase(name);
}

enum FavouritePinSurfaceValue {
  library,
  detail;

  String get wireValue => _snakeCase(name);
}

enum RcOrFallbackValue {
  rcAttempt,
  fallbackOnly,
  rc;

  String get wireValue => _snakeCase(name);
}

enum LiveWallpaperStyleValue {
  drift,
  breathe,
  ripple,
  shimmer,

  /// Wire value '3d'.
  threeD,
  aurora,
  mesh,
  waves,
  plasma,
  starfield,
  video;

  String get wireValue => this == threeD ? '3d' : _snakeCase(name);
}

enum PaywallResultValue {
  placementOverriddenToV3,
  noOffering,
  notPresented,
  error,
  cancelled,
  purchased,
  restored,
  guestSignInRequired,
  rcError,
  paymentPending,
  unknown;

  String get wireValue => _snakeCase(name);

  bool get indicatesPurchase => this == PaywallResultValue.purchased;
}

enum SubscriptionEntitlementRefreshResultValue {
  success,
  failure;

  String get wireValue => _snakeCase(name);
}

enum SettingValue {
  animeWallpapers,
  aiWallpapers,
  sketchyWallpapers,
  recommendationsNotifications,
  haptics,
  shakeToReport,
  showTips,
  followingRow,
  matchSystemAccent;

  String get wireValue => _snakeCase(name);
}

enum AnalyticsActionValue {
  buyPremiumTapped,
  clearCacheTapped,
  restartAppTapped,
  restorePurchaseTapped,
  signInTapped,
  logoutTapped,
  clearFavouriteWallsTapped,
  clearFavouriteWallsConfirmed,
  uploadSheetOpened,
  uploadWallpaperSelected,
  uploadAiSelected,
  notificationSettingsOpened,
  quickActionFollowFeed,
  quickActionCollections,
  quickActionDownloads,
  quickActionWallOfTheDay,
  quickActionUnknown,
  backTapped,
  clockOverlayOpened,
  panelOpened,
  panelClosed,
  panelCollapseTapped,
  paletteCycleTapped,
  paletteResetLongPressed,
  followTapped,
  unfollowTapped,
  editProfileTapped,
  openDrawerTapped,
  drawerFavWallsTapped,
  drawerDownloadsTapped,
  drawerLibraryTapped,
  drawerSharePrismTapped,
  drawerLogoutTapped,
  openDownloadedWallpaperTapped,
  openTransactionLinkTapped,
  actionChipTapped,
  contributorProfileTapped,
  bannerTapped,
  homeChipSelected,
  carouselItemOpened,
  tileOpened,
  seeMoreTapped,
  settingsOpened;

  String get wireValue => _snakeCase(name);
}

enum EventResultValue {
  success,
  failure,
  cancelled,
  blocked,
  navigated,
  empty;

  String get wireValue => _snakeCase(name);
}

enum AnalyticsReasonValue {
  userCancelled,
  error,
  missingData,
  notSignedIn,
  notAuthorized,
  emptyInput,
  unknown;

  String get wireValue => _snakeCase(name);
}

enum SearchProviderValue {
  auto,
  wallhaven,
  pexels,
  prism;

  String get wireValue => _snakeCase(name);
}

enum ItemTypeValue {
  wallpaper,
  user;

  String get wireValue => _snakeCase(name);
}

enum TargetTypeValue {
  share,
  user,
  setup,
  refer,
  screen,
  shortCode,
  sharedItem,
  unknown;

  String get wireValue => _snakeCase(name);
}

enum EntryPointValue {
  bottomNav;

  String get wireValue => _snakeCase(name);
}

enum LaunchStateValue {
  initialLaunch,
  foreground;

  String get wireValue => _snakeCase(name);
}

enum ShareChannelValue {
  shareSheet,
  link,
  copyLink;

  String get wireValue => _snakeCase(name);
}

enum ShareFormatValue {
  duoReveal,
  story,
  post,
  clean,
  text;

  String get wireValue => _snakeCase(name);
}

enum ShareTargetValue {
  instagramStories,
  copyLink,
  saveImage,
  more,
  openOnComputer;

  String get wireValue => _snakeCase(name);
}

enum DismissModeValue {
  swipe;

  String get wireValue => _snakeCase(name);
}

enum NotificationTypeValue {
  route,
  externalUrl,
  unknown;

  String get wireValue => _snakeCase(name);
}

enum AuthMethodValue {
  google,
  apple;

  String get wireValue => _snakeCase(name);
}

enum NavTabValue {
  home,
  search,
  streak,
  collection;

  String get wireValue => _snakeCase(name);
}

enum LayoutChangeSourceValue {
  settings,
  pinch;

  String get wireValue => _snakeCase(name);
}

enum NotificationsEntrySourceValue {
  top,
  bottom;

  String get wireValue => _snakeCase(name);
}

enum NotificationPreferenceValue {
  followers,
  posts,
  inApp,
  recommendations,
  streakReminders,
  folders,
  topics,
  wotd,
  drops;

  String get wireValue => _snakeCase(name);
}

enum DeepLinkSourceValue {
  appLinks,
  push,
  inApp,
  installReferrer;

  String get wireValue => _snakeCase(name);
}

enum WidgetKindValue {
  wotdSmall,
  wotdMedium,
  wotdLarge,
  wotdLock,
  wotdAndroid,
  streakCircular,
  streakInline,
  streakAndroid;

  String get wireValue => _snakeCase(name);
}

enum WidgetGuideSourceValue {
  settings,
  wallOfTheDay;

  String get wireValue => _snakeCase(name);
}

enum ShareTypeValue {
  wallpaper,
  user,
  refer;

  String get wireValue => _snakeCase(name);
}

enum AnalyticsSurfaceValue {
  wallpaperScreen,
  shareWallpaperView,
  searchWallpaperScreen,
  favouriteWallpaperView,
  profileWallpaperView,
  downloadWallpaperScreen,
  profileScreen,
  profileDrawer,
  profilePrismList,
  aboutScreen,
  coinTransactionsScreen,
  downloadScreen,
  homeWallpaperGrid,
  homeWallhavenGrid,
  homePexelsGrid,
  homeCollectionsViewGrid,
  homeLatestGrid,
  homeFollowingGrid,
  homePopularGrid,
  favouriteWallsGrid,
  homeTrendingGrid,
  moodScreen,
  galleryScreen,
  editorsChoiceScreen,
  wotdArchivePage,
  publicFolder;

  String get wireValue => _snakeCase(name);
}

enum ScrollListNameValue {
  wallpaperGrid,
  wallhavenGrid,
  pexelsGrid,
  collectionsViewGrid,
  favouriteWallsGrid,
  homeFeedGrid,
  trendingGrid,
  moodGrid,
  galleryGrid,
  editorsChoiceGrid,
  wotdArchiveGrid,
  searchResultsGrid;

  String get wireValue => _snakeCase(name);
}

enum ScrollDepthPercentValue {
  p25,
  p50,
  p75,
  p100;

  String get wireValue => _snakeCase(name);
}

enum LinkDestinationValue {
  github,
  playStore,
  twitter,
  instagram,
  telegram,
  email,
  external;

  String get wireValue => _snakeCase(name);
}

enum PushKindValue {
  streakReminder,
  follower,
  post,
  wotd,
  wotdCreator,
  moderation,
  campaign,
  rejection,
  winBack,
  drop,
  general,
  feature;

  String get wireValue => _snakeCase(name);
}

enum WallRequestSourceValue {
  search,
  requestsPage;

  String get wireValue => _snakeCase(name);
}

enum WallRequestFillerValue {
  creator,
  studio;

  String get wireValue => _snakeCase(name);
}

enum DailyMomentStepValue {
  streak,
  chest,
  spin;

  String get wireValue => name;
}

enum SeasonalThemeSourceValue {
  homeCard,
  themesPage;

  String get wireValue => _snakeCase(name);
}

enum SeasonalAnnouncementSurfaceValue {
  homeCard,
  push,
  inbox;

  String get wireValue => _snakeCase(name);
}

enum SeasonalDecorDisabledReasonValue {
  reducedMotion;

  String get wireValue => _snakeCase(name);
}

enum WrappedSourceValue {
  home,
  push,
  inbox,
  deepLink;

  String get wireValue => _snakeCase(name);
}

enum VariantSwitchSourceValue {
  dot,
  tap;

  String get wireValue => _snakeCase(name);
}

enum ApkLinkSourceValue {
  oldVersion,
  about;

  String get wireValue => _snakeCase(name);
}

enum VariantLinkResultValue {
  linked,
  notFound,
  notOwner,
  notApproved,
  groupFull,
  aspectRatio;

  String get wireValue => _snakeCase(name);

  static VariantLinkResultValue? fromWire(String? value) {
    for (final VariantLinkResultValue result in values) {
      if (result.wireValue == value) {
        return result;
      }
    }
    return null;
  }
}

enum OtaFailureReasonValue {
  checkTimeout,
  checkFailed,
  downloadTimeout,
  downloadFailed,
  installFailed,
  unknown;

  String get wireValue => _snakeCase(name);
}

enum JankScreenValue {
  homeFeed,
  wallDetail,
  detailSwipe;

  String get wireValue => _snakeCase(name);
}

enum WallOpenEntryValue {
  home,
  profile,
  search,
  folder,
  favourites,
  detail,
  link,
  other;

  String get wireValue => _snakeCase(name);
}

enum WallIdKindValue {
  id,
  documentId;

  String get wireValue => _snakeCase(name);
}

enum WallOpenErrorValue {
  notFound,
  ambiguous,
  network,
  server,
  cache,
  validation,
  unknown;

  String get wireValue => _snakeCase(name);
}

enum SessionLaunchTypeValue {
  cold,
  warm,
  resumeRotated;

  String get wireValue => _snakeCase(name);
}

enum SessionEntrySourceValue {
  launcher,
  push,
  deepLink,
  widget,
  shareIn,
  quickAction;

  String get wireValue => _snakeCase(name);
}

enum SessionExitReasonValue {
  background,
  detached,
  idleRotated;

  String get wireValue => _snakeCase(name);
}

enum ScreenExitActionValue {
  push,
  pop,
  replace,
  remove,
  background,
  tabSwitch;

  String get wireValue => _snakeCase(name);
}

enum AccountDeleteFailReasonValue {
  wrongAccount,
  requiresRecentLogin,
  error;

  String get wireValue => _snakeCase(name);
}

enum NamelessSessionResultValue {
  success,
  unavailable,
  failure;

  String get wireValue => _snakeCase(name);
}

enum SignInPromptResultValue {
  signedIn,
  dismissed,
  cancelled,
  failed;

  String get wireValue => _snakeCase(name);
}

enum SessionEndedActionValue {
  reSignIn,
  continueGuest,
  dismissed;

  String get wireValue => _snakeCase(name);
}

enum TrialTimelineActionValue {
  continueTrial,
  seeAllPlans,
  closed,
  purchaseCancelled,
  paymentPending,
  error;

  String get wireValue => _snakeCase(name);
}

enum ManageSubscriptionResultValue {
  opened,
  failed,
  otherStore;

  String get wireValue => _snakeCase(name);
}

enum CoinGateChoiceValue {
  spend,
  watchAd,
  upgrade,
  getCoins,
  dismissed,
  cancel,
  proceed;

  String get wireValue => _snakeCase(name);
}

enum StoreUpdatePromptActionValue {
  update,
  dismissed;

  String get wireValue => _snakeCase(name);
}

enum OtaSkipReasonValue {
  lowDataMode;

  String get wireValue => _snakeCase(name);
}

enum OnboardingStepActionValue {
  next,
  skip,
  back,
  complete;

  String get wireValue => _snakeCase(name);
}

enum RemoteConfigStatusValue {
  fresh,
  fetched,
  timeout,
  fetchFailed;

  String get wireValue => _snakeCase(name);
}

enum QuickActionResultValue {
  done,
  cancelled,
  authRequired,
  failed;

  String get wireValue => _snakeCase(name);
}

enum TopicFollowSourceValue {
  topicPage,
  settingsSheet,
  followingRow;

  String get wireValue => _snakeCase(name);
}

enum TopicFollowOutcomeValue {
  limit,
  failed,
  signInCancelled;

  String get wireValue => _snakeCase(name);
}

enum SearchSuggestionKindValue {
  recent,
  tag,
  color,
  depth,
  spatial,
  live;

  String get wireValue => _snakeCase(name);
}

enum SwipeDirectionValue {
  next,
  prev;

  String get wireValue => _snakeCase(name);
}

enum WallpaperPositionResultValue {
  applied,
  cancelled,
  reset,
  failed,
  systemEditor;

  String get wireValue => _snakeCase(name);
}

enum AutomationDisableReasonValue {
  userToggled,
  proLapsed,
  publishFailed,
  accountChanged,
  folderDeleted,
  folderEmpty,
  startFailed,
  tooFewWalls,
  unsafeSource,
  workerError,
  modeConflict;

  String get wireValue => _snakeCase(name);
}

enum AutomationEntitlementValue {
  pro,
  coinPass7d;

  String get wireValue => this == coinPass7d ? 'coin_pass_7d' : _snakeCase(name);
}

enum AutoRotatePassActionKindValue {
  gateShown,
  passTapped,
  proTapped,
  passPurchased,
  passShortfall,
  passFailed,
  signInPrompted;

  String get wireValue => _snakeCase(name);
}

enum WatchSetStepValue {
  pick,
  set,
  guide;

  String get wireValue => _snakeCase(name);
}

enum PremiumCtaValue {
  upgrade,
  restore,
  terms,
  privacy,
  manage,
  startTrial,
  seeAllPlans,
  close;

  String get wireValue => _snakeCase(name);
}

enum GetCoinsChoiceValue {
  watchAd,
  buyCoins,
  dismiss;

  String get wireValue => _snakeCase(name);
}

enum RedownloadChoiceValue {
  open,
  again,
  dismiss;

  String get wireValue => _snakeCase(name);
}

String _snakeCase(String name) => name.replaceAllMapped(RegExp('[A-Z]'), (Match m) => '_${m[0]!.toLowerCase()}');

PaywallResultValue paywallResultValueFromSdkName(String rawResult) {
  final PaywallResultValue? result = PaywallResultValue.values.asNameMap()[rawResult.trim()];
  return result ?? PaywallResultValue.unknown;
}
