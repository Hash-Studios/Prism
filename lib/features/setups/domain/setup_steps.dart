import 'package:Prism/features/setups/domain/home_setup.dart';
import 'package:flutter/foundation.dart';

enum SetupStepKind { wallpaper, launcher, icons, widget }

/// One thing to do to copy a setup.
@immutable
class SetupStep {
  const SetupStep(this.kind, {this.part, this.key = ''});

  final SetupStepKind kind;

  /// The launcher, icon look or widget. Null for the wallpaper.
  final SetupPart? part;

  /// Tells two steps of a setup apart, for the saved progress. It names the part, because a creator can fix a rejected
  /// setup under the same id, and a tick must not move to another part.
  final String key;

  /// The part has to come from the store.
  bool get inStore => part != null && !part!.builtIn;
}

/// What to do on a [device] phone to get the look of [setup]. No app can place icons or widgets for the user, so these
/// are steps to follow. A setup from the other kind of phone gives only its wallpaper, and nothing when that is not on
/// Prism.
List<SetupStep> setupSteps(HomeSetup setup, SetupPlatform device) {
  final SetupPart? icons = setup.icons;
  final SetupWallpaper wallpaper = setup.wallpaper;
  final Map<String, int> seen = <String, int>{};
  return <SetupStep>[
    if (wallpaper is PrismSetupWallpaper) SetupStep(SetupStepKind.wallpaper, key: 'wallpaper:${wallpaper.wallId}'),
    if (setup.platform == device) ...<SetupStep>[
      if (setup.launcher.isNotEmpty && !builtInLaunchers.contains(setup.launcher))
        SetupStep(SetupStepKind.launcher, part: SetupPart(setup.launcher), key: 'launcher:${setup.launcher}'),
      if (icons != null && !(icons.builtIn && icons.name == 'Default'))
        SetupStep(SetupStepKind.icons, part: icons, key: 'icons:${icons.name}'),
      for (final SetupPart widget in setup.widgets)
        SetupStep(
          SetupStepKind.widget,
          part: widget,
          // A setup can hold the same widget twice.
          key: 'widget:${widget.name}:${seen.update(widget.name, (int n) => n + 1, ifAbsent: () => 1)}',
        ),
    ],
  ];
}

/// The store page that finds [name]. The name is what a creator typed, so it only ever fills a search query.
Uri storeSearchUri(String name, SetupPlatform device) => device == SetupPlatform.ios
    ? Uri.https('apps.apple.com', '/search', <String, String>{'term': name})
    : Uri.https('play.google.com', '/store/search', <String, String>{'q': name, 'c': 'apps'});
