// dart format width=80
// GENERATED CODE - DO NOT MODIFY BY HAND

// **************************************************************************
// AutoRouterGenerator
// **************************************************************************

// ignore_for_file: type=lint
// coverage:ignore-file

part of 'app_router.dart';

/// generated route for
/// [AboutScreen]
class AboutRoute extends PageRouteInfo<AboutRouteArgs> {
  AboutRoute({
    Key? key,
    Future<List<Contributor>> Function()? loadContributors,
    List<PageRouteInfo>? children,
  }) : super(
         AboutRoute.name,
         args: AboutRouteArgs(key: key, loadContributors: loadContributors),
         initialChildren: children,
       );

  static const String name = 'AboutRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<AboutRouteArgs>(
        orElse: () => const AboutRouteArgs(),
      );
      return AboutScreen(
        key: args.key,
        loadContributors: args.loadContributors,
      );
    },
  );
}

class AboutRouteArgs {
  const AboutRouteArgs({this.key, this.loadContributors});

  final Key? key;

  final Future<List<Contributor>> Function()? loadContributors;

  @override
  String toString() {
    return 'AboutRouteArgs{key: $key, loadContributors: $loadContributors}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! AboutRouteArgs) return false;
    return key == other.key;
  }

  @override
  int get hashCode => key.hashCode;
}

/// generated route for
/// [AdminReviewScreen]
class AdminReviewRoute extends PageRouteInfo<AdminReviewRouteArgs> {
  AdminReviewRoute({
    Key? key,
    AdminModerationRepository? repository,
    DesktopSubmissionRepository? desktopRepository,
    SetupsRepository? setupsRepository,
    void Function(void Function(Duration))? scheduleThumbnailPrecache,
    List<PageRouteInfo>? children,
  }) : super(
         AdminReviewRoute.name,
         args: AdminReviewRouteArgs(
           key: key,
           repository: repository,
           desktopRepository: desktopRepository,
           setupsRepository: setupsRepository,
           scheduleThumbnailPrecache: scheduleThumbnailPrecache,
         ),
         initialChildren: children,
       );

  static const String name = 'AdminReviewRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<AdminReviewRouteArgs>(
        orElse: () => const AdminReviewRouteArgs(),
      );
      return AdminReviewScreen(
        key: args.key,
        repository: args.repository,
        desktopRepository: args.desktopRepository,
        setupsRepository: args.setupsRepository,
        scheduleThumbnailPrecache: args.scheduleThumbnailPrecache,
      );
    },
  );
}

class AdminReviewRouteArgs {
  const AdminReviewRouteArgs({
    this.key,
    this.repository,
    this.desktopRepository,
    this.setupsRepository,
    this.scheduleThumbnailPrecache,
  });

  final Key? key;

  final AdminModerationRepository? repository;

  final DesktopSubmissionRepository? desktopRepository;

  final SetupsRepository? setupsRepository;

  final void Function(void Function(Duration))? scheduleThumbnailPrecache;

  @override
  String toString() {
    return 'AdminReviewRouteArgs{key: $key, repository: $repository, desktopRepository: $desktopRepository, setupsRepository: $setupsRepository, scheduleThumbnailPrecache: $scheduleThumbnailPrecache}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! AdminReviewRouteArgs) return false;
    return key == other.key &&
        repository == other.repository &&
        desktopRepository == other.desktopRepository &&
        setupsRepository == other.setupsRepository;
  }

  @override
  int get hashCode =>
      key.hashCode ^
      repository.hashCode ^
      desktopRepository.hashCode ^
      setupsRepository.hashCode;
}

/// generated route for
/// [AiWallpaperTabPage]
class AiTabRoute extends PageRouteInfo<AiTabRouteArgs> {
  AiTabRoute({
    Key? key,
    AiGenerationRepositoryImpl? repository,
    Future<WallSubmissionResult> Function()? submitForTesting,
    ShareSheetOpen? shareSheet,
    AiRemixSeed? remixSeed,
    ChallengeSeed? challengeSeed,
    List<PageRouteInfo>? children,
  }) : super(
         AiTabRoute.name,
         args: AiTabRouteArgs(
           key: key,
           repository: repository,
           submitForTesting: submitForTesting,
           shareSheet: shareSheet,
           remixSeed: remixSeed,
           challengeSeed: challengeSeed,
         ),
         initialChildren: children,
       );

  static const String name = 'AiTabRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<AiTabRouteArgs>(
        orElse: () => const AiTabRouteArgs(),
      );
      return AiWallpaperTabPage(
        key: args.key,
        repository: args.repository,
        submitForTesting: args.submitForTesting,
        shareSheet: args.shareSheet,
        remixSeed: args.remixSeed,
        challengeSeed: args.challengeSeed,
      );
    },
  );
}

class AiTabRouteArgs {
  const AiTabRouteArgs({
    this.key,
    this.repository,
    this.submitForTesting,
    this.shareSheet,
    this.remixSeed,
    this.challengeSeed,
  });

  final Key? key;

  final AiGenerationRepositoryImpl? repository;

  final Future<WallSubmissionResult> Function()? submitForTesting;

  final ShareSheetOpen? shareSheet;

  final AiRemixSeed? remixSeed;

  final ChallengeSeed? challengeSeed;

  @override
  String toString() {
    return 'AiTabRouteArgs{key: $key, repository: $repository, submitForTesting: $submitForTesting, shareSheet: $shareSheet, remixSeed: $remixSeed, challengeSeed: $challengeSeed}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! AiTabRouteArgs) return false;
    return key == other.key &&
        repository == other.repository &&
        shareSheet == other.shareSheet &&
        remixSeed == other.remixSeed &&
        challengeSeed == other.challengeSeed;
  }

  @override
  int get hashCode =>
      key.hashCode ^
      repository.hashCode ^
      shareSheet.hashCode ^
      remixSeed.hashCode ^
      challengeSeed.hashCode;
}

/// generated route for
/// [AutoRotateScreen]
class AutoRotateRoute extends PageRouteInfo<AutoRotateRouteArgs> {
  AutoRotateRoute({
    Key? key,
    String? folderId,
    String? folderName,
    List<PageRouteInfo>? children,
  }) : super(
         AutoRotateRoute.name,
         args: AutoRotateRouteArgs(
           key: key,
           folderId: folderId,
           folderName: folderName,
         ),
         initialChildren: children,
       );

  static const String name = 'AutoRotateRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<AutoRotateRouteArgs>(
        orElse: () => const AutoRotateRouteArgs(),
      );
      return AutoRotateScreen(
        key: args.key,
        folderId: args.folderId,
        folderName: args.folderName,
      );
    },
  );
}

class AutoRotateRouteArgs {
  const AutoRotateRouteArgs({this.key, this.folderId, this.folderName});

  final Key? key;

  final String? folderId;

  final String? folderName;

  @override
  String toString() {
    return 'AutoRotateRouteArgs{key: $key, folderId: $folderId, folderName: $folderName}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! AutoRotateRouteArgs) return false;
    return key == other.key &&
        folderId == other.folderId &&
        folderName == other.folderName;
  }

  @override
  int get hashCode => key.hashCode ^ folderId.hashCode ^ folderName.hashCode;
}

/// generated route for
/// [BlockedAccountsScreen]
class BlockedAccountsRoute extends PageRouteInfo<void> {
  const BlockedAccountsRoute({List<PageRouteInfo>? children})
    : super(BlockedAccountsRoute.name, initialChildren: children);

  static const String name = 'BlockedAccountsRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      return const BlockedAccountsScreen();
    },
  );
}

/// generated route for
/// [ClockOverlay]
class ClockPreviewRoute extends PageRouteInfo<ClockPreviewRouteArgs> {
  ClockPreviewRoute({
    Key? key,
    required String link,
    required bool file,
    String? wallpaperId,
    WallpaperSource? wallpaperSource,
    String? thumbnailUrl,
    Color? tint,
    Widget Function(String, List<ReadabilityFix>)? saveAction,
    SetScreenRequest? request,
    String? spatialMapUrl,
    void Function(BuildContext, ImageProvider<Object>?)? livePhotoAction,
    bool duoReveal = false,
    bool allowDuo = false,
    String? paywallSource,
    List<PageRouteInfo>? children,
  }) : super(
         ClockPreviewRoute.name,
         args: ClockPreviewRouteArgs(
           key: key,
           link: link,
           file: file,
           wallpaperId: wallpaperId,
           wallpaperSource: wallpaperSource,
           thumbnailUrl: thumbnailUrl,
           tint: tint,
           saveAction: saveAction,
           request: request,
           spatialMapUrl: spatialMapUrl,
           livePhotoAction: livePhotoAction,
           duoReveal: duoReveal,
           allowDuo: allowDuo,
           paywallSource: paywallSource,
         ),
         initialChildren: children,
       );

  static const String name = 'ClockPreviewRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<ClockPreviewRouteArgs>();
      return ClockOverlay(
        key: args.key,
        link: args.link,
        file: args.file,
        wallpaperId: args.wallpaperId,
        wallpaperSource: args.wallpaperSource,
        thumbnailUrl: args.thumbnailUrl,
        tint: args.tint,
        saveAction: args.saveAction,
        request: args.request,
        spatialMapUrl: args.spatialMapUrl,
        livePhotoAction: args.livePhotoAction,
        duoReveal: args.duoReveal,
        allowDuo: args.allowDuo,
        paywallSource: args.paywallSource,
      );
    },
  );
}

class ClockPreviewRouteArgs {
  const ClockPreviewRouteArgs({
    this.key,
    required this.link,
    required this.file,
    this.wallpaperId,
    this.wallpaperSource,
    this.thumbnailUrl,
    this.tint,
    this.saveAction,
    this.request,
    this.spatialMapUrl,
    this.livePhotoAction,
    this.duoReveal = false,
    this.allowDuo = false,
    this.paywallSource,
  });

  final Key? key;

  final String link;

  final bool file;

  final String? wallpaperId;

  final WallpaperSource? wallpaperSource;

  final String? thumbnailUrl;

  final Color? tint;

  final Widget Function(String, List<ReadabilityFix>)? saveAction;

  final SetScreenRequest? request;

  final String? spatialMapUrl;

  final void Function(BuildContext, ImageProvider<Object>?)? livePhotoAction;

  final bool duoReveal;

  final bool allowDuo;

  final String? paywallSource;

  @override
  String toString() {
    return 'ClockPreviewRouteArgs{key: $key, link: $link, file: $file, wallpaperId: $wallpaperId, wallpaperSource: $wallpaperSource, thumbnailUrl: $thumbnailUrl, tint: $tint, saveAction: $saveAction, request: $request, spatialMapUrl: $spatialMapUrl, livePhotoAction: $livePhotoAction, duoReveal: $duoReveal, allowDuo: $allowDuo, paywallSource: $paywallSource}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! ClockPreviewRouteArgs) return false;
    return key == other.key &&
        link == other.link &&
        file == other.file &&
        wallpaperId == other.wallpaperId &&
        wallpaperSource == other.wallpaperSource &&
        thumbnailUrl == other.thumbnailUrl &&
        tint == other.tint &&
        request == other.request &&
        spatialMapUrl == other.spatialMapUrl &&
        duoReveal == other.duoReveal &&
        allowDuo == other.allowDuo &&
        paywallSource == other.paywallSource;
  }

  @override
  int get hashCode =>
      key.hashCode ^
      link.hashCode ^
      file.hashCode ^
      wallpaperId.hashCode ^
      wallpaperSource.hashCode ^
      thumbnailUrl.hashCode ^
      tint.hashCode ^
      request.hashCode ^
      spatialMapUrl.hashCode ^
      duoReveal.hashCode ^
      allowDuo.hashCode ^
      paywallSource.hashCode;
}

/// generated route for
/// [CoinHistoryPage]
class CoinHistoryRoute extends PageRouteInfo<void> {
  const CoinHistoryRoute({List<PageRouteInfo>? children})
    : super(CoinHistoryRoute.name, initialChildren: children);

  static const String name = 'CoinHistoryRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      return const CoinHistoryPage();
    },
  );
}

/// generated route for
/// [CollectionTabPage]
class CollectionTabRoute extends PageRouteInfo<void> {
  const CollectionTabRoute({List<PageRouteInfo>? children})
    : super(CollectionTabRoute.name, initialChildren: children);

  static const String name = 'CollectionTabRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      return const CollectionTabPage();
    },
  );
}

/// generated route for
/// [CollectionViewScreen]
class CollectionViewRoute extends PageRouteInfo<CollectionViewRouteArgs> {
  CollectionViewRoute({
    Key? key,
    required String collectionName,
    List<PageRouteInfo>? children,
  }) : super(
         CollectionViewRoute.name,
         args: CollectionViewRouteArgs(
           key: key,
           collectionName: collectionName,
         ),
         initialChildren: children,
       );

  static const String name = 'CollectionViewRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<CollectionViewRouteArgs>();
      return CollectionViewScreen(
        key: args.key,
        collectionName: args.collectionName,
      );
    },
  );
}

class CollectionViewRouteArgs {
  const CollectionViewRouteArgs({this.key, required this.collectionName});

  final Key? key;

  final String collectionName;

  @override
  String toString() {
    return 'CollectionViewRouteArgs{key: $key, collectionName: $collectionName}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! CollectionViewRouteArgs) return false;
    return key == other.key && collectionName == other.collectionName;
  }

  @override
  int get hashCode => key.hashCode ^ collectionName.hashCode;
}

/// generated route for
/// [CreatorStatsPage]
class CreatorStatsRoute extends PageRouteInfo<CreatorStatsRouteArgs> {
  CreatorStatsRoute({
    Key? key,
    String source = 'link',
    List<PageRouteInfo>? children,
  }) : super(
         CreatorStatsRoute.name,
         args: CreatorStatsRouteArgs(key: key, source: source),
         initialChildren: children,
       );

  static const String name = 'CreatorStatsRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<CreatorStatsRouteArgs>(
        orElse: () => const CreatorStatsRouteArgs(),
      );
      return CreatorStatsPage(key: args.key, source: args.source);
    },
  );
}

class CreatorStatsRouteArgs {
  const CreatorStatsRouteArgs({this.key, this.source = 'link'});

  final Key? key;

  final String source;

  @override
  String toString() {
    return 'CreatorStatsRouteArgs{key: $key, source: $source}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! CreatorStatsRouteArgs) return false;
    return key == other.key && source == other.source;
  }

  @override
  int get hashCode => key.hashCode ^ source.hashCode;
}

/// generated route for
/// [CreatorsPage]
class CreatorsRoute extends PageRouteInfo<CreatorsRouteArgs> {
  CreatorsRoute({
    Key? key,
    String source = 'home',
    List<PageRouteInfo>? children,
  }) : super(
         CreatorsRoute.name,
         args: CreatorsRouteArgs(key: key, source: source),
         initialChildren: children,
       );

  static const String name = 'CreatorsRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<CreatorsRouteArgs>(
        orElse: () => const CreatorsRouteArgs(),
      );
      return CreatorsPage(key: args.key, source: args.source);
    },
  );
}

class CreatorsRouteArgs {
  const CreatorsRouteArgs({this.key, this.source = 'home'});

  final Key? key;

  final String source;

  @override
  String toString() {
    return 'CreatorsRouteArgs{key: $key, source: $source}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! CreatorsRouteArgs) return false;
    return key == other.key && source == other.source;
  }

  @override
  int get hashCode => key.hashCode ^ source.hashCode;
}

/// generated route for
/// [DailyChestPage]
class DailyChestRoute extends PageRouteInfo<DailyChestRouteArgs> {
  DailyChestRoute({
    Key? key,
    OpenChestFunction? open,
    ValueListenable<QuestState?>? quests,
    ValueListenable<int>? balance,
    Future<void> Function()? refresh,
    DateTime Function()? now,
    VoidCallback? onOpenShop,
    List<PageRouteInfo>? children,
  }) : super(
         DailyChestRoute.name,
         args: DailyChestRouteArgs(
           key: key,
           open: open,
           quests: quests,
           balance: balance,
           refresh: refresh,
           now: now,
           onOpenShop: onOpenShop,
         ),
         initialChildren: children,
       );

  static const String name = 'DailyChestRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<DailyChestRouteArgs>(
        orElse: () => const DailyChestRouteArgs(),
      );
      return DailyChestPage(
        key: args.key,
        open: args.open,
        quests: args.quests,
        balance: args.balance,
        refresh: args.refresh,
        now: args.now,
        onOpenShop: args.onOpenShop,
      );
    },
  );
}

class DailyChestRouteArgs {
  const DailyChestRouteArgs({
    this.key,
    this.open,
    this.quests,
    this.balance,
    this.refresh,
    this.now,
    this.onOpenShop,
  });

  final Key? key;

  final OpenChestFunction? open;

  final ValueListenable<QuestState?>? quests;

  final ValueListenable<int>? balance;

  final Future<void> Function()? refresh;

  final DateTime Function()? now;

  final VoidCallback? onOpenShop;

  @override
  String toString() {
    return 'DailyChestRouteArgs{key: $key, open: $open, quests: $quests, balance: $balance, refresh: $refresh, now: $now, onOpenShop: $onOpenShop}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! DailyChestRouteArgs) return false;
    return key == other.key &&
        open == other.open &&
        quests == other.quests &&
        balance == other.balance &&
        onOpenShop == other.onOpenShop;
  }

  @override
  int get hashCode =>
      key.hashCode ^
      open.hashCode ^
      quests.hashCode ^
      balance.hashCode ^
      onOpenShop.hashCode;
}

/// generated route for
/// [DailyMomentPage]
class DailyMomentRoute extends PageRouteInfo<DailyMomentRouteArgs> {
  DailyMomentRoute({
    Key? key,
    DailyMomentStep? requestedStep,
    bool deepLink = false,
    List<PageRouteInfo>? children,
  }) : super(
         DailyMomentRoute.name,
         args: DailyMomentRouteArgs(
           key: key,
           requestedStep: requestedStep,
           deepLink: deepLink,
         ),
         initialChildren: children,
       );

  static const String name = 'DailyMomentRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<DailyMomentRouteArgs>(
        orElse: () => const DailyMomentRouteArgs(),
      );
      return DailyMomentPage(
        key: args.key,
        requestedStep: args.requestedStep,
        deepLink: args.deepLink,
      );
    },
  );
}

class DailyMomentRouteArgs {
  const DailyMomentRouteArgs({
    this.key,
    this.requestedStep,
    this.deepLink = false,
  });

  final Key? key;

  final DailyMomentStep? requestedStep;

  final bool deepLink;

  @override
  String toString() {
    return 'DailyMomentRouteArgs{key: $key, requestedStep: $requestedStep, deepLink: $deepLink}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! DailyMomentRouteArgs) return false;
    return key == other.key &&
        requestedStep == other.requestedStep &&
        deepLink == other.deepLink;
  }

  @override
  int get hashCode => key.hashCode ^ requestedStep.hashCode ^ deepLink.hashCode;
}

/// generated route for
/// [DashboardPage]
class DashboardRoute extends PageRouteInfo<void> {
  const DashboardRoute({List<PageRouteInfo>? children})
    : super(DashboardRoute.name, initialChildren: children);

  static const String name = 'DashboardRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      return const DashboardPage();
    },
  );
}

/// generated route for
/// [DebugPanelPage]
class DebugPanelRoute extends PageRouteInfo<DebugPanelRouteArgs> {
  DebugPanelRoute({
    Key? key,
    String tab = 'logs',
    List<PageRouteInfo>? children,
  }) : super(
         DebugPanelRoute.name,
         args: DebugPanelRouteArgs(key: key, tab: tab),
         rawQueryParams: {'tab': tab},
         initialChildren: children,
       );

  static const String name = 'DebugPanelRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final queryParams = data.queryParams;
      final args = data.argsAs<DebugPanelRouteArgs>(
        orElse: () =>
            DebugPanelRouteArgs(tab: queryParams.getString('tab', 'logs')),
      );
      return DebugPanelPage(key: args.key, tab: args.tab);
    },
  );
}

class DebugPanelRouteArgs {
  const DebugPanelRouteArgs({this.key, this.tab = 'logs'});

  final Key? key;

  final String tab;

  @override
  String toString() {
    return 'DebugPanelRouteArgs{key: $key, tab: $tab}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! DebugPanelRouteArgs) return false;
    return key == other.key && tab == other.tab;
  }

  @override
  int get hashCode => key.hashCode ^ tab.hashCode;
}

/// generated route for
/// [DeepLinkInputPage]
class DeepLinkInputRoute extends PageRouteInfo<DeepLinkInputRouteArgs> {
  DeepLinkInputRoute({
    Key? key,
    required DeepLinkInputWorkflow workflow,
    List<PageRouteInfo>? children,
  }) : super(
         DeepLinkInputRoute.name,
         args: DeepLinkInputRouteArgs(key: key, workflow: workflow),
         initialChildren: children,
       );

  static const String name = 'DeepLinkInputRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<DeepLinkInputRouteArgs>();
      return DeepLinkInputPage(key: args.key, workflow: args.workflow);
    },
  );
}

class DeepLinkInputRouteArgs {
  const DeepLinkInputRouteArgs({this.key, required this.workflow});

  final Key? key;

  final DeepLinkInputWorkflow workflow;

  @override
  String toString() {
    return 'DeepLinkInputRouteArgs{key: $key, workflow: $workflow}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! DeepLinkInputRouteArgs) return false;
    return key == other.key && workflow == other.workflow;
  }

  @override
  int get hashCode => key.hashCode ^ workflow.hashCode;
}

/// generated route for
/// [DownloadScreen]
class DownloadRoute extends PageRouteInfo<void> {
  const DownloadRoute({List<PageRouteInfo>? children})
    : super(DownloadRoute.name, initialChildren: children);

  static const String name = 'DownloadRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      return DownloadScreen();
    },
  );
}

/// generated route for
/// [DownloadWallpaperScreen]
class DownloadWallpaperRoute extends PageRouteInfo<DownloadWallpaperRouteArgs> {
  DownloadWallpaperRoute({
    Key? key,
    required WallpaperSource source,
    required File file,
    List<PageRouteInfo>? children,
  }) : super(
         DownloadWallpaperRoute.name,
         args: DownloadWallpaperRouteArgs(key: key, source: source, file: file),
         initialChildren: children,
       );

  static const String name = 'DownloadWallpaperRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<DownloadWallpaperRouteArgs>();
      return DownloadWallpaperScreen(
        key: args.key,
        source: args.source,
        file: args.file,
      );
    },
  );
}

class DownloadWallpaperRouteArgs {
  const DownloadWallpaperRouteArgs({
    this.key,
    required this.source,
    required this.file,
  });

  final Key? key;

  final WallpaperSource source;

  final File file;

  @override
  String toString() {
    return 'DownloadWallpaperRouteArgs{key: $key, source: $source, file: $file}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! DownloadWallpaperRouteArgs) return false;
    return key == other.key && source == other.source && file == other.file;
  }

  @override
  int get hashCode => key.hashCode ^ source.hashCode ^ file.hashCode;
}

/// generated route for
/// [DrawPage]
class DrawRoute extends PageRouteInfo<void> {
  const DrawRoute({List<PageRouteInfo>? children})
    : super(DrawRoute.name, initialChildren: children);

  static const String name = 'DrawRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      return WrappedRoute(child: const DrawPage());
    },
  );
}

/// generated route for
/// [DropDetailPage]
class DropDetailRoute extends PageRouteInfo<DropDetailRouteArgs> {
  DropDetailRoute({
    Key? key,
    required String weekKey,
    List<PageRouteInfo>? children,
  }) : super(
         DropDetailRoute.name,
         args: DropDetailRouteArgs(key: key, weekKey: weekKey),
         rawPathParams: {'weekKey': weekKey},
         initialChildren: children,
       );

  static const String name = 'DropDetailRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final pathParams = data.inheritedPathParams;
      final args = data.argsAs<DropDetailRouteArgs>(
        orElse: () =>
            DropDetailRouteArgs(weekKey: pathParams.getString('weekKey')),
      );
      return DropDetailPage(key: args.key, weekKey: args.weekKey);
    },
  );
}

class DropDetailRouteArgs {
  const DropDetailRouteArgs({this.key, required this.weekKey});

  final Key? key;

  final String weekKey;

  @override
  String toString() {
    return 'DropDetailRouteArgs{key: $key, weekKey: $weekKey}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! DropDetailRouteArgs) return false;
    return key == other.key && weekKey == other.weekKey;
  }

  @override
  int get hashCode => key.hashCode ^ weekKey.hashCode;
}

/// generated route for
/// [DropPreviewRoutePage]
class DropPreviewRoute extends PageRouteInfo<DropPreviewRouteArgs> {
  DropPreviewRoute({
    Key? key,
    required String weekKey,
    required String wallId,
    DropsBloc? bloc,
    List<PageRouteInfo>? children,
  }) : super(
         DropPreviewRoute.name,
         args: DropPreviewRouteArgs(
           key: key,
           weekKey: weekKey,
           wallId: wallId,
           bloc: bloc,
         ),
         rawPathParams: {'weekKey': weekKey, 'wallId': wallId},
         initialChildren: children,
       );

  static const String name = 'DropPreviewRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final pathParams = data.inheritedPathParams;
      final args = data.argsAs<DropPreviewRouteArgs>(
        orElse: () => DropPreviewRouteArgs(
          weekKey: pathParams.getString('weekKey'),
          wallId: pathParams.getString('wallId'),
        ),
      );
      return DropPreviewRoutePage(
        key: args.key,
        weekKey: args.weekKey,
        wallId: args.wallId,
        bloc: args.bloc,
      );
    },
  );
}

class DropPreviewRouteArgs {
  const DropPreviewRouteArgs({
    this.key,
    required this.weekKey,
    required this.wallId,
    this.bloc,
  });

  final Key? key;

  final String weekKey;

  final String wallId;

  final DropsBloc? bloc;

  @override
  String toString() {
    return 'DropPreviewRouteArgs{key: $key, weekKey: $weekKey, wallId: $wallId, bloc: $bloc}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! DropPreviewRouteArgs) return false;
    return key == other.key &&
        weekKey == other.weekKey &&
        wallId == other.wallId &&
        bloc == other.bloc;
  }

  @override
  int get hashCode =>
      key.hashCode ^ weekKey.hashCode ^ wallId.hashCode ^ bloc.hashCode;
}

/// generated route for
/// [DropsPage]
class DropsRoute extends PageRouteInfo<void> {
  const DropsRoute({List<PageRouteInfo>? children})
    : super(DropsRoute.name, initialChildren: children);

  static const String name = 'DropsRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      return const DropsPage();
    },
  );
}

/// generated route for
/// [EditProfilePanel]
class EditProfilePanelRoute extends PageRouteInfo<void> {
  const EditProfilePanelRoute({List<PageRouteInfo>? children})
    : super(EditProfilePanelRoute.name, initialChildren: children);

  static const String name = 'EditProfilePanelRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      return const EditProfilePanel();
    },
  );
}

/// generated route for
/// [EditWallScreen]
class EditWallRoute extends PageRouteInfo<EditWallRouteArgs> {
  EditWallRoute({
    Key? key,
    required File image,
    UploadBatch? batch,
    List<PageRouteInfo>? children,
  }) : super(
         EditWallRoute.name,
         args: EditWallRouteArgs(key: key, image: image, batch: batch),
         initialChildren: children,
       );

  static const String name = 'EditWallRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<EditWallRouteArgs>();
      return EditWallScreen(
        key: args.key,
        image: args.image,
        batch: args.batch,
      );
    },
  );
}

class EditWallRouteArgs {
  const EditWallRouteArgs({this.key, required this.image, this.batch});

  final Key? key;

  final File image;

  final UploadBatch? batch;

  @override
  String toString() {
    return 'EditWallRouteArgs{key: $key, image: $image, batch: $batch}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! EditWallRouteArgs) return false;
    return key == other.key && image == other.image && batch == other.batch;
  }

  @override
  int get hashCode => key.hashCode ^ image.hashCode ^ batch.hashCode;
}

/// generated route for
/// [EditorsChoiceScreen]
class EditorsChoiceRoute extends PageRouteInfo<EditorsChoiceRouteArgs> {
  EditorsChoiceRoute({
    Key? key,
    String source = 'link',
    List<PageRouteInfo>? children,
  }) : super(
         EditorsChoiceRoute.name,
         args: EditorsChoiceRouteArgs(key: key, source: source),
         rawQueryParams: {'source': source},
         initialChildren: children,
       );

  static const String name = 'EditorsChoiceRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final queryParams = data.queryParams;
      final args = data.argsAs<EditorsChoiceRouteArgs>(
        orElse: () => EditorsChoiceRouteArgs(
          source: queryParams.getString('source', 'link'),
        ),
      );
      return EditorsChoiceScreen(key: args.key, source: args.source);
    },
  );
}

class EditorsChoiceRouteArgs {
  const EditorsChoiceRouteArgs({this.key, this.source = 'link'});

  final Key? key;

  final String source;

  @override
  String toString() {
    return 'EditorsChoiceRouteArgs{key: $key, source: $source}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! EditorsChoiceRouteArgs) return false;
    return key == other.key && source == other.source;
  }

  @override
  int get hashCode => key.hashCode ^ source.hashCode;
}

/// generated route for
/// [FavouriteWallpaperScreen]
class FavouriteWallpaperRoute extends PageRouteInfo<void> {
  const FavouriteWallpaperRoute({List<PageRouteInfo>? children})
    : super(FavouriteWallpaperRoute.name, initialChildren: children);

  static const String name = 'FavouriteWallpaperRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      return const FavouriteWallpaperScreen();
    },
  );
}

/// generated route for
/// [FirestoreTelemetryScreen]
class FirestoreTelemetryRoute extends PageRouteInfo<void> {
  const FirestoreTelemetryRoute({List<PageRouteInfo>? children})
    : super(FirestoreTelemetryRoute.name, initialChildren: children);

  static const String name = 'FirestoreTelemetryRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      return const FirestoreTelemetryScreen();
    },
  );
}

/// generated route for
/// [FolderInviteScreen]
class FolderInviteRoute extends PageRouteInfo<FolderInviteRouteArgs> {
  FolderInviteRoute({
    Key? key,
    required String code,
    List<PageRouteInfo>? children,
  }) : super(
         FolderInviteRoute.name,
         args: FolderInviteRouteArgs(key: key, code: code),
         rawPathParams: {'code': code},
         initialChildren: children,
       );

  static const String name = 'FolderInviteRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final pathParams = data.inheritedPathParams;
      final args = data.argsAs<FolderInviteRouteArgs>(
        orElse: () => FolderInviteRouteArgs(code: pathParams.getString('code')),
      );
      return FolderInviteScreen(key: args.key, code: args.code);
    },
  );
}

class FolderInviteRouteArgs {
  const FolderInviteRouteArgs({this.key, required this.code});

  final Key? key;

  final String code;

  @override
  String toString() {
    return 'FolderInviteRouteArgs{key: $key, code: $code}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! FolderInviteRouteArgs) return false;
    return key == other.key && code == other.code;
  }

  @override
  int get hashCode => key.hashCode ^ code.hashCode;
}

/// generated route for
/// [FolderScreen]
class FolderRoute extends PageRouteInfo<FolderRouteArgs> {
  FolderRoute({
    Key? key,
    required String folderId,
    String? source,
    List<PageRouteInfo>? children,
  }) : super(
         FolderRoute.name,
         args: FolderRouteArgs(key: key, folderId: folderId, source: source),
         rawPathParams: {'folderId': folderId},
         initialChildren: children,
       );

  static const String name = 'FolderRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final pathParams = data.inheritedPathParams;
      final args = data.argsAs<FolderRouteArgs>(
        orElse: () =>
            FolderRouteArgs(folderId: pathParams.getString('folderId')),
      );
      return FolderScreen(
        key: args.key,
        folderId: args.folderId,
        source: args.source,
      );
    },
  );
}

class FolderRouteArgs {
  const FolderRouteArgs({this.key, required this.folderId, this.source});

  final Key? key;

  final String folderId;

  final String? source;

  @override
  String toString() {
    return 'FolderRouteArgs{key: $key, folderId: $folderId, source: $source}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! FolderRouteArgs) return false;
    return key == other.key &&
        folderId == other.folderId &&
        source == other.source;
  }

  @override
  int get hashCode => key.hashCode ^ folderId.hashCode ^ source.hashCode;
}

/// generated route for
/// [FoldersDiscoverPage]
class FoldersDiscoverRoute extends PageRouteInfo<FoldersDiscoverRouteArgs> {
  FoldersDiscoverRoute({
    Key? key,
    String source = 'search',
    List<PageRouteInfo>? children,
  }) : super(
         FoldersDiscoverRoute.name,
         args: FoldersDiscoverRouteArgs(key: key, source: source),
         initialChildren: children,
       );

  static const String name = 'FoldersDiscoverRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<FoldersDiscoverRouteArgs>(
        orElse: () => const FoldersDiscoverRouteArgs(),
      );
      return FoldersDiscoverPage(key: args.key, source: args.source);
    },
  );
}

class FoldersDiscoverRouteArgs {
  const FoldersDiscoverRouteArgs({this.key, this.source = 'search'});

  final Key? key;

  final String source;

  @override
  String toString() {
    return 'FoldersDiscoverRouteArgs{key: $key, source: $source}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! FoldersDiscoverRouteArgs) return false;
    return key == other.key && source == other.source;
  }

  @override
  int get hashCode => key.hashCode ^ source.hashCode;
}

/// generated route for
/// [FollowersScreen]
class FollowersRoute extends PageRouteInfo<FollowersRouteArgs> {
  FollowersRoute({
    Key? key,
    required String userId,
    List<PageRouteInfo>? children,
  }) : super(
         FollowersRoute.name,
         args: FollowersRouteArgs(key: key, userId: userId),
         initialChildren: children,
       );

  static const String name = 'FollowersRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<FollowersRouteArgs>();
      return FollowersScreen(key: args.key, userId: args.userId);
    },
  );
}

class FollowersRouteArgs {
  const FollowersRouteArgs({this.key, required this.userId});

  final Key? key;

  final String userId;

  @override
  String toString() {
    return 'FollowersRouteArgs{key: $key, userId: $userId}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! FollowersRouteArgs) return false;
    return key == other.key && userId == other.userId;
  }

  @override
  int get hashCode => key.hashCode ^ userId.hashCode;
}

/// generated route for
/// [FollowingListScreen]
class FollowingListRoute extends PageRouteInfo<FollowingListRouteArgs> {
  FollowingListRoute({
    Key? key,
    required String userId,
    List<PageRouteInfo>? children,
  }) : super(
         FollowingListRoute.name,
         args: FollowingListRouteArgs(key: key, userId: userId),
         initialChildren: children,
       );

  static const String name = 'FollowingListRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<FollowingListRouteArgs>();
      return FollowingListScreen(key: args.key, userId: args.userId);
    },
  );
}

class FollowingListRouteArgs {
  const FollowingListRouteArgs({this.key, required this.userId});

  final Key? key;

  final String userId;

  @override
  String toString() {
    return 'FollowingListRouteArgs{key: $key, userId: $userId}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! FollowingListRouteArgs) return false;
    return key == other.key && userId == other.userId;
  }

  @override
  int get hashCode => key.hashCode ^ userId.hashCode;
}

/// generated route for
/// [FullScreenImageView]
class FullScreenImageRoute extends PageRouteInfo<FullScreenImageRouteArgs> {
  FullScreenImageRoute({
    Key? key,
    required String imageUrl,
    List<PageRouteInfo>? children,
  }) : super(
         FullScreenImageRoute.name,
         args: FullScreenImageRouteArgs(key: key, imageUrl: imageUrl),
         initialChildren: children,
       );

  static const String name = 'FullScreenImageRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<FullScreenImageRouteArgs>();
      return FullScreenImageView(key: args.key, imageUrl: args.imageUrl);
    },
  );
}

class FullScreenImageRouteArgs {
  const FullScreenImageRouteArgs({this.key, required this.imageUrl});

  final Key? key;

  final String imageUrl;

  @override
  String toString() {
    return 'FullScreenImageRouteArgs{key: $key, imageUrl: $imageUrl}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! FullScreenImageRouteArgs) return false;
    return key == other.key && imageUrl == other.imageUrl;
  }

  @override
  int get hashCode => key.hashCode ^ imageUrl.hashCode;
}

/// generated route for
/// [GalleryScreen]
class GalleryRoute extends PageRouteInfo<GalleryRouteArgs> {
  GalleryRoute({
    Key? key,
    String ids = '',
    String source = 'link',
    List<PageRouteInfo>? children,
  }) : super(
         GalleryRoute.name,
         args: GalleryRouteArgs(key: key, ids: ids, source: source),
         rawQueryParams: {'ids': ids, 'source': source},
         initialChildren: children,
       );

  static const String name = 'GalleryRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final queryParams = data.queryParams;
      final args = data.argsAs<GalleryRouteArgs>(
        orElse: () => GalleryRouteArgs(
          ids: queryParams.getString('ids', ''),
          source: queryParams.getString('source', 'link'),
        ),
      );
      return GalleryScreen(key: args.key, ids: args.ids, source: args.source);
    },
  );
}

class GalleryRouteArgs {
  const GalleryRouteArgs({this.key, this.ids = '', this.source = 'link'});

  final Key? key;

  final String ids;

  final String source;

  @override
  String toString() {
    return 'GalleryRouteArgs{key: $key, ids: $ids, source: $source}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! GalleryRouteArgs) return false;
    return key == other.key && ids == other.ids && source == other.source;
  }

  @override
  int get hashCode => key.hashCode ^ ids.hashCode ^ source.hashCode;
}

/// generated route for
/// [HomeSetupPage]
class HomeSetupRoute extends PageRouteInfo<HomeSetupRouteArgs> {
  HomeSetupRoute({
    Key? key,
    required String setupId,
    HomeSetup? setup,
    List<PageRouteInfo>? children,
  }) : super(
         HomeSetupRoute.name,
         args: HomeSetupRouteArgs(key: key, setupId: setupId, setup: setup),
         initialChildren: children,
       );

  static const String name = 'HomeSetupRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<HomeSetupRouteArgs>();
      return HomeSetupPage(
        key: args.key,
        setupId: args.setupId,
        setup: args.setup,
      );
    },
  );
}

class HomeSetupRouteArgs {
  const HomeSetupRouteArgs({this.key, required this.setupId, this.setup});

  final Key? key;

  final String setupId;

  final HomeSetup? setup;

  @override
  String toString() {
    return 'HomeSetupRouteArgs{key: $key, setupId: $setupId, setup: $setup}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! HomeSetupRouteArgs) return false;
    return key == other.key && setupId == other.setupId && setup == other.setup;
  }

  @override
  int get hashCode => key.hashCode ^ setupId.hashCode ^ setup.hashCode;
}

/// generated route for
/// [HomeTabPage]
class HomeTabRoute extends PageRouteInfo<void> {
  const HomeTabRoute({List<PageRouteInfo>? children})
    : super(HomeTabRoute.name, initialChildren: children);

  static const String name = 'HomeTabRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      return const HomeTabPage();
    },
  );
}

/// generated route for
/// [IosShortcutsGuideScreen]
class IosShortcutsGuideRoute extends PageRouteInfo<IosShortcutsGuideRouteArgs> {
  IosShortcutsGuideRoute({
    Key? key,
    String source = 'settings',
    List<PageRouteInfo>? children,
  }) : super(
         IosShortcutsGuideRoute.name,
         args: IosShortcutsGuideRouteArgs(key: key, source: source),
         initialChildren: children,
       );

  static const String name = 'IosShortcutsGuideRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<IosShortcutsGuideRouteArgs>(
        orElse: () => const IosShortcutsGuideRouteArgs(),
      );
      return IosShortcutsGuideScreen(key: args.key, source: args.source);
    },
  );
}

class IosShortcutsGuideRouteArgs {
  const IosShortcutsGuideRouteArgs({this.key, this.source = 'settings'});

  final Key? key;

  final String source;

  @override
  String toString() {
    return 'IosShortcutsGuideRouteArgs{key: $key, source: $source}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! IosShortcutsGuideRouteArgs) return false;
    return key == other.key && source == other.source;
  }

  @override
  int get hashCode => key.hashCode ^ source.hashCode;
}

/// generated route for
/// [LayoutSettingsPage]
class LayoutSettingsRoute extends PageRouteInfo<void> {
  const LayoutSettingsRoute({List<PageRouteInfo>? children})
    : super(LayoutSettingsRoute.name, initialChildren: children);

  static const String name = 'LayoutSettingsRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      return const LayoutSettingsPage();
    },
  );
}

/// generated route for
/// [LeaderboardPage]
class LeaderboardRoute extends PageRouteInfo<void> {
  const LeaderboardRoute({List<PageRouteInfo>? children})
    : super(LeaderboardRoute.name, initialChildren: children);

  static const String name = 'LeaderboardRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      return WrappedRoute(child: const LeaderboardPage());
    },
  );
}

/// generated route for
/// [LibraryScreen]
class LibraryRoute extends PageRouteInfo<LibraryRouteArgs> {
  LibraryRoute({
    Key? key,
    LibraryTab initialTab = LibraryTab.favourites,
    List<PageRouteInfo>? children,
  }) : super(
         LibraryRoute.name,
         args: LibraryRouteArgs(key: key, initialTab: initialTab),
         initialChildren: children,
       );

  static const String name = 'LibraryRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<LibraryRouteArgs>(
        orElse: () => const LibraryRouteArgs(),
      );
      return LibraryScreen(key: args.key, initialTab: args.initialTab);
    },
  );
}

class LibraryRouteArgs {
  const LibraryRouteArgs({this.key, this.initialTab = LibraryTab.favourites});

  final Key? key;

  final LibraryTab initialTab;

  @override
  String toString() {
    return 'LibraryRouteArgs{key: $key, initialTab: $initialTab}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! LibraryRouteArgs) return false;
    return key == other.key && initialTab == other.initialTab;
  }

  @override
  int get hashCode => key.hashCode ^ initialTab.hashCode;
}

/// generated route for
/// [LiveWallpaperScreen]
class LiveWallpaperRoute extends PageRouteInfo<LiveWallpaperRouteArgs> {
  LiveWallpaperRoute({
    Key? key,
    String? imageUrl,
    Color? accentSeed,
    String? depthMapUrl,
    List<PageRouteInfo>? children,
  }) : super(
         LiveWallpaperRoute.name,
         args: LiveWallpaperRouteArgs(
           key: key,
           imageUrl: imageUrl,
           accentSeed: accentSeed,
           depthMapUrl: depthMapUrl,
         ),
         initialChildren: children,
       );

  static const String name = 'LiveWallpaperRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<LiveWallpaperRouteArgs>(
        orElse: () => const LiveWallpaperRouteArgs(),
      );
      return LiveWallpaperScreen(
        key: args.key,
        imageUrl: args.imageUrl,
        accentSeed: args.accentSeed,
        depthMapUrl: args.depthMapUrl,
      );
    },
  );
}

class LiveWallpaperRouteArgs {
  const LiveWallpaperRouteArgs({
    this.key,
    this.imageUrl,
    this.accentSeed,
    this.depthMapUrl,
  });

  final Key? key;

  final String? imageUrl;

  final Color? accentSeed;

  final String? depthMapUrl;

  @override
  String toString() {
    return 'LiveWallpaperRouteArgs{key: $key, imageUrl: $imageUrl, accentSeed: $accentSeed, depthMapUrl: $depthMapUrl}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! LiveWallpaperRouteArgs) return false;
    return key == other.key &&
        imageUrl == other.imageUrl &&
        accentSeed == other.accentSeed &&
        depthMapUrl == other.depthMapUrl;
  }

  @override
  int get hashCode =>
      key.hashCode ^
      imageUrl.hashCode ^
      accentSeed.hashCode ^
      depthMapUrl.hashCode;
}

/// generated route for
/// [MoodScreen]
class MoodRoute extends PageRouteInfo<MoodRouteArgs> {
  MoodRoute({
    Key? key,
    required String moodId,
    String source = 'link',
    List<PageRouteInfo>? children,
  }) : super(
         MoodRoute.name,
         args: MoodRouteArgs(key: key, moodId: moodId, source: source),
         rawPathParams: {'moodId': moodId},
         rawQueryParams: {'source': source},
         initialChildren: children,
       );

  static const String name = 'MoodRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final pathParams = data.inheritedPathParams;
      final queryParams = data.queryParams;
      final args = data.argsAs<MoodRouteArgs>(
        orElse: () => MoodRouteArgs(
          moodId: pathParams.getString('moodId'),
          source: queryParams.getString('source', 'link'),
        ),
      );
      return MoodScreen(
        key: args.key,
        moodId: args.moodId,
        source: args.source,
      );
    },
  );
}

class MoodRouteArgs {
  const MoodRouteArgs({this.key, required this.moodId, this.source = 'link'});

  final Key? key;

  final String moodId;

  final String source;

  @override
  String toString() {
    return 'MoodRouteArgs{key: $key, moodId: $moodId, source: $source}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! MoodRouteArgs) return false;
    return key == other.key && moodId == other.moodId && source == other.source;
  }

  @override
  int get hashCode => key.hashCode ^ moodId.hashCode ^ source.hashCode;
}

/// generated route for
/// [NotFoundPage]
class NotFoundRoute extends PageRouteInfo<void> {
  const NotFoundRoute({List<PageRouteInfo>? children})
    : super(NotFoundRoute.name, initialChildren: children);

  static const String name = 'NotFoundRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      return const NotFoundPage();
    },
  );
}

/// generated route for
/// [NotificationScreen]
class NotificationRoute extends PageRouteInfo<void> {
  const NotificationRoute({List<PageRouteInfo>? children})
    : super(NotificationRoute.name, initialChildren: children);

  static const String name = 'NotificationRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      return const NotificationScreen();
    },
  );
}

/// generated route for
/// [OnboardingV2Shell]
class OnboardingV2ShellRoute extends PageRouteInfo<OnboardingV2ShellRouteArgs> {
  OnboardingV2ShellRoute({
    Key? key,
    Future<bool> Function()? signOutForRecovery,
    Future<WaitingLink?> Function(DeepLinkActionEntity?)? resolveLink,
    List<PageRouteInfo>? children,
  }) : super(
         OnboardingV2ShellRoute.name,
         args: OnboardingV2ShellRouteArgs(
           key: key,
           signOutForRecovery: signOutForRecovery,
           resolveLink: resolveLink,
         ),
         initialChildren: children,
       );

  static const String name = 'OnboardingV2ShellRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<OnboardingV2ShellRouteArgs>(
        orElse: () => const OnboardingV2ShellRouteArgs(),
      );
      return OnboardingV2Shell(
        key: args.key,
        signOutForRecovery: args.signOutForRecovery,
        resolveLink: args.resolveLink,
      );
    },
  );
}

class OnboardingV2ShellRouteArgs {
  const OnboardingV2ShellRouteArgs({
    this.key,
    this.signOutForRecovery,
    this.resolveLink,
  });

  final Key? key;

  final Future<bool> Function()? signOutForRecovery;

  final Future<WaitingLink?> Function(DeepLinkActionEntity?)? resolveLink;

  @override
  String toString() {
    return 'OnboardingV2ShellRouteArgs{key: $key, signOutForRecovery: $signOutForRecovery, resolveLink: $resolveLink}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! OnboardingV2ShellRouteArgs) return false;
    return key == other.key;
  }

  @override
  int get hashCode => key.hashCode;
}

/// generated route for
/// [PlacePage]
class PlaceRoute extends PageRouteInfo<PlaceRouteArgs> {
  PlaceRoute({
    Key? key,
    String source = 'deep_link',
    List<PageRouteInfo>? children,
  }) : super(
         PlaceRoute.name,
         args: PlaceRouteArgs(key: key, source: source),
         initialChildren: children,
       );

  static const String name = 'PlaceRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<PlaceRouteArgs>(
        orElse: () => const PlaceRouteArgs(),
      );
      return PlacePage(key: args.key, source: args.source);
    },
  );
}

class PlaceRouteArgs {
  const PlaceRouteArgs({this.key, this.source = 'deep_link'});

  final Key? key;

  final String source;

  @override
  String toString() {
    return 'PlaceRouteArgs{key: $key, source: $source}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! PlaceRouteArgs) return false;
    return key == other.key && source == other.source;
  }

  @override
  int get hashCode => key.hashCode ^ source.hashCode;
}

/// generated route for
/// [PremiumPage]
class PremiumRoute extends PageRouteInfo<void> {
  const PremiumRoute({List<PageRouteInfo>? children})
    : super(PremiumRoute.name, initialChildren: children);

  static const String name = 'PremiumRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      return const PremiumPage();
    },
  );
}

/// generated route for
/// [PrismWrappedPage]
class PrismWrappedRoute extends PageRouteInfo<PrismWrappedRouteArgs> {
  PrismWrappedRoute({
    Key? key,
    WrappedSourceValue source = WrappedSourceValue.deepLink,
    List<PageRouteInfo>? children,
  }) : super(
         PrismWrappedRoute.name,
         args: PrismWrappedRouteArgs(key: key, source: source),
         initialChildren: children,
       );

  static const String name = 'PrismWrappedRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<PrismWrappedRouteArgs>(
        orElse: () => const PrismWrappedRouteArgs(),
      );
      return PrismWrappedPage(key: args.key, source: args.source);
    },
  );
}

class PrismWrappedRouteArgs {
  const PrismWrappedRouteArgs({
    this.key,
    this.source = WrappedSourceValue.deepLink,
  });

  final Key? key;

  final WrappedSourceValue source;

  @override
  String toString() {
    return 'PrismWrappedRouteArgs{key: $key, source: $source}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! PrismWrappedRouteArgs) return false;
    return key == other.key && source == other.source;
  }

  @override
  int get hashCode => key.hashCode ^ source.hashCode;
}

/// generated route for
/// [ProfileScreen]
class ProfileRoute extends PageRouteInfo<ProfileRouteArgs> {
  ProfileRoute({
    Key? key,
    String? profileIdentifier,
    List<PageRouteInfo>? children,
  }) : super(
         ProfileRoute.name,
         args: ProfileRouteArgs(key: key, profileIdentifier: profileIdentifier),
         rawPathParams: {'identifier': profileIdentifier},
         initialChildren: children,
       );

  static const String name = 'ProfileRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final pathParams = data.inheritedPathParams;
      final args = data.argsAs<ProfileRouteArgs>(
        orElse: () => ProfileRouteArgs(
          profileIdentifier: pathParams.optString('identifier'),
        ),
      );
      return ProfileScreen(
        key: args.key,
        profileIdentifier: args.profileIdentifier,
      );
    },
  );
}

class ProfileRouteArgs {
  const ProfileRouteArgs({this.key, this.profileIdentifier});

  final Key? key;

  final String? profileIdentifier;

  @override
  String toString() {
    return 'ProfileRouteArgs{key: $key, profileIdentifier: $profileIdentifier}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! ProfileRouteArgs) return false;
    return key == other.key && profileIdentifier == other.profileIdentifier;
  }

  @override
  int get hashCode => key.hashCode ^ profileIdentifier.hashCode;
}

/// generated route for
/// [PromoCodesAdminPage]
class PromoCodesAdminRoute extends PageRouteInfo<PromoCodesAdminRouteArgs> {
  PromoCodesAdminRoute({
    Key? key,
    PromoCodeRepository? repository,
    List<PageRouteInfo>? children,
  }) : super(
         PromoCodesAdminRoute.name,
         args: PromoCodesAdminRouteArgs(key: key, repository: repository),
         initialChildren: children,
       );

  static const String name = 'PromoCodesAdminRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<PromoCodesAdminRouteArgs>(
        orElse: () => const PromoCodesAdminRouteArgs(),
      );
      return PromoCodesAdminPage(key: args.key, repository: args.repository);
    },
  );
}

class PromoCodesAdminRouteArgs {
  const PromoCodesAdminRouteArgs({this.key, this.repository});

  final Key? key;

  final PromoCodeRepository? repository;

  @override
  String toString() {
    return 'PromoCodesAdminRouteArgs{key: $key, repository: $repository}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! PromoCodesAdminRouteArgs) return false;
    return key == other.key && repository == other.repository;
  }

  @override
  int get hashCode => key.hashCode ^ repository.hashCode;
}

/// generated route for
/// [QuickTileSettingsScreen]
class QuickTileSettingsRoute extends PageRouteInfo<void> {
  const QuickTileSettingsRoute({List<PageRouteInfo>? children})
    : super(QuickTileSettingsRoute.name, initialChildren: children);

  static const String name = 'QuickTileSettingsRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      return const QuickTileSettingsScreen();
    },
  );
}

/// generated route for
/// [ReviewPhotoPreview]
class ReviewPhotoPreviewRoute
    extends PageRouteInfo<ReviewPhotoPreviewRouteArgs> {
  ReviewPhotoPreviewRoute({
    Key? key,
    required String url,
    required String thumbUrl,
    bool file = false,
    List<PageRouteInfo>? children,
  }) : super(
         ReviewPhotoPreviewRoute.name,
         args: ReviewPhotoPreviewRouteArgs(
           key: key,
           url: url,
           thumbUrl: thumbUrl,
           file: file,
         ),
         initialChildren: children,
       );

  static const String name = 'ReviewPhotoPreviewRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<ReviewPhotoPreviewRouteArgs>();
      return ReviewPhotoPreview(
        key: args.key,
        url: args.url,
        thumbUrl: args.thumbUrl,
        file: args.file,
      );
    },
  );
}

class ReviewPhotoPreviewRouteArgs {
  const ReviewPhotoPreviewRouteArgs({
    this.key,
    required this.url,
    required this.thumbUrl,
    this.file = false,
  });

  final Key? key;

  final String url;

  final String thumbUrl;

  final bool file;

  @override
  String toString() {
    return 'ReviewPhotoPreviewRouteArgs{key: $key, url: $url, thumbUrl: $thumbUrl, file: $file}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! ReviewPhotoPreviewRouteArgs) return false;
    return key == other.key &&
        url == other.url &&
        thumbUrl == other.thumbUrl &&
        file == other.file;
  }

  @override
  int get hashCode =>
      key.hashCode ^ url.hashCode ^ thumbUrl.hashCode ^ file.hashCode;
}

/// generated route for
/// [ReviewScreen]
class ReviewRoute extends PageRouteInfo<ReviewRouteArgs> {
  ReviewRoute({
    Key? key,
    int earnedCoins = 0,
    String? earnedCoinsOwnerId,
    bool showSetups = false,
    List<PageRouteInfo>? children,
  }) : super(
         ReviewRoute.name,
         args: ReviewRouteArgs(
           key: key,
           earnedCoins: earnedCoins,
           earnedCoinsOwnerId: earnedCoinsOwnerId,
           showSetups: showSetups,
         ),
         initialChildren: children,
       );

  static const String name = 'ReviewRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<ReviewRouteArgs>(
        orElse: () => const ReviewRouteArgs(),
      );
      return ReviewScreen(
        key: args.key,
        earnedCoins: args.earnedCoins,
        earnedCoinsOwnerId: args.earnedCoinsOwnerId,
        showSetups: args.showSetups,
      );
    },
  );
}

class ReviewRouteArgs {
  const ReviewRouteArgs({
    this.key,
    this.earnedCoins = 0,
    this.earnedCoinsOwnerId,
    this.showSetups = false,
  });

  final Key? key;

  final int earnedCoins;

  final String? earnedCoinsOwnerId;

  final bool showSetups;

  @override
  String toString() {
    return 'ReviewRouteArgs{key: $key, earnedCoins: $earnedCoins, earnedCoinsOwnerId: $earnedCoinsOwnerId, showSetups: $showSetups}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! ReviewRouteArgs) return false;
    return key == other.key &&
        earnedCoins == other.earnedCoins &&
        earnedCoinsOwnerId == other.earnedCoinsOwnerId &&
        showSetups == other.showSetups;
  }

  @override
  int get hashCode =>
      key.hashCode ^
      earnedCoins.hashCode ^
      earnedCoinsOwnerId.hashCode ^
      showSetups.hashCode;
}

/// generated route for
/// [RewardsPage]
class RewardsRoute extends PageRouteInfo<RewardsRouteArgs> {
  RewardsRoute({
    Key? key,
    bool showBack = true,
    bool scrollToEarn = false,
    String? redeemCode,
    List<PageRouteInfo>? children,
  }) : super(
         RewardsRoute.name,
         args: RewardsRouteArgs(
           key: key,
           showBack: showBack,
           scrollToEarn: scrollToEarn,
           redeemCode: redeemCode,
         ),
         initialChildren: children,
       );

  static const String name = 'RewardsRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<RewardsRouteArgs>(
        orElse: () => const RewardsRouteArgs(),
      );
      return RewardsPage(
        key: args.key,
        showBack: args.showBack,
        scrollToEarn: args.scrollToEarn,
        redeemCode: args.redeemCode,
      );
    },
  );
}

class RewardsRouteArgs {
  const RewardsRouteArgs({
    this.key,
    this.showBack = true,
    this.scrollToEarn = false,
    this.redeemCode,
  });

  final Key? key;

  final bool showBack;

  final bool scrollToEarn;

  final String? redeemCode;

  @override
  String toString() {
    return 'RewardsRouteArgs{key: $key, showBack: $showBack, scrollToEarn: $scrollToEarn, redeemCode: $redeemCode}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! RewardsRouteArgs) return false;
    return key == other.key &&
        showBack == other.showBack &&
        scrollToEarn == other.scrollToEarn &&
        redeemCode == other.redeemCode;
  }

  @override
  int get hashCode =>
      key.hashCode ^
      showBack.hashCode ^
      scrollToEarn.hashCode ^
      redeemCode.hashCode;
}

/// generated route for
/// [RewardsTabPage]
class RewardsTabRoute extends PageRouteInfo<void> {
  const RewardsTabRoute({List<PageRouteInfo>? children})
    : super(RewardsTabRoute.name, initialChildren: children);

  static const String name = 'RewardsTabRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      return const RewardsTabPage();
    },
  );
}

/// generated route for
/// [SearchScreen]
class SearchRoute extends PageRouteInfo<SearchRouteArgs> {
  SearchRoute({
    Key? key,
    DateTime Function()? sessionClock,
    List<PageRouteInfo>? children,
  }) : super(
         SearchRoute.name,
         args: SearchRouteArgs(key: key, sessionClock: sessionClock),
         initialChildren: children,
       );

  static const String name = 'SearchRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<SearchRouteArgs>(
        orElse: () => const SearchRouteArgs(),
      );
      return SearchScreen(key: args.key, sessionClock: args.sessionClock);
    },
  );
}

class SearchRouteArgs {
  const SearchRouteArgs({this.key, this.sessionClock});

  final Key? key;

  final DateTime Function()? sessionClock;

  @override
  String toString() {
    return 'SearchRouteArgs{key: $key, sessionClock: $sessionClock}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! SearchRouteArgs) return false;
    return key == other.key;
  }

  @override
  int get hashCode => key.hashCode;
}

/// generated route for
/// [SearchTabPage]
class SearchTabRoute extends PageRouteInfo<void> {
  const SearchTabRoute({List<PageRouteInfo>? children})
    : super(SearchTabRoute.name, initialChildren: children);

  static const String name = 'SearchTabRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      return const SearchTabPage();
    },
  );
}

/// generated route for
/// [SettingsScreen]
class SettingsRoute extends PageRouteInfo<void> {
  const SettingsRoute({List<PageRouteInfo>? children})
    : super(SettingsRoute.name, initialChildren: children);

  static const String name = 'SettingsRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      return const SettingsScreen();
    },
  );
}

/// generated route for
/// [SetupShelfPage]
class SetupShelfRoute extends PageRouteInfo<SetupShelfRouteArgs> {
  SetupShelfRoute({
    Key? key,
    required String title,
    SetupFacet? facet,
    String? creatorUid,
    SetupPlatform? platform,
    List<PageRouteInfo>? children,
  }) : super(
         SetupShelfRoute.name,
         args: SetupShelfRouteArgs(
           key: key,
           title: title,
           facet: facet,
           creatorUid: creatorUid,
           platform: platform,
         ),
         initialChildren: children,
       );

  static const String name = 'SetupShelfRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<SetupShelfRouteArgs>();
      return SetupShelfPage(
        key: args.key,
        title: args.title,
        facet: args.facet,
        creatorUid: args.creatorUid,
        platform: args.platform,
      );
    },
  );
}

class SetupShelfRouteArgs {
  const SetupShelfRouteArgs({
    this.key,
    required this.title,
    this.facet,
    this.creatorUid,
    this.platform,
  });

  final Key? key;

  final String title;

  final SetupFacet? facet;

  final String? creatorUid;

  final SetupPlatform? platform;

  @override
  String toString() {
    return 'SetupShelfRouteArgs{key: $key, title: $title, facet: $facet, creatorUid: $creatorUid, platform: $platform}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! SetupShelfRouteArgs) return false;
    return key == other.key &&
        title == other.title &&
        facet == other.facet &&
        creatorUid == other.creatorUid &&
        platform == other.platform;
  }

  @override
  int get hashCode =>
      key.hashCode ^
      title.hashCode ^
      facet.hashCode ^
      creatorUid.hashCode ^
      platform.hashCode;
}

/// generated route for
/// [SetupStepsPage]
class SetupStepsRoute extends PageRouteInfo<SetupStepsRouteArgs> {
  SetupStepsRoute({
    Key? key,
    required String setupId,
    HomeSetup? setup,
    List<PageRouteInfo>? children,
  }) : super(
         SetupStepsRoute.name,
         args: SetupStepsRouteArgs(key: key, setupId: setupId, setup: setup),
         initialChildren: children,
       );

  static const String name = 'SetupStepsRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<SetupStepsRouteArgs>();
      return SetupStepsPage(
        key: args.key,
        setupId: args.setupId,
        setup: args.setup,
      );
    },
  );
}

class SetupStepsRouteArgs {
  const SetupStepsRouteArgs({this.key, required this.setupId, this.setup});

  final Key? key;

  final String setupId;

  final HomeSetup? setup;

  @override
  String toString() {
    return 'SetupStepsRouteArgs{key: $key, setupId: $setupId, setup: $setup}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! SetupStepsRouteArgs) return false;
    return key == other.key && setupId == other.setupId && setup == other.setup;
  }

  @override
  int get hashCode => key.hashCode ^ setupId.hashCode ^ setup.hashCode;
}

/// generated route for
/// [SetupsExplorePage]
class SetupsExploreRoute extends PageRouteInfo<SetupsExploreRouteArgs> {
  SetupsExploreRoute({
    Key? key,
    SetupPlatform? platform,
    List<PageRouteInfo>? children,
  }) : super(
         SetupsExploreRoute.name,
         args: SetupsExploreRouteArgs(key: key, platform: platform),
         initialChildren: children,
       );

  static const String name = 'SetupsExploreRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<SetupsExploreRouteArgs>(
        orElse: () => const SetupsExploreRouteArgs(),
      );
      return SetupsExplorePage(key: args.key, platform: args.platform);
    },
  );
}

class SetupsExploreRouteArgs {
  const SetupsExploreRouteArgs({this.key, this.platform});

  final Key? key;

  final SetupPlatform? platform;

  @override
  String toString() {
    return 'SetupsExploreRouteArgs{key: $key, platform: $platform}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! SetupsExploreRouteArgs) return false;
    return key == other.key && platform == other.platform;
  }

  @override
  int get hashCode => key.hashCode ^ platform.hashCode;
}

/// generated route for
/// [SetupsTabPage]
class SetupsTabRoute extends PageRouteInfo<void> {
  const SetupsTabRoute({List<PageRouteInfo>? children})
    : super(SetupsTabRoute.name, initialChildren: children);

  static const String name = 'SetupsTabRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      return const SetupsTabPage();
    },
  );
}

/// generated route for
/// [ShareInPage]
class ShareInRoute extends PageRouteInfo<ShareInRouteArgs> {
  ShareInRoute({
    Key? key,
    required SharedItemKind kind,
    SharedItem? item,
    List<PageRouteInfo>? children,
  }) : super(
         ShareInRoute.name,
         args: ShareInRouteArgs(key: key, kind: kind, item: item),
         initialChildren: children,
       );

  static const String name = 'ShareInRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<ShareInRouteArgs>();
      return ShareInPage(key: args.key, kind: args.kind, item: args.item);
    },
  );
}

class ShareInRouteArgs {
  const ShareInRouteArgs({this.key, required this.kind, this.item});

  final Key? key;

  final SharedItemKind kind;

  final SharedItem? item;

  @override
  String toString() {
    return 'ShareInRouteArgs{key: $key, kind: $kind, item: $item}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! ShareInRouteArgs) return false;
    return key == other.key && kind == other.kind && item == other.item;
  }

  @override
  int get hashCode => key.hashCode ^ kind.hashCode ^ item.hashCode;
}

/// generated route for
/// [SharePrismScreen]
class SharePrismRoute extends PageRouteInfo<void> {
  const SharePrismRoute({List<PageRouteInfo>? children})
    : super(SharePrismRoute.name, initialChildren: children);

  static const String name = 'SharePrismRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      return SharePrismScreen();
    },
  );
}

/// generated route for
/// [ShareSetupPage]
class ShareSetupRoute extends PageRouteInfo<ShareSetupRouteArgs> {
  ShareSetupRoute({
    Key? key,
    HomeSetup? fix,
    HomeShotPicker? pickShot,
    List<PageRouteInfo>? children,
  }) : super(
         ShareSetupRoute.name,
         args: ShareSetupRouteArgs(key: key, fix: fix, pickShot: pickShot),
         initialChildren: children,
       );

  static const String name = 'ShareSetupRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<ShareSetupRouteArgs>(
        orElse: () => const ShareSetupRouteArgs(),
      );
      return ShareSetupPage(
        key: args.key,
        fix: args.fix,
        pickShot: args.pickShot,
      );
    },
  );
}

class ShareSetupRouteArgs {
  const ShareSetupRouteArgs({this.key, this.fix, this.pickShot});

  final Key? key;

  final HomeSetup? fix;

  final HomeShotPicker? pickShot;

  @override
  String toString() {
    return 'ShareSetupRouteArgs{key: $key, fix: $fix, pickShot: $pickShot}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! ShareSetupRouteArgs) return false;
    return key == other.key && fix == other.fix && pickShot == other.pickShot;
  }

  @override
  int get hashCode => key.hashCode ^ fix.hashCode ^ pickShot.hashCode;
}

/// generated route for
/// [ShopPage]
class ShopRoute extends PageRouteInfo<void> {
  const ShopRoute({List<PageRouteInfo>? children})
    : super(ShopRoute.name, initialChildren: children);

  static const String name = 'ShopRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      return const ShopPage();
    },
  );
}

/// generated route for
/// [SpinWheelPage]
class SpinWheelRoute extends PageRouteInfo<SpinWheelRouteArgs> {
  SpinWheelRoute({
    Key? key,
    SpinFunction? spin,
    ValueListenable<SpinWheelStatus>? status,
    ValueListenable<int>? balance,
    List<PageRouteInfo>? children,
  }) : super(
         SpinWheelRoute.name,
         args: SpinWheelRouteArgs(
           key: key,
           spin: spin,
           status: status,
           balance: balance,
         ),
         initialChildren: children,
       );

  static const String name = 'SpinWheelRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<SpinWheelRouteArgs>(
        orElse: () => const SpinWheelRouteArgs(),
      );
      return SpinWheelPage(
        key: args.key,
        spin: args.spin,
        status: args.status,
        balance: args.balance,
      );
    },
  );
}

class SpinWheelRouteArgs {
  const SpinWheelRouteArgs({this.key, this.spin, this.status, this.balance});

  final Key? key;

  final SpinFunction? spin;

  final ValueListenable<SpinWheelStatus>? status;

  final ValueListenable<int>? balance;

  @override
  String toString() {
    return 'SpinWheelRouteArgs{key: $key, spin: $spin, status: $status, balance: $balance}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! SpinWheelRouteArgs) return false;
    return key == other.key &&
        spin == other.spin &&
        status == other.status &&
        balance == other.balance;
  }

  @override
  int get hashCode =>
      key.hashCode ^ spin.hashCode ^ status.hashCode ^ balance.hashCode;
}

/// generated route for
/// [SplashWidget]
class SplashWidgetRoute extends PageRouteInfo<void> {
  const SplashWidgetRoute({List<PageRouteInfo>? children})
    : super(SplashWidgetRoute.name, initialChildren: children);

  static const String name = 'SplashWidgetRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      return const SplashWidget();
    },
  );
}

/// generated route for
/// [SwipeReviewScreen]
class SwipeReviewRoute extends PageRouteInfo<void> {
  const SwipeReviewRoute({List<PageRouteInfo>? children})
    : super(SwipeReviewRoute.name, initialChildren: children);

  static const String name = 'SwipeReviewRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      return const SwipeReviewScreen();
    },
  );
}

/// generated route for
/// [ThemeView]
class ThemeViewRoute extends PageRouteInfo<void> {
  const ThemeViewRoute({List<PageRouteInfo>? children})
    : super(ThemeViewRoute.name, initialChildren: children);

  static const String name = 'ThemeViewRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      return ThemeView();
    },
  );
}

/// generated route for
/// [UploadWallScreen]
class UploadWallRoute extends PageRouteInfo<UploadWallRouteArgs> {
  UploadWallRoute({
    Key? key,
    required File image,
    UploadBatch? batch,
    ResubmissionSeed? resubmission,
    UploadDraft? resumedDraft,
    ChallengeSeed? challengeSeed,
    VariantSeed? variantSeed,
    LiveUploadInput? live,
    Size? imageSizeForTesting,
    Future<void> Function()? prepareImageForTesting,
    Future<GitHubContent> Function({required bool isThumbnail})?
    uploadFileForTesting,
    Future<GitHubContent> Function({required String path})?
    uploadLiveFileForTesting,
    Future<void> Function({required String path, required String sha})?
    deleteFileForTesting,
    Future<WallSubmissionResult> Function()? createRecordForTesting,
    Future<WallSubmissionResult> Function({
      required String id,
      required SubmissionMetadata metadata,
    })?
    createRecordWithMetadataForTesting,
    Future<void> Function()? presentPaywallForTesting,
    DateTime Function()? nowForTesting,
    UploadDraftStore? draftStoreForTesting,
    LastSubmissionDefaultsStore? defaultsStoreForTesting,
    List<PageRouteInfo>? children,
  }) : super(
         UploadWallRoute.name,
         args: UploadWallRouteArgs(
           key: key,
           image: image,
           batch: batch,
           resubmission: resubmission,
           resumedDraft: resumedDraft,
           challengeSeed: challengeSeed,
           variantSeed: variantSeed,
           live: live,
           imageSizeForTesting: imageSizeForTesting,
           prepareImageForTesting: prepareImageForTesting,
           uploadFileForTesting: uploadFileForTesting,
           uploadLiveFileForTesting: uploadLiveFileForTesting,
           deleteFileForTesting: deleteFileForTesting,
           createRecordForTesting: createRecordForTesting,
           createRecordWithMetadataForTesting:
               createRecordWithMetadataForTesting,
           presentPaywallForTesting: presentPaywallForTesting,
           nowForTesting: nowForTesting,
           draftStoreForTesting: draftStoreForTesting,
           defaultsStoreForTesting: defaultsStoreForTesting,
         ),
         initialChildren: children,
       );

  static const String name = 'UploadWallRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<UploadWallRouteArgs>();
      return UploadWallScreen(
        key: args.key,
        image: args.image,
        batch: args.batch,
        resubmission: args.resubmission,
        resumedDraft: args.resumedDraft,
        challengeSeed: args.challengeSeed,
        variantSeed: args.variantSeed,
        live: args.live,
        imageSizeForTesting: args.imageSizeForTesting,
        prepareImageForTesting: args.prepareImageForTesting,
        uploadFileForTesting: args.uploadFileForTesting,
        uploadLiveFileForTesting: args.uploadLiveFileForTesting,
        deleteFileForTesting: args.deleteFileForTesting,
        createRecordForTesting: args.createRecordForTesting,
        createRecordWithMetadataForTesting:
            args.createRecordWithMetadataForTesting,
        presentPaywallForTesting: args.presentPaywallForTesting,
        nowForTesting: args.nowForTesting,
        draftStoreForTesting: args.draftStoreForTesting,
        defaultsStoreForTesting: args.defaultsStoreForTesting,
      );
    },
  );
}

class UploadWallRouteArgs {
  const UploadWallRouteArgs({
    this.key,
    required this.image,
    this.batch,
    this.resubmission,
    this.resumedDraft,
    this.challengeSeed,
    this.variantSeed,
    this.live,
    this.imageSizeForTesting,
    this.prepareImageForTesting,
    this.uploadFileForTesting,
    this.uploadLiveFileForTesting,
    this.deleteFileForTesting,
    this.createRecordForTesting,
    this.createRecordWithMetadataForTesting,
    this.presentPaywallForTesting,
    this.nowForTesting,
    this.draftStoreForTesting,
    this.defaultsStoreForTesting,
  });

  final Key? key;

  final File image;

  final UploadBatch? batch;

  final ResubmissionSeed? resubmission;

  final UploadDraft? resumedDraft;

  final ChallengeSeed? challengeSeed;

  final VariantSeed? variantSeed;

  final LiveUploadInput? live;

  final Size? imageSizeForTesting;

  final Future<void> Function()? prepareImageForTesting;

  final Future<GitHubContent> Function({required bool isThumbnail})?
  uploadFileForTesting;

  final Future<GitHubContent> Function({required String path})?
  uploadLiveFileForTesting;

  final Future<void> Function({required String path, required String sha})?
  deleteFileForTesting;

  final Future<WallSubmissionResult> Function()? createRecordForTesting;

  final Future<WallSubmissionResult> Function({
    required String id,
    required SubmissionMetadata metadata,
  })?
  createRecordWithMetadataForTesting;

  final Future<void> Function()? presentPaywallForTesting;

  final DateTime Function()? nowForTesting;

  final UploadDraftStore? draftStoreForTesting;

  final LastSubmissionDefaultsStore? defaultsStoreForTesting;

  @override
  String toString() {
    return 'UploadWallRouteArgs{key: $key, image: $image, batch: $batch, resubmission: $resubmission, resumedDraft: $resumedDraft, challengeSeed: $challengeSeed, variantSeed: $variantSeed, live: $live, imageSizeForTesting: $imageSizeForTesting, prepareImageForTesting: $prepareImageForTesting, uploadFileForTesting: $uploadFileForTesting, uploadLiveFileForTesting: $uploadLiveFileForTesting, deleteFileForTesting: $deleteFileForTesting, createRecordForTesting: $createRecordForTesting, createRecordWithMetadataForTesting: $createRecordWithMetadataForTesting, presentPaywallForTesting: $presentPaywallForTesting, nowForTesting: $nowForTesting, draftStoreForTesting: $draftStoreForTesting, defaultsStoreForTesting: $defaultsStoreForTesting}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! UploadWallRouteArgs) return false;
    return key == other.key &&
        image == other.image &&
        batch == other.batch &&
        resubmission == other.resubmission &&
        resumedDraft == other.resumedDraft &&
        challengeSeed == other.challengeSeed &&
        variantSeed == other.variantSeed &&
        live == other.live &&
        imageSizeForTesting == other.imageSizeForTesting &&
        draftStoreForTesting == other.draftStoreForTesting &&
        defaultsStoreForTesting == other.defaultsStoreForTesting;
  }

  @override
  int get hashCode =>
      key.hashCode ^
      image.hashCode ^
      batch.hashCode ^
      resubmission.hashCode ^
      resumedDraft.hashCode ^
      challengeSeed.hashCode ^
      variantSeed.hashCode ^
      live.hashCode ^
      imageSizeForTesting.hashCode ^
      draftStoreForTesting.hashCode ^
      defaultsStoreForTesting.hashCode;
}

/// generated route for
/// [UserSearch]
class UserSearchRoute extends PageRouteInfo<void> {
  const UserSearchRoute({List<PageRouteInfo>? children})
    : super(UserSearchRoute.name, initialChildren: children);

  static const String name = 'UserSearchRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      return const UserSearch();
    },
  );
}

/// generated route for
/// [WallRequestsPage]
class WallRequestsRoute extends PageRouteInfo<WallRequestsRouteArgs> {
  WallRequestsRoute({
    Key? key,
    String tab = 'top',
    List<PageRouteInfo>? children,
  }) : super(
         WallRequestsRoute.name,
         args: WallRequestsRouteArgs(key: key, tab: tab),
         rawQueryParams: {'tab': tab},
         initialChildren: children,
       );

  static const String name = 'WallRequestsRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final queryParams = data.queryParams;
      final args = data.argsAs<WallRequestsRouteArgs>(
        orElse: () =>
            WallRequestsRouteArgs(tab: queryParams.getString('tab', 'top')),
      );
      return WrappedRoute(
        child: WallRequestsPage(key: args.key, tab: args.tab),
      );
    },
  );
}

class WallRequestsRouteArgs {
  const WallRequestsRouteArgs({this.key, this.tab = 'top'});

  final Key? key;

  final String tab;

  @override
  String toString() {
    return 'WallRequestsRouteArgs{key: $key, tab: $tab}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! WallRequestsRouteArgs) return false;
    return key == other.key && tab == other.tab;
  }

  @override
  int get hashCode => key.hashCode ^ tab.hashCode;
}

/// generated route for
/// [WallpaperDetailScreen]
class WallpaperDetailRoute extends PageRouteInfo<WallpaperDetailRouteArgs> {
  WallpaperDetailRoute({
    Key? key,
    FeedItemEntity? entity,
    String? wallId,
    WallpaperSource? source,
    String? thumbnailUrl,
    AnalyticsSurfaceValue analyticsSurface =
        AnalyticsSurfaceValue.wallpaperScreen,
    String? heroTag,
    File? localFile,
    double? aspectRatio,
    String? requestId,
    WallpaperFeed? feed,
    bool desktopDownload = false,
    bool openFolderSheet = false,
    WallOpenEntryValue? entry,
    List<PageRouteInfo>? children,
  }) : super(
         WallpaperDetailRoute.name,
         args: WallpaperDetailRouteArgs(
           key: key,
           entity: entity,
           wallId: wallId,
           source: source,
           thumbnailUrl: thumbnailUrl,
           analyticsSurface: analyticsSurface,
           heroTag: heroTag,
           localFile: localFile,
           aspectRatio: aspectRatio,
           requestId: requestId,
           feed: feed,
           desktopDownload: desktopDownload,
           openFolderSheet: openFolderSheet,
           entry: entry,
         ),
         initialChildren: children,
       );

  static const String name = 'WallpaperDetailRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<WallpaperDetailRouteArgs>(
        orElse: () => const WallpaperDetailRouteArgs(),
      );
      return WrappedRoute(
        child: WallpaperDetailScreen(
          key: args.key,
          entity: args.entity,
          wallId: args.wallId,
          source: args.source,
          thumbnailUrl: args.thumbnailUrl,
          analyticsSurface: args.analyticsSurface,
          heroTag: args.heroTag,
          localFile: args.localFile,
          aspectRatio: args.aspectRatio,
          requestId: args.requestId,
          feed: args.feed,
          desktopDownload: args.desktopDownload,
          openFolderSheet: args.openFolderSheet,
          entry: args.entry,
        ),
      );
    },
  );
}

class WallpaperDetailRouteArgs {
  const WallpaperDetailRouteArgs({
    this.key,
    this.entity,
    this.wallId,
    this.source,
    this.thumbnailUrl,
    this.analyticsSurface = AnalyticsSurfaceValue.wallpaperScreen,
    this.heroTag,
    this.localFile,
    this.aspectRatio,
    this.requestId,
    this.feed,
    this.desktopDownload = false,
    this.openFolderSheet = false,
    this.entry,
  });

  final Key? key;

  final FeedItemEntity? entity;

  final String? wallId;

  final WallpaperSource? source;

  final String? thumbnailUrl;

  final AnalyticsSurfaceValue analyticsSurface;

  final String? heroTag;

  final File? localFile;

  final double? aspectRatio;

  final String? requestId;

  final WallpaperFeed? feed;

  final bool desktopDownload;

  final bool openFolderSheet;

  final WallOpenEntryValue? entry;

  @override
  String toString() {
    return 'WallpaperDetailRouteArgs{key: $key, entity: $entity, wallId: $wallId, source: $source, thumbnailUrl: $thumbnailUrl, analyticsSurface: $analyticsSurface, heroTag: $heroTag, localFile: $localFile, aspectRatio: $aspectRatio, requestId: $requestId, feed: $feed, desktopDownload: $desktopDownload, openFolderSheet: $openFolderSheet, entry: $entry}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! WallpaperDetailRouteArgs) return false;
    return key == other.key &&
        entity == other.entity &&
        wallId == other.wallId &&
        source == other.source &&
        thumbnailUrl == other.thumbnailUrl &&
        analyticsSurface == other.analyticsSurface &&
        heroTag == other.heroTag &&
        localFile == other.localFile &&
        aspectRatio == other.aspectRatio &&
        requestId == other.requestId &&
        feed == other.feed &&
        desktopDownload == other.desktopDownload &&
        openFolderSheet == other.openFolderSheet &&
        entry == other.entry;
  }

  @override
  int get hashCode =>
      key.hashCode ^
      entity.hashCode ^
      wallId.hashCode ^
      source.hashCode ^
      thumbnailUrl.hashCode ^
      analyticsSurface.hashCode ^
      heroTag.hashCode ^
      localFile.hashCode ^
      aspectRatio.hashCode ^
      requestId.hashCode ^
      feed.hashCode ^
      desktopDownload.hashCode ^
      openFolderSheet.hashCode ^
      entry.hashCode;
}

/// generated route for
/// [WallpaperFilterScreen]
class WallpaperFilterRoute extends PageRouteInfo<WallpaperFilterRouteArgs> {
  WallpaperFilterRoute({
    required String filePath,
    bool sharedImage = false,
    Key? key,
    List<PageRouteInfo>? children,
  }) : super(
         WallpaperFilterRoute.name,
         args: WallpaperFilterRouteArgs(
           filePath: filePath,
           sharedImage: sharedImage,
           key: key,
         ),
         initialChildren: children,
       );

  static const String name = 'WallpaperFilterRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<WallpaperFilterRouteArgs>();
      return WallpaperFilterScreen(
        filePath: args.filePath,
        sharedImage: args.sharedImage,
        key: args.key,
      );
    },
  );
}

class WallpaperFilterRouteArgs {
  const WallpaperFilterRouteArgs({
    required this.filePath,
    this.sharedImage = false,
    this.key,
  });

  final String filePath;

  final bool sharedImage;

  final Key? key;

  @override
  String toString() {
    return 'WallpaperFilterRouteArgs{filePath: $filePath, sharedImage: $sharedImage, key: $key}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! WallpaperFilterRouteArgs) return false;
    return filePath == other.filePath &&
        sharedImage == other.sharedImage &&
        key == other.key;
  }

  @override
  int get hashCode => filePath.hashCode ^ sharedImage.hashCode ^ key.hashCode;
}

/// generated route for
/// [WallpaperPositionScreen]
class WallpaperPositionRoute extends PageRouteInfo<WallpaperPositionRouteArgs> {
  WallpaperPositionRoute({
    Key? key,
    required String imageUrl,
    String? thumbnailUrl,
    String? entryPoint,
    List<PageRouteInfo>? children,
  }) : super(
         WallpaperPositionRoute.name,
         args: WallpaperPositionRouteArgs(
           key: key,
           imageUrl: imageUrl,
           thumbnailUrl: thumbnailUrl,
           entryPoint: entryPoint,
         ),
         initialChildren: children,
       );

  static const String name = 'WallpaperPositionRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final args = data.argsAs<WallpaperPositionRouteArgs>();
      return WallpaperPositionScreen(
        key: args.key,
        imageUrl: args.imageUrl,
        thumbnailUrl: args.thumbnailUrl,
        entryPoint: args.entryPoint,
      );
    },
  );
}

class WallpaperPositionRouteArgs {
  const WallpaperPositionRouteArgs({
    this.key,
    required this.imageUrl,
    this.thumbnailUrl,
    this.entryPoint,
  });

  final Key? key;

  final String imageUrl;

  final String? thumbnailUrl;

  final String? entryPoint;

  @override
  String toString() {
    return 'WallpaperPositionRouteArgs{key: $key, imageUrl: $imageUrl, thumbnailUrl: $thumbnailUrl, entryPoint: $entryPoint}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! WallpaperPositionRouteArgs) return false;
    return key == other.key &&
        imageUrl == other.imageUrl &&
        thumbnailUrl == other.thumbnailUrl &&
        entryPoint == other.entryPoint;
  }

  @override
  int get hashCode =>
      key.hashCode ^
      imageUrl.hashCode ^
      thumbnailUrl.hashCode ^
      entryPoint.hashCode;
}

/// generated route for
/// [WeeklyChallengePage]
class WeeklyChallengeRoute extends PageRouteInfo<WeeklyChallengeRouteArgs> {
  WeeklyChallengeRoute({
    required String challengeId,
    WeeklyChallengesCubit? cubit,
    Key? key,
    List<PageRouteInfo>? children,
  }) : super(
         WeeklyChallengeRoute.name,
         args: WeeklyChallengeRouteArgs(
           challengeId: challengeId,
           cubit: cubit,
           key: key,
         ),
         rawPathParams: {'challengeId': challengeId},
         initialChildren: children,
       );

  static const String name = 'WeeklyChallengeRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      final pathParams = data.inheritedPathParams;
      final args = data.argsAs<WeeklyChallengeRouteArgs>(
        orElse: () => WeeklyChallengeRouteArgs(
          challengeId: pathParams.getString('challengeId'),
        ),
      );
      return WeeklyChallengePage(
        challengeId: args.challengeId,
        cubit: args.cubit,
        key: args.key,
      );
    },
  );
}

class WeeklyChallengeRouteArgs {
  const WeeklyChallengeRouteArgs({
    required this.challengeId,
    this.cubit,
    this.key,
  });

  final String challengeId;

  final WeeklyChallengesCubit? cubit;

  final Key? key;

  @override
  String toString() {
    return 'WeeklyChallengeRouteArgs{challengeId: $challengeId, cubit: $cubit, key: $key}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! WeeklyChallengeRouteArgs) return false;
    return challengeId == other.challengeId &&
        cubit == other.cubit &&
        key == other.key;
  }

  @override
  int get hashCode => challengeId.hashCode ^ cubit.hashCode ^ key.hashCode;
}

/// generated route for
/// [WotdArchivePage]
class WotdArchiveRoute extends PageRouteInfo<void> {
  const WotdArchiveRoute({List<PageRouteInfo>? children})
    : super(WotdArchiveRoute.name, initialChildren: children);

  static const String name = 'WotdArchiveRoute';

  static PageInfo page = PageInfo(
    name,
    builder: (data) {
      return WrappedRoute(child: const WotdArchivePage());
    },
  );
}
