import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/place/data/place_repository.dart';
import 'package:Prism/features/place/views/widgets/place_canvas_view.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:flutter/material.dart';

/// Admin only. Rolls back [area] of the canvas [weekKey]. Returns how many pixels changed, or null when cancelled or failed.
Future<int?> showPlaceRollbackSheet(BuildContext context, {required String weekKey, required PlaceArea area}) {
  return showPrismSheet<int>(
    context,
    detents: const <PrismSheetDetent>[PrismSheetDetent.fit],
    builder: (_) => _PlaceRollbackBody(weekKey: weekKey, area: area),
  );
}

class _PlaceRollbackBody extends StatefulWidget {
  const _PlaceRollbackBody({required this.weekKey, required this.area});

  final String weekKey;
  final PlaceArea area;

  @override
  State<_PlaceRollbackBody> createState() => _PlaceRollbackBodyState();
}

class _PlaceRollbackBodyState extends State<_PlaceRollbackBody> {
  static const List<int> _hourChoices = <int>[1, 3, 6, 24];

  int _hoursAgo = 1;
  bool _busy = false;

  Future<void> _submit() async {
    setState(() => _busy = true);
    final PlaceArea area = widget.area;
    try {
      final int changed = await getIt<PlaceRepository>().rollback(
        weekKey: widget.weekKey,
        x0: area.x0,
        y0: area.y0,
        x1: area.x1,
        y1: area.y1,
        hoursAgo: _hoursAgo,
      );
      if (!mounted) return;
      toasts.success(context.l10n.placeRollbackDone(changed));
      unawaited(analytics.track(PlaceAreaRolledBackEvent(changed: changed, hoursAgo: _hoursAgo)));
      // A late answer must not pop whatever sits on top now, such as the Place page under a dismissed sheet. When
      // another route covers the sheet, take the sheet out from under it, so it does not stay busy and the page
      // still gets the answer.
      final ModalRoute<Object?>? route = ModalRoute.of(context);
      if (route?.isCurrent == true) {
        Navigator.of(context).pop<int>(changed);
      } else if (route != null && route.isActive) {
        Navigator.of(context).removeRoute(route, changed);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      toasts.error(context.l10n.placeRollbackFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return PrismSheetBody(
      title: l10n.placeRollbackTitle,
      message: l10n.placeRollbackBody,
      actions: <Widget>[
        PrismButton(
          label: l10n.placeRollbackAction,
          variant: PrismButtonVariant.danger,
          expand: true,
          loading: _busy,
          onPressed: _busy ? null : _submit,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          PrismSegmented<int>(
            values: _hourChoices,
            selected: _hoursAgo,
            labelOf: l10n.placeRollbackHoursAgo,
            onChanged: _busy ? null : (int hours) => setState(() => _hoursAgo = hours),
          ),
        ],
      ),
    );
  }
}
