// GENERATED CODE - DO NOT MODIFY BY HAND

// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for German (`de`).
class AppLocalizationsDe extends AppLocalizations {
  AppLocalizationsDe([String locale = 'de']) : super(locale);

  @override
  String get economyAd => 'Anzeige';

  @override
  String get economyBadgePixelArtist => 'Pixelkünstler';

  @override
  String get economyBadgePixelArtistDescription => 'Setze ein Pixel auf Prism Place';

  @override
  String economyWatchAdForCoins(int reward) {
    final intl.NumberFormat rewardNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String rewardString = rewardNumberFormat.format(reward);

    return 'Anzeige für $rewardString Münzen ansehen';
  }

  @override
  String economyCoinsMissing(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Dir fehlen noch $countString Münzen.';
  }

  @override
  String economyCoinsRemainAfterAd(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Nach der Anzeige fehlen dir möglicherweise noch $countString Münzen';
  }

  @override
  String get economyAdAutomaticPurchase =>
      'Wenn dein Guthaben nach der Belohnung den Preis deckt, wird dieser Artikel automatisch gekauft.';

  @override
  String get economyAdVerificationPending =>
      'Deine Anzeigenbelohnung wird geprüft. Nach der Bestätigung erscheinen die Münzen.';

  @override
  String get economyAdConfirming =>
      'Deine Anzeigenbelohnung wird bestätigt. Sobald die Coins da sind, geht es von selbst weiter.';

  @override
  String get economyAdConfirmingSlow =>
      'Deine Anzeigenbelohnung ist noch nicht bestätigt. Tippe noch einmal, sobald die Coins da sind.';

  @override
  String get economyDailySaveLeft => 'Heute 1 gratis';

  @override
  String economyGoalDailySave(int price) {
    return 'Heute 1 Standard-Hintergrundbild gratis und jeden Tag ein neues. Danach kostet jedes $price Coins.';
  }

  @override
  String get economyDailySaveTomorrow => 'Morgen kannst du wieder eins gratis speichern.';

  @override
  String get economyDownloadsDailyInfo => 'Außerdem kannst du jeden Tag 1 Standard-Hintergrundbild gratis speichern.';

  @override
  String economyFreeSavesLeft(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count gratis übrig',
      one: '1 gratis übrig',
    );
    return '$_temp0';
  }

  @override
  String economyCostsCoins(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count Coins', one: '1 Coin');
    return 'Kostet $_temp0';
  }

  @override
  String get foldersLibraryEmptyTitle => 'Noch keine Ordner';

  @override
  String get foldersLibraryEmptyBody =>
      'Halte das Herz bei einem Hintergrundbild gedrückt, um es in einem Ordner zu speichern.';

  @override
  String get foldersLoadAllError => 'Deine Ordner konnten nicht geladen werden';

  @override
  String get galleryEmptyBody => 'Sie wurden entfernt oder sind nicht mehr öffentlich.';

  @override
  String get galleryEmptyTitle => 'Diese Hintergrundbilder sind weg';

  @override
  String get galleryScreenTitle => 'Hintergrundbilder für dich';

  @override
  String get favouritePin => 'Oben anheften';

  @override
  String get favouriteUnpin => 'Lösen';

  @override
  String get favouritePinnedToast => 'Oben in Favoriten angeheftet';

  @override
  String get favouriteUnpinnedToast => 'Anheftung aufgehoben';

  @override
  String get favouritePinnedBadge => 'Angeheftet';

  @override
  String favouritePinLimit(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Du kannst bis zu $count Favoriten anheften. Löse eine Anheftung, um dieses Hintergrundbild anzuheften.',
    );
    return '$_temp0';
  }

  @override
  String get favouritePinFailed =>
      'Anheften konnte nicht aktualisiert werden. Prüfe deine Verbindung und versuche es erneut.';

  @override
  String get hintPrismPlace => 'Tippe, um dein Pixel auf die gemeinsame Leinwand dieser Woche zu setzen.';

  @override
  String get notifPushPlaceWallReadyTitle => 'Prism Place ist jetzt ein Hintergrundbild';

  @override
  String notifPushPlaceWallReadyBody(int contributors) {
    return '$contributors Personen haben es ein Pixel nach dem anderen gezeichnet. Finde deine Pixel.';
  }

  @override
  String get placeTitle => 'Prism Place';

  @override
  String get placeHomeSubtitle =>
      'Zeichne mit allen, ein Pixel nach dem anderen. Am Montag wird daraus ein Hintergrundbild.';

  @override
  String get placePlacePixel => 'Pixel setzen';

  @override
  String placeNextPixelIn(String time) {
    return 'Nächstes Pixel in $time';
  }

  @override
  String get placePickPixel => 'Tippe auf die Leinwand, um ein Pixel auszuwählen';

  @override
  String placeColourSemantics(int index) {
    return 'Farbe $index';
  }

  @override
  String get placeCanvasSemantics =>
      'Gemeinsame Pixel-Leinwand. Zum Zoomen zusammenziehen, zum Verschieben ziehen, zum Auswählen eines Pixels tippen.';

  @override
  String get placeSignInToDraw => 'Melde dich an, um Pixel zu setzen';

  @override
  String get placeRefusedCooldown => 'Warte, bis der Timer abgelaufen ist, und setze dann dein nächstes Pixel.';

  @override
  String get placeRefusedTooNew => 'Neue Konten können nach einem Tag Pixel setzen.';

  @override
  String get placeRefusedBanned => 'Du kannst auf Prism Place keine Pixel setzen.';

  @override
  String get placeRefusedClosed => 'Diese Leinwand ist geschlossen.';

  @override
  String get placeRefusedDisabled => 'Prism Place ist gerade ausgeschaltet.';

  @override
  String get placeRefusedGuest => 'Melde dich mit einem bestätigten Konto an, um Pixel zu setzen.';

  @override
  String get placeFailed => 'Dein Pixel konnte nicht gesetzt werden. Prüfe deine Verbindung und versuche es erneut.';

  @override
  String get placeUnconfirmed => 'Dein Pixel konnte nicht bestätigt werden. Sieh auf der Leinwand nach.';

  @override
  String get placeLoadFailed => 'Prism Place konnte nicht geladen werden';

  @override
  String placeEndsIn(String time) {
    return 'Endet in $time';
  }

  @override
  String get placeFinalTitle => 'Das Prism Place dieser Woche';

  @override
  String placeCredits(int contributors, int placements) {
    final intl.NumberFormat contributorsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String contributorsString = contributorsNumberFormat.format(contributors);
    final intl.NumberFormat placementsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String placementsString = placementsNumberFormat.format(placements);

    String _temp0 = intl.Intl.pluralLogic(
      contributors,
      locale: localeName,
      other: '$contributorsString Personen haben $placementsString Pixel gesetzt',
      one: '1 Person hat $placementsString Pixel gesetzt',
    );
    return '$_temp0';
  }

  @override
  String get placeFindMine => 'Meine Pixel finden';

  @override
  String get placeShowAll => 'Alle Pixel zeigen';

  @override
  String get placeNoneOfMine => 'Keines deiner Pixel ist im endgültigen Hintergrundbild.';

  @override
  String placeMineCount(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString deiner Pixel sind im Hintergrundbild',
      one: '1 deiner Pixel ist im Hintergrundbild',
    );
    return '$_temp0';
  }

  @override
  String get placeReport => 'Diese Leinwand melden';

  @override
  String get placeRollbackTitle => 'Einen Bereich zurücksetzen';

  @override
  String get placeRollbackBody => 'Setzt die Pixel im gewählten Bereich auf ihren früheren Stand zurück.';

  @override
  String get placeRollbackSelect => 'Ziehe auf der Leinwand, um einen Bereich auszuwählen';

  @override
  String placeRollbackHoursAgo(int hours) {
    String _temp0 = intl.Intl.pluralLogic(hours, locale: localeName, other: 'Vor $hours Stunden', one: 'Vor 1 Stunde');
    return '$_temp0';
  }

  @override
  String get placeRollbackAction => 'Zurücksetzen';

  @override
  String placeRollbackDone(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Pixel zurückgesetzt',
      one: '1 Pixel zurückgesetzt',
      zero: 'Keine Pixel geändert',
    );
    return '$_temp0';
  }

  @override
  String get placeRollbackFailed => 'Dieser Bereich konnte nicht zurückgesetzt werden. Versuche es erneut.';

  @override
  String wallpaperFavouriteSearchCountHint(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Favoriten durchsuchen',
      one: '1 Favorit durchsuchen',
    );
    return '$_temp0';
  }

  @override
  String get wallpaperFavouriteSortAndFilter => 'Sortieren und filtern';

  @override
  String get wallpaperFavouriteSortBy => 'Sortieren nach';

  @override
  String get wallpaperFavouriteFilterSource => 'Quelle';

  @override
  String get wallpaperHistorySetAgain => 'Erneut festlegen';

  @override
  String wallpaperHistoryTileLabel(String current, String target, String time) {
    return '$current$target, festgelegt um $time';
  }

  @override
  String get wallpaperProviderWallhaven => 'Wallhaven';

  @override
  String get duoTitle => 'Duo-Überraschung';

  @override
  String get duoAiFormatLabel => 'Eine Duo-Überraschung erstellen';

  @override
  String get duoPresetNotice =>
      'Prism zeigt im zugeklappten Zustand eine Vorschau der rechten Bildseite. Richte das gespeicherte Original manuell aus und prüfe beide Ansichten in der Hintergrundbildvorschau des Systems. Dies ist eine Prism-Voreinstellung, kein automatischer Bildzuschnitt von iOS.';

  @override
  String get duoFoldedPromptLabel => 'Zugeklappte Ansicht';

  @override
  String get duoFoldedPromptExample => 'Eine schläfrige Katze neben einem Fenster';

  @override
  String get duoRevealedPromptLabel => 'Aufgeklappte Überraschung';

  @override
  String get duoRevealedPromptExample => 'Ein winziges Raumschiff vor dem Fenster';

  @override
  String get duoPromptValidation => 'Beschreibe beide Ansichten mit jeweils 1 bis 160 Zeichen.';

  @override
  String get duoMoodBody => 'Ein Hintergrundbild. Aufgeklappt mehr entdecken.';

  @override
  String get duoDeviceName => 'iPhone Duo';

  @override
  String get duoPhoneDevice => 'Handy';

  @override
  String get duoFold => 'Zuklappen';

  @override
  String get duoUnfold => 'Aufklappen';

  @override
  String get duoFolded => 'Zugeklappt';

  @override
  String get duoUnfolded => 'Aufgeklappt';

  @override
  String get duoAndroidCropNotice =>
      'Prism zeigt im zugeklappten Zustand eine Vorschau der rechten Bildseite. Android schneidet das Bild möglicherweise anders zu. Prüfe die Hintergrundbildvorschau des Systems, bevor du es anwendest.';

  @override
  String get duoGetOnPrism => 'Auf Prism entdecken';

  @override
  String get duoGuideTitle => 'Deine Duo-Überraschung einrichten';

  @override
  String get duoGuideOpen =>
      'Öffne das gespeicherte Original in Fotos, tippe auf Teilen und dann auf Als Hintergrundbild.';

  @override
  String get duoGuideAlign =>
      'Richte das vollständige Bild manuell so aus, dass im zugeklappten Zustand die rechte Seite zu sehen ist.';

  @override
  String get duoGuideCheck =>
      'Prüfe die zugeklappte und die aufgeklappte Ansicht in der Systemvorschau und füge dann das Hintergrundbild hinzu.';

  @override
  String get duoWebTitle => 'iPhone Duo Hintergrundbilder | Prism';

  @override
  String get duoWebDescription =>
      'Ein Hintergrundbild mit einer verborgenen zweiten Szene. Entdecke originelle Hintergrundbilder mit Duo-Überraschung in Prism.';

  @override
  String get duoWebHeading => 'Ein Hintergrundbild. Eine Geschichte, die sich entfaltet.';

  @override
  String get duoWebIntro =>
      'Eine ruhige Szene im zugeklappten Zustand. Eine zweite Geschichte beim Aufklappen. Sieh dir beide Ansichten jedes Original-Hintergrundbilds an.';

  @override
  String get duoWebEmpty => 'Die erste Duo-Kollektion wird geprüft.';

  @override
  String get duoWebEmptyBody => 'Entdecke Prism, während wir jedes Hintergrundbild in beiden Ansichten prüfen.';

  @override
  String get duoWebFolded => 'Zugeklappte Vorschau';

  @override
  String get duoWebUnfolded => 'Aufgeklapptes Original';

  @override
  String get duoWebPresetNotice =>
      'Diese Vorschauen nutzen die Prism-Voreinstellung für die rechte Bildseite, keinen automatischen Bildzuschnitt von Apple. Speichere das vollständige Original, richte es manuell aus und prüfe die zugeklappte und die aufgeklappte Ansicht in der Hintergrundbildvorschau des Systems.';

  @override
  String get duoWebOpenPrism => 'In Prism öffnen';

  @override
  String get duoWebExplore => 'Prism entdecken';

  @override
  String get duoWebAppStore => 'Im App Store laden';

  @override
  String get duoWebPlayStore => 'Bei Google Play herunterladen';

  @override
  String get economyExportFailedLabel => 'Export fehlgeschlagen';

  @override
  String get coreSignInCreatorSearchFeature => 'Suche nach Kreativen';

  @override
  String get debugLogExportSubject => 'Prism-Debugprotokolle';

  @override
  String get accountAbout => 'Über';

  @override
  String get accountAboutPrism => 'Über Prism';

  @override
  String get accountAccount => 'Konto';

  @override
  String get accountAccountDeletionSubscriptionWarning =>
      'Dein Store-Abonnement wird durch das Löschen deines Kontos nicht gekündigt. Es wird weiter abgerechnet, bis du es im Store kündigst.';

  @override
  String get accountAdPrivacyChoices => 'Datenschutzeinstellungen für Werbung';

  @override
  String get accountAddProfilePhoto => 'Profilbild hinzufügen';

  @override
  String get accountAddSocialLink => 'Social-Media-Link hinzufügen';

  @override
  String get accountAdmin => 'Admin';

  @override
  String get accountAdminModeration => 'Admin-Moderation';

  @override
  String accountAndroidSharePitch(String url) {
    return 'Entdecke Android-Personalisierung neu! Sieh dir Prism an –\n$url';
  }

  @override
  String get accountAnyResolution => 'Beliebig';

  @override
  String get accountAppName => 'Prism Wallpapers';

  @override
  String get accountAppearance => 'Erscheinungsbild';

  @override
  String get accountApply => 'Anwenden';

  @override
  String get accountAskEveryTime => 'Jedes Mal fragen';

  @override
  String get accountAudience => 'Zielgruppe';

  @override
  String get accountAutoRotateWallpapers => 'Hintergrundbilder automatisch wechseln';

  @override
  String get accountBlock => 'Blockieren';

  @override
  String get accountBlockActionFailed => 'Blockierte Konten konnten nicht aktualisiert werden.';

  @override
  String get accountBlockActionPendingSync =>
      'Deine Änderung ist auf diesem Gerät gespeichert und wird synchronisiert, sobald es möglich ist.';

  @override
  String get accountBlockConfirmationUserFallback => 'diese Person';

  @override
  String accountBlockThisUserTitle(String name) {
    return '$name blockieren?';
  }

  @override
  String get accountBlockUser => 'Person blockieren';

  @override
  String accountBlockUserMessage(String name) {
    return 'Du entfolgst $name, siehst keine Hintergrundbilder dieser Person mehr in Feeds und erhältst keine Benachrichtigungen über neue Beiträge.';
  }

  @override
  String get accountBlockedAccounts => 'Blockierte Konten';

  @override
  String get accountBlockedAccountsEmptyBody =>
      'Durch das Blockieren werden die Beiträge aus deinem Feed ausgeblendet. Dein öffentliches Profil und deine Hintergrundbilder kann die Person möglicherweise weiterhin sehen.';

  @override
  String get accountBlockedAccountsLoadError => 'Blockierte Konten konnten nicht geladen werden.';

  @override
  String get accountBlockedListUserFallback => 'Blockierte Person';

  @override
  String get accountBlockedProfileBody =>
      'Ihre Hintergrundbilder werden in deinen Feeds ausgeblendet und du erhältst keine Benachrichtigungen dazu. Du kannst die Person jederzeit wieder freigeben.';

  @override
  String get accountBringBackSubscription => 'Früheres Abonnement wieder aufnehmen';

  @override
  String get accountBrowseByCategory => 'Nach Kategorie stöbern';

  @override
  String get accountBrowseByColour => 'Nach Farbe stöbern';

  @override
  String get accountBuyPremium => 'Premium kaufen';

  @override
  String get accountCacheCleared => 'Cache geleert.';

  @override
  String accountCacheClearedBytes(String size) {
    return '$size geleert.';
  }

  @override
  String accountCachedImageSize(String size) {
    return '$size an zwischengespeicherten Bildern';
  }

  @override
  String get accountCancel => 'Abbrechen';

  @override
  String get accountCannotGiftThisAccount => 'Du kannst diesem Konto kein Geschenk senden.';

  @override
  String accountCategorySemanticLabel(String name) {
    return 'Kategorie, $name';
  }

  @override
  String get accountChangeAutomatically => 'Automatisch ändern';

  @override
  String get accountChangeCoverPhoto => 'Titelbild ändern';

  @override
  String get accountChangeOrCancelStore => 'Im Store ändern oder kündigen';

  @override
  String get accountChangePhoto => 'Foto ändern';

  @override
  String get accountChangeWallpaperOnTimer => 'Hintergrundbild nach Zeitplan wechseln';

  @override
  String get accountCheckConnectionTryAgain => 'Überprüfe deine Verbindung und versuche es erneut.';

  @override
  String get accountClear => 'Leeren';

  @override
  String get accountClearAllDownloads => 'Alle Downloads löschen';

  @override
  String get accountClearAllFavouritesQuestion => 'Alle Favoriten entfernen?';

  @override
  String get accountClearCache => 'Cache leeren';

  @override
  String get accountClearCacheConfirmMessage =>
      'Zwischengespeicherte Bilder werden entfernt. Bei Bedarf werden sie erneut geladen.';

  @override
  String accountClearCacheConfirmSizeMessage(String size) {
    return '$size an zwischengespeicherten Bildern werden entfernt. Bei Bedarf werden sie erneut geladen.';
  }

  @override
  String get accountClearCacheQuestion => 'Cache leeren?';

  @override
  String get accountClearCacheTitle => 'Cache leeren';

  @override
  String get accountClearCachedImages => 'Lokal zwischengespeicherte Bilder löschen';

  @override
  String get accountClearColour => 'Farbe zurücksetzen';

  @override
  String get accountClearDepthEffect => 'Tiefeneffekt zurücksetzen';

  @override
  String get accountClearSpatialScene => 'Räumlich zurücksetzen';

  @override
  String get accountClearFavouriteWallpapers => 'Favorisierte Hintergrundbilder entfernen';

  @override
  String get accountClearFavourites => 'Favoriten entfernen';

  @override
  String accountClearFavouritesCountMessage(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString favorisierte Hintergrundbilder werden',
      one: '1 favorisiertes Hintergrundbild wird',
    );
    return '$_temp0 aus deinem Konto entfernt. Das kann nicht rückgängig gemacht werden.';
  }

  @override
  String get accountClearFavouritesMessage =>
      'Alle deine favorisierten Hintergrundbilder werden aus deinem Konto entfernt. Das kann nicht rückgängig gemacht werden.';

  @override
  String get accountClearLearnedTaste => 'Erlernte Vorlieben löschen';

  @override
  String accountClearLearnedTasteCountMessage(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Vorlieben',
      one: '1 Vorliebe',
    );
    return 'Prism vergisst $_temp0, die aus den von dir angesehenen und gespeicherten Inhalten gelernt wurden. Dein Feed richtet sich dann wieder nach deinen ausgewählten Interessen. Das kann nicht rückgängig gemacht werden.';
  }

  @override
  String get accountClearLearnedTasteQuestion => 'Erlernte Vorlieben löschen?';

  @override
  String get accountClearSearch => 'Suche löschen';

  @override
  String get accountColour => 'Farbe';

  @override
  String accountCommitCount(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Commits',
      one: '1 Commit',
      zero: 'Keine Commits',
    );
    return '$_temp0';
  }

  @override
  String get accountCompleteProfile => 'Profil vervollständigen';

  @override
  String get accountCompleteYourProfile => 'Vervollständige dein Profil';

  @override
  String get accountConnectionTryAgain => 'Überprüfe deine Verbindung und versuche es erneut.';

  @override
  String get accountContent => 'Inhalt';

  @override
  String get accountContributor => 'Mitwirkende Person';

  @override
  String accountContributorCommitCount(String login, int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Commits',
      one: '1 Commit',
      zero: 'keine Commits',
    );
    return '$login, $_temp0';
  }

  @override
  String get accountCopy => 'Kopieren';

  @override
  String get accountCopyLink => 'Link kopieren';

  @override
  String get accountCouldNotBuildReport => 'Der Bericht konnte nicht erstellt werden. Versuche es erneut.';

  @override
  String get accountCouldNotClearFavourites =>
      'Favorisierte Hintergrundbilder konnten nicht entfernt werden. Versuche es erneut.';

  @override
  String get accountCouldNotClearLearnedTaste =>
      'Erlernte Vorlieben konnten nicht gelöscht werden. Versuche es erneut.';

  @override
  String get accountCouldNotCreateLink => 'Der Link konnte nicht erstellt werden. Versuche es erneut.';

  @override
  String get accountCouldNotDeleteDownloads => 'Downloads konnten nicht gelöscht werden. Versuche es erneut.';

  @override
  String accountCouldNotFollowPerson(String name) {
    return 'Du konntest $name nicht folgen. Versuche es erneut.';
  }

  @override
  String get accountRelationLoadMoreFailed => 'Weitere konnten nicht geladen werden. Überprüfe deine Verbindung.';

  @override
  String get accountRelationLoadingMore => 'Weitere Personen werden geladen';

  @override
  String get accountCouldNotLoadFollowers => 'Follower konnten nicht geladen werden.';

  @override
  String get accountCouldNotLoadFollowing => 'Konten, denen du folgst, konnten nicht geladen werden.';

  @override
  String get accountCouldNotLoadTeam => 'Das Team konnte nicht geladen werden.';

  @override
  String get accountCouldNotLoadThisProfile => 'Dieses Profil konnte nicht geladen werden.';

  @override
  String get accountCouldNotLoadTrending => 'Trends konnten nicht geladen werden.';

  @override
  String get accountCouldNotLoadWallpapers => 'Hintergrundbilder konnten nicht geladen werden.';

  @override
  String accountCouldNotOpenAddress(String address) {
    return '$address konnte nicht geöffnet werden.';
  }

  @override
  String get accountCouldNotOpenLink => 'Der Link konnte nicht geöffnet werden. Versuche es erneut.';

  @override
  String get accountCouldNotOpenStore => 'Der Store konnte nicht geöffnet werden. Versuche es erneut.';

  @override
  String get accountCouldNotOpenThisLink => 'Dieser Link konnte nicht geöffnet werden.';

  @override
  String get accountCouldNotRefreshSearch =>
      'Die Suche konnte nicht aktualisiert werden. Ziehe zum erneuten Laden nach unten.';

  @override
  String get accountCouldNotRemoveSavedOffline =>
      'Offline gespeicherte Hintergrundbilder konnten nicht entfernt werden. Versuche es erneut.';

  @override
  String get accountCouldNotRestorePurchases => 'Käufe konnten nicht wiederhergestellt werden. Versuche es erneut.';

  @override
  String get accountCouldNotSearchCreators => 'Kreative konnten nicht gesucht werden.';

  @override
  String get accountCouldNotSearchRightNow => 'Die Suche ist gerade nicht möglich.';

  @override
  String get accountCouldNotSendGift => 'Das Geschenk konnte nicht gesendet werden. Versuche es erneut.';

  @override
  String get accountCouldNotShareReport => 'Der Bericht konnte nicht geteilt werden. Versuche es erneut.';

  @override
  String accountCouldNotUnfollowPerson(String name) {
    return 'Du konntest $name nicht entfolgen. Versuche es erneut.';
  }

  @override
  String get accountCreatorFallback => 'Prism-Creator';

  @override
  String get accountCreatorSearchEmptyBody => 'Prüfe die Schreibweise oder versuche einen anderen Namen.';

  @override
  String get accountCurrentSignedInAccountRequired => 'Bitte wähle das Konto aus, mit dem du gerade angemeldet bist.';

  @override
  String get accountDataSaver => 'Datensparmodus';

  @override
  String get accountDataSaverDescription =>
      'Spart mobile Daten. Hintergrundbilder werden als Vorschaubilder geöffnet, Feeds nicht vorab geladen und Karussells nicht automatisch abgespielt.';

  @override
  String get accountDatabaseUsageStats => 'Datenbanknutzung und Statistiken';

  @override
  String get accountDebugPanel => 'Debug-Bereich';

  @override
  String get accountDefaultActionForSet => 'Standardaktion für „Festlegen“';

  @override
  String get accountDeleteAccount => 'Konto löschen';

  @override
  String get accountDeleteAccountConfirmation =>
      'Dadurch wird dein Konto dauerhaft gelöscht, deine persönlichen Daten werden entfernt und du wirst abgemeldet.\n\nDeine hochgeladenen Hintergrundbilder bleiben als „Gelöschtes Konto“ sichtbar.\n\nDiese Aktion kann nicht rückgängig gemacht werden.';

  @override
  String get accountDeleteAccountReauthNote => 'Als Nächstes bestätigst du deine Identität mit Google oder Apple.';

  @override
  String get accountDeleteAll => 'Alles löschen';

  @override
  String get accountDeleteAllDownloadsQuestion => 'Alle Downloads löschen?';

  @override
  String accountDeleteDownloadsCountMessage(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString heruntergeladene Hintergrundbilder werden',
      one: '1 heruntergeladenes Hintergrundbild wird',
    );
    return '$_temp0 aus „Downloads“ gelöscht. Offline gespeicherte Kopien sind davon nicht betroffen. Das kann nicht rückgängig gemacht werden.';
  }

  @override
  String get accountDeleteDownloadsMessage =>
      'Heruntergeladene Hintergrundbilder werden aus „Downloads“ gelöscht. Offline gespeicherte Kopien sind davon nicht betroffen. Das kann nicht rückgängig gemacht werden.';

  @override
  String get accountDeleteYourAccountQuestion => 'Dein Konto löschen?';

  @override
  String get accountDeletingYourAccount => 'Dein Konto wird gelöscht';

  @override
  String get accountDeletingKeepOpen =>
      'Das kann einige Minuten dauern. Lass Prism geöffnet, bis der Vorgang abgeschlossen ist.';

  @override
  String get accountDeletingKeepUsing => 'Prism weiter nutzen';

  @override
  String get accountDeletionRunning => 'Dein Konto wird noch gelöscht. Lass Prism geöffnet.';

  @override
  String get accountDeletionFailed => 'Dein Konto konnte nicht gelöscht werden. Versuche es erneut.';

  @override
  String get accountDeletionUnconfirmed =>
      'Es konnte nicht bestätigt werden, dass dein Konto gelöscht wurde. Prüfe deine Verbindung und versuche es erneut.';

  @override
  String get accountDeletionDone => 'Dein Konto wurde gelöscht.';

  @override
  String get accountDepthEffect => 'Tiefeneffekt';

  @override
  String get accountDepthEffectClockSemanticLabel => 'Tiefeneffekt, Motiv vor der Uhr';

  @override
  String get accountSpatialScene => 'Räumlich';

  @override
  String get accountSpatialSceneSubtitle => 'Walls mit klarer 3D-Tiefe';

  @override
  String get accountSpatialSceneSemanticLabel => 'Räumlich, Walls mit klarer 3D-Tiefe';

  @override
  String get accountDownloadApk => 'APK herunterladen';

  @override
  String accountDownloadedWallpaperCount(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString heruntergeladene Hintergrundbilder; offline gespeicherte Kopien bleiben erhalten',
      one: '1 heruntergeladenes Hintergrundbild; offline gespeicherte Kopien bleiben erhalten',
      zero: 'Keine heruntergeladenen Hintergrundbilder; offline gespeicherte Kopien bleiben erhalten',
    );
    return '$_temp0';
  }

  @override
  String get accountDownloadsDeleted => 'Alle Downloads gelöscht.';

  @override
  String get accountEarnCoins => 'Coins verdienen';

  @override
  String accountEarnProfileCompletionCoins(int coins) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    return 'Verdiene $coinsString Coins, wenn du dein Profil vervollständigst';
  }

  @override
  String get accountEditCover => 'Titelbild bearbeiten';

  @override
  String get accountEditProfile => 'Profil bearbeiten';

  @override
  String get accountExportFavourites => 'Favoriten exportieren';

  @override
  String get accountFavouritesCleared => 'Alle favorisierten Hintergrundbilder entfernt.';

  @override
  String get accountFeedback => 'Feedback';

  @override
  String get accountFeedbackSubject => 'Prism-Feedback';

  @override
  String get accountFields => 'Felder';

  @override
  String get accountFindCreators => 'Kreative finden';

  @override
  String get accountFinishYourProfile => 'Vervollständige dein Profil';

  @override
  String get accountFirestoreTelemetry => 'Firestore-Telemetrie';

  @override
  String get accountFollow => 'Folgen';

  @override
  String accountFollowPerson(String name) {
    return '$name folgen';
  }

  @override
  String accountFollowedPerson(String name) {
    return 'Du folgst jetzt $name!';
  }

  @override
  String get accountFollowers => 'Follower';

  @override
  String accountFollowersCount(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Follower',
      one: '1 Follower',
      zero: 'Keine Follower',
    );
    return '$_temp0';
  }

  @override
  String accountFollowersCountLabel(String compactCount) {
    return '$compactCount Follower';
  }

  @override
  String get accountFollowersEmptyMessage => 'Hier erscheinen die Personen, die diesem Konto folgen.';

  @override
  String get accountFollowing => 'Folge ich';

  @override
  String accountFollowingCountLabel(String compactCount) {
    return '$compactCount gefolgt';
  }

  @override
  String get accountFollowingEmptyMessage => 'Hier erscheinen die Konten, denen du von hier aus folgst.';

  @override
  String get accountForgetFeedLearned => 'Vergiss, was dein Feed über dich gelernt hat';

  @override
  String get accountFromPrism => 'Von Prism';

  @override
  String get accountGiftLimitReached => 'Das Geschenklimit ist vorerst erreicht. Versuche es morgen erneut.';

  @override
  String accountGiftPassMessage(String recipientName, int price) {
    final intl.NumberFormat priceNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String priceString = priceNumberFormat.format(price);

    return '$recipientName erhält 24 Stunden lang alle Premium-Sammlungen. Von Creators verkaufte Walls sind nicht enthalten. Kostet $priceString Coins.';
  }

  @override
  String get accountGiftPassTitle => '24-Stunden-Pro-Pass verschenken';

  @override
  String get accountGiftPassTooltip => '24-h-Pass verschenken';

  @override
  String get accountGiftsOpenAfterSevenDays => 'Geschenke sind verfügbar, sobald dein Konto 7 Tage alt ist.';

  @override
  String accountGiftsOpenOn(String date) {
    return 'Geschenke sind verfügbar, sobald dein Konto 7 Tage alt ist. Bei dir ist das am $date.';
  }

  @override
  String get accountHapticFeedback => 'Haptisches Feedback';

  @override
  String get accountHelp => 'Hilfe';

  @override
  String get accountHomeAndLockScreens => 'Start- und Sperrbildschirm';

  @override
  String get accountHomeScreen => 'Startbildschirm';

  @override
  String get accountHaveInvite => 'Ich habe eine Einladung';

  @override
  String get accountInviteFriends => 'Freunde einladen';

  @override
  String get accountInviteLinkCouldNotCreate => 'Dein Einladungslink konnte nicht erstellt werden.';

  @override
  String accountInviteLimits(int perDay, int total) {
    final intl.NumberFormat perDayNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String perDayString = perDayNumberFormat.format(perDay);
    final intl.NumberFormat totalNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return 'Zählt für Freunde, die neu bei Prism sind. Bis zu $perDayString pro Tag und $totalString insgesamt.';
  }

  @override
  String get accountInvitePasteEmpty => 'Kopiere zuerst den Einladungslink und tippe dann noch einmal hier.';

  @override
  String accountInviteRewardHeadline(int coins) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    return 'Verschenke $coinsString, erhalte $coinsString';
  }

  @override
  String accountInviteRewardMessage(int coins) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    return 'Dein Freund erhält $coinsString Coins, wenn er beitritt. Du erhältst ebenfalls $coinsString.';
  }

  @override
  String get accountInviteShareFailed => 'Die Einladung kann gerade nicht geteilt werden.';

  @override
  String accountIosSharePitch(String url) {
    return 'Entdecke die Personalisierung deines Smartphones neu! Sieh dir Prism an –\n$url';
  }

  @override
  String get accountLater => 'Später';

  @override
  String get accountLatest => 'Neueste';

  @override
  String get accountLearnedTasteCleared => 'Erlernte Vorlieben gelöscht.';

  @override
  String get accountLibrary => 'Mediathek';

  @override
  String get accountLightDarkAccentColour => 'Hell, dunkel und Akzentfarbe';

  @override
  String get accountLink => 'Link';

  @override
  String get accountLinkCopied => 'Link kopiert';

  @override
  String get accountLinkType => 'Linktyp';

  @override
  String get accountLinkTypeBehance => 'Behance';

  @override
  String get accountLinkTypeBioLink => 'bio.link';

  @override
  String get accountLinkTypeBuyMeACoffee => 'Buy Me a Coffee';

  @override
  String get accountLinkTypeCustom => 'Benutzerdefinierter Link';

  @override
  String get accountLinkTypeDeviantArt => 'DeviantArt';

  @override
  String get accountLinkTypeDribbble => 'Dribbble';

  @override
  String get accountLinkTypeEmail => 'E-Mail';

  @override
  String get accountLinkTypeGithub => 'GitHub';

  @override
  String get accountLinkTypeGitlab => 'GitLab';

  @override
  String get accountLinkTypeInstagram => 'Instagram';

  @override
  String get accountLinkTypeLinkedin => 'LinkedIn';

  @override
  String get accountLinkTypeLinktree => 'Linktree';

  @override
  String get accountLinkTypeMedium => 'Medium';

  @override
  String get accountLinkTypePatreon => 'Patreon';

  @override
  String get accountLinkTypePaypal => 'PayPal';

  @override
  String get accountLinkTypeReddit => 'Reddit';

  @override
  String accountLinkTypeSemanticLabel(String name) {
    return 'Linktyp, $name';
  }

  @override
  String get accountLinkTypeSpotify => 'Spotify';

  @override
  String get accountLinkTypeTelegram => 'Telegram';

  @override
  String get accountLinkTypeTrello => 'Trello';

  @override
  String get accountLinkTypeTwitch => 'Twitch';

  @override
  String get accountLinkTypeTwitter => 'Twitter';

  @override
  String get accountLinkTypeUnsplash => 'Unsplash';

  @override
  String get accountLinkTypeYoutube => 'YouTube';

  @override
  String get accountLiveWallpapers => 'Live-Hintergrundbilder';

  @override
  String get accountLoadingTeam => 'Team wird geladen';

  @override
  String get accountLockScreen => 'Sperrbildschirm';

  @override
  String get accountLogOut => 'Abmelden';

  @override
  String get accountLogOutOfPrismQuestion => 'Von Prism abmelden?';

  @override
  String get accountLogOutQuestion => 'Abmelden?';

  @override
  String get accountLogoutConfirmation =>
      'Beim Abmelden werden der Verlauf und die auf diesem Gerät erlernten Vorlieben gelöscht. Favoriten, Coins und Profil bleiben mit deinem Konto verknüpft.';

  @override
  String get accountLogoutFailed => 'Abmeldung fehlgeschlagen. Versuche es erneut.';

  @override
  String get accountLogsNetworkToolsStorage => 'Protokolle, Netzwerk, Tools und Speicher';

  @override
  String get accountMadeWithLoveInIndia => 'Mit ❤ in Indien und Flutter entwickelt!';

  @override
  String get accountManageBlockedPeople => 'Blockierte Personen verwalten';

  @override
  String get accountManageSubscription => 'Abonnement verwalten';

  @override
  String get accountMenu => 'Menü';

  @override
  String get accountMinResolution => 'Mindestauflösung';

  @override
  String get accountMoreLinks => 'Weitere Links';

  @override
  String get accountMoreOptions => 'Weitere Optionen';

  @override
  String get accountMovingGradientsMotionVideo => 'Bewegte Farbverläufe, Animationen und Videos';

  @override
  String get accountMyAccent => 'Meine Akzentfarbe';

  @override
  String get accountNoBlockedAccounts => 'Keine blockierten Konten';

  @override
  String get accountNoContributors => 'Noch keine Mitwirkenden vorhanden.';

  @override
  String get accountNoCreatorsFound => 'Keine Kreativen gefunden';

  @override
  String get accountNoDownloadsToRemove => 'Du hast keine Downloads zu entfernen.';

  @override
  String get accountNoFollowersYet => 'Noch keine Follower';

  @override
  String get accountNoPurchasesToRestore =>
      'Keine Käufe für diese Anmeldung. Wenn du Pro schon gekauft hast, melde dich mit dem Konto von damals an.';

  @override
  String get accountPurchaseOnOtherSignIn =>
      'Dieser Kauf gehört zu einem anderen Prism-Konto. Melde dich mit dem Konto an, mit dem du gekauft hast.';

  @override
  String get accountNoResults => 'Keine Ergebnisse';

  @override
  String accountNoWallpapersForFilters(String filters) {
    return 'Keine $filters-Hintergrundbilder gefunden';
  }

  @override
  String accountNoWallpapersForQueryWithFilters(String query) {
    return 'Keine Hintergrundbilder für $query mit den ausgewählten Filtern gefunden.';
  }

  @override
  String get accountNoWallpapersFound => 'Keine Hintergrundbilder gefunden';

  @override
  String accountNoWallpapersFoundForQuery(String query) {
    return 'Keine Hintergrundbilder für $query gefunden';
  }

  @override
  String get accountNoWallpapersYet => 'Noch keine Hintergrundbilder';

  @override
  String accountNobodyMatchesUsername(String query) {
    return 'Niemand entspricht „$query“. Versuche einen anderen Nutzernamen.';
  }

  @override
  String get accountNotEnoughCoinsEarnInRewards => 'Nicht genug Coins. Verdiene Coins bei „Belohnungen“.';

  @override
  String get accountNotFollowingAnyoneYet => 'Du folgst noch niemandem';

  @override
  String get accountNotSynced => 'Nicht synchronisiert';

  @override
  String get accountNothingLearnedYet => 'Prism hat noch nichts gelernt.';

  @override
  String get accountNotificationPreferences => 'Benachrichtigungseinstellungen';

  @override
  String get accountNotificationTypes => 'Hintergrundbild des Tages, Follower, Beiträge und mehr';

  @override
  String get accountNotifications => 'Benachrichtigungen';

  @override
  String get accountOpenYourProfile => 'Dein Profil öffnen';

  @override
  String get accountOpeningProfileEditor => 'Profilbearbeitung wird geöffnet';

  @override
  String get accountOpens => 'Öffnungen';

  @override
  String get accountOtherContributors => 'Weitere Mitwirkende';

  @override
  String accountPassSentToPerson(String name) {
    return 'Pass an $name gesendet.';
  }

  @override
  String accountPersonAlreadyHasPro(String name) {
    return '$name hat bereits Pro.';
  }

  @override
  String get accountPersonalise => 'Personalisieren';

  @override
  String get accountPortraitOnly => 'Nur Hochformat';

  @override
  String get accountPremiumBenefitsActive =>
      'Du hast Zugriff auf alle Premium-Hintergrundbilder, kostenlose Downloads und kostenlose Filter.';

  @override
  String get accountPremiumBenefitsInactive =>
      'Schalte Premium-Hintergrundbilder, kostenlose Downloads und kostenlose Filter frei.';

  @override
  String get accountPreview => 'Vorschau';

  @override
  String get accountPrismListPrivacySubtitle => 'So geht Prism mit deinen Daten um';

  @override
  String get accountPrismPro => 'Prism Pro';

  @override
  String get accountPrivacyAction => 'Datenschutzerklärung';

  @override
  String get accountPrivacyAndData => 'Datenschutz und Daten';

  @override
  String get accountPrivacyPolicy => 'Datenschutzerklärung';

  @override
  String get accountProBadge => 'Pro';

  @override
  String get accountProWallpaperSemantics => 'Pro-Hintergrundbild';

  @override
  String get accountProblemReportSharePrompt =>
      'Beschreibe bitte, was schiefgelaufen ist. Die Berichtdatei enthält die Details.';

  @override
  String get accountProblemReportShareSubject => 'Prism-Fehlerbericht';

  @override
  String get accountProfile => 'Profil';

  @override
  String get accountProfileNotAvailable => 'Profil nicht verfügbar';

  @override
  String get accountProfileNotAvailableBody =>
      'Diese Person verwendet keine aktuelle Version von Prism. Daher kann ihr Profil nicht angezeigt werden.';

  @override
  String accountProfileNudgeMessage(int percent, int coins) {
    final intl.NumberFormat percentNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String percentString = percentNumberFormat.format(percent);
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    return 'Dein Profil ist zu $percentString% vollständig. Vervollständige es und verdiene $coinsString Prism Coins.';
  }

  @override
  String accountProfilePercentComplete(int percent) {
    final intl.NumberFormat percentNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String percentString = percentNumberFormat.format(percent);

    return 'Profil zu $percentString% vollständig';
  }

  @override
  String accountProfilePersonSemantics(String name, String username) {
    return '$name, @$username';
  }

  @override
  String get accountProfiles => 'Profile';

  @override
  String get accountPurchases => 'Käufe';

  @override
  String get accountPurchasesRestored => 'Käufe wiederhergestellt.';

  @override
  String get accountPurchasesRestoredPending =>
      'Käufe wiederhergestellt. Es kann eine Minute dauern, bis Pro freigeschaltet wird.';

  @override
  String get accountQuickTiles => 'Schnelleinstellungen';

  @override
  String get accountRateApp => 'Bewerten';

  @override
  String get accountRecentSearches => 'Letzte Suchanfragen';

  @override
  String get accountRelevance => 'Relevanz';

  @override
  String get accountRemoveAllFavouriteWallpapers => 'Alle favorisierten Hintergrundbilder entfernen';

  @override
  String get accountRemoveCoverPhoto => 'Titelbild entfernen';

  @override
  String get accountRemoveFilesDownloadsOfflineStay =>
      'Dateien aus „Downloads“ entfernen; offline gespeicherte Kopien bleiben erhalten';

  @override
  String get accountRemoveLink => 'Link entfernen';

  @override
  String get accountRemovePhoto => 'Foto entfernen';

  @override
  String get accountRemoveSavedOffline => 'Offline gespeicherte Inhalte entfernen';

  @override
  String accountRemoveSavedOfflineCountMessage(String size) {
    return '$size der offline gespeicherten Originale werden entfernt. Downloads, Entwürfe und Katalogdaten bleiben unverändert.';
  }

  @override
  String get accountRemoveSavedOfflineMessage =>
      'Offline gespeicherte Originale von diesem Gerät entfernen. Downloads, Entwürfe und Katalogdaten bleiben unverändert.';

  @override
  String get accountRemoveSavedOfflineQuestion => 'Offline gespeicherte Hintergrundbilder entfernen?';

  @override
  String get accountReportAProblem => 'Problem melden';

  @override
  String get accountReportProblemSubtitle => 'Sende einen Fehlerbericht an das Prism-Team';

  @override
  String get accountReportUser => 'Person melden';

  @override
  String get accountResetFilters => 'Filter zurücksetzen';

  @override
  String get accountResolution1080 => '1080p';

  @override
  String get accountResolution1440 => '1440p';

  @override
  String get accountResolution4k => '4K';

  @override
  String get accountRestorePurchases => 'Käufe wiederherstellen';

  @override
  String get accountRestoringPurchases => 'Käufe werden wiederhergestellt…';

  @override
  String get accountRetry => 'Erneut versuchen';

  @override
  String get accountReviewOrChangeAdConsent => 'Deine Werbeeinwilligung ansehen oder ändern';

  @override
  String get accountReviewStatus => 'Prüfstatus';

  @override
  String get accountReviewSubmittedContent => 'Eingereichte Inhalte prüfen';

  @override
  String get accountSaveFavouritesAsFile => 'Kopie deiner Favoriten als Datei speichern';

  @override
  String get accountSavedOffline => 'Offline gespeichert';

  @override
  String get accountSavedOfflineRemoved => 'Offline gespeicherte Hintergrundbilder entfernt.';

  @override
  String accountSavedOfflineStorageUnavailable(int limit) {
    final intl.NumberFormat limitNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String limitString = limitNumberFormat.format(limit);

    return 'Speicher nicht verfügbar · Limit: $limitString MiB';
  }

  @override
  String accountSavedOfflineStorageUsed(String size, int limit) {
    final intl.NumberFormat limitNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String limitString = limitNumberFormat.format(limit);

    return '$size belegt · Limit: $limitString MiB';
  }

  @override
  String get accountSavedOnThisDevice => 'Auf diesem Gerät gespeichert';

  @override
  String get accountSearch => 'Suchen';

  @override
  String get accountSearchByUsername => 'Nach Nutzername suchen';

  @override
  String get accountSearchCreators => 'Kreative suchen';

  @override
  String get accountSearchCreatorsByName => 'Kreative nach Namen suchen';

  @override
  String get accountSearchFilters => 'Filter';

  @override
  String get accountSearchPrismUsersByName => 'Prism-Nutzer nach Namen suchen';

  @override
  String get accountSearchWallpapers => 'Hintergrundbilder suchen';

  @override
  String get accountSeeChangelog => 'Änderungsprotokoll ansehen';

  @override
  String get accountSendGift => 'Geschenk senden';

  @override
  String get accountSendProfileLink => 'Link zu deinem Prism-Profil senden';

  @override
  String get accountSetUpQuickTiles => 'Schnelleinstellungen einrichten';

  @override
  String get accountSetUsername => 'Nutzernamen festlegen';

  @override
  String get accountSettings => 'Einstellungen';

  @override
  String get accountShareInvite => 'Einladung teilen';

  @override
  String get accountSharePrism => 'Prism teilen';

  @override
  String get accountSharePrismFriendSubtitle => 'Einem Freund einen Link senden';

  @override
  String get accountShareProfile => 'Profil teilen';

  @override
  String get accountShareProfileLinkFailed => 'Der Link konnte nicht erstellt werden. Versuche es erneut.';

  @override
  String get accountShareYourProfile => 'Teile dein Profil';

  @override
  String get accountShop => 'Shop';

  @override
  String get accountShowAnimeWallpapers => 'Anime-Hintergrundbilder anzeigen';

  @override
  String get accountShowSketchyWallpapers => 'Freizügige Hintergrundbilder anzeigen';

  @override
  String get accountSignIn => 'Anmelden';

  @override
  String get accountSignInAgainToDelete =>
      'Melde dich bitte ab und wieder an. Versuche anschließend erneut, dein Konto zu löschen.';

  @override
  String get accountSignInBenefits => 'Melde dich an, damit deine Favoriten, Coins und dein Profil erhalten bleiben.';

  @override
  String get accountSignInForInviteLink => 'Melde dich an, um deinen Einladungslink zu erhalten.';

  @override
  String get accountSignInToPrism => 'Bei Prism anmelden';

  @override
  String get accountSocialGithub => 'GitHub';

  @override
  String get accountSocialInstagram => 'Instagram';

  @override
  String get accountSocialTelegram => 'Telegram';

  @override
  String get accountSocialTwitter => 'Twitter';

  @override
  String get accountSomethingWentWrongTryAgain => 'Etwas ist schiefgelaufen. Versuche es erneut.';

  @override
  String get accountSort => 'Sortieren';

  @override
  String get accountStorage => 'Speicher';

  @override
  String accountStorageSizeBytes(String size) {
    return '$size B';
  }

  @override
  String accountStorageSizeGigabytes(String size) {
    return '$size GB';
  }

  @override
  String accountStorageSizeKilobytes(String size) {
    return '$size KB';
  }

  @override
  String accountStorageSizeMegabytes(String size) {
    return '$size MB';
  }

  @override
  String get accountSubjectCanSitInFrontOfClock => 'Motiv kann vor der Uhr liegen';

  @override
  String get accountSubjectInFrontOfClock => 'Motiv vor der Uhr';

  @override
  String get accountTerms => 'Bedingungen';

  @override
  String get accountTermsAction => 'Nutzungsbedingungen';

  @override
  String accountTermsAgreementSemanticLabel(String terms, String privacy) {
    return 'Wenn du fortfährst, stimmst du $terms und $privacy zu';
  }

  @override
  String get accountTermsOfUse => 'Nutzungsbedingungen';

  @override
  String get accountTheTeam => 'Das Team';

  @override
  String get accountThemes => 'Designs';

  @override
  String get accountThemesIconsFrames => 'Designs, Symbole, Rahmen';

  @override
  String get accountThisUser => 'diese Person';

  @override
  String get accountTop => 'Top';

  @override
  String get accountTrackSubmittedWallpapers => 'Verfolge deine eingereichten Hintergrundbilder';

  @override
  String get accountTrendingNow => 'Gerade im Trend';

  @override
  String get accountTryAgain => 'Erneut versuchen';

  @override
  String get accountTryFewerFilters => 'Versuche es mit weniger Filtern.';

  @override
  String get accountTryShorterOrDifferentWord => 'Versuche ein kürzeres oder anderes Wort.';

  @override
  String get accountUnblock => 'Blockierung aufheben';

  @override
  String get accountUnblockUserMessage => 'Ihre Beiträge erscheinen wieder in deinem Feed.';

  @override
  String accountUnblockUserTitle(String name) {
    return 'Blockierung für $name aufheben?';
  }

  @override
  String get accountUnfollow => 'Entfolgen';

  @override
  String accountUnfollowPerson(String name) {
    return '$name entfolgen';
  }

  @override
  String accountUnfollowedPerson(String name) {
    return 'Du folgst $name nicht mehr!';
  }

  @override
  String get accountUnlimitedUploadsFilters => 'Unbegrenzte Uploads und Filter';

  @override
  String get accountUploadFirstWallpaper => 'Lade dein erstes Hintergrundbild hoch, um deine Galerie zu starten.';

  @override
  String get accountUseShortcutsAutomation => 'Eine Kurzbefehle-Automation verwenden';

  @override
  String accountUserBlocked(String name) {
    return '$name blockiert';
  }

  @override
  String get accountUserUnblocked => 'Blockierung aufgehoben';

  @override
  String accountVersionLabel(String version) {
    return 'Version $version';
  }

  @override
  String get accountVibrateOnTapsAndActions => 'Bei Tippen und Aktionen vibrieren';

  @override
  String get accountWaitingToSync => 'Warten auf Synchronisierung';

  @override
  String get accountWallpaperHistory => 'Verlauf der Hintergrundbilder';

  @override
  String get accountWallpaperManagerTagline => 'Ein vielseitiger Manager für Hintergrundbilder.';

  @override
  String get accountWallpaperSourceNames => 'Prism verwendet Wallhaven und Pexels für Hintergrundbilder.';

  @override
  String get accountWallpaperSources => 'Quellen für Hintergrundbilder';

  @override
  String get accountWallpaperSourcesMessage => 'Prism nutzt diese Dienste, um dir Hintergrundbilder bereitzustellen.';

  @override
  String get accountWallpapersSetBefore => 'Früher festgelegte Hintergrundbilder';

  @override
  String get accountWhatsNew => 'Neuigkeiten';

  @override
  String get accountWhatsNewAction => 'Neuigkeiten';

  @override
  String get accountWriteBio => 'Biografie schreiben';

  @override
  String accountYouBlockedUser(String name) {
    return 'Du hast $name blockiert';
  }

  @override
  String get accountYourContent => 'Deine Inhalte';

  @override
  String get accountYourProfile => 'dein Profil';

  @override
  String get actionCancel => 'Abbrechen';

  @override
  String get actionClose => 'Schließen';

  @override
  String get actionDone => 'Fertig';

  @override
  String get actionRetry => 'Erneut versuchen';

  @override
  String adminReleaseApproved(String when) {
    return 'Freigegeben. Veröffentlicht $when';
  }

  @override
  String adminReleaseRequested(String when) {
    return 'Wunschtermin des Creators: $when';
  }

  @override
  String get adminAllCaughtUp => 'Alles erledigt';

  @override
  String get adminAllUsers => 'Alle Nutzer';

  @override
  String get adminAnnouncementInbox => 'Ankündigung (Posteingang)';

  @override
  String get adminAnonymous => 'Anonym';

  @override
  String get adminApprovalFailed => 'Freigabe fehlgeschlagen. Prüfe deine Verbindung und versuche es erneut.';

  @override
  String get adminApprove => 'Freigeben';

  @override
  String get adminApproved => 'Freigegeben';

  @override
  String get adminBackToReviewList => 'Zurück zur Prüfliste';

  @override
  String get adminBatchActionFailed => 'Diese Prüfaktion konnte nicht abgeschlossen werden. Versuch es erneut.';

  @override
  String get adminBatchComplete => 'Stapel abgeschlossen';

  @override
  String get adminBodyLabel => 'Text';

  @override
  String get adminBodyRequired => 'Der Text ist erforderlich';

  @override
  String get adminBy => 'Von';

  @override
  String get adminByCollection => 'Nach Sammlung';

  @override
  String get adminByOperation => 'Nach Vorgang';

  @override
  String get adminBySourceTop15 => 'Nach Quelle (Top 15)';

  @override
  String get adminCancel => 'Abbrechen';

  @override
  String get adminChangeDepthEffect => 'Tiefeneffekt ändern';

  @override
  String get adminCheckConnectionRetry => 'Prüfe deine Verbindung und versuche es erneut.';

  @override
  String get adminClose => 'Schließen';

  @override
  String adminContentTypeReport(String type) {
    return '$type-Meldung';
  }

  @override
  String get adminCopyAllData => 'Alle Daten kopieren';

  @override
  String get adminCouldNotLoadWallpaper => 'Hintergrundbild konnte nicht geladen werden';

  @override
  String get adminCreatorWillSeeFeedback => 'Der Creator sieht dieses Feedback.';

  @override
  String get adminDepth => 'Tiefe';

  @override
  String adminDepthTier(String tier) {
    return 'Tiefe: $tier';
  }

  @override
  String get adminDepthTierAuto => 'Automatisch';

  @override
  String get adminDepthTierMenu => 'Menü';

  @override
  String get adminDepthTierNone => 'Keine';

  @override
  String get adminDepthTierNotChecked => 'Nicht geprüft';

  @override
  String get adminDrop => 'Drop';

  @override
  String get adminEmail => 'E-Mail';

  @override
  String get adminEmailExample => 'user@example.com';

  @override
  String get adminEmailRequired => 'E-Mail ist erforderlich';

  @override
  String get adminEstimatedDocumentReads => 'Geschätzte Dokumentaufrufe';

  @override
  String get adminEstimatedDocumentWrites => 'Geschätzte Dokumentänderungen';

  @override
  String adminFactLabel(String label, String value) {
    return '$label: $value';
  }

  @override
  String get adminFirestoreTelemetry => 'Firestore-Telemetrie';

  @override
  String get adminFollowersScreen => 'Follower-Ansicht';

  @override
  String get adminFreeUsers => 'Kostenlose Nutzer';

  @override
  String get adminGeneral => 'Allgemein';

  @override
  String get adminImageUrlOptional => 'Bild-URL (optional)';

  @override
  String get adminKeepWallpaper => 'Hintergrundbild behalten';

  @override
  String get adminLast14Days => 'Letzte 14 Tage';

  @override
  String get adminList => 'Liste';

  @override
  String get adminLoadNextBatch => 'Nächsten Stapel laden';

  @override
  String get adminLoadingNotificationCounts => 'Benachrichtigungszahlen werden geladen.';

  @override
  String get adminMarkReviewed => 'Als geprüft markieren';

  @override
  String get adminMarkReviewedFailed => 'Die Meldung konnte nicht als geprüft markiert werden. Versuch es erneut.';

  @override
  String get adminMarkedReviewed => 'Als geprüft markiert';

  @override
  String adminModerationDuplicate(int percent) {
    return 'Sieht aus wie ein Prism-Hintergrund · $percent%';
  }

  @override
  String get adminModerationHint => 'Das sind nur Hinweise. Prüf es, bevor du ablehnst.';

  @override
  String adminModerationLogo(String logo) {
    return 'Logo: $logo';
  }

  @override
  String get adminModerationLogos => 'Logos';

  @override
  String get adminModerationOpenFailed => 'Die Seite konnte nicht geöffnet werden.';

  @override
  String adminModerationOpenPage(String host) {
    return '$host öffnen';
  }

  @override
  String get adminModerationSignals => 'Prüfhinweise';

  @override
  String get adminModerationSimilarWall => 'Ähnlicher Prism-Hintergrund';

  @override
  String adminModerationSimilarity(int percent) {
    return '$percent% ähnlich';
  }

  @override
  String adminModerationText(String words) {
    return 'Text: $words';
  }

  @override
  String get adminModerationTextInImage => 'Text im Bild';

  @override
  String adminModerationUnsafe(String categories) {
    return 'Nicht sicher: $categories';
  }

  @override
  String get adminModerationUnsafeCategories => 'Nicht sichere Kategorien';

  @override
  String adminModerationWeb(String host) {
    return 'Gefunden auf $host';
  }

  @override
  String adminModerationWebMore(String host, int more) {
    return 'Gefunden auf $host +$more';
  }

  @override
  String get adminModerationWebPages => 'Im Web gefunden';

  @override
  String get adminNewWallpapersPending => 'Neue Hintergrundbilder erscheinen hier, sobald jemand eines hochlädt.';

  @override
  String get adminNoNotificationCounts => 'Noch keine Benachrichtigungszahlen.';

  @override
  String get adminNoOpenReports => 'Keine offenen Meldungen';

  @override
  String get adminNoReasonGiven => 'Kein Grund angegeben';

  @override
  String get adminNoTelemetryData => 'Keine Telemetriedaten zum Kopieren';

  @override
  String get adminNoTelemetryYet => 'Noch keine Telemetrie';

  @override
  String get adminNoWallpapersPending => 'Keine Hintergrundbilder zur Prüfung.';

  @override
  String get adminNothingToReview => 'Nichts zu prüfen';

  @override
  String get adminNotificationCountExplanation =>
      '„Angenommen“ bedeutet, dass Firebase den Push übernommen hat. Ein Push an das Kontothema und das Gerätetoken zählt doppelt. Das bedeutet nicht, dass er angesehen wurde.';

  @override
  String get adminNotificationCountsLoadError => 'Benachrichtigungszahlen konnten nicht geladen werden.';

  @override
  String get adminNotificationIrreversible =>
      'Diese Benachrichtigung wird an alle in dieser Gruppe gesendet. Du kannst das nicht rückgängig machen.';

  @override
  String get adminNotificationQueueFailed => 'Die Benachrichtigung konnte nicht vorgemerkt werden. Versuch es erneut.';

  @override
  String get adminNotificationQueued => 'Benachrichtigung vorgemerkt. Die Cloud Function sendet sie in Kürze.';

  @override
  String get adminNotifications => 'Benachrichtigungen';

  @override
  String get adminOpenReportsLoadError => 'Offene Meldungen konnten nicht geladen werden.';

  @override
  String get adminOpenWallpaper => 'Hintergrundbild öffnen';

  @override
  String adminOperationCount(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Vorgänge',
      one: '$countString Vorgang',
    );
    return '$_temp0';
  }

  @override
  String get adminPendingWallsLoadError => 'Ausstehende Hintergrundbilder konnten nicht geladen werden.';

  @override
  String get adminPremiumUsers => 'Premium-Nutzer';

  @override
  String adminReadCount(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Lesezugriffe',
      one: '$countString Lesezugriff',
    );
    return '$_temp0';
  }

  @override
  String get adminReasonBlurry => 'Unscharf';

  @override
  String get adminReasonBlurryBody => 'Das Bild ist unscharf oder stark komprimiert. Lade eine schärfere Version hoch.';

  @override
  String get adminReasonCopyright => 'Urheberrecht';

  @override
  String get adminReasonCopyrightBody =>
      'Dieses Bild könnte jemand anderem gehören. Lade nur Hintergrundbilder hoch, die du selbst erstellt hast oder für die du die Rechte besitzt.';

  @override
  String get adminReasonDuplicate => 'Duplikat';

  @override
  String get adminReasonDuplicateBody => 'Dieses Hintergrundbild ist bereits auf Prism vorhanden.';

  @override
  String get adminReasonHint => 'Erkläre, was geändert werden muss';

  @override
  String get adminReasonLabel => 'Grund';

  @override
  String get adminReasonLowResolution => 'Niedrige Auflösung';

  @override
  String get adminReasonLowResolutionBody =>
      'Die Auflösung ist zu niedrig. Lade ein Bild mit mindestens 1080 px an der kurzen Seite hoch.';

  @override
  String get adminReasonNotWallpaper => 'Kein Hintergrundbild';

  @override
  String get adminReasonNotWallpaperBody =>
      'Dieses Bild eignet sich nicht als Handy-Hintergrundbild. Verwende ein Hochformat, das den Bildschirm ausfüllt.';

  @override
  String get adminReasonOther => 'Sonstiges';

  @override
  String get adminReasonWatermark => 'Wasserzeichen';

  @override
  String get adminReasonWatermarkBody =>
      'Das Bild enthält ein Wasserzeichen. Lade eine Version ohne Wasserzeichen hoch.';

  @override
  String get adminRefresh => 'Aktualisieren';

  @override
  String get adminReject => 'Ablehnen';

  @override
  String get adminRejectReasonRequired => 'Gib einen Grund ein, bevor du diesen Eintrag ablehnst.';

  @override
  String get adminRejectSaveFailed =>
      'Diese Entscheidung konnte nicht gespeichert werden. Dein Grund ist noch vorhanden. Versuch es erneut.';

  @override
  String get adminRejectWallpaper => 'Hintergrundbild ablehnen';

  @override
  String get adminRemove => 'Entfernen';

  @override
  String get adminRemoveWallpaper => 'Hintergrundbild entfernen';

  @override
  String get adminRemovedFromNextDrop => 'Aus dem nächsten Drop entfernt';

  @override
  String get adminReportDismissFailed => 'Die Meldung konnte nicht verworfen werden. Versuch es erneut.';

  @override
  String get adminReportDismissedKept => 'Meldung verworfen. Hintergrundbild behalten.';

  @override
  String get adminReported => 'Gemeldet';

  @override
  String get adminReporter => 'Meldende Person';

  @override
  String get adminReports => 'Meldungen';

  @override
  String get adminReserve => 'Reservieren';

  @override
  String get adminReserveForDrop => 'Für Drop reservieren';

  @override
  String get adminReserveUpdateFailed => 'Die Drop-Reservierung konnte nicht aktualisiert werden. Versuch es erneut.';

  @override
  String get adminReservedForNextDrop => 'Für den nächsten Drop reserviert';

  @override
  String get adminRetry => 'Erneut versuchen';

  @override
  String adminReviewProgress(int current, int total) {
    final intl.NumberFormat currentNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String currentString = currentNumberFormat.format(current);
    final intl.NumberFormat totalNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return '$currentString/$totalString';
  }

  @override
  String get adminSendNotification => 'Benachrichtigung senden';

  @override
  String adminSendToAudience(String audience) {
    return 'An $audience senden?';
  }

  @override
  String get adminSkip => 'Überspringen';

  @override
  String get adminSpecificUser => 'Bestimmter Nutzer (E-Mail)';

  @override
  String get adminSwipeInstructions => 'Wische nach rechts zum Freigeben und nach links zum Ablehnen';

  @override
  String get adminSwipeReview => 'Wischprüfung';

  @override
  String get adminTarget => 'Ziel';

  @override
  String get adminTelemetryCopied =>
      'In die Zwischenablage kopiert. Füge den Text zum Analysieren an anderer Stelle ein.';

  @override
  String get adminTelemetryDisabledRelease => 'Telemetrie in Release-Builds deaktiviert';

  @override
  String get adminTelemetryDisabledReleaseBody =>
      'Die Aufzeichnung der Firestore-Telemetrie ist in Release-Builds ausgeschaltet. Verwende einen Debug- oder Profile-Build für Live-Protokolle.';

  @override
  String get adminTelemetryReadError => 'Telemetriedaten konnten nicht gelesen werden';

  @override
  String get adminTitle => 'Admin-Moderation';

  @override
  String get adminTitleLabel => 'Titel';

  @override
  String get adminTitleRequired => 'Titel ist erforderlich';

  @override
  String get adminTotalEvents => 'Ereignisse gesamt';

  @override
  String get adminTryAgain => 'Erneut versuchen';

  @override
  String get adminUndo => 'Rückgängig';

  @override
  String get adminUndoSuccessful => 'Erfolgreich rückgängig gemacht';

  @override
  String get adminUnknown => 'Unbekannt';

  @override
  String get adminUnreserve => 'Reservierung aufheben';

  @override
  String get adminUntitled => 'Ohne Titel';

  @override
  String get adminUploaded => 'Hochgeladen';

  @override
  String get adminUseAppForEvents => 'Verwende die App, um Firestore-Ereignisse zu erzeugen.';

  @override
  String get adminUserEmail => 'E-Mail des Nutzers';

  @override
  String get adminUserReportsShowHere => 'Meldungen von Nutzern erscheinen hier.';

  @override
  String get adminValidEmailRequired => 'Gib eine gültige E-Mail-Adresse ein';

  @override
  String get adminView => 'Ansehen';

  @override
  String get adminViewFullWallpaper => 'Ganzes Hintergrundbild ansehen';

  @override
  String get adminWallId => 'ID';

  @override
  String get adminWallOfTheDay => 'Hintergrundbild des Tages';

  @override
  String get adminWallOrUpload => 'Hintergrundbild oder Upload';

  @override
  String get adminWallpaperAlreadyGone => 'Hintergrundbild war bereits entfernt. Meldung geschlossen.';

  @override
  String get adminWallpaperApproved => 'Hintergrundbild freigegeben';

  @override
  String get adminWallpaperFullScreen => 'Hintergrundbild, Vollbild';

  @override
  String get adminWallpaperRejected => 'Hintergrundbild abgelehnt';

  @override
  String get adminWallpaperRemoved => 'Hintergrundbild entfernt';

  @override
  String get adminWallpaperReport => 'Meldung zum Hintergrundbild';

  @override
  String get adminWallpaperToReview => 'Zu prüfendes Hintergrundbild';

  @override
  String adminWallpapersRemaining(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Hintergrundbilder übrig',
      one: '$countString Hintergrundbild übrig',
    );
    return '$_temp0';
  }

  @override
  String get adminWalls => 'Hintergrundbilder';

  @override
  String get adminDesktop => 'Desktop';

  @override
  String get adminDesktopEmptyTitle => 'Keine Desktop-Versionen zu prüfen';

  @override
  String get adminDesktopEmptyBody => 'Desktop-Versionen, die Creator einreichen, erscheinen hier.';

  @override
  String get adminDesktopLoadError => 'Desktop-Versionen konnten nicht geladen werden';

  @override
  String get adminDesktopReplaces => 'Ersetzt die aktuelle Desktop-Version';

  @override
  String get adminDesktopUploadSize => 'Upload-Größe';

  @override
  String get adminDesktopApproved => 'Desktop-Version genehmigt';

  @override
  String get adminDesktopRejected => 'Desktop-Version abgelehnt';

  @override
  String get adminDesktopRejectTitle => 'Desktop-Version ablehnen';

  @override
  String get adminDesktopWallUnavailable =>
      'Dieses Hintergrundbild ist nicht mehr genehmigt. Lehne diese Desktop-Version ab.';

  @override
  String adminWriteCount(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Schreibvorgänge',
      one: '$countString Schreibvorgang',
    );
    return '$_temp0';
  }

  @override
  String get appLinkRetryWhenOnline => 'Keine Verbindung. Wir öffnen diesen Link, sobald du wieder online bist.';

  @override
  String get appTitle => 'Prism';

  @override
  String get coreBack => 'Zurück';

  @override
  String get coreBio => 'Bio';

  @override
  String get coreBlockCreatorAfterReport => 'Diesen Creator ebenfalls blockieren';

  @override
  String get coreBothScreens => 'beide Bildschirme';

  @override
  String get coreCancel => 'Abbrechen';

  @override
  String get coreCancelSelection => 'Auswahl abbrechen';

  @override
  String get coreCancelSignIn => 'Jetzt nicht';

  @override
  String get coreCategoryAbstract => 'Abstrakt';

  @override
  String get coreCategoryAerial => 'Luftaufnahme';

  @override
  String get coreCategoryAesthetic => 'Ästhetisch';

  @override
  String get coreCategoryAiArt => 'KI-Kunst';

  @override
  String get coreCategoryAnimals => 'Tiere';

  @override
  String get coreCategoryAnime => 'Anime';

  @override
  String get coreCategoryArchitecture => 'Architektur';

  @override
  String get coreCategoryArtistic => 'Künstlerisch';

  @override
  String get coreCategoryBirds => 'Vögel';

  @override
  String get coreCategoryCars => 'Autos';

  @override
  String get coreCategoryCity => 'Stadt';

  @override
  String get coreCategoryClouds => 'Wolken';

  @override
  String get coreCategoryComic => 'Comic';

  @override
  String get coreCategoryCyberpunk => 'Cyberpunk';

  @override
  String get coreCategoryDark => 'Dunkel';

  @override
  String get coreCategoryDefault => 'Kategorie';

  @override
  String get coreCategoryFantasy => 'Fantasy';

  @override
  String get coreCategoryFashion => 'Mode';

  @override
  String get coreCategoryFlowers => 'Blumen';

  @override
  String get coreCategoryFood => 'Essen';

  @override
  String get coreCategoryForest => 'Wald';

  @override
  String get coreCategoryGalaxy => 'Galaxie';

  @override
  String get coreCategoryGaming => 'Gaming';

  @override
  String get coreCategoryPastel => 'Pastell';

  @override
  String get coreCategoryDesktop => 'Desktop';

  @override
  String get coreCategoryGradient => 'Farbverlauf';

  @override
  String get coreCategoryIllustration => 'Illustration';

  @override
  String get coreCategoryKawaii => 'Kawaii';

  @override
  String get coreCategoryLandscape => 'Landschaft';

  @override
  String get coreCategoryMinimal => 'Minimalistisch';

  @override
  String get coreCategoryMusic => 'Musik';

  @override
  String get coreCategoryNature => 'Natur';

  @override
  String get coreCategoryNeon => 'Neon';

  @override
  String get coreCategoryOcean => 'Ozean';

  @override
  String get coreCategoryPortraits => 'Porträts';

  @override
  String get coreCategoryQuotes => 'Zitate';

  @override
  String get coreCategoryRender3d => '3D-Rendering';

  @override
  String get coreCategoryRobots => 'Roboter';

  @override
  String get coreCategoryScenery => 'Kulisse';

  @override
  String get coreCategorySpace => 'Weltraum';

  @override
  String get coreCategorySpiritual => 'Spirituell';

  @override
  String get coreCategorySports => 'Sport';

  @override
  String get coreCategoryTech => 'Technik';

  @override
  String get coreCategoryTextures => 'Texturen';

  @override
  String get coreCategoryUnderTheSea => 'Unterwasser';

  @override
  String get coreCategoryVehicles => 'Fahrzeuge';

  @override
  String get coreCategoryVintage => 'Vintage';

  @override
  String get coreCategoryWarriors => 'Krieger';

  @override
  String get coreChangeWallpaperTarget => 'Festlegen des Hintergrundbilds ändern';

  @override
  String get coreChangelogLatest => 'Neueste';

  @override
  String get coreChooseReportReason => 'Wähle einen Grund';

  @override
  String get coreChooseUsername => 'Wähle einen verfügbaren Nutzernamen.';

  @override
  String get coreCoinAiWallpaper => 'KI-Hintergrundbild';

  @override
  String get coreCoinAutoRotatePass => 'Automatischer Wechsel, 7 Tage';

  @override
  String get coreCoinBadgeReward => 'Abzeichen-Belohnung';

  @override
  String coreCoinBalance(int coins) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    return '$coinsString Prism Coins';
  }

  @override
  String coreCoinBalanceChange(String balance, String change) {
    return '$balance, $change';
  }

  @override
  String get coreCoinBoost => 'Boost';

  @override
  String get coreCoinCoins => 'Coins';

  @override
  String get coreCoinCoinsReturned => 'Coins zurückerstattet';

  @override
  String get coreCoinCollectionPreview => 'Sammlungsvorschau, 24 Std.';

  @override
  String get coreCoinDailyChest => 'Tägliche Truhe';

  @override
  String get coreCoinDailyStreak => 'Tägliche Serie';

  @override
  String coreCoinDailyStreakDay(String day) {
    return 'Tägliche Serie, Tag $day';
  }

  @override
  String get coreCoinDay7Chest => 'Truhe an Tag 7';

  @override
  String get coreCoinDrawTicket => 'Ziehungsticket';

  @override
  String get coreCoinDropPack => 'Drop-Paket';

  @override
  String get coreCoinDropWall => 'Drop-Hintergrundbild';

  @override
  String get coreCoinFirstUpload => 'Erster Upload';

  @override
  String get coreCoinGiftPass => 'Geschenk: 24-Stunden-Pass';

  @override
  String get coreCoinInviteReward => 'Einladungsbelohnung';

  @override
  String get coreCoinLiveWallpaperStyle => 'Live-Hintergrundbildstil';

  @override
  String get coreCoinPremiumFilter => 'Premium-Filter';

  @override
  String get coreCoinPremiumWallpaper => 'Premium-Hintergrundbild';

  @override
  String get coreCoinProDailyBonus => 'Täglicher Pro-Bonus';

  @override
  String get coreCoinProSpin => 'Pro-Dreh';

  @override
  String get coreCoinProStreakBonus => 'Pro-Serienbonus';

  @override
  String get coreCoinProfileComplete => 'Profil vollständig';

  @override
  String get coreCoinQuest => 'Quest';

  @override
  String coreCoinRefund(String target) {
    return 'Erstattung: $target';
  }

  @override
  String get coreCoinShop => 'Shop';

  @override
  String get coreCoinSpinWheel => 'Glücksrad drehen';

  @override
  String get coreCoinStreakFreeze => 'Serien-Schutz';

  @override
  String get coreCoinStreakRestore => 'Serie wiederherstellen';

  @override
  String get coreCoinWallpaperDownload => 'Hintergrundbild-Download';

  @override
  String get coreCoinWatchedVideo => 'Video angesehen';

  @override
  String get coreCoinWeekBonus => 'Wochenbonus';

  @override
  String get coreColorBlack => 'Schwarz';

  @override
  String get coreColorBlue => 'Blau';

  @override
  String get coreColorBrown => 'Braun';

  @override
  String get coreColorGreen => 'Grün';

  @override
  String get coreColorGrey => 'Grau';

  @override
  String get coreColorOrange => 'Orange';

  @override
  String get coreColorPink => 'Pink';

  @override
  String get coreColorPurple => 'Violett';

  @override
  String get coreColorRed => 'Rot';

  @override
  String get coreColorTeal => 'Türkis';

  @override
  String get coreColorWhite => 'Weiß';

  @override
  String get coreColorYellow => 'Gelb';

  @override
  String get coreConfirmWallpaperPreview => 'Bestätige das Hintergrundbild in der Systemvorschau.';

  @override
  String get coreContentNotAvailable => 'Dieser Inhalt ist nicht mehr verfügbar';

  @override
  String get coreContentReportUser => 'Nutzer';

  @override
  String get coreContentReportWallpaper => 'Hintergrundbild';

  @override
  String coreContentReportWhy(String contentType) {
    return 'Warum meldest du $contentType?';
  }

  @override
  String coreContentReportWhyWithDetails(String contentType, String details) {
    return 'Warum meldest du $contentType ($details)?';
  }

  @override
  String get coreContinueWithApple => 'Mit Apple fortfahren';

  @override
  String get coreContinueWithGoogle => 'Mit Google fortfahren';

  @override
  String get coreContributorCouldNotLoad => 'Dieses Profil konnte nicht geladen werden';

  @override
  String get coreContributorGithub => 'GitHub';

  @override
  String get coreContributorTwitter => 'Twitter';

  @override
  String get coreContributorWebsite => 'Website';

  @override
  String get coreCouldNotLoadChangelog => 'Änderungsprotokoll konnte nicht geladen werden';

  @override
  String get coreCouldNotLoadWallpaperForEditing => 'Hintergrundbild konnte nicht zur Bearbeitung geladen werden';

  @override
  String get coreCouldNotUpdateFavourites => 'Favoriten konnten nicht aktualisiert werden. Versuch es erneut.';

  @override
  String get coreCreatorPreviewDescription => 'Sieh dir dieses Creator-Profil auf Prism an.';

  @override
  String get coreDefaultBanner => 'Tritt unserem Telegram-Kanal bei';

  @override
  String get coreDepthEffectAutoLongTip =>
      'Der Tiefeneffekt wird automatisch aktiviert. Unter iOS 18 solltest du keine Widgets im Bereich unter der Uhr platzieren.';

  @override
  String get coreDepthEffectAutoTip => 'Der Tiefeneffekt wird automatisch aktiviert.';

  @override
  String get coreDepthEffectBadge => 'Tiefe';

  @override
  String get coreDepthEffectBadgeSemantic => 'Funktioniert mit Tiefeneffekt';

  @override
  String get coreDepthEffectMenuShortTip => 'Tippe auf ••• und dann auf Tiefeneffekt.';

  @override
  String get coreDepthEffectMenuTip => 'Tippe im Sperrbildschirm-Editor auf ••• und dann auf Tiefeneffekt.';

  @override
  String get coreSpatialBadge => 'Räumlich';

  @override
  String get coreSpatialBadgeSemantic => 'Funktioniert als räumliche Szene';

  @override
  String get coreSpatialSceneTip => 'Tippe im Sperrbildschirm-Editor auf die Schaltfläche Räumliche Szene.';

  @override
  String get coreDeviceCannotSetScreen => 'Dieses Gerät kann dieses Bild nicht als Hintergrundbild festlegen.';

  @override
  String get coreDone => 'Fertig';

  @override
  String coreDown(int coins) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    return '−$coinsString';
  }

  @override
  String get coreDownloadNotFinishedCoinsReturned =>
      'Dein letzter Download wurde nicht abgeschlossen. Die Coins wurden zurückerstattet.';

  @override
  String get coreDownloadPrismPreviewDescription => 'Lade Prism herunter und entdecke wunderschöne Hintergrundbilder.';

  @override
  String get coreEdit => 'Bearbeiten';

  @override
  String get coreEditBioHint => 'Erzähl anderen etwas über dich …';

  @override
  String get coreEditDiscardBody => 'Deine Änderungen wurden nicht gespeichert.';

  @override
  String get coreEditDiscardTitle => 'Änderungen verwerfen?';

  @override
  String get coreEditEmailInvalid => 'Gib eine gültige E-Mail-Adresse ein.';

  @override
  String coreEditKindLinkInvalid(String kind) {
    return 'Gib einen gültigen $kind-Link ein.';
  }

  @override
  String coreEditFixLink(String kind) {
    return 'Korrigiere deinen $kind-Link, um zu speichern.';
  }

  @override
  String get coreEditLinkInvalid => 'Gib einen gültigen Link ein.';

  @override
  String get coreEditProfile => 'Profil bearbeiten';

  @override
  String coreEditProfileLink(String kind) {
    return '$kind-Link';
  }

  @override
  String get coreEditRemoveBioTitle => 'Bio entfernen?';

  @override
  String get coreEditRemoveConfirm => 'Entfernen';

  @override
  String coreEditRemoveTitle(String item) {
    return '$item entfernen?';
  }

  @override
  String get coreEditUsernameAvailable => 'Nutzername verfügbar';

  @override
  String get coreEditUsernameChars => 'Verwende nur Buchstaben, Zahlen und Unterstriche.';

  @override
  String get coreEditUsernameAllCaps => 'Verwende mindestens einen Kleinbuchstaben.';

  @override
  String coreEditUsernameMinLength(int length) {
    final intl.NumberFormat lengthNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String lengthString = lengthNumberFormat.format(length);

    return 'Verwende mindestens $lengthString Zeichen.';
  }

  @override
  String coreEditUsernameRule(int length) {
    final intl.NumberFormat lengthNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String lengthString = lengthNumberFormat.format(length);

    return 'Verwende mindestens $lengthString Buchstaben, Zahlen oder Unterstriche (_).';
  }

  @override
  String get coreEditUsernameTaken => 'Dieser Nutzername ist bereits vergeben.';

  @override
  String get coreEditUsernameTakenSemantic => 'Nutzername vergeben';

  @override
  String get coreFavourite => 'Favorit';

  @override
  String coreFileSizeMegabytes(String size) {
    return '$size MB';
  }

  @override
  String get coreGenericSignInError => 'Etwas ist schiefgelaufen. Bitte versuch es erneut!';

  @override
  String get coreGooglePlayServicesSignInError =>
      'Du kannst dich mit Google Play-Diensten auf diesem Gerät nicht anmelden.';

  @override
  String get coreGoogleSignInNetworkError =>
      'Die Google-Anmeldung ist fehlgeschlagen. Prüfe deine Verbindung und versuch es erneut.';

  @override
  String get coreHomeScreen => 'Startbildschirm';

  @override
  String get coreHomeScreenSetupUnavailable => 'Einrichtungen für den Startbildschirm sind nicht mehr verfügbar.';

  @override
  String get coreLinkNotWorking => 'Dieser Link funktioniert nicht';

  @override
  String get coreInvalidLinkBody => 'Er ist möglicherweise abgelaufen oder wurde entfernt.';

  @override
  String coreInvitedToPrismTitle(String name) {
    return '$name hat dich zu Prism eingeladen';
  }

  @override
  String get coreIosWallpaperGuideBody =>
      'Unter iOS können Apps das Hintergrundbild nicht ändern. Schließe den Vorgang in Fotos ab:';

  @override
  String get coreJoinPrismPreviewTitle => 'Prism beitreten';

  @override
  String get coreKeepPrismOpen => 'Lass Prism geöffnet und versuch es erneut.';

  @override
  String get coreLoading => 'Wird geladen';

  @override
  String get coreLoadingMoreFailed => 'Weitere Inhalte konnten nicht geladen werden. Tippe zum erneuten Versuchen.';

  @override
  String get coreLoadingWallpaper => 'Hintergrundbild wird geladen';

  @override
  String get coreLockScreen => 'Sperrbildschirm';

  @override
  String get coreMatchAccent => 'Akzentfarbe übernehmen';

  @override
  String get coreName => 'Name';

  @override
  String get coreNoWallpaperUrl => 'Keine URL für das Hintergrundbild verfügbar';

  @override
  String get coreNotNow => 'Jetzt nicht';

  @override
  String get coreOpenPhotos => 'Fotos öffnen';

  @override
  String get coreOpenSettings => 'Einstellungen öffnen';

  @override
  String get corePairPickerDownloads => 'Downloads';

  @override
  String get corePairPickerFavourites => 'Favoriten';

  @override
  String get corePairPickerHistory => 'Verlauf';

  @override
  String get corePairPickerNoDownloads => 'Noch keine Downloads.';

  @override
  String get corePairPickerNoFavourites => 'Noch keine Favoriten.';

  @override
  String get corePairPickerNoHistory => 'Noch kein Verlauf.';

  @override
  String get corePairPickerTitle => 'Wähle ein Hintergrundbild für den Sperrbildschirm';

  @override
  String get corePairPickerUseWallpaper => 'Dieses Hintergrundbild für den Sperrbildschirm verwenden';

  @override
  String get corePhotosPermissionMessage =>
      'Erlaube Prism in den Einstellungen, Fotos hinzuzufügen und Hintergrundbilder zu speichern.';

  @override
  String get corePhotosStepOpen => 'Öffne Fotos.';

  @override
  String get corePhotosStepShare => 'Tippe auf „Teilen“.';

  @override
  String get corePhotosStepUseAsWallpaper => 'Tippe auf „Als Hintergrundbild verwenden“.';

  @override
  String corePopupAppVersion(String version) {
    return 'Du verwendest Version $version.';
  }

  @override
  String get corePopupCannotUndo => 'Das kann nicht rückgängig gemacht werden.';

  @override
  String get corePopupCoverPhoto => 'Titelbild';

  @override
  String get corePopupDiscard => 'Verwerfen';

  @override
  String get corePopupProfilePhoto => 'Profilbild';

  @override
  String get corePopupWhatsNew => 'Neuigkeiten';

  @override
  String get corePreviousWallpaperRestored => 'Vorheriges Hintergrundbild wiederhergestellt';

  @override
  String get coreProfileSaveFailed => 'Dein Profil konnte nicht gespeichert werden. Bitte versuch es erneut.';

  @override
  String get coreProfileUpdated => 'Profil aktualisiert';

  @override
  String get coreReferralAlreadyUsed => 'Dieses Konto hat bereits eine Einladung verwendet.';

  @override
  String coreReferralClaimed(int coins) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    return 'Deine Einladung hat dir $coinsString Coins gebracht.';
  }

  @override
  String get coreReferralFriendDailyLimit =>
      'Dein Freund hat das heutige Einladungslimit erreicht. Öffne Prism morgen, um es erneut zu versuchen.';

  @override
  String get coreReferralFriendJoinedLater =>
      'Dein Freund ist nach dir zu Prism gekommen. Diese Einladung bringt keine Coins.';

  @override
  String get coreReferralFriendLimit => 'Dein Freund hat alle Einladungen aufgebraucht. Diese bringt keine Coins.';

  @override
  String get coreReferralNewAccountsOnly => 'Einladungs-Coins gibt es nur für neue Konten.';

  @override
  String get coreReferralOwnLink => 'Das ist dein eigener Einladungslink. Schick ihn einem Freund.';

  @override
  String coreReferralSaved(int coins) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    return 'Empfehlung gespeichert. Melde dich an, um +$coinsString Coins zu erhalten.';
  }

  @override
  String coreRelativeTimeDaysAgo(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: 'vor $countString Tagen', one: 'vor 1 Tag');
    return '$_temp0';
  }

  @override
  String coreRelativeTimeDaysFromNow(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$countString Tagen', one: '1 Tag');
    return 'in $_temp0';
  }

  @override
  String coreRelativeTimeHoursAgo(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'vor $countString Stunden',
      one: 'vor 1 Stunde',
    );
    return '$_temp0';
  }

  @override
  String coreRelativeTimeHoursFromNow(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$countString Stunden', one: '1 Stunde');
    return 'in $_temp0';
  }

  @override
  String get coreRelativeTimeJustNow => 'Gerade eben';

  @override
  String coreRelativeTimeMinutesAgo(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'vor $countString Minuten',
      one: 'vor 1 Minute',
    );
    return '$_temp0';
  }

  @override
  String coreRelativeTimeMinutesFromNow(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$countString Minuten', one: '1 Minute');
    return 'in $_temp0';
  }

  @override
  String get coreRemoveBio => 'Bio entfernen';

  @override
  String get coreReport => 'Melden';

  @override
  String get coreReportCouldNotSubmit => 'Deine Meldung konnte nicht gesendet werden. Bitte versuch es erneut.';

  @override
  String get coreReportDetailsHint => 'Gibt es noch etwas, das wir wissen sollten?';

  @override
  String get coreReportDetailsOptional => 'Details (optional)';

  @override
  String get coreReportReasonCopyright => 'Urheberrecht / Eigentumsrechte';

  @override
  String get coreReportReasonHarassment => 'Belästigung oder Hass';

  @override
  String get coreReportReasonOther => 'Sonstiges';

  @override
  String get coreReportReasonSexual => 'Sexuelle Inhalte oder Inhalte für Erwachsene';

  @override
  String get coreReportReasonSpam => 'Spam oder irreführende Inhalte';

  @override
  String get coreReportSent => 'Meldung gesendet. Danke.';

  @override
  String get coreRestorePreviousWallpaperFailed =>
      'Das vorherige Hintergrundbild konnte nicht wiederhergestellt werden. Lege es erneut im Hintergrundbildverlauf fest.';

  @override
  String get coreRetry => 'Erneut versuchen';

  @override
  String get coreRetryImage => 'Bild erneut versuchen';

  @override
  String coreRetryOnScreen(String screen) {
    return '$screen erneut versuchen';
  }

  @override
  String get coreSaveChanges => 'Änderungen speichern';

  @override
  String get coreSeeFullChangelog => 'Vollständiges Änderungsprotokoll ansehen';

  @override
  String get coreSeeMore => 'Mehr ansehen';

  @override
  String coreSelectCount(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString ausgewählt';
  }

  @override
  String get coreSendReport => 'Meldung senden';

  @override
  String get coreSet => 'Festlegen';

  @override
  String get coreSetItAsWallpaper => 'Als Hintergrundbild festlegen';

  @override
  String get coreSetWallpaper => 'Als Hintergrundbild festlegen';

  @override
  String coreSetWallpaperOn(String screen) {
    return 'Als Hintergrundbild auf $screen festlegen';
  }

  @override
  String get coreShare => 'Teilen';

  @override
  String coreShareCardClipboard(String link) {
    return '🔥Sieh dir das an ➜ $link';
  }

  @override
  String get coreShareFormatStory => 'Story';

  @override
  String get coreShareFormatPost => 'Beitrag';

  @override
  String get coreShareFormatClean => 'Schlicht';

  @override
  String get coreShareTargetInstagram => 'Instagram';

  @override
  String get coreShareTargetCopyLink => 'Link kopieren';

  @override
  String get coreShareOpenOnComputer => 'Am Computer öffnen';

  @override
  String get coreShareOpenOnComputerBody =>
      'Gib diesen Link in einem Browser auf deinem Computer ein oder scanne den Code.';

  @override
  String coreShareOpenOnComputerQr(String link) {
    return 'QR-Code für $link';
  }

  @override
  String get coreShareTargetSaveImage => 'Bild speichern';

  @override
  String get coreShareTargetMore => 'Mehr';

  @override
  String coreShareCardBy(String creator) {
    return 'von $creator';
  }

  @override
  String get coreShareImageSaved => 'Bild gespeichert';

  @override
  String get coreShareImageFailed => 'Das Bild konnte nicht gespeichert werden. Versuch es erneut.';

  @override
  String get coreShareInstagramFailed => 'Instagram konnte nicht geöffnet werden. Versuch es erneut.';

  @override
  String get coreSharePreviewFailed => 'Dieses Bild konnte nicht erstellt werden. Über „Mehr“ wird der Link geteilt.';

  @override
  String get coreShareLinkCopied => 'Freigabelink kopiert!';

  @override
  String coreShareProfileClipboard(String link) {
    return 'Sieh dir mein Profil auf Prism an ➜ $link';
  }

  @override
  String coreShareWallpaperClipboard(String link) {
    return 'Sieh dir das an ➜ $link';
  }

  @override
  String get coreShareWallpaperGeneric => 'Dieses Hintergrundbild ist in der Prism-App verfügbar.';

  @override
  String get coreSignInFeatureBody => 'Mit deinem Konto sind deine Coins, Favoriten und Uploads an einem Ort.';

  @override
  String coreSignInFeatureTitle(String feature) {
    return 'Melde dich für „$feature“ an';
  }

  @override
  String get coreSignInPopupBody => 'Nutze deine Favoriten, Uploads und Coins auf allen Geräten.';

  @override
  String get coreSignInPopupTitle => 'Bei Prism anmelden';

  @override
  String get coreSignInPromptAction => 'Anmelden';

  @override
  String get coreSignInToReportContent => 'Melde dich an, um Inhalte zu melden';

  @override
  String get coreSignInToSyncFavourites => 'Melde dich an, damit deine Favoriten auf allen Geräten verfügbar sind';

  @override
  String get coreSignInToSaveWallpaper => 'Melde dich an, um dieses Hintergrundbild zu speichern';

  @override
  String get coreSignInToSetWallpaper => 'Melde dich an, um dieses Hintergrundbild festzulegen';

  @override
  String get coreSignInToFavouriteWallpaper => 'Melde dich an, um dieses Hintergrundbild zu den Favoriten hinzuzufügen';

  @override
  String get coreSignInToEditWallpaper => 'Melde dich an, um dieses Hintergrundbild zu bearbeiten';

  @override
  String get coreAppleSignInNetworkError =>
      'Die Apple-Anmeldung ist fehlgeschlagen. Prüfe deine Verbindung und versuch es erneut.';

  @override
  String get coreNoGoogleAccountOnPhone =>
      'Füge diesem Smartphone zuerst ein Google-Konto hinzu und versuch es dann erneut.';

  @override
  String coreAppleAccountOnAndroid(String email) {
    return 'Mit Apple registriert? Dieses Konto lässt sich nur auf iPhone und iPad öffnen. Hilfe bekommst du unter $email.';
  }

  @override
  String get coreSigningIn => 'Anmeldung läuft';

  @override
  String get coreSomethingWentWrong => 'Etwas ist schiefgelaufen. Versuch es erneut.';

  @override
  String coreStreakNext(int coins) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    return 'Als Nächstes +$coinsString';
  }

  @override
  String coreStreakSemantics(int days, int coins) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String daysString = daysNumberFormat.format(days);
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    return '$daysString Tage in Folge, nächste Belohnung: $coinsString Coins';
  }

  @override
  String get coreCustomAccent => 'Eigene Farbe';

  @override
  String get coreCustomAccentHex => 'Hex-Code';

  @override
  String get coreCustomAccentHue => 'Farbton';

  @override
  String get coreCustomAccentSaturation => 'Sättigung';

  @override
  String get coreCustomAccentLightness => 'Helligkeit';

  @override
  String get coreCustomAccentInvalidHex => 'Gib 6 Hex-Ziffern ein, z. B. #E57697.';

  @override
  String get coreCustomAccentLowContrast =>
      'Diese Farbe ist in diesem Design schwer zu erkennen. Wähle einen helleren oder dunkleren Ton.';

  @override
  String get coreCustomAccentApply => 'Farbe verwenden';

  @override
  String coreThemeAccentSemanticLabel(int index, int count) {
    final intl.NumberFormat indexNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String indexString = indexNumberFormat.format(index);
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Akzentfarbe $indexString von $countString';
  }

  @override
  String get coreThemeAmoled => 'AMOLED';

  @override
  String get coreThemeCoffee => 'Kaffee';

  @override
  String get coreThemeCottonBlue => 'Baumwollblau';

  @override
  String get coreThemeCustom => 'Eigenes Design';

  @override
  String get coreThemeDeepOcean => 'Tiefer Ozean';

  @override
  String get coreThemeFrostWhite => 'Frostweiß';

  @override
  String get coreThemeJungle => 'Dschungel';

  @override
  String get coreThemeLocked => 'Gesperrt';

  @override
  String get coreThemeMaterialDark => 'Material Dunkel';

  @override
  String get coreThemeMaterialYou => 'Material You';

  @override
  String get coreThemeOlive => 'Olive';

  @override
  String get coreThemePepper => 'Pfeffer';

  @override
  String get coreThemeRose => 'Rose';

  @override
  String get coreThemeSky => 'Himmel';

  @override
  String get coreThemeSteel => 'Stahl';

  @override
  String get coreThemeSpooky => 'Gruselig';

  @override
  String get spookyBannerTitle => 'Das Gruselig-Theme ist da';

  @override
  String get spookyBannerSubtitle => 'Orange, Schwarz und ein paar Spinnen. Kostenlos. Tippen zum Ausprobieren.';

  @override
  String get spookyAnnouncementTitle => 'Neu: das Gruselig-Theme 🎃';

  @override
  String get spookyAnnouncementBody =>
      'Orange, Schwarz und ein paar Spinnen. Es ist kostenlos. Tippen zum Ausprobieren.';

  @override
  String get coreThemeDiwali => 'Diwali';

  @override
  String get diwaliBannerTitle => 'Das Diwali-Theme ist da';

  @override
  String get diwaliBannerSubtitle => 'Diyas, Feuerwerk und Gold. Kostenlos. Tippen zum Ausprobieren.';

  @override
  String get diwaliAnnouncementTitle => 'Neu: das Diwali-Theme 🪔';

  @override
  String get diwaliAnnouncementBody => 'Diyas, Feuerwerk und Gold. Es ist kostenlos. Tippen zum Ausprobieren.';

  @override
  String get coreThemeWinter => 'Winter';

  @override
  String get winterBannerTitle => 'Das Winter-Theme ist da';

  @override
  String get winterBannerSubtitle =>
      'Kühles Blau und sanfter Schnee, hell und dunkel. Kostenlos. Tippen zum Ausprobieren.';

  @override
  String get winterAnnouncementTitle => 'Neu: das Winter-Theme ❄️';

  @override
  String get winterAnnouncementBody =>
      'Kühles Blau und sanfter Schnee für die Feiertage. Es ist kostenlos. Tippen zum Ausprobieren.';

  @override
  String get winterNewYearGreeting => 'Frohes neues Jahr';

  @override
  String get coreTryAgain => 'Erneut versuchen';

  @override
  String get coreUndo => 'Rückgängig';

  @override
  String coreUp(int coins) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    return '+$coinsString';
  }

  @override
  String get coreUploadFailureDailyLimit => 'Du hast dein Upload-Limit für heute erreicht. Versuch es morgen erneut.';

  @override
  String get coreUploadFailureFileType =>
      'Dieser Dateityp wird nicht unterstützt. Verwende ein JPG-, PNG-, WebP- oder HEIC-Bild.';

  @override
  String get coreUploadFailureGeneric =>
      'Der Upload wurde nicht abgeschlossen. Dein Bild ist noch da, du kannst es also erneut versuchen.';

  @override
  String get coreUploadFailureInProgress => 'Ein Upload läuft bereits. Warte kurz und versuch es dann erneut.';

  @override
  String get coreUploadFailureOversize => 'Dieses Bild ist größer als 15 MB. Wähle ein kleineres Bild.';

  @override
  String get coreUploadFailureSignIn => 'Melde dich erneut an, um etwas hochzuladen.';

  @override
  String get coreUploadFailureWeeklyLimit => 'Du hast dein wöchentliches Limit für kostenlose Uploads erreicht.';

  @override
  String get coreUploadSubmittedSuccess => 'Dein Hintergrundbild wurde eingereicht und wird geprüft.';

  @override
  String get coreUsername => 'Nutzername';

  @override
  String get coreUsernameCheckFailed => 'Der Nutzername konnte nicht geprüft werden. Versuch es erneut.';

  @override
  String get coreUsernameRequiredToShareProfile => 'Lege einen Nutzernamen fest, um dein Profil zu teilen';

  @override
  String get coreWallpaperApplied => 'Hintergrundbild erfolgreich festgelegt!';

  @override
  String get coreWallpaperBothScreens => 'Beide Bildschirme';

  @override
  String coreWallpaperBySemanticLabel(String name) {
    return 'Hintergrundbild von $name';
  }

  @override
  String get coreWallpaperDownloadedPictures => 'Hintergrundbild in Pictures/Prism gespeichert';

  @override
  String get coreWallpaperEditApplyColorFailed => 'Die Farbe konnte nicht angewendet werden. Versuch es erneut.';

  @override
  String get coreWallpaperErrorGeneric => 'Hintergrundbild konnte nicht festgelegt werden.';

  @override
  String get coreWallpaperErrorImageTooLarge =>
      'Dieses Bild ist zu groß, um es auf deinem Gerät als Hintergrundbild festzulegen.';

  @override
  String get coreWallpaperErrorInvalidVideo =>
      'Dieser Clip kann nicht als Hintergrundbild wiedergegeben werden. Versuch es mit einem anderen.';

  @override
  String get coreWallpaperErrorLiveGeneric => 'Live-Hintergrundbild konnte nicht festgelegt werden. Versuch es erneut.';

  @override
  String get coreWallpaperErrorMemory => 'Nicht genügend Speicher. Schließe andere Apps und versuch es erneut.';

  @override
  String get coreWallpaperErrorNotAllowed =>
      'Dein Gerät oder Arbeitsprofil erlaubt keine Änderungen am Hintergrundbild.';

  @override
  String get coreWallpaperErrorPermission => 'Prism darf diese Datei nicht lesen.';

  @override
  String get coreWallpaperErrorReadFile => 'Die Datei konnte nicht gelesen werden. Versuch es erneut.';

  @override
  String get coreWallpaperErrorSourceTooLarge => 'Diese Datei ist zu groß für ein Live-Hintergrundbild.';

  @override
  String get coreWallpaperErrorStyle => 'Dieses Gerät konnte diesen Stil nicht starten. Versuch es mit einem anderen.';

  @override
  String get coreWallpaperErrorSystemPreview => 'Die Systemvorschau konnte nicht geöffnet werden.';

  @override
  String get coreWallpaperErrorTextureDimensions => 'Dieses Bild ist zu groß für ein Live-Hintergrundbild.';

  @override
  String get coreWallpaperStillSetting =>
      'Dein Hintergrund wird noch gesetzt. Das kann auf manchen Handys einen Moment dauern.';

  @override
  String get coreWallpaperLockFailedUsePhone =>
      'Der Sperrbildschirm konnte nicht gesetzt werden. Der Hintergrund-Bildschirm deines Handys kann ihn setzen.';

  @override
  String get coreWallpaperHomeSetLockFailedUsePhone =>
      'Startbildschirm gesetzt. Der Sperrbildschirm konnte nicht gesetzt werden. Der Hintergrund-Bildschirm deines Handys kann ihn setzen.';

  @override
  String get coreWallpaperSetWithPhone => 'Mit Handy setzen';

  @override
  String get coreWallpaperErrorTimeout => 'Zeitüberschreitung. Prüfe deine Verbindung und versuch es erneut.';

  @override
  String get coreWallpaperHomeScreen => 'Startbildschirm';

  @override
  String get coreWallpaperHomeSetLockFailed =>
      'Hintergrundbild für den Startbildschirm festgelegt. Das Festlegen für den Sperrbildschirm ist fehlgeschlagen.';

  @override
  String get coreWallpaperLinkCopyFailed => 'Der Link konnte nicht kopiert werden. Versuch es erneut.';

  @override
  String get coreWallpaperLinkCreateFailed => 'Der Freigabelink konnte nicht erstellt werden. Versuch es erneut.';

  @override
  String get coreWallpaperLoadTimedOut =>
      'Beim Laden des Hintergrundbilds ist eine Zeitüberschreitung aufgetreten. Prüfe deine Verbindung und versuch es erneut.';

  @override
  String get coreWallpaperLockScreen => 'Sperrbildschirm';

  @override
  String get coreWallpaperOfflineUnavailable =>
      'Dieses Hintergrundbild ist nicht auf diesem Gerät gespeichert. Stelle eine Internetverbindung her und versuch es erneut.';

  @override
  String coreWallpaperPartialSet(String applied, String failed) {
    return '$applied festgelegt. $failed fehlgeschlagen.';
  }

  @override
  String get coreWallpaperPreviewDescription => 'Sieh dir dieses tolle Hintergrundbild von Prism an.';

  @override
  String get coreWallpaperPreviewTitle => 'Hintergrundbild auf Prism';

  @override
  String get coreWallpaperSaveFailed => 'Hintergrundbild konnte nicht festgelegt werden. Versuch es erneut.';

  @override
  String get coreIosWallpaperNextStep => 'In Fotos öffnen, dann „Teilen“ und „Als Hintergrundbild verwenden“ antippen.';

  @override
  String get coreWallpaperSavedPhotos => 'In Fotos gespeichert.';

  @override
  String get coreWallpaperSavedToast => 'Deine Werbe-Belohnung wurde gutgeschrieben.';

  @override
  String coreWallpaperSavedWithTip(String saved, String tip) {
    return '$saved $tip';
  }

  @override
  String get coreWallpaperSemanticLabel => 'Hintergrundbild';

  @override
  String get coreWallpaperSet => 'Hintergrundbild festgelegt';

  @override
  String get coreWallpaperShareFailed => 'Dieses Hintergrundbild kann gerade nicht geteilt werden.';

  @override
  String get coreWallpaperShareRetryFailed => 'Dieses Hintergrundbild konnte nicht geteilt werden. Versuch es erneut.';

  @override
  String get debugAdminReviewDescription => 'Tool zur Inhaltsmoderation und für Push-Benachrichtigungen';

  @override
  String get debugAdminShortcuts => 'Admin-Kurzbefehle';

  @override
  String get debugLiveActivityPreview => 'Live-Activity-Vorschau';

  @override
  String get debugLiveActivityPreviewDescription => 'Startet eine Beispiel-Aktivität: fertig nach 8 Sekunden';

  @override
  String get debugLiveActivityUnavailable => 'Live-Aktivitäten sind aus oder nicht unterstützt';

  @override
  String get debugReviewActivityPreview => 'Vorschau der Prüfwarteschlangen-Aktivität';

  @override
  String get debugReviewActivityPreviewDescription =>
      'Zeigt die Hintergrundbilder, die auf Prüfung warten, auf dem Sperrbildschirm';

  @override
  String get debugAllTags => 'Alle Tags';

  @override
  String get debugAndroidVersion => 'Android-Version';

  @override
  String get debugAnimationSpeed => 'Animationsgeschwindigkeit';

  @override
  String get debugAppInfo => 'App-Info';

  @override
  String get debugAppName => 'App-Name';

  @override
  String get debugAppVersion => 'App-Version';

  @override
  String get debugAutoScrollOff => 'Automatisches Scrollen ausschalten';

  @override
  String get debugAutoScrollOn => 'Automatisches Scrollen einschalten';

  @override
  String debugBackendName(String backend) {
    return 'Backend: $backend';
  }

  @override
  String get debugBoard => 'Hauptplatine';

  @override
  String get debugBrand => 'Marke';

  @override
  String get debugBuildNumber => 'Build-Nummer';

  @override
  String get debugBuildSignature => 'Build-Signatur';

  @override
  String get debugCacheCleared => 'App-Cache geleert';

  @override
  String get debugCancel => 'Abbrechen';

  @override
  String get debugCheckLogsRetry => 'Prüfe die Logs und versuche es erneut.';

  @override
  String get debugClear => 'Leeren';

  @override
  String get debugClearAll => 'Alles leeren';

  @override
  String get debugClearAllStorageBody =>
      'Dadurch werden alle lokal gespeicherten Daten endgültig gelöscht. Bis zum Neustart verhält sich die App möglicherweise unerwartet.';

  @override
  String get debugClearAllStorageTitle => 'Gesamten Speicher leeren?';

  @override
  String get debugClearAppCache => 'App-Cache leeren';

  @override
  String get debugClearAppCacheDescription => 'Cache für Bilder, Feed und Benachrichtigungen leeren';

  @override
  String get debugClearImageCache => 'Bild-Cache leeren';

  @override
  String get debugClearImageCacheDescription => 'Bild-Cache im Arbeitsspeicher leeren';

  @override
  String get debugClearLogsBody => 'Dadurch werden alle im Arbeitsspeicher gespeicherten Log-Einträge entfernt.';

  @override
  String get debugClearLogsTitle => 'Logs leeren?';

  @override
  String get debugClearSearch => 'Suche leeren';

  @override
  String get debugCodePush => 'Code-Push';

  @override
  String get debugCoins => 'Coins';

  @override
  String get debugCopied => 'Kopiert';

  @override
  String get debugCopiedToClipboard => 'In die Zwischenablage kopiert';

  @override
  String get debugCopy => 'Kopieren';

  @override
  String get debugCopyDiagnosticReport => 'Diagnosebericht kopieren';

  @override
  String get debugCopyFiltered => 'Alle gefilterten kopieren';

  @override
  String get debugCopyFullDetail => 'Vollständige Details kopieren';

  @override
  String debugCopyTitle(String title) {
    return '$title kopieren';
  }

  @override
  String get debugCopyValue => 'Wert kopieren';

  @override
  String debugCouldNotClearCache(String error) {
    return 'App-Cache konnte nicht geleert werden: $error';
  }

  @override
  String get debugCouldNotSaveValue => 'Wert konnte nicht gespeichert werden';

  @override
  String get debugCrashApp => 'App zum Absturz bringen';

  @override
  String get debugDangerZone => 'Gefahrenbereich';

  @override
  String get debugDarkCard => 'Dunkle Karte';

  @override
  String get debugDefaultValue => '(Standard)';

  @override
  String get debugDelete => 'Löschen';

  @override
  String get debugDeleteKey => 'Schlüssel löschen';

  @override
  String debugDeleteKeyBody(String key) {
    return '„$key“ aus dem lokalen Speicher löschen.';
  }

  @override
  String get debugDeleteKeyTitle => 'Schlüssel löschen?';

  @override
  String get debugDevice => 'Gerät';

  @override
  String get debugDeviceName => 'Gerät';

  @override
  String get debugDevicePixelRatio => 'Geräte-Pixelverhältnis';

  @override
  String get debugDiagnosticCopied => 'Diagnosebericht in die Zwischenablage kopiert';

  @override
  String get debugDiagnosticReportHeading => '=== Prism-Diagnosebericht ===';

  @override
  String get debugEditValue => 'Wert bearbeiten';

  @override
  String get debugEmail => 'E-Mail';

  @override
  String get debugEmptyList => 'Leere Liste';

  @override
  String get debugEnvironment => 'Umgebung';

  @override
  String get debugError => 'Fehler';

  @override
  String get debugErrorCopied => 'Fehler kopiert';

  @override
  String get debugErrorStreakLost => 'Fehler, Serie verloren';

  @override
  String get debugErrorValue => 'Fehler';

  @override
  String get debugExportFile => 'Als Datei exportieren';

  @override
  String get debugFavouriteAdded => 'Zu Favoriten hinzugefügt';

  @override
  String get debugFilterByTag => 'Nach Tag filtern';

  @override
  String get debugFilterKeys => 'Schlüssel filtern';

  @override
  String get debugFingerprint => 'Fingerabdruck';

  @override
  String get debugFirestoreTelemetryDescription => 'Firestore-Lese- und Schreibvorgänge analysieren';

  @override
  String get debugFlagsReset => 'Debug-Schalter zurückgesetzt';

  @override
  String get debugForceCrash => 'Absturz erzwingen';

  @override
  String get debugForceCrashBody => 'Dadurch wird eine Ausnahme ausgelöst, um zu prüfen, ob Sentry Fehler meldet.';

  @override
  String get debugForceCrashDescription => 'Eine Ausnahme auslösen, um die Fehlererfassung durch Sentry zu testen';

  @override
  String get debugForceCrashTitle => 'Absturz erzwingen?';

  @override
  String debugGeneratedAt(String date) {
    return 'Erstellt: $date';
  }

  @override
  String get debugHardware => 'Hardware';

  @override
  String get debugIdentifier => 'Kennung';

  @override
  String get debugImageCacheCleared => 'Bild-Cache geleert';

  @override
  String get debugIsAdmin => 'Ist Admin';

  @override
  String get debugIsPremium => 'Hat Premium';

  @override
  String get debugLevel => 'Level';

  @override
  String get debugLightCard => 'Helle Karte';

  @override
  String get debugLoadingSearch => 'Suche wird geladen';

  @override
  String get debugLogDetail => 'Log-Details';

  @override
  String debugLogEntryCount(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Einträge',
      one: '$countString Eintrag',
    );
    return '$_temp0';
  }

  @override
  String get debugLoggedIn => 'Angemeldet';

  @override
  String get debugLoggingAndNetwork => 'Protokollierung und Netzwerk';

  @override
  String get debugLogicalSize => 'Logische Größe';

  @override
  String get debugLogs => 'Protokolle';

  @override
  String get debugLogsAppearHere => 'Während die App läuft, erscheinen hier Log-Einträge.';

  @override
  String get debugMaintenance => 'Wartung';

  @override
  String get debugManufacturer => 'Hersteller';

  @override
  String get debugMascot => 'Maskottchen';

  @override
  String get debugMessage => 'Nachricht';

  @override
  String get debugMixpanelEnabled => 'Mixpanel aktiviert';

  @override
  String get debugMixpanelTokenPresent => 'Mixpanel-Token vorhanden';

  @override
  String get debugModel => 'Modell';

  @override
  String get debugMoodCalm => 'Ruhig';

  @override
  String get debugMoodCelebrate => 'Feierlich';

  @override
  String get debugMoodCurious => 'Neugierig';

  @override
  String get debugMoodHappy => 'Fröhlich';

  @override
  String get debugMoodLove => 'Verliebt';

  @override
  String get debugMoodProud => 'Stolz';

  @override
  String get debugMoodSad => 'Traurig';

  @override
  String get debugMoodSleepy => 'Müde';

  @override
  String get debugMoodSurprised => 'Überrascht';

  @override
  String get debugMoodWorried => 'Besorgt';

  @override
  String get debugName => 'Name';

  @override
  String get debugNoKeysFound => 'Keine Schlüssel gefunden';

  @override
  String get debugNoLogs => 'Keine Logs';

  @override
  String get debugNoMatchingLogs => 'Kein Log-Eintrag entspricht den Filtern.';

  @override
  String get debugNotAvailable => 'Nicht verfügbar';

  @override
  String get debugNotSignedIn => 'Nicht angemeldet';

  @override
  String get debugNothingNew => 'Nichts Neues';

  @override
  String get debugOfflineStreakRisk => 'Offline, Serie gefährdet';

  @override
  String get debugPackage => 'Paket';

  @override
  String get debugPackageName => 'Paketname';

  @override
  String get debugPaintBaselines => 'Grundlinien anzeigen';

  @override
  String get debugPaintBaselinesDescription => 'Hilfslinien für Textgrundlinien anzeigen';

  @override
  String get debugPaintSize => 'Größen visualisieren';

  @override
  String get debugPaintSizeDescription => 'Layoutbegrenzungen aller Widgets anzeigen';

  @override
  String get debugPaintSizeWarning =>
      'Größenvisualisierung, Neuzeichnungs-Regenbogen und Grundlinien funktionieren nur in Debug- und Profile-Builds.';

  @override
  String get debugPerformanceOverlay => 'Performance-Anzeige';

  @override
  String get debugPerformanceOverlayDescription => 'Diagramme zur GPU- und CPU-Auslastung';

  @override
  String get debugPersistenceBackend => 'Speicher-Backend';

  @override
  String get debugPexelsKeyPresent => 'Pexels-Schlüssel vorhanden';

  @override
  String get debugPhysicalDevice => 'Ist ein physisches Gerät';

  @override
  String get debugPhysicalSize => 'Physische Größe';

  @override
  String get debugPlatform => 'Plattform';

  @override
  String get debugRcApiKeyPresent => 'RC-API-Schlüssel vorhanden';

  @override
  String get debugReduceMotionPose => 'Zeigt die Pose jeder Stimmung bei reduzierter Bewegung';

  @override
  String get debugRefresh => 'Aktualisieren';

  @override
  String get debugRemoteConfig => 'Remote Config';

  @override
  String get debugRemoteConfigUnavailable => 'Remote Config nicht verfügbar';

  @override
  String get debugRendering => 'Darstellung';

  @override
  String get debugRepaintRainbow => 'Neuzeichnungs-Regenbogen';

  @override
  String get debugRepaintRainbowDescription => 'Neu gezeichnete Bereiche in wechselnden Farben hervorheben';

  @override
  String get debugResetFlags => 'Alle Debug-Schalter zurücksetzen';

  @override
  String get debugResetFlagsDescription => 'Alle Schalter auf ihre Standardwerte zurücksetzen';

  @override
  String get debugSave => 'Speichern';

  @override
  String get debugSaveValueAsText => 'Beim Speichern wird der Wert als Text abgelegt.';

  @override
  String get debugScreen => 'Bildschirm';

  @override
  String get debugSdkInt => 'SDK-Integer';

  @override
  String get debugSearchLogs => 'Logs durchsuchen';

  @override
  String get debugSemanticsDebugger => 'Semantics-Debugger';

  @override
  String get debugSemanticsDebuggerDescription => 'Beschriftungen des Bedienungshilfen-Baums einblenden';

  @override
  String get debugSentryDsnPresent => 'Sentry-DSN vorhanden';

  @override
  String get debugSentryEnabled => 'Sentry aktiviert';

  @override
  String get debugSentryEnv => 'Sentry-Umgebung';

  @override
  String get debugSequence => 'Abfolge';

  @override
  String get debugShorebirdPatch => 'Shorebird-Patch';

  @override
  String get debugShowLogToasts => 'Log-Toasts anzeigen';

  @override
  String get debugShowLogToastsDescription => 'Log-Einträge kurz als Overlays einblenden';

  @override
  String get debugSimulateNoInternet => 'Keine Internetverbindung simulieren';

  @override
  String get debugSimulateNoInternetDescription => 'Überschreibt die Verbindungsprüfung und meldet Offline-Status';

  @override
  String get debugSpeed => 'Geschwindigkeit';

  @override
  String get debugStackTrace => 'Stacktrace';

  @override
  String get debugStackTraceCopied => 'Stacktrace kopiert';

  @override
  String get debugStagingPatches => 'Staging-Patches abrufen';

  @override
  String get debugStagingPatchesDescription =>
      'Den Shorebird-Staging-Kanal statt des stabilen Kanals prüfen. Zum Anwenden eines Patches neu starten.';

  @override
  String get debugStillPoses => 'Statische Posen';

  @override
  String get debugStorage => 'Speicher';

  @override
  String get debugStorageCleared => 'Gesamter Speicher geleert';

  @override
  String debugStorageKeyCount(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Schlüssel',
      one: '$countString Schlüssel',
    );
    return '$_temp0';
  }

  @override
  String get debugStorageNotInitialized => 'Speicher nicht initialisiert';

  @override
  String get debugStorageReadError => 'Speicher konnte nicht gelesen werden';

  @override
  String get debugStreakCoinsPurchase => 'Serie, Coins, Kauf';

  @override
  String get debugStreakKeptToday => 'Serie heute fortgesetzt';

  @override
  String get debugSubscriptionTier => 'Abostufe';

  @override
  String get debugSystemName => 'Systemname';

  @override
  String get debugSystemVersion => 'Systemversion';

  @override
  String get debugTime => 'Zeit';

  @override
  String get debugTitle => 'Debug';

  @override
  String get debugTools => 'Werkzeuge';

  @override
  String debugTypeName(String type) {
    return 'Typ: $type';
  }

  @override
  String get debugUser => 'Nutzer';

  @override
  String get debugUserId => 'Nutzer-ID';

  @override
  String get debugUsername => 'Nutzername';

  @override
  String get debugValue => 'Wert';

  @override
  String get debugVersion => 'Version';

  @override
  String get debugWallpaperSetSaved => 'Hintergrundbild festgelegt oder gespeichert';

  @override
  String get debugWotdNotification => 'Hintergrundbild des Tages, Benachrichtigung';

  @override
  String get deepLinkInputChooseImage => 'Bild auswählen';

  @override
  String get deepLinkInputChooseImageDescription => 'Wähle ein Bild aus deiner Galerie, um fortzufahren.';

  @override
  String get deepLinkInputClockPreviewTitle => 'Uhrvorschau';

  @override
  String get deepLinkInputEditTitle => 'Hintergrundbild bearbeiten';

  @override
  String get deepLinkInputFiltersTitle => 'Hintergrundbildfilter';

  @override
  String get deepLinkInputGalleryError => 'Deine Galerie konnte nicht geöffnet werden. Bitte versuch es erneut.';

  @override
  String get deepLinkInputLiveTitle => 'Live-Hintergrundbild';

  @override
  String get deepLinkInputLiveDescription =>
      'Wähle ein Foto aus deiner Galerie, um daraus ein Live-Hintergrundbild zu machen.';

  @override
  String get deepLinkInputPhotoPreviewTitle => 'Fotovorschau';

  @override
  String get deepLinkInputPositionTitle => 'Hintergrundbild positionieren';

  @override
  String get deepLinkInputUploadTitle => 'Hintergrundbild hochladen';

  @override
  String get deepLinkInputWallpaperPreviewTitle => 'Hintergrundbildvorschau';

  @override
  String get economyActivity => 'Aktivität';

  @override
  String get economyActivityEmptyMessage =>
      'Sieh dir ein Video an oder halte deine Serie aufrecht, um deine ersten Coins zu verdienen.';

  @override
  String get economyActivityLoadFailed => 'Aktivität konnte nicht geladen werden.';

  @override
  String get economyAdCreditFailure => 'Coins können gerade nicht gutgeschrieben werden.';

  @override
  String get economyAdDailyLimit => 'Tageslimit erreicht. Morgen geht\'s weiter.';

  @override
  String get economyAdNotCompleted => 'Die Werbung wurde nicht vollständig angesehen.';

  @override
  String get economyAdOffline => 'Du bist offline. Prüfe deine Verbindung und versuche es erneut.';

  @override
  String economyAdRewardDetails(int first, int reward, int maximum) {
    final intl.NumberFormat firstNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String firstString = firstNumberFormat.format(first);
    final intl.NumberFormat rewardNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String rewardString = rewardNumberFormat.format(reward);
    final intl.NumberFormat maximumNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String maximumString = maximumNumberFormat.format(maximum);

    return 'Beim ersten Mal heute +$firstString, danach +$rewardString. Bis zu $maximumString pro Tag.';
  }

  @override
  String get economyAdRewardPending =>
      'Wir konnten deine Belohnung noch nicht bestätigen. Die Coins kommen an, sobald du wieder online bist.';

  @override
  String get economyAdUnavailable => 'Gerade ist keine Werbung verfügbar. Versuch es später noch einmal.';

  @override
  String get economyAddPhotoBio => 'Foto und Bio hinzufügen';

  @override
  String get economyAddedToBalance => 'Deinem Guthaben hinzugefügt';

  @override
  String get economyAddedToCollection => 'Deiner Sammlung hinzugefügt';

  @override
  String get economyAddedToXp => 'Deinen XP hinzugefügt';

  @override
  String get economyAdsOffPrivacy => 'Werbung ist deaktiviert. Ändere das unter Einstellungen > Datenschutz.';

  @override
  String get economyAiBusyRefunded =>
      'Die KI ist gerade stark ausgelastet. Versuch es später noch einmal. Deine Coins wurden zurückerstattet.';

  @override
  String get economyAiChargeUnconfirmed =>
      'Die Abbuchung konnte nicht bestätigt werden. Abgezogene Coins werden zurückerstattet.';

  @override
  String get economyAiCheckStatus => 'Status prüfen';

  @override
  String economyAiCoinsNeeded(int cost, int balance) {
    final intl.NumberFormat costNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String costString = costNumberFormat.format(cost);
    final intl.NumberFormat balanceNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String balanceString = balanceNumberFormat.format(balance);

    return 'Du brauchst $costString Coins. Du hast $balanceString.';
  }

  @override
  String get economyAiConnectToGenerate =>
      'Keine Verbindung. Stell eine Internetverbindung her und versuche es erneut.';

  @override
  String get economyAiCouldNotConfirmSubmission =>
      'Die Einsendung konnte nicht bestätigt werden. Prüfe den Prüfstatus, bevor du es erneut versuchst.';

  @override
  String get economyAiCropMayDiffer => 'Der Zuschnitt kann auf deinem Gerät leicht abweichen.';

  @override
  String get aiLiveActivityGenerating => 'Dein Wallpaper wird erstellt';

  @override
  String get aiLiveActivityReady => 'Dein Wallpaper ist fertig';

  @override
  String get aiLiveActivityFailed => 'Konnte nicht erstellt werden';

  @override
  String get aiLiveActivityStale => 'Arbeitet noch daran';

  @override
  String get aiLiveActivityOpen => 'In Prism öffnen';

  @override
  String get aiResultApply => 'Übernehmen';

  @override
  String get aiResultEditPrompt => 'Prompt bearbeiten';

  @override
  String get aiSessionStripLabel => 'Wallpaper aus dieser Sitzung';

  @override
  String aiSessionTake(int index, int count) {
    final intl.NumberFormat indexNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String indexString = indexNumberFormat.format(index);
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Version $indexString von $countString';
  }

  @override
  String get aiFollowUpWatercolour => 'Als Aquarell';

  @override
  String get aiFollowUpNight => 'Nachtversion';

  @override
  String get aiFollowUpMinimal => 'Minimalistischer';

  @override
  String get aiFollowUpWarmer => 'Wärmer';

  @override
  String get aiFollowUpDepth => 'Mehr Tiefe';

  @override
  String aiFollowUpCostLabel(int cost) {
    final intl.NumberFormat costNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String costString = costNumberFormat.format(cost);

    return 'Jede neue Version kostet $costString Coins';
  }

  @override
  String get aiFollowUpConfirmTitle => 'Neue Version erstellen?';

  @override
  String aiFollowUpConfirmBody(int cost) {
    final intl.NumberFormat costNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String costString = costNumberFormat.format(cost);

    return 'Eine Folgeversion erstellt ein neues Wallpaper aus diesem. Jede kostet $costString Coins.';
  }

  @override
  String get aiFollowUpConfirmAction => 'Erstellen';

  @override
  String get economyAiDailyLimit => 'Du hast das heutige KI-Limit erreicht.';

  @override
  String get economyAiDescribeChanges =>
      'Beschreibe, was anders sein soll, zum Beispiel Farben, Stimmung oder Details.';

  @override
  String get economyAiDescribeScene => 'Beschreibe eine Szene, die erstellt werden soll.';

  @override
  String get economyAiDownloadFailed => 'Download fehlgeschlagen. Bitte versuche es erneut.';

  @override
  String economyAiFailureWithRefund(String message, String state) {
    String _temp0 = intl.Intl.selectLogic(state, {
      'refunded': ' Coins erstattet.',
      'pending': ' Rückerstattung ausstehend.',
      'other': ' Rückerstattung konnte nicht abgeschlossen werden.',
    });
    return '$message$_temp0';
  }

  @override
  String get economyAiGenerate => 'Erstellen';

  @override
  String get economyAiGenerateAnother => 'Weiteres erstellen';

  @override
  String get economyAiGenerateFailed => 'Das Erstellen ist gerade nicht möglich. Versuch es erneut.';

  @override
  String get economyAiGenerateGenericFailure => 'Etwas ist schiefgelaufen. Versuch es erneut.';

  @override
  String get economyAiGeneratedWallpaper => 'Erstelltes Hintergrundbild';

  @override
  String economyAiGenerationFrom(String date) {
    return 'Erstellt am $date';
  }

  @override
  String get economyAiGenerationRollingOut =>
      'Die KI-Erstellung wird gerade schrittweise freigeschaltet. Versuch es bald noch einmal.';

  @override
  String get economyAiGenerationTime => 'Dauert etwa 20 Sekunden';

  @override
  String get economyAiHistoryEmpty =>
      'Hier erscheint jedes Hintergrundbild, das du erstellst. So kannst du es vergleichen oder zurückwechseln.';

  @override
  String get economyAiHistoryFailed => 'Verlauf konnte nicht geladen werden. Zieh zum Aktualisieren nach unten.';

  @override
  String get economyAiMatchingScreenSize => 'An deine Bildschirmgröße anpassen…';

  @override
  String get economyAiApplyingStyle => 'Dein Stil wird angewendet…';

  @override
  String get economyAiFinalizingWallpaper => 'Dein Hintergrundbild wird fertiggestellt…';

  @override
  String get economyAiRemixHint => 'Dunklerer Himmel, wärmere Farben, weichere Kanten…';

  @override
  String economyAiNeedCoinsToGenerate(int cost) {
    final intl.NumberFormat costNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String costString = costNumberFormat.format(cost);

    return 'Zum Erstellen brauchst du $costString Coins.';
  }

  @override
  String economyNeedMoreCoins(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Dir fehlen noch $countString Coins.',
      one: 'Dir fehlt noch $countString Coin.',
    );
    return '$_temp0';
  }

  @override
  String get economyAiNoConnection => 'Keine Verbindung. Prüfe dein Netzwerk und versuche es erneut.';

  @override
  String get economyAiNoConnectionRetry => 'Keine Verbindung. Versuch es erneut.';

  @override
  String get economyAiOfflineHistory =>
      'Du bist offline oder das Netzwerk ist ausgefallen. Zieh zum Aktualisieren nach unten, wenn du wieder online bist.';

  @override
  String get economyAiOfflineSavedHistory => 'Du bist offline. Dein gespeicherter Verlauf ist weiterhin verfügbar.';

  @override
  String get economyAiPaymentCheckFailed => 'Zahlung konnte nicht geprüft werden. Deine Coins werden zurückerstattet.';

  @override
  String get economyAiPreparingShare => 'Teilen wird vorbereitet';

  @override
  String get economyAiPromptBlocked => 'Diese Beschreibung ist nicht zulässig.';

  @override
  String get economyAiPromptBlockedNoCoins =>
      'Diese Beschreibung ist nicht zulässig. Ändere sie und versuche es erneut. Es wurden keine Coins verwendet.';

  @override
  String economyAiPromptTooLong(int maximum) {
    final intl.NumberFormat maximumNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String maximumString = maximumNumberFormat.format(maximum);

    return 'Die Beschreibung ist zu lang (maximal $maximumString Zeichen).';
  }

  @override
  String get economyAiQuality => 'Qualität';

  @override
  String get economyAiQualityBalanced => 'Ausgewogen';

  @override
  String get economyAiQualityFast => 'Schnell';

  @override
  String get economyAiQualityHigh => 'Hohe Qualität';

  @override
  String economyAiQualitySemantics(String quality, int cost) {
    final intl.NumberFormat costNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String costString = costNumberFormat.format(cost);

    return '$quality, $costString Coins';
  }

  @override
  String get economyAiRecent => 'Zuletzt verwendet';

  @override
  String get economyAiRefineExplanation =>
      'Beschreibe, was sich ändern soll. So entsteht mit derselben Beschreibung und einem neuen Seed ein neues Hintergrundbild, das ganz anders aussehen kann.';

  @override
  String get economyAiResultBlocked => 'Das Ergebnis wurde blockiert. Versuch es mit einer anderen Beschreibung.';

  @override
  String economyAiRolloutBody(int percent) {
    final intl.NumberFormat percentNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String percentString = percentNumberFormat.format(percent);

    return 'Für $percentString% der Konten ist es bereits verfügbar. Versuch es bald noch einmal.';
  }

  @override
  String get economyAiRolloutTitle => 'KI-Hintergrundbilder werden nach und nach freigeschaltet';

  @override
  String get economyAiSave => 'Speichern';

  @override
  String get economyAiSaveFailed => 'Datei konnte nicht gespeichert werden. Versuch es erneut.';

  @override
  String get economyAiSceneIdea => 'Szenenidee';

  @override
  String get economyAiSceneIdeaMessage => 'Diese Szene in deiner Beschreibung verwenden (bearbeitbar)';

  @override
  String get economyAiSetAsWallpaper => 'Als Hintergrundbild festlegen';

  @override
  String get economyAiShare => 'Teilen';

  @override
  String get economyAiShareFailed => 'Teilen fehlgeschlagen. Bitte versuche es erneut.';

  @override
  String get economyAiShareReviewNotice =>
      'Moderator:innen prüfen Einsendungen, bevor sie auf Prism erscheinen. Teile nur Werke, an denen du die Rechte hast.';

  @override
  String get economyAiShareWithCommunity => 'Mit der Community teilen?';

  @override
  String get economyAiShuffle => 'Mischen';

  @override
  String get economyAiShuffleMessage => 'Eine neue Beispielbeschreibung anzeigen';

  @override
  String get economyAiStillWorking => 'Dein letztes Bild wird noch erstellt.';

  @override
  String get economyAiStyle => 'Stil';

  @override
  String get economyAiStyleAbstract => 'Abstrakt';

  @override
  String get economyAiStyleAnime => 'Anime';

  @override
  String get economyAiStyleCyberpunk => 'Cyberpunk';

  @override
  String get economyAiStyleMeshGradient => 'Mesh-Verlauf';

  @override
  String get economyAiStyleMinimal => 'Minimalistisch';

  @override
  String get economyAiStyleNature => 'Natur';

  @override
  String economyAiStyleSemantics(String style) {
    return 'Stil: $style';
  }

  @override
  String get economyAiStyleSheetTitle => 'Wähle einen Stil';

  @override
  String get economyAiStyleSheetSubject =>
      'Jede Vorschau zeigt dieselbe Szene: ein Leuchtturm auf einer Klippe in der Dämmerung.';

  @override
  String get economyAiStyleWatercolor => 'Aquarell';

  @override
  String get economyAiStyleSpace => 'Weltraum';

  @override
  String get economyAiStyleSynthwave => 'Synthwave';

  @override
  String get economyAiStylePixelArt => 'Pixel Art';

  @override
  String get economyAiStyleRender3d => '3D-Rendering';

  @override
  String get economyAiStyleOilPainting => 'Ölgemälde';

  @override
  String get economyAiStyleUkiyoE => 'Ukiyo-e';

  @override
  String get economyAiSubmissionUnconfirmed =>
      'Der Status der Einsendung ist unbestätigt. Prüfe ihn, bevor du es erneut versuchst.';

  @override
  String get economyAiSubmitDisabled => 'KI-Einsendungen sind derzeit deaktiviert.';

  @override
  String get economyAiSubmitFailed => 'Einsendung fehlgeschlagen. Bitte versuche es erneut.';

  @override
  String get economyAiSubmitForReview => 'Zur Prüfung durch die Community einreichen';

  @override
  String get economyAiSubmitStatusUnconfirmed =>
      'Der Status der Einsendung ist unbestätigt. Prüfe den Prüfstatus, bevor du es erneut versuchst.';

  @override
  String get economyAiSubmittedForReview => 'Zur Prüfung eingereicht.';

  @override
  String get economyAiTryAgain => 'Erneut versuchen';

  @override
  String get economyAiTryAnother => 'Andere ausprobieren';

  @override
  String get economyAiTryAnotherVersion => 'Andere Version ausprobieren';

  @override
  String get economyAiUnavailableBody => 'Wir haben die Funktion kurzzeitig deaktiviert. Schau bald wieder vorbei.';

  @override
  String get economyAiUnavailableTitle => 'KI-Hintergrundbilder sind vorübergehend deaktiviert';

  @override
  String economyAiVariationTooLong(int maximum) {
    final intl.NumberFormat maximumNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String maximumString = maximumNumberFormat.format(maximum);

    return 'Die Beschreibung ist zu lang (maximal $maximumString Zeichen).';
  }

  @override
  String get economyAiVariationUnavailable => '„Andere ausprobieren“ ist gerade nicht verfügbar.';

  @override
  String get economyAiWallpaper => 'KI-Hintergrundbild';

  @override
  String get economyAiWatermarkNote => 'Kostenlose Bilder tragen ein Prism-Wasserzeichen. Mit Pro wird es entfernt.';

  @override
  String get economyAllRankRewardsCollected => 'Alle Rangbelohnungen abgeholt';

  @override
  String get economyAllSpinsUsed => 'Alle Drehungen verbraucht';

  @override
  String get economyBackTomorrow => 'Morgen wieder da';

  @override
  String get economyBadge => 'Abzeichen';

  @override
  String get economyBadgeAiArtist => 'KI-Künstler:in';

  @override
  String get economyBadgeAiArtistDescription => '10 KI-Hintergrundbilder erstellen';

  @override
  String get economyBadgeArtCurator => 'Kunstkurator:in';

  @override
  String get economyBadgeArtCuratorDescription => '50 Hintergrundbilder favorisieren';

  @override
  String get economyBadgeCollector => 'Sammler:in';

  @override
  String get economyBadgeCollectorDescription => '10 Hintergrundbilder favorisieren';

  @override
  String get economyBadgeCreator => 'Creator';

  @override
  String get economyBadgeCreatorDescription => 'Ein Hintergrundbild genehmigen lassen';

  @override
  String get economyBadgeDescription => 'Ein Abzeichen in Prism';

  @override
  String get economyBadgeEarned => 'Abzeichen verdient';

  @override
  String economyBadgeEarnedCount(int count, int total) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);
    final intl.NumberFormat totalNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return '$countString von $totalString verdient';
  }

  @override
  String economyBadgeName(String name) {
    return 'Abzeichen „$name“';
  }

  @override
  String get economyBadgePrismVeteran => 'Prism-Veteran:in';

  @override
  String get economyBadgePrismVeteranDescription => 'Prism 30 Tage lang nutzen und eine 7-Tage-Serie erreichen';

  @override
  String get economyBadgeProfileComplete => 'Profil vollständig';

  @override
  String get economyBadgeProfileCompleteDescription => 'Foto, Benutzername, Bio und Link hinzufügen';

  @override
  String economyBadgeSemantics(String name, String status, String description) {
    return '$name, $status. $description';
  }

  @override
  String get economyBadgeSocialButterfly => 'Kontaktfreudig';

  @override
  String get economyBadgeSocialButterflyDescription => '10 Creator folgen';

  @override
  String get economyBadgeStatusEarned => 'Verdient';

  @override
  String get economyBadgeStatusLocked => 'Gesperrt';

  @override
  String get economyBadgeStreakMaster => 'Serienprofi';

  @override
  String get economyBadgeStreakMasterDescription => 'Eine 28-Tage-Serie erreichen';

  @override
  String get economyBadgeWeekWarrior => 'Wochenkrieger:in';

  @override
  String get economyBadgeWeekWarriorDescription => 'Eine 7-Tage-Serie erreichen';

  @override
  String get economyBadges => 'Abzeichen';

  @override
  String economyBalanceSemantics(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString Prism Coins';
  }

  @override
  String economyBestStreak(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$countString Tage', one: '1 Tag');
    return 'Beste Serie: $_temp0';
  }

  @override
  String get economyBoost => 'Boost';

  @override
  String economyBoostInfo(int amount) {
    final intl.NumberFormat amountNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String amountString = amountNumberFormat.format(amount);

    return 'Setze eines deiner genehmigten Hintergrundbilder an den Anfang der Trendseite. Ein Boost kostet $amountString Coins. Öffne dein Hintergrundbild und tippe auf „Boost“.';
  }

  @override
  String get economyBuildStreakDaily => 'Öffne Prism jeden Tag, um deine Serie aufzubauen.';

  @override
  String get economyBuy => 'Kaufen';

  @override
  String get economyBuyPremium => 'Premium kaufen';

  @override
  String get economyCancel => 'Abbrechen';

  @override
  String get economyChestBonusDone => 'Bonus-Aufgabe erledigt: Deine Coins wurden verdoppelt.';

  @override
  String get economyChestBonusToDouble => 'Erledige zuerst die heutige Bonus-Aufgabe, um deine Coins zu verdoppeln.';

  @override
  String economyChestBoosterSemantics(String title, String caption) {
    return '$title. $caption';
  }

  @override
  String economyChestCoinsPrize(int coins) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    String _temp0 = intl.Intl.pluralLogic(coins, locale: localeName, other: '$coinsString Coins', one: '1 Coin');
    return '$_temp0';
  }

  @override
  String get economyChestDoFirst => 'Erledige das zuerst, um deine Truhe zu verdoppeln';

  @override
  String get economyChestDoubled => 'Truhe verdoppelt';

  @override
  String get economyChestDoubledByBonus => ' Durch deine Bonus-Aufgabe verdoppelt.';

  @override
  String get economyChestFreeToday => 'Heute kostenlos';

  @override
  String economyChestNeedCoins(int price, int balance) {
    final intl.NumberFormat priceNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String priceString = priceNumberFormat.format(price);
    final intl.NumberFormat balanceNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String balanceString = balanceNumberFormat.format(balance);

    return 'Die Truhe kostet $priceString Coins. Du hast $balanceString. Sieh dir ein Video an, um mehr zu verdienen.';
  }

  @override
  String economyChestNewCosmetic(String kind, String name) {
    return 'neues $kind: $name';
  }

  @override
  String economyChestNewKind(String kind) {
    return 'Neu: $kind';
  }

  @override
  String get economyChestOpenFailed => 'Prism konnte nicht erreicht werden. Versuch es erneut.';

  @override
  String economyChestOpenFor(int price, int count) {
    final intl.NumberFormat priceNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String priceString = priceNumberFormat.format(price);
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$countString Aufgaben', one: '1 Aufgabe');
    return 'Öffne sie für $priceString Coins oder erledige noch $_temp0, um sie kostenlos zu öffnen.';
  }

  @override
  String get economyChestOpened => 'Geöffnet';

  @override
  String get economyChestOpenedDoubledTomorrow => 'Geöffnet und verdoppelt. Morgen gibt es eine neue.';

  @override
  String economyChestOpenedReset(String time) {
    return 'Geöffnet. Eine neue Truhe gibt es in $time.';
  }

  @override
  String get economyChestOpenedTomorrow => 'Geöffnet. Morgen gibt es eine neue Truhe.';

  @override
  String get economyChestOwnCosmeticCoins => 'Du besitzt alle kosmetischen Extras. Deshalb gibt es Coins.';

  @override
  String get economyChestOwnEveryCosmetic => 'Du besitzt alle kosmetischen Extras.';

  @override
  String get economyChestPriceChanged => 'Der Preis hat sich geändert. Prüfe ihn und öffne die Truhe erneut.';

  @override
  String economyChestPriceFreeAfter(int price, int count) {
    final intl.NumberFormat priceNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String priceString = priceNumberFormat.format(price);
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString weiteren Aufgaben',
      one: '1 weiteren Aufgabe',
    );
    return '$priceString Coins oder kostenlos nach $_temp0';
  }

  @override
  String economyChestPrizeSemantics(String tier, String prize, String doubled, int xp) {
    final intl.NumberFormat xpNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String xpString = xpNumberFormat.format(xp);

    String _temp0 = intl.Intl.selectLogic(doubled, {'true': ' Durch deine Bonus-Aufgabe verdoppelt.', 'other': ''});
    String _temp1 = intl.Intl.pluralLogic(
      xp,
      locale: localeName,
      other: ' Dazu $xpString XP.',
      one: ' Dazu 1 XP.',
      zero: '',
    );
    return '$tier. Du hast $prize gewonnen.$_temp0$_temp1';
  }

  @override
  String get economyChestQuestsFree => 'Durch deine Aufgaben ist sie heute kostenlos.';

  @override
  String get economyChestReady => 'Bereit zum Öffnen';

  @override
  String economyChestReadyPaid(int done, int total) {
    final intl.NumberFormat doneNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String doneString = doneNumberFormat.format(done);
    final intl.NumberFormat totalNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return 'Bereit zum Öffnen. $doneString von $totalString Aufgaben erledigt';
  }

  @override
  String economyChestResetHours(int hours) {
    final intl.NumberFormat hoursNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String hoursString = hoursNumberFormat.format(hours);

    return '$hoursString Std.';
  }

  @override
  String economyChestResetHoursMinutes(int hours, int minutes) {
    final intl.NumberFormat hoursNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String hoursString = hoursNumberFormat.format(hours);
    final intl.NumberFormat minutesNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String minutesString = minutesNumberFormat.format(minutes);

    return '$hoursString Std. $minutesString Min.';
  }

  @override
  String economyChestResetMinutes(int minutes) {
    final intl.NumberFormat minutesNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String minutesString = minutesNumberFormat.format(minutes);

    return '$minutesString Min.';
  }

  @override
  String get economyChestTierCommon => 'Gewöhnlich';

  @override
  String get economyChestTierEpic => 'Episch';

  @override
  String get economyChestTierLegendary => 'Legendär';

  @override
  String get economyChestTierRare => 'Selten';

  @override
  String economyChestXpLine(int xp) {
    final intl.NumberFormat xpNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String xpString = xpNumberFormat.format(xp);

    return 'Beim Öffnen erhältst du $xpString XP.';
  }

  @override
  String get economyClaimedTodayDay7Chest => 'Für heute bist du fertig. Komm morgen für deine Truhe an Tag 7 wieder.';

  @override
  String economyClaimedTodayReward(int coins) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    return 'Für heute bist du fertig. Komm morgen für +$coinsString Coins wieder.';
  }

  @override
  String get economyClosePreview => 'Vorschau schließen';

  @override
  String economyCoinActivitySemantics(String label, String date, String amount, int coins) {
    String _temp0 = intl.Intl.pluralLogic(coins, locale: localeName, other: 'Coins', one: 'Coin');
    return '$label, $date, $amount $_temp0';
  }

  @override
  String economyCoinBalance(int balance) {
    final intl.NumberFormat balanceNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String balanceString = balanceNumberFormat.format(balance);

    return 'Guthaben $balanceString';
  }

  @override
  String economyCoinGateRefundUnconfirmed(String action) {
    return '$action. Deine Rückerstattung konnte nicht bestätigt werden.';
  }

  @override
  String economyCoinGateRefunded(String action, int coins) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    String _temp0 = intl.Intl.pluralLogic(
      coins,
      locale: localeName,
      other: '$coinsString Coins erstattet.',
      one: '1 Coin erstattet.',
    );
    return '$action. $_temp0';
  }

  @override
  String get economyCoinHistoryEarned => 'Verdient';

  @override
  String get economyCoinHistoryEmpty => 'Noch keine Coin-Aktivitäten.';

  @override
  String get economyCoinHistoryLoadFailed => 'Dein Coin-Verlauf konnte nicht geladen werden.';

  @override
  String get economyCoinHistoryNoLoadedRows => 'In den bisher geladenen Einträgen ist nichts zu sehen.';

  @override
  String get economyCoinHistoryNothingHere => 'Hier gibt es noch nichts.';

  @override
  String get economyCoinHistoryRefunds => 'Rückerstattungen';

  @override
  String economyCoinHistoryRowSemantics(
    String label,
    String hasDescription,
    String description,
    String date,
    String amount,
    int coins,
    String balance,
  ) {
    String _temp0 = intl.Intl.selectLogic(hasDescription, {'true': ', $description', 'other': ''});
    String _temp1 = intl.Intl.pluralLogic(coins, locale: localeName, other: 'Coins', one: 'Coin');
    return '$label$_temp0, $date, $amount $_temp1, $balance';
  }

  @override
  String get economyCoinHistorySpent => 'Ausgegeben';

  @override
  String get economyCoinHistoryTitle => 'Coin-Verlauf';

  @override
  String get economyCoinSpendFailed => 'Coins können gerade nicht verarbeitet werden.';

  @override
  String economyCoins(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$countString Coins', one: '1 Coin');
    return '$_temp0';
  }

  @override
  String get economyCoinsAreYoursToSpend => 'Du kannst deine Coins ausgeben';

  @override
  String economyCoinsEarned(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$countString Coins', one: '1 Coin');
    return '+$_temp0';
  }

  @override
  String economyCoinReward(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '+$countString';
  }

  @override
  String economyCoinsRange(int minimum, int maximum) {
    final intl.NumberFormat minimumNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String minimumString = minimumNumberFormat.format(minimum);
    final intl.NumberFormat maximumNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String maximumString = maximumNumberFormat.format(maximum);

    return '+$minimumString bis +$maximumString';
  }

  @override
  String get economyCoinsSpendingDetails =>
      'Mit Coins bezahlst du Hintergrundbilder, Tools und Shop-Artikel. XP zeigen deinen Fortschritt und sind kein ausgebbares Guthaben. Wenn du Coins ausgibst, sinken deine XP nicht.';

  @override
  String get economyCoinsWhatYouCanDo => 'Was du damit machen kannst';

  @override
  String get economyCoinsWord => 'Coins';

  @override
  String economyCollectionItemSemantics(String category, String status, String caption) {
    return '$category, $status. $caption';
  }

  @override
  String economyCollectionKeepStreakMessage(int days, int coins, String hasCoins) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String daysString = daysNumberFormat.format(days);
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    String _temp0 = intl.Intl.selectLogic(hasCoins, {
      'true': ', oder nutze $coinsString Coins, um es jetzt freizuschalten',
      'other': '',
    });
    return 'Halte deine Serie $daysString Tage lang aufrecht, um dieses Hintergrundbild freizuschalten$_temp0.';
  }

  @override
  String get economyCollectionLoadFailed => 'Diese Sammlung konnte nicht geladen werden.';

  @override
  String economyCollectionNeedCoinsMessage(int coins) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    return 'Du brauchst $coinsString Coins, um dieses Hintergrundbild freizuschalten.';
  }

  @override
  String get economyCollectionRequirementsUnmet => 'Dieses Hintergrundbild ist noch nicht verfügbar.';

  @override
  String get economyCollectionStillLocked => 'Noch gesperrt';

  @override
  String economyCollectionUnlockedAtDays(int days) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String daysString = daysNumberFormat.format(days);

    return 'Mit einer $daysString-Tage-Serie freigeschaltet';
  }

  @override
  String get economyCollectionUnlockedWithCoins => 'Mit Coins freigeschaltet';

  @override
  String economyCollectionUnlocksAtCoins(int coins) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    return 'Für $coinsString Coins freischaltbar';
  }

  @override
  String economyCollectionUnlocksAtDays(int days) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String daysString = daysNumberFormat.format(days);

    return 'Mit einer $daysString-Tage-Serie freischaltbar';
  }

  @override
  String get economyCompleteProfile => 'Vervollständige dein Profil';

  @override
  String get economyCosmetic => 'kosmetisches Extra';

  @override
  String get economyCosmeticAppIcon => 'App-Symbol';

  @override
  String get economyCosmeticFrame => 'Rahmen';

  @override
  String get economyCosmeticNameGlow => 'Namensleuchten';

  @override
  String get economyCosmeticTheme => 'Design';

  @override
  String economyCountdownDaysHours(int days, int hours) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String daysString = daysNumberFormat.format(days);
    final intl.NumberFormat hoursNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String hoursString = hoursNumberFormat.format(hours);

    return '$daysString T. $hoursString Std.';
  }

  @override
  String economyCountdownHoursMinutes(int hours, int minutes) {
    final intl.NumberFormat hoursNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String hoursString = hoursNumberFormat.format(hours);
    final intl.NumberFormat minutesNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String minutesString = minutesNumberFormat.format(minutes);

    return '$hoursString Std. $minutesString Min.';
  }

  @override
  String economyCountdownMinutes(int minutes) {
    final intl.NumberFormat minutesNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String minutesString = minutesNumberFormat.format(minutes);

    return '$minutesString Min.';
  }

  @override
  String get economyCreatorApprovedWalls => 'Genehmigte Hintergrundbilder';

  @override
  String get economyCreatorIntro =>
      'Verdiene XP, wenn deine Hintergrundbilder genehmigt werden und neue Mitglieder sie favorisieren. Dein Fortschritt wird nach deinem ersten qualifizierenden Beitrag angezeigt.';

  @override
  String economyCreatorMilestoneProgress(String label, int current, int target) {
    final intl.NumberFormat currentNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String currentString = currentNumberFormat.format(current);
    final intl.NumberFormat targetNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String targetString = targetNumberFormat.format(target);

    return '$label: $currentString / $targetString';
  }

  @override
  String economyCreatorMilestoneSemantics(String label) {
    return 'Meilenstein: $label';
  }

  @override
  String get economyCreatorMilestones => 'Creator-Meilensteine';

  @override
  String economyCreatorMilestonesComplete(String label) {
    return 'Meilensteine für $label abgeschlossen';
  }

  @override
  String economyCreatorNewMembersThisWeek(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Diese Woche haben $countString neue Mitglieder deine Hintergrundbilder favorisiert.';
  }

  @override
  String economyCreatorNextMilestone(int xp) {
    final intl.NumberFormat xpNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String xpString = xpNumberFormat.format(xp);

    return 'Nächster Meilenstein: +$xpString XP';
  }

  @override
  String economyCreatorProgressSemantics(int current, int target) {
    final intl.NumberFormat currentNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String currentString = currentNumberFormat.format(current);
    final intl.NumberFormat targetNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String targetString = targetNumberFormat.format(target);

    return '$currentString von $targetString';
  }

  @override
  String get economyCreatorQualifyingMembers => 'Qualifizierende Mitglieder';

  @override
  String get economyCreatorRefresh => 'Fortschritt aktualisieren';

  @override
  String get economyCreatorRefreshing => 'Creator-Fortschritt wird aktualisiert…';

  @override
  String get economyCreatorRules =>
      'Genehmigte Hintergrundbilder müssen eigene, teilnahmeberechtigte Uploads sein. Ältere Uploads zählen möglicherweise nicht, wenn Prism den ursprünglichen Upload nicht verifizieren kann. Jedes andere Mitglied zählt über alle deine teilnahmeberechtigten Werke hinweg einmal, wenn es erstmals ein qualifizierendes Hintergrundbild favorisiert. Das Mitglied muss angemeldet sein, eine bestätigte E-Mail-Adresse und ein mindestens sieben Tage altes Konto haben. Deine eigenen Favoriten zählen nicht. Die Zahlen zeigen vergangene Aktivitäten, nicht dein aktuelles Publikum. Wenn Favoriten entfernt werden, gehen XP nicht verloren. Für Creator-Meilensteine gibt es zusätzliche XP. Die Wochen laufen von Montag bis Sonntag nach UTC. Verspätete Aktivitäten können in einer späteren Woche erscheinen.';

  @override
  String get economyCreatorSavedRefresh => 'Fortschritt gespeichert. Aktualisiere ihn, um die neuesten Werte zu sehen.';

  @override
  String get economyCreatorSavedUnavailable => 'Fortschritt gespeichert. Aktualisieren ist nicht verfügbar.';

  @override
  String economyCreatorThisWeekSummary(int walls, int xp) {
    final intl.NumberFormat wallsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String wallsString = wallsNumberFormat.format(walls);
    final intl.NumberFormat xpNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String xpString = xpNumberFormat.format(xp);

    return '$wallsString teilnahmeberechtigte Hintergrundbilder genehmigt · $xpString Meilenstein-XP';
  }

  @override
  String economyCreatorTrackingSince(String date) {
    return 'Erfasst seit $date UTC';
  }

  @override
  String get economyCreatorUnavailable => 'Creator-Fortschritt ist nicht verfügbar.';

  @override
  String economyCreatorWeekRange(String start, String end) {
    return '$start – $end UTC';
  }

  @override
  String economyCreatorWeekSummary(int walls, int members, int xp) {
    final intl.NumberFormat wallsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String wallsString = wallsNumberFormat.format(walls);
    final intl.NumberFormat membersNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String membersString = membersNumberFormat.format(members);
    final intl.NumberFormat xpNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String xpString = xpNumberFormat.format(xp);

    return '$wallsString teilnahmeberechtigte Hintergrundbilder genehmigt · $membersString neue qualifizierende Mitglieder · $xpString Meilenstein-XP';
  }

  @override
  String get economyCreatorWhatCounts => 'Was zählt und Verlauf';

  @override
  String get economyDailyChest => 'Tägliche Truhe';

  @override
  String economyDailyChestSemantics(String state, String caption, String hasXp, String xpLine) {
    String _temp0 = intl.Intl.selectLogic(hasXp, {'true': '. $xpLine', 'other': ''});
    return 'Tägliche Truhe, $state. $caption$_temp0';
  }

  @override
  String get economyDailyChestTitle => 'Tägliche Truhe';

  @override
  String get economyDailyQuests => 'Tägliche Aufgaben';

  @override
  String get economyDailyStreak => 'Tägliche Serie';

  @override
  String get economyDay7Chest => 'Truhe an Tag 7';

  @override
  String economyDayLabel(int day) {
    final intl.NumberFormat dayNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String dayString = dayNumberFormat.format(day);

    return 'Tag $dayString';
  }

  @override
  String economyDayStreakMilestone(int days) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String daysString = daysNumberFormat.format(days);

    return '$daysString-Tage-Serie!';
  }

  @override
  String economyDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: 'Tage', one: 'Tag');
    return '$_temp0';
  }

  @override
  String economyDaysAgo(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$countString Tagen', one: '1 Tag');
    return 'Vor $_temp0';
  }

  @override
  String get economyDownload => 'Herunterladen';

  @override
  String get economyDownloadAccountChanged => 'Konto gewechselt. Bitte speichere es erneut.';

  @override
  String get economyDownloadAgain => 'Erneut herunterladen';

  @override
  String economyDownloadAgainCost(int cost) {
    final intl.NumberFormat costNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String costString = costNumberFormat.format(cost);

    return 'Erneut herunterladen (-$costString Coins)';
  }

  @override
  String get economyDownloadAlreadyInDownloads => 'Bereits in den Downloads';

  @override
  String economyDownloadCoinsNeeded(int missing, int reward, String watch, String adState) {
    final intl.NumberFormat missingNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String missingString = missingNumberFormat.format(missing);
    final intl.NumberFormat rewardNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String rewardString = rewardNumberFormat.format(reward);

    String _temp0 = intl.Intl.selectLogic(watch, {'true': ' Pro Werbung erhältst du $rewardString.', 'other': ''});
    String _temp1 = intl.Intl.selectLogic(adState, {
      'disabled': ' Werbung ist deaktiviert. Ändere das unter Einstellungen > Datenschutz.',
      'limit': ' Tageslimit erreicht. Morgen geht\'s weiter.',
      'noFill': ' Gerade gibt es keine Werbung. Versuch es in ein paar Minuten noch einmal.',
      'other': '',
    });
    return 'Du brauchst noch $missingString Coins, um dieses Hintergrundbild zu speichern.$_temp0$_temp1';
  }

  @override
  String economyDownloadCost(String label, int cost) {
    final intl.NumberFormat costNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String costString = costNumberFormat.format(cost);

    return '$label · $costString';
  }

  @override
  String economyDownloadCostSemantics(String label, int cost) {
    final intl.NumberFormat costNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String costString = costNumberFormat.format(cost);

    return '$label. Kostet $costString Coins';
  }

  @override
  String get economyDownloadFailedLabel => 'Download fehlgeschlagen';

  @override
  String economyDownloadFreeDownloadsLeftSemantics(String label, int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString kostenlose Downloads',
      one: '1 kostenloser Download',
    );
    return '$label. Kostenlos, noch $_temp0';
  }

  @override
  String economyDownloadFreeFor(String label) {
    return '$label · Kostenlos';
  }

  @override
  String economyDownloadFreeLeftFor(String label, int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$label · Kostenlos · noch $countString';
  }

  @override
  String economyDownloadFreeOwnedSemantics(String label) {
    return '$label. Kostenlos, dieses Hintergrundbild gehört dir';
  }

  @override
  String economyDownloadFreeWithPassSemantics(String label) {
    return '$label. Mit deinem Pass kostenlos';
  }

  @override
  String get economyDownloadFreeWithPro => 'Mit Pro kostenlos';

  @override
  String economyDownloadFreeWithProSemantics(String label) {
    return '$label. Mit Pro kostenlos';
  }

  @override
  String get economyDownloadLinkUnavailable => 'Kein Download-Link verfügbar.';

  @override
  String get economyDownloadProGuestMessage =>
      'Melde dich an, um dieses Hintergrundbild mit Coins zu speichern, oder hol dir Prism Pro.';

  @override
  String get economyDownloadSaveLocalCopy => 'Lokale Kopie speichern';

  @override
  String get economyDownloadSaved => 'Gespeichert';

  @override
  String get economyDownloadSavedBefore => 'Du hast dieses Hintergrundbild bereits gespeichert.';

  @override
  String get economyDownloadSavedInDownloads => 'Gespeichert. Bereits in den Downloads';

  @override
  String get economyDownloadThisWallpaper => 'Dieses Hintergrundbild herunterladen';

  @override
  String get economyDownloadWaitForCurrent => 'Warte, bis der Download abgeschlossen ist!';

  @override
  String get economyDownloadWatchAdMessage =>
      'Sieh dir eine kurze Werbeanzeige an, um dieses Hintergrundbild herunterzuladen.';

  @override
  String get economyDownloadWatchAdPrivacyMessage =>
      'Sieh dir eine kurze Werbeanzeige an, um dieses Hintergrundbild herunterzuladen. Werbung ist deaktiviert. Ändere das unter Einstellungen > Datenschutz.';

  @override
  String get economyDownloads => 'Downloads';

  @override
  String economyDownloadsInfo(int amount, int freeCount, String hasFree) {
    final intl.NumberFormat amountNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String amountString = amountNumberFormat.format(amount);
    final intl.NumberFormat freeCountNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String freeCountString = freeCountNumberFormat.format(freeCount);

    String _temp0 = intl.Intl.selectLogic(hasFree, {
      'true': ' Deine ersten $freeCountString Downloads sind kostenlos.',
      'other': '',
    });
    return 'Jeder Download eines Hintergrundbilds kostet $amountString Coins.$_temp0 Mit Pro sind Downloads kostenlos.';
  }

  @override
  String economyDrawAllTicketsHeld(int maximum) {
    final intl.NumberFormat maximumNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String maximumString = maximumNumberFormat.format(maximum);

    return 'Du hast diese Woche bereits alle $maximumString Tickets.';
  }

  @override
  String economyDrawBuyTicket(int price) {
    final intl.NumberFormat priceNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String priceString = priceNumberFormat.format(price);

    return 'Ticket kaufen · $priceString';
  }

  @override
  String get economyDrawClosed => 'Diese Ziehung ist geschlossen. Die nächste beginnt am Montag.';

  @override
  String economyDrawClosesIn(String time) {
    return 'Endet in $time';
  }

  @override
  String get economyDrawLastWinner => 'Letzte Gewinner:in';

  @override
  String get economyDrawLoadFailed => 'Die Ziehung konnte nicht geladen werden.';

  @override
  String get economyDrawNotEnoughCoins => 'Nicht genug Coins für ein Ticket.';

  @override
  String get economyDrawNotOpen => 'Die Ziehung hat noch nicht begonnen.';

  @override
  String get economyDrawOfficialRules => 'Offizielle Regeln';

  @override
  String economyDrawPrizeDescription(int months) {
    final intl.NumberFormat monthsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String monthsString = monthsNumberFormat.format(months);

    String _temp0 = intl.Intl.pluralLogic(months, locale: localeName, other: '$monthsString Monate', one: '1 Monat');
    return '$_temp0 Pro + der Prism-Rahmen';
  }

  @override
  String get economyDrawProNotEligible => 'Pro-Mitglieder sind nicht teilnahmeberechtigt.';

  @override
  String get economyDrawPurchaseFailed => 'Ticket konnte nicht gekauft werden. Versuch es erneut.';

  @override
  String get economyDrawThisWeeksPrize => 'DIESWÖCHIGER GEWINN';

  @override
  String economyDrawTicketBought(int tickets, int maximum) {
    final intl.NumberFormat ticketsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String ticketsString = ticketsNumberFormat.format(tickets);
    final intl.NumberFormat maximumNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String maximumString = maximumNumberFormat.format(maximum);

    return 'Ticket gekauft. Du hast $ticketsString von $maximumString.';
  }

  @override
  String economyDrawTicketCost(int price) {
    final intl.NumberFormat priceNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String priceString = priceNumberFormat.format(price);

    return 'Tickets kosten $priceString Coins';
  }

  @override
  String economyDrawTicketsAndPeople(int tickets, int people) {
    final intl.NumberFormat ticketsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String ticketsString = ticketsNumberFormat.format(tickets);
    final intl.NumberFormat peopleNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String peopleString = peopleNumberFormat.format(people);

    String _temp0 = intl.Intl.pluralLogic(
      tickets,
      locale: localeName,
      other: '$ticketsString Tickets',
      one: '1 Ticket',
    );
    String _temp1 = intl.Intl.pluralLogic(people, locale: localeName, other: '$peopleString Personen', one: '1 Person');
    return '$_temp0 von $_temp1';
  }

  @override
  String get economyDrawTitle => 'Prism-Verlosung';

  @override
  String economyDrawYourChance(int mine, int pot) {
    final intl.NumberFormat mineNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String mineString = mineNumberFormat.format(mine);
    final intl.NumberFormat potNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String potString = potNumberFormat.format(pot);

    return 'Deine Chance: $mineString/$potString';
  }

  @override
  String economyDrawYourTickets(int tickets, int maximum) {
    final intl.NumberFormat ticketsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String ticketsString = ticketsNumberFormat.format(tickets);
    final intl.NumberFormat maximumNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String maximumString = maximumNumberFormat.format(maximum);

    return 'Deine Tickets: $ticketsString von $maximumString';
  }

  @override
  String get economyDropAlreadyUnlocked => 'Du hast dieses Hintergrundbild bereits.';

  @override
  String economyDropByCreator(String creator) {
    return 'von $creator';
  }

  @override
  String economyDropCardSemantics(String time, int unlocked, int total) {
    final intl.NumberFormat unlockedNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String unlockedString = unlockedNumberFormat.format(unlocked);
    final intl.NumberFormat totalNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return 'Wöchentlicher Drop, $time, $unlockedString von $totalString gesammelt';
  }

  @override
  String economyDropCarouselDetail(int count, String time) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Hintergrundbilder',
      one: '1 Hintergrundbild',
    );
    return '$_temp0 · $time';
  }

  @override
  String economyDropCarouselSemantics(String title, String detail, String lastCall) {
    String _temp0 = intl.Intl.selectLogic(lastCall, {'true': ', letzter Aufruf', 'other': ''});
    return 'Wöchentlicher Drop, $title, $detail$_temp0';
  }

  @override
  String economyDropCollected(int owned, int total) {
    final intl.NumberFormat ownedNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String ownedString = ownedNumberFormat.format(owned);
    final intl.NumberFormat totalNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return '$ownedString von $totalString gesammelt';
  }

  @override
  String economyDropDates(String start, String end) {
    return '$start bis $end';
  }

  @override
  String get economyDropEnded => 'Beendet';

  @override
  String get economyDropEndedHeadline => 'Dieser Drop ist beendet';

  @override
  String economyDropEndsInDaysHours(int days, int hours) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String daysString = daysNumberFormat.format(days);
    final intl.NumberFormat hoursNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String hoursString = hoursNumberFormat.format(hours);

    String _temp0 = intl.Intl.pluralLogic(days, locale: localeName, other: '$daysString T.', one: '1 T.');
    String _temp1 = intl.Intl.pluralLogic(hours, locale: localeName, other: '$hoursString Std.', one: '1 Std.');
    return 'Endet in $_temp0 $_temp1';
  }

  @override
  String economyDropEndsInHoursMinutes(int hours, int minutes) {
    final intl.NumberFormat hoursNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String hoursString = hoursNumberFormat.format(hours);
    final intl.NumberFormat minutesNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String minutesString = minutesNumberFormat.format(minutes);

    String _temp0 = intl.Intl.pluralLogic(hours, locale: localeName, other: '$hoursString Std.', one: '1 Std.');
    String _temp1 = intl.Intl.pluralLogic(minutes, locale: localeName, other: '$minutesString Min.', one: '1 Min.');
    return 'Endet in $_temp0 $_temp1';
  }

  @override
  String economyDropEndsInMinutes(int minutes) {
    final intl.NumberFormat minutesNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String minutesString = minutesNumberFormat.format(minutes);

    return 'Endet in $minutesString Min.';
  }

  @override
  String get economyDropGone => 'Dieser Drop ist nicht mehr verfügbar';

  @override
  String get economyDropLastCallLabel => 'Letzter Aufruf';

  @override
  String get economyDropLoadFailed => 'Der Drop konnte nicht geladen werden.';

  @override
  String get economyDropLocked => 'Gesperrt';

  @override
  String get economyDropMissed => 'Verpasst';

  @override
  String get economyDropOver => 'Dieser Drop ist vorbei.';

  @override
  String get economyDropPastDrops => 'Vergangene Drops';

  @override
  String economyDropPosition(int index, int total) {
    final intl.NumberFormat indexNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String indexString = indexNumberFormat.format(index);
    final intl.NumberFormat totalNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return '$indexString von $totalString';
  }

  @override
  String get economyDropPreviewTitle => 'Drop-Vorschau';

  @override
  String get economyDropRename => 'Drop umbenennen';

  @override
  String get economyDropRenameFailed => 'Der Drop konnte nicht umbenannt werden. Versuch es erneut.';

  @override
  String get economyDropRenameHint => 'Name des Drops';

  @override
  String get economyDropRenamed => 'Drop umbenannt';

  @override
  String economyDropSave(int coins) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    return '$coinsString sparen';
  }

  @override
  String economyDropStats(String walls, int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Sammler:innen',
      one: '1 Sammler:in',
    );
    return '$walls · $_temp0';
  }

  @override
  String get economyDropTitle => 'Drop';

  @override
  String economyDropUnlockAll(int count, int price) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);
    final intl.NumberFormat priceNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String priceString = priceNumberFormat.format(price);

    return 'Alle $countString für $priceString freischalten';
  }

  @override
  String get economyDropUnlockFailed => 'Freischalten fehlgeschlagen. Versuch es erneut.';

  @override
  String economyDropUnlockFor(int price) {
    final intl.NumberFormat priceNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String priceString = priceNumberFormat.format(price);

    return 'Für $priceString freischalten';
  }

  @override
  String economyDropUnlockWall(int price) {
    final intl.NumberFormat priceNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String priceString = priceNumberFormat.format(price);

    return 'Dieses Hintergrundbild für $priceString freischalten';
  }

  @override
  String get economyDropUnlocked => 'Freigeschaltet';

  @override
  String economyDropUnlockedCount(int unlocked, int total) {
    final intl.NumberFormat unlockedNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String unlockedString = unlockedNumberFormat.format(unlocked);
    final intl.NumberFormat totalNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return '$unlockedString/$totalString freigeschaltet';
  }

  @override
  String economyDropUnlockedCountToast(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Hintergrundbilder freigeschaltet',
      one: 'Hintergrundbild freigeschaltet',
    );
    return '$_temp0';
  }

  @override
  String get economyDropUnlockedWall => 'Hintergrundbild freigeschaltet';

  @override
  String economyDropUnlockedWallBy(String creator) {
    return 'Hintergrundbild von $creator freigeschaltet';
  }

  @override
  String economyDropWallBySemantics(String state, String serial, String creator) {
    return '$state Hintergrundbild $serial von $creator';
  }

  @override
  String economyDropWallCount(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Hintergrundbilder',
      one: '1 Hintergrundbild',
    );
    return '$_temp0';
  }

  @override
  String economyDropWallSemantics(String state, String serial) {
    return '$state Hintergrundbild $serial';
  }

  @override
  String get economyDropWallpaperUnavailable => 'Dieses Hintergrundbild ist nicht verfügbar.';

  @override
  String economyDropWeekOf(String date) {
    return 'Woche vom $date';
  }

  @override
  String get economyDropYourVault => 'Dein Archiv';

  @override
  String get economyDrops => 'Drops';

  @override
  String get economyEarnCoins => 'Coins verdienen';

  @override
  String get economyEarnXpAsYouGo => 'Nebenbei XP verdienen';

  @override
  String economyEarnedAtRank(String rank) {
    return 'Mit Rang $rank verdient';
  }

  @override
  String get economyEquipped => 'Ausgerüstet';

  @override
  String get economyEveryChestPays => 'Jede Truhe enthält eine Belohnung.';

  @override
  String get economyEverySpinPays => 'Bei jeder Drehung gewinnst du etwas.';

  @override
  String economyFallbackCoins(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Du erhältst $countString Coins, wenn du bereits alle besitzt.';
  }

  @override
  String economyFinishDay7Chest(int minimum, int maximum) {
    final intl.NumberFormat minimumNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String minimumString = minimumNumberFormat.format(minimum);
    final intl.NumberFormat maximumNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String maximumString = maximumNumberFormat.format(maximum);

    return 'Schließe Tag 7 ab und erhalte eine Truhe mit +$minimumString bis +$maximumString';
  }

  @override
  String get economyFinishStreakWeek => 'Schließe eine Woche mit Serientagen ab.';

  @override
  String economyFirstDownloadsFree(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Die ersten $countString kostenlos';
  }

  @override
  String get economyFirstUpload => 'Erster Upload';

  @override
  String get economyFreeDailySpin => 'Tägliche kostenlose Drehung';

  @override
  String economyFreeDownloadsLeft(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Noch $countString kostenlos';
  }

  @override
  String get economyFreeSpin => 'Kostenlose Drehung';

  @override
  String economyFreeSpinReady(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '. Heute noch $countString kostenpflichtige Drehungen.',
      one: '. Heute noch 1 kostenpflichtige Drehung.',
      zero: '',
    );
    return 'Kostenlose Drehung bereit$_temp0';
  }

  @override
  String get economyFreezeAdded => 'Serien-Schutz hinzugefügt.';

  @override
  String economyFreezeAlreadyAtLimit(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$countString Tage', one: '1 Tag');
    return 'Dein Serien-Schutz reicht bereits für $_temp0.';
  }

  @override
  String economyFreezeBalanceAfter(int balance) {
    final intl.NumberFormat balanceNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String balanceString = balanceNumberFormat.format(balance);

    return 'Guthaben danach: $balanceString';
  }

  @override
  String economyFreezeBuyConfirm(int cost) {
    final intl.NumberFormat costNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String costString = costNumberFormat.format(cost);

    return 'Serien-Schutz für $costString Coins kaufen?';
  }

  @override
  String get economyFreezeBuyFailed => 'Serien-Schutz konnte nicht gekauft werden. Versuch es erneut.';

  @override
  String economyFreezeCount(int held, int total) {
    final intl.NumberFormat heldNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String heldString = heldNumberFormat.format(held);
    final intl.NumberFormat totalNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return '$heldString von $totalString';
  }

  @override
  String get economyFreezeDescription =>
      'Sichert deine Serie, wenn du einen Tag verpasst. Wird automatisch angewendet.';

  @override
  String get economyFreezeFull => 'Voll';

  @override
  String economyFreezeGetOne(int cost) {
    final intl.NumberFormat costNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String costString = costNumberFormat.format(cost);

    return 'Einen holen · $costString';
  }

  @override
  String get economyFreezeHeld => 'Serien-Schutz vorhanden';

  @override
  String economyFreezeNeedCoins(int cost) {
    final intl.NumberFormat costNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String costString = costNumberFormat.format(cost);

    return 'Du brauchst $costString Coins.';
  }

  @override
  String get economyFreezeSlotEmpty => 'Leerer Serien-Schutz-Platz';

  @override
  String get economyFreezeUnavailable => 'Serien-Schutz ist gerade nicht verfügbar. Versuch es später erneut.';

  @override
  String get economyFreshLeaderboardDetails =>
      'Die Rangliste basiert auf wöchentlichen XP und wird jeden Montag um 00:00 UTC zurückgesetzt. Deine gesamten XP, dein Rang und deine verdienten kosmetischen Extras bleiben erhalten.';

  @override
  String get economyFreshLeaderboardWeekly => 'Jede Woche eine neue Rangliste';

  @override
  String get economyGetCoins => 'Coins holen';

  @override
  String economyGetCoinsChestCost(int price) {
    final intl.NumberFormat priceNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String priceString = priceNumberFormat.format(price);

    return 'Coins holen. Die Truhe kostet $priceString Coins';
  }

  @override
  String economyGetCoinsForSpin(int price) {
    final intl.NumberFormat priceNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String priceString = priceNumberFormat.format(price);

    return 'Coins holen. Eine Drehung kostet $priceString Coins';
  }

  @override
  String get economyGetFreezeNextTime => 'Serien-Schutz fürs nächste Mal holen';

  @override
  String get economyGetPro => 'Pro holen';

  @override
  String get economyGiftPass => 'Pass verschenken';

  @override
  String economyGiftPassInfo(int amount) {
    final intl.NumberFormat amountNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String amountString = amountNumberFormat.format(amount);

    return 'Schenke einem Freund für $amountString Coins 24 Stunden lang Pro-Inhalte. Öffne das Profil und tippe auf „24-Stunden-Pass verschenken“.';
  }

  @override
  String get economyGotIt => 'Alles klar';

  @override
  String economyHighestRankReached(String rank) {
    return 'Höchster Rang erreicht: $rank';
  }

  @override
  String get economyHighestRankReachedShort => 'Höchster Rang erreicht';

  @override
  String get economyHomeScreen => 'Startbildschirm';

  @override
  String get economyInviteFriend => 'Freund einladen';

  @override
  String get economyJackpotAddedToBalance => 'Jackpot! Deinem Guthaben hinzugefügt';

  @override
  String get economyKeepStreakToday => 'Öffne Prism heute, damit deine Serie weiterläuft.';

  @override
  String get economyLastWeek => 'Letzte Woche';

  @override
  String economyLeaderboardEntrySemantics(int position, String name, String isMe, int xp, String hasRank, String rank) {
    final intl.NumberFormat positionNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String positionString = positionNumberFormat.format(position);
    final intl.NumberFormat xpNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String xpString = xpNumberFormat.format(xp);

    String _temp0 = intl.Intl.selectLogic(isMe, {'true': ', du', 'other': ''});
    String _temp1 = intl.Intl.selectLogic(hasRank, {'true': ', Rang auf Lebenszeit: $rank', 'other': ''});
    return '$positionString, $name$_temp0, diese Woche $xpString XP$_temp1';
  }

  @override
  String get economyLeaderboardFollowTip =>
      'Dein Ergebnis ist dabei. Folge Creator:innen, um wöchentliche XP zu vergleichen.';

  @override
  String get economyLeaderboardFollowToSee => 'Folge Creator:innen, um sie hier zu sehen.';

  @override
  String get economyLeaderboardFollowing => 'Ich folge';

  @override
  String get economyLeaderboardFriendsCaption =>
      'Du und die Personen, denen du folgst · zum Aktualisieren nach unten ziehen';

  @override
  String get economyLeaderboardFriendsDetails =>
      'Enthält dein Ergebnis und bis zu die ersten 90 Konten, denen du folgst. Gelöschte Konten werden ausgelassen, ein Mindestalter für Konten gibt es nicht. Ergebnisse werden geladen, wenn du diesen Tab zum ersten Mal öffnest. Zum Aktualisieren nach unten ziehen. Dein Ergebnis basiert auf deinen zuletzt synchronisierten XP.';

  @override
  String get economyLeaderboardGlobal => 'Global';

  @override
  String get economyLeaderboardGlobalCaption => 'Top 50 · etwa alle 3 Stunden aktualisiert';

  @override
  String get economyLeaderboardGlobalDetails =>
      'Zeigt bis zu 50 Konten nach wöchentlichen XP. Konten müssen mindestens 7 Tage alt sein. Gelöschte Konten werden ausgelassen. Der Stand wird etwa alle 3 Stunden aktualisiert, deshalb können neue XP verspätet erscheinen. Wenn du zum Aktualisieren nach unten ziehst, wird der neueste Stand geladen.';

  @override
  String get economyLeaderboardHowScoringWorks => 'So funktioniert die Ranglistenwertung';

  @override
  String get economyLeaderboardLoadFailed => 'Rangliste konnte nicht geladen werden.';

  @override
  String get economyLeaderboardNoRankings => 'Noch keine Rangliste';

  @override
  String get economyLeaderboardOffline =>
      'Wenn du offline bist, werden möglicherweise gespeicherte Ergebnisse angezeigt.';

  @override
  String get economyLeaderboardRankedByXp => 'Sortiert nach den diese Woche verdienten XP';

  @override
  String economyLeaderboardReset(int days, int hours) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String daysString = daysNumberFormat.format(days);
    final intl.NumberFormat hoursNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String hoursString = hoursNumberFormat.format(hours);

    String _temp0 = intl.Intl.pluralLogic(days, locale: localeName, other: '$daysString T.', one: '1 T.');
    String _temp1 = intl.Intl.pluralLogic(hours, locale: localeName, other: '$hoursString Std.', one: '1 Std.');
    return 'Wird in $_temp0 $_temp1 zurückgesetzt';
  }

  @override
  String get economyLeaderboardScoringIntro =>
      'Die Plätze richten sich nach den diese Woche verdienten XP. Rangbezeichnungen wie Silber richten sich nach den gesamten XP. Wöchentliche XP werden montags um 00:00 UTC zurückgesetzt. Deine gesamten XP und dein Rang bleiben bestehen.';

  @override
  String get economyLeaderboardTitle => 'Rangliste';

  @override
  String get economyLifetimePermanentDetails =>
      'Deine gesamten XP bestimmen deinen Rang und werden nie zurückgesetzt. Kosmetische Rangbelohnungen landen automatisch in deinem Inventar, kosten keine Coins und bleiben dauerhaft bei dir. Im Shop entscheidest du, wann du sie ausrüstest.';

  @override
  String get economyLifetimePermanentRewards => 'Dauerhafter Fortschritt, bleibende Belohnungen';

  @override
  String economyLifetimeXp(String xp) {
    return '$xp XP insgesamt';
  }

  @override
  String get economyLifetimeXpNeverResets => 'Deine gesamten XP werden nie zurückgesetzt.';

  @override
  String get economyLoadingVideo => 'Video wird geladen';

  @override
  String get economyLockScreen => 'Sperrbildschirm';

  @override
  String get economyMystery => 'Überraschung';

  @override
  String get economyMysteryCosmetic => 'Überraschungs-Extra';

  @override
  String get economyNewBadge => 'Neues Abzeichen';

  @override
  String economyNewCosmetic(String kind, String name) {
    return 'Neues $kind: $name';
  }

  @override
  String get economyNewUnknownCosmetic => 'Neues kosmetisches Extra';

  @override
  String get economyNextDropMonday => 'Der nächste Drop erscheint am Montag.';

  @override
  String economyNextReward(String reward) {
    return 'Nächste Belohnung: $reward';
  }

  @override
  String get economyNice => 'Super';

  @override
  String get economyNoDropNow => 'Aktuell kein Drop';

  @override
  String get economyNoSpinsLeft => 'Heute keine Drehungen mehr übrig.';

  @override
  String get economyNotEnoughCoins => 'Nicht genug Coins';

  @override
  String get economyNotNow => 'Nicht jetzt';

  @override
  String economyOddsTierSemantics(String tier, String odds) {
    return '$tier, $odds';
  }

  @override
  String get economyOddsTitle => 'Gewinnchancen';

  @override
  String get economyOnceADay => 'Einmal täglich';

  @override
  String get economyOpen => 'Öffnen';

  @override
  String economyOpenChestCost(int price) {
    final intl.NumberFormat priceNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String priceString = priceNumberFormat.format(price);

    return 'Truhe öffnen, $priceString Coins';
  }

  @override
  String get economyOpenChestFree => 'Truhe kostenlos öffnen';

  @override
  String get economyOpenChestLoading => 'Truhe öffnen. Wird geladen';

  @override
  String get economyOpenDaily => 'Öffne Prism jeden Tag.';

  @override
  String economyOpenDailyPro(String multiplier) {
    return 'Öffne Prism jeden Tag. Mit Pro erhältst du x$multiplier.';
  }

  @override
  String get economyOpenFree => 'Kostenlos öffnen';

  @override
  String get economyOpenShop => 'Shop öffnen';

  @override
  String get economyOpening => 'Wird geöffnet';

  @override
  String get economyOwned => 'In deinem Besitz';

  @override
  String get economyPremiumCollection => 'Premium-Sammlung';

  @override
  String economyPriceCoins(int amount) {
    final intl.NumberFormat amountNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String amountString = amountNumberFormat.format(amount);

    return '$amountString Coins';
  }

  @override
  String economyPriceCoinsForHours(int amount, int hours) {
    final intl.NumberFormat amountNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String amountString = amountNumberFormat.format(amount);
    final intl.NumberFormat hoursNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String hoursString = hoursNumberFormat.format(hours);

    return '$amountString Coins für $hoursString Stunden';
  }

  @override
  String economyPriceCoinsPerWall(int amount) {
    final intl.NumberFormat amountNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String amountString = amountNumberFormat.format(amount);

    return '$amountString pro Hintergrundbild';
  }

  @override
  String economyPriceCoinsPerWallSemantics(int amount) {
    final intl.NumberFormat amountNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String amountString = amountNumberFormat.format(amount);

    return '$amountString Coins pro Hintergrundbild';
  }

  @override
  String economyPriceCoinsWithNote(int amount, String note, String hasNote) {
    final intl.NumberFormat amountNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String amountString = amountNumberFormat.format(amount);

    String _temp0 = intl.Intl.selectLogic(hasNote, {'true': ', $note', 'other': ''});
    return '$amountString Coins$_temp0';
  }

  @override
  String economyPriceForHours(int amount, int hours) {
    final intl.NumberFormat amountNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String amountString = amountNumberFormat.format(amount);
    final intl.NumberFormat hoursNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String hoursString = hoursNumberFormat.format(hours);

    return '$amountString für $hoursString Std.';
  }

  @override
  String economyPriceFrom(int amount) {
    final intl.NumberFormat amountNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String amountString = amountNumberFormat.format(amount);

    return 'ab $amountString';
  }

  @override
  String economyPriceFromCoins(int amount) {
    final intl.NumberFormat amountNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String amountString = amountNumberFormat.format(amount);

    return 'ab $amountString Coins';
  }

  @override
  String get economyPrizeWheel => 'Glücksrad';

  @override
  String get economyPro => 'Pro';

  @override
  String get economyProDailyFreeSpin => 'Pro-Mitglieder erhalten jeden Tag eine kostenlose Drehung.';

  @override
  String get economyProDownloadsFilters => 'Mit Pro sind Downloads und Filter kostenlos.';

  @override
  String get economyProPrice => 'Pro-Preis';

  @override
  String get economyProWallpaper => 'Pro-Hintergrundbild';

  @override
  String get economyQuestBrowse10 => '10 Hintergrundbilder ansehen';

  @override
  String get economyQuestColourSearch => 'Nach Farbe suchen';

  @override
  String economyQuestDoneMessage(int coins, int xp) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);
    final intl.NumberFormat xpNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String xpString = xpNumberFormat.format(xp);

    String _temp0 = intl.Intl.pluralLogic(xp, locale: localeName, other: ' · +$xpString XP', zero: '');
    String _temp1 = intl.Intl.pluralLogic(xp, locale: localeName, other: ' · +$xpString XP', zero: '');
    String _temp2 = intl.Intl.pluralLogic(
      xp,
      locale: localeName,
      other: 'Aufgabe erledigt: +$xpString XP',
      zero: 'Aufgabe erledigt',
    );
    String _temp3 = intl.Intl.pluralLogic(
      coins,
      locale: localeName,
      other: 'Aufgabe erledigt: +$coinsString Coins$_temp0',
      one: 'Aufgabe erledigt: +1 Coin$_temp1',
      zero: '$_temp2',
    );
    return '$_temp3';
  }

  @override
  String get economyQuestDownload2 => '2 Hintergrundbilder herunterladen';

  @override
  String get economyQuestFav3 => '3 Hintergrundbilder favorisieren';

  @override
  String economyQuestNewIn(String time) {
    return 'Neu in $time';
  }

  @override
  String get economyQuestProSpin => 'Kostenlose Drehung nutzen';

  @override
  String get economyQuestSetWall => 'Hintergrundbild festlegen oder speichern';

  @override
  String get economyQuestShareWall => 'Hintergrundbild teilen';

  @override
  String economyQuestTileSemantics(
    String title,
    String isDone,
    int progress,
    int target,
    int coins,
    int xp,
    String hasCoins,
    String hasXp,
    String isWeekly,
    String endsIn,
    String hasEnds,
  ) {
    final intl.NumberFormat progressNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String progressString = progressNumberFormat.format(progress);
    final intl.NumberFormat targetNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String targetString = targetNumberFormat.format(target);
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);
    final intl.NumberFormat xpNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String xpString = xpNumberFormat.format(xp);

    String _temp0 = intl.Intl.selectLogic(isDone, {'true': 'erledigt', 'other': '$progressString von $targetString'});
    String _temp1 = intl.Intl.pluralLogic(coins, locale: localeName, other: '$coinsString Coins', one: '1 Coin');
    String _temp2 = intl.Intl.selectLogic(hasCoins, {'true': '. Bringt $_temp1', 'other': ''});
    String _temp3 = intl.Intl.selectLogic(hasXp, {'true': '. Bringt $xpString XP', 'other': ''});
    String _temp4 = intl.Intl.selectLogic(hasEnds, {'true': ', endet in $endsIn', 'other': ''});
    String _temp5 = intl.Intl.selectLogic(isWeekly, {'true': '. Wöchentliche Aufgabe$_temp4', 'other': ''});
    return '$title, $_temp0$_temp2$_temp3$_temp5';
  }

  @override
  String get economyQuestTrending => 'Trends ansehen';

  @override
  String get economyQuestUnknown => 'Aufgabe abschließen';

  @override
  String get economyQuestWatchAd => 'Video ansehen';

  @override
  String get economyQuestWeeklySet5 => '5 Hintergrundbilder speichern oder festlegen';

  @override
  String get economyQuestWotd => 'Hintergrundbild des Tages öffnen';

  @override
  String get economyRankBronze => 'Bronze';

  @override
  String get economyRankGold => 'Gold';

  @override
  String get economyRankGrowsWithXp => 'Dein Rang steigt mit deinen gesamten XP.';

  @override
  String economyRankInfoSemantics(String rank) {
    return 'Rang $rank. So funktionieren XP und Rangbelohnungen';
  }

  @override
  String get economyRankPrism => 'Prism';

  @override
  String economyRankProgressSemantics(String rank) {
    return 'Fortschritt für Rang $rank';
  }

  @override
  String economyRankRewardAtRank(String rank, String xp) {
    return 'Ab Rang $rank automatisch für dich · $xp XP';
  }

  @override
  String economyRankRewardMilestone(String rank, String xp, String reward) {
    return '$rank · $xp XP\n$reward';
  }

  @override
  String get economyRankRewardSyncing => 'Wird mit deinem Inventar synchronisiert. Es gehört dir.';

  @override
  String get economyRankRewardsHelp => 'So funktionieren XP und Rangbelohnungen';

  @override
  String get economyRankSilver => 'Silber';

  @override
  String economyRankTag(String rank) {
    return 'Rang $rank';
  }

  @override
  String get economyRankUnknown => 'Rang';

  @override
  String economyReferralBothGet(int coins) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    String _temp0 = intl.Intl.pluralLogic(coins, locale: localeName, other: '$coinsString Coins', one: '1 Coin');
    return 'Ihr erhaltet beide $_temp0';
  }

  @override
  String get economyRestore => 'Wiederherstellen';

  @override
  String economyRestoreStreak(int days, int coins) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String daysString = daysNumberFormat.format(days);
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    return 'Deine $daysString-Tage-Serie wiederherstellen · $coinsString Coins';
  }

  @override
  String economyRewardEarned(String reward) {
    return '$reward verdient';
  }

  @override
  String get economyRewardsTitle => 'Belohnungen';

  @override
  String get economySameActivitySameXp => 'Für dieselbe Aktivität gibt es immer gleich viele XP.';

  @override
  String get economySameActivityXpDetails =>
      'Für Werbung, Pro-Drehungen, tägliche Pro-Boni, Empfehlungen und Rückerstattungen gibt es keine XP. Pro- und Coin-Multiplikatoren erhöhen deine XP nicht. Coin-Belohnungen bleiben davon getrennt.';

  @override
  String get economySeeAll => 'Alle ansehen';

  @override
  String get economySeeBadges => 'Abzeichen ansehen';

  @override
  String get economySeeItInShop => 'Im Shop ansehen';

  @override
  String get economySeeOdds => 'Gewinnchancen ansehen';

  @override
  String get economySeePro => 'Pro ansehen';

  @override
  String get economySeeRewards => 'Belohnungen ansehen';

  @override
  String get economyShareWallpaper => 'Hintergrundbild teilen';

  @override
  String get economyShopAlreadyOwned => 'Du besitzt diesen Artikel bereits.';

  @override
  String get economyShopAurora => 'Aurora';

  @override
  String economyShopBuyFor(int price) {
    final intl.NumberFormat priceNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String priceString = priceNumberFormat.format(price);

    return 'Für $priceString kaufen';
  }

  @override
  String get economyShopChangeIconFailed => 'Symbol konnte nicht geändert werden.';

  @override
  String economyShopCoinsShort(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Du brauchst noch $countString Coins.';
  }

  @override
  String get economyShopCottonBlue => 'Baumwollblau';

  @override
  String get economyShopDeepOcean => 'Tiefsee';

  @override
  String get economyShopDefaultIcon => 'Standard';

  @override
  String get economyShopEarnXp => 'XP verdienen';

  @override
  String economyShopEarnedAtLifetimeXp(String rank) {
    return 'Mit Rang $rank und deinen gesamten XP verdient.';
  }

  @override
  String get economyShopEmber => 'Glut';

  @override
  String get economyShopEquip => 'Ausrüsten';

  @override
  String get economyShopEquipFailed => 'Änderung fehlgeschlagen. Versuch es erneut.';

  @override
  String economyShopEquipped(String name) {
    return '$name ausgerüstet';
  }

  @override
  String get economyShopFounders => 'Gründer:innen';

  @override
  String get economyShopFrames => 'Rahmen';

  @override
  String get economyShopGlass => 'Glas';

  @override
  String get economyShopGlowPreviewName => 'Schimmer';

  @override
  String get economyShopGlows => 'Leuchteffekte';

  @override
  String get economyShopGold => 'Gold';

  @override
  String economyShopIconEnabled(String name) {
    return 'Symbol $name ist aktiviert';
  }

  @override
  String get economyShopIcons => 'Symbole';

  @override
  String economyShopItemSemantics(String name, String status) {
    return '$name, $status';
  }

  @override
  String get economyShopJungle => 'Dschungel';

  @override
  String get economyShopMono => 'Mono';

  @override
  String get economyShopNeedMoreCoins => 'Dafür brauchst du mehr Coins.';

  @override
  String get economyShopNoir => 'Noir';

  @override
  String get economyShopOcean => 'Ozean';

  @override
  String get economyShopOlive => 'Oliv';

  @override
  String get economyShopPepper => 'Pfeffer';

  @override
  String get economyShopPrism => 'Prism';

  @override
  String get economyShopProOnly => 'Dieser Artikel ist nur für Pro-Mitglieder.';

  @override
  String get economyShopPurchaseFailed => 'Kauf fehlgeschlagen. Versuch es erneut.';

  @override
  String economyShopPurchased(String name) {
    return '$name gehört jetzt dir';
  }

  @override
  String economyShopRankLocked(String rank) {
    return 'Erreiche Rang $rank, um das freizuschalten.';
  }

  @override
  String get economyShopRankReachedSyncing => 'Rang erreicht. Deine Belohnung wird synchronisiert.';

  @override
  String economyShopRankRewardSynced(String name) {
    return 'Belohnung für Rang $name synchronisiert';
  }

  @override
  String economyShopReachRankToBuy(String rank) {
    return 'Erreiche Rang $rank, um das zu kaufen.';
  }

  @override
  String get economyShopRing => 'Ring';

  @override
  String get economyShopRose => 'Rose';

  @override
  String economyShopSaleUntil(String date) {
    return 'Begrenzt verfügbar. Im Angebot bis $date.';
  }

  @override
  String get economyShopSky => 'Himmel';

  @override
  String get economyShopSoldOut => 'Dieser limitierte Artikel ist ausverkauft.';

  @override
  String get economyShopSteel => 'Stahl';

  @override
  String get economyShopSunset => 'Sonnenuntergang';

  @override
  String get economyShopSyncReward => 'Belohnung synchronisieren';

  @override
  String get economyShopThemes => 'Designs';

  @override
  String get economyShopTitle => 'Shop';

  @override
  String get economyShopUnequip => 'Ablegen';

  @override
  String economyShopUnequipped(String name) {
    return '$name abgelegt';
  }

  @override
  String get economyShopUseIcon => 'Symbol verwenden';

  @override
  String get economyShopUseTheme => 'Design verwenden';

  @override
  String get economyShopWearingNeedsPro => 'Zum Tragen brauchst du Pro.';

  @override
  String get economyShowMore => 'Mehr anzeigen';

  @override
  String get economySignIn => 'Anmelden';

  @override
  String get economySoldOut => 'Ausverkauft';

  @override
  String get economySoon => 'bald';

  @override
  String economySpendItemSemantics(String label, String price) {
    return '$label, $price';
  }

  @override
  String get economySpin => 'DREHEN';

  @override
  String get economySpinAgain => 'Erneut drehen';

  @override
  String get economySpinAgainFree => 'Erneut drehen, kostenlose Drehung';

  @override
  String economySpinAgainPrice(int price) {
    final intl.NumberFormat priceNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String priceString = priceNumberFormat.format(price);

    return 'Erneut drehen, $priceString Coins';
  }

  @override
  String economySpinCardCaption(int price, int maximum) {
    final intl.NumberFormat priceNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String priceString = priceNumberFormat.format(price);
    final intl.NumberFormat maximumNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String maximumString = maximumNumberFormat.format(maximum);

    return 'Eine Drehung kostet $priceString Coins. Gewinne bis zu $maximumString Coins oder ein kosmetisches Extra.';
  }

  @override
  String economySpinCosts(int price) {
    final intl.NumberFormat priceNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String priceString = priceNumberFormat.format(price);

    return 'Eine Drehung kostet $priceString Coins';
  }

  @override
  String get economySpinFree => 'Drehen, kostenlose Drehung';

  @override
  String economySpinPrice(int price) {
    final intl.NumberFormat priceNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String priceString = priceNumberFormat.format(price);

    return 'Drehen, $priceString Coins';
  }

  @override
  String get economySpinPriceChanged => 'Der Preis hat sich geändert. Prüfe ihn und dreh erneut.';

  @override
  String economySpinShortBalanceMessage(int price, int balance) {
    final intl.NumberFormat priceNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String priceString = priceNumberFormat.format(price);
    final intl.NumberFormat balanceNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String balanceString = balanceNumberFormat.format(balance);

    return 'Eine Drehung kostet $priceString Coins. Du hast $balanceString. Sieh dir ein Video an, um mehr zu verdienen.';
  }

  @override
  String get economySpinTheWheel => 'Am Rad drehen';

  @override
  String economySpinWheelCardSemantics(String caption) {
    return 'Am Rad drehen. $caption';
  }

  @override
  String get economySpinning => 'Wird gedreht';

  @override
  String economySpinsLeftToday(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$countString Drehungen', one: '1 Drehung');
    return 'Heute noch $_temp0 übrig.';
  }

  @override
  String get economyStreak => 'SERIE';

  @override
  String economyStreakChestReward(int coins) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    return '+$coinsString Truhe an Tag 7';
  }

  @override
  String get economyStreakCollection => 'Serien-Sammlung';

  @override
  String get economyStreakCollectionDescription =>
      'Schalte Hintergrundbilder frei, indem du deine Serie aufrechterhältst oder Coins einsetzt.';

  @override
  String economyStreakCount(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString-Tage-Serie',
      one: '1-Tages-Serie',
    );
    return '$_temp0';
  }

  @override
  String economyStreakCycleSemantics(int day, String showReward, int reward, String state) {
    final intl.NumberFormat dayNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String dayString = dayNumberFormat.format(day);
    final intl.NumberFormat rewardNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String rewardString = rewardNumberFormat.format(reward);

    String _temp0 = intl.Intl.selectLogic(showReward, {'true': ', plus $rewardString Coins', 'other': ''});
    String _temp1 = intl.Intl.selectLogic(state, {'done': ', erledigt', 'today': ', heute', 'other': ''});
    return 'Tag $dayString$_temp0$_temp1';
  }

  @override
  String economyStreakDailyReward(int coins) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    return 'Heute +$coinsString';
  }

  @override
  String economyStreakDayNumber(int day) {
    final intl.NumberFormat dayNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String dayString = dayNumberFormat.format(day);

    return 'Tag $dayString deiner Serie';
  }

  @override
  String get economyStreakFreeze => 'Serien-Schutz';

  @override
  String economyStreakFreezeSaved(int days) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String daysString = daysNumberFormat.format(days);

    return 'Serien-Schutz hat deine $daysString-Tage-Serie gerettet';
  }

  @override
  String economyStreakFreezesLeft(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$countString Tage', one: '1 Tag');
    return 'Serien-Schutz für noch $_temp0';
  }

  @override
  String economyStreakProReward(int coins, String multiplier) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    return '+$coinsString x$multiplier mit Pro';
  }

  @override
  String get economyStreakRescueCooldown => 'Du kannst alle 30 Tage eine Serie wiederherstellen.';

  @override
  String get economyStreakRescueExpired => 'Die 48 Stunden zum Wiederherstellen dieser Serie sind vorbei.';

  @override
  String get economyStreakRescueFailed => 'Deine Serie konnte nicht wiederhergestellt werden. Versuch es erneut.';

  @override
  String get economyStreakRescueUnavailable => 'Diese Serie kann jetzt nicht wiederhergestellt werden.';

  @override
  String get economyStreakReset => 'Deine Serie wurde zurückgesetzt';

  @override
  String economyStreakResetMessage(int days, int coins) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String daysString = daysNumberFormat.format(days);
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    return 'Du hattest eine Serie von $daysString Tagen. Fang heute neu an und erhalte +$coinsString Coins.';
  }

  @override
  String economyStreakRestoreShort(int balance, int cost) {
    final intl.NumberFormat balanceNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String balanceString = balanceNumberFormat.format(balance);
    final intl.NumberFormat costNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String costString = costNumberFormat.format(cost);

    return 'Du hast $balanceString. Du brauchst $costString.';
  }

  @override
  String get economyStreakRestored => 'Deine Serie ist wieder da';

  @override
  String economyStreakRestoredCount(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Du hast jetzt wieder eine Serie von $countString Tagen.';
  }

  @override
  String get economyToday => 'Heute';

  @override
  String get economyUnknownCosmetic => 'Kosmetisches Extra';

  @override
  String economyUntil(String date) {
    return 'Bis $date';
  }

  @override
  String economyUpToCoins(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Bis zu +$countString';
  }

  @override
  String get economyUpgradeToPro => 'Auf Pro upgraden';

  @override
  String economyUseReward(String reward) {
    return '$reward verwenden';
  }

  @override
  String get economyUseYourCoins => 'Deine Coins verwenden';

  @override
  String get economyWatchAd => 'Werbung ansehen';

  @override
  String get economyWatchVideo => 'Video ansehen';

  @override
  String economyWatchVideoRewardAdsLeft(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$countString Anzeigen', one: '1 Anzeige');
    return 'Video ansehen · heute noch $_temp0';
  }

  @override
  String economyWatchVideoRewardCoins(int coins) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    return 'Video ansehen (+$coinsString)';
  }

  @override
  String get economyWeekComplete => 'Woche abgeschlossen!';

  @override
  String get economyWeekly => 'Wöchentlich';

  @override
  String get economyWeeklyDraw => 'Wöchentliche Verlosung';

  @override
  String get economyWeeklyDrop => 'Wöchentlicher Drop';

  @override
  String economyWeeklyEndsIn(String time) {
    return 'Wöchentlich · $time';
  }

  @override
  String get economyWeeklyXpFriendsEveryone => 'Wöchentliche XP, Freund:innen und alle';

  @override
  String economyWonCoins(int coins) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    String _temp0 = intl.Intl.pluralLogic(coins, locale: localeName, other: '$coinsString Coins', one: '1 Coin');
    return 'Du hast $_temp0 gewonnen';
  }

  @override
  String economyWonCosmetic(String kind, String name) {
    return 'Du hast ein neues $kind gewonnen: $name';
  }

  @override
  String get economyWonUnknownCosmetic => 'Du hast ein kosmetisches Extra gewonnen';

  @override
  String economyWonXp(int xp) {
    final intl.NumberFormat xpNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String xpString = xpNumberFormat.format(xp);

    return 'Du hast $xpString XP gewonnen';
  }

  @override
  String economyXp(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString XP';
  }

  @override
  String economyXpActivityDetails(
    int dailyStreak,
    int streakWeek,
    int questChest,
    int upload,
    int profile,
    int dailyQuest,
    int weeklyQuest,
  ) {
    final intl.NumberFormat dailyStreakNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String dailyStreakString = dailyStreakNumberFormat.format(dailyStreak);
    final intl.NumberFormat streakWeekNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String streakWeekString = streakWeekNumberFormat.format(streakWeek);
    final intl.NumberFormat questChestNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String questChestString = questChestNumberFormat.format(questChest);
    final intl.NumberFormat uploadNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String uploadString = uploadNumberFormat.format(upload);
    final intl.NumberFormat profileNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String profileString = profileNumberFormat.format(profile);
    final intl.NumberFormat dailyQuestNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String dailyQuestString = dailyQuestNumberFormat.format(dailyQuest);
    final intl.NumberFormat weeklyQuestNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String weeklyQuestString = weeklyQuestNumberFormat.format(weeklyQuest);

    return 'Für tägliche Serien gibt es $dailyStreakString XP und für einen abgeschlossenen 7-Tage-Zyklus zusätzlich $streakWeekString XP. Für Aufgaben-Truhen gibt es $questChestString XP. Dein erster gültiger Upload bringt $uploadString XP, ein vollständiges Profil $profileString XP. Für jede tägliche Aufgabe gibt es $dailyQuestString XP, für die wöchentliche Aufgabe $weeklyQuestString XP. Auch manche Abzeichen und Creator-Meilensteine bringen XP.';
  }

  @override
  String economyXpAwarded(int xp) {
    final intl.NumberFormat xpNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String xpString = xpNumberFormat.format(xp);

    return '+$xpString XP';
  }

  @override
  String get economyXpRanksRewards => 'XP, Ränge und Belohnungen';

  @override
  String economyXpToRank(String xp, String rank) {
    return 'Noch $xp XP bis Rang $rank';
  }

  @override
  String get economyXpUnit => 'XP';

  @override
  String get economyYesterday => 'Gestern';

  @override
  String economyGoalNextWallpaper(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Noch $count Coins bis zum nächsten Standard-Hintergrundbild',
      one: 'Noch 1 Coin bis zum nächsten Standard-Hintergrundbild',
    );
    return '$_temp0';
  }

  @override
  String economyGoalCanAfford(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Reicht für $count Standard-Hintergrundbilder',
      one: 'Reicht für 1 Standard-Hintergrundbild',
    );
    return '$_temp0';
  }

  @override
  String economyGoalFreeSaves(int count, int price) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Noch $count Standard-Hintergrundbilder gratis',
      one: 'Noch 1 Standard-Hintergrundbild gratis',
    );
    return '$_temp0. Danach kostet jedes $price Coins.';
  }

  @override
  String economyRefundDebt(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: 'fehlen $count Coins', one: 'fehlt 1 Coin');
    return 'Eine Rückerstattung hat Coins zurückgeholt, die du schon ausgegeben hattest. Dir $_temp0 bis null.';
  }

  @override
  String get economyMoreRewards => 'Serie, Rang, Abzeichen und Coin-Verlauf';

  @override
  String economyYouHaveCoins(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Du hast $countString Coins';
  }

  @override
  String get errorGeneric => 'Etwas ist schiefgelaufen. Bitte versuch es erneut.';

  @override
  String get errorNetwork => 'Prüfe deine Verbindung und versuch es erneut.';

  @override
  String get navigationBackOnline => 'Wieder online';

  @override
  String get navigationNoInternetConnection => 'Keine Internetverbindung';

  @override
  String get navigationScrollToTop => 'Nach oben scrollen';

  @override
  String get notifActivateToCollapse => 'Zum Einklappen aktivieren.';

  @override
  String get notifActivateToExpand => 'Zum Ausklappen aktivieren.';

  @override
  String get notifChannelDownloads => 'Downloads';

  @override
  String get notifChannelDownloadsDescription =>
      'Benachrichtigungen zum Fortschritt deiner Hintergrundbilder-Downloads.';

  @override
  String get notifChannelDraw => 'Prism Draw';

  @override
  String get notifChannelDrawDescription => 'Ergebnisse und Gewinne der Verlosung.';

  @override
  String get notifChannelDrops => 'Wöchentliche Drops';

  @override
  String get notifChannelDropsDescription => 'Wenn ein neuer Drop erscheint und bevor er endet.';

  @override
  String get notifChannelFollowers => 'Follower';

  @override
  String get notifChannelFollowersDescription => 'Benachrichtigungen über neue Follower.';

  @override
  String get notifChannelGifts => 'Geschenke';

  @override
  String get notifChannelGiftsDescription => 'Ein Freund hat dir einen Pro-Pass geschenkt.';

  @override
  String get notifChannelGroup => 'Benachrichtigungen';

  @override
  String get notifChannelGroupDescription => 'Alle Prism-Benachrichtigungen';

  @override
  String get notifChannelModeration => 'Moderation';

  @override
  String get notifChannelModerationDescription => 'Meldungen und Prüfungsanfragen für Prism-Admins.';

  @override
  String get notifChannelPosts => 'Beiträge';

  @override
  String get notifChannelPostsDescription => 'Neue Beiträge von Künstlern, denen du folgst.';

  @override
  String get notifChannelRecommendations => 'Empfehlungen';

  @override
  String get notifChannelRecommendationsDescription => 'Empfehlungen von Prism.';

  @override
  String get notifChannelStreaks => 'Erinnerungen an deine Serie';

  @override
  String get notifChannelStreaksDescription => 'Erinnerung um 20 Uhr, damit deine Anmelde-Serie bestehen bleibt.';

  @override
  String get notifChannelWotd => 'Hintergrundbild des Tages';

  @override
  String get notifChannelWotdDescription => 'Tägliche Benachrichtigung zum Hintergrundbild des Tages um 9 Uhr.';

  @override
  String get notifClearDeviceMessage => 'Dadurch werden sie von diesem Gerät entfernt.';

  @override
  String get notifClearInbox => 'Posteingang leeren';

  @override
  String get notifClearInboxAction => 'Posteingang leeren';

  @override
  String notifClearManyTitle(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString Benachrichtigungen entfernen?';
  }

  @override
  String get notifClearOneTitle => 'Diese Benachrichtigung entfernen?';

  @override
  String get notifCollapsed => 'Eingeklappt';

  @override
  String notifDownloadedTitle(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Hintergrundbilder heruntergeladen.',
      one: '1 Hintergrundbild heruntergeladen.',
    );
    return '$_temp0';
  }

  @override
  String get notifDownloadingWallpaper => 'Hintergrundbild wird heruntergeladen';

  @override
  String get notifEmptyBody => 'Neue Follower, Freigaben und das Hintergrundbild des Tages erscheinen hier.';

  @override
  String get notifEmptyTitle => 'Keine Benachrichtigungen';

  @override
  String get notifExpanded => 'Ausgeklappt';

  @override
  String get notifGenericTitle => 'Benachrichtigung';

  @override
  String notifGroupApprovals(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: 'Freigaben', one: 'Freigabe');
    return '$_temp0';
  }

  @override
  String notifGroupCountAction(int count, String label, String action) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString $label · $action';
  }

  @override
  String notifGroupCreatorSummary(String name, int otherCount) {
    final intl.NumberFormat otherCountNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String otherCountString = otherCountNumberFormat.format(otherCount);

    String _temp0 = intl.Intl.pluralLogic(
      otherCount,
      locale: localeName,
      other: '$otherCountString weiteren Künstlern.',
      one: '1 weiteren Künstler.',
    );
    return 'Von $name und $_temp0';
  }

  @override
  String notifGroupDailyPicks(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: 'Tagesauswahlen', one: 'Tagesauswahl');
    return '$_temp0';
  }

  @override
  String get notifGroupDayRows => 'Jede Zeile steht für einen anderen Tag. Die Uhrzeiten stehen rechts.';

  @override
  String notifGroupFollowerSummary(String name, int otherCount) {
    final intl.NumberFormat otherCountNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String otherCountString = otherCountNumberFormat.format(otherCount);

    String _temp0 = intl.Intl.pluralLogic(
      otherCount,
      locale: localeName,
      other: '$otherCountString weitere Personen folgen dir.',
      one: '1 weitere Person folgen dir.',
    );
    return '$name und $_temp0';
  }

  @override
  String notifGroupFollowers(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: 'neue Follower', one: 'neuer Follower');
    return '$_temp0';
  }

  @override
  String get notifGroupHide => 'Ausblenden';

  @override
  String notifGroupNotifications(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Benachrichtigungen',
      one: 'Benachrichtigung',
    );
    return '$_temp0';
  }

  @override
  String notifGroupNotificationsRemoved(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Benachrichtigungen entfernt',
      one: '1 Benachrichtigung entfernt',
    );
    return '$_temp0';
  }

  @override
  String notifGroupSameMessage(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Dieselbe Nachricht wurde $countString-mal gesendet. An den Zeitstempeln siehst du wann.';
  }

  @override
  String notifGroupSemantics(String title, String summary, String expandedState, String unreadStatus, String action) {
    return '$title. $summary. $expandedState. $unreadStatus $action';
  }

  @override
  String get notifGroupSeveralCreators => 'Mehrere Künstler. Klappe die Gruppe aus, um jedes Hintergrundbild zu sehen.';

  @override
  String get notifGroupShowAll => 'Alle anzeigen';

  @override
  String notifGroupSummaryCount(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Benachrichtigungen in dieser Gruppe.',
      one: '1 Benachrichtigung in dieser Gruppe.',
    );
    return '$_temp0';
  }

  @override
  String notifGroupWallLive(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Hintergrundbilder veröffentlicht',
      one: 'Hintergrundbild veröffentlicht',
    );
    return '$_temp0';
  }

  @override
  String get notifHasUnread => 'Enthält ungelesene Nachrichten.';

  @override
  String get notifInboxCleared => 'Posteingang geleert';

  @override
  String get notifLoadErrorTitle => 'Deine Benachrichtigungen konnten nicht geladen werden';

  @override
  String get notifMarkAllRead => 'Alle als gelesen markieren';

  @override
  String get notifOfflineSaved =>
      'Neue Benachrichtigungen konnten nicht geladen werden. Die angezeigten sind auf diesem Gerät gespeichert.';

  @override
  String get notifOpenSettings => 'Einstellungen öffnen';

  @override
  String get notifPermissionOff =>
      'Benachrichtigungen sind ausgeschaltet. Aktiviere sie zuerst in den Systemeinstellungen.';

  @override
  String get notifPermissionOffForApp => 'Benachrichtigungen für Prism sind ausgeschaltet.';

  @override
  String get notifPreferences => 'Benachrichtigungseinstellungen';

  @override
  String get notifPushDrawWinnerBody => 'Ein Monat Pro und der Prism-Rahmen gehören dir.';

  @override
  String get notifPushDrawWinnerTitle => 'Du hast bei Prism Draw gewonnen';

  @override
  String notifPushDropLastCallBody(String dropTitle, int hours) {
    final intl.NumberFormat hoursNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String hoursString = hoursNumberFormat.format(hours);

    String _temp0 = intl.Intl.pluralLogic(hours, locale: localeName, other: '$hoursString Stunden', one: '1 Stunde');
    return '$dropTitle endet in $_temp0. Danach sind diese Hintergrundbilder einen Monat lang weg.';
  }

  @override
  String get notifPushDropLastCallTitle => 'Letzte Chance für den Drop dieser Woche';

  @override
  String notifPushDropLiveBody(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Hintergrundbilder, nur diese Woche. Sieh sie dir an, bevor sie weg sind.',
      one: '1 Hintergrundbild, nur diese Woche. Sieh es dir an, bevor es weg ist.',
    );
    return '$_temp0';
  }

  @override
  String get notifPushDropLiveTitle => 'Ein neuer Drop ist da';

  @override
  String notifPushFollowDigestTitleOne(String artistName) {
    return '$artistName hat ein neues Hintergrundbild veröffentlicht';
  }

  @override
  String notifPushFollowDigestTitleSolo(String artistName, int wallCount) {
    return '$artistName hat $wallCount neue Hintergrundbilder veröffentlicht';
  }

  @override
  String notifPushFollowDigestTitlePair(String artistName, String secondArtistName, int wallCount) {
    return '$artistName und $secondArtistName haben $wallCount neue Hintergrundbilder veröffentlicht';
  }

  @override
  String notifPushFollowDigestTitleGroup(String artistName, int otherCount, int wallCount) {
    return '$artistName und $otherCount weitere haben $wallCount neue Hintergrundbilder veröffentlicht';
  }

  @override
  String get notifPushFollowDigestBodyUntitled => 'Tippe, um sie alle zu sehen.';

  @override
  String get notifPushGiftReceivedBody =>
      'Premium-Sammlungen und Premium-Hintergrundbilder sind 24 Stunden lang freigeschaltet.';

  @override
  String notifPushGiftReceivedTitle(String senderName) {
    return '$senderName hat dir einen 24-Stunden-Pro-Pass geschenkt';
  }

  @override
  String notifPushNewContentReportBody(String contentType, String reason, String targetId) {
    return '$contentType · $reason · Dokument $targetId';
  }

  @override
  String get notifPushNewContentReportTitle => 'Neue Inhaltsmeldung';

  @override
  String notifPushNewFollowerBody(String followerName) {
    return '$followerName folgt dir jetzt.';
  }

  @override
  String get notifPushNewFollowerTitle => 'Du hast einen neuen Follower! 🎉';

  @override
  String notifPushReportReviewBody(String contentType, String reason) {
    return '$contentType · $reason · seit über 12 Stunden offen';
  }

  @override
  String get notifPushReportReviewTitle => 'Meldung wartet auf Prüfung';

  @override
  String get notifPushStreakReminderBody => 'Öffne jetzt Prism, damit deine Anmelde-Serie bestehen bleibt 🔥';

  @override
  String get notifPushStreakReminderTitle => 'Deine Serie ist kurz vorm Ende!';

  @override
  String notifPushWallApprovedAdminBody(String wallTitle, String artistName) {
    return '„$wallTitle“ von $artistName ist jetzt online.';
  }

  @override
  String get notifPushWallApprovedAdminTitle => 'Hintergrundbild freigegeben ✅';

  @override
  String notifPushWallApprovedArtistBody(String wallTitle) {
    return '„$wallTitle“ wurde freigegeben und ist jetzt für alle sichtbar.';
  }

  @override
  String get notifPushWallApprovedArtistBodyUntitled =>
      'Dein Hintergrundbild wurde freigegeben und ist jetzt für alle sichtbar.';

  @override
  String get notifPushWallsReleasedArtistTitle => 'Dein Hintergrundbild ist online';

  @override
  String get notifPushWallsReleasedArtistTitleMany => 'Deine Hintergrundbilder sind online';

  @override
  String notifPushWallsReleasedArtistBody(String wallTitle) {
    return '„$wallTitle“ ist jetzt öffentlich auf Prism.';
  }

  @override
  String get notifPushWallsReleasedArtistBodyUntitled => 'Dein Hintergrundbild ist jetzt öffentlich auf Prism.';

  @override
  String notifPushWallsReleasedArtistBodyMany(int count) {
    return '$count Hintergrundbilder sind jetzt öffentlich auf Prism.';
  }

  @override
  String get notifPushWallApprovedArtistTitle => 'Dein Hintergrundbild ist online! 🎉';

  @override
  String get notifPushDesktopVersionApprovedTitle => 'Deine Desktop-Version ist online';

  @override
  String notifPushDesktopVersionApprovedBody(String wallTitle) {
    return '„$wallTitle“ hat jetzt eine Desktop-Version.';
  }

  @override
  String get notifPushDesktopVersionApprovedBodyUntitled => 'Dein Hintergrundbild hat jetzt eine Desktop-Version.';

  @override
  String get notifPushWallRejectedTitle => 'Hintergrundbild abgelehnt';

  @override
  String notifPushWallRejectedBody(String wallTitle, String reason) {
    return '„$wallTitle“ wurde nicht freigegeben. Grund: $reason';
  }

  @override
  String get notifPushWallRestoredTitle => 'Dein Hintergrundbild ist zurück';

  @override
  String notifPushWallRestoredBody(String wallTitle) {
    return 'Wir haben unsere Entscheidung zu „$wallTitle“ zurückgenommen. Du musst nichts tun.';
  }

  @override
  String get notifPushWallRestoredBodyUntitled =>
      'Wir haben unsere Entscheidung zu deinem Hintergrundbild zurückgenommen. Du musst nichts tun.';

  @override
  String get notifPushCommentHiddenTitle => 'Dein Kommentar wurde ausgeblendet';

  @override
  String notifPushCommentHiddenBody(String wallTitle) {
    return 'Andere können deinen Kommentar zu „$wallTitle“ nicht mehr sehen.';
  }

  @override
  String get notifPushCommentHiddenBodyUntitled => 'Andere können deinen Kommentar nicht mehr sehen.';

  @override
  String get notifPushDesktopVersionRejectedTitle => 'Desktop-Version nicht genehmigt';

  @override
  String notifPushDesktopVersionRejectedBody(String reason) {
    return 'Grund: $reason';
  }

  @override
  String notifPushWallLiveFollowersBody(String wallTitle) {
    return '„$wallTitle“ ist jetzt auf Prism verfügbar.';
  }

  @override
  String notifPushWallLiveFollowersTitle(String artistName) {
    return 'Neues Hintergrundbild von $artistName';
  }

  @override
  String notifPushWallSubmittedBody(String artistName, String artistEmail) {
    return 'Neuer Beitrag von $artistName ($artistEmail) wartet auf Prüfung.';
  }

  @override
  String get notifPushWallSubmittedTitle => 'Neues Premium-Hintergrundbild zur Prüfung! 🎉';

  @override
  String get notifPushWinBack14Body => 'Entdecke, was Künstler in den letzten zwei Wochen hinzugefügt haben.';

  @override
  String get notifPushWinBack14Title => 'Neue Hintergrundbilder warten auf dich';

  @override
  String get notifPushWinBack30Body => 'Gestalte ein Hintergrundbild, das zu dir passt.';

  @override
  String get notifPushWinBack30Title => 'Probiere neue KI-Stile aus';

  @override
  String get notifPushWinBack60Body => 'Dein nächstes Lieblingshintergrundbild ist nur einen Fingertipp entfernt.';

  @override
  String get notifPushWinBack60Title => 'Prism vermisst dich';

  @override
  String get notifPushWinBack7Body => 'Während du weg warst, sind neue Hintergrundbilder erschienen.';

  @override
  String get notifPushWinBack7Title => 'Dein Feed hat neue Hintergrundbilder';

  @override
  String notifPushWotdAudienceBody(String wallTitle) {
    return '$wallTitle';
  }

  @override
  String get notifPushWotdAudienceBodyUntitled => 'Öffne Prism und entdecke das Hintergrundbild des Tages.';

  @override
  String get notifPushWotdAudienceTitle => 'Das heutige Hintergrundbild des Tages ist da';

  @override
  String get notifPushWotdCreatorBody =>
      'Prism hat dein Hintergrundbild heute für alle ausgewählt. Danke, dass du es teilst.';

  @override
  String get notifPushWotdCreatorTitle => 'Dein Hintergrundbild wurde als Hintergrundbild des Tages ausgewählt';

  @override
  String get notifRead => 'Bereits gelesen';

  @override
  String get notifRemoved => 'Benachrichtigung entfernt';

  @override
  String get notifReportUnknownContentType => 'Inhalt';

  @override
  String notifSemanticsRow(String message, String time, String readStatus) {
    return '$message. $time. $readStatus';
  }

  @override
  String get notifSettingDrops => 'Wöchentliche Drops';

  @override
  String get notifSettingDropsDescription => 'Hinweise, wenn ein neuer Drop erscheint und bevor er endet.';

  @override
  String get notifSettingFollowers => 'Follower';

  @override
  String get notifSettingFollowersDescription =>
      'Hinweise, wenn dir jemand Neues folgt oder deine Wallpaper kommentiert.';

  @override
  String get notifSettingPosts => 'Beiträge';

  @override
  String get notifSettingPostsDescription => 'Neue Beiträge von Künstlern, denen du folgst.';

  @override
  String get notifSettingRecommendations => 'Empfehlungen';

  @override
  String get notifSettingRecommendationsDescription => 'Tipps, Neuigkeiten und Hintergrundbild-Auswahl von Prism.';

  @override
  String get notifSettingStreaks => 'Erinnerungen an deine Serie';

  @override
  String get notifSettingStreaksDescription => 'Abends gegen 20 Uhr, wenn deine Anmelde-Serie bald endet.';

  @override
  String get notifSettingWotd => 'Hintergrundbild des Tages';

  @override
  String get notifSettingWotdDescription => 'Eine tägliche Hintergrundbild-Auswahl.';

  @override
  String get notifSignInToChange => 'Melde dich an, um diese Einstellung zu ändern.';

  @override
  String get notifSignInToTurnOn => 'Melde dich an, um Benachrichtigungen einzuschalten';

  @override
  String get notifTapToOpenPrism => 'Tippe, um Prism zu öffnen.';

  @override
  String get notifTitle => 'Benachrichtigungen';

  @override
  String get notifToday => 'Heute';

  @override
  String get notifUndo => 'Rückgängig';

  @override
  String get notifUnread => 'Noch nicht gelesen';

  @override
  String get notifYesterday => 'Gestern';

  @override
  String notifYesterdayAt(String time) {
    return 'Gestern, $time';
  }

  @override
  String get onboardingAiGenerateError =>
      'Etwas ist schiefgelaufen.\nTippe auf „Generieren“, um es erneut zu versuchen.';

  @override
  String get onboardingAiGeneratePrompt =>
      'Tippe auf „Generieren“, um\ndein einzigartiges Hintergrundbild zu erstellen';

  @override
  String get onboardingAiGenerating => 'Dein Hintergrundbild wird gestaltet …';

  @override
  String get onboardingBrowseGuest => 'Ohne Konto stöbern';

  @override
  String get onboardingCategoriesUnavailable =>
      'Kategorien konnten nicht geladen werden. Du kannst diesen Schritt überspringen.';

  @override
  String get onboardingContinue => 'Weiter';

  @override
  String get onboardingContinueApple => 'Mit Apple fortfahren';

  @override
  String get onboardingContinueGoogle => 'Mit Google fortfahren';

  @override
  String onboardingContinueSelected(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Weiter ($countString ausgewählt)';
  }

  @override
  String get onboardingCouldNotLogOut => 'Abmelden nicht möglich. Bitte versuche es erneut.';

  @override
  String get onboardingCreatorsUnavailable =>
      'Künstler konnten nicht geladen werden. Du kannst diesen Schritt überspringen.';

  @override
  String get onboardingFirstAiWallpaper => 'Dein erstes KI-generiertes Hintergrundbild';

  @override
  String get onboardingFirstWallpaperSaveFailed =>
      'Dein Hintergrundbild konnte nicht gespeichert werden. Versuche es erneut oder überspringe den Schritt.';

  @override
  String get onboardingFirstWallpaperSavedPhotos => 'In Fotos gespeichert!';

  @override
  String get onboardingFirstWallpaperSet => 'Hintergrundbild festgelegt!';

  @override
  String get onboardingFirstWallpaperSetFailed =>
      'Hintergrundbild konnte nicht festgelegt werden. Versuche es erneut oder überspringe den Schritt.';

  @override
  String get onboardingFirstWallpaperSetHome => 'Hintergrundbild für den Startbildschirm festgelegt.';

  @override
  String get onboardingFirstWallpaperSetHomeLock => 'Hintergrundbild für Start- und Sperrbildschirm festgelegt.';

  @override
  String get onboardingFirstWallpaperSetLock => 'Hintergrundbild für den Sperrbildschirm festgelegt.';

  @override
  String get onboardingFirstWallpaperSwapped =>
      'Dieses Hintergrundbild ist nicht verfügbar. Hier ist eins, das du nutzen kannst.';

  @override
  String get onboardingFollow => 'Folgen';

  @override
  String onboardingFollowCreatorMinimum(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Wir empfehlen dir, diesen $countString Künstlern zu folgen';
  }

  @override
  String onboardingFollowerCount(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Follower',
      one: '$countString Follower',
    );
    return '$_temp0';
  }

  @override
  String get onboardingFollowing => 'Du folgst';

  @override
  String get onboardingGenerateFailure =>
      'Etwas ist schiefgelaufen. Tippe auf „Generieren“, um es erneut zu versuchen.';

  @override
  String get onboardingGenerateSuccess => 'Sieht gut aus! Dein Hintergrundbild wird geöffnet.';

  @override
  String get onboardingGenerateWallpaper => 'Mein Hintergrundbild generieren';

  @override
  String get onboardingHeadlineCreators => 'Finde deine Leute';

  @override
  String get onboardingHeadlineCustomize => 'Mach es zu deinem';

  @override
  String get onboardingHeadlineGenerate => 'Erstelle dein\nerstes Hintergrundbild';

  @override
  String get onboardingHeadlineInterests => 'Wähle deinen Stil';

  @override
  String get onboardingLoadCategoriesFailed => 'Kategorien konnten nicht geladen werden.';

  @override
  String get onboardingLoadCreatorsFailed => 'Künstler konnten nicht geladen werden.';

  @override
  String get onboardingRecoveryCreatorsFailed =>
      'Künstler konnten nicht geladen werden. Prüfe deine Verbindung und tippe auf „Neu laden“.';

  @override
  String get onboardingRecoveryFollowFailed => 'Diesen Künstlern konnte nicht gefolgt werden. Versuche es erneut.';

  @override
  String get onboardingRecoveryFollowFailedHelper =>
      'Diesen Künstlern konnte nicht gefolgt werden. Prüfe deine Verbindung und versuche es erneut.';

  @override
  String get onboardingRecoveryReload => 'Neu laden';

  @override
  String get onboardingRecoveryRetry => 'Erneut versuchen';

  @override
  String get onboardingRecoverySaveInterestsFailed =>
      'Deine Auswahl konnte nicht gespeichert werden. Versuche es erneut.';

  @override
  String get onboardingRecoverySaveInterestsFailedHelper =>
      'Deine Auswahl konnte nicht gespeichert werden. Prüfe deine Verbindung und versuche es erneut.';

  @override
  String get onboardingRecoverySessionExpired => 'Deine Sitzung ist abgelaufen. Bitte melde dich erneut an.';

  @override
  String get onboardingRecoverySessionExpiredHelper =>
      'Deine Sitzung ist abgelaufen. Melde dich erneut an, um fortzufahren.';

  @override
  String get onboardingRecoverySetupFailed => 'Einrichtung nicht abgeschlossen. Versuche es erneut.';

  @override
  String get onboardingRecoverySetupFailedHelper =>
      'Einrichtung nicht abgeschlossen. Prüfe deine Verbindung und versuche es erneut.';

  @override
  String get onboardingRecoverySignIn => 'Erneut anmelden';

  @override
  String get onboardingReloadLower => 'Neu laden';

  @override
  String get onboardingSavePhotos => 'In Fotos speichern';

  @override
  String onboardingSelectInterestMinimum(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Wähle mindestens $countString Kategorien aus, damit wir deinen Feed personalisieren können';
  }

  @override
  String get onboardingSetWallpaper => 'Als Hintergrundbild festlegen';

  @override
  String get onboardingSignInAgainLower => 'Erneut anmelden';

  @override
  String get onboardingSkip => 'Überspringen';

  @override
  String get onboardingSkipLower => 'Überspringen';

  @override
  String get onboardingTryAgainLower => 'Erneut versuchen';

  @override
  String get onboardingWaitingFolder => 'Wir haben deinen Link gespeichert. Als Nächstes öffnet sich der Ordner.';

  @override
  String get onboardingWaitingFolderInvite =>
      'Wir haben deinen Link gespeichert. Der Ordner öffnet sich nach der Anmeldung.';

  @override
  String get onboardingWaitingProfile => 'Wir haben deinen Link gespeichert. Als Nächstes öffnet sich das Profil.';

  @override
  String get onboardingWaitingWallpaper =>
      'Dein geteiltes Hintergrundbild ist bereit. Melde dich an, um es festzulegen.';

  @override
  String onboardingWallpaperForInterest(String category) {
    return 'Wir haben dieses Hintergrundbild passend zu deinem Interesse an $category ausgewählt.';
  }

  @override
  String get onboardingWallpaperJustForYou => 'Wir haben dieses Hintergrundbild nur für dich ausgewählt.';

  @override
  String get onboardingWelcomeDescription => 'Millionen Premium-Hintergrundbilder von großartigen Künstlern.';

  @override
  String get onboardingWelcomeHeadline => 'Dein Bildschirm, neu gedacht.';

  @override
  String get premiumPageExplorePlans => 'Entdecke die Prism-Premium-Abos.';

  @override
  String get premiumPagePlansUnavailable =>
      'Die Abos sind gerade nicht verfügbar. Prüfe deine Verbindung und versuch es erneut.';

  @override
  String get premiumPageTitle => 'Prism Premium';

  @override
  String get premiumPageTryAgain => 'Erneut versuchen';

  @override
  String get premiumPageViewPlans => 'Abos ansehen';

  @override
  String get premiumPageHeadline => 'Die ganze Galerie, freigeschaltet';

  @override
  String get premiumActiveHeadline => 'Du hast Prism Pro';

  @override
  String get premiumPlanWeekly => 'Wochenabo';

  @override
  String get premiumPlanMonthly => 'Monatsabo';

  @override
  String get premiumPlanYearly => 'Jahresabo';

  @override
  String get premiumPlanLifetime => 'Einmalkauf, für immer';

  @override
  String premiumPlanRenews(String date) {
    return 'Verlängert sich am $date';
  }

  @override
  String premiumPlanEnds(String date) {
    return 'Endet am $date. Keine Verlängerung.';
  }

  @override
  String get premiumBilledByAppStore =>
      'Dein Pro-Abo wird über den App Store abgerechnet. Zum Ändern oder Kündigen öffne den App Store auf deinem iPhone oder iPad.';

  @override
  String get premiumBilledByGooglePlay =>
      'Dein Pro-Abo wird über Google Play abgerechnet. Zum Ändern oder Kündigen öffne Google Play auf deinem Android-Gerät.';

  @override
  String get premiumGuestPlansTitle => 'Prism Pro-Abos';

  @override
  String get premiumGuestPlansMessage => 'Pro gehört zu deinem Prism-Konto. Melde dich deshalb vor dem Kauf an.';

  @override
  String get premiumGuestPlansSignIn => 'Anmelden und fortfahren';

  @override
  String get premiumTrialPlayRule =>
      'Google Play bietet eine kostenlose Testphase nur Konten, die noch nie ein Prism-Abo hatten.';

  @override
  String get premiumBenefitWalls => 'Alle Premium-Sammlungen';

  @override
  String get premiumBenefitWallsNote => 'Von Creators verkaufte Walls kosten weiterhin Coins';

  @override
  String get premiumBenefitFree => 'Kostenlose Downloads und keine Werbung';

  @override
  String get premiumBenefitSpin => 'Jeden Tag ein Gratisdreh';

  @override
  String get premiumBenefitAutomation => 'Automatischer Wechsel und Tag-und-Nacht-Modus';

  @override
  String get premiumBenefitLiveStyles => 'Alle Stile für Live-Hintergrundbilder';

  @override
  String get premiumBenefitAiClean => 'KI-Hintergrundbilder ohne Wasserzeichen, für weniger Coins';

  @override
  String get premiumGuestStorePurchaseActive =>
      'Dein Store-Kauf ist auf diesem Gerät aktiv. Melde dich an, um kontobasierte Pro-Funktionen zu nutzen.';

  @override
  String get premiumPurchasePending =>
      'Dein Kauf wurde gespeichert. Es kann eine Minute dauern, bis Pro freigeschaltet wird.';

  @override
  String get premiumPaymentPending =>
      'Deine Zahlung ist noch ausstehend. Pro wird freigeschaltet, sobald die Zahlung durch ist.';

  @override
  String get premiumPurchaseUnconfirmed =>
      'Dein Kauf konnte nicht bestätigt werden. Versuche es in den Einstellungen mit „Käufe wiederherstellen“.';

  @override
  String get updatesStoreUpdateAvailable => 'Eine neue Version von Prism ist verfügbar.';

  @override
  String get wallpaperAccentColor => 'Akzentfarbe';

  @override
  String get wallpaperAccentColorsOriginal => 'Originalfarben des Hintergrundbilds';

  @override
  String get wallpaperResetOriginal => 'Zurück zum Original';

  @override
  String get wallpaperAll => 'Alle';

  @override
  String get wallpaperApplyTo => 'Anwenden auf';

  @override
  String get wallpaperAutoRotateApplyTo => 'Anwenden auf';

  @override
  String get wallpaperAutoRotateBatterySteps =>
      'Öffne Einstellungen, dann Apps, Prism und Akku. Stelle die Akkunutzung auf „Uneingeschränkt“.';

  @override
  String get wallpaperAutoRotateBatteryTip =>
      'Wenn sich Hintergrundbilder nicht mehr ändern, stelle die Akkunutzung für Prism auf „Uneingeschränkt“. Öffne dazu Einstellungen, Apps, Prism und Akku.';

  @override
  String get wallpaperAutoRotateBothScreens => 'Beide';

  @override
  String get wallpaperAutoRotateChangeError => 'Hintergrundbild konnte nicht geändert werden.';

  @override
  String get wallpaperAutoRotateChangeLabel => 'Ändern';

  @override
  String get wallpaperAutoRotateChargingDescription =>
      'Bei angeschlossenem Ladegerät wechseln, höchstens einmal pro Intervall';

  @override
  String get wallpaperAutoRotateChargingOnly => 'Nur während des Ladens';

  @override
  String get wallpaperAutoRotateCopySteps => 'Anleitung kopieren';

  @override
  String get wallpaperAutoRotateCouldNotStart => 'Start nicht möglich. Versuche es erneut.';

  @override
  String wallpaperAutoRotateDownloadedCount(int cached, int total) {
    final intl.NumberFormat cachedNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String cachedString = cachedNumberFormat.format(cached);
    final intl.NumberFormat totalNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: 'Hintergrundbilder',
      one: 'Hintergrundbild',
    );
    return '$cachedString von $totalString $_temp0 heruntergeladen';
  }

  @override
  String wallpaperAutoRotateEnabledUntil(String date) {
    return 'Pass aktiv bis $date';
  }

  @override
  String get wallpaperAutoRotateGotIt => 'Verstanden';

  @override
  String get wallpaperAutoRotateHomeScreen => 'Startbildschirm';

  @override
  String get wallpaperAutoRotateInterval12Hours => 'Alle 12 Stunden';

  @override
  String get wallpaperAutoRotateInterval15 => 'Alle 15 Min. (hoher Akkuverbrauch)';

  @override
  String get wallpaperAutoRotateInterval30 => 'Alle 30 Min.';

  @override
  String get wallpaperAutoRotateInterval3Days => 'Alle 3 Tage';

  @override
  String get wallpaperAutoRotateInterval3Hours => 'Alle 3 Stunden';

  @override
  String get wallpaperAutoRotateInterval6Hours => 'Alle 6 Stunden';

  @override
  String get wallpaperAutoRotateIntervalDay => 'Jeden Tag';

  @override
  String get wallpaperAutoRotateIntervalHour => 'Jede Stunde';

  @override
  String get wallpaperAutoRotateIntervalWeek => 'Jede Woche';

  @override
  String get wallpaperAutoRotateKeepRunning => 'Weiterlaufen lassen';

  @override
  String get wallpaperAutoRotateLoadError =>
      'Einstellungen für den automatischen Wechsel konnten nicht geladen werden.';

  @override
  String get wallpaperAutoRotateLoadingWalls => 'Hintergrundbilder werden geladen';

  @override
  String get wallpaperAutoRotateLockScreen => 'Sperrbildschirm';

  @override
  String wallpaperAutoRotateMix(int count, String source) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Hintergrundbilder von $source in der Auswahl',
      one: '1 Hintergrundbild von $source in der Auswahl',
    );
    return '$_temp0';
  }

  @override
  String wallpaperAutoRotateMixCapped(int count, String source) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Hintergrundbilder von $source in der Auswahl. Die ersten 100 werden verwendet.',
      one: '1 Hintergrundbild von $source in der Auswahl. Die ersten 100 werden verwendet.',
    );
    return '$_temp0';
  }

  @override
  String wallpaperAutoRotateNextChange(String time) {
    return 'Nächster Wechsel gegen $time';
  }

  @override
  String wallpaperAutoRotateNounCategory(String category) {
    return '$category';
  }

  @override
  String get wallpaperAutoRotateNounDownloads => 'Downloads';

  @override
  String get wallpaperAutoRotateNounFavourites => 'Favoriten';

  @override
  String get wallpaperAutoRotateNounHistory => 'dein Verlauf';

  @override
  String get wallpaperAutoRotateNounWotd => 'Hintergrundbild des Tages';

  @override
  String get wallpaperAutoRotateOff => 'Aus';

  @override
  String get wallpaperAutoRotateOffEnded =>
      'Der automatische Wechsel ist aus, weil dein Prism-Pro-Abo oder Pass abgelaufen ist.';

  @override
  String get wallpaperAutoRotateOpenDownloads => 'Downloads öffnen';

  @override
  String get wallpaperAutoRotateOpenFavourites => 'Favoriten öffnen';

  @override
  String get wallpaperAutoRotatePassEnabled => 'Der automatische Wechsel ist 7 Tage lang aktiv.';

  @override
  String wallpaperAutoRotatePassPurchase(int coins) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    return '7-Tage-Pass · $coinsString Coins';
  }

  @override
  String get wallpaperAutoRotatePickCategory => 'Kategorie auswählen';

  @override
  String wallpaperAutoRotatePreparing(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Hintergrundbilder werden vorbereitet',
      one: '1 Hintergrundbild wird vorbereitet',
    );
    return '$_temp0';
  }

  @override
  String get wallpaperAutoRotateProBody => 'Teste die Funktion 7 Tage lang mit Coins oder hol dir Prism Pro.';

  @override
  String get wallpaperAutoRotateProTitle => 'Automatischer Wechsel ist eine Prism-Pro-Funktion.';

  @override
  String wallpaperAutoRotateReadyCount(int cached, int total) {
    final intl.NumberFormat cachedNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String cachedString = cachedNumberFormat.format(cached);
    final intl.NumberFormat totalNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: 'Hintergrundbilder',
      one: 'Hintergrundbild',
    );
    return '$cachedString von $totalString $_temp0 bereit';
  }

  @override
  String get wallpaperAutoRotateScheduled => 'Geplant';

  @override
  String get wallpaperAutoRotateShuffle => 'Zufällige Reihenfolge';

  @override
  String get wallpaperAutoRotateShuffleDescription => 'Zufällige statt fortlaufender Reihenfolge';

  @override
  String get wallpaperAutoRotateSourceCategory => 'Kategorie';

  @override
  String get wallpaperAutoRotateSourceDownloads => 'Downloads';

  @override
  String get wallpaperAutoRotateSourceFavourites => 'Favoriten';

  @override
  String get wallpaperAutoRotateSourceHistory => 'Verlauf';

  @override
  String get wallpaperAutoRotateSourceLabel => 'Quelle';

  @override
  String get wallpaperAutoRotateSourceLoadError =>
      'Hintergrundbilder konnten nicht geladen werden. Prüfe deine Verbindung.';

  @override
  String get wallpaperAutoRotateSourceWotd => 'Hintergrundbild des Tages';

  @override
  String get wallpaperAutoRotateStartError => 'Automatischer Hintergrundbild-Wechsel konnte nicht gestartet werden.';

  @override
  String get wallpaperAutoRotateStarting => 'Wird gestartet';

  @override
  String get wallpaperAutoRotateStatusLabel => 'Status';

  @override
  String get wallpaperAutoRotateStepsCopied => 'Anleitung kopiert.';

  @override
  String get wallpaperAutoRotateStopError => 'Automatischer Hintergrundbild-Wechsel konnte nicht beendet werden.';

  @override
  String get wallpaperAutoRotateTitle => 'Automatischer Wechsel';

  @override
  String get wallpaperAutoRotateTooFewCategory =>
      'Diese Kategorie enthält weniger als 2 Hintergrundbilder. Wähle eine andere.';

  @override
  String get wallpaperAutoRotateTooFewDownloads =>
      'Lade mindestens 2 Hintergrundbilder herunter, um sie automatisch zu wechseln.';

  @override
  String get wallpaperAutoRotateTooFewFavourites =>
      'Füge mindestens 2 Hintergrundbilder zu deinen Favoriten hinzu, um sie automatisch zu wechseln.';

  @override
  String get wallpaperAutoRotateTooFewHistory =>
      'Lege mindestens 2 Hintergrundbilder aus Prism fest, um sie automatisch zu wechseln.';

  @override
  String get wallpaperAutoRotateTooFewWotd => 'Es gibt noch nicht genug vergangene Tagesauswahlen.';

  @override
  String get wallpaperAutoRotateUnlockError =>
      'Automatischer Wechsel konnte nicht freigeschaltet werden. Versuche es erneut.';

  @override
  String get wallpaperAutoRotateUpdateError => 'Automatischer Wechsel konnte nicht aktualisiert werden.';

  @override
  String get wallpaperBack => 'Zurück';

  @override
  String get wallpaperBlockCreator => 'Künstler blockieren';

  @override
  String get wallpaperBlockCreatorNotFound => 'Künstler nicht gefunden. Versuche es erneut.';

  @override
  String get wallpaperBoostAlready => 'Bereits hervorgehoben.';

  @override
  String wallpaperBoostAlreadyUntil(String time) {
    return 'Bereits bis $time hervorgehoben.';
  }

  @override
  String wallpaperBoostConfirmButton(int coins) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    return 'Für $coinsString Coins hervorheben';
  }

  @override
  String wallpaperBoostConfirmMessage(int coins) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    return 'Zeige dieses Hintergrundbild 24 Stunden lang im Startseiten-Karussell und ganz oben bei „Im Trend“ für $coinsString Coins.';
  }

  @override
  String wallpaperBoostDurationAndCost(int coins) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    return '24 Stunden ganz oben · $coinsString Coins';
  }

  @override
  String get wallpaperBoostFailed => 'Dieses Hintergrundbild konnte nicht hervorgehoben werden. Versuche es erneut.';

  @override
  String get wallpaperBoostOnlyApproved =>
      'Nur freigegebene Hintergrundbilder, die du hochgeladen hast, können hervorgehoben werden.';

  @override
  String get wallpaperBoostSlotsTaken => 'Alle Plätze zum Hervorheben sind belegt. Versuche es später erneut.';

  @override
  String wallpaperBoostSlotsTakenUntil(String time) {
    return 'Alle Plätze zum Hervorheben sind belegt. Der nächste wird um $time frei.';
  }

  @override
  String get wallpaperBoostTitle => 'Im Trend hervorheben';

  @override
  String get wallpaperBoostedSuccess => 'Hervorgehoben. Jetzt auf der Startseite und bei „Im Trend“ sichtbar.';

  @override
  String get wallpaperBoostedTag => 'Hervorgehoben';

  @override
  String wallpaperBoostedUntil(String time) {
    return 'Hervorgehoben bis $time';
  }

  @override
  String get wallpaperBrowseWallpapers => 'Hintergrundbilder entdecken';

  @override
  String wallpaperByCreator(String name) {
    return 'Hintergrundbild von $name';
  }

  @override
  String get wallpaperByPrismCreator => 'Hintergrundbild von einem Prism-Künstler';

  @override
  String get wallpaperCategories => 'Kategorien';

  @override
  String get wallpaperCategory => 'Kategorie';

  @override
  String get wallpaperCategoryFeedEmptyBody => 'Es kommen regelmäßig neue dazu. Schau bald wieder vorbei.';

  @override
  String get wallpaperCategoryFeedEmptyTitle => 'Hier gibt es noch keine Hintergrundbilder';

  @override
  String wallpaperCategoryNamed(String name) {
    return 'Kategorie, $name';
  }

  @override
  String get wallpaperChangeNow => 'Jetzt ändern';

  @override
  String get wallpaperCheckBackSoon => 'Schau bald wieder vorbei.';

  @override
  String get wallpaperCheckBackTomorrow => 'Schau morgen wieder vorbei.';

  @override
  String get wallpaperCheckConnection => 'Prüfe deine Verbindung und versuche es erneut.';

  @override
  String get wallpaperClear => 'Leeren';

  @override
  String get wallpaperClearFilters => 'Filter zurücksetzen';

  @override
  String get wallpaperClearHistoryAction => 'Verlauf leeren';

  @override
  String get wallpaperClearHistoryBody =>
      'Dadurch wird die Liste der von dir festgelegten Hintergrundbilder entfernt. Deine Hintergrundbilder bleiben unverändert.';

  @override
  String get wallpaperClearHistoryTitle => 'Verlauf leeren?';

  @override
  String get wallpaperClearSearch => 'Suche leeren';

  @override
  String get wallpaperClosePreview => 'Vorschau schließen';

  @override
  String get wallpaperCollapseDetails => 'Details zum Hintergrundbild einklappen';

  @override
  String get wallpaperCollection => 'Sammlung';

  @override
  String get wallpaperCollectionLoadError => 'Diese Sammlung konnte nicht geladen werden';

  @override
  String wallpaperCollectionNamed(String name) {
    return 'Sammlung, $name';
  }

  @override
  String wallpaperCollectionPreviewUnlocked(int coins) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    return 'Vorschau für 24 Stunden freigeschaltet (−$coinsString Coins).';
  }

  @override
  String get wallpaperCollectionRefreshError => 'Aktualisieren nicht möglich. Zum erneuten Laden nach unten ziehen.';

  @override
  String get wallpaperCollectionsEmptyBody => 'Ziehe zum Aktualisieren nach unten oder schau bald wieder vorbei.';

  @override
  String get wallpaperCollectionsEmptyTitle => 'Noch keine Sammlungen';

  @override
  String get wallpaperCopyAccentHexHint => 'Zum Kopieren des Hex-Farbwerts lange drücken';

  @override
  String wallpaperCount(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Hintergrundbilder',
      one: '1 Hintergrundbild',
      zero: 'Keine Hintergrundbilder',
    );
    return '$_temp0';
  }

  @override
  String get wallpaperDelete => 'Löschen';

  @override
  String get wallpaperDeleteManyDownloadsBody =>
      'Sie werden von diesem Gerät entfernt. Du kannst sie später erneut herunterladen.';

  @override
  String wallpaperDeleteManyDownloadsTitle(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString Downloads löschen?';
  }

  @override
  String get wallpaperDeleteOneDownloadBody =>
      'Es wird von diesem Gerät entfernt. Du kannst es später erneut herunterladen.';

  @override
  String get wallpaperDeleteOneDownloadTitle => 'Diesen Download löschen?';

  @override
  String get wallpaperDepthEditorSubtitle => 'Tippe im Sperrbildschirm-Editor auf ••• und dann auf „Tiefeneffekt“.';

  @override
  String get wallpaperDepthEffect => 'Tiefeneffekt';

  @override
  String get wallpaperDepthSubjectSubtitle => 'Dein Motiv liegt vor der Uhr.';

  @override
  String get wallpaperSpatialScene => 'Räumliche Szene';

  @override
  String get wallpaperSpatialGreatSubtitle => 'Klare Tiefe. Ergibt einen starken 3D-Sperrbildschirm.';

  @override
  String get wallpaperSpatialOkSubtitle => 'Etwas Tiefe. Der 3D-Effekt ist sanft.';

  @override
  String get wallpaperSpatialGuideTitle => 'Als räumliche Szene festlegen';

  @override
  String get wallpaperSpatialGuideBody => 'Auf dem iPhone 12 oder neuer mit iOS 26:';

  @override
  String get wallpaperSpatialStepSave => 'Speichere dieses Wallpaper in Fotos.';

  @override
  String get wallpaperSpatialStepPick =>
      'Berühre und halte auf dem Sperrbildschirm den Bildschirm. Tippe auf die Taste Hinzufügen, tippe auf Fotos und wähle dann das Foto aus.';

  @override
  String get wallpaperSpatialStepButton =>
      'Tippe auf die Schaltfläche Räumliche Szene, um den 3D-Effekt einzuschalten, und dann auf Hinzufügen.';

  @override
  String get wallpaperSpatialPreviewLabel => '3D';

  @override
  String get wallpaperSpatialPreviewOn => 'In 3D ansehen';

  @override
  String get wallpaperSpatialPreviewOff => '3D-Vorschau ausschalten';

  @override
  String get wallpaperSpatialDragHint => 'Ziehen zum Neigen';

  @override
  String get wallpaperDetailColorCodeCopied => 'Farbcode in die Zwischenablage kopiert';

  @override
  String get wallpaperDetailNotFound => 'Hintergrundbild nicht gefunden';

  @override
  String get wallpaperDiscard => 'Verwerfen';

  @override
  String get wallpaperDismiss => 'Schließen';

  @override
  String get wallpaperDownload => 'Herunterladen';

  @override
  String wallpaperDownloadCount(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Downloads',
      one: '1 Download',
    );
    return '$_temp0';
  }

  @override
  String get wallpaperDownloadSortName => 'Name';

  @override
  String get wallpaperDownloadSortNewest => 'Neueste zuerst';

  @override
  String get wallpaperDownloadSortOldest => 'Älteste zuerst';

  @override
  String get wallpaperDownloadWallpaper => 'Hintergrundbild herunterladen';

  @override
  String get wallpaperDownloadedWallpaper => 'Heruntergeladenes Hintergrundbild';

  @override
  String get wallpaperDownloadedWallpaperUnavailable => 'Heruntergeladenes Hintergrundbild nicht verfügbar';

  @override
  String wallpaperDownloadsDeleteError(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Downloads konnten nicht gelöscht werden.',
      one: '1 Download konnte nicht gelöscht werden.',
    );
    return '$_temp0';
  }

  @override
  String get wallpaperDownloadsEmptyBody => 'Hier findest du deine heruntergeladenen Hintergrundbilder.';

  @override
  String get wallpaperDownloadsEmptyTitle => 'Noch keine Downloads';

  @override
  String get wallpaperDownloadsLoadError => 'Deine Downloads konnten nicht geladen werden';

  @override
  String get wallpaperDownloadsLoadHelp => 'Prüfe den Speicherzugriff und versuche es erneut.';

  @override
  String get wallpaperDownloadsRefreshError => 'Downloads konnten nicht aktualisiert werden. Versuche es erneut.';

  @override
  String get wallpaperDownloadsShareError => 'Teilen nicht möglich. Versuche es erneut.';

  @override
  String get wallpaperDownloadsTitle => 'Downloads';

  @override
  String get wallpaperEdit => 'Bearbeiten';

  @override
  String get wallpaperEditTitle => 'Hintergrundbild bearbeiten';

  @override
  String get wallpaperExpandDetails => 'Details zum Hintergrundbild ausklappen';

  @override
  String get wallpaperFavourite => 'Zu Favoriten hinzufügen';

  @override
  String get wallpaperFavouriteAddedToast => 'Zu Favoriten hinzugefügt.';

  @override
  String get wallpaperFavouriteClearAccountMessage => 'Dadurch werden sie aus deinem Konto entfernt.';

  @override
  String get wallpaperFavouriteClearAll => 'Alle Favoriten entfernen';

  @override
  String get wallpaperFavouriteClearDeviceMessage => 'Dadurch werden sie von diesem Gerät entfernt.';

  @override
  String get wallpaperFavouriteClearError => 'Favoriten konnten nicht entfernt werden. Versuche es erneut.';

  @override
  String wallpaperFavouriteClearManyTitle(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString Favoriten entfernen?';
  }

  @override
  String get wallpaperFavouriteClearOneTitle => '1 Favorit entfernen?';

  @override
  String wallpaperFavouriteClearedMany(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Favoriten entfernt',
      one: '1 Favorit entfernt',
    );
    return '$_temp0';
  }

  @override
  String get wallpaperFavouriteClearedOne => '1 Favorit entfernt';

  @override
  String wallpaperFavouriteCount(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Favoriten',
      one: '1 Favorit',
      zero: 'Keine Favoriten',
    );
    return '$_temp0';
  }

  @override
  String get wallpaperFavouriteEmptyBody => 'Tippe bei einem Hintergrundbild auf das Herz, um es hier zu speichern.';

  @override
  String get wallpaperFavouriteEmptyTitle => 'Noch keine Favoriten';

  @override
  String get wallpaperFavouriteExport => 'Favoriten exportieren';

  @override
  String get wallpaperFavouriteExportEmpty => 'Noch keine Favoriten zum Exportieren.';

  @override
  String get wallpaperFavouriteExportError => 'Favoriten konnten nicht exportiert werden. Versuche es erneut.';

  @override
  String get wallpaperFavouriteGuestPrompt => 'Melde dich an, damit deine Favoriten auf allen Geräten verfügbar sind';

  @override
  String get wallpaperFavouriteLoadError => 'Deine Favoriten konnten nicht geladen werden';

  @override
  String get wallpaperFavouriteMoreActions => 'Weitere Aktionen für Favoriten';

  @override
  String get wallpaperFavouriteNoMatch => 'Keine passenden Favoriten';

  @override
  String get wallpaperFavouriteNotSynced => 'Nicht synchronisiert';

  @override
  String get wallpaperFavouriteRefreshFallback =>
      'Favoriten konnten nicht aktualisiert werden. Deine gespeicherte Liste wird angezeigt.';

  @override
  String get wallpaperFavouriteRemove => 'Entfernen';

  @override
  String get wallpaperFavouriteRemoveAction => 'Aus Favoriten entfernen';

  @override
  String get wallpaperFavouriteRemoveError => 'Favoriten konnten nicht entfernt werden. Versuche es erneut.';

  @override
  String wallpaperFavouriteRemovedMany(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Favoriten entfernt',
      one: '1 Favorit entfernt',
    );
    return '$_temp0';
  }

  @override
  String get wallpaperFavouriteRemovedOne => 'Aus Favoriten entfernt';

  @override
  String get wallpaperFavouriteRemovedToast => 'Aus Favoriten entfernt.';

  @override
  String get wallpaperFavouriteRestoreError => 'Favoriten konnten nicht wiederhergestellt werden.';

  @override
  String get wallpaperFavouriteSearchHint => 'Nach Künstler oder Kategorie suchen';

  @override
  String get wallpaperFavouriteSetUsesFirst => 'Festgelegt wird das zuerst ausgewählte Hintergrundbild';

  @override
  String get wallpaperFavouriteShareError => 'Teilen nicht möglich. Versuche es erneut.';

  @override
  String get wallpaperFavouriteSortOldest => 'Älteste zuerst';

  @override
  String get wallpaperFavouriteSortRecentlyAdded => 'Zuletzt hinzugefügt';

  @override
  String get wallpaperFavouriteSortSource => 'Quelle';

  @override
  String get wallpaperFavouriteStatus => 'In deinen Favoriten';

  @override
  String get wallpaperFavouriteTryDifferent => 'Versuche eine andere Suche oder Quelle.';

  @override
  String get wallpaperFavouriteUnavailableLegacy =>
      'Dieser Favorit stammt aus einer älteren Version und kann nicht geöffnet werden. Zum Entfernen gedrückt halten.';

  @override
  String get wallpaperFavouriteWaitingSync => 'Wartet auf Synchronisierung';

  @override
  String get wallpaperFavouritesTitle => 'Favoriten';

  @override
  String get wallpaperFeedAnnouncement => 'Ankündigung';

  @override
  String get wallpaperFeedCaughtUpBody => 'Ziehe zum Aktualisieren nach unten. Hier erscheinen neue Empfehlungen.';

  @override
  String get wallpaperFeedCaughtUpTitle => 'Du bist auf dem neuesten Stand';

  @override
  String get wallpaperFeedClearHistoryError => 'Verlauf konnte nicht geleert werden. Versuche es erneut.';

  @override
  String get wallpaperFeedDiscovery => 'Entdecken';

  @override
  String get wallpaperFeedEmptyBody =>
      'Folge Künstlern oder wähle Interessen aus, damit wir dir mehr von dem zeigen können, was dir gefällt.';

  @override
  String get wallpaperFeedEmptyTitle => 'Gestalte deinen Feed';

  @override
  String get wallpaperFeedFollowingEmptyTitle => 'Folge Künstlern, um ihre neuen Hintergrundbilder hier zu sehen';

  @override
  String get wallpaperFeedFollowingLoadError =>
      'Dein Feed mit neuen Beiträgen von Künstlern, denen du folgst, konnte nicht geladen werden';

  @override
  String get wallpaperFeedLatestLoadError => 'Die neuesten Hintergrundbilder konnten nicht geladen werden';

  @override
  String get wallpaperFeedLearnedFromYou => 'Von dir gelernt';

  @override
  String get wallpaperFeedLearningEmpty =>
      'Öffne, speichere und verwende Hintergrundbilder, um deinem Feed zu zeigen, was dir gefällt.';

  @override
  String get wallpaperFeedLearningHistoryCleared => 'Lernverlauf geleert';

  @override
  String get wallpaperFeedLoadError => 'Dein Feed konnte nicht geladen werden';

  @override
  String get wallpaperFeedLoadMoreError => 'Weitere Inhalte konnten nicht geladen werden. Versuche es erneut.';

  @override
  String get wallpaperFeedMixAdventurous => 'Abenteuerlustig';

  @override
  String get wallpaperFeedMixAdventurousDescription => 'Mehr Hintergrundbilder abseits deines Geschmacks.';

  @override
  String get wallpaperFeedMixBalanced => 'Ausgewogen';

  @override
  String get wallpaperFeedMixBalancedDescription => 'Dein Geschmack, mit ein paar Überraschungen.';

  @override
  String get wallpaperFeedMixFamiliar => 'Vertraut';

  @override
  String get wallpaperFeedMixFamiliarDescription => 'Vor allem das, was dir ohnehin gefällt.';

  @override
  String wallpaperFeedPickAtLeast(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Wähle mindestens $countString aus';
  }

  @override
  String wallpaperFeedPickedCount(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString ausgewählt';
  }

  @override
  String get wallpaperFeedPopularEmptyTitle => 'Noch keine beliebten Hintergrundbilder';

  @override
  String get wallpaperFeedPopularLoadError => 'Beliebte Hintergrundbilder konnten nicht geladen werden';

  @override
  String get wallpaperFeedPullToRefresh => 'Zum Aktualisieren nach unten ziehen.';

  @override
  String get wallpaperFeedRefreshError => 'Dein Feed konnte nicht aktualisiert werden.';

  @override
  String get wallpaperFeedSaveError => 'Feed-Einstellungen konnten nicht gespeichert werden. Versuche es erneut.';

  @override
  String get wallpaperFeedSettingsHint => 'Doppeltippen, um die Feed-Einstellungen zu öffnen';

  @override
  String get wallpaperFeedStartingPoints => 'Ausgangspunkte';

  @override
  String get wallpaperFeedTabFollowing => 'Ich folge';

  @override
  String get wallpaperFeedTabForYou => 'Für dich';

  @override
  String get wallpaperFeedTabLatest => 'Neueste';

  @override
  String get wallpaperFeedTabPopular => 'Beliebt';

  @override
  String get wallpaperFeedTabTrending => 'Im Trend';

  @override
  String get wallpaperFeedTuneDescription => 'Prism lernt daraus, was du öffnest, speicherst und festlegst.';

  @override
  String get wallpaperFeedTuneTitle => 'Passe deinen Feed an';

  @override
  String get wallpaperFeedUpdating => 'Wird aktualisiert';

  @override
  String get wallpaperFeedWallsLoadError => 'Hintergrundbilder konnten nicht geladen werden';

  @override
  String get wallpaperFewerLikeThisConfirmation => 'Du wirst weniger Hintergrundbilder dieser Art sehen.';

  @override
  String get wallpaperFewerLikeThisUndo => 'Rückgängig';

  @override
  String get wallpaperFileMovedOrDeleted => 'Die Datei wurde möglicherweise verschoben oder gelöscht.';

  @override
  String wallpaperFilterApplyCost(int coins, int missing) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);
    final intl.NumberFormat missingNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String missingString = missingNumberFormat.format(missing);

    return 'Dieser Filter kostet $coinsString Coins. Dir fehlen noch $missingString.';
  }

  @override
  String get wallpaperFilterBlur => 'Weichzeichnen';

  @override
  String get wallpaperFilterBrightness => 'Helligkeit';

  @override
  String get wallpaperFilterEffectEdge => 'Kanten';

  @override
  String get wallpaperFilterEffectEmboss => 'Relief';

  @override
  String get wallpaperFilterEffectHighPass => 'Hochpass';

  @override
  String get wallpaperFilterEffectSharpen => 'Schärfen';

  @override
  String get wallpaperFilterHoldToCompare => 'Zum Vergleichen gedrückt halten';

  @override
  String get wallpaperFilterHue => 'Farbton';

  @override
  String get wallpaperFilterLightness => 'Farbhelligkeit';

  @override
  String get wallpaperFilterLightnessUnavailable => 'Farbhelligkeit ist auf diesem Gerät nicht verfügbar.';

  @override
  String get wallpaperFilterNeedCoins => 'Für den Premium-Filter brauchst du Coins';

  @override
  String get wallpaperFilterOriginal => 'Original';

  @override
  String get wallpaperFilterSaturation => 'Sättigung';

  @override
  String get wallpaperFilterSaveError =>
      'Die Hintergrundbildfilter konnten nicht gespeichert werden. Bitte versuche es erneut!';

  @override
  String get wallpaperFilterTabAdjustments => 'Anpassen';

  @override
  String get wallpaperFilterTabFilters => 'Filter';

  @override
  String wallpaperFilterUnlocked(int coins) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    return 'Premium-Filter für diese Bearbeitung freigeschaltet (−$coinsString Coins).';
  }

  @override
  String get wallpaperFilterTabCrop => 'Zuschneiden';

  @override
  String get wallpaperCropPresetFree => 'Frei';

  @override
  String get wallpaperCropPresetPhone => 'Dieses Telefon';

  @override
  String get wallpaperCropPresetPortrait => '9:16';

  @override
  String get wallpaperCropPresetSquare => '1:1';

  @override
  String get wallpaperCropPresetLandscape => '16:9 Desktop';

  @override
  String get wallpaperCropPresetOriginal => 'Original';

  @override
  String get wallpaperCropRotate => '90° drehen';

  @override
  String get wallpaperCropReset => 'Zuschnitt zurücksetzen';

  @override
  String get wallpaperCropArea => 'Zuschneidebereich';

  @override
  String wallpaperCropSize(int width, int height) {
    return '$width × $height px';
  }

  @override
  String get wallpaperCropCornerTopLeft => 'Obere linke Ecke';

  @override
  String get wallpaperCropCornerTopRight => 'Obere rechte Ecke';

  @override
  String get wallpaperCropCornerBottomLeft => 'Untere linke Ecke';

  @override
  String get wallpaperCropCornerBottomRight => 'Untere rechte Ecke';

  @override
  String get wallpaperExportTimedOut =>
      'Speichern hat zu lange gedauert. Versuche einen kleineren Zuschnitt oder weniger Filter.';

  @override
  String get wallpaperFitBlur => 'Mit Weichzeichner einpassen';

  @override
  String get wallpaperFitColour => 'Mit Farbe einpassen';

  @override
  String get wallpaperFitFill => 'Ausfüllen';

  @override
  String get wallpaperGenericError => 'Etwas ist schiefgelaufen!';

  @override
  String get wallpaperGoBack => 'Zurückgehen';

  @override
  String get wallpaperGotItFewerLikeThis => 'Verstanden. Du wirst weniger Hintergrundbilder dieser Art sehen.';

  @override
  String get wallpaperHidePreviewControls => 'Steuerelemente ausblenden';

  @override
  String get wallpaperHistoryBothScreens => 'Beide Bildschirme';

  @override
  String get wallpaperHistoryCurrent => 'Aktuell';

  @override
  String get wallpaperHistoryCurrentPrefix => 'Aktuell. ';

  @override
  String get wallpaperHistoryEmptyBody =>
      'Hier erscheinen Hintergrundbilder, die du festlegst. So kannst du sie erneut verwenden.';

  @override
  String get wallpaperHistoryEmptyTitle => 'Noch keine Hintergrundbilder';

  @override
  String get wallpaperHistoryRemoveAction => 'Aus dem Verlauf entfernen';

  @override
  String get wallpaperHomeAppName => 'Prism';

  @override
  String get wallpaperImageSemanticHint =>
      'Gedrückt halten für Favoriten, Teilen und Zurücksetzen. Für Details scrollen.';

  @override
  String get wallpaperPreviousInFeed => 'Vorheriges Hintergrundbild';

  @override
  String get wallpaperNextInFeed => 'Nächstes Hintergrundbild';

  @override
  String get wallpaperImageSemanticLabel => 'Hintergrundbild';

  @override
  String get wallpaperImmersiveHint => 'Tippen, um Steuerelemente auszublenden';

  @override
  String get wallpaperInsufficientCoins => 'Nicht genug Coins. Verdiene Coins bei „Belohnungen“.';

  @override
  String wallpaperInterestLearnedLabel(String label, int percent) {
    final intl.NumberFormat percentNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String percentString = percentNumberFormat.format(percent);

    return 'Gelernt: $label, $percentString Prozent';
  }

  @override
  String wallpaperInterestSelectedLabel(String name, String selection) {
    return 'Interesse: $name, $selection';
  }

  @override
  String get wallpaperLandscapeCrop => 'Querformat-Hintergrundbild. Die Seiten werden abgeschnitten.';

  @override
  String get wallpaperLibraryCollections => 'Sammlungen';

  @override
  String get wallpaperLibraryDownloads => 'Downloads';

  @override
  String get wallpaperLibraryFavourites => 'Favoriten';

  @override
  String get wallpaperLibraryHistory => 'Verlauf';

  @override
  String get wallpaperLibraryTitle => 'Mediathek';

  @override
  String get wallpaperLive => 'Live';

  @override
  String get wallpaperLiveApplied => 'Live-Hintergrundbild festgelegt.';

  @override
  String wallpaperLiveApplyPhotoDescription(String style) {
    return 'Vorschau: $style';
  }

  @override
  String get wallpaperLiveBatterySaver => 'Energiesparmodus';

  @override
  String get wallpaperLiveChooseAnotherVideo => 'Anderes Video auswählen';

  @override
  String get wallpaperLiveChooseVideo => 'Video auswählen';

  @override
  String get wallpaperLiveConfirmPreview => 'Bestätige in der Systemvorschau.';

  @override
  String get wallpaperLiveConfirmHome =>
      'Tippe in der Vorschau auf „Hintergrundbild festlegen“ und dann auf „Startbildschirm“.';

  @override
  String get wallpaperLiveConfirmLock =>
      'Tippe in der Vorschau auf „Hintergrundbild festlegen“ und dann auf „Sperrbildschirm“.';

  @override
  String get wallpaperLiveConfirmBoth =>
      'Tippe in der Vorschau auf „Hintergrundbild festlegen“ und dann auf „Startbildschirm und Sperrbildschirm“.';

  @override
  String get wallpaperLiveSameWallBothScreens =>
      'Bestätige in der Systemvorschau. Dieses Handy zeigt auf beiden Bildschirmen dasselbe Live-Hintergrundbild.';

  @override
  String wallpaperLiveScreensResult(String home, String lock) {
    return 'Startbildschirm: $home. Sperrbildschirm: $lock.';
  }

  @override
  String get wallpaperLiveScreenOther => 'ein anderes Hintergrundbild';

  @override
  String get wallpaperLiveScreenPrismWall => 'ein Prism-Live-Hintergrundbild';

  @override
  String get wallpaperLivePickForHome => 'Hintergrundbild für den Startbildschirm wählen';

  @override
  String get wallpaperLivePickForLock => 'Hintergrundbild für den Sperrbildschirm wählen';

  @override
  String get wallpaperLiveDeviceUnavailable => 'Auf diesem Gerät nicht verfügbar';

  @override
  String get wallpaperLiveErrorGeneric => 'Live-Hintergrundbild konnte nicht festgelegt werden. Versuche es erneut.';

  @override
  String get wallpaperLiveErrorImageTooLarge => 'Dieses Bild ist für ein Live-Hintergrundbild zu groß.';

  @override
  String get wallpaperLiveErrorMemory => 'Nicht genug Speicher. Schließe andere Apps und versuche es erneut.';

  @override
  String get wallpaperLiveErrorNotAllowed =>
      'Dein Gerät oder Arbeitsprofil erlaubt keine Änderungen am Hintergrundbild.';

  @override
  String get wallpaperLiveErrorPermission => 'Prism darf diese Datei nicht lesen.';

  @override
  String get wallpaperLiveErrorPreview => 'Systemvorschau konnte nicht geöffnet werden.';

  @override
  String get wallpaperLiveErrorReadFile => 'Datei konnte nicht gelesen werden. Versuche es erneut.';

  @override
  String get wallpaperLiveErrorStyle =>
      'Dieser Stil konnte auf dem Gerät nicht gestartet werden. Probiere einen anderen.';

  @override
  String get wallpaperLiveErrorTimeout => 'Zeitüberschreitung. Prüfe deine Verbindung und versuche es erneut.';

  @override
  String get wallpaperLiveErrorTooLarge => 'Diese Datei ist für ein Live-Hintergrundbild zu groß.';

  @override
  String get wallpaperLiveErrorVideo =>
      'Dieses Video kann nicht als Hintergrundbild verwendet werden. Probiere einen anderen Clip.';

  @override
  String wallpaperLiveFps(int fps) {
    final intl.NumberFormat fpsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String fpsString = fpsNumberFormat.format(fps);

    return '$fpsString Bilder pro Sekunde';
  }

  @override
  String wallpaperLiveGradientDescription(String style) {
    return 'Vorschau: $style';
  }

  @override
  String wallpaperLiveGradientSwatch(String index, String count) {
    return 'Farbverlauf $index von $count';
  }

  @override
  String get wallpaperLiveKeepPrismOpen => 'Lass Prism geöffnet und versuche es erneut.';

  @override
  String get wallpaperLiveModeGradients => 'Farbverläufe';

  @override
  String get wallpaperLiveModePhoto => 'Foto animieren';

  @override
  String get wallpaperLiveModeVideo => 'Video';

  @override
  String get wallpaperLiveNoVideo => 'Kein Video ausgewählt';

  @override
  String get wallpaperLivePreviewInstruction =>
      'Android öffnet eine Vorschau. Tippe dort auf „Hintergrundbild festlegen“.';

  @override
  String get wallpaperLiveProStyleRequired => 'Dieser Stil ist Teil von Prism Pro.';

  @override
  String get wallpaperLiveSetAction => 'Live-Hintergrundbild festlegen';

  @override
  String get wallpaperLiveShaderUnsupported =>
      'Dieses Gerät unterstützt keine Shader-Live-Hintergrundbilder. Probiere Video aus.';

  @override
  String get wallpaperLiveStyleAurora => 'Aurora';

  @override
  String get wallpaperLiveStyleAuroraDescription => 'Sanfte Farbbänder.';

  @override
  String get wallpaperLiveStyleBreathe => 'Atmen';

  @override
  String get wallpaperLiveStyleBreatheDescription => 'Ein sanftes Pulsieren, ein und aus.';

  @override
  String get wallpaperLiveStyleDrift => 'Treiben';

  @override
  String get wallpaperLiveStyleDriftDescription =>
      'Langsames Schwenken und Zoomen, folgt deinen Wischbewegungen auf dem Startbildschirm.';

  @override
  String get wallpaperLiveStyleMesh => 'Netz';

  @override
  String get wallpaperLiveStyleMeshDescription => 'Vermischte Farben, die sich langsam verändern.';

  @override
  String get wallpaperLiveStylePlasma => 'Plasma';

  @override
  String get wallpaperLiveStylePlasmaDescription => 'Sanfte, fließende Farben.';

  @override
  String get wallpaperLiveStyleRipple => 'Kräuselung';

  @override
  String get wallpaperLiveStyleRippleDescription => 'Wasserringe, die sich bei Berührung ausbreiten.';

  @override
  String get wallpaperLiveStyleShimmer => 'Schimmern';

  @override
  String get wallpaperLiveStyleShimmerDescription => 'Ein sanfter Lichtschein, der über das Bild wandert.';

  @override
  String get wallpaperLiveStyleDepth => '3D';

  @override
  String get wallpaperLiveStyleDepthDescription =>
      'Das Foto bewegt sich in die Tiefe, wenn du zwischen Startbildschirmen wischst und das Handy neigst.';

  @override
  String get wallpaperLiveStyleStarfield => 'Sternenfeld';

  @override
  String get wallpaperLiveStyleStarfieldDescription => 'Funkelnde Sterne auf tiefschwarzem Hintergrund.';

  @override
  String wallpaperLiveStyleUnlocked(String style) {
    return '$style ist 7 Tage lang freigeschaltet.';
  }

  @override
  String get wallpaperLiveStyleWaves => 'Wellen';

  @override
  String get wallpaperLiveStyleWavesDescription => 'Mehrere sich bewegende Wellen.';

  @override
  String get wallpaperLiveTextureDownloadFailed =>
      'Hintergrundbild konnte nicht heruntergeladen werden. Prüfe deine Verbindung und versuche es erneut.';

  @override
  String get wallpaperLiveTexturePrepareFailed => 'Hintergrundbild konnte nicht vorbereitet werden.';

  @override
  String get wallpaperLiveTextureTooDetailed => 'Dieses Hintergrundbild ist zu detailreich für eine Animation.';

  @override
  String get wallpaperLiveTitle => 'Live-Hintergrundbilder';

  @override
  String get wallpaperLiveUnavailableBody =>
      'Dafür ist ein Android-Smartphone mit Unterstützung für OpenGL-Live-Hintergrundbilder erforderlich.';

  @override
  String get wallpaperLiveUnavailableTitle => 'Live-Hintergrundbilder sind nicht verfügbar';

  @override
  String wallpaperLiveUnlockCoins(String coins) {
    return 'Freischalten · $coins Coins';
  }

  @override
  String wallpaperLiveUnlockError(String style) {
    return '$style konnte nicht freigeschaltet werden. Versuche es erneut.';
  }

  @override
  String wallpaperLiveUnlockStyleAction(String style, String coins) {
    return '$style 7 Tage freischalten · $coins Coins';
  }

  @override
  String get wallpaperLiveUnlockStyleBody =>
      'Schalte den Stil 7 Tage lang mit Coins frei oder hol dir Prism Pro für alle Stile.';

  @override
  String wallpaperLiveUnlockStyleTitle(String style) {
    return '$style ist ein kostenpflichtiger Stil';
  }

  @override
  String get wallpaperLiveUnsupported => 'Dieses Gerät kann keine Live-Hintergrundbilder anzeigen.';

  @override
  String get wallpaperLiveVideoChosen => 'Video ausgewählt';

  @override
  String get wallpaperLiveVideoDescription => 'Wird ohne Ton auf deinem Startbildschirm abgespielt. Bis zu 256 MB.';

  @override
  String get wallpaperLiveVideoReadFailed => 'Video konnte nicht gelesen werden. Wähle es erneut aus.';

  @override
  String get wallpaperLiveVideoTooLarge => 'Dieses Video ist größer als 256 MB. Wähle einen kürzeren Clip.';

  @override
  String get wallpaperLiveVideoUnsupported => 'Dieses Gerät kann kein Video als Hintergrundbild abspielen.';

  @override
  String get wallpaperLoadingImage => 'Bild wird geladen';

  @override
  String get wallpaperLoadingWallpaper => 'Hintergrundbild wird geladen';

  @override
  String get wallpaperLowResolutionScreen => 'Niedrige Auflösung für deinen Bildschirm';

  @override
  String get wallpaperMakeItLive => 'Animieren';

  @override
  String get wallpaperMatchSystemColour => 'Systemfarbe übernehmen';

  @override
  String get wallpaperMoreLikeThis => 'Mehr davon';

  @override
  String get wallpaperNavCollections => 'Sammlungen';

  @override
  String get wallpaperNavHome => 'Startseite';

  @override
  String get wallpaperNavRewards => 'Belohnungen';

  @override
  String get wallpaperNavSearch => 'Suche';

  @override
  String get wallpaperNew => 'Neu';

  @override
  String get wallpaperNotNow => 'Nicht jetzt';

  @override
  String get wallpaperNotSelected => 'nicht ausgewählt';

  @override
  String get wallpaperNotificationPromptBody =>
      'Jeden Morgen ein handverlesenes Hintergrundbild und Erinnerungen an deine Serie. Kein Spam.';

  @override
  String get wallpaperNotificationPromptTitle => 'Entdecke das Hintergrundbild des Tages';

  @override
  String get wallpaperOffline => 'Offline';

  @override
  String wallpaperOldVersionBody(String version) {
    return 'Version $version wird nicht mehr unterstützt. Aktualisiere Prism, um es weiterhin zu nutzen.';
  }

  @override
  String get wallpaperOldVersionDownloadLatest => 'Neueste Version herunterladen';

  @override
  String get wallpaperOldVersionTitle => 'Zeit für ein Update';

  @override
  String get wallpaperOnPrism => 'Hintergrundbild auf Prism';

  @override
  String get wallpaperOpenError => 'Dieses Hintergrundbild konnte nicht geladen werden';

  @override
  String get wallpaperOpenFileError => 'Dieses Hintergrundbild konnte nicht geöffnet werden';

  @override
  String get wallpaperOpenNotifications => 'Benachrichtigungen öffnen';

  @override
  String get wallpaperOtherSource => 'Sonstiges';

  @override
  String get wallpaperPastPicksEmpty => 'Noch keine vergangenen Tagesauswahlen';

  @override
  String get wallpaperPastPicksLoadError => 'Vergangene Tagesauswahlen konnten nicht geladen werden';

  @override
  String get wallpaperPastPicksTitle => 'Frühere Auswahlen';

  @override
  String get wallpaperPlacementDim => 'Abdunkeln';

  @override
  String get wallpaperPositionApproximate => 'Ungefähr. Dein Launcher kann abweichen.';

  @override
  String get wallpaperPremium => 'Premium';

  @override
  String get wallpaperPremiumCollection => 'Premium-Sammlung';

  @override
  String wallpaperPremiumCollectionNamed(String name) {
    return 'Premium-Sammlung, $name';
  }

  @override
  String get wallpaperPreviewHome => 'Startbildschirm';

  @override
  String get wallpaperPreviewIconClear => 'Klar';

  @override
  String get wallpaperPreviewIconDark => 'Dunkel';

  @override
  String get wallpaperPreviewIconDefault => 'Standard';

  @override
  String get wallpaperPreviewIconStyle => 'Symbolstil';

  @override
  String get wallpaperPreviewIconThemed => 'Themenbasiert';

  @override
  String get wallpaperPreviewIconTinted => 'Getönt';

  @override
  String get wallpaperPreviewLock => 'Sperrbildschirm';

  @override
  String get wallpaperPreviewOnScreen => 'Vorschau auf deinem Bildschirm';

  @override
  String get wallpaperPreviewSetBoth => 'Auf beiden Bildschirmen festlegen';

  @override
  String get wallpaperPreviewSetHome => 'Auf Startbildschirm festlegen';

  @override
  String get wallpaperPreviewSetLock => 'Auf Sperrbildschirm festlegen';

  @override
  String wallpaperPreviewUnlock24Hours(int cost) {
    final intl.NumberFormat costNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String costString = costNumberFormat.format(cost);

    return 'Für 24 Stunden freischalten (−$costString)';
  }

  @override
  String wallpaperPreviewUnlockCost(int cost) {
    final intl.NumberFormat costNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String costString = costNumberFormat.format(cost);

    return 'Sieh dir diese Premium-Sammlung 24 Stunden lang für $costString Coins an.';
  }

  @override
  String wallpaperPreviewUnlockCostMissing(int cost, int missing) {
    final intl.NumberFormat costNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String costString = costNumberFormat.format(cost);
    final intl.NumberFormat missingNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String missingString = missingNumberFormat.format(missing);

    return 'Eine Vorschau für 24 Stunden kostet $costString Coins. Dir fehlen noch $missingString.';
  }

  @override
  String wallpaperPreviewWatchAdUnlock(String adOption) {
    return '$adOption und freischalten';
  }

  @override
  String get wallpaperProcessing => 'Hintergrundbild wird verarbeitet';

  @override
  String get wallpaperProfileOpenError => 'Profil konnte nicht geöffnet werden';

  @override
  String get wallpaperQuickAddAction => 'Zu den Schnelleinstellungen hinzufügen';

  @override
  String get wallpaperQuickFavouriteDescription =>
      'Legt zufällig ein Hintergrundbild aus deinen Favoriten fest. Melde dich an und füge zuerst einige Hintergrundbilder zu deinen Favoriten hinzu.';

  @override
  String get wallpaperQuickFavouriteTitle => 'Kachel für zufälligen Favoriten';

  @override
  String get wallpaperQuickHowToTitle => 'Kachel hinzufügen';

  @override
  String get wallpaperQuickShuffleDescription =>
      'Tippe auf die Kachel, um zufällig ein Hintergrundbild aus der ausgewählten Kategorie festzulegen.';

  @override
  String get wallpaperQuickShuffleTitle => 'Kachel für zufälliges Hintergrundbild';

  @override
  String get wallpaperQuickStepEdit => 'Tippe auf den Stift oder das Bearbeitungssymbol.';

  @override
  String get wallpaperQuickStepFindPrism => 'Suche die Prism-Kacheln und ziehe sie zu deinen aktiven Kacheln.';

  @override
  String get wallpaperQuickStepShade => 'Wische zweimal nach unten, um die Benachrichtigungsleiste zu öffnen.';

  @override
  String get wallpaperQuickTargetBoth => 'Beide';

  @override
  String get wallpaperQuickTargetHome => 'Startbildschirm';

  @override
  String get wallpaperQuickTargetLock => 'Sperrbildschirm';

  @override
  String get wallpaperQuickTileAddError =>
      'Kachel konnte nicht hinzugefügt werden. Füge sie manuell über die Bearbeitung der Schnelleinstellungen hinzu.';

  @override
  String get wallpaperQuickTileAdded => 'Kachel zu den Schnelleinstellungen hinzugefügt.';

  @override
  String get wallpaperQuickTileAlreadyAdded => 'Diese Kachel ist bereits in den Schnelleinstellungen.';

  @override
  String get wallpaperQuickTileNotAdded => 'Kachel nicht hinzugefügt. Du kannst sie jederzeit hinzufügen.';

  @override
  String get wallpaperQuickTileSaveError =>
      'Einstellungen der Schnelleinstellungskachel konnten nicht gespeichert werden';

  @override
  String get wallpaperQuickTilesLoadError => 'Deine Schnelleinstellungskacheln konnten nicht geladen werden';

  @override
  String get wallpaperQuickTilesTitle => 'Schnelleinstellungskacheln';

  @override
  String get wallpaperQuickWotdDescription =>
      'Legt das Hintergrundbild des Tages fest. Öffne Prism einmal täglich, damit die neueste Auswahl gespeichert wird.';

  @override
  String get wallpaperQuickWotdTitle => 'Kachel „Hintergrundbild des Tages“';

  @override
  String get wallpaperRefresh => 'Aktualisieren';

  @override
  String get wallpaperRemovedFromHistory => 'Aus dem Verlauf entfernt';

  @override
  String get wallpaperReport => 'Melden';

  @override
  String get wallpaperReset => 'Zurücksetzen';

  @override
  String get wallpaperSave => 'Speichern';

  @override
  String get wallpaperStreakExclusive => 'Exklusiv für Serien. Du kannst dieses Bild nicht speichern oder festlegen.';

  @override
  String get wallpaperSaveToPhotos => 'In Fotos speichern';

  @override
  String get wallpaperSavedOnDevice => 'Auf diesem Gerät gespeichert';

  @override
  String wallpaperSearchTag(String tag) {
    return 'Nach $tag suchen';
  }

  @override
  String get wallpaperSeePrismPro => 'Prism Pro ansehen';

  @override
  String get wallpaperSelected => 'ausgewählt';

  @override
  String get wallpaperServerUnavailable => 'Server nicht erreichbar';

  @override
  String get wallpaperSessionEnded => 'Deine Sitzung ist abgelaufen. Melde dich erneut an.';

  @override
  String get wallpaperSet => 'Festlegen';

  @override
  String get wallpaperSetAsWallpaper => 'Als Hintergrundbild festlegen';

  @override
  String wallpaperSetCount(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString-mal festgelegt',
      one: 'Einmal festgelegt',
    );
    return '$_temp0';
  }

  @override
  String get setScreenTargetHome => 'Startbildschirm';

  @override
  String get setScreenTargetLock => 'Sperrbildschirm';

  @override
  String get setScreenTargetBoth => 'Beide';

  @override
  String get setScreenTargetGroup => 'Wo festlegen';

  @override
  String get setScreenRemember => 'Auswahl merken';

  @override
  String get setScreenRememberHint =>
      'Festlegen überspringt diesen Bildschirm beim nächsten Mal. Halte Festlegen gedrückt, um zurückzukehren.';

  @override
  String get setScreenAdjust => 'Anpassen';

  @override
  String get setScreenMore => 'Mehr';

  @override
  String get setScreenPairLock => 'Anderes Hintergrundbild für den Sperrbildschirm verwenden';

  @override
  String get setScreenOpenSystemEditor => 'Systemeditor öffnen';

  @override
  String get setScreenClose => 'Schließen';

  @override
  String get wallpaperShare => 'Teilen';

  @override
  String get wallpaperShareLink => 'Link teilen';

  @override
  String get wallpaperShortcutsChoosePrismData => 'Wähle aus, was Prism sendet';

  @override
  String get wallpaperShortcutsOpenAction => 'Kurzbefehle öffnen';

  @override
  String get wallpaperShortcutsOpenError => 'Kurzbefehle konnten nicht geöffnet werden. Öffne die App selbst.';

  @override
  String get wallpaperShortcutsSourceFavourite => 'Zufälliger Favorit';

  @override
  String get wallpaperShortcutsSourceWotd => 'Hintergrundbild des Tages';

  @override
  String get wallpaperShortcutsSourceWotdDescription =>
      'Die heutige Prism-Auswahl. Lade zuerst das heutige Original in Prism herunter. Wenn die Tagesauswahl wechselt, lade vor der nächsten Nutzung dieser Quelle das neue Original herunter.';

  @override
  String get wallpaperShortcutsTitle => 'Automatisch ändern';

  @override
  String get wallpaperShowLessLikeThis => 'Weniger davon anzeigen';

  @override
  String get wallpaperShowPreviewControls => 'Steuerelemente einblenden';

  @override
  String get wallpaperSignIn => 'Anmelden';

  @override
  String get wallpaperSignInForPremiumFilters => 'Melde dich an, um Premium-Filter mit Coins zu verwenden.';

  @override
  String get wallpaperSortDownloads => 'Downloads sortieren';

  @override
  String get wallpaperStartupFailed => 'Prism konnte nicht gestartet werden';

  @override
  String get wallpaperThemeDarkAccent => 'Akzentfarbe für dunkles Design';

  @override
  String get wallpaperThemeDarkThemes => 'Dunkle Designs';

  @override
  String get wallpaperUseAsAppAccent => 'Als App-Akzentfarbe verwenden';

  @override
  String get wallpaperAppAccentUpdated => 'App-Akzentfarbe aktualisiert';

  @override
  String get wallpaperThemeLightAccent => 'Akzentfarbe für helles Design';

  @override
  String get wallpaperThemeLightThemes => 'Helle Designs';

  @override
  String get wallpaperThemeModeDark => 'Dunkel';

  @override
  String get wallpaperThemeModeLight => 'Hell';

  @override
  String get wallpaperThemeModeSystem => 'System';

  @override
  String get wallpaperThemePreference => 'Design-Einstellung';

  @override
  String get wallpaperThemePreferenceDescription =>
      'Wähle dein bevorzugtes Design. Im Systemmodus wechselt es automatisch passend zum Design deines Geräts.';

  @override
  String get wallpaperThemeTitle => 'Designs';

  @override
  String get wallpaperTitle => 'Titel';

  @override
  String get wallpaperTrendingEmptyTitle => 'Noch nichts im Trend';

  @override
  String get wallpaperTrendingLoadError => 'Hintergrundbilder im Trend konnten nicht geladen werden';

  @override
  String get wallpaperTryAgain => 'Erneut versuchen';

  @override
  String get wallpaperTurnOff => 'Ausschalten';

  @override
  String get wallpaperTurnOnNotifications => 'Benachrichtigungen einschalten';

  @override
  String get wallpaperUnavailable => 'Nicht verfügbar';

  @override
  String get wallpaperUnfavourite => 'Aus Favoriten entfernen';

  @override
  String get wallpaperUnreadItems => 'Enthält ungelesene Elemente';

  @override
  String get wallpaperUpdatePrism => 'Prism aktualisieren';

  @override
  String get wallpaperUploadAction => 'Hochladen';

  @override
  String get wallpaperUploadAddTag => 'Tag hinzufügen';

  @override
  String get wallpaperUploadAddTagHint => 'Füge einen Tag hinzu und tippe dann auf „Fertig“';

  @override
  String get wallpaperUploadAiSubtitle => 'Beschreibe eine Szene und erstelle ein Hintergrundbild fürs Smartphone';

  @override
  String get wallpaperUploadApprovalInfo =>
      'Nach der Freigabe erscheint dein Hintergrundbild in der Community. Verfolge den Status unter „Deine Uploads“.';

  @override
  String wallpaperUploadBatchPosition(int position, int total) {
    final intl.NumberFormat positionNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String positionString = positionNumberFormat.format(position);
    final intl.NumberFormat totalNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return 'Hintergrundbild $positionString von $totalString';
  }

  @override
  String wallpaperUploadBatchSubmitted(String label, int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$label. $countString eingereicht.';
  }

  @override
  String wallpaperUploadBatchSummaryNotSent(String submitted, int notSent) {
    final intl.NumberFormat notSentNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String notSentString = notSentNumberFormat.format(notSent);

    return '$submitted. $notSentString nicht gesendet.';
  }

  @override
  String wallpaperUploadBatchSummarySubmitted(int submittedCount, int total) {
    final intl.NumberFormat submittedCountNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String submittedCountString = submittedCountNumberFormat.format(submittedCount);
    final intl.NumberFormat totalNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return '$submittedCountString von $totalString Hintergrundbildern eingereicht';
  }

  @override
  String get wallpaperUploadBrightness => 'Helligkeit';

  @override
  String get wallpaperUploadCheckReviewStatus => 'Prüfstatus ansehen';

  @override
  String get wallpaperUploadChooseAnotherImage => 'Anderes Bild auswählen';

  @override
  String get wallpaperUploadContinueDraft => 'Gespeichertes Hintergrundbild weiter bearbeiten';

  @override
  String get wallpaperUploadResumeBatch => 'Stapel fortsetzen';

  @override
  String wallpaperUploadBatchWaiting(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Fotos noch nicht gesendet',
      one: '$countString Foto noch nicht gesendet',
    );
    return '$_temp0';
  }

  @override
  String wallpaperUploadBatchKept(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Die nächsten $countString Fotos bleiben gespeichert. Setze sie über „Erstellen“ fort.',
      one: 'Das nächste Foto bleibt gespeichert. Setze es über „Erstellen“ fort.',
    );
    return '$_temp0';
  }

  @override
  String wallpaperUploadBatchLost(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString wartende Fotos sind nicht gespeichert. Wenn du gehst, musst du sie neu auswählen.',
      one: '$countString wartendes Foto ist nicht gespeichert. Wenn du gehst, musst du es neu auswählen.',
    );
    return '$_temp0';
  }

  @override
  String get wallpaperUploadContrast => 'Kontrast';

  @override
  String get wallpaperUploadCreateTitle => 'Erstellen';

  @override
  String get wallpaperUploadDeleteConfirmTitle => 'Dieses Hintergrundbild löschen?';

  @override
  String get wallpaperUploadDeleteError => 'Löschen nicht möglich. Versuche es erneut.';

  @override
  String get wallpaperUploadDeletePermissionError =>
      'Löschen nicht möglich. Melde dich mit dem Konto an, mit dem du es hochgeladen hast, und versuche es erneut.';

  @override
  String get wallpaperUploadDeleteWallpaper => 'Hintergrundbild löschen';

  @override
  String get wallpaperUploadDeleted => 'Hintergrundbild gelöscht.';

  @override
  String get wallpaperUploadDetailsOptional => 'Details (optional)';

  @override
  String get wallpaperUploadDiscardBody =>
      'Hochgeladene Dateien werden entfernt. Das ausgewählte Bild bleibt auf deinem Gerät.';

  @override
  String get wallpaperUploadDiscardEditsBody => 'Deine Änderungen gehen verloren.';

  @override
  String get wallpaperUploadDiscardEditsTitle => 'Änderungen verwerfen?';

  @override
  String get wallpaperUploadDiscardError => 'Upload konnte nicht verworfen werden. Versuche es erneut.';

  @override
  String get wallpaperUploadDiscardTitle => 'Diesen Upload verwerfen?';

  @override
  String get wallpaperUploadDownloadError => 'Herunterladen nicht möglich. Versuche es erneut.';

  @override
  String get wallpaperUploadDownloadStarting => 'Download wird gestartet';

  @override
  String get wallpaperUploadDraftSaveError => 'Entwurf konnte nicht gespeichert werden. Versuche es erneut.';

  @override
  String wallpaperUploadEditBatch(int position, int total) {
    final intl.NumberFormat positionNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String positionString = positionNumberFormat.format(position);
    final intl.NumberFormat totalNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return 'Hintergrundbild $positionString von $totalString bearbeiten';
  }

  @override
  String get wallpaperUploadEditSaveError => 'Deine Änderungen konnten nicht gespeichert werden. Versuche es erneut.';

  @override
  String get wallpaperUploadFileSize => 'Dateigröße';

  @override
  String get wallpaperUploadFilesCheckActive => 'Hintergrundbild und Vorschau werden hochgeladen';

  @override
  String get wallpaperUploadFilesCheckDone => 'Hintergrundbild und Vorschau hochgeladen';

  @override
  String get wallpaperUploadFilesCheckPending => 'Hintergrundbild und Vorschau hochladen';

  @override
  String get wallpaperUploadFilesRemoveError =>
      'Hochgeladene Dateien konnten nicht entfernt werden. Versuche es erneut.';

  @override
  String get wallpaperUploadFlip => 'Spiegeln';

  @override
  String wallpaperUploadFreeQuotaMessage(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Kostenlose Konten können $countString Hintergrundbilder pro Woche hochladen.';
  }

  @override
  String get wallpaperUploadFromGallery => 'Aus deiner Galerie';

  @override
  String get wallpaperUploadFullImageError => 'Das vollständige Bild konnte nicht geladen werden.';

  @override
  String get wallpaperUploadInReview => 'Wird geprüft';

  @override
  String get wallpaperUploadKeepDraft => 'Entwurf behalten';

  @override
  String get wallpaperUploadLeaveBody =>
      'Behalte den Entwurf, um später weiterzumachen, oder verwerfe ihn und entferne die hochgeladenen Dateien.';

  @override
  String get wallpaperUploadLeaveTitle => 'Upload verlassen?';

  @override
  String wallpaperUploadMaxTagsReached(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Du hast $countString Tags hinzugefügt';
  }

  @override
  String get wallpaperUploadOriginalContentGuideline =>
      'Lade nur eigene, hochwertige Hintergrundbilder hoch. Lade keine Inhalte aus anderen Apps hoch.';

  @override
  String uploadPhotoSizeLimit(int mb) {
    return 'Jedes Foto darf bis zu $mb MB groß sein.';
  }

  @override
  String get uploadQuotaResetNote => 'Kostenlose Uploads gibt es wieder am Montag. Prism Pro hat kein Wochenlimit.';

  @override
  String get wallpaperUploadPrepareCheckActive => 'Bild und kleinere Vorschau werden vorbereitet';

  @override
  String get wallpaperUploadPrepareCheckDone => 'Bild und Vorschau sind bereit';

  @override
  String get wallpaperUploadPrepareCheckPending => 'Bild und kleinere Vorschau vorbereiten';

  @override
  String get wallpaperUploadPrepareError =>
      'Bild konnte nicht vorbereitet werden. Versuche es erneut oder wähle ein anderes Bild.';

  @override
  String get wallpaperUploadQualityLandscape =>
      'Dieses Bild ist breit. Smartphone-Hintergrundbilder sehen im Hochformat am besten aus.';

  @override
  String wallpaperUploadQualityLowResolution(int width, int height, int recommendedShortSide) {
    final intl.NumberFormat widthNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String widthString = widthNumberFormat.format(width);
    final intl.NumberFormat recommendedShortSideNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String recommendedShortSideString = recommendedShortSideNumberFormat.format(recommendedShortSide);

    return 'Dieses Bild hat $widthString × $height Pixel. Auf einem Smartphone kann es unscharf wirken. Mindestens $recommendedShortSideString Pixel an der kurzen Seite sind ideal.';
  }

  @override
  String get wallpaperUploadQuotaCleanupFailed =>
      'Du hast das Upload-Limit erreicht, aber die hochgeladenen Dateien konnten nicht entfernt werden. Tippe auf „Zurück“, um es erneut zu versuchen.';

  @override
  String get wallpaperUploadQuotaReached =>
      'Du hast das wöchentliche Limit für kostenlose Hintergrundbild-Uploads erreicht.';

  @override
  String wallpaperUploadQuotaRemaining(int remaining, int total) {
    final intl.NumberFormat remainingNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String remainingString = remainingNumberFormat.format(remaining);
    final intl.NumberFormat totalNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return 'Diese Woche noch $remainingString von $totalString kostenlosen Uploads verfügbar';
  }

  @override
  String get wallpaperUploadRejected => 'Abgelehnt';

  @override
  String get wallpaperUploadRejectedSectionError => 'Abgelehnte Einreichungen konnten nicht geladen werden.';

  @override
  String get wallpaperUploadRejectionFallback =>
      'Es wurde kein bestimmter Grund angegeben. Prüfe deine Hintergrundbild-Details und lade es erneut hoch.';

  @override
  String get wallpaperUploadRejectionTitle => 'Warum wurde es abgelehnt?';

  @override
  String wallpaperUploadRemoveTag(String tag) {
    return 'Tag $tag entfernen';
  }

  @override
  String get wallpaperUploadResetAdjustments => 'Anpassungen zurücksetzen';

  @override
  String get wallpaperUploadResolution => 'Auflösung';

  @override
  String get wallpaperUploadResumeDraft => 'Gespeicherten Upload fortsetzen';

  @override
  String get wallpaperUploadRetrySubmit => 'Erneut einreichen';

  @override
  String get wallpaperUploadReviewCheckActive => 'Einreichung wird zur Prüfung gespeichert';

  @override
  String get wallpaperUploadReviewCheckDone => 'Zur Prüfung eingereicht';

  @override
  String get wallpaperUploadReviewPromise =>
      'Jedes Hintergrundbild wird von einem Menschen geprüft. Du bekommst in Prism eine Nachricht mit der Entscheidung.';

  @override
  String get wallpaperUploadReviewCheckPending =>
      'Moderatoren prüfen das Hintergrundbild, bevor es auf Prism erscheint';

  @override
  String get wallpaperUploadReviewEmptyBody => 'Hier siehst du den Prüfstatus deiner hochgeladenen Hintergrundbilder.';

  @override
  String get wallpaperUploadReviewEmptyTitle => 'Noch nichts vorhanden';

  @override
  String get wallpaperUploadReviewLoadError => 'Deine Uploads konnten nicht geladen werden';

  @override
  String get wallpaperUploadReviewSectionError => 'Deine Einreichungen konnten nicht geladen werden.';

  @override
  String get wallpaperUploadRotateLeft => 'Nach links drehen';

  @override
  String get wallpaperUploadRotateRight => 'Nach rechts drehen';

  @override
  String get wallpaperUploadSaturation => 'Sättigung';

  @override
  String get wallpaperUploadSavedToPictures => 'Hintergrundbild in Pictures/Prism gespeichert';

  @override
  String get wallpaperUploadSkip => 'Dieses Hintergrundbild überspringen';

  @override
  String get wallpaperUploadStagePrepareFailed => 'Bild konnte nicht vorbereitet werden';

  @override
  String get wallpaperUploadStagePreparing => 'Hintergrundbild wird vorbereitet';

  @override
  String get wallpaperUploadStageQuotaReached => 'Upload-Limit erreicht';

  @override
  String get wallpaperUploadStageReady => 'Zum Einreichen bereit';

  @override
  String get wallpaperUploadStageSubmissionFailed => 'Einreichung nicht abgeschlossen';

  @override
  String get wallpaperUploadStageSubmitting => 'Hintergrundbild wird eingereicht';

  @override
  String get wallpaperUploadStageUploadFailed => 'Upload nicht abgeschlossen';

  @override
  String get wallpaperUploadStageUploading => 'Hintergrundbild wird hochgeladen';

  @override
  String get wallpaperUploadSubmissionUnconfirmed =>
      'Einreichung konnte nicht bestätigt werden. Prüfe den Prüfstatus, bevor du es erneut versuchst.';

  @override
  String get wallpaperUploadTags => 'Tags';

  @override
  String wallpaperUploadTagsHelp(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Bis zu $countString. Mit Tags finden andere dein Hintergrundbild.';
  }

  @override
  String get wallpaperUploadTitle => 'Hintergrundbild hochladen';

  @override
  String get wallpaperUploadTitleHint => 'Benenne dein Hintergrundbild';

  @override
  String get wallpaperUploadViewWallpaper => 'Hintergrundbild ansehen';

  @override
  String get wallpaperUploadYourUploads => 'Deine Uploads';

  @override
  String get wallpaperUsePhoneAccent => 'Akzentfarbe deines Smartphones verwenden';

  @override
  String get wallpaperThemeMaterialYouNote => 'Material You übernimmt die Farben von deinem Hintergrundbild.';

  @override
  String wallpaperViewCount(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$countString Aufrufe', one: '1 Aufruf');
    return '$_temp0';
  }

  @override
  String get wallpaperViewCountUnavailable => 'Aufrufzahl nicht verfügbar';

  @override
  String wallpaperWotdByPhotographer(String name) {
    return 'Hintergrundbild des Tages von $name';
  }

  @override
  String get economyAiPromptSceneAnime1 => 'Eine Katze döst auf dem sonnigen Bahnsteig';

  @override
  String get economyAiPromptSceneAnime2 => 'Hohe Sommerwolken über Reisfeldern';

  @override
  String get economyAiPromptSceneAnime3 => 'Ein Ramen-Stand leuchtet in regnerischer Gasse';

  @override
  String get economyAiPromptSceneAnime4 => 'Ein Schreintor auf dem Hügel über Wolken';

  @override
  String get economyAiPromptSceneAnime5 => 'Feuerwerk über dem Fluss beim Sommerfest';

  @override
  String get economyAiPromptSceneAnime6 => 'Ein stilles Klassenzimmer, Blütenblätter wehen';

  @override
  String get economyAiPromptSceneAnime7 => 'Küstenstraße mit einsamer Bushaltestelle';

  @override
  String get economyAiPromptSceneAnime8 => 'Ein Himmelswal über einer verschlafenen Stadt';

  @override
  String get economyAiPromptSceneMinimal1 => 'Ein Papierboot auf stillem, hellem Wasser';

  @override
  String get economyAiPromptSceneMinimal2 => 'Ein Lichtbogen über leerer Ebene';

  @override
  String get economyAiPromptSceneMinimal3 => 'Ein einsamer Baum am sanften Schneehang';

  @override
  String get economyAiPromptSceneMinimal4 => 'Zwei sich überlappende Kreise auf Körnung';

  @override
  String get economyAiPromptSceneMinimal5 => 'Eine feine Horizontlinie trennt Meer und Himmel';

  @override
  String get economyAiPromptSceneMinimal6 => 'Eine einzelne Feder fällt durch leeren Raum';

  @override
  String get economyAiPromptSceneMinimal7 => 'Gestapelte glatte Kiesel vor hellem Grund';

  @override
  String get economyAiPromptSceneMinimal8 => 'Ein Schattenbogen auf weicher Putzwand';

  @override
  String get economyAiPromptSceneCyberpunk1 => 'Eine Nudelbar im Neonlicht und Regen';

  @override
  String get economyAiPromptSceneCyberpunk2 => 'Eine Schwebebahn zwischen Megatürmen';

  @override
  String get economyAiPromptSceneCyberpunk3 => 'Ein einsamer Androide auf dem Dach im Regen';

  @override
  String get economyAiPromptSceneCyberpunk4 => 'Eine leuchtende Datenstraße in die Megacity';

  @override
  String get economyAiPromptSceneCyberpunk5 => 'Ein Nachtmarkt unter einem Kabelgewirr';

  @override
  String get economyAiPromptSceneCyberpunk6 => 'Ein Chrom-Motorrad in einer Neon-Gasse';

  @override
  String get economyAiPromptSceneCyberpunk7 => 'Ein Hologramm-Mond über den Stadttürmen';

  @override
  String get economyAiPromptSceneCyberpunk8 => 'Eine überflutete Straße spiegelt Bildschirme';

  @override
  String get economyAiPromptSceneWatercolor1 => 'Ein Lavendelfeld im Morgennebel';

  @override
  String get economyAiPromptSceneWatercolor2 => 'Ein kleines Fischerdorf am ruhigen Hafen';

  @override
  String get economyAiPromptSceneWatercolor3 => 'Wilder Mohn am Rand eines Feldwegs';

  @override
  String get economyAiPromptSceneWatercolor4 => 'Ein Heißluftballon über grünen Hügeln';

  @override
  String get economyAiPromptSceneWatercolor5 => 'Ein Reiher im schilfreichen Teich';

  @override
  String get economyAiPromptSceneWatercolor6 => 'Eine Regenstraße mit verschwommenen Laternen';

  @override
  String get economyAiPromptSceneWatercolor7 => 'Eine dampfende Teetasse am offenen Fenster';

  @override
  String get economyAiPromptSceneWatercolor8 => 'Verschneite Kiefern an einem Eisbach';

  @override
  String get economyAiPromptSceneMeshGradient1 => 'Weiche Farbflecken, die ineinander verfließen';

  @override
  String get economyAiPromptSceneMeshGradient2 => 'Eine seidige Farbverlaufswelle, die sich faltet';

  @override
  String get economyAiPromptSceneMeshGradient3 => 'Leuchtende Kugeln auf samtigem Grund';

  @override
  String get economyAiPromptSceneMeshGradient4 => 'Ein Verlauf wie Polarlicht, aufwärts strömend';

  @override
  String get economyAiPromptSceneMeshGradient5 => 'Flüssige Farbpfützen mit feiner Körnung';

  @override
  String get economyAiPromptSceneMeshGradient6 => 'Ein warm-kalter Verlauf mit zartem Rauschen';

  @override
  String get economyAiPromptSceneMeshGradient7 => 'Überlappende, durchscheinende Verlaufsblätter';

  @override
  String get economyAiPromptSceneMeshGradient8 => 'Verschwommener Sonnenuntergang aus Farbbändern';

  @override
  String get economyAiPromptSceneAbstract1 => 'Ineinandergreifende Glasscherben im Licht';

  @override
  String get economyAiPromptSceneAbstract2 => 'Fließende Tintenwolken im Wasser';

  @override
  String get economyAiPromptSceneAbstract3 => 'Eine Spirale aus gefalteten Bändern';

  @override
  String get economyAiPromptSceneAbstract4 => 'Zersplitterter Marmor mit Goldadern';

  @override
  String get economyAiPromptSceneAbstract5 => 'Gewellte Höhenlinien in Schichten';

  @override
  String get economyAiPromptSceneAbstract6 => 'Schwebende Kugeln mit langen Schatten';

  @override
  String get economyAiPromptSceneAbstract7 => 'Rauchfäden, die sich zum Wirbel drehen';

  @override
  String get economyAiPromptSceneAbstract8 => 'Ein Feld weicher Würfel in Wellen';

  @override
  String get economyAiPromptSceneNature1 => 'Ein Wasserfall stürzt in eine moosige Schlucht';

  @override
  String get economyAiPromptSceneNature2 => 'Ein Sonnenblumenfeld unter weitem Himmel';

  @override
  String get economyAiPromptSceneNature3 => 'Ein zugefrorener See mit blauen Eisrissen';

  @override
  String get economyAiPromptSceneNature4 => 'Kirschbäume am stillen Flussweg';

  @override
  String get economyAiPromptSceneNature5 => 'Eine tropische Lagune von oben';

  @override
  String get economyAiPromptSceneNature6 => 'Herbstahorn spiegelt sich im stillen Teich';

  @override
  String get economyAiPromptSceneNature7 => 'Ein einsamer Fuchs im Neuschnee bei Dämmerung';

  @override
  String get economyAiPromptSceneNature8 => 'Gewitterwolken über grünem Hochland';

  @override
  String get economyAiPromptSceneSpace1 => 'Ein Ringplanet geht über dem Mondhorizont auf';

  @override
  String get economyAiPromptSceneSpace2 => 'Eine Spiralgalaxie leuchtet im tiefen All';

  @override
  String get economyAiPromptSceneSpace3 => 'Ein Astronaut schwebt über einem blauen Planeten';

  @override
  String get economyAiPromptSceneSpace4 => 'Ein Nebel in Form einer blühenden Blume';

  @override
  String get economyAiPromptSceneSpace5 => 'Zwei Sonnen sinken über einer fremden Wüste';

  @override
  String get economyAiPromptSceneSpace6 => 'Eine Raumstation umkreist einen Gasriesen';

  @override
  String get economyAiPromptSceneSpace7 => 'Ein Meteorschauer über der stillen Sternwarte';

  @override
  String get economyAiPromptSceneSpace8 => 'Eine Sonnenfinsternis mit hellem Diamantring';

  @override
  String get economyAiPromptSceneSynthwave1 => 'Neon-Gitterstraße zum Sonnenuntergang';

  @override
  String get economyAiPromptSceneSynthwave2 => 'Eine palmengesäumte Küste unter Streifensonne';

  @override
  String get economyAiPromptSceneSynthwave3 => 'Ein Retro-Sportwagen auf endloser Autobahn';

  @override
  String get economyAiPromptSceneSynthwave4 => 'Gittermodell-Berge unter magentafarbenem Himmel';

  @override
  String get economyAiPromptSceneSynthwave5 => 'Eine Chromsonne versinkt im leuchtenden Meer';

  @override
  String get economyAiPromptSceneSynthwave6 => 'Retro-Spielhalle in regnerischer Nacht';

  @override
  String get economyAiPromptSceneSynthwave7 => 'Eine Kassette schwebt im Neon-Weltraum';

  @override
  String get economyAiPromptSceneSynthwave8 => 'Eine einsame Palme vor Laser-Horizont';

  @override
  String get economyAiPromptScenePixelArt1 => 'Eine gemütliche Hütte im Winterwald bei Nacht';

  @override
  String get economyAiPromptScenePixelArt2 => 'Eine Burg auf der Klippe über dem Meer';

  @override
  String get economyAiPromptScenePixelArt3 => 'Eine winzige Stadt mit leuchtenden Fenstern';

  @override
  String get economyAiPromptScenePixelArt4 => 'Ein Raumschiff über violetter Fremdwelt';

  @override
  String get economyAiPromptScenePixelArt5 => 'Ein Wasserfall im üppigen Dschungeltal';

  @override
  String get economyAiPromptScenePixelArt6 => 'Ein Angelsteg unter dem Vollmond';

  @override
  String get economyAiPromptScenePixelArt7 => 'Ein Kirschblütentempel im Frühling';

  @override
  String get economyAiPromptScenePixelArt8 => 'Ein Zug quert bei Sonnenuntergang eine Brücke';

  @override
  String get economyAiPromptSceneRender3d1 => 'Glänzende Tonformen, ausbalanciert gestapelt';

  @override
  String get economyAiPromptSceneRender3d2 => 'Bänder aus Milchglas auf Pastellbühne';

  @override
  String get economyAiPromptSceneRender3d3 => 'Eine kleine Insel auf einer weichen Wolke';

  @override
  String get economyAiPromptSceneRender3d4 => 'Aufgeblasene Chromblasen im weichen Licht';

  @override
  String get economyAiPromptSceneRender3d5 => 'Eine Miniaturwüste mit einsamem Kaktus';

  @override
  String get economyAiPromptSceneRender3d6 => 'Ein gemütliches Zimmer-Diorama im Würfel';

  @override
  String get economyAiPromptSceneRender3d7 => 'Schwebende Marmorbögen über stillem Wasser';

  @override
  String get economyAiPromptSceneRender3d8 => 'Bonbonfarbene Wellen, in Bewegung erstarrt';

  @override
  String get economyAiPromptSceneOilPainting1 => 'Stürmische See, die an Felsen brandet';

  @override
  String get economyAiPromptSceneOilPainting2 => 'Sonnige Mohnwiese mit einem Bauernhaus';

  @override
  String get economyAiPromptSceneOilPainting3 => 'Stillleben mit Zitronen und blauer Vase';

  @override
  String get economyAiPromptSceneOilPainting4 => 'Neblige Hafenmorgen mit alten Schiffen';

  @override
  String get economyAiPromptSceneOilPainting5 => 'Ein Waldweg in glühenden Herbstfarben';

  @override
  String get economyAiPromptSceneOilPainting6 => 'Ein mondheller Kanal mit alten Häusern';

  @override
  String get economyAiPromptSceneOilPainting7 => 'Ein Weizenfeld wogt vor dem Sturm';

  @override
  String get economyAiPromptSceneOilPainting8 => 'Eine Rose im Glas auf dunklem Tisch';

  @override
  String get economyAiPromptSceneUkiyoE1 => 'Eine große Welle unter fahlem Mond';

  @override
  String get economyAiPromptSceneUkiyoE2 => 'Eine verschneite Pagode in der Dämmerung';

  @override
  String get economyAiPromptSceneUkiyoE3 => 'Kraniche fliegen über einen Nebelberg';

  @override
  String get economyAiPromptSceneUkiyoE4 => 'Eine Holzbrücke unter fallenden Kirschblüten';

  @override
  String get economyAiPromptSceneUkiyoE5 => 'Fischerboote auf rauer Indigo-See';

  @override
  String get economyAiPromptSceneUkiyoE6 => 'Eine rote Sonne über einem Vulkangipfel';

  @override
  String get economyAiPromptSceneUkiyoE7 => 'Ein Koi-Teich unter Trauerweiden';

  @override
  String get economyAiPromptSceneUkiyoE8 => 'Regen über einer stillen Flussstadt';

  @override
  String get economyAiPromptLightingMorningHaze => 'zarter Morgendunst';

  @override
  String get economyAiPromptLightingGoldenHour => 'goldene Stunde';

  @override
  String get economyAiPromptLightingMoonlight => 'kühles Mondlicht';

  @override
  String get economyAiPromptLightingNeonRim => 'Neon-Kantenlicht';

  @override
  String get economyAiPromptLightingBacklight => 'warmes Gegenlicht';

  @override
  String get economyAiPromptLightingGodRays => 'Lichtstrahlen';

  @override
  String get economyAiPromptLightingStudio => 'Studiolicht';

  @override
  String get economyAiPromptLightingTwilight => 'blaue Dämmerung';

  @override
  String get economyAiPromptPaletteTealAmber => 'Petrol und Bernstein';

  @override
  String get economyAiPromptPaletteIndigoRose => 'Indigo und Rosé';

  @override
  String get economyAiPromptPaletteSageCream => 'Salbeigrün und Creme';

  @override
  String get economyAiPromptPaletteBlackNeonPink => 'Schwarz, Neonpink';

  @override
  String get economyAiPromptPalettePastelPeach => 'Pastellpfirsich';

  @override
  String get economyAiPromptPaletteEmeraldGold => 'Smaragd und Gold';

  @override
  String get economyAiPromptPaletteOceanBlue => 'Ozeanblau-Töne';

  @override
  String get economyAiPromptPaletteCrimsonCharcoal => 'Rot und Anthrazit';

  @override
  String get economyAiPromptSuffix => 'Smartphone-Hintergrund hochkant, ohne Text';

  @override
  String economyAiPromptComposition(String scene, String lighting, String palette, String suffix) {
    return '$scene, $lighting, $palette. $suffix';
  }

  @override
  String economyAiPromptSceneOnly(String scene, String suffix) {
    return '$scene, $suffix';
  }

  @override
  String get economyAiMadeWithPrism => 'Mit Prism AI erstellt';

  @override
  String get onboardingAiPromptFallback => 'ein wunderschönes Hintergrundbild';

  @override
  String get onboardingAiPromptNature1 => 'Ein Gletschersee bei Sonnenaufgang, spiegelglatt, rosa Berggipfel';

  @override
  String get onboardingAiPromptNature2 => 'Ein moosiger Waldbach, weiches Licht fällt durch hohe Farne';

  @override
  String get onboardingAiPromptNature3 => 'Eine Wildblumenwiese unter weitem Abendhimmel mit ziehenden Wolken';

  @override
  String get onboardingAiPromptNature4 => 'Ein schwarzer Sandstrand mit türkisen Wellen und Felsnadeln im Abendlicht';

  @override
  String get onboardingAiPromptNature5 => 'Nordlichter über verschneitem Kiefernwald an einem gefrorenen See';

  @override
  String get onboardingAiPromptAbstract1 =>
      'Durchscheinende Glasbänder winden sich durch weiches Licht, schillernde Kanten';

  @override
  String get onboardingAiPromptAbstract2 => 'Tintenwolken blühen im Wasser, tiefes Blau und Gold, weiche Details';

  @override
  String get onboardingAiPromptAbstract3 =>
      'Geschichtete Papierwellen in warmen Sonnenuntergangsfarben, sanfte Schatten';

  @override
  String get onboardingAiPromptAbstract4 => 'Ein gemeißelter Marmorwirbel mit Goldadern auf tiefem Anthrazit';

  @override
  String get onboardingAiPromptAbstract5 => 'Schwebende Chromkugeln spiegeln einen Pastellhimmel im ruhigen Raum';

  @override
  String get onboardingAiPromptWatercolor1 => 'Ein Aquarell-Küstendorf mit Pastellhäusern und Booten bei Sonnenaufgang';

  @override
  String get onboardingAiPromptWatercolor2 =>
      'Lockere Aquarell-Wildblumen in Rosa und Salbei auf strukturiertem Papier';

  @override
  String get onboardingAiPromptWatercolor3 => 'Ein nebliger Aquarellsee mit kleinem Holzsteg und fernen Hügeln';

  @override
  String get onboardingAiPromptWatercolor4 => 'Ein Aquarell-Nachthimmel mit violetten Wolken und leuchtendem Mond';

  @override
  String get onboardingAiPromptWatercolor5 => 'Ein Aquarell-Herbstwald in warmen Orange- und Goldtönen';

  @override
  String get onboardingAiPromptMinimal1 =>
      'Eine einzelne Sonne sinkt über ruhigem Meer, flache Farben, weiter leerer Himmel';

  @override
  String get onboardingAiPromptMinimal2 => 'Weiche Hügelschichten in gedämpften Sandtönen unter hellem Farbverlauf';

  @override
  String get onboardingAiPromptMinimal3 => 'Ein kahler Baum auf verschneitem Hügel mit viel stiller Leere';

  @override
  String get onboardingAiPromptMinimal4 => 'Ein einsames Segelboot auf stillem See im Morgengrauen, einfache Formen';

  @override
  String get onboardingAiPromptMinimal5 => 'Sanfte konzentrische Bögen in Terrakotta und Creme mit feiner Körnung';

  @override
  String get onboardingAiPromptAnime1 => 'Ein Anime-Sommerhimmel mit hohen Wolken über einer stillen Küstenbahn';

  @override
  String get onboardingAiPromptAnime2 => 'Eine Anime-Nachtstadt vom Hügel mit warmen Lichtern und Sternenhimmel';

  @override
  String get onboardingAiPromptAnime3 => 'Ein Anime-Waldschrein, leuchtende Geister schweben im grünen Licht';

  @override
  String get onboardingAiPromptAnime4 => 'Eine Anime-Regenstraße im Abendlicht mit leuchtenden Läden und Pfützen';

  @override
  String get onboardingAiPromptAnime5 => 'Eine Anime-Wiese zur goldenen Stunde, Wind im hohen Gras';

  @override
  String get onboardingAiPromptMeshGradient1 =>
      'Ein weicher Mesh-Verlauf aus Mandarine, Rosa und Violett mit feiner Körnung';

  @override
  String get onboardingAiPromptMeshGradient2 =>
      'Ein tiefer Mesh-Verlauf aus Marine und Petrol mit leuchtendem Limettenakzent';

  @override
  String get onboardingAiPromptMeshGradient3 => 'Ein sanfter Mesh-Verlauf aus Himmelblau, Lavendel und warmer Creme';

  @override
  String get onboardingAiPromptMeshGradient4 => 'Ein kräftiger Mesh-Verlauf aus Karmesin und Gold, fließend wie Seide';

  @override
  String get onboardingAiPromptMeshGradient5 => 'Ein ruhiger Mesh-Verlauf aus Salbei, Minze und hellem Sand';

  @override
  String get onboardingAiPromptCyberpunk1 => 'Eine Cyberpunk-Straße bei Nacht im Regen mit Neonspiegelungen und Dampf';

  @override
  String get onboardingAiPromptCyberpunk2 => 'Eine Neon-Megacity vom Dach, fliegende Autos ziehen vorbei';

  @override
  String get onboardingAiPromptCyberpunk3 =>
      'Ein stiller Cyberpunk-Kanal mit leuchtenden Läden und schwebenden Laternen';

  @override
  String get onboardingAiPromptCyberpunk4 => 'Eine Cyberpunk-Skyline im Morgengrauen, Glastürme in rosa-türkisem Dunst';

  @override
  String get onboardingAiPromptCyberpunk5 => 'Ein einsames Motorrad auf einer Neonbrücke über nebliger Zukunftsstadt';

  @override
  String get onboardingAiPromptSpace1 => 'Ein Ringplanet geht über einem Felsmond auf, Sterne am schwarzen Himmel';

  @override
  String get onboardingAiPromptSpace2 => 'Ein bunter Nebel in Violett und Türkis mit hellen jungen Sternen';

  @override
  String get onboardingAiPromptSpace3 => 'Eine Spiralgalaxie von oben mit leuchtendem Kern und staubigen blauen Armen';

  @override
  String get onboardingAiPromptSpace4 => 'Ein Astronaut treibt bei Sonnenaufgang über der Erde, dünne blaue Atmosphäre';

  @override
  String get onboardingAiPromptSpace5 => 'Eine totale Sonnenfinsternis über einer stillen Bergkette';

  @override
  String get onboardingAiPromptSynthwave1 =>
      'Ein Synthwave-Sonnenuntergang mit Streifensonne über leuchtendem Neongitter';

  @override
  String get onboardingAiPromptSynthwave2 =>
      'Ein Retro-Auto fährt auf leerer Küstenstraße auf eine magentafarbene Sonne zu';

  @override
  String get onboardingAiPromptSynthwave3 => 'Gittermodell-Berge unter violettem Sternenhimmel mit Chromsonne';

  @override
  String get onboardingAiPromptSynthwave4 => 'Ein Synthwave-Strand mit Palmensilhouetten und rosa leuchtendem Horizont';

  @override
  String get onboardingAiPromptSynthwave5 => 'Eine Retro-Skyline bei Nacht in rosa und cyanfarbenem Neondunst';

  @override
  String get onboardingAiPromptPixelArt1 => 'Eine Pixel-Art-Hütte im Winterwald, warme Fenster leuchten in der Nacht';

  @override
  String get onboardingAiPromptPixelArt2 => 'Eine Pixel-Art-Küstenstadt bei Sonnenuntergang, Boote im Hafen';

  @override
  String get onboardingAiPromptPixelArt3 => 'Eine Pixel-Art-Burg auf einer schwebenden Insel über den Wolken';

  @override
  String get onboardingAiPromptPixelArt4 => 'Ein Pixel-Art-Nachthimmel über stillem See mit Glühwürmchen';

  @override
  String get onboardingAiPromptPixelArt5 => 'Ein Pixel-Art-Kirschblütenweg zu einem kleinen Tempel';

  @override
  String get onboardingAiPromptRender3d1 => 'Ein 3D-Rendering weicher Tonformen in Pastellfarben mit sanften Schatten';

  @override
  String get onboardingAiPromptRender3d2 => 'Ein 3D-Rendering einer kleinen Schwebeinsel mit Wasserfall und Bäumen';

  @override
  String get onboardingAiPromptRender3d3 => 'Ein 3D-Rendering glänzender Glaswellen in Blau und Violett im Studiolicht';

  @override
  String get onboardingAiPromptRender3d4 =>
      'Ein 3D-Rendering eines gemütlichen Miniaturzimmers in einem leuchtenden Würfel';

  @override
  String get onboardingAiPromptRender3d5 => 'Ein 3D-Rendering von Chromblasen über einem ruhigen rosa Meer';

  @override
  String get onboardingAiPromptOilPainting1 =>
      'Ein Ölgemälde einer stürmischen See mit kleinem Schiff unter dramatischem Himmel';

  @override
  String get onboardingAiPromptOilPainting2 => 'Ein Ölgemälde eines sonnigen Mohnfelds mit fernem Bauernhaus';

  @override
  String get onboardingAiPromptOilPainting3 =>
      'Ein Ölgemälde eines nebligen Hafens im Morgengrauen mit alten Holzbooten';

  @override
  String get onboardingAiPromptOilPainting4 => 'Ein Ölgemälde eines Herbstwaldwegs in dicken, satten Pinselstrichen';

  @override
  String get onboardingAiPromptOilPainting5 =>
      'Ein Ölgemälde einer mondhellen Kanalstadt mit warm leuchtenden Fenstern';

  @override
  String get onboardingAiPromptUkiyoE1 => 'Eine Ukiyo-e-Welle unter fahlem Mond, ein verschneiter Berg in der Ferne';

  @override
  String get onboardingAiPromptUkiyoE2 => 'Ein verschneites Ukiyo-e-Dorf bei Nacht mit leuchtenden Papierlaternen';

  @override
  String get onboardingAiPromptUkiyoE3 => 'Eine Ukiyo-e-Szene: Kraniche fliegen im Morgengrauen über Nebelberge';

  @override
  String get onboardingAiPromptUkiyoE4 => 'Eine Ukiyo-e-Holzbrücke unter Kirschblüten an einem Frühlingstag';

  @override
  String get onboardingAiPromptUkiyoE5 => 'Eine Ukiyo-e-Szene: rote Sonne über ruhiger Indigo-See mit Fischerbooten';

  @override
  String wallpaperWotdByline(String name) {
    return 'von $name';
  }

  @override
  String get wallpaperWotdPastPicks => 'Frühere Auswahlen';

  @override
  String wallpaperWotdPickedOn(String wallpaper, String date) {
    return '$wallpaper, ausgewählt am $date';
  }

  @override
  String get wallpaperWotdSeePast => 'Frühere Hintergrundbilder des Tages ansehen';

  @override
  String get wallpaperWotdLoadError => 'Das Hintergrundbild des Tages konnte nicht geladen werden';

  @override
  String get wallpaperWotdNoneNow => 'Gerade gibt es kein Hintergrundbild des Tages';

  @override
  String get wallpaperWotdTitle => 'Hintergrundbild des Tages';

  @override
  String get wallpaperYourProfile => 'Dein Profil';

  @override
  String get widgetsSettingsTitle => 'Widgets';

  @override
  String get widgetsSettingsSubtitle => 'Prism zum Home-Bildschirm und Sperrbildschirm hinzufügen';

  @override
  String get widgetsGuideTitle => 'Prism-Widgets hinzufügen';

  @override
  String get widgetsGuideHomeTab => 'Home-Bildschirm';

  @override
  String get widgetsGuideLockTab => 'Sperrbildschirm';

  @override
  String get widgetsGuideHomeStep1 =>
      'Lege den Finger auf eine freie Stelle des Home-Bildschirms, bis die Apps wackeln.';

  @override
  String get widgetsGuideHomeStep2 => 'Tippe auf „Bearbeiten“ und dann auf „Widget hinzufügen“.';

  @override
  String get widgetsGuideHomeStep3 => 'Suche nach Prism, wähle eine Größe und tippe auf „Widget hinzufügen“.';

  @override
  String get widgetsGuideLockStep1 => 'Lege den Finger auf den Sperrbildschirm und tippe auf „Anpassen“.';

  @override
  String get widgetsGuideLockStep2 => 'Tippe auf „Sperrbildschirm“ und dann auf den Widget-Bereich unter der Uhr.';

  @override
  String get widgetsGuideLockStep3 => 'Wähle Prism und tippe auf ein Widget, um es hinzuzufügen.';

  @override
  String get widgetsGuideHomeIllustration =>
      'Ein Telefon mit dem Widget „Hintergrundbild des Tages“ auf dem Home-Bildschirm';

  @override
  String get widgetsGuideLockIllustration => 'Ein Telefon mit Prism-Widgets auf dem Sperrbildschirm';

  @override
  String get widgetsGuideDone => 'Fertig';

  @override
  String get widgetsCardTitle => 'Hintergrundbild des Tages auf deinem Home-Bildschirm';

  @override
  String get widgetsCardBody => 'Füge das Widget hinzu und sieh jeden Tag ein neues Hintergrundbild.';

  @override
  String get widgetsCardAction => 'Zeig mir, wie';

  @override
  String get widgetsCardDismiss => 'Schließen';

  @override
  String get foldersTitle => 'Ordner';

  @override
  String get foldersSaveToFolder => 'In Ordner speichern';

  @override
  String get foldersAddToFolder => 'Zu Ordner hinzufügen';

  @override
  String get foldersNewFolder => 'Neuer Ordner';

  @override
  String get foldersNameHint => 'Ordnername';

  @override
  String get foldersCreate => 'Erstellen';

  @override
  String get foldersCreateFolder => 'Ordner erstellen';

  @override
  String get foldersCreateNewFolder => 'Neuen Ordner erstellen';

  @override
  String get foldersCreateNewFolderSubtitle => 'Ordne deine Favoriten';

  @override
  String get foldersNewFolderHelp =>
      'Erstelle einen Ordner für deine Hintergrundbilder. Du kannst ihn später bearbeiten.';

  @override
  String get foldersPickerEmpty => 'Du hast noch keine Ordner.';

  @override
  String get foldersCreateFailed => 'Der Ordner konnte nicht erstellt werden. Bitte versuche es erneut.';

  @override
  String get foldersClearName => 'Namen löschen';

  @override
  String foldersItemCount(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Hintergrundbilder',
      one: '1 Hintergrundbild',
      zero: 'Keine Hintergrundbilder',
    );
    return '$_temp0';
  }

  @override
  String foldersSavedToCount(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'In $countString Ordnern gespeichert.',
      one: 'In 1 Ordner gespeichert.',
    );
    return '$_temp0';
  }

  @override
  String get foldersUpdated => 'Ordner aktualisiert.';

  @override
  String get foldersSaveFailed => 'Speichern in Ordnern fehlgeschlagen. Bitte versuche es erneut.';

  @override
  String get foldersUpdateFailed => 'Ordner konnte nicht aktualisiert werden. Bitte versuche es erneut.';

  @override
  String get foldersRename => 'Umbenennen';

  @override
  String get foldersRenameTitle => 'Ordner umbenennen';

  @override
  String get foldersDelete => 'Löschen';

  @override
  String foldersDeleteTitle(String name) {
    return '$name löschen?';
  }

  @override
  String get foldersDeleteMessage => 'Die Hintergrundbilder bleiben in deinen Favoriten.';

  @override
  String get foldersDeleteConfirm => 'Ordner löschen';

  @override
  String get foldersDeleted => 'Ordner gelöscht.';

  @override
  String get foldersRemoveTitle => 'Aus diesem Ordner entfernen?';

  @override
  String get foldersRemoveMessage => 'Es bleibt in deinen Favoriten.';

  @override
  String get foldersRemoveConfirm => 'Entfernen';

  @override
  String get foldersRemoved => 'Aus dem Ordner entfernt.';

  @override
  String get foldersEmptyTitle => 'Dieser Ordner ist leer';

  @override
  String get foldersEmptyBody => 'Halte das Herz bei einem Hintergrundbild gedrückt, um es hier zu speichern.';

  @override
  String get foldersLoadError => 'Dieser Ordner konnte nicht geladen werden.';

  @override
  String get foldersNotFoundTitle => 'Dieser Ordner ist nicht verfügbar';

  @override
  String get foldersNotFoundBody => 'Er wurde möglicherweise gelöscht.';

  @override
  String get foldersSignInFeature => 'Ordner';

  @override
  String get foldersMoreOptions => 'Weitere Optionen';

  @override
  String get moodDreamyTitle => 'Verträumt';

  @override
  String get moodDreamyBody => 'Weiche Himmel und pastellfarbenes Licht.';

  @override
  String get moodDarkQuietTitle => 'Dunkel und ruhig';

  @override
  String get moodDarkQuietBody => 'Wenig Licht, sanft für die Augen.';

  @override
  String get moodBrightBoldTitle => 'Hell und kräftig';

  @override
  String get moodBrightBoldBody => 'Viel Farbe, damit dein Display erwacht.';

  @override
  String get moodMinimalTitle => 'Minimal';

  @override
  String get moodMinimalBody => 'Einfache Formen und viel Freiraum.';

  @override
  String get moodSpatialReadyTitle => 'Bereit für räumliche Szenen';

  @override
  String get moodSpatialReadyBody => 'Gemacht, damit sie als räumliche Szene wirkt.';

  @override
  String get moodDepthReadyTitle => 'Bereit für Tiefeneffekt';

  @override
  String get moodDepthReadyBody => 'Das Motiv schiebt sich vor deine Uhr.';

  @override
  String get moodChipRowLabel => 'Stimmungen';

  @override
  String get moodSeeAll => 'Alle anzeigen';

  @override
  String moodSeeAllHint(String mood) {
    return 'Öffnet alle Hintergründe der Stimmung $mood';
  }

  @override
  String get moodLoadError => 'Diese Hintergründe konnten nicht geladen werden';

  @override
  String get moodEmptyTitle => 'Hier gibt es noch keine Hintergründe';

  @override
  String get moodEmptyBody => 'Jeden Tag kommen neue Hintergründe dazu.';

  @override
  String wallpaperHistoryTileSemantic(String current, String target, String date) {
    return '${current}Erneut festlegen. $target, $date';
  }

  @override
  String get wallpaperHistoryTitle => 'Verlauf der Hintergrundbilder';

  @override
  String get wallpaperLibraryHistoryBody =>
      'Hier findest du Hintergrundbilder, die du festgelegt hast, und kannst sie erneut verwenden.';

  @override
  String get wallpaperLibraryHistoryTitle => 'Verlauf der Hintergrundbilder';

  @override
  String get wallpaperLibraryOpenHistory => 'Verlauf öffnen';

  @override
  String get wallpaperRecentlySet => 'Kürzlich festgelegt';

  @override
  String get wallpaperSetAgain => 'Dieses Hintergrundbild erneut festlegen';

  @override
  String get wallpaperSort => 'Sortieren';

  @override
  String get tasteQuizTitle => 'Welches gefällt dir besser?';

  @override
  String get tasteQuizWildCard => 'Wildcard';

  @override
  String tasteQuizProgress(int current, int total) {
    final intl.NumberFormat currentNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String currentString = currentNumberFormat.format(current);
    final intl.NumberFormat totalNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return '$currentString von $totalString';
  }

  @override
  String tasteQuizProgressLabel(int current, int total) {
    final intl.NumberFormat currentNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String currentString = currentNumberFormat.format(current);
    final intl.NumberFormat totalNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return 'Runde $currentString von $totalString';
  }

  @override
  String get tasteQuizSkip => 'Überspringen';

  @override
  String tasteQuizPickLabel(int position, int total) {
    final intl.NumberFormat positionNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String positionString = positionNumberFormat.format(position);
    final intl.NumberFormat totalNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return 'Dieses Hintergrundbild wählen, $positionString von $totalString';
  }

  @override
  String get tasteQuizTuningTitle => 'Dein Feed wird angepasst';

  @override
  String tasteQuizSummaryFull(String tone, String density, String tag) {
    String _temp0 = intl.Intl.selectLogic(tone, {'dark': 'Dunkel', 'other': 'Hell'});
    String _temp1 = intl.Intl.selectLogic(density, {'minimal': 'minimal', 'other': 'detailliert'});
    return '$_temp0, $_temp1, etwas $tag';
  }

  @override
  String tasteQuizSummaryToneDensity(String tone, String density) {
    String _temp0 = intl.Intl.selectLogic(tone, {'dark': 'Dunkel', 'other': 'Hell'});
    String _temp1 = intl.Intl.selectLogic(density, {'minimal': 'minimal', 'other': 'detailliert'});
    return '$_temp0 und $_temp1';
  }

  @override
  String tasteQuizSummaryToneTag(String tone, String tag) {
    String _temp0 = intl.Intl.selectLogic(tone, {'dark': 'Dunkel', 'other': 'Hell'});
    return '$_temp0, mit etwas $tag';
  }

  @override
  String tasteQuizSummaryDensityTag(String density, String tag) {
    String _temp0 = intl.Intl.selectLogic(density, {'minimal': 'Minimal', 'other': 'Detailliert'});
    return '$_temp0, mit etwas $tag';
  }

  @override
  String tasteQuizSummaryTone(String tone) {
    String _temp0 = intl.Intl.selectLogic(tone, {
      'dark': 'Meist dunkle Hintergrundbilder',
      'other': 'Meist helle Hintergrundbilder',
    });
    return '$_temp0';
  }

  @override
  String tasteQuizSummaryDensity(String density) {
    String _temp0 = intl.Intl.selectLogic(density, {
      'minimal': 'Meist minimale Hintergrundbilder',
      'other': 'Meist detailreiche Hintergrundbilder',
    });
    return '$_temp0';
  }

  @override
  String tasteQuizSummaryTag(String tag) {
    return 'Mehr Hintergrundbilder mit $tag';
  }

  @override
  String get tasteQuizSummaryReady => 'Dein Feed ist bereit';

  @override
  String get tasteQuizRetake => 'Das oder das erneut starten';

  @override
  String get tasteQuizRetakeFailed =>
      'Hintergrundbilder konnten nicht geladen werden. Prüfe deine Verbindung und versuche es erneut.';

  @override
  String get foldersPublic => 'Öffentlich';

  @override
  String get foldersMakePublic => 'Öffentlich machen';

  @override
  String get foldersMakePrivate => 'Privat machen';

  @override
  String get foldersSmartNew => 'Neuer Smart-Ordner';

  @override
  String get foldersSmartTag => 'Smart';

  @override
  String get foldersSmartIntro => 'Lege Regeln einmal fest. Neue passende Hintergrundbilder kommen von allein hinein.';

  @override
  String get foldersSmartRulesTitle => 'Regeln';

  @override
  String get foldersSmartRulesHint =>
      'Ein Hintergrundbild muss jede gewählte Art erfüllen. Innerhalb einer Art zählt jede Auswahl.';

  @override
  String get foldersSmartKindMood => 'Stimmung';

  @override
  String get foldersSmartKindColour => 'Farbe';

  @override
  String get foldersSmartKindCategory => 'Kategorie';

  @override
  String get foldersSmartKindFollowed => 'Kreative, denen ich folge';

  @override
  String get foldersSmartKindCreator => 'Creator';

  @override
  String get foldersSmartKindDesktop => 'Hat eine Desktop-Version';

  @override
  String get foldersSmartKindOnly => 'Nur';

  @override
  String get foldersSmartNoCreators => 'Folge Kreativen, um hier einen auszuwählen.';

  @override
  String foldersSmartKindLimit(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Du kannst bis zu $countString Regelarten verwenden.',
      one: 'Du kannst 1 Regelart verwenden.',
    );
    return '$_temp0';
  }

  @override
  String foldersSmartValueLimit(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Du kannst bis zu $countString Auswahlen in einer Art treffen.',
      one: 'Du kannst 1 Auswahl in einer Art treffen.',
    );
    return '$_temp0';
  }

  @override
  String get foldersSmartPreviewTitle => 'Vorschau';

  @override
  String foldersSmartMatches(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Treffer',
      one: '1 Treffer',
      zero: '0 Treffer',
    );
    return '$_temp0';
  }

  @override
  String foldersSmartMatchesMore(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$countString+ Treffer');
    return '$_temp0';
  }

  @override
  String get foldersSmartNoMatchesHint =>
      'Noch kein Hintergrundbild passt zu allen diesen Regeln. Entferne eine Regel, um mehr zu sehen, oder speichere den Ordner. Neue Treffer kommen dann hinzu, sobald sie da sind.';

  @override
  String get foldersSmartPickRule => 'Wähle eine Regel, um passende Hintergrundbilder zu sehen.';

  @override
  String get foldersSmartPreviewError => 'Die Vorschau konnte nicht geladen werden.';

  @override
  String get foldersSmartCreate => 'Smart-Ordner erstellen';

  @override
  String get foldersSmartSaveRules => 'Regeln speichern';

  @override
  String get foldersSmartEditRules => 'Regeln bearbeiten';

  @override
  String foldersSmartCreated(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Smart-Ordner mit $countString Hintergrundbildern erstellt.',
      one: 'Smart-Ordner mit 1 Hintergrundbild erstellt.',
      zero: 'Smart-Ordner erstellt. Neue Treffer kommen hinzu, sobald sie da sind.',
    );
    return '$_temp0';
  }

  @override
  String foldersSmartRulesSaved(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Regeln gespeichert. $countString Hintergrundbilder passen.',
      one: 'Regeln gespeichert. 1 Hintergrundbild passt.',
      zero: 'Regeln gespeichert. Noch passt nichts.',
    );
    return '$_temp0';
  }

  @override
  String foldersSmartLimitRefused(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Du kannst bis zu $countString Smart-Ordner haben. Lösche einen, um einen neuen zu erstellen.',
    );
    return '$_temp0';
  }

  @override
  String get foldersSmartTooManyChanges => 'Heute zu viele Änderungen. Versuche es morgen noch einmal.';

  @override
  String get foldersSmartSaveFailed =>
      'Der Smart-Ordner konnte nicht gespeichert werden. Prüfe deine Verbindung und versuche es noch einmal.';

  @override
  String get foldersSmartEmptyTitle => 'Noch nichts passt';

  @override
  String get foldersSmartEmptyBody => 'Neue Hintergrundbilder, die zu den Regeln passen, kommen von allein hinein.';

  @override
  String foldersSmartRuleSummary(String kind, String values) {
    return '$kind: $values';
  }

  @override
  String foldersSmartRulesLabel(String rules) {
    return 'Regeln: $rules';
  }

  @override
  String get foldersMakePublicTitle => 'Diesen Ordner öffentlich machen?';

  @override
  String get foldersMakePublicMessage =>
      'Alle in Prism können seinen Namen und die Hintergrundbilder sehen, ihm folgen und seinen Link öffnen. Geteilte Links behalten ihre Vorschau, auch wenn du ihn später privat machst.';

  @override
  String get foldersMakePrivateTitle => 'Diesen Ordner privat machen?';

  @override
  String get foldersMakePrivateMessage =>
      'Nur du siehst ihn. Sein Link funktioniert nicht mehr und seine Follower verlieren ihn.';

  @override
  String get foldersMadePublic => 'Dieser Ordner ist jetzt öffentlich.';

  @override
  String get foldersMadePrivate => 'Dieser Ordner ist jetzt privat.';

  @override
  String get foldersPublicNameRefused => 'Benenne diesen Ordner um, damit er öffentlich werden kann.';

  @override
  String get foldersHiddenRefused =>
      'Dieser Ordner wurde nach Meldungen ausgeblendet, daher kann er nicht öffentlich sein.';

  @override
  String get foldersLimitRefused => 'Du hast Ordner heute zu oft geändert. Versuche es morgen erneut.';

  @override
  String get foldersFollow => 'Folgen';

  @override
  String get foldersFollowing => 'Gefolgt';

  @override
  String foldersFollowerCount(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Follower',
      one: '1 Follower',
      zero: 'Keine Follower',
    );
    return '$_temp0';
  }

  @override
  String foldersByOwner(String name) {
    return 'Von $name';
  }

  @override
  String get foldersShare => 'Ordner teilen';

  @override
  String get foldersReport => 'Ordner melden';

  @override
  String get foldersDiscoverSectionTitle => 'Ordner zum Folgen';

  @override
  String get foldersDiscoverTitle => 'Ordner entdecken';

  @override
  String get foldersDiscoverTabTrending => 'Im Trend';

  @override
  String get foldersDiscoverTabNew => 'Neu';

  @override
  String get foldersDiscoverTabLikeYourSaves => 'Wie deine Gespeicherten';

  @override
  String get foldersDiscoverTrendingEmptyTitle => 'Noch keine trendenden Ordner';

  @override
  String get foldersDiscoverTrendingEmptyBody =>
      'Ordner, denen Leute diese Woche folgen und die sie speichern, erscheinen hier.';

  @override
  String get foldersDiscoverNewEmptyTitle => 'Diese Woche keine neuen Ordner';

  @override
  String get foldersDiscoverNewEmptyBody =>
      'Öffentliche Ordner können hier eine Woche lang erscheinen, nachdem sie 8 Hintergrundbilder erreicht haben.';

  @override
  String get foldersDiscoverSavesEmptyTitle => 'Noch nichts wie deine Gespeicherten';

  @override
  String get foldersDiscoverSavesEmptyBody =>
      'Speichere Hintergrundbilder, die dir gefallen. Ordner mit denselben Stimmungen und Kategorien erscheinen hier.';

  @override
  String get foldersDiscoverSeeTrending => 'Im Trend liegende Ordner ansehen';

  @override
  String get foldersDiscoverLoadError => 'Ordner konnten nicht geladen werden';

  @override
  String get foldersDiscoverSavesError => 'Deine Gespeicherten konnten nicht gelesen werden';

  @override
  String foldersDiscoverFollowNamed(String name) {
    return '$name folgen';
  }

  @override
  String foldersDiscoverUnfollowNamed(String name) {
    return '$name entfolgen';
  }

  @override
  String get adminFolderReport => 'Ordnermeldung';

  @override
  String get adminHideFromDiscovery => 'Aus Entdecken ausblenden';

  @override
  String get adminKeepFolder => 'Ordner behalten';

  @override
  String get adminFolderHiddenFromDiscovery =>
      'Aus Entdecken ausgeblendet. Der Ordner bleibt über den Link erreichbar.';

  @override
  String get adminFolderKept => 'Ordner behalten';

  @override
  String get foldersUnavailableTitle => 'Dieser Ordner ist privat oder existiert nicht mehr';

  @override
  String get foldersUnavailableBody => 'Der Besitzer hat ihn vielleicht privat gemacht oder gelöscht.';

  @override
  String get foldersFollowFailed => 'Das Folgen konnte nicht aktualisiert werden. Versuche es erneut.';

  @override
  String get foldersYouFollow => 'Ordner, denen du folgst';

  @override
  String get foldersPublicEmptyTitle => 'Hier gibt es noch keine Hintergrundbilder';

  @override
  String get foldersPublicEmptyBody => 'Neue Hintergrundbilder erscheinen hier, sobald der Besitzer sie hinzufügt.';

  @override
  String get notifSettingFolders => 'Ordner, denen du folgst';

  @override
  String get notifSettingFoldersDescription => 'Neue Hintergrundbilder in Ordnern, denen du folgst, einmal am Tag';

  @override
  String notifPushFolderDigestTitleOne(String folderName) {
    return 'Neu in $folderName';
  }

  @override
  String notifPushFolderDigestTitleMore(String folderName, int count) {
    return 'Neu in $folderName und $count weiteren';
  }

  @override
  String get topicFollow => 'Folgen';

  @override
  String get topicFollowing => 'Gefolgt';

  @override
  String topicFollowHint(String topic) {
    return '$topic folgen';
  }

  @override
  String topicUnfollowHint(String topic) {
    return '$topic nicht mehr folgen';
  }

  @override
  String topicFollowedToast(String topic) {
    return 'Du folgst $topic. Wenn Themen-Benachrichtigungen an sind, bekommst du höchstens eine Benachrichtigung am Tag zu neuen Hintergrundbildern hier.';
  }

  @override
  String topicFollowLimit(int max) {
    return 'Du kannst bis zu $max Themen folgen. Entferne zuerst eines in den Einstellungen.';
  }

  @override
  String get topicFollowFailed =>
      'Die Auswahl konnte nicht geändert werden. Prüfe deine Verbindung und versuche es erneut.';

  @override
  String get topicUnfollow => 'Nicht mehr folgen';

  @override
  String get topicKindCategory => 'Kategorie';

  @override
  String get topicKindMood => 'Stimmung';

  @override
  String get followingRowTitle => 'Gefolgt';

  @override
  String get followingRowLabel => 'Kategorien und Stimmungen, denen du folgst';

  @override
  String topicNewWallpapers(String topic) {
    return '$topic, neue Hintergrundbilder';
  }

  @override
  String get followedTopicsTitle => 'Themen, denen du folgst';

  @override
  String followedTopicsCount(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Themen',
      one: '1 Thema',
      zero: 'Noch keine',
    );
    return '$_temp0';
  }

  @override
  String get followedTopicsEmptyTitle => 'Noch keine Themen';

  @override
  String get followedTopicsEmptyBody =>
      'Öffne eine Kategorie oder eine Stimmung und tippe auf Folgen. Wenn Themen-Benachrichtigungen an sind, bekommst du höchstens eine Benachrichtigung am Tag zu neuen Hintergrundbildern dort.';

  @override
  String get notifSettingTopics => 'Themen, denen du folgst';

  @override
  String get notifSettingTopicsDescription =>
      'Neue Hintergrundbilder in Kategorien und Stimmungen, denen du folgst, einmal am Tag';

  @override
  String get layoutHomeHeader => 'Start';

  @override
  String get layoutFollowingRow => 'Gefolgte Themen anzeigen';

  @override
  String get layoutFollowingRowFootnote =>
      'Eine Reihe oben bei Für dich. Ein Punkt markiert ein Thema mit neuen Hintergrundbildern.';

  @override
  String notifPushTopicDigestTitleOne(String topic) {
    return 'Ein neues Hintergrundbild in $topic';
  }

  @override
  String notifPushTopicDigestTitleSolo(int count, String topic) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString neue Hintergrundbilder in $topic',
      one: 'Ein neues Hintergrundbild in $topic',
    );
    return '$_temp0';
  }

  @override
  String notifPushTopicDigestTitlePair(int count, String topic, String secondTopic) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString neue Hintergrundbilder in $topic und $secondTopic',
      one: 'Ein neues Hintergrundbild in $topic und $secondTopic',
    );
    return '$_temp0';
  }

  @override
  String notifPushTopicDigestTitleGroup(int count, String topic, int others) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString neue Hintergrundbilder in $topic und $others weiteren Themen',
      one: 'Ein neues Hintergrundbild in $topic und $others weiteren Themen',
    );
    return '$_temp0';
  }

  @override
  String get notifPushTopicDigestBodyUntitled => 'Tippe, um zu sehen, was neu ist.';

  @override
  String get historySetAndDownloaded => 'Gesetzt und heruntergeladen';

  @override
  String get historyDownloaded => 'Heruntergeladen';

  @override
  String get historyRecentlyViewed => 'Zuletzt angesehen';

  @override
  String get historySyncedNote => 'In deinem Konto gespeichert, damit sie auf einem neuen Handy wieder da sind.';

  @override
  String get historySyncedNoteGuest => 'Melde dich an, damit sie auf einem neuen Handy bleiben.';

  @override
  String get historyActionSet => 'Gesetzt';

  @override
  String get historyActionDownloaded => 'Heruntergeladen';

  @override
  String historySyncedTileLabel(String action, String time) {
    return '$action um $time';
  }

  @override
  String get historyClearSyncedBody =>
      'Die Liste wird hier und in deinem Konto entfernt. Deine Hintergrundbilder und Downloads bleiben erhalten.';

  @override
  String get historyClearViewedTitle => 'Zuletzt angesehene löschen?';

  @override
  String get historyClearViewedBody =>
      'Die Hintergrundbilder, die du geöffnet hast, werden aus dieser Liste und von der Startseite entfernt.';

  @override
  String get historyClearViewedAction => 'Zuletzt angesehene löschen';

  @override
  String get historyEmptyBodyAndroid =>
      'Hintergrundbilder, die du setzt oder herunterlädst, erscheinen hier, damit du sie wiederfindest.';

  @override
  String get historyEmptyBodyIos =>
      'Hintergrundbilder, die du herunterlädst, erscheinen hier, damit du sie wiederfindest.';

  @override
  String get historyViewedEmptyTitle => 'Noch nichts angesehen';

  @override
  String get historyViewedEmptyBody =>
      'Hintergrundbilder, die du öffnest, erscheinen hier, damit du sie wiederfindest.';

  @override
  String get historyViewedOffTitle => 'Ansichtsverlauf ist aus';

  @override
  String get historyViewedOffBody =>
      'Schalte Ansichtsverlauf speichern ein, um die Hintergrundbilder zu sehen, die du hier öffnest.';

  @override
  String get historyViewedOffAction => 'Einschalten';

  @override
  String historyViewedTileLabel(String time) {
    return 'Hintergrundbild öffnen, angesehen um $time';
  }

  @override
  String get pickUpTitle => 'Dort weitermachen, wo du aufgehört hast';

  @override
  String pickUpTileLabel(int index, int count) {
    return 'Hintergrundbild $index von $count öffnen';
  }

  @override
  String get settingsSaveViewingHistory => 'Ansichtsverlauf speichern';

  @override
  String get settingsSaveViewingHistoryBody =>
      'Zeigt die Hintergrundbilder, die du öffnest, im Verlauf und auf der Startseite. Wenn du das ausschaltest, wird die Liste gelöscht.';

  @override
  String get historyClearFailed =>
      'Der Verlauf konnte nicht gelöscht werden. Prüfe deine Verbindung und versuche es erneut.';

  @override
  String get wallpaperAutoRotateSourceFolder => 'Ordner';

  @override
  String wallpaperAutoRotateSourceFolderNamed(String folder) {
    return 'Ordner: $folder';
  }

  @override
  String wallpaperAutoRotateNounFolder(String folder) {
    return '$folder';
  }

  @override
  String get wallpaperAutoRotateTooFewFolder =>
      'Dieser Ordner braucht mindestens 2 Hintergrundbilder, die wechseln können. Prism-Hintergrundbilder wechseln, nachdem du sie heruntergeladen hast.';

  @override
  String get wallpaperAutoRotateOpenFolder => 'Ordner öffnen';

  @override
  String get wallpaperAutoRotatePickFolder => 'Ordner auswählen';

  @override
  String get wallpaperAutoRotateNoFolders =>
      'Du hast noch keine Ordner. Speichere ein Hintergrundbild in einem Ordner und wähle ihn dann hier aus.';

  @override
  String wallpaperAutoRotateConfirmFolderTitle(String folder) {
    return '$folder wechseln?';
  }

  @override
  String get wallpaperAutoRotateConfirmFolderBody =>
      'Dein Hintergrundbild wechselt nach dem Zeitplan unten zu einem Bild aus diesem Ordner.';

  @override
  String get wallpaperAutoRotateConfirmFolderAction => 'Diesen Ordner wechseln';

  @override
  String wallpaperAutoRotateStoppedFolderDeleted(String folder) {
    return 'Automatischer Wechsel ist aus, weil der Ordner $folder gelöscht wurde.';
  }

  @override
  String wallpaperAutoRotateStoppedTooFew(String source) {
    return 'Automatischer Wechsel ist aus: Weniger als 2 Hintergrundbilder in $source können wechseln.';
  }

  @override
  String get wallpaperAutoRotateStoppedError =>
      'Automatischer Wechsel ist aus, weil dein Hintergrundbild nicht geändert werden konnte. Schalte ihn ein, um es erneut zu versuchen.';

  @override
  String wallpaperAutoRotateStoppedFolderEmpty(String folder) {
    return 'Automatischer Wechsel ist aus, weil der Ordner $folder weniger als 2 Hintergrundbilder hat.';
  }

  @override
  String get foldersRotateThisFolder => 'Diesen Ordner wechseln';

  @override
  String get foldersRotating => 'Wechselt';

  @override
  String get foldersRotatingDescription => 'Der automatische Wechsel nutzt diesen Ordner';

  @override
  String get wallpaperAccentResetHint => 'Gedrückt halten für Aktionen, auch Zurück zum Original';

  @override
  String get wallRequestsTitle => 'Wallpaper-Wünsche';

  @override
  String get wallRequestsTabTop => 'Beliebt';

  @override
  String get wallRequestsTabNew => 'Neu';

  @override
  String get wallRequestsTabFilled => 'Erfüllt';

  @override
  String get wallRequestsAsk => 'Wallpaper wünschen';

  @override
  String get wallRequestsEmptyTopTitle => 'Noch keine Wünsche';

  @override
  String get wallRequestsEmptyTopBody =>
      'Frag nach dem Wallpaper, das du nicht findest. Andere können dafür abstimmen.';

  @override
  String get wallRequestsEmptyFilledTitle => 'Noch nichts erfüllt';

  @override
  String get wallRequestsEmptyFilledBody =>
      'Erfüllte Wünsche erscheinen hier, zusammen mit dem Wallpaper, das sie erfüllt hat.';

  @override
  String get wallRequestsLoadFailed => 'Wünsche konnten nicht geladen werden';

  @override
  String get wallRequestsRetry => 'Erneut versuchen';

  @override
  String wallRequestVotes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Stimmen',
      one: '1 Stimme',
      zero: 'Keine Stimmen',
    );
    return '$_temp0';
  }

  @override
  String get wallRequestUpvote => 'Unterstützen';

  @override
  String get wallRequestRemoveUpvote => 'Unterstützung entfernen';

  @override
  String get wallRequestMine => 'Dein Wunsch';

  @override
  String get wallRequestSomeone => 'Ein Prism-Nutzer';

  @override
  String wallRequestFilledByCreator(String name) {
    return 'Erfüllt von $name';
  }

  @override
  String get wallRequestFilledByStudio => 'Von Prism Studio gemacht';

  @override
  String get wallRequestOpenWall => 'Wallpaper öffnen';

  @override
  String get wallRequestMoreActions => 'Weitere Aktionen';

  @override
  String get wallRequestReport => 'Wunsch melden';

  @override
  String get wallRequestHide => 'Wunsch ausblenden';

  @override
  String get wallRequestUnhide => 'Wunsch einblenden';

  @override
  String get wallRequestHiddenLabel => 'Ausgeblendet';

  @override
  String get wallRequestSheetTitle => 'Wallpaper wünschen';

  @override
  String get wallRequestSheetHint => 'Beschreib es, z. B. dunkle, schlichte Berge';

  @override
  String get wallRequestSheetTags => 'Tags, bis zu 3';

  @override
  String get wallRequestSheetSubmit => 'Wunsch senden';

  @override
  String get wallRequestSignIn => 'Melde dich an, um Wallpaper zu wünschen und zu unterstützen.';

  @override
  String get wallRequestDuplicateTitle => 'Das hat schon jemand gewünscht';

  @override
  String get wallRequestDuplicateBody => 'Unterstütze es, damit Creator es früher sehen.';

  @override
  String get wallRequestUpvoteInstead => 'Stattdessen unterstützen';

  @override
  String get wallRequestCreateAnyway => 'Trotzdem meinen senden';

  @override
  String get wallRequestDuplicateMine => 'Das hast du schon gewünscht';

  @override
  String get wallRequestDuplicateVoted => 'Das hast du schon unterstützt';

  @override
  String get wallRequestEditText => 'Meinen Wunsch bearbeiten';

  @override
  String get wallRequestCreated => 'Wunsch gesendet. Wir sagen dir Bescheid, wenn er erfüllt ist.';

  @override
  String get wallRequestUpvoted => 'Unterstützt. Wir sagen dir Bescheid, wenn er erfüllt ist.';

  @override
  String get wallRequestErrorText => 'Nutze 3 bis 80 Zeichen und bleib freundlich.';

  @override
  String get wallRequestErrorLimit => 'Du kannst pro Tag 3 Wünsche senden. Versuch es morgen erneut.';

  @override
  String get wallRequestErrorOwn => 'Du kannst deinen eigenen Wunsch nicht unterstützen.';

  @override
  String get wallRequestErrorClosed => 'Dieser Wunsch ist schon erfüllt.';

  @override
  String get wallRequestErrorGone => 'Dieser Wunsch ist nicht mehr verfügbar.';

  @override
  String get wallRequestErrorGeneric => 'Etwas ist schiefgelaufen. Versuch es erneut.';

  @override
  String get searchRequestPrompt => 'Nicht gefunden?';

  @override
  String get searchEnglishHint => 'Mit englischen Wörtern findest du mehr. Versuche es zum Beispiel mit forest.';

  @override
  String get searchRequestAction => 'Wunsch senden';

  @override
  String get discoverRequestsTitle => 'Wallpaper-Wünsche';

  @override
  String get discoverRequestsSubtitle => 'Wallpaper wünschen oder einen Wunsch unterstützen';

  @override
  String get uploadFillsRequest => 'Erfüllt einen Wunsch';

  @override
  String get uploadFillsRequestHint => 'Optional. Wähle den Wunsch, den dieses Wallpaper erfüllt.';

  @override
  String get uploadFillsRequestClear => 'Wunsch entfernen';

  @override
  String get requestPickerTitle => 'Welchen Wunsch erfüllt es?';

  @override
  String get requestPickerSearch => 'Wünsche durchsuchen';

  @override
  String get requestPickerEmpty => 'Keine offenen Wünsche gefunden';

  @override
  String get notifPushWallRequestFilledTitle => 'Dein Wunsch ist da';

  @override
  String notifPushWallRequestFilledBody(String requestText) {
    return '$requestText';
  }

  @override
  String get wallRequestAgeNow => 'Gerade eben';

  @override
  String wallRequestAgeMinutes(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: 'vor $count Minuten', one: 'vor 1 Minute');
    return '$_temp0';
  }

  @override
  String wallRequestAgeHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: 'vor $count Stunden', one: 'vor 1 Stunde');
    return '$_temp0';
  }

  @override
  String wallRequestAgeDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: 'vor $count Tagen', one: 'vor 1 Tag');
    return '$_temp0';
  }

  @override
  String wallRequestAgeWeeks(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: 'vor $count Wochen', one: 'vor 1 Woche');
    return '$_temp0';
  }

  @override
  String get wallRequestErrorAccountAge => 'Dein Konto kann Wünsche senden und abstimmen, sobald es 10 Tage alt ist.';

  @override
  String get adminFillsRequest => 'Erfüllt Wunsch';

  @override
  String get wallRemixAction => 'Remixen';

  @override
  String get wallRemixActionTooltip => 'Dieses Hintergrundbild mit KI remixen';

  @override
  String wallRemixingChip(String title, String creator) {
    return 'Remix von $title von $creator';
  }

  @override
  String get wallRemixDropLinkTooltip => 'Remix-Verknüpfung entfernen';

  @override
  String get wallRemixUntitled => 'Ohne Titel';

  @override
  String get wallRemixUnknownCreator => 'einem Prism-Creator';

  @override
  String get wallRemixesTitle => 'Remixe';

  @override
  String wallRemixesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count Remixe', one: '1 Remix');
    return '$_temp0';
  }

  @override
  String wallRemixOpenRemixLabel(String creator) {
    return 'Remix von $creator öffnen';
  }

  @override
  String wallRemixOfLabel(String title, String creator) {
    return 'Remix von $title von $creator';
  }

  @override
  String get wallRemixOfTooltip => 'Original-Hintergrundbild öffnen';

  @override
  String get economyAiSubmitPromptNotice => 'Alle können deinen Prompt sehen und dieses Hintergrundbild remixen.';

  @override
  String get notifPushWallRemixedTitle => 'Dein Hintergrundbild wurde geremixt';

  @override
  String notifPushWallRemixedBody(String remixerName, String wallTitle) {
    return '$remixerName hat $wallTitle geremixt.';
  }

  @override
  String notifPushWallRemixedBodyUntitled(String remixerName) {
    return '$remixerName hat dein Hintergrundbild geremixt.';
  }

  @override
  String get wallReleaseTitle => 'Veröffentlichung';

  @override
  String get wallReleaseWhenApproved => 'Nach Freigabe';

  @override
  String get wallReleaseAtTime => 'Zu einer festen Zeit';

  @override
  String get wallReleaseWhenApprovedHelp => 'Wird veröffentlicht, sobald ein Moderator es freigibt.';

  @override
  String get wallReleaseAtTimeHelp =>
      'Bleibt nach der Freigabe bis zu dieser Zeit verborgen. Hintergrundbilder, die zusammen live gehen, senden deinen Followern eine einzige Benachrichtigung.';

  @override
  String wallReleaseDateLabel(String date) {
    return 'Veröffentlichungsdatum: $date';
  }

  @override
  String wallReleaseTimeLabel(String time) {
    return 'Veröffentlichungszeit: $time';
  }

  @override
  String wallReleaseTimeZone(String zone) {
    return 'Zeiten gelten in deiner Zeitzone ($zone).';
  }

  @override
  String get wallReleaseTooSoon => 'Wähle eine Zeit, die mindestens 15 Minuten in der Zukunft liegt.';

  @override
  String get wallReleaseTooLate => 'Wähle eine Zeit innerhalb der nächsten 30 Tage.';

  @override
  String wallReleaseLabel(String when) {
    return 'Veröffentlicht $when';
  }

  @override
  String get wallMetadataDescription => 'Beschreibung';

  @override
  String get wallMetadataEdit => 'Details bearbeiten';

  @override
  String get wallResubmitAction => 'Korrigieren und erneut einreichen';

  @override
  String get wallResubmitChooseImage => 'Bild auswählen';

  @override
  String get wallResubmitImageMissing =>
      'Das Originalbild ist nicht mehr verfügbar. Wähle es erneut aus, um weiter zu bearbeiten.';

  @override
  String get wallResubmitImageKept => 'Originalbild bereit';

  @override
  String get wallResubmitTitle => 'Upload korrigieren';

  @override
  String get wallUploadUseLastDetails => 'Letzte Angaben verwenden';

  @override
  String get wallUploadLastDetailsUnavailable => 'Auf diesem Gerät gibt es keine vorherigen Angaben.';

  @override
  String get wallUploadWithdraw => 'Upload zurückziehen';

  @override
  String get wallUploadWithdrawTitle => 'Diesen Upload zurückziehen?';

  @override
  String get wallUploadWithdrawBody =>
      'Der Upload wird aus der Prüfung entfernt und seine hochgeladenen Dateien werden gelöscht.';

  @override
  String get wallUploadWithdrawSlotBack => 'Du bekommst diesen wöchentlichen Upload zurück.';

  @override
  String get wallUploadWithdrawn => 'Upload zurückgezogen';

  @override
  String get wallUploadDeleteHistory => 'Aus dem Verlauf löschen';

  @override
  String get wallMetadataInvalid => 'Prüfe den Text und die Tags und versuche es erneut.';

  @override
  String get wallUploadOwnerChanged => 'Dein Konto hat sich geändert. Öffne diesen Upload erneut.';

  @override
  String get wallResubmitLimit =>
      'Du hast dieses Hintergrundbild schon 3 Mal erneut eingereicht. Lade stattdessen ein neues hoch.';

  @override
  String wallResubmitAttempt(int attempt, int total) {
    final intl.NumberFormat attemptNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String attemptString = attemptNumberFormat.format(attempt);
    final intl.NumberFormat totalNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return 'Versuch $attemptString von $totalString';
  }

  @override
  String get wallResubmitNoneLeft => 'Keine Versuche mehr';

  @override
  String get wallResubmitUploadNew => 'Neues Hintergrundbild hochladen';

  @override
  String get wallResubmitUnsupported =>
      'Wähle das Originalbild erneut aus. Angaben zur KI-Quelle können nicht wiederverwendet werden.';

  @override
  String get wallResubmitUnavailable => 'Dieser abgelehnte Upload konnte nicht geladen werden. Versuche es erneut.';

  @override
  String get wallMetadataEditDetails => 'Details bearbeiten';

  @override
  String get wallVariantAdd => 'Farbvariante hinzufügen';

  @override
  String wallVariantUploadContext(String title) {
    return 'Farbvariante von $title';
  }

  @override
  String get wallVariantUploadContextUntitled => 'Farbvariante deines Wallpapers';

  @override
  String get wallVariantUploadHint =>
      'Verwende dieselbe Größe und Form wie das Original. Nach der Prüfung gehört es zum Set.';

  @override
  String get wallVariantUnlinkTooltip => 'Stattdessen als neues Wallpaper hochladen';

  @override
  String wallVariantCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count Farben');
    return '$_temp0';
  }

  @override
  String wallVariantDotLabel(int index, int count, String colour) {
    return 'Variante $index von $count, $colour';
  }

  @override
  String wallVariantDotLabelPlain(int index, int count) {
    return 'Variante $index von $count';
  }

  @override
  String get wallVariantDotHint => 'Diese Farbe anzeigen';

  @override
  String get wallVariantNextHint => 'Nächste Farbe anzeigen';

  @override
  String get wallVariantPending => 'Farbvariante. Nach der Prüfung gehört sie zum Set.';

  @override
  String get wallVariantLinked => 'In einem Set aus Farbvarianten';

  @override
  String get wallVariantDroppedTitle => 'Nicht als Farbvariante hinzugefügt';

  @override
  String get wallVariantDroppedNotFound => 'Das Original-Wallpaper wurde entfernt.';

  @override
  String get wallVariantDroppedNotOwner => 'Das Original gehört einem anderen Ersteller.';

  @override
  String get wallVariantDroppedNotApproved => 'Das Original ist nicht freigegeben.';

  @override
  String get wallVariantDroppedFull => 'Das Set hat bereits 5 Farben.';

  @override
  String get wallVariantDroppedAspect => 'Es hat ein anderes Format als das Original.';

  @override
  String get wallMetadataScheduledHelp =>
      'Freigegeben und geplant. Du kannst die Veröffentlichungszeit ändern. Weitere Details werden freigeschaltet, sobald das Hintergrundbild live geht.';

  @override
  String get wallMetadataApprovedHelp => 'Ändere Titel, Beschreibung und Tags. Bild und Kategorie bleiben gleich.';

  @override
  String get wallMetadataPendingHelp => 'Aktualisiere diese Angaben, bevor dein Hintergrundbild geprüft wird.';

  @override
  String get wallMetadataSave => 'Details speichern';

  @override
  String get wallMetadataSaved => 'Details gespeichert';

  @override
  String get wallMetadataDiscardTitle => 'Änderungen verwerfen?';

  @override
  String get wallMetadataDiscardBody => 'Deine ungespeicherten Angaben gehen verloren.';

  @override
  String get wallMetadataDiscard => 'Änderungen verwerfen';

  @override
  String get wallMetadataReload => 'Details neu laden';

  @override
  String get wallMetadataReloadTitle => 'Aktuelle Details neu laden?';

  @override
  String get wallMetadataReloadBody => 'Deine ungespeicherten Angaben werden durch die aktuelle Version ersetzt.';

  @override
  String get wallMetadataConflict =>
      'Diese Angaben wurden anderswo geändert. Deine Änderungen sind noch vorhanden. Lade die aktuellen Angaben vor dem Speichern neu.';

  @override
  String get wallMetadataStatusChanged =>
      'Der Prüfstatus dieses Hintergrundbilds hat sich geändert. Deine Änderungen wurden nicht gespeichert.';

  @override
  String get wallMetadataMissing =>
      'Dieses Hintergrundbild ist nicht mehr verfügbar. Deine Änderungen wurden nicht gespeichert.';

  @override
  String get wallMetadataDenied => 'Du hast keine Berechtigung, dieses Hintergrundbild zu bearbeiten.';

  @override
  String get wallMetadataSignedOut => 'Melde dich erneut an, um dieses Hintergrundbild zu bearbeiten.';

  @override
  String get wallMetadataDailyLimit => 'Du hast das heutige Bearbeitungslimit erreicht. Versuche es morgen erneut.';

  @override
  String get wallMetadataUnavailable =>
      'Details konnten nicht gespeichert werden. Prüfe deine Verbindung und versuche es erneut.';

  @override
  String get wallMetadataLoadFailed => 'Details konnten nicht geladen werden';

  @override
  String get wallMetadataHistory => 'Bearbeitungsverlauf';

  @override
  String get wallMetadataHistoryEmpty => 'Noch keine Änderungen an den Details';

  @override
  String get wallMetadataHistoryEmptyBody =>
      'Änderungen am freigegebenen Titel, der Beschreibung und den Tags erscheinen hier.';

  @override
  String get wallMetadataHistoryFailed => 'Bearbeitungsverlauf konnte nicht geladen werden';

  @override
  String get wallMetadataBefore => 'Vorher';

  @override
  String get wallMetadataAfter => 'Nachher';

  @override
  String get wallMetadataRevert => 'Änderung rückgängig machen';

  @override
  String get wallMetadataRevertTitle => 'Diese Änderung rückgängig machen?';

  @override
  String get wallMetadataRevertBody =>
      'Stelle nur den hier angezeigten vorherigen Titel, die Beschreibung und die Tags wieder her. Bild und Prüfstatus bleiben unverändert.';

  @override
  String get wallMetadataReverted => 'Änderung rückgängig gemacht';

  @override
  String get wallMetadataLoadMore => 'Weitere Änderungen laden';

  @override
  String get wallMetadataAbsent => 'Nicht festgelegt';

  @override
  String wallMetadataResubmitted(int attempt) {
    return 'Erneut eingereicht · Versuch $attempt von 3';
  }

  @override
  String get wallMetadataPreviousReason => 'Vorheriger Ablehnungsgrund';

  @override
  String get wallMetadataContextUnavailable => 'Details zur erneuten Einreichung nicht verfügbar';

  @override
  String get reportSheetMessage =>
      'Sag uns, was schiefgelaufen ist. Prism fügt nie deine E-Mail-Adresse oder Anmeldetokens hinzu. Prüfe Screenshots, bevor du sie sendest.';

  @override
  String get reportTopicCrashFreeze => 'Absturz/Einfrieren';

  @override
  String get reportTopicWallpaperWontSet => 'Hintergrundbild lässt sich nicht setzen';

  @override
  String get reportTopicLooksBroken => 'Sieht kaputt aus';

  @override
  String get reportTopicSlow => 'Langsam';

  @override
  String get reportTopicOther => 'Sonstiges';

  @override
  String get reportPickTopic => 'Wähle aus, was schiefgelaufen ist, um deinen Bericht zu senden.';

  @override
  String get reportNoteHint => 'Was ist passiert? Was hast du erwartet?';

  @override
  String get reportScreenshotTitle => 'Screenshot';

  @override
  String get reportScreenshotEmpty => 'Zeig uns, was du siehst.';

  @override
  String get reportScreenshotAttached => 'Zum Ansehen tippen. Prüfe ihn vor dem Senden.';

  @override
  String get reportAddScreenshot => 'Screenshot hinzufügen';

  @override
  String get reportRemoveScreenshot => 'Entfernen';

  @override
  String get reportViewScreenshot => 'Screenshot ansehen';

  @override
  String get reportIncludeDiagnostics => 'Geräteinfos und aktuelle Protokolle einschließen';

  @override
  String get reportDestination => 'Berichte gehen an Sentry, den Dienst, mit dem Prism Fehler erfasst.';

  @override
  String get reportShowDiagnostics => 'Zeigen, was enthalten ist';

  @override
  String get reportHideDiagnostics => 'Details ausblenden';

  @override
  String get reportSend => 'Bericht senden';

  @override
  String get reportShareAsFile => 'Als Datei teilen';

  @override
  String reportSent(String reference) {
    return 'Danke, Bericht gesendet. Referenz $reference';
  }

  @override
  String get reportCouldNotSend => 'Senden fehlgeschlagen';

  @override
  String get reportCouldNotSendBody =>
      'Prüfe deine Verbindung und versuche es erneut, oder teile den Bericht als Datei.';

  @override
  String get reportShareInstead => 'Stattdessen teilen';

  @override
  String get reportShakeToReport => 'Schütteln zum Melden';

  @override
  String get reportShakeToReportSubtitle => 'Schüttle dein Handy auf jedem Bildschirm, um ein Problem zu melden';

  @override
  String get accountShowAiWallpapers => 'KI-generierte Hintergrundbilder anzeigen';

  @override
  String get accountShowAiWallpapersSubtitle => 'Ausschalten, um nur von Menschen gemachte Walls zu sehen';

  @override
  String get accountShowAiWallpapersFootnote =>
      'Wenn du KI-Hintergrundbilder ausblendest, bleiben deine eigenen Uploads und Favoriten sichtbar.';

  @override
  String get accountContentDeviceOnly => 'Diese Auswahl wird nur auf diesem Gerät gespeichert.';

  @override
  String get wallpaperFeedHideAi => 'KI ausblenden';

  @override
  String get wallpaperAiGenerated => 'KI-generiert';

  @override
  String wallpaperAiMadeWith(String model) {
    return 'Erstellt mit $model';
  }

  @override
  String get wallpaperAiMadeWithUnknown => 'Mit KI erstellt';

  @override
  String get wallpaperAiReportWrongLabel => 'Falsches Label melden';

  @override
  String get feedNoHumanWalls => 'Hier gibt es noch keine von Menschen gemachten Walls';

  @override
  String get feedShowAiWalls => 'KI-Walls anzeigen';

  @override
  String get dailyMomentTitle => 'Täglicher Moment';

  @override
  String get dailyMomentStreakTitle => 'Tägliche Serie';

  @override
  String get dailyMomentChestTitle => 'Tägliche Truhe';

  @override
  String get dailyMomentSpinTitle => 'Gratisdreh';

  @override
  String get dailyMomentUnavailable => 'Diese Belohnung ist heute nicht mehr verfügbar.';

  @override
  String get dailyMomentError => 'Die Belohnung konnte nicht geladen werden. Versuche es erneut.';

  @override
  String dailyMomentStreakReceipt(int coins, int days) {
    String _temp0 = intl.Intl.pluralLogic(
      coins,
      locale: localeName,
      other: '$coins Münzen erhalten',
      one: '$coins Münze erhalten',
    );
    String _temp1 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days Tage in Folge',
      one: '$days Tag in Folge',
    );
    return '$_temp0 · $_temp1';
  }

  @override
  String get challengeTitle => 'Wochen-Challenge';

  @override
  String get challengeRules =>
      'Bis zu 3 Beiträge, die vor der Anzeige geprüft werden. Abgelehnte oder zurückgezogene Beiträge zählen mit.';

  @override
  String challengeVotingRules(String date) {
    return 'Stimme bis $date für andere ab.';
  }

  @override
  String get challengeUpload => 'Beitrag hochladen';

  @override
  String get challengeAi => 'Mit KI erstellen';

  @override
  String get challengeTop => 'Beliebt';

  @override
  String get challengeNew => 'Neu';

  @override
  String get challengePast => 'Frühere Challenges';

  @override
  String get challengeEmpty => 'Geprüfte Beiträge erscheinen hier.';

  @override
  String get challengeWaiting =>
      'Die Abstimmung ist beendet. Nach der Prüfung aller Beiträge wird der Gewinner gewählt.';

  @override
  String get challengeClosed => 'Diese Challenge ist beendet.';

  @override
  String get challengeScheduled => 'Diese Challenge hat noch nicht begonnen.';

  @override
  String get challengeNoWinner => 'Für diese Challenge gibt es keinen Gewinner.';

  @override
  String challengeWinner(String name) {
    return 'Gewinner · $name';
  }

  @override
  String get challengeVote => 'Abstimmen';

  @override
  String get challengeUnvote => 'Stimme entfernen';

  @override
  String challengeVotes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Stimmen',
      one: '1 Stimme',
      zero: '0 Stimmen',
    );
    return '$_temp0';
  }

  @override
  String get dailyMomentCosmetic => 'Kosmetischer Gegenstand zu deiner Sammlung hinzugefügt';

  @override
  String dailyMomentReward(int coins) {
    String _temp0 = intl.Intl.pluralLogic(
      coins,
      locale: localeName,
      other: '$coins Münzen erhalten',
      one: '$coins Münze erhalten',
    );
    return '$_temp0';
  }

  @override
  String get dailyMomentChestBody => 'Öffne die heutige Truhe, wenn du bereit bist.';

  @override
  String get dailyMomentSpinBody => 'Dein Gratisdreh ist bereit.';

  @override
  String dailyMomentBalance(int coins) {
    String _temp0 = intl.Intl.pluralLogic(coins, locale: localeName, other: '$coins Münzen', one: '$coins Münze');
    return 'Guthaben: $_temp0';
  }

  @override
  String get dailyMomentDone => 'Fertig';

  @override
  String get dailyMomentRetry => 'Erneut versuchen';

  @override
  String get dailyMomentContinue => 'Weiter';

  @override
  String get dailyMomentOpenFree => 'Gratis-Truhe öffnen';

  @override
  String dailyMomentOpenChest(int coins) {
    String _temp0 = intl.Intl.pluralLogic(coins, locale: localeName, other: '$coins Münzen', one: '$coins Münze');
    return 'Für $_temp0 öffnen';
  }

  @override
  String get dailyMomentSpinAction => 'Gratis drehen';

  @override
  String get dailyMomentClose => 'Täglichen Moment schließen';

  @override
  String get dailyMomentToday => 'Heute';

  @override
  String get dailyMomentReady => 'Tägliche Belohnungen sind bereit';

  @override
  String get dailyMomentComplete => 'Heute ist alles erledigt';

  @override
  String get dailyMomentResume => 'Täglichen Moment fortsetzen';

  @override
  String get dailyMomentMore => 'Mehr';

  @override
  String get dailyMomentQuests => 'Aufgaben';

  @override
  String get dailyMomentChestLeft => 'Tägliche Truhe verfügbar';

  @override
  String get dailyMomentSpinLeft => 'Gratisdreh verfügbar';

  @override
  String get dailyMomentStreakLeft => 'Tägliche Serie verfügbar';

  @override
  String dailyMomentNextChest(String time) {
    return 'Nächste tägliche Truhe in $time';
  }

  @override
  String dailyMomentNextWotd(String time) {
    return 'Nächstes Hintergrundbild des Tages in $time';
  }

  @override
  String dailyMomentNewWalls(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count neue Hintergrundbilder seit deinem letzten Besuch',
      one: '1 neues Hintergrundbild seit deinem letzten Besuch',
    );
    return '$_temp0';
  }

  @override
  String get dailyMomentSeeNewWalls => 'Neue Hintergrundbilder ansehen';

  @override
  String get challengeShare => 'Challenge teilen';

  @override
  String get challengeRemove => 'Challenge entfernen';

  @override
  String challengeContext(String theme) {
    return 'Challenge · $theme';
  }

  @override
  String get challengeError => 'Die Challenge konnte nicht geladen werden. Versuche es erneut.';

  @override
  String get challengeVoteError => 'Deine Stimme konnte nicht gespeichert werden. Versuche es erneut.';

  @override
  String get challengeSignIn => 'Melde dich zum Mitmachen oder Abstimmen an.';

  @override
  String get challengeLimit => 'Du hast 3 Wallpaper für diese Challenge eingereicht.';

  @override
  String challengePlacesUsed(int used, int total) {
    final intl.NumberFormat usedNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String usedString = usedNumberFormat.format(used);
    final intl.NumberFormat totalNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return 'Du hast $usedString von $totalString Beiträgen genutzt.';
  }

  @override
  String get challengeRetry => 'Erneut versuchen';

  @override
  String get challengeOwnEntry => 'Du kannst nicht für deinen eigenen Beitrag stimmen.';

  @override
  String get challengeDailyLimit => 'Dein tägliches Abstimmungslimit ist erreicht.';

  @override
  String get challengeMissing => 'Diese Challenge oder dieser Beitrag ist nicht mehr verfügbar.';

  @override
  String get challengeBadge => 'Challenge-Gewinner';

  @override
  String get challengeBadgeDescription => 'Gewinne eine Wochen-Challenge';

  @override
  String get challengeWinnerNotificationTitle => 'Dein Wallpaper hat gewonnen';

  @override
  String challengeWinnerNotificationBody(String theme) {
    return 'Dein Beitrag hat die Wochen-Challenge gewonnen: $theme.';
  }

  @override
  String get statsTitle => 'Deine Statistik';

  @override
  String get statsEntry => 'Statistik';

  @override
  String get statsViews => 'Aufrufe';

  @override
  String get statsSaves => 'Gespeichert';

  @override
  String get statsSets => 'Festgelegt';

  @override
  String get statsDownloads => 'Downloads';

  @override
  String get statsShares => 'Geteilt';

  @override
  String get statsFolderAdds => 'Ordnerzugänge';

  @override
  String get statsRemixes => 'Remixe';

  @override
  String get statsLoading => 'Statistik wird geladen';

  @override
  String get statsError => 'Deine Statistik konnte nicht geladen werden. Versuche es erneut.';

  @override
  String get statsRetry => 'Erneut versuchen';

  @override
  String get statsEmptyTitle => 'Hier beginnt dein erstes Wallpaper';

  @override
  String get statsEmptyBody => 'Lade ein Wallpaper hoch. Nach der Freigabe erscheint seine Statistik.';

  @override
  String get statsUpload => 'Wallpaper hochladen';

  @override
  String get statsWeekNote =>
      'Wochen beginnen montags, UTC. Diese Woche ist noch nicht vorbei, daher kann sie neben der letzten Woche niedrig wirken.';

  @override
  String get statsHistoryNote =>
      'Das Diagramm zeigt acht Wochen, die älteste zuerst. Ein kurzer grauer Strich bedeutet, dass kein Verlauf verfügbar ist. Die Erfassung kann mitten in einer Woche beginnen, daher können erfasste Wochen unvollständig sein.';

  @override
  String get statsTopWalls => 'Top-Wallpaper';

  @override
  String get statsUntitled => 'Wallpaper ohne Titel';

  @override
  String get statsCountingNote =>
      'Gespeichert insgesamt zählt aktuelle Favoriten; wöchentlich zählen neue Favoriten. Remixe insgesamt zählt aktuell verknüpfte Remixe; wöchentlich zählen erstmals akzeptierte Zuordnungen. Ordnerzugänge werden erst seit Beginn der Erfassung gezählt.';

  @override
  String get statsUnavailable => 'Nicht verfügbar';

  @override
  String get statsWeeklyTitle => 'Deine Wallpaper diese Woche';

  @override
  String statsWeeklyBody(String week) {
    return 'Sieh dir die Ergebnisse deiner Wallpaper für $week an.';
  }

  @override
  String statsTotal(String value) {
    return 'Gesamt: $value';
  }

  @override
  String statsUpdated(String date) {
    return 'Aktualisiert am $date UTC';
  }

  @override
  String statsChartWeek(String date, String value) {
    return 'Woche ab $date: $value';
  }

  @override
  String get statsPeriodThisWeek => 'Diese Woche';

  @override
  String get statsPeriodLastWeek => 'Letzte Woche';

  @override
  String get statsPeriodFourWeeks => '4 Wochen';

  @override
  String statsVsLastWeek(String change) {
    return '$change im Vergleich zur letzten Woche';
  }

  @override
  String statsVsWeekBefore(String change) {
    return '$change gegenüber der Vorwoche';
  }

  @override
  String statsVsFourWeeksBefore(String change) {
    return '$change gegenüber den 4 Wochen davor';
  }

  @override
  String get statsNoChange => 'Keine Änderung';

  @override
  String get statsNoComparison => 'Nicht genug Verlauf für einen Vergleich';

  @override
  String get statsChartHint => 'Tippe auf einen Balken, um seine Woche zu sehen.';

  @override
  String get statsChartEmpty => 'In diesen acht Wochen wurde noch nichts erfasst.';

  @override
  String get statsChartEmptyHint => 'Teile ein Wallpaper über seine Seite, damit es gesehen wird.';

  @override
  String statsShowAllWalls(String count) {
    return 'Alle $count Wallpaper anzeigen';
  }

  @override
  String get statsShowFewerWalls => 'Weniger anzeigen';

  @override
  String get statsAboutTitle => 'Über diese Zahlen';

  @override
  String get shortcutsGuideHeadline => 'Jeden Tag ein neues Hintergrundbild';

  @override
  String get shortcutsGuideBody =>
      'Richte Kurzbefehle einmal ein. Danach setzt die Automation jeden Tag ein Hintergrundbild aus deinem Rotationsordner. Seine 200 neuesten Bilder erscheinen je einmal, bevor sich eines wiederholt.';

  @override
  String get shortcutsSourceRotation => 'Rotationsordner';

  @override
  String get shortcutsSourceRotationDescription => 'Mischt den Ordner, den du oben gewählt hast.';

  @override
  String get shortcutsSourceFolder => 'Ordner';

  @override
  String get shortcutsSourceFolderDescription => 'Mischt einen Ordner, den du in Kurzbefehle auswählst.';

  @override
  String get shortcutsSourceFavouriteDescription =>
      'Mischt deine Favoriten. Jeder erscheint einmal, bevor sich einer wiederholt. Einige geschützte Hintergrundbilder sind möglicherweise nicht verfügbar.';

  @override
  String get shortcutsRotationNone => 'Kein Ordner ausgewählt';

  @override
  String get shortcutsRotationNoneBody => 'Wähle den Ordner, den der Kurzbefehl mischt.';

  @override
  String get shortcutsRotationPick => 'Ordner auswählen';

  @override
  String get shortcutsRotationChange => 'Ändern';

  @override
  String get shortcutsRotationStop => 'Stopp';

  @override
  String shortcutsStepLabel(int number, String title) {
    return 'Schritt $number, $title';
  }

  @override
  String get shortcutsStepAddTitle => 'Füge den Prism-Kurzbefehl hinzu';

  @override
  String get shortcutsStepAddBody => 'Er holt ein Bild aus deinem Rotationsordner und setzt es als Hintergrundbild.';

  @override
  String get shortcutsStepAddAction => 'Kurzbefehl hinzufügen';

  @override
  String get shortcutsStepAddManualBody => 'Erstelle ihn in Kurzbefehle mit 2 Aktionen.';

  @override
  String get shortcutsManualNew => 'Tippe in Kurzbefehle auf +, um einen neuen Kurzbefehl zu erstellen.';

  @override
  String get shortcutsManualGet => 'Füge „Prism-Hintergrundbild abrufen“ hinzu. Setze Quelle auf Rotationsordner.';

  @override
  String get shortcutsManualSet =>
      'Füge „Hintergrundbild festlegen“ hinzu. Tippe auf den Pfeil daneben und deaktiviere dann Vorschau zeigen.';

  @override
  String shortcutsManualName(String name) {
    return 'Nenne den Kurzbefehl „$name“.';
  }

  @override
  String get shortcutsStepAutomationTitle => 'Jeden Tag ausführen';

  @override
  String get shortcutsAutomationOpen => 'Tippe in Kurzbefehle auf Automation, dann auf +.';

  @override
  String get shortcutsAutomationTime => 'Tippe auf Tageszeit. Wähle eine Uhrzeit und dann Täglich.';

  @override
  String get shortcutsAutomationRun => 'Wähle Sofort ausführen und tippe dann auf Weiter.';

  @override
  String shortcutsAutomationPick(String name) {
    return 'Wähle „$name“ zum Ausführen.';
  }

  @override
  String shortcutsAutomationNoTab(String name) {
    return 'Kein Tab Automation? Öffne „$name“, tippe auf Bearbeiten und dann auf Automation.';
  }

  @override
  String get shortcutsStepTestTitle => 'Jetzt testen';

  @override
  String shortcutsStepTestBody(String name) {
    return 'Führt „$name“ einmal aus, damit du das neue Hintergrundbild sofort siehst.';
  }

  @override
  String get shortcutsStepTestAction => 'Kurzbefehl ausführen';

  @override
  String get foldersRotateDaily => 'Diesen Ordner täglich wechseln';

  @override
  String get autoRotateIosTitle => 'Hintergrundbilder mit Kurzbefehlen wechseln';

  @override
  String get autoRotateIosBody =>
      'Auf dem iPhone setzt eine Kurzbefehle-Automation jeden Tag ein neues Hintergrundbild aus deinem Ordner.';

  @override
  String get autoRotateIosAction => 'Kurzbefehle einrichten';

  @override
  String get shortcutsAutomationIos16 =>
      'Unter iOS 16 gibt es „Sofort ausführen“ nicht. Schalte stattdessen „Vor Ausführen bestätigen“ aus.';

  @override
  String get dayNightTitle => 'Tag und Nacht';

  @override
  String get dayNightSettingsSubtitle => 'Ein Hintergrund für den Tag, einer für die Nacht';

  @override
  String get dayNightIntro =>
      'Wähle einen Hintergrund für den Tag und einen für die Nacht. Kurzbefehle wechselt sie zu den Zeiten, die du einstellst.';

  @override
  String get dayNightUseAsDay => 'Als Tag-Hintergrund verwenden';

  @override
  String get dayNightUseAsNight => 'Als Nacht-Hintergrund verwenden';

  @override
  String get dayNightUseVariants => 'Hellste und dunkelste Variante verwenden';

  @override
  String get dayNightDaySetToast => 'Tag-Hintergrund festgelegt.';

  @override
  String get dayNightNightSetToast => 'Nacht-Hintergrund festgelegt.';

  @override
  String get dayNightPairSetToast => 'Tag- und Nacht-Hintergründe festgelegt.';

  @override
  String get dayNightOpenAction => 'Öffnen';

  @override
  String get dayNightDayLabel => 'Tag';

  @override
  String get dayNightNightLabel => 'Nacht';

  @override
  String get dayNightEmptyDay =>
      'Halte einen beliebigen Hintergrund gedrückt und tippe dann auf „Als Tag-Hintergrund verwenden“.';

  @override
  String get dayNightEmptyNight =>
      'Halte einen beliebigen Hintergrund gedrückt und tippe dann auf „Als Nacht-Hintergrund verwenden“.';

  @override
  String get dayNightDayStarts => 'Tag beginnt';

  @override
  String get dayNightNightStarts => 'Nacht beginnt';

  @override
  String dayNightFrom(String time) {
    return 'Ab $time';
  }

  @override
  String dayNightPreviewLabel(String slot, String time) {
    return '$slot-Hintergrund, ab $time';
  }

  @override
  String get dayNightTimesEqual => 'Wähle zwei verschiedene Uhrzeiten.';

  @override
  String get dayNightSwitch => 'Hintergründe zu diesen Zeiten wechseln';

  @override
  String get dayNightNeedsBoth => 'Wähle zuerst einen Tag- und einen Nacht-Hintergrund.';

  @override
  String get dayNightNeedsDownload => 'Lade diesen Hintergrund zuerst in Prism herunter.';

  @override
  String get dayNightOpenWall => 'Hintergrund öffnen';

  @override
  String get dayNightPreparing => 'Beide Hintergründe werden für die Offline-Nutzung gespeichert';

  @override
  String get dayNightPrepareFailed =>
      'Die Hintergründe konnten nicht für die Offline-Nutzung gespeichert werden. Prüfe deine Verbindung.';

  @override
  String get dayNightTryAgain => 'Erneut versuchen';

  @override
  String get dayNightProTitle => 'Tag und Nacht ist eine Prism-Pro-Funktion.';

  @override
  String get dayNightOffEnded => 'Tag und Nacht ist aus, weil dein Prism-Pro-Abo oder Pass abgelaufen ist.';

  @override
  String get dayNightSetUpAction => 'In Kurzbefehle einrichten';

  @override
  String get dayNightGuideTitle => 'Hintergründe mit Kurzbefehle wechseln';

  @override
  String dayNightGuideBody(String dayTime, String nightTime) {
    return 'Erstelle 2 Automationen in Kurzbefehle, eine für $dayTime und eine für $nightTime. Jede setzt den Hintergrund, der zu ihrer Zeit passt.';
  }

  @override
  String get dayNightGuideStepAutomation => 'Tippe in Kurzbefehle auf Automation, dann auf +.';

  @override
  String dayNightGuideStepTime(String time) {
    return 'Tippe auf Tageszeit. Wähle $time und dann Täglich.';
  }

  @override
  String get dayNightGuideStepRun => 'Wähle Sofort ausführen und tippe dann auf Weiter.';

  @override
  String get dayNightGuideStepBlank => 'Tippe auf Neue leere Automation.';

  @override
  String get dayNightGuideStepGet => 'Füge „Prism-Hintergrundbild abrufen“ hinzu. Setze Quelle auf „Tag und Nacht“.';

  @override
  String dayNightGuideStepSet(String screens) {
    return 'Füge „Hintergrundbild festlegen“ hinzu. Tippe auf den Pfeil daneben, wähle $screens und deaktiviere dann Vorschau zeigen.';
  }

  @override
  String get dayNightGuideScreensHome => 'Home-Bildschirm';

  @override
  String get dayNightGuideScreensLock => 'Sperrbildschirm';

  @override
  String get dayNightGuideScreensBoth => 'Sperrbildschirm und Home-Bildschirm';

  @override
  String dayNightGuideStepRepeat(String time) {
    return 'Erstelle auf dieselbe Weise eine zweite Automation für $time.';
  }

  @override
  String get dayNightGuideSunTitle => 'Sonnenaufgang und Sonnenuntergang';

  @override
  String get dayNightGuideSunBody =>
      'Wähle Sonnenaufgang oder Sonnenuntergang statt einer Uhrzeit. Setze bei „Prism-Hintergrundbild abrufen“ „Zeit“ auf „Tag“ für Sonnenaufgang und auf „Nacht“ für Sonnenuntergang.';

  @override
  String get dayNightIntroAndroid =>
      'Wähle ein Hintergrundbild für den Tag und eins für die Nacht. Prism wechselt sie zu den Zeiten, die du einstellst.';

  @override
  String dayNightAroundTime(String time) {
    return 'Gegen $time';
  }

  @override
  String get dayNightAndroidTimingNote => 'Android kann zum Akkusparen einige Minuten später wechseln.';

  @override
  String get dayNightTurnOffAutoRotateTitle => 'Automatischen Wechsel ausschalten?';

  @override
  String get dayNightTurnOffAutoRotateAction => 'Automatischen Wechsel ausschalten';

  @override
  String get dayNightTurnOffDayNightTitle => 'Tag und Nacht ausschalten?';

  @override
  String get dayNightTurnOffDayNightAction => 'Tag und Nacht ausschalten';

  @override
  String get dayNightOneModeAtATime =>
      'Automatischer Wechsel und Tag und Nacht ändern beide dein Hintergrundbild. Es kann immer nur eines davon aktiv sein.';

  @override
  String get tipAction => 'Trinkgeld geben';

  @override
  String get tipMenuItem => 'Trinkgeld senden';

  @override
  String tipTitle(String name) {
    return 'Trinkgeld für $name';
  }

  @override
  String tipMessage(String name) {
    return 'Wähle einen Betrag. $name bekommt alle Coins und sieht deinen Namen.';
  }

  @override
  String get tipAmountsLabel => 'Trinkgeldbetrag';

  @override
  String tipBalance(int balance) {
    String _temp0 = intl.Intl.pluralLogic(balance, locale: localeName, other: '$balance Coins', one: '1 Coin');
    return 'Dein Guthaben: $_temp0';
  }

  @override
  String tipShortBy(int amount) {
    String _temp0 = intl.Intl.pluralLogic(amount, locale: localeName, other: '$amount Coins', one: '1 Coin');
    return 'Dir fehlen $_temp0.';
  }

  @override
  String tipSendButton(int amount) {
    return '$amount Coins als Trinkgeld geben';
  }

  @override
  String get tipEarnCoins => 'Coins verdienen';

  @override
  String get tipThanksTitle => 'Danke für dein Trinkgeld';

  @override
  String tipThanksMessage(String name, int amount) {
    return '$name hat deine $amount Coins erhalten.';
  }

  @override
  String get tipDone => 'Fertig';

  @override
  String get tipNotEnoughCoins => 'Du hast nicht genug Coins für dieses Trinkgeld.';

  @override
  String get tipDailyLimit => 'Du hast heute alle deine Trinkgelder gesendet. Versuch es morgen noch einmal.';

  @override
  String tipPairLimit(String name) {
    return 'Du hast $name heute schon ein Trinkgeld gegeben. Versuch es morgen noch einmal.';
  }

  @override
  String tipCreatorLimit(String name) {
    return '$name kann heute keine weiteren Trinkgelder bekommen. Versuch es morgen noch einmal.';
  }

  @override
  String get tipSenderTooNew => 'Du kannst 7 Tage nach deinem Beitritt zu Prism Trinkgeld senden.';

  @override
  String tipOpensOn(String date) {
    return 'Du kannst 7 Tage nach deinem Beitritt zu Prism Trinkgeld senden. Bei dir ist das am $date.';
  }

  @override
  String get tipSenderIneligible => 'Melde dich mit einem verifizierten Konto an, um Trinkgeld zu senden.';

  @override
  String tipUnavailable(String name) {
    return 'Du kannst $name gerade kein Trinkgeld geben.';
  }

  @override
  String get tipFailed => 'Trinkgeld konnte nicht gesendet werden. Versuch es noch einmal.';

  @override
  String wallTippedBy(int count) {
    return 'Trinkgeld von $count Personen';
  }

  @override
  String get coreCoinTipSent => 'Trinkgeld gesendet';

  @override
  String get coreCoinTipReceived => 'Trinkgeld erhalten';

  @override
  String notifPushTipReceivedTitle(String senderName, String amount, String wallTitle) {
    return '$senderName hat dir $amount Coins für $wallTitle als Trinkgeld gegeben';
  }

  @override
  String notifPushTipReceivedTitleUntitled(String senderName, String amount) {
    return '$senderName hat dir $amount Coins als Trinkgeld gegeben';
  }

  @override
  String get notifPushTipReceivedBody => 'Deine Trinkgelder findest du in deinen Creator-Statistiken.';

  @override
  String notifTipsReceivedTitle(int count) {
    return 'Du hast heute $count Trinkgelder bekommen';
  }

  @override
  String notifTipsReceivedBody(int coins) {
    return 'Insgesamt $coins Coins. Sieh sie dir in deinen Creator-Statistiken an.';
  }

  @override
  String get statsTips => 'Trinkgelder';

  @override
  String statsTipsTotal(int count, int coins) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count Trinkgelder', one: '1 Trinkgeld');
    return '$_temp0, insgesamt $coins Coins';
  }

  @override
  String statsTipsWeek(String date, int count, int coins) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count Trinkgelder', one: '1 Trinkgeld');
    return 'Woche ab $date: $_temp0, $coins Coins';
  }

  @override
  String statsTipsWall(int count, int coins) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count Trinkgelder', one: '1 Trinkgeld');
    return '$_temp0, $coins Coins';
  }

  @override
  String get statsTipsEmpty =>
      'Noch keine Trinkgelder. Fans können dir über deine Wallpapers und dein Profil Trinkgeld geben.';

  @override
  String get creatorsToFollow => 'Kreative zum Folgen';

  @override
  String get accountBrowseCreators => 'Kreative entdecken';

  @override
  String get creatorsSeeAll => 'Alle ansehen';

  @override
  String get creatorsTitle => 'Kreative';

  @override
  String get creatorsFilterAll => 'Alle';

  @override
  String get creatorsEmptyTitle => 'Noch keine Kreative hier';

  @override
  String get creatorsEmptyBody => 'Probiere eine andere Kategorie.';

  @override
  String get creatorsLoadError => 'Kreative konnten nicht geladen werden';

  @override
  String creatorsOpenProfile(String name) {
    return 'Profil von $name öffnen';
  }

  @override
  String creatorsWallBy(String name) {
    return 'Hintergrundbild von $name';
  }

  @override
  String creatorsFollowedByOne(String first) {
    return 'Gefolgt von $first';
  }

  @override
  String creatorsFollowedByTwo(String first, String second) {
    return 'Gefolgt von $first und $second';
  }

  @override
  String creatorsFollowedByMany(String first, String second, int others) {
    String _temp0 = intl.Intl.pluralLogic(
      others,
      locale: localeName,
      other: '$others weiteren, denen du folgst',
      one: '1 weiteren, dem du folgst',
    );
    return 'Gefolgt von $first, $second und $_temp0';
  }

  @override
  String creatorsMoreLike(String name) {
    return 'Mehr wie $name';
  }

  @override
  String get creatorsSimilarSubtitle => 'Kreative mit ähnlichem Stil';

  @override
  String get creatorsShowMeTitle => 'Mich in Kreative zum Folgen anzeigen';

  @override
  String get creatorsShowMeBody => 'Andere können dein Profil und deine besten Hintergrundbilder finden';

  @override
  String get promoRedeemTitle => 'Code einlösen';

  @override
  String get promoRedeemMessage => 'Gib einen Code aus einem Prism-Beitrag oder einem Gewinnspiel ein.';

  @override
  String get promoRedeemMessageIos => 'Gib einen Münzcode aus einem Prism-Beitrag oder einem Gewinnspiel ein.';

  @override
  String get promoCodeFieldLabel => 'Code';

  @override
  String get promoCodeFieldHint => 'Zum Beispiel 7KQ2 MPXR 4D';

  @override
  String get promoPasteCode => 'Code einfügen';

  @override
  String get promoRedeemAction => 'Einlösen';

  @override
  String get promoRedeeming => 'Code wird eingelöst';

  @override
  String get promoDone => 'Fertig';

  @override
  String get promoTryAnother => 'Anderen Code versuchen';

  @override
  String promoSuccessCoins(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$countString Münzen', one: '1 Münze');
    return 'Du hast $_temp0 erhalten';
  }

  @override
  String get promoSuccessCoinsMessage => 'Die Münzen sind jetzt in deinem Guthaben.';

  @override
  String promoSuccessPro(int days) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String daysString = daysNumberFormat.format(days);

    String _temp0 = intl.Intl.pluralLogic(days, locale: localeName, other: '$daysString Tage', one: '1 Tag');
    return 'Du hast $_temp0 Pro erhalten';
  }

  @override
  String promoSuccessProMessage(String date) {
    return 'Dein Pro-Pass läuft jetzt bis $date.';
  }

  @override
  String get promoErrorInvalid => 'Das ist kein Prism-Code. Codes haben 10 oder mehr Buchstaben und Zahlen.';

  @override
  String get promoErrorNotFound => 'Wir finden diesen Code nicht. Prüfe ihn und versuche es erneut.';

  @override
  String get promoErrorDisabled => 'Dieser Code ist deaktiviert.';

  @override
  String get promoErrorExpired => 'Dieser Code ist abgelaufen.';

  @override
  String get promoErrorLimitReached => 'Für diesen Code sind keine Einlösungen mehr übrig.';

  @override
  String get promoErrorAlreadyRedeemed => 'Du hast diesen Code bereits eingelöst.';

  @override
  String get promoErrorAccountTooNew => 'Dein Konto ist zu neu für diesen Code.';

  @override
  String get promoErrorNewUsersOnly => 'Dieser Code ist nur für neue Konten.';

  @override
  String get promoErrorPremiumNotOnIos =>
      'Pro-Codes funktionieren nicht auf dem iPhone oder iPad. Verwende stattdessen einen App-Store-Code.';

  @override
  String get promoErrorAlreadyPremium => 'Du hast bereits Pro, daher wird dieser Code nicht benötigt.';

  @override
  String get promoErrorRateLimited =>
      'Zu viele Versuche von diesem Konto oder Netzwerk. Dein Code kann trotzdem gültig sein. Warte eine Stunde und versuche es dann erneut.';

  @override
  String get promoErrorBusy => 'Gerade lösen sehr viele Leute Codes ein. Versuche es gleich noch einmal.';

  @override
  String get promoErrorSignedOut => 'Melde dich an, um einen Code einzulösen.';

  @override
  String get promoErrorNetwork => 'Prism ist nicht erreichbar. Prüfe deine Verbindung und versuche es erneut.';

  @override
  String get promoErrorUnknown => 'Etwas ist schiefgelaufen. Versuche es erneut.';

  @override
  String get promoSettingsGroup => 'Codes';

  @override
  String get promoSettingsRedeemTitle => 'Prism-Code einlösen';

  @override
  String get promoSettingsRedeemSubtitle => 'Münzen oder Pro-Tage aus unseren Beiträgen und Gewinnspielen';

  @override
  String get promoSettingsRedeemSubtitleIos => 'Münzen aus unseren Beiträgen und Gewinnspielen';

  @override
  String get promoAppStoreCodeTitle => 'App-Store-Code einlösen';

  @override
  String get promoAppStoreCodeSubtitle => 'Pro-Angebotscodes von Apple';

  @override
  String get promoPlayCodeTitle => 'Play-Code einlösen';

  @override
  String get promoPlayCodeSubtitle => 'Pro-Angebotscodes von Google Play';

  @override
  String get promoCodesFootnoteIos => 'Prism-Codes geben Münzen. App-Store-Codes geben Pro.';

  @override
  String get promoCodesFootnoteAndroid => 'Prism-Codes geben Münzen oder Pro-Tage. Play-Codes geben Pro.';

  @override
  String get promoStoreCodeFailed => 'Die Codeseite konnte nicht geöffnet werden. Versuche es erneut.';

  @override
  String get promoRewardsRowTitle => 'Code einlösen';

  @override
  String get promoRewardsRowSubtitle => 'Code aus einem Beitrag oder Gewinnspiel erhalten?';

  @override
  String get promoAdminTitle => 'Promo-Codes';

  @override
  String get promoAdminEntry => 'Promo-Codes';

  @override
  String get promoAdminCreate => 'Code erstellen';

  @override
  String get promoAdminTypeCoins => 'Münzen';

  @override
  String get promoAdminTypePro => 'Pro-Tage';

  @override
  String get promoAdminAmount => 'Betrag';

  @override
  String get promoAdminAmountHelpCoins => '1 bis 1.000 Münzen';

  @override
  String get promoAdminAmountHelpPro => '1 bis 366 Tage. Nur Android.';

  @override
  String get promoAdminMaxRedemptions => 'Max. Einlösungen';

  @override
  String get promoAdminExpiresInDays => 'Läuft ab in (Tagen)';

  @override
  String get promoAdminMinAccountAge => 'Mindestalter des Kontos (Tage)';

  @override
  String get promoAdminNewUsersOnly => 'Nur neue Konten';

  @override
  String get promoAdminNewUsersDays => 'Konto höchstens (Tage alt)';

  @override
  String get promoAdminCustomCode => 'Eigener Code (optional)';

  @override
  String get promoAdminCustomCodeHelp =>
      '10 bis 32 Buchstaben und Zahlen, ohne I, O, 0 oder 1. Leer lassen, um einen zu erstellen.';

  @override
  String get promoAdminLabel => 'Notiz';

  @override
  String promoAdminCreated(String code) {
    return '$code erstellt';
  }

  @override
  String get promoAdminCopied => 'Code kopiert';

  @override
  String get promoAdminCopy => 'Code kopieren';

  @override
  String promoAdminRedemptions(int used, int max) {
    return '$used von $max eingelöst';
  }

  @override
  String promoAdminExpires(String date) {
    return 'Läuft ab $date';
  }

  @override
  String get promoAdminDisabled => 'Aus';

  @override
  String get promoAdminDisable => 'Deaktivieren';

  @override
  String get promoAdminEnable => 'Aktivieren';

  @override
  String get promoAdminEmpty => 'Noch keine Codes.';

  @override
  String get promoAdminLoadFailed => 'Codes konnten nicht geladen werden. Zum erneuten Versuch nach unten ziehen.';

  @override
  String promoAdminCreateFailed(String reason) {
    return 'Der Code konnte nicht erstellt werden: $reason';
  }

  @override
  String get desktopVersionChip => 'Desktop-Version';

  @override
  String get desktopVersionChipSemantic => 'Desktop-Version öffnen';

  @override
  String get desktopVersionSheetTitle => 'Desktop-Version';

  @override
  String desktopVersionSheetBody(int width, int height) {
    return 'Dieselbe Szene, breit für einen Computerbildschirm. $width × $height.';
  }

  @override
  String get desktopVersionPreviewSemantic => 'Desktop-Version auf einem Computerbildschirm';

  @override
  String get desktopVersionSendToComputer => 'An meinen Computer senden';

  @override
  String desktopVersionShareText(String url) {
    return 'Hol dir dieses Hintergrundbild für deinen Computer: $url';
  }

  @override
  String get desktopVersionShareSubject => 'Desktop-Hintergrundbild von Prism';

  @override
  String get desktopVersionSetOnTablet => 'Desktop-Version festlegen';

  @override
  String get desktopUploadAdd => 'Desktop-Version hinzufügen';

  @override
  String get desktopUploadReplace => 'Desktop-Version ersetzen';

  @override
  String get desktopUploadInReview => 'Desktop-Version wird geprüft';

  @override
  String get desktopUploadTitle => 'Desktop-Version hinzufügen';

  @override
  String get desktopUploadReplaceTitle => 'Desktop-Version ersetzen';

  @override
  String get desktopUploadIntro =>
      'Füge eine breite Version dieses Hintergrundbilds für Computer hinzu. Sie ist nach der Prüfung online.';

  @override
  String get desktopUploadReplaceNote => 'Die aktuelle Desktop-Version bleibt online, bis die neue genehmigt ist.';

  @override
  String get desktopUploadRequirements =>
      'Verwende ein Querformatbild im Format 16:10 oder 16:9 mit mindestens 1920 px Breite.';

  @override
  String get desktopUploadPhoneLabel => 'Handy';

  @override
  String get desktopUploadDesktopLabel => 'Desktop';

  @override
  String get desktopUploadPhoneSemantic => 'Hintergrundbild für das Handy';

  @override
  String desktopUploadDesktopSemantic(int width, int height) {
    return 'Desktop-Version, $width × $height';
  }

  @override
  String desktopUploadSize(int width, int height, String ratio) {
    return '$width × $height, $ratio';
  }

  @override
  String get desktopUploadChooseImage => 'Bild auswählen';

  @override
  String get desktopUploadChooseAnother => 'Anderes Bild auswählen';

  @override
  String get desktopUploadSubmit => 'Zur Prüfung einreichen';

  @override
  String get desktopUploadSubmitted => 'Desktop-Version zur Prüfung gesendet';

  @override
  String get desktopUploadErrorPortrait => 'Wähle ein Bild im Querformat. Es muss breiter als hoch sein.';

  @override
  String get desktopUploadErrorAspect =>
      'Wähle ein Bild im Format 16:10 oder 16:9. Schneide es auf deinem Computer zu und versuche es dann erneut.';

  @override
  String desktopUploadErrorTooSmall(int width) {
    return 'Wähle ein Bild mit mindestens 1920 px Breite. Dieses ist $width px breit.';
  }

  @override
  String get desktopUploadErrorUnreadable => 'Dieses Bild kann nicht geöffnet werden. Wähle ein anderes.';

  @override
  String get desktopUploadErrorTooLarge => 'Diese Datei ist zu groß. Wähle ein Bild mit weniger als 15 MB.';

  @override
  String get desktopUploadErrorPending => 'Eine Desktop-Version dieses Hintergrundbilds wird bereits geprüft.';

  @override
  String get desktopUploadErrorNotAllowed =>
      'Du kannst nur deinen eigenen genehmigten Hintergrundbildern eine Desktop-Version hinzufügen.';

  @override
  String get desktopUploadErrorLimit => 'Das tägliche Upload-Limit ist erreicht. Versuche es morgen erneut.';

  @override
  String get desktopUploadErrorFailed => 'Senden nicht möglich. Prüfe deine Verbindung und versuche es erneut.';

  @override
  String get desktopVersionSaveOnTablet => 'Desktop-Version in Fotos speichern';

  @override
  String get desktopVersionUnavailable =>
      'Die Desktop-Version kann gerade nicht geladen werden. Prüfe deine Verbindung und versuche es erneut.';

  @override
  String get layoutTitle => 'Layout';

  @override
  String get layoutRowSubtitle => 'Tabs und Hintergrundbild-Raster';

  @override
  String get layoutTabsHeader => 'Tabs';

  @override
  String get layoutTabsFootnote =>
      'Zum Sortieren ziehen. Mindestens 3 Tabs bleiben in der Leiste. Ausgeblendete Tabs findest du unter Mehr.';

  @override
  String get layoutTabAlwaysShown => 'Immer in der Leiste';

  @override
  String get layoutTabUnderMore => 'Unter Mehr';

  @override
  String layoutShowTab(String tab) {
    return '$tab anzeigen';
  }

  @override
  String layoutReorderTab(String tab) {
    return '$tab neu sortieren';
  }

  @override
  String get layoutMoveUp => 'Nach oben verschieben';

  @override
  String get layoutMoveDown => 'Nach unten verschieben';

  @override
  String get layoutGridHeader => 'Hintergrundbild-Raster';

  @override
  String get layoutDensityCompact => 'Kompakt';

  @override
  String get layoutDensityComfortable => 'Komfortabel';

  @override
  String get layoutDensityLarge => 'Groß';

  @override
  String get layoutGridFootnote =>
      'Gilt für alle Hintergrundbild-Raster. Zum Ändern auf dem Feed der Startseite zoomen.';

  @override
  String get layoutReset => 'Layout zurücksetzen';

  @override
  String get navMore => 'Mehr';

  @override
  String get navMoreEditTabs => 'Tabs bearbeiten';

  @override
  String get layoutControlsHeader => 'Bedienelemente';

  @override
  String get layoutOneHanded => 'Einhandbedienung';

  @override
  String get layoutOneHandedFootnote =>
      'Zeigt dein Profil und deine Benachrichtigungen in der unteren Leiste, in Reichweite deines Daumens.';

  @override
  String get navAccount => 'Profil und Benachrichtigungen';

  @override
  String navUnreadCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count ungelesen', one: '1 ungelesen');
    return '$_temp0';
  }

  @override
  String wrappedTitle(String year) {
    return 'Prism Wrapped $year';
  }

  @override
  String get wrappedIntroHeadline => 'Dein Jahr in Hintergrundbildern';

  @override
  String get wrappedIntroBody => 'Ein paar Karten zu den Hintergrundbildern, die dir dieses Jahr gefallen haben.';

  @override
  String get wrappedSavesLabel => 'Gespeichert';

  @override
  String wrappedSavesBody(int count, String year) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Du hast $year $count Hintergrundbilder gespeichert.',
      one: 'Du hast $year 1 Hintergrundbild gespeichert.',
    );
    return '$_temp0';
  }

  @override
  String get wrappedColoursLabel => 'Deine Farben';

  @override
  String wrappedColoursBody(String first, String second, String third) {
    return '$first, $second und $third kamen in deinen Speicherungen am häufigsten vor.';
  }

  @override
  String get wrappedCreatorLabel => 'Dein beliebtester Creator';

  @override
  String wrappedCreatorBody(int count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Du hast $count Hintergrundbilder von $name gespeichert.',
      one: 'Du hast 1 Hintergrundbild von $name gespeichert.',
    );
    return '$_temp0';
  }

  @override
  String get wrappedStreakLabel => 'Deine längste Serie';

  @override
  String wrappedStreakBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Du warst $count Tage in Folge aktiv.',
      one: 'Du warst 1 Tag in Folge aktiv.',
    );
    return '$_temp0';
  }

  @override
  String wrappedDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count Tage', one: '1 Tag');
    return '$_temp0';
  }

  @override
  String get wrappedAiLabel => 'Mit KI erstellt';

  @override
  String wrappedAiBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Du hast $count KI-Hintergrundbilder erstellt.',
      one: 'Du hast 1 KI-Hintergrundbild erstellt.',
    );
    return '$_temp0';
  }

  @override
  String get wrappedCategoryLabel => 'Deine wichtigste Kategorie';

  @override
  String wrappedCategoryBody(int count, String category) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Du hast $count Hintergrundbilder aus $category gespeichert.',
      one: 'Du hast 1 Hintergrundbild aus $category gespeichert.',
    );
    return '$_temp0';
  }

  @override
  String get wrappedFoldersLabel => 'Ordner';

  @override
  String wrappedFoldersBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Du hast $count Ordner erstellt.',
      one: 'Du hast 1 Ordner erstellt.',
    );
    return '$_temp0';
  }

  @override
  String get wrappedOnScreenLabel => 'Auf deinem Bildschirm';

  @override
  String wrappedOnScreenBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Du hast dieses Hintergrundbild $count Mal gesetzt oder heruntergeladen.',
      one: 'Du hast dieses Hintergrundbild 1 Mal gesetzt oder heruntergeladen.',
    );
    return '$_temp0';
  }

  @override
  String get wrappedChallengesLabel => 'Wöchentliche Herausforderungen';

  @override
  String wrappedChallengesBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Du hast an $count wöchentlichen Herausforderungen teilgenommen.',
      one: 'Du hast an 1 wöchentlichen Herausforderung teilgenommen.',
    );
    return '$_temp0';
  }

  @override
  String get wrappedTipsLabel => 'Trinkgelder';

  @override
  String wrappedTipsBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Du hast $count Trinkgelder an Creator gesendet.',
      one: 'Du hast 1 Trinkgeld an einen Creator gesendet.',
    );
    return '$_temp0';
  }

  @override
  String wrappedSince(String date) {
    return 'Seit $date';
  }

  @override
  String wrappedSummaryHeadline(String year) {
    return 'Dein $year in Prism';
  }

  @override
  String get wrappedShare => 'Teilen';

  @override
  String get wrappedShareCard => 'Diese Karte teilen';

  @override
  String get wrappedPause => 'Pausieren';

  @override
  String get wrappedPlay => 'Abspielen';

  @override
  String get wrappedClose => 'Schließen';

  @override
  String get wrappedNextCard => 'Nächste Karte';

  @override
  String get wrappedPreviousCard => 'Vorherige Karte';

  @override
  String wrappedCardPosition(int index, int count) {
    return 'Karte $index von $count';
  }

  @override
  String wrappedHomeTitle(String year) {
    return 'Dein $year in Prism';
  }

  @override
  String get wrappedHomeSubtitle => 'Dein Jahr in Hintergrundbildern ist bereit.';

  @override
  String get wrappedNotEligible => 'Für dieses Konto gibt es dieses Jahr kein Wrapped.';

  @override
  String get wrappedLoadFailed =>
      'Dein Wrapped konnte nicht geladen werden. Prüfe deine Verbindung und versuche es erneut.';

  @override
  String notifPushWrappedReadyTitle(String year) {
    return 'Dein $year in Prism ist da';
  }

  @override
  String get notifPushWrappedReadyBody =>
      'Sieh dir die Hintergrundbilder an, die du gespeichert hast, deine Farben und deine Creator.';

  @override
  String get trialTimelineTitle => 'So funktioniert deine kostenlose Testphase';

  @override
  String get trialTimelineClose => 'Schließen';

  @override
  String trialTimelinePlanSummary(int days, String price) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String daysString = daysNumberFormat.format(days);

    String _temp0 = intl.Intl.pluralLogic(days, locale: localeName, other: '$daysString Tage', one: '1 Tag');
    return 'Prism Pro jährlich. $_temp0 kostenlos, danach $price pro Jahr.';
  }

  @override
  String get trialTimelineToday => 'Heute';

  @override
  String get trialTimelineTodayBody => 'Du erhältst vollen Zugriff auf Prism Pro. Heute zahlst du nichts.';

  @override
  String trialTimelineDay(int day) {
    final intl.NumberFormat dayNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String dayString = dayNumberFormat.format(day);

    return 'Tag $dayString';
  }

  @override
  String get trialTimelineReminderBody => 'Wir erinnern dich, dass deine Testphase bald endet.';

  @override
  String get trialTimelineNoReminderBody => 'Keine Erinnerung. Du hast sie unten ausgeschaltet.';

  @override
  String trialTimelineChargeBody(String price) {
    return 'Du zahlst $price, sofern du nicht mindestens 24 Stunden vorher kündigst.';
  }

  @override
  String get trialTimelineRemindToggle => 'Erinnere mich 2 Tage vor dem Ende der Testphase';

  @override
  String trialTimelineRenewalTerms(String price, String store) {
    return 'Nach der Testphase verlängert sich Prism Pro jährlich für $price pro Jahr, bis du kündigst. $store belastet dein Konto. Um eine Abbuchung zu vermeiden, kündige mindestens 24 Stunden vor Ende der Testphase oder einer Verlängerung.';
  }

  @override
  String trialTimelineCancelLink(String store) {
    return 'Jederzeit in den Einstellungen von $store kündigen';
  }

  @override
  String get trialTimelineSeeAllPlans => 'Alle Pläne ansehen';

  @override
  String trialTimelineStart(int days) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String daysString = daysNumberFormat.format(days);

    return 'Kostenlose $daysString-Tage-Testphase starten';
  }

  @override
  String get trialTimelineStartFailed => 'Die Testphase konnte nicht gestartet werden. Versuch es erneut.';

  @override
  String trialReminderTitle(String date) {
    return 'Deine kostenlose Testphase endet am $date';
  }

  @override
  String trialReminderBody(String store) {
    return 'Danach zahlst du für Prism Pro jährlich. Um die Abbuchung zu vermeiden, kündige mindestens 24 Stunden vorher in den Einstellungen von $store.';
  }

  @override
  String get notifChannelSubscription => 'Abonnement';

  @override
  String get notifChannelSubscriptionDescription => 'Eine Erinnerung, bevor deine Testphase endet';

  @override
  String premiumTrialEnds(String date) {
    return 'Testphase, endet am $date';
  }

  @override
  String get premiumTrialAutoRenewOff =>
      'Die automatische Verlängerung ist aus. Dir wird nach Ende der Testphase nichts berechnet.';

  @override
  String get editorsChoiceTitle => 'Empfehlungen der Redaktion';

  @override
  String get editorsChoiceRowBody => 'Hintergründe, die unsere Redaktion liebt.';

  @override
  String get editorsChoiceEmptyTitle => 'Noch keine Empfehlungen';

  @override
  String get editorsChoiceEmptyBody => 'Schau bald wieder vorbei, um neue Empfehlungen zu sehen.';

  @override
  String get editorsChoiceLoadError => 'Empfehlungen der Redaktion konnten nicht geladen werden';

  @override
  String get editorsChoiceLabelSemantics => 'Von der Redaktion empfohlen';

  @override
  String get editorsChoicePick => 'Zu Empfehlungen der Redaktion hinzufügen';

  @override
  String get editorsChoiceUnpick => 'Aus Empfehlungen der Redaktion entfernen';

  @override
  String get editorsChoicePicked => 'Zu Empfehlungen der Redaktion hinzugefügt';

  @override
  String get editorsChoiceUnpicked => 'Aus Empfehlungen der Redaktion entfernt';

  @override
  String get editorsChoiceNotEligible =>
      'Nur genehmigte kostenlose Hintergründe mit fertigem Original können empfohlen werden.';

  @override
  String get adminApproveAndPick => 'Genehmigen und empfehlen';

  @override
  String get adminApprovedPickLater =>
      'Genehmigt. Füge ihn zu den Empfehlungen der Redaktion auf seiner Seite hinzu, sobald das Original fertig ist.';

  @override
  String wallCreditBy(String name) {
    return 'Von $name';
  }

  @override
  String wallCreditPhotoBy(String name) {
    return 'Foto von $name';
  }

  @override
  String get wallCreditByHashStudios => 'Von Hash Studios';

  @override
  String get wallCreditPrismExclusive => 'Exklusiv bei Prism';

  @override
  String get wallCreditOnPexels => 'Von Pexels';

  @override
  String get wallCreditOnWallhaven => 'Von Wallhaven';

  @override
  String get wallCreditOpenProfileHint => 'Öffnet das Profil';

  @override
  String get wallCreditOpenSourceHint => 'Öffnet im Browser';

  @override
  String get profileProBadge => 'Pro';

  @override
  String get profileProBadgeSemantics => 'Prism-Pro-Mitglied';

  @override
  String get settingsShowProBadgeTitle => 'Pro-Abzeichen in meinem Profil anzeigen';

  @override
  String get settingsShowProBadgeBody => 'Personen, die dein Profil besuchen, sehen ein Pro-Abzeichen.';

  @override
  String get notifPushEditorsChoiceTitle => 'Dein Hintergrund ist eine Empfehlung der Redaktion';

  @override
  String notifPushEditorsChoiceBody(String wallTitle) {
    return 'Unsere Redaktion hat $wallTitle empfohlen. Alle finden ihn auf der Startseite.';
  }

  @override
  String get notifPushEditorsChoiceBodyUntitled =>
      'Unsere Redaktion hat deinen Hintergrund empfohlen. Alle finden ihn auf der Startseite.';

  @override
  String get coreContentReportComment => 'Kommentar';

  @override
  String get coreContentReportWhyFolder => 'Warum meldest du diesen Ordner?';

  @override
  String get commentsAction => 'Kommentare';

  @override
  String commentsCountLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Kommentare',
      one: '1 Kommentar',
      zero: 'Keine Kommentare',
    );
    return '$_temp0';
  }

  @override
  String get commentsTitle => 'Kommentare';

  @override
  String get commentsEmptyTitle => 'Noch keine Kommentare';

  @override
  String get commentsEmptyBody => 'Sag dem Creator, was dir an diesem Wallpaper gefällt.';

  @override
  String get commentsLoadFailed =>
      'Kommentare konnten nicht geladen werden. Prüfe deine Verbindung und versuch es noch einmal.';

  @override
  String get commentsRetry => 'Erneut versuchen';

  @override
  String get commentComposerHint => 'Kommentar hinzufügen';

  @override
  String get commentSend => 'Senden';

  @override
  String commentCharactersLeft(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Zeichen übrig',
      one: '1 Zeichen übrig',
    );
    return '$_temp0';
  }

  @override
  String commentCharactersOver(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Zeichen zu viel',
      one: '1 Zeichen zu viel',
    );
    return '$_temp0';
  }

  @override
  String get commentSignInToComment => 'Anmelden, um zu kommentieren';

  @override
  String get commentCreatorLabel => 'Ersteller';

  @override
  String get commentAuthorFallback => 'Prism-Nutzer';

  @override
  String get commentOptionsHint => 'Kommentaroptionen anzeigen';

  @override
  String get commentReport => 'Kommentar melden';

  @override
  String commentBlockUser(String name) {
    return '$name blockieren';
  }

  @override
  String get commentDelete => 'Kommentar löschen';

  @override
  String get commentDeleteConfirmTitle => 'Diesen Kommentar löschen?';

  @override
  String get commentDeleteConfirmBody => 'Er wird für alle entfernt. Das kannst du nicht rückgängig machen.';

  @override
  String get commentDeleted => 'Kommentar gelöscht';

  @override
  String get commentDeleteFailed => 'Der Kommentar konnte nicht gelöscht werden. Versuch es noch einmal.';

  @override
  String get commentPostFailed =>
      'Dein Kommentar konnte nicht gesendet werden. Prüfe deine Verbindung und versuch es noch einmal.';

  @override
  String get commentErrorDisabled => 'Kommentare sind gerade pausiert. Versuch es später noch einmal.';

  @override
  String get commentErrorGuest => 'Melde dich mit einem bestätigten Konto an, um zu kommentieren.';

  @override
  String get commentErrorTooNew => 'Du kannst 24 Stunden nach deinem Beitritt zu Prism kommentieren.';

  @override
  String get commentErrorWallUnavailable => 'Dieses Wallpaper ist gerade nicht für Kommentare offen.';

  @override
  String get commentErrorEmpty => 'Schreib einen Kommentar, bevor du ihn sendest.';

  @override
  String get commentErrorTooLong => 'Verwende höchstens 500 Zeichen.';

  @override
  String get commentErrorHiddenCharacters => 'Entferne die versteckten oder Sonderzeichen und sende dann noch einmal.';

  @override
  String get commentErrorBlockedWord => 'Formuliere deinen Kommentar freundlicher und sende ihn dann noch einmal.';

  @override
  String get commentErrorBlocked => 'Du kannst dieses Wallpaper nicht kommentieren.';

  @override
  String get commentErrorTooFast => 'Warte ein paar Sekunden, bevor du den nächsten Kommentar schreibst.';

  @override
  String get commentErrorDailyLimit => 'Du kannst 50 Kommentare am Tag schreiben. Versuch es morgen noch einmal.';

  @override
  String notifPushWallCommentedTitle(String name, String wallTitle) {
    return '$name hat $wallTitle kommentiert';
  }

  @override
  String notifPushWallCommentedTitleUntitled(String name) {
    return '$name hat dein Wallpaper kommentiert';
  }

  @override
  String get adminCommentReport => 'Kommentarmeldung';

  @override
  String get adminKeepComment => 'Kommentar behalten';

  @override
  String get adminCommentKept => 'Meldung verworfen. Der Kommentar ist sichtbar.';

  @override
  String get adminCommentRemoved => 'Kommentar entfernt';

  @override
  String get adminCommentGone => 'Dieser Kommentar ist schon weg.';

  @override
  String get adminContentTypeComment => 'Kommentar';

  @override
  String get livePhotoAction => 'Live-Foto';

  @override
  String get livePhotoActionTooltip => 'Als Live-Foto speichern';

  @override
  String get livePhotoTitle => 'Live-Foto';

  @override
  String get livePhotoBody =>
      'Wähle, wie sich das Hintergrundbild bewegt. Prism speichert ein 3-Sekunden-Live-Foto in Fotos, bereit für deinen Sperrbildschirm.';

  @override
  String get livePhotoStyleGroup => 'Bewegungsstil';

  @override
  String livePhotoPreview(String style) {
    return 'Vorschau: $style';
  }

  @override
  String livePhotoStyleLocked(String style) {
    return '$style, Pro-Stil';
  }

  @override
  String get livePhotoSave => 'Live-Foto speichern';

  @override
  String get livePhotoRendering => 'Dein Live-Foto wird erstellt';

  @override
  String livePhotoProgress(String percent) {
    return '$percent fertig';
  }

  @override
  String get livePhotoSaving => 'Wird in Fotos gespeichert';

  @override
  String get livePhotoCancelling => 'Wird gestoppt';

  @override
  String get livePhotoRefusedTitle => 'Prism kann nicht in Fotos speichern';

  @override
  String get livePhotoRefusedBody =>
      'Um ein Live-Foto zu speichern, erlaube Prism, Fotos hinzuzufügen. Tippe in den Einstellungen auf Fotos und dann auf „Nur Fotos hinzufügen“.';

  @override
  String get livePhotoRestrictedBody =>
      'Der Zugriff auf Fotos ist auf diesem iPhone gesperrt, zum Beispiel durch die Bildschirmzeit. Prüfe die Einstellungen oder frag die Person, die dieses iPhone verwaltet.';

  @override
  String get livePhotoNotNow => 'Nicht jetzt';

  @override
  String get livePhotoFailedTitle => 'Live-Foto kann nicht erstellt werden';

  @override
  String get livePhotoFailedSource =>
      'Dieses Hintergrundbild kann nicht geladen werden. Prüfe deine Verbindung und versuch es noch einmal.';

  @override
  String get livePhotoFailedTimeout =>
      'Das hat zu lange gedauert. Versuch es noch einmal oder wähle einen anderen Stil.';

  @override
  String get livePhotoFailedSave => 'Fotos hat das Live-Foto nicht gespeichert. Versuch es noch einmal.';

  @override
  String get livePhotoFailedGeneric => 'Das Live-Foto kann nicht erstellt werden. Versuch es noch einmal.';

  @override
  String get livePhotoTryAgain => 'Erneut versuchen';

  @override
  String get livePhotoGuideTitle => 'Als Sperrbildschirm festlegen';

  @override
  String get livePhotoGuideBody =>
      'Dein Live-Foto ist in Fotos. iOS erlaubt Apps nicht, dein Hintergrundbild zu ändern, also geh dort weiter:';

  @override
  String get livePhotoGuideStep1 => 'Öffne Fotos. Das neue Foto hat ein LIVE-Symbol.';

  @override
  String get livePhotoGuideStep2 => 'Tippe auf „Teilen“ und dann auf „Als Hintergrundbild verwenden“.';

  @override
  String get livePhotoGuideStep3 =>
      'Stelle sicher, dass die Taste „Live-Foto“ unten eingeschaltet ist, und tippe dann auf „Hinzufügen“.';

  @override
  String get livePhotoGuideNotesTitle => 'Gut zu wissen';

  @override
  String get livePhotoGuideNoteWake =>
      'Die Bewegung läuft auf dem Sperrbildschirm, wenn du dein iPhone aufweckst. Der Home-Bildschirm zeigt das Standbild.';

  @override
  String get livePhotoGuideNoteLowPower => 'Der Energiesparmodus schaltet die Bewegung auf dem Sperrbildschirm aus.';

  @override
  String get livePhotoGuideNoteNotAvailable =>
      'Wenn iOS „Bewegung nicht verfügbar“ meldet, nutze es als Standbild-Hintergrundbild oder probiere einen anderen Stil.';

  @override
  String get livePhotoGuideNoteVersion => 'Die Bewegung auf dem Sperrbildschirm braucht iOS 17 oder neuer.';

  @override
  String get watchSetCropPreset => 'Uhr';

  @override
  String get watchSetRowTitle => 'Watch-Set';

  @override
  String get watchSetRowSubtitle => 'Telefon und Uhr, einmal speichern';

  @override
  String get watchSetRowSubtitleDesktop => 'Telefon, Uhr und Desktop, einmal speichern';

  @override
  String get watchSetSheetTitle => 'Watch-Set';

  @override
  String get watchSetSheetMessage =>
      'Speichere dieses Hintergrundbild für dein Telefon und einen Zuschnitt, der auf deine Uhr passt.';

  @override
  String get watchSetSheetMessageDesktop =>
      'Speichere dieses Hintergrundbild für dein Telefon, einen Zuschnitt für deine Uhr und die Desktop-Version.';

  @override
  String get watchSetItemPhone => 'Telefon';

  @override
  String get watchSetItemWatch => 'Uhr';

  @override
  String get watchSetItemDesktop => 'Desktop';

  @override
  String get watchSetItemFullSize => 'Volle Größe';

  @override
  String get watchSetPhonePreviewSemantic => 'Vorschau des Telefon-Hintergrundbilds';

  @override
  String watchSetWatchPreviewSemantic(String watch) {
    return 'Vorschau des Uhrbilds für $watch';
  }

  @override
  String get watchSetDesktopPreviewSemantic => 'Vorschau der Desktop-Version';

  @override
  String get watchSetSave => 'Set speichern';

  @override
  String get watchSetAdjustCrop => 'Uhr-Zuschnitt anpassen';

  @override
  String get watchSetChangeWatch => 'Uhr ändern';

  @override
  String get watchSetHowTo => 'So nutzt du es auf deiner Uhr';

  @override
  String get watchSetSaved => 'Watch-Set gespeichert';

  @override
  String get watchSetDesktopNotSaved =>
      'Bilder für Telefon und Uhr gespeichert. Die Desktop-Version wurde nicht gespeichert. Versuche es in ein paar Minuten noch einmal.';

  @override
  String get watchSetPreviewFailed =>
      'Das Hintergrundbild konnte nicht geladen werden. Prüfe deine Verbindung und versuche es noch einmal.';

  @override
  String get watchSetPickerTitle => 'Welche Uhr hast du?';

  @override
  String get watchSetPickerMessage =>
      'Prism speichert das Uhrbild in der Größe deines Bildschirms. Du kannst es später ändern.';

  @override
  String get watchSetPlatformApple => 'Apple Watch';

  @override
  String get watchSetPlatformWearOs => 'Wear OS';

  @override
  String get watchSetPickerHintApple =>
      'Um dein Modell zu finden, öffne die Watch-App auf deinem iPhone, tippe auf Allgemein und dann auf Info.';

  @override
  String get watchSetPickerHintWearOs =>
      'Um dein Modell zu finden, öffne Einstellungen auf deiner Uhr, tippe auf System und dann auf Info.';

  @override
  String get watchFormatApple40 => 'Series 4 bis 6 und SE, 40 mm';

  @override
  String get watchFormatApple44 => 'Series 4 bis 6 und SE, 44 mm';

  @override
  String get watchFormatApple41 => 'Series 7 bis 9, 41 mm';

  @override
  String get watchFormatApple45 => 'Series 7 bis 9, 45 mm';

  @override
  String get watchFormatApple42 => 'Series 10 bis 12, 42 mm';

  @override
  String get watchFormatApple46 => 'Series 10 bis 12, 46 mm';

  @override
  String get watchFormatAppleUltra => 'Ultra und Ultra 2';

  @override
  String get watchFormatAppleUltra3 => 'Ultra 3 und Ultra 4';

  @override
  String get watchFormatPixelWatch => 'Pixel Watch';

  @override
  String get watchFormatGalaxySmall => 'Galaxy Watch, 40 mm oder Classic';

  @override
  String get watchFormatGalaxyLarge => 'Galaxy Watch, 44 mm oder Ultra';

  @override
  String get watchCropTitle => 'Uhr-Zuschnitt';

  @override
  String get watchCropHint =>
      'Ziehe, um den Rahmen zu verschieben. Ziehe eine Ecke, um die Größe zu ändern, oder ziehe mit zwei Fingern zusammen.';

  @override
  String get watchCropReset => 'Zurücksetzen';

  @override
  String get watchCropDone => 'Diesen Zuschnitt verwenden';

  @override
  String get watchGuideTitle => 'So kommt es auf deine Uhr';

  @override
  String get watchGuideBodyIos =>
      'Das Set findest du in Fotos unter Zuletzt. Erstelle aus dem Uhrbild ein Fotos-Zifferblatt.';

  @override
  String get watchGuideBodyAndroid =>
      'Das Set findest du in der Galerie unter Bilder, Prism, Downloads. Füge das Uhrbild einem Foto-Zifferblatt hinzu.';

  @override
  String get watchGuideShare => 'Uhrbild teilen';

  @override
  String get watchGuideIosStep1 => 'Öffne Fotos und tippe auf das Uhrbild.';

  @override
  String get watchGuideIosStep2 => 'Tippe auf Teilen, wische nach oben und tippe dann auf Zifferblatt erstellen.';

  @override
  String get watchGuideIosStep3 => 'Tippe auf Fotos-Zifferblatt und dann auf Hinzufügen.';

  @override
  String get watchGuideIosAlternative =>
      'Du kannst auch die Watch-App auf deinem iPhone öffnen. Tippe auf Zifferblattgalerie, dann auf Fotos und dann auf Fotos auswählen.';

  @override
  String get watchGuidePixelTitle => 'Pixel Watch';

  @override
  String get watchGuidePixelStep1 => 'Öffne die Pixel Watch-App. Tippe auf Zifferblätter und dann auf Neu hinzufügen.';

  @override
  String get watchGuidePixelStep2 => 'Tippe auf Fotos und wähle dann das Uhrbild in Google Photos aus.';

  @override
  String get watchGuidePixelStep3 => 'Tippe auf Hinzufügen und dann auf Speichern.';

  @override
  String get watchGuideGalaxyTitle => 'Galaxy Watch';

  @override
  String get watchGuideGalaxyStep1 => 'Öffne die App Galaxy Wearable und tippe auf Zifferblätter.';

  @override
  String get watchGuideGalaxyStep2 => 'Tippe auf My Photo+ und dann auf Anpassen.';

  @override
  String get watchGuideGalaxyStep3 => 'Wähle das Uhrbild aus der Galerie und tippe dann auf Speichern.';

  @override
  String get watchGuideNotesTitle => 'Was Prism nicht kann';

  @override
  String get watchGuideNoteNoTransfer =>
      'Prism kann das Bild nicht auf deine Uhr übertragen. Das macht die App deiner Uhr.';

  @override
  String get watchGuideNoteShareSheet =>
      'Zifferblatt erstellen gibt es nur in der App Fotos. Prism kann es nicht in sein eigenes Teilen-Menü aufnehmen.';

  @override
  String get watchGuideNoteAlbum =>
      'Prism speichert unter Zuletzt, nicht in einem Prism-Album. Ein Album braucht vollen Zugriff auf deine Fotos, und Prism fragt nur nach dem Hinzufügen von Fotos.';

  @override
  String get watchGuideNoteLayout =>
      'Jedes Zifferblatt hat eine eigene Uhr und ein eigenes Layout, daher kann es einen Teil des Bildes verdecken.';

  @override
  String get watchGuideNoteGooglePhotos =>
      'Pixel Watch liest Google Photos. Wenn das Bild nicht erscheint, sichere es zuerst in Google Photos.';

  @override
  String get searchByPhoto => 'Mit Foto suchen';

  @override
  String get searchPhotoPrivacy =>
      'Prism liest die Farben des Fotos auf deinem Handy. Um zu erkennen, was auf dem Foto ist, wird eine kleine Kopie an Google Cloud Vision geschickt. Sie wird nicht gespeichert.';

  @override
  String get searchPhotoChoose => 'Foto auswählen';

  @override
  String get searchPhotoChipLabel => 'Dein Foto';

  @override
  String get searchPhotoClear => 'Entfernen';

  @override
  String get searchPhotoClearTooltip => 'Foto entfernen';

  @override
  String searchPhotoMatchesFor(String labels) {
    return 'Treffer für $labels';
  }

  @override
  String get searchPhotoColourMatches => 'Treffer nach Farbe';

  @override
  String searchPhotoMainColours(String colours) {
    return 'Hauptfarben: $colours';
  }

  @override
  String get searchPhotoSentNote =>
      'Eine kleine Kopie wurde an Google Cloud Vision geschickt, um zu erkennen, was drauf ist. Sie wird nicht gespeichert.';

  @override
  String get searchPhotoGuestNote => 'Nur Farbtreffer. Melde dich an, damit auch passende Motive gefunden werden.';

  @override
  String searchPhotoCappedNote(int count) {
    return 'Du hast die $count Fotosuchen von heute genutzt. Bis morgen nur nach Farbe suchen.';
  }

  @override
  String get searchPhotoUnavailableNote =>
      'Was auf dem Foto zu sehen ist, konnte nicht erkannt werden. Nur Farbtreffer.';

  @override
  String get searchPhotoNoMatches => 'Keine Hintergrundbilder passen zu diesem Foto';

  @override
  String get searchPhotoNoMatchesBody => 'Versuch es mit einem Foto mit kräftigeren Farben.';

  @override
  String get searchPhotoChooseAnother => 'Anderes Foto auswählen';

  @override
  String get searchPhotoCouldNotOpen => 'Dieses Foto konnte nicht geöffnet werden. Versuch ein anderes.';

  @override
  String get searchMoreWallpapers => 'Weitere Hintergrundbilder';

  @override
  String get wallpaperPreviewNoEvents => 'Heute keine Termine';

  @override
  String accountFollowersLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: 'Follower', one: 'Follower');
    return '$_temp0';
  }

  @override
  String profileBadgeCount(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Abzeichen',
      one: '1 Abzeichen',
    );
    return '$_temp0';
  }

  @override
  String get economyLeaderboardTopThisWeek => 'Top dieser Woche';

  @override
  String get foldersSaveAll => 'Alle speichern';

  @override
  String get foldersSaveAllTitle => 'Alle Hintergrundbilder speichern';

  @override
  String get foldersSaveAllChecking => 'Hintergrundbilder werden geprüft…';

  @override
  String get foldersSaveAllPlanFailed => 'Die Hintergrundbilder konnten nicht geprüft werden. Versuche es erneut.';

  @override
  String get foldersSaveAllBusy =>
      'Ein anderer Ordner wird gerade gespeichert. Versuche es erneut, wenn er fertig ist.';

  @override
  String foldersSaveAllRowFree(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Hintergrundbilder sind kostenlos',
      one: '1 Hintergrundbild ist kostenlos',
    );
    return '$_temp0';
  }

  @override
  String foldersSaveAllRowCoins(int count, int price) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);
    final intl.NumberFormat priceNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String priceString = priceNumberFormat.format(price);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Hintergrundbilder kosten je $priceString Münzen',
      one: '1 Hintergrundbild kostet $priceString Münzen',
    );
    return '$_temp0';
  }

  @override
  String foldersSaveAllRowPro(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Hintergrundbilder brauchen Pro',
      one: '1 Hintergrundbild braucht Pro',
    );
    return '$_temp0';
  }

  @override
  String foldersSaveAllRowSaved(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Hintergrundbilder sind bereits in Downloads',
      one: '1 Hintergrundbild ist bereits in Downloads',
    );
    return '$_temp0';
  }

  @override
  String foldersSaveAllRowBlocked(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Hintergrundbilder können nicht gespeichert werden',
      one: '1 Hintergrundbild kann nicht gespeichert werden',
    );
    return '$_temp0';
  }

  @override
  String foldersSaveAllAffordable(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Deine Münzen reichen für $countString kostenpflichtige Hintergrundbilder.',
      one: 'Deine Münzen reichen für 1 kostenpflichtiges Hintergrundbild.',
      zero: 'Du hast nicht genug Münzen für ein kostenpflichtiges Hintergrundbild.',
    );
    return '$_temp0';
  }

  @override
  String foldersSaveAllPhotosAlbum(String name) {
    return 'Sie landen im Album „$name“ in Fotos und in Downloads.';
  }

  @override
  String foldersSaveAllGalleryAlbum(String name) {
    return 'Sie landen in Pictures/Prism/$name in deiner Galerie und in Downloads.';
  }

  @override
  String get foldersSaveAllLeaveNote =>
      'Du kannst diese Seite verlassen, während gespeichert wird. Wenn du Prism schließt, tippe erneut auf Alle speichern, um den Vorgang abzuschließen.';

  @override
  String get foldersSaveAllNothing => 'In diesem Ordner gibt es nichts Neues zum Speichern.';

  @override
  String foldersSaveAllFreeButton(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Die $countString kostenlosen Hintergrundbilder speichern',
      one: 'Das kostenlose Hintergrundbild speichern',
    );
    return '$_temp0';
  }

  @override
  String foldersSaveAllPaidButton(int coins) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    String _temp0 = intl.Intl.pluralLogic(
      coins,
      locale: localeName,
      other: 'Alles speichern, was ich kann ($coinsString Münzen)',
      one: 'Alles speichern, was ich kann (1 Münze)',
    );
    return '$_temp0';
  }

  @override
  String foldersSaveAllCountButton(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Hintergrundbilder speichern',
      one: '1 Hintergrundbild speichern',
    );
    return '$_temp0';
  }

  @override
  String foldersSaveAllProgress(int done, int total) {
    final intl.NumberFormat doneNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String doneString = doneNumberFormat.format(done);
    final intl.NumberFormat totalNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return '$doneString von $totalString werden gespeichert';
  }

  @override
  String foldersSaveAllProgressSemantics(int total, int done) {
    final intl.NumberFormat totalNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);
    final intl.NumberFormat doneNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String doneString = doneNumberFormat.format(done);

    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$doneString von $totalString Hintergrundbildern werden gespeichert',
      one: '$doneString von 1 Hintergrundbild wird gespeichert',
    );
    return '$_temp0';
  }

  @override
  String get foldersSaveAllStopping => 'Wird beendet…';

  @override
  String get foldersSaveAllCancel => 'Abbrechen';

  @override
  String get foldersSaveAllCancelHint =>
      'Stoppt die Hintergrundbilder, die noch nicht begonnen haben. Sie kosten nichts.';

  @override
  String foldersSaveAllSavedTitle(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Hintergrundbilder gespeichert',
      one: '1 Hintergrundbild gespeichert',
      zero: 'Keine Hintergrundbilder gespeichert',
    );
    return '$_temp0';
  }

  @override
  String foldersSaveAllStoppedTitle(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Beendet. $countString Hintergrundbilder gespeichert',
      one: 'Beendet. 1 Hintergrundbild gespeichert',
      zero: 'Beendet. Keine Hintergrundbilder gespeichert',
    );
    return '$_temp0';
  }

  @override
  String foldersSaveAllSkipped(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString bereits in Downloads',
      one: '1 bereits in Downloads',
    );
    return '$_temp0';
  }

  @override
  String foldersSaveAllFailed(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString fehlgeschlagen',
      one: '1 fehlgeschlagen',
    );
    return '$_temp0';
  }

  @override
  String foldersSaveAllNotStarted(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString nicht gestartet',
      one: '1 nicht gestartet',
    );
    return '$_temp0';
  }

  @override
  String get foldersSaveAllRetry => 'Fehlgeschlagene wiederholen';

  @override
  String get foldersSaveAllDone => 'Fertig';

  @override
  String foldersSaveAllToast(int count, String name) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Hintergrundbilder aus $name gespeichert.',
      one: '1 Hintergrundbild aus $name gespeichert.',
      zero: 'Keine Hintergrundbilder aus $name gespeichert.',
    );
    return '$_temp0';
  }

  @override
  String foldersSaveAllToastFailed(int failed, int saved, String name) {
    final intl.NumberFormat failedNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String failedString = failedNumberFormat.format(failed);
    final intl.NumberFormat savedNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String savedString = savedNumberFormat.format(saved);

    String _temp0 = intl.Intl.pluralLogic(
      failed,
      locale: localeName,
      other:
          '$savedString aus $name gespeichert. $failedString fehlgeschlagen. Öffne den Ordner, um es erneut zu versuchen.',
      one: '$savedString aus $name gespeichert. 1 fehlgeschlagen. Öffne den Ordner, um es erneut zu versuchen.',
    );
    return '$_temp0';
  }

  @override
  String get foldersInvite => 'Einladen';

  @override
  String foldersInviteShareText(String name, String link) {
    return 'Füge mit mir Hintergrundbilder in $name auf Prism hinzu: $link';
  }

  @override
  String foldersInvitePreviewTitle(String name) {
    return '$name auf Prism beitreten';
  }

  @override
  String get foldersInvitePreviewDescription =>
      'Hintergrundbilder in diesem Ordner gemeinsam hinzufügen und entfernen.';

  @override
  String get foldersInviteFailed => 'Der Einladungslink konnte nicht erstellt werden. Versuche es erneut.';

  @override
  String get foldersInviteFull => 'Dieser Ordner ist voll. Entferne jemanden, um weitere Personen einzuladen.';

  @override
  String get foldersInviteLimit => 'Du hast heute zu viele Einladungen verschickt. Versuche es morgen erneut.';

  @override
  String get foldersPeople => 'Personen';

  @override
  String foldersPeopleHintOwner(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Lade bis zu $countString Personen ein, damit sie Hintergrundbilder hinzufügen und entfernen können. Nur du kannst diesen Ordner umbenennen, teilen oder löschen.';
  }

  @override
  String get foldersPeopleHintEditor =>
      'Du kannst Hintergrundbilder hinzufügen und entfernen. Nur der Besitzer kann diesen Ordner umbenennen, teilen oder löschen.';

  @override
  String foldersPeopleCount(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$countString Personen', one: '1 Person');
    return '$_temp0';
  }

  @override
  String foldersPeopleButtonLabel(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Personen in diesem Ordner. Personen anzeigen',
      one: '1 Person in diesem Ordner. Personen anzeigen',
    );
    return '$_temp0';
  }

  @override
  String get foldersRoleOwner => 'Besitzer';

  @override
  String get foldersRoleEditor => 'Kann hinzufügen und entfernen';

  @override
  String foldersPersonYou(String name) {
    return '$name (du)';
  }

  @override
  String get foldersUnknownPerson => 'Prism-Nutzer';

  @override
  String get foldersRemovePerson => 'Entfernen';

  @override
  String foldersRemovePersonTitle(String name) {
    return '$name entfernen?';
  }

  @override
  String get foldersRemovePersonMessage =>
      'Diese Person kann hier keine Hintergrundbilder mehr hinzufügen oder entfernen. Die Hintergrundbilder, die sie hinzugefügt hat, bleiben.';

  @override
  String get foldersRemovePersonConfirm => 'Person entfernen';

  @override
  String foldersPersonRemoved(String name) {
    return '$name wurde entfernt.';
  }

  @override
  String get foldersLeave => 'Ordner verlassen';

  @override
  String foldersLeaveTitle(String name) {
    return '$name verlassen?';
  }

  @override
  String get foldersLeaveMessage =>
      'Du kannst hier keine Hintergrundbilder mehr hinzufügen oder entfernen. Die Hintergrundbilder, die du hinzugefügt hast, bleiben.';

  @override
  String get foldersLeft => 'Du hast den Ordner verlassen.';

  @override
  String get foldersPeopleFailed =>
      'Die Personen in diesem Ordner konnten nicht aktualisiert werden. Versuche es erneut.';

  @override
  String get foldersSharedWithYou => 'Mit dir geteilt';

  @override
  String get foldersSharedLabel => 'Geteilt';

  @override
  String foldersAddedBy(String name) {
    return 'Hinzugefügt von $name';
  }

  @override
  String get foldersAddedByYou => 'Von dir hinzugefügt';

  @override
  String get foldersRemoveFromFolder => 'Aus Ordner entfernen';

  @override
  String get foldersDeleteSharedMessage =>
      'Die Personen, die du eingeladen hast, verlieren ihn auch. Hintergrundbilder in deinen Favoriten bleiben dort.';

  @override
  String get foldersJoinTitle => 'Ordner-Einladung';

  @override
  String foldersJoinHeadline(String name) {
    return '$name beitreten';
  }

  @override
  String foldersJoinInvitedBy(String name) {
    return '$name hat dich eingeladen, in diesem Ordner Hintergrundbilder hinzuzufügen und zu entfernen.';
  }

  @override
  String get foldersJoin => 'Ordner beitreten';

  @override
  String get foldersJoinSignIn => 'Anmelden, um beizutreten';

  @override
  String get foldersJoinOpen => 'Ordner öffnen';

  @override
  String get foldersJoinAlreadyIn => 'Du bist bereits in diesem Ordner.';

  @override
  String foldersJoined(String name) {
    return 'Du bist $name beigetreten.';
  }

  @override
  String get foldersJoinFailed => 'Du konntest diesem Ordner nicht beitreten. Versuche es erneut.';

  @override
  String get foldersJoinLoadFailed => 'Diese Einladung konnte nicht geladen werden.';

  @override
  String get foldersJoinExpiredTitle => 'Diese Einladung ist abgelaufen';

  @override
  String get foldersJoinExpiredBody => 'Einladungen sind 7 Tage gültig. Bitte den Besitzer um einen neuen Link.';

  @override
  String get foldersJoinUsedTitle => 'Diese Einladung wurde bereits verwendet';

  @override
  String get foldersJoinUsedBody => 'Jede Einladung funktioniert nur einmal. Bitte den Besitzer um einen neuen Link.';

  @override
  String get foldersJoinFullTitle => 'Dieser Ordner ist voll';

  @override
  String get foldersJoinFullBody => 'Bitte den Besitzer, jemanden zu entfernen. Öffne dann den Link erneut.';

  @override
  String get foldersJoinUnavailableTitle => 'Diese Einladung ist nicht verfügbar';

  @override
  String get foldersJoinUnavailableBody => 'Der Ordner wurde vielleicht gelöscht, oder du kannst ihm nicht beitreten.';

  @override
  String get foldersMakePrivateMessageShared =>
      'Nur du und die Personen, die du eingeladen hast, sehen ihn. Sein Link funktioniert nicht mehr und seine Follower verlieren ihn.';

  @override
  String get gestureHintHoldToSave => 'Gedrückt halten zum Speichern';

  @override
  String get gestureHintSwipeForSimilar => 'Nach oben wischen für ähnliche Wallpaper';

  @override
  String get foldersSectionAdd => 'Abschnitt hinzufügen';

  @override
  String get foldersSectionNewTitle => 'Neuer Abschnitt';

  @override
  String get foldersSectionNameHint => 'Zum Beispiel Sperrbildschirm';

  @override
  String get foldersSectionRenameTitle => 'Abschnitt umbenennen';

  @override
  String get foldersSectionDelete => 'Abschnitt löschen';

  @override
  String foldersSectionDeleteTitle(String name) {
    return '$name löschen?';
  }

  @override
  String foldersSectionDeleteMessage(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Seine $count Hintergrundbilder werden nach „Nicht sortiert“ verschoben.',
      one: 'Sein Hintergrundbild wird nach „Nicht sortiert“ verschoben.',
      zero: 'Der Abschnitt ist leer.',
    );
    return '$_temp0';
  }

  @override
  String get foldersSectionUnsorted => 'Nicht sortiert';

  @override
  String get foldersSectionReorder => 'Abschnitte neu anordnen';

  @override
  String foldersSectionDragHandle(String name) {
    return 'Ziehen, um $name zu verschieben';
  }

  @override
  String foldersSectionWallCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Hintergrundbilder',
      one: '1 Hintergrundbild',
      zero: 'Keine Hintergrundbilder',
    );
    return '$_temp0';
  }

  @override
  String foldersSectionHeaderLabel(String name, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Hintergrundbilder',
      one: '1 Hintergrundbild',
      zero: 'keine Hintergrundbilder',
    );
    return '$name, $_temp0';
  }

  @override
  String foldersSectionJumpTo(String name, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Hintergrundbilder',
      one: '1 Hintergrundbild',
      zero: 'keine Hintergrundbilder',
    );
    return 'Zu $name gehen, $_temp0';
  }

  @override
  String foldersSectionOptions(String name) {
    return 'Weitere Optionen für $name';
  }

  @override
  String get foldersSectionSaveAll => 'Abschnitt speichern';

  @override
  String get foldersSectionMoveTo => 'In Abschnitt verschieben';

  @override
  String get foldersSectionMoveTitle => 'Verschieben nach';

  @override
  String foldersSectionMoved(int count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Hintergrundbilder nach $name verschoben.',
      one: '1 Hintergrundbild nach $name verschoben.',
    );
    return '$_temp0';
  }

  @override
  String get foldersSectionSelect => 'Hintergrundbilder auswählen';

  @override
  String foldersSectionSelected(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ausgewählt',
      one: '1 ausgewählt',
      zero: 'Tippe auf Hintergrundbilder, um sie auszuwählen',
    );
    return '$_temp0';
  }

  @override
  String foldersSectionsFull(int max) {
    return 'Ein Ordner kann bis zu $max Abschnitte haben.';
  }

  @override
  String get foldersSectionEmpty => 'Noch keine Hintergrundbilder.';

  @override
  String get foldersSectionEmptyHint =>
      'Ziehe Hintergrundbilder auf den Namen des Abschnitts oder nutze „In Abschnitt verschieben“.';

  @override
  String get foldersSectionSuggest => 'Abschnitte vorschlagen';

  @override
  String get foldersSuggestTitle => 'Vorgeschlagene Abschnitte';

  @override
  String get foldersSuggestBody => 'Gruppen deiner nicht sortierten Hintergrundbilder. Behalte die, die du willst.';

  @override
  String get foldersSuggestByMood => 'Stimmung';

  @override
  String get foldersSuggestByCategory => 'Kategorie';

  @override
  String get foldersSuggestByColour => 'Farbe';

  @override
  String foldersSuggestJoins(String count) {
    return '$count. Kommt in deinen Abschnitt mit diesem Namen.';
  }

  @override
  String foldersSuggestAdd(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Abschnitte hinzufügen',
      one: '1 Abschnitt hinzufügen',
      zero: 'Abschnitte hinzufügen',
    );
    return '$_temp0';
  }

  @override
  String foldersSuggestSort(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Hintergrundbilder sortieren',
      one: '1 Hintergrundbild sortieren',
    );
    return '$_temp0';
  }

  @override
  String foldersSuggestSorted(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Hintergrundbilder sortiert.',
      one: '1 Hintergrundbild sortiert.',
    );
    return '$_temp0';
  }

  @override
  String get foldersSuggestEmptyTitle => 'Keine Gruppen zum Vorschlagen';

  @override
  String get foldersSuggestEmptyBody =>
      'Eine Gruppe braucht 2 oder mehr Prism-Hintergrundbilder in „Nicht sortiert“ mit derselben Stimmung, Kategorie oder Farbe.';

  @override
  String get foldersSuggestError => 'Vorschläge konnten nicht geladen werden';

  @override
  String get photoWallEntryTitle => 'Aus deinem Foto';

  @override
  String get photoWallEntrySubtitle => 'Passe ein Foto an deinen Bildschirm an oder gestalte es um';

  @override
  String get photoWallPickPhoto => 'Foto auswählen';

  @override
  String get photoWallPickAnother => 'Ein anderes Foto auswählen';

  @override
  String get photoWallPrivacyNote =>
      'Dein Foto wird nur für diesen Auftrag an unseren KI-Anbieter fal.ai und an Google Cloud Vision gesendet. Prism speichert das fertige Hintergrundbild, nicht dein Foto, und bittet fal.ai, das Foto nach dem Auftrag zu löschen.';

  @override
  String get photoWallTargetLabel => 'Erstellen für';

  @override
  String get photoWallTargetPhone => 'Handy';

  @override
  String get photoWallTargetDesktop => 'Desktop-Version';

  @override
  String get photoWallPlanExtend => 'Auf deinen Bildschirm erweitern';

  @override
  String get photoWallPlanExtendDesktop => 'Auf einen Desktop-Bildschirm erweitern';

  @override
  String get photoWallPlanExtendDetail => 'KI ergänzt die fehlenden Ränder um dein Foto.';

  @override
  String get photoWallPlanUpscale => 'Hochskalieren';

  @override
  String get photoWallPlanUpscaleDetail => 'KI ergänzt Details, damit das Foto auf deinem Bildschirm scharf bleibt.';

  @override
  String get photoWallPlanFits => 'Dieses Foto passt bereits auf deinen Bildschirm';

  @override
  String get photoWallPlanFitsDesktop => 'Dieses Foto passt bereits auf einen Desktop-Bildschirm';

  @override
  String get photoWallPlanFitsDetail => 'Form und Größe passen. Wähle ein anderes Foto oder ändere das Ziel.';

  @override
  String photoWallRunExtend(int coins) {
    String _temp0 = intl.Intl.pluralLogic(
      coins,
      locale: localeName,
      other: 'Erweitern · $coins Coins',
      one: 'Erweitern · 1 Coin',
    );
    return '$_temp0';
  }

  @override
  String photoWallRunUpscale(int coins) {
    String _temp0 = intl.Intl.pluralLogic(
      coins,
      locale: localeName,
      other: 'Hochskalieren · $coins Coins',
      one: 'Hochskalieren · 1 Coin',
    );
    return '$_temp0';
  }

  @override
  String get photoWallToolFit => 'Auf Bildschirm anpassen';

  @override
  String get photoWallToolRestyle => 'Umgestalten';

  @override
  String get photoWallStyleTitle => 'Stil';

  @override
  String photoWallPlanRestyle(String style) {
    return 'Im Stil $style umgestalten';
  }

  @override
  String get photoWallPlanRestyleDetail =>
      'KI gestaltet dein Foto in diesem Stil neu und versucht, Layout und Gesichter zu erhalten.';

  @override
  String photoWallRunRestyle(int coins) {
    String _temp0 = intl.Intl.pluralLogic(
      coins,
      locale: localeName,
      other: 'Umgestalten · $coins Coins',
      one: 'Umgestalten · 1 Coin',
    );
    return '$_temp0';
  }

  @override
  String get photoWallWorkingRestyle => 'Dein Foto wird umgestaltet';

  @override
  String photoWallGetCoins(int coins) {
    return 'Coins holen · brauchst $coins';
  }

  @override
  String get photoWallPlaceTitle => 'Platziere dein Foto';

  @override
  String get photoWallPlaceHint => 'Zum Verschieben ziehen. Zum Verkleinern zusammenziehen.';

  @override
  String get photoWallPlaceReset => 'Position zurücksetzen';

  @override
  String get photoWallPlaceSemantics => 'Position des Fotos im Rahmen';

  @override
  String get photoWallPlaceMoveStart => 'Zum Anfang verschieben';

  @override
  String get photoWallPlaceMoveCentre => 'In die Mitte verschieben';

  @override
  String get photoWallPlaceMoveEnd => 'Zum Ende verschieben';

  @override
  String get photoWallWorkingExtend => 'Dein Foto wird erweitert';

  @override
  String get photoWallWorkingUpscale => 'Dein Foto wird hochskaliert';

  @override
  String get photoWallWorkingDetail => 'Das dauert meist weniger als eine Minute.';

  @override
  String get photoWallBefore => 'Vorher';

  @override
  String get photoWallAfter => 'Nachher';

  @override
  String get photoWallCompareSemantics => 'Vorher und nachher. Wische nach oben oder unten, um zu vergleichen.';

  @override
  String get photoWallSet => 'Als Hintergrundbild festlegen';

  @override
  String get photoWallDownload => 'Herunterladen';

  @override
  String get photoWallSaved => 'Auf deinem Gerät gespeichert';

  @override
  String get photoWallWillWatermark => 'Ohne Pro bekommt dieses Hintergrundbild ein Prism-Wasserzeichen.';

  @override
  String get photoWallWatermarked =>
      'Dieses Hintergrundbild hat ein Prism-Wasserzeichen. Foto-Hintergrundbilder, die du mit Pro erstellst, haben keins.';

  @override
  String get photoWallStartOver => 'Anderes Foto verwenden';

  @override
  String get photoWallErrorUnsafeInput => 'Dieses Foto kann nicht verwendet werden. Wähle ein anderes Foto.';

  @override
  String get photoWallErrorUnsafeOutput =>
      'Das Ergebnis wurde blockiert. Versuche es erneut oder wähle ein anderes Foto.';

  @override
  String photoWallErrorLimit(int count) {
    return 'Du hast dein heutiges Limit von $count Foto-Hintergrundbildern erreicht.';
  }

  @override
  String get photoWallErrorBusy => 'Foto-Hintergrundbilder sind gerade sehr gefragt. Versuche es später erneut.';

  @override
  String get photoWallErrorUnreadable => 'Dieses Foto kann nicht geöffnet werden. Wähle ein anderes Foto.';

  @override
  String get photoWallErrorInProgress => 'Dein letztes Foto wird noch bearbeitet.';

  @override
  String get photoWallErrorGeneric => 'Das Hintergrundbild konnte nicht erstellt werden. Versuche es erneut.';

  @override
  String photoWallRefunded(int coins) {
    String _temp0 = intl.Intl.pluralLogic(
      coins,
      locale: localeName,
      other: 'Deine $coins Coins wurden zurückgegeben.',
      one: 'Dein Coin wurde zurückgegeben.',
    );
    return '$_temp0';
  }

  @override
  String get photoWallRefundPending => 'Deine Coins werden zurückgegeben.';

  @override
  String get photoWallTryAgain => 'Erneut versuchen';

  @override
  String get shareInImageTitle => 'Dieses Bild verwenden';

  @override
  String get shareInSet => 'Als Hintergrundbild festlegen';

  @override
  String get shareInSetDetail => 'Zuschneiden und dann auf deinem Bildschirm festlegen.';

  @override
  String shareInFit(int coins) {
    String _temp0 = intl.Intl.pluralLogic(
      coins,
      locale: localeName,
      other: 'Passend machen · $coins Coins',
      one: 'Passend machen · 1 Coin',
    );
    return '$_temp0';
  }

  @override
  String get shareInFitTitle => 'Passend machen';

  @override
  String get shareInFitDetail => 'Die KI erweitert oder schärft es, damit es auf deinen Bildschirm passt.';

  @override
  String get shareInFitNotNeeded => 'Passt bereits auf deinen Bildschirm';

  @override
  String get shareInUpload => 'In Prism hochladen';

  @override
  String get shareInUploadDetail => 'Andere sehen es nach einer Prüfung.';

  @override
  String get shareInSignInDetail => 'Melde dich an, um das zu nutzen.';

  @override
  String get shareInLooking => 'Bild in diesem Link wird gesucht';

  @override
  String get shareInLinkUnusable => 'Prism kann diesen Link nicht verwenden.';

  @override
  String get shareInLinkUnusableDetail => 'Teile ein Bild oder einen Link zu einer Seite mit einem Bild.';

  @override
  String get shareInImageUnreadable => 'Prism kann dieses Bild nicht öffnen.';

  @override
  String get shareInImageUnreadableDetail => 'Teile es erneut oder teile ein anderes Bild.';

  @override
  String get shareInPreviewSemantics => 'Geteiltes Bild';

  @override
  String get hintGotIt => 'Verstanden';

  @override
  String get hintFolderHold => 'Halte das Herz gedrückt, um dieses Hintergrundbild in einem Ordner zu speichern.';

  @override
  String get hintVariantDots => 'Tippe auf einen Punkt, um dieses Hintergrundbild in einer anderen Farbe zu sehen.';

  @override
  String get hintPhotoSearch => 'Finde Hintergrundbilder, die zu einem Foto aus deiner Galerie passen.';

  @override
  String get hintFollowCategory => 'Folge dieser Kategorie, um zu sehen, wann sie neue Hintergrundbilder bekommt.';

  @override
  String get hintSmartFolders =>
      'Ein Smart-Ordner füllt sich selbst mit Hintergrundbildern, die zu deinen Regeln passen.';

  @override
  String get hintFolderSections =>
      'Öffne Weitere Optionen und dann Abschnitte vorschlagen, um diesen Ordner zu sortieren.';

  @override
  String get hintPhotoFit => 'Mach aus deinem eigenen Foto ein Hintergrundbild, das auf deinen Bildschirm passt.';

  @override
  String get hintLivePhoto => 'Speichere dieses Hintergrundbild als Live-Foto für einen bewegten Sperrbildschirm.';

  @override
  String get settingsShowTipsTitle => 'Tipps anzeigen';

  @override
  String get settingsShowTipsBody => 'Kurze Hinweise zu Funktionen, die du noch nicht genutzt hast.';

  @override
  String get settingsResetTipsTitle => 'Tipps zurücksetzen';

  @override
  String get settingsResetTipsBody => 'Alle Tipps erneut anzeigen.';

  @override
  String get settingsResetTipsDone => 'Tipps werden wieder angezeigt.';

  @override
  String get readabilityClockChip => 'Uhr ist eventuell schlecht lesbar';

  @override
  String get readabilityIconsChip => 'Symbole sind eventuell schlecht lesbar';

  @override
  String get readabilityChipHint => 'Zeigt eine Vorher-nachher-Vorschau';

  @override
  String get readabilityClockBody =>
      'Die Uhr ist auf diesem Hintergrundbild eventuell schlecht lesbar. Das Originalbild bleibt unverändert.';

  @override
  String get readabilityIconsBody =>
      'Die Symbole sind auf diesem Hintergrundbild eventuell schlecht lesbar. Das Originalbild bleibt unverändert.';

  @override
  String get readabilityDimClockTitle => 'Hinter der Uhr abdunkeln?';

  @override
  String get readabilityBlurClockTitle => 'Hinter der Uhr weichzeichnen?';

  @override
  String get readabilityDimIconsTitle => 'Hinter den Symbolen abdunkeln?';

  @override
  String get readabilityBlurIconsTitle => 'Hinter den Symbolen weichzeichnen?';

  @override
  String get readabilityBefore => 'Vorher';

  @override
  String get readabilityAfter => 'Nachher';

  @override
  String get readabilityBeforeSemantic => 'Hintergrundbild ohne Korrektur';

  @override
  String get readabilityAfterSemantic => 'Hintergrundbild mit Korrektur';

  @override
  String get readabilityApply => 'Anwenden';

  @override
  String get readabilityKeep => 'So lassen';

  @override
  String get readabilityApplyFailed => 'Korrektur konnte nicht angewendet werden. Versuch es erneut.';

  @override
  String get homeFitTitle => 'Passt zu deinem Home-Bildschirm';

  @override
  String get homeFitIntro =>
      'Wähle einen Screenshot deines Home-Bildschirms. Prism findet deine Symbole und Widgets und zeigt zuerst Hintergründe, deren belebte Stellen in die freien Flächen fallen.';

  @override
  String get homeFitPrivacy =>
      'Dein Screenshot bleibt auf diesem Telefon. Prism speichert nur ein kleines Raster mit der Position deiner Symbole und lädt es nie hoch.';

  @override
  String get homeFitPick => 'Screenshot auswählen';

  @override
  String get homeFitPickAgain => 'Anderen auswählen';

  @override
  String get homeFitFixHint => 'Tippe auf ein Feld, um es zu korrigieren: leer, Symbol oder Widget.';

  @override
  String get homeFitSave => 'Speichern';

  @override
  String get homeFitSaved => 'Home-Bildschirm gespeichert';

  @override
  String get homeFitForget => 'Meinen Home-Bildschirm vergessen';

  @override
  String get homeFitReadError => 'Dieses Bild konnte nicht gelesen werden. Probiere einen anderen Screenshot.';

  @override
  String get homeFitSort => 'Passt zu meinem Home-Bildschirm';

  @override
  String get homeFitSortSubtitle => 'Hintergründe, die zu deinen Symbolen passen, kommen zuerst';

  @override
  String get homeFitSetUp => 'Home-Bildschirm einrichten';

  @override
  String get homeFitChange => 'Home-Bildschirm ändern';

  @override
  String homeFitBadge(int score) {
    return '$score % passend';
  }

  @override
  String get homeFitBadgeTooltip => 'Wie gut dieser Hintergrund zu deinen Home-Bildschirm-Symbolen passt';

  @override
  String get homeFitMyIcons => 'Meine Symbole';

  @override
  String get homeFitCellEmpty => 'Leer';

  @override
  String get homeFitCellIcon => 'Symbol';

  @override
  String get homeFitCellWidget => 'Widget';

  @override
  String homeFitCellLabel(int row, int column, String kind) {
    return 'Zeile $row, Spalte $column: $kind';
  }

  @override
  String get settingsReadabilityTipsTitle => 'Lesbarkeitstipps';

  @override
  String get settingsReadabilityTipsBody =>
      'Zeigt einen Tipp, wenn die Uhr oder die Symbole auf einem Hintergrundbild schlecht lesbar sein könnten.';

  @override
  String get uploadKindPhoto => 'Foto';

  @override
  String get uploadKindPhotoBody => 'Ein Standbild';

  @override
  String get uploadKindLive => 'Live';

  @override
  String get uploadKindLiveBody => 'Ein Video in Schleife, bis zu 15 Sekunden';

  @override
  String get liveUploadChecking => 'Dein Video wird geprüft';

  @override
  String liveUploadFacts(String seconds, int width, int height) {
    return '$seconds s · $width × $height';
  }

  @override
  String get liveUploadErrorFormat => 'Verwende ein MP4-Video. Prism kann diese Datei nicht lesen.';

  @override
  String get liveUploadErrorCodec =>
      'Dieses Video ist nicht in H.264. Exportiere es als H.264-MP4 und versuche es dann erneut.';

  @override
  String get liveUploadErrorTooLong => 'Dieser Clip ist länger als 15 Sekunden. Kürze ihn und versuche es erneut.';

  @override
  String get liveUploadErrorTooLarge =>
      'Dieser Clip ist größer als 20 MB. Verwende einen kürzeren oder kleineren Clip.';

  @override
  String get liveUploadErrorLandscape => 'Verwende einen Clip im Hochformat, der höher als breit ist.';

  @override
  String get liveUploadErrorFrameSize => 'Dieser Clip ist größer als 1440 × 3200 Pixel. Verwende einen kleineren Clip.';

  @override
  String get liveUploadErrorUnreadable => 'Prism konnte dieses Video nicht lesen. Versuche einen anderen Clip.';

  @override
  String get liveUploadPickAnother => 'Anderes Video wählen';

  @override
  String get coreLiveBadge => 'Live';

  @override
  String get coreLiveBadgeSemantic => 'Live-Hintergrundbild';

  @override
  String get liveWallPlay => 'Video abspielen';

  @override
  String get liveWallPause => 'Video pausieren';

  @override
  String get liveWallSetLive => 'Live-Hintergrundbild festlegen';

  @override
  String get liveWallPreparing => 'Video wird geladen';

  @override
  String get liveWallSetFailed => 'Das Live-Hintergrundbild konnte nicht festgelegt werden. Versuch es erneut.';

  @override
  String get liveWallIosTitle => 'Dieses Live-Hintergrundbild verwenden';

  @override
  String get liveWallIosBody =>
      'Das iPhone kann kein Video als Hintergrundbild nutzen. Speichere das Video oder setze das Standbild als Hintergrundbild.';

  @override
  String get liveWallSaveVideo => 'Video in Fotos sichern';

  @override
  String get liveWallSaveVideoDone => 'Video in Fotos gesichert.';

  @override
  String get liveWallSaveVideoFailed =>
      'Das Video konnte nicht gesichert werden. Erlaube den Zugriff auf Fotos in den Einstellungen und versuche es erneut.';

  @override
  String get liveWallSetStill => 'Standbild festlegen';

  @override
  String get liveWallSetPoster => 'Standbild als Hintergrundbild festlegen';

  @override
  String get adminLiveChecking => 'Video wird geprüft';

  @override
  String get adminLiveFailed => 'Das Video hat die Serverprüfung nicht bestanden';

  @override
  String adminLiveFacts(String seconds) {
    return 'Live · $seconds s';
  }

  @override
  String get searchFilterPrismSection => 'Prism-Hintergrundbilder';

  @override
  String get searchFilterPrismOnly => 'Nur Prism-Hintergrundbilder';

  @override
  String get searchFilterPrismOnlySubtitle => 'Wallhaven- und Pexels-Ergebnisse ausblenden';

  @override
  String get searchKindLive => 'Live';

  @override
  String get searchKindDesktop => 'Desktop-Version';

  @override
  String get searchKindLightDark => 'Hell und dunkel';

  @override
  String get searchFilterClearAll => 'Alle löschen';

  @override
  String searchFiltersCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Filter, $count aktiv',
      one: 'Filter, 1 aktiv',
      zero: 'Filter',
    );
    return '$_temp0';
  }

  @override
  String get searchKindsPrismOnlyNote =>
      'Nur Prism-Hintergrundbilder haben diese Arten, daher werden Wallhaven- und Pexels-Ergebnisse ausgeblendet.';

  @override
  String searchRemoveFilter(String filter) {
    return '$filter entfernen';
  }

  @override
  String get discoverLiveWallsTitle => 'Live-Hintergrundbilder';

  @override
  String get discoverLiveWallsSubtitle => 'Loop-Videos von Prism-Kreativen';

  @override
  String coinEventTitleWeekend(int multiplier) {
    return 'Wochenende ${multiplier}x';
  }

  @override
  String coinEventTitle(int multiplier) {
    return '${multiplier}x Münzen';
  }

  @override
  String coinEventLiveBody(int multiplier, String time) {
    return 'Anzeigen bringen bis $time ${multiplier}x Münzen.';
  }

  @override
  String coinEventNextBody(int multiplier, String time) {
    return 'Startet $time. Anzeigen bringen dann ${multiplier}x Münzen.';
  }

  @override
  String coinEventEndsIn(String time) {
    return 'Endet in $time';
  }

  @override
  String coinEventStartsIn(String time) {
    return 'Startet in $time';
  }

  @override
  String coinEventAdBadge(int multiplier) {
    return '${multiplier}x';
  }

  @override
  String coinEventAdBadgeLabel(int multiplier) {
    return '${multiplier}x-Münzaktion';
  }

  @override
  String coreCoinEventWeekend(String action, int multiplier) {
    return '$action · ${multiplier}x Wochenende';
  }

  @override
  String coreCoinEventGeneric(String action, int multiplier) {
    return '$action · ${multiplier}x Aktion';
  }

  @override
  String get creatorFundTitle => 'Creator-Fonds';

  @override
  String get creatorFundAbout =>
      'Jede Woche wird ein Pool aus Prism Coins unter Creatorn aufgeteilt. Dein Anteil hängt davon ab, wie viele Leute deine Wallpaper speichern, setzen, herunterladen, remixen oder in Ordner legen.';

  @override
  String creatorFundPaid(int coins) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    String _temp0 = intl.Intl.pluralLogic(
      coins,
      locale: localeName,
      other: 'Du hast letzte Woche $coinsString Coins verdient',
      one: 'Du hast letzte Woche 1 Coin verdient',
    );
    return '$_temp0';
  }

  @override
  String creatorFundShare(String share) {
    return 'Das sind $share des Fonds.';
  }

  @override
  String get creatorFundOff => 'Der Creator-Fonds läuft gerade nicht.';

  @override
  String get creatorFundPending => 'Die Ergebnisse jeder Woche erscheinen am Montag.';

  @override
  String get creatorFundNoActivity => 'Letzte Woche hat niemand mit deinen Wallpapern interagiert.';

  @override
  String creatorFundFewUsers(int count, int min) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Letzte Woche haben $count Personen mit deinen Wallpapern interagiert. Du brauchst mindestens $min, um dich zu qualifizieren.',
      one:
          'Letzte Woche hat 1 Person mit deinen Wallpapern interagiert. Du brauchst mindestens $min, um dich zu qualifizieren.',
    );
    return '$_temp0';
  }

  @override
  String creatorFundSmallShare(int min) {
    String _temp0 = intl.Intl.pluralLogic(
      min,
      locale: localeName,
      other: 'Dein Anteil letzte Woche lag unter der Mindestauszahlung von $min Coins.',
      one: 'Dein Anteil letzte Woche lag unter der Mindestauszahlung von 1 Coin.',
    );
    return '$_temp0';
  }

  @override
  String get creatorFundModeration =>
      'Letzte Woche zählt nicht, weil Meldungen eines deiner Wallpaper zur Prüfung zurückgehalten haben.';

  @override
  String get creatorFundTeam => 'Team-Konten von Prism sind nicht Teil des Creator-Fonds.';

  @override
  String get creatorFundError =>
      'Der Creator-Fonds konnte nicht geladen werden. Prüfe deine Verbindung und versuche es erneut.';

  @override
  String get coreCoinCreatorFund => 'Creator-Fonds';

  @override
  String notifPushCreatorFundPaidTitle(int coins) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    String _temp0 = intl.Intl.pluralLogic(
      coins,
      locale: localeName,
      other: 'Du hast $coinsString Coins aus dem Creator-Fonds verdient',
      one: 'Du hast 1 Coin aus dem Creator-Fonds verdient',
    );
    return '$_temp0';
  }

  @override
  String get notifPushCreatorFundPaidBody => 'Sieh deinen Anteil in deinen Creator-Statistiken.';

  @override
  String get creatorWallPriceTitle => 'Diesen Wall verkaufen';

  @override
  String get creatorWallPriceHelp =>
      'Käufer zahlen einmal und behalten das Original in voller Qualität. Du bekommst 70 % der Coins.';

  @override
  String get creatorWallPriceFree => 'Kostenlos';

  @override
  String creatorWallPriceOption(int price) {
    return '$price Coins';
  }

  @override
  String get creatorWallPriceSaved => 'Preis gespeichert';

  @override
  String get creatorWallPriceRemoved => 'Dieser Wall ist jetzt kostenlos';

  @override
  String get creatorWallPriceFailed => 'Der Preis konnte nicht gespeichert werden. Versuch es noch einmal.';

  @override
  String get creatorWallPriceIneligible =>
      'Du kannst Walls verkaufen, wenn deine E-Mail bestätigt ist, dein Konto 7 Tage alt ist und du einen genehmigten Wall hast.';

  @override
  String get creatorWallPriceNotOriginal => 'Nur deine eigenen Originale können verkauft werden.';

  @override
  String creatorWallChipSemantics(int price) {
    String _temp0 = intl.Intl.pluralLogic(price, locale: localeName, other: '$price Coins', one: '1 Coin');
    return 'Premium-Wall, $_temp0';
  }

  @override
  String get creatorWallUnlockTitle => 'Diesen Wall freischalten';

  @override
  String creatorWallUnlockMessage(String creatorName) {
    return 'Hol dir das Original in voller Qualität. Es gehört dir für immer, auf jedem Gerät. $creatorName bekommt 70 % der Coins.';
  }

  @override
  String creatorWallUnlockButton(int price) {
    String _temp0 = intl.Intl.pluralLogic(price, locale: localeName, other: '$price Coins', one: '1 Coin');
    return 'Freischalten für $_temp0';
  }

  @override
  String creatorWallBalance(int balance) {
    String _temp0 = intl.Intl.pluralLogic(balance, locale: localeName, other: '$balance Coins', one: '1 Coin');
    return 'Dein Guthaben: $_temp0';
  }

  @override
  String creatorWallShortBy(int amount) {
    String _temp0 = intl.Intl.pluralLogic(amount, locale: localeName, other: '$amount Coins', one: '1 Coin');
    return 'Dir fehlen $_temp0.';
  }

  @override
  String get creatorWallGetCoins => 'Coins holen';

  @override
  String get creatorWallUnlockedTitle => 'Freigeschaltet';

  @override
  String get creatorWallUnlockedMessage =>
      'Das Original gehört dir. Du kannst es jederzeit herunterladen oder festlegen.';

  @override
  String get creatorWallUnlockedBadge => 'Freigeschaltet';

  @override
  String get creatorWallDone => 'Fertig';

  @override
  String creatorWallPriceChanged(int price) {
    String _temp0 = intl.Intl.pluralLogic(price, locale: localeName, other: '$price Coins', one: '1 Coin');
    return 'Der Preis wurde auf $_temp0 geändert. Prüfe ihn und versuch es noch einmal.';
  }

  @override
  String get creatorWallDailyLimit =>
      'Du hast dein Tageslimit für Freischaltungen erreicht. Versuch es morgen noch einmal.';

  @override
  String creatorWallPairLimit(String creatorName) {
    return 'Du hast heute 3 Walls von $creatorName freigeschaltet. Versuch es morgen noch einmal.';
  }

  @override
  String creatorWallCreatorLimit(String creatorName) {
    return '$creatorName hat das heutige Verkaufslimit erreicht. Versuch es morgen noch einmal.';
  }

  @override
  String get creatorWallBuyerTooNew => 'Dein Konto muss 7 Tage alt sein, um Walls freizuschalten.';

  @override
  String get creatorWallBuyerIneligible => 'Bestätige deine E-Mail, um Walls freizuschalten.';

  @override
  String get creatorWallUnavailable => 'Dieser Wall ist gerade nicht zum Verkauf.';

  @override
  String get creatorWallUnlockFailed => 'Der Wall konnte nicht freigeschaltet werden. Dir wurde nichts berechnet.';

  @override
  String get creatorWallNotEnoughCoins => 'Nicht genug Coins.';

  @override
  String get creatorStatsSalesTitle => 'Verkäufe';

  @override
  String get creatorStatsSalesUnlocks => 'Freischaltungen';

  @override
  String get creatorStatsSalesCoins => 'Verdiente Coins';

  @override
  String get creatorStatsSalesEmpty =>
      'Noch keine Verkäufe. Setze einen Preis für einen deiner Walls, um ihn zu verkaufen.';

  @override
  String creatorStatsSalesWall(int count, int coins) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Freischaltungen',
      one: '1 Freischaltung',
    );
    String _temp1 = intl.Intl.pluralLogic(coins, locale: localeName, other: '$coins Coins', one: '1 Coin');
    return '$_temp0, $_temp1';
  }

  @override
  String get coreCoinCreatorWallUnlock => 'Creator-Wall';

  @override
  String get coreCoinCreatorWallSale => 'Wall-Verkauf';

  @override
  String get coreCoinCreatorWallRefund => 'Erstattung für Creator-Wall';

  @override
  String get coreCoinCreatorWallSaleReversal => 'Wall-Verkauf rückgängig gemacht';

  @override
  String get coinPacksTitle => 'Münzen holen';

  @override
  String get coinPacksSubtitle => 'Gib Münzen für Downloads, KI-Hintergründe, Drops und Trinkgeld aus.';

  @override
  String coinPacksCoins(int coins) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    return '$coinsString Münzen';
  }

  @override
  String coinPacksBonus(int percent) {
    final intl.NumberFormat percentNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String percentString = percentNumberFormat.format(percent);

    return '+$percentString% Bonus';
  }

  @override
  String coinPacksBuyLabel(int coins, String price) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);

    return '$coinsString Münzen für $price kaufen';
  }

  @override
  String get coinPacksLoadFailed =>
      'Die Münzpakete wurden nicht geladen. Prüfe deine Verbindung und versuche es erneut.';

  @override
  String get coinPacksRetry => 'Erneut versuchen';

  @override
  String get coinPacksEmpty => 'Gerade gibt es keine Münzpakete.';

  @override
  String get coinPacksPurchasing => 'Warte auf den Store…';

  @override
  String get coinPacksVerifying => 'Deine Münzen werden gutgeschrieben…';

  @override
  String coinPacksSuccess(int coins, int balance) {
    final intl.NumberFormat coinsNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String coinsString = coinsNumberFormat.format(coins);
    final intl.NumberFormat balanceNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String balanceString = balanceNumberFormat.format(balance);

    return '$coinsString Münzen gutgeschrieben. Dein Guthaben: $balanceString.';
  }

  @override
  String get coinPacksPending => 'Dein Kauf ist ausstehend. Deine Münzen kommen, sobald der Store ihn bestätigt.';

  @override
  String get coinPacksFailed =>
      'Für diesen Kauf konnten wir keine Münzen gutschreiben. Wenn der Store dir etwas berechnet hat, wende dich in den Einstellungen an den Support.';

  @override
  String get coinPacksTestPurchase =>
      'Das war ein Testkauf. Dir wurde nichts berechnet und es wurden keine Münzen gutgeschrieben.';

  @override
  String get coinPacksDone => 'Fertig';

  @override
  String get coinPacksBuyCoins => 'Münzen kaufen';

  @override
  String get coinPacksEarnInRewards => 'Verdiene Münzen kostenlos unter Belohnungen';

  @override
  String get coreCoinCoinPack => 'Münzpaket';

  @override
  String get coreCoinCoinPackRefund => 'Münzpaket erstattet';

  @override
  String get setupsTitle => 'Setups';

  @override
  String get setupsExplore => 'Entdecken';

  @override
  String get setupsSort => 'Sortieren';

  @override
  String get setupsSortNewest => 'Neueste';

  @override
  String get setupsSortSaved => 'Am häufigsten gespeichert';

  @override
  String get setupsPhone => 'Smartphone';

  @override
  String get setupsPhoneTitle => 'Setups zeigen für';

  @override
  String get setupsPlatformIphone => 'iPhone';

  @override
  String get setupsPlatformAndroid => 'Android';

  @override
  String get setupsPlatformAll => 'Alle Smartphones';

  @override
  String get setupsStyle => 'Stil';

  @override
  String get setupsStyleMinimal => 'Minimalistisch';

  @override
  String get setupsStyleDark => 'Dunkel';

  @override
  String get setupsStyleSoft => 'Sanft';

  @override
  String get setupsStyleColourful => 'Farbenfroh';

  @override
  String get setupsStyleTextOnly => 'Nur Text';

  @override
  String get setupsStyleWidgets => 'Viele Widgets';

  @override
  String get setupsStylePick => 'Stil, höchstens zwei';

  @override
  String get setupsIcons => 'Symbole';

  @override
  String get setupsIconsDefault => 'Standardsymbole';

  @override
  String get setupsIconsDark => 'Dunkle Symbole';

  @override
  String get setupsIconsClear => 'Transparente Symbole';

  @override
  String get setupsIconsTinted => 'Getönte Symbole';

  @override
  String get setupsIconsShortcuts => 'Symbole aus Kurzbefehle';

  @override
  String get setupsIconsThemed => 'Designsymbole';

  @override
  String get setupsIconsNone => 'App-Namen ohne Symbole';

  @override
  String get setupsIconsHintIphone => 'Suchen oder Namen eingeben';

  @override
  String get setupsIconsHintAndroid => 'Name des Symbolpakets';

  @override
  String get setupsColour => 'Farbe';

  @override
  String get setupsApps => 'Beliebte Apps';

  @override
  String get setupsWidget => 'Widget';

  @override
  String get setupsWidgets => 'Widgets';

  @override
  String get setupsLauncher => 'Launcher';

  @override
  String get setupsWallpaper => 'Hintergrundbild';

  @override
  String get setupsWallpapers => 'Hintergrundbilder';

  @override
  String get setupsSearchHint => 'App, Symbolpaket, Name oder Ersteller';

  @override
  String get setupsSearchEmptyTitle => 'Keine Setups gefunden';

  @override
  String get setupsSearchEmptyBody => 'Versuche es mit einem App-Namen wie KWGT oder einem Ersteller.';

  @override
  String get setupsLoadError => 'Setups wurden nicht geladen';

  @override
  String get setupsEmptyTitle => 'Hier gibt es noch keine Setups';

  @override
  String get setupsEmptyBody => 'Teile deinen Home-Bildschirm und mach den Anfang.';

  @override
  String setupsEmptyPhoneBody(String phone) {
    return 'Für $phone hat noch niemand so etwas geteilt.';
  }

  @override
  String get setupsShowAllPhones => 'Alle Smartphones zeigen';

  @override
  String get setupsWeek => 'Setup der Woche';

  @override
  String setupsWeekLabel(String name, String creator) {
    return 'Setup der Woche: $name von $creator';
  }

  @override
  String setupsTileLabel(String name, String creator, String phone) {
    return '$name von $creator, $phone';
  }

  @override
  String setupsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count Setups', one: '$count Setup');
    return '$_temp0';
  }

  @override
  String setupsSaves(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString-mal gespeichert',
      one: '$countString-mal gespeichert',
      zero: 'Noch nicht gespeichert',
    );
    return '$_temp0';
  }

  @override
  String setupsSave(String name) {
    return '$name speichern';
  }

  @override
  String setupsUnsave(String name) {
    return '$name aus Gespeichert entfernen';
  }

  @override
  String get setupsSaveSignIn => 'Melde dich an, um Setups zu speichern';

  @override
  String get setupsSaveError => 'Das wurde nicht gespeichert. Versuche es erneut.';

  @override
  String get setupsGoneTitle => 'Dieses Setup gibt es nicht mehr';

  @override
  String get setupsGoneBody => 'Vielleicht wurde es vom Ersteller entfernt.';

  @override
  String get setupsReport => 'Setup melden';

  @override
  String setupsBlock(String name) {
    return '$name blockieren';
  }

  @override
  String get setupsGet => 'Dieses Setup nachbauen';

  @override
  String get setupsUseWallpaper => 'Hintergrundbild verwenden';

  @override
  String get setupsParts => 'Das steckt drin';

  @override
  String setupsSimilarForPhone(String phone) {
    return 'Ähnlich, für $phone';
  }

  @override
  String get setupsHome => 'Home';

  @override
  String get setupsLock => 'Sperre';

  @override
  String get setupsHomeScreen => 'Home-Bildschirm';

  @override
  String get setupsLockScreen => 'Sperrbildschirm';

  @override
  String setupsOpenFull(String screen) {
    return '$screen, in voller Größe öffnen';
  }

  @override
  String setupsMadeOn(String phone) {
    return 'Erstellt auf $phone';
  }

  @override
  String setupsMadeFor(String phone) {
    return 'Für $phone gemacht';
  }

  @override
  String setupsOtherPhoneWallpaper(String phone) {
    return 'Das Hintergrundbild funktioniert auf deinem Smartphone. Für den Rest brauchst du $phone.';
  }

  @override
  String setupsOtherPhoneNothing(String phone) {
    return 'Diese Teile brauchen $phone. Unten findest du Setups für dein Smartphone.';
  }

  @override
  String get setupsAppStore => 'App Store';

  @override
  String get setupsGooglePlay => 'Google Play';

  @override
  String setupsBuiltIn(String part) {
    return '$part, auf dem Smartphone vorhanden';
  }

  @override
  String setupsInStore(String part, String store) {
    return '$part, bei $store';
  }

  @override
  String get setupsStoreError => 'Der Store wurde nicht geöffnet. Suche dort nach der App.';

  @override
  String get setupsWallOnPrism => 'Hintergrundbild auf Prism';

  @override
  String setupsWallBy(String creator) {
    return 'Hintergrundbild von $creator';
  }

  @override
  String get setupsWallOther => 'Ein anderes Hintergrundbild';

  @override
  String get setupsWallNotOnPrism => 'Nicht auf Prism';

  @override
  String get setupsWithWallpaper => 'Setups mit diesem Hintergrundbild';

  @override
  String get setupsGetTheLook => 'So geht der Look';

  @override
  String setupsFinish(String name) {
    return '$name fertigstellen';
  }

  @override
  String setupsStepsDone(int done, int total) {
    return '$done von $total Schritten erledigt';
  }

  @override
  String setupsStepsDoneBody(int done, int total) {
    return '$done von $total Schritten erledigt. Du kannst jederzeit zurückkommen.';
  }

  @override
  String get setupsAllDone => 'Alle Schritte sind erledigt.';

  @override
  String get setupsProgress => 'Fortschritt beim Setup';

  @override
  String setupsMarkDone(String step) {
    return 'Als erledigt markieren: $step';
  }

  @override
  String setupsMarkNotDone(String step) {
    return 'Als nicht erledigt markieren: $step';
  }

  @override
  String get setupsStepWallpaper => 'Hintergrundbild einstellen';

  @override
  String setupsStepWallpaperHow(String name) {
    return 'Öffne $name und verwende es für Home- und Sperrbildschirm.';
  }

  @override
  String get setupsOpenWallpaper => 'Hintergrundbild öffnen';

  @override
  String setupsStepLauncher(String name) {
    return '$name installieren';
  }

  @override
  String get setupsStepLauncherHow => 'Wähle sie danach in den Einstellungen als Start-App.';

  @override
  String setupsStepIcons(String name) {
    return 'Symbole ändern: $name';
  }

  @override
  String get setupsStepIconsIphoneHow =>
      'Halte eine leere Stelle gedrückt, tippe auf „Bearbeiten“ und dann auf „Anpassen“. Wähle dort diesen Look.';

  @override
  String get setupsStepShortcutsHow =>
      'Erstelle in der App „Kurzbefehle“ für jede App einen Kurzbefehl und lege ihn mit einem Bild auf den Home-Bildschirm.';

  @override
  String get setupsStepIconsAndroidHow =>
      'Öffne die Einstellungen für Hintergrund und Stil auf deinem Smartphone oder im Launcher und schalte es dort ein.';

  @override
  String get setupsStepIconPackHow => 'Installiere das Symbolpaket und wähle es dann in den Launcher-Einstellungen.';

  @override
  String setupsStepWidget(String name) {
    return 'Widget hinzufügen: $name';
  }

  @override
  String get setupsStepWidgetStoreHow =>
      'Installiere die App, erstelle dort das Widget und platziere es auf dem Home-Bildschirm.';

  @override
  String get setupsStepWidgetIphoneHow =>
      'Halte eine leere Stelle gedrückt, tippe auf „Bearbeiten“, dann auf „Widget hinzufügen“ und suche danach.';

  @override
  String get setupsStepWidgetAndroidHow =>
      'Halte eine leere Stelle gedrückt, tippe auf „Widgets“ und ziehe es auf den Startbildschirm.';

  @override
  String get setupsOpenAppStore => 'App Store öffnen';

  @override
  String get setupsOpenGooglePlay => 'Google Play öffnen';

  @override
  String get setupsDoneTitle => 'Das ist der Look';

  @override
  String get setupsDoneBody => 'Etwas geändert? Zeig anderen deine Version.';

  @override
  String get setupsCreate => 'Setup';

  @override
  String get setupsCreateBody => 'Dein Home-Bildschirm und was darauf ist';

  @override
  String get setupsShareTitle => 'Dein Setup teilen';

  @override
  String get setupsFixTitle => 'Dein Setup korrigieren';

  @override
  String setupsStepOf(int step, int total) {
    return 'Schritt $step von $total';
  }

  @override
  String get setupsNext => 'Weiter';

  @override
  String get setupsSend => 'Zur Prüfung senden';

  @override
  String get setupsScreensTitle => 'Füge deine Bildschirme hinzu';

  @override
  String get setupsScreensHide =>
      'Tippe auf alles, was du verbergen willst. Es wird unkenntlich gemacht, bevor es jemand sieht.';

  @override
  String get setupsScreensIphone =>
      'Mach zuerst einen Screenshot vom Home-Bildschirm. Drücke Seitentaste und Lauter-Taste.';

  @override
  String get setupsScreensAndroid => 'Mach zuerst einen Screenshot vom Startbildschirm. Drücke Ein/Aus und Leiser.';

  @override
  String get setupsScreensPrivacy =>
      'Deine Screenshots bleiben auf diesem Smartphone, bis du sie sendest. Was du unkenntlich machst, wird nur verschwommen gesendet.';

  @override
  String get setupsChooseScreenshot => 'Screenshot auswählen';

  @override
  String get setupsOptional => 'Freiwillig';

  @override
  String get setupsAddHome => 'Home-Bildschirm hinzufügen';

  @override
  String get setupsAddLock => 'Sperrbildschirm hinzufügen, freiwillig';

  @override
  String get setupsReplaceHome => 'Bild vom Home-Bildschirm ändern';

  @override
  String get setupsReplaceLock => 'Bild vom Sperrbildschirm ändern';

  @override
  String get setupsRemoveLock => 'Sperrbildschirm entfernen';

  @override
  String setupsHideSquare(int row, int column) {
    return 'Zeile $row, Spalte $column unkenntlich machen';
  }

  @override
  String setupsHideWidget(int number) {
    return 'Widget $number unkenntlich machen';
  }

  @override
  String get setupsPartsTitle => 'Was steckt drin?';

  @override
  String get setupsPartsBody => 'Mit dieser Liste bauen andere dein Setup nach.';

  @override
  String get setupsWallGuess => 'Dein letztes Hintergrundbild von Prism. Zum Ändern tippen.';

  @override
  String get setupsWallPick => 'Wähle das aus deinem Screenshot. Diese hast du eingestellt oder heruntergeladen.';

  @override
  String get setupsWallNoHistory =>
      'Stelle in Prism ein Hintergrundbild ein oder lade eins herunter, dann kannst du es hier wählen.';

  @override
  String setupsWallNumber(int number) {
    return 'Hintergrundbild $number';
  }

  @override
  String get setupsAddLauncher => 'Launcher hinzufügen';

  @override
  String get setupsLauncherHint => 'Name des Launchers';

  @override
  String get setupsAddIcons => 'Symbole hinzufügen';

  @override
  String get setupsAddWidget => 'Widget hinzufügen';

  @override
  String get setupsWidgetHint => 'Von welcher App ist es?';

  @override
  String setupsWidgetsFound(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Prism sieht $count Widgets in deinem Screenshot. Von welchen Apps sind sie?',
      one: 'Prism sieht $count Widget in deinem Screenshot. Von welcher App ist es?',
    );
    return '$_temp0';
  }

  @override
  String setupsRemovePart(String name) {
    return '$name entfernen';
  }

  @override
  String setupsUseName(String name) {
    return '„$name“ verwenden';
  }

  @override
  String get setupsOnPhone => 'Auf dem Smartphone vorhanden';

  @override
  String get setupsFromStore => 'Aus dem App-Store';

  @override
  String get setupsNameTitle => 'Gib ihm einen Namen';

  @override
  String get setupsNameBody => 'Setups findet man über Name, Stil und verwendete Apps.';

  @override
  String get setupsName => 'Name';

  @override
  String get setupsNameHint => 'Abendpost';

  @override
  String get setupsNote => 'Tipp zum Nachbauen (freiwillig)';

  @override
  String get setupsNoteFact => 'Tipp';

  @override
  String get setupsNoteHint => 'Lass die zweite Seite leer';

  @override
  String get setupsReviewNote =>
      'Jedes Setup wird von einem Menschen geprüft. Die Entscheidung bekommst du als Nachricht in Prism.';

  @override
  String setupsSentTitle(String name) {
    return '$name wird geprüft';
  }

  @override
  String get setupsSentBody => 'Die Entscheidung bekommst du als Nachricht in Prism.';

  @override
  String get setupsSeeUploads => 'Deine Uploads ansehen';

  @override
  String get setupsLeaveTitle => 'Ohne Senden verlassen?';

  @override
  String get setupsLeaveBody => 'Was du hier hinzugefügt hast, wird nicht gespeichert.';

  @override
  String get setupsLeave => 'Verlassen';

  @override
  String get setupsErrorNotPhone => 'Das ist kein Smartphone-Screenshot im Hochformat. Wähle einen anderen.';

  @override
  String get setupsErrorTooSmall => 'Das Bild ist zu klein. Wähle den Original-Screenshot.';

  @override
  String get setupsErrorUnreadable => 'Prism konnte das Bild nicht öffnen. Wähle ein anderes.';

  @override
  String get setupsErrorText => 'Ein Name oder Tipp enthält ein nicht erlaubtes Wort. Ändere es und sende erneut.';

  @override
  String get setupsErrorTooMany => 'Du hast 5 Setups in Prüfung. Warte auf eins oder zieh eins zurück.';

  @override
  String get setupsErrorDaily => 'Du hast das heutige Upload-Limit erreicht. Versuche es morgen wieder.';

  @override
  String get setupsErrorWallGone => 'Dieses Hintergrundbild gibt es nicht mehr auf Prism. Wähle ein anderes.';

  @override
  String get setupsErrorSend => 'Dein Setup wurde nicht gesendet. Prüfe deine Verbindung und versuche es erneut.';

  @override
  String get setupsMineEmptyTitle => 'Du hast noch kein Setup geteilt';

  @override
  String get setupsMineEmptyBody => 'Teile eins und verfolge die Prüfung hier.';

  @override
  String get setupsNeedsChange => 'Änderung nötig';

  @override
  String get setupsLive => 'Online';

  @override
  String get setupsReviewWait => 'Wir schreiben dir, wenn es online ist.';

  @override
  String get setupsFix => 'Korrigieren';

  @override
  String get setupsWithdraw => 'Zurückziehen';

  @override
  String get setupsDelete => 'Löschen';

  @override
  String setupsWithdrawTitle(String name) {
    return '$name zurückziehen?';
  }

  @override
  String setupsDeleteTitle(String name) {
    return '$name löschen?';
  }

  @override
  String get setupsDeleteBody =>
      'Das Setup und seine Screenshots werden entfernt. Das lässt sich nicht rückgängig machen.';

  @override
  String get setupsDeleteError => 'Das Setup ist noch da. Prüfe deine Verbindung und versuche es erneut.';

  @override
  String get setupsSavedEmptyTitle => 'Keine Setups gespeichert';

  @override
  String get setupsSavedEmptyBody => 'Tippe bei einem Setup auf das Herz, um es hier zu behalten.';

  @override
  String get setupsBrowse => 'Setups ansehen';

  @override
  String get setupsContentType => 'Setup';

  @override
  String get setupsAdminEmpty => 'Neue Setups warten hier auf deine Entscheidung.';

  @override
  String get setupsAdminApproved => 'Setup genehmigt';

  @override
  String get setupsAdminReject => 'Setup ablehnen';

  @override
  String get setupsAdminTakeDown => 'Entfernen';

  @override
  String get setupsAdminOpen => 'Setup öffnen';

  @override
  String get notifPushSetupApprovedTitle => 'Dein Setup ist online';

  @override
  String notifPushSetupApprovedBody(String setupName) {
    return '„$setupName“ ist jetzt in Setups zu finden.';
  }

  @override
  String notifPushSetupRejectedTitle(String setupName) {
    return '„$setupName“ braucht eine Änderung';
  }
}
