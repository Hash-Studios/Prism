import 'dart:async';
import 'dart:math';

import 'package:Prism/core/utils/status.dart';
import 'package:Prism/features/place/data/place_repository.dart';
import 'package:Prism/features/place/domain/place_canvas.dart';
import 'package:Prism/logger/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class PlaceState {
  const PlaceState({
    this.status = LoadStatus.initial,
    this.canvas,
    this.pixels,
    this.colour = 4,
    this.cursor,
    this.nextAt,
    this.cooldown = const Duration(minutes: 3),
    this.placing = false,
    this.refusal,
    this.refusalSeq = 0,
    this.mine,
    this.showMine = false,
  });

  final LoadStatus status;
  final PlaceCanvas? canvas;

  /// Palette index per pixel, y * 90 + x.
  final Uint8List? pixels;
  final int colour;
  final ({int x, int y})? cursor;
  final DateTime? nextAt;
  final Duration cooldown;
  final bool placing;

  /// The last refusal; [refusalSeq] changes with each one so a listener shows it once.
  final PlaceRefusal? refusal;
  final int refusalSeq;

  /// The caller's pixels in the final wall, once asked for.
  final List<int>? mine;
  final bool showMine;

  bool get frozen => canvas?.status == PlaceStatus.frozen;

  PlaceState copyWith({
    LoadStatus? status,
    PlaceCanvas? canvas,
    Uint8List? pixels,
    int? colour,
    ({int x, int y})? cursor,
    DateTime? nextAt,
    Duration? cooldown,
    bool? placing,
    PlaceRefusal? refusal,
    int? refusalSeq,
    List<int>? mine,
    bool? showMine,
  }) => PlaceState(
    status: status ?? this.status,
    canvas: canvas ?? this.canvas,
    pixels: pixels ?? this.pixels,
    colour: colour ?? this.colour,
    cursor: cursor ?? this.cursor,
    nextAt: nextAt ?? this.nextAt,
    cooldown: cooldown ?? this.cooldown,
    placing: placing ?? this.placing,
    refusal: refusal ?? this.refusal,
    refusalSeq: refusalSeq ?? this.refusalSeq,
    mine: mine ?? this.mine,
    showMine: showMine ?? this.showMine,
  );
}

/// One canvas screen: loads the newest canvas, listens to its chunks while it is open, and places pixels.
class PlaceCubit extends Cubit<PlaceState> {
  PlaceCubit(
    this._repo, {
    required this.uid,
    this.frozenOnly = false,
    DateTime Function()? clock,
    this.recheckInterval = const Duration(minutes: 5),
  }) : _now = clock ?? DateTime.now,
       super(const PlaceState());

  final PlaceRepository _repo;

  /// The signed-in user, or empty for a guest, who can only look.
  final String uid;
  final bool frozenOnly;

  /// How often the live page looks again while the newest canvas is frozen or missing, to find the next week.
  final Duration recheckInterval;
  static const int _maxRechecks = 12;
  final DateTime Function() _now;
  StreamSubscription<Map<int, Uint8List>>? _chunks;
  Timer? _weekEnd;
  int _loadRun = 0;
  int _rechecksLeft = _maxRechecks;

  /// Bumped when a placement answer sets the deadline, so a cooldown read that started earlier cannot undo it.
  int _cooldownGen = 0;
  bool _loadingMine = false;
  Uint8List? _serverPixels;
  final Map<int, int> _pending = <int, int>{};

  Future<void> _cancelChunks() async {
    final StreamSubscription<Map<int, Uint8List>>? old = _chunks;
    _chunks = null;
    await old?.cancel();
  }

  void _scheduleWeekEnd(PlaceCanvas canvas) {
    final Duration left = canvas.endsAt.difference(_now());
    _weekEnd = Timer(left > Duration.zero ? left + const Duration(seconds: 2) : const Duration(seconds: 30), load);
  }

  /// The live page looks again later when the newest canvas is frozen or missing. Bounded, so it stops by itself.
  void _scheduleRecheck() {
    if (frozenOnly || _rechecksLeft <= 0) return;
    _rechecksLeft--;
    _weekEnd = Timer(recheckInterval, () => load(quiet: true));
  }

  /// Reads the user's cooldown for [week] and applies it unless a placement answer set a newer one meanwhile.
  Future<void> _readCooldown(String week, int run) async {
    final int gen = _cooldownGen;
    DateTime? next;
    try {
      next = await _repo.nextAt(week, uid);
    } catch (error, stackTrace) {
      logger.e('[PlaceCubit] cooldown read failed', error: error, stackTrace: stackTrace);
    }
    if (isClosed || run != _loadRun || gen != _cooldownGen || next == null || state.canvas?.weekKey != week) return;
    emit(state.copyWith(nextAt: next));
  }

  Uint8List _composePixels() {
    final Uint8List pixels = Uint8List.fromList(_serverPixels ?? Uint8List(placePixelCount));
    _pending.forEach((int index, int colour) => pixels[index] = colour);
    return pixels;
  }

  /// Loads the newest canvas. Also runs when the open week ends, so the screen moves to the final wall or the next week.
  /// [known] is an answer that is already here, so it is not read again.
  Future<void> load({bool quiet = false, ({PlaceCanvas? canvas})? known}) async {
    final int run = ++_loadRun;
    _weekEnd?.cancel();
    _weekEnd = null;
    final bool keepLive =
        state.status == LoadStatus.success && state.canvas != null && !state.frozen && _chunks != null;
    // A timed re-check of a frozen or missing canvas must not flash the loading view.
    final bool quietRecheck =
        quiet && !keepLive && state.status == LoadStatus.success && (state.canvas == null || state.frozen);
    if (!keepLive && !quietRecheck) {
      await _cancelChunks();
      if (isClosed || run != _loadRun) return;
      emit(state.copyWith(status: LoadStatus.loading));
    }
    try {
      final PlaceCanvas? canvas = known != null
          ? known.canvas
          : frozenOnly
          ? await _repo.latestFrozen()
          : await _repo.latest();
      if (isClosed || run != _loadRun) return;
      if (canvas == null || canvas.status == PlaceStatus.removed) {
        await _cancelChunks();
        if (isClosed || run != _loadRun) return;
        _pending.clear();
        _serverPixels = null;
        if (!quietRecheck || state.canvas != null) {
          emit(PlaceState(status: LoadStatus.success, colour: state.colour, refusalSeq: state.refusalSeq));
        }
        _scheduleRecheck();
        return;
      }
      if (canvas.status == PlaceStatus.open) _rechecksLeft = _maxRechecks;
      if (quietRecheck &&
          state.frozen &&
          canvas.status == PlaceStatus.frozen &&
          state.canvas?.weekKey == canvas.weekKey) {
        _scheduleRecheck();
        return;
      }
      if (keepLive && state.canvas?.weekKey == canvas.weekKey && canvas.status == PlaceStatus.open) {
        emit(state.copyWith(canvas: canvas));
        _scheduleWeekEnd(canvas);
        return;
      }
      if (keepLive) {
        await _cancelChunks();
        if (isClosed || run != _loadRun) return;
      }
      if (state.canvas?.weekKey != canvas.weekKey) {
        _pending.clear();
        _serverPixels = null;
        emit(PlaceState(status: LoadStatus.loading, colour: state.colour, refusalSeq: state.refusalSeq));
      }
      if (canvas.status == PlaceStatus.frozen) {
        _pending.clear();
        _serverPixels = null;
        emit(
          PlaceState(
            status: LoadStatus.success,
            canvas: canvas,
            pixels: decodePlacePixels(canvas.finalPixels ?? ''),
            colour: state.colour,
            refusalSeq: state.refusalSeq,
          ),
        );
        _scheduleRecheck();
        return;
      }
      emit(state.copyWith(canvas: canvas, pixels: state.pixels ?? Uint8List(placePixelCount)));
      _chunks = _repo.watchChunks(canvas.weekKey).listen(_onChunks, onError: _onChunksError);
      _scheduleWeekEnd(canvas);
      if (known == null) unawaited(_checkStillOpen(canvas.weekKey, run));
      if (uid.isNotEmpty) await _readCooldown(canvas.weekKey, run);
    } catch (error, stackTrace) {
      logger.e('[PlaceCubit] load failed', error: error, stackTrace: stackTrace);
      if (!isClosed && run == _loadRun) {
        if (keepLive) {
          _scheduleWeekEnd(state.canvas!);
        } else if (quietRecheck) {
          _scheduleRecheck();
        } else {
          emit(state.copyWith(status: LoadStatus.failure));
        }
      }
    }
  }

  /// The open canvas on screen can be a saved copy, so a week that was taken down must leave the page.
  Future<void> _checkStillOpen(String week, int run) async {
    try {
      final PlaceCanvas? now = await _repo.latestFromServer();
      if (isClosed || run != _loadRun) return;
      if (now?.weekKey == week && now?.status == PlaceStatus.open) return;
      await load(known: (canvas: now));
    } catch (_) {
      // Offline: the saved canvas stays.
    }
  }

  void _onChunks(Map<int, Uint8List> chunks) {
    if (isClosed) return;
    final Uint8List server = Uint8List.fromList(_serverPixels ?? Uint8List(placePixelCount));
    chunks.forEach(
      (int index, Uint8List chunk) => server.setRange(index * placeChunkPixels, (index + 1) * placeChunkPixels, chunk),
    );
    _serverPixels = server;
    emit(state.copyWith(status: LoadStatus.success, pixels: _composePixels()));
  }

  void _onChunksError(Object error, StackTrace stackTrace) {
    logger.e('[PlaceCubit] chunk listener failed', error: error, stackTrace: stackTrace);
    // The failed listener is dead. Clear it so the next load attaches a new one.
    unawaited(_cancelChunks());
    if (!isClosed) emit(state.copyWith(status: LoadStatus.failure));
  }

  void select(int x, int y) {
    if (x < 0 || y < 0 || x >= placeWidth || y >= placeHeight) return;
    emit(state.copyWith(cursor: (x: x, y: y)));
  }

  void pickColour(int index) {
    if (index >= 0 && index < placePalette.length) emit(state.copyWith(colour: index));
  }

  bool canPlaceAt(DateTime now) {
    final PlaceCanvas? canvas = state.canvas;
    return uid.isNotEmpty &&
        canvas != null &&
        canvas.isOpenAt(now) &&
        state.cursor != null &&
        !state.placing &&
        (state.nextAt == null || !now.isBefore(state.nextAt!));
  }

  /// Places the selected colour at the cursor. Returns true when the server took it.
  Future<bool> place() async {
    final DateTime now = _now();
    final ({int x, int y})? cursor = state.cursor;
    if (!canPlaceAt(now) || cursor == null) return false;
    final int index = cursor.y * placeWidth + cursor.x;
    final int colour = state.colour;
    _pending[index] = colour;
    emit(state.copyWith(placing: true, pixels: _composePixels()));
    final String week = state.canvas!.weekKey;
    final PlaceResult result = await _repo.place(
      x: cursor.x,
      y: cursor.y,
      colour: colour,
      requestId: _requestId(now),
      weekKey: week,
    );
    if (isClosed) return result is PlacePlaced;
    if (state.canvas?.weekKey != week || state.frozen) return result is PlacePlaced;
    _pending.remove(index);
    switch (result) {
      case PlacePlaced(:final DateTime nextAt, :final Duration cooldown):
        _cooldownGen++;
        emit(state.copyWith(placing: false, nextAt: nextAt, cooldown: cooldown));
        return true;
      case PlaceRefused(:final PlaceRefusal refusal, nextAt: final DateTime? nextAt):
        if (nextAt != null) _cooldownGen++;
        emit(
          state.copyWith(
            placing: false,
            pixels: _composePixels(),
            nextAt: nextAt,
            refusal: refusal,
            refusalSeq: state.refusalSeq + 1,
          ),
        );
        // No answer came back, so the pixel may or may not have landed. The chunk listener shows the truth;
        // the cooldown doc says whether the timer started.
        if (refusal == PlaceRefusal.unconfirmed && uid.isNotEmpty) await _readCooldown(week, _loadRun);
        return false;
    }
  }

  /// Turns "find my pixels" on or off. The first time it asks the server which pixels are the caller's.
  Future<void> toggleMine() async {
    final PlaceCanvas? canvas = state.canvas;
    if (canvas == null || !state.frozen || uid.isEmpty || _loadingMine) return;
    if (state.mine != null) {
      emit(state.copyWith(showMine: !state.showMine));
      return;
    }
    _loadingMine = true;
    try {
      final List<int> mine = await _repo.findMyPixels(canvas.weekKey);
      if (!isClosed && state.canvas?.weekKey == canvas.weekKey) emit(state.copyWith(mine: mine, showMine: true));
    } catch (error, stackTrace) {
      logger.e('[PlaceCubit] find my pixels failed', error: error, stackTrace: stackTrace);
      if (!isClosed && state.canvas?.weekKey == canvas.weekKey) {
        emit(state.copyWith(refusal: PlaceRefusal.failed, refusalSeq: state.refusalSeq + 1));
      }
    } finally {
      _loadingMine = false;
    }
  }

  static String _requestId(DateTime now) {
    final Random random = Random.secure();
    return 'place-${now.millisecondsSinceEpoch.toRadixString(36)}-'
        '${List<String>.generate(16, (_) => random.nextInt(36).toRadixString(36)).join()}';
  }

  @visibleForTesting
  int get pendingCount => _pending.length;

  @override
  Future<void> close() async {
    _weekEnd?.cancel();
    await _chunks?.cancel();
    return super.close();
  }
}
