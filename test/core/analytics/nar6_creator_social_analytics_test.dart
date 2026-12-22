import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/features/hints/domain/feature_hint.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('NAR 6/6 analytics enums and event wire contracts', () {
    test('new enum wire values match snake_case schema contract', () {
      expect(NotificationPreferenceValue.wotd.wireValue, 'wotd');
      expect(NotificationPreferenceValue.drops.wireValue, 'drops');
      expect(AnalyticsActionValue.settingsOpened.wireValue, 'settings_opened');
      expect(SettingValue.shakeToReport.wireValue, 'shake_to_report');
      expect(SettingValue.showTips.wireValue, 'show_tips');
      expect(SettingValue.followingRow.wireValue, 'following_row');
      expect(SettingValue.matchSystemAccent.wireValue, 'match_system_accent');
      expect(ShareChannelValue.copyLink.wireValue, 'copy_link');
      expect(ShareActionValue.dismissed.wireValue, 'dismissed');
    });

    test('extended events serialize optional context parameters cleanly', () {
      const AccentChangedEvent accent = AccentChangedEvent(color: 'ff1122', brightness: 'dark', isCustom: true);
      expect(accent.eventName, 'accent_changed');
      expect(accent.toWireParameters(), <String, Object?>{'color': 'ff1122', 'brightness': 'dark', 'is_custom': 1});

      const CommentsSheetOpenedEvent commentsOpened = CommentsSheetOpenedEvent(
        wallId: 'w-1',
        commentCount: 4,
        isGuest: false,
      );
      expect(commentsOpened.toWireParameters(), <String, Object?>{'wall_id': 'w-1', 'comment_count': 4, 'is_guest': 0});

      const CommentReportedEvent reported = CommentReportedEvent(
        wallId: 'w-1',
        commentCount: 4,
        role: CommentRoleValue.creator,
      );
      expect(reported.toWireParameters(), <String, Object?>{'wall_id': 'w-1', 'comment_count': 4, 'role': 'creator'});

      const HintDismissedEvent hintDismissed = HintDismissedEvent(
        hintId: HintId.variantDots,
        method: HintDismissMethod.gotIt,
        dwellMs: 1450,
      );
      expect(hintDismissed.toWireParameters(), <String, Object?>{
        'hint_id': 'variant_dots',
        'method': 'got_it',
        'dwell_ms': 1450,
      });

      const LibraryTabViewedEvent tabViewed = LibraryTabViewedEvent(
        tab: 'folders',
        previousTab: 'favourites',
        previousDwellMs: 3200,
      );
      expect(tabViewed.toWireParameters(), <String, Object?>{
        'tab': 'folders',
        'previous_tab': 'favourites',
        'previous_dwell_ms': 3200,
      });
    });

    test('new creator, social, library, settings, and platform events serialize correctly', () {
      const ThemeModeChangedEvent themeMode = ThemeModeChangedEvent(mode: 'dark', previousMode: 'system');
      expect(themeMode.eventName, 'theme_mode_changed');
      expect(themeMode.toWireParameters(), <String, Object?>{'mode': 'dark', 'previous_mode': 'system'});

      const WallRemovedFromFolderEvent removedFromFolder = WallRemovedFromFolderEvent(
        wallId: 'w-9',
        provider: 'Prism',
        folderCount: 2,
        source: 'sheet',
      );
      expect(removedFromFolder.eventName, 'wall_removed_from_folder');
      expect(removedFromFolder.toWireParameters(), <String, Object?>{
        'wall_id': 'w-9',
        'provider': 'Prism',
        'folder_count': 2,
        'source': 'sheet',
      });

      const UploadFlowStartedEvent uploadStarted = UploadFlowStartedEvent(
        entryMode: 'batch',
        isLive: false,
        isBatch: true,
        batchSize: 3,
        batchIndex: 1,
      );
      expect(uploadStarted.eventName, 'upload_flow_started');
      expect(uploadStarted.toWireParameters(), <String, Object?>{
        'entry_mode': 'batch',
        'is_live': 0,
        'is_batch': 1,
        'batch_size': 3,
        'batch_index': 1,
      });

      const IosShortcutsActionEvent stopped = IosShortcutsActionEvent(action: 'rotation_stopped');
      expect(stopped.eventName, 'ios_shortcuts_action');
      expect(stopped.toWireParameters(), <String, Object?>{'action': 'rotation_stopped'});

      const QuickTileActionEvent quickTile = QuickTileActionEvent(
        action: 'target_changed',
        tile: 'shuffle',
        target: 'lock',
      );
      expect(quickTile.eventName, 'quick_tile_action');
      expect(quickTile.toWireParameters(), <String, Object?>{
        'action': 'target_changed',
        'tile': 'shuffle',
        'target': 'lock',
      });

      const ProfileCompletenessCompletedEvent completed = ProfileCompletenessCompletedEvent(
        sourceContext: 'profile_completeness_card',
        progressPercent: 100,
      );
      expect(completed.eventName, 'profile_completeness_completed');
      expect(completed.toWireParameters(), <String, Object?>{
        'source_context': 'profile_completeness_card',
        'progress_percent': 100,
      });

      const LibraryTabDwellEvent tabDwell = LibraryTabDwellEvent(
        tab: 'favourites',
        durationMs: 2400,
        exitReason: 'dispose',
      );
      expect(tabDwell.eventName, 'library_tab_dwell');
      expect(tabDwell.toWireParameters(), <String, Object?>{
        'tab': 'favourites',
        'duration_ms': 2400,
        'exit_reason': 'dispose',
      });

      const CreatorPricingSelectedEvent pricingSelected = CreatorPricingSelectedEvent(price: 40, previousPrice: 0);
      expect(pricingSelected.eventName, 'creator_pricing_selected');
      expect(pricingSelected.toWireParameters(), <String, Object?>{'price': 40, 'previous_price': 0});

      const SettingsMaintenanceResultEvent cacheCleared = SettingsMaintenanceResultEvent(
        action: 'clear_cache',
        result: 'success',
        bytes: 4096,
      );
      expect(cacheCleared.eventName, 'settings_maintenance_result');
      expect(cacheCleared.toWireParameters(), <String, Object?>{
        'action': 'clear_cache',
        'result': 'success',
        'bytes': 4096,
      });

      const UploadFlowInteractionEvent exitCancelled = UploadFlowInteractionEvent(
        action: 'exit_cancelled',
        detail: 'ready',
        durationMs: 1200,
      );
      expect(exitCancelled.eventName, 'upload_flow_interaction');
      expect(exitCancelled.toWireParameters(), <String, Object?>{
        'action': 'exit_cancelled',
        'detail': 'ready',
        'duration_ms': 1200,
      });
    });

    testWidgets('LifecycleDwellSession pauses while backgrounded and resumes on foreground', (tester) async {
      addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
      DateTime now = DateTime.utc(2026, 12, 22, 12);
      final LifecycleDwellSession session = LifecycleDwellSession(clock: () => now)
        ..attach()
        ..start();
      addTearDown(session.dispose);

      now = now.add(const Duration(seconds: 2));
      expect(session.elapsedMs, 2000);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      now = now.add(const Duration(seconds: 30));
      expect(session.elapsedMs, 2000);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      now = now.add(const Duration(seconds: 3));
      expect(session.finish(), 5000);
    });
  });
}
