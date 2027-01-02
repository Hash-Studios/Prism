// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

// **************************************************************************
// InjectableConfigGenerator
// **************************************************************************

// ignore_for_file: type=lint
// coverage:ignore-file

// ignore_for_file: no_leading_underscores_for_library_prefixes
import 'package:cloud_firestore/cloud_firestore.dart' as _i974;
import 'package:firebase_remote_config/firebase_remote_config.dart' as _i627;
import 'package:get_it/get_it.dart' as _i174;
import 'package:injectable/injectable.dart' as _i526;
import 'package:internet_connection_checker/internet_connection_checker.dart'
    as _i973;

import '../../data/content_reports/firebase_content_report_repository.dart'
    as _i1058;
import '../../data/notifications/notification_tombstones.dart' as _i150;
import '../../data/user_blocks/firebase_user_block_repository.dart' as _i545;
import '../../data/view_stats/firebase_view_stats_repository.dart' as _i818;
import '../../features/admin_review/biz/bloc/review_batch_bloc.dart' as _i711;
import '../../features/admin_review/data/admin_moderation_repository.dart'
    as _i25;
import '../../features/admin_review/data/review_batch_repository.dart' as _i122;
import '../../features/ads/biz/bloc/ads_bloc.j.dart' as _i567;
import '../../features/ads/data/repositories/ads_repository_impl.dart' as _i418;
import '../../features/ads/domain/repositories/ads_repository.dart' as _i1055;
import '../../features/ads/domain/usecases/ads_usecases.dart' as _i321;
import '../../features/ai_wallpaper/data/repositories/ai_generation_repository_impl.dart'
    as _i673;
import '../../features/auto_rotate/biz/bloc/auto_rotate_bloc.j.dart' as _i408;
import '../../features/auto_rotate/data/repositories/auto_rotate_repository_impl.dart'
    as _i948;
import '../../features/auto_rotate/domain/repositories/auto_rotate_repository.dart'
    as _i563;
import '../../features/badges/biz/bloc/badges_bloc.dart' as _i219;
import '../../features/badges/data/repositories/badge_repository_impl.dart'
    as _i700;
import '../../features/badges/domain/repositories/badge_repository.dart'
    as _i360;
import '../../features/category_feed/biz/bloc/category_feed_bloc.j.dart'
    as _i195;
import '../../features/category_feed/data/repositories/category_feed_repository_impl.dart'
    as _i307;
import '../../features/category_feed/domain/repositories/category_feed_repository.dart'
    as _i563;
import '../../features/category_feed/domain/usecases/category_feed_usecases.dart'
    as _i301;
import '../../features/creator_directory/biz/creator_directory_cubit.dart'
    as _i361;
import '../../features/creator_directory/biz/creator_directory_opt_out_cubit.dart'
    as _i686;
import '../../features/creator_directory/biz/followed_by_cubit.dart' as _i720;
import '../../features/creator_directory/biz/similar_creators_offer_session.dart'
    as _i147;
import '../../features/creator_directory/data/creator_directory_repository_impl.dart'
    as _i1049;
import '../../features/creator_directory/domain/creator_directory_repository.dart'
    as _i612;
import '../../features/creator_fund/biz/bloc/creator_fund_bloc.j.dart' as _i424;
import '../../features/creator_fund/data/creator_fund_repository_impl.dart'
    as _i707;
import '../../features/creator_fund/domain/creator_fund_repository.dart'
    as _i916;
import '../../features/creator_stats/biz/bloc/creator_stats_bloc.j.dart'
    as _i1061;
import '../../features/creator_stats/data/creator_stats_repository_impl.dart'
    as _i899;
import '../../features/creator_stats/domain/creator_stats.dart' as _i330;
import '../../features/creator_stats/domain/get_creator_stats.dart' as _i685;
import '../../features/day_night/biz/bloc/day_night_bloc.j.dart' as _i136;
import '../../features/day_night/data/repositories/day_night_repository_impl.dart'
    as _i665;
import '../../features/day_night/domain/repositories/day_night_repository.dart'
    as _i400;
import '../../features/desktop_submission/data/desktop_submission_repository.dart'
    as _i520;
import '../../features/draw/biz/bloc/draw_bloc.j.dart' as _i269;
import '../../features/draw/data/repositories/draw_repository_impl.dart'
    as _i342;
import '../../features/draw/domain/repositories/draw_repository.dart' as _i253;
import '../../features/drops/biz/bloc/drops_bloc.j.dart' as _i849;
import '../../features/drops/data/repositories/drops_repository_impl.dart'
    as _i591;
import '../../features/drops/domain/repositories/drops_repository.dart' as _i96;
import '../../features/editors_choice/biz/editors_choice_cubit.dart' as _i19;
import '../../features/editors_choice/data/editors_choice_repository_impl.dart'
    as _i534;
import '../../features/editors_choice/domain/editors_choice_repository.dart'
    as _i365;
import '../../features/favourite_walls/biz/bloc/favourite_walls_bloc.j.dart'
    as _i782;
import '../../features/favourite_walls/biz/favourite_counts_cubit.dart'
    as _i465;
import '../../features/favourite_walls/data/favourites_sync_service.dart'
    as _i99;
import '../../features/favourite_walls/data/guest_favourites_merger.dart'
    as _i649;
import '../../features/favourite_walls/data/guest_favourites_store.dart'
    as _i672;
import '../../features/favourite_walls/data/repositories/favourite_counts_repository_impl.dart'
    as _i931;
import '../../features/favourite_walls/data/repositories/favourite_walls_repository_impl.dart'
    as _i176;
import '../../features/favourite_walls/domain/repositories/favourite_counts_repository.dart'
    as _i761;
import '../../features/favourite_walls/domain/repositories/favourite_walls_repository.dart'
    as _i643;
import '../../features/favourite_walls/domain/usecases/favourite_walls_usecases.dart'
    as _i406;
import '../../features/first_48h_ritual/biz/first_48h_ritual_cubit.dart'
    as _i452;
import '../../features/first_48h_ritual/data/first_48h_ritual_store.dart'
    as _i357;
import '../../features/first_48h_ritual/data/ritual_drop_candidate_provider.dart'
    as _i112;
import '../../features/folders/biz/bloc/folders_bloc.j.dart' as _i129;
import '../../features/folders/biz/folder_discover_cubit.dart' as _i275;
import '../../features/folders/biz/folder_save/folder_save_bloc.j.dart'
    as _i1021;
import '../../features/folders/biz/public_folder_cubit.dart' as _i651;
import '../../features/folders/data/folder_save_gateway_impl.dart' as _i94;
import '../../features/folders/data/repositories/folders_repository_impl.dart'
    as _i342;
import '../../features/folders/data/repositories/public_folders_repository_impl.dart'
    as _i994;
import '../../features/folders/data/repositories/shared_folders_repository_impl.dart'
    as _i347;
import '../../features/folders/data/repositories/smart_folders_repository_impl.dart'
    as _i406;
import '../../features/folders/domain/repositories/folder_save_gateway.dart'
    as _i507;
import '../../features/folders/domain/repositories/folders_repository.dart'
    as _i847;
import '../../features/folders/domain/repositories/public_folders_repository.dart'
    as _i279;
import '../../features/folders/domain/repositories/shared_folders_repository.dart'
    as _i249;
import '../../features/folders/domain/repositories/smart_folders_repository.dart'
    as _i213;
import '../../features/followed_topics/data/followed_topics_store.dart'
    as _i407;
import '../../features/in_app_notifications/biz/bloc/in_app_notifications_bloc.j.dart'
    as _i584;
import '../../features/in_app_notifications/data/repositories/notifications_repository_impl.dart'
    as _i1017;
import '../../features/in_app_notifications/domain/repositories/notifications_repository.dart'
    as _i366;
import '../../features/in_app_notifications/domain/usecases/notifications_usecases.dart'
    as _i474;
import '../../features/layout_prefs/data/layout_prefs_store.dart' as _i633;
import '../../features/leaderboard/biz/bloc/leaderboard_bloc.j.dart' as _i688;
import '../../features/leaderboard/data/repositories/leaderboard_repository_impl.dart'
    as _i1008;
import '../../features/leaderboard/domain/repositories/leaderboard_repository.dart'
    as _i655;
import '../../features/live_photo/data/repositories/live_photo_repository_impl.dart'
    as _i157;
import '../../features/live_photo/domain/repositories/live_photo_repository.dart'
    as _i574;
import '../../features/live_wallpaper/data/live_texture_preparer.dart'
    as _i1003;
import '../../features/live_wallpaper/data/repositories/live_wallpaper_repository_impl.dart'
    as _i1067;
import '../../features/live_wallpaper/domain/repositories/live_wallpaper_repository.dart'
    as _i485;
import '../../features/lock_screen_composer/biz/bloc/lock_screen_composer_bloc.j.dart'
    as _i200;
import '../../features/moods/biz/gallery_walls_cubit.dart' as _i722;
import '../../features/moods/biz/mood_walls_cubit.dart' as _i727;
import '../../features/moods/biz/moods_cubit.dart' as _i907;
import '../../features/moods/data/mood_repository_impl.dart' as _i544;
import '../../features/moods/domain/repositories/mood_repository.dart' as _i386;
import '../../features/onboarding_v2/src/biz/onboarding_v2_bloc.j.dart'
    as _i224;
import '../../features/onboarding_v2/src/data/repo/onboarding_v2_repo.dart'
    as _i897;
import '../../features/onboarding_v2/src/data/repo/onboarding_v2_repo_impl.dart'
    as _i794;
import '../../features/onboarding_v2/src/domain/usecases/complete_onboarding_v2_usecase.dart'
    as _i975;
import '../../features/onboarding_v2/src/domain/usecases/fetch_starter_pack_usecase.dart'
    as _i132;
import '../../features/onboarding_v2/src/domain/usecases/follow_starter_pack_usecase.dart'
    as _i74;
import '../../features/onboarding_v2/src/domain/usecases/save_interests_usecase.dart'
    as _i95;
import '../../features/onboarding_v2/src/services/first_wallpaper_service.dart'
    as _i502;
import '../../features/personalized_feed/biz/bloc/following_feed_bloc.j.dart'
    as _i567;
import '../../features/personalized_feed/biz/bloc/personalized_feed_bloc.j.dart'
    as _i872;
import '../../features/personalized_feed/biz/bloc/popular_feed_bloc.j.dart'
    as _i226;
import '../../features/personalized_feed/data/feed_impression_store.dart'
    as _i535;
import '../../features/personalized_feed/data/personalized_feed_repository_impl.dart'
    as _i903;
import '../../features/personalized_feed/domain/repositories/personalized_feed_repository.dart'
    as _i567;
import '../../features/personalized_feed/domain/usecases/personalized_feed_usecases.dart'
    as _i212;
import '../../features/pexels_feed/data/repositories/pexels_wallpaper_repository_impl.dart'
    as _i914;
import '../../features/pexels_feed/domain/repositories/pexels_wallpaper_repository.dart'
    as _i312;
import '../../features/place/data/place_repository.dart' as _i452;
import '../../features/prism_feed/biz/bloc/latest_feed_bloc.j.dart' as _i462;
import '../../features/prism_feed/data/prism_wall_search.dart' as _i289;
import '../../features/prism_feed/data/repositories/prism_wallpaper_repository_impl.dart'
    as _i759;
import '../../features/prism_feed/domain/repositories/prism_wallpaper_repository.dart'
    as _i727;
import '../../features/public_profile/biz/bloc/public_profile_bloc.j.dart'
    as _i717;
import '../../features/public_profile/data/repositories/public_profile_repository_impl.dart'
    as _i769;
import '../../features/public_profile/domain/repositories/public_profile_repository.dart'
    as _i817;
import '../../features/public_profile/domain/usecases/public_profile_usecases.dart'
    as _i446;
import '../../features/quests/biz/bloc/quests_bloc.j.dart' as _i896;
import '../../features/quests/data/repositories/quests_repository_impl.dart'
    as _i419;
import '../../features/quests/domain/repositories/quests_repository.dart'
    as _i651;
import '../../features/session/biz/bloc/session_bloc.j.dart' as _i364;
import '../../features/session/data/repositories/session_repository_impl.dart'
    as _i1021;
import '../../features/session/domain/repositories/session_repository.dart'
    as _i738;
import '../../features/session/domain/usecases/session_usecases.dart' as _i986;
import '../../features/shop/biz/bloc/shop_bloc.j.dart' as _i693;
import '../../features/startup/biz/bloc/startup_bloc.j.dart' as _i313;
import '../../features/startup/data/repositories/startup_repository_impl.dart'
    as _i152;
import '../../features/startup/domain/repositories/startup_repository.dart'
    as _i721;
import '../../features/startup/domain/usecases/bootstrap_app_usecase.dart'
    as _i415;
import '../../features/streak/bloc/streak_shop_bloc.dart' as _i456;
import '../../features/taste_quiz/data/repositories/taste_quiz_repository_impl.dart'
    as _i939;
import '../../features/taste_quiz/domain/repositories/taste_quiz_repository.dart'
    as _i887;
import '../../features/theme_mode/biz/bloc/theme_bloc.j.dart' as _i583;
import '../../features/theme_mode/data/repositories/theme_repository_impl.dart'
    as _i593;
import '../../features/theme_mode/domain/repositories/theme_repository.dart'
    as _i428;
import '../../features/theme_mode/domain/usecases/theme_usecases.dart' as _i937;
import '../../features/trending/biz/bloc/trending_bloc.j.dart' as _i203;
import '../../features/trending/data/repositories/trending_repository_impl.dart'
    as _i149;
import '../../features/trending/domain/repositories/trending_repository.dart'
    as _i72;
import '../../features/trending/domain/usecases/fetch_trending_usecase.dart'
    as _i886;
import '../../features/user_blocks/domain/repositories/user_block_repository.dart'
    as _i112;
import '../../features/user_search/biz/bloc/search_discovery_bloc.j.dart'
    as _i39;
import '../../features/user_search/biz/bloc/user_search_bloc.j.dart' as _i733;
import '../../features/user_search/data/photo_search_service.dart' as _i93;
import '../../features/user_search/data/repositories/user_search_repository_impl.dart'
    as _i352;
import '../../features/user_search/data/wallpaper_search_service.dart' as _i577;
import '../../features/user_search/domain/repositories/user_search_repository.dart'
    as _i204;
import '../../features/user_search/domain/usecases/search_users_usecase.dart'
    as _i750;
import '../../features/wall_comments/data/wall_comments_repository.dart'
    as _i375;
import '../../features/wall_of_the_day/biz/bloc/wotd_archive_bloc.j.dart'
    as _i71;
import '../../features/wall_of_the_day/biz/bloc/wotd_bloc.j.dart' as _i183;
import '../../features/wall_of_the_day/data/repositories/wall_of_the_day_repository_impl.dart'
    as _i1070;
import '../../features/wall_of_the_day/domain/repositories/wall_of_the_day_repository.dart'
    as _i489;
import '../../features/wall_of_the_day/domain/usecases/fetch_wall_of_the_day_usecase.dart'
    as _i398;
import '../../features/wall_of_the_day/domain/usecases/fetch_wotd_archive_usecase.dart'
    as _i353;
import '../../features/wall_remix/biz/remix_credit_cubit.dart' as _i1026;
import '../../features/wall_remix/biz/remixes_cubit.dart' as _i405;
import '../../features/wall_remix/data/wall_remix_repository.dart' as _i244;
import '../../features/wall_requests/biz/wall_request_sheet_cubit.dart'
    as _i658;
import '../../features/wall_requests/biz/wall_requests_cubit.dart' as _i1007;
import '../../features/wall_requests/data/wall_requests_repository_impl.dart'
    as _i221;
import '../../features/wall_requests/domain/repositories/wall_requests_repository.dart'
    as _i663;
import '../../features/wallhaven_feed/data/repositories/wallhaven_wallpaper_repository_impl.dart'
    as _i387;
import '../../features/wallhaven_feed/domain/repositories/wallhaven_wallpaper_repository.dart'
    as _i604;
import '../../features/wallpaper_detail/biz/bloc/wallpaper_detail_bloc.dart'
    as _i618;
import '../../features/wallpaper_detail/data/downloaded_wall_index.dart'
    as _i567;
import '../../features/wallpaper_detail/data/repositories/palette_repository_impl.dart'
    as _i446;
import '../../features/wallpaper_detail/domain/repositories/palette_repository.dart'
    as _i652;
import '../../features/wallpaper_detail/domain/usecases/wallpaper_stats_usecases.dart'
    as _i364;
import '../../features/wallpaper_detail/domain/usecases/wallpaper_views_usecase.dart'
    as _i231;
import '../../features/wallpaper_history/biz/bloc/wallpaper_history_bloc.j.dart'
    as _i62;
import '../../features/wallpaper_history/data/history_wall_stores.dart'
    as _i366;
import '../../features/wallpaper_history/data/wallpaper_history_store.dart'
    as _i121;
import '../../features/wallpaper_position/biz/bloc/wallpaper_position_bloc.j.dart'
    as _i638;
import '../../features/wallpaper_position/data/repositories/wallpaper_position_repository_impl.dart'
    as _i536;
import '../../features/wallpaper_position/domain/repositories/wallpaper_position_repository.dart'
    as _i307;
import '../../features/weekly_challenges/biz/challenge_admission_tracker.dart'
    as _i184;
import '../../features/weekly_challenges/biz/confirm_challenge_submission.dart'
    as _i360;
import '../../features/weekly_challenges/biz/weekly_challenges_cubit.dart'
    as _i666;
import '../../features/weekly_challenges/data/weekly_challenges_repository_impl.dart'
    as _i58;
import '../../features/weekly_challenges/domain/repositories/weekly_challenges_repository.dart'
    as _i836;
import '../../features/wrapped/biz/bloc/wrapped_bloc.j.dart' as _i813;
import '../../features/wrapped/data/wrapped_repository_impl.dart' as _i1035;
import '../../features/wrapped/domain/wrapped.dart' as _i655;
import '../content_reports/content_report_repository.dart' as _i177;
import '../firestore/firestore_client.dart' as _i349;
import '../firestore/firestore_telemetry.dart' as _i393;
import '../network/connectivity_service.dart' as _i491;
import '../persistence/data_sources/app_icons_local_data_source.dart' as _i1003;
import '../persistence/data_sources/cache_maintenance_service.dart' as _i601;
import '../persistence/data_sources/favorites_local_data_source.dart' as _i640;
import '../persistence/data_sources/feed_cache_local_data_source.dart' as _i954;
import '../persistence/data_sources/notifications_local_data_source.dart'
    as _i290;
import '../persistence/data_sources/session_local_data_source.dart' as _i704;
import '../persistence/data_sources/settings_local_data_source.dart' as _i1073;
import '../persistence/local_store.dart' as _i496;
import '../personalization/taste_signals.dart' as _i731;
import '../platform/system_color_schemes.dart' as _i565;
import '../updates/code_push_updater.dart' as _i676;
import '../updates/ota_update_controller.dart' as _i481;
import '../view_stats/view_stats_repository.dart' as _i602;
import 'injection_module.dart' as _i212;

// initializes the registration of main-scope dependencies inside of GetIt
_i174.GetIt initGetIt(
  _i174.GetIt getIt, {
  String? environment,
  _i526.EnvironmentFilter? environmentFilter,
}) {
  final gh = _i526.GetItHelper(getIt, environment, environmentFilter);
  final appModule = _$AppModule();
  gh.factory<_i200.LockScreenComposerBloc>(
    () => _i200.LockScreenComposerBloc(),
  );
  gh.lazySingleton<_i974.FirebaseFirestore>(() => appModule.firebaseFirestore);
  gh.lazySingleton<_i393.FirestoreTelemetrySink>(
    () => appModule.firestoreTelemetrySink,
  );
  gh.lazySingleton<_i627.FirebaseRemoteConfig>(() => appModule.remoteConfig);
  gh.lazySingleton<_i973.InternetConnectionChecker>(
    () => appModule.internetConnectionChecker,
  );
  gh.lazySingleton<_i496.LocalStore>(() => appModule.localStore);
  gh.lazySingleton<_i1003.AppIconsLocalDataSource>(
    () => _i1003.AppIconsLocalDataSource(),
  );
  gh.lazySingleton<_i954.FeedCacheLocalDataSource>(
    () => _i954.FeedCacheLocalDataSource(),
  );
  gh.lazySingleton<_i290.NotificationsLocalDataSource>(
    () => _i290.NotificationsLocalDataSource(),
  );
  gh.lazySingleton<_i565.SystemColorSchemesSource>(
    () => _i565.SystemColorSchemesSource(),
  );
  gh.lazySingleton<_i150.NotificationTombstones>(
    () => _i150.NotificationTombstones(),
  );
  gh.lazySingleton<_i673.AiGenerationRepositoryImpl>(
    () => _i673.AiGenerationRepositoryImpl(),
  );
  gh.lazySingleton<_i672.GuestFavouritesStore>(
    () => _i672.GuestFavouritesStore(),
  );
  gh.lazySingleton<_i1003.LiveTexturePreparer>(
    () => const _i1003.LiveTexturePreparer(),
  );
  gh.lazySingleton<_i93.PhotoSearchService>(() => _i93.PhotoSearchService());
  gh.lazySingleton<_i307.WallpaperPositionRepository>(
    () => _i536.WallpaperPositionRepositoryImpl(),
  );
  gh.lazySingleton<_i330.CreatorStatsRepository>(
    () => _i899.CreatorStatsRepositoryImpl(),
  );
  gh.lazySingleton<_i721.StartupRepository>(
    () => _i152.StartupRepositoryImpl(),
  );
  gh.lazySingleton<_i491.ConnectivityService>(
    () => _i491.InternetConnectivityService(
      gh<_i973.InternetConnectionChecker>(),
    ),
  );
  gh.lazySingleton<_i640.FavoritesLocalDataSource>(
    () => _i640.FavoritesLocalDataSource(gh<_i496.LocalStore>()),
  );
  gh.lazySingleton<_i704.SessionLocalDataSource>(
    () => _i704.SessionLocalDataSource(gh<_i496.LocalStore>()),
  );
  gh.lazySingleton<_i1073.SettingsLocalDataSource>(
    () => _i1073.SettingsLocalDataSource(gh<_i496.LocalStore>()),
  );
  gh.lazySingleton<_i184.ChallengeAdmissionTracker>(
    () => _i184.ChallengeAdmissionTracker(gh<_i496.LocalStore>()),
  );
  gh.lazySingleton<_i663.WallRequestsRepository>(
    () => _i221.WallRequestsRepositoryImpl(),
  );
  gh.lazySingleton<_i360.BadgeRepository>(() => _i700.BadgeRepositoryImpl());
  gh.lazySingleton<_i1055.AdsRepository>(() => _i418.AdsRepositoryImpl());
  gh.lazySingleton<_i601.CacheMaintenanceService>(
    () => _i601.CacheMaintenanceService(gh<_i1003.AppIconsLocalDataSource>()),
  );
  gh.lazySingleton<_i652.PaletteRepository>(
    () => _i446.PaletteRepositoryImpl(),
  );
  gh.lazySingleton<_i916.CreatorFundRepository>(
    () => _i707.CreatorFundRepositoryImpl(),
  );
  gh.lazySingleton<_i366.NotificationsRepository>(
    () => _i1017.NotificationsRepositoryImpl(
      gh<_i290.NotificationsLocalDataSource>(),
      gh<_i150.NotificationTombstones>(),
    ),
  );
  gh.lazySingleton<_i177.ContentReportRepository>(
    () => _i1058.FirebaseContentReportRepository(),
  );
  gh.lazySingleton<_i604.WallhavenWallpaperRepository>(
    () => _i387.WallhavenWallpaperRepositoryImpl(
      gh<_i954.FeedCacheLocalDataSource>(),
    ),
  );
  gh.lazySingleton<_i213.SmartFoldersRepository>(
    () => _i406.SmartFoldersRepositoryImpl(),
  );
  gh.lazySingleton<_i474.FetchNotificationsUseCase>(
    () => _i474.FetchNotificationsUseCase(gh<_i366.NotificationsRepository>()),
  );
  gh.lazySingleton<_i474.MarkNotificationAsReadUseCase>(
    () => _i474.MarkNotificationAsReadUseCase(
      gh<_i366.NotificationsRepository>(),
    ),
  );
  gh.lazySingleton<_i474.DeleteNotificationUseCase>(
    () => _i474.DeleteNotificationUseCase(gh<_i366.NotificationsRepository>()),
  );
  gh.lazySingleton<_i474.ClearNotificationsUseCase>(
    () => _i474.ClearNotificationsUseCase(gh<_i366.NotificationsRepository>()),
  );
  gh.lazySingleton<_i474.DeleteNotificationsByIdsUseCase>(
    () => _i474.DeleteNotificationsByIdsUseCase(
      gh<_i366.NotificationsRepository>(),
    ),
  );
  gh.lazySingleton<_i474.MarkAllNotificationsAsReadUseCase>(
    () => _i474.MarkAllNotificationsAsReadUseCase(
      gh<_i366.NotificationsRepository>(),
    ),
  );
  gh.lazySingleton<_i474.RestoreNotificationsUseCase>(
    () =>
        _i474.RestoreNotificationsUseCase(gh<_i366.NotificationsRepository>()),
  );
  gh.lazySingleton<_i349.FirestoreClient>(
    () => appModule.firestoreClient(gh<_i393.FirestoreTelemetrySink>()),
  );
  gh.lazySingleton<_i651.QuestsRepository>(() => _i419.QuestsRepositoryImpl());
  gh.lazySingleton<_i253.DrawRepository>(
    () => _i342.DrawRepositoryImpl(gh<_i349.FirestoreClient>()),
  );
  gh.lazySingleton<_i602.ViewStatsRepository>(
    () => _i818.FirebaseViewStatsRepository(gh<_i349.FirestoreClient>()),
  );
  gh.lazySingleton<_i485.LiveWallpaperRepository>(
    () => _i1067.LiveWallpaperRepositoryImpl(
      texturePreparer: gh<_i1003.LiveTexturePreparer>(),
    ),
  );
  gh.lazySingleton<_i415.BootstrapAppUseCase>(
    () => _i415.BootstrapAppUseCase(gh<_i721.StartupRepository>()),
  );
  gh.factory<_i685.GetCreatorStats>(
    () => _i685.GetCreatorStats(gh<_i330.CreatorStatsRepository>()),
  );
  gh.lazySingleton<_i407.FollowedTopicsStore>(
    () => _i407.FollowedTopicsStore(
      gh<_i1073.SettingsLocalDataSource>(),
      gh<_i349.FirestoreClient>(),
    ),
  );
  gh.lazySingleton<_i633.LayoutPrefsStore>(
    () => _i633.LayoutPrefsStore(
      gh<_i1073.SettingsLocalDataSource>(),
      gh<_i349.FirestoreClient>(),
    ),
  );
  gh.lazySingleton<_i366.SyncedHistoryStore>(
    () => _i366.SyncedHistoryStore(
      gh<_i1073.SettingsLocalDataSource>(),
      gh<_i349.FirestoreClient>(),
    ),
  );
  gh.factory<_i424.CreatorFundBloc>(
    () => _i424.CreatorFundBloc(gh<_i916.CreatorFundRepository>()),
  );
  gh.factory<_i638.WallpaperPositionBloc>(
    () => _i638.WallpaperPositionBloc(gh<_i307.WallpaperPositionRepository>()),
  );
  gh.lazySingleton<_i574.LivePhotoRepository>(
    () => _i157.LivePhotoRepositoryImpl(
      texturePreparer: gh<_i1003.LiveTexturePreparer>(),
    ),
  );
  gh.factory<_i219.BadgesBloc>(
    () => _i219.BadgesBloc(gh<_i360.BadgeRepository>()),
  );
  gh.lazySingleton<_i321.CreateRewardedAdUseCase>(
    () => _i321.CreateRewardedAdUseCase(gh<_i1055.AdsRepository>()),
  );
  gh.lazySingleton<_i321.ShowRewardedAdUseCase>(
    () => _i321.ShowRewardedAdUseCase(gh<_i1055.AdsRepository>()),
  );
  gh.factory<_i269.DrawBloc>(() => _i269.DrawBloc(gh<_i253.DrawRepository>()));
  gh.lazySingleton<_i649.GuestFavouritesMerger>(
    () => _i649.GuestFavouritesMerger(
      gh<_i349.FirestoreClient>(),
      gh<_i672.GuestFavouritesStore>(),
      gh<_i640.FavoritesLocalDataSource>(),
    ),
  );
  gh.factory<_i658.WallRequestSheetCubit>(
    () => _i658.WallRequestSheetCubit(gh<_i663.WallRequestsRepository>()),
  );
  gh.factory<_i1007.WallRequestsCubit>(
    () => _i1007.WallRequestsCubit(gh<_i663.WallRequestsRepository>()),
  );
  gh.lazySingleton<_i312.PexelsWallpaperRepository>(
    () => _i914.PexelsWallpaperRepositoryImpl(
      gh<_i954.FeedCacheLocalDataSource>(),
    ),
  );
  gh.lazySingleton<_i400.DayNightRepository>(
    () => _i665.DayNightRepositoryImpl(gh<_i1073.SettingsLocalDataSource>()),
  );
  gh.factory<_i693.ShopBloc>(
    () => _i693.ShopBloc(gh<_i1073.SettingsLocalDataSource>()),
  );
  gh.lazySingleton<_i366.RecentlyViewedStore>(
    () => _i366.RecentlyViewedStore(gh<_i1073.SettingsLocalDataSource>()),
  );
  gh.lazySingleton<_i121.WallpaperHistoryStore>(
    () => _i121.WallpaperHistoryStore(gh<_i1073.SettingsLocalDataSource>()),
  );
  gh.lazySingleton<_i731.TasteSignalStore>(
    () => _i731.TasteSignalStore(gh<_i1073.SettingsLocalDataSource>()),
  );
  gh.lazySingleton<_i357.First48hRitualStore>(
    () => _i357.First48hRitualStore(gh<_i1073.SettingsLocalDataSource>()),
  );
  gh.lazySingleton<_i535.FeedImpressionStore>(
    () => _i535.FeedImpressionStore(gh<_i1073.SettingsLocalDataSource>()),
  );
  gh.lazySingleton<_i567.DownloadedWallIndex>(
    () => _i567.DownloadedWallIndex(gh<_i1073.SettingsLocalDataSource>()),
  );
  gh.lazySingleton<_i738.SessionRepository>(
    () => _i1021.SessionRepositoryImpl(gh<_i704.SessionLocalDataSource>()),
  );
  gh.lazySingleton<_i249.SharedFoldersRepository>(
    () => _i347.SharedFoldersRepositoryImpl(gh<_i349.FirestoreClient>()),
  );
  gh.lazySingleton<_i847.FoldersRepository>(
    () => _i342.FoldersRepositoryImpl(gh<_i349.FirestoreClient>()),
  );
  gh.factory<_i567.AdsBloc>(
    () => _i567.AdsBloc(
      gh<_i321.CreateRewardedAdUseCase>(),
      gh<_i321.ShowRewardedAdUseCase>(),
    ),
  );
  gh.lazySingleton<_i655.WrappedRepository>(
    () => _i1035.WrappedRepositoryImpl(gh<_i349.FirestoreClient>()),
  );
  gh.lazySingleton<_i676.CodePushUpdater>(
    () => appModule.codePushUpdater(gh<_i1073.SettingsLocalDataSource>()),
  );
  gh.lazySingleton<_i96.DropsRepository>(
    () => _i591.DropsRepositoryImpl(gh<_i349.FirestoreClient>()),
  );
  gh.lazySingleton<_i655.LeaderboardRepository>(
    () => _i1008.LeaderboardRepositoryImpl(gh<_i349.FirestoreClient>()),
  );
  gh.factory<_i688.LeaderboardBloc>(
    () => _i688.LeaderboardBloc(gh<_i655.LeaderboardRepository>()),
  );
  gh.factory<_i1061.CreatorStatsBloc>(
    () => _i1061.CreatorStatsBloc(gh<_i685.GetCreatorStats>()),
  );
  gh.factory<_i313.StartupBloc>(
    () => _i313.StartupBloc(gh<_i415.BootstrapAppUseCase>()),
  );
  gh.lazySingleton<_i986.GetSessionUseCase>(
    () => _i986.GetSessionUseCase(gh<_i738.SessionRepository>()),
  );
  gh.lazySingleton<_i584.InAppNotificationsBloc>(
    () => _i584.InAppNotificationsBloc(
      gh<_i474.FetchNotificationsUseCase>(),
      gh<_i474.MarkNotificationAsReadUseCase>(),
      gh<_i474.DeleteNotificationUseCase>(),
      gh<_i474.DeleteNotificationsByIdsUseCase>(),
      gh<_i474.ClearNotificationsUseCase>(),
      gh<_i474.MarkAllNotificationsAsReadUseCase>(),
      gh<_i474.RestoreNotificationsUseCase>(),
    ),
  );
  gh.lazySingleton<_i25.AdminModerationRepository>(
    () => _i25.AdminModerationRepository(gh<_i349.FirestoreClient>()),
  );
  gh.lazySingleton<_i520.DesktopSubmissionRepository>(
    () => _i520.DesktopSubmissionRepository(gh<_i349.FirestoreClient>()),
  );
  gh.lazySingleton<_i452.PlaceRepository>(
    () => _i452.PlaceRepository(gh<_i349.FirestoreClient>()),
  );
  gh.lazySingleton<_i375.WallCommentsRepository>(
    () => _i375.WallCommentsRepository(gh<_i349.FirestoreClient>()),
  );
  gh.factory<_i896.QuestsBloc>(
    () => _i896.QuestsBloc(gh<_i651.QuestsRepository>()),
  );
  gh.lazySingleton<_i279.PublicFoldersRepository>(
    () => _i994.PublicFoldersRepositoryImpl(gh<_i349.FirestoreClient>()),
  );
  gh.lazySingleton<_i364.RecordWallpaperActionUseCase>(
    () => _i364.RecordWallpaperActionUseCase(gh<_i602.ViewStatsRepository>()),
  );
  gh.lazySingleton<_i364.GetWallpaperCountsUseCase>(
    () => _i364.GetWallpaperCountsUseCase(gh<_i602.ViewStatsRepository>()),
  );
  gh.lazySingleton<_i231.RecordPrismWallpaperViewsUsecase>(
    () =>
        _i231.RecordPrismWallpaperViewsUsecase(gh<_i602.ViewStatsRepository>()),
  );
  gh.lazySingleton<_i897.OnboardingV2Repository>(
    () => _i794.OnboardingV2RepositoryImpl(
      gh<_i349.FirestoreClient>(),
      gh<_i1073.SettingsLocalDataSource>(),
    ),
  );
  gh.factory<_i364.SessionBloc>(
    () => _i364.SessionBloc(
      gh<_i986.GetSessionUseCase>(),
      sessionRepository: gh<_i738.SessionRepository>(),
    ),
  );
  gh.lazySingleton<_i761.FavouriteCountsRepository>(
    () => _i931.FavouriteCountsRepositoryImpl(gh<_i349.FirestoreClient>()),
  );
  gh.lazySingleton<_i481.OtaUpdateController>(
    () => appModule.otaUpdateController(
      gh<_i676.CodePushUpdater>(),
      gh<_i1073.SettingsLocalDataSource>(),
    ),
  );
  gh.lazySingleton<_i813.WrappedBloc>(
    () => _i813.WrappedBloc(gh<_i655.WrappedRepository>()),
  );
  gh.lazySingleton<_i428.ThemeRepository>(
    () => _i593.ThemeRepositoryImpl(
      gh<_i1073.SettingsLocalDataSource>(),
      gh<_i349.FirestoreClient>(),
    ),
  );
  gh.lazySingleton<_i122.ReviewBatchRepository>(
    () => _i122.ReviewBatchRepository(gh<_i349.FirestoreClient>()),
  );
  gh.lazySingleton<_i112.UserBlockRepository>(
    () => _i545.FirebaseUserBlockRepository(
      gh<_i738.SessionRepository>(),
      gh<_i349.FirestoreClient>(),
    ),
  );
  gh.lazySingleton<_i204.UserSearchRepository>(
    () => _i352.UserSearchRepositoryImpl(
      gh<_i349.FirestoreClient>(),
      gh<_i112.UserBlockRepository>(),
    ),
  );
  gh.factory<_i711.ReviewBatchBloc>(
    () => _i711.ReviewBatchBloc(
      gh<_i122.ReviewBatchRepository>(),
      gh<_i25.AdminModerationRepository>(),
    ),
  );
  gh.lazySingleton<_i750.SearchUsersUseCase>(
    () => _i750.SearchUsersUseCase(gh<_i204.UserSearchRepository>()),
  );
  gh.lazySingleton<_i72.TrendingRepository>(
    () => _i149.TrendingRepositoryImpl(
      gh<_i349.FirestoreClient>(),
      gh<_i954.FeedCacheLocalDataSource>(),
      gh<_i112.UserBlockRepository>(),
      gh<_i1073.SettingsLocalDataSource>(),
    ),
  );
  gh.factory<_i129.FoldersBloc>(
    () => _i129.FoldersBloc(
      gh<_i847.FoldersRepository>(),
      gh<_i279.PublicFoldersRepository>(),
    ),
  );
  gh.lazySingleton<_i365.EditorsChoiceRepository>(
    () => _i534.EditorsChoiceRepositoryImpl(
      gh<_i349.FirestoreClient>(),
      gh<_i112.UserBlockRepository>(),
      gh<_i1073.SettingsLocalDataSource>(),
    ),
  );
  gh.factory<_i136.DayNightBloc>(
    () => _i136.DayNightBloc(gh<_i400.DayNightRepository>()),
  );
  gh.lazySingleton<_i727.PrismWallpaperRepository>(
    () => _i759.PrismWallpaperRepositoryImpl(
      gh<_i349.FirestoreClient>(),
      gh<_i954.FeedCacheLocalDataSource>(),
      gh<_i112.UserBlockRepository>(),
    ),
  );
  gh.lazySingleton<_i817.PublicProfileRepository>(
    () => _i769.PublicProfileRepositoryImpl(
      gh<_i349.FirestoreClient>(),
      gh<_i112.UserBlockRepository>(),
    ),
  );
  gh.lazySingleton<_i975.CompleteOnboardingV2UseCase>(
    () => _i975.CompleteOnboardingV2UseCase(gh<_i897.OnboardingV2Repository>()),
  );
  gh.lazySingleton<_i132.FetchStarterPackUseCase>(
    () => _i132.FetchStarterPackUseCase(gh<_i897.OnboardingV2Repository>()),
  );
  gh.lazySingleton<_i74.FollowStarterPackUseCase>(
    () => _i74.FollowStarterPackUseCase(gh<_i897.OnboardingV2Repository>()),
  );
  gh.lazySingleton<_i95.SaveInterestsUseCase>(
    () => _i95.SaveInterestsUseCase(gh<_i897.OnboardingV2Repository>()),
  );
  gh.lazySingleton<_i289.PrismWallSearch>(
    () => _i289.PrismWallSearch(
      gh<_i349.FirestoreClient>(),
      gh<_i112.UserBlockRepository>(),
    ),
  );
  gh.lazySingleton<_i244.WallRemixRepository>(
    () => _i244.WallRemixRepository(
      gh<_i349.FirestoreClient>(),
      gh<_i112.UserBlockRepository>(),
    ),
  );
  gh.lazySingleton<_i507.FolderSaveGateway>(
    () => _i94.FolderSaveGatewayImpl(
      gh<_i349.FirestoreClient>(),
      gh<_i567.DownloadedWallIndex>(),
    ),
  );
  gh.lazySingleton<_i937.LoadThemeUseCase>(
    () => _i937.LoadThemeUseCase(gh<_i428.ThemeRepository>()),
  );
  gh.lazySingleton<_i937.UpdateThemeUseCase>(
    () => _i937.UpdateThemeUseCase(gh<_i428.ThemeRepository>()),
  );
  gh.lazySingleton<_i886.FetchTrendingUseCase>(
    () => _i886.FetchTrendingUseCase(gh<_i72.TrendingRepository>()),
  );
  gh.factory<_i62.WallpaperHistoryBloc>(
    () => _i62.WallpaperHistoryBloc(
      gh<_i121.WallpaperHistoryStore>(),
      gh<_i366.SyncedHistoryStore>(),
      gh<_i366.RecentlyViewedStore>(),
    ),
  );
  gh.factory<_i849.DropsBloc>(
    () => _i849.DropsBloc(gh<_i96.DropsRepository>()),
  );
  gh.factory<_i39.SearchDiscoveryBloc>(
    () => _i39.SearchDiscoveryBloc(
      gh<_i604.WallhavenWallpaperRepository>(),
      gh<_i289.PrismWallSearch>(),
    ),
  );
  gh.lazySingleton<_i563.CategoryFeedRepository>(
    () => _i307.CategoryFeedRepositoryImpl(
      gh<_i1073.SettingsLocalDataSource>(),
      gh<_i954.FeedCacheLocalDataSource>(),
      gh<_i727.PrismWallpaperRepository>(),
      gh<_i604.WallhavenWallpaperRepository>(),
      gh<_i312.PexelsWallpaperRepository>(),
    ),
  );
  gh.factory<_i618.WallpaperDetailBloc>(
    () => _i618.WallpaperDetailBloc(
      gh<_i727.PrismWallpaperRepository>(),
      gh<_i604.WallhavenWallpaperRepository>(),
      gh<_i312.PexelsWallpaperRepository>(),
      gh<_i231.RecordPrismWallpaperViewsUsecase>(),
      gh<_i652.PaletteRepository>(),
      gh<_i364.GetWallpaperCountsUseCase>(),
    ),
  );
  gh.lazySingleton<_i836.WeeklyChallengesRepository>(
    () => _i58.WeeklyChallengesRepositoryImpl(
      gh<_i244.WallRemixRepository>(),
      gh<_i184.ChallengeAdmissionTracker>(),
    ),
  );
  gh.lazySingleton<_i301.LoadCategoriesUseCase>(
    () => _i301.LoadCategoriesUseCase(gh<_i563.CategoryFeedRepository>()),
  );
  gh.lazySingleton<_i301.FetchCategoryFeedUseCase>(
    () => _i301.FetchCategoryFeedUseCase(gh<_i563.CategoryFeedRepository>()),
  );
  gh.lazySingleton<_i577.WallpaperSearchService>(
    () => _i577.WallpaperSearchService(
      gh<_i604.WallhavenWallpaperRepository>(),
      gh<_i312.PexelsWallpaperRepository>(),
      gh<_i1073.SettingsLocalDataSource>(),
      gh<_i289.PrismWallSearch>(),
    ),
  );
  gh.lazySingleton<_i465.FavouriteCountsCubit>(
    () => _i465.FavouriteCountsCubit(gh<_i761.FavouriteCountsRepository>()),
  );
  gh.factory<_i1026.RemixCreditCubit>(
    () => _i1026.RemixCreditCubit(gh<_i244.WallRemixRepository>()),
  );
  gh.factory<_i405.RemixesCubit>(
    () => _i405.RemixesCubit(gh<_i244.WallRemixRepository>()),
  );
  gh.factory<_i733.UserSearchBloc>(
    () => _i733.UserSearchBloc(gh<_i750.SearchUsersUseCase>()),
  );
  gh.factory<_i19.EditorsChoiceCubit>(
    () => _i19.EditorsChoiceCubit(gh<_i365.EditorsChoiceRepository>()),
  );
  gh.lazySingleton<_i643.FavouriteWallsRepository>(
    () => _i176.FavouriteWallsRepositoryImpl(
      gh<_i349.FirestoreClient>(),
      gh<_i640.FavoritesLocalDataSource>(),
      gh<_i672.GuestFavouritesStore>(),
      gh<_i727.PrismWallpaperRepository>(),
    ),
  );
  gh.factory<_i462.LatestFeedBloc>(
    () => _i462.LatestFeedBloc(gh<_i727.PrismWallpaperRepository>()),
  );
  gh.factory<_i456.StreakShopBloc>(
    () => _i456.StreakShopBloc(gh<_i727.PrismWallpaperRepository>()),
  );
  gh.factory<_i203.TrendingBloc>(
    () => _i203.TrendingBloc(
      gh<_i886.FetchTrendingUseCase>(),
      gh<_i112.UserBlockRepository>(),
    ),
  );
  gh.lazySingleton<_i612.CreatorDirectoryRepository>(
    () => _i1049.CreatorDirectoryRepositoryImpl(
      gh<_i349.FirestoreClient>(),
      gh<_i112.UserBlockRepository>(),
    ),
  );
  gh.lazySingleton<_i446.FetchPublicProfileWallsUseCase>(
    () => _i446.FetchPublicProfileWallsUseCase(
      gh<_i817.PublicProfileRepository>(),
    ),
  );
  gh.lazySingleton<_i446.FollowUserUseCase>(
    () => _i446.FollowUserUseCase(gh<_i817.PublicProfileRepository>()),
  );
  gh.lazySingleton<_i446.UnfollowUserUseCase>(
    () => _i446.UnfollowUserUseCase(gh<_i817.PublicProfileRepository>()),
  );
  gh.lazySingleton<_i446.FetchRelationPageUseCase>(
    () => _i446.FetchRelationPageUseCase(gh<_i817.PublicProfileRepository>()),
  );
  gh.lazySingleton<_i446.FetchRelationIdsUseCase>(
    () => _i446.FetchRelationIdsUseCase(gh<_i817.PublicProfileRepository>()),
  );
  gh.lazySingleton<_i446.SearchUsersByUsernameUseCase>(
    () =>
        _i446.SearchUsersByUsernameUseCase(gh<_i817.PublicProfileRepository>()),
  );
  gh.factory<_i275.FolderDiscoverCubit>(
    () => _i275.FolderDiscoverCubit(
      gh<_i279.PublicFoldersRepository>(),
      gh<_i643.FavouriteWallsRepository>(),
      gh<_i112.UserBlockRepository>(),
      gh<_i349.FirestoreClient>(),
    ),
  );
  gh.factory<_i583.ThemeBloc>(
    () => _i583.ThemeBloc(
      gh<_i937.LoadThemeUseCase>(),
      gh<_i937.UpdateThemeUseCase>(),
      gh<_i428.ThemeRepository>(),
      gh<_i565.SystemColorSchemesSource>(),
    ),
  );
  gh.lazySingleton<_i360.ConfirmChallengeSubmission>(
    () => _i360.ConfirmChallengeSubmission(
      gh<_i836.WeeklyChallengesRepository>(),
    ),
  );
  gh.factory<_i666.WeeklyChallengesCubit>(
    () => _i666.WeeklyChallengesCubit(gh<_i836.WeeklyChallengesRepository>()),
  );
  gh.lazySingleton<_i489.WallOfTheDayRepository>(
    () => _i1070.WallOfTheDayRepositoryImpl(
      gh<_i349.FirestoreClient>(),
      gh<_i727.PrismWallpaperRepository>(),
      gh<_i112.UserBlockRepository>(),
      feedCacheLocal: gh<_i954.FeedCacheLocalDataSource>(),
    ),
  );
  gh.lazySingleton<_i99.FavouritesSyncService>(
    () => _i99.FavouritesSyncService(
      gh<_i349.FirestoreClient>(),
      gh<_i640.FavoritesLocalDataSource>(),
      gh<_i649.GuestFavouritesMerger>(),
      gh<_i727.PrismWallpaperRepository>(),
    ),
  );
  gh.lazySingleton<_i147.SimilarCreatorsOfferSession>(
    () => _i147.SimilarCreatorsOfferSession(
      gh<_i612.CreatorDirectoryRepository>(),
    ),
  );
  gh.factory<_i686.CreatorDirectoryOptOutCubit>(
    () => _i686.CreatorDirectoryOptOutCubit(
      gh<_i612.CreatorDirectoryRepository>(),
    ),
  );
  gh.factory<_i720.FollowedByCubit>(
    () => _i720.FollowedByCubit(gh<_i612.CreatorDirectoryRepository>()),
  );
  gh.lazySingleton<_i1021.FolderSaveBloc>(
    () => _i1021.FolderSaveBloc(gh<_i507.FolderSaveGateway>()),
  );
  gh.lazySingleton<_i887.TasteQuizRepository>(
    () => _i939.TasteQuizRepositoryImpl(
      gh<_i563.CategoryFeedRepository>(),
      gh<_i1073.SettingsLocalDataSource>(),
    ),
  );
  gh.lazySingleton<_i406.FetchFavouriteWallsUseCase>(
    () =>
        _i406.FetchFavouriteWallsUseCase(gh<_i643.FavouriteWallsRepository>()),
  );
  gh.lazySingleton<_i406.ToggleFavouriteWallUseCase>(
    () =>
        _i406.ToggleFavouriteWallUseCase(gh<_i643.FavouriteWallsRepository>()),
  );
  gh.lazySingleton<_i406.ClearFavouriteWallsUseCase>(
    () =>
        _i406.ClearFavouriteWallsUseCase(gh<_i643.FavouriteWallsRepository>()),
  );
  gh.lazySingleton<_i406.SetFavouritePinUseCase>(
    () => _i406.SetFavouritePinUseCase(gh<_i643.FavouriteWallsRepository>()),
  );
  gh.lazySingleton<_i406.RestoreFavouriteWallsUseCase>(
    () => _i406.RestoreFavouriteWallsUseCase(
      gh<_i643.FavouriteWallsRepository>(),
    ),
  );
  gh.lazySingleton<_i563.AutoRotateRepository>(
    () => _i948.AutoRotateRepositoryImpl(
      gh<_i1073.SettingsLocalDataSource>(),
      gh<_i727.PrismWallpaperRepository>(),
      gh<_i489.WallOfTheDayRepository>(),
      gh<_i121.WallpaperHistoryStore>(),
      gh<_i847.FoldersRepository>(),
    ),
  );
  gh.factory<_i195.CategoryFeedBloc>(
    () => _i195.CategoryFeedBloc(
      gh<_i301.LoadCategoriesUseCase>(),
      gh<_i301.FetchCategoryFeedUseCase>(),
      gh<_i112.UserBlockRepository>(),
    ),
  );
  gh.factory<_i717.PublicProfileBloc>(
    () => _i717.PublicProfileBloc(
      gh<_i446.FetchPublicProfileWallsUseCase>(),
      gh<_i446.FollowUserUseCase>(),
      gh<_i446.UnfollowUserUseCase>(),
      gh<_i446.FetchRelationPageUseCase>(),
      gh<_i446.FetchRelationIdsUseCase>(),
      gh<_i446.SearchUsersByUsernameUseCase>(),
    ),
  );
  gh.factory<_i361.CreatorDirectoryCubit>(
    () => _i361.CreatorDirectoryCubit(
      gh<_i612.CreatorDirectoryRepository>(),
      gh<_i112.UserBlockRepository>(),
    ),
  );
  gh.lazySingleton<_i567.PersonalizedFeedRepository>(
    () => _i903.PersonalizedFeedRepositoryImpl(
      gh<_i349.FirestoreClient>(),
      gh<_i954.FeedCacheLocalDataSource>(),
      gh<_i1073.SettingsLocalDataSource>(),
      gh<_i604.WallhavenWallpaperRepository>(),
      gh<_i312.PexelsWallpaperRepository>(),
      gh<_i112.UserBlockRepository>(),
      gh<_i643.FavouriteWallsRepository>(),
      gh<_i731.TasteSignalStore>(),
      gh<_i535.FeedImpressionStore>(),
    ),
  );
  gh.lazySingleton<_i398.FetchWallOfTheDayUseCase>(
    () => _i398.FetchWallOfTheDayUseCase(gh<_i489.WallOfTheDayRepository>()),
  );
  gh.lazySingleton<_i353.FetchWotdArchiveUseCase>(
    () => _i353.FetchWotdArchiveUseCase(gh<_i489.WallOfTheDayRepository>()),
  );
  gh.lazySingleton<_i502.FirstWallpaperService>(
    () => _i502.FirstWallpaperService(
      gh<_i563.CategoryFeedRepository>(),
      gh<_i489.WallOfTheDayRepository>(),
    ),
  );
  gh.factory<_i782.FavouriteWallsBloc>(
    () => _i782.FavouriteWallsBloc(
      gh<_i406.FetchFavouriteWallsUseCase>(),
      gh<_i406.ToggleFavouriteWallUseCase>(),
      gh<_i406.ClearFavouriteWallsUseCase>(),
      gh<_i406.SetFavouritePinUseCase>(),
      restoreFavouriteWallsUseCase: gh<_i406.RestoreFavouriteWallsUseCase>(),
    ),
  );
  gh.lazySingleton<_i386.MoodRepository>(
    () => _i544.MoodRepositoryImpl(
      gh<_i349.FirestoreClient>(),
      gh<_i112.UserBlockRepository>(),
      gh<_i1073.SettingsLocalDataSource>(),
      gh<_i567.PersonalizedFeedRepository>(),
    ),
  );
  gh.lazySingleton<_i112.RitualDropCandidateProvider>(
    () => _i112.RitualDropCandidateProvider(
      gh<_i502.FirstWallpaperService>(),
      gh<_i489.WallOfTheDayRepository>(),
    ),
  );
  gh.factory<_i408.AutoRotateBloc>(
    () => _i408.AutoRotateBloc(gh<_i563.AutoRotateRepository>()),
  );
  gh.lazySingleton<_i212.FetchPersonalizedFeedUseCase>(
    () => _i212.FetchPersonalizedFeedUseCase(
      gh<_i567.PersonalizedFeedRepository>(),
    ),
  );
  gh.factory<_i567.FollowingFeedBloc>(
    () => _i567.FollowingFeedBloc(gh<_i567.PersonalizedFeedRepository>()),
  );
  gh.factory<_i226.PopularFeedBloc>(
    () => _i226.PopularFeedBloc(gh<_i567.PersonalizedFeedRepository>()),
  );
  gh.factory<_i183.WotdBloc>(
    () => _i183.WotdBloc(gh<_i398.FetchWallOfTheDayUseCase>()),
  );
  gh.factory<_i71.WotdArchiveBloc>(
    () => _i71.WotdArchiveBloc(gh<_i353.FetchWotdArchiveUseCase>()),
  );
  gh.lazySingleton<_i907.MoodsCubit>(
    () => _i907.MoodsCubit(gh<_i386.MoodRepository>()),
  );
  gh.factory<_i722.GalleryWallsCubit>(
    () => _i722.GalleryWallsCubit(gh<_i386.MoodRepository>()),
  );
  gh.factory<_i727.MoodWallsCubit>(
    () => _i727.MoodWallsCubit(gh<_i386.MoodRepository>()),
  );
  gh.factory<_i224.OnboardingV2Bloc>(
    () => _i224.OnboardingV2Bloc(
      gh<_i132.FetchStarterPackUseCase>(),
      gh<_i95.SaveInterestsUseCase>(),
      gh<_i74.FollowStarterPackUseCase>(),
      gh<_i975.CompleteOnboardingV2UseCase>(),
      gh<_i502.FirstWallpaperService>(),
      gh<_i563.CategoryFeedRepository>(),
      gh<_i897.OnboardingV2Repository>(),
      gh<_i1073.SettingsLocalDataSource>(),
      gh<_i887.TasteQuizRepository>(),
    ),
  );
  gh.factory<_i651.PublicFolderCubit>(
    () => _i651.PublicFolderCubit(
      gh<_i279.PublicFoldersRepository>(),
      gh<_i386.MoodRepository>(),
    ),
  );
  gh.lazySingleton<_i452.First48hRitualCubit>(
    () => _i452.First48hRitualCubit(
      gh<_i357.First48hRitualStore>(),
      gh<_i112.RitualDropCandidateProvider>(),
    ),
  );
  gh.factory<_i872.PersonalizedFeedBloc>(
    () => _i872.PersonalizedFeedBloc(
      gh<_i212.FetchPersonalizedFeedUseCase>(),
      gh<_i567.PersonalizedFeedRepository>(),
      gh<_i112.UserBlockRepository>(),
      gh<_i96.DropsRepository>(),
      gh<_i633.LayoutPrefsStore>(),
    ),
  );
  return getIt;
}

class _$AppModule extends _i212.AppModule {}
