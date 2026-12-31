import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/auth/user_model.dart';
import 'package:Prism/core/analytics/analytics_correlation.dart';
import 'package:Prism/core/analytics/analytics_error_code.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/network/connectivity_service.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/core/platform/ios_wallpaper_guide.dart';
import 'package:Prism/core/platform/live_activity_channel.dart';
import 'package:Prism/core/platform/pigeon/prism_live_activity_api.g.dart';
import 'package:Prism/core/platform/pigeon/prism_media_api.g.dart';
import 'package:Prism/core/platform/wallpaper_capability.dart';
import 'package:Prism/core/purchases/first_wallpaper_paywall.dart';
import 'package:Prism/core/rating/rate_prompt_service.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/share/share_card.dart';
import 'package:Prism/core/share/share_sheet.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/ai_target_size.dart';
import 'package:Prism/core/utils/url_utils.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/widgets/coins/coin_balance_chip.dart';
import 'package:Prism/core/widgets/content_report/content_report_sheet.dart';
import 'package:Prism/core/widgets/menu_button/set_wallpaper_button.dart';
import 'package:Prism/core/widgets/popup/sign_in_pop_up.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/core/widgets/prism_refresh.dart';
import 'package:Prism/core/widgets/sign_in_prompt.dart';
import 'package:Prism/data/upload/wallpaper/wallfirestore.dart' as wallstore;
import 'package:Prism/features/ai_wallpaper/data/repositories/ai_generation_repository_impl.dart';
import 'package:Prism/features/ai_wallpaper/domain/ai_prompt_rules.dart';
import 'package:Prism/features/ai_wallpaper/domain/ai_rollout.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_charge_mode.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_duo_composition.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_follow_up.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_generation_record.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_pending_job.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_quality_tier.dart' show AiQualityTier;
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_style_preset.dart';
import 'package:Prism/features/ai_wallpaper/views/ai_prompt_pools.dart';
import 'package:Prism/features/ai_wallpaper/views/ai_wallpaper_helpers.dart';
import 'package:Prism/features/ai_wallpaper/views/pages/photo_wallpaper_page.dart';
import 'package:Prism/features/ai_wallpaper/views/widgets/ai_duo_fields.dart';
import 'package:Prism/features/ai_wallpaper/views/widgets/ai_error_copy.dart';
import 'package:Prism/features/ai_wallpaper/views/widgets/ai_generate_bar.dart';
import 'package:Prism/features/ai_wallpaper/views/widgets/ai_history_strip.dart';
import 'package:Prism/features/ai_wallpaper/views/widgets/ai_pickers.dart';
import 'package:Prism/features/ai_wallpaper/views/widgets/ai_preview_stage.dart';
import 'package:Prism/features/ai_wallpaper/views/widgets/ai_prompt_field.dart';
import 'package:Prism/features/ai_wallpaper/views/widgets/ai_remix_chip.dart';
import 'package:Prism/features/ai_wallpaper/views/widgets/ai_result_actions.dart';
import 'package:Prism/features/ai_wallpaper/views/widgets/ai_result_view.dart';
import 'package:Prism/features/ai_wallpaper/views/widgets/ai_sheets.dart';
import 'package:Prism/features/ai_wallpaper/views/widgets/ai_style_sheet.dart';
import 'package:Prism/features/ai_wallpaper/views/widgets/photo_wallpaper_widgets.dart';
import 'package:Prism/features/coin_packs/coin_packs.dart';
import 'package:Prism/features/daily_flow/daily_moment_config.dart';
import 'package:Prism/features/hints/domain/feature_hint.dart';
import 'package:Prism/features/hints/views/feature_hint.dart';
import 'package:Prism/features/readability/domain/readability.dart';
import 'package:Prism/features/session/domain/repositories/session_repository.dart';
import 'package:Prism/features/wall_remix/domain/wall_remix.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/clock_overlay.dart';
import 'package:Prism/features/wallpaper_position/domain/entities/wallpaper_placement.dart';
import 'package:Prism/features/wallpaper_upload/domain/entities/wall_submission_result.dart';
import 'package:Prism/features/weekly_challenges/biz/challenge_admission_tracker.dart';
import 'package:Prism/features/weekly_challenges/biz/confirm_challenge_submission.dart';
import 'package:Prism/features/weekly_challenges/domain/entities/weekly_challenge.dart';
import 'package:Prism/features/weekly_challenges/views/widgets/challenge_context_chip.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';

export 'package:Prism/features/weekly_challenges/domain/entities/weekly_challenge.dart' show ChallengeSeed;

bool canSubmitAiGeneration(AiGenerationRecord record, {required String currentUserId}) =>
    record.submittedWallId == null && record.userId == currentUserId;

List<AiGenerationRecord> mergeAiSubmissionHistory(
  List<AiGenerationRecord> fetched,
  Map<String, AiGenerationRecord> confirmed, {
  required String fetchedUserId,
}) {
  final Map<String, AiGenerationRecord> merged = <String, AiGenerationRecord>{
    for (final record in fetched) record.id: record,
  };
  for (final record in confirmed.values) {
    if (record.userId == fetchedUserId) {
      merged[record.id] = record;
    }
  }
  return merged.values.toList(growable: false);
}

@RoutePage(name: 'AiTabRoute')
class AiWallpaperTabPage extends StatefulWidget {
  const AiWallpaperTabPage({
    super.key,
    this.repository,
    this.submitForTesting,
    this.shareSheet,
    this.remixSeed,
    this.challengeSeed,
  });

  final AiGenerationRepositoryImpl? repository;

  /// The wall the user tapped Remix on. Its prompt and style fill the form, and a generation links back to it.
  final AiRemixSeed? remixSeed;
  final ChallengeSeed? challengeSeed;

  /// Opens the share sheet. Tests replace it.
  final ShareSheetOpen? shareSheet;
  final Future<WallSubmissionResult> Function()? submitForTesting;

  @override
  State<AiWallpaperTabPage> createState() => _AiWallpaperTabPageState();
}

enum _DraftField { style, quality, duo, folded, revealed }

class _AiWallpaperTabPageState extends State<AiWallpaperTabPage> {
  late final AiGenerationRepositoryImpl _repository = widget.repository ?? getIt<AiGenerationRepositoryImpl>();
  final Random _random = Random();
  final TextEditingController _promptController = TextEditingController();
  final TextEditingController _foldedController = TextEditingController();
  final TextEditingController _revealedController = TextEditingController();
  bool _duoReveal = false;
  final TextEditingController _variationController = TextEditingController();
  final FocusNode _promptFocus = FocusNode();
  final ScrollController _scroll = ScrollController();

  AiStylePreset _selectedStyle = AiStylePreset.abstract;
  AiQualityTier _selectedQualityTier = AiQualityTier.fast;
  AiRemixSeed? _remixLink;
  ChallengeSeed? _challengeLink;
  List<AiGenerationRecord> _history = <AiGenerationRecord>[];

  /// The wallpaper shown full-bleed. Null shows the prompt editor.
  AiGenerationRecord? _hero;
  AiApplyFromValue _heroFrom = AiApplyFromValue.hero;

  /// The wallpapers made since the page opened, oldest first.
  List<AiGenerationRecord> _session = <AiGenerationRecord>[];
  final Map<String, int> _uploadAwards = <String, int>{};
  final Map<String, AiGenerationRecord> _confirmedSubmissionRecords = <String, AiGenerationRecord>{};
  String _historyUserId = '';
  String _promptOwner = '';
  String _promptLoadingOwner = '';
  bool _promptHydrated = false;
  bool _promptRestored = false;
  bool _promptHasUserIntent = false;
  bool _settingPromptProgrammatically = false;
  String _observedPromptText = '';
  Timer? _promptSaveTimer;
  StreamSubscription<PrismUsersV2>? _sessionSubscription;
  StreamSubscription<bool>? _connectivitySubscription;
  bool _ownerSyncScheduled = false;
  Timer? _draftSaveTimer;

  /// The form fields the user changed while the saved draft was loading. The draft does not touch them.
  final Set<_DraftField> _draftFieldsEdited = <_DraftField>{};
  bool _reconcilingOfflineWork = false;
  String? _submittingQueuedId;

  /// The requests that a cancel takes or took off the queue. A queue pass can still hold a copy that it read from the
  /// disk before the cancel was written, and it must not send that copy.
  final Set<String> _cancelledQueuedIds = <String>{};

  /// The balance that was too low for the next queued generation. The queue waits until the balance changes.
  int? _queueBlockedAtBalance;

  /// Charges with a running submission, across every open studio. Recovery leaves them alone: the server may not have
  /// seen a slow request yet, and a recovery would cancel its charge.
  static final Set<String> _activeChargeIds = <String>{};
  List<QueuedAiGeneration> _queuedGenerations = <QueuedAiGeneration>[];

  /// The last prompt the app wrote itself. While the field still holds it, a new style may replace it.
  String _seededPrompt = '';
  int _sceneCursor = 0;
  AppLocalizations? _promptMessages;

  bool _loadingHistory = false;
  int _historyLoadGeneration = 0;
  bool _historyFailed = false;
  bool _loadingGeneration = false;
  bool _saving = false;
  bool _sharing = false;
  bool _submitting = false;
  bool _applying = false;
  bool _confirmingFollowUp = false;
  final Set<String> _unconfirmedSubmissionIds = <String>{};
  late final LifecycleDwellSession _studioDwell = LifecycleDwellSession(onLifecycle: _onDwellLifecycle);
  bool _studioVisible = true;
  bool _appResumed = true;
  int _generationsStarted = 0;
  int _generationsApplied = 0;

  void _onDwellLifecycle(AppLifecycleState state) {
    _appResumed = state == AppLifecycleState.resumed;
    _syncStudioDwell();
    if (_appResumed && _isLoggedIn) {
      unawaited(_reconcileOfflineWork());
    }
  }

  void _syncStudioDwell() {
    if (_studioVisible && _appResumed) {
      _studioDwell.resume();
    } else {
      _studioDwell.pause();
    }
  }

  static const int _maxPromptChars = 160;
  static const int _maxVariationChars = 160;

  @override
  void initState() {
    super.initState();
    _studioDwell
      ..attach()
      ..start();
    unawaited(
      analytics.track(
        AiStudioActionEvent(
          action: 'studio_viewed',
          detail: widget.remixSeed != null
              ? 'remix'
              : widget.challengeSeed != null
              ? 'challenge'
              : 'direct',
        ),
      ),
    );
    _promptController.addListener(_onPromptChanged);
    _foldedController.addListener(_onFoldedChanged);
    _revealedController.addListener(_onRevealedChanged);
    if (getIt.isRegistered<SessionRepository>()) {
      _sessionSubscription = getIt<SessionRepository>().watchCurrentUser().listen((_) => _syncOwnerAndReload());
    }
    if (getIt.isRegistered<ConnectivityService>()) {
      _connectivitySubscription = getIt<ConnectivityService>().onConnectionChange.listen((bool online) {
        if (online && mounted && _isLoggedIn) {
          unawaited(_reconcileOfflineWork(knownOnline: true));
        }
      });
    }
    _loadHistory();
    final AiRemixSeed? remixSeed = widget.remixSeed;
    if (remixSeed != null) _applyRemixSeed(remixSeed);
    _challengeLink = widget.challengeSeed;
    if (_challengeLink case final seed?) {
      _setPrompt(
        seed.theme.length > _maxPromptChars ? _clipPrompt(seed.theme) : seed.theme,
        userInitiated: true,
        updateSeed: false,
      );
    }
  }

  /// Fills the form from [seed]. Runs after [_loadHistory], which resets the prompt owner, so the remix prompt wins.
  void _applyRemixSeed(AiRemixSeed seed) {
    _remixLink = seed;
    final String prompt = seed.prompt.length <= _maxPromptChars ? seed.prompt : _clipPrompt(seed.prompt);
    _setPrompt(prompt, userInitiated: true, updateSeed: false);
    if (seed.style != null) _selectedStyle = seed.style!;
    _selectedQualityTier = remixTier(
      model: seed.model,
      balance: CoinsService.instance.balanceNotifier.value,
      isPro: app_state.prismUser.premium,
    );
  }

  String _clipPrompt(String prompt) {
    final int space = prompt.lastIndexOf(' ', _maxPromptChars);
    final String cut = prompt.substring(0, space > 0 ? space : _maxPromptChars);
    return cut.trim();
  }

  void _dropRemixLink() {
    final AiRemixSeed? link = _remixLink;
    if (link == null) return;
    analytics.track(RemixLinkDroppedEvent(sourceWallType: link.sourceType));
    setState(() => _remixLink = null);
    _onComposeDraftChanged();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool isCurrent = ModalRoute.isCurrentOf(context) ?? true;
    final bool tickerEnabled = TickerMode.valuesOf(context).enabled;
    _studioVisible = isCurrent && tickerEnabled;
    _syncStudioDwell();
    final AppLocalizations messages = context.l10n;
    final bool localeChanged = _promptMessages?.localeName != messages.localeName;
    _promptMessages = messages;
    if (localeChanged &&
        !_promptRestored &&
        !_promptHasUserIntent &&
        (_promptController.text.trim().isEmpty || _promptController.text.trim() == _seededPrompt.trim())) {
      _setPrompt(AiPromptPools.randomPrompt(messages, _selectedStyle, _random));
    }
  }

  @override
  void dispose() {
    final int durationMs = _studioDwell.finish();
    _studioDwell.dispose();
    unawaited(
      analytics.track(
        AiStudioSessionEndEvent(
          durationMs: durationMs,
          generationsStarted: _generationsStarted,
          generationsApplied: _generationsApplied,
        ),
      ),
    );
    _promptSaveTimer?.cancel();
    _draftSaveTimer?.cancel();
    unawaited(_sessionSubscription?.cancel());
    unawaited(_connectivitySubscription?.cancel());
    _promptController.dispose();
    _foldedController.dispose();
    _revealedController.dispose();
    _variationController.dispose();
    _promptFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  bool get _isLoggedIn => app_state.prismUser.loggedIn && app_state.prismUser.id.trim().isNotEmpty;

  String get _localOwnerId => _isLoggedIn ? app_state.prismUser.id : 'guest';

  void _syncOwnerAndReload() {
    if (!mounted || _promptOwner == _localOwnerId) return;
    unawaited(_loadHistory());
  }

  void _scheduleOwnerSync() {
    if (_ownerSyncScheduled) return;
    _ownerSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _ownerSyncScheduled = false;
      _syncOwnerAndReload();
    });
  }

  void _switchPromptOwner(String owner) {
    if (_promptOwner == owner && (_promptHydrated || _promptLoadingOwner == owner)) return;
    final String promptBeforeSwitch = _promptController.text;
    final bool fromGuest = _promptOwner.isEmpty || _promptOwner == 'guest';
    _promptSaveTimer?.cancel();
    _draftSaveTimer?.cancel();
    _promptOwner = owner;
    _promptLoadingOwner = owner;
    _promptHydrated = false;
    _promptRestored = false;
    _promptHasUserIntent = false;
    final AppLocalizations? messages = _promptMessages;
    if (messages != null) _setPrompt(AiPromptPools.randomPrompt(messages, _selectedStyle, _random));
    _variationController.clear();
    _duoReveal = false;
    _foldedController.clear();
    _revealedController.clear();
    if (_remixLink != null && fromGuest) {
      _setPrompt(promptBeforeSwitch, userInitiated: true, updateSeed: false);
    } else {
      _remixLink = null;
    }
    _draftFieldsEdited.clear();
    unawaited(_hydratePrompt(owner));
  }

  Future<void> _hydratePrompt(String owner) async {
    final AiRemixSeed? remix = _remixLink;
    bool untouched(_DraftField field) => !_draftFieldsEdited.contains(field);
    try {
      final String? prompt = await _repository.loadPrompt(userId: owner);
      final AiComposeDraft? draft = await _safeLoadComposeDraft(owner);
      if (!mounted || owner != _localOwnerId || owner != _promptOwner) return;
      final String? restoredPrompt = prompt ?? (draft != null && draft.prompt.isNotEmpty ? draft.prompt : null);
      if (restoredPrompt != null && !_promptHasUserIntent) {
        _promptRestored = true;
        _setPrompt(restoredPrompt, updateSeed: false);
      }
      if (draft != null && !_promptHasUserIntent && widget.remixSeed == null && widget.challengeSeed == null) {
        _settingPromptProgrammatically = true;
        try {
          setState(() {
            if (untouched(_DraftField.style)) _selectedStyle = draft.stylePreset;
            if (untouched(_DraftField.quality)) _selectedQualityTier = draft.qualityTier;
            if (untouched(_DraftField.duo)) _duoReveal = draft.duoReveal;
            if (untouched(_DraftField.folded)) _foldedController.text = draft.foldedPrompt;
            if (untouched(_DraftField.revealed)) _revealedController.text = draft.revealedPrompt;
            if (draft.remixSeed != null && identical(_remixLink, remix)) {
              _remixLink = draft.remixSeed;
            }
          });
        } finally {
          _settingPromptProgrammatically = false;
        }
      }
      _promptLoadingOwner = '';
      _promptHydrated = true;
      if (_promptHasUserIntent) _schedulePromptSave(owner);
      if (_draftFieldsEdited.isNotEmpty) _scheduleDraftSave(owner);
    } catch (error, stackTrace) {
      logger.w('Could not restore AI prompt', tag: 'ai_wallpaper', error: error, stackTrace: stackTrace);
      if (mounted && owner == _localOwnerId && owner == _promptOwner) {
        _promptLoadingOwner = '';
        _promptHydrated = true;
        if (_promptHasUserIntent) _schedulePromptSave(owner);
        if (_draftFieldsEdited.isNotEmpty) _scheduleDraftSave(owner);
      }
    }
  }

  void _onPromptChanged() {
    if (_settingPromptProgrammatically) return;
    final String text = _promptController.text;
    if (text == _observedPromptText) return;
    _observedPromptText = text;
    _promptHasUserIntent = true;
    if (!_promptHydrated || _promptOwner != _localOwnerId) return;
    _schedulePromptSave(_promptOwner);
  }

  // The Duo fields are empty when loading starts. A focus change also calls these, and it is not an edit.
  void _onFoldedChanged() => _onComposeDraftChanged(_foldedController.text.isEmpty ? null : _DraftField.folded);

  void _onRevealedChanged() => _onComposeDraftChanged(_revealedController.text.isEmpty ? null : _DraftField.revealed);

  void _onComposeDraftChanged([_DraftField? field]) {
    if (_settingPromptProgrammatically) return;
    if (!_promptHydrated || _promptOwner != _localOwnerId) {
      if (field != null) _draftFieldsEdited.add(field);
      return;
    }
    _scheduleDraftSave(_promptOwner);
  }

  void _schedulePromptSave(String owner) {
    _promptSaveTimer?.cancel();
    _promptSaveTimer = Timer(const Duration(milliseconds: 300), () {
      _savePromptNow(owner);
      _saveDraftNow(owner);
    });
  }

  void _scheduleDraftSave(String owner) {
    _draftSaveTimer?.cancel();
    _draftSaveTimer = Timer(const Duration(milliseconds: 300), () => _saveDraftNow(owner));
  }

  void _savePromptNow(String owner) {
    if (owner != _localOwnerId || owner != _promptOwner) return;
    unawaited(
      _repository.savePrompt(userId: owner, prompt: _promptController.text).catchError((
        Object error,
        StackTrace stackTrace,
      ) {
        logger.w('Could not save AI prompt', tag: 'ai_wallpaper', error: error, stackTrace: stackTrace);
      }),
    );
  }

  void _saveDraftNow(String owner) {
    if (owner != _localOwnerId || owner != _promptOwner) return;
    final AiComposeDraft draft = AiComposeDraft(
      prompt: _promptController.text,
      stylePreset: _selectedStyle,
      qualityTier: _selectedQualityTier,
      duoReveal: _duoReveal,
      foldedPrompt: _foldedController.text,
      revealedPrompt: _revealedController.text,
      remixSeed: _remixLink,
    );
    unawaited(_safeSaveComposeDraft(owner, draft));
  }

  Future<AiComposeDraft?> _safeLoadComposeDraft(String owner) async {
    try {
      return await _repository.loadComposeDraft(userId: owner);
    } catch (error, stackTrace) {
      if (error is UnimplementedError) return null;
      logger.w('Could not load AI compose draft', tag: 'ai_wallpaper', error: error, stackTrace: stackTrace);
      return null;
    }
  }

  Future<void> _safeSaveComposeDraft(String owner, AiComposeDraft draft) async {
    try {
      await _repository.saveComposeDraft(userId: owner, draft: draft);
    } catch (error, stackTrace) {
      if (error is UnimplementedError) return;
      logger.w('Could not save AI compose draft', tag: 'ai_wallpaper', error: error, stackTrace: stackTrace);
    }
  }

  /// False when the job is not on disk.
  Future<bool> _safeSavePendingJob(PendingAiJob job) async {
    try {
      await _repository.savePendingJob(job);
      return true;
    } catch (error, stackTrace) {
      if (error is UnimplementedError) return false;
      logger.w('Could not persist pending AI job', tag: 'ai_wallpaper', error: error, stackTrace: stackTrace);
      return false;
    }
  }

  Future<List<PendingAiJob>> _safeLoadPendingJobs(String userId) async {
    try {
      return await _repository.loadPendingJobs(userId: userId);
    } catch (error, stackTrace) {
      if (error is UnimplementedError) return const <PendingAiJob>[];
      logger.w('Could not load pending AI jobs', tag: 'ai_wallpaper', error: error, stackTrace: stackTrace);
      return const <PendingAiJob>[];
    }
  }

  Future<void> _safeClearPendingJob(String userId, String chargeTxId) async {
    try {
      await _repository.clearPendingJob(userId: userId, chargeTxId: chargeTxId);
    } catch (error, stackTrace) {
      if (error is UnimplementedError) return;
      logger.w('Could not clear pending AI job', tag: 'ai_wallpaper', error: error, stackTrace: stackTrace);
    }
  }

  Future<AiChargeRecoveryResult?> _safeRecoverPendingJob(
    PendingAiJob job, {
    required bool Function() shouldContinue,
  }) async {
    try {
      return await _repository.recoverPendingJob(job, shouldContinue: shouldContinue);
    } catch (error) {
      if (error is UnimplementedError) return null;
      return AiChargeTransientError(error);
    }
  }

  /// False when the request is not on disk.
  Future<bool> _safeEnqueueGeneration(QueuedAiGeneration queued) async {
    try {
      await _repository.enqueueGeneration(queued);
      return true;
    } catch (error, stackTrace) {
      if (error is UnimplementedError) return false;
      logger.w('Could not queue offline AI generation', tag: 'ai_wallpaper', error: error, stackTrace: stackTrace);
      return false;
    }
  }

  Future<List<QueuedAiGeneration>> _safeLoadQueuedGenerations(String userId) async {
    try {
      return await _repository.loadQueuedGenerations(userId: userId);
    } catch (error, stackTrace) {
      if (error is UnimplementedError) return const <QueuedAiGeneration>[];
      logger.w('Could not load queued AI generations', tag: 'ai_wallpaper', error: error, stackTrace: stackTrace);
      return const <QueuedAiGeneration>[];
    }
  }

  /// Takes [queued] off the disk and the page. False when it is still on disk.
  Future<bool> _removeQueued(QueuedAiGeneration queued) async {
    try {
      await _repository.removeQueuedGeneration(userId: queued.userId, id: queued.id);
    } catch (error, stackTrace) {
      if (error is! UnimplementedError) {
        logger.w('Could not remove queued AI generation', tag: 'ai_wallpaper', error: error, stackTrace: stackTrace);
        return false;
      }
    }
    if (mounted) {
      setState(() => _queuedGenerations = _queuedGenerations.where((item) => item.id != queued.id).toList());
    }
    return true;
  }

  List<QueuedAiGeneration> _visibleQueue(List<QueuedAiGeneration> queue) =>
      queue.where((QueuedAiGeneration item) => !item.cancelled && !_cancelledQueuedIds.contains(item.id)).toList();

  /// How long after a cancel a slow charge can still reach the server. It is longer than any server call runs.
  static const Duration _lateChargeWindow = Duration(minutes: 10);

  /// Gives back the charge of every cancelled request, and forgets the request once the server has answered for good.
  Future<void> _settleCancelledRequests(String ownerId, {required bool Function() ownsSession}) async {
    for (final QueuedAiGeneration item in await _safeLoadQueuedGenerations(ownerId)) {
      if (!mounted || !ownsSession()) return;
      if (!item.cancelled) continue;
      final CoinMutationResult refund = await CoinsService.instance.rollbackAiGenerationReservation(
        AiChargeMode.coinSpend,
        sourceTag: 'coins.rollback.ai_queue_cancelled',
        reservationTransactionId: CoinsService.spendTransactionId(userId: ownerId, requestId: item.id),
        operationId: item.id,
      );
      if (!ownsSession()) return;
      const Set<String> askAgain = <String>{
        'refund_daily_limit',
        'refund_denied_generation_in_progress',
        'refund_evidence_unavailable',
      };
      if (CoinsService.aiRefundOutcome(refund) == 'pending' || askAgain.contains(refund.reason)) continue;
      // The server has no such charge. A charge sent just before the cancel can still arrive, and then only this entry
      // gets the coins back.
      final int sinceCancelMs = DateTime.now().millisecondsSinceEpoch - (item.cancelledAtMs ?? 0);
      if (refund.reason == 'failed-precondition' && sinceCancelMs.abs() < _lateChargeWindow.inMilliseconds) continue;
      if (refund.reason != 'refund_denied_generation_succeeded') {
        final String chargeTxId = CoinsService.spendTransactionId(userId: ownerId, requestId: item.id);
        await _safeClearPendingJob(ownerId, chargeTxId);
      }
      // A finished wallpaper is paid for. Its pending job stays, and recovery brings it in.
      if (await _removeQueued(item)) _cancelledQueuedIds.remove(item.id);
    }
  }

  /// Keeps [queued] for a later try after its charge was given back. A refunded charge cannot pay for a new try, so
  /// the request gets a new charge id. The old request can stay on disk when the app closes or the delete fails: the
  /// next try then writes the same new id again, never a second copy that would be charged too. False when the new
  /// request is not on disk.
  Future<bool> _requeueWithNewCharge(QueuedAiGeneration queued) async {
    final QueuedAiGeneration next = queued.withId(queued.nextChargeId);
    final bool alreadyReplaced;
    try {
      final List<QueuedAiGeneration> stored = await _repository.loadQueuedGenerations(userId: queued.userId);
      alreadyReplaced = stored.any((QueuedAiGeneration item) => item.id == next.id);
    } catch (error, stackTrace) {
      logger.w('Could not read queued AI generations', tag: 'ai_wallpaper', error: error, stackTrace: stackTrace);
      return false;
    }
    // A replacement from an earlier try can be charged or cancelled by now, and a new copy would forget that.
    if (!alreadyReplaced && !await _safeEnqueueGeneration(next)) return false;
    if (!alreadyReplaced && mounted && app_state.prismUser.id == queued.userId) {
      setState(
        () => _queuedGenerations = <QueuedAiGeneration>[
          ..._queuedGenerations.where((QueuedAiGeneration item) => item.id != next.id),
          next,
        ],
      );
    }
    if (!await _removeQueued(queued)) {
      // It must not be sent again next to its replacement. As a cancelled entry it is only settled and deleted later.
      _cancelledQueuedIds.add(queued.id);
      await _safeEnqueueGeneration(queued.asCancelled(atMs: DateTime.now().millisecondsSinceEpoch));
    }
    return true;
  }

  Future<void> _safeRetryPendingHistorySync(String userId) async {
    try {
      await _repository.retryPendingHistorySync(userId: userId);
    } catch (error, stackTrace) {
      if (error is UnimplementedError) return;
      logger.w('Could not retry pending AI history sync', tag: 'ai_wallpaper', error: error, stackTrace: stackTrace);
    }
  }

  Future<List<AiGenerationRecord>> _fetchRemoteHistoryWindow({required String userId, required bool full}) async {
    if (!full) return _repository.fetchHistory(userId: userId);
    try {
      return await _repository.fetchFullHistory(userId: userId);
    } catch (error) {
      if (error is UnimplementedError) return _repository.fetchHistory(userId: userId);
      rethrow;
    }
  }

  void _retainGeneratedHero(AiGenerationRecord record) {
    final String url = record.displayUrl(isPremium: app_state.prismUser.premium);
    unawaited(aiRetainAssetBestEffort(url));
  }

  bool _isRecoverableChargeError(Object error) {
    if (isAiOfflineOrNetworkError(error)) return true;
    return error is AiGenerationApiException && (error.code == 'charge_in_progress' || error.statusCode == 409);
  }

  Future<void> _reconcileOfflineWork({bool knownOnline = false}) async {
    if (!mounted || !_isLoggedIn || _reconcilingOfflineWork) return;
    _reconcilingOfflineWork = true;
    final String ownerId = app_state.prismUser.id;
    final int ownerSession = CoinsService.instance.economySession;
    bool ownsSession() =>
        _isLoggedIn && app_state.prismUser.id == ownerId && ownerSession == CoinsService.instance.economySession;
    try {
      final List<QueuedAiGeneration> stored = await _safeLoadQueuedGenerations(ownerId);
      final List<QueuedAiGeneration> queued = _visibleQueue(stored);
      if (!mounted || !ownsSession()) return;
      if (_queuedGenerations.length != queued.length ||
          !_queuedGenerations.every((item) => queued.any((q) => q.id == item.id))) {
        setState(() => _queuedGenerations = queued);
      }

      final bool online = knownOnline || await _hasNetworkOrUnknown();
      if (!online || !mounted || !ownsSession()) return;

      await _safeRetryPendingHistorySync(ownerId);
      if (!mounted || !ownsSession()) return;

      // Before recovery, which can send a request again.
      await _settleCancelledRequests(ownerId, ownsSession: ownsSession);
      if (!mounted || !ownsSession()) return;

      bool recoveredFailure = false;
      final List<PendingAiJob> pendingJobs = await _safeLoadPendingJobs(ownerId);
      for (final PendingAiJob job in pendingJobs) {
        if (_activeChargeIds.contains(job.chargeTxId)) continue;
        // Recovering an earlier job takes a while, and this one can finish on its own in that time.
        final List<PendingAiJob> stillPending = await _safeLoadPendingJobs(ownerId);
        final List<QueuedAiGeneration> queueNow = await _safeLoadQueuedGenerations(ownerId);
        if (!mounted || !ownsSession()) return;
        // The app can close after a queued request became a pending job and before it left the queue.
        final QueuedAiGeneration? stillQueued = queueNow.where((item) => item.id == job.operationId).firstOrNull;
        bool isCancelled() => (stillQueued?.cancelled ?? false) || _cancelledQueuedIds.contains(job.operationId);
        if (isCancelled()) continue;
        if (_activeChargeIds.contains(job.chargeTxId) ||
            !stillPending.any((PendingAiJob item) => item.chargeTxId == job.chargeTxId)) {
          continue;
        }
        final AiChargeRecoveryResult? recovery = await _safeRecoverPendingJob(
          job,
          shouldContinue: () => mounted && ownsSession() && !isCancelled(),
        );
        if (recovery == null || !mounted || !ownsSession()) continue;
        switch (recovery) {
          case AiChargeRecovered(:final AiGenerationRecord record):
            if (stillQueued != null) await _removeQueued(stillQueued);
            CoinsService.instance.commitAiGenerationReservation(
              mode: job.chargeMode,
              coinsSpent: job.coinsSpent,
              operationId: job.operationId,
              chargeTransactionId: job.chargeTxId,
              sourceTag: 'coins.commit.ai_recovery',
            );
            _retainGeneratedHero(record);
            if (mounted && ownsSession()) {
              setState(() {
                ++_historyLoadGeneration;
                _loadingHistory = false;
                _historyFailed = false;
                _hero ??= record;
                _session = <AiGenerationRecord>[..._session.where((item) => item.id != record.id), record];
                _history = <AiGenerationRecord>[record, ..._history.where((item) => item.id != record.id)];
              });
              showGlintToast(context);
            }
          case AiChargeTerminalFailure():
            recoveredFailure = true;
            if (stillQueued != null) await _removeQueued(stillQueued);
            await _safeClearPendingJob(ownerId, job.chargeTxId);
            if (!ownsSession()) return;
            await CoinsService.instance.rollbackAiGenerationReservation(
              job.chargeMode,
              sourceTag: 'coins.rollback.ai_recovery',
              reservationTransactionId: job.chargeTxId,
              operationId: job.operationId,
            );
          case AiChargeNotStarted():
            final int ageMs = DateTime.now().millisecondsSinceEpoch - job.createdAtMs;
            if (ageMs >= 15000) {
              await _safeClearPendingJob(ownerId, job.chargeTxId);
              if (!ownsSession()) return;
              // The queue sends it again on the same charge.
              if (stillQueued != null) continue;
              await CoinsService.instance.rollbackAiGenerationReservation(
                job.chargeMode,
                sourceTag: 'coins.rollback.ai_recovery_not_started',
                reservationTransactionId: job.chargeTxId,
                operationId: job.operationId,
              );
            }
          case AiChargeStillRunning():
          case AiChargeTransientError():
          case AiChargeLegacyUnsupported():
            final int ageMs = DateTime.now().millisecondsSinceEpoch - job.createdAtMs;
            if (ageMs > const Duration(hours: 24).inMilliseconds) {
              await _safeClearPendingJob(ownerId, job.chargeTxId);
            }
        }
      }

      await _settleCancelledRequests(ownerId, ownsSession: ownsSession);
      // The queue waits after a failure here too: the server gives back only a few failed charges a day.
      if (recoveredFailure) return;
      final Set<String> submitted = <String>{};
      while (mounted && ownsSession() && !_loadingGeneration) {
        final List<QueuedAiGeneration> waiting = await _safeLoadQueuedGenerations(ownerId);
        if (!mounted || !ownsSession() || _loadingGeneration) return;
        // A request whose charge is still being recovered must not be sent a second time.
        final Set<String?> recovering = <String?>{
          for (final PendingAiJob job in await _safeLoadPendingJobs(ownerId)) job.operationId,
        };
        if (!mounted || !ownsSession() || _loadingGeneration) return;
        setState(() => _queuedGenerations = _visibleQueue(waiting));
        final QueuedAiGeneration? next = _queuedGenerations
            .where((item) => !submitted.contains(item.id) && !recovering.contains(item.id))
            .firstOrNull;
        if (next == null || !await _submitQueuedGeneration(next)) return;
        submitted.add(next.id);
      }
    } finally {
      _reconcilingOfflineWork = false;
    }
  }

  /// Submits [queued]. False when the queue must wait: it could not start and stays queued, or its generation failed.
  Future<bool> _submitQueuedGeneration(QueuedAiGeneration queued) async {
    if (!mounted || _loadingGeneration || _confirmingFollowUp || !_isLoggedIn || !_isRolloutEligible) return false;
    if (_queueBlockedAtBalance == app_state.prismUser.coins) return false;
    _queueBlockedAtBalance = null;
    _submittingQueuedId = queued.id;
    try {
      return await _runQueuedGeneration(queued);
    } finally {
      _submittingQueuedId = null;
    }
  }

  Future<bool> _runQueuedGeneration(QueuedAiGeneration queued) {
    return _runGeneration(
      queued: queued,
      prompt: queued.prompt,
      style: queued.stylePreset,
      qualityTier: queued.qualityTier,
      isDuo: queued.isDuoReveal,
      targetSize: queued.targetSize,
      foldedPrompt: queued.foldedPrompt,
      revealedPrompt: queued.revealedPrompt,
      request: (AiChargeMode mode, int coinsSpent, String? chargeTxId, String? remixOf) => _repository.generate(
        prompt: queued.prompt,
        stylePreset: queued.stylePreset,
        qualityTier: queued.qualityTier,
        targetSize: queued.targetSize,
        format: queued.format,
        foldedPrompt: queued.foldedPrompt,
        revealedPrompt: queued.revealedPrompt,
        chargeMode: mode,
        coinsSpent: coinsSpent,
        chargeTxId: chargeTxId,
        remixOf: remixOf,
      ),
      successEvent: (AiGenerationRecord generated, AiChargeMode mode, int coinsSpent) =>
          AiGenerateSuccessEvent(provider: generated.provider, mode: mode, coinsSpent: coinsSpent),
      onSuccess: (AiGenerationRecord generated) {
        if (isAiAspectRatioMismatch(generated: generated, targetSize: queued.targetSize)) {
          toasts.info(context.l10n.economyAiCropMayDiffer);
        }
      },
    );
  }

  Future<void> _cancelQueuedGeneration(QueuedAiGeneration queued) async {
    // From here on no queue pass sends it, also while the disk is still busy with the cancel.
    if (queued.id == _submittingQueuedId || !_cancelledQueuedIds.add(queued.id)) return;
    bool cancelled = false;
    try {
      final List<QueuedAiGeneration> stored = await _safeLoadQueuedGenerations(queued.userId);
      if (!mounted) return;
      final QueuedAiGeneration current = stored.where((item) => item.id == queued.id).firstOrNull ?? queued;
      if (!current.chargeStarted) {
        cancelled = await _removeQueued(queued);
        return;
      }
      // The coins may be spent, and this entry is the only trace of that charge.
      cancelled = await _safeEnqueueGeneration(current.asCancelled(atMs: DateTime.now().millisecondsSinceEpoch));
      if (!cancelled || !mounted) return;
      setState(() => _queuedGenerations = _queuedGenerations.where((item) => item.id != queued.id).toList());
      unawaited(_reconcileOfflineWork());
    } finally {
      // A cancel that did not reach the disk leaves the request in the queue.
      if (!cancelled) _cancelledQueuedIds.remove(queued.id);
    }
  }

  bool get _isRolloutEligible => aiRolloutEligible(
    aiEnabled: app_state.aiEnabled,
    rolloutPercent: app_state.aiRolloutPercent,
    loggedIn: _isLoggedIn,
    userId: app_state.prismUser.id,
  );

  void _setPrompt(String prompt, {bool userInitiated = false, bool updateSeed = true}) {
    if (updateSeed) _seededPrompt = prompt;
    if (userInitiated) {
      _promptHasUserIntent = true;
    }
    _settingPromptProgrammatically = true;
    try {
      _promptController.value = TextEditingValue(
        text: prompt,
        selection: TextSelection.collapsed(offset: prompt.length),
      );
      _observedPromptText = prompt;
    } finally {
      _settingPromptProgrammatically = false;
    }
    if (userInitiated && _promptHydrated) _schedulePromptSave(_promptOwner);
  }

  void _shufflePrompt() {
    final AppLocalizations? messages = _promptMessages;
    if (messages == null) return;
    setState(() => _setPrompt(AiPromptPools.randomPrompt(messages, _selectedStyle, _random), userInitiated: true));
    analytics.track(AiPromptShuffledEvent(style: _selectedStyle.apiValue));
  }

  void _useSceneIdea() {
    final AppLocalizations? messages = _promptMessages;
    if (messages == null) return;
    unawaited(analytics.track(AiStudioActionEvent(action: 'scene_idea', detail: _selectedStyle.apiValue)));
    setState(() => _setPrompt(AiPromptPools.sceneIdea(messages, _selectedStyle, _sceneCursor++), userInitiated: true));
  }

  void _selectStyle(AiStylePreset style, AiStylePickSource source) {
    analytics.track(AiStylePickedEvent(style: style.apiValue, source: source));
    setState(() => _selectedStyle = style);
    if (!_promptHydrated) _draftFieldsEdited.add(_DraftField.style);
    final String typed = _promptController.text.trim();
    if (typed.isEmpty || typed == _seededPrompt.trim()) {
      _shufflePrompt();
    } else {
      _onComposeDraftChanged();
    }
  }

  Future<void> _openStyleSheet() async {
    if (_loadingGeneration) return;
    analytics.track(AiStyleSheetOpenedEvent(style: _selectedStyle.apiValue));
    final AiStylePreset? picked = await showAiStyleSheet(context, selected: _selectedStyle);
    if (picked != null && mounted && !_loadingGeneration) _selectStyle(picked, AiStylePickSource.sheet);
  }

  void _scrollToTop() {
    if (!_scroll.hasClients || _scroll.offset <= 0) return;
    _scroll.animateOrJump(0, duration: context.motion(PrismDurations.base), curve: PrismCurves.enter);
  }

  void _selectFromHistory(AiGenerationRecord record) {
    PrismHaptics.selection();
    unawaited(analytics.track(AiStudioActionEvent(action: 'history_item_tapped', detail: record.id)));
    setState(() {
      _hero = record;
      _heroFrom = AiApplyFromValue.hero;
      _challengeLink = record.challengeId == null
          ? null
          : ChallengeSeed(id: record.challengeId!, theme: record.challengeTheme ?? '');
    });
    if (record.isDuoReveal) unawaited(_openDuo(record));
  }

  void _selectTake(AiGenerationRecord record) {
    if (record.id == _hero?.id) return;
    PrismHaptics.selection();
    final int position = _session.indexWhere((AiGenerationRecord take) => take.id == record.id);
    setState(() {
      _hero = record;
      _heroFrom = AiApplyFromValue.strip;
      _challengeLink = record.challengeId == null
          ? null
          : ChallengeSeed(id: record.challengeId!, theme: record.challengeTheme ?? '');
    });
    analytics.track(AiStripSwappedEvent(position: position, count: _session.length));
    if (record.isDuoReveal) unawaited(_openDuo(record));
  }

  void _closeResult() => setState(() => _hero = null);

  Future<bool> _hasNetworkOrUnknown() async {
    try {
      return await getIt<ConnectivityService>().hasConnection();
    } catch (error, stackTrace) {
      logger.w('Connectivity check failed', tag: 'ai_wallpaper', error: error, stackTrace: stackTrace);
      return true;
    }
  }

  Future<void> _loadHistory({bool userInitiated = false}) async {
    final int loadGeneration = ++_historyLoadGeneration;
    final String userId = app_state.prismUser.id;
    final int ownerSession = CoinsService.instance.economySession;
    bool isCurrentLoad() =>
        mounted &&
        _isLoggedIn &&
        app_state.prismUser.id == userId &&
        ownerSession == CoinsService.instance.economySession &&
        loadGeneration == _historyLoadGeneration;
    _switchPromptOwner(_localOwnerId);
    if (_historyUserId != userId) {
      _historyUserId = userId;
      _history = <AiGenerationRecord>[];
      _hero = null;
      _session = <AiGenerationRecord>[];
      _queuedGenerations = <QueuedAiGeneration>[];
      _queueBlockedAtBalance = null;
      _confirmedSubmissionRecords.clear();
      _uploadAwards.clear();
      _unconfirmedSubmissionIds.clear();
    }
    if (!_isLoggedIn) {
      setState(() {
        _loadingHistory = false;
        _history = <AiGenerationRecord>[];
        _hero = null;
        _session = <AiGenerationRecord>[];
        _queuedGenerations = <QueuedAiGeneration>[];
        _confirmedSubmissionRecords.clear();
        _uploadAwards.clear();
        _unconfirmedSubmissionIds.clear();
      });
      return;
    }
    setState(() {
      _loadingHistory = true;
      _historyFailed = false;
    });
    try {
      final List<AiGenerationRecord> local = await _repository.fetchLocalHistory(userId: userId);
      if (!isCurrentLoad()) return;
      if (local.isNotEmpty) {
        final List<AiGenerationRecord> localWithConfirmed = mergeAiSubmissionHistory(
          local,
          _confirmedSubmissionRecords,
          fetchedUserId: userId,
        );
        setState(() => _history = localWithConfirmed);
      }
      final bool online = await _hasNetworkOrUnknown();
      if (!mounted || !isCurrentLoad()) return;
      if (!online) {
        final List<QueuedAiGeneration> queued = await _safeLoadQueuedGenerations(userId);
        if (!mounted || !isCurrentLoad()) return;
        setState(() {
          _historyFailed = local.isEmpty;
          _queuedGenerations = _visibleQueue(queued);
        });
        if (userInitiated) toasts.error(context.l10n.economyAiOfflineSavedHistory);
        return;
      }
      final result = await _fetchRemoteHistoryWindow(userId: userId, full: userInitiated);
      if (!isCurrentLoad()) return;
      final mergedResult = mergeAiSubmissionHistory(result, _confirmedSubmissionRecords, fetchedUserId: userId);
      setState(() => _history = mergedResult);
      analytics.track(AiHistoryOpenedEvent(count: result.length));
      unawaited(_reconcileOfflineWork(knownOnline: true));
    } catch (error, stackTrace) {
      logger.w('AI history fetch failed', tag: 'ai_wallpaper', error: error, stackTrace: stackTrace);
      if (mounted && isCurrentLoad()) {
        unawaited(analytics.track(const AiStudioActionEvent(action: 'history_failed')));
        setState(() => _historyFailed = true);
        toasts.error(aiHistoryFailureMessage(context.l10n, error), haptic: userInitiated);
      }
    } finally {
      if (mounted && loadGeneration == _historyLoadGeneration) {
        setState(() => _loadingHistory = false);
      }
    }
  }

  void _promptSignIn() {
    googleSignInPopUp(context, () {
      if (mounted) _loadHistory();
    });
  }

  bool _canStartGeneration() {
    if (_loadingGeneration || _confirmingFollowUp) return false;
    if (!_isLoggedIn) {
      _promptSignIn();
      return false;
    }
    if (!_isRolloutEligible) {
      toasts.error(context.l10n.economyAiGenerationRollingOut);
      return false;
    }
    return true;
  }

  Future<bool> _isOnlineForGeneration({required bool Function() ownsSession, required bool allowOfflineQueue}) async {
    final bool online = await _hasNetworkOrUnknown();
    if (!online && !allowOfflineQueue && mounted && ownsSession()) {
      toasts.error(context.l10n.economyAiConnectToGenerate);
    }
    return online;
  }

  /// Says no before any coins move when the worker would refuse one of [texts].
  bool _refuseBlockedPrompt(List<String> texts, {required bool isDuo}) {
    if (!texts.any((String text) => isAiPromptBlocked(text, isDuo: isDuo))) return false;
    unawaited(analytics.track(const AiStudioActionEvent(action: 'validation_failed', reason: 'unsafe_prompt')));
    toasts.error(context.l10n.economyAiPromptBlockedNoCoins);
    return true;
  }

  Future<void> _generate() async {
    if (!_canStartGeneration()) return;

    final AiDuoComposition? duo;
    if (_duoReveal) {
      if (!AiDuoComposition.isValidPrompt(_foldedController.text) ||
          !AiDuoComposition.isValidPrompt(_revealedController.text)) {
        unawaited(
          analytics.track(const AiStudioActionEvent(action: 'validation_failed', reason: 'invalid_duo_prompt')),
        );
        toasts.error(context.l10n.duoPromptValidation);
        return;
      }
      duo = AiDuoComposition(foldedPrompt: _foldedController.text, revealedPrompt: _revealedController.text);
    } else {
      duo = null;
    }
    final String prompt = duo?.foldedPrompt ?? _promptController.text.trim();
    if (prompt.isEmpty) {
      unawaited(analytics.track(const AiStudioActionEvent(action: 'validation_failed', reason: 'empty_prompt')));
      _promptFocus.requestFocus();
      return;
    }
    if (prompt.length > _maxPromptChars) {
      unawaited(analytics.track(const AiStudioActionEvent(action: 'validation_failed', reason: 'prompt_too_long')));
      toasts.error(context.l10n.economyAiPromptTooLong(_maxPromptChars));
      return;
    }
    if (_refuseBlockedPrompt(<String>[prompt, ?duo?.revealedPrompt], isDuo: duo != null)) return;
    final AiStylePreset style = _selectedStyle;
    final AiQualityTier qualityTier = _selectedQualityTier;
    final String targetSize = duo != null
        ? AiDuoComposition.targetSize
        : aiTargetSize(size: MediaQuery.sizeOf(context), devicePixelRatio: MediaQuery.devicePixelRatioOf(context));
    await _runGeneration(
      prompt: prompt,
      style: style,
      qualityTier: qualityTier,
      isDuo: duo != null,
      targetSize: targetSize,
      foldedPrompt: duo?.foldedPrompt,
      revealedPrompt: duo?.revealedPrompt,
      request: (AiChargeMode mode, int coinsSpent, String? chargeTxId, String? remixOf) => _repository.generate(
        prompt: prompt,
        stylePreset: style,
        qualityTier: qualityTier,
        targetSize: targetSize,
        format: duo == null ? null : AiDuoComposition.format,
        foldedPrompt: duo?.foldedPrompt,
        revealedPrompt: duo?.revealedPrompt,
        chargeMode: mode,
        coinsSpent: coinsSpent,
        chargeTxId: chargeTxId,
        remixOf: remixOf,
      ),
      successEvent: (AiGenerationRecord generated, AiChargeMode mode, int coinsSpent) =>
          AiGenerateSuccessEvent(provider: generated.provider, mode: mode, coinsSpent: coinsSpent),
      onSuccess: (AiGenerationRecord generated) {
        if (isAiAspectRatioMismatch(generated: generated, targetSize: targetSize)) {
          toasts.info(context.l10n.economyAiCropMayDiffer);
        }
      },
    );
  }

  /// Makes a new take of the hero. [prompt] is what to change: typed in the refine sheet, or a follow-up chip's.
  Future<void> _generateVariation({required String prompt, required bool fromSheet}) async {
    if (!_canStartGeneration()) return;

    if (prompt.isEmpty) {
      unawaited(analytics.track(const AiStudioActionEvent(action: 'validation_failed', reason: 'empty_variation')));
      toasts.error(context.l10n.economyAiDescribeChanges);
      return;
    }
    if (prompt.length > _maxVariationChars) {
      unawaited(analytics.track(const AiStudioActionEvent(action: 'validation_failed', reason: 'variation_too_long')));
      toasts.error(context.l10n.economyAiVariationTooLong(_maxVariationChars));
      return;
    }
    final AiGenerationRecord? latest = _hero;
    if (latest == null || latest.userId != app_state.prismUser.id || !app_state.aiVariationsEnabled) {
      unawaited(
        analytics.track(const AiStudioActionEvent(action: 'validation_failed', reason: 'variation_unavailable')),
      );
      toasts.error(context.l10n.economyAiVariationUnavailable);
      return;
    }
    if (_refuseBlockedPrompt(<String>[prompt], isDuo: latest.isDuoReveal)) return;
    final AiStylePreset style = _selectedStyle;
    final AiQualityTier qualityTier = latest.qualityTier;
    await _runGeneration(
      prompt: prompt,
      style: style,
      qualityTier: qualityTier,
      isDuo: latest.isDuoReveal,
      request: (AiChargeMode mode, int coinsSpent, String? chargeTxId, String? remixOf) =>
          _repository.generateVariation(
            generationId: latest.id,
            originalRecord: latest,
            chargeMode: mode,
            coinsSpent: coinsSpent,
            variationPrompt: prompt,
            chargeTxId: chargeTxId,
            remixOf: remixOf,
          ),
      successEvent: (AiGenerationRecord generated, AiChargeMode mode, int coinsSpent) =>
          AiVariationUsedEvent(provider: generated.provider, mode: mode, coinsSpent: coinsSpent),
      onSuccess: (_) {
        if (fromSheet) _variationController.clear();
      },
      variationOf: latest,
    );
  }

  int get _confirmedFollowUpCost {
    try {
      if (!getIt.isRegistered<SettingsLocalDataSource>()) return 0;
      return getIt<SettingsLocalDataSource>().get<int>(PersistenceKeys.aiFollowUpConfirmedCost, defaultValue: 0);
    } catch (error, stackTrace) {
      logger.w(
        'Could not read the confirmed follow-up price',
        tag: 'ai_wallpaper',
        error: error,
        stackTrace: stackTrace,
      );
      return 0;
    }
  }

  void _saveConfirmedFollowUpCost(int cost) {
    try {
      if (!getIt.isRegistered<SettingsLocalDataSource>()) return;
      unawaited(
        getIt<SettingsLocalDataSource>().set(PersistenceKeys.aiFollowUpConfirmedCost, cost).catchError((Object error) {
          logger.w('Could not save the confirmed follow-up price', tag: 'ai_wallpaper', error: error);
        }),
      );
    } catch (error, stackTrace) {
      logger.w(
        'Could not save the confirmed follow-up price',
        tag: 'ai_wallpaper',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Runs [followUp] on the hero at its tier's price. The first time, and when the price goes up, the user confirms.
  Future<void> _runFollowUp(AiFollowUp followUp) async {
    final AiGenerationRecord? parent = _hero;
    if (parent == null || _loadingGeneration || _confirmingFollowUp || !app_state.aiVariationsEnabled) return;
    final String ownerId = app_state.prismUser.id;
    final int cost = parent.qualityTier.costFor(isPro: app_state.prismUser.premium);
    if (cost > _confirmedFollowUpCost) {
      _confirmingFollowUp = true;
      final bool confirmed;
      try {
        confirmed = await showAiFollowUpConfirmSheet(context, cost: cost);
      } finally {
        _confirmingFollowUp = false;
      }
      unawaited(
        analytics.track(AiStudioActionEvent(action: 'follow_up_confirm', detail: confirmed ? 'accepted' : 'cancelled')),
      );
      if (!confirmed || !mounted || _hero?.id != parent.id || app_state.prismUser.id != ownerId) return;
      // A price that rose while the sheet was open was never confirmed. The next tap asks at the new price.
      if (parent.qualityTier.costFor(isPro: app_state.prismUser.premium) > cost) return;
      _saveConfirmedFollowUpCost(cost);
    }
    analytics.track(AiFollowUpUsedEvent(chipId: followUp.name));
    await _generateVariation(prompt: followUp.prompt, fromSheet: false);
  }

  /// Runs one generation from the coin charge to the result. [queued] is the offline request it comes from: its remix
  /// and challenge count, not the ones on the page now. False when [queued] could not start and stays in the queue,
  /// and when the generation failed. The queue stops then: the server gives back only a few failed charges a day, so
  /// the other queued requests must not all be charged into the same failure.
  Future<bool> _runGeneration({
    required String prompt,
    required AiStylePreset style,
    required AiQualityTier qualityTier,
    required Future<AiGenerationRecord> Function(AiChargeMode mode, int coinsSpent, String? chargeTxId, String? remixOf)
    request,
    required AnalyticsEvent Function(AiGenerationRecord generated, AiChargeMode mode, int coinsSpent) successEvent,
    required void Function(AiGenerationRecord generated) onSuccess,
    AiGenerationRecord? variationOf,
    bool isDuo = false,
    String? targetSize,
    String? foldedPrompt,
    String? revealedPrompt,
    QueuedAiGeneration? queued,
  }) async {
    if (_promptOwner != _localOwnerId) {
      unawaited(_loadHistory());
      return false;
    }
    if (!_canStartGeneration()) return false;
    final bool variation = variationOf != null;
    final AiRemixSeed? remixLink = queued == null || queued.remixOf == _remixLink?.wallDocId ? _remixLink : null;
    // A variation keeps its parent's style and remix link, whatever the form shows.
    final String reportedStyle = (variationOf?.stylePreset ?? style).apiValue;
    final String? remixOf = queued != null
        ? queued.remixOf
        : variationOf == null || variationOf.remixOf == remixLink?.wallDocId
        ? remixLink?.wallDocId
        : null;
    final bool isRemix = remixOf != null;
    final String? queuedChallengeId = queued?.challengeId;
    final ChallengeSeed? challengeLink = queued != null
        ? (queuedChallengeId == null ? null : ChallengeSeed(id: queuedChallengeId, theme: queued.challengeTheme ?? ''))
        : variation && _hero?.challengeId != _challengeLink?.id
        ? null
        : _challengeLink;
    final String ownerId = app_state.prismUser.id;
    final int ownerSession = CoinsService.instance.economySession;
    bool ownsSession() =>
        _isLoggedIn && app_state.prismUser.id == ownerId && ownerSession == CoinsService.instance.economySession;
    final String operationId = queued?.id ?? AnalyticsCorrelation.newId();
    final Stopwatch elapsed = Stopwatch()..start();
    setState(() => _loadingGeneration = true);
    _scrollToTop();
    final bool online = await _isOnlineForGeneration(ownsSession: ownsSession, allowOfflineQueue: !variation);
    if (!online || !mounted || !ownsSession()) {
      if (!online && !variation && queued == null && mounted && ownsSession()) {
        final QueuedAiGeneration waiting = QueuedAiGeneration(
          id: operationId,
          userId: ownerId,
          prompt: prompt,
          stylePreset: style,
          qualityTier: qualityTier,
          targetSize: targetSize ?? '1080x1920',
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
          format: isDuo ? AiDuoComposition.format : null,
          foldedPrompt: foldedPrompt,
          revealedPrompt: revealedPrompt,
          remixOf: remixOf,
          challengeId: challengeLink?.id,
          challengeTheme: challengeLink?.theme,
        );
        final bool saved = await _safeEnqueueGeneration(waiting);
        if (mounted && ownsSession()) {
          if (saved) {
            setState(() => _queuedGenerations = <QueuedAiGeneration>[..._queuedGenerations, waiting]);
            toasts.info(context.l10n.accountWaitingToSync);
          } else {
            toasts.error(context.l10n.economyAiConnectToGenerate);
          }
        }
      }
      // An aborted attempt is not reported under the account that replaced its owner.
      if (ownsSession()) {
        analytics.track(
          AiGenerateFailedEvent(
            error: online ? 'cancelled' : 'offline',
            errorCategory: online ? 'cancelled' : 'offline',
            refundResult: 'not_required',
            mode: AiChargeMode.insufficient,
            operationId: operationId,
            durationMs: elapsed.elapsedMilliseconds,
            style: reportedStyle,
            quality: qualityTier.apiValue,
            isDuo: isDuo,
            isVariation: variation,
            isRemix: isRemix,
            stage: 'connectivity',
          ),
        );
      }
      if (mounted) setState(() => _loadingGeneration = false);
      return false;
    }

    if (queued != null && !queued.chargeStarted) {
      final bool marked = await _safeEnqueueGeneration(queued.withChargeStarted());
      // Another account can sign in during the write, and it must not pay for this request.
      if (!marked || !mounted || !ownsSession()) {
        if (mounted) setState(() => _loadingGeneration = false);
        return false;
      }
    }
    final reservation = await CoinsService.instance.reserveForAiGeneration(
      qualityTier: qualityTier,
      requestId: queued?.id,
      operationId: operationId,
      sourceTag: 'coins.reserve.ai_screen',
    );
    if (!mounted || !ownsSession()) {
      String refundOutcome = 'not_required';
      if (reservation.refundPending) {
        refundOutcome = 'pending';
      } else if (queued != null) {
        // It stays queued, and the next try uses the same charge.
      } else if (reservation.success && ownsSession()) {
        final CoinMutationResult rollback = await CoinsService.instance.rollbackAiGenerationReservation(
          reservation.mode,
          sourceTag: 'coins.rollback.ai_screen',
          reservationTransactionId: reservation.transactionId,
          operationId: operationId,
        );
        refundOutcome = CoinsService.aiRefundOutcome(rollback, charged: reservation.coinsSpent > 0);
      }
      if (ownsSession()) {
        analytics.track(
          AiGenerateFailedEvent(
            error: 'aborted',
            errorCategory: 'aborted',
            mode: reservation.mode,
            operationId: operationId,
            durationMs: elapsed.elapsedMilliseconds,
            chargeTransactionId: reservation.transactionId,
            refundResult: refundOutcome,
            style: reportedStyle,
            quality: qualityTier.apiValue,
            isDuo: isDuo,
            isVariation: variation,
            isRemix: isRemix,
            stage: 'reserve',
          ),
        );
      }
      if (mounted) setState(() => _loadingGeneration = false);
      return false;
    }
    if (reservation.refundPending) {
      analytics.track(
        AiGenerateFailedEvent(
          error: 'charge_unconfirmed',
          errorCategory: 'charge_unconfirmed',
          mode: reservation.mode,
          operationId: operationId,
          durationMs: elapsed.elapsedMilliseconds,
          chargeTransactionId: reservation.transactionId,
          refundResult: 'pending',
          style: reportedStyle,
          quality: qualityTier.apiValue,
          isDuo: isDuo,
          isVariation: variation,
          isRemix: isRemix,
          stage: 'reserve',
        ),
      );
      if (queued == null) {
        toasts.error(context.l10n.economyAiChargeUnconfirmed);
      } else {
        // The next try repeats the same charge id, so the charge counts once whether or not it went through.
        toasts.info(context.l10n.accountWaitingToSync);
      }
      setState(() => _loadingGeneration = false);
      return false;
    }
    if (!reservation.success || reservation.mode == AiChargeMode.insufficient) {
      final bool short = reservation.mutation.insufficientBalance;
      final String category = short ? 'insufficient_balance' : 'charge_failed';
      analytics.track(
        AiGenerateFailedEvent(
          error: category,
          errorCategory: category,
          mode: reservation.mode,
          refundResult: 'not_required',
          operationId: operationId,
          durationMs: elapsed.elapsedMilliseconds,
          style: reportedStyle,
          quality: qualityTier.apiValue,
          isDuo: isDuo,
          isVariation: variation,
          isRemix: isRemix,
          stage: 'reserve',
        ),
      );
      if (queued != null && short) _queueBlockedAtBalance = app_state.prismUser.coins;
      if (short) {
        final int cost = qualityTier.costFor(isPro: app_state.prismUser.premium);
        CoinsService.instance.logLowBalanceNudge(sourceTag: 'coins.ai_generation.low_balance', requiredCoins: cost);
        showCoinShortfall(
          context,
          message: context.l10n.economyAiNeedCoinsToGenerate(cost),
          source: 'ai_wallpaper',
          cost: cost,
        );
      } else {
        toasts.error(context.l10n.economyAiGenerateFailed);
      }
      setState(() => _loadingGeneration = false);
      if (queued != null && reservation.mutation.reason == 'spend_refunded') await _requeueWithNewCharge(queued);
      return false;
    }

    bool generationSucceeded = false;
    bool generationFailed = false;
    AiGenerationActivity? liveActivity;
    PendingAiJob? pendingJob;
    bool pendingJobSaved = false;
    Future<void>? pendingJobCleared;
    try {
      final ColorScheme colors = Theme.of(context).colorScheme;
      final AppLocalizations activityText = context.l10n;
      // The charge exists from here on, so it is saved before anything else can take time or fail.
      final String? chargeTxId = reservation.transactionId;
      if (chargeTxId != null && chargeTxId.isNotEmpty) {
        _activeChargeIds.add(chargeTxId);
        pendingJob = PendingAiJob(
          userId: ownerId,
          chargeTxId: chargeTxId,
          prompt: prompt,
          stylePreset: variationOf?.stylePreset ?? style,
          qualityTier: qualityTier,
          targetSize: targetSize ?? '1080x1920',
          chargeMode: reservation.mode,
          coinsSpent: reservation.coinsSpent,
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
          operationId: operationId,
          format: isDuo ? AiDuoComposition.format : null,
          foldedPrompt: foldedPrompt,
          revealedPrompt: revealedPrompt,
          remixOf: remixOf,
          parentGenerationId: variationOf?.id,
          challengeId: challengeLink?.id,
          challengeTheme: challengeLink?.theme,
        );
        pendingJobSaved = await _safeSavePendingJob(pendingJob);
      }
      liveActivity = await LiveActivityChannel.startAiGeneration(
        AiActivityRequest(
          prompt: prompt,
          style: style.label,
          accentArgb: colors.primary.toARGB32(),
          swatchArgb: style.swatchColors.map((Color c) => c.toARGB32()).toList(),
          generatingTitle: activityText.aiLiveActivityGenerating,
          readyTitle: activityText.aiLiveActivityReady,
          failedTitle: activityText.aiLiveActivityFailed,
          staleTitle: activityText.aiLiveActivityStale,
          openLabel: activityText.aiLiveActivityOpen,
        ),
      );
      if (!mounted || !ownsSession()) {
        await liveActivity?.cancel();
        if (ownsSession()) {
          if (pendingJob != null) await _safeClearPendingJob(ownerId, pendingJob.chargeTxId);
          // It stays queued, and the next try uses the same charge.
          if (queued != null) return false;
          final CoinMutationResult rollback = await CoinsService.instance.rollbackAiGenerationReservation(
            reservation.mode,
            sourceTag: 'coins.rollback.ai_screen',
            reservationTransactionId: reservation.transactionId,
            operationId: operationId,
          );
          if (!ownsSession()) return true;
          analytics.track(
            AiGenerateFailedEvent(
              error: 'aborted',
              errorCategory: 'aborted',
              mode: reservation.mode,
              operationId: operationId,
              durationMs: elapsed.elapsedMilliseconds,
              chargeTransactionId: reservation.transactionId,
              refundResult: CoinsService.aiRefundOutcome(rollback, charged: reservation.coinsSpent > 0),
              style: reportedStyle,
              quality: qualityTier.apiValue,
              isDuo: isDuo,
              isVariation: variation,
              isRemix: isRemix,
              stage: 'pre_generate',
            ),
          );
        }
        return true;
      }

      if (queued != null && pendingJobSaved) await _removeQueued(queued);
      _generationsStarted++;
      analytics.track(
        AiGenerateStartedEvent(
          style: reportedStyle,
          quality: qualityTier.apiValue,
          mode: reservation.mode,
          operationId: operationId,
          chargeTransactionId: reservation.transactionId,
          isDuo: isDuo,
          isVariation: variation,
          isRemix: isRemix,
          promptLength: prompt.length,
          hasChallenge: challengeLink != null,
        ),
      );
      AiGenerationRecord generated;
      try {
        generated = await request(reservation.mode, reservation.coinsSpent, reservation.transactionId, remixOf);
        if (pendingJob != null) {
          pendingJobCleared = _safeClearPendingJob(ownerId, pendingJob.chargeTxId);
        }
      } catch (error) {
        if (pendingJob == null || !_isRecoverableChargeError(error)) {
          rethrow;
        }
        final AiChargeRecoveryResult? recovery = await _safeRecoverPendingJob(
          pendingJob,
          shouldContinue: () => mounted && ownsSession(),
        );
        if (recovery == null) {
          rethrow;
        }
        switch (recovery) {
          case AiChargeRecovered(:final AiGenerationRecord record):
            generated = record;
          case AiChargeTerminalFailure():
          case AiChargeNotStarted():
            await _safeClearPendingJob(ownerId, pendingJob.chargeTxId);
            rethrow;
          case AiChargeStillRunning():
          case AiChargeTransientError():
          case AiChargeLegacyUnsupported():
            // Keep PendingAiJob persisted and do NOT prematurely refund while the server may still finish.
            if (!ownsSession()) return true;
            analytics.track(
              AiGenerateFailedEvent(
                error: 'network',
                errorCategory: 'network',
                mode: reservation.mode,
                operationId: operationId,
                durationMs: elapsed.elapsedMilliseconds,
                chargeTransactionId: reservation.transactionId,
                refundResult: 'pending',
                style: reportedStyle,
                quality: qualityTier.apiValue,
                isDuo: isDuo,
                isVariation: variation,
                isRemix: isRemix,
                stage: 'generate',
              ),
            );
            if (mounted) {
              toasts.info(context.l10n.economyAiStillWorking);
            }
            return true;
        }
      }
      if (challengeLink != null) {
        generated = generated.copyWith(challengeId: challengeLink.id, challengeTheme: challengeLink.theme);
        try {
          await _repository.saveHistoryRecord(generated);
        } catch (error, stackTrace) {
          logger.w('Challenge generation context is pending history sync', error: error, stackTrace: stackTrace);
        }
      }
      generationSucceeded = true;

      // The repository handles persistence of the completed remote result for its original owner. Do not publish
      // it, report a commit against a replacement balance, or refund it in another sign-in session.
      if (!ownsSession()) {
        unawaited(analytics.track(const AiStudioActionEvent(action: 'session_changed', detail: 'post_generate')));
        return true;
      }
      _retainGeneratedHero(generated);
      unawaited(liveActivity?.finish(generated.thumbnailDisplayUrl(isPremium: app_state.prismUser.premium)));

      CoinsService.instance.commitAiGenerationReservation(
        mode: reservation.mode,
        coinsSpent: reservation.coinsSpent,
        operationId: operationId,
        chargeTransactionId: reservation.transactionId,
        sourceTag: 'coins.commit.ai_screen',
      );

      if (mounted) {
        setState(() {
          // Any history snapshot started before this completion may omit the now-synced generation.
          ++_historyLoadGeneration;
          _loadingHistory = false;
          _historyFailed = false;
          _hero = generated;
          _heroFrom = AiApplyFromValue.hero;
          _session = <AiGenerationRecord>[..._session.where((item) => item.id != generated.id), generated];
          _history = <AiGenerationRecord>[generated, ..._history.where((item) => item.id != generated.id)];
        });
        _promptFocus.unfocus();
      }

      if (mounted && !context.reduceMotion) {
        PrismHaptics.success();
      }

      final bool aspectMismatch =
          targetSize != null && isAiAspectRatioMismatch(generated: generated, targetSize: targetSize);
      final AnalyticsEvent event = successEvent(generated, reservation.mode, reservation.coinsSpent);
      analytics.track(
        event is AiVariationUsedEvent
            ? AiVariationUsedEvent(
                provider: generated.provider,
                mode: reservation.mode,
                coinsSpent: reservation.coinsSpent,
                operationId: operationId,
                durationMs: elapsed.elapsedMilliseconds,
                chargeTransactionId: reservation.transactionId,
                generationId: generated.id,
                style: generated.stylePreset.apiValue,
                quality: generated.qualityTier.apiValue,
                model: generated.model,
                isDuo: generated.isDuoReveal,
                isRemix: generated.remixOf != null,
              )
            : AiGenerateSuccessEvent(
                provider: generated.provider,
                mode: reservation.mode,
                coinsSpent: reservation.coinsSpent,
                operationId: operationId,
                durationMs: elapsed.elapsedMilliseconds,
                chargeTransactionId: reservation.transactionId,
                generationId: generated.id,
                style: generated.stylePreset.apiValue,
                quality: generated.qualityTier.apiValue,
                model: generated.model,
                isDuo: generated.isDuoReveal,
                isRemix: generated.remixOf != null,
                aspectMismatch: aspectMismatch,
              ),
      );
      if (remixLink != null && generated.remixOf != null) {
        analytics.track(
          RemixGeneratedEvent(
            sourceWallType: remixLink.sourceType,
            quality: generated.qualityTier.apiValue,
            originalWallId: generated.remixOf,
          ),
        );
      }
      if (mounted) {
        onSuccess(generated);
        showGlintToast(context);
        if (generated.isDuoReveal) {
          analytics.track(DuoAiGeneratedEvent(generationId: generated.id, qualityTier: generated.qualityTier.apiValue));
          unawaited(_openDuo(generated));
        }
      }
    } catch (error, stackTrace) {
      if (generationSucceeded) {
        logger.w(
          'AI generation succeeded but follow-up work failed',
          tag: 'ai_wallpaper',
          error: error,
          stackTrace: stackTrace,
        );
        return true;
      }
      if (!ownsSession()) return true;
      generationFailed = true;
      if (pendingJob != null) {
        pendingJobCleared = _safeClearPendingJob(ownerId, pendingJob.chargeTxId);
      }
      logger.w('AI generation failed', tag: 'ai_wallpaper', error: error, stackTrace: stackTrace);
      final CoinMutationResult refund = await CoinsService.instance.rollbackAiGenerationReservation(
        reservation.mode,
        sourceTag: 'coins.rollback.ai_screen',
        reservationTransactionId: reservation.transactionId,
        operationId: operationId,
      );
      final String category = isAiOfflineOrNetworkError(error) ? 'network' : 'generation_failed';
      final String refundOutcome = CoinsService.aiRefundOutcome(refund, charged: reservation.coinsSpent > 0);
      analytics.track(
        AiGenerateFailedEvent(
          error: category,
          errorCategory: category,
          mode: reservation.mode,
          operationId: operationId,
          durationMs: elapsed.elapsedMilliseconds,
          chargeTransactionId: reservation.transactionId,
          refundResult: refundOutcome,
          style: reportedStyle,
          quality: qualityTier.apiValue,
          isDuo: isDuo,
          isVariation: variation,
          isRemix: isRemix,
          stage: 'generate',
        ),
      );
      final bool refunded = refundOutcome == 'refunded' || refundOutcome == 'already_refunded';
      final bool chargeRefused = error is AiGenerationApiException && error.code == 'charge_invalid';
      // The server takes a charge for 15 minutes only, so a repeat of an older one fails without a try. Its coins are
      // back, and the request gets one more try on a new charge. When it cannot be stored, the failure shows. Any other
      // failure was a real try, and a new charge would go into the same failure.
      if (queued != null &&
          queued.chargeStarted &&
          chargeRefused &&
          refunded &&
          ownsSession() &&
          await _requeueWithNewCharge(queued)) {
        generationFailed = false;
        return true;
      }
      if (mounted) {
        final String message = aiGenerateFailureMessage(context.l10n, error);
        final String localizedRefundState = switch (refundOutcome) {
          'refunded' || 'already_refunded' => 'refunded',
          'pending' => 'pending',
          _ => 'failed',
        };
        final String fullMessage = reservation.coinsSpent <= 0 || aiGenerationErrorMentionsRefund(error)
            ? message
            : context.l10n.economyAiFailureWithRefund(message, localizedRefundState);
        toasts.error(fullMessage);
        unawaited(liveActivity?.fail(fullMessage));
      }
    } finally {
      unawaited(liveActivity?.cancel());
      final String? settledChargeId = pendingJob?.chargeTxId;
      if (settledChargeId != null) {
        // Until the saved job is gone, recovery would find it and handle the finished charge again.
        final Future<void> cleared = pendingJobCleared ?? Future<void>.value();
        unawaited(cleared.whenComplete(() => _activeChargeIds.remove(settledChargeId)));
      }
      // A request that could not become a pending job is still queued. It leaves the queue once its answer is known.
      final bool settled = generationSucceeded || pendingJobCleared != null;
      if (queued != null && settled && _queuedGenerations.any((item) => item.id == queued.id))
        await _removeQueued(queued);
      if (mounted) {
        setState(() => _loadingGeneration = false);
        if (queued == null && !generationFailed && _queuedGenerations.isNotEmpty) unawaited(_reconcileOfflineWork());
      }
    }
    return !generationFailed;
  }

  Future<void> _openDuo(AiGenerationRecord record) async {
    if (_applying || !mounted || !_isLoggedIn || record.userId != app_state.prismUser.id) return;
    final int ownerSession = CoinsService.instance.economySession;
    bool ownsSession() =>
        mounted &&
        _isLoggedIn &&
        record.userId == app_state.prismUser.id &&
        ownerSession == CoinsService.instance.economySession;
    setState(() => _applying = true);
    try {
      final String displayUrl = record.displayUrl(isPremium: app_state.prismUser.premium);
      final String link = hideSetWallpaperUi ? displayUrl : (await aiDownloadToTempFile(displayUrl)).path;
      if (!mounted || !ownsSession()) return;
      setState(() => _applying = false);
      await showDuoPreview(
        context,
        link: link,
        file: !hideSetWallpaperUi,
        wallpaperId: record.id,
        wallpaperSource: WallpaperSource.downloaded,
        paywallSource: 'first_ai_set',
        saveAction: (label, fixes, composed) => Builder(
          builder: (BuildContext button) => PrismButton(
            label: label,
            onPressed: () async {
              final BuildContext? preview = ModalRoute.of(button)?.subtreeContext;
              final WallpaperPlacement? composition = await composed?.confirm();
              if (composed != null && composition == null) return;
              await _save(
                record,
                fixes: fixes,
                // A Reset just before the tap leaves nothing to compose.
                composition: composition == const WallpaperPlacement() ? null : composition,
                preview: preview,
              );
            },
          ),
        ),
      );
    } catch (error) {
      if (mounted && ownsSession()) toasts.error(aiDownloadFailureMessage(context.l10n, error));
    } finally {
      if (mounted) setState(() => _applying = false);
    }
  }

  /// Android opens the Set screen with this wall and no crop step. iOS saves it to Photos and shows the set guide.
  Future<void> _apply(AiGenerationRecord record) async {
    if (_applying || !_isLoggedIn || record.userId != app_state.prismUser.id) return;
    final int ownerSession = CoinsService.instance.economySession;
    bool ownsSession() =>
        mounted &&
        _isLoggedIn &&
        record.userId == app_state.prismUser.id &&
        ownerSession == CoinsService.instance.economySession;
    _generationsApplied++;
    analytics.track(
      AiResultAppliedEvent(
        platform: hideSetWallpaperUi ? 'ios' : 'android',
        from: _heroFrom,
        generationId: record.id,
        style: record.stylePreset.apiValue,
        quality: record.qualityTier.apiValue,
        isDuo: record.isDuoReveal,
      ),
    );
    if (record.isDuoReveal) return _openDuo(record);
    setState(() => _applying = true);
    try {
      if (hideSetWallpaperUi) {
        await _save(record);
        return;
      }
      final AppLocalizations l10n = context.l10n;
      final File file;
      try {
        file = await aiDownloadToTempFile(record.displayUrl(isPremium: app_state.prismUser.premium));
      } catch (error, stackTrace) {
        logger.w('AI apply prep failed', tag: 'ai_wallpaper', error: error, stackTrace: stackTrace);
        unawaited(analytics.track(AiStudioActionEvent(action: 'apply_failed', reason: analyticsErrorCode(error))));
        if (ownsSession()) toasts.error(aiDownloadFailureMessage(l10n, error));
        return;
      }
      if (!mounted || !ownsSession()) return;
      await SetWallpaperFlow.run(
        context,
        url: file.path,
        wallpaperSource: WallpaperSource.downloaded,
        forceScreen: true,
        entryPoint: 'ai_wallpaper',
        paywallSource: 'first_ai_set',
      );
    } finally {
      if (mounted) setState(() => _applying = false);
    }
  }

  bool _isVisibleRoute(BuildContext page) =>
      ModalRoute.of(page)?.isCurrent != false && TickerMode.getValuesNotifier(page).value.enabled;

  /// One question at most after a save. The paywall can load for some seconds, so the save does not wait for it.
  ///
  /// [page] is the Duo preview while it covers this page, else this page when it is visible on top.
  Future<void> _askAfterSave(bool Function() ownsSession, {required bool guided, BuildContext? page}) async {
    final bool offered =
        page != null &&
        page.mounted &&
        await FirstWallpaperPaywall.maybeShow(page, source: 'first_ai_save', canPresent: ownsSession);
    if (!ownsSession()) return;
    final bool canAsk = !guided && !offered && page != null && page.mounted && _isVisibleRoute(page);
    await RatePromptService.instance.maybePrompt(RatePromptTrigger.aiWallpaperSaved, ask: canAsk);
  }

  Future<void> _save(
    AiGenerationRecord record, {
    List<ReadabilityFix> fixes = const <ReadabilityFix>[],
    WallpaperPlacement? composition,
    BuildContext? preview,
  }) async {
    if (!mounted || _saving || !_isLoggedIn || record.userId != app_state.prismUser.id) return;
    final int ownerSession = CoinsService.instance.economySession;
    bool ownsSession() =>
        _isLoggedIn && record.userId == app_state.prismUser.id && ownerSession == CoinsService.instance.economySession;
    final AppLocalizations l10n = context.l10n;
    _saving = true;
    final link = record.displayUrl(isPremium: app_state.prismUser.premium);
    final Size screenPixels = SetWallpaperFlow.screenPixels(context);
    PlacedWallpaper? fixed;
    PlacedWallpaper? composed;
    try {
      final File localFile = await aiResolveAsset(link);
      if (!ownsSession()) return;
      // A readability fix saves a new copy at screen size. The AI original stays as it is.
      if (fixes.isNotEmpty) {
        fixed = await PlacedWallpaper.render(
          localFile.path,
          WallpaperPlacement(fixes: fixes),
          screenPixels,
          lossless: true,
        );
        if (!ownsSession()) return;
      }
      if (composition != null) {
        composed = await PlacedWallpaper.render(
          fixed?.path ?? localFile.path,
          composition,
          screenPixels,
          lossless: true,
        );
        if (!ownsSession()) return;
      }
      final request = DownloadRequest(
        link: composed?.path ?? fixed?.path ?? localFile.path,
        filenameWithoutExtension: downloadBaseName(link),
        isLocalFile: true,
      );
      final result = await PrismMediaHostApi().enqueueDownload(request);
      if (!ownsSession()) return;
      if (result.success) {
        unawaited(analytics.track(const AiStudioActionEvent(action: 'save_result', detail: 'success')));
        unawaited(aiRetainAssetBestEffort(link, file: localFile));
        toasts.success(wallpaperSavedMessage(l10n));
        BuildContext? activePage() {
          if (preview != null && preview.mounted) return _isVisibleRoute(preview) ? preview : null;
          if (mounted && _isVisibleRoute(context)) return context;
          return null;
        }

        final BuildContext? guidePage = activePage();
        final bool guided =
            guidePage != null &&
            guidePage.mounted &&
            await showIosSetWallpaperGuide(guidePage, duoReveal: record.isDuoReveal);
        if (ownsSession()) unawaited(_askAfterSave(ownsSession, guided: guided, page: activePage()));
      } else if (isPhotosPermissionDenied(result.errorCode)) {
        unawaited(analytics.track(const AiStudioActionEvent(action: 'save_result', detail: 'permission_denied')));
        if (mounted) showPhotosPermissionDenied(context);
      } else {
        unawaited(analytics.track(const AiStudioActionEvent(action: 'save_result', detail: 'failed')));
        toasts.error(l10n.economyAiDownloadFailed);
      }
    } catch (error, stackTrace) {
      logger.w('AI gallery save failed', tag: 'ai_wallpaper', error: error, stackTrace: stackTrace);
      unawaited(
        analytics.track(
          AiStudioActionEvent(action: 'save_result', detail: 'failed', reason: analyticsErrorCode(error)),
        ),
      );
      if (ownsSession()) toasts.error(aiDownloadFailureMessage(l10n, error));
    } finally {
      unawaited(fixed?.discard());
      unawaited(composed?.discard());
      _saving = false;
    }
  }

  Future<void> _share(AiGenerationRecord record) async {
    if (_sharing) return;
    setState(() => _sharing = true);
    _trackShareEvent(const InviteShareTappedEvent(sourceContext: 'ai_wallpaper'));
    try {
      final AppLocalizations l10n = context.l10n;
      final ShareCardContent content = ShareCardContent(
        imageUrl: record.displayUrl(isPremium: app_state.prismUser.premium),
        link: 'https://prismwalls.com',
        brandName: l10n.appTitle,
        contextLine: l10n.economyAiMadeWithPrism,
        duoReveal: record.isDuoReveal,
        contentId: record.id,
        foldedLabel: l10n.duoFolded,
        unfoldedLabel: l10n.duoUnfolded,
        cta: l10n.duoGetOnPrism,
      );
      if (widget.shareSheet case final ShareSheetOpen custom) {
        await custom(context, content, 'ai_wallpaper');
      } else {
        await showShareSheet(
          context,
          content,
          'ai_wallpaper',
          ownerUserId: app_state.prismUser.id,
          ownerChanges: getIt.isRegistered<SessionRepository>()
              ? getIt<SessionRepository>().watchCurrentUser().map((user) => user.loggedIn ? user.id : '')
              : null,
        );
      }
    } catch (error, stackTrace) {
      logger.w('AI share failed', tag: 'ai_wallpaper', error: error, stackTrace: stackTrace);
      _trackShareEvent(
        const InviteShareResultEvent(
          channel: ShareChannelValue.shareSheet,
          result: EventResultValue.failure,
          reason: AnalyticsReasonValue.error,
          sourceContext: 'ai_wallpaper',
        ),
      );
      if (mounted) toasts.error(context.l10n.economyAiShareFailed, haptic: false);
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  void _trackShareEvent(AnalyticsEvent event) {
    try {
      unawaited(
        analytics.track(event).catchError((Object error, StackTrace stackTrace) {
          logger.w('AI share analytics failed', tag: 'ai_wallpaper', error: error, stackTrace: stackTrace);
        }),
      );
    } catch (error, stackTrace) {
      logger.w('AI share analytics failed', tag: 'ai_wallpaper', error: error, stackTrace: stackTrace);
    }
  }

  Future<void> _submitToCommunity(AiGenerationRecord record) async {
    if (!canSubmitAiGeneration(record, currentUserId: app_state.prismUser.id) ||
        _confirmedSubmissionRecords.containsKey(record.id)) {
      return;
    }
    if (!_isLoggedIn) {
      _promptSignIn();
      return;
    }
    if (!app_state.aiSubmitEnabled) {
      toasts.error(context.l10n.economyAiSubmitDisabled);
      return;
    }
    if (_unconfirmedSubmissionIds.contains(record.id)) {
      toasts.error(context.l10n.economyAiSubmitStatusUnconfirmed);
      return;
    }
    if (_submitting) return;
    setState(() => _submitting = true);

    bool submissionStarted = false;
    bool submissionConfirmed = false;
    void trackSubmitFailed(String reason) {
      unawaited(
        analytics.track(
          AiSubmitFailedEvent(
            generationId: record.id,
            reason: reason,
            style: record.stylePreset.apiValue,
            quality: record.qualityTier.apiValue,
            isDuo: record.isDuoReveal,
            isRemix: record.remixOf != null,
          ),
        ),
      );
    }

    try {
      analytics.track(
        AiSubmitStartedEvent(
          generationId: record.id,
          style: record.stylePreset.apiValue,
          quality: record.qualityTier.apiValue,
          isDuo: record.isDuoReveal,
          isRemix: record.remixOf != null,
          hasChallenge: record.challengeId != null,
        ),
      );
      final AiSubmissionMetadata metadata = await _repository.prefillSubmissionMetadata(
        generationId: record.id,
        defaultTags: <String>[
          record.stylePreset.apiValue,
          if (record.isDuoReveal) ...<String>['duo', 'duo-reveal'],
        ],
      );
      if (!mounted || app_state.prismUser.id != record.userId) {
        trackSubmitFailed('account_changed');
        return;
      }
      final AiSubmissionMetadata? edited = await showAiSubmitSheet(
        context,
        record: record,
        isPremium: app_state.prismUser.premium,
        metadata: metadata,
        prompt: record.prompt,
        style: record.stylePreset,
      );
      if (!mounted || app_state.prismUser.id != record.userId) {
        trackSubmitFailed('account_changed');
        return;
      }
      if (edited == null) {
        trackSubmitFailed('cancelled');
        return;
      }

      final String communityId = aiCommunityId(record.id);
      final String wallpaperUrl = record.displayUrl(isPremium: app_state.prismUser.premium);
      submissionStarted = true;
      final WallSubmissionResult submissionResult =
          await (widget.submitForTesting?.call() ??
              wallstore.createRecord(
                communityId,
                'Prism',
                record.watermarkedImageUrl,
                wallpaperUrl,
                '${record.width}x${record.height}',
                'AI',
                edited.title,
                edited.category,
                edited.description,
                false,
                wallpaperTags: <String>{
                  ...edited.tags,
                  if (record.isDuoReveal) ...<String>['duo', 'duo-reveal'],
                }.toList(),
                isAiGenerated: true,
                aiGenerationId: record.id,
                aiProvider: record.provider,
                aiModel: record.model,
                aiPrompt: record.prompt,
                aiStylePreset: record.stylePreset.apiValue,
                remixOf: record.remixOf,
                onUploadAward: (result) {
                  if (mounted && app_state.prismUser.id == record.userId) {
                    setState(() => _uploadAwards[record.id] = result.delta);
                  }
                },
                challengeId: record.challengeId ?? '',
                docId: record.challengeId == null ? null : 'wall_$communityId',
              ));
      if (submissionResult == WallSubmissionResult.quotaExceeded) {
        trackSubmitFailed('quota_exceeded');
        return;
      }
      submissionConfirmed = true;
      if (record.challengeId case final challengeId?) {
        try {
          await getIt<ChallengeAdmissionTracker>().submitted(
            uid: record.userId,
            challengeId: challengeId,
            wallId: 'wall_$communityId',
            source: ChallengeEntrySource.ai,
          );
          unawaited(
            getIt<ConfirmChallengeSubmission>()(
              uid: record.userId,
              challengeId: challengeId,
              wallId: 'wall_$communityId',
            ),
          );
        } catch (error, stackTrace) {
          logger.w('Could not persist challenge admission analytics', error: error, stackTrace: stackTrace);
        }
      }
      if (app_state.prismUser.id != record.userId) return;
      final updated = record.copyWith(
        submittedWallId: communityId,
        submittedAt: DateTime.now().toUtc(),
        status: 'submitted',
      );
      _confirmedSubmissionRecords[updated.id] = updated;
      if (mounted) {
        setState(() {
          _history = _history.map((item) => item.id == updated.id ? updated : item).toList();
          _session = _session.map((item) => item.id == updated.id ? updated : item).toList();
          if (_hero?.id == updated.id) {
            _hero = updated;
          }
        });
      }
      try {
        await _repository.saveHistoryRecord(updated);
      } catch (error, stackTrace) {
        logger.w(
          'AI wallpaper submitted but local history could not be saved',
          tag: 'ai_wallpaper',
          error: error,
          stackTrace: stackTrace,
        );
      }
      if (mounted && app_state.prismUser.id == record.userId) {
        showGlintToast(context);
        toasts.success(context.l10n.economyAiSubmittedForReview);
      }
    } catch (error, stackTrace) {
      if (submissionConfirmed) {
        logger.w(
          'AI wallpaper submission succeeded but follow-up work failed',
          tag: 'ai_wallpaper',
          error: error,
          stackTrace: stackTrace,
        );
      } else if (submissionStarted) {
        trackSubmitFailed('unconfirmed');
        if (mounted && app_state.prismUser.id == record.userId) {
          setState(() => _unconfirmedSubmissionIds.add(record.id));
        }
        logger.w(
          'AI wallpaper submission status is unconfirmed',
          tag: 'ai_wallpaper',
          error: error,
          stackTrace: stackTrace,
        );
        if (mounted && app_state.prismUser.id == record.userId) {
          toasts.error(context.l10n.economyAiCouldNotConfirmSubmission);
        }
      } else {
        trackSubmitFailed(isAiOfflineOrNetworkError(error) ? 'network' : 'failed');
        logger.w('AI community submit failed before saving', tag: 'ai_wallpaper', error: error, stackTrace: stackTrace);
        if (mounted && app_state.prismUser.id == record.userId) {
          toasts.error(
            isAiOfflineOrNetworkError(error)
                ? context.l10n.economyAiNoConnectionRetry
                : context.l10n.economyAiSubmitFailed,
          );
        }
      }
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
      if (submissionConfirmed) {
        try {
          await analytics.track(
            AiSubmitSuccessEvent(
              generationId: record.id,
              style: record.stylePreset.apiValue,
              quality: record.qualityTier.apiValue,
              isDuo: record.isDuoReveal,
              isRemix: record.remixOf != null,
              hasChallenge: record.challengeId != null,
            ),
          );
          if (record.remixOf != null) {
            await analytics.track(RemixSubmittedEvent(generationId: record.id, originalWallId: record.remixOf));
          }
        } catch (error, stackTrace) {
          logger.w(
            'AI wallpaper submission succeeded but follow-up work failed',
            tag: 'ai_wallpaper',
            error: error,
            stackTrace: stackTrace,
          );
        }
      }
    }
  }

  void _openRefineSheet() {
    unawaited(analytics.track(const AiStudioActionEvent(action: 'refine_opened')));
    showAiRefineSheet(
      context,
      controller: _variationController,
      maxChars: _maxVariationChars,
      cost: (_hero?.qualityTier ?? _selectedQualityTier).costFor(isPro: app_state.prismUser.premium),
      enabled: app_state.aiVariationsEnabled && _hero != null && !_loadingGeneration,
      onSubmit: () => _generateVariation(prompt: _variationController.text.trim(), fromSheet: true),
    );
  }

  Widget _blockedState() {
    final AppLocalizations l10n = AppLocalizations.of(context);
    if (!app_state.aiEnabled) {
      return GlintState(
        kind: GlintStateKind.empty,
        title: l10n.economyAiUnavailableTitle,
        body: l10n.economyAiUnavailableBody,
      );
    }
    if (!_isRolloutEligible) {
      return GlintState(
        kind: GlintStateKind.empty,
        title: l10n.economyAiRolloutTitle,
        body: l10n.economyAiRolloutBody(app_state.aiRolloutPercent),
      );
    }
    return SignInPrompt(feature: context.l10n.economyAiWallpaper);
  }

  Widget _composeBody() {
    final bool busy = _loadingGeneration;
    const EdgeInsets page = PrismSpace.pageInsets;
    return PrismRefresh(
      onRefresh: () {
        return _loadHistory(userInitiated: true);
      },
      child: SingleChildScrollView(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: page.copyWith(top: PrismSpace.xs),
              child: AiPreviewStage(generating: busy),
            ),
            Padding(
              padding: page.copyWith(top: busy ? PrismSpace.xl : PrismSpace.xs),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (_challengeLink case final seed?)
                    ChallengeContextChip(
                      seed: seed,
                      onRemove: busy ? null : () => setState(() => _challengeLink = null),
                    ),
                  if (_remixLink != null) ...<Widget>[
                    AiRemixChip(seed: _remixLink!, onDrop: busy ? null : _dropRemixLink),
                    const SizedBox(height: PrismSpace.sm),
                  ],
                  if (_duoReveal)
                    AiDuoFields(folded: _foldedController, revealed: _revealedController, enabled: !busy)
                  else
                    AiPromptField(
                      controller: _promptController,
                      focusNode: _promptFocus,
                      maxChars: _maxPromptChars,
                      enabled: !busy,
                      onShuffle: _shufflePrompt,
                      onSceneIdea: _useSceneIdea,
                    ),
                  PrismSwitchRow(
                    padding: const EdgeInsets.only(top: PrismSpace.xs),
                    title: context.l10n.duoAiFormatLabel,
                    value: _duoReveal,
                    onChanged: busy
                        ? null
                        : (value) {
                            unawaited(
                              analytics.track(AiStudioActionEvent(action: 'duo_toggled', detail: value ? 'on' : 'off')),
                            );
                            setState(() => _duoReveal = value);
                            _onComposeDraftChanged(_DraftField.duo);
                          },
                  ),
                  if (_queuedGenerations.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: PrismSpace.sm),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          for (final QueuedAiGeneration queued in _queuedGenerations)
                            Padding(
                              padding: const EdgeInsets.only(bottom: PrismSpace.xs),
                              child: PrismCard(
                                padding: const EdgeInsets.fromLTRB(
                                  PrismSpace.md,
                                  PrismSpace.xs,
                                  PrismSpace.xs,
                                  PrismSpace.xs,
                                ),
                                child: Row(
                                  children: <Widget>[
                                    const Icon(PrismIcons.schedule, size: 20, color: PrismColors.warning),
                                    const SizedBox(width: PrismSpace.sm),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: <Widget>[
                                          Text(
                                            context.l10n.accountWaitingToSync,
                                            style: PrismTextStyles.caption(context),
                                          ),
                                          Text(
                                            queued.prompt,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: PrismTextStyles.body(context),
                                          ),
                                        ],
                                      ),
                                    ),
                                    PrismButton(
                                      label: context.l10n.economyCancel,
                                      variant: PrismButtonVariant.ghost,
                                      size: PrismButtonSize.compact,
                                      onPressed: queued.id == _submittingQueuedId
                                          ? null
                                          : () => unawaited(_cancelQueuedGeneration(queued)),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: page.copyWith(top: PrismSpace.md),
              child: FeatureHint(
                id: HintId.photoFit,
                enabled: !busy,
                child: AiFromPhotoCard(
                  enabled: !busy,
                  onTap: () {
                    unawaited(analytics.track(const AiStudioActionEvent(action: 'from_photo_tapped')));
                    openPhotoWallpaperPage(context);
                  },
                ),
              ),
            ),
            PrismSectionHeader(
              title: AppLocalizations.of(context).economyAiStyle,
              actionLabel: AppLocalizations.of(context).economySeeAll,
              onAction: _openStyleSheet,
              small: true,
              padding: const EdgeInsets.fromLTRB(PrismSpace.page, PrismSpace.xl, PrismSpace.page, PrismSpace.sm),
            ),
            AiStylePicker(
              selected: _selectedStyle,
              enabled: !busy,
              onSelected: (AiStylePreset style) => _selectStyle(style, AiStylePickSource.row),
            ),
            PrismSectionHeader(
              title: AppLocalizations.of(context).economyAiQuality,
              small: true,
              padding: EdgeInsets.fromLTRB(PrismSpace.page, PrismSpace.xl, PrismSpace.page, PrismSpace.sm),
            ),
            Padding(
              padding: page,
              child: AiQualityPicker(
                selected: _selectedQualityTier,
                enabled: !busy,
                onSelected: (AiQualityTier tier) {
                  unawaited(analytics.track(AiStudioActionEvent(action: 'quality_changed', detail: tier.apiValue)));
                  setState(() => _selectedQualityTier = tier);
                  _onComposeDraftChanged(_DraftField.quality);
                },
              ),
            ),
            if (!app_state.prismUser.premium)
              Padding(
                padding: page.copyWith(top: PrismSpace.sm),
                child: Text(
                  AppLocalizations.of(context).economyAiWatermarkNote,
                  style: PrismTextStyles.caption(context),
                ),
              ),
            AiHistoryStrip(
              loading: _loadingHistory,
              failed: _historyFailed,
              history: _history,
              selectedId: null,
              isPremium: app_state.prismUser.premium,
              onSelect: _selectFromHistory,
              onRetry: () => _loadHistory(userInitiated: true),
            ),
            const SizedBox(height: PrismSpace.xxl),
          ],
        ),
      ),
    );
  }

  Widget _resultView(AiGenerationRecord hero) {
    final bool canSubmit =
        canSubmitAiGeneration(hero, currentUserId: app_state.prismUser.id) &&
        !_confirmedSubmissionRecords.containsKey(hero.id) &&
        app_state.aiSubmitEnabled &&
        !_submitting &&
        !_unconfirmedSubmissionIds.contains(hero.id);
    final bool hasUploadAward = DailyMomentConfig.enabled && (_uploadAwards[hero.id] ?? 0) > 0;
    final bool hasUnconfirmedSubmission = _unconfirmedSubmissionIds.contains(hero.id);
    return AiResultView(
      key: const ValueKey<String>('result'),
      record: hero,
      isPremium: app_state.prismUser.premium,
      session: _session,
      generating: _loadingGeneration,
      showFollowUps: app_state.aiVariationsEnabled,
      followUpCost: hero.qualityTier.costFor(isPro: app_state.prismUser.premium),
      onEditPrompt: _closeResult,
      onSelectTake: _selectTake,
      onFollowUp: _runFollowUp,
      trailing: const CoinBalanceChip(sourceTag: 'ai_gen_page', showStreak: false),
      notice: hasUploadAward || hasUnconfirmedSubmission
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (hasUploadAward)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      context.l10n.economyCoinsEarned(_uploadAwards[hero.id]!),
                      style: PrismTextStyles.body(context).copyWith(color: Theme.of(context).colorScheme.primary),
                    ),
                  ),
                if (hasUnconfirmedSubmission) AiUnconfirmedNotice(onCheck: () => context.router.push(ReviewRoute())),
              ],
            )
          : null,
      actions: AiResultActions(
        showSave: !hideSetWallpaperUi,
        showRefine: app_state.aiVariationsEnabled,
        canSubmit: canSubmit,
        sharing: _sharing,
        applying: _applying,
        onApply: () => _apply(hero),
        onSave: () => _save(hero),
        onShare: () => _share(hero),
        onRefine: _openRefineSheet,
        onSubmit: () => _submitToCommunity(hero),
        onReport: () => _reportGeneration(hero),
      ),
    );
  }

  void _reportGeneration(AiGenerationRecord record) {
    if (!_isLoggedIn || record.userId != app_state.prismUser.id) return;
    // A result whose history save failed has no doc yet. The server answers not found, and the sheet shows its error.
    showContentReportSheet(
      context,
      contentType: 'aiGeneration',
      targetFirestoreDocId: record.reportTargetFirestoreDocId,
    );
  }

  Widget _generateBar() {
    return ValueListenableBuilder<int>(
      valueListenable: CoinsService.instance.balanceNotifier,
      builder: (BuildContext context, int coinBalance, _) {
        final int cost = _selectedQualityTier.costFor(isPro: app_state.prismUser.premium);
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListenableBuilder(
              listenable: Listenable.merge(<Listenable>[_promptController, _foldedController, _revealedController]),
              builder: (BuildContext context, _) => AiGenerateBar(
                cost: cost,
                balance: coinBalance,
                hasPrompt: _duoReveal
                    ? AiDuoComposition.isValidPrompt(_foldedController.text) &&
                          AiDuoComposition.isValidPrompt(_revealedController.text)
                    : _promptController.text.trim().isNotEmpty,
                loading: _loadingGeneration,
                onGenerate: _generate,
                onGetCoins: () {
                  unawaited(analytics.track(const AiStudioActionEvent(action: 'get_coins')));
                  context.router.push(RewardsRoute(scrollToEarn: true));
                },
              ),
            ),
            if (coinBalance < cost && CoinPacksFlag.available)
              PrismButton(
                label: context.l10n.coinPacksBuyCoins,
                expand: true,
                variant: PrismButtonVariant.tonal,
                onPressed: _loadingGeneration
                    ? null
                    : () {
                        unawaited(analytics.track(const AiStudioActionEvent(action: 'buy_coins')));
                        showCoinPacksSheet(context, source: 'ai_wallpaper');
                      },
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_promptOwner != _localOwnerId) _scheduleOwnerSync();
    final bool available = _isRolloutEligible && _isLoggedIn;
    final AiGenerationRecord? hero = available && _hero?.userId == app_state.prismUser.id ? _hero : null;
    final Widget compose = PrismPage(
      title: AppLocalizations.of(context).economyAiWallpaper,
      showBack: Navigator.of(context).canPop(),
      actions: const <Widget>[CoinBalanceChip(sourceTag: 'ai_gen_page', showStreak: false)],
      bottomBar: available ? _generateBar() : null,
      body: available ? _composeBody() : _blockedState(),
    );
    return PopScope(
      canPop: hero == null,
      onPopInvokedWithResult: (bool didPop, _) {
        if (!didPop) _closeResult();
      },
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          TickerMode(
            enabled: hero == null,
            child: IgnorePointer(
              ignoring: hero != null,
              child: ExcludeSemantics(excluding: hero != null, child: compose),
            ),
          ),
          AnimatedSwitcher(
            duration: context.motion(PrismDurations.base),
            reverseDuration: context.motion(PrismDurations.fast),
            switchInCurve: PrismCurves.enter,
            switchOutCurve: PrismCurves.exitReverse,
            transitionBuilder: (Widget child, Animation<double> animation) => FadeTransition(
              opacity: animation,
              child: ScaleTransition(scale: Tween<double>(begin: 0.96, end: 1).animate(animation), child: child),
            ),
            child: hero == null ? const SizedBox.shrink(key: ValueKey<String>('compose')) : _resultView(hero),
          ),
        ],
      ),
    );
  }
}
