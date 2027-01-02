// GENERATED CODE - DO NOT MODIFY BY HAND.
//
// Run: dart run tool/generate_analytics_schema.dart

import 'package:Prism/core/analytics/events/analytics_enums.dart';
import 'package:Prism/core/analytics/events/analytics_event.dart';
import 'package:Prism/core/coins/coin_action.dart';
import 'package:Prism/core/platform/wallpaper_service.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_charge_mode.dart';
import 'package:Prism/features/hints/domain/feature_hint.dart';
import 'package:Prism/features/layout_prefs/domain/entities/layout_prefs.dart';
import 'package:Prism/features/personalized_feed/domain/entities/home_feed_chip.dart';
import 'package:Prism/features/promo_codes/domain/entities/promo_code.dart';
import 'package:Prism/features/public_profile/domain/entities/user_relation_kind.dart';
import 'package:Prism/features/readability/domain/readability.dart';
import 'package:Prism/features/taste_quiz/domain/entities/taste_quiz.dart';
import 'package:Prism/features/wall_remix/domain/wall_remix.dart';
import 'package:Prism/features/wallpaper_detail/domain/entities/crop_spec.dart';
import 'package:Prism/features/watch_set/domain/entities/watch_format.dart';
import 'package:Prism/features/weekly_challenges/domain/entities/weekly_challenge.dart';

Map<String, List<String>> analyticsEnumWireValues() => <String, List<String>>{
  'hint_id': HintId.values.map((value) => value.wireValue).toList(),
  'hint_dismiss_method': HintDismissMethod.values.map((value) => value.wireValue).toList(),
  'readability_zone': ReadabilityZone.values.map((value) => value.wireValue).toList(),
  'readability_fix_kind': ReadabilityFixKind.values.map((value) => value.wireValue).toList(),
  'user_relation_kind': UserRelationKind.values.map((value) => value.wireValue).toList(),
  'daily_moment_step': DailyMomentStepValue.values.map((value) => value.wireValue).toList(),
  'challenge_entry_source': ChallengeEntrySource.values.map((value) => value.wireValue).toList(),
  'wallpaper_target': WallpaperTarget.values.map((value) => value.wireValue).toList(),
  'crop_preset': CropPreset.values.map((value) => value.wireValue).toList(),
  'taste_quiz_source': TasteQuizSource.values.map((value) => value.wireValue).toList(),
  'quiz_side': QuizSide.values.map((value) => value.wireValue).toList(),
  'watch_format': WatchFormat.values.map((value) => value.wireValue).toList(),
  'watch_guide_source': WatchGuideSourceValue.values.map((value) => value.wireValue).toList(),
  'comment_role': CommentRoleValue.values.map((value) => value.wireValue).toList(),
  'coin_pack_outcome': CoinPackOutcomeValue.values.map((value) => value.wireValue).toList(),
  'binary_result': BinaryResultValue.values.map((value) => value.wireValue).toList(),
  'ai_apply_from': AiApplyFromValue.values.map((value) => value.wireValue).toList(),
  'ai_style_pick_source': AiStylePickSource.values.map((value) => value.wireValue).toList(),
  'photo_job_mode': PhotoJobModeValue.values.map((value) => value.wireValue).toList(),
  'photo_job_target': PhotoJobTargetValue.values.map((value) => value.wireValue).toList(),
  'photo_restyle_outcome': PhotoRestyleOutcomeValue.values.map((value) => value.wireValue).toList(),
  'shared_item_kind': SharedItemKindValue.values.map((value) => value.wireValue).toList(),
  'share_action': ShareActionValue.values.map((value) => value.wireValue).toList(),
  'rc_or_fallback': RcOrFallbackValue.values.map((value) => value.wireValue).toList(),
  'live_wallpaper_style': LiveWallpaperStyleValue.values.map((value) => value.wireValue).toList(),
  'paywall_result': PaywallResultValue.values.map((value) => value.wireValue).toList(),
  'wrapped_source': WrappedSourceValue.values.map((value) => value.wireValue).toList(),
  'seasonal_theme_source': SeasonalThemeSourceValue.values.map((value) => value.wireValue).toList(),
  'seasonal_announcement_surface': SeasonalAnnouncementSurfaceValue.values.map((value) => value.wireValue).toList(),
  'seasonal_decor_disabled_reason': SeasonalDecorDisabledReasonValue.values.map((value) => value.wireValue).toList(),
  'subscription_entitlement_refresh_result': SubscriptionEntitlementRefreshResultValue.values
      .map((value) => value.wireValue)
      .toList(),
  'coin_earn_action': CoinEarnAction.values.map((value) => value.wireValue).toList(),
  'coin_spend_action': CoinSpendAction.values.map((value) => value.wireValue).toList(),
  'ai_charge_mode': AiChargeMode.values.map((value) => value.wireValue).toList(),
  'setting': SettingValue.values.map((value) => value.wireValue).toList(),
  'analytics_action': AnalyticsActionValue.values.map((value) => value.wireValue).toList(),
  'event_result': EventResultValue.values.map((value) => value.wireValue).toList(),
  'analytics_reason': AnalyticsReasonValue.values.map((value) => value.wireValue).toList(),
  'search_provider': SearchProviderValue.values.map((value) => value.wireValue).toList(),
  'item_type': ItemTypeValue.values.map((value) => value.wireValue).toList(),
  'target_type': TargetTypeValue.values.map((value) => value.wireValue).toList(),
  'entrypoint': EntryPointValue.values.map((value) => value.wireValue).toList(),
  'launch_state': LaunchStateValue.values.map((value) => value.wireValue).toList(),
  'share_channel': ShareChannelValue.values.map((value) => value.wireValue).toList(),
  'share_format': ShareFormatValue.values.map((value) => value.wireValue).toList(),
  'share_target': ShareTargetValue.values.map((value) => value.wireValue).toList(),
  'dismiss_mode': DismissModeValue.values.map((value) => value.wireValue).toList(),
  'notification_type': NotificationTypeValue.values.map((value) => value.wireValue).toList(),
  'auth_method': AuthMethodValue.values.map((value) => value.wireValue).toList(),
  'nav_tab': NavTabValue.values.map((value) => value.wireValue).toList(),
  'wall_grid_density': WallGridDensity.values.map((value) => value.wireValue).toList(),
  'layout_change_source': LayoutChangeSourceValue.values.map((value) => value.wireValue).toList(),
  'notifications_entry_source': NotificationsEntrySourceValue.values.map((value) => value.wireValue).toList(),
  'notification_preference': NotificationPreferenceValue.values.map((value) => value.wireValue).toList(),
  'deep_link_source': DeepLinkSourceValue.values.map((value) => value.wireValue).toList(),
  'widget_kind': WidgetKindValue.values.map((value) => value.wireValue).toList(),
  'widget_guide_source': WidgetGuideSourceValue.values.map((value) => value.wireValue).toList(),
  'share_type': ShareTypeValue.values.map((value) => value.wireValue).toList(),
  'analytics_surface': AnalyticsSurfaceValue.values.map((value) => value.wireValue).toList(),
  'scroll_list_name': ScrollListNameValue.values.map((value) => value.wireValue).toList(),
  'scroll_depth_percent': ScrollDepthPercentValue.values.map((value) => value.wireValue).toList(),
  'link_destination': LinkDestinationValue.values.map((value) => value.wireValue).toList(),
  'push_kind': PushKindValue.values.map((value) => value.wireValue).toList(),
  'immersive_toggle_source': ImmersiveToggleSourceValue.values.map((value) => value.wireValue).toList(),
  'variant_switch_source': VariantSwitchSourceValue.values.map((value) => value.wireValue).toList(),
  'apk_link_source': ApkLinkSourceValue.values.map((value) => value.wireValue).toList(),
  'variant_link_result': VariantLinkResultValue.values.map((value) => value.wireValue).toList(),
  'favourite_pin_surface': FavouritePinSurfaceValue.values.map((value) => value.wireValue).toList(),
  'wall_request_source': WallRequestSourceValue.values.map((value) => value.wireValue).toList(),
  'wall_request_filler': WallRequestFillerValue.values.map((value) => value.wireValue).toList(),
  'remix_source_type': RemixSourceType.values.map((value) => value.wireValue).toList(),
  'redeem_sheet_source': RedeemSheetSource.values.map((value) => value.wireValue).toList(),
  'promo_reward_type': PromoRewardType.values.map((value) => value.wireValue).toList(),
  'redeem_failure_reason': RedeemFailureReason.values.map((value) => value.wireValue).toList(),
  'store_code_platform': StoreCodePlatform.values.map((value) => value.wireValue).toList(),
  'ota_failure_reason': OtaFailureReasonValue.values.map((value) => value.wireValue).toList(),
  'home_feed_chip': HomeFeedChip.values.map((value) => value.wireValue).toList(),
  'jank_screen': JankScreenValue.values.map((value) => value.wireValue).toList(),
  'wall_open_entry': WallOpenEntryValue.values.map((value) => value.wireValue).toList(),
  'wall_id_kind': WallIdKindValue.values.map((value) => value.wireValue).toList(),
  'wall_open_error': WallOpenErrorValue.values.map((value) => value.wireValue).toList(),
  'session_launch_type': SessionLaunchTypeValue.values.map((value) => value.wireValue).toList(),
  'session_entry_source': SessionEntrySourceValue.values.map((value) => value.wireValue).toList(),
  'session_exit_reason': SessionExitReasonValue.values.map((value) => value.wireValue).toList(),
  'screen_exit_action': ScreenExitActionValue.values.map((value) => value.wireValue).toList(),
  'account_delete_fail_reason': AccountDeleteFailReasonValue.values.map((value) => value.wireValue).toList(),
  'sign_in_prompt_result': SignInPromptResultValue.values.map((value) => value.wireValue).toList(),
  'session_ended_action': SessionEndedActionValue.values.map((value) => value.wireValue).toList(),
  'trial_timeline_action': TrialTimelineActionValue.values.map((value) => value.wireValue).toList(),
  'manage_subscription_result': ManageSubscriptionResultValue.values.map((value) => value.wireValue).toList(),
  'coin_gate_choice_value': CoinGateChoiceValue.values.map((value) => value.wireValue).toList(),
  'store_update_prompt_action': StoreUpdatePromptActionValue.values.map((value) => value.wireValue).toList(),
  'ota_skip_reason': OtaSkipReasonValue.values.map((value) => value.wireValue).toList(),
  'onboarding_step_action': OnboardingStepActionValue.values.map((value) => value.wireValue).toList(),
  'remote_config_status': RemoteConfigStatusValue.values.map((value) => value.wireValue).toList(),
  'quick_action_result': QuickActionResultValue.values.map((value) => value.wireValue).toList(),
  'topic_follow_source': TopicFollowSourceValue.values.map((value) => value.wireValue).toList(),
  'topic_follow_outcome': TopicFollowOutcomeValue.values.map((value) => value.wireValue).toList(),
  'search_suggestion_kind': SearchSuggestionKindValue.values.map((value) => value.wireValue).toList(),
  'swipe_direction': SwipeDirectionValue.values.map((value) => value.wireValue).toList(),
  'wallpaper_position_result': WallpaperPositionResultValue.values.map((value) => value.wireValue).toList(),
  'automation_disable_reason': AutomationDisableReasonValue.values.map((value) => value.wireValue).toList(),
  'automation_entitlement': AutomationEntitlementValue.values.map((value) => value.wireValue).toList(),
  'auto_rotate_pass_action_kind': AutoRotatePassActionKindValue.values.map((value) => value.wireValue).toList(),
  'watch_set_step': WatchSetStepValue.values.map((value) => value.wireValue).toList(),
  'premium_cta_value': PremiumCtaValue.values.map((value) => value.wireValue).toList(),
  'get_coins_choice_value': GetCoinsChoiceValue.values.map((value) => value.wireValue).toList(),
  'redownload_choice_value': RedownloadChoiceValue.values.map((value) => value.wireValue).toList(),
};

class ContentReportSubmitEvent extends AnalyticsEvent {
  const ContentReportSubmitEvent({required this.contentType, required this.result, this.reason});

  final String contentType;
  final BinaryResultValue result;
  final String? reason;

  @override
  String get eventName => 'content_report_submit';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'content_type': contentType,
      'result': result.wireValue,
      if (reason != null) 'reason': reason!,
    };
  }
}

class UserBlockActionEvent extends AnalyticsEvent {
  const UserBlockActionEvent({required this.action, this.result, this.source, this.blockedCount, this.syncStatus});

  final String action;
  final String? result;
  final String? source;
  final int? blockedCount;
  final String? syncStatus;

  @override
  String get eventName => 'user_block_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      if (result != null) 'result': result!,
      if (source != null) 'source': source!,
      if (blockedCount != null) 'blocked_count': blockedCount!,
      if (syncStatus != null) 'sync_status': syncStatus!,
    };
  }
}

class DownloadOwnWallEvent extends AnalyticsEvent {
  const DownloadOwnWallEvent({required this.link});

  final String link;

  @override
  String get eventName => 'download_own_wall';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'link': link};
  }
}

class SetWallEvent extends AnalyticsEvent {
  const SetWallEvent({
    this.requestId,
    required this.wallpaperTarget,
    required this.result,
    this.errorCode,
    this.fit,
    this.entryPoint,
    this.usedDefault,
    this.targetChanged,
    this.operationId,
    this.itemId,
    this.provider,
    this.source,
  });

  final String? requestId;
  final WallpaperTarget wallpaperTarget;
  final BinaryResultValue result;
  final String? errorCode;
  final String? fit;
  final String? entryPoint;
  final bool? usedDefault;
  final bool? targetChanged;
  final String? operationId;
  final String? itemId;
  final String? provider;
  final String? source;

  @override
  String get eventName => 'set_wall';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      if (requestId != null) 'request_id': requestId!,
      'wallpaper_target': wallpaperTarget.wireValue,
      'result': result.wireValue,
      if (errorCode != null) 'error_code': errorCode!,
      if (fit != null) 'fit': fit!,
      if (entryPoint != null) 'entry_point': entryPoint!,
      if (usedDefault != null) 'used_default': usedDefault! ? 1 : 0,
      if (targetChanged != null) 'target_changed': targetChanged! ? 1 : 0,
      if (operationId != null) 'operation_id': operationId!,
      if (itemId != null) 'item_id': itemId!,
      if (provider != null) 'provider': provider!,
      if (source != null) 'source': source!,
    };
  }
}

class CoinPremiumFilterSpendAttemptEvent extends AnalyticsEvent {
  const CoinPremiumFilterSpendAttemptEvent({required this.sourceTag, required this.filter});

  final String sourceTag;
  final String filter;

  @override
  String get eventName => 'coin_premium_filter_spend_attempt';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source_tag': sourceTag, 'filter': filter};
  }
}

class CoinPremiumFilterSpendSuccessEvent extends AnalyticsEvent {
  const CoinPremiumFilterSpendSuccessEvent({required this.sourceTag, required this.coinsSpent, required this.filter});

  final String sourceTag;
  final int coinsSpent;
  final String filter;

  @override
  String get eventName => 'coin_premium_filter_spend_success';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source_tag': sourceTag, 'coins_spent': coinsSpent, 'filter': filter};
  }
}

class WallpaperCropAppliedEvent extends AnalyticsEvent {
  const WallpaperCropAppliedEvent({required this.preset, required this.adjusted});

  final CropPreset preset;
  final bool adjusted;

  @override
  String get eventName => 'wallpaper_crop_applied';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'preset': preset.wireValue, 'adjusted': adjusted ? 1 : 0};
  }
}

class WallpaperCropResetEvent extends AnalyticsEvent {
  const WallpaperCropResetEvent({required this.preset});

  final CropPreset preset;

  @override
  String get eventName => 'wallpaper_crop_reset';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'preset': preset.wireValue};
  }
}

class CoinFilterWatchAndRetryUsedEvent extends AnalyticsEvent {
  const CoinFilterWatchAndRetryUsedEvent({required this.sourceTag, required this.filter});

  final String sourceTag;
  final String filter;

  @override
  String get eventName => 'coin_filter_watch_and_retry_used';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source_tag': sourceTag, 'filter': filter};
  }
}

class DownloadWallpaperEvent extends AnalyticsEvent {
  const DownloadWallpaperEvent({
    this.requestId,
    required this.link,
    this.sourceContext,
    this.premiumContent,
    this.operationId,
    this.itemId,
    this.provider,
    this.source,
  });

  final String? requestId;
  final String link;
  final String? sourceContext;
  final bool? premiumContent;
  final String? operationId;
  final String? itemId;
  final String? provider;
  final String? source;

  @override
  String get eventName => 'download_wallpaper';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      if (requestId != null) 'request_id': requestId!,
      'link': link,
      if (sourceContext != null) 'source_context': sourceContext!,
      if (premiumContent != null) 'premium_content': premiumContent! ? 1 : 0,
      if (operationId != null) 'operation_id': operationId!,
      if (itemId != null) 'item_id': itemId!,
      if (provider != null) 'provider': provider!,
      if (source != null) 'source': source!,
    };
  }
}

class UploadWallpaperEvent extends AnalyticsEvent {
  const UploadWallpaperEvent({required this.assetId, required this.link});

  final String assetId;
  final String link;

  @override
  String get eventName => 'upload_wallpaper';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'id': assetId, 'link': link};
  }
}

class AccentChangedEvent extends AnalyticsEvent {
  const AccentChangedEvent({required this.color, this.brightness, this.isCustom});

  final String color;
  final String? brightness;
  final bool? isCustom;

  @override
  String get eventName => 'accent_changed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'color': color,
      if (brightness != null) 'brightness': brightness!,
      if (isCustom != null) 'is_custom': isCustom! ? 1 : 0,
    };
  }
}

class ThemeChangedEvent extends AnalyticsEvent {
  const ThemeChangedEvent({required this.themeId, this.brightness});

  final String themeId;
  final String? brightness;

  @override
  String get eventName => 'theme_changed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'theme_id': themeId, if (brightness != null) 'brightness': brightness!};
  }
}

class PaywallImpressionEvent extends AnalyticsEvent {
  const PaywallImpressionEvent({
    required this.source,
    required this.placement,
    required this.rcOrFallback,
    this.offeringId,
  });

  final String source;
  final String placement;
  final RcOrFallbackValue rcOrFallback;
  final String? offeringId;

  @override
  String get eventName => 'paywall_impression';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'source': source,
      'placement': placement,
      'rc_or_fallback': rcOrFallback.wireValue,
      if (offeringId != null) 'offering_id': offeringId!,
    };
  }
}

class PaywallResultEvent extends AnalyticsEvent {
  const PaywallResultEvent({
    required this.source,
    required this.placement,
    required this.result,
    required this.rcOrFallback,
    this.placementOffering,
    this.selectedOffering,
    this.entitlementSynced,
    this.entitlement,
    this.error,
    this.durationMs,
  });

  final String source;
  final String placement;
  final PaywallResultValue result;
  final RcOrFallbackValue rcOrFallback;
  final String? placementOffering;
  final String? selectedOffering;
  final int? entitlementSynced;
  final String? entitlement;
  final String? error;
  final int? durationMs;

  @override
  String get eventName => 'paywall_result';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'source': source,
      'placement': placement,
      'result': result.wireValue,
      'rc_or_fallback': rcOrFallback.wireValue,
      if (placementOffering != null) 'placement_offering': placementOffering!,
      if (selectedOffering != null) 'selected_offering': selectedOffering!,
      if (entitlementSynced != null) 'entitlement_synced': entitlementSynced!,
      if (entitlement != null) 'entitlement': entitlement!,
      if (error != null) 'error': error!,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class SubscriptionTriggerLowBalanceEvent extends AnalyticsEvent {
  const SubscriptionTriggerLowBalanceEvent({required this.source, required this.placement});

  final String source;
  final String placement;

  @override
  String get eventName => 'subscription_trigger_low_balance';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source, 'placement': placement};
  }
}

class SubscriptionTriggerAfterAdWatch3Event extends AnalyticsEvent {
  const SubscriptionTriggerAfterAdWatch3Event({required this.source, required this.placement});

  final String source;
  final String placement;

  @override
  String get eventName => 'subscription_trigger_after_ad_watch_3';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source, 'placement': placement};
  }
}

class SubscriptionTriggerUploadLimitBlockEvent extends AnalyticsEvent {
  const SubscriptionTriggerUploadLimitBlockEvent({required this.source, required this.placement});

  final String source;
  final String placement;

  @override
  String get eventName => 'subscription_trigger_upload_limit_block';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source, 'placement': placement};
  }
}

class SubscriptionEntitlementRefreshEvent extends AnalyticsEvent {
  const SubscriptionEntitlementRefreshEvent({
    required this.result,
    this.subscriptionTier,
    this.isPremium,
    this.activeEntitlements,
    this.errorCode,
    this.errorMessage,
  });

  final SubscriptionEntitlementRefreshResultValue result;
  final String? subscriptionTier;
  final int? isPremium;
  final String? activeEntitlements;
  final String? errorCode;
  final String? errorMessage;

  @override
  String get eventName => 'subscription_entitlement_refresh';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'result': result.wireValue,
      if (subscriptionTier != null) 'subscription_tier': subscriptionTier!,
      if (isPremium != null) 'is_premium': isPremium!,
      if (activeEntitlements != null) 'active_entitlements': activeEntitlements!,
      if (errorCode != null) 'error_code': errorCode!,
      if (errorMessage != null) 'error_message': errorMessage!,
    };
  }
}

class SubscriptionConversionEvent extends AnalyticsEvent {
  const SubscriptionConversionEvent({
    this.priceType,
    required this.source,
    required this.productId,
    required this.packageType,
    required this.subscriptionTier,
    required this.price,
    required this.currency,
    this.transactionId,
    this.restored,
    this.freeTrial,
  });

  final String? priceType;
  final String source;
  final String productId;
  final String packageType;
  final String subscriptionTier;
  final num price;
  final String currency;
  final String? transactionId;
  final bool? restored;
  final bool? freeTrial;

  @override
  String get eventName => 'subscription_conversion';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      if (priceType != null) 'price_type': priceType!,
      'source': source,
      'product_id': productId,
      'package_type': packageType,
      'subscription_tier': subscriptionTier,
      'price': price,
      'currency': currency,
      if (transactionId != null) 'transaction_id': transactionId!,
      if (restored != null) 'restored': restored! ? 1 : 0,
      if (freeTrial != null) 'free_trial': freeTrial! ? 1 : 0,
    };
  }
}

class AiChargeReservedEvent extends AnalyticsEvent {
  const AiChargeReservedEvent({
    required this.mode,
    required this.coinsSpent,
    required this.balance,
    required this.sourceTag,
    this.operationId,
    this.durationMs,
    this.chargeTransactionId,
    this.generationId,
    this.errorCategory,
    this.refundResult,
  });

  final AiChargeMode mode;
  final int coinsSpent;
  final int balance;
  final String sourceTag;
  final String? operationId;
  final int? durationMs;
  final String? chargeTransactionId;
  final String? generationId;
  final String? errorCategory;
  final String? refundResult;

  @override
  String get eventName => 'ai_charge_reserved';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'mode': mode.wireValue,
      'coins_spent': coinsSpent,
      'balance': balance,
      'source_tag': sourceTag,
      if (operationId != null) 'operation_id': operationId!,
      if (durationMs != null) 'duration_ms': durationMs!,
      if (chargeTransactionId != null) 'charge_transaction_id': chargeTransactionId!,
      if (generationId != null) 'generation_id': generationId!,
      if (errorCategory != null) 'error_category': errorCategory!,
      if (refundResult != null) 'refund_result': refundResult!,
    };
  }
}

class AiChargeRolledBackEvent extends AnalyticsEvent {
  const AiChargeRolledBackEvent({
    required this.mode,
    required this.balance,
    required this.sourceTag,
    this.coinsRefunded,
    this.operationId,
    this.durationMs,
    this.chargeTransactionId,
    this.generationId,
    this.errorCategory,
    this.refundResult,
  });

  final AiChargeMode mode;
  final int balance;
  final String sourceTag;
  final int? coinsRefunded;
  final String? operationId;
  final int? durationMs;
  final String? chargeTransactionId;
  final String? generationId;
  final String? errorCategory;
  final String? refundResult;

  @override
  String get eventName => 'ai_charge_rolled_back';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'mode': mode.wireValue,
      'balance': balance,
      'source_tag': sourceTag,
      if (coinsRefunded != null) 'coins_refunded': coinsRefunded!,
      if (operationId != null) 'operation_id': operationId!,
      if (durationMs != null) 'duration_ms': durationMs!,
      if (chargeTransactionId != null) 'charge_transaction_id': chargeTransactionId!,
      if (generationId != null) 'generation_id': generationId!,
      if (errorCategory != null) 'error_category': errorCategory!,
      if (refundResult != null) 'refund_result': refundResult!,
    };
  }
}

class AiChargeCommittedEvent extends AnalyticsEvent {
  const AiChargeCommittedEvent({
    required this.mode,
    required this.coinsSpent,
    required this.balance,
    required this.sourceTag,
    this.operationId,
    this.durationMs,
    this.chargeTransactionId,
    this.generationId,
    this.errorCategory,
    this.refundResult,
  });

  final AiChargeMode mode;
  final int coinsSpent;
  final int balance;
  final String sourceTag;
  final String? operationId;
  final int? durationMs;
  final String? chargeTransactionId;
  final String? generationId;
  final String? errorCategory;
  final String? refundResult;

  @override
  String get eventName => 'ai_charge_committed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'mode': mode.wireValue,
      'coins_spent': coinsSpent,
      'balance': balance,
      'source_tag': sourceTag,
      if (operationId != null) 'operation_id': operationId!,
      if (durationMs != null) 'duration_ms': durationMs!,
      if (chargeTransactionId != null) 'charge_transaction_id': chargeTransactionId!,
      if (generationId != null) 'generation_id': generationId!,
      if (errorCategory != null) 'error_category': errorCategory!,
      if (refundResult != null) 'refund_result': refundResult!,
    };
  }
}

class CoinEarnedEvent extends AnalyticsEvent {
  const CoinEarnedEvent({
    required this.action,
    required this.amount,
    required this.balance,
    required this.sourceTag,
    this.reason,
  });

  final CoinEarnAction action;
  final int amount;
  final int balance;
  final String sourceTag;
  final String? reason;

  @override
  String get eventName => 'coin_earned';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action.wireValue,
      'amount': amount,
      'balance': balance,
      'source_tag': sourceTag,
      if (reason != null) 'reason': reason!,
    };
  }
}

class CoinSpentEvent extends AnalyticsEvent {
  const CoinSpentEvent({
    required this.action,
    required this.amount,
    required this.balance,
    required this.sourceTag,
    this.reason,
  });

  final CoinSpendAction action;
  final int amount;
  final int balance;
  final String sourceTag;
  final String? reason;

  @override
  String get eventName => 'coin_spent';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action.wireValue,
      'amount': amount,
      'balance': balance,
      'source_tag': sourceTag,
      if (reason != null) 'reason': reason!,
    };
  }
}

class CoinLowBalanceNudgeShownEvent extends AnalyticsEvent {
  const CoinLowBalanceNudgeShownEvent({required this.sourceTag, required this.requiredCoins, required this.balance});

  final String sourceTag;
  final int requiredCoins;
  final int balance;

  @override
  String get eventName => 'coin_low_balance_nudge_shown';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source_tag': sourceTag, 'required_coins': requiredCoins, 'balance': balance};
  }
}

class CoinEventSeenEvent extends AnalyticsEvent {
  const CoinEventSeenEvent({required this.eventId, required this.multiplier, required this.phase});

  final String eventId;
  final int multiplier;
  final String phase;

  @override
  String get eventName => 'coin_event_seen';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'event_id': eventId, 'multiplier': multiplier, 'phase': phase};
  }
}

class CoinEventAdWatchedEvent extends AnalyticsEvent {
  const CoinEventAdWatchedEvent({required this.eventId, required this.multiplier, required this.coins});

  final String eventId;
  final int multiplier;
  final int coins;

  @override
  String get eventName => 'coin_event_ad_watched';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'event_id': eventId, 'multiplier': multiplier, 'coins': coins};
  }
}

class CoinWatchAndDownloadUsedEvent extends AnalyticsEvent {
  const CoinWatchAndDownloadUsedEvent({required this.isPremiumContent, required this.sourceTag});

  final bool isPremiumContent;
  final String sourceTag;

  @override
  String get eventName => 'coin_watch_and_download_used';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'is_premium_content': isPremiumContent ? 1 : 0, 'source_tag': sourceTag};
  }
}

class AiPromptShuffledEvent extends AnalyticsEvent {
  const AiPromptShuffledEvent({required this.style});

  final String style;

  @override
  String get eventName => 'ai_prompt_shuffled';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'style': style};
  }
}

class AiStyleSheetOpenedEvent extends AnalyticsEvent {
  const AiStyleSheetOpenedEvent({required this.style});

  final String style;

  @override
  String get eventName => 'ai_style_sheet_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'style': style};
  }
}

class AiStylePickedEvent extends AnalyticsEvent {
  const AiStylePickedEvent({required this.style, required this.source});

  final String style;
  final AiStylePickSource source;

  @override
  String get eventName => 'ai_style_picked';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'style': style, 'source': source.wireValue};
  }
}

class AiHistoryOpenedEvent extends AnalyticsEvent {
  const AiHistoryOpenedEvent({required this.count});

  final int count;

  @override
  String get eventName => 'ai_history_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'count': count};
  }
}

class AiGenerateStartedEvent extends AnalyticsEvent {
  const AiGenerateStartedEvent({
    required this.style,
    required this.quality,
    required this.mode,
    this.operationId,
    this.durationMs,
    this.chargeTransactionId,
    this.generationId,
    this.errorCategory,
    this.refundResult,
    this.isDuo,
    this.isVariation,
    this.isRemix,
    this.promptLength,
    this.hasChallenge,
  });

  final String style;
  final String quality;
  final AiChargeMode mode;
  final String? operationId;
  final int? durationMs;
  final String? chargeTransactionId;
  final String? generationId;
  final String? errorCategory;
  final String? refundResult;
  final bool? isDuo;
  final bool? isVariation;
  final bool? isRemix;
  final int? promptLength;
  final bool? hasChallenge;

  @override
  String get eventName => 'ai_generate_started';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'style': style,
      'quality': quality,
      'mode': mode.wireValue,
      if (operationId != null) 'operation_id': operationId!,
      if (durationMs != null) 'duration_ms': durationMs!,
      if (chargeTransactionId != null) 'charge_transaction_id': chargeTransactionId!,
      if (generationId != null) 'generation_id': generationId!,
      if (errorCategory != null) 'error_category': errorCategory!,
      if (refundResult != null) 'refund_result': refundResult!,
      if (isDuo != null) 'is_duo': isDuo! ? 1 : 0,
      if (isVariation != null) 'is_variation': isVariation! ? 1 : 0,
      if (isRemix != null) 'is_remix': isRemix! ? 1 : 0,
      if (promptLength != null) 'prompt_length': promptLength!,
      if (hasChallenge != null) 'has_challenge': hasChallenge! ? 1 : 0,
    };
  }
}

class AiGenerateSuccessEvent extends AnalyticsEvent {
  const AiGenerateSuccessEvent({
    required this.provider,
    required this.mode,
    required this.coinsSpent,
    this.operationId,
    this.durationMs,
    this.chargeTransactionId,
    this.generationId,
    this.errorCategory,
    this.refundResult,
    this.style,
    this.quality,
    this.model,
    this.isDuo,
    this.isRemix,
    this.aspectMismatch,
  });

  final String provider;
  final AiChargeMode mode;
  final int coinsSpent;
  final String? operationId;
  final int? durationMs;
  final String? chargeTransactionId;
  final String? generationId;
  final String? errorCategory;
  final String? refundResult;
  final String? style;
  final String? quality;
  final String? model;
  final bool? isDuo;
  final bool? isRemix;
  final bool? aspectMismatch;

  @override
  String get eventName => 'ai_generate_success';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'provider': provider,
      'mode': mode.wireValue,
      'coins_spent': coinsSpent,
      if (operationId != null) 'operation_id': operationId!,
      if (durationMs != null) 'duration_ms': durationMs!,
      if (chargeTransactionId != null) 'charge_transaction_id': chargeTransactionId!,
      if (generationId != null) 'generation_id': generationId!,
      if (errorCategory != null) 'error_category': errorCategory!,
      if (refundResult != null) 'refund_result': refundResult!,
      if (style != null) 'style': style!,
      if (quality != null) 'quality': quality!,
      if (model != null) 'model': model!,
      if (isDuo != null) 'is_duo': isDuo! ? 1 : 0,
      if (isRemix != null) 'is_remix': isRemix! ? 1 : 0,
      if (aspectMismatch != null) 'aspect_mismatch': aspectMismatch! ? 1 : 0,
    };
  }
}

class AiVariationUsedEvent extends AnalyticsEvent {
  const AiVariationUsedEvent({
    required this.provider,
    required this.mode,
    required this.coinsSpent,
    this.operationId,
    this.durationMs,
    this.chargeTransactionId,
    this.generationId,
    this.errorCategory,
    this.refundResult,
    this.style,
    this.quality,
    this.model,
    this.isDuo,
    this.isRemix,
  });

  final String provider;
  final AiChargeMode mode;
  final int coinsSpent;
  final String? operationId;
  final int? durationMs;
  final String? chargeTransactionId;
  final String? generationId;
  final String? errorCategory;
  final String? refundResult;
  final String? style;
  final String? quality;
  final String? model;
  final bool? isDuo;
  final bool? isRemix;

  @override
  String get eventName => 'ai_variation_used';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'provider': provider,
      'mode': mode.wireValue,
      'coins_spent': coinsSpent,
      if (operationId != null) 'operation_id': operationId!,
      if (durationMs != null) 'duration_ms': durationMs!,
      if (chargeTransactionId != null) 'charge_transaction_id': chargeTransactionId!,
      if (generationId != null) 'generation_id': generationId!,
      if (errorCategory != null) 'error_category': errorCategory!,
      if (refundResult != null) 'refund_result': refundResult!,
      if (style != null) 'style': style!,
      if (quality != null) 'quality': quality!,
      if (model != null) 'model': model!,
      if (isDuo != null) 'is_duo': isDuo! ? 1 : 0,
      if (isRemix != null) 'is_remix': isRemix! ? 1 : 0,
    };
  }
}

class AiGenerateFailedEvent extends AnalyticsEvent {
  const AiGenerateFailedEvent({
    required this.error,
    required this.mode,
    this.operationId,
    this.durationMs,
    this.chargeTransactionId,
    this.generationId,
    this.errorCategory,
    this.refundResult,
    this.style,
    this.quality,
    this.model,
    this.isDuo,
    this.isVariation,
    this.isRemix,
    this.stage,
  });

  final String error;
  final AiChargeMode mode;
  final String? operationId;
  final int? durationMs;
  final String? chargeTransactionId;
  final String? generationId;
  final String? errorCategory;
  final String? refundResult;
  final String? style;
  final String? quality;
  final String? model;
  final bool? isDuo;
  final bool? isVariation;
  final bool? isRemix;
  final String? stage;

  @override
  String get eventName => 'ai_generate_failed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'error': error,
      'mode': mode.wireValue,
      if (operationId != null) 'operation_id': operationId!,
      if (durationMs != null) 'duration_ms': durationMs!,
      if (chargeTransactionId != null) 'charge_transaction_id': chargeTransactionId!,
      if (generationId != null) 'generation_id': generationId!,
      if (errorCategory != null) 'error_category': errorCategory!,
      if (refundResult != null) 'refund_result': refundResult!,
      if (style != null) 'style': style!,
      if (quality != null) 'quality': quality!,
      if (model != null) 'model': model!,
      if (isDuo != null) 'is_duo': isDuo! ? 1 : 0,
      if (isVariation != null) 'is_variation': isVariation! ? 1 : 0,
      if (isRemix != null) 'is_remix': isRemix! ? 1 : 0,
      if (stage != null) 'stage': stage!,
    };
  }
}

class AiSubmitStartedEvent extends AnalyticsEvent {
  const AiSubmitStartedEvent({
    required this.generationId,
    this.style,
    this.quality,
    this.isDuo,
    this.isRemix,
    this.hasChallenge,
  });

  final String generationId;
  final String? style;
  final String? quality;
  final bool? isDuo;
  final bool? isRemix;
  final bool? hasChallenge;

  @override
  String get eventName => 'ai_submit_started';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'generation_id': generationId,
      if (style != null) 'style': style!,
      if (quality != null) 'quality': quality!,
      if (isDuo != null) 'is_duo': isDuo! ? 1 : 0,
      if (isRemix != null) 'is_remix': isRemix! ? 1 : 0,
      if (hasChallenge != null) 'has_challenge': hasChallenge! ? 1 : 0,
    };
  }
}

class AiSubmitSuccessEvent extends AnalyticsEvent {
  const AiSubmitSuccessEvent({
    required this.generationId,
    this.style,
    this.quality,
    this.isDuo,
    this.isRemix,
    this.hasChallenge,
  });

  final String generationId;
  final String? style;
  final String? quality;
  final bool? isDuo;
  final bool? isRemix;
  final bool? hasChallenge;

  @override
  String get eventName => 'ai_submit_success';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'generation_id': generationId,
      if (style != null) 'style': style!,
      if (quality != null) 'quality': quality!,
      if (isDuo != null) 'is_duo': isDuo! ? 1 : 0,
      if (isRemix != null) 'is_remix': isRemix! ? 1 : 0,
      if (hasChallenge != null) 'has_challenge': hasChallenge! ? 1 : 0,
    };
  }
}

class AiResultAppliedEvent extends AnalyticsEvent {
  const AiResultAppliedEvent({
    required this.platform,
    required this.from,
    this.generationId,
    this.style,
    this.quality,
    this.isDuo,
  });

  final String platform;
  final AiApplyFromValue from;
  final String? generationId;
  final String? style;
  final String? quality;
  final bool? isDuo;

  @override
  String get eventName => 'ai_result_applied';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'platform': platform,
      'from': from.wireValue,
      if (generationId != null) 'generation_id': generationId!,
      if (style != null) 'style': style!,
      if (quality != null) 'quality': quality!,
      if (isDuo != null) 'is_duo': isDuo! ? 1 : 0,
    };
  }
}

class AiFollowUpUsedEvent extends AnalyticsEvent {
  const AiFollowUpUsedEvent({required this.chipId});

  final String chipId;

  @override
  String get eventName => 'ai_follow_up_used';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'chip_id': chipId};
  }
}

class AiStripSwappedEvent extends AnalyticsEvent {
  const AiStripSwappedEvent({required this.position, required this.count});

  final int position;
  final int count;

  @override
  String get eventName => 'ai_strip_swapped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'position': position, 'count': count};
  }
}

class PhotoJobStartedEvent extends AnalyticsEvent {
  const PhotoJobStartedEvent({required this.mode, required this.target, required this.cost});

  final PhotoJobModeValue mode;
  final PhotoJobTargetValue target;
  final int cost;

  @override
  String get eventName => 'photo_job_started';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'mode': mode.wireValue, 'target': target.wireValue, 'cost': cost};
  }
}

class ShareReceivedEvent extends AnalyticsEvent {
  const ShareReceivedEvent({required this.kind, this.sourceApp});

  final SharedItemKindValue kind;
  final String? sourceApp;

  @override
  String get eventName => 'share_received';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'kind': kind.wireValue, if (sourceApp != null) 'source_app': sourceApp!};
  }
}

class ShareActionEvent extends AnalyticsEvent {
  const ShareActionEvent({required this.action, required this.kind, this.failureReason, this.durationMs});

  final ShareActionValue action;
  final SharedItemKindValue kind;
  final String? failureReason;
  final int? durationMs;

  @override
  String get eventName => 'share_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action.wireValue,
      'kind': kind.wireValue,
      if (failureReason != null) 'failure_reason': failureReason!,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class PhotoJobDoneEvent extends AnalyticsEvent {
  const PhotoJobDoneEvent({
    required this.mode,
    required this.target,
    required this.cost,
    this.durationMs,
    this.styleId,
    this.isPro,
    this.placementAdjusted,
  });

  final PhotoJobModeValue mode;
  final PhotoJobTargetValue target;
  final int cost;
  final int? durationMs;
  final String? styleId;
  final bool? isPro;
  final bool? placementAdjusted;

  @override
  String get eventName => 'photo_job_done';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'mode': mode.wireValue,
      'target': target.wireValue,
      'cost': cost,
      if (durationMs != null) 'duration_ms': durationMs!,
      if (styleId != null) 'style_id': styleId!,
      if (isPro != null) 'is_pro': isPro! ? 1 : 0,
      if (placementAdjusted != null) 'placement_adjusted': placementAdjusted! ? 1 : 0,
    };
  }
}

class PhotoJobFailedEvent extends AnalyticsEvent {
  const PhotoJobFailedEvent({
    required this.mode,
    required this.target,
    required this.reason,
    required this.refunded,
    this.durationMs,
    this.styleId,
    this.isPro,
    this.placementAdjusted,
  });

  final PhotoJobModeValue mode;
  final PhotoJobTargetValue target;
  final String reason;
  final bool refunded;
  final int? durationMs;
  final String? styleId;
  final bool? isPro;
  final bool? placementAdjusted;

  @override
  String get eventName => 'photo_job_failed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'mode': mode.wireValue,
      'target': target.wireValue,
      'reason': reason,
      'refunded': refunded ? 1 : 0,
      if (durationMs != null) 'duration_ms': durationMs!,
      if (styleId != null) 'style_id': styleId!,
      if (isPro != null) 'is_pro': isPro! ? 1 : 0,
      if (placementAdjusted != null) 'placement_adjusted': placementAdjusted! ? 1 : 0,
    };
  }
}

class PhotoJobResultSetEvent extends AnalyticsEvent {
  const PhotoJobResultSetEvent({required this.mode, required this.target, required this.platform});

  final PhotoJobModeValue mode;
  final PhotoJobTargetValue target;
  final String platform;

  @override
  String get eventName => 'photo_job_result_set';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'mode': mode.wireValue, 'target': target.wireValue, 'platform': platform};
  }
}

class PhotoRestyleStartedEvent extends AnalyticsEvent {
  const PhotoRestyleStartedEvent({required this.styleId});

  final String styleId;

  @override
  String get eventName => 'photo_restyle_started';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'style_id': styleId};
  }
}

class PhotoRestyleFinishedEvent extends AnalyticsEvent {
  const PhotoRestyleFinishedEvent({required this.outcome});

  final PhotoRestyleOutcomeValue outcome;

  @override
  String get eventName => 'photo_restyle_finished';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'outcome': outcome.wireValue};
  }
}

class CoinPreviewUnlockAttemptEvent extends AnalyticsEvent {
  const CoinPreviewUnlockAttemptEvent({required this.collection, required this.sourceTag});

  final String collection;
  final String sourceTag;

  @override
  String get eventName => 'coin_preview_unlock_attempt';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'collection': collection, 'source_tag': sourceTag};
  }
}

class CoinPreviewUnlockSuccessEvent extends AnalyticsEvent {
  const CoinPreviewUnlockSuccessEvent({required this.collection, required this.sourceTag, required this.coinsSpent});

  final String collection;
  final String sourceTag;
  final int coinsSpent;

  @override
  String get eventName => 'coin_preview_unlock_success';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'collection': collection, 'source_tag': sourceTag, 'coins_spent': coinsSpent};
  }
}

class CoinPreviewWatchAndUnlockUsedEvent extends AnalyticsEvent {
  const CoinPreviewWatchAndUnlockUsedEvent({required this.collection, required this.sourceTag});

  final String collection;
  final String sourceTag;

  @override
  String get eventName => 'coin_preview_watch_and_unlock_used';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'collection': collection, 'source_tag': sourceTag};
  }
}

class CollectionsCheckedEvent extends AnalyticsEvent {
  const CollectionsCheckedEvent();

  @override
  String get eventName => 'collections_checked';

  @override
  Map<String, Object?> toWireParameters() {
    return const <String, Object?>{};
  }
}

class FavStatusChangedEvent extends AnalyticsEvent {
  const FavStatusChangedEvent({required this.wallId, required this.provider, required this.isFavourite});

  final String wallId;
  final String provider;
  final bool isFavourite;

  @override
  String get eventName => 'fav_status_changed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'id': wallId, 'provider': provider, 'is_favourite': isFavourite ? 1 : 0};
  }
}

class SettingsActionTappedEvent extends AnalyticsEvent {
  const SettingsActionTappedEvent({required this.action, required this.isSignedIn, required this.sourceContext});

  final AnalyticsActionValue action;
  final bool isSignedIn;
  final String sourceContext;

  @override
  String get eventName => 'settings_action_tapped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action.wireValue,
      'is_signed_in': isSignedIn ? 1 : 0,
      'source_context': sourceContext,
    };
  }
}

class SettingsToggleChangedEvent extends AnalyticsEvent {
  const SettingsToggleChangedEvent({required this.setting, required this.value});

  final SettingValue setting;
  final bool value;

  @override
  String get eventName => 'settings_toggle_changed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'setting': setting.wireValue, 'value': value ? 1 : 0};
  }
}

class SettingsAuthActionResultEvent extends AnalyticsEvent {
  const SettingsAuthActionResultEvent({required this.action, required this.result, this.reason});

  final AnalyticsActionValue action;
  final EventResultValue result;
  final AnalyticsReasonValue? reason;

  @override
  String get eventName => 'settings_auth_action_result';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action.wireValue,
      'result': result.wireValue,
      if (reason != null) 'reason': reason!.wireValue,
    };
  }
}

class SearchSubmittedEvent extends AnalyticsEvent {
  const SearchSubmittedEvent({
    required this.provider,
    required this.queryLength,
    required this.queryWordCount,
    required this.sourceContext,
    required this.fromSuggestion,
    this.searchId,
    this.hasFilters,
  });

  final SearchProviderValue provider;
  final int queryLength;
  final int queryWordCount;
  final String sourceContext;
  final bool fromSuggestion;
  final String? searchId;
  final bool? hasFilters;

  @override
  String get eventName => 'search_submitted';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'provider': provider.wireValue,
      'query_length': queryLength,
      'query_word_count': queryWordCount,
      'source_context': sourceContext,
      'from_suggestion': fromSuggestion ? 1 : 0,
      if (searchId != null) 'search_id': searchId!,
      if (hasFilters != null) 'has_filters': hasFilters! ? 1 : 0,
    };
  }
}

class SearchTagSelectedEvent extends AnalyticsEvent {
  const SearchTagSelectedEvent({required this.provider, required this.tag, this.index});

  final SearchProviderValue provider;
  final String tag;
  final int? index;

  @override
  String get eventName => 'search_tag_selected';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'provider': provider.wireValue, 'tag': tag, if (index != null) 'index': index!};
  }
}

class SearchResultsLoadedEvent extends AnalyticsEvent {
  const SearchResultsLoadedEvent({
    this.reason,
    required this.provider,
    required this.queryLength,
    required this.resultCount,
    required this.page,
    required this.result,
    this.searchId,
    this.durationMs,
    this.isLocal,
    this.fromPhoto,
  });

  final String? reason;
  final SearchProviderValue provider;
  final int queryLength;
  final int resultCount;
  final int page;
  final EventResultValue result;
  final String? searchId;
  final int? durationMs;
  final bool? isLocal;
  final bool? fromPhoto;

  @override
  String get eventName => 'search_results_loaded';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      if (reason != null) 'reason': reason!,
      'provider': provider.wireValue,
      'query_length': queryLength,
      'result_count': resultCount,
      'page': page,
      'result': result.wireValue,
      if (searchId != null) 'search_id': searchId!,
      if (durationMs != null) 'duration_ms': durationMs!,
      if (isLocal != null) 'is_local': isLocal! ? 1 : 0,
      if (fromPhoto != null) 'from_photo': fromPhoto! ? 1 : 0,
    };
  }
}

class SearchFilterAppliedEvent extends AnalyticsEvent {
  const SearchFilterAppliedEvent({required this.filters});

  final List<String> filters;

  @override
  String get eventName => 'search_filter_applied';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'filters': filters};
  }
}

class SearchKindResultsEvent extends AnalyticsEvent {
  const SearchKindResultsEvent({required this.kinds, required this.resultCount, this.searchId});

  final List<String> kinds;
  final int resultCount;
  final String? searchId;

  @override
  String get eventName => 'search_kind_results';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'kinds': kinds, 'result_count': resultCount, if (searchId != null) 'search_id': searchId!};
  }
}

class SearchResultOpenedEvent extends AnalyticsEvent {
  const SearchResultOpenedEvent({
    required this.provider,
    required this.itemType,
    required this.itemId,
    required this.index,
    required this.queryLength,
    this.searchId,
    this.timeToClickMs,
    this.section,
    this.fromPhoto,
  });

  final SearchProviderValue provider;
  final ItemTypeValue itemType;
  final String itemId;
  final int index;
  final int queryLength;
  final String? searchId;
  final int? timeToClickMs;
  final String? section;
  final bool? fromPhoto;

  @override
  String get eventName => 'search_result_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'provider': provider.wireValue,
      'item_type': itemType.wireValue,
      'item_id': itemId,
      'index': index,
      'query_length': queryLength,
      if (searchId != null) 'search_id': searchId!,
      if (timeToClickMs != null) 'time_to_click_ms': timeToClickMs!,
      if (section != null) 'section': section!,
      if (fromPhoto != null) 'from_photo': fromPhoto! ? 1 : 0,
    };
  }
}

class PhotoSearchStartedEvent extends AnalyticsEvent {
  const PhotoSearchStartedEvent({required this.signedIn, required this.searchId});

  final bool signedIn;
  final String searchId;

  @override
  String get eventName => 'photo_search_started';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'signed_in': signedIn ? 1 : 0, 'search_id': searchId};
  }
}

class PhotoSearchLabelsReturnedEvent extends AnalyticsEvent {
  const PhotoSearchLabelsReturnedEvent({
    required this.labelCount,
    required this.searchId,
    this.latencyMs,
    this.hasCategory,
  });

  final int labelCount;
  final String searchId;
  final int? latencyMs;
  final bool? hasCategory;

  @override
  String get eventName => 'photo_search_labels_returned';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'label_count': labelCount,
      'search_id': searchId,
      if (latencyMs != null) 'latency_ms': latencyMs!,
      if (hasCategory != null) 'has_category': hasCategory! ? 1 : 0,
    };
  }
}

class PhotoSearchLabelsCappedEvent extends AnalyticsEvent {
  const PhotoSearchLabelsCappedEvent({required this.searchId});

  final String searchId;

  @override
  String get eventName => 'photo_search_labels_capped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'search_id': searchId};
  }
}

class PhotoSearchResultOpenedEvent extends AnalyticsEvent {
  const PhotoSearchResultOpenedEvent({
    required this.provider,
    required this.itemId,
    required this.index,
    this.searchId,
  });

  final SearchProviderValue provider;
  final String itemId;
  final int index;
  final String? searchId;

  @override
  String get eventName => 'photo_search_result_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'provider': provider.wireValue,
      'item_id': itemId,
      'index': index,
      if (searchId != null) 'search_id': searchId!,
    };
  }
}

class SearchPaginationRequestedEvent extends AnalyticsEvent {
  const SearchPaginationRequestedEvent({
    required this.provider,
    required this.queryLength,
    required this.page,
    this.searchId,
  });

  final SearchProviderValue provider;
  final int queryLength;
  final int page;
  final String? searchId;

  @override
  String get eventName => 'search_pagination_requested';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'provider': provider.wireValue,
      'query_length': queryLength,
      'page': page,
      if (searchId != null) 'search_id': searchId!,
    };
  }
}

class UserSearchSubmittedEvent extends AnalyticsEvent {
  const UserSearchSubmittedEvent({required this.queryLength, required this.sourceContext, this.searchId});

  final int queryLength;
  final String sourceContext;
  final String? searchId;

  @override
  String get eventName => 'user_search_submitted';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'query_length': queryLength,
      'source_context': sourceContext,
      if (searchId != null) 'search_id': searchId!,
    };
  }
}

class UserSearchResultOpenedEvent extends AnalyticsEvent {
  const UserSearchResultOpenedEvent({
    required this.resultUserId,
    required this.index,
    required this.queryLength,
    this.searchId,
    this.timeToClickMs,
  });

  final String resultUserId;
  final int index;
  final int queryLength;
  final String? searchId;
  final int? timeToClickMs;

  @override
  String get eventName => 'user_search_result_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'result_user_id': resultUserId,
      'index': index,
      'query_length': queryLength,
      if (searchId != null) 'search_id': searchId!,
      if (timeToClickMs != null) 'time_to_click_ms': timeToClickMs!,
    };
  }
}

class NotificationItemOpenedEvent extends AnalyticsEvent {
  const NotificationItemOpenedEvent({required this.type, required this.destination, required this.hasExternalUrl});

  final NotificationTypeValue type;
  final String destination;
  final bool hasExternalUrl;

  @override
  String get eventName => 'notification_item_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'type': type.wireValue,
      'destination': destination,
      'has_external_url': hasExternalUrl ? 1 : 0,
    };
  }
}

class NotificationItemDismissedEvent extends AnalyticsEvent {
  const NotificationItemDismissedEvent({required this.type, required this.dismissMode});

  final NotificationTypeValue type;
  final DismissModeValue dismissMode;

  @override
  String get eventName => 'notification_item_dismissed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'type': type.wireValue, 'dismiss_mode': dismissMode.wireValue};
  }
}

class NotificationClearAllConfirmedEvent extends AnalyticsEvent {
  const NotificationClearAllConfirmedEvent({required this.count});

  final int count;

  @override
  String get eventName => 'notification_clear_all_confirmed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'count': count};
  }
}

class NotificationPreferenceChangedEvent extends AnalyticsEvent {
  const NotificationPreferenceChangedEvent({required this.preference, required this.value});

  final NotificationPreferenceValue preference;
  final bool value;

  @override
  String get eventName => 'notification_preference_changed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'preference': preference.wireValue, 'value': value ? 1 : 0};
  }
}

class NotificationActionBlockedEvent extends AnalyticsEvent {
  const NotificationActionBlockedEvent({required this.action, required this.reason});

  final AnalyticsActionValue action;
  final AnalyticsReasonValue reason;

  @override
  String get eventName => 'notification_action_blocked';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'action': action.wireValue, 'reason': reason.wireValue};
  }
}

class ProfileCompletenessNudgeViewedEvent extends AnalyticsEvent {
  const ProfileCompletenessNudgeViewedEvent({
    required this.sourceContext,
    required this.progressPercent,
    required this.missingStepsCount,
    this.missingSteps,
    this.surface,
  });

  final String sourceContext;
  final int progressPercent;
  final int missingStepsCount;
  final String? missingSteps;
  final String? surface;

  @override
  String get eventName => 'profile_completeness_nudge_viewed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'source_context': sourceContext,
      'progress_percent': progressPercent,
      'missing_steps_count': missingStepsCount,
      if (missingSteps != null) 'missing_steps': missingSteps!,
      if (surface != null) 'surface': surface!,
    };
  }
}

class ProfileCompletenessActionTappedEvent extends AnalyticsEvent {
  const ProfileCompletenessActionTappedEvent({
    required this.sourceContext,
    required this.action,
    required this.progressPercent,
    this.missingSteps,
    this.surface,
    this.durationMs,
  });

  final String sourceContext;
  final String action;
  final int progressPercent;
  final String? missingSteps;
  final String? surface;
  final int? durationMs;

  @override
  String get eventName => 'profile_completeness_action_tapped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'source_context': sourceContext,
      'action': action,
      'progress_percent': progressPercent,
      if (missingSteps != null) 'missing_steps': missingSteps!,
      if (surface != null) 'surface': surface!,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class TomorrowHookPermissionResultEvent extends AnalyticsEvent {
  const TomorrowHookPermissionResultEvent({
    required this.result,
    this.reason,
    required this.subscribedToWotd,
    this.sourceTag,
  });

  final EventResultValue result;
  final AnalyticsReasonValue? reason;
  final bool subscribedToWotd;
  final String? sourceTag;

  @override
  String get eventName => 'tomorrow_hook_permission_result';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'result': result.wireValue,
      if (reason != null) 'reason': reason!.wireValue,
      'subscribed_to_wotd': subscribedToWotd ? 1 : 0,
      if (sourceTag != null) 'source_tag': sourceTag!,
    };
  }
}

class WotdViewedEvent extends AnalyticsEvent {
  const WotdViewedEvent({required this.wallId, this.featuredDate, this.requestId});

  final String wallId;
  final String? featuredDate;
  final String? requestId;

  @override
  String get eventName => 'wotd_viewed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'wall_id': wallId,
      if (featuredDate != null) 'featured_date': featuredDate!,
      if (requestId != null) 'request_id': requestId!,
    };
  }
}

class WotdOpenedEvent extends AnalyticsEvent {
  const WotdOpenedEvent({required this.wallId, required this.source, this.featuredDate, this.index, this.requestId});

  final String wallId;
  final String source;
  final String? featuredDate;
  final int? index;
  final String? requestId;

  @override
  String get eventName => 'wotd_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'wall_id': wallId,
      'source': source,
      if (featuredDate != null) 'featured_date': featuredDate!,
      if (index != null) 'index': index!,
      if (requestId != null) 'request_id': requestId!,
    };
  }
}

class WotdOpenedFromPushEvent extends AnalyticsEvent {
  const WotdOpenedFromPushEvent({required this.wallId});

  final String wallId;

  @override
  String get eventName => 'wotd_opened_from_push';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'wall_id': wallId};
  }
}

class AutoRotateEnabledEvent extends AnalyticsEvent {
  const AutoRotateEnabledEvent({
    required this.intervalMinutes,
    required this.target,
    required this.shuffle,
    required this.wallpaperCount,
    required this.source,
    this.category,
    this.chargingOnly,
    this.entitlementType,
    this.sourcesCapped,
  });

  final int intervalMinutes;
  final WallpaperTarget target;
  final bool shuffle;
  final int wallpaperCount;
  final String source;
  final String? category;
  final bool? chargingOnly;
  final AutomationEntitlementValue? entitlementType;
  final bool? sourcesCapped;

  @override
  String get eventName => 'auto_rotate_enabled';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'interval_minutes': intervalMinutes,
      'target': target.wireValue,
      'shuffle': shuffle ? 1 : 0,
      'wallpaper_count': wallpaperCount,
      'source': source,
      if (category != null) 'category': category!,
      if (chargingOnly != null) 'charging_only': chargingOnly! ? 1 : 0,
      if (entitlementType != null) 'entitlement_type': entitlementType!.wireValue,
      if (sourcesCapped != null) 'sources_capped': sourcesCapped! ? 1 : 0,
    };
  }
}

class AutoRotateDisabledEvent extends AnalyticsEvent {
  const AutoRotateDisabledEvent({this.reason});

  final AutomationDisableReasonValue? reason;

  @override
  String get eventName => 'auto_rotate_disabled';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{if (reason != null) 'reason': reason!.wireValue};
  }
}

class DayNightEnabledEvent extends AnalyticsEvent {
  const DayNightEnabledEvent({
    required this.target,
    required this.fromVariants,
    this.publishDurationMs,
    this.hasReadabilityFixes,
    this.dayStartMinutes,
    this.nightStartMinutes,
  });

  final WallpaperTarget target;
  final bool fromVariants;
  final int? publishDurationMs;
  final bool? hasReadabilityFixes;
  final int? dayStartMinutes;
  final int? nightStartMinutes;

  @override
  String get eventName => 'day_night_enabled';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'target': target.wireValue,
      'from_variants': fromVariants ? 1 : 0,
      if (publishDurationMs != null) 'publish_duration_ms': publishDurationMs!,
      if (hasReadabilityFixes != null) 'has_readability_fixes': hasReadabilityFixes! ? 1 : 0,
      if (dayStartMinutes != null) 'day_start_minutes': dayStartMinutes!,
      if (nightStartMinutes != null) 'night_start_minutes': nightStartMinutes!,
    };
  }
}

class DayNightDisabledEvent extends AnalyticsEvent {
  const DayNightDisabledEvent({this.reason, this.issue});

  final AutomationDisableReasonValue? reason;
  final String? issue;

  @override
  String get eventName => 'day_night_disabled';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{if (reason != null) 'reason': reason!.wireValue, if (issue != null) 'issue': issue!};
  }
}

class DayNightSwitchedEvent extends AnalyticsEvent {
  const DayNightSwitchedEvent({required this.slot, required this.source});

  final String slot;
  final String source;

  @override
  String get eventName => 'day_night_switched';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'slot': slot, 'source': source};
  }
}

class DayNightIosGuideOpenedEvent extends AnalyticsEvent {
  const DayNightIosGuideOpenedEvent();

  @override
  String get eventName => 'day_night_ios_guide_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return const <String, Object?>{};
  }
}

class AutoRotateFolderSetEvent extends AnalyticsEvent {
  const AutoRotateFolderSetEvent({required this.itemCountBucket});

  final String itemCountBucket;

  @override
  String get eventName => 'auto_rotate_folder_set';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'item_count_bucket': itemCountBucket};
  }
}

class AutoRotateFolderTappedEvent extends AnalyticsEvent {
  const AutoRotateFolderTappedEvent({required this.itemCountBucket});

  final String itemCountBucket;

  @override
  String get eventName => 'auto_rotate_folder_tapped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'item_count_bucket': itemCountBucket};
  }
}

class AutoRotateStoppedEvent extends AnalyticsEvent {
  const AutoRotateStoppedEvent({required this.reason});

  final String reason;

  @override
  String get eventName => 'auto_rotate_stopped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'reason': reason};
  }
}

class IosRotationFolderSetEvent extends AnalyticsEvent {
  const IosRotationFolderSetEvent({required this.source, required this.itemCountBucket});

  final String source;
  final String itemCountBucket;

  @override
  String get eventName => 'ios_rotation_folder_set';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source, 'item_count_bucket': itemCountBucket};
  }
}

class IosShortcutsGuideOpenedEvent extends AnalyticsEvent {
  const IosShortcutsGuideOpenedEvent({
    required this.source,
    required this.hasShortcutLink,
    required this.hasRotationFolder,
  });

  final String source;
  final bool hasShortcutLink;
  final bool hasRotationFolder;

  @override
  String get eventName => 'ios_shortcuts_guide_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'source': source,
      'has_shortcut_link': hasShortcutLink ? 1 : 0,
      'has_rotation_folder': hasRotationFolder ? 1 : 0,
    };
  }
}

class IosShortcutLinkOpenedEvent extends AnalyticsEvent {
  const IosShortcutLinkOpenedEvent({required this.kind, required this.opened});

  final String kind;
  final bool opened;

  @override
  String get eventName => 'ios_shortcut_link_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'kind': kind, 'opened': opened ? 1 : 0};
  }
}

class NavTabSelectedEvent extends AnalyticsEvent {
  const NavTabSelectedEvent({required this.fromTab, required this.toTab});

  final NavTabValue fromTab;
  final NavTabValue toTab;

  @override
  String get eventName => 'nav_tab_selected';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'from_tab': fromTab.wireValue, 'to_tab': toTab.wireValue};
  }
}

class LayoutTabsReorderedEvent extends AnalyticsEvent {
  const LayoutTabsReorderedEvent({required this.tab, required this.toPosition});

  final NavTabValue tab;
  final int toPosition;

  @override
  String get eventName => 'layout_tabs_reordered';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'tab': tab.wireValue, 'to_position': toPosition};
  }
}

class LayoutTabVisibilityChangedEvent extends AnalyticsEvent {
  const LayoutTabVisibilityChangedEvent({required this.tab, required this.visible});

  final NavTabValue tab;
  final bool visible;

  @override
  String get eventName => 'layout_tab_visibility_changed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'tab': tab.wireValue, 'visible': visible ? 1 : 0};
  }
}

class LayoutDensityChangedEvent extends AnalyticsEvent {
  const LayoutDensityChangedEvent({required this.density, required this.source});

  final WallGridDensity density;
  final LayoutChangeSourceValue source;

  @override
  String get eventName => 'layout_density_changed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'density': density.wireValue, 'source': source.wireValue};
  }
}

class LayoutResetEvent extends AnalyticsEvent {
  const LayoutResetEvent();

  @override
  String get eventName => 'layout_reset';

  @override
  Map<String, Object?> toWireParameters() {
    return const <String, Object?>{};
  }
}

class LayoutOneHandedToggledEvent extends AnalyticsEvent {
  const LayoutOneHandedToggledEvent({required this.enabled});

  final bool enabled;

  @override
  String get eventName => 'layout_one_handed_toggled';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'enabled': enabled ? 1 : 0};
  }
}

class NotificationsOpenedEvent extends AnalyticsEvent {
  const NotificationsOpenedEvent({required this.source});

  final NotificationsEntrySourceValue source;

  @override
  String get eventName => 'notifications_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source.wireValue};
  }
}

class UploadActionSelectedEvent extends AnalyticsEvent {
  const UploadActionSelectedEvent({required this.action, required this.entrypoint});

  final AnalyticsActionValue action;
  final EntryPointValue entrypoint;

  @override
  String get eventName => 'upload_action_selected';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'action': action.wireValue, 'entrypoint': entrypoint.wireValue};
  }
}

class QuickActionInvokedEvent extends AnalyticsEvent {
  const QuickActionInvokedEvent({required this.action, required this.launchState});

  final AnalyticsActionValue action;
  final LaunchStateValue launchState;

  @override
  String get eventName => 'quick_action_invoked';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'action': action.wireValue, 'launch_state': launchState.wireValue};
  }
}

class DeepLinkReceivedEvent extends AnalyticsEvent {
  const DeepLinkReceivedEvent({required this.source, required this.targetType, required this.hasPayload});

  final DeepLinkSourceValue source;
  final TargetTypeValue targetType;
  final bool hasPayload;

  @override
  String get eventName => 'deep_link_received';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'source': source.wireValue,
      'target_type': targetType.wireValue,
      'has_payload': hasPayload ? 1 : 0,
    };
  }
}

class DeepLinkResolvedEvent extends AnalyticsEvent {
  const DeepLinkResolvedEvent({this.source, required this.targetType, required this.result, this.reason});

  final DeepLinkSourceValue? source;
  final TargetTypeValue targetType;
  final EventResultValue result;
  final AnalyticsReasonValue? reason;

  @override
  String get eventName => 'deep_link_resolved';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      if (source != null) 'source': source!.wireValue,
      'target_type': targetType.wireValue,
      'result': result.wireValue,
      if (reason != null) 'reason': reason!.wireValue,
    };
  }
}

class DeepLinkNavigationResultEvent extends AnalyticsEvent {
  const DeepLinkNavigationResultEvent({
    this.source,
    required this.targetType,
    required this.result,
    this.reason,
    this.isRetry,
  });

  final DeepLinkSourceValue? source;
  final TargetTypeValue targetType;
  final EventResultValue result;
  final AnalyticsReasonValue? reason;
  final bool? isRetry;

  @override
  String get eventName => 'deep_link_navigation_result';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      if (source != null) 'source': source!.wireValue,
      'target_type': targetType.wireValue,
      'result': result.wireValue,
      if (reason != null) 'reason': reason!.wireValue,
      if (isRetry != null) 'is_retry': isRetry! ? 1 : 0,
    };
  }
}

class InviteShareTappedEvent extends AnalyticsEvent {
  const InviteShareTappedEvent({required this.sourceContext});

  final String sourceContext;

  @override
  String get eventName => 'invite_share_tapped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source_context': sourceContext};
  }
}

class InviteShareResultEvent extends AnalyticsEvent {
  const InviteShareResultEvent({
    required this.channel,
    required this.result,
    this.reason,
    this.sourceContext,
    this.format,
    this.target,
  });

  final ShareChannelValue channel;
  final EventResultValue result;
  final AnalyticsReasonValue? reason;
  final String? sourceContext;
  final ShareFormatValue? format;
  final ShareTargetValue? target;

  @override
  String get eventName => 'invite_share_result';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'channel': channel.wireValue,
      'result': result.wireValue,
      if (reason != null) 'reason': reason!.wireValue,
      if (sourceContext != null) 'source_context': sourceContext!,
      if (format != null) 'format': format!.wireValue,
      if (target != null) 'target': target!.wireValue,
    };
  }
}

class OpenOnComputerShownEvent extends AnalyticsEvent {
  const OpenOnComputerShownEvent({required this.sourceContext});

  final String sourceContext;

  @override
  String get eventName => 'open_on_computer_shown';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source_context': sourceContext};
  }
}

class OpenOnComputerLinkCopiedEvent extends AnalyticsEvent {
  const OpenOnComputerLinkCopiedEvent({required this.sourceContext, required this.result});

  final String sourceContext;
  final EventResultValue result;

  @override
  String get eventName => 'open_on_computer_link_copied';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source_context': sourceContext, 'result': result.wireValue};
  }
}

class DynamicLinkCreateResultEvent extends AnalyticsEvent {
  const DynamicLinkCreateResultEvent({required this.shareType, required this.result, this.reason});

  final ShareTypeValue shareType;
  final EventResultValue result;
  final AnalyticsReasonValue? reason;

  @override
  String get eventName => 'dynamic_link_create_result';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'share_type': shareType.wireValue,
      'result': result.wireValue,
      if (reason != null) 'reason': reason!.wireValue,
    };
  }
}

class AuthLoginResultEvent extends AnalyticsEvent {
  const AuthLoginResultEvent({required this.method, required this.result, this.reason, this.sourceContext});

  final AuthMethodValue method;
  final EventResultValue result;
  final AnalyticsReasonValue? reason;
  final String? sourceContext;

  @override
  String get eventName => 'auth_login_result';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'method': method.wireValue,
      'result': result.wireValue,
      if (reason != null) 'reason': reason!.wireValue,
      if (sourceContext != null) 'source_context': sourceContext!,
    };
  }
}

class SurfaceActionTappedEvent extends AnalyticsEvent {
  const SurfaceActionTappedEvent({
    required this.surface,
    required this.action,
    required this.sourceContext,
    this.itemType,
    this.itemId,
    this.index,
    this.requestId,
    this.provider,
    this.timeToFirstOpenMs,
    this.isBoosted,
  });

  final AnalyticsSurfaceValue surface;
  final AnalyticsActionValue action;
  final String sourceContext;
  final ItemTypeValue? itemType;
  final String? itemId;
  final int? index;
  final String? requestId;
  final String? provider;
  final int? timeToFirstOpenMs;
  final bool? isBoosted;

  @override
  String get eventName => 'surface_action_tapped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'surface': surface.wireValue,
      'action': action.wireValue,
      'source_context': sourceContext,
      if (itemType != null) 'item_type': itemType!.wireValue,
      if (itemId != null) 'item_id': itemId!,
      if (index != null) 'index': index!,
      if (requestId != null) 'request_id': requestId!,
      if (provider != null) 'provider': provider!,
      if (timeToFirstOpenMs != null) 'time_to_first_open_ms': timeToFirstOpenMs!,
      if (isBoosted != null) 'is_boosted': isBoosted! ? 1 : 0,
    };
  }
}

class SurfaceContentLoadedEvent extends AnalyticsEvent {
  const SurfaceContentLoadedEvent({
    required this.surface,
    required this.result,
    required this.loadTimeMs,
    required this.sourceContext,
    this.itemCount,
    this.reason,
    this.fromCache,
    this.isStale,
    this.page,
    this.errorCode,
    this.provider,
  });

  final AnalyticsSurfaceValue surface;
  final EventResultValue result;
  final int loadTimeMs;
  final String sourceContext;
  final int? itemCount;
  final AnalyticsReasonValue? reason;
  final bool? fromCache;
  final bool? isStale;
  final int? page;
  final String? errorCode;
  final String? provider;

  @override
  String get eventName => 'surface_content_loaded';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'surface': surface.wireValue,
      'result': result.wireValue,
      'load_time_ms': loadTimeMs,
      'source_context': sourceContext,
      if (itemCount != null) 'item_count': itemCount!,
      if (reason != null) 'reason': reason!.wireValue,
      if (fromCache != null) 'from_cache': fromCache! ? 1 : 0,
      if (isStale != null) 'is_stale': isStale! ? 1 : 0,
      if (page != null) 'page': page!,
      if (errorCode != null) 'error_code': errorCode!,
      if (provider != null) 'provider': provider!,
    };
  }
}

class ScrollMilestoneReachedEvent extends AnalyticsEvent {
  const ScrollMilestoneReachedEvent({
    required this.surface,
    required this.listName,
    required this.depth,
    required this.sourceContext,
    this.itemCount,
  });

  final AnalyticsSurfaceValue surface;
  final ScrollListNameValue listName;
  final ScrollDepthPercentValue depth;
  final String sourceContext;
  final int? itemCount;

  @override
  String get eventName => 'scroll_milestone_reached';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'surface': surface.wireValue,
      'list_name': listName.wireValue,
      'depth': depth.wireValue,
      'source_context': sourceContext,
      if (itemCount != null) 'item_count': itemCount!,
    };
  }
}

class ExternalLinkOpenResultEvent extends AnalyticsEvent {
  const ExternalLinkOpenResultEvent({
    required this.surface,
    required this.destination,
    required this.result,
    this.reason,
    this.sourceContext,
  });

  final AnalyticsSurfaceValue surface;
  final LinkDestinationValue destination;
  final EventResultValue result;
  final AnalyticsReasonValue? reason;
  final String? sourceContext;

  @override
  String get eventName => 'external_link_open_result';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'surface': surface.wireValue,
      'destination': destination.wireValue,
      'result': result.wireValue,
      if (reason != null) 'reason': reason!.wireValue,
      if (sourceContext != null) 'source_context': sourceContext!,
    };
  }
}

class RevenueRecordedEvent extends AnalyticsEvent {
  const RevenueRecordedEvent({
    this.amountUsd,
    required this.source,
    this.amount,
    this.currency,
    this.productId,
    this.transactionId,
  });

  final double? amountUsd;
  final String source;
  final num? amount;
  final String? currency;
  final String? productId;
  final String? transactionId;

  @override
  String get eventName => 'revenue_recorded';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      if (amountUsd != null) 'amount_usd': amountUsd!,
      'source': source,
      if (amount != null) 'amount': amount!,
      if (currency != null) 'currency': currency!,
      if (productId != null) 'product_id': productId!,
      if (transactionId != null) 'transaction_id': transactionId!,
    };
  }
}

class OnboardingV2InterestsCompletedEvent extends AnalyticsEvent {
  const OnboardingV2InterestsCompletedEvent({required this.selectedCount});

  final int selectedCount;

  @override
  String get eventName => 'onboarding_v2_interests_completed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'selected_count': selectedCount};
  }
}

class OnboardingV2StarterPackCompletedEvent extends AnalyticsEvent {
  const OnboardingV2StarterPackCompletedEvent({required this.followedCount});

  final int followedCount;

  @override
  String get eventName => 'onboarding_v2_starter_pack_completed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'followed_count': followedCount};
  }
}

class OnboardingV2FirstWallpaperShownEvent extends AnalyticsEvent {
  const OnboardingV2FirstWallpaperShownEvent();

  @override
  String get eventName => 'onboarding_v2_first_wallpaper_shown';

  @override
  Map<String, Object?> toWireParameters() {
    return const <String, Object?>{};
  }
}

class OnboardingV2FirstWallpaperActionEvent extends AnalyticsEvent {
  const OnboardingV2FirstWallpaperActionEvent({
    required this.result,
    required this.elapsedMs,
    required this.platform,
    this.errorCode,
  });

  final BinaryResultValue result;
  final int elapsedMs;
  final String platform;
  final String? errorCode;

  @override
  String get eventName => 'onboarding_v2_first_wallpaper_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'result': result.wireValue,
      'elapsed_ms': elapsedMs,
      'platform': platform,
      if (errorCode != null) 'error_code': errorCode!,
    };
  }
}

class FirstWallpaperUsedEvent extends AnalyticsEvent {
  const FirstWallpaperUsedEvent({required this.method, this.source});

  final String method;
  final String? source;

  @override
  String get eventName => 'first_wallpaper_used';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'method': method, if (source != null) 'source': source!};
  }
}

class OnboardingV2CompletedEvent extends AnalyticsEvent {
  const OnboardingV2CompletedEvent({required this.didPurchase, required this.totalElapsedMs, this.isGuest});

  final bool didPurchase;
  final int totalElapsedMs;
  final bool? isGuest;

  @override
  String get eventName => 'onboarding_v2_completed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'did_purchase': didPurchase ? 1 : 0,
      'total_elapsed_ms': totalElapsedMs,
      if (isGuest != null) 'is_guest': isGuest! ? 1 : 0,
    };
  }
}

class TasteQuizStartedEvent extends AnalyticsEvent {
  const TasteQuizStartedEvent({required this.source, this.totalRounds});

  final TasteQuizSource source;
  final int? totalRounds;

  @override
  String get eventName => 'taste_quiz_started';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source.wireValue, if (totalRounds != null) 'total_rounds': totalRounds!};
  }
}

class TasteQuizRoundPickedEvent extends AnalyticsEvent {
  const TasteQuizRoundPickedEvent({
    required this.source,
    required this.roundIndex,
    required this.side,
    required this.wildCard,
    this.durationMs,
    this.totalRounds,
  });

  final TasteQuizSource source;
  final int roundIndex;
  final QuizSide side;
  final bool wildCard;
  final int? durationMs;
  final int? totalRounds;

  @override
  String get eventName => 'taste_quiz_round_picked';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'source': source.wireValue,
      'round_index': roundIndex,
      'side': side.wireValue,
      'wild_card': wildCard ? 1 : 0,
      if (durationMs != null) 'duration_ms': durationMs!,
      if (totalRounds != null) 'total_rounds': totalRounds!,
    };
  }
}

class TasteQuizSkippedEvent extends AnalyticsEvent {
  const TasteQuizSkippedEvent({required this.source, required this.roundIndex, this.totalRounds, this.durationMs});

  final TasteQuizSource source;
  final int roundIndex;
  final int? totalRounds;
  final int? durationMs;

  @override
  String get eventName => 'taste_quiz_skipped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'source': source.wireValue,
      'round_index': roundIndex,
      if (totalRounds != null) 'total_rounds': totalRounds!,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class TasteQuizCompletedEvent extends AnalyticsEvent {
  const TasteQuizCompletedEvent({required this.source, this.roundsCompleted, this.durationMs});

  final TasteQuizSource source;
  final int? roundsCompleted;
  final int? durationMs;

  @override
  String get eventName => 'taste_quiz_completed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'source': source.wireValue,
      if (roundsCompleted != null) 'rounds_completed': roundsCompleted!,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class TasteQuizRetakeOpenedEvent extends AnalyticsEvent {
  const TasteQuizRetakeOpenedEvent();

  @override
  String get eventName => 'taste_quiz_retake_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return const <String, Object?>{};
  }
}

class BadgeEarnedEvent extends AnalyticsEvent {
  const BadgeEarnedEvent({required this.badgeId, required this.coins, this.totalBadgesEarned});

  final String badgeId;
  final int coins;
  final int? totalBadgesEarned;

  @override
  String get eventName => 'badge_earned';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'badge_id': badgeId,
      'coins': coins,
      if (totalBadgesEarned != null) 'total_badges_earned': totalBadgesEarned!,
    };
  }
}

class AppCrashFatalEvent extends AnalyticsEvent {
  const AppCrashFatalEvent();

  @override
  String get eventName => 'app_crash_fatal';

  @override
  Map<String, Object?> toWireParameters() {
    return const <String, Object?>{};
  }
}

class AppErrorEvent extends AnalyticsEvent {
  const AppErrorEvent({required this.errorSource, this.errorType, this.screenName});

  final String errorSource;
  final String? errorType;
  final String? screenName;

  @override
  String get eventName => 'app_error';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'error_source': errorSource,
      if (errorType != null) 'error_type': errorType!,
      if (screenName != null) 'screen_name': screenName!,
    };
  }
}

class QuickTileAddRequestedEvent extends AnalyticsEvent {
  const QuickTileAddRequestedEvent({required this.tile, required this.result});

  final String tile;
  final String result;

  @override
  String get eventName => 'quick_tile_add_requested';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'tile': tile, 'result': result};
  }
}

class WidgetTappedEvent extends AnalyticsEvent {
  const WidgetTappedEvent({required this.kind});

  final WidgetKindValue kind;

  @override
  String get eventName => 'widget_tapped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'kind': kind.wireValue};
  }
}

class WidgetGuideOpenedEvent extends AnalyticsEvent {
  const WidgetGuideOpenedEvent({required this.source});

  final WidgetGuideSourceValue source;

  @override
  String get eventName => 'widget_guide_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source.wireValue};
  }
}

class GuestFavouritesMergedEvent extends AnalyticsEvent {
  const GuestFavouritesMergedEvent({required this.count});

  final int count;

  @override
  String get eventName => 'guest_favourites_merged';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'count': count};
  }
}

class FavouriteSavedAsGuestEvent extends AnalyticsEvent {
  const FavouriteSavedAsGuestEvent();

  @override
  String get eventName => 'favourite_saved_as_guest';

  @override
  Map<String, Object?> toWireParameters() {
    return const <String, Object?>{};
  }
}

class StreakRescueOfferedEvent extends AnalyticsEvent {
  const StreakRescueOfferedEvent({required this.streakCount, this.surface, this.cost, this.balance, this.canAfford});

  final int streakCount;
  final String? surface;
  final int? cost;
  final int? balance;
  final bool? canAfford;

  @override
  String get eventName => 'streak_rescue_offered';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'streak_count': streakCount,
      if (surface != null) 'surface': surface!,
      if (cost != null) 'cost': cost!,
      if (balance != null) 'balance': balance!,
      if (canAfford != null) 'can_afford': canAfford! ? 1 : 0,
    };
  }
}

class StreakRescueUsedEvent extends AnalyticsEvent {
  const StreakRescueUsedEvent({required this.result, this.reason, this.streakCount, this.durationMs});

  final String result;
  final String? reason;
  final int? streakCount;
  final int? durationMs;

  @override
  String get eventName => 'streak_rescue_used';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'result': result,
      if (reason != null) 'reason': reason!,
      if (streakCount != null) 'streak_count': streakCount!,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class CoinHistoryOpenedEvent extends AnalyticsEvent {
  const CoinHistoryOpenedEvent({this.cachedCount, this.balance});

  final int? cachedCount;
  final int? balance;

  @override
  String get eventName => 'coin_history_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      if (cachedCount != null) 'cached_count': cachedCount!,
      if (balance != null) 'balance': balance!,
    };
  }
}

class CoinPackViewedEvent extends AnalyticsEvent {
  const CoinPackViewedEvent({
    required this.source,
    required this.packCount,
    this.loadFailed,
    this.loadDurationMs,
    this.balance,
  });

  final String source;
  final int packCount;
  final bool? loadFailed;
  final int? loadDurationMs;
  final int? balance;

  @override
  String get eventName => 'coin_pack_viewed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'source': source,
      'pack_count': packCount,
      if (loadFailed != null) 'load_failed': loadFailed! ? 1 : 0,
      if (loadDurationMs != null) 'load_duration_ms': loadDurationMs!,
      if (balance != null) 'balance': balance!,
    };
  }
}

class CoinPackPurchaseStartedEvent extends AnalyticsEvent {
  const CoinPackPurchaseStartedEvent({
    required this.pack,
    required this.source,
    this.coins,
    this.bonusPercent,
    this.price,
  });

  final String pack;
  final String source;
  final int? coins;
  final int? bonusPercent;
  final String? price;

  @override
  String get eventName => 'coin_pack_purchase_started';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'pack': pack,
      'source': source,
      if (coins != null) 'coins': coins!,
      if (bonusPercent != null) 'bonus_percent': bonusPercent!,
      if (price != null) 'price': price!,
    };
  }
}

class CoinPackPurchasedEvent extends AnalyticsEvent {
  const CoinPackPurchasedEvent({
    required this.pack,
    required this.outcome,
    required this.source,
    this.failureReason,
    this.durationMs,
    this.coins,
  });

  final String pack;
  final CoinPackOutcomeValue outcome;
  final String source;
  final String? failureReason;
  final int? durationMs;
  final int? coins;

  @override
  String get eventName => 'coin_pack_purchased';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'pack': pack,
      'outcome': outcome.wireValue,
      'source': source,
      if (failureReason != null) 'failure_reason': failureReason!,
      if (durationMs != null) 'duration_ms': durationMs!,
      if (coins != null) 'coins': coins!,
    };
  }
}

class PushOpenedEvent extends AnalyticsEvent {
  const PushOpenedEvent({required this.kind});

  final PushKindValue kind;

  @override
  String get eventName => 'push_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'kind': kind.wireValue};
  }
}

class ReportProblemOpenedEvent extends AnalyticsEvent {
  const ReportProblemOpenedEvent({required this.source, required this.trigger});

  final String source;
  final String trigger;

  @override
  String get eventName => 'report_problem_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source, 'trigger': trigger};
  }
}

class ReportProblemSharedEvent extends AnalyticsEvent {
  const ReportProblemSharedEvent({
    required this.result,
    this.topic,
    required this.hasScreenshot,
    required this.trigger,
  });

  final String result;
  final String? topic;
  final bool hasScreenshot;
  final String trigger;

  @override
  String get eventName => 'report_problem_shared';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'result': result,
      if (topic != null) 'topic': topic!,
      'has_screenshot': hasScreenshot ? 1 : 0,
      'trigger': trigger,
    };
  }
}

class ReportProblemSentEvent extends AnalyticsEvent {
  const ReportProblemSentEvent({
    required this.result,
    required this.topic,
    required this.hasScreenshot,
    required this.trigger,
  });

  final String result;
  final String topic;
  final bool hasScreenshot;
  final String trigger;

  @override
  String get eventName => 'report_problem_sent';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'result': result,
      'topic': topic,
      'has_screenshot': hasScreenshot ? 1 : 0,
      'trigger': trigger,
    };
  }
}

class RatePromptShownEvent extends AnalyticsEvent {
  const RatePromptShownEvent({required this.trigger, this.sessionNumber});

  final String trigger;
  final int? sessionNumber;

  @override
  String get eventName => 'rate_prompt_shown';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'trigger': trigger, if (sessionNumber != null) 'session_number': sessionNumber!};
  }
}

class RatePromptResultEvent extends AnalyticsEvent {
  const RatePromptResultEvent({required this.result});

  final String result;

  @override
  String get eventName => 'rate_prompt_result';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'result': result};
  }
}

class SettingsRowTappedEvent extends AnalyticsEvent {
  const SettingsRowTappedEvent({required this.row});

  final String row;

  @override
  String get eventName => 'settings_row_tapped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'row': row};
  }
}

class DataSaverToggledEvent extends AnalyticsEvent {
  const DataSaverToggledEvent({required this.value});

  final bool value;

  @override
  String get eventName => 'data_saver_toggled';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'value': value ? 1 : 0};
  }
}

class AdJourneyEvent extends AnalyticsEvent {
  const AdJourneyEvent({
    required this.placement,
    required this.watchId,
    required this.format,
    required this.outcome,
    this.paidValueMicros,
    this.currency,
    this.precision,
  });

  final String placement;
  final String watchId;
  final String format;
  final String outcome;
  final double? paidValueMicros;
  final String? currency;
  final String? precision;

  @override
  String get eventName => 'ad_journey';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'placement': placement,
      'watch_id': watchId,
      'format': format,
      'outcome': outcome,
      if (paidValueMicros != null) 'paid_value_micros': paidValueMicros!,
      if (currency != null) 'currency': currency!,
      if (precision != null) 'precision': precision!,
    };
  }
}

class AdLoadResultEvent extends AnalyticsEvent {
  const AdLoadResultEvent({
    required this.result,
    this.reason,
    this.placement,
    this.sourceTag,
    this.durationMs,
    this.errorCode,
  });

  final String result;
  final String? reason;
  final String? placement;
  final String? sourceTag;
  final int? durationMs;
  final String? errorCode;

  @override
  String get eventName => 'ad_load_result';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'result': result,
      if (reason != null) 'reason': reason!,
      if (placement != null) 'placement': placement!,
      if (sourceTag != null) 'source_tag': sourceTag!,
      if (durationMs != null) 'duration_ms': durationMs!,
      if (errorCode != null) 'error_code': errorCode!,
    };
  }
}

class AdShowResultEvent extends AnalyticsEvent {
  const AdShowResultEvent({
    required this.result,
    this.reason,
    this.placement,
    this.sourceTag,
    this.durationMs,
    this.errorCode,
  });

  final String result;
  final String? reason;
  final String? placement;
  final String? sourceTag;
  final int? durationMs;
  final String? errorCode;

  @override
  String get eventName => 'ad_show_result';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'result': result,
      if (reason != null) 'reason': reason!,
      if (placement != null) 'placement': placement!,
      if (sourceTag != null) 'source_tag': sourceTag!,
      if (durationMs != null) 'duration_ms': durationMs!,
      if (errorCode != null) 'error_code': errorCode!,
    };
  }
}

class AdConsentResultEvent extends AnalyticsEvent {
  const AdConsentResultEvent({required this.status});

  final String status;

  @override
  String get eventName => 'ad_consent_result';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'status': status};
  }
}

class MetaAttributionGateEvent extends AnalyticsEvent {
  const MetaAttributionGateEvent({required this.gate, this.ump});

  final String gate;
  final String? ump;

  @override
  String get eventName => 'meta_attribution_gate';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'gate': gate, if (ump != null) 'ump': ump!};
  }
}

class DownloadAttemptEvent extends AnalyticsEvent {
  const DownloadAttemptEvent({
    this.requestId,
    required this.source,
    required this.premium,
    this.operationId,
    this.itemId,
    this.provider,
  });

  final String? requestId;
  final String source;
  final bool premium;
  final String? operationId;
  final String? itemId;
  final String? provider;

  @override
  String get eventName => 'download_attempt';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      if (requestId != null) 'request_id': requestId!,
      'source': source,
      'premium': premium ? 1 : 0,
      if (operationId != null) 'operation_id': operationId!,
      if (itemId != null) 'item_id': itemId!,
      if (provider != null) 'provider': provider!,
    };
  }
}

class DownloadResultEvent extends AnalyticsEvent {
  const DownloadResultEvent({
    this.requestId,
    required this.result,
    this.reason,
    required this.stage,
    this.operationId,
    this.itemId,
    this.provider,
    this.source,
  });

  final String? requestId;
  final String result;
  final String? reason;
  final String stage;
  final String? operationId;
  final String? itemId;
  final String? provider;
  final String? source;

  @override
  String get eventName => 'download_result';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      if (requestId != null) 'request_id': requestId!,
      'result': result,
      if (reason != null) 'reason': reason!,
      'stage': stage,
      if (operationId != null) 'operation_id': operationId!,
      if (itemId != null) 'item_id': itemId!,
      if (provider != null) 'provider': provider!,
      if (source != null) 'source': source!,
    };
  }
}

class UploadMetadataSubmittedEvent extends AnalyticsEvent {
  const UploadMetadataSubmittedEvent({required this.hasTitle, required this.tagCount, required this.category});

  final bool hasTitle;
  final int tagCount;
  final String category;

  @override
  String get eventName => 'upload_metadata_submitted';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'has_title': hasTitle ? 1 : 0, 'tag_count': tagCount, 'category': category};
  }
}

class WallPendingEditedEvent extends AnalyticsEvent {
  const WallPendingEditedEvent({required this.assetId, required this.fields});

  final String assetId;
  final List<String> fields;

  @override
  String get eventName => 'wall_pending_edited';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'asset_id': assetId, 'fields': fields};
  }
}

class WallReleaseScheduledEvent extends AnalyticsEvent {
  const WallReleaseScheduledEvent({required this.hoursAhead, required this.resubmission});

  final int hoursAhead;
  final bool resubmission;

  @override
  String get eventName => 'wall_release_scheduled';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'hours_ahead': hoursAhead, 'resubmission': resubmission ? 1 : 0};
  }
}

class WallReleaseChangedEvent extends AnalyticsEvent {
  const WallReleaseChangedEvent({required this.assetId, required this.cleared, required this.hoursAhead});

  final String assetId;
  final bool cleared;
  final int hoursAhead;

  @override
  String get eventName => 'wall_release_changed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'asset_id': assetId, 'cleared': cleared ? 1 : 0, 'hours_ahead': hoursAhead};
  }
}

class WallsReleasedEvent extends AnalyticsEvent {
  const WallsReleasedEvent({required this.wallCount});

  final int wallCount;

  @override
  String get eventName => 'walls_released';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'wall_count': wallCount};
  }
}

class WallApprovedMetadataEditedEvent extends AnalyticsEvent {
  const WallApprovedMetadataEditedEvent({required this.assetId, required this.fields});

  final String assetId;
  final List<String> fields;

  @override
  String get eventName => 'wall_approved_metadata_edited';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'asset_id': assetId, 'fields': fields};
  }
}

class RelationListPageLoadedEvent extends AnalyticsEvent {
  const RelationListPageLoadedEvent({required this.kind, required this.pageIndex});

  final UserRelationKind kind;
  final int pageIndex;

  @override
  String get eventName => 'relation_list_page_loaded';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'kind': kind.wireValue, 'page_index': pageIndex};
  }
}

class FollowResultEvent extends AnalyticsEvent {
  const FollowResultEvent({required this.action, required this.result, this.creatorId, this.source});

  final String action;
  final String result;
  final String? creatorId;
  final String? source;

  @override
  String get eventName => 'follow_result';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      'result': result,
      if (creatorId != null) 'creator_id': creatorId!,
      if (source != null) 'source': source!,
    };
  }
}

class UploadStageEvent extends AnalyticsEvent {
  const UploadStageEvent({required this.stage});

  final String stage;

  @override
  String get eventName => 'upload_stage';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'stage': stage};
  }
}

class UploadFailedEvent extends AnalyticsEvent {
  const UploadFailedEvent({required this.reason, this.liveErrorCode});

  final String reason;
  final String? liveErrorCode;

  @override
  String get eventName => 'upload_failed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'reason': reason, if (liveErrorCode != null) 'live_error_code': liveErrorCode!};
  }
}

class OnboardingStartedEvent extends AnalyticsEvent {
  const OnboardingStartedEvent();

  @override
  String get eventName => 'onboarding_started';

  @override
  Map<String, Object?> toWireParameters() {
    return const <String, Object?>{};
  }
}

class TermsAcceptedEvent extends AnalyticsEvent {
  const TermsAcceptedEvent();

  @override
  String get eventName => 'terms_accepted';

  @override
  Map<String, Object?> toWireParameters() {
    return const <String, Object?>{};
  }
}

class BrowseAsGuestTappedEvent extends AnalyticsEvent {
  const BrowseAsGuestTappedEvent();

  @override
  String get eventName => 'browse_as_guest_tapped';

  @override
  Map<String, Object?> toWireParameters() {
    return const <String, Object?>{};
  }
}

class OnboardingStepCompletedEvent extends AnalyticsEvent {
  const OnboardingStepCompletedEvent({required this.step, this.stepIndex, this.durationMs, this.action});

  final String step;
  final int? stepIndex;
  final int? durationMs;
  final OnboardingStepActionValue? action;

  @override
  String get eventName => 'onboarding_step_completed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'step': step,
      if (stepIndex != null) 'step_index': stepIndex!,
      if (durationMs != null) 'duration_ms': durationMs!,
      if (action != null) 'action': action!.wireValue,
    };
  }
}

class FolderCreatedEvent extends AnalyticsEvent {
  const FolderCreatedEvent({required this.source, required this.withWall});

  final String source;
  final bool withWall;

  @override
  String get eventName => 'folder_created';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source, 'with_wall': withWall ? 1 : 0};
  }
}

class WallSavedToFolderEvent extends AnalyticsEvent {
  const WallSavedToFolderEvent({required this.wallId, required this.provider, required this.folderCount});

  final String wallId;
  final String provider;
  final int folderCount;

  @override
  String get eventName => 'wall_saved_to_folder';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'wall_id': wallId, 'provider': provider, 'folder_count': folderCount};
  }
}

class FolderOpenedEvent extends AnalyticsEvent {
  const FolderOpenedEvent({required this.source, required this.itemCount});

  final String source;
  final int itemCount;

  @override
  String get eventName => 'folder_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source, 'item_count': itemCount};
  }
}

class FolderSectionCreatedEvent extends AnalyticsEvent {
  const FolderSectionCreatedEvent({required this.source, required this.sectionCount});

  final String source;
  final int sectionCount;

  @override
  String get eventName => 'folder_section_created';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source, 'section_count': sectionCount};
  }
}

class FolderSectionRenamedEvent extends AnalyticsEvent {
  const FolderSectionRenamedEvent({required this.sectionCount});

  final int sectionCount;

  @override
  String get eventName => 'folder_section_renamed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'section_count': sectionCount};
  }
}

class FolderSectionDeletedEvent extends AnalyticsEvent {
  const FolderSectionDeletedEvent({required this.wallCount});

  final int wallCount;

  @override
  String get eventName => 'folder_section_deleted';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'wall_count': wallCount};
  }
}

class FolderWallMovedEvent extends AnalyticsEvent {
  const FolderWallMovedEvent({required this.method, required this.wallCount});

  final String method;
  final int wallCount;

  @override
  String get eventName => 'folder_wall_moved';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'method': method, 'wall_count': wallCount};
  }
}

class FolderSectionSuggestionsShownEvent extends AnalyticsEvent {
  const FolderSectionSuggestionsShownEvent({required this.kind, required this.groupCount});

  final String kind;
  final int groupCount;

  @override
  String get eventName => 'folder_section_suggestions_shown';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'kind': kind, 'group_count': groupCount};
  }
}

class FolderSectionSuggestionsAcceptedEvent extends AnalyticsEvent {
  const FolderSectionSuggestionsAcceptedEvent({required this.count, required this.offered, required this.kind});

  final int count;
  final int offered;
  final String kind;

  @override
  String get eventName => 'folder_section_suggestions_accepted';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'count': count, 'offered': offered, 'kind': kind};
  }
}

class SmartFolderCreatedEvent extends AnalyticsEvent {
  const SmartFolderCreatedEvent({required this.ruleKinds, required this.ruleCount, required this.matchCount});

  final List<String> ruleKinds;
  final int ruleCount;
  final int matchCount;

  @override
  String get eventName => 'smart_folder_created';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'rule_kinds': ruleKinds, 'rule_count': ruleCount, 'match_count': matchCount};
  }
}

class SmartFolderRulesEditedEvent extends AnalyticsEvent {
  const SmartFolderRulesEditedEvent({required this.ruleKinds, required this.ruleCount, required this.matchCount});

  final List<String> ruleKinds;
  final int ruleCount;
  final int matchCount;

  @override
  String get eventName => 'smart_folder_rules_edited';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'rule_kinds': ruleKinds, 'rule_count': ruleCount, 'match_count': matchCount};
  }
}

class SmartFolderOpenedEvent extends AnalyticsEvent {
  const SmartFolderOpenedEvent({required this.ruleKinds, required this.itemCount});

  final List<String> ruleKinds;
  final int itemCount;

  @override
  String get eventName => 'smart_folder_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'rule_kinds': ruleKinds, 'item_count': itemCount};
  }
}

class SmartFolderMadePublicEvent extends AnalyticsEvent {
  const SmartFolderMadePublicEvent({required this.ruleKinds});

  final List<String> ruleKinds;

  @override
  String get eventName => 'smart_folder_made_public';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'rule_kinds': ruleKinds};
  }
}

class FolderVisibilityChangedEvent extends AnalyticsEvent {
  const FolderVisibilityChangedEvent({required this.isPublic, required this.source});

  final bool isPublic;
  final String source;

  @override
  String get eventName => 'folder_visibility_changed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'is_public': isPublic ? 1 : 0, 'source': source};
  }
}

class PublicFolderViewedEvent extends AnalyticsEvent {
  const PublicFolderViewedEvent({required this.source, required this.itemCount});

  final String source;
  final int itemCount;

  @override
  String get eventName => 'public_folder_viewed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source, 'item_count': itemCount};
  }
}

class FolderFollowChangedEvent extends AnalyticsEvent {
  const FolderFollowChangedEvent({required this.following, required this.source});

  final bool following;
  final String source;

  @override
  String get eventName => 'folder_follow_changed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'following': following ? 1 : 0, 'source': source};
  }
}

class FolderDiscoverOpenedEvent extends AnalyticsEvent {
  const FolderDiscoverOpenedEvent({required this.tab, required this.source});

  final String tab;
  final String source;

  @override
  String get eventName => 'folder_discover_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'tab': tab, 'source': source};
  }
}

class FolderDiscoverFollowedEvent extends AnalyticsEvent {
  const FolderDiscoverFollowedEvent({required this.tab});

  final String tab;

  @override
  String get eventName => 'folder_discover_followed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'tab': tab};
  }
}

class FolderReportedEvent extends AnalyticsEvent {
  const FolderReportedEvent({required this.source});

  final String source;

  @override
  String get eventName => 'folder_reported';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source};
  }
}

class FolderSharedEvent extends AnalyticsEvent {
  const FolderSharedEvent({required this.source});

  final String source;

  @override
  String get eventName => 'folder_shared';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source};
  }
}

class FolderInviteCreatedEvent extends AnalyticsEvent {
  const FolderInviteCreatedEvent({required this.source});

  final String source;

  @override
  String get eventName => 'folder_invite_created';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source};
  }
}

class FolderJoinedEvent extends AnalyticsEvent {
  const FolderJoinedEvent({required this.source});

  final String source;

  @override
  String get eventName => 'folder_joined';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source};
  }
}

class FolderJoinRefusedEvent extends AnalyticsEvent {
  const FolderJoinRefusedEvent({required this.reason});

  final String reason;

  @override
  String get eventName => 'folder_join_refused';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'reason': reason};
  }
}

class FolderMemberRemovedEvent extends AnalyticsEvent {
  const FolderMemberRemovedEvent({required this.memberCount});

  final int memberCount;

  @override
  String get eventName => 'folder_member_removed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'member_count': memberCount};
  }
}

class FolderMemberLeftEvent extends AnalyticsEvent {
  const FolderMemberLeftEvent({required this.memberCount});

  final int memberCount;

  @override
  String get eventName => 'folder_member_left';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'member_count': memberCount};
  }
}

class FolderPushOpenedEvent extends AnalyticsEvent {
  const FolderPushOpenedEvent({required this.folderCount});

  final int folderCount;

  @override
  String get eventName => 'folder_push_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'folder_count': folderCount};
  }
}

class TopicFollowedEvent extends AnalyticsEvent {
  const TopicFollowedEvent({required this.kind, required this.topicId, this.source, this.followedCount});

  final String kind;
  final String topicId;
  final TopicFollowSourceValue? source;
  final int? followedCount;

  @override
  String get eventName => 'topic_followed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'kind': kind,
      'topic_id': topicId,
      if (source != null) 'source': source!.wireValue,
      if (followedCount != null) 'followed_count': followedCount!,
    };
  }
}

class TopicUnfollowedEvent extends AnalyticsEvent {
  const TopicUnfollowedEvent({required this.kind, required this.topicId, this.source, this.followedCount});

  final String kind;
  final String topicId;
  final TopicFollowSourceValue? source;
  final int? followedCount;

  @override
  String get eventName => 'topic_unfollowed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'kind': kind,
      'topic_id': topicId,
      if (source != null) 'source': source!.wireValue,
      if (followedCount != null) 'followed_count': followedCount!,
    };
  }
}

class TopicPushOpenedEvent extends AnalyticsEvent {
  const TopicPushOpenedEvent({required this.topicCount});

  final int topicCount;

  @override
  String get eventName => 'topic_push_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'topic_count': topicCount};
  }
}

class FolderSaveStartedEvent extends AnalyticsEvent {
  const FolderSaveStartedEvent({required this.wallCount, required this.coinCost, required this.pro});

  final int wallCount;
  final int coinCost;
  final bool pro;

  @override
  String get eventName => 'folder_save_started';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'wall_count': wallCount, 'coin_cost': coinCost, 'pro': pro ? 1 : 0};
  }
}

class FolderSaveFinishedEvent extends AnalyticsEvent {
  const FolderSaveFinishedEvent({required this.saved, required this.skipped, required this.failed});

  final int saved;
  final int skipped;
  final int failed;

  @override
  String get eventName => 'folder_save_finished';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'saved': saved, 'skipped': skipped, 'failed': failed};
  }
}

class FolderSaveCancelledEvent extends AnalyticsEvent {
  const FolderSaveCancelledEvent({required this.saved, required this.notSaved});

  final int saved;
  final int notSaved;

  @override
  String get eventName => 'folder_save_cancelled';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'saved': saved, 'not_saved': notSaved};
  }
}

class MoodChipTappedEvent extends AnalyticsEvent {
  const MoodChipTappedEvent({required this.moodId, required this.position});

  final String moodId;
  final int position;

  @override
  String get eventName => 'mood_chip_tapped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'mood_id': moodId, 'position': position};
  }
}

class DuoPreviewOpenedEvent extends AnalyticsEvent {
  const DuoPreviewOpenedEvent({required this.contentId, required this.source, required this.presetId});

  final String contentId;
  final String source;
  final String presetId;

  @override
  String get eventName => 'duo_preview_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'content_id': contentId, 'source': source, 'preset_id': presetId};
  }
}

class DuoFoldToggledEvent extends AnalyticsEvent {
  const DuoFoldToggledEvent({required this.contentId, required this.unfolded});

  final String contentId;
  final bool unfolded;

  @override
  String get eventName => 'duo_fold_toggled';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'content_id': contentId, 'unfolded': unfolded ? 1 : 0};
  }
}

class DuoAiGeneratedEvent extends AnalyticsEvent {
  const DuoAiGeneratedEvent({required this.generationId, required this.qualityTier});

  final String generationId;
  final String qualityTier;

  @override
  String get eventName => 'duo_ai_generated';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'generation_id': generationId, 'quality_tier': qualityTier};
  }
}

class DuoShareCardMadeEvent extends AnalyticsEvent {
  const DuoShareCardMadeEvent({required this.contentId});

  final String contentId;

  @override
  String get eventName => 'duo_share_card_made';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'content_id': contentId};
  }
}

class DuoRowOpenedEvent extends AnalyticsEvent {
  const DuoRowOpenedEvent({required this.source});

  final String source;

  @override
  String get eventName => 'duo_row_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source};
  }
}

class MoodRowSeenEvent extends AnalyticsEvent {
  const MoodRowSeenEvent({required this.moodId, required this.slot});

  final String moodId;
  final int slot;

  @override
  String get eventName => 'mood_row_seen';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'mood_id': moodId, 'slot': slot};
  }
}

class MoodPageOpenedEvent extends AnalyticsEvent {
  const MoodPageOpenedEvent({required this.moodId, required this.source});

  final String moodId;
  final String source;

  @override
  String get eventName => 'mood_page_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'mood_id': moodId, 'source': source};
  }
}

class GalleryOpenedEvent extends AnalyticsEvent {
  const GalleryOpenedEvent({required this.source, required this.wallCount});

  final String source;
  final int wallCount;

  @override
  String get eventName => 'gallery_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source, 'wall_count': wallCount};
  }
}

class LibraryTabViewedEvent extends AnalyticsEvent {
  const LibraryTabViewedEvent({required this.tab, this.previousTab, this.previousDwellMs});

  final String tab;
  final String? previousTab;
  final int? previousDwellMs;

  @override
  String get eventName => 'library_tab_viewed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'tab': tab,
      if (previousTab != null) 'previous_tab': previousTab!,
      if (previousDwellMs != null) 'previous_dwell_ms': previousDwellMs!,
    };
  }
}

class LibraryHistorySetAgainEvent extends AnalyticsEvent {
  const LibraryHistorySetAgainEvent({
    required this.provider,
    required this.target,
    this.itemId,
    this.position,
    this.triggeredBy,
  });

  final String provider;
  final String target;
  final String? itemId;
  final int? position;
  final String? triggeredBy;

  @override
  String get eventName => 'library_history_set_again';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'provider': provider,
      'target': target,
      if (itemId != null) 'item_id': itemId!,
      if (position != null) 'position': position!,
      if (triggeredBy != null) 'triggered_by': triggeredBy!,
    };
  }
}

class LibraryHistoryClearedEvent extends AnalyticsEvent {
  const LibraryHistoryClearedEvent({required this.count});

  final int count;

  @override
  String get eventName => 'library_history_cleared';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'count': count};
  }
}

class RecentlyViewedClearedEvent extends AnalyticsEvent {
  const RecentlyViewedClearedEvent({required this.count});

  final int count;

  @override
  String get eventName => 'recently_viewed_cleared';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'count': count};
  }
}

class ViewingHistoryToggledEvent extends AnalyticsEvent {
  const ViewingHistoryToggledEvent({required this.value});

  final bool value;

  @override
  String get eventName => 'viewing_history_toggled';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'value': value ? 1 : 0};
  }
}

class HistoryRestoredEvent extends AnalyticsEvent {
  const HistoryRestoredEvent({required this.countBucket});

  final String countBucket;

  @override
  String get eventName => 'history_restored';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'count_bucket': countBucket};
  }
}

class PickUpRowSeenEvent extends AnalyticsEvent {
  const PickUpRowSeenEvent({required this.count});

  final int count;

  @override
  String get eventName => 'pick_up_row_seen';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'count': count};
  }
}

class PickUpTileOpenedEvent extends AnalyticsEvent {
  const PickUpTileOpenedEvent({required this.provider, required this.position, this.itemId, this.rowCount});

  final String provider;
  final int position;
  final String? itemId;
  final int? rowCount;

  @override
  String get eventName => 'pick_up_tile_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'provider': provider,
      'position': position,
      if (itemId != null) 'item_id': itemId!,
      if (rowCount != null) 'row_count': rowCount!,
    };
  }
}

class FavouritesExportedEvent extends AnalyticsEvent {
  const FavouritesExportedEvent({required this.count});

  final int count;

  @override
  String get eventName => 'favourites_exported';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'count': count};
  }
}

class SetWallUndoneEvent extends AnalyticsEvent {
  const SetWallUndoneEvent({required this.wallpaperTarget, required this.result});

  final WallpaperTarget wallpaperTarget;
  final BinaryResultValue result;

  @override
  String get eventName => 'set_wall_undone';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'wallpaper_target': wallpaperTarget.wireValue, 'result': result.wireValue};
  }
}

class SetWallPairEvent extends AnalyticsEvent {
  const SetWallPairEvent({required this.homeSource, required this.lockSource, required this.result});

  final String homeSource;
  final String lockSource;
  final String result;

  @override
  String get eventName => 'set_wall_pair';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'home_source': homeSource, 'lock_source': lockSource, 'result': result};
  }
}

class WallpaperPositionOpenedEvent extends AnalyticsEvent {
  const WallpaperPositionOpenedEvent({required this.source});

  final String source;

  @override
  String get eventName => 'wallpaper_position_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source};
  }
}

class WallpaperPlacementAppliedEvent extends AnalyticsEvent {
  const WallpaperPlacementAppliedEvent({
    required this.fit,
    required this.zoomed,
    required this.dimBucket,
    required this.wallpaperTarget,
    required this.result,
  });

  final String fit;
  final bool zoomed;
  final int dimBucket;
  final WallpaperTarget wallpaperTarget;
  final BinaryResultValue result;

  @override
  String get eventName => 'wallpaper_placement_applied';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'fit': fit,
      'zoomed': zoomed ? 1 : 0,
      'dim_bucket': dimBucket,
      'wallpaper_target': wallpaperTarget.wireValue,
      'result': result.wireValue,
    };
  }
}

class AccentMatchedFromWallEvent extends AnalyticsEvent {
  const AccentMatchedFromWallEvent();

  @override
  String get eventName => 'accent_matched_from_wall';

  @override
  Map<String, Object?> toWireParameters() {
    return const <String, Object?>{};
  }
}

class LiveWallpaperAppliedEvent extends AnalyticsEvent {
  const LiveWallpaperAppliedEvent({
    required this.style,
    required this.result,
    this.target,
    required this.perScreen,
    required this.fallback,
    this.errorCode,
    this.durationMs,
  });

  final LiveWallpaperStyleValue style;
  final String result;
  final WallpaperTarget? target;
  final bool perScreen;
  final bool fallback;
  final String? errorCode;
  final int? durationMs;

  @override
  String get eventName => 'live_wallpaper_applied';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'style': style.wireValue,
      'result': result,
      if (target != null) 'target': target!.wireValue,
      'per_screen': perScreen ? 1 : 0,
      'fallback': fallback ? 1 : 0,
      if (errorCode != null) 'error_code': errorCode!,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class LivePhotoExportStartedEvent extends AnalyticsEvent {
  const LivePhotoExportStartedEvent({required this.style, this.wallId});

  final LiveWallpaperStyleValue style;
  final String? wallId;

  @override
  String get eventName => 'live_photo_export_started';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'style': style.wireValue, if (wallId != null) 'wall_id': wallId!};
  }
}

class LivePhotoExportDoneEvent extends AnalyticsEvent {
  const LivePhotoExportDoneEvent({required this.style, required this.durationMs, this.wallId, this.verifiedLive});

  final LiveWallpaperStyleValue style;
  final int durationMs;
  final String? wallId;
  final bool? verifiedLive;

  @override
  String get eventName => 'live_photo_export_done';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'style': style.wireValue,
      'duration_ms': durationMs,
      if (wallId != null) 'wall_id': wallId!,
      if (verifiedLive != null) 'verified_live': verifiedLive! ? 1 : 0,
    };
  }
}

class LivePhotoExportFailedEvent extends AnalyticsEvent {
  const LivePhotoExportFailedEvent({required this.style, required this.reason, this.durationMs, this.wallId});

  final LiveWallpaperStyleValue style;
  final String reason;
  final int? durationMs;
  final String? wallId;

  @override
  String get eventName => 'live_photo_export_failed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'style': style.wireValue,
      'reason': reason,
      if (durationMs != null) 'duration_ms': durationMs!,
      if (wallId != null) 'wall_id': wallId!,
    };
  }
}

class LivePhotoExportCancelledEvent extends AnalyticsEvent {
  const LivePhotoExportCancelledEvent({required this.style, this.elapsedMs, this.stage, this.progressPercent});

  final LiveWallpaperStyleValue style;
  final int? elapsedMs;
  final String? stage;
  final int? progressPercent;

  @override
  String get eventName => 'live_photo_export_cancelled';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'style': style.wireValue,
      if (elapsedMs != null) 'elapsed_ms': elapsedMs!,
      if (stage != null) 'stage': stage!,
      if (progressPercent != null) 'progress_percent': progressPercent!,
    };
  }
}

class LivePhotoGuideOpenedEvent extends AnalyticsEvent {
  const LivePhotoGuideOpenedEvent();

  @override
  String get eventName => 'live_photo_guide_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return const <String, Object?>{};
  }
}

class LiveWallUploadStartedEvent extends AnalyticsEvent {
  const LiveWallUploadStartedEvent();

  @override
  String get eventName => 'live_wall_upload_started';

  @override
  Map<String, Object?> toWireParameters() {
    return const <String, Object?>{};
  }
}

class LiveWallSubmittedEvent extends AnalyticsEvent {
  const LiveWallSubmittedEvent({required this.durationMs});

  final int durationMs;

  @override
  String get eventName => 'live_wall_submitted';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'duration_ms': durationMs};
  }
}

class LiveWallPreviewPlayedEvent extends AnalyticsEvent {
  const LiveWallPreviewPlayedEvent({required this.surface});

  final String surface;

  @override
  String get eventName => 'live_wall_preview_played';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'surface': surface};
  }
}

class LiveWallSetEvent extends AnalyticsEvent {
  const LiveWallSetEvent({required this.platform, required this.action, required this.result});

  final String platform;
  final String action;
  final String result;

  @override
  String get eventName => 'live_wall_set';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'platform': platform, 'action': action, 'result': result};
  }
}

class AutoRotateRunResultEvent extends AnalyticsEvent {
  const AutoRotateRunResultEvent({required this.result, this.durationMs, this.trigger, this.errorCode});

  final BinaryResultValue result;
  final int? durationMs;
  final String? trigger;
  final String? errorCode;

  @override
  String get eventName => 'auto_rotate_run_result';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'result': result.wireValue,
      if (durationMs != null) 'duration_ms': durationMs!,
      if (trigger != null) 'trigger': trigger!,
      if (errorCode != null) 'error_code': errorCode!,
    };
  }
}

class SpinWheelSpunEvent extends AnalyticsEvent {
  const SpinWheelSpunEvent({
    required this.free,
    required this.cost,
    required this.segment,
    required this.prize,
    required this.coins,
    required this.xp,
  });

  final bool free;
  final int cost;
  final int segment;
  final String prize;
  final int coins;
  final int xp;

  @override
  String get eventName => 'spin_wheel_spun';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'free': free ? 1 : 0,
      'cost': cost,
      'segment': segment,
      'prize': prize,
      'coins': coins,
      'xp': xp,
    };
  }
}

class DailyChestOpenedEvent extends AnalyticsEvent {
  const DailyChestOpenedEvent({
    required this.free,
    required this.cost,
    required this.slot,
    required this.prize,
    required this.tier,
    required this.coins,
    required this.xp,
    required this.doubled,
  });

  final bool free;
  final int cost;
  final int slot;
  final String prize;
  final String tier;
  final int coins;
  final int xp;
  final bool doubled;

  @override
  String get eventName => 'daily_chest_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'free': free ? 1 : 0,
      'cost': cost,
      'slot': slot,
      'prize': prize,
      'tier': tier,
      'coins': coins,
      'xp': xp,
      'doubled': doubled ? 1 : 0,
    };
  }
}

class QuestProgressedEvent extends AnalyticsEvent {
  const QuestProgressedEvent({
    required this.questId,
    required this.event,
    required this.progress,
    required this.target,
    this.scope,
  });

  final String questId;
  final String event;
  final int progress;
  final int target;
  final String? scope;

  @override
  String get eventName => 'quest_progressed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'quest_id': questId,
      'event': event,
      'progress': progress,
      'target': target,
      if (scope != null) 'scope': scope!,
    };
  }
}

class QuestCompletedEvent extends AnalyticsEvent {
  const QuestCompletedEvent({required this.questId, required this.coins, required this.xp});

  final String questId;
  final int coins;
  final int xp;

  @override
  String get eventName => 'quest_completed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'quest_id': questId, 'coins': coins, 'xp': xp};
  }
}

class ShopItemPurchasedEvent extends AnalyticsEvent {
  const ShopItemPurchasedEvent({
    required this.itemId,
    required this.price,
    this.itemKind,
    this.isFoundersSale,
    this.isPremium,
    this.durationMs,
  });

  final String itemId;
  final int price;
  final String? itemKind;
  final bool? isFoundersSale;
  final bool? isPremium;
  final int? durationMs;

  @override
  String get eventName => 'shop_item_purchased';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'item_id': itemId,
      'price': price,
      if (itemKind != null) 'item_kind': itemKind!,
      if (isFoundersSale != null) 'is_founders_sale': isFoundersSale! ? 1 : 0,
      if (isPremium != null) 'is_premium': isPremium! ? 1 : 0,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class CosmeticEquippedEvent extends AnalyticsEvent {
  const CosmeticEquippedEvent({required this.slot, this.itemId, this.action});

  final String slot;
  final String? itemId;
  final String? action;

  @override
  String get eventName => 'cosmetic_equipped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'slot': slot,
      if (itemId != null) 'item_id': itemId!,
      if (action != null) 'action': action!,
    };
  }
}

class DropViewedEvent extends AnalyticsEvent {
  const DropViewedEvent({required this.weekKey, this.surface, this.isLive, this.unlockedCount, this.totalCount});

  final String weekKey;
  final String? surface;
  final bool? isLive;
  final int? unlockedCount;
  final int? totalCount;

  @override
  String get eventName => 'drop_viewed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'week_key': weekKey,
      if (surface != null) 'surface': surface!,
      if (isLive != null) 'is_live': isLive! ? 1 : 0,
      if (unlockedCount != null) 'unlocked_count': unlockedCount!,
      if (totalCount != null) 'total_count': totalCount!,
    };
  }
}

class DropUnlockedEvent extends AnalyticsEvent {
  const DropUnlockedEvent({
    required this.weekKey,
    required this.pack,
    required this.count,
    required this.price,
    this.wallId,
    this.isProPrice,
    this.durationMs,
  });

  final String weekKey;
  final bool pack;
  final int count;
  final int price;
  final String? wallId;
  final bool? isProPrice;
  final int? durationMs;

  @override
  String get eventName => 'drop_unlocked';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'week_key': weekKey,
      'pack': pack ? 1 : 0,
      'count': count,
      'price': price,
      if (wallId != null) 'wall_id': wallId!,
      if (isProPrice != null) 'is_pro_price': isProPrice! ? 1 : 0,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class BoostPurchasedEvent extends AnalyticsEvent {
  const BoostPurchasedEvent({required this.wallId});

  final String wallId;

  @override
  String get eventName => 'boost_purchased';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'wall_id': wallId};
  }
}

class GiftSentEvent extends AnalyticsEvent {
  const GiftSentEvent({required this.recipientUid});

  final String recipientUid;

  @override
  String get eventName => 'gift_sent';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'recipient_uid': recipientUid};
  }
}

class TipSheetOpenedEvent extends AnalyticsEvent {
  const TipSheetOpenedEvent({required this.source, this.creatorId, this.wallId, this.balance});

  final String source;
  final String? creatorId;
  final String? wallId;
  final int? balance;

  @override
  String get eventName => 'tip_sheet_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'source': source,
      if (creatorId != null) 'creator_id': creatorId!,
      if (wallId != null) 'wall_id': wallId!,
      if (balance != null) 'balance': balance!,
    };
  }
}

class TipSentEvent extends AnalyticsEvent {
  const TipSentEvent({required this.amount, this.creatorId, this.wallId, this.source, this.durationMs});

  final int amount;
  final String? creatorId;
  final String? wallId;
  final String? source;
  final int? durationMs;

  @override
  String get eventName => 'tip_sent';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'amount': amount,
      if (creatorId != null) 'creator_id': creatorId!,
      if (wallId != null) 'wall_id': wallId!,
      if (source != null) 'source': source!,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class TipFailedEvent extends AnalyticsEvent {
  const TipFailedEvent({required this.reason, this.creatorId, this.wallId, this.source, this.amount});

  final String reason;
  final String? creatorId;
  final String? wallId;
  final String? source;
  final int? amount;

  @override
  String get eventName => 'tip_failed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'reason': reason,
      if (creatorId != null) 'creator_id': creatorId!,
      if (wallId != null) 'wall_id': wallId!,
      if (source != null) 'source': source!,
      if (amount != null) 'amount': amount!,
    };
  }
}

class TipReceivedPushOpenedEvent extends AnalyticsEvent {
  const TipReceivedPushOpenedEvent();

  @override
  String get eventName => 'tip_received_push_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return const <String, Object?>{};
  }
}

class CreatorWallPriceSetEvent extends AnalyticsEvent {
  const CreatorWallPriceSetEvent({required this.price, required this.source});

  final int price;
  final String source;

  @override
  String get eventName => 'creator_wall_price_set';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'price': price, 'source': source};
  }
}

class CreatorWallUnlockViewedEvent extends AnalyticsEvent {
  const CreatorWallUnlockViewedEvent({required this.price, this.wallId, this.creatorId, this.balance, this.shortBy});

  final int price;
  final String? wallId;
  final String? creatorId;
  final int? balance;
  final int? shortBy;

  @override
  String get eventName => 'creator_wall_unlock_viewed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'price': price,
      if (wallId != null) 'wall_id': wallId!,
      if (creatorId != null) 'creator_id': creatorId!,
      if (balance != null) 'balance': balance!,
      if (shortBy != null) 'short_by': shortBy!,
    };
  }
}

class CreatorWallUnlockedEvent extends AnalyticsEvent {
  const CreatorWallUnlockedEvent({
    required this.price,
    required this.outcome,
    this.wallId,
    this.creatorId,
    this.durationMs,
  });

  final int price;
  final String outcome;
  final String? wallId;
  final String? creatorId;
  final int? durationMs;

  @override
  String get eventName => 'creator_wall_unlocked';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'price': price,
      'outcome': outcome,
      if (wallId != null) 'wall_id': wallId!,
      if (creatorId != null) 'creator_id': creatorId!,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class DrawTicketBoughtEvent extends AnalyticsEvent {
  const DrawTicketBoughtEvent({required this.weekKey, required this.tickets, this.cost, this.durationMs});

  final String weekKey;
  final int tickets;
  final int? cost;
  final int? durationMs;

  @override
  String get eventName => 'draw_ticket_bought';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'week_key': weekKey,
      'tickets': tickets,
      if (cost != null) 'cost': cost!,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class LeaderboardViewedEvent extends AnalyticsEvent {
  const LeaderboardViewedEvent({required this.tab, this.entriesCount, this.weekKey});

  final String tab;
  final int? entriesCount;
  final String? weekKey;

  @override
  String get eventName => 'leaderboard_viewed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'tab': tab,
      if (entriesCount != null) 'entries_count': entriesCount!,
      if (weekKey != null) 'week_key': weekKey!,
    };
  }
}

class RankUpEvent extends AnalyticsEvent {
  const RankUpEvent({required this.rank, required this.xp});

  final String rank;
  final int xp;

  @override
  String get eventName => 'rank_up';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'rank': rank, 'xp': xp};
  }
}

class WallpaperImpressionEvent extends AnalyticsEvent {
  const WallpaperImpressionEvent({
    required this.itemId,
    required this.provider,
    required this.surface,
    required this.requestId,
    required this.index,
    required this.source,
    this.rankingVersion,
  });

  final String itemId;
  final String provider;
  final String surface;
  final String requestId;
  final int index;
  final String source;
  final String? rankingVersion;

  @override
  String get eventName => 'wallpaper_impression';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'item_id': itemId,
      'provider': provider,
      'surface': surface,
      'request_id': requestId,
      'index': index,
      'source': source,
      if (rankingVersion != null) 'ranking_version': rankingVersion!,
    };
  }
}

class PurchaseVerifiedEvent extends AnalyticsEvent {
  const PurchaseVerifiedEvent({
    this.source,
    this.placement,
    required this.productId,
    required this.restored,
    this.amount,
    this.currency,
    this.transactionId,
  });

  final String? source;
  final String? placement;
  final String productId;
  final bool restored;
  final num? amount;
  final String? currency;
  final String? transactionId;

  @override
  String get eventName => 'purchase_verified';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      if (source != null) 'source': source!,
      if (placement != null) 'placement': placement!,
      'product_id': productId,
      'restored': restored ? 1 : 0,
      if (amount != null) 'amount': amount!,
      if (currency != null) 'currency': currency!,
      if (transactionId != null) 'transaction_id': transactionId!,
    };
  }
}

class ReferralResultEvent extends AnalyticsEvent {
  const ReferralResultEvent({
    required this.outcome,
    required this.role,
    this.operationId,
    this.referralId,
    this.reason,
    this.referrerId,
    this.refereeId,
  });

  final String outcome;
  final String role;
  final String? operationId;
  final String? referralId;
  final String? reason;
  final String? referrerId;
  final String? refereeId;

  @override
  String get eventName => 'referral_result';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'outcome': outcome,
      'role': role,
      if (operationId != null) 'operation_id': operationId!,
      if (referralId != null) 'referral_id': referralId!,
      if (reason != null) 'reason': reason!,
      if (referrerId != null) 'referrer_id': referrerId!,
      if (refereeId != null) 'referee_id': refereeId!,
    };
  }
}

class StreakLifecycleEvent extends AnalyticsEvent {
  const StreakLifecycleEvent({
    required this.action,
    required this.streakCount,
    this.previousCount,
    this.coins,
    this.result,
    this.freezesUsed,
    this.freezesLeft,
    this.milestone,
  });

  final String action;
  final int streakCount;
  final int? previousCount;
  final int? coins;
  final String? result;
  final int? freezesUsed;
  final int? freezesLeft;
  final int? milestone;

  @override
  String get eventName => 'streak_lifecycle';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      'streak_count': streakCount,
      if (previousCount != null) 'previous_count': previousCount!,
      if (coins != null) 'coins': coins!,
      if (result != null) 'result': result!,
      if (freezesUsed != null) 'freezes_used': freezesUsed!,
      if (freezesLeft != null) 'freezes_left': freezesLeft!,
      if (milestone != null) 'milestone': milestone!,
    };
  }
}

class SpatialPreviewOpenedEvent extends AnalyticsEvent {
  const SpatialPreviewOpenedEvent({required this.wallId, required this.tilt});

  final String wallId;
  final String tilt;

  @override
  String get eventName => 'spatial_preview_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'wall_id': wallId, 'tilt': tilt};
  }
}

class SpatialGuideOpenedEvent extends AnalyticsEvent {
  const SpatialGuideOpenedEvent({required this.wallId, required this.tier});

  final String wallId;
  final String tier;

  @override
  String get eventName => 'spatial_guide_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'wall_id': wallId, 'tier': tier};
  }
}

class DetailImmersiveToggledEvent extends AnalyticsEvent {
  const DetailImmersiveToggledEvent({required this.immersive, required this.source});

  final bool immersive;
  final ImmersiveToggleSourceValue source;

  @override
  String get eventName => 'detail_immersive_toggled';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'immersive': immersive ? 1 : 0, 'source': source.wireValue};
  }
}

class DetailImmersiveHintShownEvent extends AnalyticsEvent {
  const DetailImmersiveHintShownEvent();

  @override
  String get eventName => 'detail_immersive_hint_shown';

  @override
  Map<String, Object?> toWireParameters() {
    return const <String, Object?>{};
  }
}

class WallpaperVariantSwitchedEvent extends AnalyticsEvent {
  const WallpaperVariantSwitchedEvent({
    required this.source,
    required this.wallId,
    required this.variantIndex,
    required this.variantCount,
  });

  final VariantSwitchSourceValue source;
  final String wallId;
  final int variantIndex;
  final int variantCount;

  @override
  String get eventName => 'wallpaper_variant_switched';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'source': source.wireValue,
      'wall_id': wallId,
      'variant_index': variantIndex,
      'variant_count': variantCount,
    };
  }
}

class WallpaperVariantUploadStartedEvent extends AnalyticsEvent {
  const WallpaperVariantUploadStartedEvent({required this.wallId, required this.variantCount});

  final String wallId;
  final int variantCount;

  @override
  String get eventName => 'wallpaper_variant_upload_started';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'wall_id': wallId, 'variant_count': variantCount};
  }
}

class DesktopUploadStartedEvent extends AnalyticsEvent {
  const DesktopUploadStartedEvent({required this.wallId, required this.replace});

  final String wallId;
  final bool replace;

  @override
  String get eventName => 'desktop_upload_started';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'wall_id': wallId, 'replace': replace ? 1 : 0};
  }
}

class DesktopUploadSubmittedEvent extends AnalyticsEvent {
  const DesktopUploadSubmittedEvent({
    required this.wallId,
    required this.aspect,
    required this.replace,
    this.durationMs,
  });

  final String wallId;
  final String aspect;
  final bool replace;
  final int? durationMs;

  @override
  String get eventName => 'desktop_upload_submitted';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'wall_id': wallId,
      'aspect': aspect,
      'replace': replace ? 1 : 0,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class DesktopUploadApprovedEvent extends AnalyticsEvent {
  const DesktopUploadApprovedEvent({required this.wallId});

  final String wallId;

  @override
  String get eventName => 'desktop_upload_approved';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'wall_id': wallId};
  }
}

class DesktopUploadRejectedEvent extends AnalyticsEvent {
  const DesktopUploadRejectedEvent({required this.wallId, required this.reason});

  final String wallId;
  final String reason;

  @override
  String get eventName => 'desktop_upload_rejected';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'wall_id': wallId, 'reason': reason};
  }
}

class WallpaperVariantLinkResolvedEvent extends AnalyticsEvent {
  const WallpaperVariantLinkResolvedEvent({required this.wallId, required this.result});

  final String wallId;
  final VariantLinkResultValue result;

  @override
  String get eventName => 'wallpaper_variant_link_resolved';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'wall_id': wallId, 'result': result.wireValue};
  }
}

class FavouritePinChangedEvent extends AnalyticsEvent {
  const FavouritePinChangedEvent({required this.pinned, required this.surface});

  final bool pinned;
  final FavouritePinSurfaceValue surface;

  @override
  String get eventName => 'favourite_pin_changed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'pinned': pinned ? 1 : 0, 'surface': surface.wireValue};
  }
}

class FavouritePinLimitHitEvent extends AnalyticsEvent {
  const FavouritePinLimitHitEvent({required this.surface});

  final FavouritePinSurfaceValue surface;

  @override
  String get eventName => 'favourite_pin_limit_hit';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'surface': surface.wireValue};
  }
}

class WallRequestSheetOpenedEvent extends AnalyticsEvent {
  const WallRequestSheetOpenedEvent({required this.source});

  final WallRequestSourceValue source;

  @override
  String get eventName => 'wall_request_sheet_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source.wireValue};
  }
}

class WallRequestCreatedEvent extends AnalyticsEvent {
  const WallRequestCreatedEvent({required this.source, required this.tagCount, required this.forced});

  final WallRequestSourceValue source;
  final int tagCount;
  final bool forced;

  @override
  String get eventName => 'wall_request_created';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source.wireValue, 'tag_count': tagCount, 'forced': forced ? 1 : 0};
  }
}

class WallRequestDuplicateUpvotedEvent extends AnalyticsEvent {
  const WallRequestDuplicateUpvotedEvent({required this.exact});

  final bool exact;

  @override
  String get eventName => 'wall_request_duplicate_upvoted';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'exact': exact ? 1 : 0};
  }
}

class WallRequestVoteToggledEvent extends AnalyticsEvent {
  const WallRequestVoteToggledEvent({required this.voted, required this.tab});

  final bool voted;
  final String tab;

  @override
  String get eventName => 'wall_request_vote_toggled';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'voted': voted ? 1 : 0, 'tab': tab};
  }
}

class WallRequestFilledEvent extends AnalyticsEvent {
  const WallRequestFilledEvent({required this.filledBy});

  final WallRequestFillerValue filledBy;

  @override
  String get eventName => 'wall_request_filled';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'filled_by': filledBy.wireValue};
  }
}

class WallRequestPushOpenedEvent extends AnalyticsEvent {
  const WallRequestPushOpenedEvent({required this.requestId});

  final String requestId;

  @override
  String get eventName => 'wall_request_push_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'request_id': requestId};
  }
}

class RemixTappedEvent extends AnalyticsEvent {
  const RemixTappedEvent({required this.sourceWallType, this.originalWallId, this.style, this.model});

  final RemixSourceType sourceWallType;
  final String? originalWallId;
  final String? style;
  final String? model;

  @override
  String get eventName => 'remix_tapped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'source_wall_type': sourceWallType.wireValue,
      if (originalWallId != null) 'original_wall_id': originalWallId!,
      if (style != null) 'style': style!,
      if (model != null) 'model': model!,
    };
  }
}

class RemixGeneratedEvent extends AnalyticsEvent {
  const RemixGeneratedEvent({required this.sourceWallType, required this.quality, this.originalWallId});

  final RemixSourceType sourceWallType;
  final String quality;
  final String? originalWallId;

  @override
  String get eventName => 'remix_generated';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'source_wall_type': sourceWallType.wireValue,
      'quality': quality,
      if (originalWallId != null) 'original_wall_id': originalWallId!,
    };
  }
}

class RemixSubmittedEvent extends AnalyticsEvent {
  const RemixSubmittedEvent({required this.generationId, this.originalWallId});

  final String generationId;
  final String? originalWallId;

  @override
  String get eventName => 'remix_submitted';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'generation_id': generationId,
      if (originalWallId != null) 'original_wall_id': originalWallId!,
    };
  }
}

class RemixLinkDroppedEvent extends AnalyticsEvent {
  const RemixLinkDroppedEvent({required this.sourceWallType});

  final RemixSourceType sourceWallType;

  @override
  String get eventName => 'remix_link_dropped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source_wall_type': sourceWallType.wireValue};
  }
}

class RemixesGridOpenedEvent extends AnalyticsEvent {
  const RemixesGridOpenedEvent({required this.count, this.originalWallId, this.totalCount});

  final int count;
  final String? originalWallId;
  final int? totalCount;

  @override
  String get eventName => 'remixes_grid_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'count': count,
      if (originalWallId != null) 'original_wall_id': originalWallId!,
      if (totalCount != null) 'total_count': totalCount!,
    };
  }
}

class WallResubmittedEvent extends AnalyticsEvent {
  const WallResubmittedEvent({required this.assetId, required this.attempt});

  final String assetId;
  final int attempt;

  @override
  String get eventName => 'wall_resubmitted';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'asset_id': assetId, 'attempt': attempt};
  }
}

class UploadLastDetailsUsedEvent extends AnalyticsEvent {
  const UploadLastDetailsUsedEvent();

  @override
  String get eventName => 'upload_last_details_used';

  @override
  Map<String, Object?> toWireParameters() {
    return const <String, Object?>{};
  }
}

class UploadWithdrawnEvent extends AnalyticsEvent {
  const UploadWithdrawnEvent({required this.assetId});

  final String assetId;

  @override
  String get eventName => 'upload_withdrawn';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'asset_id': assetId};
  }
}

class CreatorStatsOpenedEvent extends AnalyticsEvent {
  const CreatorStatsOpenedEvent({required this.source});

  final String source;

  @override
  String get eventName => 'creator_stats_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source};
  }
}

class CreatorStatsMetricSwitchedEvent extends AnalyticsEvent {
  const CreatorStatsMetricSwitchedEvent({required this.metric, this.surface});

  final String metric;
  final String? surface;

  @override
  String get eventName => 'creator_stats_metric_switched';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'metric': metric, if (surface != null) 'surface': surface!};
  }
}

class CreatorFundViewedEvent extends AnalyticsEvent {
  const CreatorFundViewedEvent({required this.state, this.reason, this.coins, this.shareBps, this.distinctUsers});

  final String state;
  final String? reason;
  final int? coins;
  final int? shareBps;
  final int? distinctUsers;

  @override
  String get eventName => 'creator_fund_viewed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'state': state,
      if (reason != null) 'reason': reason!,
      if (coins != null) 'coins': coins!,
      if (shareBps != null) 'share_bps': shareBps!,
      if (distinctUsers != null) 'distinct_users': distinctUsers!,
    };
  }
}

class CreatorWallStatsOpenedEvent extends AnalyticsEvent {
  const CreatorWallStatsOpenedEvent({required this.wallId});

  final String wallId;

  @override
  String get eventName => 'creator_wall_stats_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'wall_id': wallId};
  }
}

class DailyMomentShownEvent extends AnalyticsEvent {
  const DailyMomentShownEvent({this.entrySurface, this.requestedStep, this.isSheet});

  final String? entrySurface;
  final DailyMomentStepValue? requestedStep;
  final bool? isSheet;

  @override
  String get eventName => 'daily_moment_shown';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      if (entrySurface != null) 'entry_surface': entrySurface!,
      if (requestedStep != null) 'requested_step': requestedStep!.wireValue,
      if (isSheet != null) 'is_sheet': isSheet! ? 1 : 0,
    };
  }
}

class DailyMomentStepDoneEvent extends AnalyticsEvent {
  const DailyMomentStepDoneEvent({required this.step, this.durationMs, this.coinsWon, this.itemId});

  final DailyMomentStepValue step;
  final int? durationMs;
  final int? coinsWon;
  final String? itemId;

  @override
  String get eventName => 'daily_moment_step_done';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'step': step.wireValue,
      if (durationMs != null) 'duration_ms': durationMs!,
      if (coinsWon != null) 'coins_won': coinsWon!,
      if (itemId != null) 'item_id': itemId!,
    };
  }
}

class DailyMomentStoppedEarlyEvent extends AnalyticsEvent {
  const DailyMomentStoppedEarlyEvent({
    required this.step,
    this.durationMs,
    this.stepsCompleted,
    this.hadError,
    this.wasUnavailable,
  });

  final DailyMomentStepValue step;
  final int? durationMs;
  final int? stepsCompleted;
  final bool? hadError;
  final bool? wasUnavailable;

  @override
  String get eventName => 'daily_moment_stopped_early';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'step': step.wireValue,
      if (durationMs != null) 'duration_ms': durationMs!,
      if (stepsCompleted != null) 'steps_completed': stepsCompleted!,
      if (hadError != null) 'had_error': hadError! ? 1 : 0,
      if (wasUnavailable != null) 'was_unavailable': wasUnavailable! ? 1 : 0,
    };
  }
}

class DailyMomentDeepLinkOpenedEvent extends AnalyticsEvent {
  const DailyMomentDeepLinkOpenedEvent({required this.step});

  final DailyMomentStepValue step;

  @override
  String get eventName => 'daily_moment_deep_link_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'step': step.wireValue};
  }
}

class ChallengeViewedEvent extends AnalyticsEvent {
  const ChallengeViewedEvent({required this.challengeId, this.state, this.entryCount, this.myEntryCount});

  final String challengeId;
  final String? state;
  final int? entryCount;
  final int? myEntryCount;

  @override
  String get eventName => 'challenge_viewed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'challenge_id': challengeId,
      if (state != null) 'state': state!,
      if (entryCount != null) 'entry_count': entryCount!,
      if (myEntryCount != null) 'my_entry_count': myEntryCount!,
    };
  }
}

class ChallengeEnteredEvent extends AnalyticsEvent {
  const ChallengeEnteredEvent({required this.challengeId, required this.source});

  final String challengeId;
  final ChallengeEntrySource source;

  @override
  String get eventName => 'challenge_entered';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'challenge_id': challengeId, 'source': source.wireValue};
  }
}

class ChallengeVotedEvent extends AnalyticsEvent {
  const ChallengeVotedEvent({required this.challengeId, this.entryId, this.sortMode});

  final String challengeId;
  final String? entryId;
  final String? sortMode;

  @override
  String get eventName => 'challenge_voted';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'challenge_id': challengeId,
      if (entryId != null) 'entry_id': entryId!,
      if (sortMode != null) 'sort_mode': sortMode!,
    };
  }
}

class ChallengeUnvotedEvent extends AnalyticsEvent {
  const ChallengeUnvotedEvent({required this.challengeId, this.entryId, this.sortMode});

  final String challengeId;
  final String? entryId;
  final String? sortMode;

  @override
  String get eventName => 'challenge_unvoted';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'challenge_id': challengeId,
      if (entryId != null) 'entry_id': entryId!,
      if (sortMode != null) 'sort_mode': sortMode!,
    };
  }
}

class ChallengeSharedEvent extends AnalyticsEvent {
  const ChallengeSharedEvent({required this.challengeId});

  final String challengeId;

  @override
  String get eventName => 'challenge_shared';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'challenge_id': challengeId};
  }
}

class ChallengeWinnerViewedEvent extends AnalyticsEvent {
  const ChallengeWinnerViewedEvent({required this.challengeId});

  final String challengeId;

  @override
  String get eventName => 'challenge_winner_viewed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'challenge_id': challengeId};
  }
}

class CreatorsSectionViewedEvent extends AnalyticsEvent {
  const CreatorsSectionViewedEvent({required this.source});

  final String source;

  @override
  String get eventName => 'creators_section_viewed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source};
  }
}

class CreatorCardFollowedEvent extends AnalyticsEvent {
  const CreatorCardFollowedEvent({required this.source, required this.creatorId});

  final String source;
  final String creatorId;

  @override
  String get eventName => 'creator_card_followed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source, 'creator_id': creatorId};
  }
}

class CreatorsSeeAllOpenedEvent extends AnalyticsEvent {
  const CreatorsSeeAllOpenedEvent({required this.source});

  final String source;

  @override
  String get eventName => 'creators_see_all_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source};
  }
}

class CreatorsCategoryFilteredEvent extends AnalyticsEvent {
  const CreatorsCategoryFilteredEvent({required this.category});

  final String category;

  @override
  String get eventName => 'creators_category_filtered';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'category': category};
  }
}

class CategoryOpenedEvent extends AnalyticsEvent {
  const CategoryOpenedEvent({required this.category, required this.entry});

  final String category;
  final String entry;

  @override
  String get eventName => 'category_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'category': category, 'entry': entry};
  }
}

class FollowedByShownEvent extends AnalyticsEvent {
  const FollowedByShownEvent({required this.count});

  final int count;

  @override
  String get eventName => 'followed_by_shown';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'count': count};
  }
}

class SimilarCreatorsShownEvent extends AnalyticsEvent {
  const SimilarCreatorsShownEvent({required this.creatorId, required this.count});

  final String creatorId;
  final int count;

  @override
  String get eventName => 'similar_creators_shown';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'creator_id': creatorId, 'count': count};
  }
}

class SimilarCreatorFollowedEvent extends AnalyticsEvent {
  const SimilarCreatorFollowedEvent({required this.creatorId});

  final String creatorId;

  @override
  String get eventName => 'similar_creator_followed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'creator_id': creatorId};
  }
}

class DesktopChipShownEvent extends AnalyticsEvent {
  const DesktopChipShownEvent({required this.contentId});

  final String contentId;

  @override
  String get eventName => 'desktop_chip_shown';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'content_id': contentId};
  }
}

class DesktopSheetOpenedEvent extends AnalyticsEvent {
  const DesktopSheetOpenedEvent({required this.contentId});

  final String contentId;

  @override
  String get eventName => 'desktop_sheet_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'content_id': contentId};
  }
}

class DesktopSendToComputerEvent extends AnalyticsEvent {
  const DesktopSendToComputerEvent({required this.contentId});

  final String contentId;

  @override
  String get eventName => 'desktop_send_to_computer';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'content_id': contentId};
  }
}

class RedeemSheetOpenedEvent extends AnalyticsEvent {
  const RedeemSheetOpenedEvent({required this.source, this.hasInitialCode});

  final RedeemSheetSource source;
  final bool? hasInitialCode;

  @override
  String get eventName => 'redeem_sheet_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'source': source.wireValue,
      if (hasInitialCode != null) 'has_initial_code': hasInitialCode! ? 1 : 0,
    };
  }
}

class RedeemSucceededEvent extends AnalyticsEvent {
  const RedeemSucceededEvent({
    required this.type,
    this.source,
    this.rewardAmount,
    this.replayed,
    this.attemptCount,
    this.durationMs,
  });

  final PromoRewardType type;
  final RedeemSheetSource? source;
  final int? rewardAmount;
  final bool? replayed;
  final int? attemptCount;
  final int? durationMs;

  @override
  String get eventName => 'redeem_succeeded';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'type': type.wireValue,
      if (source != null) 'source': source!.wireValue,
      if (rewardAmount != null) 'reward_amount': rewardAmount!,
      if (replayed != null) 'replayed': replayed! ? 1 : 0,
      if (attemptCount != null) 'attempt_count': attemptCount!,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class RedeemFailedEvent extends AnalyticsEvent {
  const RedeemFailedEvent({required this.reason, this.source, this.attemptCount, this.wasClientCheck, this.durationMs});

  final RedeemFailureReason reason;
  final RedeemSheetSource? source;
  final int? attemptCount;
  final bool? wasClientCheck;
  final int? durationMs;

  @override
  String get eventName => 'redeem_failed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'reason': reason.wireValue,
      if (source != null) 'source': source!.wireValue,
      if (attemptCount != null) 'attempt_count': attemptCount!,
      if (wasClientCheck != null) 'was_client_check': wasClientCheck! ? 1 : 0,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class StoreCodeSheetOpenedEvent extends AnalyticsEvent {
  const StoreCodeSheetOpenedEvent({required this.platform});

  final StoreCodePlatform platform;

  @override
  String get eventName => 'store_code_sheet_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'platform': platform.wireValue};
  }
}

class WrappedOpenedEvent extends AnalyticsEvent {
  const WrappedOpenedEvent({required this.source, this.year, this.cardCount, this.stillMode});

  final WrappedSourceValue source;
  final int? year;
  final int? cardCount;
  final bool? stillMode;

  @override
  String get eventName => 'wrapped_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'source': source.wireValue,
      if (year != null) 'year': year!,
      if (cardCount != null) 'card_count': cardCount!,
      if (stillMode != null) 'still_mode': stillMode! ? 1 : 0,
    };
  }
}

class WrappedCardViewedEvent extends AnalyticsEvent {
  const WrappedCardViewedEvent({required this.cardId, this.slideIndex, this.cardCount, this.advanceMethod});

  final String cardId;
  final int? slideIndex;
  final int? cardCount;
  final String? advanceMethod;

  @override
  String get eventName => 'wrapped_card_viewed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'card_id': cardId,
      if (slideIndex != null) 'slide_index': slideIndex!,
      if (cardCount != null) 'card_count': cardCount!,
      if (advanceMethod != null) 'advance_method': advanceMethod!,
    };
  }
}

class WrappedCardSharedEvent extends AnalyticsEvent {
  const WrappedCardSharedEvent({required this.cardId, this.target});

  final String cardId;
  final ShareTargetValue? target;

  @override
  String get eventName => 'wrapped_card_shared';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'card_id': cardId, if (target != null) 'target': target!.wireValue};
  }
}

class WrappedFinishedEvent extends AnalyticsEvent {
  const WrappedFinishedEvent({this.source, this.durationMs, this.cardsViewed, this.sharesCount});

  final WrappedSourceValue? source;
  final int? durationMs;
  final int? cardsViewed;
  final int? sharesCount;

  @override
  String get eventName => 'wrapped_finished';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      if (source != null) 'source': source!.wireValue,
      if (durationMs != null) 'duration_ms': durationMs!,
      if (cardsViewed != null) 'cards_viewed': cardsViewed!,
      if (sharesCount != null) 'shares_count': sharesCount!,
    };
  }
}

class WrappedNotEligibleEvent extends AnalyticsEvent {
  const WrappedNotEligibleEvent({required this.source, this.isGuest});

  final WrappedSourceValue source;
  final bool? isGuest;

  @override
  String get eventName => 'wrapped_not_eligible';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source.wireValue, if (isGuest != null) 'is_guest': isGuest! ? 1 : 0};
  }
}

class SeasonalThemeAppliedEvent extends AnalyticsEvent {
  const SeasonalThemeAppliedEvent({required this.season, required this.source});

  final String season;
  final SeasonalThemeSourceValue source;

  @override
  String get eventName => 'seasonal_theme_applied';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'season': season, 'source': source.wireValue};
  }
}

class SeasonalAnnouncementOpenedEvent extends AnalyticsEvent {
  const SeasonalAnnouncementOpenedEvent({required this.season, required this.surface});

  final String season;
  final SeasonalAnnouncementSurfaceValue surface;

  @override
  String get eventName => 'seasonal_announcement_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'season': season, 'surface': surface.wireValue};
  }
}

class SeasonalDecorDisabledEvent extends AnalyticsEvent {
  const SeasonalDecorDisabledEvent({required this.season, required this.reason});

  final String season;
  final SeasonalDecorDisabledReasonValue reason;

  @override
  String get eventName => 'seasonal_decor_disabled';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'season': season, 'reason': reason.wireValue};
  }
}

class TrialTimelineShownEvent extends AnalyticsEvent {
  const TrialTimelineShownEvent({
    required this.source,
    required this.placement,
    required this.productId,
    required this.trialDays,
  });

  final String source;
  final String placement;
  final String productId;
  final int trialDays;

  @override
  String get eventName => 'trial_timeline_shown';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'source': source,
      'placement': placement,
      'product_id': productId,
      'trial_days': trialDays,
    };
  }
}

class TrialReminderToggledEvent extends AnalyticsEvent {
  const TrialReminderToggledEvent({required this.enabled});

  final bool enabled;

  @override
  String get eventName => 'trial_reminder_toggled';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'enabled': enabled ? 1 : 0};
  }
}

class TrialNotEligibleShownEvent extends AnalyticsEvent {
  const TrialNotEligibleShownEvent({required this.source, required this.placement, required this.reason});

  final String source;
  final String placement;
  final String reason;

  @override
  String get eventName => 'trial_not_eligible_shown';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source, 'placement': placement, 'reason': reason};
  }
}

class TrialStartedEvent extends AnalyticsEvent {
  const TrialStartedEvent({required this.productId});

  final String productId;

  @override
  String get eventName => 'trial_started';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'product_id': productId};
  }
}

class TrialConvertedEvent extends AnalyticsEvent {
  const TrialConvertedEvent({required this.productId});

  final String productId;

  @override
  String get eventName => 'trial_converted';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'product_id': productId};
  }
}

class TrialCancelledEvent extends AnalyticsEvent {
  const TrialCancelledEvent({required this.productId, required this.reason});

  final String productId;
  final String reason;

  @override
  String get eventName => 'trial_cancelled';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'product_id': productId, 'reason': reason};
  }
}

class EditorsChoiceRowSeenEvent extends AnalyticsEvent {
  const EditorsChoiceRowSeenEvent({required this.pickCount});

  final int pickCount;

  @override
  String get eventName => 'editors_choice_row_seen';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'pick_count': pickCount};
  }
}

class EditorsChoiceOpenedEvent extends AnalyticsEvent {
  const EditorsChoiceOpenedEvent({required this.source});

  final String source;

  @override
  String get eventName => 'editors_choice_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source};
  }
}

class EditorsChoicePickChangedEvent extends AnalyticsEvent {
  const EditorsChoicePickChangedEvent({required this.picked, required this.surface});

  final bool picked;
  final String surface;

  @override
  String get eventName => 'editors_choice_pick_changed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'picked': picked ? 1 : 0, 'surface': surface};
  }
}

class ProBadgeToggledEvent extends AnalyticsEvent {
  const ProBadgeToggledEvent({required this.shown});

  final bool shown;

  @override
  String get eventName => 'pro_badge_toggled';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'shown': shown ? 1 : 0};
  }
}

class CommentsSheetOpenedEvent extends AnalyticsEvent {
  const CommentsSheetOpenedEvent({this.wallId, this.commentCount, this.isGuest});

  final String? wallId;
  final int? commentCount;
  final bool? isGuest;

  @override
  String get eventName => 'comments_sheet_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      if (wallId != null) 'wall_id': wallId!,
      if (commentCount != null) 'comment_count': commentCount!,
      if (isGuest != null) 'is_guest': isGuest! ? 1 : 0,
    };
  }
}

class CommentPostedEvent extends AnalyticsEvent {
  const CommentPostedEvent({this.wallId, this.commentCount, this.role});

  final String? wallId;
  final int? commentCount;
  final CommentRoleValue? role;

  @override
  String get eventName => 'comment_posted';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      if (wallId != null) 'wall_id': wallId!,
      if (commentCount != null) 'comment_count': commentCount!,
      if (role != null) 'role': role!.wireValue,
    };
  }
}

class CommentRefusedEvent extends AnalyticsEvent {
  const CommentRefusedEvent({required this.reason});

  final String reason;

  @override
  String get eventName => 'comment_refused';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'reason': reason};
  }
}

class CommentDeletedEvent extends AnalyticsEvent {
  const CommentDeletedEvent({required this.role, this.wallId});

  final CommentRoleValue role;
  final String? wallId;

  @override
  String get eventName => 'comment_deleted';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'role': role.wireValue, if (wallId != null) 'wall_id': wallId!};
  }
}

class CommentReportedEvent extends AnalyticsEvent {
  const CommentReportedEvent({this.wallId, this.commentCount, this.role});

  final String? wallId;
  final int? commentCount;
  final CommentRoleValue? role;

  @override
  String get eventName => 'comment_reported';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      if (wallId != null) 'wall_id': wallId!,
      if (commentCount != null) 'comment_count': commentCount!,
      if (role != null) 'role': role!.wireValue,
    };
  }
}

class OtaCheckStartedEvent extends AnalyticsEvent {
  const OtaCheckStartedEvent({required this.trigger, required this.patchNumber});

  final String trigger;
  final int patchNumber;

  @override
  String get eventName => 'ota_check_started';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'trigger': trigger, 'patch_number': patchNumber};
  }
}

class OtaUpdateAvailableEvent extends AnalyticsEvent {
  const OtaUpdateAvailableEvent({required this.patchNumber});

  final int patchNumber;

  @override
  String get eventName => 'ota_update_available';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'patch_number': patchNumber};
  }
}

class OtaDownloadDoneEvent extends AnalyticsEvent {
  const OtaDownloadDoneEvent({required this.patchNumber, required this.pendingPatchNumber});

  final int patchNumber;
  final int pendingPatchNumber;

  @override
  String get eventName => 'ota_download_done';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'patch_number': patchNumber, 'pending_patch_number': pendingPatchNumber};
  }
}

class OtaDownloadFailedEvent extends AnalyticsEvent {
  const OtaDownloadFailedEvent({required this.reason, required this.patchNumber});

  final OtaFailureReasonValue reason;
  final int patchNumber;

  @override
  String get eventName => 'ota_download_failed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'reason': reason.wireValue, 'patch_number': patchNumber};
  }
}

class OtaPatchRunningEvent extends AnalyticsEvent {
  const OtaPatchRunningEvent({required this.patchNumber, required this.previousPatchNumber});

  final int patchNumber;
  final int previousPatchNumber;

  @override
  String get eventName => 'ota_patch_running';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'patch_number': patchNumber, 'previous_patch_number': previousPatchNumber};
  }
}

class ApkLinkShownEvent extends AnalyticsEvent {
  const ApkLinkShownEvent({required this.source});

  final ApkLinkSourceValue source;

  @override
  String get eventName => 'apk_link_shown';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source.wireValue};
  }
}

class ApkLinkTappedEvent extends AnalyticsEvent {
  const ApkLinkTappedEvent({required this.source});

  final ApkLinkSourceValue source;

  @override
  String get eventName => 'apk_link_tapped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source.wireValue};
  }
}

class WatchSetSavedEvent extends AnalyticsEvent {
  const WatchSetSavedEvent({
    required this.watchType,
    required this.withDesktop,
    this.desktopRequested,
    this.desktopFailed,
    this.usedSmartDepthCrop,
    this.cropAdjusted,
    this.durationMs,
    this.itemId,
  });

  final WatchFormat watchType;
  final bool withDesktop;
  final bool? desktopRequested;
  final bool? desktopFailed;
  final bool? usedSmartDepthCrop;
  final bool? cropAdjusted;
  final int? durationMs;
  final String? itemId;

  @override
  String get eventName => 'watch_set_saved';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'watch_type': watchType.wireValue,
      'with_desktop': withDesktop ? 1 : 0,
      if (desktopRequested != null) 'desktop_requested': desktopRequested! ? 1 : 0,
      if (desktopFailed != null) 'desktop_failed': desktopFailed! ? 1 : 0,
      if (usedSmartDepthCrop != null) 'used_smart_depth_crop': usedSmartDepthCrop! ? 1 : 0,
      if (cropAdjusted != null) 'crop_adjusted': cropAdjusted! ? 1 : 0,
      if (durationMs != null) 'duration_ms': durationMs!,
      if (itemId != null) 'item_id': itemId!,
    };
  }
}

class WatchGuideOpenedEvent extends AnalyticsEvent {
  const WatchGuideOpenedEvent({required this.watchType, required this.source});

  final WatchFormat watchType;
  final WatchGuideSourceValue source;

  @override
  String get eventName => 'watch_guide_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'watch_type': watchType.wireValue, 'source': source.wireValue};
  }
}

class WatchCropAdjustedEvent extends AnalyticsEvent {
  const WatchCropAdjustedEvent({required this.watchType});

  final WatchFormat watchType;

  @override
  String get eventName => 'watch_crop_adjusted';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'watch_type': watchType.wireValue};
  }
}

class HintShownEvent extends AnalyticsEvent {
  const HintShownEvent({required this.hintId});

  final HintId hintId;

  @override
  String get eventName => 'hint_shown';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'hint_id': hintId.wireValue};
  }
}

class HintDismissedEvent extends AnalyticsEvent {
  const HintDismissedEvent({required this.hintId, required this.method, this.dwellMs});

  final HintId hintId;
  final HintDismissMethod method;
  final int? dwellMs;

  @override
  String get eventName => 'hint_dismissed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'hint_id': hintId.wireValue,
      'method': method.wireValue,
      if (dwellMs != null) 'dwell_ms': dwellMs!,
    };
  }
}

class HintFeatureUsedEvent extends AnalyticsEvent {
  const HintFeatureUsedEvent({required this.hintId, this.secondsSinceShown});

  final HintId hintId;
  final int? secondsSinceShown;

  @override
  String get eventName => 'hint_feature_used';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'hint_id': hintId.wireValue,
      if (secondsSinceShown != null) 'seconds_since_shown': secondsSinceShown!,
    };
  }
}

class ReadabilityTipShownEvent extends AnalyticsEvent {
  const ReadabilityTipShownEvent({required this.zone, this.surface, this.itemId, this.suggestedFixKind});

  final ReadabilityZone zone;
  final String? surface;
  final String? itemId;
  final ReadabilityFixKind? suggestedFixKind;

  @override
  String get eventName => 'readability_tip_shown';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'zone': zone.wireValue,
      if (surface != null) 'surface': surface!,
      if (itemId != null) 'item_id': itemId!,
      if (suggestedFixKind != null) 'suggested_fix_kind': suggestedFixKind!.wireValue,
    };
  }
}

class ReadabilityFixAppliedEvent extends AnalyticsEvent {
  const ReadabilityFixAppliedEvent({required this.zone, required this.fixKind, this.surface, this.itemId});

  final ReadabilityZone zone;
  final ReadabilityFixKind fixKind;
  final String? surface;
  final String? itemId;

  @override
  String get eventName => 'readability_fix_applied';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'zone': zone.wireValue,
      'fix_kind': fixKind.wireValue,
      if (surface != null) 'surface': surface!,
      if (itemId != null) 'item_id': itemId!,
    };
  }
}

class ReadabilityFixKeptEvent extends AnalyticsEvent {
  const ReadabilityFixKeptEvent({required this.zone, this.surface, this.itemId, this.suggestedFixKind});

  final ReadabilityZone zone;
  final String? surface;
  final String? itemId;
  final ReadabilityFixKind? suggestedFixKind;

  @override
  String get eventName => 'readability_fix_kept';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'zone': zone.wireValue,
      if (surface != null) 'surface': surface!,
      if (itemId != null) 'item_id': itemId!,
      if (suggestedFixKind != null) 'suggested_fix_kind': suggestedFixKind!.wireValue,
    };
  }
}

class HomeFitMaskSavedEvent extends AnalyticsEvent {
  const HomeFitMaskSavedEvent({
    required this.layout,
    required this.iconCells,
    required this.widgetCells,
    required this.fixedCells,
    this.isUpdate,
    this.durationMs,
  });

  final String layout;
  final int iconCells;
  final int widgetCells;
  final int fixedCells;
  final bool? isUpdate;
  final int? durationMs;

  @override
  String get eventName => 'home_fit_mask_saved';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'layout': layout,
      'icon_cells': iconCells,
      'widget_cells': widgetCells,
      'fixed_cells': fixedCells,
      if (isUpdate != null) 'is_update': isUpdate! ? 1 : 0,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class HomeFitSortChangedEvent extends AnalyticsEvent {
  const HomeFitSortChangedEvent({required this.surface, required this.enabled});

  final String surface;
  final bool enabled;

  @override
  String get eventName => 'home_fit_sort_changed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'surface': surface, 'enabled': enabled ? 1 : 0};
  }
}

class HomeFitIconsPreviewToggledEvent extends AnalyticsEvent {
  const HomeFitIconsPreviewToggledEvent({required this.enabled});

  final bool enabled;

  @override
  String get eventName => 'home_fit_icons_preview_toggled';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'enabled': enabled ? 1 : 0};
  }
}

class HomeFitBadgeShownEvent extends AnalyticsEvent {
  const HomeFitBadgeShownEvent({required this.scoreBucket, this.itemId});

  final int scoreBucket;
  final String? itemId;

  @override
  String get eventName => 'home_fit_badge_shown';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'score_bucket': scoreBucket, if (itemId != null) 'item_id': itemId!};
  }
}

class FieldJankEvent extends AnalyticsEvent {
  const FieldJankEvent({
    required this.screen,
    required this.frames,
    required this.slowFrames,
    required this.frozenFrames,
    required this.buildP90Ms,
    required this.rasterP90Ms,
    required this.refreshHz,
  });

  final JankScreenValue screen;
  final int frames;
  final int slowFrames;
  final int frozenFrames;
  final double buildP90Ms;
  final double rasterP90Ms;
  final int refreshHz;

  @override
  String get eventName => 'field_jank';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'screen': screen.wireValue,
      'frames': frames,
      'slow_frames': slowFrames,
      'frozen_frames': frozenFrames,
      'build_p90_ms': buildP90Ms,
      'raster_p90_ms': rasterP90Ms,
      'refresh_hz': refreshHz,
    };
  }
}

class WallOpenFailedEvent extends AnalyticsEvent {
  const WallOpenFailedEvent({
    required this.entry,
    this.homeTab,
    required this.source,
    this.wallId,
    required this.idKind,
    required this.error,
    required this.fallbackRan,
  });

  final WallOpenEntryValue entry;
  final HomeFeedChip? homeTab;
  final String source;
  final String? wallId;
  final WallIdKindValue idKind;
  final WallOpenErrorValue error;
  final bool fallbackRan;

  @override
  String get eventName => 'wall_open_failed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'entry': entry.wireValue,
      if (homeTab != null) 'home_tab': homeTab!.wireValue,
      'source': source,
      if (wallId != null) 'wall_id': wallId!,
      'id_kind': idKind.wireValue,
      'error': error.wireValue,
      'fallback_ran': fallbackRan ? 1 : 0,
    };
  }
}

class ResumeStallEvent extends AnalyticsEvent {
  const ResumeStallEvent({this.firstFrameMs, this.longestTaskMs, required this.backgroundS});

  final int? firstFrameMs;
  final int? longestTaskMs;
  final int backgroundS;

  @override
  String get eventName => 'resume_stall';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      if (firstFrameMs != null) 'first_frame_ms': firstFrameMs!,
      if (longestTaskMs != null) 'longest_task_ms': longestTaskMs!,
      'background_s': backgroundS,
    };
  }
}

class PlaceOpenedEvent extends AnalyticsEvent {
  const PlaceOpenedEvent({
    required this.source,
    required this.status,
    this.weekKey,
    this.isGuest,
    this.contributors,
    this.placements,
  });

  final String source;
  final String status;
  final String? weekKey;
  final bool? isGuest;
  final int? contributors;
  final int? placements;

  @override
  String get eventName => 'place_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'source': source,
      'status': status,
      if (weekKey != null) 'week_key': weekKey!,
      if (isGuest != null) 'is_guest': isGuest! ? 1 : 0,
      if (contributors != null) 'contributors': contributors!,
      if (placements != null) 'placements': placements!,
    };
  }
}

class PlacePixelPlacedEvent extends AnalyticsEvent {
  const PlacePixelPlacedEvent({required this.colour, this.weekKey, this.placementsInSession, this.durationMs});

  final int colour;
  final String? weekKey;
  final int? placementsInSession;
  final int? durationMs;

  @override
  String get eventName => 'place_pixel_placed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'colour': colour,
      if (weekKey != null) 'week_key': weekKey!,
      if (placementsInSession != null) 'placements_in_session': placementsInSession!,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class PlacePixelRefusedEvent extends AnalyticsEvent {
  const PlacePixelRefusedEvent({required this.reason, this.weekKey, this.action});

  final String reason;
  final String? weekKey;
  final String? action;

  @override
  String get eventName => 'place_pixel_refused';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'reason': reason,
      if (weekKey != null) 'week_key': weekKey!,
      if (action != null) 'action': action!,
    };
  }
}

class PlaceFindMineEvent extends AnalyticsEvent {
  const PlaceFindMineEvent({required this.count});

  final int count;

  @override
  String get eventName => 'place_find_mine';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'count': count};
  }
}

class PlaceAreaRolledBackEvent extends AnalyticsEvent {
  const PlaceAreaRolledBackEvent({required this.changed, required this.hoursAgo});

  final int changed;
  final int hoursAgo;

  @override
  String get eventName => 'place_area_rolled_back';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'changed': changed, 'hours_ago': hoursAgo};
  }
}

class AppSessionStartEvent extends AnalyticsEvent {
  const AppSessionStartEvent({
    required this.launchType,
    required this.entrySource,
    required this.sessionNumber,
    required this.daysSinceInstall,
    this.daysSinceLastSession,
  });

  final SessionLaunchTypeValue launchType;
  final SessionEntrySourceValue entrySource;
  final int sessionNumber;
  final int daysSinceInstall;
  final int? daysSinceLastSession;

  @override
  String get eventName => 'app_session_start';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'launch_type': launchType.wireValue,
      'entry_source': entrySource.wireValue,
      'session_number': sessionNumber,
      'days_since_install': daysSinceInstall,
      if (daysSinceLastSession != null) 'days_since_last_session': daysSinceLastSession!,
    };
  }
}

class AppSessionEndEvent extends AnalyticsEvent {
  const AppSessionEndEvent({
    required this.durationMs,
    this.segmentDurationMs,
    this.endSequence,
    required this.screensViewed,
    required this.wallpapersViewed,
    required this.wallpapersUsed,
    required this.searchesCount,
    required this.aiGenerationsCount,
    required this.hadError,
    required this.isBounce,
    this.exitScreen,
    required this.exitReason,
  });

  final int durationMs;
  final int? segmentDurationMs;
  final int? endSequence;
  final int screensViewed;
  final int wallpapersViewed;
  final int wallpapersUsed;
  final int searchesCount;
  final int aiGenerationsCount;
  final bool hadError;
  final bool isBounce;
  final String? exitScreen;
  final SessionExitReasonValue exitReason;

  @override
  String get eventName => 'app_session_end';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'duration_ms': durationMs,
      if (segmentDurationMs != null) 'segment_duration_ms': segmentDurationMs!,
      if (endSequence != null) 'end_sequence': endSequence!,
      'screens_viewed': screensViewed,
      'wallpapers_viewed': wallpapersViewed,
      'wallpapers_used': wallpapersUsed,
      'searches_count': searchesCount,
      'ai_generations_count': aiGenerationsCount,
      'had_error': hadError ? 1 : 0,
      'is_bounce': isBounce ? 1 : 0,
      if (exitScreen != null) 'exit_screen': exitScreen!,
      'exit_reason': exitReason.wireValue,
    };
  }
}

class ScreenDwellEvent extends AnalyticsEvent {
  const ScreenDwellEvent({
    required this.screenName,
    this.screenClass,
    required this.durationMs,
    required this.exitAction,
    this.nextScreenName,
  });

  final String screenName;
  final String? screenClass;
  final int durationMs;
  final ScreenExitActionValue exitAction;
  final String? nextScreenName;

  @override
  String get eventName => 'screen_dwell';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'screen_name': screenName,
      if (screenClass != null) 'screen_class': screenClass!,
      'duration_ms': durationMs,
      'exit_action': exitAction.wireValue,
      if (nextScreenName != null) 'next_screen_name': nextScreenName!,
    };
  }
}

class AccountDeleteStartedEvent extends AnalyticsEvent {
  const AccountDeleteStartedEvent({required this.isPremium});

  final bool isPremium;

  @override
  String get eventName => 'account_delete_started';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'is_premium': isPremium ? 1 : 0};
  }
}

class AccountDeleteCancelledEvent extends AnalyticsEvent {
  const AccountDeleteCancelledEvent({required this.stage});

  final String stage;

  @override
  String get eventName => 'account_delete_cancelled';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'stage': stage};
  }
}

class AccountDeleteFailedEvent extends AnalyticsEvent {
  const AccountDeleteFailedEvent({required this.reason});

  final AccountDeleteFailReasonValue reason;

  @override
  String get eventName => 'account_delete_failed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'reason': reason.wireValue};
  }
}

class AccountDeleteCompletedEvent extends AnalyticsEvent {
  const AccountDeleteCompletedEvent({this.durationMs});

  final int? durationMs;

  @override
  String get eventName => 'account_delete_completed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{if (durationMs != null) 'duration_ms': durationMs!};
  }
}

class SignInPromptShownEvent extends AnalyticsEvent {
  const SignInPromptShownEvent({required this.triggerSource});

  final String triggerSource;

  @override
  String get eventName => 'sign_in_prompt_shown';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'trigger_source': triggerSource};
  }
}

class SignInPromptResultEvent extends AnalyticsEvent {
  const SignInPromptResultEvent({
    required this.triggerSource,
    required this.result,
    this.authMethod,
    required this.durationMs,
  });

  final String triggerSource;
  final SignInPromptResultValue result;
  final AuthMethodValue? authMethod;
  final int durationMs;

  @override
  String get eventName => 'sign_in_prompt_result';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'trigger_source': triggerSource,
      'result': result.wireValue,
      if (authMethod != null) 'auth_method': authMethod!.wireValue,
      'duration_ms': durationMs,
    };
  }
}

class SessionEndedShownEvent extends AnalyticsEvent {
  const SessionEndedShownEvent({required this.guestAllowed});

  final bool guestAllowed;

  @override
  String get eventName => 'session_ended_shown';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'guest_allowed': guestAllowed ? 1 : 0};
  }
}

class SessionEndedActionEvent extends AnalyticsEvent {
  const SessionEndedActionEvent({required this.action, this.durationMs});

  final SessionEndedActionValue action;
  final int? durationMs;

  @override
  String get eventName => 'session_ended_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'action': action.wireValue, if (durationMs != null) 'duration_ms': durationMs!};
  }
}

class UsernameClaimResultEvent extends AnalyticsEvent {
  const UsernameClaimResultEvent({required this.result, required this.initial, this.errorCode});

  final BinaryResultValue result;
  final bool initial;
  final String? errorCode;

  @override
  String get eventName => 'username_claim_result';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'result': result.wireValue,
      'initial': initial ? 1 : 0,
      if (errorCode != null) 'error_code': errorCode!,
    };
  }
}

class ProfileSavedEvent extends AnalyticsEvent {
  const ProfileSavedEvent({required this.fieldsChanged, required this.result, this.errorCode});

  final String fieldsChanged;
  final BinaryResultValue result;
  final String? errorCode;

  @override
  String get eventName => 'profile_saved';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'fields_changed': fieldsChanged,
      'result': result.wireValue,
      if (errorCode != null) 'error_code': errorCode!,
    };
  }
}

class TrialTimelineActionEvent extends AnalyticsEvent {
  const TrialTimelineActionEvent({
    required this.source,
    required this.placement,
    required this.productId,
    required this.action,
    required this.durationMs,
    this.errorCode,
  });

  final String source;
  final String placement;
  final String productId;
  final TrialTimelineActionValue action;
  final int durationMs;
  final String? errorCode;

  @override
  String get eventName => 'trial_timeline_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'source': source,
      'placement': placement,
      'product_id': productId,
      'action': action.wireValue,
      'duration_ms': durationMs,
      if (errorCode != null) 'error_code': errorCode!,
    };
  }
}

class ManageSubscriptionTappedEvent extends AnalyticsEvent {
  const ManageSubscriptionTappedEvent({required this.source, required this.result});

  final String source;
  final ManageSubscriptionResultValue result;

  @override
  String get eventName => 'manage_subscription_tapped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source, 'result': result.wireValue};
  }
}

class PurchaseRestoreFailedEvent extends AnalyticsEvent {
  const PurchaseRestoreFailedEvent({required this.errorCode});

  final String errorCode;

  @override
  String get eventName => 'purchase_restore_failed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'error_code': errorCode};
  }
}

class CoinOperationFailedEvent extends AnalyticsEvent {
  const CoinOperationFailedEvent({required this.sourceTag, required this.errorCode});

  final String sourceTag;
  final String errorCode;

  @override
  String get eventName => 'coin_operation_failed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source_tag': sourceTag, 'error_code': errorCode};
  }
}

class CoinGateShownEvent extends AnalyticsEvent {
  const CoinGateShownEvent({
    required this.action,
    required this.phase,
    required this.cost,
    required this.balance,
    required this.canWatchAd,
  });

  final CoinSpendAction action;
  final String phase;
  final int cost;
  final int balance;
  final bool canWatchAd;

  @override
  String get eventName => 'coin_gate_shown';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action.wireValue,
      'phase': phase,
      'cost': cost,
      'balance': balance,
      'can_watch_ad': canWatchAd ? 1 : 0,
    };
  }
}

class CoinGateChoiceEvent extends AnalyticsEvent {
  const CoinGateChoiceEvent({
    required this.action,
    required this.choice,
    this.durationMs,
    this.phase,
    this.cost,
    this.balance,
    this.missing,
    this.canWatchAd,
    this.adsRemaining,
    this.sourceTag,
  });

  final CoinSpendAction action;
  final CoinGateChoiceValue choice;
  final int? durationMs;
  final String? phase;
  final int? cost;
  final int? balance;
  final int? missing;
  final bool? canWatchAd;
  final int? adsRemaining;
  final String? sourceTag;

  @override
  String get eventName => 'coin_gate_choice';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action.wireValue,
      'choice': choice.wireValue,
      if (durationMs != null) 'duration_ms': durationMs!,
      if (phase != null) 'phase': phase!,
      if (cost != null) 'cost': cost!,
      if (balance != null) 'balance': balance!,
      if (missing != null) 'missing': missing!,
      if (canWatchAd != null) 'can_watch_ad': canWatchAd! ? 1 : 0,
      if (adsRemaining != null) 'ads_remaining': adsRemaining!,
      if (sourceTag != null) 'source_tag': sourceTag!,
    };
  }
}

class ShareSheetOpenedEvent extends AnalyticsEvent {
  const ShareSheetOpenedEvent({
    required this.sourceContext,
    required this.format,
    required this.hasInstagram,
    required this.hasComputerLink,
  });

  final String sourceContext;
  final ShareFormatValue format;
  final bool hasInstagram;
  final bool hasComputerLink;

  @override
  String get eventName => 'share_sheet_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'source_context': sourceContext,
      'format': format.wireValue,
      'has_instagram': hasInstagram ? 1 : 0,
      'has_computer_link': hasComputerLink ? 1 : 0,
    };
  }
}

class ShareSheetDismissedEvent extends AnalyticsEvent {
  const ShareSheetDismissedEvent({required this.sourceContext, required this.format, required this.durationMs});

  final String sourceContext;
  final ShareFormatValue format;
  final int durationMs;

  @override
  String get eventName => 'share_sheet_dismissed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source_context': sourceContext, 'format': format.wireValue, 'duration_ms': durationMs};
  }
}

class ShareFormatChangedEvent extends AnalyticsEvent {
  const ShareFormatChangedEvent({required this.sourceContext, required this.fromFormat, required this.toFormat});

  final String sourceContext;
  final ShareFormatValue fromFormat;
  final ShareFormatValue toFormat;

  @override
  String get eventName => 'share_format_changed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'source_context': sourceContext,
      'from_format': fromFormat.wireValue,
      'to_format': toFormat.wireValue,
    };
  }
}

class ShareCardRenderFailedEvent extends AnalyticsEvent {
  const ShareCardRenderFailedEvent({required this.sourceContext, required this.format, this.errorType});

  final String sourceContext;
  final ShareFormatValue format;
  final String? errorType;

  @override
  String get eventName => 'share_card_render_failed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'source_context': sourceContext,
      'format': format.wireValue,
      if (errorType != null) 'error_type': errorType!,
    };
  }
}

class StoreUpdatePromptShownEvent extends AnalyticsEvent {
  const StoreUpdatePromptShownEvent({this.currentVersion});

  final String? currentVersion;

  @override
  String get eventName => 'store_update_prompt_shown';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{if (currentVersion != null) 'current_version': currentVersion!};
  }
}

class StoreUpdatePromptActionEvent extends AnalyticsEvent {
  const StoreUpdatePromptActionEvent({required this.action, this.durationMs});

  final StoreUpdatePromptActionValue action;
  final int? durationMs;

  @override
  String get eventName => 'store_update_prompt_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'action': action.wireValue, if (durationMs != null) 'duration_ms': durationMs!};
  }
}

class OtaDownloadSkippedEvent extends AnalyticsEvent {
  const OtaDownloadSkippedEvent({required this.reason, required this.patchNumber});

  final OtaSkipReasonValue reason;
  final int patchNumber;

  @override
  String get eventName => 'ota_download_skipped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'reason': reason.wireValue, 'patch_number': patchNumber};
  }
}

class ChangelogOpenedEvent extends AnalyticsEvent {
  const ChangelogOpenedEvent({this.result, required this.fullLinkTapped, this.durationMs});

  final BinaryResultValue? result;
  final bool fullLinkTapped;
  final int? durationMs;

  @override
  String get eventName => 'changelog_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      if (result != null) 'result': result!.wireValue,
      'full_link_tapped': fullLinkTapped ? 1 : 0,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class DeepLinkDeferredEvent extends AnalyticsEvent {
  const DeepLinkDeferredEvent({required this.targetType, required this.source});

  final TargetTypeValue targetType;
  final DeepLinkSourceValue source;

  @override
  String get eventName => 'deep_link_deferred';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'target_type': targetType.wireValue, 'source': source.wireValue};
  }
}

class NotFoundViewedEvent extends AnalyticsEvent {
  const NotFoundViewedEvent({this.path});

  final String? path;

  @override
  String get eventName => 'not_found_viewed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{if (path != null) 'path': path!};
  }
}

class ConnectivityChangedEvent extends AnalyticsEvent {
  const ConnectivityChangedEvent({required this.online, this.offlineDurationMs});

  final bool online;
  final int? offlineDurationMs;

  @override
  String get eventName => 'connectivity_changed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'online': online ? 1 : 0,
      if (offlineDurationMs != null) 'offline_duration_ms': offlineDurationMs!,
    };
  }
}

class OfflineAssetLimitHitEvent extends AnalyticsEvent {
  const OfflineAssetLimitHitEvent({required this.limitKind, required this.limitValue});

  final String limitKind;
  final int limitValue;

  @override
  String get eventName => 'offline_asset_limit_hit';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'limit_kind': limitKind, 'limit_value': limitValue};
  }
}

class ContentReportOpenedEvent extends AnalyticsEvent {
  const ContentReportOpenedEvent({required this.contentType});

  final String contentType;

  @override
  String get eventName => 'content_report_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'content_type': contentType};
  }
}

class ContentReportDismissedEvent extends AnalyticsEvent {
  const ContentReportDismissedEvent({required this.contentType, required this.hadReason, required this.durationMs});

  final String contentType;
  final bool hadReason;
  final int durationMs;

  @override
  String get eventName => 'content_report_dismissed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'content_type': contentType, 'had_reason': hadReason ? 1 : 0, 'duration_ms': durationMs};
  }
}

class StartupBootstrapCompletedEvent extends AnalyticsEvent {
  const StartupBootstrapCompletedEvent({
    required this.result,
    required this.durationMs,
    required this.isObsolete,
    this.isFirebaseReady,
    this.remoteConfigStatus,
  });

  final BinaryResultValue result;
  final int durationMs;
  final bool isObsolete;
  final bool? isFirebaseReady;
  final RemoteConfigStatusValue? remoteConfigStatus;

  @override
  String get eventName => 'startup_bootstrap_completed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'result': result.wireValue,
      'duration_ms': durationMs,
      'is_obsolete': isObsolete ? 1 : 0,
      if (isFirebaseReady != null) 'is_firebase_ready': isFirebaseReady! ? 1 : 0,
      if (remoteConfigStatus != null) 'remote_config_status': remoteConfigStatus!.wireValue,
    };
  }
}

class OldVersionViewedEvent extends AnalyticsEvent {
  const OldVersionViewedEvent({required this.currentVersion, required this.apkOffered});

  final String currentVersion;
  final bool apkOffered;

  @override
  String get eventName => 'old_version_viewed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'current_version': currentVersion, 'apk_offered': apkOffered ? 1 : 0};
  }
}

class OldVersionUpdateTappedEvent extends AnalyticsEvent {
  const OldVersionUpdateTappedEvent({required this.currentVersion});

  final String currentVersion;

  @override
  String get eventName => 'old_version_update_tapped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'current_version': currentVersion};
  }
}

class OnboardingStepViewedEvent extends AnalyticsEvent {
  const OnboardingStepViewedEvent({required this.stepId, required this.stepIndex, this.isGuest});

  final String stepId;
  final int stepIndex;
  final bool? isGuest;

  @override
  String get eventName => 'onboarding_step_viewed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'step_id': stepId,
      'step_index': stepIndex,
      if (isGuest != null) 'is_guest': isGuest! ? 1 : 0,
    };
  }
}

class OnboardingStepExitedEvent extends AnalyticsEvent {
  const OnboardingStepExitedEvent({
    required this.stepId,
    required this.stepIndex,
    required this.action,
    required this.durationMs,
  });

  final String stepId;
  final int stepIndex;
  final OnboardingStepActionValue action;
  final int durationMs;

  @override
  String get eventName => 'onboarding_step_exited';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'step_id': stepId,
      'step_index': stepIndex,
      'action': action.wireValue,
      'duration_ms': durationMs,
    };
  }
}

class OnboardingStepAbandonedEvent extends AnalyticsEvent {
  const OnboardingStepAbandonedEvent({
    required this.stepId,
    required this.stepIndex,
    required this.durationMs,
    required this.reason,
    this.isGuest,
  });

  final String stepId;
  final int stepIndex;
  final int durationMs;
  final String reason;
  final bool? isGuest;

  @override
  String get eventName => 'onboarding_step_abandoned';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'step_id': stepId,
      'step_index': stepIndex,
      'duration_ms': durationMs,
      'reason': reason,
      if (isGuest != null) 'is_guest': isGuest! ? 1 : 0,
    };
  }
}

class OnboardingErrorShownEvent extends AnalyticsEvent {
  const OnboardingErrorShownEvent({required this.stepId, required this.errorType, this.isRetry});

  final String stepId;
  final String errorType;
  final bool? isRetry;

  @override
  String get eventName => 'onboarding_error_shown';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'step_id': stepId,
      'error_type': errorType,
      if (isRetry != null) 'is_retry': isRetry! ? 1 : 0,
    };
  }
}

class TasteQuizAbandonedEvent extends AnalyticsEvent {
  const TasteQuizAbandonedEvent({
    required this.source,
    required this.roundsCompleted,
    required this.totalRounds,
    required this.durationMs,
    required this.phase,
  });

  final TasteQuizSource source;
  final int roundsCompleted;
  final int totalRounds;
  final int durationMs;
  final String phase;

  @override
  String get eventName => 'taste_quiz_abandoned';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'source': source.wireValue,
      'rounds_completed': roundsCompleted,
      'total_rounds': totalRounds,
      'duration_ms': durationMs,
      'phase': phase,
    };
  }
}

class DeepLinkInputOpenedEvent extends AnalyticsEvent {
  const DeepLinkInputOpenedEvent({required this.workflow});

  final String workflow;

  @override
  String get eventName => 'deep_link_input_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'workflow': workflow};
  }
}

class DeepLinkInputSubmittedEvent extends AnalyticsEvent {
  const DeepLinkInputSubmittedEvent({
    required this.workflow,
    required this.result,
    required this.durationMs,
    required this.cancelled,
  });

  final String workflow;
  final EventResultValue result;
  final int durationMs;
  final bool cancelled;

  @override
  String get eventName => 'deep_link_input_submitted';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'workflow': workflow,
      'result': result.wireValue,
      'duration_ms': durationMs,
      'cancelled': cancelled ? 1 : 0,
    };
  }
}

class TuneFeedSavedEvent extends AnalyticsEvent {
  const TuneFeedSavedEvent({
    required this.interestsCount,
    required this.feedMix,
    required this.hideAi,
    required this.result,
    required this.durationMs,
  });

  final int interestsCount;
  final String feedMix;
  final bool hideAi;
  final BinaryResultValue result;
  final int durationMs;

  @override
  String get eventName => 'tune_feed_saved';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'interests_count': interestsCount,
      'feed_mix': feedMix,
      'hide_ai': hideAi ? 1 : 0,
      'result': result.wireValue,
      'duration_ms': durationMs,
    };
  }
}

class FeedChipExposedEvent extends AnalyticsEvent {
  const FeedChipExposedEvent({required this.chip, required this.isRestored, required this.isGuest});

  final HomeFeedChip chip;
  final bool isRestored;
  final bool isGuest;

  @override
  String get eventName => 'feed_chip_exposed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'chip': chip.wireValue, 'is_restored': isRestored ? 1 : 0, 'is_guest': isGuest ? 1 : 0};
  }
}

class FeedChipDwellEvent extends AnalyticsEvent {
  const FeedChipDwellEvent({
    required this.chip,
    required this.durationMs,
    required this.itemsOpened,
    this.timeToFirstOpenMs,
  });

  final HomeFeedChip chip;
  final int durationMs;
  final int itemsOpened;
  final int? timeToFirstOpenMs;

  @override
  String get eventName => 'feed_chip_dwell';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'chip': chip.wireValue,
      'duration_ms': durationMs,
      'items_opened': itemsOpened,
      if (timeToFirstOpenMs != null) 'time_to_first_open_ms': timeToFirstOpenMs!,
    };
  }
}

class FeedPullRefreshEvent extends AnalyticsEvent {
  const FeedPullRefreshEvent({required this.surface, this.chip, this.sourceContext});

  final AnalyticsSurfaceValue surface;
  final HomeFeedChip? chip;
  final String? sourceContext;

  @override
  String get eventName => 'feed_pull_refresh';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'surface': surface.wireValue,
      if (chip != null) 'chip': chip!.wireValue,
      if (sourceContext != null) 'source_context': sourceContext!,
    };
  }
}

class FeedTuneTappedEvent extends AnalyticsEvent {
  const FeedTuneTappedEvent({required this.chip});

  final HomeFeedChip chip;

  @override
  String get eventName => 'feed_tune_tapped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'chip': chip.wireValue};
  }
}

class FeedCarouselSwipedEvent extends AnalyticsEvent {
  const FeedCarouselSwipedEvent({required this.fromIndex, required this.toIndex, this.fromCard, this.toCard});

  final int fromIndex;
  final int toIndex;
  final String? fromCard;
  final String? toCard;

  @override
  String get eventName => 'feed_carousel_swiped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'from_index': fromIndex,
      'to_index': toIndex,
      if (fromCard != null) 'from_card': fromCard!,
      if (toCard != null) 'to_card': toCard!,
    };
  }
}

class FeedDropSlideTappedEvent extends AnalyticsEvent {
  const FeedDropSlideTappedEvent({required this.dropId, this.index});

  final String dropId;
  final int? index;

  @override
  String get eventName => 'feed_drop_slide_tapped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'drop_id': dropId, if (index != null) 'index': index!};
  }
}

class FeedLessLikeThisEvent extends AnalyticsEvent {
  const FeedLessLikeThisEvent({required this.itemId, required this.provider, required this.undone, this.index});

  final String itemId;
  final String provider;
  final bool undone;
  final int? index;

  @override
  String get eventName => 'feed_less_like_this';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'item_id': itemId,
      'provider': provider,
      'undone': undone ? 1 : 0,
      if (index != null) 'index': index!,
    };
  }
}

class FeedEmptyCtaTappedEvent extends AnalyticsEvent {
  const FeedEmptyCtaTappedEvent({required this.surface, required this.cta, this.chip});

  final AnalyticsSurfaceValue surface;
  final String cta;
  final HomeFeedChip? chip;

  @override
  String get eventName => 'feed_empty_cta_tapped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'surface': surface.wireValue, 'cta': cta, if (chip != null) 'chip': chip!.wireValue};
  }
}

class QuickActionMenuOpenedEvent extends AnalyticsEvent {
  const QuickActionMenuOpenedEvent({
    required this.itemId,
    required this.provider,
    required this.surface,
    required this.actionCount,
  });

  final String itemId;
  final String provider;
  final AnalyticsSurfaceValue surface;
  final int actionCount;

  @override
  String get eventName => 'quick_action_menu_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'item_id': itemId,
      'provider': provider,
      'surface': surface.wireValue,
      'action_count': actionCount,
    };
  }
}

class QuickActionSelectedEvent extends AnalyticsEvent {
  const QuickActionSelectedEvent({
    required this.action,
    required this.itemId,
    this.provider,
    required this.surface,
    required this.result,
  });

  final String action;
  final String itemId;
  final String? provider;
  final AnalyticsSurfaceValue surface;
  final QuickActionResultValue result;

  @override
  String get eventName => 'quick_action_selected';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      'item_id': itemId,
      if (provider != null) 'provider': provider!,
      'surface': surface.wireValue,
      'result': result.wireValue,
    };
  }
}

class ProviderFeedFetchedEvent extends AnalyticsEvent {
  const ProviderFeedFetchedEvent({
    required this.provider,
    required this.endpoint,
    required this.result,
    required this.durationMs,
    this.itemCount,
    this.page,
    this.fromCache,
    this.isStale,
    this.httpStatus,
    this.errorCode,
    this.rateLimitedEmpty,
  });

  final String provider;
  final String endpoint;
  final EventResultValue result;
  final int durationMs;
  final int? itemCount;
  final int? page;
  final bool? fromCache;
  final bool? isStale;
  final int? httpStatus;
  final String? errorCode;
  final bool? rateLimitedEmpty;

  @override
  String get eventName => 'provider_feed_fetched';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'provider': provider,
      'endpoint': endpoint,
      'result': result.wireValue,
      'duration_ms': durationMs,
      if (itemCount != null) 'item_count': itemCount!,
      if (page != null) 'page': page!,
      if (fromCache != null) 'from_cache': fromCache! ? 1 : 0,
      if (isStale != null) 'is_stale': isStale! ? 1 : 0,
      if (httpStatus != null) 'http_status': httpStatus!,
      if (errorCode != null) 'error_code': errorCode!,
      if (rateLimitedEmpty != null) 'rate_limited_empty': rateLimitedEmpty! ? 1 : 0,
    };
  }
}

class DiscoveryDwellEvent extends AnalyticsEvent {
  const DiscoveryDwellEvent({
    required this.surface,
    required this.durationMs,
    required this.itemsOpened,
    this.timeToFirstOpenMs,
    this.entityId,
  });

  final AnalyticsSurfaceValue surface;
  final int durationMs;
  final int itemsOpened;
  final int? timeToFirstOpenMs;
  final String? entityId;

  @override
  String get eventName => 'discovery_dwell';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'surface': surface.wireValue,
      'duration_ms': durationMs,
      'items_opened': itemsOpened,
      if (timeToFirstOpenMs != null) 'time_to_first_open_ms': timeToFirstOpenMs!,
      if (entityId != null) 'entity_id': entityId!,
    };
  }
}

class WotdArchiveOpenedEvent extends AnalyticsEvent {
  const WotdArchiveOpenedEvent({required this.source, this.wallId});

  final String source;
  final String? wallId;

  @override
  String get eventName => 'wotd_archive_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source, if (wallId != null) 'wall_id': wallId!};
  }
}

class WotdImageFailedEvent extends AnalyticsEvent {
  const WotdImageFailedEvent({required this.wallId, required this.retried});

  final String wallId;
  final bool retried;

  @override
  String get eventName => 'wotd_image_failed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'wall_id': wallId, 'retried': retried ? 1 : 0};
  }
}

class FollowingTopicsRowSeenEvent extends AnalyticsEvent {
  const FollowingTopicsRowSeenEvent({required this.topicCount, required this.newDotCount});

  final int topicCount;
  final int newDotCount;

  @override
  String get eventName => 'following_topics_row_seen';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'topic_count': topicCount, 'new_dot_count': newDotCount};
  }
}

class TopicChipTappedEvent extends AnalyticsEvent {
  const TopicChipTappedEvent({
    required this.kind,
    required this.topicId,
    required this.hasNewDot,
    required this.position,
    required this.source,
  });

  final String kind;
  final String topicId;
  final bool hasNewDot;
  final int position;
  final TopicFollowSourceValue source;

  @override
  String get eventName => 'topic_chip_tapped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'kind': kind,
      'topic_id': topicId,
      'has_new_dot': hasNewDot ? 1 : 0,
      'position': position,
      'source': source.wireValue,
    };
  }
}

class TopicFollowFailedEvent extends AnalyticsEvent {
  const TopicFollowFailedEvent({
    required this.kind,
    required this.topicId,
    required this.action,
    required this.outcome,
    required this.source,
    this.followedCount,
  });

  final String kind;
  final String topicId;
  final String action;
  final TopicFollowOutcomeValue outcome;
  final TopicFollowSourceValue source;
  final int? followedCount;

  @override
  String get eventName => 'topic_follow_failed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'kind': kind,
      'topic_id': topicId,
      'action': action,
      'outcome': outcome.wireValue,
      'source': source.wireValue,
      if (followedCount != null) 'followed_count': followedCount!,
    };
  }
}

class FollowedTopicsSheetDwellEvent extends AnalyticsEvent {
  const FollowedTopicsSheetDwellEvent({
    required this.durationMs,
    required this.topicCount,
    required this.unfollowedCount,
  });

  final int durationMs;
  final int topicCount;
  final int unfollowedCount;

  @override
  String get eventName => 'followed_topics_sheet_dwell';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'duration_ms': durationMs, 'topic_count': topicCount, 'unfollowed_count': unfollowedCount};
  }
}

class SearchSessionEndedEvent extends AnalyticsEvent {
  const SearchSessionEndedEvent({
    required this.durationMs,
    required this.queriesCount,
    required this.clicksCount,
    required this.abandonedZeroClick,
  });

  final int durationMs;
  final int queriesCount;
  final int clicksCount;
  final bool abandonedZeroClick;

  @override
  String get eventName => 'search_session_ended';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'duration_ms': durationMs,
      'queries_count': queriesCount,
      'clicks_count': clicksCount,
      'abandoned_zero_click': abandonedZeroClick ? 1 : 0,
    };
  }
}

class SearchEmptyShownEvent extends AnalyticsEvent {
  const SearchEmptyShownEvent({
    required this.provider,
    required this.queryLen,
    required this.hasFilters,
    this.fromPhoto,
    this.searchId,
  });

  final SearchProviderValue provider;
  final int queryLen;
  final bool hasFilters;
  final bool? fromPhoto;
  final String? searchId;

  @override
  String get eventName => 'search_empty_shown';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'provider': provider.wireValue,
      'query_len': queryLen,
      'has_filters': hasFilters ? 1 : 0,
      if (fromPhoto != null) 'from_photo': fromPhoto! ? 1 : 0,
      if (searchId != null) 'search_id': searchId!,
    };
  }
}

class SearchFilterChangedEvent extends AnalyticsEvent {
  const SearchFilterChangedEvent({
    required this.trigger,
    required this.filters,
    this.colorId,
    this.sort,
    required this.prismOnly,
    this.clearedAll,
    this.searchId,
  });

  final String trigger;
  final List<String> filters;
  final String? colorId;
  final String? sort;
  final bool prismOnly;
  final bool? clearedAll;
  final String? searchId;

  @override
  String get eventName => 'search_filter_changed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'trigger': trigger,
      'filters': filters,
      if (colorId != null) 'color_id': colorId!,
      if (sort != null) 'sort': sort!,
      'prism_only': prismOnly ? 1 : 0,
      if (clearedAll != null) 'cleared_all': clearedAll! ? 1 : 0,
      if (searchId != null) 'search_id': searchId!,
    };
  }
}

class SearchSuggestionTappedEvent extends AnalyticsEvent {
  const SearchSuggestionTappedEvent({required this.kind, required this.queryLen, this.position, this.label});

  final SearchSuggestionKindValue kind;
  final int queryLen;
  final int? position;
  final String? label;

  @override
  String get eventName => 'search_suggestion_tapped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'kind': kind.wireValue,
      'query_len': queryLen,
      if (position != null) 'position': position!,
      if (label != null) 'label': label!,
    };
  }
}

class PhotoSearchFunnelEvent extends AnalyticsEvent {
  const PhotoSearchFunnelEvent({
    required this.step,
    required this.result,
    required this.signedIn,
    this.latencyMs,
    this.errorCode,
    this.searchId,
  });

  final String step;
  final EventResultValue result;
  final bool signedIn;
  final int? latencyMs;
  final String? errorCode;
  final String? searchId;

  @override
  String get eventName => 'photo_search_funnel';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'step': step,
      'result': result.wireValue,
      'signed_in': signedIn ? 1 : 0,
      if (latencyMs != null) 'latency_ms': latencyMs!,
      if (errorCode != null) 'error_code': errorCode!,
      if (searchId != null) 'search_id': searchId!,
    };
  }
}

class SearchWallRequestTappedEvent extends AnalyticsEvent {
  const SearchWallRequestTappedEvent({
    required this.context,
    required this.queryLen,
    required this.resultCount,
    this.searchId,
  });

  final String context;
  final int queryLen;
  final int resultCount;
  final String? searchId;

  @override
  String get eventName => 'search_wall_request_tapped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'context': context,
      'query_len': queryLen,
      'result_count': resultCount,
      if (searchId != null) 'search_id': searchId!,
    };
  }
}

class UserSearchResultsLoadedEvent extends AnalyticsEvent {
  const UserSearchResultsLoadedEvent({
    required this.queryLen,
    required this.resultCount,
    required this.result,
    required this.durationMs,
    this.searchId,
  });

  final int queryLen;
  final int resultCount;
  final EventResultValue result;
  final int durationMs;
  final String? searchId;

  @override
  String get eventName => 'user_search_results_loaded';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'query_len': queryLen,
      'result_count': resultCount,
      'result': result.wireValue,
      'duration_ms': durationMs,
      if (searchId != null) 'search_id': searchId!,
    };
  }
}

class SearchResultClickedEvent extends AnalyticsEvent {
  const SearchResultClickedEvent({
    required this.itemId,
    required this.provider,
    required this.position,
    this.timeToClickMs,
    required this.queryLen,
    this.searchId,
    this.section,
    this.fromPhoto,
  });

  final String itemId;
  final SearchProviderValue provider;
  final int position;
  final int? timeToClickMs;
  final int queryLen;
  final String? searchId;
  final String? section;
  final bool? fromPhoto;

  @override
  String get eventName => 'search_result_clicked';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'item_id': itemId,
      'provider': provider.wireValue,
      'position': position,
      if (timeToClickMs != null) 'time_to_click_ms': timeToClickMs!,
      'query_len': queryLen,
      if (searchId != null) 'search_id': searchId!,
      if (section != null) 'section': section!,
      if (fromPhoto != null) 'from_photo': fromPhoto! ? 1 : 0,
    };
  }
}

class WallpaperDetailDwellEvent extends AnalyticsEvent {
  const WallpaperDetailDwellEvent({
    required this.itemId,
    required this.provider,
    this.source,
    required this.swipeIndex,
    required this.durationMs,
    required this.didApply,
    required this.didDownload,
    required this.didFavourite,
    required this.didShare,
    required this.didEdit,
  });

  final String itemId;
  final String provider;
  final String? source;
  final int swipeIndex;
  final int durationMs;
  final bool didApply;
  final bool didDownload;
  final bool didFavourite;
  final bool didShare;
  final bool didEdit;

  @override
  String get eventName => 'wallpaper_detail_dwell';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'item_id': itemId,
      'provider': provider,
      if (source != null) 'source': source!,
      'swipe_index': swipeIndex,
      'duration_ms': durationMs,
      'did_apply': didApply ? 1 : 0,
      'did_download': didDownload ? 1 : 0,
      'did_favourite': didFavourite ? 1 : 0,
      'did_share': didShare ? 1 : 0,
      'did_edit': didEdit ? 1 : 0,
    };
  }
}

class WallpaperDetailSwipedEvent extends AnalyticsEvent {
  const WallpaperDetailSwipedEvent({
    required this.direction,
    required this.swipeIndex,
    required this.itemId,
    this.provider,
  });

  final SwipeDirectionValue direction;
  final int swipeIndex;
  final String itemId;
  final String? provider;

  @override
  String get eventName => 'wallpaper_detail_swiped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'direction': direction.wireValue,
      'swipe_index': swipeIndex,
      'item_id': itemId,
      if (provider != null) 'provider': provider!,
    };
  }
}

class WallpaperImageLoadResultEvent extends AnalyticsEvent {
  const WallpaperImageLoadResultEvent({
    required this.itemId,
    required this.provider,
    required this.result,
    required this.durationMs,
    required this.isRetry,
  });

  final String itemId;
  final String provider;
  final BinaryResultValue result;
  final int durationMs;
  final bool isRetry;

  @override
  String get eventName => 'wallpaper_image_load_result';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'item_id': itemId,
      'provider': provider,
      'result': result.wireValue,
      'duration_ms': durationMs,
      'is_retry': isRetry ? 1 : 0,
    };
  }
}

class SimilarWallsShownEvent extends AnalyticsEvent {
  const SimilarWallsShownEvent({
    required this.itemId,
    required this.provider,
    required this.itemCount,
    required this.kind,
  });

  final String itemId;
  final String provider;
  final int itemCount;
  final String kind;

  @override
  String get eventName => 'similar_walls_shown';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'item_id': itemId, 'provider': provider, 'item_count': itemCount, 'kind': kind};
  }
}

class SimilarWallTappedEvent extends AnalyticsEvent {
  const SimilarWallTappedEvent({
    required this.sourceItemId,
    required this.itemId,
    required this.provider,
    required this.position,
  });

  final String sourceItemId;
  final String itemId;
  final String provider;
  final int position;

  @override
  String get eventName => 'similar_wall_tapped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'source_item_id': sourceItemId,
      'item_id': itemId,
      'provider': provider,
      'position': position,
    };
  }
}

class CreatorAttributionTappedEvent extends AnalyticsEvent {
  const CreatorAttributionTappedEvent({this.itemId, required this.provenance, required this.target});

  final String? itemId;
  final String provenance;
  final String target;

  @override
  String get eventName => 'creator_attribution_tapped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{if (itemId != null) 'item_id': itemId!, 'provenance': provenance, 'target': target};
  }
}

class WallpaperFilterSessionEvent extends AnalyticsEvent {
  const WallpaperFilterSessionEvent({
    required this.durationMs,
    required this.applied,
    this.filterName,
    required this.cancelled,
    this.cropped,
    this.adjusted,
    this.action,
  });

  final int durationMs;
  final bool applied;
  final String? filterName;
  final bool cancelled;
  final bool? cropped;
  final bool? adjusted;
  final String? action;

  @override
  String get eventName => 'wallpaper_filter_session';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'duration_ms': durationMs,
      'applied': applied ? 1 : 0,
      if (filterName != null) 'filter_name': filterName!,
      'cancelled': cancelled ? 1 : 0,
      if (cropped != null) 'cropped': cropped! ? 1 : 0,
      if (adjusted != null) 'adjusted': adjusted! ? 1 : 0,
      if (action != null) 'action': action!,
    };
  }
}

class WallpaperFilterActionOutcomeEvent extends AnalyticsEvent {
  const WallpaperFilterActionOutcomeEvent({required this.action, required this.result, this.reason});

  final String action;
  final EventResultValue result;
  final String? reason;

  @override
  String get eventName => 'wallpaper_filter_action_outcome';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'action': action, 'result': result.wireValue, if (reason != null) 'reason': reason!};
  }
}

class WallpaperHistoryOpenedEvent extends AnalyticsEvent {
  const WallpaperHistoryOpenedEvent({required this.itemCount, required this.isEmpty, required this.segment});

  final int itemCount;
  final bool isEmpty;
  final String segment;

  @override
  String get eventName => 'wallpaper_history_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'item_count': itemCount, 'is_empty': isEmpty ? 1 : 0, 'segment': segment};
  }
}

class WallpaperHistoryItemTappedEvent extends AnalyticsEvent {
  const WallpaperHistoryItemTappedEvent({
    required this.itemId,
    required this.position,
    required this.segment,
    required this.provider,
  });

  final String itemId;
  final int position;
  final String segment;
  final String provider;

  @override
  String get eventName => 'wallpaper_history_item_tapped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'item_id': itemId, 'position': position, 'segment': segment, 'provider': provider};
  }
}

class WallpaperHistoryClearedEvent extends AnalyticsEvent {
  const WallpaperHistoryClearedEvent({required this.segment, required this.count, required this.result});

  final String segment;
  final int count;
  final EventResultValue result;

  @override
  String get eventName => 'wallpaper_history_cleared';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'segment': segment, 'count': count, 'result': result.wireValue};
  }
}

class WallpaperHistoryItemDeletedEvent extends AnalyticsEvent {
  const WallpaperHistoryItemDeletedEvent({required this.itemId, required this.provider, required this.undone});

  final String itemId;
  final String provider;
  final bool undone;

  @override
  String get eventName => 'wallpaper_history_item_deleted';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'item_id': itemId, 'provider': provider, 'undone': undone ? 1 : 0};
  }
}

class WallpaperHistorySegmentChangedEvent extends AnalyticsEvent {
  const WallpaperHistorySegmentChangedEvent({required this.segment, required this.itemCount});

  final String segment;
  final int itemCount;

  @override
  String get eventName => 'wallpaper_history_segment_changed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'segment': segment, 'item_count': itemCount};
  }
}

class ReadabilityCheckedEvent extends AnalyticsEvent {
  const ReadabilityCheckedEvent({
    required this.zone,
    required this.scoreBucket,
    required this.needsFix,
    this.surface,
    this.durationMs,
    this.cacheHit,
    this.itemId,
  });

  final ReadabilityZone zone;
  final int scoreBucket;
  final bool needsFix;
  final String? surface;
  final int? durationMs;
  final bool? cacheHit;
  final String? itemId;

  @override
  String get eventName => 'readability_checked';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'zone': zone.wireValue,
      'score_bucket': scoreBucket,
      'needs_fix': needsFix ? 1 : 0,
      if (surface != null) 'surface': surface!,
      if (durationMs != null) 'duration_ms': durationMs!,
      if (cacheHit != null) 'cache_hit': cacheHit! ? 1 : 0,
      if (itemId != null) 'item_id': itemId!,
    };
  }
}

class ReadabilityFixDismissedEvent extends AnalyticsEvent {
  const ReadabilityFixDismissedEvent({
    required this.zone,
    required this.fixKind,
    this.surface,
    this.durationMs,
    this.previewFailed,
  });

  final ReadabilityZone zone;
  final ReadabilityFixKind fixKind;
  final String? surface;
  final int? durationMs;
  final bool? previewFailed;

  @override
  String get eventName => 'readability_fix_dismissed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'zone': zone.wireValue,
      'fix_kind': fixKind.wireValue,
      if (surface != null) 'surface': surface!,
      if (durationMs != null) 'duration_ms': durationMs!,
      if (previewFailed != null) 'preview_failed': previewFailed! ? 1 : 0,
    };
  }
}

class ReadabilitySettingToggledEvent extends AnalyticsEvent {
  const ReadabilitySettingToggledEvent({required this.enabled});

  final bool enabled;

  @override
  String get eventName => 'readability_setting_toggled';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'enabled': enabled ? 1 : 0};
  }
}

class ReadabilityAdjustmentCompletedEvent extends AnalyticsEvent {
  const ReadabilityAdjustmentCompletedEvent({required this.control, required this.valueBucket, required this.surface});

  final String control;
  final int valueBucket;
  final String surface;

  @override
  String get eventName => 'readability_adjustment_completed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'control': control, 'value_bucket': valueBucket, 'surface': surface};
  }
}

class WallpaperPositionSessionEvent extends AnalyticsEvent {
  const WallpaperPositionSessionEvent({
    required this.source,
    required this.durationMs,
    required this.adjusted,
    required this.zoomed,
    required this.panned,
    required this.result,
    this.fit,
    this.resetCount,
    this.loadMs,
    this.renderMs,
  });

  final String source;
  final int durationMs;
  final bool adjusted;
  final bool zoomed;
  final bool panned;
  final WallpaperPositionResultValue result;
  final String? fit;
  final int? resetCount;
  final int? loadMs;
  final int? renderMs;

  @override
  String get eventName => 'wallpaper_position_session';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'source': source,
      'duration_ms': durationMs,
      'adjusted': adjusted ? 1 : 0,
      'zoomed': zoomed ? 1 : 0,
      'panned': panned ? 1 : 0,
      'result': result.wireValue,
      if (fit != null) 'fit': fit!,
      if (resetCount != null) 'reset_count': resetCount!,
      if (loadMs != null) 'load_ms': loadMs!,
      if (renderMs != null) 'render_ms': renderMs!,
    };
  }
}

class HomeFitSessionEvent extends AnalyticsEvent {
  const HomeFitSessionEvent({
    required this.durationMs,
    required this.isUpdate,
    required this.result,
    this.detectMs,
    this.fixedCells,
  });

  final int durationMs;
  final bool isUpdate;
  final String result;
  final int? detectMs;
  final int? fixedCells;

  @override
  String get eventName => 'home_fit_session';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'duration_ms': durationMs,
      'is_update': isUpdate ? 1 : 0,
      'result': result,
      if (detectMs != null) 'detect_ms': detectMs!,
      if (fixedCells != null) 'fixed_cells': fixedCells!,
    };
  }
}

class LiveWallpaperStylePreviewedEvent extends AnalyticsEvent {
  const LiveWallpaperStylePreviewedEvent({required this.style, required this.mode, required this.isLocked});

  final LiveWallpaperStyleValue style;
  final String mode;
  final bool isLocked;

  @override
  String get eventName => 'live_wallpaper_style_previewed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'style': style.wireValue, 'mode': mode, 'is_locked': isLocked ? 1 : 0};
  }
}

class LiveWallpaperSessionEvent extends AnalyticsEvent {
  const LiveWallpaperSessionEvent({
    required this.durationMs,
    required this.applied,
    required this.mode,
    this.style,
    this.confirmedTarget,
    required this.abandoned,
    this.outcome,
  });

  final int durationMs;
  final bool applied;
  final String mode;
  final LiveWallpaperStyleValue? style;
  final WallpaperTarget? confirmedTarget;
  final bool abandoned;
  final String? outcome;

  @override
  String get eventName => 'live_wallpaper_session';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'duration_ms': durationMs,
      'applied': applied ? 1 : 0,
      'mode': mode,
      if (style != null) 'style': style!.wireValue,
      if (confirmedTarget != null) 'confirmed_target': confirmedTarget!.wireValue,
      'abandoned': abandoned ? 1 : 0,
      if (outcome != null) 'outcome': outcome!,
    };
  }
}

class LivePhotoSheetSessionEvent extends AnalyticsEvent {
  const LivePhotoSheetSessionEvent({
    required this.wallId,
    required this.durationMs,
    required this.exported,
    required this.style,
    required this.abandoned,
  });

  final String wallId;
  final int durationMs;
  final bool exported;
  final LiveWallpaperStyleValue style;
  final bool abandoned;

  @override
  String get eventName => 'live_photo_sheet_session';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'wall_id': wallId,
      'duration_ms': durationMs,
      'exported': exported ? 1 : 0,
      'style': style.wireValue,
      'abandoned': abandoned ? 1 : 0,
    };
  }
}

class LivePhotoStyleSelectedEvent extends AnalyticsEvent {
  const LivePhotoStyleSelectedEvent({required this.wallId, required this.style, required this.isLocked});

  final String wallId;
  final LiveWallpaperStyleValue style;
  final bool isLocked;

  @override
  String get eventName => 'live_photo_style_selected';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'wall_id': wallId, 'style': style.wireValue, 'is_locked': isLocked ? 1 : 0};
  }
}

class WatchSetOpenedEvent extends AnalyticsEvent {
  const WatchSetOpenedEvent({
    required this.itemId,
    required this.initialStep,
    required this.hasDesktop,
    required this.hasDepthMap,
    required this.isPremium,
  });

  final String itemId;
  final WatchSetStepValue initialStep;
  final bool hasDesktop;
  final bool hasDepthMap;
  final bool isPremium;

  @override
  String get eventName => 'watch_set_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'item_id': itemId,
      'initial_step': initialStep.wireValue,
      'has_desktop': hasDesktop ? 1 : 0,
      'has_depth_map': hasDepthMap ? 1 : 0,
      'is_premium': isPremium ? 1 : 0,
    };
  }
}

class WatchFormatChangedEvent extends AnalyticsEvent {
  const WatchFormatChangedEvent({required this.watchType, required this.isFirstPick});

  final WatchFormat watchType;
  final bool isFirstPick;

  @override
  String get eventName => 'watch_format_changed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'watch_type': watchType.wireValue, 'is_first_pick': isFirstPick ? 1 : 0};
  }
}

class WatchCropSessionEvent extends AnalyticsEvent {
  const WatchCropSessionEvent({
    required this.watchType,
    required this.durationMs,
    required this.result,
    required this.resetCount,
  });

  final WatchFormat watchType;
  final int durationMs;
  final String result;
  final int resetCount;

  @override
  String get eventName => 'watch_crop_session';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'watch_type': watchType.wireValue,
      'duration_ms': durationMs,
      'result': result,
      'reset_count': resetCount,
    };
  }
}

class WatchDepthDetectionResultEvent extends AnalyticsEvent {
  const WatchDepthDetectionResultEvent({
    required this.itemId,
    required this.found,
    required this.durationMs,
    required this.timedOut,
  });

  final String itemId;
  final bool found;
  final int durationMs;
  final bool timedOut;

  @override
  String get eventName => 'watch_depth_detection_result';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'item_id': itemId,
      'found': found ? 1 : 0,
      'duration_ms': durationMs,
      'timed_out': timedOut ? 1 : 0,
    };
  }
}

class WatchRenderResultEvent extends AnalyticsEvent {
  const WatchRenderResultEvent({
    required this.itemId,
    required this.watchType,
    required this.result,
    required this.durationMs,
    required this.timedOut,
  });

  final String itemId;
  final WatchFormat watchType;
  final BinaryResultValue result;
  final int durationMs;
  final bool timedOut;

  @override
  String get eventName => 'watch_render_result';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'item_id': itemId,
      'watch_type': watchType.wireValue,
      'result': result.wireValue,
      'duration_ms': durationMs,
      'timed_out': timedOut ? 1 : 0,
    };
  }
}

class WatchGuideCtaTappedEvent extends AnalyticsEvent {
  const WatchGuideCtaTappedEvent({required this.watchType, required this.action, this.opened});

  final WatchFormat watchType;
  final String action;
  final bool? opened;

  @override
  String get eventName => 'watch_guide_cta_tapped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'watch_type': watchType.wireValue,
      'action': action,
      if (opened != null) 'opened': opened! ? 1 : 0,
    };
  }
}

class WatchSetDismissedEvent extends AnalyticsEvent {
  const WatchSetDismissedEvent({
    required this.itemId,
    required this.step,
    required this.durationMs,
    required this.saved,
  });

  final String itemId;
  final WatchSetStepValue step;
  final int durationMs;
  final bool saved;

  @override
  String get eventName => 'watch_set_dismissed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'item_id': itemId,
      'step': step.wireValue,
      'duration_ms': durationMs,
      'saved': saved ? 1 : 0,
    };
  }
}

class DayNightPickSheetOutcomeEvent extends AnalyticsEvent {
  const DayNightPickSheetOutcomeEvent({required this.itemId, required this.action, this.openedScreen});

  final String itemId;
  final String action;
  final bool? openedScreen;

  @override
  String get eventName => 'day_night_pick_sheet_outcome';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'item_id': itemId,
      'action': action,
      if (openedScreen != null) 'opened_screen': openedScreen! ? 1 : 0,
    };
  }
}

class DayNightConfigChangedEvent extends AnalyticsEvent {
  const DayNightConfigChangedEvent({required this.field, this.target, this.dayStartMinutes, this.nightStartMinutes});

  final String field;
  final WallpaperTarget? target;
  final int? dayStartMinutes;
  final int? nightStartMinutes;

  @override
  String get eventName => 'day_night_config_changed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'field': field,
      if (target != null) 'target': target!.wireValue,
      if (dayStartMinutes != null) 'day_start_minutes': dayStartMinutes!,
      if (nightStartMinutes != null) 'night_start_minutes': nightStartMinutes!,
    };
  }
}

class DayNightIssueShownEvent extends AnalyticsEvent {
  const DayNightIssueShownEvent({required this.issue, this.publishDurationMs});

  final String issue;
  final int? publishDurationMs;

  @override
  String get eventName => 'day_night_issue_shown';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'issue': issue, if (publishDurationMs != null) 'publish_duration_ms': publishDurationMs!};
  }
}

class DayNightProGateEvent extends AnalyticsEvent {
  const DayNightProGateEvent({required this.action});

  final String action;

  @override
  String get eventName => 'day_night_pro_gate';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'action': action};
  }
}

class DayNightShortcutsLaunchEvent extends AnalyticsEvent {
  const DayNightShortcutsLaunchEvent({required this.opened, required this.legacyIos});

  final bool opened;
  final bool legacyIos;

  @override
  String get eventName => 'day_night_shortcuts_launch';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'opened': opened ? 1 : 0, 'legacy_ios': legacyIos ? 1 : 0};
  }
}

class AutoRotateModeConflictEvent extends AnalyticsEvent {
  const AutoRotateModeConflictEvent({required this.requestedMode, required this.confirmed});

  final String requestedMode;
  final bool confirmed;

  @override
  String get eventName => 'auto_rotate_mode_conflict';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'requested_mode': requestedMode, 'confirmed': confirmed ? 1 : 0};
  }
}

class AutoRotateConfigUpdatedEvent extends AnalyticsEvent {
  const AutoRotateConfigUpdatedEvent({
    required this.field,
    required this.isRunning,
    this.intervalMinutes,
    this.target,
    this.source,
    this.chargingOnly,
  });

  final String field;
  final bool isRunning;
  final int? intervalMinutes;
  final WallpaperTarget? target;
  final String? source;
  final bool? chargingOnly;

  @override
  String get eventName => 'auto_rotate_config_updated';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'field': field,
      'is_running': isRunning ? 1 : 0,
      if (intervalMinutes != null) 'interval_minutes': intervalMinutes!,
      if (target != null) 'target': target!.wireValue,
      if (source != null) 'source': source!,
      if (chargingOnly != null) 'charging_only': chargingOnly! ? 1 : 0,
    };
  }
}

class AutoRotatePassActionEvent extends AnalyticsEvent {
  const AutoRotatePassActionEvent({required this.action, this.cost});

  final AutoRotatePassActionKindValue action;
  final int? cost;

  @override
  String get eventName => 'auto_rotate_pass_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'action': action.wireValue, if (cost != null) 'cost': cost!};
  }
}

class AutoRotateFrictionEvent extends AnalyticsEvent {
  const AutoRotateFrictionEvent({required this.kind, this.source, this.errorCode, this.itemCount});

  final String kind;
  final String? source;
  final String? errorCode;
  final int? itemCount;

  @override
  String get eventName => 'auto_rotate_friction';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'kind': kind,
      if (source != null) 'source': source!,
      if (errorCode != null) 'error_code': errorCode!,
      if (itemCount != null) 'item_count': itemCount!,
    };
  }
}

class CoinGateRewardQuoteEvent extends AnalyticsEvent {
  const CoinGateRewardQuoteEvent({
    required this.outcome,
    required this.rewardCoins,
    required this.estimatedCoins,
    this.sourceTag,
  });

  final String outcome;
  final int rewardCoins;
  final int estimatedCoins;
  final String? sourceTag;

  @override
  String get eventName => 'coin_gate_reward_quote';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'outcome': outcome,
      'reward_coins': rewardCoins,
      'estimated_coins': estimatedCoins,
      if (sourceTag != null) 'source_tag': sourceTag!,
    };
  }
}

class CoinGateRefundResultEvent extends AnalyticsEvent {
  const CoinGateRefundResultEvent({
    required this.action,
    required this.result,
    this.reason,
    this.sourceTag,
    this.amount,
  });

  final CoinSpendAction action;
  final String result;
  final String? reason;
  final String? sourceTag;
  final int? amount;

  @override
  String get eventName => 'coin_gate_refund_result';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action.wireValue,
      'result': result,
      if (reason != null) 'reason': reason!,
      if (sourceTag != null) 'source_tag': sourceTag!,
      if (amount != null) 'amount': amount!,
    };
  }
}

class AdDailyCapHitEvent extends AnalyticsEvent {
  const AdDailyCapHitEvent({required this.surface, this.sourceTag});

  final String surface;
  final String? sourceTag;

  @override
  String get eventName => 'ad_daily_cap_hit';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'surface': surface, if (sourceTag != null) 'source_tag': sourceTag!};
  }
}

class AdInterstitialOutcomeEvent extends AnalyticsEvent {
  const AdInterstitialOutcomeEvent({required this.outcome, required this.placement, this.durationMs});

  final String outcome;
  final String placement;
  final int? durationMs;

  @override
  String get eventName => 'ad_interstitial_outcome';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'outcome': outcome,
      'placement': placement,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class RedownloadSheetChoiceEvent extends AnalyticsEvent {
  const RedownloadSheetChoiceEvent({required this.choice, this.source, this.isFree});

  final RedownloadChoiceValue choice;
  final String? source;
  final bool? isFree;

  @override
  String get eventName => 'redownload_sheet_choice';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'choice': choice.wireValue,
      if (source != null) 'source': source!,
      if (isFree != null) 'is_free': isFree! ? 1 : 0,
    };
  }
}

class PremiumPageCtaEvent extends AnalyticsEvent {
  const PremiumPageCtaEvent({required this.cta, required this.surface, this.isTrialActive, this.unavailableRetry});

  final PremiumCtaValue cta;
  final String surface;
  final bool? isTrialActive;
  final bool? unavailableRetry;

  @override
  String get eventName => 'premium_page_cta';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'cta': cta.wireValue,
      'surface': surface,
      if (isTrialActive != null) 'is_trial_active': isTrialActive! ? 1 : 0,
      if (unavailableRetry != null) 'unavailable_retry': unavailableRetry! ? 1 : 0,
    };
  }
}

class PremiumRestoreResultEvent extends AnalyticsEvent {
  const PremiumRestoreResultEvent({required this.result, this.durationMs});

  final String result;
  final int? durationMs;

  @override
  String get eventName => 'premium_restore_result';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'result': result, if (durationMs != null) 'duration_ms': durationMs!};
  }
}

class CoinPacksActionEvent extends AnalyticsEvent {
  const CoinPacksActionEvent({required this.action, required this.source, this.durationMs, this.packCount});

  final String action;
  final String source;
  final int? durationMs;
  final int? packCount;

  @override
  String get eventName => 'coin_packs_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      'source': source,
      if (durationMs != null) 'duration_ms': durationMs!,
      if (packCount != null) 'pack_count': packCount!,
    };
  }
}

class CoinShortfallShownEvent extends AnalyticsEvent {
  const CoinShortfallShownEvent({
    required this.action,
    this.cost,
    required this.balance,
    this.missing,
    required this.packsAvailable,
  });

  final String action;
  final int? cost;
  final int balance;
  final int? missing;
  final bool packsAvailable;

  @override
  String get eventName => 'coin_shortfall_shown';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      if (cost != null) 'cost': cost!,
      'balance': balance,
      if (missing != null) 'missing': missing!,
      'packs_available': packsAvailable ? 1 : 0,
    };
  }
}

class DailyChestViewedEvent extends AnalyticsEvent {
  const DailyChestViewedEvent({required this.free, required this.cost, required this.opened, required this.balance});

  final bool free;
  final int cost;
  final bool opened;
  final int balance;

  @override
  String get eventName => 'daily_chest_viewed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'free': free ? 1 : 0, 'cost': cost, 'opened': opened ? 1 : 0, 'balance': balance};
  }
}

class DailyChestActionEvent extends AnalyticsEvent {
  const DailyChestActionEvent({required this.action, this.free, this.cost, this.reason, this.durationMs});

  final String action;
  final bool? free;
  final int? cost;
  final String? reason;
  final int? durationMs;

  @override
  String get eventName => 'daily_chest_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      if (free != null) 'free': free! ? 1 : 0,
      if (cost != null) 'cost': cost!,
      if (reason != null) 'reason': reason!,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class DailyChestSessionEndEvent extends AnalyticsEvent {
  const DailyChestSessionEndEvent({required this.durationMs, required this.opened, this.wonPrize});

  final int durationMs;
  final bool opened;
  final String? wonPrize;

  @override
  String get eventName => 'daily_chest_session_end';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'duration_ms': durationMs,
      'opened': opened ? 1 : 0,
      if (wonPrize != null) 'won_prize': wonPrize!,
    };
  }
}

class SpinWheelViewedEvent extends AnalyticsEvent {
  const SpinWheelViewedEvent({required this.freeAvailable, required this.spinsLeft, required this.balance});

  final bool freeAvailable;
  final int spinsLeft;
  final int balance;

  @override
  String get eventName => 'spin_wheel_viewed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'free_available': freeAvailable ? 1 : 0, 'spins_left': spinsLeft, 'balance': balance};
  }
}

class SpinWheelActionEvent extends AnalyticsEvent {
  const SpinWheelActionEvent({required this.action, this.free, this.cost, this.reason, this.durationMs});

  final String action;
  final bool? free;
  final int? cost;
  final String? reason;
  final int? durationMs;

  @override
  String get eventName => 'spin_wheel_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      if (free != null) 'free': free! ? 1 : 0,
      if (cost != null) 'cost': cost!,
      if (reason != null) 'reason': reason!,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class SpinWheelSessionEndEvent extends AnalyticsEvent {
  const SpinWheelSessionEndEvent({required this.durationMs, required this.spinsCount});

  final int durationMs;
  final int spinsCount;

  @override
  String get eventName => 'spin_wheel_session_end';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'duration_ms': durationMs, 'spins_count': spinsCount};
  }
}

class GetCoinsSheetChoiceEvent extends AnalyticsEvent {
  const GetCoinsSheetChoiceEvent({
    required this.choice,
    required this.sourceTag,
    this.cost,
    required this.balance,
    this.missing,
    this.adsRemaining,
  });

  final GetCoinsChoiceValue choice;
  final String sourceTag;
  final int? cost;
  final int balance;
  final int? missing;
  final int? adsRemaining;

  @override
  String get eventName => 'get_coins_sheet_choice';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'choice': choice.wireValue,
      'source_tag': sourceTag,
      if (cost != null) 'cost': cost!,
      'balance': balance,
      if (missing != null) 'missing': missing!,
      if (adsRemaining != null) 'ads_remaining': adsRemaining!,
    };
  }
}

class QuestsBoardViewedEvent extends AnalyticsEvent {
  const QuestsBoardViewedEvent({
    required this.dailyDone,
    required this.dailyTotal,
    required this.hasWeekly,
    required this.chestStage,
  });

  final int dailyDone;
  final int dailyTotal;
  final bool hasWeekly;
  final String chestStage;

  @override
  String get eventName => 'quests_board_viewed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'daily_done': dailyDone,
      'daily_total': dailyTotal,
      'has_weekly': hasWeekly ? 1 : 0,
      'chest_stage': chestStage,
    };
  }
}

class QuestActionEvent extends AnalyticsEvent {
  const QuestActionEvent({required this.action, this.questId, this.result, this.durationMs});

  final String action;
  final String? questId;
  final String? result;
  final int? durationMs;

  @override
  String get eventName => 'quest_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      if (questId != null) 'quest_id': questId!,
      if (result != null) 'result': result!,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class DailyMomentStepViewedEvent extends AnalyticsEvent {
  const DailyMomentStepViewedEvent({required this.step, this.wasError, this.wasUnavailable});

  final DailyMomentStepValue step;
  final bool? wasError;
  final bool? wasUnavailable;

  @override
  String get eventName => 'daily_moment_step_viewed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'step': step.wireValue,
      if (wasError != null) 'was_error': wasError! ? 1 : 0,
      if (wasUnavailable != null) 'was_unavailable': wasUnavailable! ? 1 : 0,
    };
  }
}

class DailyMomentStepDwellEvent extends AnalyticsEvent {
  const DailyMomentStepDwellEvent({required this.step, required this.durationMs, required this.outcome});

  final DailyMomentStepValue step;
  final int durationMs;
  final String outcome;

  @override
  String get eventName => 'daily_moment_step_dwell';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'step': step.wireValue, 'duration_ms': durationMs, 'outcome': outcome};
  }
}

class DailyMomentCompletedEvent extends AnalyticsEvent {
  const DailyMomentCompletedEvent({required this.durationMs, required this.stepsCompleted});

  final int durationMs;
  final int stepsCompleted;

  @override
  String get eventName => 'daily_moment_completed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'duration_ms': durationMs, 'steps_completed': stepsCompleted};
  }
}

class DailyMomentActionEvent extends AnalyticsEvent {
  const DailyMomentActionEvent({required this.action, this.step});

  final String action;
  final DailyMomentStepValue? step;

  @override
  String get eventName => 'daily_moment_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'action': action, if (step != null) 'step': step!.wireValue};
  }
}

class StreakFreezeActionEvent extends AnalyticsEvent {
  const StreakFreezeActionEvent({required this.action, required this.freezesHeld, required this.balance, this.cost});

  final String action;
  final int freezesHeld;
  final int balance;
  final int? cost;

  @override
  String get eventName => 'streak_freeze_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      'freezes_held': freezesHeld,
      'balance': balance,
      if (cost != null) 'cost': cost!,
    };
  }
}

class StreakShopLoadedEvent extends AnalyticsEvent {
  const StreakShopLoadedEvent({required this.result, this.itemCount, this.durationMs});

  final BinaryResultValue result;
  final int? itemCount;
  final int? durationMs;

  @override
  String get eventName => 'streak_shop_loaded';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'result': result.wireValue,
      if (itemCount != null) 'item_count': itemCount!,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class RewardsHubViewedEvent extends AnalyticsEvent {
  const RewardsHubViewedEvent({
    required this.isTab,
    required this.isGuest,
    required this.dailyMomentEnabled,
    this.balance,
    this.scrollToEarn,
  });

  final bool isTab;
  final bool isGuest;
  final bool dailyMomentEnabled;
  final int? balance;
  final bool? scrollToEarn;

  @override
  String get eventName => 'rewards_hub_viewed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'is_tab': isTab ? 1 : 0,
      'is_guest': isGuest ? 1 : 0,
      'daily_moment_enabled': dailyMomentEnabled ? 1 : 0,
      if (balance != null) 'balance': balance!,
      if (scrollToEarn != null) 'scroll_to_earn': scrollToEarn! ? 1 : 0,
    };
  }
}

class RewardsCtaTappedEvent extends AnalyticsEvent {
  const RewardsCtaTappedEvent({required this.section, required this.cta});

  final String section;
  final String cta;

  @override
  String get eventName => 'rewards_cta_tapped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'section': section, 'cta': cta};
  }
}

class CoinHistoryActionEvent extends AnalyticsEvent {
  const CoinHistoryActionEvent({required this.action, this.filter});

  final String action;
  final String? filter;

  @override
  String get eventName => 'coin_history_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'action': action, if (filter != null) 'filter': filter!};
  }
}

class BadgeActionEvent extends AnalyticsEvent {
  const BadgeActionEvent({required this.action, this.badgeId, this.earnedCount, this.totalCount});

  final String action;
  final String? badgeId;
  final int? earnedCount;
  final int? totalCount;

  @override
  String get eventName => 'badge_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      if (badgeId != null) 'badge_id': badgeId!,
      if (earnedCount != null) 'earned_count': earnedCount!,
      if (totalCount != null) 'total_count': totalCount!,
    };
  }
}

class LeaderboardActionEvent extends AnalyticsEvent {
  const LeaderboardActionEvent({required this.action, required this.tab, this.position});

  final String action;
  final String tab;
  final int? position;

  @override
  String get eventName => 'leaderboard_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'action': action, 'tab': tab, if (position != null) 'position': position!};
  }
}

class ShopActionEvent extends AnalyticsEvent {
  const ShopActionEvent({required this.action, this.itemId, this.itemKind, this.reason, this.balance});

  final String action;
  final String? itemId;
  final String? itemKind;
  final String? reason;
  final int? balance;

  @override
  String get eventName => 'shop_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      if (itemId != null) 'item_id': itemId!,
      if (itemKind != null) 'item_kind': itemKind!,
      if (reason != null) 'reason': reason!,
      if (balance != null) 'balance': balance!,
    };
  }
}

class DrawActionEvent extends AnalyticsEvent {
  const DrawActionEvent({required this.action, this.weekKey, this.reason, this.myTickets});

  final String action;
  final String? weekKey;
  final String? reason;
  final int? myTickets;

  @override
  String get eventName => 'draw_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      if (weekKey != null) 'week_key': weekKey!,
      if (reason != null) 'reason': reason!,
      if (myTickets != null) 'my_tickets': myTickets!,
    };
  }
}

class DropActionEvent extends AnalyticsEvent {
  const DropActionEvent({required this.action, this.weekKey, this.wallId, this.detail, this.durationMs});

  final String action;
  final String? weekKey;
  final String? wallId;
  final String? detail;
  final int? durationMs;

  @override
  String get eventName => 'drop_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      if (weekKey != null) 'week_key': weekKey!,
      if (wallId != null) 'wall_id': wallId!,
      if (detail != null) 'detail': detail!,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class ChallengeActionEvent extends AnalyticsEvent {
  const ChallengeActionEvent({required this.action, required this.challengeId, this.detail});

  final String action;
  final String challengeId;
  final String? detail;

  @override
  String get eventName => 'challenge_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'action': action, 'challenge_id': challengeId, if (detail != null) 'detail': detail!};
  }
}

class WrappedSlideDwellEvent extends AnalyticsEvent {
  const WrappedSlideDwellEvent({
    required this.slideIndex,
    required this.slideId,
    required this.durationMs,
    this.advanceMethod,
  });

  final int slideIndex;
  final String slideId;
  final int durationMs;
  final String? advanceMethod;

  @override
  String get eventName => 'wrapped_slide_dwell';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'slide_index': slideIndex,
      'slide_id': slideId,
      'duration_ms': durationMs,
      if (advanceMethod != null) 'advance_method': advanceMethod!,
    };
  }
}

class WrappedActionEvent extends AnalyticsEvent {
  const WrappedActionEvent({required this.action, this.slideIndex, this.slideId, this.durationMs});

  final String action;
  final int? slideIndex;
  final String? slideId;
  final int? durationMs;

  @override
  String get eventName => 'wrapped_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      if (slideIndex != null) 'slide_index': slideIndex!,
      if (slideId != null) 'slide_id': slideId!,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class PlaceActionEvent extends AnalyticsEvent {
  const PlaceActionEvent({required this.action, this.weekKey, this.colour});

  final String action;
  final String? weekKey;
  final int? colour;

  @override
  String get eventName => 'place_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      if (weekKey != null) 'week_key': weekKey!,
      if (colour != null) 'colour': colour!,
    };
  }
}

class PlaceSessionEndEvent extends AnalyticsEvent {
  const PlaceSessionEndEvent({
    required this.durationMs,
    required this.pixelsPlaced,
    required this.status,
    this.weekKey,
  });

  final int durationMs;
  final int pixelsPlaced;
  final String status;
  final String? weekKey;

  @override
  String get eventName => 'place_session_end';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'duration_ms': durationMs,
      'pixels_placed': pixelsPlaced,
      'status': status,
      if (weekKey != null) 'week_key': weekKey!,
    };
  }
}

class PromoCodeActionEvent extends AnalyticsEvent {
  const PromoCodeActionEvent({required this.action, this.source, this.attemptCount, this.durationMs});

  final String action;
  final RedeemSheetSource? source;
  final int? attemptCount;
  final int? durationMs;

  @override
  String get eventName => 'promo_code_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      if (source != null) 'source': source!.wireValue,
      if (attemptCount != null) 'attempt_count': attemptCount!,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class AiStudioSessionEndEvent extends AnalyticsEvent {
  const AiStudioSessionEndEvent({
    required this.durationMs,
    required this.generationsStarted,
    required this.generationsApplied,
  });

  final int durationMs;
  final int generationsStarted;
  final int generationsApplied;

  @override
  String get eventName => 'ai_studio_session_end';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'duration_ms': durationMs,
      'generations_started': generationsStarted,
      'generations_applied': generationsApplied,
    };
  }
}

class AiStudioActionEvent extends AnalyticsEvent {
  const AiStudioActionEvent({required this.action, this.detail, this.reason});

  final String action;
  final String? detail;
  final String? reason;

  @override
  String get eventName => 'ai_studio_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      if (detail != null) 'detail': detail!,
      if (reason != null) 'reason': reason!,
    };
  }
}

class AiSubmitFailedEvent extends AnalyticsEvent {
  const AiSubmitFailedEvent({
    required this.generationId,
    required this.reason,
    this.style,
    this.quality,
    this.isDuo,
    this.isRemix,
  });

  final String generationId;
  final String reason;
  final String? style;
  final String? quality;
  final bool? isDuo;
  final bool? isRemix;

  @override
  String get eventName => 'ai_submit_failed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'generation_id': generationId,
      'reason': reason,
      if (style != null) 'style': style!,
      if (quality != null) 'quality': quality!,
      if (isDuo != null) 'is_duo': isDuo! ? 1 : 0,
      if (isRemix != null) 'is_remix': isRemix! ? 1 : 0,
    };
  }
}

class PhotoWallActionEvent extends AnalyticsEvent {
  const PhotoWallActionEvent({required this.action, this.detail, this.reason});

  final String action;
  final String? detail;
  final String? reason;

  @override
  String get eventName => 'photo_wall_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      if (detail != null) 'detail': detail!,
      if (reason != null) 'reason': reason!,
    };
  }
}

class RemixCreditShownEvent extends AnalyticsEvent {
  const RemixCreditShownEvent({required this.originalWallId});

  final String originalWallId;

  @override
  String get eventName => 'remix_credit_shown';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'original_wall_id': originalWallId};
  }
}

class RemixCreditTappedEvent extends AnalyticsEvent {
  const RemixCreditTappedEvent({required this.originalWallId});

  final String originalWallId;

  @override
  String get eventName => 'remix_credit_tapped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'original_wall_id': originalWallId};
  }
}

class RemixTileTappedEvent extends AnalyticsEvent {
  const RemixTileTappedEvent({required this.originalWallId, required this.remixWallId, required this.position});

  final String originalWallId;
  final String remixWallId;
  final int position;

  @override
  String get eventName => 'remix_tile_tapped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'original_wall_id': originalWallId, 'remix_wall_id': remixWallId, 'position': position};
  }
}

class RemixLoadFailedEvent extends AnalyticsEvent {
  const RemixLoadFailedEvent({required this.surface, required this.originalWallId});

  final String surface;
  final String originalWallId;

  @override
  String get eventName => 'remix_load_failed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'surface': surface, 'original_wall_id': originalWallId};
  }
}

class LibraryTabDwellEvent extends AnalyticsEvent {
  const LibraryTabDwellEvent({required this.tab, required this.durationMs, this.exitReason});

  final String tab;
  final int durationMs;
  final String? exitReason;

  @override
  String get eventName => 'library_tab_dwell';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'tab': tab, 'duration_ms': durationMs, if (exitReason != null) 'exit_reason': exitReason!};
  }
}

class ThemeModeChangedEvent extends AnalyticsEvent {
  const ThemeModeChangedEvent({required this.mode, this.previousMode});

  final String mode;
  final String? previousMode;

  @override
  String get eventName => 'theme_mode_changed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'mode': mode, if (previousMode != null) 'previous_mode': previousMode!};
  }
}

class CustomAccentSheetActionEvent extends AnalyticsEvent {
  const CustomAccentSheetActionEvent({required this.action, this.brightness, this.durationMs});

  final String action;
  final String? brightness;
  final int? durationMs;

  @override
  String get eventName => 'custom_accent_sheet_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      if (brightness != null) 'brightness': brightness!,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class ShopThemeLockedTappedEvent extends AnalyticsEvent {
  const ShopThemeLockedTappedEvent({required this.themeId, required this.shopItemId});

  final String themeId;
  final String shopItemId;

  @override
  String get eventName => 'shop_theme_locked_tapped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'theme_id': themeId, 'shop_item_id': shopItemId};
  }
}

class WallRemovedFromFolderEvent extends AnalyticsEvent {
  const WallRemovedFromFolderEvent({
    required this.wallId,
    required this.provider,
    required this.folderCount,
    required this.source,
  });

  final String wallId;
  final String provider;
  final int folderCount;
  final String source;

  @override
  String get eventName => 'wall_removed_from_folder';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'wall_id': wallId, 'provider': provider, 'folder_count': folderCount, 'source': source};
  }
}

class FolderSheetActionEvent extends AnalyticsEvent {
  const FolderSheetActionEvent({required this.action, this.wallId, this.durationMs});

  final String action;
  final String? wallId;
  final int? durationMs;

  @override
  String get eventName => 'folder_sheet_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      if (wallId != null) 'wall_id': wallId!,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class FolderManagementActionEvent extends AnalyticsEvent {
  const FolderManagementActionEvent({required this.action, required this.folderId, this.reason});

  final String action;
  final String folderId;
  final String? reason;

  @override
  String get eventName => 'folder_management_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'action': action, 'folder_id': folderId, if (reason != null) 'reason': reason!};
  }
}

class FolderInviteViewedEvent extends AnalyticsEvent {
  const FolderInviteViewedEvent({required this.state, this.folderId, this.memberCount});

  final String state;
  final String? folderId;
  final int? memberCount;

  @override
  String get eventName => 'folder_invite_viewed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'state': state,
      if (folderId != null) 'folder_id': folderId!,
      if (memberCount != null) 'member_count': memberCount!,
    };
  }
}

class FolderDiscoverActionEvent extends AnalyticsEvent {
  const FolderDiscoverActionEvent({required this.action, this.tab, this.folderId});

  final String action;
  final String? tab;
  final String? folderId;

  @override
  String get eventName => 'folder_discover_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      if (tab != null) 'tab': tab!,
      if (folderId != null) 'folder_id': folderId!,
    };
  }
}

class EditWallActionEvent extends AnalyticsEvent {
  const EditWallActionEvent({required this.action, this.cropRatio, this.isBatch, this.durationMs});

  final String action;
  final String? cropRatio;
  final bool? isBatch;
  final int? durationMs;

  @override
  String get eventName => 'edit_wall_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      if (cropRatio != null) 'crop_ratio': cropRatio!,
      if (isBatch != null) 'is_batch': isBatch! ? 1 : 0,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class UploadFlowStartedEvent extends AnalyticsEvent {
  const UploadFlowStartedEvent({
    required this.entryMode,
    required this.isLive,
    required this.isBatch,
    this.batchSize,
    this.batchIndex,
  });

  final String entryMode;
  final bool isLive;
  final bool isBatch;
  final int? batchSize;
  final int? batchIndex;

  @override
  String get eventName => 'upload_flow_started';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'entry_mode': entryMode,
      'is_live': isLive ? 1 : 0,
      'is_batch': isBatch ? 1 : 0,
      if (batchSize != null) 'batch_size': batchSize!,
      if (batchIndex != null) 'batch_index': batchIndex!,
    };
  }
}

class UploadFlowExitedEvent extends AnalyticsEvent {
  const UploadFlowExitedEvent({required this.outcome, required this.stage, required this.durationMs, this.isBatch});

  final String outcome;
  final String stage;
  final int durationMs;
  final bool? isBatch;

  @override
  String get eventName => 'upload_flow_exited';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'outcome': outcome,
      'stage': stage,
      'duration_ms': durationMs,
      if (isBatch != null) 'is_batch': isBatch! ? 1 : 0,
    };
  }
}

class UploadBatchCompletedEvent extends AnalyticsEvent {
  const UploadBatchCompletedEvent({
    required this.total,
    required this.submitted,
    required this.skipped,
    required this.failed,
  });

  final int total;
  final int submitted;
  final int skipped;
  final int failed;

  @override
  String get eventName => 'upload_batch_completed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'total': total, 'submitted': submitted, 'skipped': skipped, 'failed': failed};
  }
}

class UploadFlowInteractionEvent extends AnalyticsEvent {
  const UploadFlowInteractionEvent({required this.action, this.detail, this.durationMs});

  final String action;
  final String? detail;
  final int? durationMs;

  @override
  String get eventName => 'upload_flow_interaction';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      if (detail != null) 'detail': detail!,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class CreatorPricingSelectedEvent extends AnalyticsEvent {
  const CreatorPricingSelectedEvent({required this.price, this.previousPrice});

  final int price;
  final int? previousPrice;

  @override
  String get eventName => 'creator_pricing_selected';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'price': price, if (previousPrice != null) 'previous_price': previousPrice!};
  }
}

class ResubmitWallActionEvent extends AnalyticsEvent {
  const ResubmitWallActionEvent({required this.action, this.imageState, this.wallDocId});

  final String action;
  final String? imageState;
  final String? wallDocId;

  @override
  String get eventName => 'resubmit_wall_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      if (imageState != null) 'image_state': imageState!,
      if (wallDocId != null) 'wall_doc_id': wallDocId!,
    };
  }
}

class ReviewScreenActionEvent extends AnalyticsEvent {
  const ReviewScreenActionEvent({required this.action, this.pendingCount, this.rejectedCount});

  final String action;
  final int? pendingCount;
  final int? rejectedCount;

  @override
  String get eventName => 'review_screen_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      if (pendingCount != null) 'pending_count': pendingCount!,
      if (rejectedCount != null) 'rejected_count': rejectedCount!,
    };
  }
}

class DesktopUploadActionEvent extends AnalyticsEvent {
  const DesktopUploadActionEvent({
    required this.action,
    required this.wallId,
    required this.replace,
    this.reason,
    this.durationMs,
  });

  final String action;
  final String wallId;
  final bool replace;
  final String? reason;
  final int? durationMs;

  @override
  String get eventName => 'desktop_upload_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      'wall_id': wallId,
      'replace': replace ? 1 : 0,
      if (reason != null) 'reason': reason!,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class AdminReviewActionEvent extends AnalyticsEvent {
  const AdminReviewActionEvent({required this.action, this.mode, this.detail, this.count, this.durationMs});

  final String action;
  final String? mode;
  final String? detail;
  final int? count;
  final int? durationMs;

  @override
  String get eventName => 'admin_review_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      if (mode != null) 'mode': mode!,
      if (detail != null) 'detail': detail!,
      if (count != null) 'count': count!,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class CreatorsDirectoryActionEvent extends AnalyticsEvent {
  const CreatorsDirectoryActionEvent({required this.action, this.source, this.creatorId, this.value});

  final String action;
  final String? source;
  final String? creatorId;
  final bool? value;

  @override
  String get eventName => 'creators_directory_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      if (source != null) 'source': source!,
      if (creatorId != null) 'creator_id': creatorId!,
      if (value != null) 'value': value! ? 1 : 0,
    };
  }
}

class CreatorFundActionEvent extends AnalyticsEvent {
  const CreatorFundActionEvent({required this.action});

  final String action;

  @override
  String get eventName => 'creator_fund_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'action': action};
  }
}

class CreatorStatsActionEvent extends AnalyticsEvent {
  const CreatorStatsActionEvent({required this.action, this.surface, this.period, this.durationMs});

  final String action;
  final String? surface;
  final String? period;
  final int? durationMs;

  @override
  String get eventName => 'creator_stats_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      if (surface != null) 'surface': surface!,
      if (period != null) 'period': period!,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class TipSheetActionEvent extends AnalyticsEvent {
  const TipSheetActionEvent({
    required this.action,
    required this.creatorId,
    this.wallId,
    this.amount,
    this.isShort,
    this.durationMs,
  });

  final String action;
  final String creatorId;
  final String? wallId;
  final int? amount;
  final bool? isShort;
  final int? durationMs;

  @override
  String get eventName => 'tip_sheet_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      'creator_id': creatorId,
      if (wallId != null) 'wall_id': wallId!,
      if (amount != null) 'amount': amount!,
      if (isShort != null) 'is_short': isShort! ? 1 : 0,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class CreatorWallUnlockActionEvent extends AnalyticsEvent {
  const CreatorWallUnlockActionEvent({required this.action, this.wallId, this.price, this.isShort, this.durationMs});

  final String action;
  final String? wallId;
  final int? price;
  final bool? isShort;
  final int? durationMs;

  @override
  String get eventName => 'creator_wall_unlock_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      if (wallId != null) 'wall_id': wallId!,
      if (price != null) 'price': price!,
      if (isShort != null) 'is_short': isShort! ? 1 : 0,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class ProfileInteractionEvent extends AnalyticsEvent {
  const ProfileInteractionEvent({
    required this.action,
    this.isOwnProfile,
    this.source,
    this.detail,
    this.count,
    this.durationMs,
  });

  final String action;
  final bool? isOwnProfile;
  final String? source;
  final String? detail;
  final int? count;
  final int? durationMs;

  @override
  String get eventName => 'profile_interaction';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      if (isOwnProfile != null) 'is_own_profile': isOwnProfile! ? 1 : 0,
      if (source != null) 'source': source!,
      if (detail != null) 'detail': detail!,
      if (count != null) 'count': count!,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class GiftPassActionEvent extends AnalyticsEvent {
  const GiftPassActionEvent({
    required this.action,
    required this.recipientUid,
    this.outcome,
    this.isShort,
    this.durationMs,
  });

  final String action;
  final String recipientUid;
  final String? outcome;
  final bool? isShort;
  final int? durationMs;

  @override
  String get eventName => 'gift_pass_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      'recipient_uid': recipientUid,
      if (outcome != null) 'outcome': outcome!,
      if (isShort != null) 'is_short': isShort! ? 1 : 0,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class WallRequestsActionEvent extends AnalyticsEvent {
  const WallRequestsActionEvent({required this.action, this.tab, this.requestId, this.detail, this.durationMs});

  final String action;
  final String? tab;
  final String? requestId;
  final String? detail;
  final int? durationMs;

  @override
  String get eventName => 'wall_requests_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      if (tab != null) 'tab': tab!,
      if (requestId != null) 'request_id': requestId!,
      if (detail != null) 'detail': detail!,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class FavouritesActionEvent extends AnalyticsEvent {
  const FavouritesActionEvent({required this.action, this.detail, this.count});

  final String action;
  final String? detail;
  final int? count;

  @override
  String get eventName => 'favourites_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      if (detail != null) 'detail': detail!,
      if (count != null) 'count': count!,
    };
  }
}

class SettingsMaintenanceResultEvent extends AnalyticsEvent {
  const SettingsMaintenanceResultEvent({
    required this.action,
    required this.result,
    this.detail,
    this.count,
    this.bytes,
  });

  final String action;
  final String result;
  final String? detail;
  final int? count;
  final int? bytes;

  @override
  String get eventName => 'settings_maintenance_result';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      'result': result,
      if (detail != null) 'detail': detail!,
      if (count != null) 'count': count!,
      if (bytes != null) 'bytes': bytes!,
    };
  }
}

class NotificationInboxActionEvent extends AnalyticsEvent {
  const NotificationInboxActionEvent({required this.action, this.count, this.unreadCount, this.detail, this.value});

  final String action;
  final int? count;
  final int? unreadCount;
  final String? detail;
  final bool? value;

  @override
  String get eventName => 'notification_inbox_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      if (count != null) 'count': count!,
      if (unreadCount != null) 'unread_count': unreadCount!,
      if (detail != null) 'detail': detail!,
      if (value != null) 'value': value! ? 1 : 0,
    };
  }
}

class IosShortcutsActionEvent extends AnalyticsEvent {
  const IosShortcutsActionEvent({required this.action, this.durationMs});

  final String action;
  final int? durationMs;

  @override
  String get eventName => 'ios_shortcuts_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'action': action, if (durationMs != null) 'duration_ms': durationMs!};
  }
}

class IosWidgetActionEvent extends AnalyticsEvent {
  const IosWidgetActionEvent({required this.action, this.surface, this.source, this.durationMs});

  final String action;
  final String? surface;
  final String? source;
  final int? durationMs;

  @override
  String get eventName => 'ios_widget_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      if (surface != null) 'surface': surface!,
      if (source != null) 'source': source!,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class QuickTileActionEvent extends AnalyticsEvent {
  const QuickTileActionEvent({required this.action, this.tile, this.category, this.target, this.canAddTile});

  final String action;
  final String? tile;
  final String? category;
  final String? target;
  final bool? canAddTile;

  @override
  String get eventName => 'quick_tile_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      if (tile != null) 'tile': tile!,
      if (category != null) 'category': category!,
      if (target != null) 'target': target!,
      if (canAddTile != null) 'can_add_tile': canAddTile! ? 1 : 0,
    };
  }
}

class ProfileCompletenessCompletedEvent extends AnalyticsEvent {
  const ProfileCompletenessCompletedEvent({required this.sourceContext, required this.progressPercent});

  final String sourceContext;
  final int progressPercent;

  @override
  String get eventName => 'profile_completeness_completed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source_context': sourceContext, 'progress_percent': progressPercent};
  }
}

class CommentInteractionEvent extends AnalyticsEvent {
  const CommentInteractionEvent({required this.action, required this.wallId, this.commentCount, this.durationMs});

  final String action;
  final String wallId;
  final int? commentCount;
  final int? durationMs;

  @override
  String get eventName => 'comment_interaction';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'action': action,
      'wall_id': wallId,
      if (commentCount != null) 'comment_count': commentCount!,
      if (durationMs != null) 'duration_ms': durationMs!,
    };
  }
}

class RitualQuizStartedEvent extends AnalyticsEvent {
  const RitualQuizStartedEvent({required this.source});

  final String source;

  @override
  String get eventName => 'ritual_quiz_started';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'source': source};
  }
}

class RitualQuizCompletedEvent extends AnalyticsEvent {
  const RitualQuizCompletedEvent({
    required this.durationMs,
    required this.tasteTags,
    required this.hasDayNightContrast,
  });

  final int durationMs;
  final String tasteTags;
  final bool hasDayNightContrast;

  @override
  String get eventName => 'ritual_quiz_completed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'duration_ms': durationMs,
      'taste_tags': tasteTags,
      'has_day_night_contrast': hasDayNightContrast ? 1 : 0,
    };
  }
}

class RitualQuizSkippedEvent extends AnalyticsEvent {
  const RitualQuizSkippedEvent({required this.atRound});

  final int atRound;

  @override
  String get eventName => 'ritual_quiz_skipped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'at_round': atRound};
  }
}

class RitualFirstPreviewViewedEvent extends AnalyticsEvent {
  const RitualFirstPreviewViewedEvent({required this.timeFromLaunchMs, required this.previewMode});

  final int timeFromLaunchMs;
  final String previewMode;

  @override
  String get eventName => 'ritual_first_preview_viewed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'time_from_launch_ms': timeFromLaunchMs, 'preview_mode': previewMode};
  }
}

class RitualFirstSaveCompletedEvent extends AnalyticsEvent {
  const RitualFirstSaveCompletedEvent({
    required this.timeFromLaunchMs,
    required this.matchIndex,
    required this.applyTarget,
    required this.saveBucket,
  });

  final int timeFromLaunchMs;
  final int matchIndex;
  final String applyTarget;
  final String saveBucket;

  @override
  String get eventName => 'ritual_first_save_completed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      'time_from_launch_ms': timeFromLaunchMs,
      'match_index': matchIndex,
      'apply_target': applyTarget,
      'save_bucket': saveBucket,
    };
  }
}

class RitualSetupCardShownEvent extends AnalyticsEvent {
  const RitualSetupCardShownEvent({required this.hookType, required this.ritualDay});

  final String hookType;
  final int ritualDay;

  @override
  String get eventName => 'ritual_setup_card_shown';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'hook_type': hookType, 'ritual_day': ritualDay};
  }
}

class RitualSetupCardActionEvent extends AnalyticsEvent {
  const RitualSetupCardActionEvent({required this.hookType, required this.outcome, required this.ritualDay});

  final String hookType;
  final String outcome;
  final int ritualDay;

  @override
  String get eventName => 'ritual_setup_card_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'hook_type': hookType, 'outcome': outcome, 'ritual_day': ritualDay};
  }
}

class RitualTeaserShownEvent extends AnalyticsEvent {
  const RitualTeaserShownEvent({required this.leadTimeHours, required this.styleLabel});

  final int leadTimeHours;
  final String styleLabel;

  @override
  String get eventName => 'ritual_teaser_shown';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'lead_time_hours': leadTimeHours, 'style_label': styleLabel};
  }
}

class RitualPushOptinTappedEvent extends AnalyticsEvent {
  const RitualPushOptinTappedEvent({required this.osPermissionResult});

  final String osPermissionResult;

  @override
  String get eventName => 'ritual_push_optin_tapped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'os_permission_result': osPermissionResult};
  }
}

class RitualRevealOpenedEvent extends AnalyticsEvent {
  const RitualRevealOpenedEvent({required this.ritualDay, required this.entrySource});

  final int ritualDay;
  final String entrySource;

  @override
  String get eventName => 'ritual_reveal_opened';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'ritual_day': ritualDay, 'entry_source': entrySource};
  }
}

class RitualRevealClaimedEvent extends AnalyticsEvent {
  const RitualRevealClaimedEvent({required this.ritualDay, required this.saveBucket, required this.streakLength});

  final int ritualDay;
  final String saveBucket;
  final int streakLength;

  @override
  String get eventName => 'ritual_reveal_claimed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'ritual_day': ritualDay, 'save_bucket': saveBucket, 'streak_length': streakLength};
  }
}

class RitualSave4NudgeShownEvent extends AnalyticsEvent {
  const RitualSave4NudgeShownEvent({required this.pushAlreadyEnabled});

  final bool pushAlreadyEnabled;

  @override
  String get eventName => 'ritual_save4_nudge_shown';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'push_already_enabled': pushAlreadyEnabled ? 1 : 0};
  }
}

class RitualDay2BackupActionEvent extends AnalyticsEvent {
  const RitualDay2BackupActionEvent({required this.outcome});

  final String outcome;

  @override
  String get eventName => 'ritual_day2_backup_action';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{'outcome': outcome};
  }
}

class LscAssessmentComputedEvent extends AnalyticsEvent {
  const LscAssessmentComputedEvent({
    this.wallId,
    required this.platform,
    required this.hasDepthMeta,
    required this.hasSpatialMap,
    required this.readabilityState,
    this.depthState,
    this.spatialClockTier,
    required this.chipState,
    required this.evalMs,
  });

  final String? wallId;
  final String platform;
  final bool hasDepthMeta;
  final bool hasSpatialMap;
  final String readabilityState;
  final String? depthState;
  final String? spatialClockTier;
  final String chipState;
  final int evalMs;

  @override
  String get eventName => 'lsc_assessment_computed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      if (wallId != null) 'wall_id': wallId!,
      'platform': platform,
      'has_depth_meta': hasDepthMeta ? 1 : 0,
      'has_spatial_map': hasSpatialMap ? 1 : 0,
      'readability_state': readabilityState,
      if (depthState != null) 'depth_state': depthState!,
      if (spatialClockTier != null) 'spatial_clock_tier': spatialClockTier!,
      'chip_state': chipState,
      'eval_ms': evalMs,
    };
  }
}

class LscChipTappedEvent extends AnalyticsEvent {
  const LscChipTappedEvent({this.wallId, required this.chipState, required this.entrySurface});

  final String? wallId;
  final String chipState;
  final String entrySurface;

  @override
  String get eventName => 'lsc_chip_tapped';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      if (wallId != null) 'wall_id': wallId!,
      'chip_state': chipState,
      'entry_surface': entrySurface,
    };
  }
}

class LscAutoFrameAppliedEvent extends AnalyticsEvent {
  const LscAutoFrameAppliedEvent({
    this.wallId,
    required this.deltaYBucket,
    required this.scalePercent,
    required this.scrimStrength,
    required this.depthAware,
    required this.beforeState,
    required this.afterState,
    required this.solveMs,
  });

  final String? wallId;
  final int deltaYBucket;
  final int scalePercent;
  final String scrimStrength;
  final bool depthAware;
  final String beforeState;
  final String afterState;
  final int solveMs;

  @override
  String get eventName => 'lsc_auto_frame_applied';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      if (wallId != null) 'wall_id': wallId!,
      'delta_y_bucket': deltaYBucket,
      'scale_percent': scalePercent,
      'scrim_strength': scrimStrength,
      'depth_aware': depthAware ? 1 : 0,
      'before_state': beforeState,
      'after_state': afterState,
      'solve_ms': solveMs,
    };
  }
}

class LscManualAdjustedEvent extends AnalyticsEvent {
  const LscManualAdjustedEvent({this.wallId, required this.control, required this.value});

  final String? wallId;
  final String control;
  final String value;

  @override
  String get eventName => 'lsc_manual_adjusted';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{if (wallId != null) 'wall_id': wallId!, 'control': control, 'value': value};
  }
}

class LscProScrimChoiceEvent extends AnalyticsEvent {
  const LscProScrimChoiceEvent({this.wallId, required this.action});

  final String? wallId;
  final String action;

  @override
  String get eventName => 'lsc_pro_scrim_choice';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{if (wallId != null) 'wall_id': wallId!, 'action': action};
  }
}

class LscCommitCompletedEvent extends AnalyticsEvent {
  const LscCommitCompletedEvent({
    this.wallId,
    required this.commitType,
    required this.usedAutoFrame,
    required this.usedDepthScrim,
    required this.finalReadability,
    this.finalDepth,
    this.finalSpatialTier,
    required this.composerDurationMs,
  });

  final String? wallId;
  final String commitType;
  final bool usedAutoFrame;
  final bool usedDepthScrim;
  final String finalReadability;
  final String? finalDepth;
  final String? finalSpatialTier;
  final int composerDurationMs;

  @override
  String get eventName => 'lsc_commit_completed';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      if (wallId != null) 'wall_id': wallId!,
      'commit_type': commitType,
      'used_auto_frame': usedAutoFrame ? 1 : 0,
      'used_depth_scrim': usedDepthScrim ? 1 : 0,
      'final_readability': finalReadability,
      if (finalDepth != null) 'final_depth': finalDepth!,
      if (finalSpatialTier != null) 'final_spatial_tier': finalSpatialTier!,
      'composer_duration_ms': composerDurationMs,
    };
  }
}

class LscPostSetUndoEvent extends AnalyticsEvent {
  const LscPostSetUndoEvent({this.wallId, required this.secondsSinceSet, required this.usedAutoFrame});

  final String? wallId;
  final int secondsSinceSet;
  final bool usedAutoFrame;

  @override
  String get eventName => 'lsc_post_set_undo';

  @override
  Map<String, Object?> toWireParameters() {
    return <String, Object?>{
      if (wallId != null) 'wall_id': wallId!,
      'seconds_since_set': secondsSinceSet,
      'used_auto_frame': usedAutoFrame ? 1 : 0,
    };
  }
}
