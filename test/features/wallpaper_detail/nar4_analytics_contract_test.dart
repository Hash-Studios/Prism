import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/platform/wallpaper_service.dart';
import 'package:Prism/features/readability/domain/readability.dart';
import 'package:Prism/features/watch_set/domain/entities/watch_format.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('NAR 4 analytics wire contracts', () {
    test('enum wire values match schema', () {
      expect(SwipeDirectionValue.next.wireValue, 'next');
      expect(SwipeDirectionValue.prev.wireValue, 'prev');
      expect(WallpaperPositionResultValue.systemEditor.wireValue, 'system_editor');
      expect(AutomationEntitlementValue.pro.wireValue, 'pro');
      expect(AutomationEntitlementValue.coinPass7d.wireValue, 'coin_pass_7d');
      expect(AutomationDisableReasonValue.userToggled.wireValue, 'user_toggled');
      expect(AutomationDisableReasonValue.proLapsed.wireValue, 'pro_lapsed');
      expect(AutomationDisableReasonValue.publishFailed.wireValue, 'publish_failed');
      expect(AutomationDisableReasonValue.workerError.wireValue, 'worker_error');
      expect(AutomationDisableReasonValue.modeConflict.wireValue, 'mode_conflict');
      expect(AutoRotatePassActionKindValue.gateShown.wireValue, 'gate_shown');
      expect(WatchSetStepValue.pick.wireValue, 'pick');
    });

    test('wallpaper_detail_dwell serializes all active dwell and action fields', () {
      const WallpaperDetailDwellEvent event = WallpaperDetailDwellEvent(
        itemId: 'w-123',
        provider: 'prism',
        source: 'wallpaper_screen',
        swipeIndex: 2,
        durationMs: 4200,
        didApply: true,
        didDownload: false,
        didFavourite: true,
        didShare: false,
        didEdit: false,
      );

      expect(event.eventName, 'wallpaper_detail_dwell');
      expect(event.toWireParameters(), <String, Object?>{
        'item_id': 'w-123',
        'provider': 'prism',
        'source': 'wallpaper_screen',
        'swipe_index': 2,
        'duration_ms': 4200,
        'did_apply': 1,
        'did_download': 0,
        'did_favourite': 1,
        'did_share': 0,
        'did_edit': 0,
      });
    });

    test('watch_set_saved preserves partial desktop failure visibility', () {
      const WatchSetSavedEvent event = WatchSetSavedEvent(
        watchType: WatchFormat.appleUltra,
        withDesktop: false,
        desktopRequested: true,
        desktopFailed: true,
        usedSmartDepthCrop: true,
        cropAdjusted: false,
        durationMs: 1800,
        itemId: 'w-9',
      );

      expect(event.eventName, 'watch_set_saved');
      expect(event.toWireParameters(), <String, Object?>{
        'watch_type': 'apple_ultra',
        'with_desktop': 0,
        'desktop_requested': 1,
        'desktop_failed': 1,
        'used_smart_depth_crop': 1,
        'crop_adjusted': 0,
        'duration_ms': 1800,
        'item_id': 'w-9',
      });
    });

    test('auto_rotate_enabled and disabled serialize new entitlement and reason fields', () {
      const AutoRotateEnabledEvent enabled = AutoRotateEnabledEvent(
        intervalMinutes: 60,
        target: WallpaperTarget.both,
        shuffle: true,
        wallpaperCount: 12,
        source: 'favourites',
        chargingOnly: true,
        entitlementType: AutomationEntitlementValue.coinPass7d,
        sourcesCapped: false,
      );
      expect(enabled.toWireParameters()['charging_only'], 1);
      expect(enabled.toWireParameters()['entitlement_type'], 'coin_pass_7d');
      expect(enabled.toWireParameters()['sources_capped'], 0);

      const AutoRotateDisabledEvent disabled = AutoRotateDisabledEvent(reason: AutomationDisableReasonValue.proLapsed);
      expect(disabled.toWireParameters(), <String, Object?>{'reason': 'pro_lapsed'});

      const LiveWallpaperSessionEvent liveSession = LiveWallpaperSessionEvent(
        durationMs: 1200,
        applied: false,
        mode: 'gradients',
        style: LiveWallpaperStyleValue.aurora,
        abandoned: false,
        outcome: 'confirm_in_preview',
      );
      expect(liveSession.toWireParameters()['applied'], 0);
      expect(liveSession.toWireParameters()['outcome'], 'confirm_in_preview');
    });

    test('readability_checked serializes zone, score_bucket, and needs_fix', () {
      const ReadabilityCheckedEvent event = ReadabilityCheckedEvent(
        zone: ReadabilityZone.clock,
        scoreBucket: 60,
        needsFix: true,
        surface: 'clock_overlay',
        durationMs: 42,
        cacheHit: false,
        itemId: 'w-42',
      );
      expect(event.eventName, 'readability_checked');
      expect(event.toWireParameters(), <String, Object?>{
        'zone': 'clock',
        'score_bucket': 60,
        'needs_fix': 1,
        'surface': 'clock_overlay',
        'duration_ms': 42,
        'cache_hit': 0,
        'item_id': 'w-42',
      });
    });
  });
}
