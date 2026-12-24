import 'dart:async';

import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/daily_flow/domain/daily_moment_repository.dart';
import 'package:Prism/features/quests/domain/quest_board.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';

/// The next pick. `wallOfTheDay` in functions/src/wallOfTheDay.ts runs at 03:30 UTC.
DateTime nextWallOfTheDay(DateTime now) {
  final DateTime utc = now.toUtc();
  final DateTime today = DateTime.utc(utc.year, utc.month, utc.day, 3, 30);
  return utc.isBefore(today) ? today : DateTime.utc(utc.year, utc.month, utc.day + 1, 3, 30);
}

String nextChestLine(AppLocalizations l10n, DateTime now) =>
    l10n.dailyMomentNextChest(formatCountdown(l10n, nextDailyReset(now).difference(now)));

/// What comes after a finished day: the next chest, the next Wall of the Day and the walls added since the last visit.
class DailyNextUp extends StatefulWidget {
  const DailyNextUp({super.key, required this.repository, this.showChest = true, this.onSeeNewWalls});

  final DailyMomentRepository repository;
  final bool showChest;

  /// Adds a button under the new walls line.
  final VoidCallback? onSeeNewWalls;

  @override
  State<DailyNextUp> createState() => _DailyNextUpState();
}

class _DailyNextUpState extends State<DailyNextUp> {
  int _newWalls = 0;
  Timer? _ticker;
  late final AppLifecycleListener _lifecycle;
  late final DateTime _nextChest;

  @override
  void initState() {
    super.initState();
    _nextChest = nextDailyReset(widget.repository.now());
    _lifecycle = AppLifecycleListener(onResume: _tick);
    unawaited(_loadNewWalls());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (TickerMode.valuesOf(context).enabled) {
      _ticker ??= Timer.periodic(const Duration(minutes: 1), (_) => _tick());
    } else {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  void _tick() {
    if (mounted) setState(() {});
  }

  Future<void> _loadNewWalls() async {
    try {
      final int count = await widget.repository.newWallsSinceLastVisit();
      if (mounted) setState(() => _newWalls = count);
    } catch (_) {
      // Offline. The countdowns still show.
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final DateTime now = widget.repository.now();
    final VoidCallback? onSeeNewWalls = widget.onSeeNewWalls;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final String line in <String>[
          // After the reset a chest is ready, so a countdown to the one after it would mislead.
          if (widget.showChest && nextDailyReset(now) == _nextChest) nextChestLine(l10n, now),
          l10n.dailyMomentNextWotd(formatCountdown(l10n, nextWallOfTheDay(now).difference(now))),
          if (_newWalls > 0) l10n.dailyMomentNewWalls(_newWalls),
        ])
          Text(line, textAlign: onSeeNewWalls == null ? TextAlign.center : null, style: PrismTextStyles.body(context)),
        if (_newWalls > 0 && onSeeNewWalls != null) ...<Widget>[
          const SizedBox(height: PrismSpace.md),
          PrismButton(
            label: l10n.dailyMomentSeeNewWalls,
            variant: PrismButtonVariant.tonal,
            maxLines: null,
            onPressed: onSeeNewWalls,
          ),
        ],
      ],
    );
  }
}
