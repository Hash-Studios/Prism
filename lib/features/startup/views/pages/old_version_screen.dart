import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/constants/app_constants.dart';
import 'package:Prism/core/platform/install_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/url_launcher_compat.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';

/// Blocking screen for app builds below the minimum supported version.
class OldVersion extends StatefulWidget {
  const OldVersion({super.key});

  @override
  State<OldVersion> createState() => _OldVersionState();
}

class _OldVersionState extends State<OldVersion> {
  late final Future<bool> _apkOffered = apkDownloadOffered();

  @override
  void initState() {
    super.initState();
    unawaited(
      _apkOffered.then((bool offered) {
        if (!mounted) return;
        unawaited(
          analytics.track(OldVersionViewedEvent(currentVersion: app_state.currentAppVersion, apkOffered: offered)),
        );
        if (offered) {
          unawaited(analytics.track(const ApkLinkShownEvent(source: ApkLinkSourceValue.oldVersion)));
        }
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(PrismSpace.page, 0, PrismSpace.page, PrismSpace.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const Glint(mood: GlintMood.worried, size: 120),
                        const SizedBox(height: PrismSpace.lg),
                        Text(
                          context.l10n.wallpaperOldVersionTitle,
                          textAlign: TextAlign.center,
                          style: PrismTextStyles.display(context),
                        ),
                        const SizedBox(height: PrismSpace.sm),
                        Text(
                          context.l10n.wallpaperOldVersionBody(
                            '${app_state.currentAppVersion}+${app_state.currentAppVersionCode}',
                          ),
                          textAlign: TextAlign.center,
                          style: PrismTextStyles.body(context).copyWith(height: 1.4),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              FutureBuilder<bool>(
                future: _apkOffered,
                builder: (BuildContext context, AsyncSnapshot<bool> snapshot) {
                  if (!snapshot.hasData) return const SizedBox(height: 48);
                  if (snapshot.data!) {
                    return PrismButton(
                      label: context.l10n.wallpaperOldVersionDownloadLatest,
                      expand: true,
                      onPressed: () {
                        unawaited(analytics.track(const ApkLinkTappedEvent(source: ApkLinkSourceValue.oldVersion)));
                        openPrismLink(context, apkDownloadUrl);
                      },
                    );
                  }
                  return PrismButton(
                    label: context.l10n.wallpaperUpdatePrism,
                    expand: true,
                    onPressed: () {
                      unawaited(
                        analytics.track(OldVersionUpdateTappedEvent(currentVersion: app_state.currentAppVersion)),
                      );
                      openPrismLink(context, storeUrl);
                    },
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
