# PRISM-F6 semantics investigation

PRISM-F6 matches a reproducible Flutter 3.47.8 semantics defect: a null assertion at `geometry!.hidden` in `_RenderObjectSemantics._buildSemanticsSubtree`. Keep F6 unresolved until a corrected SDK ships and production evidence supports closure. The exact app widget sequence that triggered the events is not established.

## Evidence

- Three events across two users, from the Sentry investigation (not a fresh event or replay retrieval). The latest two were on production Android, Prism 3.25.0+367, Shorebird patch 0, rooted OnePlus A5010 on Android 9, about eight seconds apart around SpinWheelRoute dismissal to DashboardRoute (2026-11-09 02:45 IST). The older was Prism 3.5.0+342 on 2026-10-19.
- No feature-hint frames, so do not attribute F6 to PR #849.
- [Flutter issue #195316](https://github.com/flutter/flutter/issues/195316) reports the same assertion. It reproduces locally on Flutter 3.47.8 (framework revision `737ba8f885`). [Flutter PR #192724](https://github.com/flutter/flutter/pull/192724) was open and unmerged on 2026-11-09.
- Mechanism: in `PipelineOwner.flushSemantics`, the invisible-node branch reads the parent's `firstAncestorNodeWithCleanGeometry` cache without refreshing it for the current `treeShapeToken`. Adding the upstream call `parentInSemanticsTree.computeAncestorInfo(treeShapeToken)` before that read makes the probe pass (tested on a temporary copy of the Flutter package).
- The SpinWheel dismissal breadcrumbs do not identify which render object invalidated geometry. Changing a route animation or removing accessibility is not a proven fix.

## Regression checks

```sh
fvm flutter test --no-pub test/features/spin_wheel/spin_wheel_route_semantics_test.dart
fvm flutter test --no-pub tool/regressions/prism_f6_semantics_test.dart
```

The second is the SDK qualification probe. It deliberately expects correct behavior and fails on Flutter 3.47.8. It lives outside `test/` so the known upstream defect does not fail the app suite. Run it when evaluating a Flutter or Shorebird engine update that claims to fix this path.

## Device limits and next step

- No successful device route-dismissal or screenshot proof exists. The Android 16 emulator snapshot helper twice returned `Android snapshot helper returned insufficient foreground app content`. No iOS run was completed. Neither substitutes for the affected rooted Android 9 device.
- A production fix needs a qualified Flutter SDK containing the cache refresh plus a compatible Shorebird release build. Re-run both tests and device checks before selecting that SDK. No global error suppression or semantics-flush override is allowed.
