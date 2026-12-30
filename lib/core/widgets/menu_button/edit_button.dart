import 'dart:async';
import 'dart:io';

import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/platform/wallpaper_service.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/original_access_service.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/widgets/menu_button/circular_menu_button.dart';
import 'package:Prism/core/widgets/menu_button/original_access_prompt.dart';
import 'package:Prism/core/widgets/menu_button/prepare_source.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/jam_icons_icons.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

class EditButton extends StatefulWidget {
  final String? url;
  final String? wallpaperId;
  final WallpaperSource? wallpaperSource;

  /// Makes the image to edit, such as a colour variation, and returns its local path. The editor opens on that path
  /// and [url] is not fetched. If it throws, the user is told and the editor does not open.
  final Future<String> Function()? prepareSource;
  final Future<String> Function(String source)? prepareAuthorized;

  /// Shows a caption under the round button.
  final bool labelled;

  /// Prices the tap as the server does: premium walls cost more, and an [owned] creator wall costs nothing.
  final bool isPremiumContent;
  final bool owned;
  final VoidCallback? onEditTapped;
  const EditButton({
    required this.url,
    this.wallpaperId,
    this.wallpaperSource,
    this.prepareSource,
    this.prepareAuthorized,
    this.labelled = false,
    this.isPremiumContent = false,
    this.owned = false,
    this.onEditTapped,
    super.key,
  });

  @override
  _EditButtonState createState() => _EditButtonState();
}

class _EditButtonState extends State<EditButton> {
  late bool isLoading;
  bool _signInPending = false;

  @override
  void initState() {
    isLoading = false;
    super.initState();
  }

  bool _sameWall(EditButton current, EditButton tap) =>
      current.wallpaperId == tap.wallpaperId &&
      current.wallpaperSource == tap.wallpaperSource &&
      ((tap.wallpaperId?.trim().isNotEmpty ?? false) || current.url == tap.url);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: originalTapPriceChanges,
      builder: (context, _) {
        final int? cost = originalTapPrice(
          url: widget.url,
          wallpaperId: widget.wallpaperId,
          wallpaperSource: widget.wallpaperSource,
          action: OriginalAccessAction.edit,
          premiumContent: widget.isPremiumContent,
          owned: widget.owned,
        )?.cost;
        return CircularMenuButton(
          label: cost == null
              ? context.l10n.coreEdit
              : context.l10n.economyDownloadCostSemantics(context.l10n.coreEdit, cost),
          caption: widget.labelled ? context.l10n.coreEdit : null,
          cost: cost,
          onTap: () {
            if (!isLoading && !_signInPending) {
              widget.onEditTapped?.call();
              onEdit(widget.url);
            }
          },
          isLoading: isLoading,
          child: const Icon(JamIcons.pencil),
        );
      },
    );
  }

  Future<void> onEdit(String? url) async {
    final EditButton tap = widget;
    if (isLoading || _signInPending) return;
    _signInPending = true;
    late final bool signedIn;
    try {
      signedIn = await signInForOriginal(
        context,
        url: url ?? '',
        wallpaperId: tap.wallpaperId,
        wallpaperSource: tap.wallpaperSource,
        action: OriginalAccessAction.edit,
      );
    } finally {
      _signInPending = false;
    }
    if (!signedIn || !mounted || isLoading || !_sameWall(widget, tap)) {
      return;
    }
    final String owner = app_state.prismUser.id;
    final AppLocalizations l10n = context.l10n;
    url = widget.url ?? url;
    if (url == null) {
      toasts.error(l10n.coreNoWallpaperUrl);
      return;
    }
    // A refresh can remove this button after the original is paid for, so the edit then finishes from the page.
    final BuildContext page = ModalRoute.of(context)?.subtreeContext ?? context;
    final StackRouter? router = StackRouterScope.of(context)?.controller;
    // A failure after the account changed says nothing to the new account.
    bool sameAccount() => app_state.prismUser.loggedIn && app_state.prismUser.id == owner;
    PrismHaptics.tap();
    setState(() {
      isLoading = true;
    });
    try {
      url = await resolveOriginalWithConsent(
        context,
        url: url,
        wallpaperId: tap.wallpaperId,
        wallpaperSource: tap.wallpaperSource,
        action: OriginalAccessAction.edit,
        label: l10n.coreEdit,
        premiumContent: widget.isPremiumContent,
        owned: widget.owned,
        isActive: () => mounted && _sameWall(widget, tap),
      );
      if (url == null || !page.mounted || !app_state.prismUser.loggedIn || owner != app_state.prismUser.id) {
        if (mounted) setState(() => isLoading = false);
        return;
      }
    } catch (_) {
      if (mounted) setState(() => isLoading = false);
      if (mounted && _sameWall(widget, tap) && sameAccount()) {
        toasts.error(l10n.coreCouldNotLoadWallpaperForEditing);
      }
      return;
    }
    // The original can be paid for by now, so the edit finishes even when another variant is on screen.
    toasts.success(l10n.coreLoadingWallpaper, haptic: false);
    final String authorizedUrl = url;
    final Future<String> Function()? prepare = tap.prepareAuthorized == null
        ? tap.prepareSource
        : () => tap.prepareAuthorized!(authorizedUrl);
    if (prepare != null) {
      final String? prepared = await runPrepareSource(prepare, l10n: l10n);
      if (!page.mounted) return;
      if (mounted) setState(() => isLoading = false);
      if (prepared != null && app_state.prismUser.loggedIn && app_state.prismUser.id == owner) {
        await router?.push(WallpaperFilterRoute(filePath: prepared));
      }
      return;
    }
    Directory? sessionDirectory;
    try {
      final File source = await WallpaperService.resolveToLocalFile(
        url,
        wallpaperId: tap.wallpaperId,
        wallpaperSource: tap.wallpaperSource,
      ).timeout(const Duration(seconds: 30));
      final List<int> bytes = await source.readAsBytes();
      if (!page.mounted || !app_state.prismUser.loggedIn || owner != app_state.prismUser.id) {
        return;
      }
      if (bytes.isEmpty) {
        toasts.error(l10n.coreCouldNotLoadWallpaperForEditing);
        if (mounted) {
          setState(() {
            isLoading = false;
          });
        }
        return;
      }
      final editDir = Directory('${(await getTemporaryDirectory()).path}/prism_edit');
      await editDir.create(recursive: true);
      sessionDirectory = await editDir.createTemp('source_');
      final file = File('${sessionDirectory.path}/source.img');
      await file.writeAsBytes(bytes, flush: true);
      if (!page.mounted) return;
      if (mounted) setState(() => isLoading = false);
      if (app_state.prismUser.loggedIn && app_state.prismUser.id == owner) {
        await router?.push(WallpaperFilterRoute(filePath: file.path));
      }
    } on TimeoutException {
      if (page.mounted && sameAccount()) {
        toasts.error(l10n.coreWallpaperLoadTimedOut);
      }
    } catch (_) {
      if (page.mounted && sameAccount()) {
        toasts.error(l10n.coreCouldNotLoadWallpaperForEditing);
      }
    } finally {
      try {
        await sessionDirectory?.delete(recursive: true);
      } catch (_) {}
      if (mounted) {
        setState(() {
          isLoading = false;
        });
      }
    }
  }
}
