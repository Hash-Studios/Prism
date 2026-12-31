// GENERATED CODE - DO NOT MODIFY BY HAND
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_de.dart';
import 'app_localizations_en.dart';
import 'app_localizations_es.dart';
import 'app_localizations_hi.dart';
import 'app_localizations_id.dart';
import 'app_localizations_pt.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale) : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate = _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates = <LocalizationsDelegate<dynamic>>[
    delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('de'),
    Locale('es'),
    Locale('hi'),
    Locale('id'),
    Locale('pt'),
    Locale('pt', 'BR'),
  ];

  /// Label identifying a rewarded advertisement.
  ///
  /// In en, this message translates to:
  /// **'Ad'**
  String get economyAd;

  /// Name of the Pixel Artist badge.
  ///
  /// In en, this message translates to:
  /// **'Pixel Artist'**
  String get economyBadgePixelArtist;

  /// Description of the Pixel Artist badge.
  ///
  /// In en, this message translates to:
  /// **'Place a pixel on Prism Place'**
  String get economyBadgePixelArtistDescription;

  /// Offer for the currently quoted rewarded ad amount.
  ///
  /// In en, this message translates to:
  /// **'Watch ad for {reward} coins'**
  String economyWatchAdForCoins(int reward);

  /// Coins missing for the selected purchase.
  ///
  /// In en, this message translates to:
  /// **'You need {count} more coins.'**
  String economyCoinsMissing(int count);

  /// Estimated remaining shortfall after the quoted ad reward.
  ///
  /// In en, this message translates to:
  /// **'You may still need {count} coins after the ad'**
  String economyCoinsRemainAfterAd(int count);

  /// Disclosure of the shop's automatic purchase after a credited ad.
  ///
  /// In en, this message translates to:
  /// **'If your balance after the reward covers the price, this item will be purchased automatically.'**
  String get economyAdAutomaticPurchase;

  /// A completed ad reward is awaiting server verification.
  ///
  /// In en, this message translates to:
  /// **'Your ad reward is awaiting verification. Coins will appear once it is confirmed.'**
  String get economyAdVerificationPending;

  /// Toast while a watched ad is confirmed. The action then continues with no new tap, and asks again if the coins do not cover the price.
  ///
  /// In en, this message translates to:
  /// **'Confirming your ad reward. This continues by itself when the coins arrive.'**
  String get economyAdConfirming;

  /// Toast when the ad was not confirmed in time, so the save did not finish.
  ///
  /// In en, this message translates to:
  /// **'Your ad reward is still not confirmed. When the coins arrive, tap again to finish.'**
  String get economyAdConfirmingSlow;

  /// Under the Set label when only today's free save is left. Keep it very short.
  ///
  /// In en, this message translates to:
  /// **'1 free today'**
  String get economyDailySaveLeft;

  /// Rewards page: today's free save is left, and what a wallpaper costs after it.
  ///
  /// In en, this message translates to:
  /// **'1 free standard wallpaper today, and a new one each day. After that, each costs {price} coins.'**
  String economyGoalDailySave(int price);

  /// Added after the message of the sheet that says the user has too few coins.
  ///
  /// In en, this message translates to:
  /// **'Your next free save is tomorrow.'**
  String get economyDailySaveTomorrow;

  /// Added after economyDownloadsInfo on the Rewards page.
  ///
  /// In en, this message translates to:
  /// **'You also get 1 free standard save each day.'**
  String get economyDownloadsDailyInfo;

  /// Under the Set label: free saves the user has left. Keep it very short.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 free left} other{{count} free left}}'**
  String economyFreeSavesLeft(int count);

  /// Note on the Set screen: what setting this wallpaper costs.
  ///
  /// In en, this message translates to:
  /// **'Costs {count, plural, one{1 coin} other{{count} coins}}'**
  String economyCostsCoins(int count);

  /// Title of the empty Folders tab in the Library.
  ///
  /// In en, this message translates to:
  /// **'No folders yet'**
  String get foldersLibraryEmptyTitle;

  /// Body of the empty Folders tab in the Library. It says how to save a wallpaper to a folder.
  ///
  /// In en, this message translates to:
  /// **'Hold the heart on a wallpaper to save it to a folder.'**
  String get foldersLibraryEmptyBody;

  /// Title shown when the Library cannot load the user's folders.
  ///
  /// In en, this message translates to:
  /// **'Could not load your folders'**
  String get foldersLoadAllError;

  /// No description provided for @galleryEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'They were removed or are no longer public.'**
  String get galleryEmptyBody;

  /// No description provided for @galleryEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'These walls are gone'**
  String get galleryEmptyTitle;

  /// No description provided for @galleryScreenTitle.
  ///
  /// In en, this message translates to:
  /// **'Walls for you'**
  String get galleryScreenTitle;

  /// Hold-menu action on a favourite wallpaper. Keeps it at the top of Favourites.
  ///
  /// In en, this message translates to:
  /// **'Pin to top'**
  String get favouritePin;

  /// Hold-menu action on a pinned favourite. Returns it to its normal place in Favourites.
  ///
  /// In en, this message translates to:
  /// **'Unpin'**
  String get favouriteUnpin;

  /// Confirmation after the user pins a favourite.
  ///
  /// In en, this message translates to:
  /// **'Pinned to the top of Favourites'**
  String get favouritePinnedToast;

  /// Confirmation after the user unpins a favourite.
  ///
  /// In en, this message translates to:
  /// **'Unpinned'**
  String get favouriteUnpinnedToast;

  /// Accessibility label of the small pin badge on a pinned favourite tile.
  ///
  /// In en, this message translates to:
  /// **'Pinned'**
  String get favouritePinnedBadge;

  /// Shown when the user tries to pin more favourites than the limit.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{You can pin up to {count} favourites. Unpin one to pin this wallpaper.}}'**
  String favouritePinLimit(int count);

  /// Shown when pinning or unpinning a favourite fails.
  ///
  /// In en, this message translates to:
  /// **'Unable to update the pin. Check your connection and try again.'**
  String get favouritePinFailed;

  /// One-line feature hint, shown once next to the control it names.
  ///
  /// In en, this message translates to:
  /// **'Tap to add your pixel to this week\'s shared canvas.'**
  String get hintPrismPlace;

  /// Push notification title when the Prism Place wall is ready.
  ///
  /// In en, this message translates to:
  /// **'Prism Place is a wallpaper now'**
  String get notifPushPlaceWallReadyTitle;

  /// Push notification body when the Prism Place wall is ready.
  ///
  /// In en, this message translates to:
  /// **'{contributors} people drew it one pixel at a time. Find your pixels.'**
  String notifPushPlaceWallReadyBody(int contributors);

  /// Title of the Prism Place feature.
  ///
  /// In en, this message translates to:
  /// **'Prism Place'**
  String get placeTitle;

  /// Subtitle on the Prism Place card on Home.
  ///
  /// In en, this message translates to:
  /// **'Draw with everyone, one pixel at a time. On Monday it becomes a wallpaper.'**
  String get placeHomeSubtitle;

  /// Button that places the picked pixel.
  ///
  /// In en, this message translates to:
  /// **'Place pixel'**
  String get placePlacePixel;

  /// Cooldown label showing when the next pixel can be placed.
  ///
  /// In en, this message translates to:
  /// **'Next pixel in {time}'**
  String placeNextPixelIn(String time);

  /// Hint shown on the canvas until the user picks a pixel.
  ///
  /// In en, this message translates to:
  /// **'Tap the canvas to pick a pixel'**
  String get placePickPixel;

  /// Screen reader label for one colour in the palette.
  ///
  /// In en, this message translates to:
  /// **'Colour {index}'**
  String placeColourSemantics(int index);

  /// Screen reader label for the shared pixel canvas.
  ///
  /// In en, this message translates to:
  /// **'Shared pixel canvas. Pinch to zoom, drag to move, tap to pick a pixel.'**
  String get placeCanvasSemantics;

  /// Button label for signed out users on Prism Place.
  ///
  /// In en, this message translates to:
  /// **'Sign in to place pixels'**
  String get placeSignInToDraw;

  /// Message when a pixel is refused because the timer has not ended.
  ///
  /// In en, this message translates to:
  /// **'Wait for the timer to end, then place your next pixel.'**
  String get placeRefusedCooldown;

  /// Message when a new account is refused a pixel.
  ///
  /// In en, this message translates to:
  /// **'New accounts can place pixels after one day.'**
  String get placeRefusedTooNew;

  /// Message when a banned user is refused a pixel.
  ///
  /// In en, this message translates to:
  /// **'You can\'t place pixels on Prism Place.'**
  String get placeRefusedBanned;

  /// Message when the canvas is closed.
  ///
  /// In en, this message translates to:
  /// **'This canvas is closed.'**
  String get placeRefusedClosed;

  /// Message when Prism Place is switched off remotely.
  ///
  /// In en, this message translates to:
  /// **'Prism Place is off right now.'**
  String get placeRefusedDisabled;

  /// Message when a guest is refused a pixel.
  ///
  /// In en, this message translates to:
  /// **'Sign in with a verified account to place pixels.'**
  String get placeRefusedGuest;

  /// Message when placing a pixel fails for a network or server reason.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t place your pixel. Check your connection and try again.'**
  String get placeFailed;

  /// Message when a placement got no answer, so it is unknown whether the pixel was placed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t confirm your pixel. Check the canvas.'**
  String get placeUnconfirmed;

  /// Message when the Prism Place canvas fails to load.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load Prism Place'**
  String get placeLoadFailed;

  /// Label showing how long until the canvas ends.
  ///
  /// In en, this message translates to:
  /// **'Ends in {time}'**
  String placeEndsIn(String time);

  /// Title of the finished weekly canvas.
  ///
  /// In en, this message translates to:
  /// **'This week\'s Prism Place'**
  String get placeFinalTitle;

  /// Credit line under the finished canvas: how many people placed how many pixels.
  ///
  /// In en, this message translates to:
  /// **'{contributors, plural, =1{1 person placed {placements} pixels} other{{contributors} people placed {placements} pixels}}'**
  String placeCredits(int contributors, int placements);

  /// Button that highlights the user pixels in the final wall.
  ///
  /// In en, this message translates to:
  /// **'Find my pixels'**
  String get placeFindMine;

  /// Button that clears the highlight of the user pixels.
  ///
  /// In en, this message translates to:
  /// **'Show all pixels'**
  String get placeShowAll;

  /// Message when none of the user pixels are in the final wall.
  ///
  /// In en, this message translates to:
  /// **'None of your pixels are in the final wall.'**
  String get placeNoneOfMine;

  /// Count of the user pixels that are in the final wall.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 of your pixels is in the wall} other{{count} of your pixels are in the wall}}'**
  String placeMineCount(int count);

  /// Menu item that reports the canvas.
  ///
  /// In en, this message translates to:
  /// **'Report this canvas'**
  String get placeReport;

  /// Title of the moderator roll back sheet.
  ///
  /// In en, this message translates to:
  /// **'Roll back an area'**
  String get placeRollbackTitle;

  /// Explains what rolling back an area does.
  ///
  /// In en, this message translates to:
  /// **'Puts the pixels in the selected area back to how they were.'**
  String get placeRollbackBody;

  /// Hint to select an area on the canvas for roll back.
  ///
  /// In en, this message translates to:
  /// **'Drag on the canvas to select an area'**
  String get placeRollbackSelect;

  /// Time option in the roll back sheet, in hours.
  ///
  /// In en, this message translates to:
  /// **'{hours, plural, =1{1 hour ago} other{{hours} hours ago}}'**
  String placeRollbackHoursAgo(int hours);

  /// Button that starts the roll back.
  ///
  /// In en, this message translates to:
  /// **'Roll back'**
  String get placeRollbackAction;

  /// Message after a roll back, with the number of pixels changed.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No pixels changed} =1{Rolled back 1 pixel} other{Rolled back {count} pixels}}'**
  String placeRollbackDone(int count);

  /// Message when a roll back fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t roll back this area. Try again.'**
  String get placeRollbackFailed;

  /// Hint in the favourites search field. It also tells how many favourites there are.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Search 1 favourite} other{Search {count} favourites}}'**
  String wallpaperFavouriteSearchCountHint(int count);

  /// Title of the favourites sort and filter sheet, and the tooltip of its button.
  ///
  /// In en, this message translates to:
  /// **'Sort and filter'**
  String get wallpaperFavouriteSortAndFilter;

  /// Heading above the sort choices in the favourites sort and filter sheet.
  ///
  /// In en, this message translates to:
  /// **'Sort by'**
  String get wallpaperFavouriteSortBy;

  /// Heading above the source filter chips in the favourites sort and filter sheet.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get wallpaperFavouriteFilterSource;

  /// Tooltip and screen reader label of the button that sets a wallpaper from history again.
  ///
  /// In en, this message translates to:
  /// **'Set again'**
  String get wallpaperHistorySetAgain;

  /// Screen reader label of a wallpaper history tile. current is empty or the Current prefix, target is the screen, time is the time it was set.
  ///
  /// In en, this message translates to:
  /// **'{current}{target}, set at {time}'**
  String wallpaperHistoryTileLabel(String current, String target, String time);

  /// No description provided for @wallpaperProviderWallhaven.
  ///
  /// In en, this message translates to:
  /// **'Wallhaven'**
  String get wallpaperProviderWallhaven;

  /// Shared title for Prism Duo reveal wallpapers.
  ///
  /// In en, this message translates to:
  /// **'Duo reveal'**
  String get duoTitle;

  /// AI composition format switch. Normal quality and coin prices still apply.
  ///
  /// In en, this message translates to:
  /// **'Create a Duo reveal'**
  String get duoAiFormatLabel;

  /// Shared notice explaining the user-approved Prism crop preset, not an Apple crop claim.
  ///
  /// In en, this message translates to:
  /// **'Prism previews the right side when folded. Align the saved original manually and check both views in the system wallpaper preview. This is a Prism preset, not an automatic iOS crop.'**
  String get duoPresetNotice;

  /// Visible label for the 1 to 160 character subject visible in the right-side crop.
  ///
  /// In en, this message translates to:
  /// **'Folded view'**
  String get duoFoldedPromptLabel;

  /// Brief example for the folded-view prompt, not its label.
  ///
  /// In en, this message translates to:
  /// **'A sleepy cat beside a window'**
  String get duoFoldedPromptExample;

  /// Visible label for the 1 to 160 character scene revealed by the wider canvas.
  ///
  /// In en, this message translates to:
  /// **'Unfolded reveal'**
  String get duoRevealedPromptLabel;

  /// Brief example for the unfolded-view prompt, not its label.
  ///
  /// In en, this message translates to:
  /// **'A tiny spaceship outside the window'**
  String get duoRevealedPromptExample;

  /// Validation before a Duo AI generation. Both trimmed prompts must contain 1 to 160 characters.
  ///
  /// In en, this message translates to:
  /// **'Describe both views using 1 to 160 characters each.'**
  String get duoPromptValidation;

  /// One-line Home mood row description for Duo reveal wallpapers.
  ///
  /// In en, this message translates to:
  /// **'One wallpaper. A wider reveal.'**
  String get duoMoodBody;

  /// Duo device preview selector. Product name remains unchanged.
  ///
  /// In en, this message translates to:
  /// **'iPhone Duo'**
  String get duoDeviceName;

  /// Standard phone preview selector.
  ///
  /// In en, this message translates to:
  /// **'Phone'**
  String get duoPhoneDevice;

  /// Button and accessibility label to fold the Duo preview.
  ///
  /// In en, this message translates to:
  /// **'Fold'**
  String get duoFold;

  /// Button and accessibility label to unfold the Duo preview.
  ///
  /// In en, this message translates to:
  /// **'Unfold'**
  String get duoUnfold;

  /// Label above the folded view on a share card.
  ///
  /// In en, this message translates to:
  /// **'Folded'**
  String get duoFolded;

  /// Label above the unfolded view on a share card.
  ///
  /// In en, this message translates to:
  /// **'Unfolded'**
  String get duoUnfolded;

  /// Android Duo preview caveat. Standard Home, Lock and Both targets remain available.
  ///
  /// In en, this message translates to:
  /// **'Prism previews the right side when folded. Android may crop it differently. Check the system wallpaper preview before applying.'**
  String get duoAndroidCropNotice;

  /// Call to action printed on the exported Duo reveal share card.
  ///
  /// In en, this message translates to:
  /// **'Get it on Prism'**
  String get duoGetOnPrism;

  /// Title of setup guide shown only after a successful iOS Photos save.
  ///
  /// In en, this message translates to:
  /// **'Set up your Duo reveal'**
  String get duoGuideTitle;

  /// First of three Duo wallpaper setup steps.
  ///
  /// In en, this message translates to:
  /// **'Open the saved original in Photos, tap Share, then Use as Wallpaper.'**
  String get duoGuideOpen;

  /// Second of three steps. Manual alignment, not an automatic Apple crop.
  ///
  /// In en, this message translates to:
  /// **'Align the full image manually so the folded view shows the right side.'**
  String get duoGuideAlign;

  /// Third of three steps. User must check both system previews.
  ///
  /// In en, this message translates to:
  /// **'Check both folded and unfolded views in the system preview, then add the wallpaper.'**
  String get duoGuideCheck;

  /// Duo website browser and search title
  ///
  /// In en, this message translates to:
  /// **'iPhone Duo wallpapers | Prism'**
  String get duoWebTitle;

  /// Duo website metadata description
  ///
  /// In en, this message translates to:
  /// **'One wallpaper, a hidden second scene. Explore original Duo reveal wallpapers in Prism.'**
  String get duoWebDescription;

  /// Duo website heading
  ///
  /// In en, this message translates to:
  /// **'One wallpaper. A wider story.'**
  String get duoWebHeading;

  /// Duo website introduction
  ///
  /// In en, this message translates to:
  /// **'A quiet scene when folded. A second story when unfolded. Preview both views of each original wallpaper.'**
  String get duoWebIntro;

  /// Empty approved Duo website collection
  ///
  /// In en, this message translates to:
  /// **'The first Duo collection is in review.'**
  String get duoWebEmpty;

  /// Empty Duo website next step
  ///
  /// In en, this message translates to:
  /// **'Explore Prism while each wallpaper is checked in both views.'**
  String get duoWebEmptyBody;

  /// Website folded preview caption
  ///
  /// In en, this message translates to:
  /// **'Folded preview'**
  String get duoWebFolded;

  /// Website unfolded preview caption
  ///
  /// In en, this message translates to:
  /// **'Unfolded original'**
  String get duoWebUnfolded;

  /// Website notice about the approved Prism crop
  ///
  /// In en, this message translates to:
  /// **'These previews use Prism\'s right-side preset, not an automatic Apple crop. Save the full original, align it manually, and check both folded and unfolded views in the system wallpaper preview.'**
  String get duoWebPresetNotice;

  /// Website wallpaper deep link action
  ///
  /// In en, this message translates to:
  /// **'Open in Prism'**
  String get duoWebOpenPrism;

  /// Website homepage action
  ///
  /// In en, this message translates to:
  /// **'Explore Prism'**
  String get duoWebExplore;

  /// Website App Store link
  ///
  /// In en, this message translates to:
  /// **'Download on the App Store'**
  String get duoWebAppStore;

  /// Website Google Play link
  ///
  /// In en, this message translates to:
  /// **'Get it on Google Play'**
  String get duoWebPlayStore;

  /// Failed filter export action inserted before refund status.
  ///
  /// In en, this message translates to:
  /// **'Export failed'**
  String get economyExportFailedLabel;

  /// Feature name inserted into the sign-in title for creator search.
  ///
  /// In en, this message translates to:
  /// **'creator search'**
  String get coreSignInCreatorSearchFeature;

  /// Subject of the shared diagnostic log export.
  ///
  /// In en, this message translates to:
  /// **'Prism Debug Logs'**
  String get debugLogExportSubject;

  /// About page title.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get accountAbout;

  /// Settings item for the About page.
  ///
  /// In en, this message translates to:
  /// **'About Prism'**
  String get accountAboutPrism;

  /// Drawer section heading for account actions.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get accountAccount;

  /// Notice that deleting a Prism account does not cancel the store subscription.
  ///
  /// In en, this message translates to:
  /// **'Your store subscription is not cancelled when you delete your account. It keeps billing until you cancel it in the store.'**
  String get accountAccountDeletionSubscriptionWarning;

  /// Settings item for advertising privacy options.
  ///
  /// In en, this message translates to:
  /// **'Ad privacy choices'**
  String get accountAdPrivacyChoices;

  /// Profile completeness step for adding a photo.
  ///
  /// In en, this message translates to:
  /// **'Add profile photo'**
  String get accountAddProfilePhoto;

  /// Profile completeness step for adding a social link.
  ///
  /// In en, this message translates to:
  /// **'Add one social link'**
  String get accountAddSocialLink;

  /// Settings group heading for admin tools.
  ///
  /// In en, this message translates to:
  /// **'Admin'**
  String get accountAdmin;

  /// Admin-only moderation settings item.
  ///
  /// In en, this message translates to:
  /// **'Admin moderation'**
  String get accountAdminModeration;

  /// Share message for Prism on Android.
  ///
  /// In en, this message translates to:
  /// **'Fall in love with Android customisation again! Check out Prism -\n{url}'**
  String accountAndroidSharePitch(String url);

  /// No minimum resolution filter option.
  ///
  /// In en, this message translates to:
  /// **'Any'**
  String get accountAnyResolution;

  /// Prism app name shown on the About page.
  ///
  /// In en, this message translates to:
  /// **'Prism Wallpapers'**
  String get accountAppName;

  /// Settings group heading for appearance options.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get accountAppearance;

  /// Apply search filters action label.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get accountApply;

  /// Set action option that asks before applying a wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Ask every time'**
  String get accountAskEveryTime;

  /// Notification campaign audience section title.
  ///
  /// In en, this message translates to:
  /// **'Audience'**
  String get accountAudience;

  /// Settings item for automatic wallpaper rotation.
  ///
  /// In en, this message translates to:
  /// **'Auto-rotate wallpapers'**
  String get accountAutoRotateWallpapers;

  /// Confirmation action label for blocking an account.
  ///
  /// In en, this message translates to:
  /// **'Block'**
  String get accountBlock;

  /// Error shown when a block action fails.
  ///
  /// In en, this message translates to:
  /// **'Could not update blocked accounts'**
  String get accountBlockActionFailed;

  /// Status shown when a block change is queued for sync.
  ///
  /// In en, this message translates to:
  /// **'Your change is saved on this device and will sync when possible.'**
  String get accountBlockActionPendingSync;

  /// Fallback name used in block confirmation.
  ///
  /// In en, this message translates to:
  /// **'this user'**
  String get accountBlockConfirmationUserFallback;

  /// Confirmation title for blocking an account.
  ///
  /// In en, this message translates to:
  /// **'Block {name}?'**
  String accountBlockThisUserTitle(String name);

  /// Profile menu block action label.
  ///
  /// In en, this message translates to:
  /// **'Block user'**
  String get accountBlockUser;

  /// Confirmation message for blocking an account.
  ///
  /// In en, this message translates to:
  /// **'You will unfollow {name}, stop seeing their wallpapers in feeds, and no longer get notifications about their new posts.'**
  String accountBlockUserMessage(String name);

  /// Blocked accounts page title.
  ///
  /// In en, this message translates to:
  /// **'Blocked accounts'**
  String get accountBlockedAccounts;

  /// Empty state explanation for the blocked accounts page.
  ///
  /// In en, this message translates to:
  /// **'Blocking hides their posts from your feed. They may still be able to view your public profile and wallpapers.'**
  String get accountBlockedAccountsEmptyBody;

  /// Error title when blocked accounts cannot load.
  ///
  /// In en, this message translates to:
  /// **'Could not load blocked accounts'**
  String get accountBlockedAccountsLoadError;

  /// Fallback name shown for an account without a username.
  ///
  /// In en, this message translates to:
  /// **'Blocked user'**
  String get accountBlockedListUserFallback;

  /// Explanation shown on a profile blocked by the viewer.
  ///
  /// In en, this message translates to:
  /// **'Their wallpapers are hidden from your feeds and notifications. You can unblock them any time.'**
  String get accountBlockedProfileBody;

  /// Subtitle for restoring purchases.
  ///
  /// In en, this message translates to:
  /// **'Bring back a previous subscription'**
  String get accountBringBackSubscription;

  /// Search discovery section heading.
  ///
  /// In en, this message translates to:
  /// **'Browse by category'**
  String get accountBrowseByCategory;

  /// Search discovery section heading.
  ///
  /// In en, this message translates to:
  /// **'Browse by colour'**
  String get accountBrowseByColour;

  /// Settings item for purchasing premium.
  ///
  /// In en, this message translates to:
  /// **'Buy premium'**
  String get accountBuyPremium;

  /// Success message after clearing the image cache.
  ///
  /// In en, this message translates to:
  /// **'Cache cleared.'**
  String get accountCacheCleared;

  /// Success message after clearing the image cache.
  ///
  /// In en, this message translates to:
  /// **'Cleared {size}.'**
  String accountCacheClearedBytes(String size);

  /// Used image cache size value in settings.
  ///
  /// In en, this message translates to:
  /// **'{size} of cached images'**
  String accountCachedImageSize(String size);

  /// Cancel action label.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get accountCancel;

  /// Message shown when a gift cannot be sent to this account.
  ///
  /// In en, this message translates to:
  /// **'You can\'t send a gift to this account.'**
  String get accountCannotGiftThisAccount;

  /// Accessible label for a wallpaper category.
  ///
  /// In en, this message translates to:
  /// **'Category, {name}'**
  String accountCategorySemanticLabel(String name);

  /// Settings item for automatic wallpaper changes using Shortcuts.
  ///
  /// In en, this message translates to:
  /// **'Change automatically'**
  String get accountChangeAutomatically;

  /// Accessible action label for changing a profile cover photo.
  ///
  /// In en, this message translates to:
  /// **'Change cover photo'**
  String get accountChangeCoverPhoto;

  /// Subtitle for managing a subscription.
  ///
  /// In en, this message translates to:
  /// **'Change or cancel in the store'**
  String get accountChangeOrCancelStore;

  /// Accessible action label for changing a profile photo.
  ///
  /// In en, this message translates to:
  /// **'Change photo'**
  String get accountChangePhoto;

  /// Subtitle for automatic wallpaper rotation.
  ///
  /// In en, this message translates to:
  /// **'Change your wallpaper on a timer'**
  String get accountChangeWallpaperOnTimer;

  /// Hint to retry after a connection error.
  ///
  /// In en, this message translates to:
  /// **'Check your connection and try again.'**
  String get accountCheckConnectionTryAgain;

  /// Clear action label.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get accountClear;

  /// Settings action for deleting downloaded wallpaper files.
  ///
  /// In en, this message translates to:
  /// **'Clear all downloads'**
  String get accountClearAllDownloads;

  /// Confirmation title for clearing favourites.
  ///
  /// In en, this message translates to:
  /// **'Clear all favourites?'**
  String get accountClearAllFavouritesQuestion;

  /// Action label for clearing cached images.
  ///
  /// In en, this message translates to:
  /// **'Clear cache'**
  String get accountClearCache;

  /// Confirmation message when cache size is unknown.
  ///
  /// In en, this message translates to:
  /// **'Cached images are removed. They load again when you need them.'**
  String get accountClearCacheConfirmMessage;

  /// Confirmation message before clearing cached images.
  ///
  /// In en, this message translates to:
  /// **'{size} of cached images are removed. They load again when you need them.'**
  String accountClearCacheConfirmSizeMessage(String size);

  /// Confirmation title for clearing cached images.
  ///
  /// In en, this message translates to:
  /// **'Clear cache?'**
  String get accountClearCacheQuestion;

  /// Settings item for clearing cached images.
  ///
  /// In en, this message translates to:
  /// **'Clear cache'**
  String get accountClearCacheTitle;

  /// Subtitle for clearing cached images.
  ///
  /// In en, this message translates to:
  /// **'Clear locally cached images'**
  String get accountClearCachedImages;

  /// Tooltip for clearing the colour filter.
  ///
  /// In en, this message translates to:
  /// **'Clear colour'**
  String get accountClearColour;

  /// Tooltip for clearing the Depth Effect filter.
  ///
  /// In en, this message translates to:
  /// **'Clear Depth Effect'**
  String get accountClearDepthEffect;

  /// Spatial Scene text: accountClearSpatialScene.
  ///
  /// In en, this message translates to:
  /// **'Clear Spatial'**
  String get accountClearSpatialScene;

  /// Settings action for clearing all favourites.
  ///
  /// In en, this message translates to:
  /// **'Clear favourite wallpapers'**
  String get accountClearFavouriteWallpapers;

  /// Action label for clearing favourites.
  ///
  /// In en, this message translates to:
  /// **'Clear favourites'**
  String get accountClearFavourites;

  /// Confirmation message before clearing favourites.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 favourite wallpaper is removed} other{{count} favourite wallpapers are removed}} from your account. This cannot be undone.'**
  String accountClearFavouritesCountMessage(int count);

  /// Confirmation message before clearing favourites when count is unknown or zero.
  ///
  /// In en, this message translates to:
  /// **'All your favourite wallpapers are removed from your account. This cannot be undone.'**
  String get accountClearFavouritesMessage;

  /// Settings action for deleting learned taste signals.
  ///
  /// In en, this message translates to:
  /// **'Clear learned taste'**
  String get accountClearLearnedTaste;

  /// Confirmation message before clearing learned taste.
  ///
  /// In en, this message translates to:
  /// **'Prism forgets {count, plural, =1{the 1 thing} other{the {count} things}} it learned from what you viewed and saved. Your feed uses your chosen interests again. This cannot be undone.'**
  String accountClearLearnedTasteCountMessage(int count);

  /// Confirmation title for removing learned taste signals.
  ///
  /// In en, this message translates to:
  /// **'Clear learned taste?'**
  String get accountClearLearnedTasteQuestion;

  /// Tooltip for clearing a search field.
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get accountClearSearch;

  /// Wallpaper search colour filter heading.
  ///
  /// In en, this message translates to:
  /// **'Colour'**
  String get accountColour;

  /// Number of commits for a contributor.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No commits} =1{1 commit} other{{count} commits}}'**
  String accountCommitCount(int count);

  /// Action to open the profile editor from profile completeness UI.
  ///
  /// In en, this message translates to:
  /// **'Complete profile'**
  String get accountCompleteProfile;

  /// Profile completeness card title and action.
  ///
  /// In en, this message translates to:
  /// **'Complete your profile'**
  String get accountCompleteYourProfile;

  /// Retry hint shown when profile content cannot load.
  ///
  /// In en, this message translates to:
  /// **'Check your connection and try again.'**
  String get accountConnectionTryAgain;

  /// Settings group heading for content preferences.
  ///
  /// In en, this message translates to:
  /// **'Content'**
  String get accountContent;

  /// Fallback label for an unnamed project contributor.
  ///
  /// In en, this message translates to:
  /// **'Contributor'**
  String get accountContributor;

  /// Accessible label for a contributor and their commit count.
  ///
  /// In en, this message translates to:
  /// **'{login}, {count, plural, =0{no commits} =1{1 commit} other{{count} commits}}'**
  String accountContributorCommitCount(String login, int count);

  /// Copy action label.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get accountCopy;

  /// Copy invite link tooltip.
  ///
  /// In en, this message translates to:
  /// **'Copy link'**
  String get accountCopyLink;

  /// Error shown when a report preview cannot be built.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t build the report. Try again.'**
  String get accountCouldNotBuildReport;

  /// Error message when clearing favourites fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t clear favourite wallpapers. Try again.'**
  String get accountCouldNotClearFavourites;

  /// Error message when clearing learned taste fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t clear learned taste. Try again.'**
  String get accountCouldNotClearLearnedTaste;

  /// Error shown when creating a profile link fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t create the link. Try again.'**
  String get accountCouldNotCreateLink;

  /// Error message after deleting downloads fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t delete downloads. Try again.'**
  String get accountCouldNotDeleteDownloads;

  /// Error toast when following a profile fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t follow {name}. Try again.'**
  String accountCouldNotFollowPerson(String name);

  /// Row at the end of the followers or following list when the next page fails. A Try again button is next to it.
  ///
  /// In en, this message translates to:
  /// **'Could not load more. Check your connection.'**
  String get accountRelationLoadMoreFailed;

  /// Screen reader label for the row at the end of the followers or following list while the next page loads.
  ///
  /// In en, this message translates to:
  /// **'Loading more people'**
  String get accountRelationLoadingMore;

  /// Error title when the followers list cannot load.
  ///
  /// In en, this message translates to:
  /// **'Could not load followers'**
  String get accountCouldNotLoadFollowers;

  /// Error title when the following list cannot load.
  ///
  /// In en, this message translates to:
  /// **'Could not load following'**
  String get accountCouldNotLoadFollowing;

  /// Error title when team contributors cannot load.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load the team'**
  String get accountCouldNotLoadTeam;

  /// Error title when a public profile cannot load.
  ///
  /// In en, this message translates to:
  /// **'Could not load this profile'**
  String get accountCouldNotLoadThisProfile;

  /// Error title when trending wallpapers fail to load.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load trending'**
  String get accountCouldNotLoadTrending;

  /// Error title when creator wallpapers cannot load.
  ///
  /// In en, this message translates to:
  /// **'Could not load wallpapers'**
  String get accountCouldNotLoadWallpapers;

  /// Message shown when an About page link cannot open.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open {address}'**
  String accountCouldNotOpenAddress(String address);

  /// Error message when a settings link cannot open.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open the link. Try again.'**
  String get accountCouldNotOpenLink;

  /// Error message when the subscription store cannot open.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open the store. Try again.'**
  String get accountCouldNotOpenStore;

  /// Error shown when a profile link cannot open.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open this link.'**
  String get accountCouldNotOpenThisLink;

  /// Error message when refreshing wallpaper search fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t refresh. Pull down to try again.'**
  String get accountCouldNotRefreshSearch;

  /// Error message when clearing saved offline wallpapers fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t remove saved offline wallpapers. Try again.'**
  String get accountCouldNotRemoveSavedOffline;

  /// Error message when restoring purchases fails.
  ///
  /// In en, this message translates to:
  /// **'Could not restore purchases. Try again.'**
  String get accountCouldNotRestorePurchases;

  /// Error title when creator search fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t search creators'**
  String get accountCouldNotSearchCreators;

  /// Error title when wallpaper search fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t search right now'**
  String get accountCouldNotSearchRightNow;

  /// Error shown when sending a gift fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t send the gift. Try again.'**
  String get accountCouldNotSendGift;

  /// Error shown when sharing a report fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t share the report. Try again.'**
  String get accountCouldNotShareReport;

  /// Error toast when unfollowing a profile fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t unfollow {name}. Try again.'**
  String accountCouldNotUnfollowPerson(String name);

  /// Fallback display name when a creator has no name or username.
  ///
  /// In en, this message translates to:
  /// **'Prism creator'**
  String get accountCreatorFallback;

  /// Empty state explanation when creator search has no results.
  ///
  /// In en, this message translates to:
  /// **'Check the spelling or try another name.'**
  String get accountCreatorSearchEmptyBody;

  /// Error shown when account deletion uses the wrong account.
  ///
  /// In en, this message translates to:
  /// **'Please select the account you are currently signed in with.'**
  String get accountCurrentSignedInAccountRequired;

  /// Settings item for reduced data usage.
  ///
  /// In en, this message translates to:
  /// **'Data saver'**
  String get accountDataSaver;

  /// Explanation of data saver behavior.
  ///
  /// In en, this message translates to:
  /// **'Saves mobile data. Wallpapers open as thumbnails, feeds do not load ahead and carousels do not autoplay.'**
  String get accountDataSaverDescription;

  /// Subtitle for Firestore telemetry.
  ///
  /// In en, this message translates to:
  /// **'Database usage and stats'**
  String get accountDatabaseUsageStats;

  /// Admin settings item for the debug panel.
  ///
  /// In en, this message translates to:
  /// **'Debug panel'**
  String get accountDebugPanel;

  /// Settings control for the default Set action.
  ///
  /// In en, this message translates to:
  /// **'Default action for Set'**
  String get accountDefaultActionForSet;

  /// Action label for deleting an account.
  ///
  /// In en, this message translates to:
  /// **'Delete account'**
  String get accountDeleteAccount;

  /// Permanent account deletion confirmation message.
  ///
  /// In en, this message translates to:
  /// **'This will permanently delete your account, remove your personal data, and sign you out.\n\nYour uploaded wallpapers will remain visible as \"Deleted Account\".\n\nThis action cannot be undone.'**
  String get accountDeleteAccountConfirmation;

  /// Notice shown before account deletion reauthentication.
  ///
  /// In en, this message translates to:
  /// **'You will confirm with Google or Apple next.'**
  String get accountDeleteAccountReauthNote;

  /// Action label for deleting all downloads.
  ///
  /// In en, this message translates to:
  /// **'Delete all'**
  String get accountDeleteAll;

  /// Confirmation title for deleting downloads.
  ///
  /// In en, this message translates to:
  /// **'Delete all downloads?'**
  String get accountDeleteAllDownloadsQuestion;

  /// Confirmation message before deleting downloads.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 downloaded wallpaper is deleted} other{{count} downloaded wallpapers are deleted}} from Downloads. Saved offline copies are not affected. This cannot be undone.'**
  String accountDeleteDownloadsCountMessage(int count);

  /// Confirmation message before deleting downloads when count is unknown or zero.
  ///
  /// In en, this message translates to:
  /// **'Downloaded wallpapers are deleted from Downloads. Saved offline copies are not affected. This cannot be undone.'**
  String get accountDeleteDownloadsMessage;

  /// Confirmation title for deleting an account.
  ///
  /// In en, this message translates to:
  /// **'Delete your account?'**
  String get accountDeleteYourAccountQuestion;

  /// Progress title while deleting an account.
  ///
  /// In en, this message translates to:
  /// **'Deleting your account'**
  String get accountDeletingYourAccount;

  /// Text on the sheet shown while an account is deleted. Says how long it can take.
  ///
  /// In en, this message translates to:
  /// **'This can take a few minutes. Keep Prism open until it finishes.'**
  String get accountDeletingKeepOpen;

  /// Button that closes the sheet while the account deletion keeps running.
  ///
  /// In en, this message translates to:
  /// **'Keep using Prism'**
  String get accountDeletingKeepUsing;

  /// Message when the user taps Delete account while the deletion is already running.
  ///
  /// In en, this message translates to:
  /// **'Your account is still being deleted. Keep Prism open.'**
  String get accountDeletionRunning;

  /// Error shown when the account could not be deleted.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t delete your account. Try again.'**
  String get accountDeletionFailed;

  /// Error shown when the connection was lost during an account deletion, so the result is not known.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t confirm that your account was deleted. Check your connection and try again.'**
  String get accountDeletionUnconfirmed;

  /// Message after the account was deleted while the user was elsewhere in the app.
  ///
  /// In en, this message translates to:
  /// **'Your account was deleted.'**
  String get accountDeletionDone;

  /// Depth Effect feature label.
  ///
  /// In en, this message translates to:
  /// **'Depth Effect'**
  String get accountDepthEffect;

  /// Accessible description of Depth Effect wallpapers.
  ///
  /// In en, this message translates to:
  /// **'Depth Effect, subject in front of the clock'**
  String get accountDepthEffectClockSemanticLabel;

  /// Spatial Scene text: accountSpatialScene.
  ///
  /// In en, this message translates to:
  /// **'Spatial'**
  String get accountSpatialScene;

  /// Spatial Scene text: accountSpatialSceneSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Walls with clear 3D depth'**
  String get accountSpatialSceneSubtitle;

  /// Spatial Scene text: accountSpatialSceneSemanticLabel.
  ///
  /// In en, this message translates to:
  /// **'Spatial, walls with clear 3D depth'**
  String get accountSpatialSceneSemanticLabel;

  /// About page action that opens the APK download page. Shown only on installs that did not come from Google Play.
  ///
  /// In en, this message translates to:
  /// **'Download APK'**
  String get accountDownloadApk;

  /// Subtitle describing downloaded files and retained offline copies.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No downloaded wallpapers; saved offline copies stay} =1{1 downloaded wallpaper; saved offline copies stay} other{{count} downloaded wallpapers; saved offline copies stay}}'**
  String accountDownloadedWallpaperCount(int count);

  /// Success message after deleting downloads.
  ///
  /// In en, this message translates to:
  /// **'Deleted all downloads.'**
  String get accountDownloadsDeleted;

  /// Earn coins action label.
  ///
  /// In en, this message translates to:
  /// **'Earn coins'**
  String get accountEarnCoins;

  /// Reward hint on the profile completeness card.
  ///
  /// In en, this message translates to:
  /// **'Earn {coins} coins when you finish'**
  String accountEarnProfileCompletionCoins(int coins);

  /// Edit cover photo button label.
  ///
  /// In en, this message translates to:
  /// **'Edit cover'**
  String get accountEditCover;

  /// Edit profile action tooltip.
  ///
  /// In en, this message translates to:
  /// **'Edit profile'**
  String get accountEditProfile;

  /// Settings action for exporting favourite wallpapers.
  ///
  /// In en, this message translates to:
  /// **'Export favourites'**
  String get accountExportFavourites;

  /// Success message after clearing favourite wallpapers.
  ///
  /// In en, this message translates to:
  /// **'Cleared all favourite wallpapers.'**
  String get accountFavouritesCleared;

  /// About page action to send feedback.
  ///
  /// In en, this message translates to:
  /// **'Feedback'**
  String get accountFeedback;

  /// Email subject for feedback sent from the About page.
  ///
  /// In en, this message translates to:
  /// **'Prism feedback'**
  String get accountFeedbackSubject;

  /// Log record fields section heading.
  ///
  /// In en, this message translates to:
  /// **'Fields'**
  String get accountFields;

  /// Creator search row and page title.
  ///
  /// In en, this message translates to:
  /// **'Find creators'**
  String get accountFindCreators;

  /// Profile completeness prompt title.
  ///
  /// In en, this message translates to:
  /// **'Finish your profile'**
  String get accountFinishYourProfile;

  /// Admin-only Firestore telemetry settings item.
  ///
  /// In en, this message translates to:
  /// **'Firestore telemetry'**
  String get accountFirestoreTelemetry;

  /// Follow action label and tooltip.
  ///
  /// In en, this message translates to:
  /// **'Follow'**
  String get accountFollow;

  /// Accessible follow action label for a profile.
  ///
  /// In en, this message translates to:
  /// **'Follow {name}'**
  String accountFollowPerson(String name);

  /// Success toast after following a profile.
  ///
  /// In en, this message translates to:
  /// **'Followed {name}!'**
  String accountFollowedPerson(String name);

  /// Followers count label on a profile.
  ///
  /// In en, this message translates to:
  /// **'Followers'**
  String get accountFollowers;

  /// Follower count on a creator search result.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No followers} =1{1 follower} other{{count} followers}}'**
  String accountFollowersCount(int count);

  /// Accessible follower statistic for the profile.
  ///
  /// In en, this message translates to:
  /// **'{compactCount} Followers'**
  String accountFollowersCountLabel(String compactCount);

  /// Empty state message for the followers list.
  ///
  /// In en, this message translates to:
  /// **'People who follow this account will show up here.'**
  String get accountFollowersEmptyMessage;

  /// Following count label on a profile.
  ///
  /// In en, this message translates to:
  /// **'Following'**
  String get accountFollowing;

  /// Accessible follower statistic for accounts the profile follows.
  ///
  /// In en, this message translates to:
  /// **'{compactCount} Following'**
  String accountFollowingCountLabel(String compactCount);

  /// Empty state message for the following list.
  ///
  /// In en, this message translates to:
  /// **'Accounts followed from here will show up here.'**
  String get accountFollowingEmptyMessage;

  /// Subtitle for clearing learned taste.
  ///
  /// In en, this message translates to:
  /// **'Forget what your feed learned from you'**
  String get accountForgetFeedLearned;

  /// Section heading for Prism catalogue results.
  ///
  /// In en, this message translates to:
  /// **'From Prism'**
  String get accountFromPrism;

  /// Message shown when a user reaches the daily gift limit.
  ///
  /// In en, this message translates to:
  /// **'Gift limit reached for now. Try again tomorrow.'**
  String get accountGiftLimitReached;

  /// Gift pass sheet explanation.
  ///
  /// In en, this message translates to:
  /// **'{recipientName} gets every premium collection until tomorrow. Walls that creators sell are not included. Costs {price} coins.'**
  String accountGiftPassMessage(String recipientName, int price);

  /// Gift pass sheet title.
  ///
  /// In en, this message translates to:
  /// **'Gift a 24-hour Pro pass'**
  String get accountGiftPassTitle;

  /// Tooltip for gifting a Pro pass.
  ///
  /// In en, this message translates to:
  /// **'Gift a 24 h pass'**
  String get accountGiftPassTooltip;

  /// Message shown when an account is too new to send gifts.
  ///
  /// In en, this message translates to:
  /// **'Gifts open when your account is 7 days old.'**
  String get accountGiftsOpenAfterSevenDays;

  /// Line above the disabled Send gift button on a new account. The date has a time.
  ///
  /// In en, this message translates to:
  /// **'Gifts open when your account is 7 days old. For you, that is {date}.'**
  String accountGiftsOpenOn(String date);

  /// Settings row for haptic feedback.
  ///
  /// In en, this message translates to:
  /// **'Haptic feedback'**
  String get accountHapticFeedback;

  /// Settings group heading for support and app info.
  ///
  /// In en, this message translates to:
  /// **'Help'**
  String get accountHelp;

  /// Set action option for applying to both screens.
  ///
  /// In en, this message translates to:
  /// **'Home and lock screens'**
  String get accountHomeAndLockScreens;

  /// Set action option for applying to the home screen.
  ///
  /// In en, this message translates to:
  /// **'Home screen'**
  String get accountHomeScreen;

  /// Button that opens the invite link the person copied.
  ///
  /// In en, this message translates to:
  /// **'I have an invite'**
  String get accountHaveInvite;

  /// Invite friends page title.
  ///
  /// In en, this message translates to:
  /// **'Invite friends'**
  String get accountInviteFriends;

  /// Error shown when invite-link generation fails.
  ///
  /// In en, this message translates to:
  /// **'Could not create your invite link.'**
  String get accountInviteLinkCouldNotCreate;

  /// Who an invite counts for and how many invites pay coins.
  ///
  /// In en, this message translates to:
  /// **'Counts for friends who are new to Prism. Up to {perDay} a day and {total} in total.'**
  String accountInviteLimits(int perDay, int total);

  /// Toast when the clipboard has no Prism link.
  ///
  /// In en, this message translates to:
  /// **'Copy the invite link first, then tap here again.'**
  String get accountInvitePasteEmpty;

  /// Referral reward headline.
  ///
  /// In en, this message translates to:
  /// **'Give {coins}, get {coins}'**
  String accountInviteRewardHeadline(int coins);

  /// Referral reward explanation.
  ///
  /// In en, this message translates to:
  /// **'Your friend gets {coins} coins when they join. You get {coins} too.'**
  String accountInviteRewardMessage(int coins);

  /// Error shown when the invite share sheet cannot open.
  ///
  /// In en, this message translates to:
  /// **'Unable to share invite right now.'**
  String get accountInviteShareFailed;

  /// Share message for Prism on iOS.
  ///
  /// In en, this message translates to:
  /// **'Fall in love with your phone\'s personalization again! Check out Prism -\n{url}'**
  String accountIosSharePitch(String url);

  /// Dismiss action label for profile completeness prompt.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get accountLater;

  /// Latest sort option.
  ///
  /// In en, this message translates to:
  /// **'Latest'**
  String get accountLatest;

  /// Success message after clearing learned taste.
  ///
  /// In en, this message translates to:
  /// **'Learned taste cleared.'**
  String get accountLearnedTasteCleared;

  /// Drawer menu item for the wallpaper library.
  ///
  /// In en, this message translates to:
  /// **'Library'**
  String get accountLibrary;

  /// Subtitle describing theme choices.
  ///
  /// In en, this message translates to:
  /// **'Light, dark and accent colour'**
  String get accountLightDarkAccentColour;

  /// Link type label.
  ///
  /// In en, this message translates to:
  /// **'Link'**
  String get accountLink;

  /// Success toast after copying an invite link.
  ///
  /// In en, this message translates to:
  /// **'Link copied'**
  String get accountLinkCopied;

  /// Profile link type picker title.
  ///
  /// In en, this message translates to:
  /// **'Link type'**
  String get accountLinkType;

  /// Profile link provider label.
  ///
  /// In en, this message translates to:
  /// **'Behance'**
  String get accountLinkTypeBehance;

  /// Profile link provider label.
  ///
  /// In en, this message translates to:
  /// **'bio.link'**
  String get accountLinkTypeBioLink;

  /// Profile link provider label.
  ///
  /// In en, this message translates to:
  /// **'Buy Me a Coffee'**
  String get accountLinkTypeBuyMeACoffee;

  /// Profile link type label for a user-supplied URL.
  ///
  /// In en, this message translates to:
  /// **'Custom link'**
  String get accountLinkTypeCustom;

  /// Profile link provider label.
  ///
  /// In en, this message translates to:
  /// **'DeviantArt'**
  String get accountLinkTypeDeviantArt;

  /// Profile link provider label.
  ///
  /// In en, this message translates to:
  /// **'Dribbble'**
  String get accountLinkTypeDribbble;

  /// Profile link type label for an email address.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get accountLinkTypeEmail;

  /// Profile link provider label.
  ///
  /// In en, this message translates to:
  /// **'GitHub'**
  String get accountLinkTypeGithub;

  /// Profile link provider label.
  ///
  /// In en, this message translates to:
  /// **'GitLab'**
  String get accountLinkTypeGitlab;

  /// Profile link provider label.
  ///
  /// In en, this message translates to:
  /// **'Instagram'**
  String get accountLinkTypeInstagram;

  /// Profile link provider label.
  ///
  /// In en, this message translates to:
  /// **'LinkedIn'**
  String get accountLinkTypeLinkedin;

  /// Profile link provider label.
  ///
  /// In en, this message translates to:
  /// **'Linktree'**
  String get accountLinkTypeLinktree;

  /// Profile link provider label.
  ///
  /// In en, this message translates to:
  /// **'Medium'**
  String get accountLinkTypeMedium;

  /// Profile link provider label.
  ///
  /// In en, this message translates to:
  /// **'Patreon'**
  String get accountLinkTypePatreon;

  /// Profile link provider label.
  ///
  /// In en, this message translates to:
  /// **'PayPal'**
  String get accountLinkTypePaypal;

  /// Profile link provider label.
  ///
  /// In en, this message translates to:
  /// **'Reddit'**
  String get accountLinkTypeReddit;

  /// Accessible label for a profile link type selector.
  ///
  /// In en, this message translates to:
  /// **'Link type, {name}'**
  String accountLinkTypeSemanticLabel(String name);

  /// Profile link provider label.
  ///
  /// In en, this message translates to:
  /// **'Spotify'**
  String get accountLinkTypeSpotify;

  /// Profile link provider label.
  ///
  /// In en, this message translates to:
  /// **'Telegram'**
  String get accountLinkTypeTelegram;

  /// Profile link provider label.
  ///
  /// In en, this message translates to:
  /// **'Trello'**
  String get accountLinkTypeTrello;

  /// Profile link provider label.
  ///
  /// In en, this message translates to:
  /// **'Twitch'**
  String get accountLinkTypeTwitch;

  /// Profile link provider label.
  ///
  /// In en, this message translates to:
  /// **'Twitter'**
  String get accountLinkTypeTwitter;

  /// Profile link provider label.
  ///
  /// In en, this message translates to:
  /// **'Unsplash'**
  String get accountLinkTypeUnsplash;

  /// Profile link provider label.
  ///
  /// In en, this message translates to:
  /// **'YouTube'**
  String get accountLinkTypeYoutube;

  /// Settings item for live wallpapers.
  ///
  /// In en, this message translates to:
  /// **'Live wallpapers'**
  String get accountLiveWallpapers;

  /// Loading state title while team contributors load.
  ///
  /// In en, this message translates to:
  /// **'Loading the team'**
  String get accountLoadingTeam;

  /// Set action option for applying to the lock screen.
  ///
  /// In en, this message translates to:
  /// **'Lock screen'**
  String get accountLockScreen;

  /// Action label for signing out.
  ///
  /// In en, this message translates to:
  /// **'Log out'**
  String get accountLogOut;

  /// Confirmation title for signing out from the profile drawer.
  ///
  /// In en, this message translates to:
  /// **'Log out of Prism?'**
  String get accountLogOutOfPrismQuestion;

  /// Confirmation title for signing out.
  ///
  /// In en, this message translates to:
  /// **'Log out?'**
  String get accountLogOutQuestion;

  /// Explanation shown before signing out.
  ///
  /// In en, this message translates to:
  /// **'Signing out clears history and learned taste on this device. Favourites, coins and profile stay with your account.'**
  String get accountLogoutConfirmation;

  /// Error shown when signing out fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t log out. Try again.'**
  String get accountLogoutFailed;

  /// Subtitle for the debug panel settings item.
  ///
  /// In en, this message translates to:
  /// **'Logs, network, tools and storage'**
  String get accountLogsNetworkToolsStorage;

  /// About page footer text.
  ///
  /// In en, this message translates to:
  /// **'Made with ❤ in India with Flutter!'**
  String get accountMadeWithLoveInIndia;

  /// Subtitle for the blocked accounts settings row.
  ///
  /// In en, this message translates to:
  /// **'Manage people you have blocked'**
  String get accountManageBlockedPeople;

  /// Action label for managing a subscription.
  ///
  /// In en, this message translates to:
  /// **'Manage subscription'**
  String get accountManageSubscription;

  /// Profile menu tooltip.
  ///
  /// In en, this message translates to:
  /// **'Menu'**
  String get accountMenu;

  /// Minimum resolution filter heading.
  ///
  /// In en, this message translates to:
  /// **'Min resolution'**
  String get accountMinResolution;

  /// Tooltip for additional profile links.
  ///
  /// In en, this message translates to:
  /// **'More links'**
  String get accountMoreLinks;

  /// Profile options menu tooltip.
  ///
  /// In en, this message translates to:
  /// **'More options'**
  String get accountMoreOptions;

  /// Subtitle describing live wallpapers.
  ///
  /// In en, this message translates to:
  /// **'Moving gradients, motion and video'**
  String get accountMovingGradientsMotionVideo;

  /// Filter for the user's selected accent colour.
  ///
  /// In en, this message translates to:
  /// **'My accent'**
  String get accountMyAccent;

  /// Empty state title for the blocked accounts page.
  ///
  /// In en, this message translates to:
  /// **'No blocked accounts'**
  String get accountNoBlockedAccounts;

  /// Empty state when no team contributors are available.
  ///
  /// In en, this message translates to:
  /// **'No contributors to show yet.'**
  String get accountNoContributors;

  /// Empty state title when creator search has no results.
  ///
  /// In en, this message translates to:
  /// **'No creators found'**
  String get accountNoCreatorsFound;

  /// Info message when there are no downloads to delete.
  ///
  /// In en, this message translates to:
  /// **'You have no downloads to remove.'**
  String get accountNoDownloadsToRemove;

  /// Empty state title for a profile with no followers.
  ///
  /// In en, this message translates to:
  /// **'No followers yet'**
  String get accountNoFollowersYet;

  /// Message when restore finds no purchases.
  ///
  /// In en, this message translates to:
  /// **'No purchases for this sign-in. If you bought Pro before, sign in with the account you used then.'**
  String get accountNoPurchasesToRestore;

  /// Error when the store has the purchase but it belongs to a different Prism account.
  ///
  /// In en, this message translates to:
  /// **'This purchase belongs to another Prism account. Sign in with the account you bought it with.'**
  String get accountPurchaseOnOtherSignIn;

  /// Empty state title when a follower or following list has no results.
  ///
  /// In en, this message translates to:
  /// **'No results'**
  String get accountNoResults;

  /// Empty state naming the active wallpaper filters.
  ///
  /// In en, this message translates to:
  /// **'No {filters} wallpapers found'**
  String accountNoWallpapersForFilters(String filters);

  /// Empty state when a query and filters return no wallpapers.
  ///
  /// In en, this message translates to:
  /// **'No wallpapers found for {query} with the selected filters.'**
  String accountNoWallpapersForQueryWithFilters(String query);

  /// Empty state for wallpaper search.
  ///
  /// In en, this message translates to:
  /// **'No wallpapers found'**
  String get accountNoWallpapersFound;

  /// Empty state for a wallpaper search query.
  ///
  /// In en, this message translates to:
  /// **'No wallpapers found for {query}'**
  String accountNoWallpapersFoundForQuery(String query);

  /// Empty state title when a creator has no wallpapers.
  ///
  /// In en, this message translates to:
  /// **'No wallpapers yet'**
  String get accountNoWallpapersYet;

  /// Empty state text for a username search.
  ///
  /// In en, this message translates to:
  /// **'Nobody matches \"{query}\". Try a different username.'**
  String accountNobodyMatchesUsername(String query);

  /// Gift failure message when the user lacks coins.
  ///
  /// In en, this message translates to:
  /// **'Not enough coins. Earn coins in Rewards.'**
  String get accountNotEnoughCoinsEarnInRewards;

  /// Empty state title for a profile that follows no accounts.
  ///
  /// In en, this message translates to:
  /// **'Not following anyone yet'**
  String get accountNotFollowingAnyoneYet;

  /// Sync status label for a blocked account.
  ///
  /// In en, this message translates to:
  /// **'Not synced'**
  String get accountNotSynced;

  /// Info message when there are no learned taste signals.
  ///
  /// In en, this message translates to:
  /// **'Prism has not learned anything yet.'**
  String get accountNothingLearnedYet;

  /// Settings item for notification preferences.
  ///
  /// In en, this message translates to:
  /// **'Notification preferences'**
  String get accountNotificationPreferences;

  /// Subtitle describing notification categories.
  ///
  /// In en, this message translates to:
  /// **'Wall of the Day, followers, posts and more'**
  String get accountNotificationTypes;

  /// Settings group heading for notifications.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get accountNotifications;

  /// Accessible label for the signed-in settings account card.
  ///
  /// In en, this message translates to:
  /// **'Open your profile'**
  String get accountOpenYourProfile;

  /// Accessibility announcement when opening the profile editor.
  ///
  /// In en, this message translates to:
  /// **'Opening profile editor'**
  String get accountOpeningProfileEditor;

  /// Notification campaign route section title.
  ///
  /// In en, this message translates to:
  /// **'Opens'**
  String get accountOpens;

  /// About page section heading for contributors.
  ///
  /// In en, this message translates to:
  /// **'Other Contributors'**
  String get accountOtherContributors;

  /// Success toast after gifting a Pro pass.
  ///
  /// In en, this message translates to:
  /// **'Pass sent to {name}.'**
  String accountPassSentToPerson(String name);

  /// Message shown when the recipient already has Pro.
  ///
  /// In en, this message translates to:
  /// **'{name} already has Pro.'**
  String accountPersonAlreadyHasPro(String name);

  /// Settings group heading for personalization options.
  ///
  /// In en, this message translates to:
  /// **'Personalise'**
  String get accountPersonalise;

  /// Portrait-only wallpaper filter label.
  ///
  /// In en, this message translates to:
  /// **'Portrait only'**
  String get accountPortraitOnly;

  /// Premium benefits description for subscribers.
  ///
  /// In en, this message translates to:
  /// **'You have every premium wallpaper, free downloads and free filters.'**
  String get accountPremiumBenefitsActive;

  /// Premium benefits description for non-subscribers.
  ///
  /// In en, this message translates to:
  /// **'Unlock premium wallpapers, free downloads and free filters.'**
  String get accountPremiumBenefitsInactive;

  /// Notification campaign preview section title.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get accountPreview;

  /// Subtitle for the privacy policy link on the About page.
  ///
  /// In en, this message translates to:
  /// **'How Prism handles your data'**
  String get accountPrismListPrivacySubtitle;

  /// Prism Pro drawer heading.
  ///
  /// In en, this message translates to:
  /// **'Prism Pro'**
  String get accountPrismPro;

  /// About page action to view the privacy policy.
  ///
  /// In en, this message translates to:
  /// **'Privacy policy'**
  String get accountPrivacyAction;

  /// Settings group heading for privacy and data controls.
  ///
  /// In en, this message translates to:
  /// **'Privacy and data'**
  String get accountPrivacyAndData;

  /// Privacy policy link label.
  ///
  /// In en, this message translates to:
  /// **'Privacy policy'**
  String get accountPrivacyPolicy;

  /// Premium badge label in settings and profile wallpapers.
  ///
  /// In en, this message translates to:
  /// **'Pro'**
  String get accountProBadge;

  /// Accessibility label for a premium wallpaper badge.
  ///
  /// In en, this message translates to:
  /// **'Pro wallpaper'**
  String get accountProWallpaperSemantics;

  /// Prompt shown with the problem report attachment.
  ///
  /// In en, this message translates to:
  /// **'Please describe what went wrong. The report file has the details.'**
  String get accountProblemReportSharePrompt;

  /// Subject for the problem report share sheet.
  ///
  /// In en, this message translates to:
  /// **'Prism problem report'**
  String get accountProblemReportShareSubject;

  /// Profile page title.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get accountProfile;

  /// Error title when a public profile is unavailable.
  ///
  /// In en, this message translates to:
  /// **'Profile not available'**
  String get accountProfileNotAvailable;

  /// Empty state explanation when a profile is unavailable.
  ///
  /// In en, this message translates to:
  /// **'This user is inactive on the latest version of Prism, so their profile cannot be shown.'**
  String get accountProfileNotAvailableBody;

  /// Profile completeness prompt message.
  ///
  /// In en, this message translates to:
  /// **'Your profile is {percent}% complete. Finish it to earn {coins} Prism coins.'**
  String accountProfileNudgeMessage(int percent, int coins);

  /// Accessible description of profile completion progress.
  ///
  /// In en, this message translates to:
  /// **'Profile {percent}% complete'**
  String accountProfilePercentComplete(int percent);

  /// Accessible profile row label with a username.
  ///
  /// In en, this message translates to:
  /// **'{name}, @{username}'**
  String accountProfilePersonSemantics(String name, String username);

  /// Sign-in prompt feature name for profiles.
  ///
  /// In en, this message translates to:
  /// **'profiles'**
  String get accountProfiles;

  /// Settings group heading for purchases.
  ///
  /// In en, this message translates to:
  /// **'Purchases'**
  String get accountPurchases;

  /// Success toast after restoring purchases.
  ///
  /// In en, this message translates to:
  /// **'Purchases restored.'**
  String get accountPurchasesRestored;

  /// Toast after a restore when the store has the purchase but the server has not confirmed Pro yet.
  ///
  /// In en, this message translates to:
  /// **'Purchases restored. Pro can take a minute to unlock.'**
  String get accountPurchasesRestoredPending;

  /// Settings item for Quick Settings tiles.
  ///
  /// In en, this message translates to:
  /// **'Quick tiles'**
  String get accountQuickTiles;

  /// About page action to rate Prism.
  ///
  /// In en, this message translates to:
  /// **'Rate'**
  String get accountRateApp;

  /// Search history section heading.
  ///
  /// In en, this message translates to:
  /// **'Recent searches'**
  String get accountRecentSearches;

  /// Relevance sort option.
  ///
  /// In en, this message translates to:
  /// **'Relevance'**
  String get accountRelevance;

  /// Subtitle for clearing favourite wallpapers.
  ///
  /// In en, this message translates to:
  /// **'Remove all favourite wallpapers'**
  String get accountRemoveAllFavouriteWallpapers;

  /// Cover photo removal tooltip.
  ///
  /// In en, this message translates to:
  /// **'Remove cover photo'**
  String get accountRemoveCoverPhoto;

  /// Subtitle for clearing downloads when file count is unavailable.
  ///
  /// In en, this message translates to:
  /// **'Remove files from Downloads; saved offline copies stay'**
  String get accountRemoveFilesDownloadsOfflineStay;

  /// Remove profile link tooltip.
  ///
  /// In en, this message translates to:
  /// **'Remove link'**
  String get accountRemoveLink;

  /// Button that removes a custom profile photo.
  ///
  /// In en, this message translates to:
  /// **'Remove photo'**
  String get accountRemovePhoto;

  /// Action label for removing saved offline wallpapers.
  ///
  /// In en, this message translates to:
  /// **'Remove saved offline'**
  String get accountRemoveSavedOffline;

  /// Confirmation message before removing saved offline wallpapers.
  ///
  /// In en, this message translates to:
  /// **'{size} of retained offline originals are removed. Downloads, drafts and catalog data stay untouched.'**
  String accountRemoveSavedOfflineCountMessage(String size);

  /// Confirmation message when retained offline storage size is unavailable.
  ///
  /// In en, this message translates to:
  /// **'Remove retained offline originals from this device. Downloads, drafts and catalog data stay untouched.'**
  String get accountRemoveSavedOfflineMessage;

  /// Confirmation title for removing offline wallpapers.
  ///
  /// In en, this message translates to:
  /// **'Remove saved offline wallpapers?'**
  String get accountRemoveSavedOfflineQuestion;

  /// Title for the report problem sheet and settings row.
  ///
  /// In en, this message translates to:
  /// **'Report a problem'**
  String get accountReportAProblem;

  /// Subtitle for reporting a problem.
  ///
  /// In en, this message translates to:
  /// **'Send a bug report to the Prism team'**
  String get accountReportProblemSubtitle;

  /// Profile menu report action label.
  ///
  /// In en, this message translates to:
  /// **'Report user'**
  String get accountReportUser;

  /// Action label that clears all wallpaper search filters.
  ///
  /// In en, this message translates to:
  /// **'Reset filters'**
  String get accountResetFilters;

  /// 1080p minimum resolution filter option.
  ///
  /// In en, this message translates to:
  /// **'1080p'**
  String get accountResolution1080;

  /// 1440p minimum resolution filter option.
  ///
  /// In en, this message translates to:
  /// **'1440p'**
  String get accountResolution1440;

  /// 4K minimum resolution filter option.
  ///
  /// In en, this message translates to:
  /// **'4K'**
  String get accountResolution4k;

  /// Settings item for restoring purchases.
  ///
  /// In en, this message translates to:
  /// **'Restore purchases'**
  String get accountRestorePurchases;

  /// Progress toast while restoring purchases.
  ///
  /// In en, this message translates to:
  /// **'Restoring purchases…'**
  String get accountRestoringPurchases;

  /// Retry action label.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get accountRetry;

  /// Subtitle for ad privacy choices.
  ///
  /// In en, this message translates to:
  /// **'Review or change your ad consent'**
  String get accountReviewOrChangeAdConsent;

  /// Settings row for checking wallpaper submissions.
  ///
  /// In en, this message translates to:
  /// **'Review status'**
  String get accountReviewStatus;

  /// Subtitle for admin moderation.
  ///
  /// In en, this message translates to:
  /// **'Review submitted content'**
  String get accountReviewSubmittedContent;

  /// Subtitle for exporting favourites.
  ///
  /// In en, this message translates to:
  /// **'Save a copy of your favourites as a file'**
  String get accountSaveFavouritesAsFile;

  /// Settings row for retained offline wallpapers.
  ///
  /// In en, this message translates to:
  /// **'Saved offline'**
  String get accountSavedOffline;

  /// Success message after removing saved offline wallpapers.
  ///
  /// In en, this message translates to:
  /// **'Saved offline wallpapers removed.'**
  String get accountSavedOfflineRemoved;

  /// Settings subtitle when retained offline storage size is unavailable.
  ///
  /// In en, this message translates to:
  /// **'Storage unavailable · {limit} MiB limit'**
  String accountSavedOfflineStorageUnavailable(int limit);

  /// Settings subtitle showing retained offline storage usage.
  ///
  /// In en, this message translates to:
  /// **'{size} used · {limit} MiB limit'**
  String accountSavedOfflineStorageUsed(String size, int limit);

  /// Label for downloaded results saved on this device.
  ///
  /// In en, this message translates to:
  /// **'Saved on this device'**
  String get accountSavedOnThisDevice;

  /// Wallpaper search page title.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get accountSearch;

  /// Hint for searching a profile's followers or following.
  ///
  /// In en, this message translates to:
  /// **'Search by username'**
  String get accountSearchByUsername;

  /// Creator search field hint.
  ///
  /// In en, this message translates to:
  /// **'Search creators'**
  String get accountSearchCreators;

  /// Initial hint on the creator search page.
  ///
  /// In en, this message translates to:
  /// **'Search creators by name'**
  String get accountSearchCreatorsByName;

  /// Wallpaper search filters heading.
  ///
  /// In en, this message translates to:
  /// **'Filters'**
  String get accountSearchFilters;

  /// Subtitle for creator search entry.
  ///
  /// In en, this message translates to:
  /// **'Search Prism users by name'**
  String get accountSearchPrismUsersByName;

  /// Wallpaper search field hint.
  ///
  /// In en, this message translates to:
  /// **'Search wallpapers'**
  String get accountSearchWallpapers;

  /// Subtitle for the changelog menu item.
  ///
  /// In en, this message translates to:
  /// **'See the changelog'**
  String get accountSeeChangelog;

  /// Send gift action label.
  ///
  /// In en, this message translates to:
  /// **'Send gift'**
  String get accountSendGift;

  /// Subtitle for the share profile settings row.
  ///
  /// In en, this message translates to:
  /// **'Send a link to your Prism profile'**
  String get accountSendProfileLink;

  /// Subtitle for the Quick Tiles guide.
  ///
  /// In en, this message translates to:
  /// **'Set up your Quick Settings tiles'**
  String get accountSetUpQuickTiles;

  /// Profile completeness step for setting a username.
  ///
  /// In en, this message translates to:
  /// **'Set username'**
  String get accountSetUsername;

  /// Settings action label.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get accountSettings;

  /// Share invite action label.
  ///
  /// In en, this message translates to:
  /// **'Share invite'**
  String get accountShareInvite;

  /// Menu item for sharing the Prism app.
  ///
  /// In en, this message translates to:
  /// **'Share Prism'**
  String get accountSharePrism;

  /// Subtitle for the share Prism menu item.
  ///
  /// In en, this message translates to:
  /// **'Send a link to a friend'**
  String get accountSharePrismFriendSubtitle;

  /// Drawer menu item for sharing a profile.
  ///
  /// In en, this message translates to:
  /// **'Share profile'**
  String get accountShareProfile;

  /// Error shown when sharing a profile link fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t create the link. Try again.'**
  String get accountShareProfileLinkFailed;

  /// Settings row for sharing a profile link.
  ///
  /// In en, this message translates to:
  /// **'Share your profile'**
  String get accountShareYourProfile;

  /// Settings row for the Prism shop.
  ///
  /// In en, this message translates to:
  /// **'Shop'**
  String get accountShop;

  /// Content preference for anime wallpapers.
  ///
  /// In en, this message translates to:
  /// **'Show anime wallpapers'**
  String get accountShowAnimeWallpapers;

  /// Content preference for mature wallpapers.
  ///
  /// In en, this message translates to:
  /// **'Show sketchy wallpapers'**
  String get accountShowSketchyWallpapers;

  /// Sign-in action label.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get accountSignIn;

  /// Error shown when account deletion requires recent authentication.
  ///
  /// In en, this message translates to:
  /// **'Please sign out and sign in again, then try deleting your account.'**
  String get accountSignInAgainToDelete;

  /// Benefits message on the signed-out settings card.
  ///
  /// In en, this message translates to:
  /// **'Sign in to keep your favourites, coins and profile'**
  String get accountSignInBenefits;

  /// Hint shown when the user must sign in to get an invite link.
  ///
  /// In en, this message translates to:
  /// **'Sign in to get your invite link.'**
  String get accountSignInForInviteLink;

  /// Heading for the signed-out settings account card.
  ///
  /// In en, this message translates to:
  /// **'Sign in to Prism'**
  String get accountSignInToPrism;

  /// About page social link label for GitHub.
  ///
  /// In en, this message translates to:
  /// **'GitHub'**
  String get accountSocialGithub;

  /// About page social link label for Instagram.
  ///
  /// In en, this message translates to:
  /// **'Instagram'**
  String get accountSocialInstagram;

  /// About page social link label for Telegram.
  ///
  /// In en, this message translates to:
  /// **'Telegram'**
  String get accountSocialTelegram;

  /// About page social link label for Twitter.
  ///
  /// In en, this message translates to:
  /// **'Twitter'**
  String get accountSocialTwitter;

  /// Generic error shown when account deletion fails.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Try again.'**
  String get accountSomethingWentWrongTryAgain;

  /// Wallpaper search sort heading.
  ///
  /// In en, this message translates to:
  /// **'Sort'**
  String get accountSort;

  /// Settings group heading for storage management.
  ///
  /// In en, this message translates to:
  /// **'Storage'**
  String get accountStorage;

  /// Localized byte size shown in account storage messages.
  ///
  /// In en, this message translates to:
  /// **'{size} B'**
  String accountStorageSizeBytes(String size);

  /// Localized gigabyte size shown in account storage messages.
  ///
  /// In en, this message translates to:
  /// **'{size} GB'**
  String accountStorageSizeGigabytes(String size);

  /// Localized kilobyte size shown in account storage messages.
  ///
  /// In en, this message translates to:
  /// **'{size} KB'**
  String accountStorageSizeKilobytes(String size);

  /// Localized megabyte size shown in account storage messages.
  ///
  /// In en, this message translates to:
  /// **'{size} MB'**
  String accountStorageSizeMegabytes(String size);

  /// Description of the Depth Effect filter.
  ///
  /// In en, this message translates to:
  /// **'Subject can sit in front of the clock'**
  String get accountSubjectCanSitInFrontOfClock;

  /// Description of Depth Effect wallpapers.
  ///
  /// In en, this message translates to:
  /// **'Subject in front of the clock'**
  String get accountSubjectInFrontOfClock;

  /// Terms of use link label.
  ///
  /// In en, this message translates to:
  /// **'Terms'**
  String get accountTerms;

  /// About page action to view the terms of use.
  ///
  /// In en, this message translates to:
  /// **'Terms of use'**
  String get accountTermsAction;

  /// Accessible onboarding legal agreement label.
  ///
  /// In en, this message translates to:
  /// **'By continuing you agree to the {terms} and {privacy}'**
  String accountTermsAgreementSemanticLabel(String terms, String privacy);

  /// Terms of use link label.
  ///
  /// In en, this message translates to:
  /// **'Terms of use'**
  String get accountTermsOfUse;

  /// About page team section heading.
  ///
  /// In en, this message translates to:
  /// **'The Team'**
  String get accountTheTeam;

  /// Settings row for appearance themes.
  ///
  /// In en, this message translates to:
  /// **'Themes'**
  String get accountThemes;

  /// Subtitle for the shop settings row.
  ///
  /// In en, this message translates to:
  /// **'Themes, icons, frames'**
  String get accountThemesIconsFrames;

  /// Fallback name used in follow result messages.
  ///
  /// In en, this message translates to:
  /// **'this user'**
  String get accountThisUser;

  /// Top sort option.
  ///
  /// In en, this message translates to:
  /// **'Top'**
  String get accountTop;

  /// Subtitle for the review status settings row.
  ///
  /// In en, this message translates to:
  /// **'Track your submitted wallpapers'**
  String get accountTrackSubmittedWallpapers;

  /// Search discovery section heading.
  ///
  /// In en, this message translates to:
  /// **'Trending now'**
  String get accountTrendingNow;

  /// Retry action label.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get accountTryAgain;

  /// Hint when filters return no wallpapers.
  ///
  /// In en, this message translates to:
  /// **'Try fewer filters.'**
  String get accountTryFewerFilters;

  /// Hint when a wallpaper search returns no results.
  ///
  /// In en, this message translates to:
  /// **'Try a shorter or a different word.'**
  String get accountTryShorterOrDifferentWord;

  /// Action label for unblocking an account.
  ///
  /// In en, this message translates to:
  /// **'Unblock'**
  String get accountUnblock;

  /// Confirmation message for unblocking an account.
  ///
  /// In en, this message translates to:
  /// **'Their posts will appear in your feed again.'**
  String get accountUnblockUserMessage;

  /// Confirmation title for unblocking an account.
  ///
  /// In en, this message translates to:
  /// **'Unblock {name}?'**
  String accountUnblockUserTitle(String name);

  /// Unfollow action tooltip.
  ///
  /// In en, this message translates to:
  /// **'Unfollow'**
  String get accountUnfollow;

  /// Accessible unfollow action label for a profile.
  ///
  /// In en, this message translates to:
  /// **'Unfollow {name}'**
  String accountUnfollowPerson(String name);

  /// Success toast after unfollowing a profile.
  ///
  /// In en, this message translates to:
  /// **'Unfollowed {name}!'**
  String accountUnfollowedPerson(String name);

  /// Premium purchase subtitle.
  ///
  /// In en, this message translates to:
  /// **'Unlimited uploads and filters'**
  String get accountUnlimitedUploadsFilters;

  /// Empty state body on the owner's empty wallpaper gallery.
  ///
  /// In en, this message translates to:
  /// **'Upload your first wallpaper to start your gallery.'**
  String get accountUploadFirstWallpaper;

  /// Subtitle for the Shortcuts guide settings row.
  ///
  /// In en, this message translates to:
  /// **'Use a Shortcuts automation'**
  String get accountUseShortcutsAutomation;

  /// Success message after blocking an account.
  ///
  /// In en, this message translates to:
  /// **'Blocked {name}'**
  String accountUserBlocked(String name);

  /// Success message after unblocking an account.
  ///
  /// In en, this message translates to:
  /// **'Unblocked'**
  String get accountUserUnblocked;

  /// Accessible label for the app version.
  ///
  /// In en, this message translates to:
  /// **'Version {version}'**
  String accountVersionLabel(String version);

  /// Subtitle for haptic feedback setting.
  ///
  /// In en, this message translates to:
  /// **'Vibrate on taps and actions'**
  String get accountVibrateOnTapsAndActions;

  /// Sync status label for a blocked account.
  ///
  /// In en, this message translates to:
  /// **'Waiting to sync'**
  String get accountWaitingToSync;

  /// Settings item for wallpaper history.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper history'**
  String get accountWallpaperHistory;

  /// Short About page description of Prism.
  ///
  /// In en, this message translates to:
  /// **'A feature-rich wallpaper manager.'**
  String get accountWallpaperManagerTagline;

  /// About page subtitle naming wallpaper providers.
  ///
  /// In en, this message translates to:
  /// **'Prism uses Wallhaven and Pexels for wallpapers'**
  String get accountWallpaperSourceNames;

  /// About page section title for wallpaper providers.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper sources'**
  String get accountWallpaperSources;

  /// About page explanation of wallpaper providers.
  ///
  /// In en, this message translates to:
  /// **'Prism uses these services to bring you wallpapers.'**
  String get accountWallpaperSourcesMessage;

  /// Subtitle for wallpaper history.
  ///
  /// In en, this message translates to:
  /// **'Wallpapers you set before'**
  String get accountWallpapersSetBefore;

  /// Menu item for the release changelog.
  ///
  /// In en, this message translates to:
  /// **'What\'s new'**
  String get accountWhatsNew;

  /// About page action to view changes.
  ///
  /// In en, this message translates to:
  /// **'What\'s new'**
  String get accountWhatsNewAction;

  /// Profile completeness step for writing a bio.
  ///
  /// In en, this message translates to:
  /// **'Write bio'**
  String get accountWriteBio;

  /// Message shown on a profile blocked by the viewer.
  ///
  /// In en, this message translates to:
  /// **'You blocked {name}'**
  String accountYouBlockedUser(String name);

  /// Drawer section heading for the user's content.
  ///
  /// In en, this message translates to:
  /// **'Your content'**
  String get accountYourContent;

  /// Sign-in prompt feature name for the user's profile.
  ///
  /// In en, this message translates to:
  /// **'your profile'**
  String get accountYourProfile;

  /// No description provided for @actionCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get actionCancel;

  /// No description provided for @actionClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get actionClose;

  /// No description provided for @actionDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get actionDone;

  /// No description provided for @actionRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get actionRetry;

  /// Moderator-facing status for an approved wall with a scheduled release.
  ///
  /// In en, this message translates to:
  /// **'Approved. Releases {when}'**
  String adminReleaseApproved(String when);

  /// Moderator-facing label for the release time the creator asked for, shown before approval.
  ///
  /// In en, this message translates to:
  /// **'Creator release: {when}'**
  String adminReleaseRequested(String when);

  /// No description provided for @adminAllCaughtUp.
  ///
  /// In en, this message translates to:
  /// **'All caught up'**
  String get adminAllCaughtUp;

  /// No description provided for @adminAllUsers.
  ///
  /// In en, this message translates to:
  /// **'All users'**
  String get adminAllUsers;

  /// No description provided for @adminAnnouncementInbox.
  ///
  /// In en, this message translates to:
  /// **'Announcement (inbox)'**
  String get adminAnnouncementInbox;

  /// No description provided for @adminAnonymous.
  ///
  /// In en, this message translates to:
  /// **'Anonymous'**
  String get adminAnonymous;

  /// No description provided for @adminApprovalFailed.
  ///
  /// In en, this message translates to:
  /// **'Approval failed. Check your connection, then try again.'**
  String get adminApprovalFailed;

  /// No description provided for @adminApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve'**
  String get adminApprove;

  /// No description provided for @adminApproved.
  ///
  /// In en, this message translates to:
  /// **'Approved'**
  String get adminApproved;

  /// No description provided for @adminBackToReviewList.
  ///
  /// In en, this message translates to:
  /// **'Back to the review list'**
  String get adminBackToReviewList;

  /// No description provided for @adminBatchActionFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not complete this review action. Try again.'**
  String get adminBatchActionFailed;

  /// No description provided for @adminBatchComplete.
  ///
  /// In en, this message translates to:
  /// **'Batch complete'**
  String get adminBatchComplete;

  /// No description provided for @adminBodyLabel.
  ///
  /// In en, this message translates to:
  /// **'Body'**
  String get adminBodyLabel;

  /// No description provided for @adminBodyRequired.
  ///
  /// In en, this message translates to:
  /// **'Body is required'**
  String get adminBodyRequired;

  /// No description provided for @adminBy.
  ///
  /// In en, this message translates to:
  /// **'By'**
  String get adminBy;

  /// No description provided for @adminByCollection.
  ///
  /// In en, this message translates to:
  /// **'By collection'**
  String get adminByCollection;

  /// No description provided for @adminByOperation.
  ///
  /// In en, this message translates to:
  /// **'By operation'**
  String get adminByOperation;

  /// No description provided for @adminBySourceTop15.
  ///
  /// In en, this message translates to:
  /// **'By source (top 15)'**
  String get adminBySourceTop15;

  /// No description provided for @adminCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get adminCancel;

  /// No description provided for @adminChangeDepthEffect.
  ///
  /// In en, this message translates to:
  /// **'Change Depth Effect'**
  String get adminChangeDepthEffect;

  /// No description provided for @adminCheckConnectionRetry.
  ///
  /// In en, this message translates to:
  /// **'Check your connection, then try again.'**
  String get adminCheckConnectionRetry;

  /// No description provided for @adminClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get adminClose;

  /// No description provided for @adminContentTypeReport.
  ///
  /// In en, this message translates to:
  /// **'{type} report'**
  String adminContentTypeReport(String type);

  /// No description provided for @adminCopyAllData.
  ///
  /// In en, this message translates to:
  /// **'Copy all data'**
  String get adminCopyAllData;

  /// No description provided for @adminCouldNotLoadWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Could not load the wallpaper'**
  String get adminCouldNotLoadWallpaper;

  /// No description provided for @adminCreatorWillSeeFeedback.
  ///
  /// In en, this message translates to:
  /// **'The creator will see this feedback.'**
  String get adminCreatorWillSeeFeedback;

  /// No description provided for @adminDepth.
  ///
  /// In en, this message translates to:
  /// **'Depth'**
  String get adminDepth;

  /// No description provided for @adminDepthTier.
  ///
  /// In en, this message translates to:
  /// **'Depth: {tier}'**
  String adminDepthTier(String tier);

  /// Admin label for a wallpaper whose Depth Effect tier is automatic.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get adminDepthTierAuto;

  /// Admin label for a wallpaper whose Depth Effect tier is set from the device menu.
  ///
  /// In en, this message translates to:
  /// **'Menu'**
  String get adminDepthTierMenu;

  /// Admin label for a wallpaper with no Depth Effect.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get adminDepthTierNone;

  /// Admin label for a wallpaper whose Depth Effect tier has not been checked.
  ///
  /// In en, this message translates to:
  /// **'Not checked'**
  String get adminDepthTierNotChecked;

  /// No description provided for @adminDrop.
  ///
  /// In en, this message translates to:
  /// **'Drop'**
  String get adminDrop;

  /// No description provided for @adminEmail.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get adminEmail;

  /// No description provided for @adminEmailExample.
  ///
  /// In en, this message translates to:
  /// **'user@example.com'**
  String get adminEmailExample;

  /// No description provided for @adminEmailRequired.
  ///
  /// In en, this message translates to:
  /// **'Email is required'**
  String get adminEmailRequired;

  /// No description provided for @adminEstimatedDocumentReads.
  ///
  /// In en, this message translates to:
  /// **'Estimated document reads'**
  String get adminEstimatedDocumentReads;

  /// No description provided for @adminEstimatedDocumentWrites.
  ///
  /// In en, this message translates to:
  /// **'Estimated document writes'**
  String get adminEstimatedDocumentWrites;

  /// No description provided for @adminFactLabel.
  ///
  /// In en, this message translates to:
  /// **'{label}: {value}'**
  String adminFactLabel(String label, String value);

  /// No description provided for @adminFirestoreTelemetry.
  ///
  /// In en, this message translates to:
  /// **'Firestore telemetry'**
  String get adminFirestoreTelemetry;

  /// No description provided for @adminFollowersScreen.
  ///
  /// In en, this message translates to:
  /// **'Followers screen'**
  String get adminFollowersScreen;

  /// No description provided for @adminFreeUsers.
  ///
  /// In en, this message translates to:
  /// **'Free users'**
  String get adminFreeUsers;

  /// No description provided for @adminGeneral.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get adminGeneral;

  /// No description provided for @adminImageUrlOptional.
  ///
  /// In en, this message translates to:
  /// **'Image URL (optional)'**
  String get adminImageUrlOptional;

  /// No description provided for @adminKeepWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Keep wallpaper'**
  String get adminKeepWallpaper;

  /// No description provided for @adminLast14Days.
  ///
  /// In en, this message translates to:
  /// **'Last 14 days'**
  String get adminLast14Days;

  /// No description provided for @adminList.
  ///
  /// In en, this message translates to:
  /// **'List'**
  String get adminList;

  /// No description provided for @adminLoadNextBatch.
  ///
  /// In en, this message translates to:
  /// **'Load next batch'**
  String get adminLoadNextBatch;

  /// No description provided for @adminLoadingNotificationCounts.
  ///
  /// In en, this message translates to:
  /// **'Loading notification counts.'**
  String get adminLoadingNotificationCounts;

  /// No description provided for @adminMarkReviewed.
  ///
  /// In en, this message translates to:
  /// **'Mark reviewed'**
  String get adminMarkReviewed;

  /// No description provided for @adminMarkReviewedFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not mark the report reviewed. Try again.'**
  String get adminMarkReviewedFailed;

  /// No description provided for @adminMarkedReviewed.
  ///
  /// In en, this message translates to:
  /// **'Marked reviewed'**
  String get adminMarkedReviewed;

  /// No description provided for @adminModerationDuplicate.
  ///
  /// In en, this message translates to:
  /// **'Looks like a Prism wall · {percent}%'**
  String adminModerationDuplicate(int percent);

  /// No description provided for @adminModerationHint.
  ///
  /// In en, this message translates to:
  /// **'These are hints. Check before you reject.'**
  String get adminModerationHint;

  /// No description provided for @adminModerationLogo.
  ///
  /// In en, this message translates to:
  /// **'Logo: {logo}'**
  String adminModerationLogo(String logo);

  /// No description provided for @adminModerationLogos.
  ///
  /// In en, this message translates to:
  /// **'Logos'**
  String get adminModerationLogos;

  /// No description provided for @adminModerationOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open the page.'**
  String get adminModerationOpenFailed;

  /// No description provided for @adminModerationOpenPage.
  ///
  /// In en, this message translates to:
  /// **'Open {host}'**
  String adminModerationOpenPage(String host);

  /// No description provided for @adminModerationSignals.
  ///
  /// In en, this message translates to:
  /// **'Review signals'**
  String get adminModerationSignals;

  /// No description provided for @adminModerationSimilarWall.
  ///
  /// In en, this message translates to:
  /// **'Similar Prism wall'**
  String get adminModerationSimilarWall;

  /// No description provided for @adminModerationSimilarity.
  ///
  /// In en, this message translates to:
  /// **'{percent}% similar'**
  String adminModerationSimilarity(int percent);

  /// No description provided for @adminModerationText.
  ///
  /// In en, this message translates to:
  /// **'Text: {words}'**
  String adminModerationText(String words);

  /// No description provided for @adminModerationTextInImage.
  ///
  /// In en, this message translates to:
  /// **'Text in the image'**
  String get adminModerationTextInImage;

  /// No description provided for @adminModerationUnsafe.
  ///
  /// In en, this message translates to:
  /// **'Unsafe: {categories}'**
  String adminModerationUnsafe(String categories);

  /// No description provided for @adminModerationUnsafeCategories.
  ///
  /// In en, this message translates to:
  /// **'Unsafe categories'**
  String get adminModerationUnsafeCategories;

  /// No description provided for @adminModerationWeb.
  ///
  /// In en, this message translates to:
  /// **'Found on {host}'**
  String adminModerationWeb(String host);

  /// No description provided for @adminModerationWebMore.
  ///
  /// In en, this message translates to:
  /// **'Found on {host} +{more}'**
  String adminModerationWebMore(String host, int more);

  /// No description provided for @adminModerationWebPages.
  ///
  /// In en, this message translates to:
  /// **'Found on the web'**
  String get adminModerationWebPages;

  /// No description provided for @adminNewWallpapersPending.
  ///
  /// In en, this message translates to:
  /// **'New wallpapers show up here when someone uploads one.'**
  String get adminNewWallpapersPending;

  /// No description provided for @adminNoNotificationCounts.
  ///
  /// In en, this message translates to:
  /// **'No notification counts yet.'**
  String get adminNoNotificationCounts;

  /// No description provided for @adminNoOpenReports.
  ///
  /// In en, this message translates to:
  /// **'No open reports'**
  String get adminNoOpenReports;

  /// No description provided for @adminNoReasonGiven.
  ///
  /// In en, this message translates to:
  /// **'No reason given'**
  String get adminNoReasonGiven;

  /// No description provided for @adminNoTelemetryData.
  ///
  /// In en, this message translates to:
  /// **'No telemetry data to copy'**
  String get adminNoTelemetryData;

  /// No description provided for @adminNoTelemetryYet.
  ///
  /// In en, this message translates to:
  /// **'No telemetry yet'**
  String get adminNoTelemetryYet;

  /// No description provided for @adminNoWallpapersPending.
  ///
  /// In en, this message translates to:
  /// **'No wallpapers pending review.'**
  String get adminNoWallpapersPending;

  /// No description provided for @adminNothingToReview.
  ///
  /// In en, this message translates to:
  /// **'Nothing to review'**
  String get adminNothingToReview;

  /// No description provided for @adminNotificationCountExplanation.
  ///
  /// In en, this message translates to:
  /// **'Accepted means Firebase took the push. A push to the account topic and the device token counts twice. It is not a view.'**
  String get adminNotificationCountExplanation;

  /// No description provided for @adminNotificationCountsLoadError.
  ///
  /// In en, this message translates to:
  /// **'Could not load notification counts.'**
  String get adminNotificationCountsLoadError;

  /// No description provided for @adminNotificationIrreversible.
  ///
  /// In en, this message translates to:
  /// **'This notification goes out to everyone in this group. You cannot take it back.'**
  String get adminNotificationIrreversible;

  /// No description provided for @adminNotificationQueueFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not queue the notification. Try again.'**
  String get adminNotificationQueueFailed;

  /// No description provided for @adminNotificationQueued.
  ///
  /// In en, this message translates to:
  /// **'Notification queued. The Cloud Function will send it shortly.'**
  String get adminNotificationQueued;

  /// No description provided for @adminNotifications.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get adminNotifications;

  /// No description provided for @adminOpenReportsLoadError.
  ///
  /// In en, this message translates to:
  /// **'Could not load open reports.'**
  String get adminOpenReportsLoadError;

  /// No description provided for @adminOpenWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Open wallpaper'**
  String get adminOpenWallpaper;

  /// No description provided for @adminOperationCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} op} other{{count} ops}}'**
  String adminOperationCount(int count);

  /// No description provided for @adminPendingWallsLoadError.
  ///
  /// In en, this message translates to:
  /// **'Could not load pending wallpapers.'**
  String get adminPendingWallsLoadError;

  /// No description provided for @adminPremiumUsers.
  ///
  /// In en, this message translates to:
  /// **'Premium users'**
  String get adminPremiumUsers;

  /// No description provided for @adminReadCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} read} other{{count} reads}}'**
  String adminReadCount(int count);

  /// No description provided for @adminReasonBlurry.
  ///
  /// In en, this message translates to:
  /// **'Blurry'**
  String get adminReasonBlurry;

  /// No description provided for @adminReasonBlurryBody.
  ///
  /// In en, this message translates to:
  /// **'The image is blurry or heavily compressed. Upload a sharper version.'**
  String get adminReasonBlurryBody;

  /// No description provided for @adminReasonCopyright.
  ///
  /// In en, this message translates to:
  /// **'Copyright'**
  String get adminReasonCopyright;

  /// No description provided for @adminReasonCopyrightBody.
  ///
  /// In en, this message translates to:
  /// **'This image may be the work of someone else. Upload only wallpapers you made or have the rights to.'**
  String get adminReasonCopyrightBody;

  /// No description provided for @adminReasonDuplicate.
  ///
  /// In en, this message translates to:
  /// **'Duplicate'**
  String get adminReasonDuplicate;

  /// No description provided for @adminReasonDuplicateBody.
  ///
  /// In en, this message translates to:
  /// **'This wallpaper is a duplicate of one that is already on Prism.'**
  String get adminReasonDuplicateBody;

  /// No description provided for @adminReasonHint.
  ///
  /// In en, this message translates to:
  /// **'Explain what needs to change'**
  String get adminReasonHint;

  /// No description provided for @adminReasonLabel.
  ///
  /// In en, this message translates to:
  /// **'Reason'**
  String get adminReasonLabel;

  /// No description provided for @adminReasonLowResolution.
  ///
  /// In en, this message translates to:
  /// **'Low resolution'**
  String get adminReasonLowResolution;

  /// No description provided for @adminReasonLowResolutionBody.
  ///
  /// In en, this message translates to:
  /// **'The resolution is too low. Upload an image with at least 1080 px on the short side.'**
  String get adminReasonLowResolutionBody;

  /// No description provided for @adminReasonNotWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Not a wallpaper'**
  String get adminReasonNotWallpaper;

  /// No description provided for @adminReasonNotWallpaperBody.
  ///
  /// In en, this message translates to:
  /// **'This image does not work as a phone wallpaper. Use a portrait image that fills the screen.'**
  String get adminReasonNotWallpaperBody;

  /// No description provided for @adminReasonOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get adminReasonOther;

  /// No description provided for @adminReasonWatermark.
  ///
  /// In en, this message translates to:
  /// **'Watermark'**
  String get adminReasonWatermark;

  /// No description provided for @adminReasonWatermarkBody.
  ///
  /// In en, this message translates to:
  /// **'The image has a watermark. Upload a version without it.'**
  String get adminReasonWatermarkBody;

  /// No description provided for @adminRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get adminRefresh;

  /// No description provided for @adminReject.
  ///
  /// In en, this message translates to:
  /// **'Reject'**
  String get adminReject;

  /// No description provided for @adminRejectReasonRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter a reason before rejecting this item.'**
  String get adminRejectReasonRequired;

  /// No description provided for @adminRejectSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save this decision. Your reason is still here. Try again.'**
  String get adminRejectSaveFailed;

  /// No description provided for @adminRejectWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Reject wallpaper'**
  String get adminRejectWallpaper;

  /// No description provided for @adminRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get adminRemove;

  /// No description provided for @adminRemoveWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Remove wallpaper'**
  String get adminRemoveWallpaper;

  /// No description provided for @adminRemovedFromNextDrop.
  ///
  /// In en, this message translates to:
  /// **'Removed from the next Drop'**
  String get adminRemovedFromNextDrop;

  /// No description provided for @adminReportDismissFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not dismiss the report. Try again.'**
  String get adminReportDismissFailed;

  /// No description provided for @adminReportDismissedKept.
  ///
  /// In en, this message translates to:
  /// **'Report dismissed. Wallpaper kept.'**
  String get adminReportDismissedKept;

  /// No description provided for @adminReported.
  ///
  /// In en, this message translates to:
  /// **'Reported'**
  String get adminReported;

  /// No description provided for @adminReporter.
  ///
  /// In en, this message translates to:
  /// **'Reporter'**
  String get adminReporter;

  /// No description provided for @adminReports.
  ///
  /// In en, this message translates to:
  /// **'Reports'**
  String get adminReports;

  /// No description provided for @adminReserve.
  ///
  /// In en, this message translates to:
  /// **'Reserve'**
  String get adminReserve;

  /// No description provided for @adminReserveForDrop.
  ///
  /// In en, this message translates to:
  /// **'Reserve for Drop'**
  String get adminReserveForDrop;

  /// No description provided for @adminReserveUpdateFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not update the Drop reserve. Try again.'**
  String get adminReserveUpdateFailed;

  /// No description provided for @adminReservedForNextDrop.
  ///
  /// In en, this message translates to:
  /// **'Reserved for the next Drop'**
  String get adminReservedForNextDrop;

  /// No description provided for @adminRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get adminRetry;

  /// No description provided for @adminReviewProgress.
  ///
  /// In en, this message translates to:
  /// **'{current}/{total}'**
  String adminReviewProgress(int current, int total);

  /// No description provided for @adminSendNotification.
  ///
  /// In en, this message translates to:
  /// **'Send notification'**
  String get adminSendNotification;

  /// No description provided for @adminSendToAudience.
  ///
  /// In en, this message translates to:
  /// **'Send to {audience}?'**
  String adminSendToAudience(String audience);

  /// No description provided for @adminSkip.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get adminSkip;

  /// No description provided for @adminSpecificUser.
  ///
  /// In en, this message translates to:
  /// **'Specific user (email)'**
  String get adminSpecificUser;

  /// No description provided for @adminSwipeInstructions.
  ///
  /// In en, this message translates to:
  /// **'Swipe right to approve, left to reject'**
  String get adminSwipeInstructions;

  /// No description provided for @adminSwipeReview.
  ///
  /// In en, this message translates to:
  /// **'Swipe review'**
  String get adminSwipeReview;

  /// No description provided for @adminTarget.
  ///
  /// In en, this message translates to:
  /// **'Target'**
  String get adminTarget;

  /// No description provided for @adminTelemetryCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied to clipboard. Paste elsewhere to analyze.'**
  String get adminTelemetryCopied;

  /// No description provided for @adminTelemetryDisabledRelease.
  ///
  /// In en, this message translates to:
  /// **'Telemetry disabled in release builds'**
  String get adminTelemetryDisabledRelease;

  /// No description provided for @adminTelemetryDisabledReleaseBody.
  ///
  /// In en, this message translates to:
  /// **'Firestore telemetry recording is off in release builds. Use a debug or profile build to inspect live logs.'**
  String get adminTelemetryDisabledReleaseBody;

  /// No description provided for @adminTelemetryReadError.
  ///
  /// In en, this message translates to:
  /// **'Could not read telemetry'**
  String get adminTelemetryReadError;

  /// No description provided for @adminTitle.
  ///
  /// In en, this message translates to:
  /// **'Admin moderation'**
  String get adminTitle;

  /// No description provided for @adminTitleLabel.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get adminTitleLabel;

  /// No description provided for @adminTitleRequired.
  ///
  /// In en, this message translates to:
  /// **'Title is required'**
  String get adminTitleRequired;

  /// No description provided for @adminTotalEvents.
  ///
  /// In en, this message translates to:
  /// **'Total events'**
  String get adminTotalEvents;

  /// No description provided for @adminTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get adminTryAgain;

  /// No description provided for @adminUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get adminUndo;

  /// No description provided for @adminUndoSuccessful.
  ///
  /// In en, this message translates to:
  /// **'Undo successful'**
  String get adminUndoSuccessful;

  /// No description provided for @adminUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get adminUnknown;

  /// No description provided for @adminUnreserve.
  ///
  /// In en, this message translates to:
  /// **'Unreserve'**
  String get adminUnreserve;

  /// No description provided for @adminUntitled.
  ///
  /// In en, this message translates to:
  /// **'Untitled'**
  String get adminUntitled;

  /// No description provided for @adminUploaded.
  ///
  /// In en, this message translates to:
  /// **'Uploaded'**
  String get adminUploaded;

  /// No description provided for @adminUseAppForEvents.
  ///
  /// In en, this message translates to:
  /// **'Use the app to generate Firestore events.'**
  String get adminUseAppForEvents;

  /// No description provided for @adminUserEmail.
  ///
  /// In en, this message translates to:
  /// **'User email'**
  String get adminUserEmail;

  /// No description provided for @adminUserReportsShowHere.
  ///
  /// In en, this message translates to:
  /// **'Reports from users show up here.'**
  String get adminUserReportsShowHere;

  /// No description provided for @adminValidEmailRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid email'**
  String get adminValidEmailRequired;

  /// No description provided for @adminView.
  ///
  /// In en, this message translates to:
  /// **'View'**
  String get adminView;

  /// No description provided for @adminViewFullWallpaper.
  ///
  /// In en, this message translates to:
  /// **'View full wallpaper'**
  String get adminViewFullWallpaper;

  /// No description provided for @adminWallId.
  ///
  /// In en, this message translates to:
  /// **'ID'**
  String get adminWallId;

  /// No description provided for @adminWallOfTheDay.
  ///
  /// In en, this message translates to:
  /// **'Wall of the Day'**
  String get adminWallOfTheDay;

  /// No description provided for @adminWallOrUpload.
  ///
  /// In en, this message translates to:
  /// **'Wall or upload'**
  String get adminWallOrUpload;

  /// No description provided for @adminWallpaperAlreadyGone.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper was already gone. Report closed.'**
  String get adminWallpaperAlreadyGone;

  /// No description provided for @adminWallpaperApproved.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper approved'**
  String get adminWallpaperApproved;

  /// No description provided for @adminWallpaperFullScreen.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper, full screen'**
  String get adminWallpaperFullScreen;

  /// No description provided for @adminWallpaperRejected.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper rejected'**
  String get adminWallpaperRejected;

  /// No description provided for @adminWallpaperRemoved.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper removed'**
  String get adminWallpaperRemoved;

  /// No description provided for @adminWallpaperReport.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper report'**
  String get adminWallpaperReport;

  /// No description provided for @adminWallpaperToReview.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper to review'**
  String get adminWallpaperToReview;

  /// No description provided for @adminWallpapersRemaining.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} wallpaper remaining} other{{count} wallpapers remaining}}'**
  String adminWallpapersRemaining(int count);

  /// No description provided for @adminWalls.
  ///
  /// In en, this message translates to:
  /// **'Walls'**
  String get adminWalls;

  /// Admin review tab for desktop versions.
  ///
  /// In en, this message translates to:
  /// **'Desktop'**
  String get adminDesktop;

  /// Admin empty state title.
  ///
  /// In en, this message translates to:
  /// **'No desktop versions to review'**
  String get adminDesktopEmptyTitle;

  /// Admin empty state body.
  ///
  /// In en, this message translates to:
  /// **'Desktop versions that creators submit show here.'**
  String get adminDesktopEmptyBody;

  /// Admin error state title.
  ///
  /// In en, this message translates to:
  /// **'Unable to load desktop versions'**
  String get adminDesktopLoadError;

  /// Admin card fact when the wall already has a desktop version.
  ///
  /// In en, this message translates to:
  /// **'Replaces the current desktop version'**
  String get adminDesktopReplaces;

  /// Admin card fact label for the uploaded image size.
  ///
  /// In en, this message translates to:
  /// **'Upload size'**
  String get adminDesktopUploadSize;

  /// Admin toast after approve.
  ///
  /// In en, this message translates to:
  /// **'Desktop version approved'**
  String get adminDesktopApproved;

  /// Admin toast after reject.
  ///
  /// In en, this message translates to:
  /// **'Desktop version rejected'**
  String get adminDesktopRejected;

  /// Title and confirm button of the reject sheet for a desktop version.
  ///
  /// In en, this message translates to:
  /// **'Reject desktop version'**
  String get adminDesktopRejectTitle;

  /// Admin error when approve fails because the wall changed.
  ///
  /// In en, this message translates to:
  /// **'This wallpaper is no longer approved. Reject this desktop version.'**
  String get adminDesktopWallUnavailable;

  /// No description provided for @adminWriteCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} write} other{{count} writes}}'**
  String adminWriteCount(int count);

  /// No description provided for @appLinkRetryWhenOnline.
  ///
  /// In en, this message translates to:
  /// **'No connection. We will open this link when you are back online.'**
  String get appLinkRetryWhenOnline;

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'Prism'**
  String get appTitle;

  /// No description provided for @coreBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get coreBack;

  /// No description provided for @coreBio.
  ///
  /// In en, this message translates to:
  /// **'Bio'**
  String get coreBio;

  /// No description provided for @coreBlockCreatorAfterReport.
  ///
  /// In en, this message translates to:
  /// **'Also block this creator'**
  String get coreBlockCreatorAfterReport;

  /// No description provided for @coreBothScreens.
  ///
  /// In en, this message translates to:
  /// **'both screens'**
  String get coreBothScreens;

  /// No description provided for @coreCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get coreCancel;

  /// No description provided for @coreCancelSelection.
  ///
  /// In en, this message translates to:
  /// **'Cancel selection'**
  String get coreCancelSelection;

  /// No description provided for @coreCancelSignIn.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get coreCancelSignIn;

  /// No description provided for @coreCategoryAbstract.
  ///
  /// In en, this message translates to:
  /// **'Abstract'**
  String get coreCategoryAbstract;

  /// No description provided for @coreCategoryAerial.
  ///
  /// In en, this message translates to:
  /// **'Aerial'**
  String get coreCategoryAerial;

  /// No description provided for @coreCategoryAesthetic.
  ///
  /// In en, this message translates to:
  /// **'Aesthetic'**
  String get coreCategoryAesthetic;

  /// No description provided for @coreCategoryAiArt.
  ///
  /// In en, this message translates to:
  /// **'AI Art'**
  String get coreCategoryAiArt;

  /// No description provided for @coreCategoryAnimals.
  ///
  /// In en, this message translates to:
  /// **'Animals'**
  String get coreCategoryAnimals;

  /// No description provided for @coreCategoryAnime.
  ///
  /// In en, this message translates to:
  /// **'Anime'**
  String get coreCategoryAnime;

  /// No description provided for @coreCategoryArchitecture.
  ///
  /// In en, this message translates to:
  /// **'Architecture'**
  String get coreCategoryArchitecture;

  /// No description provided for @coreCategoryArtistic.
  ///
  /// In en, this message translates to:
  /// **'Artistic'**
  String get coreCategoryArtistic;

  /// No description provided for @coreCategoryBirds.
  ///
  /// In en, this message translates to:
  /// **'Birds'**
  String get coreCategoryBirds;

  /// No description provided for @coreCategoryCars.
  ///
  /// In en, this message translates to:
  /// **'Cars'**
  String get coreCategoryCars;

  /// No description provided for @coreCategoryCity.
  ///
  /// In en, this message translates to:
  /// **'City'**
  String get coreCategoryCity;

  /// No description provided for @coreCategoryClouds.
  ///
  /// In en, this message translates to:
  /// **'Clouds'**
  String get coreCategoryClouds;

  /// No description provided for @coreCategoryComic.
  ///
  /// In en, this message translates to:
  /// **'Comic'**
  String get coreCategoryComic;

  /// No description provided for @coreCategoryCyberpunk.
  ///
  /// In en, this message translates to:
  /// **'Cyberpunk'**
  String get coreCategoryCyberpunk;

  /// No description provided for @coreCategoryDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get coreCategoryDark;

  /// No description provided for @coreCategoryDefault.
  ///
  /// In en, this message translates to:
  /// **'Category'**
  String get coreCategoryDefault;

  /// No description provided for @coreCategoryFantasy.
  ///
  /// In en, this message translates to:
  /// **'Fantasy'**
  String get coreCategoryFantasy;

  /// No description provided for @coreCategoryFashion.
  ///
  /// In en, this message translates to:
  /// **'Fashion'**
  String get coreCategoryFashion;

  /// No description provided for @coreCategoryFlowers.
  ///
  /// In en, this message translates to:
  /// **'Flowers'**
  String get coreCategoryFlowers;

  /// No description provided for @coreCategoryFood.
  ///
  /// In en, this message translates to:
  /// **'Food'**
  String get coreCategoryFood;

  /// No description provided for @coreCategoryForest.
  ///
  /// In en, this message translates to:
  /// **'Forest'**
  String get coreCategoryForest;

  /// No description provided for @coreCategoryGalaxy.
  ///
  /// In en, this message translates to:
  /// **'Galaxy'**
  String get coreCategoryGalaxy;

  /// No description provided for @coreCategoryGaming.
  ///
  /// In en, this message translates to:
  /// **'Gaming'**
  String get coreCategoryGaming;

  /// No description provided for @coreCategoryPastel.
  ///
  /// In en, this message translates to:
  /// **'Pastel'**
  String get coreCategoryPastel;

  /// No description provided for @coreCategoryDesktop.
  ///
  /// In en, this message translates to:
  /// **'Desktop'**
  String get coreCategoryDesktop;

  /// No description provided for @coreCategoryGradient.
  ///
  /// In en, this message translates to:
  /// **'Gradient'**
  String get coreCategoryGradient;

  /// No description provided for @coreCategoryIllustration.
  ///
  /// In en, this message translates to:
  /// **'Illustration'**
  String get coreCategoryIllustration;

  /// No description provided for @coreCategoryKawaii.
  ///
  /// In en, this message translates to:
  /// **'Kawaii'**
  String get coreCategoryKawaii;

  /// No description provided for @coreCategoryLandscape.
  ///
  /// In en, this message translates to:
  /// **'Landscape'**
  String get coreCategoryLandscape;

  /// No description provided for @coreCategoryMinimal.
  ///
  /// In en, this message translates to:
  /// **'Minimal'**
  String get coreCategoryMinimal;

  /// No description provided for @coreCategoryMusic.
  ///
  /// In en, this message translates to:
  /// **'Music'**
  String get coreCategoryMusic;

  /// No description provided for @coreCategoryNature.
  ///
  /// In en, this message translates to:
  /// **'Nature'**
  String get coreCategoryNature;

  /// No description provided for @coreCategoryNeon.
  ///
  /// In en, this message translates to:
  /// **'Neon'**
  String get coreCategoryNeon;

  /// No description provided for @coreCategoryOcean.
  ///
  /// In en, this message translates to:
  /// **'Ocean'**
  String get coreCategoryOcean;

  /// No description provided for @coreCategoryPortraits.
  ///
  /// In en, this message translates to:
  /// **'Portraits'**
  String get coreCategoryPortraits;

  /// No description provided for @coreCategoryQuotes.
  ///
  /// In en, this message translates to:
  /// **'Quotes'**
  String get coreCategoryQuotes;

  /// No description provided for @coreCategoryRender3d.
  ///
  /// In en, this message translates to:
  /// **'3D Render'**
  String get coreCategoryRender3d;

  /// No description provided for @coreCategoryRobots.
  ///
  /// In en, this message translates to:
  /// **'Robots'**
  String get coreCategoryRobots;

  /// No description provided for @coreCategoryScenery.
  ///
  /// In en, this message translates to:
  /// **'Scenery'**
  String get coreCategoryScenery;

  /// No description provided for @coreCategorySpace.
  ///
  /// In en, this message translates to:
  /// **'Space'**
  String get coreCategorySpace;

  /// No description provided for @coreCategorySpiritual.
  ///
  /// In en, this message translates to:
  /// **'Spiritual'**
  String get coreCategorySpiritual;

  /// No description provided for @coreCategorySports.
  ///
  /// In en, this message translates to:
  /// **'Sports'**
  String get coreCategorySports;

  /// No description provided for @coreCategoryTech.
  ///
  /// In en, this message translates to:
  /// **'Tech'**
  String get coreCategoryTech;

  /// No description provided for @coreCategoryTextures.
  ///
  /// In en, this message translates to:
  /// **'Textures'**
  String get coreCategoryTextures;

  /// No description provided for @coreCategoryUnderTheSea.
  ///
  /// In en, this message translates to:
  /// **'Under the Sea'**
  String get coreCategoryUnderTheSea;

  /// No description provided for @coreCategoryVehicles.
  ///
  /// In en, this message translates to:
  /// **'Vehicles'**
  String get coreCategoryVehicles;

  /// No description provided for @coreCategoryVintage.
  ///
  /// In en, this message translates to:
  /// **'Vintage'**
  String get coreCategoryVintage;

  /// No description provided for @coreCategoryWarriors.
  ///
  /// In en, this message translates to:
  /// **'Warriors'**
  String get coreCategoryWarriors;

  /// No description provided for @coreChangeWallpaperTarget.
  ///
  /// In en, this message translates to:
  /// **'Change where wallpaper is set'**
  String get coreChangeWallpaperTarget;

  /// No description provided for @coreChangelogLatest.
  ///
  /// In en, this message translates to:
  /// **'Latest'**
  String get coreChangelogLatest;

  /// No description provided for @coreChooseReportReason.
  ///
  /// In en, this message translates to:
  /// **'Choose a reason'**
  String get coreChooseReportReason;

  /// No description provided for @coreChooseUsername.
  ///
  /// In en, this message translates to:
  /// **'Pick an available username.'**
  String get coreChooseUsername;

  /// No description provided for @coreCoinAiWallpaper.
  ///
  /// In en, this message translates to:
  /// **'AI wallpaper'**
  String get coreCoinAiWallpaper;

  /// No description provided for @coreCoinAutoRotatePass.
  ///
  /// In en, this message translates to:
  /// **'Auto-rotate pass, 7 days'**
  String get coreCoinAutoRotatePass;

  /// No description provided for @coreCoinBadgeReward.
  ///
  /// In en, this message translates to:
  /// **'Badge reward'**
  String get coreCoinBadgeReward;

  /// Screen reader label for the current coin balance.
  ///
  /// In en, this message translates to:
  /// **'{coins} Prism coins'**
  String coreCoinBalance(int coins);

  /// Screen reader label for a changed coin balance.
  ///
  /// In en, this message translates to:
  /// **'{balance}, {change}'**
  String coreCoinBalanceChange(String balance, String change);

  /// No description provided for @coreCoinBoost.
  ///
  /// In en, this message translates to:
  /// **'Boost'**
  String get coreCoinBoost;

  /// No description provided for @coreCoinCoins.
  ///
  /// In en, this message translates to:
  /// **'Coins'**
  String get coreCoinCoins;

  /// No description provided for @coreCoinCoinsReturned.
  ///
  /// In en, this message translates to:
  /// **'Coins returned'**
  String get coreCoinCoinsReturned;

  /// No description provided for @coreCoinCollectionPreview.
  ///
  /// In en, this message translates to:
  /// **'Collection preview, 24 h'**
  String get coreCoinCollectionPreview;

  /// No description provided for @coreCoinDailyChest.
  ///
  /// In en, this message translates to:
  /// **'Daily chest'**
  String get coreCoinDailyChest;

  /// No description provided for @coreCoinDailyStreak.
  ///
  /// In en, this message translates to:
  /// **'Daily streak'**
  String get coreCoinDailyStreak;

  /// Daily reward row label in coin history.
  ///
  /// In en, this message translates to:
  /// **'Daily streak, day {day}'**
  String coreCoinDailyStreakDay(String day);

  /// No description provided for @coreCoinDay7Chest.
  ///
  /// In en, this message translates to:
  /// **'Day 7 chest'**
  String get coreCoinDay7Chest;

  /// No description provided for @coreCoinDrawTicket.
  ///
  /// In en, this message translates to:
  /// **'Draw ticket'**
  String get coreCoinDrawTicket;

  /// No description provided for @coreCoinDropPack.
  ///
  /// In en, this message translates to:
  /// **'Drop pack'**
  String get coreCoinDropPack;

  /// No description provided for @coreCoinDropWall.
  ///
  /// In en, this message translates to:
  /// **'Drop wall'**
  String get coreCoinDropWall;

  /// No description provided for @coreCoinFirstUpload.
  ///
  /// In en, this message translates to:
  /// **'First upload'**
  String get coreCoinFirstUpload;

  /// No description provided for @coreCoinGiftPass.
  ///
  /// In en, this message translates to:
  /// **'Gift: 24 h pass'**
  String get coreCoinGiftPass;

  /// No description provided for @coreCoinInviteReward.
  ///
  /// In en, this message translates to:
  /// **'Invite reward'**
  String get coreCoinInviteReward;

  /// No description provided for @coreCoinLiveWallpaperStyle.
  ///
  /// In en, this message translates to:
  /// **'Live wallpaper style'**
  String get coreCoinLiveWallpaperStyle;

  /// No description provided for @coreCoinPremiumFilter.
  ///
  /// In en, this message translates to:
  /// **'Premium filter'**
  String get coreCoinPremiumFilter;

  /// No description provided for @coreCoinPremiumWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Premium wallpaper'**
  String get coreCoinPremiumWallpaper;

  /// No description provided for @coreCoinProDailyBonus.
  ///
  /// In en, this message translates to:
  /// **'Pro daily bonus'**
  String get coreCoinProDailyBonus;

  /// No description provided for @coreCoinProSpin.
  ///
  /// In en, this message translates to:
  /// **'Pro spin'**
  String get coreCoinProSpin;

  /// No description provided for @coreCoinProStreakBonus.
  ///
  /// In en, this message translates to:
  /// **'Pro streak bonus'**
  String get coreCoinProStreakBonus;

  /// No description provided for @coreCoinProfileComplete.
  ///
  /// In en, this message translates to:
  /// **'Profile complete'**
  String get coreCoinProfileComplete;

  /// No description provided for @coreCoinQuest.
  ///
  /// In en, this message translates to:
  /// **'Quest'**
  String get coreCoinQuest;

  /// Refund row label in coin history.
  ///
  /// In en, this message translates to:
  /// **'Refund: {target}'**
  String coreCoinRefund(String target);

  /// No description provided for @coreCoinShop.
  ///
  /// In en, this message translates to:
  /// **'Shop'**
  String get coreCoinShop;

  /// No description provided for @coreCoinSpinWheel.
  ///
  /// In en, this message translates to:
  /// **'Spin the wheel'**
  String get coreCoinSpinWheel;

  /// No description provided for @coreCoinStreakFreeze.
  ///
  /// In en, this message translates to:
  /// **'Streak freeze'**
  String get coreCoinStreakFreeze;

  /// No description provided for @coreCoinStreakRestore.
  ///
  /// In en, this message translates to:
  /// **'Streak restore'**
  String get coreCoinStreakRestore;

  /// No description provided for @coreCoinWallpaperDownload.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper download'**
  String get coreCoinWallpaperDownload;

  /// No description provided for @coreCoinWatchedVideo.
  ///
  /// In en, this message translates to:
  /// **'Watched a video'**
  String get coreCoinWatchedVideo;

  /// No description provided for @coreCoinWeekBonus.
  ///
  /// In en, this message translates to:
  /// **'Week bonus'**
  String get coreCoinWeekBonus;

  /// Localized name for the black search palette colour.
  ///
  /// In en, this message translates to:
  /// **'Black'**
  String get coreColorBlack;

  /// Localized name for the blue search palette colour.
  ///
  /// In en, this message translates to:
  /// **'Blue'**
  String get coreColorBlue;

  /// Localized name for the brown search palette colour.
  ///
  /// In en, this message translates to:
  /// **'Brown'**
  String get coreColorBrown;

  /// Localized name for the green search palette colour.
  ///
  /// In en, this message translates to:
  /// **'Green'**
  String get coreColorGreen;

  /// Localized name for the grey search palette colour.
  ///
  /// In en, this message translates to:
  /// **'Grey'**
  String get coreColorGrey;

  /// Localized name for the orange search palette colour.
  ///
  /// In en, this message translates to:
  /// **'Orange'**
  String get coreColorOrange;

  /// Localized name for the pink search palette colour.
  ///
  /// In en, this message translates to:
  /// **'Pink'**
  String get coreColorPink;

  /// Localized name for the purple search palette colour.
  ///
  /// In en, this message translates to:
  /// **'Purple'**
  String get coreColorPurple;

  /// Localized name for the red search palette colour.
  ///
  /// In en, this message translates to:
  /// **'Red'**
  String get coreColorRed;

  /// Localized name for the teal search palette colour.
  ///
  /// In en, this message translates to:
  /// **'Teal'**
  String get coreColorTeal;

  /// Localized name for the white search palette colour.
  ///
  /// In en, this message translates to:
  /// **'White'**
  String get coreColorWhite;

  /// Localized name for the yellow search palette colour.
  ///
  /// In en, this message translates to:
  /// **'Yellow'**
  String get coreColorYellow;

  /// No description provided for @coreConfirmWallpaperPreview.
  ///
  /// In en, this message translates to:
  /// **'Confirm the wallpaper in the system preview.'**
  String get coreConfirmWallpaperPreview;

  /// No description provided for @coreContentNotAvailable.
  ///
  /// In en, this message translates to:
  /// **'That item is no longer available'**
  String get coreContentNotAvailable;

  /// No description provided for @coreContentReportUser.
  ///
  /// In en, this message translates to:
  /// **'user'**
  String get coreContentReportUser;

  /// No description provided for @coreContentReportWallpaper.
  ///
  /// In en, this message translates to:
  /// **'wallpaper'**
  String get coreContentReportWallpaper;

  /// Prompt for the selected report target type.
  ///
  /// In en, this message translates to:
  /// **'Why are you reporting this {contentType}?'**
  String coreContentReportWhy(String contentType);

  /// Prompt for reporting a target with a title or subtitle.
  ///
  /// In en, this message translates to:
  /// **'Why are you reporting this {contentType} ({details})?'**
  String coreContentReportWhyWithDetails(String contentType, String details);

  /// No description provided for @coreContinueWithApple.
  ///
  /// In en, this message translates to:
  /// **'Continue with Apple'**
  String get coreContinueWithApple;

  /// No description provided for @coreContinueWithGoogle.
  ///
  /// In en, this message translates to:
  /// **'Continue with Google'**
  String get coreContinueWithGoogle;

  /// No description provided for @coreContributorCouldNotLoad.
  ///
  /// In en, this message translates to:
  /// **'Could not load this profile'**
  String get coreContributorCouldNotLoad;

  /// No description provided for @coreContributorGithub.
  ///
  /// In en, this message translates to:
  /// **'GitHub'**
  String get coreContributorGithub;

  /// No description provided for @coreContributorTwitter.
  ///
  /// In en, this message translates to:
  /// **'Twitter'**
  String get coreContributorTwitter;

  /// No description provided for @coreContributorWebsite.
  ///
  /// In en, this message translates to:
  /// **'Website'**
  String get coreContributorWebsite;

  /// No description provided for @coreCouldNotLoadChangelog.
  ///
  /// In en, this message translates to:
  /// **'Could not load the changelog'**
  String get coreCouldNotLoadChangelog;

  /// No description provided for @coreCouldNotLoadWallpaperForEditing.
  ///
  /// In en, this message translates to:
  /// **'Could not load wallpaper for editing'**
  String get coreCouldNotLoadWallpaperForEditing;

  /// No description provided for @coreCouldNotUpdateFavourites.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t update favourites. Try again.'**
  String get coreCouldNotUpdateFavourites;

  /// No description provided for @coreCreatorPreviewDescription.
  ///
  /// In en, this message translates to:
  /// **'Check out this creator profile on Prism.'**
  String get coreCreatorPreviewDescription;

  /// Default title for the home feed banner when Remote Config has no campaign copy.
  ///
  /// In en, this message translates to:
  /// **'Join our Telegram'**
  String get coreDefaultBanner;

  /// No description provided for @coreDepthEffectAutoLongTip.
  ///
  /// In en, this message translates to:
  /// **'Depth Effect turns on by itself. On iOS 18 or older, keep widgets off the space under the clock.'**
  String get coreDepthEffectAutoLongTip;

  /// No description provided for @coreDepthEffectAutoTip.
  ///
  /// In en, this message translates to:
  /// **'Depth Effect turns on by itself.'**
  String get coreDepthEffectAutoTip;

  /// No description provided for @coreDepthEffectBadge.
  ///
  /// In en, this message translates to:
  /// **'Depth'**
  String get coreDepthEffectBadge;

  /// No description provided for @coreDepthEffectBadgeSemantic.
  ///
  /// In en, this message translates to:
  /// **'Works with Depth Effect'**
  String get coreDepthEffectBadgeSemantic;

  /// No description provided for @coreDepthEffectMenuShortTip.
  ///
  /// In en, this message translates to:
  /// **'Tap ••• then Depth Effect.'**
  String get coreDepthEffectMenuShortTip;

  /// No description provided for @coreDepthEffectMenuTip.
  ///
  /// In en, this message translates to:
  /// **'In the Lock Screen editor, tap ••• then Depth Effect.'**
  String get coreDepthEffectMenuTip;

  /// Spatial Scene text: coreSpatialBadge.
  ///
  /// In en, this message translates to:
  /// **'Spatial'**
  String get coreSpatialBadge;

  /// Spatial Scene text: coreSpatialBadgeSemantic.
  ///
  /// In en, this message translates to:
  /// **'Works as a Spatial Scene'**
  String get coreSpatialBadgeSemantic;

  /// Spatial Scene text: coreSpatialSceneTip.
  ///
  /// In en, this message translates to:
  /// **'In the Lock Screen editor, tap the Spatial Scene button.'**
  String get coreSpatialSceneTip;

  /// No description provided for @coreDeviceCannotSetScreen.
  ///
  /// In en, this message translates to:
  /// **'This device can\'t set that screen.'**
  String get coreDeviceCannotSetScreen;

  /// No description provided for @coreDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get coreDone;

  /// Decrease direction for coin balance accessibility text.
  ///
  /// In en, this message translates to:
  /// **'down {coins}'**
  String coreDown(int coins);

  /// No description provided for @coreDownloadNotFinishedCoinsReturned.
  ///
  /// In en, this message translates to:
  /// **'Your last download did not finish. Coins returned.'**
  String get coreDownloadNotFinishedCoinsReturned;

  /// No description provided for @coreDownloadPrismPreviewDescription.
  ///
  /// In en, this message translates to:
  /// **'Download Prism to discover beautiful wallpapers.'**
  String get coreDownloadPrismPreviewDescription;

  /// No description provided for @coreEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get coreEdit;

  /// No description provided for @coreEditBioHint.
  ///
  /// In en, this message translates to:
  /// **'Tell people about yourself…'**
  String get coreEditBioHint;

  /// No description provided for @coreEditDiscardBody.
  ///
  /// In en, this message translates to:
  /// **'Your edits have not been saved.'**
  String get coreEditDiscardBody;

  /// No description provided for @coreEditDiscardTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard changes?'**
  String get coreEditDiscardTitle;

  /// No description provided for @coreEditEmailInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid email address.'**
  String get coreEditEmailInvalid;

  /// Validation error for a named profile link.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid {kind} link.'**
  String coreEditKindLinkInvalid(String kind);

  /// Shown under Save when a profile link of another type is not valid. kind is the link type name, for example Telegram.
  ///
  /// In en, this message translates to:
  /// **'Fix your {kind} link to save.'**
  String coreEditFixLink(String kind);

  /// No description provided for @coreEditLinkInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid link.'**
  String get coreEditLinkInvalid;

  /// No description provided for @coreEditProfile.
  ///
  /// In en, this message translates to:
  /// **'Edit profile'**
  String get coreEditProfile;

  /// Label for a profile link field.
  ///
  /// In en, this message translates to:
  /// **'{kind} link'**
  String coreEditProfileLink(String kind);

  /// No description provided for @coreEditRemoveBioTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove bio?'**
  String get coreEditRemoveBioTitle;

  /// No description provided for @coreEditRemoveConfirm.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get coreEditRemoveConfirm;

  /// Confirmation title when removing a profile item.
  ///
  /// In en, this message translates to:
  /// **'Remove {item}?'**
  String coreEditRemoveTitle(String item);

  /// No description provided for @coreEditUsernameAvailable.
  ///
  /// In en, this message translates to:
  /// **'Username available'**
  String get coreEditUsernameAvailable;

  /// No description provided for @coreEditUsernameChars.
  ///
  /// In en, this message translates to:
  /// **'Use letters, numbers and underscores only.'**
  String get coreEditUsernameChars;

  /// No description provided for @coreEditUsernameAllCaps.
  ///
  /// In en, this message translates to:
  /// **'Use at least one lowercase letter.'**
  String get coreEditUsernameAllCaps;

  /// Username minimum length validation error.
  ///
  /// In en, this message translates to:
  /// **'Use at least {length} characters.'**
  String coreEditUsernameMinLength(int length);

  /// Username format requirement shown on profile editing.
  ///
  /// In en, this message translates to:
  /// **'Use {length} or more letters, numbers or underscores (_).'**
  String coreEditUsernameRule(int length);

  /// No description provided for @coreEditUsernameTaken.
  ///
  /// In en, this message translates to:
  /// **'That username is taken.'**
  String get coreEditUsernameTaken;

  /// No description provided for @coreEditUsernameTakenSemantic.
  ///
  /// In en, this message translates to:
  /// **'Username taken'**
  String get coreEditUsernameTakenSemantic;

  /// No description provided for @coreFavourite.
  ///
  /// In en, this message translates to:
  /// **'Favourite'**
  String get coreFavourite;

  /// Megabyte file size shown in wallpaper details.
  ///
  /// In en, this message translates to:
  /// **'{size} MB'**
  String coreFileSizeMegabytes(String size);

  /// No description provided for @coreGenericSignInError.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong, please try again!'**
  String get coreGenericSignInError;

  /// No description provided for @coreGooglePlayServicesSignInError.
  ///
  /// In en, this message translates to:
  /// **'Google Play services on this device cannot sign in.'**
  String get coreGooglePlayServicesSignInError;

  /// No description provided for @coreGoogleSignInNetworkError.
  ///
  /// In en, this message translates to:
  /// **'Google sign-in failed. Check your connection and try again.'**
  String get coreGoogleSignInNetworkError;

  /// No description provided for @coreHomeScreen.
  ///
  /// In en, this message translates to:
  /// **'home screen'**
  String get coreHomeScreen;

  /// No description provided for @coreHomeScreenSetupUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Home screen setups are no longer available.'**
  String get coreHomeScreenSetupUnavailable;

  /// Title of the page for a link that leads nowhere.
  ///
  /// In en, this message translates to:
  /// **'This link does not work'**
  String get coreLinkNotWorking;

  /// No description provided for @coreInvalidLinkBody.
  ///
  /// In en, this message translates to:
  /// **'It may have expired or been removed.'**
  String get coreInvalidLinkBody;

  /// Referral link preview title.
  ///
  /// In en, this message translates to:
  /// **'{name} invited you to Prism'**
  String coreInvitedToPrismTitle(String name);

  /// No description provided for @coreIosWallpaperGuideBody.
  ///
  /// In en, this message translates to:
  /// **'iOS does not let apps change your wallpaper. Finish in Photos:'**
  String get coreIosWallpaperGuideBody;

  /// No description provided for @coreJoinPrismPreviewTitle.
  ///
  /// In en, this message translates to:
  /// **'Join Prism'**
  String get coreJoinPrismPreviewTitle;

  /// No description provided for @coreKeepPrismOpen.
  ///
  /// In en, this message translates to:
  /// **'Keep Prism open and try again.'**
  String get coreKeepPrismOpen;

  /// No description provided for @coreLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading'**
  String get coreLoading;

  /// No description provided for @coreLoadingMoreFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load more. Tap to retry'**
  String get coreLoadingMoreFailed;

  /// No description provided for @coreLoadingWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Loading wallpaper'**
  String get coreLoadingWallpaper;

  /// No description provided for @coreLockScreen.
  ///
  /// In en, this message translates to:
  /// **'lock screen'**
  String get coreLockScreen;

  /// No description provided for @coreMatchAccent.
  ///
  /// In en, this message translates to:
  /// **'Match accent'**
  String get coreMatchAccent;

  /// No description provided for @coreName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get coreName;

  /// No description provided for @coreNoWallpaperUrl.
  ///
  /// In en, this message translates to:
  /// **'No wallpaper URL available'**
  String get coreNoWallpaperUrl;

  /// No description provided for @coreNotNow.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get coreNotNow;

  /// No description provided for @coreOpenPhotos.
  ///
  /// In en, this message translates to:
  /// **'Open Photos'**
  String get coreOpenPhotos;

  /// No description provided for @coreOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Open settings'**
  String get coreOpenSettings;

  /// No description provided for @corePairPickerDownloads.
  ///
  /// In en, this message translates to:
  /// **'Downloads'**
  String get corePairPickerDownloads;

  /// No description provided for @corePairPickerFavourites.
  ///
  /// In en, this message translates to:
  /// **'Favourites'**
  String get corePairPickerFavourites;

  /// No description provided for @corePairPickerHistory.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get corePairPickerHistory;

  /// No description provided for @corePairPickerNoDownloads.
  ///
  /// In en, this message translates to:
  /// **'No downloads yet.'**
  String get corePairPickerNoDownloads;

  /// No description provided for @corePairPickerNoFavourites.
  ///
  /// In en, this message translates to:
  /// **'No favourites yet.'**
  String get corePairPickerNoFavourites;

  /// No description provided for @corePairPickerNoHistory.
  ///
  /// In en, this message translates to:
  /// **'No history yet.'**
  String get corePairPickerNoHistory;

  /// No description provided for @corePairPickerTitle.
  ///
  /// In en, this message translates to:
  /// **'Pick a lock screen wallpaper'**
  String get corePairPickerTitle;

  /// No description provided for @corePairPickerUseWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Use this wallpaper for the lock screen'**
  String get corePairPickerUseWallpaper;

  /// No description provided for @corePhotosPermissionMessage.
  ///
  /// In en, this message translates to:
  /// **'Allow Prism to add photos in Settings to save wallpapers.'**
  String get corePhotosPermissionMessage;

  /// No description provided for @corePhotosStepOpen.
  ///
  /// In en, this message translates to:
  /// **'Open Photos.'**
  String get corePhotosStepOpen;

  /// No description provided for @corePhotosStepShare.
  ///
  /// In en, this message translates to:
  /// **'Tap Share.'**
  String get corePhotosStepShare;

  /// No description provided for @corePhotosStepUseAsWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Tap Use as Wallpaper.'**
  String get corePhotosStepUseAsWallpaper;

  /// Version message in the changelog sheet.
  ///
  /// In en, this message translates to:
  /// **'You are on version {version}.'**
  String corePopupAppVersion(String version);

  /// Warning shown before removing profile information.
  ///
  /// In en, this message translates to:
  /// **'This can\'t be undone.'**
  String get corePopupCannotUndo;

  /// Item name in the cover photo removal confirmation.
  ///
  /// In en, this message translates to:
  /// **'cover photo'**
  String get corePopupCoverPhoto;

  /// Confirmation action for discarding profile edits.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get corePopupDiscard;

  /// Item name in the profile photo removal confirmation.
  ///
  /// In en, this message translates to:
  /// **'profile photo'**
  String get corePopupProfilePhoto;

  /// Title for the app changelog sheet.
  ///
  /// In en, this message translates to:
  /// **'What\'s new'**
  String get corePopupWhatsNew;

  /// No description provided for @corePreviousWallpaperRestored.
  ///
  /// In en, this message translates to:
  /// **'Previous wallpaper restored'**
  String get corePreviousWallpaperRestored;

  /// No description provided for @coreProfileSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save your profile. Please try again.'**
  String get coreProfileSaveFailed;

  /// No description provided for @coreProfileUpdated.
  ///
  /// In en, this message translates to:
  /// **'Profile updated'**
  String get coreProfileUpdated;

  /// Toast when this account already used an invite.
  ///
  /// In en, this message translates to:
  /// **'This account has already used an invite.'**
  String get coreReferralAlreadyUsed;

  /// Toast after an invite paid coins to the new account.
  ///
  /// In en, this message translates to:
  /// **'Your invite added {coins} coins.'**
  String coreReferralClaimed(int coins);

  /// Toast when the inviter reached the daily invite limit. The app tries again later.
  ///
  /// In en, this message translates to:
  /// **'Your friend reached today\'s invite limit. Open Prism tomorrow to try again.'**
  String get coreReferralFriendDailyLimit;

  /// Toast when the inviter joined Prism after the invited person.
  ///
  /// In en, this message translates to:
  /// **'Your friend joined Prism after you, so this invite adds no coins.'**
  String get coreReferralFriendJoinedLater;

  /// Toast when the inviter reached the total invite limit.
  ///
  /// In en, this message translates to:
  /// **'Your friend has used all their invites, so this one adds no coins.'**
  String get coreReferralFriendLimit;

  /// Toast when the account is too old for an invite reward.
  ///
  /// In en, this message translates to:
  /// **'Invite coins are for new accounts only.'**
  String get coreReferralNewAccountsOnly;

  /// Toast when a person opens their own invite link.
  ///
  /// In en, this message translates to:
  /// **'This is your own invite link. Send it to a friend.'**
  String get coreReferralOwnLink;

  /// Toast after a referral is recorded for a signed-out user.
  ///
  /// In en, this message translates to:
  /// **'Referral saved. Sign in to claim +{coins} coins.'**
  String coreReferralSaved(int coins);

  /// No description provided for @coreRelativeTimeDaysAgo.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 day ago} other{{count} days ago}}'**
  String coreRelativeTimeDaysAgo(int count);

  /// No description provided for @coreRelativeTimeDaysFromNow.
  ///
  /// In en, this message translates to:
  /// **'in {count, plural, one{1 day} other{{count} days}}'**
  String coreRelativeTimeDaysFromNow(int count);

  /// No description provided for @coreRelativeTimeHoursAgo.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 hour ago} other{{count} hours ago}}'**
  String coreRelativeTimeHoursAgo(int count);

  /// No description provided for @coreRelativeTimeHoursFromNow.
  ///
  /// In en, this message translates to:
  /// **'in {count, plural, one{1 hour} other{{count} hours}}'**
  String coreRelativeTimeHoursFromNow(int count);

  /// No description provided for @coreRelativeTimeJustNow.
  ///
  /// In en, this message translates to:
  /// **'Just now'**
  String get coreRelativeTimeJustNow;

  /// No description provided for @coreRelativeTimeMinutesAgo.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 minute ago} other{{count} minutes ago}}'**
  String coreRelativeTimeMinutesAgo(int count);

  /// No description provided for @coreRelativeTimeMinutesFromNow.
  ///
  /// In en, this message translates to:
  /// **'in {count, plural, one{1 minute} other{{count} minutes}}'**
  String coreRelativeTimeMinutesFromNow(int count);

  /// No description provided for @coreRemoveBio.
  ///
  /// In en, this message translates to:
  /// **'Remove bio'**
  String get coreRemoveBio;

  /// No description provided for @coreReport.
  ///
  /// In en, this message translates to:
  /// **'Report'**
  String get coreReport;

  /// No description provided for @coreReportCouldNotSubmit.
  ///
  /// In en, this message translates to:
  /// **'Could not submit your report. Please try again.'**
  String get coreReportCouldNotSubmit;

  /// No description provided for @coreReportDetailsHint.
  ///
  /// In en, this message translates to:
  /// **'Anything else we should know'**
  String get coreReportDetailsHint;

  /// No description provided for @coreReportDetailsOptional.
  ///
  /// In en, this message translates to:
  /// **'Details (optional)'**
  String get coreReportDetailsOptional;

  /// No description provided for @coreReportReasonCopyright.
  ///
  /// In en, this message translates to:
  /// **'Copyright / ownership'**
  String get coreReportReasonCopyright;

  /// No description provided for @coreReportReasonHarassment.
  ///
  /// In en, this message translates to:
  /// **'Harassment or hate'**
  String get coreReportReasonHarassment;

  /// No description provided for @coreReportReasonOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get coreReportReasonOther;

  /// No description provided for @coreReportReasonSexual.
  ///
  /// In en, this message translates to:
  /// **'Sexual or adult content'**
  String get coreReportReasonSexual;

  /// No description provided for @coreReportReasonSpam.
  ///
  /// In en, this message translates to:
  /// **'Spam or misleading'**
  String get coreReportReasonSpam;

  /// No description provided for @coreReportSent.
  ///
  /// In en, this message translates to:
  /// **'Report sent. Thank you.'**
  String get coreReportSent;

  /// No description provided for @coreRestorePreviousWallpaperFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t restore the previous wallpaper. Set it again from Wallpaper history.'**
  String get coreRestorePreviousWallpaperFailed;

  /// No description provided for @coreRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get coreRetry;

  /// No description provided for @coreRetryImage.
  ///
  /// In en, this message translates to:
  /// **'Retry image'**
  String get coreRetryImage;

  /// Retry action for one screen after a partial wallpaper set.
  ///
  /// In en, this message translates to:
  /// **'Retry {screen}'**
  String coreRetryOnScreen(String screen);

  /// No description provided for @coreSaveChanges.
  ///
  /// In en, this message translates to:
  /// **'Save changes'**
  String get coreSaveChanges;

  /// No description provided for @coreSeeFullChangelog.
  ///
  /// In en, this message translates to:
  /// **'See the full changelog'**
  String get coreSeeFullChangelog;

  /// No description provided for @coreSeeMore.
  ///
  /// In en, this message translates to:
  /// **'See more'**
  String get coreSeeMore;

  /// Accessible count of selected items.
  ///
  /// In en, this message translates to:
  /// **'{count} selected'**
  String coreSelectCount(int count);

  /// No description provided for @coreSendReport.
  ///
  /// In en, this message translates to:
  /// **'Send report'**
  String get coreSendReport;

  /// No description provided for @coreSet.
  ///
  /// In en, this message translates to:
  /// **'Set'**
  String get coreSet;

  /// No description provided for @coreSetItAsWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Set it as your wallpaper'**
  String get coreSetItAsWallpaper;

  /// No description provided for @coreSetWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Set as wallpaper'**
  String get coreSetWallpaper;

  /// Accessible action label for setting a wallpaper on a selected screen.
  ///
  /// In en, this message translates to:
  /// **'Set as wallpaper on {screen}'**
  String coreSetWallpaperOn(String screen);

  /// No description provided for @coreShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get coreShare;

  /// Text shared with a wallpaper image card.
  ///
  /// In en, this message translates to:
  /// **'🔥Check this out ➜ {link}'**
  String coreShareCardClipboard(String link);

  /// No description provided for @coreShareFormatStory.
  ///
  /// In en, this message translates to:
  /// **'Story'**
  String get coreShareFormatStory;

  /// No description provided for @coreShareFormatPost.
  ///
  /// In en, this message translates to:
  /// **'Post'**
  String get coreShareFormatPost;

  /// No description provided for @coreShareFormatClean.
  ///
  /// In en, this message translates to:
  /// **'Clean'**
  String get coreShareFormatClean;

  /// No description provided for @coreShareTargetInstagram.
  ///
  /// In en, this message translates to:
  /// **'Instagram'**
  String get coreShareTargetInstagram;

  /// No description provided for @coreShareTargetCopyLink.
  ///
  /// In en, this message translates to:
  /// **'Copy link'**
  String get coreShareTargetCopyLink;

  /// Share sheet target and sheet title. Opens a sheet with a QR code and a short link that opens this wallpaper on a computer.
  ///
  /// In en, this message translates to:
  /// **'Open on computer'**
  String get coreShareOpenOnComputer;

  /// Instruction under the Open on computer title. The link and QR code are shown below it.
  ///
  /// In en, this message translates to:
  /// **'Type this link in a browser on your computer, or scan the code.'**
  String get coreShareOpenOnComputerBody;

  /// Screen reader label for the QR code image. {link} is the short link shown under it.
  ///
  /// In en, this message translates to:
  /// **'QR code for {link}'**
  String coreShareOpenOnComputerQr(String link);

  /// No description provided for @coreShareTargetSaveImage.
  ///
  /// In en, this message translates to:
  /// **'Save image'**
  String get coreShareTargetSaveImage;

  /// No description provided for @coreShareTargetMore.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get coreShareTargetMore;

  /// Byline on a shared wallpaper image. creator is a handle such as @maya.
  ///
  /// In en, this message translates to:
  /// **'by {creator}'**
  String coreShareCardBy(String creator);

  /// No description provided for @coreShareImageSaved.
  ///
  /// In en, this message translates to:
  /// **'Image saved'**
  String get coreShareImageSaved;

  /// No description provided for @coreShareImageFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save the image. Try again.'**
  String get coreShareImageFailed;

  /// No description provided for @coreShareInstagramFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open Instagram. Try again.'**
  String get coreShareInstagramFailed;

  /// No description provided for @coreSharePreviewFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t make this image. More shares the link instead.'**
  String get coreSharePreviewFailed;

  /// No description provided for @coreShareLinkCopied.
  ///
  /// In en, this message translates to:
  /// **'Sharing link copied!'**
  String get coreShareLinkCopied;

  /// Share-sheet text for the user's profile link.
  ///
  /// In en, this message translates to:
  /// **'Hey check out my profile on Prism ➜ {link}'**
  String coreShareProfileClipboard(String link);

  /// Clipboard text for a wallpaper share link.
  ///
  /// In en, this message translates to:
  /// **'Hey check this out ➜ {link}'**
  String coreShareWallpaperClipboard(String link);

  /// No description provided for @coreShareWallpaperGeneric.
  ///
  /// In en, this message translates to:
  /// **'This bundled wallpaper is available in the Prism app.'**
  String get coreShareWallpaperGeneric;

  /// No description provided for @coreSignInFeatureBody.
  ///
  /// In en, this message translates to:
  /// **'Your account keeps your coins, favourites and uploads in one place.'**
  String get coreSignInFeatureBody;

  /// Sign-in requirement heading for a feature.
  ///
  /// In en, this message translates to:
  /// **'Sign in to use {feature}'**
  String coreSignInFeatureTitle(String feature);

  /// No description provided for @coreSignInPopupBody.
  ///
  /// In en, this message translates to:
  /// **'Keep your favourites, uploads and coins on every device.'**
  String get coreSignInPopupBody;

  /// No description provided for @coreSignInPopupTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in to Prism'**
  String get coreSignInPopupTitle;

  /// No description provided for @coreSignInPromptAction.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get coreSignInPromptAction;

  /// No description provided for @coreSignInToReportContent.
  ///
  /// In en, this message translates to:
  /// **'Sign in to report content'**
  String get coreSignInToReportContent;

  /// No description provided for @coreSignInToSyncFavourites.
  ///
  /// In en, this message translates to:
  /// **'Sign in to keep your favourites on every device'**
  String get coreSignInToSyncFavourites;

  /// No description provided for @coreSignInToSaveWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Sign in to save this wallpaper'**
  String get coreSignInToSaveWallpaper;

  /// No description provided for @coreSignInToSetWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Sign in to set this wallpaper'**
  String get coreSignInToSetWallpaper;

  /// No description provided for @coreSignInToFavouriteWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Sign in to add this wallpaper to favourites'**
  String get coreSignInToFavouriteWallpaper;

  /// No description provided for @coreSignInToEditWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Sign in to edit this wallpaper'**
  String get coreSignInToEditWallpaper;

  /// No description provided for @coreAppleSignInNetworkError.
  ///
  /// In en, this message translates to:
  /// **'Apple sign-in failed. Check your connection and try again.'**
  String get coreAppleSignInNetworkError;

  /// No description provided for @coreNoGoogleAccountOnPhone.
  ///
  /// In en, this message translates to:
  /// **'Add a Google account to this phone first, then try again.'**
  String get coreNoGoogleAccountOnPhone;

  /// No description provided for @coreAppleAccountOnAndroid.
  ///
  /// In en, this message translates to:
  /// **'Joined with Apple? That account opens only on iPhone and iPad. For help, write to {email}.'**
  String coreAppleAccountOnAndroid(String email);

  /// No description provided for @coreSigningIn.
  ///
  /// In en, this message translates to:
  /// **'Signing in'**
  String get coreSigningIn;

  /// No description provided for @coreSomethingWentWrong.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Try again.'**
  String get coreSomethingWentWrong;

  /// Next streak reward label.
  ///
  /// In en, this message translates to:
  /// **'Next +{coins}'**
  String coreStreakNext(int coins);

  /// Screen reader summary of streak and next reward.
  ///
  /// In en, this message translates to:
  /// **'{days} day streak, next reward {coins} coins'**
  String coreStreakSemantics(int days, int coins);

  /// Label for the custom accent color option.
  ///
  /// In en, this message translates to:
  /// **'Custom color'**
  String get coreCustomAccent;

  /// Label for the hex color code text field.
  ///
  /// In en, this message translates to:
  /// **'Hex code'**
  String get coreCustomAccentHex;

  /// Label for the hue slider of the custom accent color picker.
  ///
  /// In en, this message translates to:
  /// **'Hue'**
  String get coreCustomAccentHue;

  /// Label for the saturation slider of the custom accent color picker.
  ///
  /// In en, this message translates to:
  /// **'Saturation'**
  String get coreCustomAccentSaturation;

  /// Label for the lightness slider of the custom accent color picker.
  ///
  /// In en, this message translates to:
  /// **'Lightness'**
  String get coreCustomAccentLightness;

  /// Error shown when the hex color code is not 6 hex digits.
  ///
  /// In en, this message translates to:
  /// **'Enter 6 hex digits, like #E57697.'**
  String get coreCustomAccentInvalidHex;

  /// Warning shown when the custom accent is too close to the theme background.
  ///
  /// In en, this message translates to:
  /// **'This color is hard to see on this theme. Pick a lighter or darker shade.'**
  String get coreCustomAccentLowContrast;

  /// Button label that applies the custom accent color.
  ///
  /// In en, this message translates to:
  /// **'Use color'**
  String get coreCustomAccentApply;

  /// Accessibility label for a selectable system accent colour.
  ///
  /// In en, this message translates to:
  /// **'Accent colour {index} of {count}'**
  String coreThemeAccentSemanticLabel(int index, int count);

  /// No description provided for @coreThemeAmoled.
  ///
  /// In en, this message translates to:
  /// **'AMOLED'**
  String get coreThemeAmoled;

  /// No description provided for @coreThemeCoffee.
  ///
  /// In en, this message translates to:
  /// **'Coffee'**
  String get coreThemeCoffee;

  /// No description provided for @coreThemeCottonBlue.
  ///
  /// In en, this message translates to:
  /// **'Cotton Blue'**
  String get coreThemeCottonBlue;

  /// No description provided for @coreThemeCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom theme'**
  String get coreThemeCustom;

  /// No description provided for @coreThemeDeepOcean.
  ///
  /// In en, this message translates to:
  /// **'Deep Ocean'**
  String get coreThemeDeepOcean;

  /// No description provided for @coreThemeFrostWhite.
  ///
  /// In en, this message translates to:
  /// **'Frost White'**
  String get coreThemeFrostWhite;

  /// No description provided for @coreThemeJungle.
  ///
  /// In en, this message translates to:
  /// **'Jungle'**
  String get coreThemeJungle;

  /// No description provided for @coreThemeLocked.
  ///
  /// In en, this message translates to:
  /// **'Locked'**
  String get coreThemeLocked;

  /// No description provided for @coreThemeMaterialDark.
  ///
  /// In en, this message translates to:
  /// **'Material Dark'**
  String get coreThemeMaterialDark;

  /// No description provided for @coreThemeMaterialYou.
  ///
  /// In en, this message translates to:
  /// **'Material You'**
  String get coreThemeMaterialYou;

  /// No description provided for @coreThemeOlive.
  ///
  /// In en, this message translates to:
  /// **'Olive'**
  String get coreThemeOlive;

  /// No description provided for @coreThemePepper.
  ///
  /// In en, this message translates to:
  /// **'Pepper'**
  String get coreThemePepper;

  /// No description provided for @coreThemeRose.
  ///
  /// In en, this message translates to:
  /// **'Rose'**
  String get coreThemeRose;

  /// No description provided for @coreThemeSky.
  ///
  /// In en, this message translates to:
  /// **'Sky'**
  String get coreThemeSky;

  /// No description provided for @coreThemeSteel.
  ///
  /// In en, this message translates to:
  /// **'Steel'**
  String get coreThemeSteel;

  /// No description provided for @coreThemeSpooky.
  ///
  /// In en, this message translates to:
  /// **'Spooky'**
  String get coreThemeSpooky;

  /// No description provided for @spookyBannerTitle.
  ///
  /// In en, this message translates to:
  /// **'The Spooky theme is here'**
  String get spookyBannerTitle;

  /// No description provided for @spookyBannerSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Orange, black and a few spiders. Free. Tap to try it.'**
  String get spookyBannerSubtitle;

  /// No description provided for @spookyAnnouncementTitle.
  ///
  /// In en, this message translates to:
  /// **'New: the Spooky theme 🎃'**
  String get spookyAnnouncementTitle;

  /// No description provided for @spookyAnnouncementBody.
  ///
  /// In en, this message translates to:
  /// **'Orange, black and a few spiders. It is free. Tap to try it.'**
  String get spookyAnnouncementBody;

  /// No description provided for @coreThemeDiwali.
  ///
  /// In en, this message translates to:
  /// **'Diwali'**
  String get coreThemeDiwali;

  /// No description provided for @diwaliBannerTitle.
  ///
  /// In en, this message translates to:
  /// **'The Diwali theme is here'**
  String get diwaliBannerTitle;

  /// No description provided for @diwaliBannerSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Diyas, fireworks and gold. Free. Tap to try it.'**
  String get diwaliBannerSubtitle;

  /// No description provided for @diwaliAnnouncementTitle.
  ///
  /// In en, this message translates to:
  /// **'New: the Diwali theme 🪔'**
  String get diwaliAnnouncementTitle;

  /// No description provided for @diwaliAnnouncementBody.
  ///
  /// In en, this message translates to:
  /// **'Diyas, fireworks and gold. It is free. Tap to try it.'**
  String get diwaliAnnouncementBody;

  /// No description provided for @coreThemeWinter.
  ///
  /// In en, this message translates to:
  /// **'Winter'**
  String get coreThemeWinter;

  /// No description provided for @winterBannerTitle.
  ///
  /// In en, this message translates to:
  /// **'The Winter theme is here'**
  String get winterBannerTitle;

  /// No description provided for @winterBannerSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Cool blues and soft snow, in light and dark. Free. Tap to try it.'**
  String get winterBannerSubtitle;

  /// No description provided for @winterAnnouncementTitle.
  ///
  /// In en, this message translates to:
  /// **'New: the Winter theme ❄️'**
  String get winterAnnouncementTitle;

  /// No description provided for @winterAnnouncementBody.
  ///
  /// In en, this message translates to:
  /// **'Cool blues and soft snow for the holidays. It is free. Tap to try it.'**
  String get winterAnnouncementBody;

  /// No description provided for @winterNewYearGreeting.
  ///
  /// In en, this message translates to:
  /// **'Happy New Year'**
  String get winterNewYearGreeting;

  /// No description provided for @coreTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get coreTryAgain;

  /// No description provided for @coreUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get coreUndo;

  /// Increase direction for coin balance accessibility text.
  ///
  /// In en, this message translates to:
  /// **'up {coins}'**
  String coreUp(int coins);

  /// No description provided for @coreUploadFailureDailyLimit.
  ///
  /// In en, this message translates to:
  /// **'You reached today’s upload limit. Try again tomorrow.'**
  String get coreUploadFailureDailyLimit;

  /// No description provided for @coreUploadFailureFileType.
  ///
  /// In en, this message translates to:
  /// **'That file type is not supported. Use a JPG, PNG, WebP or HEIC image.'**
  String get coreUploadFailureFileType;

  /// No description provided for @coreUploadFailureGeneric.
  ///
  /// In en, this message translates to:
  /// **'The upload did not finish. Your image is still here, so you can try again.'**
  String get coreUploadFailureGeneric;

  /// No description provided for @coreUploadFailureInProgress.
  ///
  /// In en, this message translates to:
  /// **'An upload is already in progress. Wait a moment, then try again.'**
  String get coreUploadFailureInProgress;

  /// No description provided for @coreUploadFailureOversize.
  ///
  /// In en, this message translates to:
  /// **'This image is over 15 MB. Choose a smaller one.'**
  String get coreUploadFailureOversize;

  /// No description provided for @coreUploadFailureSignIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in again to upload.'**
  String get coreUploadFailureSignIn;

  /// No description provided for @coreUploadFailureWeeklyLimit.
  ///
  /// In en, this message translates to:
  /// **'You reached this week’s free upload limit.'**
  String get coreUploadFailureWeeklyLimit;

  /// No description provided for @coreUploadSubmittedSuccess.
  ///
  /// In en, this message translates to:
  /// **'Your wall is submitted and is under review.'**
  String get coreUploadSubmittedSuccess;

  /// No description provided for @coreUsername.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get coreUsername;

  /// No description provided for @coreUsernameCheckFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t check the username. Try again.'**
  String get coreUsernameCheckFailed;

  /// No description provided for @coreUsernameRequiredToShareProfile.
  ///
  /// In en, this message translates to:
  /// **'Set a username to share your profile'**
  String get coreUsernameRequiredToShareProfile;

  /// No description provided for @coreWallpaperApplied.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper set successfully!'**
  String get coreWallpaperApplied;

  /// No description provided for @coreWallpaperBothScreens.
  ///
  /// In en, this message translates to:
  /// **'Both screens'**
  String get coreWallpaperBothScreens;

  /// Screen reader label for a wallpaper uploaded by a named creator.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper by {name}'**
  String coreWallpaperBySemanticLabel(String name);

  /// No description provided for @coreWallpaperDownloadedPictures.
  ///
  /// In en, this message translates to:
  /// **'Wall downloaded in Pictures/Prism!'**
  String get coreWallpaperDownloadedPictures;

  /// No description provided for @coreWallpaperEditApplyColorFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t apply the colour. Try again.'**
  String get coreWallpaperEditApplyColorFailed;

  /// No description provided for @coreWallpaperErrorGeneric.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t set the wallpaper.'**
  String get coreWallpaperErrorGeneric;

  /// No description provided for @coreWallpaperErrorImageTooLarge.
  ///
  /// In en, this message translates to:
  /// **'This image is too large for your device to set.'**
  String get coreWallpaperErrorImageTooLarge;

  /// No description provided for @coreWallpaperErrorInvalidVideo.
  ///
  /// In en, this message translates to:
  /// **'That video cannot be played as a wallpaper. Try another clip.'**
  String get coreWallpaperErrorInvalidVideo;

  /// No description provided for @coreWallpaperErrorLiveGeneric.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t set the live wallpaper. Try again.'**
  String get coreWallpaperErrorLiveGeneric;

  /// No description provided for @coreWallpaperErrorMemory.
  ///
  /// In en, this message translates to:
  /// **'Not enough memory. Close other apps and try again.'**
  String get coreWallpaperErrorMemory;

  /// No description provided for @coreWallpaperErrorNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'Your device or work profile does not allow wallpaper changes.'**
  String get coreWallpaperErrorNotAllowed;

  /// No description provided for @coreWallpaperErrorPermission.
  ///
  /// In en, this message translates to:
  /// **'Prism does not have permission to read that file.'**
  String get coreWallpaperErrorPermission;

  /// No description provided for @coreWallpaperErrorReadFile.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read the file. Try again.'**
  String get coreWallpaperErrorReadFile;

  /// No description provided for @coreWallpaperErrorSourceTooLarge.
  ///
  /// In en, this message translates to:
  /// **'That file is too large for a live wallpaper.'**
  String get coreWallpaperErrorSourceTooLarge;

  /// No description provided for @coreWallpaperErrorStyle.
  ///
  /// In en, this message translates to:
  /// **'This device could not start that style. Try another one.'**
  String get coreWallpaperErrorStyle;

  /// No description provided for @coreWallpaperErrorSystemPreview.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open the system preview.'**
  String get coreWallpaperErrorSystemPreview;

  /// No description provided for @coreWallpaperErrorTextureDimensions.
  ///
  /// In en, this message translates to:
  /// **'That image is too large for a live wallpaper.'**
  String get coreWallpaperErrorTextureDimensions;

  /// Shown when the phone has not finished setting the wallpaper after 30 seconds. The set can still finish, so this is not an error.
  ///
  /// In en, this message translates to:
  /// **'Still setting your wallpaper. This can take a moment on some phones.'**
  String get coreWallpaperStillSetting;

  /// Snackbar when the lock screen set failed. Its action opens the phone's own wallpaper screen, which some phones (Xiaomi, MIUI) require for the lock screen.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t set the lock screen. Your phone\'s own wallpaper screen can set it.'**
  String get coreWallpaperLockFailedUsePhone;

  /// Snackbar when a Both set changed only the home screen. Its action opens the phone's own wallpaper screen for the lock screen.
  ///
  /// In en, this message translates to:
  /// **'Home screen set. Couldn\'t set the lock screen. Your phone\'s own wallpaper screen can set it.'**
  String get coreWallpaperHomeSetLockFailedUsePhone;

  /// Snackbar action. Opens the phone's own wallpaper screen with this wallpaper. Keep it short.
  ///
  /// In en, this message translates to:
  /// **'Set with phone'**
  String get coreWallpaperSetWithPhone;

  /// No description provided for @coreWallpaperErrorTimeout.
  ///
  /// In en, this message translates to:
  /// **'Timed out. Check your connection and try again.'**
  String get coreWallpaperErrorTimeout;

  /// No description provided for @coreWallpaperHomeScreen.
  ///
  /// In en, this message translates to:
  /// **'Home screen'**
  String get coreWallpaperHomeScreen;

  /// No description provided for @coreWallpaperHomeSetLockFailed.
  ///
  /// In en, this message translates to:
  /// **'Home screen set. Lock screen failed.'**
  String get coreWallpaperHomeSetLockFailed;

  /// No description provided for @coreWallpaperLinkCopyFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t copy the link. Try again.'**
  String get coreWallpaperLinkCopyFailed;

  /// No description provided for @coreWallpaperLinkCreateFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t create the share link. Try again.'**
  String get coreWallpaperLinkCreateFailed;

  /// No description provided for @coreWallpaperLoadTimedOut.
  ///
  /// In en, this message translates to:
  /// **'Timed out loading the wallpaper. Check your connection and try again.'**
  String get coreWallpaperLoadTimedOut;

  /// No description provided for @coreWallpaperLockScreen.
  ///
  /// In en, this message translates to:
  /// **'Lock screen'**
  String get coreWallpaperLockScreen;

  /// No description provided for @coreWallpaperOfflineUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This wallpaper is not saved on this device. Connect to the internet and try again.'**
  String get coreWallpaperOfflineUnavailable;

  /// Feedback when one screen was set but the second screen failed.
  ///
  /// In en, this message translates to:
  /// **'{applied} set. {failed} failed.'**
  String coreWallpaperPartialSet(String applied, String failed);

  /// No description provided for @coreWallpaperPreviewDescription.
  ///
  /// In en, this message translates to:
  /// **'Check out this amazing wallpaper from Prism.'**
  String get coreWallpaperPreviewDescription;

  /// No description provided for @coreWallpaperPreviewTitle.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper on Prism'**
  String get coreWallpaperPreviewTitle;

  /// No description provided for @coreWallpaperSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t set the wallpaper. Try again.'**
  String get coreWallpaperSaveFailed;

  /// iOS toast after a save: how to set the saved wallpaper. Same words as the iPhone's own Share sheet.
  ///
  /// In en, this message translates to:
  /// **'To set it, open it in Photos, tap Share, then Use as Wallpaper.'**
  String get coreIosWallpaperNextStep;

  /// No description provided for @coreWallpaperSavedPhotos.
  ///
  /// In en, this message translates to:
  /// **'Saved to Photos.'**
  String get coreWallpaperSavedPhotos;

  /// No description provided for @coreWallpaperSavedToast.
  ///
  /// In en, this message translates to:
  /// **'Your ad reward was added.'**
  String get coreWallpaperSavedToast;

  /// Save confirmation combined with an optional Lock Screen Depth Effect tip.
  ///
  /// In en, this message translates to:
  /// **'{saved} {tip}'**
  String coreWallpaperSavedWithTip(String saved, String tip);

  /// No description provided for @coreWallpaperSemanticLabel.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper'**
  String get coreWallpaperSemanticLabel;

  /// No description provided for @coreWallpaperSet.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper set'**
  String get coreWallpaperSet;

  /// No description provided for @coreWallpaperShareFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t share this wallpaper right now.'**
  String get coreWallpaperShareFailed;

  /// No description provided for @coreWallpaperShareRetryFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t share this wallpaper. Try again.'**
  String get coreWallpaperShareRetryFailed;

  /// No description provided for @debugAdminReviewDescription.
  ///
  /// In en, this message translates to:
  /// **'Content moderation and push notification tool'**
  String get debugAdminReviewDescription;

  /// No description provided for @debugAdminShortcuts.
  ///
  /// In en, this message translates to:
  /// **'Admin shortcuts'**
  String get debugAdminShortcuts;

  /// No description provided for @debugLiveActivityPreview.
  ///
  /// In en, this message translates to:
  /// **'Preview Live Activity'**
  String get debugLiveActivityPreview;

  /// No description provided for @debugLiveActivityPreviewDescription.
  ///
  /// In en, this message translates to:
  /// **'Runs a sample AI generation activity: ready after 8 seconds'**
  String get debugLiveActivityPreviewDescription;

  /// No description provided for @debugLiveActivityUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Live Activities are off or not supported'**
  String get debugLiveActivityUnavailable;

  /// No description provided for @debugReviewActivityPreview.
  ///
  /// In en, this message translates to:
  /// **'Preview review queue activity'**
  String get debugReviewActivityPreview;

  /// No description provided for @debugReviewActivityPreviewDescription.
  ///
  /// In en, this message translates to:
  /// **'Shows the walls waiting for review on the Lock Screen'**
  String get debugReviewActivityPreviewDescription;

  /// No description provided for @debugAllTags.
  ///
  /// In en, this message translates to:
  /// **'All tags'**
  String get debugAllTags;

  /// No description provided for @debugAndroidVersion.
  ///
  /// In en, this message translates to:
  /// **'Android Version'**
  String get debugAndroidVersion;

  /// No description provided for @debugAnimationSpeed.
  ///
  /// In en, this message translates to:
  /// **'Animation speed'**
  String get debugAnimationSpeed;

  /// No description provided for @debugAppInfo.
  ///
  /// In en, this message translates to:
  /// **'App info'**
  String get debugAppInfo;

  /// No description provided for @debugAppName.
  ///
  /// In en, this message translates to:
  /// **'App Name'**
  String get debugAppName;

  /// No description provided for @debugAppVersion.
  ///
  /// In en, this message translates to:
  /// **'App Version'**
  String get debugAppVersion;

  /// No description provided for @debugAutoScrollOff.
  ///
  /// In en, this message translates to:
  /// **'Turn off auto-scroll'**
  String get debugAutoScrollOff;

  /// No description provided for @debugAutoScrollOn.
  ///
  /// In en, this message translates to:
  /// **'Turn on auto-scroll'**
  String get debugAutoScrollOn;

  /// No description provided for @debugBackendName.
  ///
  /// In en, this message translates to:
  /// **'Backend: {backend}'**
  String debugBackendName(String backend);

  /// No description provided for @debugBoard.
  ///
  /// In en, this message translates to:
  /// **'Board'**
  String get debugBoard;

  /// No description provided for @debugBrand.
  ///
  /// In en, this message translates to:
  /// **'Brand'**
  String get debugBrand;

  /// No description provided for @debugBuildNumber.
  ///
  /// In en, this message translates to:
  /// **'Build Number'**
  String get debugBuildNumber;

  /// No description provided for @debugBuildSignature.
  ///
  /// In en, this message translates to:
  /// **'Build Signature'**
  String get debugBuildSignature;

  /// No description provided for @debugCacheCleared.
  ///
  /// In en, this message translates to:
  /// **'App cache cleared'**
  String get debugCacheCleared;

  /// No description provided for @debugCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get debugCancel;

  /// No description provided for @debugCheckLogsRetry.
  ///
  /// In en, this message translates to:
  /// **'Check the logs, then try again.'**
  String get debugCheckLogsRetry;

  /// No description provided for @debugClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get debugClear;

  /// No description provided for @debugClearAll.
  ///
  /// In en, this message translates to:
  /// **'Clear all'**
  String get debugClearAll;

  /// No description provided for @debugClearAllStorageBody.
  ///
  /// In en, this message translates to:
  /// **'This permanently deletes all locally stored data. The app may behave unexpectedly until restarted.'**
  String get debugClearAllStorageBody;

  /// No description provided for @debugClearAllStorageTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear all storage?'**
  String get debugClearAllStorageTitle;

  /// No description provided for @debugClearAppCache.
  ///
  /// In en, this message translates to:
  /// **'Clear app cache'**
  String get debugClearAppCache;

  /// No description provided for @debugClearAppCacheDescription.
  ///
  /// In en, this message translates to:
  /// **'Clear images, feed and notification cache'**
  String get debugClearAppCacheDescription;

  /// No description provided for @debugClearImageCache.
  ///
  /// In en, this message translates to:
  /// **'Clear image cache'**
  String get debugClearImageCache;

  /// No description provided for @debugClearImageCacheDescription.
  ///
  /// In en, this message translates to:
  /// **'Evict in-memory image cache'**
  String get debugClearImageCacheDescription;

  /// No description provided for @debugClearLogsBody.
  ///
  /// In en, this message translates to:
  /// **'This removes every log entry held in memory.'**
  String get debugClearLogsBody;

  /// No description provided for @debugClearLogsTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear logs?'**
  String get debugClearLogsTitle;

  /// No description provided for @debugClearSearch.
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get debugClearSearch;

  /// Admin debug panel section title for Shorebird over-the-air patches.
  ///
  /// In en, this message translates to:
  /// **'Code push'**
  String get debugCodePush;

  /// No description provided for @debugCoins.
  ///
  /// In en, this message translates to:
  /// **'Coins'**
  String get debugCoins;

  /// No description provided for @debugCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get debugCopied;

  /// No description provided for @debugCopiedToClipboard.
  ///
  /// In en, this message translates to:
  /// **'Copied to clipboard'**
  String get debugCopiedToClipboard;

  /// No description provided for @debugCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get debugCopy;

  /// No description provided for @debugCopyDiagnosticReport.
  ///
  /// In en, this message translates to:
  /// **'Copy diagnostic report'**
  String get debugCopyDiagnosticReport;

  /// No description provided for @debugCopyFiltered.
  ///
  /// In en, this message translates to:
  /// **'Copy all (filtered)'**
  String get debugCopyFiltered;

  /// No description provided for @debugCopyFullDetail.
  ///
  /// In en, this message translates to:
  /// **'Copy full detail'**
  String get debugCopyFullDetail;

  /// No description provided for @debugCopyTitle.
  ///
  /// In en, this message translates to:
  /// **'Copy {title}'**
  String debugCopyTitle(String title);

  /// No description provided for @debugCopyValue.
  ///
  /// In en, this message translates to:
  /// **'Copy value'**
  String get debugCopyValue;

  /// No description provided for @debugCouldNotClearCache.
  ///
  /// In en, this message translates to:
  /// **'Could not clear the app cache: {error}'**
  String debugCouldNotClearCache(String error);

  /// No description provided for @debugCouldNotSaveValue.
  ///
  /// In en, this message translates to:
  /// **'Could not save the value'**
  String get debugCouldNotSaveValue;

  /// No description provided for @debugCrashApp.
  ///
  /// In en, this message translates to:
  /// **'Crash the app'**
  String get debugCrashApp;

  /// No description provided for @debugDangerZone.
  ///
  /// In en, this message translates to:
  /// **'Danger zone'**
  String get debugDangerZone;

  /// No description provided for @debugDarkCard.
  ///
  /// In en, this message translates to:
  /// **'Dark card'**
  String get debugDarkCard;

  /// No description provided for @debugDefaultValue.
  ///
  /// In en, this message translates to:
  /// **'(default)'**
  String get debugDefaultValue;

  /// No description provided for @debugDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get debugDelete;

  /// No description provided for @debugDeleteKey.
  ///
  /// In en, this message translates to:
  /// **'Delete key'**
  String get debugDeleteKey;

  /// No description provided for @debugDeleteKeyBody.
  ///
  /// In en, this message translates to:
  /// **'Delete \"{key}\" from local storage.'**
  String debugDeleteKeyBody(String key);

  /// No description provided for @debugDeleteKeyTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete key?'**
  String get debugDeleteKeyTitle;

  /// No description provided for @debugDevice.
  ///
  /// In en, this message translates to:
  /// **'Device'**
  String get debugDevice;

  /// No description provided for @debugDeviceName.
  ///
  /// In en, this message translates to:
  /// **'Device'**
  String get debugDeviceName;

  /// No description provided for @debugDevicePixelRatio.
  ///
  /// In en, this message translates to:
  /// **'Device Pixel Ratio'**
  String get debugDevicePixelRatio;

  /// No description provided for @debugDiagnosticCopied.
  ///
  /// In en, this message translates to:
  /// **'Diagnostic report copied to clipboard'**
  String get debugDiagnosticCopied;

  /// No description provided for @debugDiagnosticReportHeading.
  ///
  /// In en, this message translates to:
  /// **'=== Prism Debug Diagnostic Report ==='**
  String get debugDiagnosticReportHeading;

  /// No description provided for @debugEditValue.
  ///
  /// In en, this message translates to:
  /// **'Edit value'**
  String get debugEditValue;

  /// No description provided for @debugEmail.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get debugEmail;

  /// No description provided for @debugEmptyList.
  ///
  /// In en, this message translates to:
  /// **'Empty list'**
  String get debugEmptyList;

  /// No description provided for @debugEnvironment.
  ///
  /// In en, this message translates to:
  /// **'Environment'**
  String get debugEnvironment;

  /// No description provided for @debugError.
  ///
  /// In en, this message translates to:
  /// **'Error'**
  String get debugError;

  /// No description provided for @debugErrorCopied.
  ///
  /// In en, this message translates to:
  /// **'Error copied'**
  String get debugErrorCopied;

  /// No description provided for @debugErrorStreakLost.
  ///
  /// In en, this message translates to:
  /// **'Error, streak lost'**
  String get debugErrorStreakLost;

  /// No description provided for @debugErrorValue.
  ///
  /// In en, this message translates to:
  /// **'error'**
  String get debugErrorValue;

  /// No description provided for @debugExportFile.
  ///
  /// In en, this message translates to:
  /// **'Export as file'**
  String get debugExportFile;

  /// No description provided for @debugFavouriteAdded.
  ///
  /// In en, this message translates to:
  /// **'Favourite added'**
  String get debugFavouriteAdded;

  /// No description provided for @debugFilterByTag.
  ///
  /// In en, this message translates to:
  /// **'Filter by tag'**
  String get debugFilterByTag;

  /// No description provided for @debugFilterKeys.
  ///
  /// In en, this message translates to:
  /// **'Filter keys'**
  String get debugFilterKeys;

  /// No description provided for @debugFingerprint.
  ///
  /// In en, this message translates to:
  /// **'Fingerprint'**
  String get debugFingerprint;

  /// No description provided for @debugFirestoreTelemetryDescription.
  ///
  /// In en, this message translates to:
  /// **'View Firestore read and write profiling'**
  String get debugFirestoreTelemetryDescription;

  /// No description provided for @debugFlagsReset.
  ///
  /// In en, this message translates to:
  /// **'Debug flags reset'**
  String get debugFlagsReset;

  /// No description provided for @debugForceCrash.
  ///
  /// In en, this message translates to:
  /// **'Force crash'**
  String get debugForceCrash;

  /// No description provided for @debugForceCrashBody.
  ///
  /// In en, this message translates to:
  /// **'This throws an exception to check that Sentry reports errors.'**
  String get debugForceCrashBody;

  /// No description provided for @debugForceCrashDescription.
  ///
  /// In en, this message translates to:
  /// **'Throw an exception to test Sentry reporting'**
  String get debugForceCrashDescription;

  /// No description provided for @debugForceCrashTitle.
  ///
  /// In en, this message translates to:
  /// **'Force crash?'**
  String get debugForceCrashTitle;

  /// No description provided for @debugGeneratedAt.
  ///
  /// In en, this message translates to:
  /// **'Generated: {date}'**
  String debugGeneratedAt(String date);

  /// No description provided for @debugHardware.
  ///
  /// In en, this message translates to:
  /// **'Hardware'**
  String get debugHardware;

  /// No description provided for @debugIdentifier.
  ///
  /// In en, this message translates to:
  /// **'Identifier'**
  String get debugIdentifier;

  /// No description provided for @debugImageCacheCleared.
  ///
  /// In en, this message translates to:
  /// **'Image cache cleared'**
  String get debugImageCacheCleared;

  /// No description provided for @debugIsAdmin.
  ///
  /// In en, this message translates to:
  /// **'Is Admin'**
  String get debugIsAdmin;

  /// No description provided for @debugIsPremium.
  ///
  /// In en, this message translates to:
  /// **'Is Premium'**
  String get debugIsPremium;

  /// No description provided for @debugLevel.
  ///
  /// In en, this message translates to:
  /// **'Level'**
  String get debugLevel;

  /// No description provided for @debugLightCard.
  ///
  /// In en, this message translates to:
  /// **'Light card'**
  String get debugLightCard;

  /// No description provided for @debugLoadingSearch.
  ///
  /// In en, this message translates to:
  /// **'Loading, search'**
  String get debugLoadingSearch;

  /// No description provided for @debugLogDetail.
  ///
  /// In en, this message translates to:
  /// **'Log detail'**
  String get debugLogDetail;

  /// No description provided for @debugLogEntryCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} entry} other{{count} entries}}'**
  String debugLogEntryCount(int count);

  /// No description provided for @debugLoggedIn.
  ///
  /// In en, this message translates to:
  /// **'Logged In'**
  String get debugLoggedIn;

  /// No description provided for @debugLoggingAndNetwork.
  ///
  /// In en, this message translates to:
  /// **'Logging and network'**
  String get debugLoggingAndNetwork;

  /// No description provided for @debugLogicalSize.
  ///
  /// In en, this message translates to:
  /// **'Logical Size'**
  String get debugLogicalSize;

  /// No description provided for @debugLogs.
  ///
  /// In en, this message translates to:
  /// **'Logs'**
  String get debugLogs;

  /// No description provided for @debugLogsAppearHere.
  ///
  /// In en, this message translates to:
  /// **'Log lines show up here as the app runs.'**
  String get debugLogsAppearHere;

  /// No description provided for @debugMaintenance.
  ///
  /// In en, this message translates to:
  /// **'Maintenance'**
  String get debugMaintenance;

  /// No description provided for @debugManufacturer.
  ///
  /// In en, this message translates to:
  /// **'Manufacturer'**
  String get debugManufacturer;

  /// No description provided for @debugMascot.
  ///
  /// In en, this message translates to:
  /// **'Mascot'**
  String get debugMascot;

  /// No description provided for @debugMessage.
  ///
  /// In en, this message translates to:
  /// **'Message'**
  String get debugMessage;

  /// No description provided for @debugMixpanelEnabled.
  ///
  /// In en, this message translates to:
  /// **'Mixpanel Enabled'**
  String get debugMixpanelEnabled;

  /// No description provided for @debugMixpanelTokenPresent.
  ///
  /// In en, this message translates to:
  /// **'Mixpanel Token Present'**
  String get debugMixpanelTokenPresent;

  /// No description provided for @debugModel.
  ///
  /// In en, this message translates to:
  /// **'Model'**
  String get debugModel;

  /// No description provided for @debugMoodCalm.
  ///
  /// In en, this message translates to:
  /// **'Calm'**
  String get debugMoodCalm;

  /// No description provided for @debugMoodCelebrate.
  ///
  /// In en, this message translates to:
  /// **'Celebrate'**
  String get debugMoodCelebrate;

  /// No description provided for @debugMoodCurious.
  ///
  /// In en, this message translates to:
  /// **'Curious'**
  String get debugMoodCurious;

  /// No description provided for @debugMoodHappy.
  ///
  /// In en, this message translates to:
  /// **'Happy'**
  String get debugMoodHappy;

  /// No description provided for @debugMoodLove.
  ///
  /// In en, this message translates to:
  /// **'Love'**
  String get debugMoodLove;

  /// No description provided for @debugMoodProud.
  ///
  /// In en, this message translates to:
  /// **'Proud'**
  String get debugMoodProud;

  /// No description provided for @debugMoodSad.
  ///
  /// In en, this message translates to:
  /// **'Sad'**
  String get debugMoodSad;

  /// No description provided for @debugMoodSleepy.
  ///
  /// In en, this message translates to:
  /// **'Sleepy'**
  String get debugMoodSleepy;

  /// No description provided for @debugMoodSurprised.
  ///
  /// In en, this message translates to:
  /// **'Surprised'**
  String get debugMoodSurprised;

  /// No description provided for @debugMoodWorried.
  ///
  /// In en, this message translates to:
  /// **'Worried'**
  String get debugMoodWorried;

  /// No description provided for @debugName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get debugName;

  /// No description provided for @debugNoKeysFound.
  ///
  /// In en, this message translates to:
  /// **'No keys found'**
  String get debugNoKeysFound;

  /// No description provided for @debugNoLogs.
  ///
  /// In en, this message translates to:
  /// **'No logs'**
  String get debugNoLogs;

  /// No description provided for @debugNoMatchingLogs.
  ///
  /// In en, this message translates to:
  /// **'No log line matches the filters.'**
  String get debugNoMatchingLogs;

  /// No description provided for @debugNotAvailable.
  ///
  /// In en, this message translates to:
  /// **'N/A'**
  String get debugNotAvailable;

  /// No description provided for @debugNotSignedIn.
  ///
  /// In en, this message translates to:
  /// **'Not signed in'**
  String get debugNotSignedIn;

  /// No description provided for @debugNothingNew.
  ///
  /// In en, this message translates to:
  /// **'Nothing new'**
  String get debugNothingNew;

  /// No description provided for @debugOfflineStreakRisk.
  ///
  /// In en, this message translates to:
  /// **'Offline, streak at risk'**
  String get debugOfflineStreakRisk;

  /// No description provided for @debugPackage.
  ///
  /// In en, this message translates to:
  /// **'Package'**
  String get debugPackage;

  /// No description provided for @debugPackageName.
  ///
  /// In en, this message translates to:
  /// **'Package Name'**
  String get debugPackageName;

  /// No description provided for @debugPaintBaselines.
  ///
  /// In en, this message translates to:
  /// **'Paint baselines'**
  String get debugPaintBaselines;

  /// No description provided for @debugPaintBaselinesDescription.
  ///
  /// In en, this message translates to:
  /// **'Show text baseline guides'**
  String get debugPaintBaselinesDescription;

  /// No description provided for @debugPaintSize.
  ///
  /// In en, this message translates to:
  /// **'Paint size'**
  String get debugPaintSize;

  /// No description provided for @debugPaintSizeDescription.
  ///
  /// In en, this message translates to:
  /// **'Show layout bounds on all widgets'**
  String get debugPaintSizeDescription;

  /// No description provided for @debugPaintSizeWarning.
  ///
  /// In en, this message translates to:
  /// **'Paint size, repaint rainbow and baselines only work in debug and profile builds.'**
  String get debugPaintSizeWarning;

  /// No description provided for @debugPerformanceOverlay.
  ///
  /// In en, this message translates to:
  /// **'Performance overlay'**
  String get debugPerformanceOverlay;

  /// No description provided for @debugPerformanceOverlayDescription.
  ///
  /// In en, this message translates to:
  /// **'GPU and CPU usage graphs'**
  String get debugPerformanceOverlayDescription;

  /// No description provided for @debugPersistenceBackend.
  ///
  /// In en, this message translates to:
  /// **'Persistence Backend'**
  String get debugPersistenceBackend;

  /// No description provided for @debugPexelsKeyPresent.
  ///
  /// In en, this message translates to:
  /// **'Pexels Key Present'**
  String get debugPexelsKeyPresent;

  /// No description provided for @debugPhysicalDevice.
  ///
  /// In en, this message translates to:
  /// **'Is Physical Device'**
  String get debugPhysicalDevice;

  /// No description provided for @debugPhysicalSize.
  ///
  /// In en, this message translates to:
  /// **'Physical Size'**
  String get debugPhysicalSize;

  /// No description provided for @debugPlatform.
  ///
  /// In en, this message translates to:
  /// **'Platform'**
  String get debugPlatform;

  /// No description provided for @debugRcApiKeyPresent.
  ///
  /// In en, this message translates to:
  /// **'RC API Key Present'**
  String get debugRcApiKeyPresent;

  /// No description provided for @debugReduceMotionPose.
  ///
  /// In en, this message translates to:
  /// **'Shows the reduce-motion pose of each mood'**
  String get debugReduceMotionPose;

  /// No description provided for @debugRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get debugRefresh;

  /// No description provided for @debugRemoteConfig.
  ///
  /// In en, this message translates to:
  /// **'Remote Config'**
  String get debugRemoteConfig;

  /// No description provided for @debugRemoteConfigUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Remote Config unavailable'**
  String get debugRemoteConfigUnavailable;

  /// No description provided for @debugRendering.
  ///
  /// In en, this message translates to:
  /// **'Rendering'**
  String get debugRendering;

  /// No description provided for @debugRepaintRainbow.
  ///
  /// In en, this message translates to:
  /// **'Repaint rainbow'**
  String get debugRepaintRainbow;

  /// No description provided for @debugRepaintRainbowDescription.
  ///
  /// In en, this message translates to:
  /// **'Highlight repainted areas in rotating colors'**
  String get debugRepaintRainbowDescription;

  /// No description provided for @debugResetFlags.
  ///
  /// In en, this message translates to:
  /// **'Reset all debug flags'**
  String get debugResetFlags;

  /// No description provided for @debugResetFlagsDescription.
  ///
  /// In en, this message translates to:
  /// **'Restore all toggles to default values'**
  String get debugResetFlagsDescription;

  /// No description provided for @debugSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get debugSave;

  /// No description provided for @debugSaveValueAsText.
  ///
  /// In en, this message translates to:
  /// **'Saving writes the value as text.'**
  String get debugSaveValueAsText;

  /// No description provided for @debugScreen.
  ///
  /// In en, this message translates to:
  /// **'Screen'**
  String get debugScreen;

  /// No description provided for @debugSdkInt.
  ///
  /// In en, this message translates to:
  /// **'SDK Int'**
  String get debugSdkInt;

  /// No description provided for @debugSearchLogs.
  ///
  /// In en, this message translates to:
  /// **'Search logs'**
  String get debugSearchLogs;

  /// No description provided for @debugSemanticsDebugger.
  ///
  /// In en, this message translates to:
  /// **'Semantics debugger'**
  String get debugSemanticsDebugger;

  /// No description provided for @debugSemanticsDebuggerDescription.
  ///
  /// In en, this message translates to:
  /// **'Overlay accessibility tree labels'**
  String get debugSemanticsDebuggerDescription;

  /// No description provided for @debugSentryDsnPresent.
  ///
  /// In en, this message translates to:
  /// **'Sentry DSN Present'**
  String get debugSentryDsnPresent;

  /// No description provided for @debugSentryEnabled.
  ///
  /// In en, this message translates to:
  /// **'Sentry Enabled'**
  String get debugSentryEnabled;

  /// No description provided for @debugSentryEnv.
  ///
  /// In en, this message translates to:
  /// **'Sentry Env'**
  String get debugSentryEnv;

  /// No description provided for @debugSequence.
  ///
  /// In en, this message translates to:
  /// **'Sequence'**
  String get debugSequence;

  /// Admin debug panel row label: the Shorebird patch number the app runs.
  ///
  /// In en, this message translates to:
  /// **'Shorebird patch'**
  String get debugShorebirdPatch;

  /// No description provided for @debugShowLogToasts.
  ///
  /// In en, this message translates to:
  /// **'Show log toasts'**
  String get debugShowLogToasts;

  /// No description provided for @debugShowLogToastsDescription.
  ///
  /// In en, this message translates to:
  /// **'Display log entries as brief overlay toasts'**
  String get debugShowLogToastsDescription;

  /// No description provided for @debugSimulateNoInternet.
  ///
  /// In en, this message translates to:
  /// **'Simulate no internet'**
  String get debugSimulateNoInternet;

  /// No description provided for @debugSimulateNoInternetDescription.
  ///
  /// In en, this message translates to:
  /// **'Overrides connectivity checks to report offline'**
  String get debugSimulateNoInternetDescription;

  /// No description provided for @debugSpeed.
  ///
  /// In en, this message translates to:
  /// **'Speed'**
  String get debugSpeed;

  /// No description provided for @debugStackTrace.
  ///
  /// In en, this message translates to:
  /// **'Stack trace'**
  String get debugStackTrace;

  /// No description provided for @debugStackTraceCopied.
  ///
  /// In en, this message translates to:
  /// **'Stack trace copied'**
  String get debugStackTraceCopied;

  /// Admin debug panel switch: check the Shorebird staging track.
  ///
  /// In en, this message translates to:
  /// **'Get staging patches'**
  String get debugStagingPatches;

  /// Subtitle for the staging patches switch.
  ///
  /// In en, this message translates to:
  /// **'Check the Shorebird staging track instead of stable. Restart to apply a patch.'**
  String get debugStagingPatchesDescription;

  /// No description provided for @debugStillPoses.
  ///
  /// In en, this message translates to:
  /// **'Still poses'**
  String get debugStillPoses;

  /// No description provided for @debugStorage.
  ///
  /// In en, this message translates to:
  /// **'Storage'**
  String get debugStorage;

  /// No description provided for @debugStorageCleared.
  ///
  /// In en, this message translates to:
  /// **'All storage cleared'**
  String get debugStorageCleared;

  /// No description provided for @debugStorageKeyCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} key} other{{count} keys}}'**
  String debugStorageKeyCount(int count);

  /// No description provided for @debugStorageNotInitialized.
  ///
  /// In en, this message translates to:
  /// **'Storage not initialized'**
  String get debugStorageNotInitialized;

  /// No description provided for @debugStorageReadError.
  ///
  /// In en, this message translates to:
  /// **'Could not read storage'**
  String get debugStorageReadError;

  /// No description provided for @debugStreakCoinsPurchase.
  ///
  /// In en, this message translates to:
  /// **'Streak, coins, purchase'**
  String get debugStreakCoinsPurchase;

  /// No description provided for @debugStreakKeptToday.
  ///
  /// In en, this message translates to:
  /// **'Streak kept today'**
  String get debugStreakKeptToday;

  /// No description provided for @debugSubscriptionTier.
  ///
  /// In en, this message translates to:
  /// **'Subscription Tier'**
  String get debugSubscriptionTier;

  /// No description provided for @debugSystemName.
  ///
  /// In en, this message translates to:
  /// **'System Name'**
  String get debugSystemName;

  /// No description provided for @debugSystemVersion.
  ///
  /// In en, this message translates to:
  /// **'System Version'**
  String get debugSystemVersion;

  /// No description provided for @debugTime.
  ///
  /// In en, this message translates to:
  /// **'Time'**
  String get debugTime;

  /// No description provided for @debugTitle.
  ///
  /// In en, this message translates to:
  /// **'Debug'**
  String get debugTitle;

  /// No description provided for @debugTools.
  ///
  /// In en, this message translates to:
  /// **'Tools'**
  String get debugTools;

  /// No description provided for @debugTypeName.
  ///
  /// In en, this message translates to:
  /// **'Type: {type}'**
  String debugTypeName(String type);

  /// No description provided for @debugUser.
  ///
  /// In en, this message translates to:
  /// **'User'**
  String get debugUser;

  /// No description provided for @debugUserId.
  ///
  /// In en, this message translates to:
  /// **'User ID'**
  String get debugUserId;

  /// No description provided for @debugUsername.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get debugUsername;

  /// No description provided for @debugValue.
  ///
  /// In en, this message translates to:
  /// **'Value'**
  String get debugValue;

  /// No description provided for @debugVersion.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get debugVersion;

  /// No description provided for @debugWallpaperSetSaved.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper set or saved'**
  String get debugWallpaperSetSaved;

  /// No description provided for @debugWotdNotification.
  ///
  /// In en, this message translates to:
  /// **'Wall of the Day, notification'**
  String get debugWotdNotification;

  /// Action to choose a local image before opening a wallpaper tool.
  ///
  /// In en, this message translates to:
  /// **'Choose image'**
  String get deepLinkInputChooseImage;

  /// Instructions on the image chooser page opened from a deep link.
  ///
  /// In en, this message translates to:
  /// **'Choose an image from your gallery to continue.'**
  String get deepLinkInputChooseImageDescription;

  /// Page title while choosing an image for clock preview.
  ///
  /// In en, this message translates to:
  /// **'Clock preview'**
  String get deepLinkInputClockPreviewTitle;

  /// Page title while choosing an image to edit.
  ///
  /// In en, this message translates to:
  /// **'Edit a wallpaper'**
  String get deepLinkInputEditTitle;

  /// Page title while choosing an image for wallpaper filters.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper filters'**
  String get deepLinkInputFiltersTitle;

  /// Recoverable error shown when the image picker fails or returns an unusable image.
  ///
  /// In en, this message translates to:
  /// **'Could not open your gallery. Please try again.'**
  String get deepLinkInputGalleryError;

  /// Page title while choosing an image for a live wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Live wallpaper'**
  String get deepLinkInputLiveTitle;

  /// Instructions on the image chooser page when the user makes a live wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Choose a photo from your gallery to make it a live wallpaper.'**
  String get deepLinkInputLiveDescription;

  /// Page title while choosing an image for photo preview.
  ///
  /// In en, this message translates to:
  /// **'Photo preview'**
  String get deepLinkInputPhotoPreviewTitle;

  /// Page title while choosing an image to position as wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Position a wallpaper'**
  String get deepLinkInputPositionTitle;

  /// Page title while choosing an image to upload.
  ///
  /// In en, this message translates to:
  /// **'Upload a wallpaper'**
  String get deepLinkInputUploadTitle;

  /// Page title while choosing an image to preview or download.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper preview'**
  String get deepLinkInputWallpaperPreviewTitle;

  /// No description provided for @economyActivity.
  ///
  /// In en, this message translates to:
  /// **'Activity'**
  String get economyActivity;

  /// No description provided for @economyActivityEmptyMessage.
  ///
  /// In en, this message translates to:
  /// **'Watch a video or keep your streak to earn your first coins.'**
  String get economyActivityEmptyMessage;

  /// No description provided for @economyActivityLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load activity.'**
  String get economyActivityLoadFailed;

  /// No description provided for @economyAdCreditFailure.
  ///
  /// In en, this message translates to:
  /// **'Unable to credit coins right now.'**
  String get economyAdCreditFailure;

  /// No description provided for @economyAdDailyLimit.
  ///
  /// In en, this message translates to:
  /// **'Daily limit reached. Back tomorrow.'**
  String get economyAdDailyLimit;

  /// No description provided for @economyAdNotCompleted.
  ///
  /// In en, this message translates to:
  /// **'Ad was not completed.'**
  String get economyAdNotCompleted;

  /// No description provided for @economyAdOffline.
  ///
  /// In en, this message translates to:
  /// **'You are offline. Check your connection and try again.'**
  String get economyAdOffline;

  /// No description provided for @economyAdRewardDetails.
  ///
  /// In en, this message translates to:
  /// **'First one of the day +{first}, then +{reward}. Up to {maximum} a day.'**
  String economyAdRewardDetails(int first, int reward, int maximum);

  /// No description provided for @economyAdRewardPending.
  ///
  /// In en, this message translates to:
  /// **'We could not confirm your reward yet. The coins arrive when you are back online.'**
  String get economyAdRewardPending;

  /// No description provided for @economyAdUnavailable.
  ///
  /// In en, this message translates to:
  /// **'No ad is available right now. Try again later.'**
  String get economyAdUnavailable;

  /// No description provided for @economyAddPhotoBio.
  ///
  /// In en, this message translates to:
  /// **'Add a photo and a bio'**
  String get economyAddPhotoBio;

  /// No description provided for @economyAddedToBalance.
  ///
  /// In en, this message translates to:
  /// **'Added to your balance'**
  String get economyAddedToBalance;

  /// No description provided for @economyAddedToCollection.
  ///
  /// In en, this message translates to:
  /// **'Added to your collection'**
  String get economyAddedToCollection;

  /// No description provided for @economyAddedToXp.
  ///
  /// In en, this message translates to:
  /// **'Added to your XP'**
  String get economyAddedToXp;

  /// No description provided for @economyAdsOffPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Ads are off. Change this in Settings > Privacy.'**
  String get economyAdsOffPrivacy;

  /// No description provided for @economyAiBusyRefunded.
  ///
  /// In en, this message translates to:
  /// **'AI is very busy right now. Try again later. Your coins were returned.'**
  String get economyAiBusyRefunded;

  /// No description provided for @economyAiChargeUnconfirmed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t confirm the charge. Any coins taken will be refunded.'**
  String get economyAiChargeUnconfirmed;

  /// No description provided for @economyAiCheckStatus.
  ///
  /// In en, this message translates to:
  /// **'Check status'**
  String get economyAiCheckStatus;

  /// No description provided for @economyAiCoinsNeeded.
  ///
  /// In en, this message translates to:
  /// **'You need {cost} coins. You have {balance}.'**
  String economyAiCoinsNeeded(int cost, int balance);

  /// No description provided for @economyAiConnectToGenerate.
  ///
  /// In en, this message translates to:
  /// **'No connection. Connect to the internet, then try again.'**
  String get economyAiConnectToGenerate;

  /// No description provided for @economyAiCouldNotConfirmSubmission.
  ///
  /// In en, this message translates to:
  /// **'Could not confirm the submission. Check Review Status before trying again.'**
  String get economyAiCouldNotConfirmSubmission;

  /// No description provided for @economyAiCropMayDiffer.
  ///
  /// In en, this message translates to:
  /// **'Crop may differ slightly on your device.'**
  String get economyAiCropMayDiffer;

  /// AI wallpaper Live Activity text shown on the lock screen and Dynamic Island.
  ///
  /// In en, this message translates to:
  /// **'Creating your wallpaper'**
  String get aiLiveActivityGenerating;

  /// AI wallpaper Live Activity text shown on the lock screen and Dynamic Island.
  ///
  /// In en, this message translates to:
  /// **'Your wallpaper is ready'**
  String get aiLiveActivityReady;

  /// AI wallpaper Live Activity text shown on the lock screen and Dynamic Island.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t create it'**
  String get aiLiveActivityFailed;

  /// AI wallpaper Live Activity text shown on the lock screen and Dynamic Island.
  ///
  /// In en, this message translates to:
  /// **'Still working on it'**
  String get aiLiveActivityStale;

  /// AI wallpaper Live Activity text shown on the lock screen and Dynamic Island.
  ///
  /// In en, this message translates to:
  /// **'Open in Prism'**
  String get aiLiveActivityOpen;

  /// Primary button on a finished AI wallpaper. On Android it opens the Set screen; on iOS it saves to Photos.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get aiResultApply;

  /// Button on the full-screen AI result that returns to the prompt editor.
  ///
  /// In en, this message translates to:
  /// **'Edit prompt'**
  String get aiResultEditPrompt;

  /// Screen reader label for the strip of thumbnails made in this session.
  ///
  /// In en, this message translates to:
  /// **'Wallpapers from this session'**
  String get aiSessionStripLabel;

  /// Screen reader label for one thumbnail in the session strip.
  ///
  /// In en, this message translates to:
  /// **'Take {index} of {count}'**
  String aiSessionTake(int index, int count);

  /// Follow-up chip. Makes a new take of the wallpaper as a watercolour painting.
  ///
  /// In en, this message translates to:
  /// **'As watercolour'**
  String get aiFollowUpWatercolour;

  /// Follow-up chip. Makes a night-time take.
  ///
  /// In en, this message translates to:
  /// **'Night version'**
  String get aiFollowUpNight;

  /// Follow-up chip. Makes a simpler take.
  ///
  /// In en, this message translates to:
  /// **'More minimal'**
  String get aiFollowUpMinimal;

  /// Follow-up chip. Makes a take with warmer colours.
  ///
  /// In en, this message translates to:
  /// **'Warmer'**
  String get aiFollowUpWarmer;

  /// Follow-up chip. Makes a take with more depth and layers.
  ///
  /// In en, this message translates to:
  /// **'Add depth'**
  String get aiFollowUpDepth;

  /// Screen reader label for the coin price shown next to the follow-up chips.
  ///
  /// In en, this message translates to:
  /// **'Each new take costs {cost} coins'**
  String aiFollowUpCostLabel(int cost);

  /// Title of the sheet shown the first time a follow-up chip is tapped.
  ///
  /// In en, this message translates to:
  /// **'Make a new take?'**
  String get aiFollowUpConfirmTitle;

  /// No description provided for @aiFollowUpConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'A follow-up makes a new wallpaper from this one. Each one costs {cost} coins.'**
  String aiFollowUpConfirmBody(int cost);

  /// Confirm button on the follow-up cost sheet.
  ///
  /// In en, this message translates to:
  /// **'Make it'**
  String get aiFollowUpConfirmAction;

  /// No description provided for @economyAiDailyLimit.
  ///
  /// In en, this message translates to:
  /// **'You reached today\'s AI limit.'**
  String get economyAiDailyLimit;

  /// No description provided for @economyAiDescribeChanges.
  ///
  /// In en, this message translates to:
  /// **'Say what you want different, such as colors, mood or details.'**
  String get economyAiDescribeChanges;

  /// No description provided for @economyAiDescribeScene.
  ///
  /// In en, this message translates to:
  /// **'Describe a scene to generate.'**
  String get economyAiDescribeScene;

  /// No description provided for @economyAiDownloadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t download! Please retry.'**
  String get economyAiDownloadFailed;

  /// No description provided for @economyAiFailureWithRefund.
  ///
  /// In en, this message translates to:
  /// **'{message}{state, select, refunded{ Coins refunded.} pending{ Refund pending.} other{ Refund could not be completed.}}'**
  String economyAiFailureWithRefund(String message, String state);

  /// No description provided for @economyAiGenerate.
  ///
  /// In en, this message translates to:
  /// **'Generate'**
  String get economyAiGenerate;

  /// No description provided for @economyAiGenerateAnother.
  ///
  /// In en, this message translates to:
  /// **'Generate another'**
  String get economyAiGenerateAnother;

  /// No description provided for @economyAiGenerateFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t generate right now. Try again.'**
  String get economyAiGenerateFailed;

  /// No description provided for @economyAiGenerateGenericFailure.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Try again.'**
  String get economyAiGenerateGenericFailure;

  /// No description provided for @economyAiGeneratedWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Generated wallpaper'**
  String get economyAiGeneratedWallpaper;

  /// No description provided for @economyAiGenerationFrom.
  ///
  /// In en, this message translates to:
  /// **'Generation from {date}'**
  String economyAiGenerationFrom(String date);

  /// No description provided for @economyAiGenerationRollingOut.
  ///
  /// In en, this message translates to:
  /// **'AI generation is currently rolling out. Please try again soon.'**
  String get economyAiGenerationRollingOut;

  /// No description provided for @economyAiGenerationTime.
  ///
  /// In en, this message translates to:
  /// **'This takes about 20 seconds'**
  String get economyAiGenerationTime;

  /// No description provided for @economyAiHistoryEmpty.
  ///
  /// In en, this message translates to:
  /// **'Each wallpaper you generate appears here, so you can compare or switch back.'**
  String get economyAiHistoryEmpty;

  /// No description provided for @economyAiHistoryFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load history. Pull to refresh.'**
  String get economyAiHistoryFailed;

  /// AI wallpaper generation status shown while matching the output to the device screen.
  ///
  /// In en, this message translates to:
  /// **'Matching your screen size…'**
  String get economyAiMatchingScreenSize;

  /// AI wallpaper generation status shown while applying the selected style.
  ///
  /// In en, this message translates to:
  /// **'Applying your style…'**
  String get economyAiApplyingStyle;

  /// AI wallpaper generation status shown while completing the wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Finalizing your wallpaper…'**
  String get economyAiFinalizingWallpaper;

  /// Example hint in the AI wallpaper remix text field.
  ///
  /// In en, this message translates to:
  /// **'Darker sky, warmer palette, softer edges…'**
  String get economyAiRemixHint;

  /// No description provided for @economyAiNeedCoinsToGenerate.
  ///
  /// In en, this message translates to:
  /// **'Need {cost} coins to generate.'**
  String economyAiNeedCoinsToGenerate(int cost);

  /// Toast shown when an action needs more coins than the user has.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Need {count} more coin.} other{Need {count} more coins.}}'**
  String economyNeedMoreCoins(int count);

  /// No description provided for @economyAiNoConnection.
  ///
  /// In en, this message translates to:
  /// **'No connection. Check your network and try again.'**
  String get economyAiNoConnection;

  /// No description provided for @economyAiNoConnectionRetry.
  ///
  /// In en, this message translates to:
  /// **'No connection. Try again.'**
  String get economyAiNoConnectionRetry;

  /// No description provided for @economyAiOfflineHistory.
  ///
  /// In en, this message translates to:
  /// **'You\'re offline or the network failed. Pull to refresh when you\'re back.'**
  String get economyAiOfflineHistory;

  /// No description provided for @economyAiOfflineSavedHistory.
  ///
  /// In en, this message translates to:
  /// **'You\'re offline. Saved history is still available.'**
  String get economyAiOfflineSavedHistory;

  /// No description provided for @economyAiPaymentCheckFailed.
  ///
  /// In en, this message translates to:
  /// **'Payment check failed. Your coins will be returned.'**
  String get economyAiPaymentCheckFailed;

  /// No description provided for @economyAiPreparingShare.
  ///
  /// In en, this message translates to:
  /// **'Preparing share'**
  String get economyAiPreparingShare;

  /// No description provided for @economyAiPromptBlocked.
  ///
  /// In en, this message translates to:
  /// **'That prompt is not allowed.'**
  String get economyAiPromptBlocked;

  /// Toast when the app refuses an AI prompt before it takes any coins.
  ///
  /// In en, this message translates to:
  /// **'That prompt is not allowed. Change it and try again. No coins were used.'**
  String get economyAiPromptBlockedNoCoins;

  /// No description provided for @economyAiPromptTooLong.
  ///
  /// In en, this message translates to:
  /// **'Description is too long (max {maximum} characters).'**
  String economyAiPromptTooLong(int maximum);

  /// No description provided for @economyAiQuality.
  ///
  /// In en, this message translates to:
  /// **'Quality'**
  String get economyAiQuality;

  /// No description provided for @economyAiQualityBalanced.
  ///
  /// In en, this message translates to:
  /// **'Balanced'**
  String get economyAiQualityBalanced;

  /// No description provided for @economyAiQualityFast.
  ///
  /// In en, this message translates to:
  /// **'Fast'**
  String get economyAiQualityFast;

  /// No description provided for @economyAiQualityHigh.
  ///
  /// In en, this message translates to:
  /// **'Quality'**
  String get economyAiQualityHigh;

  /// No description provided for @economyAiQualitySemantics.
  ///
  /// In en, this message translates to:
  /// **'{quality}, {cost} coins'**
  String economyAiQualitySemantics(String quality, int cost);

  /// No description provided for @economyAiRecent.
  ///
  /// In en, this message translates to:
  /// **'Recent'**
  String get economyAiRecent;

  /// No description provided for @economyAiRefineExplanation.
  ///
  /// In en, this message translates to:
  /// **'Say what should change. This makes a new wallpaper from the same prompt with a new seed, so it can look quite different.'**
  String get economyAiRefineExplanation;

  /// No description provided for @economyAiResultBlocked.
  ///
  /// In en, this message translates to:
  /// **'The result was blocked. Try another prompt.'**
  String get economyAiResultBlocked;

  /// No description provided for @economyAiRolloutBody.
  ///
  /// In en, this message translates to:
  /// **'It is on for {percent}% of accounts so far. Try again soon.'**
  String economyAiRolloutBody(int percent);

  /// No description provided for @economyAiRolloutTitle.
  ///
  /// In en, this message translates to:
  /// **'AI wallpaper is opening gradually'**
  String get economyAiRolloutTitle;

  /// No description provided for @economyAiSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get economyAiSave;

  /// No description provided for @economyAiSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save that file. Try again.'**
  String get economyAiSaveFailed;

  /// No description provided for @economyAiSceneIdea.
  ///
  /// In en, this message translates to:
  /// **'Scene idea'**
  String get economyAiSceneIdea;

  /// No description provided for @economyAiSceneIdeaMessage.
  ///
  /// In en, this message translates to:
  /// **'Use this scene in your description (editable)'**
  String get economyAiSceneIdeaMessage;

  /// No description provided for @economyAiSetAsWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Set as wallpaper'**
  String get economyAiSetAsWallpaper;

  /// No description provided for @economyAiShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get economyAiShare;

  /// No description provided for @economyAiShareFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not share. Please try again.'**
  String get economyAiShareFailed;

  /// No description provided for @economyAiShareReviewNotice.
  ///
  /// In en, this message translates to:
  /// **'Moderators review submissions before they appear in Prism. Only share work you have rights to.'**
  String get economyAiShareReviewNotice;

  /// No description provided for @economyAiShareWithCommunity.
  ///
  /// In en, this message translates to:
  /// **'Share with the community?'**
  String get economyAiShareWithCommunity;

  /// No description provided for @economyAiShuffle.
  ///
  /// In en, this message translates to:
  /// **'Shuffle'**
  String get economyAiShuffle;

  /// No description provided for @economyAiShuffleMessage.
  ///
  /// In en, this message translates to:
  /// **'Shuffle a new example description'**
  String get economyAiShuffleMessage;

  /// No description provided for @economyAiStillWorking.
  ///
  /// In en, this message translates to:
  /// **'Still working on your last image.'**
  String get economyAiStillWorking;

  /// No description provided for @economyAiStyle.
  ///
  /// In en, this message translates to:
  /// **'Style'**
  String get economyAiStyle;

  /// No description provided for @economyAiStyleAbstract.
  ///
  /// In en, this message translates to:
  /// **'Abstract'**
  String get economyAiStyleAbstract;

  /// No description provided for @economyAiStyleAnime.
  ///
  /// In en, this message translates to:
  /// **'Anime'**
  String get economyAiStyleAnime;

  /// No description provided for @economyAiStyleCyberpunk.
  ///
  /// In en, this message translates to:
  /// **'Cyberpunk'**
  String get economyAiStyleCyberpunk;

  /// No description provided for @economyAiStyleMeshGradient.
  ///
  /// In en, this message translates to:
  /// **'Mesh Gradient'**
  String get economyAiStyleMeshGradient;

  /// No description provided for @economyAiStyleMinimal.
  ///
  /// In en, this message translates to:
  /// **'Minimal'**
  String get economyAiStyleMinimal;

  /// No description provided for @economyAiStyleNature.
  ///
  /// In en, this message translates to:
  /// **'Nature'**
  String get economyAiStyleNature;

  /// No description provided for @economyAiStyleSemantics.
  ///
  /// In en, this message translates to:
  /// **'Style: {style}'**
  String economyAiStyleSemantics(String style);

  /// Title of the sheet that shows a large preview of every AI wallpaper style.
  ///
  /// In en, this message translates to:
  /// **'Choose a style'**
  String get economyAiStyleSheetTitle;

  /// Line under the style sheet title. Every style preview shows this one scene.
  ///
  /// In en, this message translates to:
  /// **'Every preview shows the same scene: a lighthouse on a cliff at dusk.'**
  String get economyAiStyleSheetSubject;

  /// No description provided for @economyAiStyleWatercolor.
  ///
  /// In en, this message translates to:
  /// **'Watercolor'**
  String get economyAiStyleWatercolor;

  /// No description provided for @economyAiStyleSpace.
  ///
  /// In en, this message translates to:
  /// **'Space'**
  String get economyAiStyleSpace;

  /// No description provided for @economyAiStyleSynthwave.
  ///
  /// In en, this message translates to:
  /// **'Synthwave'**
  String get economyAiStyleSynthwave;

  /// No description provided for @economyAiStylePixelArt.
  ///
  /// In en, this message translates to:
  /// **'Pixel Art'**
  String get economyAiStylePixelArt;

  /// No description provided for @economyAiStyleRender3d.
  ///
  /// In en, this message translates to:
  /// **'3D Render'**
  String get economyAiStyleRender3d;

  /// No description provided for @economyAiStyleOilPainting.
  ///
  /// In en, this message translates to:
  /// **'Oil Painting'**
  String get economyAiStyleOilPainting;

  /// No description provided for @economyAiStyleUkiyoE.
  ///
  /// In en, this message translates to:
  /// **'Ukiyo-e'**
  String get economyAiStyleUkiyoE;

  /// No description provided for @economyAiSubmissionUnconfirmed.
  ///
  /// In en, this message translates to:
  /// **'Submission status is unconfirmed. Check before retrying.'**
  String get economyAiSubmissionUnconfirmed;

  /// No description provided for @economyAiSubmitDisabled.
  ///
  /// In en, this message translates to:
  /// **'AI submit is currently disabled.'**
  String get economyAiSubmitDisabled;

  /// No description provided for @economyAiSubmitFailed.
  ///
  /// In en, this message translates to:
  /// **'Submit failed. Please retry.'**
  String get economyAiSubmitFailed;

  /// No description provided for @economyAiSubmitForReview.
  ///
  /// In en, this message translates to:
  /// **'Submit for community review'**
  String get economyAiSubmitForReview;

  /// No description provided for @economyAiSubmitStatusUnconfirmed.
  ///
  /// In en, this message translates to:
  /// **'Submission status is unconfirmed. Check Review Status before trying again.'**
  String get economyAiSubmitStatusUnconfirmed;

  /// No description provided for @economyAiSubmittedForReview.
  ///
  /// In en, this message translates to:
  /// **'Submitted for review.'**
  String get economyAiSubmittedForReview;

  /// No description provided for @economyAiTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get economyAiTryAgain;

  /// No description provided for @economyAiTryAnother.
  ///
  /// In en, this message translates to:
  /// **'Try another'**
  String get economyAiTryAnother;

  /// No description provided for @economyAiTryAnotherVersion.
  ///
  /// In en, this message translates to:
  /// **'Try another version'**
  String get economyAiTryAnotherVersion;

  /// No description provided for @economyAiUnavailableBody.
  ///
  /// In en, this message translates to:
  /// **'We turned it off for a short while. Check back soon.'**
  String get economyAiUnavailableBody;

  /// No description provided for @economyAiUnavailableTitle.
  ///
  /// In en, this message translates to:
  /// **'AI wallpaper is off for now'**
  String get economyAiUnavailableTitle;

  /// No description provided for @economyAiVariationTooLong.
  ///
  /// In en, this message translates to:
  /// **'That description is too long (max {maximum} characters).'**
  String economyAiVariationTooLong(int maximum);

  /// No description provided for @economyAiVariationUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Try another is not available right now.'**
  String get economyAiVariationUnavailable;

  /// No description provided for @economyAiWallpaper.
  ///
  /// In en, this message translates to:
  /// **'AI wallpaper'**
  String get economyAiWallpaper;

  /// No description provided for @economyAiWatermarkNote.
  ///
  /// In en, this message translates to:
  /// **'Free images carry a Prism watermark. Pro removes it.'**
  String get economyAiWatermarkNote;

  /// No description provided for @economyAllRankRewardsCollected.
  ///
  /// In en, this message translates to:
  /// **'All rank rewards collected'**
  String get economyAllRankRewardsCollected;

  /// No description provided for @economyAllSpinsUsed.
  ///
  /// In en, this message translates to:
  /// **'All spins used'**
  String get economyAllSpinsUsed;

  /// No description provided for @economyBackTomorrow.
  ///
  /// In en, this message translates to:
  /// **'Back tomorrow'**
  String get economyBackTomorrow;

  /// No description provided for @economyBadge.
  ///
  /// In en, this message translates to:
  /// **'Badge'**
  String get economyBadge;

  /// No description provided for @economyBadgeAiArtist.
  ///
  /// In en, this message translates to:
  /// **'AI Artist'**
  String get economyBadgeAiArtist;

  /// No description provided for @economyBadgeAiArtistDescription.
  ///
  /// In en, this message translates to:
  /// **'Generate 10 AI wallpapers'**
  String get economyBadgeAiArtistDescription;

  /// No description provided for @economyBadgeArtCurator.
  ///
  /// In en, this message translates to:
  /// **'Art Curator'**
  String get economyBadgeArtCurator;

  /// No description provided for @economyBadgeArtCuratorDescription.
  ///
  /// In en, this message translates to:
  /// **'Favourite 50 wallpapers'**
  String get economyBadgeArtCuratorDescription;

  /// No description provided for @economyBadgeCollector.
  ///
  /// In en, this message translates to:
  /// **'Collector'**
  String get economyBadgeCollector;

  /// No description provided for @economyBadgeCollectorDescription.
  ///
  /// In en, this message translates to:
  /// **'Favourite 10 wallpapers'**
  String get economyBadgeCollectorDescription;

  /// No description provided for @economyBadgeCreator.
  ///
  /// In en, this message translates to:
  /// **'Creator'**
  String get economyBadgeCreator;

  /// No description provided for @economyBadgeCreatorDescription.
  ///
  /// In en, this message translates to:
  /// **'Get a wallpaper approved'**
  String get economyBadgeCreatorDescription;

  /// No description provided for @economyBadgeDescription.
  ///
  /// In en, this message translates to:
  /// **'A badge in Prism'**
  String get economyBadgeDescription;

  /// No description provided for @economyBadgeEarned.
  ///
  /// In en, this message translates to:
  /// **'Badge earned'**
  String get economyBadgeEarned;

  /// No description provided for @economyBadgeEarnedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} of {total} earned'**
  String economyBadgeEarnedCount(int count, int total);

  /// No description provided for @economyBadgeName.
  ///
  /// In en, this message translates to:
  /// **'{name} badge'**
  String economyBadgeName(String name);

  /// No description provided for @economyBadgePrismVeteran.
  ///
  /// In en, this message translates to:
  /// **'Prism Veteran'**
  String get economyBadgePrismVeteran;

  /// No description provided for @economyBadgePrismVeteranDescription.
  ///
  /// In en, this message translates to:
  /// **'Use Prism for 30 days and reach a 7 day streak'**
  String get economyBadgePrismVeteranDescription;

  /// No description provided for @economyBadgeProfileComplete.
  ///
  /// In en, this message translates to:
  /// **'Profile Complete'**
  String get economyBadgeProfileComplete;

  /// No description provided for @economyBadgeProfileCompleteDescription.
  ///
  /// In en, this message translates to:
  /// **'Add a photo, username, bio and a link'**
  String get economyBadgeProfileCompleteDescription;

  /// No description provided for @economyBadgeSemantics.
  ///
  /// In en, this message translates to:
  /// **'{name}, {status}. {description}'**
  String economyBadgeSemantics(String name, String status, String description);

  /// No description provided for @economyBadgeSocialButterfly.
  ///
  /// In en, this message translates to:
  /// **'Social Butterfly'**
  String get economyBadgeSocialButterfly;

  /// No description provided for @economyBadgeSocialButterflyDescription.
  ///
  /// In en, this message translates to:
  /// **'Follow 10 creators'**
  String get economyBadgeSocialButterflyDescription;

  /// No description provided for @economyBadgeStatusEarned.
  ///
  /// In en, this message translates to:
  /// **'Earned'**
  String get economyBadgeStatusEarned;

  /// No description provided for @economyBadgeStatusLocked.
  ///
  /// In en, this message translates to:
  /// **'Locked'**
  String get economyBadgeStatusLocked;

  /// No description provided for @economyBadgeStreakMaster.
  ///
  /// In en, this message translates to:
  /// **'Streak Master'**
  String get economyBadgeStreakMaster;

  /// No description provided for @economyBadgeStreakMasterDescription.
  ///
  /// In en, this message translates to:
  /// **'Reach a 28 day streak'**
  String get economyBadgeStreakMasterDescription;

  /// No description provided for @economyBadgeWeekWarrior.
  ///
  /// In en, this message translates to:
  /// **'Week Warrior'**
  String get economyBadgeWeekWarrior;

  /// No description provided for @economyBadgeWeekWarriorDescription.
  ///
  /// In en, this message translates to:
  /// **'Reach a 7 day streak'**
  String get economyBadgeWeekWarriorDescription;

  /// No description provided for @economyBadges.
  ///
  /// In en, this message translates to:
  /// **'Badges'**
  String get economyBadges;

  /// No description provided for @economyBalanceSemantics.
  ///
  /// In en, this message translates to:
  /// **'{count} Prism coins'**
  String economyBalanceSemantics(int count);

  /// No description provided for @economyBestStreak.
  ///
  /// In en, this message translates to:
  /// **'Best {count, plural, one{1 day} other{{count} days}}'**
  String economyBestStreak(int count);

  /// No description provided for @economyBoost.
  ///
  /// In en, this message translates to:
  /// **'Boost'**
  String get economyBoost;

  /// No description provided for @economyBoostInfo.
  ///
  /// In en, this message translates to:
  /// **'Put one of your approved wallpapers at the front of Trending. A boost costs {amount} coins. Open your wallpaper and tap Boost.'**
  String economyBoostInfo(int amount);

  /// No description provided for @economyBuildStreakDaily.
  ///
  /// In en, this message translates to:
  /// **'Open Prism every day to build a streak.'**
  String get economyBuildStreakDaily;

  /// No description provided for @economyBuy.
  ///
  /// In en, this message translates to:
  /// **'Buy'**
  String get economyBuy;

  /// No description provided for @economyBuyPremium.
  ///
  /// In en, this message translates to:
  /// **'Buy premium'**
  String get economyBuyPremium;

  /// No description provided for @economyCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get economyCancel;

  /// No description provided for @economyChestBonusDone.
  ///
  /// In en, this message translates to:
  /// **'Bonus quest done: your coins are doubled.'**
  String get economyChestBonusDone;

  /// No description provided for @economyChestBonusToDouble.
  ///
  /// In en, this message translates to:
  /// **'Do today\'s bonus quest first to double your coins.'**
  String get economyChestBonusToDouble;

  /// No description provided for @economyChestBoosterSemantics.
  ///
  /// In en, this message translates to:
  /// **'{title}. {caption}'**
  String economyChestBoosterSemantics(String title, String caption);

  /// No description provided for @economyChestCoinsPrize.
  ///
  /// In en, this message translates to:
  /// **'{coins, plural, one{1 coin} other{{coins} coins}}'**
  String economyChestCoinsPrize(int coins);

  /// No description provided for @economyChestDoFirst.
  ///
  /// In en, this message translates to:
  /// **'Do this first to double your chest'**
  String get economyChestDoFirst;

  /// No description provided for @economyChestDoubled.
  ///
  /// In en, this message translates to:
  /// **'Chest doubled'**
  String get economyChestDoubled;

  /// No description provided for @economyChestDoubledByBonus.
  ///
  /// In en, this message translates to:
  /// **' Doubled by your bonus quest.'**
  String get economyChestDoubledByBonus;

  /// No description provided for @economyChestFreeToday.
  ///
  /// In en, this message translates to:
  /// **'Free today'**
  String get economyChestFreeToday;

  /// No description provided for @economyChestNeedCoins.
  ///
  /// In en, this message translates to:
  /// **'The chest costs {price} coins. You have {balance}. Watch a video to earn more.'**
  String economyChestNeedCoins(int price, int balance);

  /// No description provided for @economyChestNewCosmetic.
  ///
  /// In en, this message translates to:
  /// **'a new {kind}: {name}'**
  String economyChestNewCosmetic(String kind, String name);

  /// No description provided for @economyChestNewKind.
  ///
  /// In en, this message translates to:
  /// **'New {kind}'**
  String economyChestNewKind(String kind);

  /// No description provided for @economyChestOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t reach Prism. Try again.'**
  String get economyChestOpenFailed;

  /// No description provided for @economyChestOpenFor.
  ///
  /// In en, this message translates to:
  /// **'Open it for {price} coins, or finish {count, plural, one{1 more quest} other{{count} more quests}} to open it free.'**
  String economyChestOpenFor(int price, int count);

  /// No description provided for @economyChestOpened.
  ///
  /// In en, this message translates to:
  /// **'Opened'**
  String get economyChestOpened;

  /// No description provided for @economyChestOpenedDoubledTomorrow.
  ///
  /// In en, this message translates to:
  /// **'Opened and doubled. A new one tomorrow.'**
  String get economyChestOpenedDoubledTomorrow;

  /// No description provided for @economyChestOpenedReset.
  ///
  /// In en, this message translates to:
  /// **'Opened. A new chest in {time}.'**
  String economyChestOpenedReset(String time);

  /// No description provided for @economyChestOpenedTomorrow.
  ///
  /// In en, this message translates to:
  /// **'Opened. A new one tomorrow.'**
  String get economyChestOpenedTomorrow;

  /// No description provided for @economyChestOwnCosmeticCoins.
  ///
  /// In en, this message translates to:
  /// **'You own every cosmetic, so it pays coins'**
  String get economyChestOwnCosmeticCoins;

  /// No description provided for @economyChestOwnEveryCosmetic.
  ///
  /// In en, this message translates to:
  /// **'You own every cosmetic'**
  String get economyChestOwnEveryCosmetic;

  /// No description provided for @economyChestPriceChanged.
  ///
  /// In en, this message translates to:
  /// **'The price changed. Check it and open again.'**
  String get economyChestPriceChanged;

  /// No description provided for @economyChestPriceFreeAfter.
  ///
  /// In en, this message translates to:
  /// **'{price} coins, or free after {count, plural, one{1 more quest} other{{count} more quests}}'**
  String economyChestPriceFreeAfter(int price, int count);

  /// No description provided for @economyChestPrizeSemantics.
  ///
  /// In en, this message translates to:
  /// **'{tier}. You won {prize}.{doubled, select, true{ Doubled by your bonus quest.} other{}}{xp, plural, =0{} one{ Plus 1 XP.} other{ Plus {xp} XP.}}'**
  String economyChestPrizeSemantics(String tier, String prize, String doubled, int xp);

  /// No description provided for @economyChestQuestsFree.
  ///
  /// In en, this message translates to:
  /// **'Your quests made it free today.'**
  String get economyChestQuestsFree;

  /// No description provided for @economyChestReady.
  ///
  /// In en, this message translates to:
  /// **'Ready to open'**
  String get economyChestReady;

  /// No description provided for @economyChestReadyPaid.
  ///
  /// In en, this message translates to:
  /// **'Ready to open. {done} of {total} quests done'**
  String economyChestReadyPaid(int done, int total);

  /// No description provided for @economyChestResetHours.
  ///
  /// In en, this message translates to:
  /// **'{hours}h'**
  String economyChestResetHours(int hours);

  /// No description provided for @economyChestResetHoursMinutes.
  ///
  /// In en, this message translates to:
  /// **'{hours}h {minutes}m'**
  String economyChestResetHoursMinutes(int hours, int minutes);

  /// No description provided for @economyChestResetMinutes.
  ///
  /// In en, this message translates to:
  /// **'{minutes}m'**
  String economyChestResetMinutes(int minutes);

  /// No description provided for @economyChestTierCommon.
  ///
  /// In en, this message translates to:
  /// **'Common'**
  String get economyChestTierCommon;

  /// No description provided for @economyChestTierEpic.
  ///
  /// In en, this message translates to:
  /// **'Epic'**
  String get economyChestTierEpic;

  /// No description provided for @economyChestTierLegendary.
  ///
  /// In en, this message translates to:
  /// **'Legendary'**
  String get economyChestTierLegendary;

  /// No description provided for @economyChestTierRare.
  ///
  /// In en, this message translates to:
  /// **'Rare'**
  String get economyChestTierRare;

  /// No description provided for @economyChestXpLine.
  ///
  /// In en, this message translates to:
  /// **'Opening it gives {xp} XP.'**
  String economyChestXpLine(int xp);

  /// No description provided for @economyClaimedTodayDay7Chest.
  ///
  /// In en, this message translates to:
  /// **'Today is done. Come back tomorrow for your day 7 chest.'**
  String get economyClaimedTodayDay7Chest;

  /// No description provided for @economyClaimedTodayReward.
  ///
  /// In en, this message translates to:
  /// **'Today is done. Come back tomorrow for +{coins} coins.'**
  String economyClaimedTodayReward(int coins);

  /// No description provided for @economyClosePreview.
  ///
  /// In en, this message translates to:
  /// **'Close preview'**
  String get economyClosePreview;

  /// No description provided for @economyCoinActivitySemantics.
  ///
  /// In en, this message translates to:
  /// **'{label}, {date}, {amount} {coins, plural, one{coin} other{coins}}'**
  String economyCoinActivitySemantics(String label, String date, String amount, int coins);

  /// No description provided for @economyCoinBalance.
  ///
  /// In en, this message translates to:
  /// **'Balance {balance}'**
  String economyCoinBalance(int balance);

  /// No description provided for @economyCoinGateRefundUnconfirmed.
  ///
  /// In en, this message translates to:
  /// **'{action}. Your refund could not be confirmed.'**
  String economyCoinGateRefundUnconfirmed(String action);

  /// No description provided for @economyCoinGateRefunded.
  ///
  /// In en, this message translates to:
  /// **'{action}. {coins, plural, one{1 coin refunded.} other{{coins} coins refunded.}}'**
  String economyCoinGateRefunded(String action, int coins);

  /// No description provided for @economyCoinHistoryEarned.
  ///
  /// In en, this message translates to:
  /// **'Earned'**
  String get economyCoinHistoryEarned;

  /// No description provided for @economyCoinHistoryEmpty.
  ///
  /// In en, this message translates to:
  /// **'No coin activity yet.'**
  String get economyCoinHistoryEmpty;

  /// No description provided for @economyCoinHistoryLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your coin history.'**
  String get economyCoinHistoryLoadFailed;

  /// No description provided for @economyCoinHistoryNoLoadedRows.
  ///
  /// In en, this message translates to:
  /// **'Nothing here in the rows loaded so far.'**
  String get economyCoinHistoryNoLoadedRows;

  /// No description provided for @economyCoinHistoryNothingHere.
  ///
  /// In en, this message translates to:
  /// **'Nothing here yet.'**
  String get economyCoinHistoryNothingHere;

  /// No description provided for @economyCoinHistoryRefunds.
  ///
  /// In en, this message translates to:
  /// **'Refunds'**
  String get economyCoinHistoryRefunds;

  /// No description provided for @economyCoinHistoryRowSemantics.
  ///
  /// In en, this message translates to:
  /// **'{label}{hasDescription, select, true{, {description}} other{}}, {date}, {amount} {coins, plural, one{coin} other{coins}}, {balance}'**
  String economyCoinHistoryRowSemantics(
    String label,
    String hasDescription,
    String description,
    String date,
    String amount,
    int coins,
    String balance,
  );

  /// No description provided for @economyCoinHistorySpent.
  ///
  /// In en, this message translates to:
  /// **'Spent'**
  String get economyCoinHistorySpent;

  /// No description provided for @economyCoinHistoryTitle.
  ///
  /// In en, this message translates to:
  /// **'Coin history'**
  String get economyCoinHistoryTitle;

  /// No description provided for @economyCoinSpendFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to process coins right now.'**
  String get economyCoinSpendFailed;

  /// No description provided for @economyCoins.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 coin} other{{count} coins}}'**
  String economyCoins(int count);

  /// No description provided for @economyCoinsAreYoursToSpend.
  ///
  /// In en, this message translates to:
  /// **'Coins are yours to spend'**
  String get economyCoinsAreYoursToSpend;

  /// No description provided for @economyCoinsEarned.
  ///
  /// In en, this message translates to:
  /// **'+{count, plural, one{1 coin} other{{count} coins}}'**
  String economyCoinsEarned(int count);

  /// No description provided for @economyCoinReward.
  ///
  /// In en, this message translates to:
  /// **'+{count}'**
  String economyCoinReward(int count);

  /// No description provided for @economyCoinsRange.
  ///
  /// In en, this message translates to:
  /// **'+{minimum} to +{maximum}'**
  String economyCoinsRange(int minimum, int maximum);

  /// No description provided for @economyCoinsSpendingDetails.
  ///
  /// In en, this message translates to:
  /// **'Coins pay for wallpapers, tools and Shop items. XP is progress, not a balance you spend. Spending coins never lowers your XP.'**
  String get economyCoinsSpendingDetails;

  /// No description provided for @economyCoinsWhatYouCanDo.
  ///
  /// In en, this message translates to:
  /// **'What you can do with them'**
  String get economyCoinsWhatYouCanDo;

  /// No description provided for @economyCoinsWord.
  ///
  /// In en, this message translates to:
  /// **'coins'**
  String get economyCoinsWord;

  /// No description provided for @economyCollectionItemSemantics.
  ///
  /// In en, this message translates to:
  /// **'{category}, {status}. {caption}'**
  String economyCollectionItemSemantics(String category, String status, String caption);

  /// No description provided for @economyCollectionKeepStreakMessage.
  ///
  /// In en, this message translates to:
  /// **'Keep a {days} day streak to unlock this wallpaper{hasCoins, select, true{, or use {coins} coins to unlock it now} other{}}.'**
  String economyCollectionKeepStreakMessage(int days, int coins, String hasCoins);

  /// No description provided for @economyCollectionLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load this collection'**
  String get economyCollectionLoadFailed;

  /// No description provided for @economyCollectionNeedCoinsMessage.
  ///
  /// In en, this message translates to:
  /// **'You need {coins} coins to unlock this wallpaper.'**
  String economyCollectionNeedCoinsMessage(int coins);

  /// No description provided for @economyCollectionRequirementsUnmet.
  ///
  /// In en, this message translates to:
  /// **'This wallpaper is not available yet.'**
  String get economyCollectionRequirementsUnmet;

  /// No description provided for @economyCollectionStillLocked.
  ///
  /// In en, this message translates to:
  /// **'Still locked'**
  String get economyCollectionStillLocked;

  /// No description provided for @economyCollectionUnlockedAtDays.
  ///
  /// In en, this message translates to:
  /// **'Unlocked at a {days} day streak'**
  String economyCollectionUnlockedAtDays(int days);

  /// No description provided for @economyCollectionUnlockedWithCoins.
  ///
  /// In en, this message translates to:
  /// **'Unlocked with coins'**
  String get economyCollectionUnlockedWithCoins;

  /// No description provided for @economyCollectionUnlocksAtCoins.
  ///
  /// In en, this message translates to:
  /// **'Unlocks for {coins} coins'**
  String economyCollectionUnlocksAtCoins(int coins);

  /// No description provided for @economyCollectionUnlocksAtDays.
  ///
  /// In en, this message translates to:
  /// **'Unlocks at a {days} day streak'**
  String economyCollectionUnlocksAtDays(int days);

  /// No description provided for @economyCompleteProfile.
  ///
  /// In en, this message translates to:
  /// **'Complete your profile'**
  String get economyCompleteProfile;

  /// No description provided for @economyCosmetic.
  ///
  /// In en, this message translates to:
  /// **'cosmetic'**
  String get economyCosmetic;

  /// No description provided for @economyCosmeticAppIcon.
  ///
  /// In en, this message translates to:
  /// **'app icon'**
  String get economyCosmeticAppIcon;

  /// No description provided for @economyCosmeticFrame.
  ///
  /// In en, this message translates to:
  /// **'frame'**
  String get economyCosmeticFrame;

  /// No description provided for @economyCosmeticNameGlow.
  ///
  /// In en, this message translates to:
  /// **'name glow'**
  String get economyCosmeticNameGlow;

  /// No description provided for @economyCosmeticTheme.
  ///
  /// In en, this message translates to:
  /// **'theme'**
  String get economyCosmeticTheme;

  /// No description provided for @economyCountdownDaysHours.
  ///
  /// In en, this message translates to:
  /// **'{days}d {hours}h'**
  String economyCountdownDaysHours(int days, int hours);

  /// No description provided for @economyCountdownHoursMinutes.
  ///
  /// In en, this message translates to:
  /// **'{hours}h {minutes}m'**
  String economyCountdownHoursMinutes(int hours, int minutes);

  /// No description provided for @economyCountdownMinutes.
  ///
  /// In en, this message translates to:
  /// **'{minutes}m'**
  String economyCountdownMinutes(int minutes);

  /// No description provided for @economyCreatorApprovedWalls.
  ///
  /// In en, this message translates to:
  /// **'Approved wallpapers'**
  String get economyCreatorApprovedWalls;

  /// No description provided for @economyCreatorIntro.
  ///
  /// In en, this message translates to:
  /// **'Earn XP when your wallpapers are approved and new members favourite them. Progress appears after your first qualifying contribution.'**
  String get economyCreatorIntro;

  /// No description provided for @economyCreatorMilestoneProgress.
  ///
  /// In en, this message translates to:
  /// **'{label}: {current} / {target}'**
  String economyCreatorMilestoneProgress(String label, int current, int target);

  /// No description provided for @economyCreatorMilestoneSemantics.
  ///
  /// In en, this message translates to:
  /// **'{label} milestone'**
  String economyCreatorMilestoneSemantics(String label);

  /// No description provided for @economyCreatorMilestones.
  ///
  /// In en, this message translates to:
  /// **'Creator milestones'**
  String get economyCreatorMilestones;

  /// No description provided for @economyCreatorMilestonesComplete.
  ///
  /// In en, this message translates to:
  /// **'{label} milestones complete'**
  String economyCreatorMilestonesComplete(String label);

  /// No description provided for @economyCreatorNewMembersThisWeek.
  ///
  /// In en, this message translates to:
  /// **'{count} new members favourited your wallpapers this week'**
  String economyCreatorNewMembersThisWeek(int count);

  /// No description provided for @economyCreatorNextMilestone.
  ///
  /// In en, this message translates to:
  /// **'Next milestone: +{xp} XP'**
  String economyCreatorNextMilestone(int xp);

  /// No description provided for @economyCreatorProgressSemantics.
  ///
  /// In en, this message translates to:
  /// **'{current} of {target}'**
  String economyCreatorProgressSemantics(int current, int target);

  /// No description provided for @economyCreatorQualifyingMembers.
  ///
  /// In en, this message translates to:
  /// **'Qualifying members'**
  String get economyCreatorQualifyingMembers;

  /// No description provided for @economyCreatorRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh progress'**
  String get economyCreatorRefresh;

  /// No description provided for @economyCreatorRefreshing.
  ///
  /// In en, this message translates to:
  /// **'Refreshing creator progress…'**
  String get economyCreatorRefreshing;

  /// No description provided for @economyCreatorRules.
  ///
  /// In en, this message translates to:
  /// **'Approved wallpapers must be your own eligible uploads. Older uploads may be ineligible if Prism cannot verify the original upload. Each other member counts once across all your eligible work, on their first qualifying favourite. They must be signed in, have a verified email and an account at least seven days old. Your own favourites do not count. Counts are historical, not your current audience. Removing favourites does not undo XP. Creator milestones earn extra XP. Weeks run Monday to Sunday in UTC; delayed activity can appear in a later week.'**
  String get economyCreatorRules;

  /// No description provided for @economyCreatorSavedRefresh.
  ///
  /// In en, this message translates to:
  /// **'Saved progress. Refresh to update.'**
  String get economyCreatorSavedRefresh;

  /// No description provided for @economyCreatorSavedUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Saved progress. Refresh is unavailable.'**
  String get economyCreatorSavedUnavailable;

  /// No description provided for @economyCreatorThisWeekSummary.
  ///
  /// In en, this message translates to:
  /// **'{walls} eligible wallpapers approved · {xp} milestone XP'**
  String economyCreatorThisWeekSummary(int walls, int xp);

  /// No description provided for @economyCreatorTrackingSince.
  ///
  /// In en, this message translates to:
  /// **'Tracking since {date} UTC'**
  String economyCreatorTrackingSince(String date);

  /// No description provided for @economyCreatorUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Creator progress is unavailable.'**
  String get economyCreatorUnavailable;

  /// No description provided for @economyCreatorWeekRange.
  ///
  /// In en, this message translates to:
  /// **'{start} – {end} UTC'**
  String economyCreatorWeekRange(String start, String end);

  /// No description provided for @economyCreatorWeekSummary.
  ///
  /// In en, this message translates to:
  /// **'{walls} eligible wallpapers approved · {members} new qualifying members · {xp} milestone XP'**
  String economyCreatorWeekSummary(int walls, int members, int xp);

  /// No description provided for @economyCreatorWhatCounts.
  ///
  /// In en, this message translates to:
  /// **'What counts & history'**
  String get economyCreatorWhatCounts;

  /// No description provided for @economyDailyChest.
  ///
  /// In en, this message translates to:
  /// **'Daily chest'**
  String get economyDailyChest;

  /// No description provided for @economyDailyChestSemantics.
  ///
  /// In en, this message translates to:
  /// **'Daily chest, {state}. {caption}{hasXp, select, true{. {xpLine}} other{}}'**
  String economyDailyChestSemantics(String state, String caption, String hasXp, String xpLine);

  /// No description provided for @economyDailyChestTitle.
  ///
  /// In en, this message translates to:
  /// **'Daily chest'**
  String get economyDailyChestTitle;

  /// No description provided for @economyDailyQuests.
  ///
  /// In en, this message translates to:
  /// **'Daily quests'**
  String get economyDailyQuests;

  /// No description provided for @economyDailyStreak.
  ///
  /// In en, this message translates to:
  /// **'Daily streak'**
  String get economyDailyStreak;

  /// No description provided for @economyDay7Chest.
  ///
  /// In en, this message translates to:
  /// **'Day 7 chest'**
  String get economyDay7Chest;

  /// No description provided for @economyDayLabel.
  ///
  /// In en, this message translates to:
  /// **'Day {day}'**
  String economyDayLabel(int day);

  /// No description provided for @economyDayStreakMilestone.
  ///
  /// In en, this message translates to:
  /// **'{days}-day streak!'**
  String economyDayStreakMilestone(int days);

  /// No description provided for @economyDays.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{day} other{days}}'**
  String economyDays(int count);

  /// No description provided for @economyDaysAgo.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 day ago} other{{count} days ago}}'**
  String economyDaysAgo(int count);

  /// No description provided for @economyDownload.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get economyDownload;

  /// No description provided for @economyDownloadAccountChanged.
  ///
  /// In en, this message translates to:
  /// **'Account changed. Please try saving again.'**
  String get economyDownloadAccountChanged;

  /// No description provided for @economyDownloadAgain.
  ///
  /// In en, this message translates to:
  /// **'Download again'**
  String get economyDownloadAgain;

  /// No description provided for @economyDownloadAgainCost.
  ///
  /// In en, this message translates to:
  /// **'Download again (-{cost} coins)'**
  String economyDownloadAgainCost(int cost);

  /// No description provided for @economyDownloadAlreadyInDownloads.
  ///
  /// In en, this message translates to:
  /// **'Already in Downloads'**
  String get economyDownloadAlreadyInDownloads;

  /// No description provided for @economyDownloadCoinsNeeded.
  ///
  /// In en, this message translates to:
  /// **'You need {missing} more coins to save this wallpaper.{watch, select, true{ Each ad adds {reward}.} other{}}{adState, select, disabled{ Ads are off. Change this in Settings > Privacy.} limit{ Daily limit reached. Back tomorrow.} noFill{ No ads right now. Try again in a few minutes.} other{}}'**
  String economyDownloadCoinsNeeded(int missing, int reward, String watch, String adState);

  /// No description provided for @economyDownloadCost.
  ///
  /// In en, this message translates to:
  /// **'{label} · {cost}'**
  String economyDownloadCost(String label, int cost);

  /// No description provided for @economyDownloadCostSemantics.
  ///
  /// In en, this message translates to:
  /// **'{label}. Costs {cost} coins'**
  String economyDownloadCostSemantics(String label, int cost);

  /// No description provided for @economyDownloadFailedLabel.
  ///
  /// In en, this message translates to:
  /// **'Download failed'**
  String get economyDownloadFailedLabel;

  /// No description provided for @economyDownloadFreeDownloadsLeftSemantics.
  ///
  /// In en, this message translates to:
  /// **'{label}. Free, {count, plural, one{1 free download left} other{{count} free downloads left}}'**
  String economyDownloadFreeDownloadsLeftSemantics(String label, int count);

  /// No description provided for @economyDownloadFreeFor.
  ///
  /// In en, this message translates to:
  /// **'{label} · Free'**
  String economyDownloadFreeFor(String label);

  /// No description provided for @economyDownloadFreeLeftFor.
  ///
  /// In en, this message translates to:
  /// **'{label} · Free · {count} left'**
  String economyDownloadFreeLeftFor(String label, int count);

  /// No description provided for @economyDownloadFreeOwnedSemantics.
  ///
  /// In en, this message translates to:
  /// **'{label}. Free, you own this wallpaper'**
  String economyDownloadFreeOwnedSemantics(String label);

  /// No description provided for @economyDownloadFreeWithPassSemantics.
  ///
  /// In en, this message translates to:
  /// **'{label}. Free with your pass'**
  String economyDownloadFreeWithPassSemantics(String label);

  /// No description provided for @economyDownloadFreeWithPro.
  ///
  /// In en, this message translates to:
  /// **'Free with Pro'**
  String get economyDownloadFreeWithPro;

  /// No description provided for @economyDownloadFreeWithProSemantics.
  ///
  /// In en, this message translates to:
  /// **'{label}. Free with Pro'**
  String economyDownloadFreeWithProSemantics(String label);

  /// No description provided for @economyDownloadLinkUnavailable.
  ///
  /// In en, this message translates to:
  /// **'No download link available.'**
  String get economyDownloadLinkUnavailable;

  /// No description provided for @economyDownloadProGuestMessage.
  ///
  /// In en, this message translates to:
  /// **'Sign in to save this wallpaper with coins, or get Prism Pro.'**
  String get economyDownloadProGuestMessage;

  /// No description provided for @economyDownloadSaveLocalCopy.
  ///
  /// In en, this message translates to:
  /// **'Save local copy'**
  String get economyDownloadSaveLocalCopy;

  /// No description provided for @economyDownloadSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get economyDownloadSaved;

  /// No description provided for @economyDownloadSavedBefore.
  ///
  /// In en, this message translates to:
  /// **'You saved this wallpaper before.'**
  String get economyDownloadSavedBefore;

  /// No description provided for @economyDownloadSavedInDownloads.
  ///
  /// In en, this message translates to:
  /// **'Saved. Already in Downloads'**
  String get economyDownloadSavedInDownloads;

  /// No description provided for @economyDownloadThisWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Download this wallpaper'**
  String get economyDownloadThisWallpaper;

  /// No description provided for @economyDownloadWaitForCurrent.
  ///
  /// In en, this message translates to:
  /// **'Wait for download to complete!'**
  String get economyDownloadWaitForCurrent;

  /// No description provided for @economyDownloadWatchAdMessage.
  ///
  /// In en, this message translates to:
  /// **'Watch a small video ad to download this wallpaper.'**
  String get economyDownloadWatchAdMessage;

  /// No description provided for @economyDownloadWatchAdPrivacyMessage.
  ///
  /// In en, this message translates to:
  /// **'Watch a small video ad to download this wallpaper. Ads are off. Change this in Settings > Privacy.'**
  String get economyDownloadWatchAdPrivacyMessage;

  /// No description provided for @economyDownloads.
  ///
  /// In en, this message translates to:
  /// **'Downloads'**
  String get economyDownloads;

  /// No description provided for @economyDownloadsInfo.
  ///
  /// In en, this message translates to:
  /// **'Each wallpaper download costs {amount} coins.{hasFree, select, true{ Your first {freeCount} are free.} other{}} Pro makes downloads free.'**
  String economyDownloadsInfo(int amount, int freeCount, String hasFree);

  /// No description provided for @economyDrawAllTicketsHeld.
  ///
  /// In en, this message translates to:
  /// **'You already hold all {maximum} tickets this week.'**
  String economyDrawAllTicketsHeld(int maximum);

  /// No description provided for @economyDrawBuyTicket.
  ///
  /// In en, this message translates to:
  /// **'Buy a ticket · {price}'**
  String economyDrawBuyTicket(int price);

  /// No description provided for @economyDrawClosed.
  ///
  /// In en, this message translates to:
  /// **'This draw is closed. The next one opens Monday.'**
  String get economyDrawClosed;

  /// No description provided for @economyDrawClosesIn.
  ///
  /// In en, this message translates to:
  /// **'Closes in {time}'**
  String economyDrawClosesIn(String time);

  /// No description provided for @economyDrawLastWinner.
  ///
  /// In en, this message translates to:
  /// **'Last winner'**
  String get economyDrawLastWinner;

  /// No description provided for @economyDrawLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load the Draw'**
  String get economyDrawLoadFailed;

  /// No description provided for @economyDrawNotEnoughCoins.
  ///
  /// In en, this message translates to:
  /// **'Not enough coins for a ticket.'**
  String get economyDrawNotEnoughCoins;

  /// No description provided for @economyDrawNotOpen.
  ///
  /// In en, this message translates to:
  /// **'The Draw is not open yet.'**
  String get economyDrawNotOpen;

  /// No description provided for @economyDrawOfficialRules.
  ///
  /// In en, this message translates to:
  /// **'Official rules'**
  String get economyDrawOfficialRules;

  /// No description provided for @economyDrawPrizeDescription.
  ///
  /// In en, this message translates to:
  /// **'{months, plural, one{1 month} other{{months} months}} of Pro + the Prism frame'**
  String economyDrawPrizeDescription(int months);

  /// No description provided for @economyDrawProNotEligible.
  ///
  /// In en, this message translates to:
  /// **'Pro members are not eligible.'**
  String get economyDrawProNotEligible;

  /// No description provided for @economyDrawPurchaseFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t buy a ticket. Try again.'**
  String get economyDrawPurchaseFailed;

  /// No description provided for @economyDrawThisWeeksPrize.
  ///
  /// In en, this message translates to:
  /// **'THIS WEEK\'S PRIZE'**
  String get economyDrawThisWeeksPrize;

  /// No description provided for @economyDrawTicketBought.
  ///
  /// In en, this message translates to:
  /// **'Ticket bought. You hold {tickets} of {maximum}.'**
  String economyDrawTicketBought(int tickets, int maximum);

  /// No description provided for @economyDrawTicketCost.
  ///
  /// In en, this message translates to:
  /// **'Tickets cost {price} coins'**
  String economyDrawTicketCost(int price);

  /// No description provided for @economyDrawTicketsAndPeople.
  ///
  /// In en, this message translates to:
  /// **'{tickets, plural, one{1 ticket} other{{tickets} tickets}} from {people, plural, one{1 person} other{{people} people}}'**
  String economyDrawTicketsAndPeople(int tickets, int people);

  /// No description provided for @economyDrawTitle.
  ///
  /// In en, this message translates to:
  /// **'Prism Draw'**
  String get economyDrawTitle;

  /// No description provided for @economyDrawYourChance.
  ///
  /// In en, this message translates to:
  /// **'Your chance: {mine}/{pot}'**
  String economyDrawYourChance(int mine, int pot);

  /// No description provided for @economyDrawYourTickets.
  ///
  /// In en, this message translates to:
  /// **'Your tickets: {tickets} of {maximum}'**
  String economyDrawYourTickets(int tickets, int maximum);

  /// No description provided for @economyDropAlreadyUnlocked.
  ///
  /// In en, this message translates to:
  /// **'You already have this one.'**
  String get economyDropAlreadyUnlocked;

  /// No description provided for @economyDropByCreator.
  ///
  /// In en, this message translates to:
  /// **'by {creator}'**
  String economyDropByCreator(String creator);

  /// No description provided for @economyDropCardSemantics.
  ///
  /// In en, this message translates to:
  /// **'Weekly Drop, {time}, {unlocked} of {total} collected'**
  String economyDropCardSemantics(String time, int unlocked, int total);

  /// No description provided for @economyDropCarouselDetail.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 wall} other{{count} walls}} · {time}'**
  String economyDropCarouselDetail(int count, String time);

  /// No description provided for @economyDropCarouselSemantics.
  ///
  /// In en, this message translates to:
  /// **'Weekly Drop, {title}, {detail}{lastCall, select, true{, last call} other{}}'**
  String economyDropCarouselSemantics(String title, String detail, String lastCall);

  /// No description provided for @economyDropCollected.
  ///
  /// In en, this message translates to:
  /// **'{owned} of {total} collected'**
  String economyDropCollected(int owned, int total);

  /// No description provided for @economyDropDates.
  ///
  /// In en, this message translates to:
  /// **'{start} to {end}'**
  String economyDropDates(String start, String end);

  /// No description provided for @economyDropEnded.
  ///
  /// In en, this message translates to:
  /// **'Ended'**
  String get economyDropEnded;

  /// No description provided for @economyDropEndedHeadline.
  ///
  /// In en, this message translates to:
  /// **'This Drop has ended'**
  String get economyDropEndedHeadline;

  /// No description provided for @economyDropEndsInDaysHours.
  ///
  /// In en, this message translates to:
  /// **'Ends in {days, plural, one{1d} other{{days}d}} {hours, plural, one{1h} other{{hours}h}}'**
  String economyDropEndsInDaysHours(int days, int hours);

  /// No description provided for @economyDropEndsInHoursMinutes.
  ///
  /// In en, this message translates to:
  /// **'Ends in {hours, plural, one{1h} other{{hours}h}} {minutes, plural, one{1m} other{{minutes}m}}'**
  String economyDropEndsInHoursMinutes(int hours, int minutes);

  /// No description provided for @economyDropEndsInMinutes.
  ///
  /// In en, this message translates to:
  /// **'Ends in {minutes}m'**
  String economyDropEndsInMinutes(int minutes);

  /// No description provided for @economyDropGone.
  ///
  /// In en, this message translates to:
  /// **'This Drop is gone'**
  String get economyDropGone;

  /// No description provided for @economyDropLastCallLabel.
  ///
  /// In en, this message translates to:
  /// **'Last call'**
  String get economyDropLastCallLabel;

  /// No description provided for @economyDropLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load the Drop'**
  String get economyDropLoadFailed;

  /// No description provided for @economyDropLocked.
  ///
  /// In en, this message translates to:
  /// **'Locked'**
  String get economyDropLocked;

  /// No description provided for @economyDropMissed.
  ///
  /// In en, this message translates to:
  /// **'Missed'**
  String get economyDropMissed;

  /// No description provided for @economyDropOver.
  ///
  /// In en, this message translates to:
  /// **'This Drop is over.'**
  String get economyDropOver;

  /// No description provided for @economyDropPastDrops.
  ///
  /// In en, this message translates to:
  /// **'Past drops'**
  String get economyDropPastDrops;

  /// No description provided for @economyDropPosition.
  ///
  /// In en, this message translates to:
  /// **'{index} of {total}'**
  String economyDropPosition(int index, int total);

  /// No description provided for @economyDropPreviewTitle.
  ///
  /// In en, this message translates to:
  /// **'Drop preview'**
  String get economyDropPreviewTitle;

  /// No description provided for @economyDropRename.
  ///
  /// In en, this message translates to:
  /// **'Rename Drop'**
  String get economyDropRename;

  /// No description provided for @economyDropRenameFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t rename the Drop. Try again.'**
  String get economyDropRenameFailed;

  /// No description provided for @economyDropRenameHint.
  ///
  /// In en, this message translates to:
  /// **'Drop name'**
  String get economyDropRenameHint;

  /// No description provided for @economyDropRenamed.
  ///
  /// In en, this message translates to:
  /// **'Drop renamed'**
  String get economyDropRenamed;

  /// No description provided for @economyDropSave.
  ///
  /// In en, this message translates to:
  /// **'Save {coins}'**
  String economyDropSave(int coins);

  /// No description provided for @economyDropStats.
  ///
  /// In en, this message translates to:
  /// **'{walls} · {count, plural, one{1 collector} other{{count} collectors}}'**
  String economyDropStats(String walls, int count);

  /// No description provided for @economyDropTitle.
  ///
  /// In en, this message translates to:
  /// **'Drop'**
  String get economyDropTitle;

  /// No description provided for @economyDropUnlockAll.
  ///
  /// In en, this message translates to:
  /// **'Unlock all {count} for {price}'**
  String economyDropUnlockAll(int count, int price);

  /// No description provided for @economyDropUnlockFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t unlock this. Try again.'**
  String get economyDropUnlockFailed;

  /// No description provided for @economyDropUnlockFor.
  ///
  /// In en, this message translates to:
  /// **'Unlock for {price}'**
  String economyDropUnlockFor(int price);

  /// No description provided for @economyDropUnlockWall.
  ///
  /// In en, this message translates to:
  /// **'Unlock this wall for {price}'**
  String economyDropUnlockWall(int price);

  /// No description provided for @economyDropUnlocked.
  ///
  /// In en, this message translates to:
  /// **'Unlocked'**
  String get economyDropUnlocked;

  /// No description provided for @economyDropUnlockedCount.
  ///
  /// In en, this message translates to:
  /// **'{unlocked}/{total} unlocked'**
  String economyDropUnlockedCount(int unlocked, int total);

  /// No description provided for @economyDropUnlockedCountToast.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Wall unlocked} other{{count} walls unlocked}}'**
  String economyDropUnlockedCountToast(int count);

  /// No description provided for @economyDropUnlockedWall.
  ///
  /// In en, this message translates to:
  /// **'Unlocked wall'**
  String get economyDropUnlockedWall;

  /// No description provided for @economyDropUnlockedWallBy.
  ///
  /// In en, this message translates to:
  /// **'Unlocked wall by {creator}'**
  String economyDropUnlockedWallBy(String creator);

  /// No description provided for @economyDropWallBySemantics.
  ///
  /// In en, this message translates to:
  /// **'{state} wall {serial} by {creator}'**
  String economyDropWallBySemantics(String state, String serial, String creator);

  /// No description provided for @economyDropWallCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 wall} other{{count} walls}}'**
  String economyDropWallCount(int count);

  /// No description provided for @economyDropWallSemantics.
  ///
  /// In en, this message translates to:
  /// **'{state} wall {serial}'**
  String economyDropWallSemantics(String state, String serial);

  /// No description provided for @economyDropWallpaperUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This wallpaper is unavailable'**
  String get economyDropWallpaperUnavailable;

  /// No description provided for @economyDropWeekOf.
  ///
  /// In en, this message translates to:
  /// **'Week of {date}'**
  String economyDropWeekOf(String date);

  /// No description provided for @economyDropYourVault.
  ///
  /// In en, this message translates to:
  /// **'Your vault'**
  String get economyDropYourVault;

  /// No description provided for @economyDrops.
  ///
  /// In en, this message translates to:
  /// **'Drops'**
  String get economyDrops;

  /// No description provided for @economyEarnCoins.
  ///
  /// In en, this message translates to:
  /// **'Earn coins'**
  String get economyEarnCoins;

  /// No description provided for @economyEarnXpAsYouGo.
  ///
  /// In en, this message translates to:
  /// **'Earn XP as you go'**
  String get economyEarnXpAsYouGo;

  /// No description provided for @economyEarnedAtRank.
  ///
  /// In en, this message translates to:
  /// **'Earned at {rank}'**
  String economyEarnedAtRank(String rank);

  /// No description provided for @economyEquipped.
  ///
  /// In en, this message translates to:
  /// **'Equipped'**
  String get economyEquipped;

  /// No description provided for @economyEveryChestPays.
  ///
  /// In en, this message translates to:
  /// **'Every chest pays something.'**
  String get economyEveryChestPays;

  /// No description provided for @economyEverySpinPays.
  ///
  /// In en, this message translates to:
  /// **'Every spin pays something.'**
  String get economyEverySpinPays;

  /// No description provided for @economyFallbackCoins.
  ///
  /// In en, this message translates to:
  /// **'Pays {count} coins if you own them all'**
  String economyFallbackCoins(int count);

  /// No description provided for @economyFinishDay7Chest.
  ///
  /// In en, this message translates to:
  /// **'Finish day 7 for a chest of +{minimum} to +{maximum}'**
  String economyFinishDay7Chest(int minimum, int maximum);

  /// No description provided for @economyFinishStreakWeek.
  ///
  /// In en, this message translates to:
  /// **'Finish a week of streak days.'**
  String get economyFinishStreakWeek;

  /// No description provided for @economyFirstDownloadsFree.
  ///
  /// In en, this message translates to:
  /// **'First {count} free'**
  String economyFirstDownloadsFree(int count);

  /// No description provided for @economyFirstUpload.
  ///
  /// In en, this message translates to:
  /// **'First upload'**
  String get economyFirstUpload;

  /// No description provided for @economyFreeDailySpin.
  ///
  /// In en, this message translates to:
  /// **'Free daily spin'**
  String get economyFreeDailySpin;

  /// No description provided for @economyFreeDownloadsLeft.
  ///
  /// In en, this message translates to:
  /// **'{count} free left'**
  String economyFreeDownloadsLeft(int count);

  /// No description provided for @economyFreeSpin.
  ///
  /// In en, this message translates to:
  /// **'Free spin'**
  String get economyFreeSpin;

  /// No description provided for @economyFreeSpinReady.
  ///
  /// In en, this message translates to:
  /// **'Free spin ready{count, plural, =0{} one{. 1 paid spin left today.} other{. {count} paid spins left today.}}'**
  String economyFreeSpinReady(int count);

  /// No description provided for @economyFreezeAdded.
  ///
  /// In en, this message translates to:
  /// **'Streak freeze added.'**
  String get economyFreezeAdded;

  /// No description provided for @economyFreezeAlreadyAtLimit.
  ///
  /// In en, this message translates to:
  /// **'You already hold {count, plural, one{1 freeze} other{{count} freezes}}.'**
  String economyFreezeAlreadyAtLimit(int count);

  /// No description provided for @economyFreezeBalanceAfter.
  ///
  /// In en, this message translates to:
  /// **'Balance after: {balance}'**
  String economyFreezeBalanceAfter(int balance);

  /// No description provided for @economyFreezeBuyConfirm.
  ///
  /// In en, this message translates to:
  /// **'Buy a streak freeze for {cost} coins?'**
  String economyFreezeBuyConfirm(int cost);

  /// No description provided for @economyFreezeBuyFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not buy a freeze. Try again.'**
  String get economyFreezeBuyFailed;

  /// No description provided for @economyFreezeCount.
  ///
  /// In en, this message translates to:
  /// **'{held} of {total}'**
  String economyFreezeCount(int held, int total);

  /// No description provided for @economyFreezeDescription.
  ///
  /// In en, this message translates to:
  /// **'Saves your streak if you miss a day. It applies on its own.'**
  String get economyFreezeDescription;

  /// No description provided for @economyFreezeFull.
  ///
  /// In en, this message translates to:
  /// **'Full'**
  String get economyFreezeFull;

  /// No description provided for @economyFreezeGetOne.
  ///
  /// In en, this message translates to:
  /// **'Get one · {cost}'**
  String economyFreezeGetOne(int cost);

  /// No description provided for @economyFreezeHeld.
  ///
  /// In en, this message translates to:
  /// **'Freeze held'**
  String get economyFreezeHeld;

  /// No description provided for @economyFreezeNeedCoins.
  ///
  /// In en, this message translates to:
  /// **'You need {cost} coins.'**
  String economyFreezeNeedCoins(int cost);

  /// No description provided for @economyFreezeSlotEmpty.
  ///
  /// In en, this message translates to:
  /// **'Empty freeze slot'**
  String get economyFreezeSlotEmpty;

  /// No description provided for @economyFreezeUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Streak freeze is not available right now. Try again later.'**
  String get economyFreezeUnavailable;

  /// No description provided for @economyFreshLeaderboardDetails.
  ///
  /// In en, this message translates to:
  /// **'The leaderboard uses weekly XP, which resets every Monday at 00:00 UTC. Your lifetime XP, rank and earned cosmetics stay.'**
  String get economyFreshLeaderboardDetails;

  /// No description provided for @economyFreshLeaderboardWeekly.
  ///
  /// In en, this message translates to:
  /// **'A fresh leaderboard each week'**
  String get economyFreshLeaderboardWeekly;

  /// No description provided for @economyGetCoins.
  ///
  /// In en, this message translates to:
  /// **'Get coins'**
  String get economyGetCoins;

  /// No description provided for @economyGetCoinsChestCost.
  ///
  /// In en, this message translates to:
  /// **'Get coins. The chest costs {price} coins'**
  String economyGetCoinsChestCost(int price);

  /// No description provided for @economyGetCoinsForSpin.
  ///
  /// In en, this message translates to:
  /// **'Get coins. A spin costs {price} coins'**
  String economyGetCoinsForSpin(int price);

  /// No description provided for @economyGetFreezeNextTime.
  ///
  /// In en, this message translates to:
  /// **'Get a freeze for next time'**
  String get economyGetFreezeNextTime;

  /// No description provided for @economyGetPro.
  ///
  /// In en, this message translates to:
  /// **'Get Pro'**
  String get economyGetPro;

  /// No description provided for @economyGiftPass.
  ///
  /// In en, this message translates to:
  /// **'Gift a pass'**
  String get economyGiftPass;

  /// No description provided for @economyGiftPassInfo.
  ///
  /// In en, this message translates to:
  /// **'Give a friend 24 hours of Pro content for {amount} coins. Open their profile and tap Gift a 24 h pass.'**
  String economyGiftPassInfo(int amount);

  /// No description provided for @economyGotIt.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get economyGotIt;

  /// No description provided for @economyHighestRankReached.
  ///
  /// In en, this message translates to:
  /// **'Highest rank reached: {rank}'**
  String economyHighestRankReached(String rank);

  /// No description provided for @economyHighestRankReachedShort.
  ///
  /// In en, this message translates to:
  /// **'Highest rank reached'**
  String get economyHighestRankReachedShort;

  /// No description provided for @economyHomeScreen.
  ///
  /// In en, this message translates to:
  /// **'Home screen'**
  String get economyHomeScreen;

  /// No description provided for @economyInviteFriend.
  ///
  /// In en, this message translates to:
  /// **'Invite a friend'**
  String get economyInviteFriend;

  /// No description provided for @economyJackpotAddedToBalance.
  ///
  /// In en, this message translates to:
  /// **'Jackpot. Added to your balance'**
  String get economyJackpotAddedToBalance;

  /// No description provided for @economyKeepStreakToday.
  ///
  /// In en, this message translates to:
  /// **'Open Prism today to keep your streak.'**
  String get economyKeepStreakToday;

  /// No description provided for @economyLastWeek.
  ///
  /// In en, this message translates to:
  /// **'Last week'**
  String get economyLastWeek;

  /// No description provided for @economyLeaderboardEntrySemantics.
  ///
  /// In en, this message translates to:
  /// **'{position}, {name}{isMe, select, true{, you} other{}}, {xp} XP this week{hasRank, select, true{, {rank} lifetime rank} other{}}'**
  String economyLeaderboardEntrySemantics(int position, String name, String isMe, int xp, String hasRank, String rank);

  /// No description provided for @economyLeaderboardFollowTip.
  ///
  /// In en, this message translates to:
  /// **'Your score is included. Follow creators to compare weekly XP.'**
  String get economyLeaderboardFollowTip;

  /// No description provided for @economyLeaderboardFollowToSee.
  ///
  /// In en, this message translates to:
  /// **'Follow creators to see them here.'**
  String get economyLeaderboardFollowToSee;

  /// No description provided for @economyLeaderboardFollowing.
  ///
  /// In en, this message translates to:
  /// **'Following'**
  String get economyLeaderboardFollowing;

  /// No description provided for @economyLeaderboardFriendsCaption.
  ///
  /// In en, this message translates to:
  /// **'You and people you follow · pull to refresh'**
  String get economyLeaderboardFriendsCaption;

  /// No description provided for @economyLeaderboardFriendsDetails.
  ///
  /// In en, this message translates to:
  /// **'Includes your score and up to the first 90 accounts you follow. Deleted accounts are left out; there is no minimum account age. Scores load when you first open this tab. Pull to refresh. Your score reflects your latest synced XP.'**
  String get economyLeaderboardFriendsDetails;

  /// No description provided for @economyLeaderboardGlobal.
  ///
  /// In en, this message translates to:
  /// **'Global'**
  String get economyLeaderboardGlobal;

  /// No description provided for @economyLeaderboardGlobalCaption.
  ///
  /// In en, this message translates to:
  /// **'Top 50 · updated about every 3 hours'**
  String get economyLeaderboardGlobalCaption;

  /// No description provided for @economyLeaderboardGlobalDetails.
  ///
  /// In en, this message translates to:
  /// **'Shows up to 50 accounts by weekly XP. Accounts must be at least 7 days old; deleted accounts are left out. The snapshot updates about every 3 hours, so new XP may take time to appear. Pulling to refresh loads the latest snapshot.'**
  String get economyLeaderboardGlobalDetails;

  /// No description provided for @economyLeaderboardHowScoringWorks.
  ///
  /// In en, this message translates to:
  /// **'How leaderboard scoring works'**
  String get economyLeaderboardHowScoringWorks;

  /// No description provided for @economyLeaderboardLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load the leaderboard'**
  String get economyLeaderboardLoadFailed;

  /// No description provided for @economyLeaderboardNoRankings.
  ///
  /// In en, this message translates to:
  /// **'No rankings yet'**
  String get economyLeaderboardNoRankings;

  /// No description provided for @economyLeaderboardOffline.
  ///
  /// In en, this message translates to:
  /// **'If you are offline, saved scores may be shown.'**
  String get economyLeaderboardOffline;

  /// No description provided for @economyLeaderboardRankedByXp.
  ///
  /// In en, this message translates to:
  /// **'Ranked by XP earned this week'**
  String get economyLeaderboardRankedByXp;

  /// No description provided for @economyLeaderboardReset.
  ///
  /// In en, this message translates to:
  /// **'Resets in {days, plural, one{1d} other{{days}d}} {hours, plural, one{1h} other{{hours}h}}'**
  String economyLeaderboardReset(int days, int hours);

  /// No description provided for @economyLeaderboardScoringIntro.
  ///
  /// In en, this message translates to:
  /// **'Positions use XP earned this week. Rank labels, such as Silver, use lifetime XP. Weekly XP resets Monday at 00:00 UTC; lifetime XP and rank stay.'**
  String get economyLeaderboardScoringIntro;

  /// No description provided for @economyLeaderboardTitle.
  ///
  /// In en, this message translates to:
  /// **'Leaderboard'**
  String get economyLeaderboardTitle;

  /// No description provided for @economyLifetimePermanentDetails.
  ///
  /// In en, this message translates to:
  /// **'Lifetime XP sets your rank and never resets. Rank cosmetics arrive automatically in your inventory, cost no coins and stay yours. Choose when to equip them in the Shop.'**
  String get economyLifetimePermanentDetails;

  /// No description provided for @economyLifetimePermanentRewards.
  ///
  /// In en, this message translates to:
  /// **'Lifetime progress, permanent rewards'**
  String get economyLifetimePermanentRewards;

  /// No description provided for @economyLifetimeXp.
  ///
  /// In en, this message translates to:
  /// **'{xp} lifetime XP'**
  String economyLifetimeXp(String xp);

  /// No description provided for @economyLifetimeXpNeverResets.
  ///
  /// In en, this message translates to:
  /// **'Lifetime XP never resets.'**
  String get economyLifetimeXpNeverResets;

  /// No description provided for @economyLoadingVideo.
  ///
  /// In en, this message translates to:
  /// **'Loading a video'**
  String get economyLoadingVideo;

  /// No description provided for @economyLockScreen.
  ///
  /// In en, this message translates to:
  /// **'Lock screen'**
  String get economyLockScreen;

  /// No description provided for @economyMystery.
  ///
  /// In en, this message translates to:
  /// **'Mystery'**
  String get economyMystery;

  /// No description provided for @economyMysteryCosmetic.
  ///
  /// In en, this message translates to:
  /// **'Mystery cosmetic'**
  String get economyMysteryCosmetic;

  /// No description provided for @economyNewBadge.
  ///
  /// In en, this message translates to:
  /// **'New badge'**
  String get economyNewBadge;

  /// No description provided for @economyNewCosmetic.
  ///
  /// In en, this message translates to:
  /// **'New {kind}: {name}'**
  String economyNewCosmetic(String kind, String name);

  /// No description provided for @economyNewUnknownCosmetic.
  ///
  /// In en, this message translates to:
  /// **'New cosmetic'**
  String get economyNewUnknownCosmetic;

  /// No description provided for @economyNextDropMonday.
  ///
  /// In en, this message translates to:
  /// **'The next Drop lands Monday.'**
  String get economyNextDropMonday;

  /// No description provided for @economyNextReward.
  ///
  /// In en, this message translates to:
  /// **'Next reward: {reward}'**
  String economyNextReward(String reward);

  /// No description provided for @economyNice.
  ///
  /// In en, this message translates to:
  /// **'Nice'**
  String get economyNice;

  /// No description provided for @economyNoDropNow.
  ///
  /// In en, this message translates to:
  /// **'No Drop right now'**
  String get economyNoDropNow;

  /// No description provided for @economyNoSpinsLeft.
  ///
  /// In en, this message translates to:
  /// **'No spins left today.'**
  String get economyNoSpinsLeft;

  /// No description provided for @economyNotEnoughCoins.
  ///
  /// In en, this message translates to:
  /// **'Not enough coins'**
  String get economyNotEnoughCoins;

  /// No description provided for @economyNotNow.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get economyNotNow;

  /// No description provided for @economyOddsTierSemantics.
  ///
  /// In en, this message translates to:
  /// **'{tier}, {odds}'**
  String economyOddsTierSemantics(String tier, String odds);

  /// No description provided for @economyOddsTitle.
  ///
  /// In en, this message translates to:
  /// **'The odds'**
  String get economyOddsTitle;

  /// No description provided for @economyOnceADay.
  ///
  /// In en, this message translates to:
  /// **'Once a day'**
  String get economyOnceADay;

  /// No description provided for @economyOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get economyOpen;

  /// No description provided for @economyOpenChestCost.
  ///
  /// In en, this message translates to:
  /// **'Open the chest, {price} coins'**
  String economyOpenChestCost(int price);

  /// No description provided for @economyOpenChestFree.
  ///
  /// In en, this message translates to:
  /// **'Open the chest, free'**
  String get economyOpenChestFree;

  /// No description provided for @economyOpenChestLoading.
  ///
  /// In en, this message translates to:
  /// **'Open the chest. Loading'**
  String get economyOpenChestLoading;

  /// No description provided for @economyOpenDaily.
  ///
  /// In en, this message translates to:
  /// **'Open Prism every day.'**
  String get economyOpenDaily;

  /// No description provided for @economyOpenDailyPro.
  ///
  /// In en, this message translates to:
  /// **'Open Prism every day. Pro earns x{multiplier}.'**
  String economyOpenDailyPro(String multiplier);

  /// No description provided for @economyOpenFree.
  ///
  /// In en, this message translates to:
  /// **'Open free'**
  String get economyOpenFree;

  /// No description provided for @economyOpenShop.
  ///
  /// In en, this message translates to:
  /// **'Open Shop'**
  String get economyOpenShop;

  /// No description provided for @economyOpening.
  ///
  /// In en, this message translates to:
  /// **'Opening'**
  String get economyOpening;

  /// No description provided for @economyOwned.
  ///
  /// In en, this message translates to:
  /// **'Owned'**
  String get economyOwned;

  /// No description provided for @economyPremiumCollection.
  ///
  /// In en, this message translates to:
  /// **'Premium collection'**
  String get economyPremiumCollection;

  /// No description provided for @economyPriceCoins.
  ///
  /// In en, this message translates to:
  /// **'{amount} coins'**
  String economyPriceCoins(int amount);

  /// No description provided for @economyPriceCoinsForHours.
  ///
  /// In en, this message translates to:
  /// **'{amount} coins for {hours} hours'**
  String economyPriceCoinsForHours(int amount, int hours);

  /// No description provided for @economyPriceCoinsPerWall.
  ///
  /// In en, this message translates to:
  /// **'{amount} a wall'**
  String economyPriceCoinsPerWall(int amount);

  /// No description provided for @economyPriceCoinsPerWallSemantics.
  ///
  /// In en, this message translates to:
  /// **'{amount} coins a wall'**
  String economyPriceCoinsPerWallSemantics(int amount);

  /// No description provided for @economyPriceCoinsWithNote.
  ///
  /// In en, this message translates to:
  /// **'{amount} coins{hasNote, select, true{, {note}} other{}}'**
  String economyPriceCoinsWithNote(int amount, String note, String hasNote);

  /// No description provided for @economyPriceForHours.
  ///
  /// In en, this message translates to:
  /// **'{amount} for {hours} h'**
  String economyPriceForHours(int amount, int hours);

  /// No description provided for @economyPriceFrom.
  ///
  /// In en, this message translates to:
  /// **'from {amount}'**
  String economyPriceFrom(int amount);

  /// No description provided for @economyPriceFromCoins.
  ///
  /// In en, this message translates to:
  /// **'from {amount} coins'**
  String economyPriceFromCoins(int amount);

  /// No description provided for @economyPrizeWheel.
  ///
  /// In en, this message translates to:
  /// **'Prize wheel'**
  String get economyPrizeWheel;

  /// No description provided for @economyPro.
  ///
  /// In en, this message translates to:
  /// **'Pro'**
  String get economyPro;

  /// No description provided for @economyProDailyFreeSpin.
  ///
  /// In en, this message translates to:
  /// **'Pro members get a free spin every day'**
  String get economyProDailyFreeSpin;

  /// No description provided for @economyProDownloadsFilters.
  ///
  /// In en, this message translates to:
  /// **'With Pro, downloads and filters are free.'**
  String get economyProDownloadsFilters;

  /// No description provided for @economyProPrice.
  ///
  /// In en, this message translates to:
  /// **'Pro price'**
  String get economyProPrice;

  /// No description provided for @economyProWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Pro wallpaper'**
  String get economyProWallpaper;

  /// No description provided for @economyQuestBrowse10.
  ///
  /// In en, this message translates to:
  /// **'Look at 10 walls'**
  String get economyQuestBrowse10;

  /// No description provided for @economyQuestColourSearch.
  ///
  /// In en, this message translates to:
  /// **'Search by colour'**
  String get economyQuestColourSearch;

  /// No description provided for @economyQuestDoneMessage.
  ///
  /// In en, this message translates to:
  /// **'{coins, plural, =0{{xp, plural, =0{Quest done} other{Quest done: +{xp} XP}}} one{Quest done: +1 coin{xp, plural, =0{} other{ · +{xp} XP}}} other{Quest done: +{coins} coins{xp, plural, =0{} other{ · +{xp} XP}}}}'**
  String economyQuestDoneMessage(int coins, int xp);

  /// No description provided for @economyQuestDownload2.
  ///
  /// In en, this message translates to:
  /// **'Download 2 walls'**
  String get economyQuestDownload2;

  /// No description provided for @economyQuestFav3.
  ///
  /// In en, this message translates to:
  /// **'Favourite 3 walls'**
  String get economyQuestFav3;

  /// No description provided for @economyQuestNewIn.
  ///
  /// In en, this message translates to:
  /// **'New in {time}'**
  String economyQuestNewIn(String time);

  /// No description provided for @economyQuestProSpin.
  ///
  /// In en, this message translates to:
  /// **'Take your free spin'**
  String get economyQuestProSpin;

  /// No description provided for @economyQuestSetWall.
  ///
  /// In en, this message translates to:
  /// **'Set or save a wallpaper'**
  String get economyQuestSetWall;

  /// No description provided for @economyQuestShareWall.
  ///
  /// In en, this message translates to:
  /// **'Share a wallpaper'**
  String get economyQuestShareWall;

  /// No description provided for @economyQuestTileSemantics.
  ///
  /// In en, this message translates to:
  /// **'{title}, {isDone, select, true{done} other{{progress} of {target}}}{hasCoins, select, true{. Earns {coins, plural, one{1 coin} other{{coins} coins}}} other{}}{hasXp, select, true{. Earns {xp} XP} other{}}{isWeekly, select, true{. Weekly quest{hasEnds, select, true{, ends in {endsIn}} other{}}} other{}}'**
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
  );

  /// No description provided for @economyQuestTrending.
  ///
  /// In en, this message translates to:
  /// **'See what\'s trending'**
  String get economyQuestTrending;

  /// No description provided for @economyQuestUnknown.
  ///
  /// In en, this message translates to:
  /// **'Complete a quest'**
  String get economyQuestUnknown;

  /// No description provided for @economyQuestWatchAd.
  ///
  /// In en, this message translates to:
  /// **'Watch a video'**
  String get economyQuestWatchAd;

  /// No description provided for @economyQuestWeeklySet5.
  ///
  /// In en, this message translates to:
  /// **'Save or set 5 walls'**
  String get economyQuestWeeklySet5;

  /// No description provided for @economyQuestWotd.
  ///
  /// In en, this message translates to:
  /// **'Open today\'s Wall of the Day'**
  String get economyQuestWotd;

  /// No description provided for @economyRankBronze.
  ///
  /// In en, this message translates to:
  /// **'Bronze'**
  String get economyRankBronze;

  /// No description provided for @economyRankGold.
  ///
  /// In en, this message translates to:
  /// **'Gold'**
  String get economyRankGold;

  /// No description provided for @economyRankGrowsWithXp.
  ///
  /// In en, this message translates to:
  /// **'Your rank grows with lifetime XP.'**
  String get economyRankGrowsWithXp;

  /// No description provided for @economyRankInfoSemantics.
  ///
  /// In en, this message translates to:
  /// **'{rank} rank. How XP and rank rewards work'**
  String economyRankInfoSemantics(String rank);

  /// No description provided for @economyRankPrism.
  ///
  /// In en, this message translates to:
  /// **'Prism'**
  String get economyRankPrism;

  /// No description provided for @economyRankProgressSemantics.
  ///
  /// In en, this message translates to:
  /// **'{rank} rank progress'**
  String economyRankProgressSemantics(String rank);

  /// No description provided for @economyRankRewardAtRank.
  ///
  /// In en, this message translates to:
  /// **'Yours automatically at {rank} · {xp} XP'**
  String economyRankRewardAtRank(String rank, String xp);

  /// No description provided for @economyRankRewardMilestone.
  ///
  /// In en, this message translates to:
  /// **'{rank} · {xp} XP\n{reward}'**
  String economyRankRewardMilestone(String rank, String xp, String reward);

  /// No description provided for @economyRankRewardSyncing.
  ///
  /// In en, this message translates to:
  /// **'Syncing to your inventory. It is yours to keep.'**
  String get economyRankRewardSyncing;

  /// No description provided for @economyRankRewardsHelp.
  ///
  /// In en, this message translates to:
  /// **'How XP and rank rewards work'**
  String get economyRankRewardsHelp;

  /// No description provided for @economyRankSilver.
  ///
  /// In en, this message translates to:
  /// **'Silver'**
  String get economyRankSilver;

  /// No description provided for @economyRankTag.
  ///
  /// In en, this message translates to:
  /// **'{rank} rank'**
  String economyRankTag(String rank);

  /// No description provided for @economyRankUnknown.
  ///
  /// In en, this message translates to:
  /// **'Rank'**
  String get economyRankUnknown;

  /// No description provided for @economyReferralBothGet.
  ///
  /// In en, this message translates to:
  /// **'You both get {coins, plural, one{1 coin} other{{coins} coins}}'**
  String economyReferralBothGet(int coins);

  /// No description provided for @economyRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get economyRestore;

  /// No description provided for @economyRestoreStreak.
  ///
  /// In en, this message translates to:
  /// **'Restore your {days}-day streak · {coins} coins'**
  String economyRestoreStreak(int days, int coins);

  /// No description provided for @economyRewardEarned.
  ///
  /// In en, this message translates to:
  /// **'{reward} earned'**
  String economyRewardEarned(String reward);

  /// No description provided for @economyRewardsTitle.
  ///
  /// In en, this message translates to:
  /// **'Rewards'**
  String get economyRewardsTitle;

  /// No description provided for @economySameActivitySameXp.
  ///
  /// In en, this message translates to:
  /// **'The same activity earns the same XP'**
  String get economySameActivitySameXp;

  /// No description provided for @economySameActivityXpDetails.
  ///
  /// In en, this message translates to:
  /// **'Ads, Pro spins, Pro daily bonuses, referrals and refunds earn no XP. Pro and coin multipliers do not increase XP. Coin rewards stay separate.'**
  String get economySameActivityXpDetails;

  /// No description provided for @economySeeAll.
  ///
  /// In en, this message translates to:
  /// **'See all'**
  String get economySeeAll;

  /// No description provided for @economySeeBadges.
  ///
  /// In en, this message translates to:
  /// **'See badges'**
  String get economySeeBadges;

  /// No description provided for @economySeeItInShop.
  ///
  /// In en, this message translates to:
  /// **'See it in the Shop'**
  String get economySeeItInShop;

  /// No description provided for @economySeeOdds.
  ///
  /// In en, this message translates to:
  /// **'See the odds'**
  String get economySeeOdds;

  /// No description provided for @economySeePro.
  ///
  /// In en, this message translates to:
  /// **'See Pro'**
  String get economySeePro;

  /// No description provided for @economySeeRewards.
  ///
  /// In en, this message translates to:
  /// **'See rewards'**
  String get economySeeRewards;

  /// No description provided for @economyShareWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Share a wallpaper'**
  String get economyShareWallpaper;

  /// No description provided for @economyShopAlreadyOwned.
  ///
  /// In en, this message translates to:
  /// **'You already own this'**
  String get economyShopAlreadyOwned;

  /// No description provided for @economyShopAurora.
  ///
  /// In en, this message translates to:
  /// **'Aurora'**
  String get economyShopAurora;

  /// No description provided for @economyShopBuyFor.
  ///
  /// In en, this message translates to:
  /// **'Buy for {price}'**
  String economyShopBuyFor(int price);

  /// No description provided for @economyShopChangeIconFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not change the icon'**
  String get economyShopChangeIconFailed;

  /// No description provided for @economyShopCoinsShort.
  ///
  /// In en, this message translates to:
  /// **'You need {count} more coins.'**
  String economyShopCoinsShort(int count);

  /// No description provided for @economyShopCottonBlue.
  ///
  /// In en, this message translates to:
  /// **'Cotton Blue'**
  String get economyShopCottonBlue;

  /// No description provided for @economyShopDeepOcean.
  ///
  /// In en, this message translates to:
  /// **'Deep Ocean'**
  String get economyShopDeepOcean;

  /// No description provided for @economyShopDefaultIcon.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get economyShopDefaultIcon;

  /// No description provided for @economyShopEarnXp.
  ///
  /// In en, this message translates to:
  /// **'Earn XP'**
  String get economyShopEarnXp;

  /// No description provided for @economyShopEarnedAtLifetimeXp.
  ///
  /// In en, this message translates to:
  /// **'Earned at {rank} rank with lifetime XP.'**
  String economyShopEarnedAtLifetimeXp(String rank);

  /// No description provided for @economyShopEmber.
  ///
  /// In en, this message translates to:
  /// **'Ember'**
  String get economyShopEmber;

  /// No description provided for @economyShopEquip.
  ///
  /// In en, this message translates to:
  /// **'Equip'**
  String get economyShopEquip;

  /// No description provided for @economyShopEquipFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not change this. Try again.'**
  String get economyShopEquipFailed;

  /// No description provided for @economyShopEquipped.
  ///
  /// In en, this message translates to:
  /// **'{name} equipped'**
  String economyShopEquipped(String name);

  /// No description provided for @economyShopFounders.
  ///
  /// In en, this message translates to:
  /// **'Founders'**
  String get economyShopFounders;

  /// No description provided for @economyShopFrames.
  ///
  /// In en, this message translates to:
  /// **'Frames'**
  String get economyShopFrames;

  /// No description provided for @economyShopGlass.
  ///
  /// In en, this message translates to:
  /// **'Glass'**
  String get economyShopGlass;

  /// No description provided for @economyShopGlowPreviewName.
  ///
  /// In en, this message translates to:
  /// **'Glint'**
  String get economyShopGlowPreviewName;

  /// No description provided for @economyShopGlows.
  ///
  /// In en, this message translates to:
  /// **'Glows'**
  String get economyShopGlows;

  /// No description provided for @economyShopGold.
  ///
  /// In en, this message translates to:
  /// **'Gold'**
  String get economyShopGold;

  /// No description provided for @economyShopIconEnabled.
  ///
  /// In en, this message translates to:
  /// **'{name} icon is on'**
  String economyShopIconEnabled(String name);

  /// No description provided for @economyShopIcons.
  ///
  /// In en, this message translates to:
  /// **'Icons'**
  String get economyShopIcons;

  /// No description provided for @economyShopItemSemantics.
  ///
  /// In en, this message translates to:
  /// **'{name}, {status}'**
  String economyShopItemSemantics(String name, String status);

  /// No description provided for @economyShopJungle.
  ///
  /// In en, this message translates to:
  /// **'Jungle'**
  String get economyShopJungle;

  /// No description provided for @economyShopMono.
  ///
  /// In en, this message translates to:
  /// **'Mono'**
  String get economyShopMono;

  /// No description provided for @economyShopNeedMoreCoins.
  ///
  /// In en, this message translates to:
  /// **'You need more coins for this'**
  String get economyShopNeedMoreCoins;

  /// No description provided for @economyShopNoir.
  ///
  /// In en, this message translates to:
  /// **'Noir'**
  String get economyShopNoir;

  /// No description provided for @economyShopOcean.
  ///
  /// In en, this message translates to:
  /// **'Ocean'**
  String get economyShopOcean;

  /// No description provided for @economyShopOlive.
  ///
  /// In en, this message translates to:
  /// **'Olive'**
  String get economyShopOlive;

  /// No description provided for @economyShopPepper.
  ///
  /// In en, this message translates to:
  /// **'Pepper'**
  String get economyShopPepper;

  /// No description provided for @economyShopPrism.
  ///
  /// In en, this message translates to:
  /// **'Prism'**
  String get economyShopPrism;

  /// No description provided for @economyShopProOnly.
  ///
  /// In en, this message translates to:
  /// **'This item is for Pro members'**
  String get economyShopProOnly;

  /// No description provided for @economyShopPurchaseFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not buy this. Try again.'**
  String get economyShopPurchaseFailed;

  /// No description provided for @economyShopPurchased.
  ///
  /// In en, this message translates to:
  /// **'{name} is yours'**
  String economyShopPurchased(String name);

  /// No description provided for @economyShopRankLocked.
  ///
  /// In en, this message translates to:
  /// **'Reach {rank} rank to unlock this'**
  String economyShopRankLocked(String rank);

  /// No description provided for @economyShopRankReachedSyncing.
  ///
  /// In en, this message translates to:
  /// **'Rank reached. Your reward is syncing.'**
  String get economyShopRankReachedSyncing;

  /// No description provided for @economyShopRankRewardSynced.
  ///
  /// In en, this message translates to:
  /// **'{name} rank reward synced'**
  String economyShopRankRewardSynced(String name);

  /// No description provided for @economyShopReachRankToBuy.
  ///
  /// In en, this message translates to:
  /// **'Reach {rank} rank to buy this.'**
  String economyShopReachRankToBuy(String rank);

  /// No description provided for @economyShopRing.
  ///
  /// In en, this message translates to:
  /// **'Ring'**
  String get economyShopRing;

  /// No description provided for @economyShopRose.
  ///
  /// In en, this message translates to:
  /// **'Rose'**
  String get economyShopRose;

  /// No description provided for @economyShopSaleUntil.
  ///
  /// In en, this message translates to:
  /// **'Limited. On sale until {date}.'**
  String economyShopSaleUntil(String date);

  /// No description provided for @economyShopSky.
  ///
  /// In en, this message translates to:
  /// **'Sky'**
  String get economyShopSky;

  /// No description provided for @economyShopSoldOut.
  ///
  /// In en, this message translates to:
  /// **'This limited item is sold out'**
  String get economyShopSoldOut;

  /// No description provided for @economyShopSteel.
  ///
  /// In en, this message translates to:
  /// **'Steel'**
  String get economyShopSteel;

  /// No description provided for @economyShopSunset.
  ///
  /// In en, this message translates to:
  /// **'Sunset'**
  String get economyShopSunset;

  /// No description provided for @economyShopSyncReward.
  ///
  /// In en, this message translates to:
  /// **'Sync reward'**
  String get economyShopSyncReward;

  /// No description provided for @economyShopThemes.
  ///
  /// In en, this message translates to:
  /// **'Themes'**
  String get economyShopThemes;

  /// No description provided for @economyShopTitle.
  ///
  /// In en, this message translates to:
  /// **'Shop'**
  String get economyShopTitle;

  /// No description provided for @economyShopUnequip.
  ///
  /// In en, this message translates to:
  /// **'Unequip'**
  String get economyShopUnequip;

  /// No description provided for @economyShopUnequipped.
  ///
  /// In en, this message translates to:
  /// **'{name} removed'**
  String economyShopUnequipped(String name);

  /// No description provided for @economyShopUseIcon.
  ///
  /// In en, this message translates to:
  /// **'Use icon'**
  String get economyShopUseIcon;

  /// No description provided for @economyShopUseTheme.
  ///
  /// In en, this message translates to:
  /// **'Use theme'**
  String get economyShopUseTheme;

  /// No description provided for @economyShopWearingNeedsPro.
  ///
  /// In en, this message translates to:
  /// **'Wearing this needs Pro.'**
  String get economyShopWearingNeedsPro;

  /// No description provided for @economyShowMore.
  ///
  /// In en, this message translates to:
  /// **'Show more'**
  String get economyShowMore;

  /// No description provided for @economySignIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get economySignIn;

  /// No description provided for @economySoldOut.
  ///
  /// In en, this message translates to:
  /// **'Sold out'**
  String get economySoldOut;

  /// No description provided for @economySoon.
  ///
  /// In en, this message translates to:
  /// **'soon'**
  String get economySoon;

  /// No description provided for @economySpendItemSemantics.
  ///
  /// In en, this message translates to:
  /// **'{label}, {price}'**
  String economySpendItemSemantics(String label, String price);

  /// No description provided for @economySpin.
  ///
  /// In en, this message translates to:
  /// **'SPIN'**
  String get economySpin;

  /// No description provided for @economySpinAgain.
  ///
  /// In en, this message translates to:
  /// **'Spin again'**
  String get economySpinAgain;

  /// No description provided for @economySpinAgainFree.
  ///
  /// In en, this message translates to:
  /// **'Spin again, free spin'**
  String get economySpinAgainFree;

  /// No description provided for @economySpinAgainPrice.
  ///
  /// In en, this message translates to:
  /// **'Spin again, {price} coins'**
  String economySpinAgainPrice(int price);

  /// No description provided for @economySpinCardCaption.
  ///
  /// In en, this message translates to:
  /// **'{price} coins a spin. Win up to {maximum} coins or a cosmetic'**
  String economySpinCardCaption(int price, int maximum);

  /// No description provided for @economySpinCosts.
  ///
  /// In en, this message translates to:
  /// **'A spin costs {price} coins'**
  String economySpinCosts(int price);

  /// No description provided for @economySpinFree.
  ///
  /// In en, this message translates to:
  /// **'Spin, free spin'**
  String get economySpinFree;

  /// No description provided for @economySpinPrice.
  ///
  /// In en, this message translates to:
  /// **'Spin, {price} coins'**
  String economySpinPrice(int price);

  /// No description provided for @economySpinPriceChanged.
  ///
  /// In en, this message translates to:
  /// **'The price changed. Check it and spin again.'**
  String get economySpinPriceChanged;

  /// No description provided for @economySpinShortBalanceMessage.
  ///
  /// In en, this message translates to:
  /// **'A spin costs {price} coins. You have {balance}. Watch a video to earn more.'**
  String economySpinShortBalanceMessage(int price, int balance);

  /// No description provided for @economySpinTheWheel.
  ///
  /// In en, this message translates to:
  /// **'Spin the wheel'**
  String get economySpinTheWheel;

  /// No description provided for @economySpinWheelCardSemantics.
  ///
  /// In en, this message translates to:
  /// **'Spin the wheel. {caption}'**
  String economySpinWheelCardSemantics(String caption);

  /// No description provided for @economySpinning.
  ///
  /// In en, this message translates to:
  /// **'Spinning'**
  String get economySpinning;

  /// No description provided for @economySpinsLeftToday.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 spin} other{{count} spins}} left today.'**
  String economySpinsLeftToday(int count);

  /// No description provided for @economyStreak.
  ///
  /// In en, this message translates to:
  /// **'STREAK'**
  String get economyStreak;

  /// No description provided for @economyStreakChestReward.
  ///
  /// In en, this message translates to:
  /// **'+{coins} Day 7 chest'**
  String economyStreakChestReward(int coins);

  /// No description provided for @economyStreakCollection.
  ///
  /// In en, this message translates to:
  /// **'Streak collection'**
  String get economyStreakCollection;

  /// No description provided for @economyStreakCollectionDescription.
  ///
  /// In en, this message translates to:
  /// **'Unlock wallpapers by keeping your streak or using coins.'**
  String get economyStreakCollectionDescription;

  /// No description provided for @economyStreakCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 day streak} other{{count} days streak}}'**
  String economyStreakCount(int count);

  /// No description provided for @economyStreakCycleSemantics.
  ///
  /// In en, this message translates to:
  /// **'Day {day}{showReward, select, true{, plus {reward} coins} other{}}{state, select, done{, done} today{, today} other{}}'**
  String economyStreakCycleSemantics(int day, String showReward, int reward, String state);

  /// No description provided for @economyStreakDailyReward.
  ///
  /// In en, this message translates to:
  /// **'+{coins} today'**
  String economyStreakDailyReward(int coins);

  /// No description provided for @economyStreakDayNumber.
  ///
  /// In en, this message translates to:
  /// **'Day {day} of your streak'**
  String economyStreakDayNumber(int day);

  /// No description provided for @economyStreakFreeze.
  ///
  /// In en, this message translates to:
  /// **'Streak freeze'**
  String get economyStreakFreeze;

  /// No description provided for @economyStreakFreezeSaved.
  ///
  /// In en, this message translates to:
  /// **'A freeze saved your {days}-day streak'**
  String economyStreakFreezeSaved(int days);

  /// No description provided for @economyStreakFreezesLeft.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 freeze left} other{{count} freezes left}}'**
  String economyStreakFreezesLeft(int count);

  /// No description provided for @economyStreakProReward.
  ///
  /// In en, this message translates to:
  /// **'+{coins} x{multiplier} Pro'**
  String economyStreakProReward(int coins, String multiplier);

  /// No description provided for @economyStreakRescueCooldown.
  ///
  /// In en, this message translates to:
  /// **'You can restore one streak every 30 days.'**
  String get economyStreakRescueCooldown;

  /// No description provided for @economyStreakRescueExpired.
  ///
  /// In en, this message translates to:
  /// **'The 48 hours to restore this streak are over.'**
  String get economyStreakRescueExpired;

  /// No description provided for @economyStreakRescueFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t restore your streak. Try again.'**
  String get economyStreakRescueFailed;

  /// No description provided for @economyStreakRescueUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This streak can\'t be restored now.'**
  String get economyStreakRescueUnavailable;

  /// No description provided for @economyStreakReset.
  ///
  /// In en, this message translates to:
  /// **'Your streak reset'**
  String get economyStreakReset;

  /// No description provided for @economyStreakResetMessage.
  ///
  /// In en, this message translates to:
  /// **'You were on {days} days. Start again today, +{coins} coins.'**
  String economyStreakResetMessage(int days, int coins);

  /// No description provided for @economyStreakRestoreShort.
  ///
  /// In en, this message translates to:
  /// **'You have {balance}. You need {cost}.'**
  String economyStreakRestoreShort(int balance, int cost);

  /// No description provided for @economyStreakRestored.
  ///
  /// In en, this message translates to:
  /// **'Your streak is back'**
  String get economyStreakRestored;

  /// No description provided for @economyStreakRestoredCount.
  ///
  /// In en, this message translates to:
  /// **'You are on {count} days again.'**
  String economyStreakRestoredCount(int count);

  /// No description provided for @economyToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get economyToday;

  /// No description provided for @economyUnknownCosmetic.
  ///
  /// In en, this message translates to:
  /// **'Cosmetic'**
  String get economyUnknownCosmetic;

  /// No description provided for @economyUntil.
  ///
  /// In en, this message translates to:
  /// **'Until {date}'**
  String economyUntil(String date);

  /// No description provided for @economyUpToCoins.
  ///
  /// In en, this message translates to:
  /// **'Up to +{count}'**
  String economyUpToCoins(int count);

  /// No description provided for @economyUpgradeToPro.
  ///
  /// In en, this message translates to:
  /// **'Upgrade to Pro'**
  String get economyUpgradeToPro;

  /// No description provided for @economyUseReward.
  ///
  /// In en, this message translates to:
  /// **'Use {reward}'**
  String economyUseReward(String reward);

  /// No description provided for @economyUseYourCoins.
  ///
  /// In en, this message translates to:
  /// **'Use your coins'**
  String get economyUseYourCoins;

  /// No description provided for @economyWatchAd.
  ///
  /// In en, this message translates to:
  /// **'Watch ad'**
  String get economyWatchAd;

  /// No description provided for @economyWatchVideo.
  ///
  /// In en, this message translates to:
  /// **'Watch a video'**
  String get economyWatchVideo;

  /// No description provided for @economyWatchVideoRewardAdsLeft.
  ///
  /// In en, this message translates to:
  /// **'Watch a video · {count, plural, one{1 ad} other{{count} ads}} left today'**
  String economyWatchVideoRewardAdsLeft(int count);

  /// No description provided for @economyWatchVideoRewardCoins.
  ///
  /// In en, this message translates to:
  /// **'Watch a video (+{coins})'**
  String economyWatchVideoRewardCoins(int coins);

  /// No description provided for @economyWeekComplete.
  ///
  /// In en, this message translates to:
  /// **'Week complete!'**
  String get economyWeekComplete;

  /// No description provided for @economyWeekly.
  ///
  /// In en, this message translates to:
  /// **'Weekly'**
  String get economyWeekly;

  /// No description provided for @economyWeeklyDraw.
  ///
  /// In en, this message translates to:
  /// **'Weekly draw'**
  String get economyWeeklyDraw;

  /// No description provided for @economyWeeklyDrop.
  ///
  /// In en, this message translates to:
  /// **'Weekly Drop'**
  String get economyWeeklyDrop;

  /// No description provided for @economyWeeklyEndsIn.
  ///
  /// In en, this message translates to:
  /// **'Weekly · {time}'**
  String economyWeeklyEndsIn(String time);

  /// No description provided for @economyWeeklyXpFriendsEveryone.
  ///
  /// In en, this message translates to:
  /// **'Weekly XP, friends and everyone'**
  String get economyWeeklyXpFriendsEveryone;

  /// No description provided for @economyWonCoins.
  ///
  /// In en, this message translates to:
  /// **'You won {coins, plural, one{1 coin} other{{coins} coins}}'**
  String economyWonCoins(int coins);

  /// No description provided for @economyWonCosmetic.
  ///
  /// In en, this message translates to:
  /// **'You won a new {kind}: {name}'**
  String economyWonCosmetic(String kind, String name);

  /// No description provided for @economyWonUnknownCosmetic.
  ///
  /// In en, this message translates to:
  /// **'You won a cosmetic'**
  String get economyWonUnknownCosmetic;

  /// No description provided for @economyWonXp.
  ///
  /// In en, this message translates to:
  /// **'You won {xp} XP'**
  String economyWonXp(int xp);

  /// No description provided for @economyXp.
  ///
  /// In en, this message translates to:
  /// **'{count} XP'**
  String economyXp(int count);

  /// No description provided for @economyXpActivityDetails.
  ///
  /// In en, this message translates to:
  /// **'Daily streaks earn {dailyStreak} XP, plus {streakWeek} XP for completing a seven-day cycle. Quest chests earn {questChest} XP. Your first valid upload earns {upload} XP; profile completion earns {profile} XP. Daily quests award {dailyQuest} XP each; the weekly quest awards {weeklyQuest} XP. Some badges and creator milestones also earn XP.'**
  String economyXpActivityDetails(
    int dailyStreak,
    int streakWeek,
    int questChest,
    int upload,
    int profile,
    int dailyQuest,
    int weeklyQuest,
  );

  /// No description provided for @economyXpAwarded.
  ///
  /// In en, this message translates to:
  /// **'+{xp} XP'**
  String economyXpAwarded(int xp);

  /// No description provided for @economyXpRanksRewards.
  ///
  /// In en, this message translates to:
  /// **'XP, ranks & rewards'**
  String get economyXpRanksRewards;

  /// No description provided for @economyXpToRank.
  ///
  /// In en, this message translates to:
  /// **'{xp} XP to {rank}'**
  String economyXpToRank(String xp, String rank);

  /// No description provided for @economyXpUnit.
  ///
  /// In en, this message translates to:
  /// **'XP'**
  String get economyXpUnit;

  /// No description provided for @economyYesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get economyYesterday;

  /// Leads the Rewards page. count is the coins still missing for one wallpaper.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 more coin to your next standard wallpaper} other{{count} more coins to your next standard wallpaper}}'**
  String economyGoalNextWallpaper(int count);

  /// Leads the Rewards page. count is how many wallpapers the balance pays for.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Enough for 1 standard wallpaper} other{Enough for {count} standard wallpapers}}'**
  String economyGoalCanAfford(int count);

  /// Leads the Rewards page while the user has free saves. price is what a wallpaper costs after them.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 free standard wallpaper left} other{{count} free standard wallpapers left}}. After that, each costs {price} coins.'**
  String economyGoalFreeSaves(int count, int price);

  /// Explains a balance below zero. It happens when a coin pack is refunded after its coins were spent. count is how far below zero.
  ///
  /// In en, this message translates to:
  /// **'A refund took back coins you had already spent. Get {count, plural, one{1 more coin} other{{count} more coins}} to be back at zero.'**
  String economyRefundDebt(int count);

  /// Under More on the Rewards page: what the closed section holds.
  ///
  /// In en, this message translates to:
  /// **'Streak, rank, badges and coin history'**
  String get economyMoreRewards;

  /// No description provided for @economyYouHaveCoins.
  ///
  /// In en, this message translates to:
  /// **'You have {count} coins'**
  String economyYouHaveCoins(int count);

  /// No description provided for @errorGeneric.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get errorGeneric;

  /// No description provided for @errorNetwork.
  ///
  /// In en, this message translates to:
  /// **'Check your connection and try again.'**
  String get errorNetwork;

  /// Live status announcement when the app regains network connectivity.
  ///
  /// In en, this message translates to:
  /// **'Back online'**
  String get navigationBackOnline;

  /// Live status announcement while the app has no network connection.
  ///
  /// In en, this message translates to:
  /// **'No internet connection'**
  String get navigationNoInternetConnection;

  /// Tooltip for the floating bottom bar control that scrolls content to the top.
  ///
  /// In en, this message translates to:
  /// **'Scroll to top'**
  String get navigationScrollToTop;

  /// No description provided for @notifActivateToCollapse.
  ///
  /// In en, this message translates to:
  /// **'Activate to collapse.'**
  String get notifActivateToCollapse;

  /// No description provided for @notifActivateToExpand.
  ///
  /// In en, this message translates to:
  /// **'Activate to expand.'**
  String get notifActivateToExpand;

  /// No description provided for @notifChannelDownloads.
  ///
  /// In en, this message translates to:
  /// **'Downloads'**
  String get notifChannelDownloads;

  /// No description provided for @notifChannelDownloadsDescription.
  ///
  /// In en, this message translates to:
  /// **'Get notifications for download progress of wallpapers.'**
  String get notifChannelDownloadsDescription;

  /// No description provided for @notifChannelDraw.
  ///
  /// In en, this message translates to:
  /// **'Prism Draw'**
  String get notifChannelDraw;

  /// No description provided for @notifChannelDrawDescription.
  ///
  /// In en, this message translates to:
  /// **'Draw results and prizes.'**
  String get notifChannelDrawDescription;

  /// No description provided for @notifChannelDrops.
  ///
  /// In en, this message translates to:
  /// **'Weekly Drops'**
  String get notifChannelDrops;

  /// No description provided for @notifChannelDropsDescription.
  ///
  /// In en, this message translates to:
  /// **'When a new Drop is live and before it ends.'**
  String get notifChannelDropsDescription;

  /// No description provided for @notifChannelFollowers.
  ///
  /// In en, this message translates to:
  /// **'Followers'**
  String get notifChannelFollowers;

  /// No description provided for @notifChannelFollowersDescription.
  ///
  /// In en, this message translates to:
  /// **'Get notifications for new followers.'**
  String get notifChannelFollowersDescription;

  /// No description provided for @notifChannelGifts.
  ///
  /// In en, this message translates to:
  /// **'Gifts'**
  String get notifChannelGifts;

  /// No description provided for @notifChannelGiftsDescription.
  ///
  /// In en, this message translates to:
  /// **'A friend sent you a Pro pass.'**
  String get notifChannelGiftsDescription;

  /// No description provided for @notifChannelGroup.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get notifChannelGroup;

  /// No description provided for @notifChannelGroupDescription.
  ///
  /// In en, this message translates to:
  /// **'All Prism Notifications'**
  String get notifChannelGroupDescription;

  /// No description provided for @notifChannelModeration.
  ///
  /// In en, this message translates to:
  /// **'Moderation'**
  String get notifChannelModeration;

  /// No description provided for @notifChannelModerationDescription.
  ///
  /// In en, this message translates to:
  /// **'Reports and review requests for Prism admins.'**
  String get notifChannelModerationDescription;

  /// No description provided for @notifChannelPosts.
  ///
  /// In en, this message translates to:
  /// **'Posts'**
  String get notifChannelPosts;

  /// No description provided for @notifChannelPostsDescription.
  ///
  /// In en, this message translates to:
  /// **'Get notifications for posts from artists you follow.'**
  String get notifChannelPostsDescription;

  /// No description provided for @notifChannelRecommendations.
  ///
  /// In en, this message translates to:
  /// **'Recommendations'**
  String get notifChannelRecommendations;

  /// No description provided for @notifChannelRecommendationsDescription.
  ///
  /// In en, this message translates to:
  /// **'Get notifications for recommendations from Prism.'**
  String get notifChannelRecommendationsDescription;

  /// No description provided for @notifChannelStreaks.
  ///
  /// In en, this message translates to:
  /// **'Streak reminders'**
  String get notifChannelStreaks;

  /// No description provided for @notifChannelStreaksDescription.
  ///
  /// In en, this message translates to:
  /// **'8 PM reminder to keep your login streak alive.'**
  String get notifChannelStreaksDescription;

  /// No description provided for @notifChannelWotd.
  ///
  /// In en, this message translates to:
  /// **'Wall of the Day'**
  String get notifChannelWotd;

  /// No description provided for @notifChannelWotdDescription.
  ///
  /// In en, this message translates to:
  /// **'Daily featured wallpaper notification at 9 AM.'**
  String get notifChannelWotdDescription;

  /// No description provided for @notifClearDeviceMessage.
  ///
  /// In en, this message translates to:
  /// **'This removes them from this device.'**
  String get notifClearDeviceMessage;

  /// No description provided for @notifClearInbox.
  ///
  /// In en, this message translates to:
  /// **'Clear inbox'**
  String get notifClearInbox;

  /// No description provided for @notifClearInboxAction.
  ///
  /// In en, this message translates to:
  /// **'Clear inbox'**
  String get notifClearInboxAction;

  /// No description provided for @notifClearManyTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear {count} notifications?'**
  String notifClearManyTitle(int count);

  /// No description provided for @notifClearOneTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear this notification?'**
  String get notifClearOneTitle;

  /// No description provided for @notifCollapsed.
  ///
  /// In en, this message translates to:
  /// **'Collapsed'**
  String get notifCollapsed;

  /// No description provided for @notifDownloadedTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 wall downloaded.} other{{count} walls downloaded.}}'**
  String notifDownloadedTitle(int count);

  /// No description provided for @notifDownloadingWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Downloading wallpaper'**
  String get notifDownloadingWallpaper;

  /// No description provided for @notifEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'New followers, approvals and the Wall of the Day show up here.'**
  String get notifEmptyBody;

  /// No description provided for @notifEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No notifications'**
  String get notifEmptyTitle;

  /// No description provided for @notifExpanded.
  ///
  /// In en, this message translates to:
  /// **'Expanded'**
  String get notifExpanded;

  /// No description provided for @notifGenericTitle.
  ///
  /// In en, this message translates to:
  /// **'Notification'**
  String get notifGenericTitle;

  /// No description provided for @notifGroupApprovals.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{approval} other{approvals}}'**
  String notifGroupApprovals(int count);

  /// No description provided for @notifGroupCountAction.
  ///
  /// In en, this message translates to:
  /// **'{count} {label} · {action}'**
  String notifGroupCountAction(int count, String label, String action);

  /// No description provided for @notifGroupCreatorSummary.
  ///
  /// In en, this message translates to:
  /// **'From {name} and {otherCount, plural, one{1 other creator.} other{{otherCount} other creators.}}'**
  String notifGroupCreatorSummary(String name, int otherCount);

  /// No description provided for @notifGroupDailyPicks.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{daily pick} other{daily picks}}'**
  String notifGroupDailyPicks(int count);

  /// No description provided for @notifGroupDayRows.
  ///
  /// In en, this message translates to:
  /// **'Each row is a different day; times are on the right.'**
  String get notifGroupDayRows;

  /// No description provided for @notifGroupFollowerSummary.
  ///
  /// In en, this message translates to:
  /// **'{name} and {otherCount, plural, one{1 other followed you.} other{{otherCount} others followed you.}}'**
  String notifGroupFollowerSummary(String name, int otherCount);

  /// No description provided for @notifGroupFollowers.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{new follower} other{new followers}}'**
  String notifGroupFollowers(int count);

  /// No description provided for @notifGroupHide.
  ///
  /// In en, this message translates to:
  /// **'Hide'**
  String get notifGroupHide;

  /// No description provided for @notifGroupNotifications.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{notification} other{notifications}}'**
  String notifGroupNotifications(int count);

  /// No description provided for @notifGroupNotificationsRemoved.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 notification removed} other{{count} notifications removed}}'**
  String notifGroupNotificationsRemoved(int count);

  /// No description provided for @notifGroupSameMessage.
  ///
  /// In en, this message translates to:
  /// **'Same message sent {count} times. Compare timestamps to see when.'**
  String notifGroupSameMessage(int count);

  /// No description provided for @notifGroupSemantics.
  ///
  /// In en, this message translates to:
  /// **'{title}. {summary}. {expandedState}. {unreadStatus} {action}'**
  String notifGroupSemantics(String title, String summary, String expandedState, String unreadStatus, String action);

  /// No description provided for @notifGroupSeveralCreators.
  ///
  /// In en, this message translates to:
  /// **'Several creators. Expand to see each wall.'**
  String get notifGroupSeveralCreators;

  /// No description provided for @notifGroupShowAll.
  ///
  /// In en, this message translates to:
  /// **'Show all'**
  String get notifGroupShowAll;

  /// No description provided for @notifGroupSummaryCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 notification in this group.} other{{count} notifications in this group.}}'**
  String notifGroupSummaryCount(int count);

  /// No description provided for @notifGroupWallLive.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{wall went live} other{walls went live}}'**
  String notifGroupWallLive(int count);

  /// No description provided for @notifHasUnread.
  ///
  /// In en, this message translates to:
  /// **'Has unread.'**
  String get notifHasUnread;

  /// No description provided for @notifInboxCleared.
  ///
  /// In en, this message translates to:
  /// **'Inbox cleared'**
  String get notifInboxCleared;

  /// No description provided for @notifLoadErrorTitle.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t load your notifications'**
  String get notifLoadErrorTitle;

  /// No description provided for @notifMarkAllRead.
  ///
  /// In en, this message translates to:
  /// **'Mark all as read'**
  String get notifMarkAllRead;

  /// No description provided for @notifOfflineSaved.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load new notifications. What you see below is saved on this device.'**
  String get notifOfflineSaved;

  /// No description provided for @notifOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Open settings'**
  String get notifOpenSettings;

  /// No description provided for @notifPermissionOff.
  ///
  /// In en, this message translates to:
  /// **'Notifications are off. Turn them on in system settings first.'**
  String get notifPermissionOff;

  /// No description provided for @notifPermissionOffForApp.
  ///
  /// In en, this message translates to:
  /// **'Notifications are off for Prism.'**
  String get notifPermissionOffForApp;

  /// No description provided for @notifPreferences.
  ///
  /// In en, this message translates to:
  /// **'Notification preferences'**
  String get notifPreferences;

  /// No description provided for @notifPushDrawWinnerBody.
  ///
  /// In en, this message translates to:
  /// **'One month of Pro and the Prism frame are yours.'**
  String get notifPushDrawWinnerBody;

  /// No description provided for @notifPushDrawWinnerTitle.
  ///
  /// In en, this message translates to:
  /// **'You won the Prism Draw'**
  String get notifPushDrawWinnerTitle;

  /// No description provided for @notifPushDropLastCallBody.
  ///
  /// In en, this message translates to:
  /// **'{dropTitle} ends in {hours, plural, one{1 hour} other{{hours} hours}}. Then these walls are gone for a month.'**
  String notifPushDropLastCallBody(String dropTitle, int hours);

  /// No description provided for @notifPushDropLastCallTitle.
  ///
  /// In en, this message translates to:
  /// **'Last call on this week\'s Drop'**
  String get notifPushDropLastCallTitle;

  /// No description provided for @notifPushDropLiveBody.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 wall, this week only. Preview it before it is gone.} other{{count} walls, this week only. Preview them before they are gone.}}'**
  String notifPushDropLiveBody(int count);

  /// No description provided for @notifPushDropLiveTitle.
  ///
  /// In en, this message translates to:
  /// **'A new Drop is live'**
  String get notifPushDropLiveTitle;

  /// No description provided for @notifPushFollowDigestTitleOne.
  ///
  /// In en, this message translates to:
  /// **'{artistName} posted a new wall'**
  String notifPushFollowDigestTitleOne(String artistName);

  /// No description provided for @notifPushFollowDigestTitleSolo.
  ///
  /// In en, this message translates to:
  /// **'{artistName} posted {wallCount} new walls'**
  String notifPushFollowDigestTitleSolo(String artistName, int wallCount);

  /// No description provided for @notifPushFollowDigestTitlePair.
  ///
  /// In en, this message translates to:
  /// **'{artistName} and {secondArtistName} posted {wallCount} new walls'**
  String notifPushFollowDigestTitlePair(String artistName, String secondArtistName, int wallCount);

  /// No description provided for @notifPushFollowDigestTitleGroup.
  ///
  /// In en, this message translates to:
  /// **'{artistName} and {otherCount} others posted {wallCount} new walls'**
  String notifPushFollowDigestTitleGroup(String artistName, int otherCount, int wallCount);

  /// No description provided for @notifPushFollowDigestBodyUntitled.
  ///
  /// In en, this message translates to:
  /// **'Tap to see them all.'**
  String get notifPushFollowDigestBodyUntitled;

  /// No description provided for @notifPushGiftReceivedBody.
  ///
  /// In en, this message translates to:
  /// **'Premium collections and premium walls are open until tomorrow.'**
  String get notifPushGiftReceivedBody;

  /// No description provided for @notifPushGiftReceivedTitle.
  ///
  /// In en, this message translates to:
  /// **'{senderName} sent you a 24-hour Pro pass'**
  String notifPushGiftReceivedTitle(String senderName);

  /// No description provided for @notifPushNewContentReportBody.
  ///
  /// In en, this message translates to:
  /// **'{contentType} · {reason} · doc {targetId}'**
  String notifPushNewContentReportBody(String contentType, String reason, String targetId);

  /// No description provided for @notifPushNewContentReportTitle.
  ///
  /// In en, this message translates to:
  /// **'New content report'**
  String get notifPushNewContentReportTitle;

  /// No description provided for @notifPushNewFollowerBody.
  ///
  /// In en, this message translates to:
  /// **'{followerName} is now following you.'**
  String notifPushNewFollowerBody(String followerName);

  /// No description provided for @notifPushNewFollowerTitle.
  ///
  /// In en, this message translates to:
  /// **'You have a new follower! 🎉'**
  String get notifPushNewFollowerTitle;

  /// No description provided for @notifPushReportReviewBody.
  ///
  /// In en, this message translates to:
  /// **'{contentType} · {reason} · open for over 12 hours'**
  String notifPushReportReviewBody(String contentType, String reason);

  /// No description provided for @notifPushReportReviewTitle.
  ///
  /// In en, this message translates to:
  /// **'Report waiting for review'**
  String get notifPushReportReviewTitle;

  /// No description provided for @notifPushStreakReminderBody.
  ///
  /// In en, this message translates to:
  /// **'Open Prism now to keep your login streak alive 🔥'**
  String get notifPushStreakReminderBody;

  /// No description provided for @notifPushStreakReminderTitle.
  ///
  /// In en, this message translates to:
  /// **'Your streak is about to break!'**
  String get notifPushStreakReminderTitle;

  /// No description provided for @notifPushWallApprovedAdminBody.
  ///
  /// In en, this message translates to:
  /// **'\"{wallTitle}\" by {artistName} is now live.'**
  String notifPushWallApprovedAdminBody(String wallTitle, String artistName);

  /// No description provided for @notifPushWallApprovedAdminTitle.
  ///
  /// In en, this message translates to:
  /// **'Wall approved ✅'**
  String get notifPushWallApprovedAdminTitle;

  /// No description provided for @notifPushWallApprovedArtistBody.
  ///
  /// In en, this message translates to:
  /// **'\"{wallTitle}\" has been approved and is now visible to everyone.'**
  String notifPushWallApprovedArtistBody(String wallTitle);

  /// No description provided for @notifPushWallApprovedArtistBodyUntitled.
  ///
  /// In en, this message translates to:
  /// **'Your wallpaper has been approved and is now visible to everyone.'**
  String get notifPushWallApprovedArtistBodyUntitled;

  /// Push notification title when one scheduled wall goes live.
  ///
  /// In en, this message translates to:
  /// **'Your wall is live'**
  String get notifPushWallsReleasedArtistTitle;

  /// Push notification title when several scheduled walls go live together.
  ///
  /// In en, this message translates to:
  /// **'Your walls are live'**
  String get notifPushWallsReleasedArtistTitleMany;

  /// Push notification body for one released wall that has a title.
  ///
  /// In en, this message translates to:
  /// **'\"{wallTitle}\" is now public on Prism.'**
  String notifPushWallsReleasedArtistBody(String wallTitle);

  /// Push notification body for one released wall without a title.
  ///
  /// In en, this message translates to:
  /// **'Your wall is now public on Prism.'**
  String get notifPushWallsReleasedArtistBodyUntitled;

  /// Push notification body when several walls go live together.
  ///
  /// In en, this message translates to:
  /// **'{count} walls are now public on Prism.'**
  String notifPushWallsReleasedArtistBodyMany(int count);

  /// No description provided for @notifPushWallApprovedArtistTitle.
  ///
  /// In en, this message translates to:
  /// **'Your wallpaper is live! 🎉'**
  String get notifPushWallApprovedArtistTitle;

  /// Notification title when an admin approves the creator's desktop version.
  ///
  /// In en, this message translates to:
  /// **'Your desktop version is live'**
  String get notifPushDesktopVersionApprovedTitle;

  /// Notification body.
  ///
  /// In en, this message translates to:
  /// **'\"{wallTitle}\" now has a desktop version.'**
  String notifPushDesktopVersionApprovedBody(String wallTitle);

  /// Notification body when the wall has no title.
  ///
  /// In en, this message translates to:
  /// **'Your wallpaper now has a desktop version.'**
  String get notifPushDesktopVersionApprovedBodyUntitled;

  /// Notification title when an admin rejects a wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper rejected'**
  String get notifPushWallRejectedTitle;

  /// Notification body with the reason the admin wrote.
  ///
  /// In en, this message translates to:
  /// **'\"{wallTitle}\" was not approved. Reason: {reason}'**
  String notifPushWallRejectedBody(String wallTitle, String reason);

  /// Notification title when an admin takes back a rejection.
  ///
  /// In en, this message translates to:
  /// **'Your wallpaper is back'**
  String get notifPushWallRestoredTitle;

  /// Notification body after a taken-back rejection.
  ///
  /// In en, this message translates to:
  /// **'We took back our decision on \"{wallTitle}\". You do not need to do anything.'**
  String notifPushWallRestoredBody(String wallTitle);

  /// Notification body after a taken-back rejection, when the wall has no title.
  ///
  /// In en, this message translates to:
  /// **'We took back our decision on your wallpaper. You do not need to do anything.'**
  String get notifPushWallRestoredBodyUntitled;

  /// Notification title when moderation hides the user's comment.
  ///
  /// In en, this message translates to:
  /// **'Your comment was hidden'**
  String get notifPushCommentHiddenTitle;

  /// Notification body. It must not say who reported the comment.
  ///
  /// In en, this message translates to:
  /// **'Other people can no longer see your comment on \"{wallTitle}\".'**
  String notifPushCommentHiddenBody(String wallTitle);

  /// Notification body when the wall has no title.
  ///
  /// In en, this message translates to:
  /// **'Other people can no longer see your comment.'**
  String get notifPushCommentHiddenBodyUntitled;

  /// Notification title when an admin rejects the creator's desktop version.
  ///
  /// In en, this message translates to:
  /// **'Desktop version not approved'**
  String get notifPushDesktopVersionRejectedTitle;

  /// Notification body with the admin's reason.
  ///
  /// In en, this message translates to:
  /// **'Reason: {reason}'**
  String notifPushDesktopVersionRejectedBody(String reason);

  /// No description provided for @notifPushWallLiveFollowersBody.
  ///
  /// In en, this message translates to:
  /// **'\"{wallTitle}\" is now live on Prism.'**
  String notifPushWallLiveFollowersBody(String wallTitle);

  /// No description provided for @notifPushWallLiveFollowersTitle.
  ///
  /// In en, this message translates to:
  /// **'New wall by {artistName}'**
  String notifPushWallLiveFollowersTitle(String artistName);

  /// No description provided for @notifPushWallSubmittedBody.
  ///
  /// In en, this message translates to:
  /// **'New post by {artistName} ({artistEmail}) is up for review.'**
  String notifPushWallSubmittedBody(String artistName, String artistEmail);

  /// No description provided for @notifPushWallSubmittedTitle.
  ///
  /// In en, this message translates to:
  /// **'New Premium Wall for review! 🎉'**
  String get notifPushWallSubmittedTitle;

  /// No description provided for @notifPushWinBack14Body.
  ///
  /// In en, this message translates to:
  /// **'Come see what creators added this fortnight.'**
  String get notifPushWinBack14Body;

  /// No description provided for @notifPushWinBack14Title.
  ///
  /// In en, this message translates to:
  /// **'New walls are waiting'**
  String get notifPushWinBack14Title;

  /// No description provided for @notifPushWinBack30Body.
  ///
  /// In en, this message translates to:
  /// **'Make a wallpaper that feels like you.'**
  String get notifPushWinBack30Body;

  /// No description provided for @notifPushWinBack30Title.
  ///
  /// In en, this message translates to:
  /// **'New AI styles to try'**
  String get notifPushWinBack30Title;

  /// No description provided for @notifPushWinBack60Body.
  ///
  /// In en, this message translates to:
  /// **'Your next favourite wall is a tap away.'**
  String get notifPushWinBack60Body;

  /// No description provided for @notifPushWinBack60Title.
  ///
  /// In en, this message translates to:
  /// **'Prism misses you'**
  String get notifPushWinBack60Title;

  /// No description provided for @notifPushWinBack7Body.
  ///
  /// In en, this message translates to:
  /// **'Fresh wallpapers landed while you were away.'**
  String get notifPushWinBack7Body;

  /// No description provided for @notifPushWinBack7Title.
  ///
  /// In en, this message translates to:
  /// **'Your feed has new walls'**
  String get notifPushWinBack7Title;

  /// No description provided for @notifPushWotdAudienceBody.
  ///
  /// In en, this message translates to:
  /// **'{wallTitle}'**
  String notifPushWotdAudienceBody(String wallTitle);

  /// No description provided for @notifPushWotdAudienceBodyUntitled.
  ///
  /// In en, this message translates to:
  /// **'Open Prism to see today\'s Wall of the Day.'**
  String get notifPushWotdAudienceBodyUntitled;

  /// No description provided for @notifPushWotdAudienceTitle.
  ///
  /// In en, this message translates to:
  /// **'Today\'s Wall of the Day is here'**
  String get notifPushWotdAudienceTitle;

  /// No description provided for @notifPushWotdCreatorBody.
  ///
  /// In en, this message translates to:
  /// **'Prism picked your wallpaper for everyone today. Thank you for sharing it.'**
  String get notifPushWotdCreatorBody;

  /// No description provided for @notifPushWotdCreatorTitle.
  ///
  /// In en, this message translates to:
  /// **'Your wallpaper is the Wall of the Day'**
  String get notifPushWotdCreatorTitle;

  /// No description provided for @notifRead.
  ///
  /// In en, this message translates to:
  /// **'Already read'**
  String get notifRead;

  /// No description provided for @notifRemoved.
  ///
  /// In en, this message translates to:
  /// **'Notification removed'**
  String get notifRemoved;

  /// No description provided for @notifReportUnknownContentType.
  ///
  /// In en, this message translates to:
  /// **'content'**
  String get notifReportUnknownContentType;

  /// No description provided for @notifSemanticsRow.
  ///
  /// In en, this message translates to:
  /// **'{message}. {time}. {readStatus}'**
  String notifSemanticsRow(String message, String time, String readStatus);

  /// No description provided for @notifSettingDrops.
  ///
  /// In en, this message translates to:
  /// **'Weekly Drops'**
  String get notifSettingDrops;

  /// No description provided for @notifSettingDropsDescription.
  ///
  /// In en, this message translates to:
  /// **'Alerts when a new Drop is live and before it ends.'**
  String get notifSettingDropsDescription;

  /// No description provided for @notifSettingFollowers.
  ///
  /// In en, this message translates to:
  /// **'Followers'**
  String get notifSettingFollowers;

  /// No description provided for @notifSettingFollowersDescription.
  ///
  /// In en, this message translates to:
  /// **'Alerts when someone new follows you or comments on your walls.'**
  String get notifSettingFollowersDescription;

  /// No description provided for @notifSettingPosts.
  ///
  /// In en, this message translates to:
  /// **'Posts'**
  String get notifSettingPosts;

  /// No description provided for @notifSettingPostsDescription.
  ///
  /// In en, this message translates to:
  /// **'Alerts when creators you follow share new work.'**
  String get notifSettingPostsDescription;

  /// No description provided for @notifSettingRecommendations.
  ///
  /// In en, this message translates to:
  /// **'Recommendations'**
  String get notifSettingRecommendations;

  /// No description provided for @notifSettingRecommendationsDescription.
  ///
  /// In en, this message translates to:
  /// **'Tips, news and wallpaper picks from Prism.'**
  String get notifSettingRecommendationsDescription;

  /// No description provided for @notifSettingStreaks.
  ///
  /// In en, this message translates to:
  /// **'Streak reminders'**
  String get notifSettingStreaks;

  /// No description provided for @notifSettingStreaksDescription.
  ///
  /// In en, this message translates to:
  /// **'Evening heads-up around 8 PM if your login streak is about to break.'**
  String get notifSettingStreaksDescription;

  /// No description provided for @notifSettingWotd.
  ///
  /// In en, this message translates to:
  /// **'Wall of the Day'**
  String get notifSettingWotd;

  /// No description provided for @notifSettingWotdDescription.
  ///
  /// In en, this message translates to:
  /// **'A daily wallpaper pick.'**
  String get notifSettingWotdDescription;

  /// No description provided for @notifSignInToChange.
  ///
  /// In en, this message translates to:
  /// **'Sign in to change this setting.'**
  String get notifSignInToChange;

  /// No description provided for @notifSignInToTurnOn.
  ///
  /// In en, this message translates to:
  /// **'Sign in to turn on'**
  String get notifSignInToTurnOn;

  /// No description provided for @notifTapToOpenPrism.
  ///
  /// In en, this message translates to:
  /// **'Tap to open Prism.'**
  String get notifTapToOpenPrism;

  /// No description provided for @notifTitle.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get notifTitle;

  /// No description provided for @notifToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get notifToday;

  /// No description provided for @notifUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get notifUndo;

  /// No description provided for @notifUnread.
  ///
  /// In en, this message translates to:
  /// **'Not read yet'**
  String get notifUnread;

  /// No description provided for @notifYesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get notifYesterday;

  /// No description provided for @notifYesterdayAt.
  ///
  /// In en, this message translates to:
  /// **'Yesterday, {time}'**
  String notifYesterdayAt(String time);

  /// No description provided for @onboardingAiGenerateError.
  ///
  /// In en, this message translates to:
  /// **'something went wrong.\ntap generate to try again.'**
  String get onboardingAiGenerateError;

  /// No description provided for @onboardingAiGeneratePrompt.
  ///
  /// In en, this message translates to:
  /// **'tap generate to create\nyour unique wallpaper'**
  String get onboardingAiGeneratePrompt;

  /// No description provided for @onboardingAiGenerating.
  ///
  /// In en, this message translates to:
  /// **'crafting your wallpaper…'**
  String get onboardingAiGenerating;

  /// No description provided for @onboardingBrowseGuest.
  ///
  /// In en, this message translates to:
  /// **'Browse without an account'**
  String get onboardingBrowseGuest;

  /// No description provided for @onboardingCategoriesUnavailable.
  ///
  /// In en, this message translates to:
  /// **'we could not load categories, you can skip this step'**
  String get onboardingCategoriesUnavailable;

  /// No description provided for @onboardingContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get onboardingContinue;

  /// No description provided for @onboardingContinueApple.
  ///
  /// In en, this message translates to:
  /// **'Continue with Apple'**
  String get onboardingContinueApple;

  /// No description provided for @onboardingContinueGoogle.
  ///
  /// In en, this message translates to:
  /// **'Continue with Google'**
  String get onboardingContinueGoogle;

  /// No description provided for @onboardingContinueSelected.
  ///
  /// In en, this message translates to:
  /// **'Continue ({count} selected)'**
  String onboardingContinueSelected(int count);

  /// No description provided for @onboardingCouldNotLogOut.
  ///
  /// In en, this message translates to:
  /// **'Could not log out. Please try again.'**
  String get onboardingCouldNotLogOut;

  /// No description provided for @onboardingCreatorsUnavailable.
  ///
  /// In en, this message translates to:
  /// **'we could not load creators, you can skip this step'**
  String get onboardingCreatorsUnavailable;

  /// No description provided for @onboardingFirstAiWallpaper.
  ///
  /// In en, this message translates to:
  /// **'your first wallpaper, generated by AI'**
  String get onboardingFirstAiWallpaper;

  /// No description provided for @onboardingFirstWallpaperSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save your wallpaper. Try again or skip.'**
  String get onboardingFirstWallpaperSaveFailed;

  /// No description provided for @onboardingFirstWallpaperSavedPhotos.
  ///
  /// In en, this message translates to:
  /// **'Saved to Photos!'**
  String get onboardingFirstWallpaperSavedPhotos;

  /// No description provided for @onboardingFirstWallpaperSet.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper set!'**
  String get onboardingFirstWallpaperSet;

  /// No description provided for @onboardingFirstWallpaperSetFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t set your wallpaper. Try again or skip.'**
  String get onboardingFirstWallpaperSetFailed;

  /// No description provided for @onboardingFirstWallpaperSetHome.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper set on your home screen.'**
  String get onboardingFirstWallpaperSetHome;

  /// No description provided for @onboardingFirstWallpaperSetHomeLock.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper set on your home and lock screens.'**
  String get onboardingFirstWallpaperSetHomeLock;

  /// No description provided for @onboardingFirstWallpaperSetLock.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper set on your lock screen.'**
  String get onboardingFirstWallpaperSetLock;

  /// No description provided for @onboardingFirstWallpaperSwapped.
  ///
  /// In en, this message translates to:
  /// **'That wallpaper isn\'t available. Here is one you can use.'**
  String get onboardingFirstWallpaperSwapped;

  /// No description provided for @onboardingFollow.
  ///
  /// In en, this message translates to:
  /// **'follow'**
  String get onboardingFollow;

  /// No description provided for @onboardingFollowCreatorMinimum.
  ///
  /// In en, this message translates to:
  /// **'we are suggesting you follow these {count} creators'**
  String onboardingFollowCreatorMinimum(int count);

  /// No description provided for @onboardingFollowerCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} follower} other{{count} followers}}'**
  String onboardingFollowerCount(int count);

  /// No description provided for @onboardingFollowing.
  ///
  /// In en, this message translates to:
  /// **'following'**
  String get onboardingFollowing;

  /// No description provided for @onboardingGenerateFailure.
  ///
  /// In en, this message translates to:
  /// **'something went wrong — tap generate to try again'**
  String get onboardingGenerateFailure;

  /// No description provided for @onboardingGenerateSuccess.
  ///
  /// In en, this message translates to:
  /// **'looking good! opening your wallpaper'**
  String get onboardingGenerateSuccess;

  /// No description provided for @onboardingGenerateWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Generate my wallpaper'**
  String get onboardingGenerateWallpaper;

  /// No description provided for @onboardingHeadlineCreators.
  ///
  /// In en, this message translates to:
  /// **'Find your people'**
  String get onboardingHeadlineCreators;

  /// No description provided for @onboardingHeadlineCustomize.
  ///
  /// In en, this message translates to:
  /// **'Make it yours'**
  String get onboardingHeadlineCustomize;

  /// No description provided for @onboardingHeadlineGenerate.
  ///
  /// In en, this message translates to:
  /// **'Create your\nfirst wallpaper'**
  String get onboardingHeadlineGenerate;

  /// No description provided for @onboardingHeadlineInterests.
  ///
  /// In en, this message translates to:
  /// **'Pick your vibe'**
  String get onboardingHeadlineInterests;

  /// No description provided for @onboardingLoadCategoriesFailed.
  ///
  /// In en, this message translates to:
  /// **'We could not load categories.'**
  String get onboardingLoadCategoriesFailed;

  /// No description provided for @onboardingLoadCreatorsFailed.
  ///
  /// In en, this message translates to:
  /// **'We could not load creators.'**
  String get onboardingLoadCreatorsFailed;

  /// No description provided for @onboardingRecoveryCreatorsFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load creators. Check your connection and tap Reload.'**
  String get onboardingRecoveryCreatorsFailed;

  /// No description provided for @onboardingRecoveryFollowFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t follow these creators. Try again.'**
  String get onboardingRecoveryFollowFailed;

  /// No description provided for @onboardingRecoveryFollowFailedHelper.
  ///
  /// In en, this message translates to:
  /// **'couldn\'t follow these creators. check your connection and try again'**
  String get onboardingRecoveryFollowFailedHelper;

  /// No description provided for @onboardingRecoveryReload.
  ///
  /// In en, this message translates to:
  /// **'Reload'**
  String get onboardingRecoveryReload;

  /// No description provided for @onboardingRecoveryRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get onboardingRecoveryRetry;

  /// No description provided for @onboardingRecoverySaveInterestsFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save your picks. Try again.'**
  String get onboardingRecoverySaveInterestsFailed;

  /// No description provided for @onboardingRecoverySaveInterestsFailedHelper.
  ///
  /// In en, this message translates to:
  /// **'couldn\'t save your picks. check your connection and try again'**
  String get onboardingRecoverySaveInterestsFailedHelper;

  /// No description provided for @onboardingRecoverySessionExpired.
  ///
  /// In en, this message translates to:
  /// **'Your session has expired. Please sign in again.'**
  String get onboardingRecoverySessionExpired;

  /// No description provided for @onboardingRecoverySessionExpiredHelper.
  ///
  /// In en, this message translates to:
  /// **'your session has expired. sign in again to continue'**
  String get onboardingRecoverySessionExpiredHelper;

  /// No description provided for @onboardingRecoverySetupFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t finish setup. Try again.'**
  String get onboardingRecoverySetupFailed;

  /// No description provided for @onboardingRecoverySetupFailedHelper.
  ///
  /// In en, this message translates to:
  /// **'couldn\'t finish setup. check your connection and try again'**
  String get onboardingRecoverySetupFailedHelper;

  /// No description provided for @onboardingRecoverySignIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in again'**
  String get onboardingRecoverySignIn;

  /// No description provided for @onboardingReloadLower.
  ///
  /// In en, this message translates to:
  /// **'Reload'**
  String get onboardingReloadLower;

  /// No description provided for @onboardingSavePhotos.
  ///
  /// In en, this message translates to:
  /// **'Save to photos'**
  String get onboardingSavePhotos;

  /// No description provided for @onboardingSelectInterestMinimum.
  ///
  /// In en, this message translates to:
  /// **'Select at least {count} categories to personalize your feed'**
  String onboardingSelectInterestMinimum(int count);

  /// No description provided for @onboardingSetWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Set as wallpaper'**
  String get onboardingSetWallpaper;

  /// No description provided for @onboardingSignInAgainLower.
  ///
  /// In en, this message translates to:
  /// **'Sign in again'**
  String get onboardingSignInAgainLower;

  /// No description provided for @onboardingSkip.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get onboardingSkip;

  /// No description provided for @onboardingSkipLower.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get onboardingSkipLower;

  /// No description provided for @onboardingTryAgainLower.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get onboardingTryAgainLower;

  /// No description provided for @onboardingWaitingFolder.
  ///
  /// In en, this message translates to:
  /// **'We kept your link. The folder opens next.'**
  String get onboardingWaitingFolder;

  /// No description provided for @onboardingWaitingFolderInvite.
  ///
  /// In en, this message translates to:
  /// **'We kept your link. The folder opens after you sign in.'**
  String get onboardingWaitingFolderInvite;

  /// No description provided for @onboardingWaitingProfile.
  ///
  /// In en, this message translates to:
  /// **'We kept your link. The profile opens next.'**
  String get onboardingWaitingProfile;

  /// No description provided for @onboardingWaitingWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Your shared wallpaper is ready. Sign in to set it.'**
  String get onboardingWaitingWallpaper;

  /// No description provided for @onboardingWallpaperForInterest.
  ///
  /// In en, this message translates to:
  /// **'we picked this wallpaper based on your interest in {category}'**
  String onboardingWallpaperForInterest(String category);

  /// No description provided for @onboardingWallpaperJustForYou.
  ///
  /// In en, this message translates to:
  /// **'we picked this wallpaper just for you'**
  String get onboardingWallpaperJustForYou;

  /// No description provided for @onboardingWelcomeDescription.
  ///
  /// In en, this message translates to:
  /// **'Millions of premium wallpapers from top artists.'**
  String get onboardingWelcomeDescription;

  /// No description provided for @onboardingWelcomeHeadline.
  ///
  /// In en, this message translates to:
  /// **'Your screen, reimagined.'**
  String get onboardingWelcomeHeadline;

  /// Introductory message on the Prism Premium plans page.
  ///
  /// In en, this message translates to:
  /// **'Explore Prism Premium plans.'**
  String get premiumPageExplorePlans;

  /// Message shown on the Prism Premium page when plans cannot be loaded.
  ///
  /// In en, this message translates to:
  /// **'Plans are not available right now. Check your connection and try again.'**
  String get premiumPagePlansUnavailable;

  /// Title of the Prism Premium page.
  ///
  /// In en, this message translates to:
  /// **'Prism Premium'**
  String get premiumPageTitle;

  /// Action to retry loading Prism Premium plans.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get premiumPageTryAgain;

  /// Action to open the Prism Premium purchase plans.
  ///
  /// In en, this message translates to:
  /// **'View plans'**
  String get premiumPageViewPlans;

  /// Large headline at the top of the Prism Premium page.
  ///
  /// In en, this message translates to:
  /// **'The whole gallery, unlocked'**
  String get premiumPageHeadline;

  /// Headline of the Prism Premium page for a person who already has Pro.
  ///
  /// In en, this message translates to:
  /// **'You have Prism Pro'**
  String get premiumActiveHeadline;

  /// Name of the weekly Pro plan.
  ///
  /// In en, this message translates to:
  /// **'Weekly plan'**
  String get premiumPlanWeekly;

  /// Name of the monthly Pro plan.
  ///
  /// In en, this message translates to:
  /// **'Monthly plan'**
  String get premiumPlanMonthly;

  /// Name of the yearly Pro plan.
  ///
  /// In en, this message translates to:
  /// **'Yearly plan'**
  String get premiumPlanYearly;

  /// Name of the Pro plan that is bought once and never ends.
  ///
  /// In en, this message translates to:
  /// **'Lifetime plan'**
  String get premiumPlanLifetime;

  /// Date on which the Pro plan renews. {date} is a localized date.
  ///
  /// In en, this message translates to:
  /// **'Renews {date}'**
  String premiumPlanRenews(String date);

  /// Date on which a Pro plan that does not renew ends. {date} is a localized date.
  ///
  /// In en, this message translates to:
  /// **'Ends {date}. It does not renew.'**
  String premiumPlanEnds(String date);

  /// Shown on Android when Pro was bought on an iPhone or iPad.
  ///
  /// In en, this message translates to:
  /// **'The App Store bills your Pro plan. To change or cancel it, open the App Store on your iPhone or iPad.'**
  String get premiumBilledByAppStore;

  /// Shown on an iPhone when Pro was bought on Android.
  ///
  /// In en, this message translates to:
  /// **'Google Play bills your Pro plan. To change or cancel it, open Google Play on your Android phone.'**
  String get premiumBilledByGooglePlay;

  /// Title of the sheet that shows Pro prices to a signed-out person.
  ///
  /// In en, this message translates to:
  /// **'Prism Pro plans'**
  String get premiumGuestPlansTitle;

  /// Message on the sheet that shows Pro prices to a signed-out person.
  ///
  /// In en, this message translates to:
  /// **'Pro belongs to your Prism account, so sign in before you buy.'**
  String get premiumGuestPlansMessage;

  /// Button on the sheet that shows Pro prices to a signed-out person.
  ///
  /// In en, this message translates to:
  /// **'Sign in to continue'**
  String get premiumGuestPlansSignIn;

  /// Android only. Google Play gives the free trial only to accounts that never had a Prism subscription.
  ///
  /// In en, this message translates to:
  /// **'Google Play gives a free trial only to accounts that never had a Prism subscription.'**
  String get premiumTrialPlayRule;

  /// Premium benefit row: premium collections open without coins or a pass.
  ///
  /// In en, this message translates to:
  /// **'Every premium collection'**
  String get premiumBenefitWalls;

  /// Note under the premium collections benefit. Pro does not unlock walls that creators sell for coins.
  ///
  /// In en, this message translates to:
  /// **'Walls that creators sell still cost coins'**
  String get premiumBenefitWallsNote;

  /// Premium benefit row: downloads cost no coins and inline and full-screen ads are off.
  ///
  /// In en, this message translates to:
  /// **'Free downloads and no ads'**
  String get premiumBenefitFree;

  /// Premium benefit row: one free spin of the coin wheel each day.
  ///
  /// In en, this message translates to:
  /// **'A free spin every day'**
  String get premiumBenefitSpin;

  /// Premium benefit row: auto-rotate and day and night wallpaper switching.
  ///
  /// In en, this message translates to:
  /// **'Auto-rotate and day and night mode'**
  String get premiumBenefitAutomation;

  /// Premium benefit row: every live wallpaper style without coins.
  ///
  /// In en, this message translates to:
  /// **'Every live wallpaper style'**
  String get premiumBenefitLiveStyles;

  /// Premium benefit row: AI wallpapers without the watermark, at a lower coin price.
  ///
  /// In en, this message translates to:
  /// **'AI wallpapers with no watermark, for fewer coins'**
  String get premiumBenefitAiClean;

  /// A guest purchase or restore has active store entitlement locally, but account-based features require sign-in and server confirmation.
  ///
  /// In en, this message translates to:
  /// **'Your store purchase is active on this device. Sign in to use account-based Pro features.'**
  String get premiumGuestStorePurchaseActive;

  /// Toast after a purchase when the store has it but the server has not confirmed Pro yet.
  ///
  /// In en, this message translates to:
  /// **'Your purchase is saved. Pro can take a minute to unlock.'**
  String get premiumPurchasePending;

  /// Toast when the store holds a purchase as pending (for example a slow UPI or card payment). Pro unlocks later.
  ///
  /// In en, this message translates to:
  /// **'Your payment is pending. Pro unlocks when the payment goes through.'**
  String get premiumPaymentPending;

  /// Toast after a purchase that neither the store nor the server could confirm.
  ///
  /// In en, this message translates to:
  /// **'Could not confirm your purchase. Try Restore purchases in Settings.'**
  String get premiumPurchaseUnconfirmed;

  /// Sheet message when a newer store build is required. The buttons are Update Prism and Not now.
  ///
  /// In en, this message translates to:
  /// **'A new version of Prism is available.'**
  String get updatesStoreUpdateAvailable;

  /// Wallpaper interface text: wallpaperAccentColor.
  ///
  /// In en, this message translates to:
  /// **'Accent color'**
  String get wallpaperAccentColor;

  /// Wallpaper interface text: wallpaperAccentColorsOriginal.
  ///
  /// In en, this message translates to:
  /// **'Original wallpaper colors'**
  String get wallpaperAccentColorsOriginal;

  /// No description provided for @wallpaperResetOriginal.
  ///
  /// In en, this message translates to:
  /// **'Reset to original'**
  String get wallpaperResetOriginal;

  /// Filter option to show all wallpaper sources.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get wallpaperAll;

  /// Setting label for choosing where to apply a wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Apply to'**
  String get wallpaperApplyTo;

  /// Auto-rotate target setting section label.
  ///
  /// In en, this message translates to:
  /// **'Apply to'**
  String get wallpaperAutoRotateApplyTo;

  /// Instructions copied to help keep auto-rotate running.
  ///
  /// In en, this message translates to:
  /// **'Open Settings, then Apps, Prism, Battery. Set battery use to Unrestricted.'**
  String get wallpaperAutoRotateBatterySteps;

  /// Battery settings guidance for auto-rotate.
  ///
  /// In en, this message translates to:
  /// **'If wallpapers stop changing, set battery use for Prism to Unrestricted. Open settings, then Apps, Prism, Battery.'**
  String get wallpaperAutoRotateBatteryTip;

  /// Target for applying rotated wallpapers to both screens.
  ///
  /// In en, this message translates to:
  /// **'Both'**
  String get wallpaperAutoRotateBothScreens;

  /// Error shown when auto-rotate cannot change the wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Could not change wallpaper.'**
  String get wallpaperAutoRotateChangeError;

  /// Auto-rotate change interval setting section label.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get wallpaperAutoRotateChangeLabel;

  /// Description of the charging-only auto-rotate option.
  ///
  /// In en, this message translates to:
  /// **'Change when plugged in, at most once per interval'**
  String get wallpaperAutoRotateChargingDescription;

  /// Auto-rotate option to change wallpapers only while charging.
  ///
  /// In en, this message translates to:
  /// **'Only while charging'**
  String get wallpaperAutoRotateChargingOnly;

  /// Action to copy the auto-rotate battery instructions.
  ///
  /// In en, this message translates to:
  /// **'Copy steps'**
  String get wallpaperAutoRotateCopySteps;

  /// Auto-rotate status message when startup fails.
  ///
  /// In en, this message translates to:
  /// **'Could not start. Try again.'**
  String get wallpaperAutoRotateCouldNotStart;

  /// Auto-rotate wallpaper download progress.
  ///
  /// In en, this message translates to:
  /// **'Downloaded {cached} of {total} {total, plural, one{wallpaper} other{wallpapers}}'**
  String wallpaperAutoRotateDownloadedCount(int cached, int total);

  /// Expiry date and time for the active auto-rotate pass.
  ///
  /// In en, this message translates to:
  /// **'Pass active until {date}'**
  String wallpaperAutoRotateEnabledUntil(String date);

  /// Action to dismiss the auto-rotate battery notice.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get wallpaperAutoRotateGotIt;

  /// Target for applying rotated wallpapers to the home screen.
  ///
  /// In en, this message translates to:
  /// **'Home screen'**
  String get wallpaperAutoRotateHomeScreen;

  /// Auto-rotate interval of twelve hours.
  ///
  /// In en, this message translates to:
  /// **'Every 12 hours'**
  String get wallpaperAutoRotateInterval12Hours;

  /// Auto-rotate interval of fifteen minutes.
  ///
  /// In en, this message translates to:
  /// **'Every 15 min (battery heavy)'**
  String get wallpaperAutoRotateInterval15;

  /// Auto-rotate interval of thirty minutes.
  ///
  /// In en, this message translates to:
  /// **'Every 30 min'**
  String get wallpaperAutoRotateInterval30;

  /// Auto-rotate interval of three days.
  ///
  /// In en, this message translates to:
  /// **'Every 3 days'**
  String get wallpaperAutoRotateInterval3Days;

  /// Auto-rotate interval of three hours.
  ///
  /// In en, this message translates to:
  /// **'Every 3 hours'**
  String get wallpaperAutoRotateInterval3Hours;

  /// Auto-rotate interval of six hours.
  ///
  /// In en, this message translates to:
  /// **'Every 6 hours'**
  String get wallpaperAutoRotateInterval6Hours;

  /// Auto-rotate interval of one day.
  ///
  /// In en, this message translates to:
  /// **'Every day'**
  String get wallpaperAutoRotateIntervalDay;

  /// Auto-rotate interval of one hour.
  ///
  /// In en, this message translates to:
  /// **'Every hour'**
  String get wallpaperAutoRotateIntervalHour;

  /// Auto-rotate interval of one week.
  ///
  /// In en, this message translates to:
  /// **'Every week'**
  String get wallpaperAutoRotateIntervalWeek;

  /// Section title for battery settings that help auto-rotate keep running.
  ///
  /// In en, this message translates to:
  /// **'Keep it running'**
  String get wallpaperAutoRotateKeepRunning;

  /// Error shown when auto-rotate settings cannot be loaded.
  ///
  /// In en, this message translates to:
  /// **'Could not load auto-rotate settings.'**
  String get wallpaperAutoRotateLoadError;

  /// Loading message while auto-rotate source wallpapers are fetched.
  ///
  /// In en, this message translates to:
  /// **'Loading wallpapers'**
  String get wallpaperAutoRotateLoadingWalls;

  /// Target for applying rotated wallpapers to the lock screen.
  ///
  /// In en, this message translates to:
  /// **'Lock screen'**
  String get wallpaperAutoRotateLockScreen;

  /// Summary of the wallpaper count in the auto-rotate mix.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 wallpaper from {source} in the mix} other{{count} wallpapers from {source} in the mix}}'**
  String wallpaperAutoRotateMix(int count, String source);

  /// Summary for a capped auto-rotate source, with the count and limit in one translatable message.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 wallpaper from {source} in the mix. Using your first 100.} other{{count} wallpapers from {source} in the mix. Using your first 100.}}'**
  String wallpaperAutoRotateMixCapped(int count, String source);

  /// Auto-rotate status with the local time of the next change.
  ///
  /// In en, this message translates to:
  /// **'Next change around {time}'**
  String wallpaperAutoRotateNextChange(String time);

  /// Category name used as the source in the auto-rotate mix.
  ///
  /// In en, this message translates to:
  /// **'{category}'**
  String wallpaperAutoRotateNounCategory(String category);

  /// Source description for downloaded wallpapers in the auto-rotate mix.
  ///
  /// In en, this message translates to:
  /// **'downloads'**
  String get wallpaperAutoRotateNounDownloads;

  /// Source description for favourite wallpapers in the auto-rotate mix.
  ///
  /// In en, this message translates to:
  /// **'favourites'**
  String get wallpaperAutoRotateNounFavourites;

  /// Source name for wallpapers saved in history in the auto-rotate mix.
  ///
  /// In en, this message translates to:
  /// **'your history'**
  String get wallpaperAutoRotateNounHistory;

  /// Source description for past daily picks in the auto-rotate mix.
  ///
  /// In en, this message translates to:
  /// **'Wall of the Day picks'**
  String get wallpaperAutoRotateNounWotd;

  /// Status shown when auto-rotate is off.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get wallpaperAutoRotateOff;

  /// Notice that auto-rotate stopped after the plan or pass ended.
  ///
  /// In en, this message translates to:
  /// **'Auto-rotate is off because your Prism Pro plan or pass ended.'**
  String get wallpaperAutoRotateOffEnded;

  /// Action to open downloads from auto-rotate setup.
  ///
  /// In en, this message translates to:
  /// **'Open downloads'**
  String get wallpaperAutoRotateOpenDownloads;

  /// Action to open favourites from auto-rotate setup.
  ///
  /// In en, this message translates to:
  /// **'Open favourites'**
  String get wallpaperAutoRotateOpenFavourites;

  /// Confirmation that the seven-day auto-rotate pass is active.
  ///
  /// In en, this message translates to:
  /// **'Auto-rotate is on for 7 days.'**
  String get wallpaperAutoRotatePassEnabled;

  /// Button label to buy a seven-day auto-rotate pass.
  ///
  /// In en, this message translates to:
  /// **'7-day pass · {coins} coins'**
  String wallpaperAutoRotatePassPurchase(int coins);

  /// Title for selecting an auto-rotate wallpaper category.
  ///
  /// In en, this message translates to:
  /// **'Pick a category'**
  String get wallpaperAutoRotatePickCategory;

  /// Auto-rotate wallpaper preparation progress.
  ///
  /// In en, this message translates to:
  /// **'Preparing {count, plural, one{1 wallpaper} other{{count} wallpapers}}'**
  String wallpaperAutoRotatePreparing(int count);

  /// Description of the auto-rotate pass and Prism Pro options.
  ///
  /// In en, this message translates to:
  /// **'Try it for 7 days with coins, or get Prism Pro.'**
  String get wallpaperAutoRotateProBody;

  /// Message introducing auto-rotate as a Prism Pro feature.
  ///
  /// In en, this message translates to:
  /// **'Auto-rotate is a Prism Pro feature.'**
  String get wallpaperAutoRotateProTitle;

  /// Number of wallpapers ready for auto-rotate.
  ///
  /// In en, this message translates to:
  /// **'{cached} of {total} {total, plural, one{wallpaper} other{wallpapers}} ready'**
  String wallpaperAutoRotateReadyCount(int cached, int total);

  /// Status shown when auto-rotate is scheduled.
  ///
  /// In en, this message translates to:
  /// **'Scheduled'**
  String get wallpaperAutoRotateScheduled;

  /// Auto-rotate option to shuffle wallpaper order.
  ///
  /// In en, this message translates to:
  /// **'Shuffle'**
  String get wallpaperAutoRotateShuffle;

  /// Description of the auto-rotate shuffle option.
  ///
  /// In en, this message translates to:
  /// **'Random order instead of one after another'**
  String get wallpaperAutoRotateShuffleDescription;

  /// Auto-rotate source for a selected category.
  ///
  /// In en, this message translates to:
  /// **'Category'**
  String get wallpaperAutoRotateSourceCategory;

  /// Auto-rotate source for downloaded wallpapers.
  ///
  /// In en, this message translates to:
  /// **'Downloads'**
  String get wallpaperAutoRotateSourceDownloads;

  /// Auto-rotate source for favourite wallpapers.
  ///
  /// In en, this message translates to:
  /// **'Favourites'**
  String get wallpaperAutoRotateSourceFavourites;

  /// Auto-rotate source for wallpapers in history.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get wallpaperAutoRotateSourceHistory;

  /// Auto-rotate source setting section label.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get wallpaperAutoRotateSourceLabel;

  /// Error shown when auto-rotate source wallpapers cannot be loaded.
  ///
  /// In en, this message translates to:
  /// **'Could not load wallpapers. Check your connection.'**
  String get wallpaperAutoRotateSourceLoadError;

  /// Auto-rotate source for past Wall of the Day picks.
  ///
  /// In en, this message translates to:
  /// **'Wall of the Day'**
  String get wallpaperAutoRotateSourceWotd;

  /// Error shown when wallpaper rotation cannot start.
  ///
  /// In en, this message translates to:
  /// **'Could not start wallpaper rotation.'**
  String get wallpaperAutoRotateStartError;

  /// Status shown while auto-rotate is starting.
  ///
  /// In en, this message translates to:
  /// **'Starting'**
  String get wallpaperAutoRotateStarting;

  /// Auto-rotate status setting section label.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get wallpaperAutoRotateStatusLabel;

  /// Confirmation that auto-rotate setup instructions were copied.
  ///
  /// In en, this message translates to:
  /// **'Steps copied.'**
  String get wallpaperAutoRotateStepsCopied;

  /// Error shown when wallpaper rotation cannot be stopped.
  ///
  /// In en, this message translates to:
  /// **'Could not stop wallpaper rotation.'**
  String get wallpaperAutoRotateStopError;

  /// Auto-rotate settings screen title.
  ///
  /// In en, this message translates to:
  /// **'Auto-rotate'**
  String get wallpaperAutoRotateTitle;

  /// Notice when the selected category has too few wallpapers.
  ///
  /// In en, this message translates to:
  /// **'This category has fewer than 2 wallpapers. Pick another one.'**
  String get wallpaperAutoRotateTooFewCategory;

  /// Notice when there are too few downloaded wallpapers to rotate.
  ///
  /// In en, this message translates to:
  /// **'Download at least 2 wallpapers to rotate them.'**
  String get wallpaperAutoRotateTooFewDownloads;

  /// Notice when there are too few favourite wallpapers to rotate.
  ///
  /// In en, this message translates to:
  /// **'Favourite at least 2 wallpapers to rotate them.'**
  String get wallpaperAutoRotateTooFewFavourites;

  /// Notice when history has too few wallpapers to rotate.
  ///
  /// In en, this message translates to:
  /// **'Set at least 2 wallpapers from Prism to rotate them.'**
  String get wallpaperAutoRotateTooFewHistory;

  /// Notice when the Wall of the Day archive has too few picks.
  ///
  /// In en, this message translates to:
  /// **'There are not enough past picks yet.'**
  String get wallpaperAutoRotateTooFewWotd;

  /// Error shown when an auto-rotate pass cannot be unlocked.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t unlock auto-rotate. Try again.'**
  String get wallpaperAutoRotateUnlockError;

  /// Error shown when auto-rotate settings cannot be updated.
  ///
  /// In en, this message translates to:
  /// **'Could not update auto-rotate.'**
  String get wallpaperAutoRotateUpdateError;

  /// Action to return from the auto-rotate screen.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get wallpaperBack;

  /// Wallpaper interface text: wallpaperBlockCreator.
  ///
  /// In en, this message translates to:
  /// **'Block creator'**
  String get wallpaperBlockCreator;

  /// Error shown when a wallpaper creator profile cannot be found.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t find this creator. Try again.'**
  String get wallpaperBlockCreatorNotFound;

  /// Notice that a wallpaper boost is already active.
  ///
  /// In en, this message translates to:
  /// **'Already boosted.'**
  String get wallpaperBoostAlready;

  /// Notice that a wallpaper boost is already active until a given time.
  ///
  /// In en, this message translates to:
  /// **'Already boosted until {time}.'**
  String wallpaperBoostAlreadyUntil(String time);

  /// Confirmation button for purchasing a wallpaper boost.
  ///
  /// In en, this message translates to:
  /// **'Boost for {coins} coins'**
  String wallpaperBoostConfirmButton(int coins);

  /// Confirmation message explaining the wallpaper boost duration and price.
  ///
  /// In en, this message translates to:
  /// **'Show this wallpaper in the Home carousel and at the top of Trending for 24 hours for {coins} coins.'**
  String wallpaperBoostConfirmMessage(int coins);

  /// Summary of the wallpaper boost duration and price.
  ///
  /// In en, this message translates to:
  /// **'24 hours at the top · {coins} coins'**
  String wallpaperBoostDurationAndCost(int coins);

  /// Error shown when a wallpaper boost fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t boost this wallpaper. Try again.'**
  String get wallpaperBoostFailed;

  /// Error shown when the current user cannot boost this wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Only approved wallpapers you uploaded can be boosted.'**
  String get wallpaperBoostOnlyApproved;

  /// Error shown when all wallpaper boost slots are occupied.
  ///
  /// In en, this message translates to:
  /// **'All boost slots are taken. Try again later.'**
  String get wallpaperBoostSlotsTaken;

  /// Error showing when the next wallpaper boost slot becomes free.
  ///
  /// In en, this message translates to:
  /// **'All boost slots are taken. The next one frees up {time}.'**
  String wallpaperBoostSlotsTakenUntil(String time);

  /// Title for the wallpaper boost action.
  ///
  /// In en, this message translates to:
  /// **'Boost to Trending'**
  String get wallpaperBoostTitle;

  /// Confirmation that the wallpaper boost is active.
  ///
  /// In en, this message translates to:
  /// **'Boosted. It is live on Home and in Trending.'**
  String get wallpaperBoostedSuccess;

  /// Badge indicating that a wallpaper has an active boost.
  ///
  /// In en, this message translates to:
  /// **'Boosted'**
  String get wallpaperBoostedTag;

  /// Status showing when a wallpaper boost expires.
  ///
  /// In en, this message translates to:
  /// **'Boosted until {time}'**
  String wallpaperBoostedUntil(String time);

  /// Action to browse wallpapers from the empty downloads screen.
  ///
  /// In en, this message translates to:
  /// **'Browse wallpapers'**
  String get wallpaperBrowseWallpapers;

  /// Wallpaper title or recommendation text: wallpaperByCreator.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper by {name}'**
  String wallpaperByCreator(String name);

  /// Wallpaper title or recommendation text: wallpaperByPrismCreator.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper by Prism creator'**
  String get wallpaperByPrismCreator;

  /// Wallpaper and feed interface text: wallpaperCategories.
  ///
  /// In en, this message translates to:
  /// **'Categories'**
  String get wallpaperCategories;

  /// Category setting label.
  ///
  /// In en, this message translates to:
  /// **'Category'**
  String get wallpaperCategory;

  /// Empty state body when a category has no wallpapers.
  ///
  /// In en, this message translates to:
  /// **'New ones land often. Check back soon.'**
  String get wallpaperCategoryFeedEmptyBody;

  /// Empty state title when a category has no wallpapers.
  ///
  /// In en, this message translates to:
  /// **'No wallpapers here yet'**
  String get wallpaperCategoryFeedEmptyTitle;

  /// Wallpaper and feed interface text: wallpaperCategoryNamed.
  ///
  /// In en, this message translates to:
  /// **'Category, {name}'**
  String wallpaperCategoryNamed(String name);

  /// Action to change the wallpaper immediately.
  ///
  /// In en, this message translates to:
  /// **'Change now'**
  String get wallpaperChangeNow;

  /// Empty-state message for a list that may have new content soon.
  ///
  /// In en, this message translates to:
  /// **'Check back soon.'**
  String get wallpaperCheckBackSoon;

  /// Empty state text for the Wall of the Day archive.
  ///
  /// In en, this message translates to:
  /// **'Check back tomorrow.'**
  String get wallpaperCheckBackTomorrow;

  /// Message prompting the user to retry after a network issue.
  ///
  /// In en, this message translates to:
  /// **'Check your connection and try again.'**
  String get wallpaperCheckConnection;

  /// Action to clear wallpaper history.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get wallpaperClear;

  /// Action to remove all favourites filters.
  ///
  /// In en, this message translates to:
  /// **'Clear filters'**
  String get wallpaperClearFilters;

  /// Action to clear wallpaper history.
  ///
  /// In en, this message translates to:
  /// **'Clear history'**
  String get wallpaperClearHistoryAction;

  /// Confirmation dialog text before clearing wallpaper history.
  ///
  /// In en, this message translates to:
  /// **'This removes the list of wallpapers you set. Your wallpapers stay as they are.'**
  String get wallpaperClearHistoryBody;

  /// Confirmation dialog title before clearing wallpaper history.
  ///
  /// In en, this message translates to:
  /// **'Clear history?'**
  String get wallpaperClearHistoryTitle;

  /// Accessibility label for clearing the favourites search.
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get wallpaperClearSearch;

  /// Accessibility label for closing the wallpaper clock preview.
  ///
  /// In en, this message translates to:
  /// **'Close preview'**
  String get wallpaperClosePreview;

  /// Accessibility label for closing the wallpaper details panel.
  ///
  /// In en, this message translates to:
  /// **'Collapse wallpaper details'**
  String get wallpaperCollapseDetails;

  /// Wallpaper and feed interface text: wallpaperCollection.
  ///
  /// In en, this message translates to:
  /// **'Collection'**
  String get wallpaperCollection;

  /// Title shown when a collection cannot be loaded.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load this collection'**
  String get wallpaperCollectionLoadError;

  /// Wallpaper and feed interface text: wallpaperCollectionNamed.
  ///
  /// In en, this message translates to:
  /// **'Collection, {name}'**
  String wallpaperCollectionNamed(String name);

  /// Confirmation shown after spending coins to unlock a collection preview.
  ///
  /// In en, this message translates to:
  /// **'Preview unlocked for 24 hours (-{coins} coins).'**
  String wallpaperCollectionPreviewUnlocked(int coins);

  /// Error shown when refreshing a wallpaper collection fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t refresh. Pull down to try again.'**
  String get wallpaperCollectionRefreshError;

  /// Wallpaper and feed interface text: wallpaperCollectionsEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Pull down to refresh, or check back soon.'**
  String get wallpaperCollectionsEmptyBody;

  /// Wallpaper and feed interface text: wallpaperCollectionsEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No collections yet'**
  String get wallpaperCollectionsEmptyTitle;

  /// Accessibility hint for copying an accent color hex value.
  ///
  /// In en, this message translates to:
  /// **'Long press to copy hex color'**
  String get wallpaperCopyAccentHexHint;

  /// Number of wallpapers in a collection.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No wallpapers} =1{1 wallpaper} other{{count} wallpapers}}'**
  String wallpaperCount(int count);

  /// Action to delete a downloaded wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get wallpaperDelete;

  /// Confirmation text before deleting multiple downloaded wallpapers.
  ///
  /// In en, this message translates to:
  /// **'They are removed from this device. You can download them again later.'**
  String get wallpaperDeleteManyDownloadsBody;

  /// Confirmation title before deleting multiple downloaded wallpapers.
  ///
  /// In en, this message translates to:
  /// **'Delete {count} downloads?'**
  String wallpaperDeleteManyDownloadsTitle(int count);

  /// Confirmation text before deleting one downloaded wallpaper.
  ///
  /// In en, this message translates to:
  /// **'It is removed from this device. You can download it again later.'**
  String get wallpaperDeleteOneDownloadBody;

  /// Confirmation title before deleting one downloaded wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Delete this download?'**
  String get wallpaperDeleteOneDownloadTitle;

  /// Wallpaper interface text: wallpaperDepthEditorSubtitle.
  ///
  /// In en, this message translates to:
  /// **'In the Lock Screen editor, tap ••• then Depth Effect.'**
  String get wallpaperDepthEditorSubtitle;

  /// Name of the iOS lock screen depth effect.
  ///
  /// In en, this message translates to:
  /// **'Depth Effect'**
  String get wallpaperDepthEffect;

  /// Wallpaper interface text: wallpaperDepthSubjectSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Your subject sits in front of the clock.'**
  String get wallpaperDepthSubjectSubtitle;

  /// Spatial Scene text: wallpaperSpatialScene.
  ///
  /// In en, this message translates to:
  /// **'Spatial Scene'**
  String get wallpaperSpatialScene;

  /// Spatial Scene text: wallpaperSpatialGreatSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Clear depth. Makes a strong 3D Lock Screen.'**
  String get wallpaperSpatialGreatSubtitle;

  /// Spatial Scene text: wallpaperSpatialOkSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Some depth. The 3D effect is gentle.'**
  String get wallpaperSpatialOkSubtitle;

  /// Spatial Scene text: wallpaperSpatialGuideTitle.
  ///
  /// In en, this message translates to:
  /// **'Set it as a Spatial Scene'**
  String get wallpaperSpatialGuideTitle;

  /// Spatial Scene text: wallpaperSpatialGuideBody.
  ///
  /// In en, this message translates to:
  /// **'On iPhone 12 or later with iOS 26:'**
  String get wallpaperSpatialGuideBody;

  /// Spatial Scene text: wallpaperSpatialStepSave.
  ///
  /// In en, this message translates to:
  /// **'Save this wall to Photos.'**
  String get wallpaperSpatialStepSave;

  /// Spatial Scene text: wallpaperSpatialStepPick.
  ///
  /// In en, this message translates to:
  /// **'On the Lock Screen, touch and hold your screen. Tap the Add button, tap Photos, then select the photo.'**
  String get wallpaperSpatialStepPick;

  /// Spatial Scene text: wallpaperSpatialStepButton.
  ///
  /// In en, this message translates to:
  /// **'Tap the Spatial Scene button to turn the 3D effect on, then tap Add.'**
  String get wallpaperSpatialStepButton;

  /// Spatial Scene text: wallpaperSpatialPreviewLabel.
  ///
  /// In en, this message translates to:
  /// **'3D'**
  String get wallpaperSpatialPreviewLabel;

  /// Spatial Scene text: wallpaperSpatialPreviewOn.
  ///
  /// In en, this message translates to:
  /// **'Preview in 3D'**
  String get wallpaperSpatialPreviewOn;

  /// Spatial Scene text: wallpaperSpatialPreviewOff.
  ///
  /// In en, this message translates to:
  /// **'Turn off the 3D preview'**
  String get wallpaperSpatialPreviewOff;

  /// Spatial Scene text: wallpaperSpatialDragHint.
  ///
  /// In en, this message translates to:
  /// **'Drag to tilt'**
  String get wallpaperSpatialDragHint;

  /// Toast shown after copying a wallpaper color's hex code.
  ///
  /// In en, this message translates to:
  /// **'Color code copied to clipboard'**
  String get wallpaperDetailColorCodeCopied;

  /// Wallpaper interface text: wallpaperDetailNotFound.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper not found'**
  String get wallpaperDetailNotFound;

  /// Wallpaper interface text: wallpaperDiscard.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get wallpaperDiscard;

  /// Action to dismiss a message or banner.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get wallpaperDismiss;

  /// Wallpaper interface text: wallpaperDownload.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get wallpaperDownload;

  /// Wallpaper interface text: wallpaperDownloadCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 download} other{{count} downloads}}'**
  String wallpaperDownloadCount(int count);

  /// Sort downloads by wallpaper name.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get wallpaperDownloadSortName;

  /// Sort downloads by newest first.
  ///
  /// In en, this message translates to:
  /// **'Newest'**
  String get wallpaperDownloadSortNewest;

  /// Sort downloads by oldest first.
  ///
  /// In en, this message translates to:
  /// **'Oldest'**
  String get wallpaperDownloadSortOldest;

  /// Wallpaper interface text: wallpaperDownloadWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Download wallpaper'**
  String get wallpaperDownloadWallpaper;

  /// Wallpaper interface text: wallpaperDownloadedWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Downloaded wallpaper'**
  String get wallpaperDownloadedWallpaper;

  /// Wallpaper interface text: wallpaperDownloadedWallpaperUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Downloaded wallpaper is unavailable'**
  String get wallpaperDownloadedWallpaperUnavailable;

  /// Error shown when one or more downloaded wallpapers could not be deleted.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Couldn\'t delete 1 download.} other{Couldn\'t delete {count} downloads.}}'**
  String wallpaperDownloadsDeleteError(int count);

  /// Empty state description for the downloads list.
  ///
  /// In en, this message translates to:
  /// **'Wallpapers you download are kept here.'**
  String get wallpaperDownloadsEmptyBody;

  /// Empty state title when the user has no downloaded wallpapers.
  ///
  /// In en, this message translates to:
  /// **'No downloads yet'**
  String get wallpaperDownloadsEmptyTitle;

  /// Title shown when the downloads list cannot be loaded.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your downloads'**
  String get wallpaperDownloadsLoadError;

  /// Help text shown when the downloads list cannot be loaded.
  ///
  /// In en, this message translates to:
  /// **'Check your storage access and try again.'**
  String get wallpaperDownloadsLoadHelp;

  /// Error shown when refreshing downloaded wallpapers fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t refresh downloads. Try again.'**
  String get wallpaperDownloadsRefreshError;

  /// Error shown when sharing downloaded wallpapers fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t share. Try again.'**
  String get wallpaperDownloadsShareError;

  /// Title for the downloaded wallpapers screen.
  ///
  /// In en, this message translates to:
  /// **'Downloads'**
  String get wallpaperDownloadsTitle;

  /// Action to open the wallpaper editor.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get wallpaperEdit;

  /// Wallpaper interface text: wallpaperEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit wallpaper'**
  String get wallpaperEditTitle;

  /// Accessibility label for opening the wallpaper details panel.
  ///
  /// In en, this message translates to:
  /// **'Expand wallpaper details'**
  String get wallpaperExpandDetails;

  /// Wallpaper interface text: wallpaperFavourite.
  ///
  /// In en, this message translates to:
  /// **'Favourite'**
  String get wallpaperFavourite;

  /// Confirmation shown after adding a wallpaper to favourites.
  ///
  /// In en, this message translates to:
  /// **'Added to favourites.'**
  String get wallpaperFavouriteAddedToast;

  /// Confirmation message when clearing signed-in account favourites.
  ///
  /// In en, this message translates to:
  /// **'This removes them from your account.'**
  String get wallpaperFavouriteClearAccountMessage;

  /// Menu action to clear all favourites.
  ///
  /// In en, this message translates to:
  /// **'Clear all favourites'**
  String get wallpaperFavouriteClearAll;

  /// Confirmation message when clearing guest favourites.
  ///
  /// In en, this message translates to:
  /// **'This removes them from this device.'**
  String get wallpaperFavouriteClearDeviceMessage;

  /// Error shown when all favourites cannot be cleared.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t clear favourites. Try again.'**
  String get wallpaperFavouriteClearError;

  /// Confirmation title before clearing multiple favourites.
  ///
  /// In en, this message translates to:
  /// **'Clear {count} favourites?'**
  String wallpaperFavouriteClearManyTitle(int count);

  /// Confirmation title before clearing one favourite.
  ///
  /// In en, this message translates to:
  /// **'Clear 1 favourite?'**
  String get wallpaperFavouriteClearOneTitle;

  /// Undo notice after clearing favourites.
  ///
  /// In en, this message translates to:
  /// **'Cleared {count, plural, one{1 favourite} other{{count} favourites}}'**
  String wallpaperFavouriteClearedMany(int count);

  /// Undo notice after clearing one favourite.
  ///
  /// In en, this message translates to:
  /// **'Cleared 1 favourite'**
  String get wallpaperFavouriteClearedOne;

  /// Localized number of favourite wallpapers.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No favourites} one{1 favourite} other{{count} favourites}}'**
  String wallpaperFavouriteCount(int count);

  /// Empty state description for the favourites list.
  ///
  /// In en, this message translates to:
  /// **'Tap the heart on a wallpaper to keep it here.'**
  String get wallpaperFavouriteEmptyBody;

  /// Empty state title when there are no favourites.
  ///
  /// In en, this message translates to:
  /// **'No favourites yet'**
  String get wallpaperFavouriteEmptyTitle;

  /// Menu action to export favourites.
  ///
  /// In en, this message translates to:
  /// **'Export favourites'**
  String get wallpaperFavouriteExport;

  /// Message shown when there are no favourites to export.
  ///
  /// In en, this message translates to:
  /// **'No favourites to export yet.'**
  String get wallpaperFavouriteExportEmpty;

  /// Error shown when favourites cannot be exported.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t export favourites. Try again.'**
  String get wallpaperFavouriteExportError;

  /// Guest prompt to sign in and sync favourites across devices.
  ///
  /// In en, this message translates to:
  /// **'Sign in to keep them on every device'**
  String get wallpaperFavouriteGuestPrompt;

  /// Error state title when favourites cannot be loaded.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your favourites'**
  String get wallpaperFavouriteLoadError;

  /// Accessibility label for the favourites actions menu.
  ///
  /// In en, this message translates to:
  /// **'More favourites actions'**
  String get wallpaperFavouriteMoreActions;

  /// Empty state title when no favourites match filters.
  ///
  /// In en, this message translates to:
  /// **'No matching favourites'**
  String get wallpaperFavouriteNoMatch;

  /// Status shown when a favourite did not sync.
  ///
  /// In en, this message translates to:
  /// **'Not synced'**
  String get wallpaperFavouriteNotSynced;

  /// Notice that saved favourites are shown after refresh fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t refresh favourites. Showing your saved list.'**
  String get wallpaperFavouriteRefreshFallback;

  /// Action to remove an unavailable favourite.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get wallpaperFavouriteRemove;

  /// Action to remove selected wallpapers from favourites.
  ///
  /// In en, this message translates to:
  /// **'Remove from favourites'**
  String get wallpaperFavouriteRemoveAction;

  /// Error shown when selected favourites cannot be removed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t remove favourites. Try again.'**
  String get wallpaperFavouriteRemoveError;

  /// Undo notice after removing favourites.
  ///
  /// In en, this message translates to:
  /// **'Removed {count, plural, one{1 favourite} other{{count} favourites}}'**
  String wallpaperFavouriteRemovedMany(int count);

  /// Undo notice after removing one favourite.
  ///
  /// In en, this message translates to:
  /// **'Removed from favourites'**
  String get wallpaperFavouriteRemovedOne;

  /// Confirmation shown after removing a wallpaper from favourites.
  ///
  /// In en, this message translates to:
  /// **'Removed from favourites.'**
  String get wallpaperFavouriteRemovedToast;

  /// Error shown when an undo action cannot restore favourites.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t restore favourites.'**
  String get wallpaperFavouriteRestoreError;

  /// Search field hint in the favourites list.
  ///
  /// In en, this message translates to:
  /// **'Search by creator or category'**
  String get wallpaperFavouriteSearchHint;

  /// Hint that setting multiple selected favourites uses the first selected wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Set uses the first one you picked'**
  String get wallpaperFavouriteSetUsesFirst;

  /// Error shown when selected favourites cannot be shared.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t share. Try again.'**
  String get wallpaperFavouriteShareError;

  /// Sort favourites by oldest first.
  ///
  /// In en, this message translates to:
  /// **'Oldest'**
  String get wallpaperFavouriteSortOldest;

  /// Sort favourites by recently added.
  ///
  /// In en, this message translates to:
  /// **'Recently added'**
  String get wallpaperFavouriteSortRecentlyAdded;

  /// Sort favourites by source.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get wallpaperFavouriteSortSource;

  /// Accessibility label and tooltip for the heart on a wallpaper already in the user's favourites.
  ///
  /// In en, this message translates to:
  /// **'In your favourites'**
  String get wallpaperFavouriteStatus;

  /// Help text when no favourites match current filters.
  ///
  /// In en, this message translates to:
  /// **'Try a different search or source.'**
  String get wallpaperFavouriteTryDifferent;

  /// Message shown when an old favourite cannot be opened.
  ///
  /// In en, this message translates to:
  /// **'This favourite is from an older version and cannot be opened. Press and hold to remove it.'**
  String get wallpaperFavouriteUnavailableLegacy;

  /// Status shown while a favourite waits to sync.
  ///
  /// In en, this message translates to:
  /// **'Waiting to sync'**
  String get wallpaperFavouriteWaitingSync;

  /// Title of the favourites screen.
  ///
  /// In en, this message translates to:
  /// **'Favourites'**
  String get wallpaperFavouritesTitle;

  /// Wallpaper and feed interface text: wallpaperFeedAnnouncement.
  ///
  /// In en, this message translates to:
  /// **'Announcement'**
  String get wallpaperFeedAnnouncement;

  /// Message shown after the user has seen all available personalized wallpapers.
  ///
  /// In en, this message translates to:
  /// **'Pull down to refresh. New picks will land here.'**
  String get wallpaperFeedCaughtUpBody;

  /// Title shown when there are no more personalized wallpapers to show.
  ///
  /// In en, this message translates to:
  /// **'You are all caught up'**
  String get wallpaperFeedCaughtUpTitle;

  /// Wallpaper and feed interface text: wallpaperFeedClearHistoryError.
  ///
  /// In en, this message translates to:
  /// **'Could not clear history. Try again.'**
  String get wallpaperFeedClearHistoryError;

  /// Wallpaper and feed interface text: wallpaperFeedDiscovery.
  ///
  /// In en, this message translates to:
  /// **'Discovery'**
  String get wallpaperFeedDiscovery;

  /// Wallpaper and feed interface text: wallpaperFeedEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Follow creators or choose interests so we can surface more of what you like.'**
  String get wallpaperFeedEmptyBody;

  /// Wallpaper and feed interface text: wallpaperFeedEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Shape this feed'**
  String get wallpaperFeedEmptyTitle;

  /// Empty-state title when a signed-in user follows no creators.
  ///
  /// In en, this message translates to:
  /// **'Follow creators to see their new wallpapers here'**
  String get wallpaperFeedFollowingEmptyTitle;

  /// Error title when the Following feed cannot load.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your following feed'**
  String get wallpaperFeedFollowingLoadError;

  /// Error title when the Latest feed cannot load.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load the latest wallpapers'**
  String get wallpaperFeedLatestLoadError;

  /// Wallpaper and feed interface text: wallpaperFeedLearnedFromYou.
  ///
  /// In en, this message translates to:
  /// **'Learned from you'**
  String get wallpaperFeedLearnedFromYou;

  /// Wallpaper and feed interface text: wallpaperFeedLearningEmpty.
  ///
  /// In en, this message translates to:
  /// **'Open, save and set walls to teach your feed.'**
  String get wallpaperFeedLearningEmpty;

  /// Wallpaper and feed interface text: wallpaperFeedLearningHistoryCleared.
  ///
  /// In en, this message translates to:
  /// **'Learning history cleared'**
  String get wallpaperFeedLearningHistoryCleared;

  /// Title shown when the personalized feed cannot be loaded.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your feed'**
  String get wallpaperFeedLoadError;

  /// Wallpaper and feed interface text: wallpaperFeedLoadMoreError.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load more. Try again'**
  String get wallpaperFeedLoadMoreError;

  /// Personalized feed discovery mix option: Adventurous.
  ///
  /// In en, this message translates to:
  /// **'Adventurous'**
  String get wallpaperFeedMixAdventurous;

  /// Wallpaper and feed interface text: wallpaperFeedMixAdventurousDescription.
  ///
  /// In en, this message translates to:
  /// **'More walls from outside your taste.'**
  String get wallpaperFeedMixAdventurousDescription;

  /// Personalized feed discovery mix option: Balanced.
  ///
  /// In en, this message translates to:
  /// **'Balanced'**
  String get wallpaperFeedMixBalanced;

  /// Wallpaper and feed interface text: wallpaperFeedMixBalancedDescription.
  ///
  /// In en, this message translates to:
  /// **'Your taste, with a few surprises.'**
  String get wallpaperFeedMixBalancedDescription;

  /// Personalized feed discovery mix option: Familiar.
  ///
  /// In en, this message translates to:
  /// **'Familiar'**
  String get wallpaperFeedMixFamiliar;

  /// Wallpaper and feed interface text: wallpaperFeedMixFamiliarDescription.
  ///
  /// In en, this message translates to:
  /// **'Mostly what you already love.'**
  String get wallpaperFeedMixFamiliarDescription;

  /// Wallpaper and feed interface text: wallpaperFeedPickAtLeast.
  ///
  /// In en, this message translates to:
  /// **'Pick at least {count}'**
  String wallpaperFeedPickAtLeast(int count);

  /// Wallpaper and feed interface text: wallpaperFeedPickedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} picked'**
  String wallpaperFeedPickedCount(int count);

  /// Empty-state title when the Popular feed has no wallpapers.
  ///
  /// In en, this message translates to:
  /// **'No popular wallpapers yet'**
  String get wallpaperFeedPopularEmptyTitle;

  /// Error title when the Popular feed cannot load.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load popular wallpapers'**
  String get wallpaperFeedPopularLoadError;

  /// Empty-state hint to refresh the Latest or Popular wallpaper feed.
  ///
  /// In en, this message translates to:
  /// **'Pull down to refresh.'**
  String get wallpaperFeedPullToRefresh;

  /// Error shown when refreshing the personalized feed fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t refresh your feed.'**
  String get wallpaperFeedRefreshError;

  /// Wallpaper and feed interface text: wallpaperFeedSaveError.
  ///
  /// In en, this message translates to:
  /// **'Could not save feed settings. Try again.'**
  String get wallpaperFeedSaveError;

  /// Home feed tab interface text: Double tap to open feed settings.
  ///
  /// In en, this message translates to:
  /// **'Double tap to open feed settings'**
  String get wallpaperFeedSettingsHint;

  /// Wallpaper and feed interface text: wallpaperFeedStartingPoints.
  ///
  /// In en, this message translates to:
  /// **'Starting points'**
  String get wallpaperFeedStartingPoints;

  /// Home feed tab interface text: Following.
  ///
  /// In en, this message translates to:
  /// **'Following'**
  String get wallpaperFeedTabFollowing;

  /// Home feed tab interface text: For you.
  ///
  /// In en, this message translates to:
  /// **'For you'**
  String get wallpaperFeedTabForYou;

  /// Home feed tab interface text: Latest.
  ///
  /// In en, this message translates to:
  /// **'Latest'**
  String get wallpaperFeedTabLatest;

  /// Home feed tab interface text: Popular.
  ///
  /// In en, this message translates to:
  /// **'Popular'**
  String get wallpaperFeedTabPopular;

  /// Home feed tab interface text: Trending.
  ///
  /// In en, this message translates to:
  /// **'Trending'**
  String get wallpaperFeedTabTrending;

  /// Wallpaper and feed interface text: wallpaperFeedTuneDescription.
  ///
  /// In en, this message translates to:
  /// **'Prism learns from what you open, save and set.'**
  String get wallpaperFeedTuneDescription;

  /// Wallpaper and feed interface text: wallpaperFeedTuneTitle.
  ///
  /// In en, this message translates to:
  /// **'Tune your feed'**
  String get wallpaperFeedTuneTitle;

  /// Home feed tab interface text: Updating.
  ///
  /// In en, this message translates to:
  /// **'Updating'**
  String get wallpaperFeedUpdating;

  /// Title shown when a wallpaper feed cannot be loaded.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load wallpapers'**
  String get wallpaperFeedWallsLoadError;

  /// Confirmation after asking to see fewer similar wallpapers.
  ///
  /// In en, this message translates to:
  /// **'You\'ll see fewer wallpapers like this.'**
  String get wallpaperFewerLikeThisConfirmation;

  /// Wallpaper and feed interface text: wallpaperFewerLikeThisUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get wallpaperFewerLikeThisUndo;

  /// Explanation shown when a downloaded wallpaper file is unavailable.
  ///
  /// In en, this message translates to:
  /// **'The file may have been moved or deleted.'**
  String get wallpaperFileMovedOrDeleted;

  /// Coin shortfall message for applying a premium wallpaper filter.
  ///
  /// In en, this message translates to:
  /// **'Applying this filter costs {coins} coins. You need {missing} more coins.'**
  String wallpaperFilterApplyCost(int coins, int missing);

  /// Label for the blur adjustment slider.
  ///
  /// In en, this message translates to:
  /// **'Blur'**
  String get wallpaperFilterBlur;

  /// Label for the brightness adjustment slider.
  ///
  /// In en, this message translates to:
  /// **'Brightness'**
  String get wallpaperFilterBrightness;

  /// Label for the edge image effect.
  ///
  /// In en, this message translates to:
  /// **'Edge'**
  String get wallpaperFilterEffectEdge;

  /// Label for the emboss image effect.
  ///
  /// In en, this message translates to:
  /// **'Emboss'**
  String get wallpaperFilterEffectEmboss;

  /// Label for the high pass image effect.
  ///
  /// In en, this message translates to:
  /// **'High Pass'**
  String get wallpaperFilterEffectHighPass;

  /// Label for the sharpen image effect.
  ///
  /// In en, this message translates to:
  /// **'Sharpen'**
  String get wallpaperFilterEffectSharpen;

  /// Wallpaper interface text: wallpaperFilterHoldToCompare.
  ///
  /// In en, this message translates to:
  /// **'Hold to compare'**
  String get wallpaperFilterHoldToCompare;

  /// Label for the hue adjustment slider.
  ///
  /// In en, this message translates to:
  /// **'Hue'**
  String get wallpaperFilterHue;

  /// Label for the lightness adjustment slider.
  ///
  /// In en, this message translates to:
  /// **'Lightness'**
  String get wallpaperFilterLightness;

  /// Wallpaper interface text: wallpaperFilterLightnessUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Lightness is unavailable on this device.'**
  String get wallpaperFilterLightnessUnavailable;

  /// Wallpaper interface text: wallpaperFilterNeedCoins.
  ///
  /// In en, this message translates to:
  /// **'Need coins for premium filter'**
  String get wallpaperFilterNeedCoins;

  /// Wallpaper interface text: wallpaperFilterOriginal.
  ///
  /// In en, this message translates to:
  /// **'Original'**
  String get wallpaperFilterOriginal;

  /// Label for the saturation adjustment slider.
  ///
  /// In en, this message translates to:
  /// **'Saturation'**
  String get wallpaperFilterSaturation;

  /// Error shown when an edited wallpaper cannot be saved.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save wallpaper. Please retry!'**
  String get wallpaperFilterSaveError;

  /// Tab label for the wallpaper adjustment panel.
  ///
  /// In en, this message translates to:
  /// **'Adjust'**
  String get wallpaperFilterTabAdjustments;

  /// Tab label for the wallpaper filter selection panel.
  ///
  /// In en, this message translates to:
  /// **'Filters'**
  String get wallpaperFilterTabFilters;

  /// Confirmation shown after spending coins to unlock a premium filter.
  ///
  /// In en, this message translates to:
  /// **'Premium filter unlocked for this edit (-{coins} coins).'**
  String wallpaperFilterUnlocked(int coins);

  /// Tab label for the wallpaper crop panel.
  ///
  /// In en, this message translates to:
  /// **'Crop'**
  String get wallpaperFilterTabCrop;

  /// Crop shape preset that allows any aspect ratio.
  ///
  /// In en, this message translates to:
  /// **'Free'**
  String get wallpaperCropPresetFree;

  /// Crop shape preset that matches this device screen.
  ///
  /// In en, this message translates to:
  /// **'This phone'**
  String get wallpaperCropPresetPhone;

  /// Crop shape preset with a 9:16 portrait ratio.
  ///
  /// In en, this message translates to:
  /// **'9:16'**
  String get wallpaperCropPresetPortrait;

  /// Crop shape preset with a 1:1 square ratio.
  ///
  /// In en, this message translates to:
  /// **'1:1'**
  String get wallpaperCropPresetSquare;

  /// Crop shape preset with a 16:9 desktop ratio.
  ///
  /// In en, this message translates to:
  /// **'16:9 desktop'**
  String get wallpaperCropPresetLandscape;

  /// Crop shape preset that covers the whole image.
  ///
  /// In en, this message translates to:
  /// **'Original'**
  String get wallpaperCropPresetOriginal;

  /// Tooltip for the button that rotates the crop by 90 degrees.
  ///
  /// In en, this message translates to:
  /// **'Rotate 90°'**
  String get wallpaperCropRotate;

  /// Tooltip for the button that resets the crop.
  ///
  /// In en, this message translates to:
  /// **'Reset crop'**
  String get wallpaperCropReset;

  /// Screen reader label for the crop frame.
  ///
  /// In en, this message translates to:
  /// **'Crop area'**
  String get wallpaperCropArea;

  /// Size of the crop area in pixels.
  ///
  /// In en, this message translates to:
  /// **'{width} × {height} px'**
  String wallpaperCropSize(int width, int height);

  /// Screen reader label for the top-left crop handle.
  ///
  /// In en, this message translates to:
  /// **'Top-left corner'**
  String get wallpaperCropCornerTopLeft;

  /// Screen reader label for the top-right crop handle.
  ///
  /// In en, this message translates to:
  /// **'Top-right corner'**
  String get wallpaperCropCornerTopRight;

  /// Screen reader label for the bottom-left crop handle.
  ///
  /// In en, this message translates to:
  /// **'Bottom-left corner'**
  String get wallpaperCropCornerBottomLeft;

  /// Screen reader label for the bottom-right crop handle.
  ///
  /// In en, this message translates to:
  /// **'Bottom-right corner'**
  String get wallpaperCropCornerBottomRight;

  /// Error shown when saving an edited wallpaper takes too long.
  ///
  /// In en, this message translates to:
  /// **'Saving took too long. Try a smaller crop or fewer filters.'**
  String get wallpaperExportTimedOut;

  /// Wallpaper placement fit option that fills empty areas with a blur.
  ///
  /// In en, this message translates to:
  /// **'Fit with blur'**
  String get wallpaperFitBlur;

  /// Wallpaper placement fit option that fills empty areas with a colour.
  ///
  /// In en, this message translates to:
  /// **'Fit with colour'**
  String get wallpaperFitColour;

  /// Wallpaper placement fit option that fills the screen.
  ///
  /// In en, this message translates to:
  /// **'Fill'**
  String get wallpaperFitFill;

  /// Generic error shown when a wallpaper operation fails unexpectedly.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong!'**
  String get wallpaperGenericError;

  /// Wallpaper detail action to return to the previous screen.
  ///
  /// In en, this message translates to:
  /// **'Go back'**
  String get wallpaperGoBack;

  /// Confirmation after reducing similar wallpaper recommendations.
  ///
  /// In en, this message translates to:
  /// **'Got it. You\'ll see fewer like this.'**
  String get wallpaperGotItFewerLikeThis;

  /// Accessibility label and action that hides the buttons: on the wallpaper preview, and on the wallpaper detail screen where it also hides the system bars.
  ///
  /// In en, this message translates to:
  /// **'Hide controls'**
  String get wallpaperHidePreviewControls;

  /// Target label when a wallpaper is set on both screens.
  ///
  /// In en, this message translates to:
  /// **'Both screens'**
  String get wallpaperHistoryBothScreens;

  /// Label for a wallpaper currently set on a device screen.
  ///
  /// In en, this message translates to:
  /// **'Current'**
  String get wallpaperHistoryCurrent;

  /// Prefix used in an accessibility description for a currently set wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Current. '**
  String get wallpaperHistoryCurrentPrefix;

  /// Empty state description for wallpaper history.
  ///
  /// In en, this message translates to:
  /// **'Wallpapers you set will show up here, so you can set them again.'**
  String get wallpaperHistoryEmptyBody;

  /// Empty state title for wallpaper history.
  ///
  /// In en, this message translates to:
  /// **'No wallpapers yet'**
  String get wallpaperHistoryEmptyTitle;

  /// Action to remove a wallpaper from history.
  ///
  /// In en, this message translates to:
  /// **'Remove from history'**
  String get wallpaperHistoryRemoveAction;

  /// Accessible name for the Prism logo.
  ///
  /// In en, this message translates to:
  /// **'Prism'**
  String get wallpaperHomeAppName;

  /// Accessibility hint describing wallpaper image gestures.
  ///
  /// In en, this message translates to:
  /// **'Hold for favourite, share, and reset actions. Scroll for details.'**
  String get wallpaperImageSemanticHint;

  /// Accessibility action on the wallpaper detail card that shows the previous wallpaper of the feed it was opened from.
  ///
  /// In en, this message translates to:
  /// **'Previous wallpaper'**
  String get wallpaperPreviousInFeed;

  /// Accessibility action on the wallpaper detail card that shows the next wallpaper of the feed it was opened from.
  ///
  /// In en, this message translates to:
  /// **'Next wallpaper'**
  String get wallpaperNextInFeed;

  /// Accessibility label for the wallpaper image.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper'**
  String get wallpaperImageSemanticLabel;

  /// Small hint shown once on the wallpaper detail screen. A tap on the wallpaper hides every button and the system bars.
  ///
  /// In en, this message translates to:
  /// **'Tap to hide controls'**
  String get wallpaperImmersiveHint;

  /// Message shown when the user lacks coins for an auto-rotate pass.
  ///
  /// In en, this message translates to:
  /// **'Not enough coins. Earn coins in Rewards.'**
  String get wallpaperInsufficientCoins;

  /// Accessibility label for a learned wallpaper interest and its strength.
  ///
  /// In en, this message translates to:
  /// **'Learned: {label}, {percent} percent'**
  String wallpaperInterestLearnedLabel(String label, int percent);

  /// Accessibility label for an interest tile and whether it is selected.
  ///
  /// In en, this message translates to:
  /// **'Interest: {name}, {selection}'**
  String wallpaperInterestSelectedLabel(String name, String selection);

  /// Wallpaper title or recommendation text: wallpaperLandscapeCrop.
  ///
  /// In en, this message translates to:
  /// **'Landscape wallpaper: the sides will be cropped'**
  String get wallpaperLandscapeCrop;

  /// Wallpaper and feed interface text: wallpaperLibraryCollections.
  ///
  /// In en, this message translates to:
  /// **'Collections'**
  String get wallpaperLibraryCollections;

  /// Downloads tab label in the library.
  ///
  /// In en, this message translates to:
  /// **'Downloads'**
  String get wallpaperLibraryDownloads;

  /// Favourites tab label in the library.
  ///
  /// In en, this message translates to:
  /// **'Favourites'**
  String get wallpaperLibraryFavourites;

  /// History tab label in the library.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get wallpaperLibraryHistory;

  /// Library screen title.
  ///
  /// In en, this message translates to:
  /// **'Library'**
  String get wallpaperLibraryTitle;

  /// Wallpaper interface text: wallpaperLive.
  ///
  /// In en, this message translates to:
  /// **'Live'**
  String get wallpaperLive;

  /// Confirmation after successfully setting a live wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Live wallpaper set.'**
  String get wallpaperLiveApplied;

  /// Accessibility description for the live photo preview.
  ///
  /// In en, this message translates to:
  /// **'{style} preview'**
  String wallpaperLiveApplyPhotoDescription(String style);

  /// Live wallpaper setting to save battery.
  ///
  /// In en, this message translates to:
  /// **'Battery saver'**
  String get wallpaperLiveBatterySaver;

  /// Action to choose a different video for a live wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Choose another video'**
  String get wallpaperLiveChooseAnotherVideo;

  /// Action to choose a video for a live wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Choose a video'**
  String get wallpaperLiveChooseVideo;

  /// Instruction to confirm a live wallpaper in Android's system preview.
  ///
  /// In en, this message translates to:
  /// **'Confirm in the system preview.'**
  String get wallpaperLiveConfirmPreview;

  /// Snackbar after Apply when the user picked Home. Tells them which choice to make in Android's live wallpaper preview.
  ///
  /// In en, this message translates to:
  /// **'In the preview, tap Set wallpaper, then Home screen.'**
  String get wallpaperLiveConfirmHome;

  /// Snackbar after Apply when the user picked Lock. Tells them which choice to make in Android's live wallpaper preview.
  ///
  /// In en, this message translates to:
  /// **'In the preview, tap Set wallpaper, then Lock screen.'**
  String get wallpaperLiveConfirmLock;

  /// Snackbar after Apply when the user picked Both. Tells them which choice to make in Android's live wallpaper preview.
  ///
  /// In en, this message translates to:
  /// **'In the preview, tap Set wallpaper, then Home screen and lock screen.'**
  String get wallpaperLiveConfirmBoth;

  /// Snackbar after Apply on Android 15 or older, where one live wallpaper always covers both screens.
  ///
  /// In en, this message translates to:
  /// **'Confirm in the system preview. This phone shows the same live wall on both screens.'**
  String get wallpaperLiveSameWallBothScreens;

  /// After the user returns from the preview: the live style each screen shows. Each value is a style name, or wallpaperLiveScreenOther, or wallpaperLiveScreenPrismWall.
  ///
  /// In en, this message translates to:
  /// **'Home screen: {home}. Lock screen: {lock}.'**
  String wallpaperLiveScreensResult(String home, String lock);

  /// Value for wallpaperLiveScreensResult when the screen does not show a Prism live wall. Lower case, it sits inside a sentence.
  ///
  /// In en, this message translates to:
  /// **'another wallpaper'**
  String get wallpaperLiveScreenOther;

  /// Value for wallpaperLiveScreensResult when the screen shows a Prism live wall whose style is unknown. Lower case.
  ///
  /// In en, this message translates to:
  /// **'a Prism live wall'**
  String get wallpaperLiveScreenPrismWall;

  /// Button after the Lock screen got a live wall. Lets the user choose a different wall for the Home screen.
  ///
  /// In en, this message translates to:
  /// **'Pick a wall for the Home screen'**
  String get wallpaperLivePickForHome;

  /// Button after the Home screen got a live wall. Lets the user choose a different wall for the Lock screen.
  ///
  /// In en, this message translates to:
  /// **'Pick a wall for the Lock screen'**
  String get wallpaperLivePickForLock;

  /// Title shown when the selected live wallpaper mode is unsupported.
  ///
  /// In en, this message translates to:
  /// **'Not available on this device'**
  String get wallpaperLiveDeviceUnavailable;

  /// Generic error shown when a live wallpaper cannot be set.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t set the live wallpaper. Try again.'**
  String get wallpaperLiveErrorGeneric;

  /// Error shown when an image exceeds live wallpaper size limits.
  ///
  /// In en, this message translates to:
  /// **'That image is too large for a live wallpaper.'**
  String get wallpaperLiveErrorImageTooLarge;

  /// Error shown when a live wallpaper operation runs out of memory.
  ///
  /// In en, this message translates to:
  /// **'Not enough memory. Close other apps and try again.'**
  String get wallpaperLiveErrorMemory;

  /// Error shown when wallpaper changes are restricted on the device.
  ///
  /// In en, this message translates to:
  /// **'Your device or work profile does not allow wallpaper changes.'**
  String get wallpaperLiveErrorNotAllowed;

  /// Error shown when Prism cannot read a live wallpaper file due to permissions.
  ///
  /// In en, this message translates to:
  /// **'Prism does not have permission to read that file.'**
  String get wallpaperLiveErrorPermission;

  /// Error shown when the Android live wallpaper preview cannot open.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open the system preview.'**
  String get wallpaperLiveErrorPreview;

  /// Error shown when a live wallpaper file cannot be read.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read the file. Try again.'**
  String get wallpaperLiveErrorReadFile;

  /// Error shown when a shader live wallpaper style cannot start.
  ///
  /// In en, this message translates to:
  /// **'This device could not start that style. Try another one.'**
  String get wallpaperLiveErrorStyle;

  /// Error shown when a live wallpaper operation times out.
  ///
  /// In en, this message translates to:
  /// **'Timed out. Check your connection and try again.'**
  String get wallpaperLiveErrorTimeout;

  /// Error shown when a live wallpaper file exceeds device size limits.
  ///
  /// In en, this message translates to:
  /// **'That file is too large for a live wallpaper.'**
  String get wallpaperLiveErrorTooLarge;

  /// Error shown when a video cannot be used as a live wallpaper.
  ///
  /// In en, this message translates to:
  /// **'That video cannot be played as a wallpaper. Try another clip.'**
  String get wallpaperLiveErrorVideo;

  /// Video live wallpaper frame rate setting.
  ///
  /// In en, this message translates to:
  /// **'{fps} frames per second'**
  String wallpaperLiveFps(int fps);

  /// Accessibility description for the live gradient preview.
  ///
  /// In en, this message translates to:
  /// **'{style} preview'**
  String wallpaperLiveGradientDescription(String style);

  /// Accessibility description for a gradient colour swatch.
  ///
  /// In en, this message translates to:
  /// **'Gradient colour {index} of {count}'**
  String wallpaperLiveGradientSwatch(String index, String count);

  /// Instruction shown when Android needs Prism to stay open while setting a live wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Keep Prism open and try again.'**
  String get wallpaperLiveKeepPrismOpen;

  /// Live wallpaper mode using a gradient.
  ///
  /// In en, this message translates to:
  /// **'Gradients'**
  String get wallpaperLiveModeGradients;

  /// Live wallpaper mode using a photo.
  ///
  /// In en, this message translates to:
  /// **'Make it live'**
  String get wallpaperLiveModePhoto;

  /// Live wallpaper mode using a video.
  ///
  /// In en, this message translates to:
  /// **'Video'**
  String get wallpaperLiveModeVideo;

  /// Accessibility label when the user has not chosen a video.
  ///
  /// In en, this message translates to:
  /// **'No video chosen'**
  String get wallpaperLiveNoVideo;

  /// Instruction for confirming a live wallpaper in Android's system preview.
  ///
  /// In en, this message translates to:
  /// **'Android opens a preview. Tap Set wallpaper there.'**
  String get wallpaperLivePreviewInstruction;

  /// Message shown when a live wallpaper style requires Prism Pro.
  ///
  /// In en, this message translates to:
  /// **'This style is part of Prism Pro.'**
  String get wallpaperLiveProStyleRequired;

  /// Action to set the selected live wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Set live wallpaper'**
  String get wallpaperLiveSetAction;

  /// Explanation shown when shader wallpapers are unsupported.
  ///
  /// In en, this message translates to:
  /// **'This device cannot run shader live wallpapers. Try Video.'**
  String get wallpaperLiveShaderUnsupported;

  /// Name of the Aurora live wallpaper gradient style.
  ///
  /// In en, this message translates to:
  /// **'Aurora'**
  String get wallpaperLiveStyleAurora;

  /// Description of the Aurora live wallpaper gradient style.
  ///
  /// In en, this message translates to:
  /// **'Soft ribbons of colour.'**
  String get wallpaperLiveStyleAuroraDescription;

  /// Name of the Breathe live wallpaper motion style.
  ///
  /// In en, this message translates to:
  /// **'Breathe'**
  String get wallpaperLiveStyleBreathe;

  /// Description of the Breathe live wallpaper motion style.
  ///
  /// In en, this message translates to:
  /// **'A gentle pulse, in and out.'**
  String get wallpaperLiveStyleBreatheDescription;

  /// Name of the Drift live wallpaper motion style.
  ///
  /// In en, this message translates to:
  /// **'Drift'**
  String get wallpaperLiveStyleDrift;

  /// Description of the Drift live wallpaper motion style.
  ///
  /// In en, this message translates to:
  /// **'Slow pan and zoom. Follows your home screen swipes.'**
  String get wallpaperLiveStyleDriftDescription;

  /// Name of the Mesh live wallpaper gradient style.
  ///
  /// In en, this message translates to:
  /// **'Mesh'**
  String get wallpaperLiveStyleMesh;

  /// Description of the Mesh live wallpaper gradient style.
  ///
  /// In en, this message translates to:
  /// **'Blended colour that slowly shifts.'**
  String get wallpaperLiveStyleMeshDescription;

  /// Name of the Plasma live wallpaper gradient style.
  ///
  /// In en, this message translates to:
  /// **'Plasma'**
  String get wallpaperLiveStylePlasma;

  /// Description of the Plasma live wallpaper gradient style.
  ///
  /// In en, this message translates to:
  /// **'Smooth, flowing colour.'**
  String get wallpaperLiveStylePlasmaDescription;

  /// Name of the Ripple live wallpaper motion style.
  ///
  /// In en, this message translates to:
  /// **'Ripple'**
  String get wallpaperLiveStyleRipple;

  /// Description of the Ripple live wallpaper motion style.
  ///
  /// In en, this message translates to:
  /// **'Water rings that spread from your touch.'**
  String get wallpaperLiveStyleRippleDescription;

  /// Name of the Shimmer live wallpaper motion style.
  ///
  /// In en, this message translates to:
  /// **'Shimmer'**
  String get wallpaperLiveStyleShimmer;

  /// Description of the Shimmer live wallpaper motion style.
  ///
  /// In en, this message translates to:
  /// **'A soft sweep of light.'**
  String get wallpaperLiveStyleShimmerDescription;

  /// Live wallpaper style that moves the photo in depth as you swipe home screens and tilt the phone.
  ///
  /// In en, this message translates to:
  /// **'3D'**
  String get wallpaperLiveStyleDepth;

  /// Description of the 3D live wallpaper style.
  ///
  /// In en, this message translates to:
  /// **'The photo moves in depth as you swipe your home screens and tilt your phone.'**
  String get wallpaperLiveStyleDepthDescription;

  /// Name of the Starfield live wallpaper gradient style.
  ///
  /// In en, this message translates to:
  /// **'Starfield'**
  String get wallpaperLiveStyleStarfield;

  /// Description of the Starfield live wallpaper gradient style.
  ///
  /// In en, this message translates to:
  /// **'Twinkling stars on pure black.'**
  String get wallpaperLiveStyleStarfieldDescription;

  /// Confirmation that a paid live wallpaper style was unlocked.
  ///
  /// In en, this message translates to:
  /// **'{style} is unlocked for 7 days.'**
  String wallpaperLiveStyleUnlocked(String style);

  /// Name of the Waves live wallpaper gradient style.
  ///
  /// In en, this message translates to:
  /// **'Waves'**
  String get wallpaperLiveStyleWaves;

  /// Description of the Waves live wallpaper gradient style.
  ///
  /// In en, this message translates to:
  /// **'Layered waves that roll.'**
  String get wallpaperLiveStyleWavesDescription;

  /// Error shown when a wallpaper image cannot be prepared for live use because download failed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t download the wallpaper. Check your connection and try again.'**
  String get wallpaperLiveTextureDownloadFailed;

  /// Error shown when a wallpaper image cannot be prepared for live use.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t prepare the wallpaper.'**
  String get wallpaperLiveTexturePrepareFailed;

  /// Error shown when a wallpaper image is too detailed for live rendering.
  ///
  /// In en, this message translates to:
  /// **'That wallpaper is too detailed to animate.'**
  String get wallpaperLiveTextureTooDetailed;

  /// Title of the live wallpapers screen.
  ///
  /// In en, this message translates to:
  /// **'Live wallpapers'**
  String get wallpaperLiveTitle;

  /// Explanation that live wallpapers need Android and OpenGL support.
  ///
  /// In en, this message translates to:
  /// **'They need an Android phone that supports OpenGL live wallpapers.'**
  String get wallpaperLiveUnavailableBody;

  /// Title shown when live wallpapers are unsupported on this device.
  ///
  /// In en, this message translates to:
  /// **'Live wallpapers are not available'**
  String get wallpaperLiveUnavailableTitle;

  /// Action label to unlock a live style with coins.
  ///
  /// In en, this message translates to:
  /// **'Unlock · {coins} coins'**
  String wallpaperLiveUnlockCoins(String coins);

  /// Error shown when a live wallpaper style cannot be unlocked.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t unlock {style}. Try again.'**
  String wallpaperLiveUnlockError(String style);

  /// Action to unlock a live style for seven days with coins.
  ///
  /// In en, this message translates to:
  /// **'Unlock {style} for 7 days · {coins} coins'**
  String wallpaperLiveUnlockStyleAction(String style, String coins);

  /// Description of paid style unlock options.
  ///
  /// In en, this message translates to:
  /// **'Unlock it for 7 days with coins, or get Prism Pro for every style.'**
  String get wallpaperLiveUnlockStyleBody;

  /// Title for unlocking a paid live wallpaper style.
  ///
  /// In en, this message translates to:
  /// **'{style} is a paid style'**
  String wallpaperLiveUnlockStyleTitle(String style);

  /// Error shown when the device cannot display live wallpapers.
  ///
  /// In en, this message translates to:
  /// **'This device cannot show live wallpapers.'**
  String get wallpaperLiveUnsupported;

  /// Accessibility label when a video has been chosen.
  ///
  /// In en, this message translates to:
  /// **'Chosen video'**
  String get wallpaperLiveVideoChosen;

  /// Details about video live wallpapers.
  ///
  /// In en, this message translates to:
  /// **'Plays on your home screen with the sound off. Up to 256 MB.'**
  String get wallpaperLiveVideoDescription;

  /// Error shown when the selected video cannot be read.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read that video. Pick it again.'**
  String get wallpaperLiveVideoReadFailed;

  /// Error shown when a selected video exceeds the supported file size.
  ///
  /// In en, this message translates to:
  /// **'That video is larger than 256 MB. Pick a shorter clip.'**
  String get wallpaperLiveVideoTooLarge;

  /// Explanation shown when video wallpapers are unsupported.
  ///
  /// In en, this message translates to:
  /// **'This device cannot play a video as a wallpaper.'**
  String get wallpaperLiveVideoUnsupported;

  /// Loading status shown while the wallpaper filter preview image loads.
  ///
  /// In en, this message translates to:
  /// **'Loading image'**
  String get wallpaperLoadingImage;

  /// Loading status shown while wallpaper details are being loaded.
  ///
  /// In en, this message translates to:
  /// **'Loading wallpaper'**
  String get wallpaperLoadingWallpaper;

  /// Wallpaper title or recommendation text: wallpaperLowResolutionScreen.
  ///
  /// In en, this message translates to:
  /// **'Low resolution for your screen'**
  String get wallpaperLowResolutionScreen;

  /// Accessibility label for applying a live wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Make it live'**
  String get wallpaperMakeItLive;

  /// Theme option to match the device accent colour.
  ///
  /// In en, this message translates to:
  /// **'Match system colour'**
  String get wallpaperMatchSystemColour;

  /// Wallpaper interface text: wallpaperMoreLikeThis.
  ///
  /// In en, this message translates to:
  /// **'More like this'**
  String get wallpaperMoreLikeThis;

  /// Collections tab label and accessibility name.
  ///
  /// In en, this message translates to:
  /// **'Collections'**
  String get wallpaperNavCollections;

  /// Home tab label and accessibility name.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get wallpaperNavHome;

  /// Rewards tab label and accessibility name.
  ///
  /// In en, this message translates to:
  /// **'Rewards'**
  String get wallpaperNavRewards;

  /// Search tab label and accessibility name.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get wallpaperNavSearch;

  /// Badge marking a newly added feature.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get wallpaperNew;

  /// Action to dismiss the notification permission explainer.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get wallpaperNotNow;

  /// Accessibility state for an item that is not selected.
  ///
  /// In en, this message translates to:
  /// **'not selected'**
  String get wallpaperNotSelected;

  /// Description of the benefits of enabling notifications.
  ///
  /// In en, this message translates to:
  /// **'One hand-picked wallpaper each morning, plus streak reminders. No spam.'**
  String get wallpaperNotificationPromptBody;

  /// Title for the notification permission explainer.
  ///
  /// In en, this message translates to:
  /// **'Get the Wall of the Day'**
  String get wallpaperNotificationPromptTitle;

  /// Accessibility label for the offline indicator.
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get wallpaperOffline;

  /// Explanation shown when the app version is no longer supported.
  ///
  /// In en, this message translates to:
  /// **'Version {version} is no longer supported. Update Prism to keep using it.'**
  String wallpaperOldVersionBody(String version);

  /// Action on the update screen that opens the APK download page. Shown only on installs that did not come from Google Play.
  ///
  /// In en, this message translates to:
  /// **'Download the latest version'**
  String get wallpaperOldVersionDownloadLatest;

  /// Title shown when the app version is no longer supported.
  ///
  /// In en, this message translates to:
  /// **'Time to update'**
  String get wallpaperOldVersionTitle;

  /// Wallpaper title or recommendation text: wallpaperOnPrism.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper on Prism'**
  String get wallpaperOnPrism;

  /// Error title shown when a wallpaper cannot be loaded for viewing or placement.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load this wallpaper'**
  String get wallpaperOpenError;

  /// Title shown when a downloaded wallpaper file cannot be opened.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open this wallpaper'**
  String get wallpaperOpenFileError;

  /// Accessibility label for the notifications button.
  ///
  /// In en, this message translates to:
  /// **'Open notifications'**
  String get wallpaperOpenNotifications;

  /// Filter label for wallpapers from another source.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get wallpaperOtherSource;

  /// Empty state title when the archive has no past picks.
  ///
  /// In en, this message translates to:
  /// **'No past picks yet'**
  String get wallpaperPastPicksEmpty;

  /// Error shown when past daily picks cannot be loaded.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load past picks'**
  String get wallpaperPastPicksLoadError;

  /// Title for the archive of past Wall of the Day picks.
  ///
  /// In en, this message translates to:
  /// **'Past picks'**
  String get wallpaperPastPicksTitle;

  /// Label for adjusting wallpaper dim level.
  ///
  /// In en, this message translates to:
  /// **'Dim'**
  String get wallpaperPlacementDim;

  /// Notice that wallpaper placement preview may differ by launcher.
  ///
  /// In en, this message translates to:
  /// **'Approximate. Your launcher may differ.'**
  String get wallpaperPositionApproximate;

  /// Accessibility label for premium content.
  ///
  /// In en, this message translates to:
  /// **'Premium'**
  String get wallpaperPremium;

  /// Wallpaper and feed interface text: wallpaperPremiumCollection.
  ///
  /// In en, this message translates to:
  /// **'Premium collection'**
  String get wallpaperPremiumCollection;

  /// Wallpaper and feed interface text: wallpaperPremiumCollectionNamed.
  ///
  /// In en, this message translates to:
  /// **'Premium collection, {name}'**
  String wallpaperPremiumCollectionNamed(String name);

  /// Preview mode option for the home screen.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get wallpaperPreviewHome;

  /// Home screen preview icon style: clear glass app icons (iOS).
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get wallpaperPreviewIconClear;

  /// Home screen preview icon style: dark app icons (iOS).
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get wallpaperPreviewIconDark;

  /// Home screen preview icon style: normal colourful app icons.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get wallpaperPreviewIconDefault;

  /// Accessibility label of the picker that changes how app icons look in the home screen preview.
  ///
  /// In en, this message translates to:
  /// **'Icon style'**
  String get wallpaperPreviewIconStyle;

  /// Home screen preview icon style: Android themed icons coloured from the wallpaper (Material You).
  ///
  /// In en, this message translates to:
  /// **'Themed'**
  String get wallpaperPreviewIconThemed;

  /// Home screen preview icon style: one-colour app icons tinted from the wallpaper (iOS).
  ///
  /// In en, this message translates to:
  /// **'Tinted'**
  String get wallpaperPreviewIconTinted;

  /// Preview mode option for the lock screen.
  ///
  /// In en, this message translates to:
  /// **'Lock'**
  String get wallpaperPreviewLock;

  /// Tooltip for the button that opens a full-screen preview of the wallpaper on a mock phone lock and home screen.
  ///
  /// In en, this message translates to:
  /// **'Preview on your screen'**
  String get wallpaperPreviewOnScreen;

  /// Button in the wallpaper preview that sets the wallpaper on the lock and home screens.
  ///
  /// In en, this message translates to:
  /// **'Set on both screens'**
  String get wallpaperPreviewSetBoth;

  /// Button in the wallpaper preview that sets the wallpaper on the home screen.
  ///
  /// In en, this message translates to:
  /// **'Set on home screen'**
  String get wallpaperPreviewSetHome;

  /// Button in the wallpaper preview that sets the wallpaper on the lock screen.
  ///
  /// In en, this message translates to:
  /// **'Set on lock screen'**
  String get wallpaperPreviewSetLock;

  /// Action to spend coins on a premium collection preview.
  ///
  /// In en, this message translates to:
  /// **'Unlock for 24 hours (-{cost})'**
  String wallpaperPreviewUnlock24Hours(int cost);

  /// Premium collection preview cost message.
  ///
  /// In en, this message translates to:
  /// **'Preview this premium collection for 24 hours for {cost} coins.'**
  String wallpaperPreviewUnlockCost(int cost);

  /// Premium collection preview cost message when a user needs more coins.
  ///
  /// In en, this message translates to:
  /// **'A 24 hour preview costs {cost} coins. You need {missing} more.'**
  String wallpaperPreviewUnlockCostMissing(int cost, int missing);

  /// Action to watch an ad and then unlock a premium collection preview.
  ///
  /// In en, this message translates to:
  /// **'{adOption} and unlock'**
  String wallpaperPreviewWatchAdUnlock(String adOption);

  /// Progress message shown while a wallpaper edit is exported.
  ///
  /// In en, this message translates to:
  /// **'Processing wallpaper'**
  String get wallpaperProcessing;

  /// Error shown when a creator profile link cannot be opened.
  ///
  /// In en, this message translates to:
  /// **'Could not open profile'**
  String get wallpaperProfileOpenError;

  /// Action to add a wallpaper quick tile to Android Quick Settings.
  ///
  /// In en, this message translates to:
  /// **'Add to Quick Settings'**
  String get wallpaperQuickAddAction;

  /// Description of the random favourite wallpaper quick tile.
  ///
  /// In en, this message translates to:
  /// **'Applies a random wallpaper from your favourites. Sign in and favourite some wallpapers first.'**
  String get wallpaperQuickFavouriteDescription;

  /// Title of the random favourite wallpaper quick tile.
  ///
  /// In en, this message translates to:
  /// **'Random favourite tile'**
  String get wallpaperQuickFavouriteTitle;

  /// Title of the instructions for manually adding a quick tile.
  ///
  /// In en, this message translates to:
  /// **'How to add a tile'**
  String get wallpaperQuickHowToTitle;

  /// Description of the category shuffle quick tile.
  ///
  /// In en, this message translates to:
  /// **'Tap the tile to apply a random wallpaper from the category you pick.'**
  String get wallpaperQuickShuffleDescription;

  /// Title of the quick tile that applies a random wallpaper from a category.
  ///
  /// In en, this message translates to:
  /// **'Shuffle wallpaper tile'**
  String get wallpaperQuickShuffleTitle;

  /// Second step for manually adding a Quick Settings tile.
  ///
  /// In en, this message translates to:
  /// **'Tap the pencil or edit icon.'**
  String get wallpaperQuickStepEdit;

  /// Final step for manually adding a Quick Settings tile.
  ///
  /// In en, this message translates to:
  /// **'Find the Prism tiles and drag them to your active tiles.'**
  String get wallpaperQuickStepFindPrism;

  /// First step for manually adding a Quick Settings tile.
  ///
  /// In en, this message translates to:
  /// **'Pull down the notification shade twice.'**
  String get wallpaperQuickStepShade;

  /// Quick tile target option for both screens.
  ///
  /// In en, this message translates to:
  /// **'Both'**
  String get wallpaperQuickTargetBoth;

  /// Quick tile target option for the home screen.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get wallpaperQuickTargetHome;

  /// Quick tile target option for the lock screen.
  ///
  /// In en, this message translates to:
  /// **'Lock'**
  String get wallpaperQuickTargetLock;

  /// Instructions shown when Prism cannot add the wallpaper tile directly.
  ///
  /// In en, this message translates to:
  /// **'Could not add the tile. Add it by hand from the Quick Settings edit screen.'**
  String get wallpaperQuickTileAddError;

  /// Confirmation after adding a wallpaper tile to Android Quick Settings.
  ///
  /// In en, this message translates to:
  /// **'Tile added to Quick Settings.'**
  String get wallpaperQuickTileAdded;

  /// Notice shown when the wallpaper tile is already in Android Quick Settings.
  ///
  /// In en, this message translates to:
  /// **'This tile is already in Quick Settings.'**
  String get wallpaperQuickTileAlreadyAdded;

  /// Notice when the user declines to add the wallpaper tile.
  ///
  /// In en, this message translates to:
  /// **'Tile not added. You can add it any time.'**
  String get wallpaperQuickTileNotAdded;

  /// Error shown when quick tile settings cannot be saved.
  ///
  /// In en, this message translates to:
  /// **'Could not save quick tile settings'**
  String get wallpaperQuickTileSaveError;

  /// Error state title when quick tile settings cannot be loaded.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your quick tiles'**
  String get wallpaperQuickTilesLoadError;

  /// Title of the Android quick tile settings screen.
  ///
  /// In en, this message translates to:
  /// **'Quick tiles'**
  String get wallpaperQuickTilesTitle;

  /// Description of the Wall of the Day quick tile.
  ///
  /// In en, this message translates to:
  /// **'Applies today\'s Wall of the Day. Open Prism once a day to cache the latest one.'**
  String get wallpaperQuickWotdDescription;

  /// Title of the Wall of the Day quick tile.
  ///
  /// In en, this message translates to:
  /// **'Wall of the Day tile'**
  String get wallpaperQuickWotdTitle;

  /// Wallpaper and feed interface text: wallpaperRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get wallpaperRefresh;

  /// Confirmation after removing a wallpaper from history.
  ///
  /// In en, this message translates to:
  /// **'Removed from history'**
  String get wallpaperRemovedFromHistory;

  /// Wallpaper interface text: wallpaperReport.
  ///
  /// In en, this message translates to:
  /// **'Report'**
  String get wallpaperReport;

  /// Action to reset wallpaper placement adjustments.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get wallpaperReset;

  /// Wallpaper and feed interface text: wallpaperSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get wallpaperSave;

  /// Shown in place of Set, Save, Download and Edit on a wallpaper that the server never gives out.
  ///
  /// In en, this message translates to:
  /// **'Streak exclusive. You can\'t save or set this one.'**
  String get wallpaperStreakExclusive;

  /// Wallpaper interface text: wallpaperSaveToPhotos.
  ///
  /// In en, this message translates to:
  /// **'Save to Photos'**
  String get wallpaperSaveToPhotos;

  /// Wallpaper interface text: wallpaperSavedOnDevice.
  ///
  /// In en, this message translates to:
  /// **'Saved on this device'**
  String get wallpaperSavedOnDevice;

  /// Wallpaper interface text: wallpaperSearchTag.
  ///
  /// In en, this message translates to:
  /// **'Search {tag}'**
  String wallpaperSearchTag(String tag);

  /// Action to view the Prism Pro offer.
  ///
  /// In en, this message translates to:
  /// **'See Prism Pro'**
  String get wallpaperSeePrismPro;

  /// Accessibility state for an item that is selected.
  ///
  /// In en, this message translates to:
  /// **'selected'**
  String get wallpaperSelected;

  /// Wallpaper and feed interface text: wallpaperServerUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Can\'t reach the servers'**
  String get wallpaperServerUnavailable;

  /// Message shown when a user session expires.
  ///
  /// In en, this message translates to:
  /// **'Your session ended. Sign in again.'**
  String get wallpaperSessionEnded;

  /// Wallpaper interface text: wallpaperSet.
  ///
  /// In en, this message translates to:
  /// **'Set'**
  String get wallpaperSet;

  /// Wallpaper menu action to set this wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Set as wallpaper'**
  String get wallpaperSetAsWallpaper;

  /// Wallpaper interface text: wallpaperSetCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Set once} other{Set {count} times}}'**
  String wallpaperSetCount(int count);

  /// Segment on the Set screen that targets the home screen.
  ///
  /// In en, this message translates to:
  /// **'Home screen'**
  String get setScreenTargetHome;

  /// Segment on the Set screen that targets the lock screen.
  ///
  /// In en, this message translates to:
  /// **'Lock screen'**
  String get setScreenTargetLock;

  /// Segment on the Set screen that targets the home and lock screens.
  ///
  /// In en, this message translates to:
  /// **'Both'**
  String get setScreenTargetBoth;

  /// Screen reader label for the group of target segments on the Set screen.
  ///
  /// In en, this message translates to:
  /// **'Where to set it'**
  String get setScreenTargetGroup;

  /// Check on the Set screen. When on, Set uses this screen next time without showing the Set screen.
  ///
  /// In en, this message translates to:
  /// **'Remember this choice'**
  String get setScreenRemember;

  /// Caption under "Remember this choice" when it is checked.
  ///
  /// In en, this message translates to:
  /// **'Set skips this screen next time. Touch and hold Set to come back.'**
  String get setScreenRememberHint;

  /// Button on the Set screen that opens the screen to pan, zoom, fit and dim the wallpaper. Also the title of that screen.
  ///
  /// In en, this message translates to:
  /// **'Adjust'**
  String get setScreenAdjust;

  /// Button on the Set screen that shows more ways to set the wallpaper.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get setScreenMore;

  /// Menu item on the Set screen. The current wallpaper goes on the home screen and the user picks a different one for the lock screen.
  ///
  /// In en, this message translates to:
  /// **'Use another wall for the lock screen'**
  String get setScreenPairLock;

  /// Button in the Adjust screen that opens the Android system editor to pick the exact area of the wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Open system editor'**
  String get setScreenOpenSystemEditor;

  /// Tooltip for the close button on the Set screen.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get setScreenClose;

  /// Action to share selected wallpapers.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get wallpaperShare;

  /// Wallpaper menu action to share its link.
  ///
  /// In en, this message translates to:
  /// **'Share link'**
  String get wallpaperShareLink;

  /// Section title for choosing wallpaper data in Shortcuts.
  ///
  /// In en, this message translates to:
  /// **'Pick what Prism sends'**
  String get wallpaperShortcutsChoosePrismData;

  /// Action to open Apple's Shortcuts app.
  ///
  /// In en, this message translates to:
  /// **'Open Shortcuts'**
  String get wallpaperShortcutsOpenAction;

  /// Message shown when the Shortcuts app cannot be opened.
  ///
  /// In en, this message translates to:
  /// **'Could not open Shortcuts. Open the app yourself.'**
  String get wallpaperShortcutsOpenError;

  /// Shortcuts source option for a random favourite wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Random favourite'**
  String get wallpaperShortcutsSourceFavourite;

  /// Shortcuts source option for the daily wallpaper pick.
  ///
  /// In en, this message translates to:
  /// **'Wall of the Day'**
  String get wallpaperShortcutsSourceWotd;

  /// Description of the Wall of the Day Shortcuts source.
  ///
  /// In en, this message translates to:
  /// **'Today\'s Prism pick. Download today\'s original in Prism first. When the daily pick changes, download the new original before running this source.'**
  String get wallpaperShortcutsSourceWotdDescription;

  /// Title of the iOS Shortcuts guide screen.
  ///
  /// In en, this message translates to:
  /// **'Change automatically'**
  String get wallpaperShortcutsTitle;

  /// Wallpaper menu action to reduce similar recommendations.
  ///
  /// In en, this message translates to:
  /// **'Show less like this'**
  String get wallpaperShowLessLikeThis;

  /// Accessibility label and action that shows the buttons again, on the wallpaper preview and on the wallpaper detail screen.
  ///
  /// In en, this message translates to:
  /// **'Show controls'**
  String get wallpaperShowPreviewControls;

  /// Action to sign in to Prism.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get wallpaperSignIn;

  /// Message shown when a signed-out user selects a premium filter.
  ///
  /// In en, this message translates to:
  /// **'Sign in to use premium filters with coins.'**
  String get wallpaperSignInForPremiumFilters;

  /// Wallpaper interface text: wallpaperSortDownloads.
  ///
  /// In en, this message translates to:
  /// **'Sort downloads'**
  String get wallpaperSortDownloads;

  /// Title shown when app startup fails.
  ///
  /// In en, this message translates to:
  /// **'Prism could not start'**
  String get wallpaperStartupFailed;

  /// Section title for choosing the dark theme accent colour.
  ///
  /// In en, this message translates to:
  /// **'Dark accent colour'**
  String get wallpaperThemeDarkAccent;

  /// Section title for dark theme choices.
  ///
  /// In en, this message translates to:
  /// **'Dark themes'**
  String get wallpaperThemeDarkThemes;

  /// Button label that sets a wallpaper color as the app accent.
  ///
  /// In en, this message translates to:
  /// **'Use as app accent'**
  String get wallpaperUseAsAppAccent;

  /// Snackbar message shown after the app accent changes from a wallpaper.
  ///
  /// In en, this message translates to:
  /// **'App accent updated'**
  String get wallpaperAppAccentUpdated;

  /// Section title for choosing the light theme accent colour.
  ///
  /// In en, this message translates to:
  /// **'Light accent colour'**
  String get wallpaperThemeLightAccent;

  /// Section title for light theme choices.
  ///
  /// In en, this message translates to:
  /// **'Light themes'**
  String get wallpaperThemeLightThemes;

  /// Dark app theme mode option.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get wallpaperThemeModeDark;

  /// Light app theme mode option.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get wallpaperThemeModeLight;

  /// App theme mode option that follows the system light or dark appearance.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get wallpaperThemeModeSystem;

  /// Setting that selects the app theme mode.
  ///
  /// In en, this message translates to:
  /// **'Theme Preference'**
  String get wallpaperThemePreference;

  /// Description of the app theme preference options.
  ///
  /// In en, this message translates to:
  /// **'Select your preferred theme mode. System mode automatically switches between light and dark depending on your device mode.'**
  String get wallpaperThemePreferenceDescription;

  /// Theme selection screen title.
  ///
  /// In en, this message translates to:
  /// **'Themes'**
  String get wallpaperThemeTitle;

  /// Wallpaper interface text: wallpaperTitle.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get wallpaperTitle;

  /// Empty-state title when no wallpapers are trending.
  ///
  /// In en, this message translates to:
  /// **'Nothing is trending yet'**
  String get wallpaperTrendingEmptyTitle;

  /// Title shown when trending wallpapers cannot be loaded.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load trending wallpapers'**
  String get wallpaperTrendingLoadError;

  /// Action to retry a failed wallpaper operation.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get wallpaperTryAgain;

  /// Action to turn off auto-rotate.
  ///
  /// In en, this message translates to:
  /// **'Turn off'**
  String get wallpaperTurnOff;

  /// Action to proceed to the system notification permission prompt.
  ///
  /// In en, this message translates to:
  /// **'Turn on notifications'**
  String get wallpaperTurnOnNotifications;

  /// Label shown when a favourite wallpaper image is unavailable.
  ///
  /// In en, this message translates to:
  /// **'Unavailable'**
  String get wallpaperUnavailable;

  /// Wallpaper interface text: wallpaperUnfavourite.
  ///
  /// In en, this message translates to:
  /// **'Unfavourite'**
  String get wallpaperUnfavourite;

  /// Accessibility hint for unread notifications.
  ///
  /// In en, this message translates to:
  /// **'Has unread items'**
  String get wallpaperUnreadItems;

  /// Action to update the app from the app store.
  ///
  /// In en, this message translates to:
  /// **'Update Prism'**
  String get wallpaperUpdatePrism;

  /// Wallpaper upload interface text: wallpaperUploadAction.
  ///
  /// In en, this message translates to:
  /// **'Upload'**
  String get wallpaperUploadAction;

  /// Wallpaper interface text: wallpaperUploadAddTag.
  ///
  /// In en, this message translates to:
  /// **'Add tag'**
  String get wallpaperUploadAddTag;

  /// Wallpaper interface text: wallpaperUploadAddTagHint.
  ///
  /// In en, this message translates to:
  /// **'Add a tag, then tap Done'**
  String get wallpaperUploadAddTagHint;

  /// Subtitle for generating a wallpaper with AI.
  ///
  /// In en, this message translates to:
  /// **'Describe a scene and generate a phone wallpaper'**
  String get wallpaperUploadAiSubtitle;

  /// Wallpaper upload interface text: wallpaperUploadApprovalInfo.
  ///
  /// In en, this message translates to:
  /// **'Your wallpaper appears in the community after approval. Track it in Your uploads.'**
  String get wallpaperUploadApprovalInfo;

  /// Wallpaper interface text: wallpaperUploadBatchPosition.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper {position} of {total}'**
  String wallpaperUploadBatchPosition(int position, int total);

  /// Accessibility label for the current upload batch position and number of submitted wallpapers.
  ///
  /// In en, this message translates to:
  /// **'{label}. {count} submitted.'**
  String wallpaperUploadBatchSubmitted(String label, int count);

  /// Upload batch summary showing how many wallpapers were not submitted.
  ///
  /// In en, this message translates to:
  /// **'{submitted}. {notSent} not sent.'**
  String wallpaperUploadBatchSummaryNotSent(String submitted, int notSent);

  /// Upload batch summary showing how many wallpapers were submitted.
  ///
  /// In en, this message translates to:
  /// **'{submittedCount} of {total} wallpapers submitted'**
  String wallpaperUploadBatchSummarySubmitted(int submittedCount, int total);

  /// Label for the brightness adjustment slider.
  ///
  /// In en, this message translates to:
  /// **'Brightness'**
  String get wallpaperUploadBrightness;

  /// Wallpaper upload interface text: wallpaperUploadCheckReviewStatus.
  ///
  /// In en, this message translates to:
  /// **'Check review status'**
  String get wallpaperUploadCheckReviewStatus;

  /// Action to pick another image after upload preparation fails.
  ///
  /// In en, this message translates to:
  /// **'Choose another image'**
  String get wallpaperUploadChooseAnotherImage;

  /// Subtitle for resuming a saved wallpaper upload.
  ///
  /// In en, this message translates to:
  /// **'Continue editing your saved wallpaper'**
  String get wallpaperUploadContinueDraft;

  /// Create sheet row that reopens a batch of photos picked together.
  ///
  /// In en, this message translates to:
  /// **'Resume your batch'**
  String get wallpaperUploadResumeBatch;

  /// How many photos of a saved batch were not submitted.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} photo not sent yet} other{{count} photos not sent yet}}'**
  String wallpaperUploadBatchWaiting(int count);

  /// Exit message: the waiting photos of the batch are saved. Create is the title of the upload sheet.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{The next photo stays saved. Resume it from Create.} other{The next {count} photos stay saved. Resume them from Create.}}'**
  String wallpaperUploadBatchKept(int count);

  /// Exit warning: the waiting photos of the batch could not be saved.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} waiting photo is not saved. If you leave, you have to pick it again.} other{{count} waiting photos are not saved. If you leave, you have to pick them again.}}'**
  String wallpaperUploadBatchLost(int count);

  /// Label for the contrast adjustment slider.
  ///
  /// In en, this message translates to:
  /// **'Contrast'**
  String get wallpaperUploadContrast;

  /// Title for the create sheet.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get wallpaperUploadCreateTitle;

  /// Title in the confirmation dialog for deleting a submitted wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Delete this wallpaper?'**
  String get wallpaperUploadDeleteConfirmTitle;

  /// Error shown when deleting an uploaded wallpaper fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t delete. Try again.'**
  String get wallpaperUploadDeleteError;

  /// Error shown when the user cannot delete an upload because they are signed into another account.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t delete. Sign in with the account you used to upload, then try again.'**
  String get wallpaperUploadDeletePermissionError;

  /// Wallpaper interface text: wallpaperUploadDeleteWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Delete wallpaper'**
  String get wallpaperUploadDeleteWallpaper;

  /// Confirmation shown after deleting a submitted wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper deleted.'**
  String get wallpaperUploadDeleted;

  /// Wallpaper interface text: wallpaperUploadDetailsOptional.
  ///
  /// In en, this message translates to:
  /// **'Details (optional)'**
  String get wallpaperUploadDetailsOptional;

  /// Body in a confirmation dialog for discarding an upload.
  ///
  /// In en, this message translates to:
  /// **'Uploaded files will be removed. Your selected image will stay on your device.'**
  String get wallpaperUploadDiscardBody;

  /// Wallpaper interface text: wallpaperUploadDiscardEditsBody.
  ///
  /// In en, this message translates to:
  /// **'Your changes will be lost.'**
  String get wallpaperUploadDiscardEditsBody;

  /// Wallpaper interface text: wallpaperUploadDiscardEditsTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard your edits?'**
  String get wallpaperUploadDiscardEditsTitle;

  /// Error shown when an upload cannot be discarded.
  ///
  /// In en, this message translates to:
  /// **'Could not discard this upload. Try again.'**
  String get wallpaperUploadDiscardError;

  /// Title in a confirmation dialog for discarding an upload.
  ///
  /// In en, this message translates to:
  /// **'Discard this upload?'**
  String get wallpaperUploadDiscardTitle;

  /// Error shown when downloading a submitted wallpaper fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t download. Try again.'**
  String get wallpaperUploadDownloadError;

  /// Progress message shown while a submitted wallpaper is downloaded.
  ///
  /// In en, this message translates to:
  /// **'Starting download'**
  String get wallpaperUploadDownloadStarting;

  /// Error shown when an upload draft cannot be saved.
  ///
  /// In en, this message translates to:
  /// **'Could not save this draft. Try again.'**
  String get wallpaperUploadDraftSaveError;

  /// Wallpaper interface text: wallpaperUploadEditBatch.
  ///
  /// In en, this message translates to:
  /// **'Edit wallpaper {position} of {total}'**
  String wallpaperUploadEditBatch(int position, int total);

  /// Error shown when edits to an uploaded wallpaper cannot be saved.
  ///
  /// In en, this message translates to:
  /// **'Could not save your edits. Try again.'**
  String get wallpaperUploadEditSaveError;

  /// Label for the image file size in the upload preview.
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get wallpaperUploadFileSize;

  /// Active upload check while wallpaper files upload.
  ///
  /// In en, this message translates to:
  /// **'Uploading the wallpaper and its preview'**
  String get wallpaperUploadFilesCheckActive;

  /// Completed upload check for uploading wallpaper files.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper and preview uploaded'**
  String get wallpaperUploadFilesCheckDone;

  /// Pending upload check for uploading wallpaper files.
  ///
  /// In en, this message translates to:
  /// **'Upload the wallpaper and its preview'**
  String get wallpaperUploadFilesCheckPending;

  /// Error shown when temporary upload files cannot be removed.
  ///
  /// In en, this message translates to:
  /// **'Could not remove uploaded files. Try again.'**
  String get wallpaperUploadFilesRemoveError;

  /// Wallpaper interface text: wallpaperUploadFlip.
  ///
  /// In en, this message translates to:
  /// **'Flip'**
  String get wallpaperUploadFlip;

  /// Message shown when the free weekly upload quota is reached.
  ///
  /// In en, this message translates to:
  /// **'Free users can upload {count} wallpapers per week.'**
  String wallpaperUploadFreeQuotaMessage(int count);

  /// Subtitle for uploading an image from the device gallery.
  ///
  /// In en, this message translates to:
  /// **'From your gallery'**
  String get wallpaperUploadFromGallery;

  /// Wallpaper interface text: wallpaperUploadFullImageError.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load the full image.'**
  String get wallpaperUploadFullImageError;

  /// Wallpaper interface text: wallpaperUploadInReview.
  ///
  /// In en, this message translates to:
  /// **'In review'**
  String get wallpaperUploadInReview;

  /// Wallpaper upload interface text: wallpaperUploadKeepDraft.
  ///
  /// In en, this message translates to:
  /// **'Keep draft'**
  String get wallpaperUploadKeepDraft;

  /// Wallpaper upload interface text: wallpaperUploadLeaveBody.
  ///
  /// In en, this message translates to:
  /// **'Keep your draft to resume later, or discard it and remove uploaded files.'**
  String get wallpaperUploadLeaveBody;

  /// Wallpaper upload interface text: wallpaperUploadLeaveTitle.
  ///
  /// In en, this message translates to:
  /// **'Leave this upload?'**
  String get wallpaperUploadLeaveTitle;

  /// Wallpaper interface text: wallpaperUploadMaxTagsReached.
  ///
  /// In en, this message translates to:
  /// **'You added {count} tags'**
  String wallpaperUploadMaxTagsReached(int count);

  /// Guideline shown before a user submits a wallpaper upload.
  ///
  /// In en, this message translates to:
  /// **'Only upload original, high-quality wallpapers. Do not upload content from other apps.'**
  String get wallpaperUploadOriginalContentGuideline;

  /// Largest photo file the upload accepts, shown before the user picks one.
  ///
  /// In en, this message translates to:
  /// **'Each photo can be up to {mb} MB.'**
  String uploadPhotoSizeLimit(int mb);

  /// Shown when no free uploads are left this week.
  ///
  /// In en, this message translates to:
  /// **'Free uploads come back on Monday. Prism Pro has no weekly limit.'**
  String get uploadQuotaResetNote;

  /// Active upload check while image files are prepared.
  ///
  /// In en, this message translates to:
  /// **'Preparing your image and a smaller preview'**
  String get wallpaperUploadPrepareCheckActive;

  /// Completed upload check for image preparation.
  ///
  /// In en, this message translates to:
  /// **'Image and preview are ready'**
  String get wallpaperUploadPrepareCheckDone;

  /// Pending upload check for preparing image files.
  ///
  /// In en, this message translates to:
  /// **'Prepare your image and a smaller preview'**
  String get wallpaperUploadPrepareCheckPending;

  /// Error shown when a selected image could not be prepared.
  ///
  /// In en, this message translates to:
  /// **'We could not prepare this image. Try again or choose another image.'**
  String get wallpaperUploadPrepareError;

  /// Soft warning shown when an uploaded wallpaper is landscape oriented.
  ///
  /// In en, this message translates to:
  /// **'This image is wide. Phone wallpapers look best in portrait.'**
  String get wallpaperUploadQualityLandscape;

  /// Soft warning shown when an uploaded image may look blurry at phone size.
  ///
  /// In en, this message translates to:
  /// **'This image is {width}x{height}. It can look soft on a phone. {recommendedShortSide} px on the short side is best.'**
  String wallpaperUploadQualityLowResolution(int width, int height, int recommendedShortSide);

  /// Error shown when files cannot be removed after the weekly upload limit is reached.
  ///
  /// In en, this message translates to:
  /// **'You reached the upload limit, but we could not remove the uploaded files. Tap Back to try removing them again.'**
  String get wallpaperUploadQuotaCleanupFailed;

  /// Error shown when the weekly free wallpaper upload limit is reached.
  ///
  /// In en, this message translates to:
  /// **'You have reached this week’s free wallpaper upload limit.'**
  String get wallpaperUploadQuotaReached;

  /// Number of free wallpaper uploads remaining this week.
  ///
  /// In en, this message translates to:
  /// **'{remaining} of {total} free uploads left this week'**
  String wallpaperUploadQuotaRemaining(int remaining, int total);

  /// Wallpaper interface text: wallpaperUploadRejected.
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get wallpaperUploadRejected;

  /// Error shown when the user's rejected wallpaper submissions cannot be loaded.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your rejected submissions.'**
  String get wallpaperUploadRejectedSectionError;

  /// Fallback review feedback when a submission has no rejection reason.
  ///
  /// In en, this message translates to:
  /// **'No specific reason was provided. Check your wallpaper details, then upload it again.'**
  String get wallpaperUploadRejectionFallback;

  /// Wallpaper interface text: wallpaperUploadRejectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Why it was rejected'**
  String get wallpaperUploadRejectionTitle;

  /// Wallpaper interface text: wallpaperUploadRemoveTag.
  ///
  /// In en, this message translates to:
  /// **'Remove tag {tag}'**
  String wallpaperUploadRemoveTag(String tag);

  /// Wallpaper interface text: wallpaperUploadResetAdjustments.
  ///
  /// In en, this message translates to:
  /// **'Reset adjustments'**
  String get wallpaperUploadResetAdjustments;

  /// Label for the image resolution in the upload preview.
  ///
  /// In en, this message translates to:
  /// **'Resolution'**
  String get wallpaperUploadResolution;

  /// Action to resume editing a saved wallpaper upload.
  ///
  /// In en, this message translates to:
  /// **'Resume saved upload'**
  String get wallpaperUploadResumeDraft;

  /// Action to retry a wallpaper submission.
  ///
  /// In en, this message translates to:
  /// **'Retry submit'**
  String get wallpaperUploadRetrySubmit;

  /// Active upload check while the submission is saved for review.
  ///
  /// In en, this message translates to:
  /// **'Saving your submission for review'**
  String get wallpaperUploadReviewCheckActive;

  /// Completed upload check after a submission is saved for review.
  ///
  /// In en, this message translates to:
  /// **'Submitted for review'**
  String get wallpaperUploadReviewCheckDone;

  /// Line under In review in Your uploads. It must not promise a time.
  ///
  /// In en, this message translates to:
  /// **'A person checks every wallpaper. You get a message in Prism with the decision.'**
  String get wallpaperUploadReviewPromise;

  /// Pending upload check for moderator review.
  ///
  /// In en, this message translates to:
  /// **'Moderators review it before it appears in Prism'**
  String get wallpaperUploadReviewCheckPending;

  /// Empty-state description for the upload review list.
  ///
  /// In en, this message translates to:
  /// **'Wallpapers you upload show their review status here.'**
  String get wallpaperUploadReviewEmptyBody;

  /// Empty-state title when there are no uploads in review.
  ///
  /// In en, this message translates to:
  /// **'Nothing here yet'**
  String get wallpaperUploadReviewEmptyTitle;

  /// Title shown when uploaded wallpaper review status cannot be loaded.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your uploads'**
  String get wallpaperUploadReviewLoadError;

  /// Error shown when the user's pending wallpaper submissions cannot be loaded.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your submissions.'**
  String get wallpaperUploadReviewSectionError;

  /// Wallpaper interface text: wallpaperUploadRotateLeft.
  ///
  /// In en, this message translates to:
  /// **'Rotate left'**
  String get wallpaperUploadRotateLeft;

  /// Wallpaper interface text: wallpaperUploadRotateRight.
  ///
  /// In en, this message translates to:
  /// **'Rotate right'**
  String get wallpaperUploadRotateRight;

  /// Label for the saturation adjustment slider.
  ///
  /// In en, this message translates to:
  /// **'Saturation'**
  String get wallpaperUploadSaturation;

  /// Confirmation shown after saving an uploaded wallpaper to the device.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper saved to Pictures/Prism'**
  String get wallpaperUploadSavedToPictures;

  /// Wallpaper upload interface text: wallpaperUploadSkip.
  ///
  /// In en, this message translates to:
  /// **'Skip this wallpaper'**
  String get wallpaperUploadSkip;

  /// Upload progress title after image preparation fails.
  ///
  /// In en, this message translates to:
  /// **'Image could not be prepared'**
  String get wallpaperUploadStagePrepareFailed;

  /// Upload progress title while an image is being prepared.
  ///
  /// In en, this message translates to:
  /// **'Preparing wallpaper'**
  String get wallpaperUploadStagePreparing;

  /// Upload progress title when the user reaches the free upload limit.
  ///
  /// In en, this message translates to:
  /// **'Upload limit reached'**
  String get wallpaperUploadStageQuotaReached;

  /// Upload progress title when a wallpaper is ready for submission.
  ///
  /// In en, this message translates to:
  /// **'Ready to submit'**
  String get wallpaperUploadStageReady;

  /// Upload progress title when submission status cannot be confirmed.
  ///
  /// In en, this message translates to:
  /// **'Submission did not finish'**
  String get wallpaperUploadStageSubmissionFailed;

  /// Upload progress title while a submission is being saved.
  ///
  /// In en, this message translates to:
  /// **'Submitting wallpaper'**
  String get wallpaperUploadStageSubmitting;

  /// Upload progress title after file upload fails.
  ///
  /// In en, this message translates to:
  /// **'Upload did not finish'**
  String get wallpaperUploadStageUploadFailed;

  /// Upload progress title while wallpaper files are uploading.
  ///
  /// In en, this message translates to:
  /// **'Uploading wallpaper'**
  String get wallpaperUploadStageUploading;

  /// Error shown when the app cannot confirm whether a wallpaper submission completed.
  ///
  /// In en, this message translates to:
  /// **'We could not confirm the submission. Check your review status before trying again.'**
  String get wallpaperUploadSubmissionUnconfirmed;

  /// Wallpaper interface text: wallpaperUploadTags.
  ///
  /// In en, this message translates to:
  /// **'Tags'**
  String get wallpaperUploadTags;

  /// Wallpaper interface text: wallpaperUploadTagsHelp.
  ///
  /// In en, this message translates to:
  /// **'Up to {count}. Tags help people find your wallpaper.'**
  String wallpaperUploadTagsHelp(int count);

  /// Wallpaper upload interface text: wallpaperUploadTitle.
  ///
  /// In en, this message translates to:
  /// **'Upload wallpaper'**
  String get wallpaperUploadTitle;

  /// Wallpaper interface text: wallpaperUploadTitleHint.
  ///
  /// In en, this message translates to:
  /// **'Name your wallpaper'**
  String get wallpaperUploadTitleHint;

  /// Accessibility label for opening an uploaded wallpaper.
  ///
  /// In en, this message translates to:
  /// **'View wallpaper'**
  String get wallpaperUploadViewWallpaper;

  /// Wallpaper interface text: wallpaperUploadYourUploads.
  ///
  /// In en, this message translates to:
  /// **'Your uploads'**
  String get wallpaperUploadYourUploads;

  /// Description of matching the device accent colour.
  ///
  /// In en, this message translates to:
  /// **'Use the accent colour of your phone'**
  String get wallpaperUsePhoneAccent;

  /// No description provided for @wallpaperThemeMaterialYouNote.
  ///
  /// In en, this message translates to:
  /// **'Material You takes its colours from your wallpaper.'**
  String get wallpaperThemeMaterialYouNote;

  /// Wallpaper interface text: wallpaperViewCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 view} other{{count} views}}'**
  String wallpaperViewCount(int count);

  /// Fallback shown when the service returns a view count that cannot be parsed.
  ///
  /// In en, this message translates to:
  /// **'View count unavailable'**
  String get wallpaperViewCountUnavailable;

  /// Accessibility label for the daily featured wallpaper with its creator.
  ///
  /// In en, this message translates to:
  /// **'Wall of the day by {name}'**
  String wallpaperWotdByPhotographer(String name);

  /// No description provided for @economyAiPromptSceneAnime1.
  ///
  /// In en, this message translates to:
  /// **'a cat napping on a sunlit train platform'**
  String get economyAiPromptSceneAnime1;

  /// No description provided for @economyAiPromptSceneAnime2.
  ///
  /// In en, this message translates to:
  /// **'towering summer clouds over rice fields'**
  String get economyAiPromptSceneAnime2;

  /// No description provided for @economyAiPromptSceneAnime3.
  ///
  /// In en, this message translates to:
  /// **'a ramen stall glowing on a rainy back street'**
  String get economyAiPromptSceneAnime3;

  /// No description provided for @economyAiPromptSceneAnime4.
  ///
  /// In en, this message translates to:
  /// **'a hilltop shrine gate above a sea of clouds'**
  String get economyAiPromptSceneAnime4;

  /// No description provided for @economyAiPromptSceneAnime5.
  ///
  /// In en, this message translates to:
  /// **'fireworks over a river at a summer festival'**
  String get economyAiPromptSceneAnime5;

  /// No description provided for @economyAiPromptSceneAnime6.
  ///
  /// In en, this message translates to:
  /// **'a quiet classroom with petals drifting in'**
  String get economyAiPromptSceneAnime6;

  /// No description provided for @economyAiPromptSceneAnime7.
  ///
  /// In en, this message translates to:
  /// **'a seaside road with a lone bus stop at dusk'**
  String get economyAiPromptSceneAnime7;

  /// No description provided for @economyAiPromptSceneAnime8.
  ///
  /// In en, this message translates to:
  /// **'a sky whale drifting over a sleepy town'**
  String get economyAiPromptSceneAnime8;

  /// No description provided for @economyAiPromptSceneMinimal1.
  ///
  /// In en, this message translates to:
  /// **'a single paper boat on still pale water'**
  String get economyAiPromptSceneMinimal1;

  /// No description provided for @economyAiPromptSceneMinimal2.
  ///
  /// In en, this message translates to:
  /// **'one arch of light over an empty plain'**
  String get economyAiPromptSceneMinimal2;

  /// No description provided for @economyAiPromptSceneMinimal3.
  ///
  /// In en, this message translates to:
  /// **'a lone tree on a gentle snowy slope'**
  String get economyAiPromptSceneMinimal3;

  /// No description provided for @economyAiPromptSceneMinimal4.
  ///
  /// In en, this message translates to:
  /// **'two overlapping circles on soft grain'**
  String get economyAiPromptSceneMinimal4;

  /// No description provided for @economyAiPromptSceneMinimal5.
  ///
  /// In en, this message translates to:
  /// **'a thin horizon line splitting sea and sky'**
  String get economyAiPromptSceneMinimal5;

  /// No description provided for @economyAiPromptSceneMinimal6.
  ///
  /// In en, this message translates to:
  /// **'a single feather falling through empty space'**
  String get economyAiPromptSceneMinimal6;

  /// No description provided for @economyAiPromptSceneMinimal7.
  ///
  /// In en, this message translates to:
  /// **'stacked smooth pebbles on a pale backdrop'**
  String get economyAiPromptSceneMinimal7;

  /// No description provided for @economyAiPromptSceneMinimal8.
  ///
  /// In en, this message translates to:
  /// **'a crescent shadow on a soft plaster wall'**
  String get economyAiPromptSceneMinimal8;

  /// No description provided for @economyAiPromptSceneCyberpunk1.
  ///
  /// In en, this message translates to:
  /// **'a rain-soaked noodle bar under neon glow'**
  String get economyAiPromptSceneCyberpunk1;

  /// No description provided for @economyAiPromptSceneCyberpunk2.
  ///
  /// In en, this message translates to:
  /// **'a hover train threading between megatowers'**
  String get economyAiPromptSceneCyberpunk2;

  /// No description provided for @economyAiPromptSceneCyberpunk3.
  ///
  /// In en, this message translates to:
  /// **'a lone android on a rooftop in the rain'**
  String get economyAiPromptSceneCyberpunk3;

  /// No description provided for @economyAiPromptSceneCyberpunk4.
  ///
  /// In en, this message translates to:
  /// **'a glowing data highway into a vast city'**
  String get economyAiPromptSceneCyberpunk4;

  /// No description provided for @economyAiPromptSceneCyberpunk5.
  ///
  /// In en, this message translates to:
  /// **'a night market under a tangle of cables'**
  String get economyAiPromptSceneCyberpunk5;

  /// No description provided for @economyAiPromptSceneCyberpunk6.
  ///
  /// In en, this message translates to:
  /// **'a chrome motorbike parked in a neon alley'**
  String get economyAiPromptSceneCyberpunk6;

  /// No description provided for @economyAiPromptSceneCyberpunk7.
  ///
  /// In en, this message translates to:
  /// **'a hologram moon rising over city towers'**
  String get economyAiPromptSceneCyberpunk7;

  /// No description provided for @economyAiPromptSceneCyberpunk8.
  ///
  /// In en, this message translates to:
  /// **'a flooded street mirroring a wall of screens'**
  String get economyAiPromptSceneCyberpunk8;

  /// No description provided for @economyAiPromptSceneWatercolor1.
  ///
  /// In en, this message translates to:
  /// **'a lavender field fading into morning mist'**
  String get economyAiPromptSceneWatercolor1;

  /// No description provided for @economyAiPromptSceneWatercolor2.
  ///
  /// In en, this message translates to:
  /// **'a small fishing village by a calm harbor'**
  String get economyAiPromptSceneWatercolor2;

  /// No description provided for @economyAiPromptSceneWatercolor3.
  ///
  /// In en, this message translates to:
  /// **'wild poppies swaying beside a country lane'**
  String get economyAiPromptSceneWatercolor3;

  /// No description provided for @economyAiPromptSceneWatercolor4.
  ///
  /// In en, this message translates to:
  /// **'a hot air balloon over soft green hills'**
  String get economyAiPromptSceneWatercolor4;

  /// No description provided for @economyAiPromptSceneWatercolor5.
  ///
  /// In en, this message translates to:
  /// **'a heron standing in a reed-filled pond'**
  String get economyAiPromptSceneWatercolor5;

  /// No description provided for @economyAiPromptSceneWatercolor6.
  ///
  /// In en, this message translates to:
  /// **'a rainy city street with blurred lamps'**
  String get economyAiPromptSceneWatercolor6;

  /// No description provided for @economyAiPromptSceneWatercolor7.
  ///
  /// In en, this message translates to:
  /// **'a teacup steaming beside an open window'**
  String get economyAiPromptSceneWatercolor7;

  /// No description provided for @economyAiPromptSceneWatercolor8.
  ///
  /// In en, this message translates to:
  /// **'snowy pines along a winding frozen creek'**
  String get economyAiPromptSceneWatercolor8;

  /// No description provided for @economyAiPromptSceneMeshGradient1.
  ///
  /// In en, this message translates to:
  /// **'soft color blobs melting into each other'**
  String get economyAiPromptSceneMeshGradient1;

  /// No description provided for @economyAiPromptSceneMeshGradient2.
  ///
  /// In en, this message translates to:
  /// **'a silky gradient wave folding on itself'**
  String get economyAiPromptSceneMeshGradient2;

  /// No description provided for @economyAiPromptSceneMeshGradient3.
  ///
  /// In en, this message translates to:
  /// **'glowing orbs blending on a velvet backdrop'**
  String get economyAiPromptSceneMeshGradient3;

  /// No description provided for @economyAiPromptSceneMeshGradient4.
  ///
  /// In en, this message translates to:
  /// **'an aurora-like gradient sweeping upward'**
  String get economyAiPromptSceneMeshGradient4;

  /// No description provided for @economyAiPromptSceneMeshGradient5.
  ///
  /// In en, this message translates to:
  /// **'liquid color pools with a fine grain'**
  String get economyAiPromptSceneMeshGradient5;

  /// No description provided for @economyAiPromptSceneMeshGradient6.
  ///
  /// In en, this message translates to:
  /// **'a warm-to-cool gradient with soft noise'**
  String get economyAiPromptSceneMeshGradient6;

  /// No description provided for @economyAiPromptSceneMeshGradient7.
  ///
  /// In en, this message translates to:
  /// **'overlapping translucent gradient petals'**
  String get economyAiPromptSceneMeshGradient7;

  /// No description provided for @economyAiPromptSceneMeshGradient8.
  ///
  /// In en, this message translates to:
  /// **'a blurred sunset of fluid color bands'**
  String get economyAiPromptSceneMeshGradient8;

  /// No description provided for @economyAiPromptSceneAbstract1.
  ///
  /// In en, this message translates to:
  /// **'interlocking glass shards catching light'**
  String get economyAiPromptSceneAbstract1;

  /// No description provided for @economyAiPromptSceneAbstract2.
  ///
  /// In en, this message translates to:
  /// **'flowing ink clouds suspended in water'**
  String get economyAiPromptSceneAbstract2;

  /// No description provided for @economyAiPromptSceneAbstract3.
  ///
  /// In en, this message translates to:
  /// **'a spiral of folded ribbons in motion'**
  String get economyAiPromptSceneAbstract3;

  /// No description provided for @economyAiPromptSceneAbstract4.
  ///
  /// In en, this message translates to:
  /// **'shattered marble with veins of gold'**
  String get economyAiPromptSceneAbstract4;

  /// No description provided for @economyAiPromptSceneAbstract5.
  ///
  /// In en, this message translates to:
  /// **'rippling topographic lines in layers'**
  String get economyAiPromptSceneAbstract5;

  /// No description provided for @economyAiPromptSceneAbstract6.
  ///
  /// In en, this message translates to:
  /// **'floating spheres casting long shadows'**
  String get economyAiPromptSceneAbstract6;

  /// No description provided for @economyAiPromptSceneAbstract7.
  ///
  /// In en, this message translates to:
  /// **'smoke trails curling into a vortex'**
  String get economyAiPromptSceneAbstract7;

  /// No description provided for @economyAiPromptSceneAbstract8.
  ///
  /// In en, this message translates to:
  /// **'a field of soft cubes rising in waves'**
  String get economyAiPromptSceneAbstract8;

  /// No description provided for @economyAiPromptSceneNature1.
  ///
  /// In en, this message translates to:
  /// **'a waterfall pouring into a mossy gorge'**
  String get economyAiPromptSceneNature1;

  /// No description provided for @economyAiPromptSceneNature2.
  ///
  /// In en, this message translates to:
  /// **'a field of sunflowers under a big sky'**
  String get economyAiPromptSceneNature2;

  /// No description provided for @economyAiPromptSceneNature3.
  ///
  /// In en, this message translates to:
  /// **'a frozen lake with cracks of blue ice'**
  String get economyAiPromptSceneNature3;

  /// No description provided for @economyAiPromptSceneNature4.
  ///
  /// In en, this message translates to:
  /// **'cherry trees lining a quiet river path'**
  String get economyAiPromptSceneNature4;

  /// No description provided for @economyAiPromptSceneNature5.
  ///
  /// In en, this message translates to:
  /// **'a tropical lagoon seen from above'**
  String get economyAiPromptSceneNature5;

  /// No description provided for @economyAiPromptSceneNature6.
  ///
  /// In en, this message translates to:
  /// **'autumn maples reflected in a still pond'**
  String get economyAiPromptSceneNature6;

  /// No description provided for @economyAiPromptSceneNature7.
  ///
  /// In en, this message translates to:
  /// **'a lone fox in fresh snow at dawn'**
  String get economyAiPromptSceneNature7;

  /// No description provided for @economyAiPromptSceneNature8.
  ///
  /// In en, this message translates to:
  /// **'storm clouds rolling over green highlands'**
  String get economyAiPromptSceneNature8;

  /// No description provided for @economyAiPromptSceneSpace1.
  ///
  /// In en, this message translates to:
  /// **'a ringed planet rising over a moon horizon'**
  String get economyAiPromptSceneSpace1;

  /// No description provided for @economyAiPromptSceneSpace2.
  ///
  /// In en, this message translates to:
  /// **'a spiral galaxy glowing in deep space'**
  String get economyAiPromptSceneSpace2;

  /// No description provided for @economyAiPromptSceneSpace3.
  ///
  /// In en, this message translates to:
  /// **'an astronaut floating above a blue planet'**
  String get economyAiPromptSceneSpace3;

  /// No description provided for @economyAiPromptSceneSpace4.
  ///
  /// In en, this message translates to:
  /// **'a nebula shaped like a blooming flower'**
  String get economyAiPromptSceneSpace4;

  /// No description provided for @economyAiPromptSceneSpace5.
  ///
  /// In en, this message translates to:
  /// **'twin suns setting over an alien desert'**
  String get economyAiPromptSceneSpace5;

  /// No description provided for @economyAiPromptSceneSpace6.
  ///
  /// In en, this message translates to:
  /// **'a space station orbiting a gas giant'**
  String get economyAiPromptSceneSpace6;

  /// No description provided for @economyAiPromptSceneSpace7.
  ///
  /// In en, this message translates to:
  /// **'a meteor shower over a quiet observatory'**
  String get economyAiPromptSceneSpace7;

  /// No description provided for @economyAiPromptSceneSpace8.
  ///
  /// In en, this message translates to:
  /// **'an eclipse with a bright diamond ring'**
  String get economyAiPromptSceneSpace8;

  /// No description provided for @economyAiPromptSceneSynthwave1.
  ///
  /// In en, this message translates to:
  /// **'a neon grid road racing toward a sunset'**
  String get economyAiPromptSceneSynthwave1;

  /// No description provided for @economyAiPromptSceneSynthwave2.
  ///
  /// In en, this message translates to:
  /// **'a palm-lined coast under a striped sun'**
  String get economyAiPromptSceneSynthwave2;

  /// No description provided for @economyAiPromptSceneSynthwave3.
  ///
  /// In en, this message translates to:
  /// **'a retro sports car on an endless highway'**
  String get economyAiPromptSceneSynthwave3;

  /// No description provided for @economyAiPromptSceneSynthwave4.
  ///
  /// In en, this message translates to:
  /// **'wireframe mountains under a magenta sky'**
  String get economyAiPromptSceneSynthwave4;

  /// No description provided for @economyAiPromptSceneSynthwave5.
  ///
  /// In en, this message translates to:
  /// **'a chrome sun sinking into a glowing sea'**
  String get economyAiPromptSceneSynthwave5;

  /// No description provided for @economyAiPromptSceneSynthwave6.
  ///
  /// In en, this message translates to:
  /// **'a retro arcade glowing on a rainy night'**
  String get economyAiPromptSceneSynthwave6;

  /// No description provided for @economyAiPromptSceneSynthwave7.
  ///
  /// In en, this message translates to:
  /// **'a cassette tape floating in neon space'**
  String get economyAiPromptSceneSynthwave7;

  /// No description provided for @economyAiPromptSceneSynthwave8.
  ///
  /// In en, this message translates to:
  /// **'a lone palm tree against a laser horizon'**
  String get economyAiPromptSceneSynthwave8;

  /// No description provided for @economyAiPromptScenePixelArt1.
  ///
  /// In en, this message translates to:
  /// **'a cozy cabin in a snowy forest at night'**
  String get economyAiPromptScenePixelArt1;

  /// No description provided for @economyAiPromptScenePixelArt2.
  ///
  /// In en, this message translates to:
  /// **'a castle on a cliff above the sea'**
  String get economyAiPromptScenePixelArt2;

  /// No description provided for @economyAiPromptScenePixelArt3.
  ///
  /// In en, this message translates to:
  /// **'a tiny town with glowing windows'**
  String get economyAiPromptScenePixelArt3;

  /// No description provided for @economyAiPromptScenePixelArt4.
  ///
  /// In en, this message translates to:
  /// **'a starship over a purple alien world'**
  String get economyAiPromptScenePixelArt4;

  /// No description provided for @economyAiPromptScenePixelArt5.
  ///
  /// In en, this message translates to:
  /// **'a waterfall in a lush jungle valley'**
  String get economyAiPromptScenePixelArt5;

  /// No description provided for @economyAiPromptScenePixelArt6.
  ///
  /// In en, this message translates to:
  /// **'a fishing pier under a full moon'**
  String get economyAiPromptScenePixelArt6;

  /// No description provided for @economyAiPromptScenePixelArt7.
  ///
  /// In en, this message translates to:
  /// **'a cherry blossom temple in spring'**
  String get economyAiPromptScenePixelArt7;

  /// No description provided for @economyAiPromptScenePixelArt8.
  ///
  /// In en, this message translates to:
  /// **'a train crossing a bridge at sunset'**
  String get economyAiPromptScenePixelArt8;

  /// No description provided for @economyAiPromptSceneRender3d1.
  ///
  /// In en, this message translates to:
  /// **'glossy clay shapes stacked in balance'**
  String get economyAiPromptSceneRender3d1;

  /// No description provided for @economyAiPromptSceneRender3d2.
  ///
  /// In en, this message translates to:
  /// **'frosted glass ribbons on a pastel stage'**
  String get economyAiPromptSceneRender3d2;

  /// No description provided for @economyAiPromptSceneRender3d3.
  ///
  /// In en, this message translates to:
  /// **'a tiny island floating on a soft cloud'**
  String get economyAiPromptSceneRender3d3;

  /// No description provided for @economyAiPromptSceneRender3d4.
  ///
  /// In en, this message translates to:
  /// **'inflated chrome bubbles in soft light'**
  String get economyAiPromptSceneRender3d4;

  /// No description provided for @economyAiPromptSceneRender3d5.
  ///
  /// In en, this message translates to:
  /// **'a miniature desert with a lone cactus'**
  String get economyAiPromptSceneRender3d5;

  /// No description provided for @economyAiPromptSceneRender3d6.
  ///
  /// In en, this message translates to:
  /// **'a cozy room diorama inside a cube'**
  String get economyAiPromptSceneRender3d6;

  /// No description provided for @economyAiPromptSceneRender3d7.
  ///
  /// In en, this message translates to:
  /// **'floating marble arches over still water'**
  String get economyAiPromptSceneRender3d7;

  /// No description provided for @economyAiPromptSceneRender3d8.
  ///
  /// In en, this message translates to:
  /// **'candy-colored waves frozen in motion'**
  String get economyAiPromptSceneRender3d8;

  /// No description provided for @economyAiPromptSceneOilPainting1.
  ///
  /// In en, this message translates to:
  /// **'a stormy sea crashing against a rocky shore'**
  String get economyAiPromptSceneOilPainting1;

  /// No description provided for @economyAiPromptSceneOilPainting2.
  ///
  /// In en, this message translates to:
  /// **'a sunlit poppy meadow with a farmhouse'**
  String get economyAiPromptSceneOilPainting2;

  /// No description provided for @economyAiPromptSceneOilPainting3.
  ///
  /// In en, this message translates to:
  /// **'a still life of lemons and a blue vase'**
  String get economyAiPromptSceneOilPainting3;

  /// No description provided for @economyAiPromptSceneOilPainting4.
  ///
  /// In en, this message translates to:
  /// **'a misty harbor at dawn with old ships'**
  String get economyAiPromptSceneOilPainting4;

  /// No description provided for @economyAiPromptSceneOilPainting5.
  ///
  /// In en, this message translates to:
  /// **'a forest path ablaze with autumn color'**
  String get economyAiPromptSceneOilPainting5;

  /// No description provided for @economyAiPromptSceneOilPainting6.
  ///
  /// In en, this message translates to:
  /// **'a moonlit canal lined with old houses'**
  String get economyAiPromptSceneOilPainting6;

  /// No description provided for @economyAiPromptSceneOilPainting7.
  ///
  /// In en, this message translates to:
  /// **'a wheat field rippling before a storm'**
  String get economyAiPromptSceneOilPainting7;

  /// No description provided for @economyAiPromptSceneOilPainting8.
  ///
  /// In en, this message translates to:
  /// **'a single rose in a glass on a dark table'**
  String get economyAiPromptSceneOilPainting8;

  /// No description provided for @economyAiPromptSceneUkiyoE1.
  ///
  /// In en, this message translates to:
  /// **'a great wave curling beneath a pale moon'**
  String get economyAiPromptSceneUkiyoE1;

  /// No description provided for @economyAiPromptSceneUkiyoE2.
  ///
  /// In en, this message translates to:
  /// **'a snow-covered pagoda at twilight'**
  String get economyAiPromptSceneUkiyoE2;

  /// No description provided for @economyAiPromptSceneUkiyoE3.
  ///
  /// In en, this message translates to:
  /// **'cranes flying over a misty mountain'**
  String get economyAiPromptSceneUkiyoE3;

  /// No description provided for @economyAiPromptSceneUkiyoE4.
  ///
  /// In en, this message translates to:
  /// **'a wooden bridge under falling cherry petals'**
  String get economyAiPromptSceneUkiyoE4;

  /// No description provided for @economyAiPromptSceneUkiyoE5.
  ///
  /// In en, this message translates to:
  /// **'fishing boats on a rough indigo sea'**
  String get economyAiPromptSceneUkiyoE5;

  /// No description provided for @economyAiPromptSceneUkiyoE6.
  ///
  /// In en, this message translates to:
  /// **'a red sun over a volcanic peak'**
  String get economyAiPromptSceneUkiyoE6;

  /// No description provided for @economyAiPromptSceneUkiyoE7.
  ///
  /// In en, this message translates to:
  /// **'a koi pond beneath weeping willows'**
  String get economyAiPromptSceneUkiyoE7;

  /// No description provided for @economyAiPromptSceneUkiyoE8.
  ///
  /// In en, this message translates to:
  /// **'rain falling over a quiet riverside town'**
  String get economyAiPromptSceneUkiyoE8;

  /// No description provided for @economyAiPromptLightingMorningHaze.
  ///
  /// In en, this message translates to:
  /// **'soft morning haze'**
  String get economyAiPromptLightingMorningHaze;

  /// No description provided for @economyAiPromptLightingGoldenHour.
  ///
  /// In en, this message translates to:
  /// **'golden hour glow'**
  String get economyAiPromptLightingGoldenHour;

  /// No description provided for @economyAiPromptLightingMoonlight.
  ///
  /// In en, this message translates to:
  /// **'cool moonlight'**
  String get economyAiPromptLightingMoonlight;

  /// No description provided for @economyAiPromptLightingNeonRim.
  ///
  /// In en, this message translates to:
  /// **'neon rim light'**
  String get economyAiPromptLightingNeonRim;

  /// No description provided for @economyAiPromptLightingBacklight.
  ///
  /// In en, this message translates to:
  /// **'warm backlight'**
  String get economyAiPromptLightingBacklight;

  /// No description provided for @economyAiPromptLightingGodRays.
  ///
  /// In en, this message translates to:
  /// **'soft god rays'**
  String get economyAiPromptLightingGodRays;

  /// No description provided for @economyAiPromptLightingStudio.
  ///
  /// In en, this message translates to:
  /// **'even studio light'**
  String get economyAiPromptLightingStudio;

  /// No description provided for @economyAiPromptLightingTwilight.
  ///
  /// In en, this message translates to:
  /// **'deep blue twilight'**
  String get economyAiPromptLightingTwilight;

  /// No description provided for @economyAiPromptPaletteTealAmber.
  ///
  /// In en, this message translates to:
  /// **'teal and amber hues'**
  String get economyAiPromptPaletteTealAmber;

  /// No description provided for @economyAiPromptPaletteIndigoRose.
  ///
  /// In en, this message translates to:
  /// **'indigo and rose hues'**
  String get economyAiPromptPaletteIndigoRose;

  /// No description provided for @economyAiPromptPaletteSageCream.
  ///
  /// In en, this message translates to:
  /// **'sage green and cream'**
  String get economyAiPromptPaletteSageCream;

  /// No description provided for @economyAiPromptPaletteBlackNeonPink.
  ///
  /// In en, this message translates to:
  /// **'black with neon pink'**
  String get economyAiPromptPaletteBlackNeonPink;

  /// No description provided for @economyAiPromptPalettePastelPeach.
  ///
  /// In en, this message translates to:
  /// **'soft pastel peach'**
  String get economyAiPromptPalettePastelPeach;

  /// No description provided for @economyAiPromptPaletteEmeraldGold.
  ///
  /// In en, this message translates to:
  /// **'emerald and gold'**
  String get economyAiPromptPaletteEmeraldGold;

  /// No description provided for @economyAiPromptPaletteOceanBlue.
  ///
  /// In en, this message translates to:
  /// **'shades of ocean blue'**
  String get economyAiPromptPaletteOceanBlue;

  /// No description provided for @economyAiPromptPaletteCrimsonCharcoal.
  ///
  /// In en, this message translates to:
  /// **'crimson and charcoal'**
  String get economyAiPromptPaletteCrimsonCharcoal;

  /// No description provided for @economyAiPromptSuffix.
  ///
  /// In en, this message translates to:
  /// **'vertical phone wallpaper, no text'**
  String get economyAiPromptSuffix;

  /// A complete AI wallpaper prompt. Translate the whole message naturally.
  ///
  /// In en, this message translates to:
  /// **'{scene}, {lighting}, {palette}, {suffix}'**
  String economyAiPromptComposition(String scene, String lighting, String palette, String suffix);

  /// An AI wallpaper scene prompt with wallpaper instructions.
  ///
  /// In en, this message translates to:
  /// **'{scene}, {suffix}'**
  String economyAiPromptSceneOnly(String scene, String suffix);

  /// No description provided for @economyAiMadeWithPrism.
  ///
  /// In en, this message translates to:
  /// **'Made with Prism AI'**
  String get economyAiMadeWithPrism;

  /// No description provided for @onboardingAiPromptFallback.
  ///
  /// In en, this message translates to:
  /// **'a beautiful wallpaper'**
  String get onboardingAiPromptFallback;

  /// No description provided for @onboardingAiPromptNature1.
  ///
  /// In en, this message translates to:
  /// **'a glacier lake at sunrise with mirror-still water and pink mountain peaks'**
  String get onboardingAiPromptNature1;

  /// No description provided for @onboardingAiPromptNature2.
  ///
  /// In en, this message translates to:
  /// **'a moss-covered forest stream with soft light falling through tall ferns'**
  String get onboardingAiPromptNature2;

  /// No description provided for @onboardingAiPromptNature3.
  ///
  /// In en, this message translates to:
  /// **'a field of wildflowers under a vast evening sky with drifting clouds'**
  String get onboardingAiPromptNature3;

  /// No description provided for @onboardingAiPromptNature4.
  ///
  /// In en, this message translates to:
  /// **'a black sand beach with turquoise waves and sea stacks at dusk'**
  String get onboardingAiPromptNature4;

  /// No description provided for @onboardingAiPromptNature5.
  ///
  /// In en, this message translates to:
  /// **'northern lights over a snowy pine forest beside a frozen lake'**
  String get onboardingAiPromptNature5;

  /// No description provided for @onboardingAiPromptAbstract1.
  ///
  /// In en, this message translates to:
  /// **'translucent glass ribbons twisting through soft light with iridescent edges'**
  String get onboardingAiPromptAbstract1;

  /// No description provided for @onboardingAiPromptAbstract2.
  ///
  /// In en, this message translates to:
  /// **'ink clouds blooming in water in deep blue and gold with rich soft detail'**
  String get onboardingAiPromptAbstract2;

  /// No description provided for @onboardingAiPromptAbstract3.
  ///
  /// In en, this message translates to:
  /// **'layered paper-like waves in warm sunset colors with gentle shadows'**
  String get onboardingAiPromptAbstract3;

  /// No description provided for @onboardingAiPromptAbstract4.
  ///
  /// In en, this message translates to:
  /// **'a sculpted marble swirl with gold veins on a deep charcoal background'**
  String get onboardingAiPromptAbstract4;

  /// No description provided for @onboardingAiPromptAbstract5.
  ///
  /// In en, this message translates to:
  /// **'floating chrome spheres reflecting a pastel sky in calm open space'**
  String get onboardingAiPromptAbstract5;

  /// No description provided for @onboardingAiPromptWatercolor1.
  ///
  /// In en, this message translates to:
  /// **'a watercolor seaside village with pastel houses and boats at sunrise'**
  String get onboardingAiPromptWatercolor1;

  /// No description provided for @onboardingAiPromptWatercolor2.
  ///
  /// In en, this message translates to:
  /// **'loose watercolor wildflowers in blush pink and sage on textured paper'**
  String get onboardingAiPromptWatercolor2;

  /// No description provided for @onboardingAiPromptWatercolor3.
  ///
  /// In en, this message translates to:
  /// **'a misty watercolor lake with a small wooden dock and distant hills'**
  String get onboardingAiPromptWatercolor3;

  /// No description provided for @onboardingAiPromptWatercolor4.
  ///
  /// In en, this message translates to:
  /// **'a watercolor night sky with soft violet clouds and a glowing moon'**
  String get onboardingAiPromptWatercolor4;

  /// No description provided for @onboardingAiPromptWatercolor5.
  ///
  /// In en, this message translates to:
  /// **'a watercolor autumn forest in warm washes of orange and gold'**
  String get onboardingAiPromptWatercolor5;

  /// No description provided for @onboardingAiPromptMinimal1.
  ///
  /// In en, this message translates to:
  /// **'a single sun setting over a calm sea with flat colors and a wide empty sky'**
  String get onboardingAiPromptMinimal1;

  /// No description provided for @onboardingAiPromptMinimal2.
  ///
  /// In en, this message translates to:
  /// **'soft layered hills in muted sand tones under a pale gradient sky'**
  String get onboardingAiPromptMinimal2;

  /// No description provided for @onboardingAiPromptMinimal3.
  ///
  /// In en, this message translates to:
  /// **'one bare tree on a snowy hill with plenty of quiet empty space'**
  String get onboardingAiPromptMinimal3;

  /// No description provided for @onboardingAiPromptMinimal4.
  ///
  /// In en, this message translates to:
  /// **'a lone sailboat on a still lake at dawn in simple shapes and soft tones'**
  String get onboardingAiPromptMinimal4;

  /// No description provided for @onboardingAiPromptMinimal5.
  ///
  /// In en, this message translates to:
  /// **'gentle concentric arches in terracotta and cream with fine grain'**
  String get onboardingAiPromptMinimal5;

  /// No description provided for @onboardingAiPromptAnime1.
  ///
  /// In en, this message translates to:
  /// **'an anime summer sky with towering clouds over a quiet seaside railway'**
  String get onboardingAiPromptAnime1;

  /// No description provided for @onboardingAiPromptAnime2.
  ///
  /// In en, this message translates to:
  /// **'an anime night city seen from a hilltop with warm lights and a sky of stars'**
  String get onboardingAiPromptAnime2;

  /// No description provided for @onboardingAiPromptAnime3.
  ///
  /// In en, this message translates to:
  /// **'an anime forest shrine with glowing spirits drifting in soft green light'**
  String get onboardingAiPromptAnime3;

  /// No description provided for @onboardingAiPromptAnime4.
  ///
  /// In en, this message translates to:
  /// **'an anime rainy street at dusk with glowing shop lights and puddle reflections'**
  String get onboardingAiPromptAnime4;

  /// No description provided for @onboardingAiPromptAnime5.
  ///
  /// In en, this message translates to:
  /// **'an anime meadow at golden hour with wind sweeping through tall grass'**
  String get onboardingAiPromptAnime5;

  /// No description provided for @onboardingAiPromptMeshGradient1.
  ///
  /// In en, this message translates to:
  /// **'a smooth mesh gradient of tangerine, pink and violet with soft grain'**
  String get onboardingAiPromptMeshGradient1;

  /// No description provided for @onboardingAiPromptMeshGradient2.
  ///
  /// In en, this message translates to:
  /// **'a deep mesh gradient of navy and teal with a glowing lime highlight'**
  String get onboardingAiPromptMeshGradient2;

  /// No description provided for @onboardingAiPromptMeshGradient3.
  ///
  /// In en, this message translates to:
  /// **'a soft mesh gradient of sky blue, lavender and warm cream'**
  String get onboardingAiPromptMeshGradient3;

  /// No description provided for @onboardingAiPromptMeshGradient4.
  ///
  /// In en, this message translates to:
  /// **'a bold mesh gradient of crimson and gold flowing like silk'**
  String get onboardingAiPromptMeshGradient4;

  /// No description provided for @onboardingAiPromptMeshGradient5.
  ///
  /// In en, this message translates to:
  /// **'a calm mesh gradient of sage, mint and pale sand with gentle light'**
  String get onboardingAiPromptMeshGradient5;

  /// No description provided for @onboardingAiPromptCyberpunk1.
  ///
  /// In en, this message translates to:
  /// **'a cyberpunk street at night in the rain with neon reflections and steam'**
  String get onboardingAiPromptCyberpunk1;

  /// No description provided for @onboardingAiPromptCyberpunk2.
  ///
  /// In en, this message translates to:
  /// **'a towering neon city seen from a rooftop with flying cars streaking past'**
  String get onboardingAiPromptCyberpunk2;

  /// No description provided for @onboardingAiPromptCyberpunk3.
  ///
  /// In en, this message translates to:
  /// **'a quiet cyberpunk canal lined with glowing shops and floating lanterns'**
  String get onboardingAiPromptCyberpunk3;

  /// No description provided for @onboardingAiPromptCyberpunk4.
  ///
  /// In en, this message translates to:
  /// **'a cyberpunk skyline at dawn with glass towers in pink and teal haze'**
  String get onboardingAiPromptCyberpunk4;

  /// No description provided for @onboardingAiPromptCyberpunk5.
  ///
  /// In en, this message translates to:
  /// **'a lone motorbike on a neon bridge over a misty futuristic city'**
  String get onboardingAiPromptCyberpunk5;

  /// No description provided for @onboardingAiPromptSpace1.
  ///
  /// In en, this message translates to:
  /// **'a ringed gas giant rising over a rocky moon with stars filling the black sky'**
  String get onboardingAiPromptSpace1;

  /// No description provided for @onboardingAiPromptSpace2.
  ///
  /// In en, this message translates to:
  /// **'a colorful nebula in violet and teal with bright young stars'**
  String get onboardingAiPromptSpace2;

  /// No description provided for @onboardingAiPromptSpace3.
  ///
  /// In en, this message translates to:
  /// **'a spiral galaxy seen face-on with a glowing core and dusty blue arms'**
  String get onboardingAiPromptSpace3;

  /// No description provided for @onboardingAiPromptSpace4.
  ///
  /// In en, this message translates to:
  /// **'an astronaut drifting above Earth at sunrise with a thin blue atmosphere'**
  String get onboardingAiPromptSpace4;

  /// No description provided for @onboardingAiPromptSpace5.
  ///
  /// In en, this message translates to:
  /// **'a total solar eclipse over a silent mountain range'**
  String get onboardingAiPromptSpace5;

  /// No description provided for @onboardingAiPromptSynthwave1.
  ///
  /// In en, this message translates to:
  /// **'a synthwave sunset with a striped sun over a glowing neon grid'**
  String get onboardingAiPromptSynthwave1;

  /// No description provided for @onboardingAiPromptSynthwave2.
  ///
  /// In en, this message translates to:
  /// **'a retro car driving toward a magenta sun on an empty coastal road'**
  String get onboardingAiPromptSynthwave2;

  /// No description provided for @onboardingAiPromptSynthwave3.
  ///
  /// In en, this message translates to:
  /// **'wireframe mountains under a starry purple sky with a chrome sun'**
  String get onboardingAiPromptSynthwave3;

  /// No description provided for @onboardingAiPromptSynthwave4.
  ///
  /// In en, this message translates to:
  /// **'a synthwave beach with palm silhouettes and a glowing pink horizon'**
  String get onboardingAiPromptSynthwave4;

  /// No description provided for @onboardingAiPromptSynthwave5.
  ///
  /// In en, this message translates to:
  /// **'a retro city skyline at night in pink and cyan neon haze'**
  String get onboardingAiPromptSynthwave5;

  /// No description provided for @onboardingAiPromptPixelArt1.
  ///
  /// In en, this message translates to:
  /// **'a pixel art cabin in a snowy forest with warm glowing windows at night'**
  String get onboardingAiPromptPixelArt1;

  /// No description provided for @onboardingAiPromptPixelArt2.
  ///
  /// In en, this message translates to:
  /// **'a pixel art seaside town at sunset with boats in the harbor'**
  String get onboardingAiPromptPixelArt2;

  /// No description provided for @onboardingAiPromptPixelArt3.
  ///
  /// In en, this message translates to:
  /// **'a pixel art castle on a floating island above the clouds'**
  String get onboardingAiPromptPixelArt3;

  /// No description provided for @onboardingAiPromptPixelArt4.
  ///
  /// In en, this message translates to:
  /// **'a pixel art night sky over a quiet lake with fireflies'**
  String get onboardingAiPromptPixelArt4;

  /// No description provided for @onboardingAiPromptPixelArt5.
  ///
  /// In en, this message translates to:
  /// **'a pixel art cherry blossom path leading to a small temple'**
  String get onboardingAiPromptPixelArt5;

  /// No description provided for @onboardingAiPromptRender3d1.
  ///
  /// In en, this message translates to:
  /// **'a 3D render of soft clay shapes in pastel colors with gentle shadows'**
  String get onboardingAiPromptRender3d1;

  /// No description provided for @onboardingAiPromptRender3d2.
  ///
  /// In en, this message translates to:
  /// **'a 3D render of a tiny floating island with a waterfall and trees'**
  String get onboardingAiPromptRender3d2;

  /// No description provided for @onboardingAiPromptRender3d3.
  ///
  /// In en, this message translates to:
  /// **'a 3D render of glossy glass waves in blue and violet under studio light'**
  String get onboardingAiPromptRender3d3;

  /// No description provided for @onboardingAiPromptRender3d4.
  ///
  /// In en, this message translates to:
  /// **'a 3D render of a cozy miniature room inside a glowing cube'**
  String get onboardingAiPromptRender3d4;

  /// No description provided for @onboardingAiPromptRender3d5.
  ///
  /// In en, this message translates to:
  /// **'a 3D render of chrome bubbles floating over a calm pink sea'**
  String get onboardingAiPromptRender3d5;

  /// No description provided for @onboardingAiPromptOilPainting1.
  ///
  /// In en, this message translates to:
  /// **'an oil painting of a stormy sea with a small ship under a dramatic sky'**
  String get onboardingAiPromptOilPainting1;

  /// No description provided for @onboardingAiPromptOilPainting2.
  ///
  /// In en, this message translates to:
  /// **'an oil painting of a sunlit poppy field with a distant farmhouse'**
  String get onboardingAiPromptOilPainting2;

  /// No description provided for @onboardingAiPromptOilPainting3.
  ///
  /// In en, this message translates to:
  /// **'an oil painting of a misty harbor at dawn with old wooden boats'**
  String get onboardingAiPromptOilPainting3;

  /// No description provided for @onboardingAiPromptOilPainting4.
  ///
  /// In en, this message translates to:
  /// **'an oil painting of an autumn forest path in thick, rich brushstrokes'**
  String get onboardingAiPromptOilPainting4;

  /// No description provided for @onboardingAiPromptOilPainting5.
  ///
  /// In en, this message translates to:
  /// **'an oil painting of a moonlit canal town with warm glowing windows'**
  String get onboardingAiPromptOilPainting5;

  /// No description provided for @onboardingAiPromptUkiyoE1.
  ///
  /// In en, this message translates to:
  /// **'a ukiyo-e great wave under a pale moon with a snowy mountain far away'**
  String get onboardingAiPromptUkiyoE1;

  /// No description provided for @onboardingAiPromptUkiyoE2.
  ///
  /// In en, this message translates to:
  /// **'a ukiyo-e snowy village at night with glowing paper lanterns'**
  String get onboardingAiPromptUkiyoE2;

  /// No description provided for @onboardingAiPromptUkiyoE3.
  ///
  /// In en, this message translates to:
  /// **'a ukiyo-e scene of cranes flying over misty mountains at dawn'**
  String get onboardingAiPromptUkiyoE3;

  /// No description provided for @onboardingAiPromptUkiyoE4.
  ///
  /// In en, this message translates to:
  /// **'a ukiyo-e wooden bridge under cherry blossoms on a spring day'**
  String get onboardingAiPromptUkiyoE4;

  /// No description provided for @onboardingAiPromptUkiyoE5.
  ///
  /// In en, this message translates to:
  /// **'a ukiyo-e red sun over a calm indigo sea with small fishing boats'**
  String get onboardingAiPromptUkiyoE5;

  /// Creator byline for the daily featured wallpaper.
  ///
  /// In en, this message translates to:
  /// **'by {name}'**
  String wallpaperWotdByline(String name);

  /// Label for the archive of past daily wallpapers.
  ///
  /// In en, this message translates to:
  /// **'Past picks'**
  String get wallpaperWotdPastPicks;

  /// Accessibility label for a past Wall of the Day wallpaper and its pick date.
  ///
  /// In en, this message translates to:
  /// **'{wallpaper}, picked {date}'**
  String wallpaperWotdPickedOn(String wallpaper, String date);

  /// Accessibility label for opening the Wall of the Day archive.
  ///
  /// In en, this message translates to:
  /// **'See past walls of the day'**
  String get wallpaperWotdSeePast;

  /// Message when the Wall of the Day home screen shortcut fails to load. A Try again button is next to it.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load the Wall of the Day'**
  String get wallpaperWotdLoadError;

  /// Message when the Wall of the Day home screen shortcut finds no wall to show.
  ///
  /// In en, this message translates to:
  /// **'No Wall of the Day to show right now'**
  String get wallpaperWotdNoneNow;

  /// Title and accessibility label for the daily featured wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Wall of the day'**
  String get wallpaperWotdTitle;

  /// Accessibility label for the profile button.
  ///
  /// In en, this message translates to:
  /// **'Your profile'**
  String get wallpaperYourProfile;

  /// Settings row title that opens the iOS widget guide.
  ///
  /// In en, this message translates to:
  /// **'Widgets'**
  String get widgetsSettingsTitle;

  /// Settings row subtitle for the iOS widget guide.
  ///
  /// In en, this message translates to:
  /// **'Add Prism to your Home Screen and Lock Screen'**
  String get widgetsSettingsSubtitle;

  /// Title of the sheet that teaches how to add Prism iOS widgets.
  ///
  /// In en, this message translates to:
  /// **'Add Prism widgets'**
  String get widgetsGuideTitle;

  /// Segment label for the Home Screen widget steps.
  ///
  /// In en, this message translates to:
  /// **'Home Screen'**
  String get widgetsGuideHomeTab;

  /// Segment label for the Lock Screen widget steps.
  ///
  /// In en, this message translates to:
  /// **'Lock Screen'**
  String get widgetsGuideLockTab;

  /// Step 1 to add a widget to the Home Screen.
  ///
  /// In en, this message translates to:
  /// **'Touch and hold an empty area of your Home Screen until the apps jiggle.'**
  String get widgetsGuideHomeStep1;

  /// Step 2 to add a widget to the Home Screen.
  ///
  /// In en, this message translates to:
  /// **'Tap Edit, then tap Add Widget.'**
  String get widgetsGuideHomeStep2;

  /// Step 3 to add a widget to the Home Screen.
  ///
  /// In en, this message translates to:
  /// **'Search for Prism, pick a size, then tap Add Widget.'**
  String get widgetsGuideHomeStep3;

  /// Step 1 to add a widget to the Lock Screen.
  ///
  /// In en, this message translates to:
  /// **'Touch and hold your Lock Screen, then tap Customize.'**
  String get widgetsGuideLockStep1;

  /// Step 2 to add a widget to the Lock Screen.
  ///
  /// In en, this message translates to:
  /// **'Tap Lock Screen, then tap the widget area under the clock.'**
  String get widgetsGuideLockStep2;

  /// Step 3 to add a widget to the Lock Screen.
  ///
  /// In en, this message translates to:
  /// **'Pick Prism, then tap a widget to add it.'**
  String get widgetsGuideLockStep3;

  /// Accessibility label for the Home Screen widget illustration.
  ///
  /// In en, this message translates to:
  /// **'A phone with the Wall of the Day widget on the Home Screen'**
  String get widgetsGuideHomeIllustration;

  /// Accessibility label for the Lock Screen widget illustration.
  ///
  /// In en, this message translates to:
  /// **'A phone with Prism widgets on the Lock Screen'**
  String get widgetsGuideLockIllustration;

  /// Button that closes the widget guide sheet.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get widgetsGuideDone;

  /// Title of the card on Wall of the Day that promotes the Home Screen widget.
  ///
  /// In en, this message translates to:
  /// **'Wall of the Day on your Home Screen'**
  String get widgetsCardTitle;

  /// Body of the card on Wall of the Day that promotes the Home Screen widget.
  ///
  /// In en, this message translates to:
  /// **'Add the widget and see a new wall every day.'**
  String get widgetsCardBody;

  /// Button on the Wall of the Day widget card that opens the widget guide.
  ///
  /// In en, this message translates to:
  /// **'Show me how'**
  String get widgetsCardAction;

  /// Tooltip and label for the button that dismisses the Wall of the Day widget card.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get widgetsCardDismiss;

  /// Heading for the user's folders of saved wallpapers in the Library.
  ///
  /// In en, this message translates to:
  /// **'Folders'**
  String get foldersTitle;

  /// Action and sheet title for saving a wallpaper into one or more of the user's folders.
  ///
  /// In en, this message translates to:
  /// **'Save to folder'**
  String get foldersSaveToFolder;

  /// Title of the folder picker sheet, and the action on the toast shown after a wallpaper is favourited.
  ///
  /// In en, this message translates to:
  /// **'Add to folder'**
  String get foldersAddToFolder;

  /// Label of the card, row and sheet that create a new folder.
  ///
  /// In en, this message translates to:
  /// **'New folder'**
  String get foldersNewFolder;

  /// Hint in the text field for a folder name.
  ///
  /// In en, this message translates to:
  /// **'Folder name'**
  String get foldersNameHint;

  /// Button that creates a folder with the typed name.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get foldersCreate;

  /// Button on the New folder page that creates the folder.
  ///
  /// In en, this message translates to:
  /// **'Create folder'**
  String get foldersCreateFolder;

  /// Row in the Add to folder sheet that opens the New folder page.
  ///
  /// In en, this message translates to:
  /// **'Create new folder'**
  String get foldersCreateNewFolder;

  /// Subtitle under Create new folder in the Add to folder sheet.
  ///
  /// In en, this message translates to:
  /// **'Organise your saves'**
  String get foldersCreateNewFolderSubtitle;

  /// Help line on the New folder page of the Add to folder sheet.
  ///
  /// In en, this message translates to:
  /// **'Make a folder for your walls. You can edit it later.'**
  String get foldersNewFolderHelp;

  /// Short line in the Add to folder sheet when the user has no folders.
  ///
  /// In en, this message translates to:
  /// **'You have no folders yet.'**
  String get foldersPickerEmpty;

  /// Error under the name field when creating a folder fails.
  ///
  /// In en, this message translates to:
  /// **'Could not create the folder. Try again.'**
  String get foldersCreateFailed;

  /// Tooltip of the button that clears the folder name field.
  ///
  /// In en, this message translates to:
  /// **'Clear name'**
  String get foldersClearName;

  /// Number of wallpapers in a folder.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No wallpapers} =1{1 wallpaper} other{{count} wallpapers}}'**
  String foldersItemCount(int count);

  /// Confirmation after saving a wallpaper to folders.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Saved to 1 folder.} other{Saved to {count} folders.}}'**
  String foldersSavedToCount(int count);

  /// Confirmation after the user changes which folders hold a wallpaper without adding it to a new one.
  ///
  /// In en, this message translates to:
  /// **'Folders updated.'**
  String get foldersUpdated;

  /// Error after a folder save fails.
  ///
  /// In en, this message translates to:
  /// **'Could not save to folders. Try again.'**
  String get foldersSaveFailed;

  /// Error after a rename, delete or removal fails.
  ///
  /// In en, this message translates to:
  /// **'Could not update the folder. Try again.'**
  String get foldersUpdateFailed;

  /// Menu action that renames a folder.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get foldersRename;

  /// Title of the sheet that renames a folder.
  ///
  /// In en, this message translates to:
  /// **'Rename folder'**
  String get foldersRenameTitle;

  /// Menu action that deletes a folder.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get foldersDelete;

  /// Title of the confirm before deleting a folder. name is the folder name the user typed.
  ///
  /// In en, this message translates to:
  /// **'Delete {name}?'**
  String foldersDeleteTitle(String name);

  /// Message in the confirm before deleting a folder.
  ///
  /// In en, this message translates to:
  /// **'The wallpapers stay in your favourites.'**
  String get foldersDeleteMessage;

  /// Confirm button that deletes a folder.
  ///
  /// In en, this message translates to:
  /// **'Delete folder'**
  String get foldersDeleteConfirm;

  /// Confirmation after a folder is deleted.
  ///
  /// In en, this message translates to:
  /// **'Folder deleted.'**
  String get foldersDeleted;

  /// Title of the confirm before removing a wallpaper from a folder.
  ///
  /// In en, this message translates to:
  /// **'Remove from this folder?'**
  String get foldersRemoveTitle;

  /// Message in the confirm before removing a wallpaper from a folder.
  ///
  /// In en, this message translates to:
  /// **'It stays in your favourites.'**
  String get foldersRemoveMessage;

  /// Confirm button that removes a wallpaper from a folder.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get foldersRemoveConfirm;

  /// Confirmation after a wallpaper is removed from a folder.
  ///
  /// In en, this message translates to:
  /// **'Removed from the folder.'**
  String get foldersRemoved;

  /// Title of the empty state of a folder.
  ///
  /// In en, this message translates to:
  /// **'This folder is empty'**
  String get foldersEmptyTitle;

  /// Body of the empty state of a folder.
  ///
  /// In en, this message translates to:
  /// **'Hold the heart on a wallpaper to save it here.'**
  String get foldersEmptyBody;

  /// Title of the error state of a folder.
  ///
  /// In en, this message translates to:
  /// **'Could not load this folder.'**
  String get foldersLoadError;

  /// Title when a folder link points to a folder that is gone or belongs to someone else.
  ///
  /// In en, this message translates to:
  /// **'This folder is not available'**
  String get foldersNotFoundTitle;

  /// Body when a folder link points to a folder that is gone.
  ///
  /// In en, this message translates to:
  /// **'It may have been deleted.'**
  String get foldersNotFoundBody;

  /// Feature name in the sign-in prompt, as in 'Sign in to use folders'.
  ///
  /// In en, this message translates to:
  /// **'folders'**
  String get foldersSignInFeature;

  /// Tooltip of the folder page overflow menu.
  ///
  /// In en, this message translates to:
  /// **'More options'**
  String get foldersMoreOptions;

  /// Home mood name for soft, pastel wallpapers.
  ///
  /// In en, this message translates to:
  /// **'Dreamy'**
  String get moodDreamyTitle;

  /// One line under the Dreamy mood title.
  ///
  /// In en, this message translates to:
  /// **'Soft skies and pastel light.'**
  String get moodDreamyBody;

  /// Home mood name for dark, calm wallpapers.
  ///
  /// In en, this message translates to:
  /// **'Dark and quiet'**
  String get moodDarkQuietTitle;

  /// One line under the Dark and quiet mood title.
  ///
  /// In en, this message translates to:
  /// **'Low light, easy on the eyes.'**
  String get moodDarkQuietBody;

  /// Home mood name for saturated, colourful wallpapers.
  ///
  /// In en, this message translates to:
  /// **'Bright and bold'**
  String get moodBrightBoldTitle;

  /// One line under the Bright and bold mood title.
  ///
  /// In en, this message translates to:
  /// **'Big colour to wake up your screen.'**
  String get moodBrightBoldBody;

  /// Home mood name for simple, uncluttered wallpapers.
  ///
  /// In en, this message translates to:
  /// **'Minimal'**
  String get moodMinimalTitle;

  /// One line under the Minimal mood title.
  ///
  /// In en, this message translates to:
  /// **'Simple shapes and room to breathe.'**
  String get moodMinimalBody;

  /// Home mood name for wallpapers that work as iOS 26 Spatial Scenes. Keep "Spatial" as Apple's feature name.
  ///
  /// In en, this message translates to:
  /// **'Spatial ready'**
  String get moodSpatialReadyTitle;

  /// One line under the Spatial ready mood title. "Spatial Scene" is Apple's iOS 26 feature name.
  ///
  /// In en, this message translates to:
  /// **'Made to pop as a Spatial Scene.'**
  String get moodSpatialReadyBody;

  /// Home mood name for wallpapers that work with the iOS Lock Screen Depth Effect.
  ///
  /// In en, this message translates to:
  /// **'Depth ready'**
  String get moodDepthReadyTitle;

  /// One line under the Depth ready mood title. Refers to the Lock Screen clock.
  ///
  /// In en, this message translates to:
  /// **'The subject steps in front of your clock.'**
  String get moodDepthReadyBody;

  /// Accessibility label for the row of mood chips on Home.
  ///
  /// In en, this message translates to:
  /// **'Moods'**
  String get moodChipRowLabel;

  /// Button on a Home mood row that opens the full mood page.
  ///
  /// In en, this message translates to:
  /// **'See all'**
  String get moodSeeAll;

  /// Accessibility hint for the See all button. {mood} is a mood name such as Dreamy.
  ///
  /// In en, this message translates to:
  /// **'Opens all {mood} wallpapers'**
  String moodSeeAllHint(String mood);

  /// Error title on a mood page when the walls fail to load.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load these wallpapers'**
  String get moodLoadError;

  /// Empty state title on a mood page.
  ///
  /// In en, this message translates to:
  /// **'No wallpapers here yet'**
  String get moodEmptyTitle;

  /// Empty state body on a mood page.
  ///
  /// In en, this message translates to:
  /// **'New wallpapers join every day.'**
  String get moodEmptyBody;

  /// Accessibility description for a wallpaper history tile.
  ///
  /// In en, this message translates to:
  /// **'{current}Set again. {target}, {date}'**
  String wallpaperHistoryTileSemantic(String current, String target, String date);

  /// Title of the wallpaper history screen.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper history'**
  String get wallpaperHistoryTitle;

  /// Description for the history introduction in the library.
  ///
  /// In en, this message translates to:
  /// **'The wallpapers you set, so you can set them again.'**
  String get wallpaperLibraryHistoryBody;

  /// Title for the history introduction in the library.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper history'**
  String get wallpaperLibraryHistoryTitle;

  /// Action to open wallpaper history.
  ///
  /// In en, this message translates to:
  /// **'Open history'**
  String get wallpaperLibraryOpenHistory;

  /// Section heading for recently set wallpapers.
  ///
  /// In en, this message translates to:
  /// **'Recently set'**
  String get wallpaperRecentlySet;

  /// Accessibility label to set a recently set wallpaper again.
  ///
  /// In en, this message translates to:
  /// **'Set this wallpaper again'**
  String get wallpaperSetAgain;

  /// Accessibility label for the favourites sort menu.
  ///
  /// In en, this message translates to:
  /// **'Sort'**
  String get wallpaperSort;

  /// Headline on each round of the This or that quiz, above two wallpapers side by side.
  ///
  /// In en, this message translates to:
  /// **'Pick the one you like more'**
  String get tasteQuizTitle;

  /// Small label above the quiz headline on rounds that show wallpapers from categories the user did not pick.
  ///
  /// In en, this message translates to:
  /// **'Wild card'**
  String get tasteQuizWildCard;

  /// Quiz progress, for example 1 of 6.
  ///
  /// In en, this message translates to:
  /// **'{current} of {total}'**
  String tasteQuizProgress(int current, int total);

  /// Screen reader label for the quiz progress.
  ///
  /// In en, this message translates to:
  /// **'Round {current} of {total}'**
  String tasteQuizProgressLabel(int current, int total);

  /// Button that ends the This or that quiz early and continues.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get tasteQuizSkip;

  /// Screen reader label for one of the two wallpapers in a quiz round.
  ///
  /// In en, this message translates to:
  /// **'Pick this wallpaper, {position} of {total}'**
  String tasteQuizPickLabel(int position, int total);

  /// Title of the short screen after the quiz that shows the wallpapers the feed will lead with.
  ///
  /// In en, this message translates to:
  /// **'Tuning your feed'**
  String get tasteQuizTuningTitle;

  /// One line that describes the user's picks. tone is dark or light, density is minimal or busy, and tag is a wallpaper tag such as neon, shown as stored.
  ///
  /// In en, this message translates to:
  /// **'{tone, select, dark{Dark} other{Light}}, {density, select, minimal{minimal} other{detailed}}, a bit of {tag}'**
  String tasteQuizSummaryFull(String tone, String density, String tag);

  /// One line that describes the user's picks. tone is dark or light, density is minimal or busy.
  ///
  /// In en, this message translates to:
  /// **'{tone, select, dark{Dark} other{Light}} and {density, select, minimal{minimal} other{detailed}}'**
  String tasteQuizSummaryToneDensity(String tone, String density);

  /// One line that describes the user's picks. tone is dark or light, and tag is a wallpaper tag such as neon, shown as stored.
  ///
  /// In en, this message translates to:
  /// **'{tone, select, dark{Dark} other{Light}}, with a bit of {tag}'**
  String tasteQuizSummaryToneTag(String tone, String tag);

  /// One line that describes the user's picks. density is minimal or busy, and tag is a wallpaper tag such as neon, shown as stored.
  ///
  /// In en, this message translates to:
  /// **'{density, select, minimal{Minimal} other{Detailed}}, with a bit of {tag}'**
  String tasteQuizSummaryDensityTag(String density, String tag);

  /// One line that describes the user's picks. tone is dark or light.
  ///
  /// In en, this message translates to:
  /// **'{tone, select, dark{Mostly dark walls} other{Mostly light walls}}'**
  String tasteQuizSummaryTone(String tone);

  /// One line that describes the user's picks. density is minimal or busy.
  ///
  /// In en, this message translates to:
  /// **'{density, select, minimal{Mostly minimal walls} other{Mostly detailed walls}}'**
  String tasteQuizSummaryDensity(String density);

  /// One line that describes the user's picks. tag is a wallpaper tag such as neon, shown as stored.
  ///
  /// In en, this message translates to:
  /// **'More {tag} walls'**
  String tasteQuizSummaryTag(String tag);

  /// Shown after the quiz when the picks do not clearly agree on a style.
  ///
  /// In en, this message translates to:
  /// **'Your feed is ready'**
  String get tasteQuizSummaryReady;

  /// Button in the Tune your feed sheet that runs the This or that quiz again. This or that is the quiz name.
  ///
  /// In en, this message translates to:
  /// **'Retake This or that'**
  String get tasteQuizRetake;

  /// Toast when the walls for a quiz retake do not load.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load walls. Check your connection and try again.'**
  String get tasteQuizRetakeFailed;

  /// Label on a folder that others can see.
  ///
  /// In en, this message translates to:
  /// **'Public'**
  String get foldersPublic;

  /// Folder menu action that lets others see the folder.
  ///
  /// In en, this message translates to:
  /// **'Make public'**
  String get foldersMakePublic;

  /// Folder menu action that hides the folder from others.
  ///
  /// In en, this message translates to:
  /// **'Make private'**
  String get foldersMakePrivate;

  /// Button and sheet title that creates a folder which fills itself from rules.
  ///
  /// In en, this message translates to:
  /// **'New smart folder'**
  String get foldersSmartNew;

  /// Short label on a folder that fills itself from rules.
  ///
  /// In en, this message translates to:
  /// **'Smart'**
  String get foldersSmartTag;

  /// One line under the title of the new smart folder sheet.
  ///
  /// In en, this message translates to:
  /// **'Pick rules once. New wallpapers that match go in by themselves.'**
  String get foldersSmartIntro;

  /// Heading above the rule chips in the smart folder sheet.
  ///
  /// In en, this message translates to:
  /// **'Rules'**
  String get foldersSmartRulesTitle;

  /// Explains that rule kinds join with AND and choices inside a kind join with OR.
  ///
  /// In en, this message translates to:
  /// **'A wallpaper must match each kind you pick. Inside one kind, any choice counts.'**
  String get foldersSmartRulesHint;

  /// Rule kind: the mood of a wallpaper, for example Dreamy.
  ///
  /// In en, this message translates to:
  /// **'Mood'**
  String get foldersSmartKindMood;

  /// Rule kind: a main colour of a wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Colour'**
  String get foldersSmartKindColour;

  /// Rule kind: the category of a wallpaper, for example Nature.
  ///
  /// In en, this message translates to:
  /// **'Category'**
  String get foldersSmartKindCategory;

  /// Rule: only wallpapers from creators the user follows.
  ///
  /// In en, this message translates to:
  /// **'Creators I follow'**
  String get foldersSmartKindFollowed;

  /// Rule kind: wallpapers from one chosen creator.
  ///
  /// In en, this message translates to:
  /// **'Creator'**
  String get foldersSmartKindCreator;

  /// Rule: only wallpapers that also have a desktop version.
  ///
  /// In en, this message translates to:
  /// **'Desktop version'**
  String get foldersSmartKindDesktop;

  /// Heading above the on or off rules: Creators I follow, Has a desktop version, Editors' Choice.
  ///
  /// In en, this message translates to:
  /// **'Only'**
  String get foldersSmartKindOnly;

  /// Shown in the Creator row when the user follows nobody.
  ///
  /// In en, this message translates to:
  /// **'Follow creators to pick one here.'**
  String get foldersSmartNoCreators;

  /// Shown when the user tries to add a fourth kind of rule.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{You can use 1 kind of rule.} other{You can use up to {count} kinds of rule.}}'**
  String foldersSmartKindLimit(int count);

  /// Shown when the user picks too many choices in one rule kind.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{You can pick 1 choice in one kind.} other{You can pick up to {count} choices in one kind.}}'**
  String foldersSmartValueLimit(int count);

  /// Heading above the grid of wallpapers that match the rules.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get foldersSmartPreviewTitle;

  /// How many wallpapers match the rules now.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{0 matches} =1{1 match} other{{count} matches}}'**
  String foldersSmartMatches(int count);

  /// More than this many wallpapers match the rules. The folder keeps the newest ones.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{{count}+ matches}}'**
  String foldersSmartMatchesMore(int count);

  /// Shown under 0 matches in the smart folder preview.
  ///
  /// In en, this message translates to:
  /// **'No wallpaper matches all these rules yet. Remove a rule to see more, or save the folder and new matches go in when they arrive.'**
  String get foldersSmartNoMatchesHint;

  /// Shown in the preview before the user picks a rule.
  ///
  /// In en, this message translates to:
  /// **'Pick a rule to see the wallpapers that match.'**
  String get foldersSmartPickRule;

  /// Shown when the preview of matching wallpapers fails to load.
  ///
  /// In en, this message translates to:
  /// **'Could not load the preview.'**
  String get foldersSmartPreviewError;

  /// Button that creates the smart folder.
  ///
  /// In en, this message translates to:
  /// **'Create smart folder'**
  String get foldersSmartCreate;

  /// Button that saves changed rules of a smart folder.
  ///
  /// In en, this message translates to:
  /// **'Save rules'**
  String get foldersSmartSaveRules;

  /// Button under a smart folder title that opens its rules.
  ///
  /// In en, this message translates to:
  /// **'Edit rules'**
  String get foldersSmartEditRules;

  /// Toast after a smart folder is created.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Smart folder created. New matches go in when they arrive.} =1{Smart folder created with 1 wallpaper.} other{Smart folder created with {count} wallpapers.}}'**
  String foldersSmartCreated(int count);

  /// Toast after the rules of a smart folder are saved.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Rules saved. Nothing matches yet.} =1{Rules saved. 1 wallpaper matches.} other{Rules saved. {count} wallpapers match.}}'**
  String foldersSmartRulesSaved(int count);

  /// Shown when the user already has the most smart folders allowed.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{You can have up to {count} smart folders. Delete one to make another.}}'**
  String foldersSmartLimitRefused(int count);

  /// Shown when the user changed smart folders too often today.
  ///
  /// In en, this message translates to:
  /// **'Too many changes today. Try again tomorrow.'**
  String get foldersSmartTooManyChanges;

  /// Shown when creating a smart folder or saving its rules fails.
  ///
  /// In en, this message translates to:
  /// **'Could not save the smart folder. Check your connection and try again.'**
  String get foldersSmartSaveFailed;

  /// Title on an empty smart folder.
  ///
  /// In en, this message translates to:
  /// **'Nothing matches yet'**
  String get foldersSmartEmptyTitle;

  /// Body on an empty smart folder.
  ///
  /// In en, this message translates to:
  /// **'New wallpapers that match the rules go in by themselves.'**
  String get foldersSmartEmptyBody;

  /// One rule kind and its choices under a smart folder title, for example Colour: Blue, Teal.
  ///
  /// In en, this message translates to:
  /// **'{kind}: {values}'**
  String foldersSmartRuleSummary(String kind, String values);

  /// Screen reader label for the rules under a smart folder title.
  ///
  /// In en, this message translates to:
  /// **'Rules: {rules}'**
  String foldersSmartRulesLabel(String rules);

  /// Title of the dialog before a folder becomes public.
  ///
  /// In en, this message translates to:
  /// **'Make this folder public?'**
  String get foldersMakePublicTitle;

  /// One line that says what others see when a folder is public.
  ///
  /// In en, this message translates to:
  /// **'Anyone on Prism can see its name and wallpapers, follow it and open its link. Links you share keep their preview even if you make it private later.'**
  String get foldersMakePublicMessage;

  /// Title of the dialog before a public folder becomes private.
  ///
  /// In en, this message translates to:
  /// **'Make this folder private?'**
  String get foldersMakePrivateTitle;

  /// One line that says what happens when a public folder becomes private.
  ///
  /// In en, this message translates to:
  /// **'Only you will see it. Its link stops working and its followers lose it.'**
  String get foldersMakePrivateMessage;

  /// Toast after a folder becomes public.
  ///
  /// In en, this message translates to:
  /// **'This folder is now public.'**
  String get foldersMadePublic;

  /// Toast after a folder becomes private.
  ///
  /// In en, this message translates to:
  /// **'This folder is now private.'**
  String get foldersMadePrivate;

  /// Toast when the folder name cannot be shown to others.
  ///
  /// In en, this message translates to:
  /// **'Rename this folder to make it public.'**
  String get foldersPublicNameRefused;

  /// Toast when a moderator hid the folder.
  ///
  /// In en, this message translates to:
  /// **'This folder was hidden after reports, so it cannot be public.'**
  String get foldersHiddenRefused;

  /// Toast when the daily limit for folder changes is reached.
  ///
  /// In en, this message translates to:
  /// **'You changed folders too many times today. Try again tomorrow.'**
  String get foldersLimitRefused;

  /// Button that follows a public folder.
  ///
  /// In en, this message translates to:
  /// **'Follow'**
  String get foldersFollow;

  /// Button state when the user follows a public folder. Tap to unfollow.
  ///
  /// In en, this message translates to:
  /// **'Following'**
  String get foldersFollowing;

  /// Number of people who follow a public folder.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No followers} =1{1 follower} other{{count} followers}}'**
  String foldersFollowerCount(int count);

  /// Owner line on a public folder page.
  ///
  /// In en, this message translates to:
  /// **'By {name}'**
  String foldersByOwner(String name);

  /// Action and tooltip that shares a public folder link.
  ///
  /// In en, this message translates to:
  /// **'Share folder'**
  String get foldersShare;

  /// Menu action that reports a public folder.
  ///
  /// In en, this message translates to:
  /// **'Report folder'**
  String get foldersReport;

  /// Title of the Folders row in Search.
  ///
  /// In en, this message translates to:
  /// **'Folders to follow'**
  String get foldersDiscoverSectionTitle;

  /// Title of the page that lists public folders to follow.
  ///
  /// In en, this message translates to:
  /// **'Discover folders'**
  String get foldersDiscoverTitle;

  /// Discover folders tab: folders people follow, save and open most this week.
  ///
  /// In en, this message translates to:
  /// **'Trending'**
  String get foldersDiscoverTabTrending;

  /// Discover folders tab: folders that became public with enough wallpapers this week.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get foldersDiscoverTabNew;

  /// Discover folders tab: folders with the same moods and categories as the wallpapers the user saved.
  ///
  /// In en, this message translates to:
  /// **'Like your saves'**
  String get foldersDiscoverTabLikeYourSaves;

  /// Empty state title of the Trending tab.
  ///
  /// In en, this message translates to:
  /// **'No trending folders yet'**
  String get foldersDiscoverTrendingEmptyTitle;

  /// Empty state body of the Trending tab.
  ///
  /// In en, this message translates to:
  /// **'Folders that people follow and save this week show here.'**
  String get foldersDiscoverTrendingEmptyBody;

  /// Empty state title of the New tab.
  ///
  /// In en, this message translates to:
  /// **'No new folders this week'**
  String get foldersDiscoverNewEmptyTitle;

  /// Empty state body of the New tab.
  ///
  /// In en, this message translates to:
  /// **'Public folders can show here for a week after they reach 8 wallpapers.'**
  String get foldersDiscoverNewEmptyBody;

  /// Empty state title of the Like your saves tab.
  ///
  /// In en, this message translates to:
  /// **'Nothing like your saves yet'**
  String get foldersDiscoverSavesEmptyTitle;

  /// Empty state body of the Like your saves tab.
  ///
  /// In en, this message translates to:
  /// **'Save wallpapers you like. Folders with the same moods and categories show here.'**
  String get foldersDiscoverSavesEmptyBody;

  /// Button in an empty discover tab that opens the Trending tab.
  ///
  /// In en, this message translates to:
  /// **'See trending folders'**
  String get foldersDiscoverSeeTrending;

  /// Error when the discover folders lists do not load.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load folders'**
  String get foldersDiscoverLoadError;

  /// Error when the Like your saves tab cannot read the user's saved wallpapers.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read your saves'**
  String get foldersDiscoverSavesError;

  /// Screen reader label of the Follow button on a discover folder card.
  ///
  /// In en, this message translates to:
  /// **'Follow {name}'**
  String foldersDiscoverFollowNamed(String name);

  /// Screen reader label of the Following button on a discover folder card.
  ///
  /// In en, this message translates to:
  /// **'Unfollow {name}'**
  String foldersDiscoverUnfollowNamed(String name);

  /// Tag on an admin review card for a reported public folder.
  ///
  /// In en, this message translates to:
  /// **'Folder report'**
  String get adminFolderReport;

  /// Admin action: remove a reported folder from the discover lists. The folder stays public by link.
  ///
  /// In en, this message translates to:
  /// **'Hide from discovery'**
  String get adminHideFromDiscovery;

  /// Admin action: close a folder report and keep the folder in discovery.
  ///
  /// In en, this message translates to:
  /// **'Keep folder'**
  String get adminKeepFolder;

  /// Toast after an admin hides a folder from discovery.
  ///
  /// In en, this message translates to:
  /// **'Hidden from discovery. The folder still opens by link.'**
  String get adminFolderHiddenFromDiscovery;

  /// Toast after an admin keeps a reported folder.
  ///
  /// In en, this message translates to:
  /// **'Folder kept'**
  String get adminFolderKept;

  /// Title when a shared folder cannot be shown.
  ///
  /// In en, this message translates to:
  /// **'This folder is private or no longer exists'**
  String get foldersUnavailableTitle;

  /// Body when a shared folder cannot be shown.
  ///
  /// In en, this message translates to:
  /// **'The owner may have made it private or deleted it.'**
  String get foldersUnavailableBody;

  /// Toast when following or unfollowing a folder fails.
  ///
  /// In en, this message translates to:
  /// **'Could not update the follow. Try again.'**
  String get foldersFollowFailed;

  /// Heading of the public folders the user follows, in the Library.
  ///
  /// In en, this message translates to:
  /// **'Folders you follow'**
  String get foldersYouFollow;

  /// Title when a public folder has no wallpapers others can see.
  ///
  /// In en, this message translates to:
  /// **'No wallpapers here yet'**
  String get foldersPublicEmptyTitle;

  /// Body when a public folder has no wallpapers others can see.
  ///
  /// In en, this message translates to:
  /// **'New wallpapers show here when the owner adds them.'**
  String get foldersPublicEmptyBody;

  /// Notification setting for new wallpapers in followed folders.
  ///
  /// In en, this message translates to:
  /// **'Folders you follow'**
  String get notifSettingFolders;

  /// Description of the followed folders notification setting.
  ///
  /// In en, this message translates to:
  /// **'New wallpapers in folders you follow, once a day'**
  String get notifSettingFoldersDescription;

  /// Title of the daily push for new wallpapers in one followed folder.
  ///
  /// In en, this message translates to:
  /// **'New in {folderName}'**
  String notifPushFolderDigestTitleOne(String folderName);

  /// Title of the daily push for new wallpapers in several followed folders.
  ///
  /// In en, this message translates to:
  /// **'New in {folderName} and {count} more'**
  String notifPushFolderDigestTitleMore(String folderName, int count);

  /// Button on a category or mood page. Follows it for a daily push about new wallpapers.
  ///
  /// In en, this message translates to:
  /// **'Follow'**
  String get topicFollow;

  /// Button label when the user follows this category or mood. A tap stops following.
  ///
  /// In en, this message translates to:
  /// **'Following'**
  String get topicFollowing;

  /// Screen reader label of the Follow button. topic is a category or mood name.
  ///
  /// In en, this message translates to:
  /// **'Follow {topic}'**
  String topicFollowHint(String topic);

  /// Screen reader label of a button that stops following a category or mood.
  ///
  /// In en, this message translates to:
  /// **'Unfollow {topic}'**
  String topicUnfollowHint(String topic);

  /// Toast after the user follows a category or mood.
  ///
  /// In en, this message translates to:
  /// **'Following {topic}. With topic notifications on, you get at most one push a day about new wallpapers here.'**
  String topicFollowedToast(String topic);

  /// Toast when the user already follows the most topics allowed.
  ///
  /// In en, this message translates to:
  /// **'You can follow up to {max} topics. Unfollow one in Settings first.'**
  String topicFollowLimit(int max);

  /// Toast when follow or unfollow of a category or mood fails.
  ///
  /// In en, this message translates to:
  /// **'Could not update the follow. Check your connection and try again.'**
  String get topicFollowFailed;

  /// Button in the list of followed topics. Stops following that topic.
  ///
  /// In en, this message translates to:
  /// **'Unfollow'**
  String get topicUnfollow;

  /// Small label under a followed topic that is a category.
  ///
  /// In en, this message translates to:
  /// **'Category'**
  String get topicKindCategory;

  /// Small label under a followed topic that is a Home mood, such as Dreamy.
  ///
  /// In en, this message translates to:
  /// **'Mood'**
  String get topicKindMood;

  /// Header of the Home row of the categories and moods the user follows.
  ///
  /// In en, this message translates to:
  /// **'Following'**
  String get followingRowTitle;

  /// Screen reader label of the Home row of followed topics.
  ///
  /// In en, this message translates to:
  /// **'Categories and moods you follow'**
  String get followingRowLabel;

  /// Screen reader label of a followed topic that has new wallpapers.
  ///
  /// In en, this message translates to:
  /// **'{topic}, new wallpapers'**
  String topicNewWallpapers(String topic);

  /// Settings row and sheet title: the categories and moods the user follows.
  ///
  /// In en, this message translates to:
  /// **'Topics you follow'**
  String get followedTopicsTitle;

  /// Settings row subtitle: how many categories and moods the user follows.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{None yet} =1{1 topic} other{{count} topics}}'**
  String followedTopicsCount(int count);

  /// Empty state title of the followed topics sheet.
  ///
  /// In en, this message translates to:
  /// **'No topics yet'**
  String get followedTopicsEmptyTitle;

  /// Empty state body of the followed topics sheet.
  ///
  /// In en, this message translates to:
  /// **'Open a category or a mood and tap Follow. With topic notifications on, you get at most one push a day about new wallpapers there.'**
  String get followedTopicsEmptyBody;

  /// Notification setting for new wallpapers in followed categories and moods.
  ///
  /// In en, this message translates to:
  /// **'Topics you follow'**
  String get notifSettingTopics;

  /// Description of the followed topics notification setting.
  ///
  /// In en, this message translates to:
  /// **'New wallpapers in categories and moods you follow, once a day'**
  String get notifSettingTopicsDescription;

  /// Layout settings section header for the Home page.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get layoutHomeHeader;

  /// Layout setting switch. When on, Home shows a row of followed categories and moods.
  ///
  /// In en, this message translates to:
  /// **'Show topics you follow'**
  String get layoutFollowingRow;

  /// Footnote under the layout setting for the followed topics row.
  ///
  /// In en, this message translates to:
  /// **'A row at the top of For you. A dot marks a topic with new wallpapers.'**
  String get layoutFollowingRowFootnote;

  /// Daily push title: one new wallpaper in a followed category or mood.
  ///
  /// In en, this message translates to:
  /// **'A new wall in {topic}'**
  String notifPushTopicDigestTitleOne(String topic);

  /// Daily push title: new wallpapers in one followed category or mood.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{A new wall in {topic}} other{{count} new walls in {topic}}}'**
  String notifPushTopicDigestTitleSolo(int count, String topic);

  /// Daily push title: new wallpapers in two followed categories or moods.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{A new wall in {topic} and {secondTopic}} other{{count} new walls in {topic} and {secondTopic}}}'**
  String notifPushTopicDigestTitlePair(int count, String topic, String secondTopic);

  /// Daily push title: new wallpapers in three or more followed topics. others is always 2 or more.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{A new wall in {topic} and {others} other topics} other{{count} new walls in {topic} and {others} other topics}}'**
  String notifPushTopicDigestTitleGroup(int count, String topic, int others);

  /// Daily push body when the new wallpapers have no tags.
  ///
  /// In en, this message translates to:
  /// **'Tap to see what\'s new.'**
  String get notifPushTopicDigestBodyUntitled;

  /// History tab segment on Android: walls the user set as wallpaper or downloaded.
  ///
  /// In en, this message translates to:
  /// **'Set and downloaded'**
  String get historySetAndDownloaded;

  /// History tab segment on iOS, where the app cannot set wallpapers: walls the user downloaded.
  ///
  /// In en, this message translates to:
  /// **'Downloaded'**
  String get historyDownloaded;

  /// History tab segment: walls the user opened recently on this device.
  ///
  /// In en, this message translates to:
  /// **'Recently viewed'**
  String get historyRecentlyViewed;

  /// One line above the Set and downloaded list for a signed-in user.
  ///
  /// In en, this message translates to:
  /// **'Saved to your account, so these come back on a new phone.'**
  String get historySyncedNote;

  /// One line above the Set and downloaded list for a signed-out user.
  ///
  /// In en, this message translates to:
  /// **'Sign in to keep these on a new phone.'**
  String get historySyncedNoteGuest;

  /// Label under a history tile: the user set this wall as wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Set'**
  String get historyActionSet;

  /// Label under a history tile: the user downloaded this wall.
  ///
  /// In en, this message translates to:
  /// **'Downloaded'**
  String get historyActionDownloaded;

  /// Screen reader label of a history tile from the account. action is Set or Downloaded, time is when.
  ///
  /// In en, this message translates to:
  /// **'{action} at {time}'**
  String historySyncedTileLabel(String action, String time);

  /// Body of the confirm dialog before clearing the Set and downloaded list.
  ///
  /// In en, this message translates to:
  /// **'This removes the list here and in your account. Your wallpapers and downloads stay as they are.'**
  String get historyClearSyncedBody;

  /// Title of the confirm dialog before clearing the recently viewed list.
  ///
  /// In en, this message translates to:
  /// **'Clear recently viewed?'**
  String get historyClearViewedTitle;

  /// Body of the confirm dialog before clearing the recently viewed list.
  ///
  /// In en, this message translates to:
  /// **'This removes the wallpapers you opened from this list and from Home.'**
  String get historyClearViewedBody;

  /// Confirm button that clears the recently viewed list.
  ///
  /// In en, this message translates to:
  /// **'Clear recently viewed'**
  String get historyClearViewedAction;

  /// Empty state body of the Set and downloaded list on Android.
  ///
  /// In en, this message translates to:
  /// **'Wallpapers you set or download show up here, so you can find them again.'**
  String get historyEmptyBodyAndroid;

  /// Empty state body of the Downloaded list on iOS.
  ///
  /// In en, this message translates to:
  /// **'Wallpapers you download show up here, so you can find them again.'**
  String get historyEmptyBodyIos;

  /// Empty state title of the recently viewed list.
  ///
  /// In en, this message translates to:
  /// **'Nothing viewed yet'**
  String get historyViewedEmptyTitle;

  /// Empty state body of the recently viewed list.
  ///
  /// In en, this message translates to:
  /// **'Wallpapers you open show up here, so you can find them again.'**
  String get historyViewedEmptyBody;

  /// Empty state title of the recently viewed list when the Save viewing history setting is off.
  ///
  /// In en, this message translates to:
  /// **'Viewing history is off'**
  String get historyViewedOffTitle;

  /// Empty state body of the recently viewed list when the setting is off.
  ///
  /// In en, this message translates to:
  /// **'Turn on Save viewing history to see the wallpapers you open here.'**
  String get historyViewedOffBody;

  /// Button in the recently viewed empty state that turns on the Save viewing history setting.
  ///
  /// In en, this message translates to:
  /// **'Turn on'**
  String get historyViewedOffAction;

  /// Screen reader label of a recently viewed tile. time is when it was viewed.
  ///
  /// In en, this message translates to:
  /// **'Open wallpaper, viewed at {time}'**
  String historyViewedTileLabel(String time);

  /// Title of the Home row that shows walls the user opened recently but did not save, set or download.
  ///
  /// In en, this message translates to:
  /// **'Pick up where you left off'**
  String get pickUpTitle;

  /// Screen reader label of a tile in the Pick up where you left off row.
  ///
  /// In en, this message translates to:
  /// **'Open wallpaper {index} of {count}'**
  String pickUpTileLabel(int index, int count);

  /// Settings switch. On: the app remembers the walls the user opens on this device.
  ///
  /// In en, this message translates to:
  /// **'Save viewing history'**
  String get settingsSaveViewingHistory;

  /// Subtitle of the Save viewing history switch.
  ///
  /// In en, this message translates to:
  /// **'Shows the wallpapers you open in History and on Home. Turning this off clears the list.'**
  String get settingsSaveViewingHistoryBody;

  /// Toast when Clear on the Set and downloaded list cannot reach the account. Nothing was cleared.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t clear history. Check your connection and try again.'**
  String get historyClearFailed;

  /// Auto-rotate source chip that rotates the walls of one of the user's folders.
  ///
  /// In en, this message translates to:
  /// **'Folder'**
  String get wallpaperAutoRotateSourceFolder;

  /// Auto-rotate source chip when a folder is chosen. folder is the folder name the user typed.
  ///
  /// In en, this message translates to:
  /// **'Folder: {folder}'**
  String wallpaperAutoRotateSourceFolderNamed(String folder);

  /// How the mix line names a folder source. folder is the folder name the user typed.
  ///
  /// In en, this message translates to:
  /// **'{folder}'**
  String wallpaperAutoRotateNounFolder(String folder);

  /// Shown when the chosen folder has fewer than 2 wallpapers that auto-rotate can use.
  ///
  /// In en, this message translates to:
  /// **'This folder needs at least 2 wallpapers that can rotate. Prism wallpapers rotate after you download them.'**
  String get wallpaperAutoRotateTooFewFolder;

  /// Button that opens the chosen folder from the auto-rotate screen.
  ///
  /// In en, this message translates to:
  /// **'Open folder'**
  String get wallpaperAutoRotateOpenFolder;

  /// Title of the sheet that lists the user's folders for auto-rotate.
  ///
  /// In en, this message translates to:
  /// **'Pick a folder'**
  String get wallpaperAutoRotatePickFolder;

  /// Empty state of the auto-rotate folder picker.
  ///
  /// In en, this message translates to:
  /// **'You have no folders yet. Save a wallpaper to a folder, then pick it here.'**
  String get wallpaperAutoRotateNoFolders;

  /// Title of the card that asks the user to confirm a folder as the auto-rotate source. folder is the folder name the user typed.
  ///
  /// In en, this message translates to:
  /// **'Rotate {folder}?'**
  String wallpaperAutoRotateConfirmFolderTitle(String folder);

  /// Body of the card that asks the user to confirm a folder as the auto-rotate source.
  ///
  /// In en, this message translates to:
  /// **'Your wallpaper changes to one from this folder, on the schedule below.'**
  String get wallpaperAutoRotateConfirmFolderBody;

  /// Button that makes the folder the auto-rotate source and turns auto-rotate on.
  ///
  /// In en, this message translates to:
  /// **'Rotate this folder'**
  String get wallpaperAutoRotateConfirmFolderAction;

  /// Toast when auto-rotate stopped because its folder was deleted. folder is the folder name the user typed.
  ///
  /// In en, this message translates to:
  /// **'Auto-rotate is off because the folder {folder} was deleted.'**
  String wallpaperAutoRotateStoppedFolderDeleted(String folder);

  /// Toast when auto-rotate stopped because fewer than 2 wallpapers of its source can be used. The source can hold more, for example Prism wallpapers that are not downloaded. source is a category name or a source label such as Favourites.
  ///
  /// In en, this message translates to:
  /// **'Auto-rotate is off: fewer than 2 wallpapers in {source} can rotate.'**
  String wallpaperAutoRotateStoppedTooFew(String source);

  /// Toast when auto-rotate stopped because changing the wallpaper failed in the background.
  ///
  /// In en, this message translates to:
  /// **'Auto-rotate is off because it could not change your wallpaper. Turn it on to try again.'**
  String get wallpaperAutoRotateStoppedError;

  /// Toast when auto-rotate stopped because its folder has too few usable wallpapers. folder is the folder name the user typed.
  ///
  /// In en, this message translates to:
  /// **'Auto-rotate is off because the folder {folder} has fewer than 2 wallpapers.'**
  String wallpaperAutoRotateStoppedFolderEmpty(String folder);

  /// Folder page menu item that opens auto-rotate with this folder chosen. Android only.
  ///
  /// In en, this message translates to:
  /// **'Rotate this folder'**
  String get foldersRotateThisFolder;

  /// Small label on a folder page when auto-rotate uses this folder.
  ///
  /// In en, this message translates to:
  /// **'Rotating'**
  String get foldersRotating;

  /// Tooltip and screen reader label of the Rotating label on a folder page.
  ///
  /// In en, this message translates to:
  /// **'Auto-rotate uses this folder'**
  String get foldersRotatingDescription;

  /// Toast hint explaining how to reset the selected wallpaper accent.
  ///
  /// In en, this message translates to:
  /// **'Hold for actions, including Reset to original'**
  String get wallpaperAccentResetHint;

  /// Title of the wall requests page.
  ///
  /// In en, this message translates to:
  /// **'Wall requests'**
  String get wallRequestsTitle;

  /// Tab with the most upvoted open requests of the last 30 days.
  ///
  /// In en, this message translates to:
  /// **'Top'**
  String get wallRequestsTabTop;

  /// Tab with the newest open requests.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get wallRequestsTabNew;

  /// Tab with requests that a wall filled.
  ///
  /// In en, this message translates to:
  /// **'Filled'**
  String get wallRequestsTabFilled;

  /// Button that opens the request sheet.
  ///
  /// In en, this message translates to:
  /// **'Request a wall'**
  String get wallRequestsAsk;

  /// Empty Top or New tab title.
  ///
  /// In en, this message translates to:
  /// **'No requests yet'**
  String get wallRequestsEmptyTopTitle;

  /// Empty Top or New tab body.
  ///
  /// In en, this message translates to:
  /// **'Ask for the wall you can\'t find. Others can upvote it.'**
  String get wallRequestsEmptyTopBody;

  /// Empty Filled tab title.
  ///
  /// In en, this message translates to:
  /// **'Nothing filled yet'**
  String get wallRequestsEmptyFilledTitle;

  /// Empty Filled tab body.
  ///
  /// In en, this message translates to:
  /// **'Filled requests show up here with the wall that answered them.'**
  String get wallRequestsEmptyFilledBody;

  /// Error state title on the requests page.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load requests'**
  String get wallRequestsLoadFailed;

  /// Retry button on the requests page.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get wallRequestsRetry;

  /// Vote count on a request row.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No votes} =1{1 vote} other{{count} votes}}'**
  String wallRequestVotes(int count);

  /// Tooltip and label of the upvote button.
  ///
  /// In en, this message translates to:
  /// **'Upvote'**
  String get wallRequestUpvote;

  /// Tooltip of the upvote button when the user already upvoted.
  ///
  /// In en, this message translates to:
  /// **'Remove upvote'**
  String get wallRequestRemoveUpvote;

  /// Label on the user's own request row.
  ///
  /// In en, this message translates to:
  /// **'Your request'**
  String get wallRequestMine;

  /// Requester name when the profile has no name.
  ///
  /// In en, this message translates to:
  /// **'A Prism user'**
  String get wallRequestSomeone;

  /// Label on a filled request; name is the creator.
  ///
  /// In en, this message translates to:
  /// **'Filled by {name}'**
  String wallRequestFilledByCreator(String name);

  /// Label on a request that Prism Studio filled.
  ///
  /// In en, this message translates to:
  /// **'Made by Prism Studio'**
  String get wallRequestFilledByStudio;

  /// Semantics label of the filled wall thumbnail.
  ///
  /// In en, this message translates to:
  /// **'Open the wall'**
  String get wallRequestOpenWall;

  /// Tooltip of the row menu button.
  ///
  /// In en, this message translates to:
  /// **'More actions'**
  String get wallRequestMoreActions;

  /// Row menu action that reports a request.
  ///
  /// In en, this message translates to:
  /// **'Report request'**
  String get wallRequestReport;

  /// Admin row menu action that hides a request.
  ///
  /// In en, this message translates to:
  /// **'Hide request'**
  String get wallRequestHide;

  /// Admin row menu action that shows a hidden request again.
  ///
  /// In en, this message translates to:
  /// **'Show request'**
  String get wallRequestUnhide;

  /// Admin label on a hidden request.
  ///
  /// In en, this message translates to:
  /// **'Hidden'**
  String get wallRequestHiddenLabel;

  /// Title of the request sheet.
  ///
  /// In en, this message translates to:
  /// **'Request a wall'**
  String get wallRequestSheetTitle;

  /// Hint in the request text field.
  ///
  /// In en, this message translates to:
  /// **'Describe it, like dark minimal mountains'**
  String get wallRequestSheetHint;

  /// Label above the tag chips in the request sheet.
  ///
  /// In en, this message translates to:
  /// **'Tags, up to 3'**
  String get wallRequestSheetTags;

  /// Submit button of the request sheet.
  ///
  /// In en, this message translates to:
  /// **'Request it'**
  String get wallRequestSheetSubmit;

  /// Shown in the sheet or a toast to a signed-out user.
  ///
  /// In en, this message translates to:
  /// **'Sign in to request walls and upvote them.'**
  String get wallRequestSignIn;

  /// Title when a close open request exists.
  ///
  /// In en, this message translates to:
  /// **'Someone asked for this already'**
  String get wallRequestDuplicateTitle;

  /// Body when a close open request exists.
  ///
  /// In en, this message translates to:
  /// **'Upvote it so creators see it sooner.'**
  String get wallRequestDuplicateBody;

  /// Button that upvotes the close request instead of making a new one.
  ///
  /// In en, this message translates to:
  /// **'Upvote this instead'**
  String get wallRequestUpvoteInstead;

  /// Button that makes a new request although a close one exists.
  ///
  /// In en, this message translates to:
  /// **'Request mine anyway'**
  String get wallRequestCreateAnyway;

  /// Title when the close request is the user's own.
  ///
  /// In en, this message translates to:
  /// **'You asked for this already'**
  String get wallRequestDuplicateMine;

  /// Title when the user already upvoted the close request.
  ///
  /// In en, this message translates to:
  /// **'You upvoted this already'**
  String get wallRequestDuplicateVoted;

  /// Button that goes back to the text field from the duplicate card.
  ///
  /// In en, this message translates to:
  /// **'Edit my request'**
  String get wallRequestEditText;

  /// Toast after a request is made.
  ///
  /// In en, this message translates to:
  /// **'Request sent. We\'ll tell you when it\'s filled.'**
  String get wallRequestCreated;

  /// Toast after the user upvotes the close request.
  ///
  /// In en, this message translates to:
  /// **'Upvoted. We\'ll tell you when it\'s filled.'**
  String get wallRequestUpvoted;

  /// Error when the server refuses the request text.
  ///
  /// In en, this message translates to:
  /// **'Use 3 to 80 characters, and keep it friendly.'**
  String get wallRequestErrorText;

  /// Error at the daily request limit.
  ///
  /// In en, this message translates to:
  /// **'You can make 3 requests a day. Try again tomorrow.'**
  String get wallRequestErrorLimit;

  /// Error when the user upvotes their own request.
  ///
  /// In en, this message translates to:
  /// **'You can\'t upvote your own request.'**
  String get wallRequestErrorOwn;

  /// Error when the user votes on a filled request.
  ///
  /// In en, this message translates to:
  /// **'This request is already filled.'**
  String get wallRequestErrorClosed;

  /// Error when the request is hidden or deleted.
  ///
  /// In en, this message translates to:
  /// **'This request isn\'t available anymore.'**
  String get wallRequestErrorGone;

  /// Error for any other failure.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Try again.'**
  String get wallRequestErrorGeneric;

  /// Line above the request button in an empty search.
  ///
  /// In en, this message translates to:
  /// **'Can\'t find it?'**
  String get searchRequestPrompt;

  /// Shown in Search when the app language is not English. "forest" is an example search word and stays in English.
  ///
  /// In en, this message translates to:
  /// **'English words find more. Try one, such as forest.'**
  String get searchEnglishHint;

  /// Button in an empty search that opens the request sheet with the query.
  ///
  /// In en, this message translates to:
  /// **'Request it'**
  String get searchRequestAction;

  /// Discover row that opens the requests page.
  ///
  /// In en, this message translates to:
  /// **'Wall requests'**
  String get discoverRequestsTitle;

  /// Subtitle of the Discover row for wall requests.
  ///
  /// In en, this message translates to:
  /// **'Ask for a wall, or upvote one'**
  String get discoverRequestsSubtitle;

  /// Upload form row that links the wall to a request.
  ///
  /// In en, this message translates to:
  /// **'Fills a request'**
  String get uploadFillsRequest;

  /// Subtitle of the upload row when no request is picked.
  ///
  /// In en, this message translates to:
  /// **'Optional. Pick the request this wall answers.'**
  String get uploadFillsRequestHint;

  /// Tooltip of the button that removes the picked request.
  ///
  /// In en, this message translates to:
  /// **'Remove request'**
  String get uploadFillsRequestClear;

  /// Title of the request picker in the upload flow.
  ///
  /// In en, this message translates to:
  /// **'Which request does it fill?'**
  String get requestPickerTitle;

  /// Hint of the search field in the request picker.
  ///
  /// In en, this message translates to:
  /// **'Search requests'**
  String get requestPickerSearch;

  /// Empty state of the request picker.
  ///
  /// In en, this message translates to:
  /// **'No open requests match'**
  String get requestPickerEmpty;

  /// Push and inbox title when a wall request is filled.
  ///
  /// In en, this message translates to:
  /// **'Your request is here'**
  String get notifPushWallRequestFilledTitle;

  /// Push and inbox body when a wall request is filled: the request text.
  ///
  /// In en, this message translates to:
  /// **'{requestText}'**
  String notifPushWallRequestFilledBody(String requestText);

  /// Age of a request made less than a minute ago.
  ///
  /// In en, this message translates to:
  /// **'Just now'**
  String get wallRequestAgeNow;

  /// Age of a request in minutes.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 minute ago} other{{count} minutes ago}}'**
  String wallRequestAgeMinutes(int count);

  /// Age of a request in hours.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 hour ago} other{{count} hours ago}}'**
  String wallRequestAgeHours(int count);

  /// Age of a request in days.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 day ago} other{{count} days ago}}'**
  String wallRequestAgeDays(int count);

  /// Age of a request in weeks.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 week ago} other{{count} weeks ago}}'**
  String wallRequestAgeWeeks(int count);

  /// Error when an account younger than 10 days tries to request or vote.
  ///
  /// In en, this message translates to:
  /// **'Your account can request walls and vote once it\'s 10 days old.'**
  String get wallRequestErrorAccountAge;

  /// Admin review card label: the text of the request this wall says it fills.
  ///
  /// In en, this message translates to:
  /// **'Fills request'**
  String get adminFillsRequest;

  /// Short label of the button that opens the AI tab with this wallpaper's prompt.
  ///
  /// In en, this message translates to:
  /// **'Remix'**
  String get wallRemixAction;

  /// Tooltip of the Remix button on an AI wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Remix this wallpaper with AI'**
  String get wallRemixActionTooltip;

  /// Chip in the AI tab that names the wallpaper being remixed.
  ///
  /// In en, this message translates to:
  /// **'Remixing {title} by {creator}'**
  String wallRemixingChip(String title, String creator);

  /// Tooltip of the x on the remix chip. It removes the link to the original wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Remove remix link'**
  String get wallRemixDropLinkTooltip;

  /// Name used for a wallpaper that has no title, inside remix copy.
  ///
  /// In en, this message translates to:
  /// **'Untitled'**
  String get wallRemixUntitled;

  /// Name used for a creator with no public name, inside remix copy.
  ///
  /// In en, this message translates to:
  /// **'a Prism creator'**
  String get wallRemixUnknownCreator;

  /// Heading of the row of remixes on a wallpaper's details.
  ///
  /// In en, this message translates to:
  /// **'Remixes'**
  String get wallRemixesTitle;

  /// Number of remixes next to the Remixes heading.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 remix} other{{count} remixes}}'**
  String wallRemixesCount(int count);

  /// Screen reader label of one remix in the Remixes row.
  ///
  /// In en, this message translates to:
  /// **'Open remix by {creator}'**
  String wallRemixOpenRemixLabel(String creator);

  /// Credit row on a remix. It opens the original wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Remix of {title} by {creator}'**
  String wallRemixOfLabel(String title, String creator);

  /// Tooltip of the credit row on a remix.
  ///
  /// In en, this message translates to:
  /// **'Open the original wallpaper'**
  String get wallRemixOfTooltip;

  /// Note on the AI submit sheet. Shared AI wallpapers show their prompt to anyone who remixes them.
  ///
  /// In en, this message translates to:
  /// **'Anyone can see your prompt and remix this wallpaper.'**
  String get economyAiSubmitPromptNotice;

  /// Inbox title when another creator's remix of your wallpaper is approved.
  ///
  /// In en, this message translates to:
  /// **'Your wallpaper was remixed'**
  String get notifPushWallRemixedTitle;

  /// Inbox body when another creator remixes your wallpaper.
  ///
  /// In en, this message translates to:
  /// **'{remixerName} remixed {wallTitle}.'**
  String notifPushWallRemixedBody(String remixerName, String wallTitle);

  /// Inbox body when another creator remixes your untitled wallpaper.
  ///
  /// In en, this message translates to:
  /// **'{remixerName} remixed your wallpaper.'**
  String notifPushWallRemixedBodyUntitled(String remixerName);

  /// Section heading for when a wall goes live.
  ///
  /// In en, this message translates to:
  /// **'Release'**
  String get wallReleaseTitle;

  /// Release option that publishes as soon as a moderator approves.
  ///
  /// In en, this message translates to:
  /// **'When approved'**
  String get wallReleaseWhenApproved;

  /// Release option that publishes at a chosen time after approval.
  ///
  /// In en, this message translates to:
  /// **'At a set time'**
  String get wallReleaseAtTime;

  /// Help text under the When approved release option.
  ///
  /// In en, this message translates to:
  /// **'Goes live as soon as a moderator approves it.'**
  String get wallReleaseWhenApprovedHelp;

  /// Help text under the At a set time release option.
  ///
  /// In en, this message translates to:
  /// **'Stays hidden after approval until this time. Walls that go live together send your followers one notification.'**
  String get wallReleaseAtTimeHelp;

  /// Label for the chosen release date.
  ///
  /// In en, this message translates to:
  /// **'Release date: {date}'**
  String wallReleaseDateLabel(String date);

  /// Label for the chosen release time.
  ///
  /// In en, this message translates to:
  /// **'Release time: {time}'**
  String wallReleaseTimeLabel(String time);

  /// Note that shows which time zone the release time uses.
  ///
  /// In en, this message translates to:
  /// **'Times use your time zone ({zone}).'**
  String wallReleaseTimeZone(String zone);

  /// Validation error when the release time is less than 15 minutes away.
  ///
  /// In en, this message translates to:
  /// **'Choose a time at least 15 minutes from now.'**
  String get wallReleaseTooSoon;

  /// Validation error when the release time is more than 30 days away.
  ///
  /// In en, this message translates to:
  /// **'Choose a time within the next 30 days.'**
  String get wallReleaseTooLate;

  /// Short label on a scheduled upload showing its release time.
  ///
  /// In en, this message translates to:
  /// **'Releases {when}'**
  String wallReleaseLabel(String when);

  /// No description provided for @wallMetadataDescription.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get wallMetadataDescription;

  /// No description provided for @wallMetadataEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit details'**
  String get wallMetadataEdit;

  /// No description provided for @wallResubmitAction.
  ///
  /// In en, this message translates to:
  /// **'Fix and resubmit'**
  String get wallResubmitAction;

  /// No description provided for @wallResubmitChooseImage.
  ///
  /// In en, this message translates to:
  /// **'Choose image'**
  String get wallResubmitChooseImage;

  /// No description provided for @wallResubmitImageMissing.
  ///
  /// In en, this message translates to:
  /// **'The original image is no longer available. Choose it again to keep editing.'**
  String get wallResubmitImageMissing;

  /// No description provided for @wallResubmitImageKept.
  ///
  /// In en, this message translates to:
  /// **'Original image ready'**
  String get wallResubmitImageKept;

  /// No description provided for @wallResubmitTitle.
  ///
  /// In en, this message translates to:
  /// **'Fix your upload'**
  String get wallResubmitTitle;

  /// No description provided for @wallUploadUseLastDetails.
  ///
  /// In en, this message translates to:
  /// **'Use last details'**
  String get wallUploadUseLastDetails;

  /// No description provided for @wallUploadLastDetailsUnavailable.
  ///
  /// In en, this message translates to:
  /// **'No previous details on this device.'**
  String get wallUploadLastDetailsUnavailable;

  /// No description provided for @wallUploadWithdraw.
  ///
  /// In en, this message translates to:
  /// **'Withdraw upload'**
  String get wallUploadWithdraw;

  /// No description provided for @wallUploadWithdrawTitle.
  ///
  /// In en, this message translates to:
  /// **'Withdraw this upload?'**
  String get wallUploadWithdrawTitle;

  /// No description provided for @wallUploadWithdrawBody.
  ///
  /// In en, this message translates to:
  /// **'This removes the upload from review and deletes its uploaded files.'**
  String get wallUploadWithdrawBody;

  /// Added to the withdraw question when the weekly free upload is returned.
  ///
  /// In en, this message translates to:
  /// **'You get this weekly upload back.'**
  String get wallUploadWithdrawSlotBack;

  /// No description provided for @wallUploadWithdrawn.
  ///
  /// In en, this message translates to:
  /// **'Upload withdrawn'**
  String get wallUploadWithdrawn;

  /// No description provided for @wallUploadDeleteHistory.
  ///
  /// In en, this message translates to:
  /// **'Delete from history'**
  String get wallUploadDeleteHistory;

  /// No description provided for @wallMetadataInvalid.
  ///
  /// In en, this message translates to:
  /// **'Check the text and tags, then try again.'**
  String get wallMetadataInvalid;

  /// No description provided for @wallUploadOwnerChanged.
  ///
  /// In en, this message translates to:
  /// **'Your account changed. Open this upload again.'**
  String get wallUploadOwnerChanged;

  /// No description provided for @wallResubmitLimit.
  ///
  /// In en, this message translates to:
  /// **'You already sent this wallpaper again 3 times. Upload a new wallpaper instead.'**
  String get wallResubmitLimit;

  /// Which resubmission of a rejected wallpaper this is.
  ///
  /// In en, this message translates to:
  /// **'Attempt {attempt} of {total}'**
  String wallResubmitAttempt(int attempt, int total);

  /// Title when a rejected wallpaper cannot be resubmitted again.
  ///
  /// In en, this message translates to:
  /// **'No attempts left'**
  String get wallResubmitNoneLeft;

  /// Button that opens the upload sheet after the last resubmission.
  ///
  /// In en, this message translates to:
  /// **'Upload a new wallpaper'**
  String get wallResubmitUploadNew;

  /// No description provided for @wallResubmitUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Choose the original image again. AI source details cannot be reused.'**
  String get wallResubmitUnsupported;

  /// No description provided for @wallResubmitUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unable to load this rejected upload. Try again.'**
  String get wallResubmitUnavailable;

  /// No description provided for @wallMetadataEditDetails.
  ///
  /// In en, this message translates to:
  /// **'Edit details'**
  String get wallMetadataEditDetails;

  /// Button on the creator's own approved wallpaper. Opens the upload flow to add the same wallpaper in another colour.
  ///
  /// In en, this message translates to:
  /// **'Add a colour variant'**
  String get wallVariantAdd;

  /// Chip on the upload screen that names the wallpaper this upload is a colour of.
  ///
  /// In en, this message translates to:
  /// **'Colour variant of {title}'**
  String wallVariantUploadContext(String title);

  /// Same chip when the original has no title.
  ///
  /// In en, this message translates to:
  /// **'Colour variant of your wallpaper'**
  String get wallVariantUploadContextUntitled;

  /// Help text under the chip on the upload screen.
  ///
  /// In en, this message translates to:
  /// **'Use the same size and shape as the original. It joins the set after review.'**
  String get wallVariantUploadHint;

  /// Tooltip on the chip's remove button.
  ///
  /// In en, this message translates to:
  /// **'Upload as a new wallpaper instead'**
  String get wallVariantUnlinkTooltip;

  /// Small caption before the row of colour dots on a wallpaper with colour variants.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{{count} colours}}'**
  String wallVariantCount(int count);

  /// Screen reader label for one colour dot.
  ///
  /// In en, this message translates to:
  /// **'Variant {index} of {count}, {colour}'**
  String wallVariantDotLabel(int index, int count, String colour);

  /// Screen reader label for a colour dot whose colour has no name.
  ///
  /// In en, this message translates to:
  /// **'Variant {index} of {count}'**
  String wallVariantDotLabelPlain(int index, int count);

  /// Screen reader hint for tapping a colour dot.
  ///
  /// In en, this message translates to:
  /// **'Show this colour'**
  String get wallVariantDotHint;

  /// Screen reader tap hint on a wallpaper with colour variants.
  ///
  /// In en, this message translates to:
  /// **'Show the next colour'**
  String get wallVariantNextHint;

  /// Line on a pending upload that is a colour variant.
  ///
  /// In en, this message translates to:
  /// **'Colour variant. It joins the set after review.'**
  String get wallVariantPending;

  /// Line on an upload that joined a set of colour variants.
  ///
  /// In en, this message translates to:
  /// **'In a set of colour variants'**
  String get wallVariantLinked;

  /// Title line on an upload whose colour variant link was refused. It stays as its own wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Not added as a colour variant'**
  String get wallVariantDroppedTitle;

  /// Reason line.
  ///
  /// In en, this message translates to:
  /// **'The original wallpaper was removed.'**
  String get wallVariantDroppedNotFound;

  /// Reason line.
  ///
  /// In en, this message translates to:
  /// **'The original belongs to another creator.'**
  String get wallVariantDroppedNotOwner;

  /// Reason line.
  ///
  /// In en, this message translates to:
  /// **'The original is not approved.'**
  String get wallVariantDroppedNotApproved;

  /// Reason line.
  ///
  /// In en, this message translates to:
  /// **'The set already has 5 colours.'**
  String get wallVariantDroppedFull;

  /// Reason line.
  ///
  /// In en, this message translates to:
  /// **'It has a different shape from the original.'**
  String get wallVariantDroppedAspect;

  /// Help text on the details screen of an approved, scheduled wall.
  ///
  /// In en, this message translates to:
  /// **'Approved and scheduled. You can change the release time. Other details unlock when the wall goes live.'**
  String get wallMetadataScheduledHelp;

  /// No description provided for @wallMetadataApprovedHelp.
  ///
  /// In en, this message translates to:
  /// **'Change the title, description and tags. The image and category stay the same.'**
  String get wallMetadataApprovedHelp;

  /// No description provided for @wallMetadataPendingHelp.
  ///
  /// In en, this message translates to:
  /// **'Update these details before your wallpaper is reviewed.'**
  String get wallMetadataPendingHelp;

  /// No description provided for @wallMetadataSave.
  ///
  /// In en, this message translates to:
  /// **'Save details'**
  String get wallMetadataSave;

  /// No description provided for @wallMetadataSaved.
  ///
  /// In en, this message translates to:
  /// **'Details saved'**
  String get wallMetadataSaved;

  /// No description provided for @wallMetadataDiscardTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard changes?'**
  String get wallMetadataDiscardTitle;

  /// No description provided for @wallMetadataDiscardBody.
  ///
  /// In en, this message translates to:
  /// **'Your unsaved details will be lost.'**
  String get wallMetadataDiscardBody;

  /// No description provided for @wallMetadataDiscard.
  ///
  /// In en, this message translates to:
  /// **'Discard changes'**
  String get wallMetadataDiscard;

  /// No description provided for @wallMetadataReload.
  ///
  /// In en, this message translates to:
  /// **'Reload details'**
  String get wallMetadataReload;

  /// No description provided for @wallMetadataReloadTitle.
  ///
  /// In en, this message translates to:
  /// **'Reload current details?'**
  String get wallMetadataReloadTitle;

  /// No description provided for @wallMetadataReloadBody.
  ///
  /// In en, this message translates to:
  /// **'This replaces your unsaved details with the current version.'**
  String get wallMetadataReloadBody;

  /// No description provided for @wallMetadataConflict.
  ///
  /// In en, this message translates to:
  /// **'These details changed elsewhere. Your edits are still here. Reload the current details before saving.'**
  String get wallMetadataConflict;

  /// No description provided for @wallMetadataStatusChanged.
  ///
  /// In en, this message translates to:
  /// **'This wallpaper is no longer in the same review state. Your edits have not been saved.'**
  String get wallMetadataStatusChanged;

  /// No description provided for @wallMetadataMissing.
  ///
  /// In en, this message translates to:
  /// **'This wallpaper is no longer available. Your edits have not been saved.'**
  String get wallMetadataMissing;

  /// No description provided for @wallMetadataDenied.
  ///
  /// In en, this message translates to:
  /// **'You do not have permission to edit this wallpaper.'**
  String get wallMetadataDenied;

  /// No description provided for @wallMetadataSignedOut.
  ///
  /// In en, this message translates to:
  /// **'Sign in again to edit this wallpaper.'**
  String get wallMetadataSignedOut;

  /// No description provided for @wallMetadataDailyLimit.
  ///
  /// In en, this message translates to:
  /// **'You have reached today\'s edit limit. Try again tomorrow.'**
  String get wallMetadataDailyLimit;

  /// No description provided for @wallMetadataUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unable to save details. Check your connection and try again.'**
  String get wallMetadataUnavailable;

  /// No description provided for @wallMetadataLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to load details'**
  String get wallMetadataLoadFailed;

  /// No description provided for @wallMetadataHistory.
  ///
  /// In en, this message translates to:
  /// **'Edit history'**
  String get wallMetadataHistory;

  /// No description provided for @wallMetadataHistoryEmpty.
  ///
  /// In en, this message translates to:
  /// **'No metadata edits yet'**
  String get wallMetadataHistoryEmpty;

  /// No description provided for @wallMetadataHistoryEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Changes to the approved title, description and tags appear here.'**
  String get wallMetadataHistoryEmptyBody;

  /// No description provided for @wallMetadataHistoryFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to load edit history'**
  String get wallMetadataHistoryFailed;

  /// No description provided for @wallMetadataBefore.
  ///
  /// In en, this message translates to:
  /// **'Before'**
  String get wallMetadataBefore;

  /// No description provided for @wallMetadataAfter.
  ///
  /// In en, this message translates to:
  /// **'After'**
  String get wallMetadataAfter;

  /// No description provided for @wallMetadataRevert.
  ///
  /// In en, this message translates to:
  /// **'Revert edit'**
  String get wallMetadataRevert;

  /// No description provided for @wallMetadataRevertTitle.
  ///
  /// In en, this message translates to:
  /// **'Revert this edit?'**
  String get wallMetadataRevertTitle;

  /// No description provided for @wallMetadataRevertBody.
  ///
  /// In en, this message translates to:
  /// **'Restore only the previous title, description and tags shown here. The image and review state will not change.'**
  String get wallMetadataRevertBody;

  /// No description provided for @wallMetadataReverted.
  ///
  /// In en, this message translates to:
  /// **'Edit reverted'**
  String get wallMetadataReverted;

  /// No description provided for @wallMetadataLoadMore.
  ///
  /// In en, this message translates to:
  /// **'Load more edits'**
  String get wallMetadataLoadMore;

  /// No description provided for @wallMetadataAbsent.
  ///
  /// In en, this message translates to:
  /// **'Not set'**
  String get wallMetadataAbsent;

  /// No description provided for @wallMetadataResubmitted.
  ///
  /// In en, this message translates to:
  /// **'Resubmitted · attempt {attempt} of 3'**
  String wallMetadataResubmitted(int attempt);

  /// No description provided for @wallMetadataPreviousReason.
  ///
  /// In en, this message translates to:
  /// **'Previous rejection reason'**
  String get wallMetadataPreviousReason;

  /// No description provided for @wallMetadataContextUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Resubmission details unavailable'**
  String get wallMetadataContextUnavailable;

  /// Intro text in the report a problem sheet.
  ///
  /// In en, this message translates to:
  /// **'Tell us what went wrong. Prism never adds your email address or sign-in tokens. Check any screenshot before you send it.'**
  String get reportSheetMessage;

  /// Report topic chip: app crashed or froze.
  ///
  /// In en, this message translates to:
  /// **'Crash/freeze'**
  String get reportTopicCrashFreeze;

  /// Report topic chip: wallpaper could not be set.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper won\'t set'**
  String get reportTopicWallpaperWontSet;

  /// Report topic chip: something looks visually broken.
  ///
  /// In en, this message translates to:
  /// **'Looks broken'**
  String get reportTopicLooksBroken;

  /// Report topic chip: app is slow.
  ///
  /// In en, this message translates to:
  /// **'Slow'**
  String get reportTopicSlow;

  /// Report topic chip: any other problem.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get reportTopicOther;

  /// Hint under the report topic chips until one is picked. Send stays off until then.
  ///
  /// In en, this message translates to:
  /// **'Pick what went wrong to send your report.'**
  String get reportPickTopic;

  /// Hint text of the note field in the report sheet.
  ///
  /// In en, this message translates to:
  /// **'What happened? What did you expect?'**
  String get reportNoteHint;

  /// Title of the screenshot row in the report sheet.
  ///
  /// In en, this message translates to:
  /// **'Screenshot'**
  String get reportScreenshotTitle;

  /// Subtitle of the screenshot row when no screenshot is attached.
  ///
  /// In en, this message translates to:
  /// **'Show us what you see.'**
  String get reportScreenshotEmpty;

  /// Subtitle of the screenshot row when a screenshot is attached.
  ///
  /// In en, this message translates to:
  /// **'Tap to view. Check it before you send.'**
  String get reportScreenshotAttached;

  /// Button to add a screenshot to the report.
  ///
  /// In en, this message translates to:
  /// **'Add screenshot'**
  String get reportAddScreenshot;

  /// Button to remove the attached screenshot.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get reportRemoveScreenshot;

  /// Tooltip or label to view the attached screenshot.
  ///
  /// In en, this message translates to:
  /// **'View screenshot'**
  String get reportViewScreenshot;

  /// Switch label to include device info and recent logs in the report.
  ///
  /// In en, this message translates to:
  /// **'Include device info & recent logs'**
  String get reportIncludeDiagnostics;

  /// Text under the diagnostics switch. Names the outside service that receives the report. Sentry is a product name.
  ///
  /// In en, this message translates to:
  /// **'Reports go to Sentry, the service Prism uses to track errors.'**
  String get reportDestination;

  /// Button to expand the list of included diagnostics.
  ///
  /// In en, this message translates to:
  /// **'Show what\'s included'**
  String get reportShowDiagnostics;

  /// Button to collapse the list of included diagnostics.
  ///
  /// In en, this message translates to:
  /// **'Hide details'**
  String get reportHideDiagnostics;

  /// Button that sends the report.
  ///
  /// In en, this message translates to:
  /// **'Send report'**
  String get reportSend;

  /// Button that shares the report as a file.
  ///
  /// In en, this message translates to:
  /// **'Share as file'**
  String get reportShareAsFile;

  /// Confirmation after the report is sent, with a short reference code.
  ///
  /// In en, this message translates to:
  /// **'Thanks, report sent. Reference {reference}'**
  String reportSent(String reference);

  /// Title of the dialog shown when the report fails to send.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t send'**
  String get reportCouldNotSend;

  /// Body of the dialog shown when the report fails to send.
  ///
  /// In en, this message translates to:
  /// **'Check your connection and try again, or share the report as a file.'**
  String get reportCouldNotSendBody;

  /// Dialog action to share the report as a file after a send failure.
  ///
  /// In en, this message translates to:
  /// **'Share instead'**
  String get reportShareInstead;

  /// Settings toggle label for shake to report.
  ///
  /// In en, this message translates to:
  /// **'Shake to report'**
  String get reportShakeToReport;

  /// Settings toggle subtitle for shake to report.
  ///
  /// In en, this message translates to:
  /// **'Shake your phone on any screen to report a problem'**
  String get reportShakeToReportSubtitle;

  /// Content preference that shows or hides AI-generated Prism walls.
  ///
  /// In en, this message translates to:
  /// **'Show AI-generated wallpapers'**
  String get accountShowAiWallpapers;

  /// Subtitle under the AI-generated wallpapers switch.
  ///
  /// In en, this message translates to:
  /// **'Turn off to see only human-made walls'**
  String get accountShowAiWallpapersSubtitle;

  /// Footnote under the AI-generated wallpapers switch. Says what still shows when the switch is off.
  ///
  /// In en, this message translates to:
  /// **'Hiding AI wallpapers never hides your own uploads or favourites.'**
  String get accountShowAiWallpapersFootnote;

  /// Footnote under the content switches in Settings. The switches do not follow the account to another device.
  ///
  /// In en, this message translates to:
  /// **'These choices are saved on this device only.'**
  String get accountContentDeviceOnly;

  /// Chip in the Tune your feed sheet that hides AI-generated walls. Same setting as the Settings switch.
  ///
  /// In en, this message translates to:
  /// **'Hide AI'**
  String get wallpaperFeedHideAi;

  /// Tag on the wallpaper detail screen for a wall that was made with AI.
  ///
  /// In en, this message translates to:
  /// **'AI-generated'**
  String get wallpaperAiGenerated;

  /// Sheet line that names the AI model that made the wall.
  ///
  /// In en, this message translates to:
  /// **'Made with {model}'**
  String wallpaperAiMadeWith(String model);

  /// Sheet line for an AI wall that did not record its model.
  ///
  /// In en, this message translates to:
  /// **'Made with AI'**
  String get wallpaperAiMadeWithUnknown;

  /// Row in the AI-generated sheet that opens the report sheet for a wrong AI label.
  ///
  /// In en, this message translates to:
  /// **'Report wrong label'**
  String get wallpaperAiReportWrongLabel;

  /// Empty state when every wall in a feed is AI-generated and AI walls are hidden.
  ///
  /// In en, this message translates to:
  /// **'No human-made walls here yet'**
  String get feedNoHumanWalls;

  /// Action in the empty state that turns AI-generated walls back on.
  ///
  /// In en, this message translates to:
  /// **'Show AI walls'**
  String get feedShowAiWalls;

  /// Daily moment: Title.
  ///
  /// In en, this message translates to:
  /// **'Daily moment'**
  String get dailyMomentTitle;

  /// Daily moment: StreakTitle.
  ///
  /// In en, this message translates to:
  /// **'Daily streak'**
  String get dailyMomentStreakTitle;

  /// Daily moment: ChestTitle.
  ///
  /// In en, this message translates to:
  /// **'Daily chest'**
  String get dailyMomentChestTitle;

  /// Daily moment: SpinTitle.
  ///
  /// In en, this message translates to:
  /// **'Free spin'**
  String get dailyMomentSpinTitle;

  /// Daily moment: Unavailable.
  ///
  /// In en, this message translates to:
  /// **'This reward is no longer available today.'**
  String get dailyMomentUnavailable;

  /// Daily moment: Error.
  ///
  /// In en, this message translates to:
  /// **'Could not load your reward. Try again.'**
  String get dailyMomentError;

  /// Daily moment: StreakReceipt.
  ///
  /// In en, this message translates to:
  /// **'{coins, plural, one{{coins} coin earned} other{{coins} coins earned}} · {days, plural, one{streak of {days} day} other{streak of {days} days}}'**
  String dailyMomentStreakReceipt(int coins, int days);

  /// No description provided for @challengeTitle.
  ///
  /// In en, this message translates to:
  /// **'Weekly challenge'**
  String get challengeTitle;

  /// No description provided for @challengeRules.
  ///
  /// In en, this message translates to:
  /// **'Up to 3 entries, each reviewed before appearing. Rejected or withdrawn entries still count.'**
  String get challengeRules;

  /// No description provided for @challengeVotingRules.
  ///
  /// In en, this message translates to:
  /// **'Vote for other creators until {date}.'**
  String challengeVotingRules(String date);

  /// No description provided for @challengeUpload.
  ///
  /// In en, this message translates to:
  /// **'Upload an entry'**
  String get challengeUpload;

  /// No description provided for @challengeAi.
  ///
  /// In en, this message translates to:
  /// **'Create with AI'**
  String get challengeAi;

  /// No description provided for @challengeTop.
  ///
  /// In en, this message translates to:
  /// **'Top'**
  String get challengeTop;

  /// No description provided for @challengeNew.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get challengeNew;

  /// No description provided for @challengePast.
  ///
  /// In en, this message translates to:
  /// **'Past challenges'**
  String get challengePast;

  /// No description provided for @challengeEmpty.
  ///
  /// In en, this message translates to:
  /// **'Approved entries will appear here.'**
  String get challengeEmpty;

  /// No description provided for @challengeWaiting.
  ///
  /// In en, this message translates to:
  /// **'Voting has closed. We are waiting for entry reviews before choosing a winner.'**
  String get challengeWaiting;

  /// No description provided for @challengeClosed.
  ///
  /// In en, this message translates to:
  /// **'This challenge has ended.'**
  String get challengeClosed;

  /// No description provided for @challengeScheduled.
  ///
  /// In en, this message translates to:
  /// **'This challenge has not opened yet.'**
  String get challengeScheduled;

  /// No description provided for @challengeNoWinner.
  ///
  /// In en, this message translates to:
  /// **'No winner for this challenge.'**
  String get challengeNoWinner;

  /// No description provided for @challengeWinner.
  ///
  /// In en, this message translates to:
  /// **'Winner · {name}'**
  String challengeWinner(String name);

  /// No description provided for @challengeVote.
  ///
  /// In en, this message translates to:
  /// **'Vote'**
  String get challengeVote;

  /// No description provided for @challengeUnvote.
  ///
  /// In en, this message translates to:
  /// **'Remove vote'**
  String get challengeUnvote;

  /// No description provided for @challengeVotes.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{0 votes} =1{1 vote} other{{count} votes}}'**
  String challengeVotes(int count);

  /// Daily moment: Cosmetic.
  ///
  /// In en, this message translates to:
  /// **'Cosmetic added to your collection'**
  String get dailyMomentCosmetic;

  /// Daily moment: Reward.
  ///
  /// In en, this message translates to:
  /// **'{coins, plural, one{{coins} coin earned} other{{coins} coins earned}}'**
  String dailyMomentReward(int coins);

  /// Daily moment: ChestBody.
  ///
  /// In en, this message translates to:
  /// **'Open today’s chest when you’re ready.'**
  String get dailyMomentChestBody;

  /// Daily moment: SpinBody.
  ///
  /// In en, this message translates to:
  /// **'Your free spin is ready.'**
  String get dailyMomentSpinBody;

  /// Daily moment: Balance.
  ///
  /// In en, this message translates to:
  /// **'Balance: {coins, plural, one{{coins} coin} other{{coins} coins}}'**
  String dailyMomentBalance(int coins);

  /// Daily moment: Done.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get dailyMomentDone;

  /// Daily moment: Retry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get dailyMomentRetry;

  /// Daily moment: Continue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get dailyMomentContinue;

  /// Daily moment: OpenFree.
  ///
  /// In en, this message translates to:
  /// **'Open free chest'**
  String get dailyMomentOpenFree;

  /// Daily moment: OpenChest.
  ///
  /// In en, this message translates to:
  /// **'Open for {coins, plural, one{{coins} coin} other{{coins} coins}}'**
  String dailyMomentOpenChest(int coins);

  /// Daily moment: SpinAction.
  ///
  /// In en, this message translates to:
  /// **'Take free spin'**
  String get dailyMomentSpinAction;

  /// Daily moment: Close.
  ///
  /// In en, this message translates to:
  /// **'Close daily moment'**
  String get dailyMomentClose;

  /// Daily moment: Today.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get dailyMomentToday;

  /// Daily moment: Ready.
  ///
  /// In en, this message translates to:
  /// **'Daily rewards are ready'**
  String get dailyMomentReady;

  /// Daily moment: Complete.
  ///
  /// In en, this message translates to:
  /// **'Today is complete'**
  String get dailyMomentComplete;

  /// Daily moment: Resume.
  ///
  /// In en, this message translates to:
  /// **'Continue daily moment'**
  String get dailyMomentResume;

  /// Daily moment: More.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get dailyMomentMore;

  /// Daily moment: Quests.
  ///
  /// In en, this message translates to:
  /// **'Quests'**
  String get dailyMomentQuests;

  /// Daily moment: ChestLeft.
  ///
  /// In en, this message translates to:
  /// **'Daily chest available'**
  String get dailyMomentChestLeft;

  /// Daily moment: SpinLeft.
  ///
  /// In en, this message translates to:
  /// **'Free spin available'**
  String get dailyMomentSpinLeft;

  /// Daily moment: StreakLeft.
  ///
  /// In en, this message translates to:
  /// **'Daily streak available'**
  String get dailyMomentStreakLeft;

  /// Shown when the day's rewards are done. time is a short duration, like 4h 30m.
  ///
  /// In en, this message translates to:
  /// **'Next daily chest in {time}'**
  String dailyMomentNextChest(String time);

  /// Shown when the day's rewards are done. time is a short duration, like 4h 30m.
  ///
  /// In en, this message translates to:
  /// **'Next Wall of the Day in {time}'**
  String dailyMomentNextWotd(String time);

  /// Shown when the day's rewards are done. Wallpapers added since the user last left Prism.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{{count} new walls since your last visit} one{1 new wall since your last visit} other{{count} new walls since your last visit}}'**
  String dailyMomentNewWalls(int count);

  /// Button under the new walls count. Opens the Latest tab on Home.
  ///
  /// In en, this message translates to:
  /// **'See new walls'**
  String get dailyMomentSeeNewWalls;

  /// No description provided for @challengeShare.
  ///
  /// In en, this message translates to:
  /// **'Share challenge'**
  String get challengeShare;

  /// No description provided for @challengeRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove challenge'**
  String get challengeRemove;

  /// No description provided for @challengeContext.
  ///
  /// In en, this message translates to:
  /// **'Challenge · {theme}'**
  String challengeContext(String theme);

  /// No description provided for @challengeError.
  ///
  /// In en, this message translates to:
  /// **'We could not load this challenge. Try again.'**
  String get challengeError;

  /// No description provided for @challengeVoteError.
  ///
  /// In en, this message translates to:
  /// **'Your vote could not be saved. Try again.'**
  String get challengeVoteError;

  /// No description provided for @challengeSignIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in to enter or vote.'**
  String get challengeSignIn;

  /// No description provided for @challengeLimit.
  ///
  /// In en, this message translates to:
  /// **'You have entered 3 wallpapers in this challenge.'**
  String get challengeLimit;

  /// How many of the allowed challenge entries this user has used.
  ///
  /// In en, this message translates to:
  /// **'You have used {used} of {total} entries.'**
  String challengePlacesUsed(int used, int total);

  /// No description provided for @challengeRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get challengeRetry;

  /// No description provided for @challengeOwnEntry.
  ///
  /// In en, this message translates to:
  /// **'You cannot vote for your own entry.'**
  String get challengeOwnEntry;

  /// No description provided for @challengeDailyLimit.
  ///
  /// In en, this message translates to:
  /// **'Your daily voting limit is reached.'**
  String get challengeDailyLimit;

  /// No description provided for @challengeMissing.
  ///
  /// In en, this message translates to:
  /// **'This challenge or entry is no longer available.'**
  String get challengeMissing;

  /// No description provided for @challengeBadge.
  ///
  /// In en, this message translates to:
  /// **'Challenge Winner'**
  String get challengeBadge;

  /// No description provided for @challengeBadgeDescription.
  ///
  /// In en, this message translates to:
  /// **'Win a weekly challenge'**
  String get challengeBadgeDescription;

  /// No description provided for @challengeWinnerNotificationTitle.
  ///
  /// In en, this message translates to:
  /// **'Your wallpaper won'**
  String get challengeWinnerNotificationTitle;

  /// No description provided for @challengeWinnerNotificationBody.
  ///
  /// In en, this message translates to:
  /// **'Your entry won the weekly challenge: {theme}.'**
  String challengeWinnerNotificationBody(String theme);

  /// Creator dashboard: statsTitle
  ///
  /// In en, this message translates to:
  /// **'Your stats'**
  String get statsTitle;

  /// Creator dashboard: statsEntry
  ///
  /// In en, this message translates to:
  /// **'Stats'**
  String get statsEntry;

  /// Creator dashboard: statsViews
  ///
  /// In en, this message translates to:
  /// **'Views'**
  String get statsViews;

  /// Creator dashboard: statsSaves
  ///
  /// In en, this message translates to:
  /// **'Saves'**
  String get statsSaves;

  /// Creator dashboard: statsSets
  ///
  /// In en, this message translates to:
  /// **'Sets'**
  String get statsSets;

  /// Creator dashboard: statsDownloads
  ///
  /// In en, this message translates to:
  /// **'Downloads'**
  String get statsDownloads;

  /// Creator dashboard: statsShares
  ///
  /// In en, this message translates to:
  /// **'Shares'**
  String get statsShares;

  /// Creator dashboard: statsFolderAdds
  ///
  /// In en, this message translates to:
  /// **'Folder additions'**
  String get statsFolderAdds;

  /// Creator dashboard: statsRemixes
  ///
  /// In en, this message translates to:
  /// **'Remixes'**
  String get statsRemixes;

  /// Creator dashboard: statsLoading
  ///
  /// In en, this message translates to:
  /// **'Loading your stats'**
  String get statsLoading;

  /// Creator dashboard: statsError
  ///
  /// In en, this message translates to:
  /// **'Your stats could not load. Please try again.'**
  String get statsError;

  /// Creator dashboard: statsRetry
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get statsRetry;

  /// Creator dashboard: statsEmptyTitle
  ///
  /// In en, this message translates to:
  /// **'Your first wall starts here'**
  String get statsEmptyTitle;

  /// Creator dashboard: statsEmptyBody
  ///
  /// In en, this message translates to:
  /// **'Upload a wallpaper. Its stats will appear after approval.'**
  String get statsEmptyBody;

  /// Creator dashboard: statsUpload
  ///
  /// In en, this message translates to:
  /// **'Upload a wallpaper'**
  String get statsUpload;

  /// Creator dashboard: statsWeekNote
  ///
  /// In en, this message translates to:
  /// **'Weeks start on Monday, UTC. This week is not over yet, so it can look low next to last week.'**
  String get statsWeekNote;

  /// Creator dashboard: statsHistoryNote
  ///
  /// In en, this message translates to:
  /// **'The chart shows eight weeks, oldest first. A short grey mark means history is unavailable. Tracking can begin partway through a week, so recorded weeks may be partial.'**
  String get statsHistoryNote;

  /// Creator dashboard: statsTopWalls
  ///
  /// In en, this message translates to:
  /// **'Top walls'**
  String get statsTopWalls;

  /// Creator dashboard: statsUntitled
  ///
  /// In en, this message translates to:
  /// **'Untitled wall'**
  String get statsUntitled;

  /// Creator dashboard: statsCountingNote
  ///
  /// In en, this message translates to:
  /// **'Save totals count current favourites; weekly saves count additions. Remix totals count current credited remixes; weekly remixes count first accepted credits. Folder additions are recorded only from the start of tracking.'**
  String get statsCountingNote;

  /// Creator dashboard: statsUnavailable
  ///
  /// In en, this message translates to:
  /// **'Unavailable'**
  String get statsUnavailable;

  /// Creator dashboard: statsWeeklyTitle
  ///
  /// In en, this message translates to:
  /// **'Your walls this week'**
  String get statsWeeklyTitle;

  /// Creator dashboard: statsWeeklyBody
  ///
  /// In en, this message translates to:
  /// **'See how your walls did in {week}.'**
  String statsWeeklyBody(String week);

  /// Creator dashboard: statsTotal
  ///
  /// In en, this message translates to:
  /// **'Total: {value}'**
  String statsTotal(String value);

  /// Creator dashboard: statsUpdated
  ///
  /// In en, this message translates to:
  /// **'Updated {date} UTC'**
  String statsUpdated(String date);

  /// Creator dashboard: statsChartWeek
  ///
  /// In en, this message translates to:
  /// **'Week of {date}: {value}'**
  String statsChartWeek(String date, String value);

  /// Creator dashboard: statsPeriodThisWeek
  ///
  /// In en, this message translates to:
  /// **'This week'**
  String get statsPeriodThisWeek;

  /// Creator dashboard: statsPeriodLastWeek
  ///
  /// In en, this message translates to:
  /// **'Last week'**
  String get statsPeriodLastWeek;

  /// Creator dashboard: statsPeriodFourWeeks
  ///
  /// In en, this message translates to:
  /// **'4 weeks'**
  String get statsPeriodFourWeeks;

  /// Creator dashboard: statsVsLastWeek
  ///
  /// In en, this message translates to:
  /// **'{change} vs last week'**
  String statsVsLastWeek(String change);

  /// Creator dashboard: statsVsWeekBefore
  ///
  /// In en, this message translates to:
  /// **'{change} vs the week before'**
  String statsVsWeekBefore(String change);

  /// Creator dashboard: statsVsFourWeeksBefore
  ///
  /// In en, this message translates to:
  /// **'{change} vs the 4 weeks before'**
  String statsVsFourWeeksBefore(String change);

  /// Creator dashboard: statsNoChange
  ///
  /// In en, this message translates to:
  /// **'No change'**
  String get statsNoChange;

  /// Creator dashboard: statsNoComparison
  ///
  /// In en, this message translates to:
  /// **'Not enough history to compare'**
  String get statsNoComparison;

  /// Creator dashboard: statsChartHint
  ///
  /// In en, this message translates to:
  /// **'Tap a bar to read its week.'**
  String get statsChartHint;

  /// Creator dashboard: statsChartEmpty
  ///
  /// In en, this message translates to:
  /// **'Nothing recorded in these eight weeks yet.'**
  String get statsChartEmpty;

  /// Creator dashboard: statsChartEmptyHint
  ///
  /// In en, this message translates to:
  /// **'Share a wall from its page to get it seen.'**
  String get statsChartEmptyHint;

  /// Creator dashboard: statsShowAllWalls
  ///
  /// In en, this message translates to:
  /// **'Show all {count} walls'**
  String statsShowAllWalls(String count);

  /// Creator dashboard: statsShowFewerWalls
  ///
  /// In en, this message translates to:
  /// **'Show fewer'**
  String get statsShowFewerWalls;

  /// Creator dashboard: statsAboutTitle
  ///
  /// In en, this message translates to:
  /// **'About these numbers'**
  String get statsAboutTitle;

  /// Headline of the iOS Shortcuts guide.
  ///
  /// In en, this message translates to:
  /// **'A new wallpaper every day'**
  String get shortcutsGuideHeadline;

  /// Body under the iOS Shortcuts guide headline.
  ///
  /// In en, this message translates to:
  /// **'Set up Shortcuts once. Each day it sets a wallpaper from your rotation folder. Its 200 newest walls each show once before any repeats.'**
  String get shortcutsGuideBody;

  /// Section title on the iOS Shortcuts guide, and the name of the Shortcuts source that shuffles the folder picked in Prism. Must match the iOS intent's source name.
  ///
  /// In en, this message translates to:
  /// **'Rotation folder'**
  String get shortcutsSourceRotation;

  /// Description of the Rotation folder source in the iOS Shortcuts guide.
  ///
  /// In en, this message translates to:
  /// **'Shuffles the folder you picked above.'**
  String get shortcutsSourceRotationDescription;

  /// Name of the Shortcuts source that shuffles a folder picked inside Shortcuts. Must match the iOS intent's source name.
  ///
  /// In en, this message translates to:
  /// **'Folder'**
  String get shortcutsSourceFolder;

  /// Description of the Folder source in the iOS Shortcuts guide.
  ///
  /// In en, this message translates to:
  /// **'Shuffles a folder that you pick in Shortcuts.'**
  String get shortcutsSourceFolderDescription;

  /// Description of the Random favourite source in the iOS Shortcuts guide.
  ///
  /// In en, this message translates to:
  /// **'Shuffles your favourites. Each one shows once before any repeats. Some protected wallpapers may not be available.'**
  String get shortcutsSourceFavouriteDescription;

  /// Rotation folder card title on the iOS Shortcuts guide when no folder is picked.
  ///
  /// In en, this message translates to:
  /// **'No folder picked'**
  String get shortcutsRotationNone;

  /// Rotation folder card body when no folder is picked.
  ///
  /// In en, this message translates to:
  /// **'Pick the folder that the shortcut shuffles.'**
  String get shortcutsRotationNoneBody;

  /// Button on the rotation folder card that opens the folder picker when no folder is picked.
  ///
  /// In en, this message translates to:
  /// **'Pick a folder'**
  String get shortcutsRotationPick;

  /// Button on the rotation folder card that picks another folder.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get shortcutsRotationChange;

  /// Button on the rotation folder card that stops using the folder for Shortcuts.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get shortcutsRotationStop;

  /// Screen reader label of a numbered step heading in the iOS Shortcuts guide.
  ///
  /// In en, this message translates to:
  /// **'Step {number}, {title}'**
  String shortcutsStepLabel(int number, String title);

  /// Step 1 title in the iOS Shortcuts guide.
  ///
  /// In en, this message translates to:
  /// **'Add the Prism shortcut'**
  String get shortcutsStepAddTitle;

  /// Step 1 body when a shared shortcut link is available.
  ///
  /// In en, this message translates to:
  /// **'It gets a wall from your rotation folder and sets it as your wallpaper.'**
  String get shortcutsStepAddBody;

  /// Button that opens the shared iCloud shortcut link.
  ///
  /// In en, this message translates to:
  /// **'Add the shortcut'**
  String get shortcutsStepAddAction;

  /// Step 1 body when there is no shared shortcut link.
  ///
  /// In en, this message translates to:
  /// **'Make it in Shortcuts with 2 actions.'**
  String get shortcutsStepAddManualBody;

  /// Manual step to build the shortcut.
  ///
  /// In en, this message translates to:
  /// **'In Shortcuts, tap + to make a new shortcut.'**
  String get shortcutsManualNew;

  /// Manual step to build the shortcut. Keep the quoted action name and "Rotation folder" as iOS shows them.
  ///
  /// In en, this message translates to:
  /// **'Add \"Get Prism Wallpaper\". Set Source to Rotation folder.'**
  String get shortcutsManualGet;

  /// Manual step to build the shortcut. Use the action and option names that Apple's Shortcuts app shows in this language.
  ///
  /// In en, this message translates to:
  /// **'Add \"Set Wallpaper Photo\". Tap the arrow on it, then turn off Show Preview.'**
  String get shortcutsManualSet;

  /// Manual step to build the shortcut. The name stays in English so Prism can run it.
  ///
  /// In en, this message translates to:
  /// **'Name the shortcut \"{name}\".'**
  String shortcutsManualName(String name);

  /// Step 2 title in the iOS Shortcuts guide.
  ///
  /// In en, this message translates to:
  /// **'Run it every day'**
  String get shortcutsStepAutomationTitle;

  /// Step 2 line. Use Apple's Shortcuts labels in this language.
  ///
  /// In en, this message translates to:
  /// **'In Shortcuts, tap Automation, then tap +.'**
  String get shortcutsAutomationOpen;

  /// Step 2 line. Use Apple's Shortcuts labels in this language.
  ///
  /// In en, this message translates to:
  /// **'Tap Time of Day. Pick a time, then choose Daily.'**
  String get shortcutsAutomationTime;

  /// Step 2 line. Use Apple's Shortcuts labels in this language.
  ///
  /// In en, this message translates to:
  /// **'Choose Run Immediately, then tap Next.'**
  String get shortcutsAutomationRun;

  /// Step 2 line. The shortcut name stays in English.
  ///
  /// In en, this message translates to:
  /// **'Pick \"{name}\" to run.'**
  String shortcutsAutomationPick(String name);

  /// Note for newer iOS versions without an Automation tab.
  ///
  /// In en, this message translates to:
  /// **'No Automation tab? Open \"{name}\", tap Edit, then tap Automation.'**
  String shortcutsAutomationNoTab(String name);

  /// Step 3 title in the iOS Shortcuts guide.
  ///
  /// In en, this message translates to:
  /// **'Test it now'**
  String get shortcutsStepTestTitle;

  /// Step 3 body.
  ///
  /// In en, this message translates to:
  /// **'Runs \"{name}\" once, so you can see the new wallpaper now.'**
  String shortcutsStepTestBody(String name);

  /// Button that runs the shortcut in the Shortcuts app.
  ///
  /// In en, this message translates to:
  /// **'Run the shortcut'**
  String get shortcutsStepTestAction;

  /// Folder page menu item on iPhone. Makes this the Shortcuts rotation folder and opens the guide.
  ///
  /// In en, this message translates to:
  /// **'Rotate this folder daily'**
  String get foldersRotateDaily;

  /// Title on the auto-rotate page on iPhone, where Shortcuts changes the wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Change wallpapers with Shortcuts'**
  String get autoRotateIosTitle;

  /// Body on the auto-rotate page on iPhone.
  ///
  /// In en, this message translates to:
  /// **'On iPhone, a Shortcuts automation sets a new wallpaper from your folder every day.'**
  String get autoRotateIosBody;

  /// Button on the auto-rotate page on iPhone that opens the Shortcuts guide.
  ///
  /// In en, this message translates to:
  /// **'Set up Shortcuts'**
  String get autoRotateIosAction;

  /// Note under the Step 2 automation lines for iOS 16, which has no Run Immediately option. Use the Shortcuts labels in this language.
  ///
  /// In en, this message translates to:
  /// **'On iOS 16 there is no Run Immediately. Turn off Ask Before Running instead.'**
  String get shortcutsAutomationIos16;

  /// Title of the Day and night screen and its Settings row.
  ///
  /// In en, this message translates to:
  /// **'Day and night'**
  String get dayNightTitle;

  /// Subtitle of the Settings row.
  ///
  /// In en, this message translates to:
  /// **'One wall for the day, one for the night'**
  String get dayNightSettingsSubtitle;

  /// Intro text at the top of the screen.
  ///
  /// In en, this message translates to:
  /// **'Pick a wall for the day and one for the night. Shortcuts switches them at the times you set.'**
  String get dayNightIntro;

  /// Wall hold menu item.
  ///
  /// In en, this message translates to:
  /// **'Use as day wall'**
  String get dayNightUseAsDay;

  /// Wall hold menu item.
  ///
  /// In en, this message translates to:
  /// **'Use as night wall'**
  String get dayNightUseAsNight;

  /// Wall hold menu item for a wall with colour variants. Sets the lightest as day wall and the darkest as night wall.
  ///
  /// In en, this message translates to:
  /// **'Use the lightest and darkest variant'**
  String get dayNightUseVariants;

  /// Toast after Use as day wall.
  ///
  /// In en, this message translates to:
  /// **'Day wall set.'**
  String get dayNightDaySetToast;

  /// Toast after Use as night wall.
  ///
  /// In en, this message translates to:
  /// **'Night wall set.'**
  String get dayNightNightSetToast;

  /// Toast after the variant one-tap pair.
  ///
  /// In en, this message translates to:
  /// **'Day and night walls set.'**
  String get dayNightPairSetToast;

  /// Toast action that opens the Day and night screen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get dayNightOpenAction;

  /// Label of the day wall card.
  ///
  /// In en, this message translates to:
  /// **'Day'**
  String get dayNightDayLabel;

  /// Label of the night wall card.
  ///
  /// In en, this message translates to:
  /// **'Night'**
  String get dayNightNightLabel;

  /// Empty day card.
  ///
  /// In en, this message translates to:
  /// **'Hold any wallpaper, then tap Use as day wall.'**
  String get dayNightEmptyDay;

  /// Empty night card.
  ///
  /// In en, this message translates to:
  /// **'Hold any wallpaper, then tap Use as night wall.'**
  String get dayNightEmptyNight;

  /// Time row label.
  ///
  /// In en, this message translates to:
  /// **'Day starts'**
  String get dayNightDayStarts;

  /// Time row label.
  ///
  /// In en, this message translates to:
  /// **'Night starts'**
  String get dayNightNightStarts;

  /// Caption under a phone preview. {time} is a formatted time such as 07:00.
  ///
  /// In en, this message translates to:
  /// **'From {time}'**
  String dayNightFrom(String time);

  /// Screen reader label of a phone preview. {slot} is Day or Night.
  ///
  /// In en, this message translates to:
  /// **'{slot} wall, from {time}'**
  String dayNightPreviewLabel(String slot, String time);

  /// Error when day and night start at the same time.
  ///
  /// In en, this message translates to:
  /// **'Pick two different times.'**
  String get dayNightTimesEqual;

  /// Main switch. Describes the on state.
  ///
  /// In en, this message translates to:
  /// **'Switch walls at these times'**
  String get dayNightSwitch;

  /// Hint under the disabled switch.
  ///
  /// In en, this message translates to:
  /// **'Pick a day wall and a night wall first.'**
  String get dayNightNeedsBoth;

  /// Error on a wall card when a protected wall has no downloaded original.
  ///
  /// In en, this message translates to:
  /// **'Download this wall in Prism first.'**
  String get dayNightNeedsDownload;

  /// Button next to dayNightNeedsDownload. Opens the wall.
  ///
  /// In en, this message translates to:
  /// **'Open wall'**
  String get dayNightOpenWall;

  /// Progress text while walls are copied for offline use.
  ///
  /// In en, this message translates to:
  /// **'Saving both walls for offline use'**
  String get dayNightPreparing;

  /// Error after the offline copy fails.
  ///
  /// In en, this message translates to:
  /// **'Could not save the walls for offline use. Check your connection.'**
  String get dayNightPrepareFailed;

  /// Button after dayNightPrepareFailed.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get dayNightTryAgain;

  /// Pro card title for a free user.
  ///
  /// In en, this message translates to:
  /// **'Day and night is a Prism Pro feature.'**
  String get dayNightProTitle;

  /// One toast when Pro or the pass ends.
  ///
  /// In en, this message translates to:
  /// **'Day and night is off because your Prism Pro plan or pass ended.'**
  String get dayNightOffEnded;

  /// Button that opens the guide sheet.
  ///
  /// In en, this message translates to:
  /// **'Set up in Shortcuts'**
  String get dayNightSetUpAction;

  /// Guide sheet title.
  ///
  /// In en, this message translates to:
  /// **'Switch walls with Shortcuts'**
  String get dayNightGuideTitle;

  /// Guide sheet intro.
  ///
  /// In en, this message translates to:
  /// **'Make 2 automations in Shortcuts, one for {dayTime} and one for {nightTime}. Each sets the wall that matches its time.'**
  String dayNightGuideBody(String dayTime, String nightTime);

  /// Guide step.
  ///
  /// In en, this message translates to:
  /// **'In Shortcuts, tap Automation, then tap +.'**
  String get dayNightGuideStepAutomation;

  /// Guide step. {time} is the day or night start.
  ///
  /// In en, this message translates to:
  /// **'Tap Time of Day. Choose {time}, then Daily.'**
  String dayNightGuideStepTime(String time);

  /// Guide step.
  ///
  /// In en, this message translates to:
  /// **'Choose Run Immediately, then tap Next.'**
  String get dayNightGuideStepRun;

  /// Guide step.
  ///
  /// In en, this message translates to:
  /// **'Tap New Blank Automation.'**
  String get dayNightGuideStepBlank;

  /// Guide step. "Get Prism Wallpaper" and "Day and night" are names in the Shortcuts app.
  ///
  /// In en, this message translates to:
  /// **'Add \"Get Prism Wallpaper\". Set Source to Day and night.'**
  String get dayNightGuideStepGet;

  /// Guide step. {screens} is one of the 3 screen names below.
  ///
  /// In en, this message translates to:
  /// **'Add \"Set Wallpaper Photo\". Tap the arrow on it, choose {screens}, then turn off Show Preview.'**
  String dayNightGuideStepSet(String screens);

  /// Name of the option in Apple's Set Wallpaper Photo action.
  ///
  /// In en, this message translates to:
  /// **'Home Screen'**
  String get dayNightGuideScreensHome;

  /// Name of the option in Apple's Set Wallpaper Photo action.
  ///
  /// In en, this message translates to:
  /// **'Lock Screen'**
  String get dayNightGuideScreensLock;

  /// Both options in Apple's Set Wallpaper Photo action.
  ///
  /// In en, this message translates to:
  /// **'Lock Screen and Home Screen'**
  String get dayNightGuideScreensBoth;

  /// Last guide step. {time} is the night start.
  ///
  /// In en, this message translates to:
  /// **'Make a second automation the same way for {time}.'**
  String dayNightGuideStepRepeat(String time);

  /// Guide section title.
  ///
  /// In en, this message translates to:
  /// **'Sunrise and sunset'**
  String get dayNightGuideSunTitle;

  /// Guide section body. "Time", "Day" and "Night" are names in the Shortcuts app.
  ///
  /// In en, this message translates to:
  /// **'Choose Sunrise or Sunset instead of a time. In Get Prism Wallpaper, set Time to Day for sunrise and Night for sunset.'**
  String get dayNightGuideSunBody;

  /// Android day and night setup: intro text above the wall pickers.
  ///
  /// In en, this message translates to:
  /// **'Pick a wall for the day and one for the night. Prism switches them at the times you set.'**
  String get dayNightIntroAndroid;

  /// Day and night schedule label. {time} is a formatted time such as 07:00.
  ///
  /// In en, this message translates to:
  /// **'Around {time}'**
  String dayNightAroundTime(String time);

  /// Android day and night setup: note that switches can run a few minutes late to save battery.
  ///
  /// In en, this message translates to:
  /// **'Android can switch a few minutes late to save battery.'**
  String get dayNightAndroidTimingNote;

  /// Dialog title: asks whether to turn off Auto-rotate before Day and night can be used.
  ///
  /// In en, this message translates to:
  /// **'Turn off auto-rotate?'**
  String get dayNightTurnOffAutoRotateTitle;

  /// Dialog confirm button: turns off Auto-rotate.
  ///
  /// In en, this message translates to:
  /// **'Turn off auto-rotate'**
  String get dayNightTurnOffAutoRotateAction;

  /// Dialog title: asks whether to turn off Day and night before Auto-rotate can be used.
  ///
  /// In en, this message translates to:
  /// **'Turn off Day and night?'**
  String get dayNightTurnOffDayNightTitle;

  /// Dialog confirm button: turns off Day and night.
  ///
  /// In en, this message translates to:
  /// **'Turn off Day and night'**
  String get dayNightTurnOffDayNightAction;

  /// Dialog body: explains that Auto-rotate and Day and night cannot both be on.
  ///
  /// In en, this message translates to:
  /// **'Auto-rotate and Day and night both change your wallpaper. Only one can be on at a time.'**
  String get dayNightOneModeAtATime;

  /// Wall detail: opens the sheet to tip the wall's creator coins
  ///
  /// In en, this message translates to:
  /// **'Tip creator'**
  String get tipAction;

  /// Creator profile overflow menu item that opens the tip sheet
  ///
  /// In en, this message translates to:
  /// **'Send a tip'**
  String get tipMenuItem;

  /// No description provided for @tipTitle.
  ///
  /// In en, this message translates to:
  /// **'Tip {name}'**
  String tipTitle(String name);

  /// No description provided for @tipMessage.
  ///
  /// In en, this message translates to:
  /// **'Pick an amount. {name} gets every coin and sees your name.'**
  String tipMessage(String name);

  /// Accessibility label for the group of tip amount choices
  ///
  /// In en, this message translates to:
  /// **'Tip amount'**
  String get tipAmountsLabel;

  /// No description provided for @tipBalance.
  ///
  /// In en, this message translates to:
  /// **'Your balance: {balance, plural, =1{1 coin} other{{balance} coins}}'**
  String tipBalance(int balance);

  /// No description provided for @tipShortBy.
  ///
  /// In en, this message translates to:
  /// **'You need {amount, plural, =1{1 more coin} other{{amount} more coins}}.'**
  String tipShortBy(int amount);

  /// No description provided for @tipSendButton.
  ///
  /// In en, this message translates to:
  /// **'Tip {amount} coins'**
  String tipSendButton(int amount);

  /// Tip sheet: opens Rewards when the balance is too low
  ///
  /// In en, this message translates to:
  /// **'Earn coins'**
  String get tipEarnCoins;

  /// Tip sheet success headline
  ///
  /// In en, this message translates to:
  /// **'Thanks for your tip'**
  String get tipThanksTitle;

  /// No description provided for @tipThanksMessage.
  ///
  /// In en, this message translates to:
  /// **'{name} got your {amount} coins.'**
  String tipThanksMessage(String name, int amount);

  /// Closes the tip sheet after a tip
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get tipDone;

  /// Toast when the balance is short
  ///
  /// In en, this message translates to:
  /// **'You don\'t have enough coins for this tip.'**
  String get tipNotEnoughCoins;

  /// Toast when the sender hit the daily tip cap
  ///
  /// In en, this message translates to:
  /// **'You\'ve sent all your tips for today. Try again tomorrow.'**
  String get tipDailyLimit;

  /// No description provided for @tipPairLimit.
  ///
  /// In en, this message translates to:
  /// **'You already tipped {name} today. Try again tomorrow.'**
  String tipPairLimit(String name);

  /// No description provided for @tipCreatorLimit.
  ///
  /// In en, this message translates to:
  /// **'{name} can\'t get more tips today. Try again tomorrow.'**
  String tipCreatorLimit(String name);

  /// Toast for accounts younger than 7 days
  ///
  /// In en, this message translates to:
  /// **'You can send tips 7 days after you join Prism.'**
  String get tipSenderTooNew;

  /// Line above the disabled Tip button on a new account. The date has a time.
  ///
  /// In en, this message translates to:
  /// **'You can send tips 7 days after you join Prism. For you, that is {date}.'**
  String tipOpensOn(String date);

  /// Toast for guest or unverified accounts
  ///
  /// In en, this message translates to:
  /// **'Sign in with a verified account to send tips.'**
  String get tipSenderIneligible;

  /// No description provided for @tipUnavailable.
  ///
  /// In en, this message translates to:
  /// **'You can\'t tip {name} right now.'**
  String tipUnavailable(String name);

  /// Toast when the tip call fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t send the tip. Try again.'**
  String get tipFailed;

  /// No description provided for @wallTippedBy.
  ///
  /// In en, this message translates to:
  /// **'Tipped by {count} people'**
  String wallTippedBy(int count);

  /// Coin history row for a tip the user sent
  ///
  /// In en, this message translates to:
  /// **'Tip sent'**
  String get coreCoinTipSent;

  /// Coin history row for a tip the user received
  ///
  /// In en, this message translates to:
  /// **'Tip received'**
  String get coreCoinTipReceived;

  /// No description provided for @notifPushTipReceivedTitle.
  ///
  /// In en, this message translates to:
  /// **'{senderName} tipped you {amount} coins for {wallTitle}'**
  String notifPushTipReceivedTitle(String senderName, String amount, String wallTitle);

  /// No description provided for @notifPushTipReceivedTitleUntitled.
  ///
  /// In en, this message translates to:
  /// **'{senderName} tipped you {amount} coins'**
  String notifPushTipReceivedTitleUntitled(String senderName, String amount);

  /// Body of the first tip push of the day
  ///
  /// In en, this message translates to:
  /// **'See your tips in your creator stats.'**
  String get notifPushTipReceivedBody;

  /// No description provided for @notifTipsReceivedTitle.
  ///
  /// In en, this message translates to:
  /// **'You got {count} tips today'**
  String notifTipsReceivedTitle(int count);

  /// No description provided for @notifTipsReceivedBody.
  ///
  /// In en, this message translates to:
  /// **'{coins} coins in all. See them in your creator stats.'**
  String notifTipsReceivedBody(int coins);

  /// Creator stats: tips section title
  ///
  /// In en, this message translates to:
  /// **'Tips'**
  String get statsTips;

  /// No description provided for @statsTipsTotal.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 tip} other{{count} tips}}, {coins} coins in all'**
  String statsTipsTotal(int count, int coins);

  /// No description provided for @statsTipsWeek.
  ///
  /// In en, this message translates to:
  /// **'Week of {date}: {count, plural, =1{1 tip} other{{count} tips}}, {coins} coins'**
  String statsTipsWeek(String date, int count, int coins);

  /// No description provided for @statsTipsWall.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 tip} other{{count} tips}}, {coins} coins'**
  String statsTipsWall(int count, int coins);

  /// Creator stats: tips section with no tips
  ///
  /// In en, this message translates to:
  /// **'No tips yet. Fans can tip you from your walls and your profile.'**
  String get statsTipsEmpty;

  /// Title of the row of suggested creators on Home and Search.
  ///
  /// In en, this message translates to:
  /// **'Creators to follow'**
  String get creatorsToFollow;

  /// Action on the empty creator search, opens the creator directory.
  ///
  /// In en, this message translates to:
  /// **'Browse creators'**
  String get accountBrowseCreators;

  /// Opens the full list of creators.
  ///
  /// In en, this message translates to:
  /// **'See all'**
  String get creatorsSeeAll;

  /// Title of the page that lists all creators.
  ///
  /// In en, this message translates to:
  /// **'Creators'**
  String get creatorsTitle;

  /// Filter chip that shows creators from every category.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get creatorsFilterAll;

  /// Empty state when no creator matches the selected category.
  ///
  /// In en, this message translates to:
  /// **'No creators here yet'**
  String get creatorsEmptyTitle;

  /// Empty state body under creatorsEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Try another category.'**
  String get creatorsEmptyBody;

  /// Error state when the creators list fails to load.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load creators'**
  String get creatorsLoadError;

  /// Screen reader label for a creator's avatar and name.
  ///
  /// In en, this message translates to:
  /// **'Open {name}\'s profile'**
  String creatorsOpenProfile(String name);

  /// Screen reader label for a wallpaper thumbnail on a creator card.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper by {name}'**
  String creatorsWallBy(String name);

  /// Profile social proof when one person the viewer follows follows this creator.
  ///
  /// In en, this message translates to:
  /// **'Followed by {first}'**
  String creatorsFollowedByOne(String first);

  /// Profile social proof when two people the viewer follows follow this creator.
  ///
  /// In en, this message translates to:
  /// **'Followed by {first} and {second}'**
  String creatorsFollowedByTwo(String first, String second);

  /// Profile social proof when three or more people the viewer follows follow this creator. others is the count beyond the two names.
  ///
  /// In en, this message translates to:
  /// **'Followed by {first}, {second} and {others, plural, =1{1 other you follow} other{{others} others you follow}}'**
  String creatorsFollowedByMany(String first, String second, int others);

  /// Toast action and sheet title that suggest creators similar to the one just followed.
  ///
  /// In en, this message translates to:
  /// **'More like {name}'**
  String creatorsMoreLike(String name);

  /// Subtitle of the similar creators sheet.
  ///
  /// In en, this message translates to:
  /// **'Creators with a similar style'**
  String get creatorsSimilarSubtitle;

  /// Settings switch that lists the user in the creator directory.
  ///
  /// In en, this message translates to:
  /// **'Show me in Creators to follow'**
  String get creatorsShowMeTitle;

  /// Subtitle of the creator directory settings switch.
  ///
  /// In en, this message translates to:
  /// **'Others can find your profile and top wallpapers'**
  String get creatorsShowMeBody;

  /// Title of the sheet where the user enters a Prism promo code.
  ///
  /// In en, this message translates to:
  /// **'Redeem a code'**
  String get promoRedeemTitle;

  /// Line under the redeem sheet title.
  ///
  /// In en, this message translates to:
  /// **'Enter a code from a Prism post or giveaway.'**
  String get promoRedeemMessage;

  /// Line under the redeem sheet title on iPhone and iPad, where only coin codes work.
  ///
  /// In en, this message translates to:
  /// **'Enter a coin code from a Prism post or giveaway.'**
  String get promoRedeemMessageIos;

  /// Label of the promo code text field.
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get promoCodeFieldLabel;

  /// Hint text in the empty promo code field.
  ///
  /// In en, this message translates to:
  /// **'For example, 7KQ2 MPXR 4D'**
  String get promoCodeFieldHint;

  /// Tooltip and screen reader label of the paste button in the code field.
  ///
  /// In en, this message translates to:
  /// **'Paste code'**
  String get promoPasteCode;

  /// Main button that redeems the code.
  ///
  /// In en, this message translates to:
  /// **'Redeem'**
  String get promoRedeemAction;

  /// Screen reader label while the redeem request runs.
  ///
  /// In en, this message translates to:
  /// **'Redeeming code'**
  String get promoRedeeming;

  /// Button that closes the sheet after a code works.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get promoDone;

  /// Button after an error that clears the field.
  ///
  /// In en, this message translates to:
  /// **'Try another code'**
  String get promoTryAnother;

  /// Headline after a coin code works.
  ///
  /// In en, this message translates to:
  /// **'You got {count, plural, one{1 coin} other{{count} coins}}'**
  String promoSuccessCoins(int count);

  /// Line under the coin success headline.
  ///
  /// In en, this message translates to:
  /// **'They\'re in your balance now.'**
  String get promoSuccessCoinsMessage;

  /// Headline after a Pro code works.
  ///
  /// In en, this message translates to:
  /// **'You got {days, plural, one{1 day} other{{days} days}} of Pro'**
  String promoSuccessPro(int days);

  /// Line under the Pro success headline.
  ///
  /// In en, this message translates to:
  /// **'Your Pro pass now runs until {date}.'**
  String promoSuccessProMessage(String date);

  /// No description provided for @promoErrorInvalid.
  ///
  /// In en, this message translates to:
  /// **'That isn\'t a Prism code. Codes have 10 or more letters and numbers.'**
  String get promoErrorInvalid;

  /// No description provided for @promoErrorNotFound.
  ///
  /// In en, this message translates to:
  /// **'We can\'t find that code. Check it and try again.'**
  String get promoErrorNotFound;

  /// No description provided for @promoErrorDisabled.
  ///
  /// In en, this message translates to:
  /// **'This code is turned off.'**
  String get promoErrorDisabled;

  /// No description provided for @promoErrorExpired.
  ///
  /// In en, this message translates to:
  /// **'This code has expired.'**
  String get promoErrorExpired;

  /// No description provided for @promoErrorLimitReached.
  ///
  /// In en, this message translates to:
  /// **'This code has no uses left.'**
  String get promoErrorLimitReached;

  /// No description provided for @promoErrorAlreadyRedeemed.
  ///
  /// In en, this message translates to:
  /// **'You already used this code.'**
  String get promoErrorAlreadyRedeemed;

  /// No description provided for @promoErrorAccountTooNew.
  ///
  /// In en, this message translates to:
  /// **'Your account is too new for this code.'**
  String get promoErrorAccountTooNew;

  /// No description provided for @promoErrorNewUsersOnly.
  ///
  /// In en, this message translates to:
  /// **'This code is for new accounts only.'**
  String get promoErrorNewUsersOnly;

  /// No description provided for @promoErrorPremiumNotOnIos.
  ///
  /// In en, this message translates to:
  /// **'Pro codes don\'t work on iPhone or iPad. Use an App Store code instead.'**
  String get promoErrorPremiumNotOnIos;

  /// No description provided for @promoErrorAlreadyPremium.
  ///
  /// In en, this message translates to:
  /// **'You already have Pro, so this code isn\'t needed.'**
  String get promoErrorAlreadyPremium;

  /// No description provided for @promoErrorRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Too many tries from this account or network. Your code may still work. Wait an hour, then try again.'**
  String get promoErrorRateLimited;

  /// No description provided for @promoErrorBusy.
  ///
  /// In en, this message translates to:
  /// **'Lots of people are redeeming right now. Try again in a moment.'**
  String get promoErrorBusy;

  /// No description provided for @promoErrorSignedOut.
  ///
  /// In en, this message translates to:
  /// **'Sign in to redeem a code.'**
  String get promoErrorSignedOut;

  /// No description provided for @promoErrorNetwork.
  ///
  /// In en, this message translates to:
  /// **'Can\'t reach Prism. Check your connection and try again.'**
  String get promoErrorNetwork;

  /// No description provided for @promoErrorUnknown.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Try again.'**
  String get promoErrorUnknown;

  /// Settings section title for promo and store codes.
  ///
  /// In en, this message translates to:
  /// **'Codes'**
  String get promoSettingsGroup;

  /// Settings row that opens the redeem sheet.
  ///
  /// In en, this message translates to:
  /// **'Redeem a Prism code'**
  String get promoSettingsRedeemTitle;

  /// Subtitle of that row on Android.
  ///
  /// In en, this message translates to:
  /// **'Coins or Pro days from our posts and giveaways'**
  String get promoSettingsRedeemSubtitle;

  /// Subtitle of that row on iPhone and iPad.
  ///
  /// In en, this message translates to:
  /// **'Coins from our posts and giveaways'**
  String get promoSettingsRedeemSubtitleIos;

  /// iOS settings row that opens Apple's code sheet.
  ///
  /// In en, this message translates to:
  /// **'Redeem an App Store code'**
  String get promoAppStoreCodeTitle;

  /// Subtitle of that row.
  ///
  /// In en, this message translates to:
  /// **'Pro offer codes from Apple'**
  String get promoAppStoreCodeSubtitle;

  /// Android settings row that opens Google Play's redeem page.
  ///
  /// In en, this message translates to:
  /// **'Redeem a Play code'**
  String get promoPlayCodeTitle;

  /// Subtitle of that row.
  ///
  /// In en, this message translates to:
  /// **'Pro offer codes from Google Play'**
  String get promoPlayCodeSubtitle;

  /// One line under the Codes group on iOS that says which code goes where.
  ///
  /// In en, this message translates to:
  /// **'Prism codes give coins. App Store codes give Pro.'**
  String get promoCodesFootnoteIos;

  /// Same line on Android.
  ///
  /// In en, this message translates to:
  /// **'Prism codes give coins or Pro days. Play codes give Pro.'**
  String get promoCodesFootnoteAndroid;

  /// Toast when the store code sheet or page does not open.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open the code page. Try again.'**
  String get promoStoreCodeFailed;

  /// Rewards earn row that opens the redeem sheet.
  ///
  /// In en, this message translates to:
  /// **'Redeem a code'**
  String get promoRewardsRowTitle;

  /// Subtitle of that row.
  ///
  /// In en, this message translates to:
  /// **'Got a code from a post or giveaway?'**
  String get promoRewardsRowSubtitle;

  /// Admin screen title.
  ///
  /// In en, this message translates to:
  /// **'Promo codes'**
  String get promoAdminTitle;

  /// Admin entry that opens the promo code screen.
  ///
  /// In en, this message translates to:
  /// **'Promo codes'**
  String get promoAdminEntry;

  /// Button that creates a code.
  ///
  /// In en, this message translates to:
  /// **'Create code'**
  String get promoAdminCreate;

  /// No description provided for @promoAdminTypeCoins.
  ///
  /// In en, this message translates to:
  /// **'Coins'**
  String get promoAdminTypeCoins;

  /// No description provided for @promoAdminTypePro.
  ///
  /// In en, this message translates to:
  /// **'Pro days'**
  String get promoAdminTypePro;

  /// Field: coins (1 to 1000) or Pro days (1 to 366).
  ///
  /// In en, this message translates to:
  /// **'Amount'**
  String get promoAdminAmount;

  /// No description provided for @promoAdminAmountHelpCoins.
  ///
  /// In en, this message translates to:
  /// **'1 to 1,000 coins'**
  String get promoAdminAmountHelpCoins;

  /// No description provided for @promoAdminAmountHelpPro.
  ///
  /// In en, this message translates to:
  /// **'1 to 366 days. Android only.'**
  String get promoAdminAmountHelpPro;

  /// No description provided for @promoAdminMaxRedemptions.
  ///
  /// In en, this message translates to:
  /// **'Max redemptions'**
  String get promoAdminMaxRedemptions;

  /// No description provided for @promoAdminExpiresInDays.
  ///
  /// In en, this message translates to:
  /// **'Expires in (days)'**
  String get promoAdminExpiresInDays;

  /// No description provided for @promoAdminMinAccountAge.
  ///
  /// In en, this message translates to:
  /// **'Minimum account age (days)'**
  String get promoAdminMinAccountAge;

  /// No description provided for @promoAdminNewUsersOnly.
  ///
  /// In en, this message translates to:
  /// **'New accounts only'**
  String get promoAdminNewUsersOnly;

  /// No description provided for @promoAdminNewUsersDays.
  ///
  /// In en, this message translates to:
  /// **'Account at most (days old)'**
  String get promoAdminNewUsersDays;

  /// Help: leave empty to generate one.
  ///
  /// In en, this message translates to:
  /// **'Custom code (optional)'**
  String get promoAdminCustomCode;

  /// No description provided for @promoAdminCustomCodeHelp.
  ///
  /// In en, this message translates to:
  /// **'10 to 32 letters and numbers, no I, O, 0 or 1. Leave empty to make one.'**
  String get promoAdminCustomCodeHelp;

  /// Field for an admin note such as the post the code is for.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get promoAdminLabel;

  /// Toast after create.
  ///
  /// In en, this message translates to:
  /// **'Created {code}'**
  String promoAdminCreated(String code);

  /// Toast after copying a code.
  ///
  /// In en, this message translates to:
  /// **'Code copied'**
  String get promoAdminCopied;

  /// Tooltip.
  ///
  /// In en, this message translates to:
  /// **'Copy code'**
  String get promoAdminCopy;

  /// No description provided for @promoAdminRedemptions.
  ///
  /// In en, this message translates to:
  /// **'{used} of {max} used'**
  String promoAdminRedemptions(int used, int max);

  /// No description provided for @promoAdminExpires.
  ///
  /// In en, this message translates to:
  /// **'Expires {date}'**
  String promoAdminExpires(String date);

  /// Badge on a turned-off code.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get promoAdminDisabled;

  /// Action.
  ///
  /// In en, this message translates to:
  /// **'Turn off'**
  String get promoAdminDisable;

  /// Action.
  ///
  /// In en, this message translates to:
  /// **'Turn on'**
  String get promoAdminEnable;

  /// No description provided for @promoAdminEmpty.
  ///
  /// In en, this message translates to:
  /// **'No codes yet.'**
  String get promoAdminEmpty;

  /// No description provided for @promoAdminLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load codes. Pull to try again.'**
  String get promoAdminLoadFailed;

  /// No description provided for @promoAdminCreateFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t create the code: {reason}'**
  String promoAdminCreateFailed(String reason);

  /// Chip on the wallpaper detail screen. Opens the desktop version of the wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Desktop version'**
  String get desktopVersionChip;

  /// Screen reader label of the Desktop version chip.
  ///
  /// In en, this message translates to:
  /// **'Open the desktop version'**
  String get desktopVersionChipSemantic;

  /// Title of the sheet that shows the wide desktop version of a wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Desktop version'**
  String get desktopVersionSheetTitle;

  /// Body of the desktop version sheet. width and height are pixels, for example 2560 × 1600.
  ///
  /// In en, this message translates to:
  /// **'The same scene, made wide for a computer screen. {width} × {height}.'**
  String desktopVersionSheetBody(int width, int height);

  /// Screen reader label of the desktop preview image.
  ///
  /// In en, this message translates to:
  /// **'Desktop version on a computer screen'**
  String get desktopVersionPreviewSemantic;

  /// Button. Shares a link to the wallpaper's web page, where the desktop version can be downloaded.
  ///
  /// In en, this message translates to:
  /// **'Send to my computer'**
  String get desktopVersionSendToComputer;

  /// Text shared with the link to the desktop download page. url is the page address.
  ///
  /// In en, this message translates to:
  /// **'Get this wallpaper for your computer: {url}'**
  String desktopVersionShareText(String url);

  /// Email subject used when the desktop link is shared by email.
  ///
  /// In en, this message translates to:
  /// **'Desktop wallpaper from Prism'**
  String get desktopVersionShareSubject;

  /// Tablet button. Sets the wide desktop version as the tablet wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Set desktop version'**
  String get desktopVersionSetOnTablet;

  /// Button on the creator's own approved wallpaper. Opens the screen to upload a wide version for computers.
  ///
  /// In en, this message translates to:
  /// **'Add a desktop version'**
  String get desktopUploadAdd;

  /// Same button when the wallpaper already has a desktop version.
  ///
  /// In en, this message translates to:
  /// **'Replace desktop version'**
  String get desktopUploadReplace;

  /// Disabled button text while the creator's desktop version waits for review.
  ///
  /// In en, this message translates to:
  /// **'Desktop version in review'**
  String get desktopUploadInReview;

  /// Title of the upload screen.
  ///
  /// In en, this message translates to:
  /// **'Add a desktop version'**
  String get desktopUploadTitle;

  /// Title of the upload screen when a desktop version already exists.
  ///
  /// In en, this message translates to:
  /// **'Replace desktop version'**
  String get desktopUploadReplaceTitle;

  /// Intro text on the upload screen.
  ///
  /// In en, this message translates to:
  /// **'Add a wide version of this wallpaper for computers. It goes live after review.'**
  String get desktopUploadIntro;

  /// Note on the upload screen when the creator replaces a desktop version.
  ///
  /// In en, this message translates to:
  /// **'The current desktop version stays live until the new one is approved.'**
  String get desktopUploadReplaceNote;

  /// Requirements shown before the creator picks an image.
  ///
  /// In en, this message translates to:
  /// **'Use a landscape image in 16:10 or 16:9, at least 1920 px wide.'**
  String get desktopUploadRequirements;

  /// Label under the phone wallpaper in the side-by-side preview.
  ///
  /// In en, this message translates to:
  /// **'Phone'**
  String get desktopUploadPhoneLabel;

  /// Label under the wide image in the side-by-side preview.
  ///
  /// In en, this message translates to:
  /// **'Desktop'**
  String get desktopUploadDesktopLabel;

  /// Screen reader label for the phone preview.
  ///
  /// In en, this message translates to:
  /// **'Phone wallpaper'**
  String get desktopUploadPhoneSemantic;

  /// Screen reader label for the wide preview.
  ///
  /// In en, this message translates to:
  /// **'Desktop version, {width} × {height}'**
  String desktopUploadDesktopSemantic(int width, int height);

  /// Size line under the wide preview, for example 2560 × 1600, 16:10.
  ///
  /// In en, this message translates to:
  /// **'{width} × {height}, {ratio}'**
  String desktopUploadSize(int width, int height, String ratio);

  /// Button that opens the photo picker.
  ///
  /// In en, this message translates to:
  /// **'Choose image'**
  String get desktopUploadChooseImage;

  /// Button that opens the photo picker again after a pick.
  ///
  /// In en, this message translates to:
  /// **'Choose another image'**
  String get desktopUploadChooseAnother;

  /// Primary button that sends the desktop version for review.
  ///
  /// In en, this message translates to:
  /// **'Submit for review'**
  String get desktopUploadSubmit;

  /// Toast after a successful submit.
  ///
  /// In en, this message translates to:
  /// **'Desktop version sent for review'**
  String get desktopUploadSubmitted;

  /// Error when the picked image is portrait or square.
  ///
  /// In en, this message translates to:
  /// **'Choose a landscape image. It must be wider than it is tall.'**
  String get desktopUploadErrorPortrait;

  /// Error when the aspect ratio is not 16:10 or 16:9.
  ///
  /// In en, this message translates to:
  /// **'Choose an image in 16:10 or 16:9. Crop it on your computer, then try again.'**
  String get desktopUploadErrorAspect;

  /// Error when the image is too small.
  ///
  /// In en, this message translates to:
  /// **'Choose an image at least 1920 px wide. This one is {width} px wide.'**
  String desktopUploadErrorTooSmall(int width);

  /// Error when the image cannot be decoded.
  ///
  /// In en, this message translates to:
  /// **'Unable to open this image. Choose another one.'**
  String get desktopUploadErrorUnreadable;

  /// Error when the file is over the size limit.
  ///
  /// In en, this message translates to:
  /// **'This file is too large. Choose an image under 15 MB.'**
  String get desktopUploadErrorTooLarge;

  /// Error when a submission is already pending.
  ///
  /// In en, this message translates to:
  /// **'A desktop version of this wallpaper is already in review.'**
  String get desktopUploadErrorPending;

  /// Error when the wall is not the caller's or not approved.
  ///
  /// In en, this message translates to:
  /// **'You can add a desktop version only to your own approved wallpapers.'**
  String get desktopUploadErrorNotAllowed;

  /// Error when the daily upload limit is reached.
  ///
  /// In en, this message translates to:
  /// **'Daily upload limit reached. Try again tomorrow.'**
  String get desktopUploadErrorLimit;

  /// Generic submit failure.
  ///
  /// In en, this message translates to:
  /// **'Unable to submit. Check your connection and try again.'**
  String get desktopUploadErrorFailed;

  /// iPad button. Saves the wide desktop version to Photos.
  ///
  /// In en, this message translates to:
  /// **'Save desktop version'**
  String get desktopVersionSaveOnTablet;

  /// Error toast when the desktop version cannot be downloaded.
  ///
  /// In en, this message translates to:
  /// **'Unable to get the desktop version. Check your connection and try again.'**
  String get desktopVersionUnavailable;

  /// Title of the Layout settings page and its row in Settings.
  ///
  /// In en, this message translates to:
  /// **'Layout'**
  String get layoutTitle;

  /// Subtitle of the Layout row in Settings.
  ///
  /// In en, this message translates to:
  /// **'Tabs and wallpaper grid'**
  String get layoutRowSubtitle;

  /// Section header above the bottom bar tab list on the Layout page.
  ///
  /// In en, this message translates to:
  /// **'Tabs'**
  String get layoutTabsHeader;

  /// Footnote under the tab list on the Layout page.
  ///
  /// In en, this message translates to:
  /// **'Drag to reorder. At least 3 tabs stay in the bar. Hidden tabs are under More.'**
  String get layoutTabsFootnote;

  /// Subtitle of the Home row on the Layout page. Home cannot be hidden.
  ///
  /// In en, this message translates to:
  /// **'Always in the bar'**
  String get layoutTabAlwaysShown;

  /// Subtitle of a hidden tab row on the Layout page.
  ///
  /// In en, this message translates to:
  /// **'Under More'**
  String get layoutTabUnderMore;

  /// Accessibility label of the switch that shows a tab in the bottom bar.
  ///
  /// In en, this message translates to:
  /// **'Show {tab}'**
  String layoutShowTab(String tab);

  /// Tooltip and accessibility label of the drag handle of a tab row.
  ///
  /// In en, this message translates to:
  /// **'Reorder {tab}'**
  String layoutReorderTab(String tab);

  /// Accessibility action that moves a tab one place up in the bottom bar order.
  ///
  /// In en, this message translates to:
  /// **'Move up'**
  String get layoutMoveUp;

  /// Accessibility action that moves a tab one place down in the bottom bar order.
  ///
  /// In en, this message translates to:
  /// **'Move down'**
  String get layoutMoveDown;

  /// Section header above the grid size choice on the Layout page.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper grid'**
  String get layoutGridHeader;

  /// Grid size with small tiles (3 columns on a phone).
  ///
  /// In en, this message translates to:
  /// **'Compact'**
  String get layoutDensityCompact;

  /// Default grid size (2 columns on a phone).
  ///
  /// In en, this message translates to:
  /// **'Comfortable'**
  String get layoutDensityComfortable;

  /// Grid size with one full-width wallpaper per row on a phone.
  ///
  /// In en, this message translates to:
  /// **'Large'**
  String get layoutDensityLarge;

  /// Footnote under the grid size choice on the Layout page.
  ///
  /// In en, this message translates to:
  /// **'Applies to every wallpaper grid. Pinch the Home feed to change it.'**
  String get layoutGridFootnote;

  /// Button that puts the tabs and grid size back to the defaults.
  ///
  /// In en, this message translates to:
  /// **'Reset layout'**
  String get layoutReset;

  /// Bottom bar entry that opens the hidden tabs.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get navMore;

  /// Row in the More sheet that opens the Layout settings page.
  ///
  /// In en, this message translates to:
  /// **'Edit tabs'**
  String get navMoreEditTabs;

  /// Header of the Layout page section with the one-handed controls switch.
  ///
  /// In en, this message translates to:
  /// **'Controls'**
  String get layoutControlsHeader;

  /// Switch on the Layout page. On, the profile and notifications buttons move from the top bar to the bottom bar.
  ///
  /// In en, this message translates to:
  /// **'One-handed controls'**
  String get layoutOneHanded;

  /// Footnote under the one-handed controls switch.
  ///
  /// In en, this message translates to:
  /// **'Puts your profile and notifications in the bottom bar, in reach of your thumb.'**
  String get layoutOneHandedFootnote;

  /// Label and tooltip of the bottom bar button that opens a sheet with the profile and notifications, and the title of that sheet.
  ///
  /// In en, this message translates to:
  /// **'Profile and notifications'**
  String get navAccount;

  /// Subtitle of the Notifications row in the profile sheet: how many notifications are unread.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 unread} other{{count} unread}}'**
  String navUnreadCount(int count);

  /// Title of the Wrapped yearly recap screen and share card.
  ///
  /// In en, this message translates to:
  /// **'Prism Wrapped {year}'**
  String wrappedTitle(String year);

  /// Headline of the first Wrapped card.
  ///
  /// In en, this message translates to:
  /// **'Your year in walls'**
  String get wrappedIntroHeadline;

  /// Body of the first Wrapped card.
  ///
  /// In en, this message translates to:
  /// **'A few cards about the walls you loved this year.'**
  String get wrappedIntroBody;

  /// Label of the Wrapped card that shows how many walls the user saved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get wrappedSavesLabel;

  /// Body of the saves card. count is the number of saved walls this year.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{You saved 1 wall in {year}.} other{You saved {count} walls in {year}.}}'**
  String wrappedSavesBody(int count, String year);

  /// Label of the Wrapped card that shows the user top colours.
  ///
  /// In en, this message translates to:
  /// **'Your colours'**
  String get wrappedColoursLabel;

  /// Body of the colours card. first, second and third are the top three colour names.
  ///
  /// In en, this message translates to:
  /// **'{first}, {second} and {third} showed up most in your saves.'**
  String wrappedColoursBody(String first, String second, String third);

  /// Label of the Wrapped card that shows the creator the user saved most.
  ///
  /// In en, this message translates to:
  /// **'Your top creator'**
  String get wrappedCreatorLabel;

  /// Body of the top creator card. count is the number of walls saved from that creator.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{You saved 1 wall by {name}.} other{You saved {count} walls by {name}.}}'**
  String wrappedCreatorBody(int count, String name);

  /// Label of the Wrapped card that shows the longest daily check-in run.
  ///
  /// In en, this message translates to:
  /// **'Your longest run'**
  String get wrappedStreakLabel;

  /// Body of the longest run card. count is the number of days in the run.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{You checked in 1 day in a row.} other{You checked in {count} days in a row.}}'**
  String wrappedStreakBody(int count);

  /// Short day count used inside other Wrapped text, such as "3 days".
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 day} other{{count} days}}'**
  String wrappedDays(int count);

  /// Label of the Wrapped card that shows AI walls the user made.
  ///
  /// In en, this message translates to:
  /// **'Made with AI'**
  String get wrappedAiLabel;

  /// Body of the AI card. count is the number of AI walls the user made.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{You made 1 AI wall.} other{You made {count} AI walls.}}'**
  String wrappedAiBody(int count);

  /// Label of the Wrapped card that shows the category the user saved from most.
  ///
  /// In en, this message translates to:
  /// **'Your top category'**
  String get wrappedCategoryLabel;

  /// Body of the top category card. count is the number of walls saved from that category.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{You saved 1 wall from {category}.} other{You saved {count} walls from {category}.}}'**
  String wrappedCategoryBody(int count, String category);

  /// Label of the Wrapped card that shows how many folders the user made.
  ///
  /// In en, this message translates to:
  /// **'Folders'**
  String get wrappedFoldersLabel;

  /// Body of the folders card. count is the number of folders the user made.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{You made 1 folder.} other{You made {count} folders.}}'**
  String wrappedFoldersBody(int count);

  /// Label of the Wrapped card that shows how often the user set or downloaded a wall.
  ///
  /// In en, this message translates to:
  /// **'On your screen'**
  String get wrappedOnScreenLabel;

  /// Body of the on screen card. count is the number of times the wall was set or downloaded.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{You set or downloaded this wall 1 time.} other{You set or downloaded this wall {count} times.}}'**
  String wrappedOnScreenBody(int count);

  /// Label of the Wrapped card that shows weekly challenge entries.
  ///
  /// In en, this message translates to:
  /// **'Weekly challenges'**
  String get wrappedChallengesLabel;

  /// Body of the challenges card. count is the number of weekly challenges entered.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{You entered 1 weekly challenge.} other{You entered {count} weekly challenges.}}'**
  String wrappedChallengesBody(int count);

  /// Label of the Wrapped card that shows tips the user sent.
  ///
  /// In en, this message translates to:
  /// **'Tips'**
  String get wrappedTipsLabel;

  /// Body of the tips card. count is the number of tips sent.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{You sent 1 tip to a creator.} other{You sent {count} tips to creators.}}'**
  String wrappedTipsBody(int count);

  /// Date line that shows when the Wrapped period starts.
  ///
  /// In en, this message translates to:
  /// **'Since {date}'**
  String wrappedSince(String date);

  /// Headline of the Wrapped summary card.
  ///
  /// In en, this message translates to:
  /// **'Your {year} in Prism'**
  String wrappedSummaryHeadline(String year);

  /// Button that shares the Wrapped card.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get wrappedShare;

  /// Accessible label for the share icon on a Wrapped card.
  ///
  /// In en, this message translates to:
  /// **'Share this card'**
  String get wrappedShareCard;

  /// Button that pauses the Wrapped card auto-advance.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get wrappedPause;

  /// Button that resumes the Wrapped card auto-advance.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get wrappedPlay;

  /// Button that closes the Wrapped viewer.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get wrappedClose;

  /// Accessible label for the button that moves to the next Wrapped card.
  ///
  /// In en, this message translates to:
  /// **'Next card'**
  String get wrappedNextCard;

  /// Accessible label for the button that moves to the previous Wrapped card.
  ///
  /// In en, this message translates to:
  /// **'Previous card'**
  String get wrappedPreviousCard;

  /// Accessible label that tells the position of the current Wrapped card. index is the current card, count is the total.
  ///
  /// In en, this message translates to:
  /// **'Card {index} of {count}'**
  String wrappedCardPosition(int index, int count);

  /// Title of the Wrapped entry card on the home screen.
  ///
  /// In en, this message translates to:
  /// **'Your {year} in Prism'**
  String wrappedHomeTitle(String year);

  /// Subtitle of the Wrapped entry card on the home screen.
  ///
  /// In en, this message translates to:
  /// **'Your year in walls is ready.'**
  String get wrappedHomeSubtitle;

  /// Message shown when the account has no Wrapped for the year.
  ///
  /// In en, this message translates to:
  /// **'There is no Wrapped for this account this year.'**
  String get wrappedNotEligible;

  /// Error message shown when Wrapped cannot load.
  ///
  /// In en, this message translates to:
  /// **'Unable to load your Wrapped. Check your connection and try again.'**
  String get wrappedLoadFailed;

  /// Title of the push notification that tells the user Wrapped is ready.
  ///
  /// In en, this message translates to:
  /// **'Your {year} in Prism is here'**
  String notifPushWrappedReadyTitle(String year);

  /// Body of the push notification that tells the user Wrapped is ready.
  ///
  /// In en, this message translates to:
  /// **'See the walls you saved, your colours and your creators.'**
  String get notifPushWrappedReadyBody;

  /// Title of the screen that shows the annual free trial day by day, before the user starts it.
  ///
  /// In en, this message translates to:
  /// **'How your free trial works'**
  String get trialTimelineTitle;

  /// Tooltip and screen reader label of the close button on the free trial timeline.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get trialTimelineClose;

  /// Plan summary at the top of the free trial timeline. {price} is the store's localized yearly price.
  ///
  /// In en, this message translates to:
  /// **'Prism Pro yearly. {days, plural, =1{1 day} other{{days} days}} free, then {price} a year.'**
  String trialTimelinePlanSummary(int days, String price);

  /// Label of the first free trial timeline step. The date follows it.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get trialTimelineToday;

  /// First free trial timeline step.
  ///
  /// In en, this message translates to:
  /// **'You get full access to Prism Pro. You pay nothing today.'**
  String get trialTimelineTodayBody;

  /// Label of a later free trial timeline step, counted from today. The date follows it.
  ///
  /// In en, this message translates to:
  /// **'Day {day}'**
  String trialTimelineDay(int day);

  /// Free trial timeline step when the reminder switch is on.
  ///
  /// In en, this message translates to:
  /// **'We remind you that your trial ends soon.'**
  String get trialTimelineReminderBody;

  /// Free trial timeline step when the reminder switch is off.
  ///
  /// In en, this message translates to:
  /// **'No reminder. You turned it off below.'**
  String get trialTimelineNoReminderBody;

  /// Last free trial timeline step, the day the trial ends. {price} is the store's localized yearly price.
  ///
  /// In en, this message translates to:
  /// **'You pay {price}, unless you cancel at least 24 hours before.'**
  String trialTimelineChargeBody(String price);

  /// Switch on the free trial timeline. On by default.
  ///
  /// In en, this message translates to:
  /// **'Remind me 2 days before the trial ends'**
  String get trialTimelineRemindToggle;

  /// Subscription terms on the free trial timeline. {store} is App Store or Google Play and is not translated.
  ///
  /// In en, this message translates to:
  /// **'After the trial, Prism Pro yearly renews at {price} a year until you cancel. {store} charges your account. To avoid a charge, cancel at least 24 hours before the trial or a renewal ends.'**
  String trialTimelineRenewalTerms(String price, String store);

  /// Link that opens the store's subscription settings. {store} is App Store or Google Play and is not translated.
  ///
  /// In en, this message translates to:
  /// **'Cancel any time in {store} settings'**
  String trialTimelineCancelLink(String store);

  /// Action that opens every Prism Pro plan instead of the free trial.
  ///
  /// In en, this message translates to:
  /// **'See all plans'**
  String get trialTimelineSeeAllPlans;

  /// Main action on the free trial timeline. It starts the store purchase.
  ///
  /// In en, this message translates to:
  /// **'Start {days}-day free trial'**
  String trialTimelineStart(int days);

  /// Error toast when the store purchase for the free trial fails.
  ///
  /// In en, this message translates to:
  /// **'Could not start the free trial. Try again.'**
  String get trialTimelineStartFailed;

  /// Title of the reminder notification 2 days before the free trial ends. {date} is a localized date.
  ///
  /// In en, this message translates to:
  /// **'Your free trial ends on {date}'**
  String trialReminderTitle(String date);

  /// Body of the free trial reminder notification. {store} is App Store or Google Play and is not translated.
  ///
  /// In en, this message translates to:
  /// **'After that, you pay for Prism Pro yearly. To avoid the charge, cancel in {store} settings at least 24 hours before.'**
  String trialReminderBody(String store);

  /// Android notification channel name for subscription reminders.
  ///
  /// In en, this message translates to:
  /// **'Subscription'**
  String get notifChannelSubscription;

  /// Android notification channel description for subscription reminders.
  ///
  /// In en, this message translates to:
  /// **'A reminder before your free trial ends'**
  String get notifChannelSubscriptionDescription;

  /// Premium screen status while the user is in the free trial. {date} is a localized date.
  ///
  /// In en, this message translates to:
  /// **'Trial, ends {date}'**
  String premiumTrialEnds(String date);

  /// Premium screen note during a free trial that the user cancelled.
  ///
  /// In en, this message translates to:
  /// **'Auto-renew is off. You will not be charged when the trial ends.'**
  String get premiumTrialAutoRenewOff;

  /// Title of the Editors' Choice page and its Home entry point.
  ///
  /// In en, this message translates to:
  /// **'Editors\' Choice'**
  String get editorsChoiceTitle;

  /// Subtitle of the Editors' Choice row on Home.
  ///
  /// In en, this message translates to:
  /// **'Wallpapers our editors love.'**
  String get editorsChoiceRowBody;

  /// Empty state title when there are no Editors' Choice picks.
  ///
  /// In en, this message translates to:
  /// **'No picks yet'**
  String get editorsChoiceEmptyTitle;

  /// Empty state body shown under the title when there are no picks.
  ///
  /// In en, this message translates to:
  /// **'Check back soon for new picks.'**
  String get editorsChoiceEmptyBody;

  /// Error title when the Editors' Choice list fails to load.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load Editors\' Choice'**
  String get editorsChoiceLoadError;

  /// Accessibility label on a wallpaper that is an Editors' Choice pick.
  ///
  /// In en, this message translates to:
  /// **'Picked for Editors\' Choice'**
  String get editorsChoiceLabelSemantics;

  /// Button label that adds a wallpaper to Editors' Choice.
  ///
  /// In en, this message translates to:
  /// **'Add to Editors\' Choice'**
  String get editorsChoicePick;

  /// Button label that removes a wallpaper from Editors' Choice.
  ///
  /// In en, this message translates to:
  /// **'Remove from Editors\' Choice'**
  String get editorsChoiceUnpick;

  /// Snackbar shown after a wallpaper is added to Editors' Choice.
  ///
  /// In en, this message translates to:
  /// **'Added to Editors\' Choice'**
  String get editorsChoicePicked;

  /// Snackbar shown after a wallpaper is removed from Editors' Choice.
  ///
  /// In en, this message translates to:
  /// **'Removed from Editors\' Choice'**
  String get editorsChoiceUnpicked;

  /// Explanation shown when a wallpaper cannot be picked for Editors' Choice.
  ///
  /// In en, this message translates to:
  /// **'Only approved free wallpapers with a ready original can be picks.'**
  String get editorsChoiceNotEligible;

  /// Admin button that approves a wallpaper and picks it for Editors' Choice.
  ///
  /// In en, this message translates to:
  /// **'Approve and pick'**
  String get adminApproveAndPick;

  /// Admin message after approval when the original is not ready to pick yet.
  ///
  /// In en, this message translates to:
  /// **'Approved. Add it to Editors\' Choice from its page once its original is ready.'**
  String get adminApprovedPickLater;

  /// Credit line naming the creator. {name} is the creator's display name.
  ///
  /// In en, this message translates to:
  /// **'By {name}'**
  String wallCreditBy(String name);

  /// Credit line for a photo. {name} is the photographer's name.
  ///
  /// In en, this message translates to:
  /// **'Photo by {name}'**
  String wallCreditPhotoBy(String name);

  /// Credit line for a wallpaper made by Hash Studios.
  ///
  /// In en, this message translates to:
  /// **'By Hash Studios'**
  String get wallCreditByHashStudios;

  /// Credit line for a wallpaper that is exclusive to Prism.
  ///
  /// In en, this message translates to:
  /// **'Prism exclusive'**
  String get wallCreditPrismExclusive;

  /// Credit line for a wallpaper sourced from Pexels.
  ///
  /// In en, this message translates to:
  /// **'From Pexels'**
  String get wallCreditOnPexels;

  /// Credit line for a wallpaper sourced from Wallhaven.
  ///
  /// In en, this message translates to:
  /// **'From Wallhaven'**
  String get wallCreditOnWallhaven;

  /// Accessibility hint for a credit that opens a creator profile.
  ///
  /// In en, this message translates to:
  /// **'Opens the profile'**
  String get wallCreditOpenProfileHint;

  /// Accessibility hint for a credit that opens the source site.
  ///
  /// In en, this message translates to:
  /// **'Opens in your browser'**
  String get wallCreditOpenSourceHint;

  /// Short badge text shown on a Prism Pro member's profile.
  ///
  /// In en, this message translates to:
  /// **'Pro'**
  String get profileProBadge;

  /// Accessibility label for the Pro badge on a profile.
  ///
  /// In en, this message translates to:
  /// **'Prism Pro member'**
  String get profileProBadgeSemantics;

  /// Settings toggle title that shows or hides the Pro badge on the user's profile.
  ///
  /// In en, this message translates to:
  /// **'Show Pro badge on my profile'**
  String get settingsShowProBadgeTitle;

  /// Settings toggle description for the Pro badge.
  ///
  /// In en, this message translates to:
  /// **'People who visit your profile see a Pro badge.'**
  String get settingsShowProBadgeBody;

  /// Push notification title when a wallpaper becomes an Editors' Choice pick.
  ///
  /// In en, this message translates to:
  /// **'Your wallpaper is an Editors\' Choice'**
  String get notifPushEditorsChoiceTitle;

  /// Push notification body for an Editors' Choice pick. {wallTitle} is the wallpaper title.
  ///
  /// In en, this message translates to:
  /// **'Our editors picked {wallTitle}. Everyone can find it on Home.'**
  String notifPushEditorsChoiceBody(String wallTitle);

  /// Push notification body for an Editors' Choice pick when the wallpaper has no title.
  ///
  /// In en, this message translates to:
  /// **'Our editors picked your wallpaper. Everyone can find it on Home.'**
  String get notifPushEditorsChoiceBodyUntitled;

  /// Content type word in the report prompt for a wall comment, lower case as in the sentence
  ///
  /// In en, this message translates to:
  /// **'comment'**
  String get coreContentReportComment;

  /// Prompt at the top of the report sheet for a public folder.
  ///
  /// In en, this message translates to:
  /// **'Why are you reporting this folder?'**
  String get coreContentReportWhyFolder;

  /// Wall detail action bar: tooltip of the button that opens the comments sheet
  ///
  /// In en, this message translates to:
  /// **'Comments'**
  String get commentsAction;

  /// Screen reader label for the comment count beside the comments button
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No comments} =1{1 comment} other{{count} comments}}'**
  String commentsCountLabel(int count);

  /// Title of the comments sheet on a wall
  ///
  /// In en, this message translates to:
  /// **'Comments'**
  String get commentsTitle;

  /// Comments sheet empty state title
  ///
  /// In en, this message translates to:
  /// **'No comments yet'**
  String get commentsEmptyTitle;

  /// Comments sheet empty state body
  ///
  /// In en, this message translates to:
  /// **'Tell the creator what you like about this wall.'**
  String get commentsEmptyBody;

  /// Comments sheet error when the first page does not load
  ///
  /// In en, this message translates to:
  /// **'Unable to load comments. Check your connection and try again.'**
  String get commentsLoadFailed;

  /// Button that reloads the comments after an error
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get commentsRetry;

  /// Placeholder of the comment text field
  ///
  /// In en, this message translates to:
  /// **'Add a comment'**
  String get commentComposerHint;

  /// Button that posts the comment
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get commentSend;

  /// Shown under the comment field near the 500 character limit
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 character left} other{{count} characters left}}'**
  String commentCharactersLeft(int count);

  /// Shown under the comment field when the text is over the 500 character limit
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 character too many} other{{count} characters too many}}'**
  String commentCharactersOver(int count);

  /// Button in place of the comment field for signed-out users and guests
  ///
  /// In en, this message translates to:
  /// **'Sign in to comment'**
  String get commentSignInToComment;

  /// Small label beside the name when the wall's creator wrote the comment
  ///
  /// In en, this message translates to:
  /// **'Creator'**
  String get commentCreatorLabel;

  /// Name shown when a comment author has no name
  ///
  /// In en, this message translates to:
  /// **'Prism user'**
  String get commentAuthorFallback;

  /// Screen reader hint for the long press on a comment. Lower case: the system adds 'Double tap and hold to'
  ///
  /// In en, this message translates to:
  /// **'show comment options'**
  String get commentOptionsHint;

  /// Comment long-press menu item
  ///
  /// In en, this message translates to:
  /// **'Report comment'**
  String get commentReport;

  /// Comment long-press menu item that blocks the comment author
  ///
  /// In en, this message translates to:
  /// **'Block {name}'**
  String commentBlockUser(String name);

  /// Comment long-press menu item, and the confirm button
  ///
  /// In en, this message translates to:
  /// **'Delete comment'**
  String get commentDelete;

  /// Title of the delete comment confirmation
  ///
  /// In en, this message translates to:
  /// **'Delete this comment?'**
  String get commentDeleteConfirmTitle;

  /// Body of the delete comment confirmation
  ///
  /// In en, this message translates to:
  /// **'It is removed for everyone. You can\'t undo this.'**
  String get commentDeleteConfirmBody;

  /// Toast after a comment is deleted
  ///
  /// In en, this message translates to:
  /// **'Comment deleted'**
  String get commentDeleted;

  /// Toast when deleting a comment fails
  ///
  /// In en, this message translates to:
  /// **'Unable to delete the comment. Try again.'**
  String get commentDeleteFailed;

  /// Error when posting a comment fails for a network or unknown reason
  ///
  /// In en, this message translates to:
  /// **'Unable to post your comment. Check your connection and try again.'**
  String get commentPostFailed;

  /// Refusal: the comments kill switch is off
  ///
  /// In en, this message translates to:
  /// **'Comments are paused right now. Try again later.'**
  String get commentErrorDisabled;

  /// Refusal: guest or unverified account
  ///
  /// In en, this message translates to:
  /// **'Sign in with a verified account to comment.'**
  String get commentErrorGuest;

  /// Refusal: the account is younger than 24 hours
  ///
  /// In en, this message translates to:
  /// **'You can comment 24 hours after you join Prism.'**
  String get commentErrorTooNew;

  /// Refusal: the wall is not approved or is gone
  ///
  /// In en, this message translates to:
  /// **'This wall isn\'t open for comments right now.'**
  String get commentErrorWallUnavailable;

  /// Refusal: the comment is empty
  ///
  /// In en, this message translates to:
  /// **'Write a comment before you send it.'**
  String get commentErrorEmpty;

  /// Refusal: the comment is longer than 500 characters
  ///
  /// In en, this message translates to:
  /// **'Use 500 characters or fewer.'**
  String get commentErrorTooLong;

  /// Refusal: the comment has control or invisible characters
  ///
  /// In en, this message translates to:
  /// **'Remove the hidden or special characters, then send again.'**
  String get commentErrorHiddenCharacters;

  /// Refusal: the word filter matched. Keep it polite
  ///
  /// In en, this message translates to:
  /// **'Reword your comment to keep it friendly, then send again.'**
  String get commentErrorBlockedWord;

  /// Refusal: the author and the creator have blocked each other in some direction. Do not say who blocked whom
  ///
  /// In en, this message translates to:
  /// **'You can\'t comment on this wall.'**
  String get commentErrorBlocked;

  /// Refusal: less than 10 seconds since the last comment
  ///
  /// In en, this message translates to:
  /// **'Wait a few seconds before your next comment.'**
  String get commentErrorTooFast;

  /// Refusal: daily comment limit reached
  ///
  /// In en, this message translates to:
  /// **'You can post 50 comments a day. Try again tomorrow.'**
  String get commentErrorDailyLimit;

  /// Push and inbox title when someone comments on the user's wall
  ///
  /// In en, this message translates to:
  /// **'{name} commented on {wallTitle}'**
  String notifPushWallCommentedTitle(String name, String wallTitle);

  /// Push and inbox title when someone comments on the user's wall that has no title
  ///
  /// In en, this message translates to:
  /// **'{name} commented on your wall'**
  String notifPushWallCommentedTitleUntitled(String name);

  /// Admin review: tag on a reported comment card
  ///
  /// In en, this message translates to:
  /// **'Comment report'**
  String get adminCommentReport;

  /// Admin review: dismisses the report and shows the comment again
  ///
  /// In en, this message translates to:
  /// **'Keep comment'**
  String get adminKeepComment;

  /// Admin review: toast after Keep comment
  ///
  /// In en, this message translates to:
  /// **'Report dismissed. The comment is visible.'**
  String get adminCommentKept;

  /// Admin review: toast after the comment is deleted
  ///
  /// In en, this message translates to:
  /// **'Comment removed'**
  String get adminCommentRemoved;

  /// Admin review: the reported comment no longer exists
  ///
  /// In en, this message translates to:
  /// **'This comment is already gone.'**
  String get adminCommentGone;

  /// Admin review: content type label for comment reports
  ///
  /// In en, this message translates to:
  /// **'Comment'**
  String get adminContentTypeComment;

  /// Button on the iOS Set screen. Opens the sheet that saves the wall as a Live Photo.
  ///
  /// In en, this message translates to:
  /// **'Live Photo'**
  String get livePhotoAction;

  /// Tooltip and screen reader hint for the Live Photo button on the iOS Set screen.
  ///
  /// In en, this message translates to:
  /// **'Save as a Live Photo'**
  String get livePhotoActionTooltip;

  /// Title of the sheet that saves the wall as a Live Photo with motion (iOS).
  ///
  /// In en, this message translates to:
  /// **'Live Photo'**
  String get livePhotoTitle;

  /// Text under the Live Photo sheet title. Photos is the iOS app name.
  ///
  /// In en, this message translates to:
  /// **'Pick how the wall moves. Prism saves a 3-second Live Photo to Photos, ready for your Lock Screen.'**
  String get livePhotoBody;

  /// Screen reader label for the group of motion style chips.
  ///
  /// In en, this message translates to:
  /// **'Motion style'**
  String get livePhotoStyleGroup;

  /// Screen reader label for the moving preview of the wall. {style} is a style name such as Drift.
  ///
  /// In en, this message translates to:
  /// **'Preview: {style}'**
  String livePhotoPreview(String style);

  /// Screen reader label for a style chip that needs Prism Pro or a coin unlock. {style} is the style name.
  ///
  /// In en, this message translates to:
  /// **'{style}, Pro style'**
  String livePhotoStyleLocked(String style);

  /// Primary button. Renders the clip and saves it to Photos as a Live Photo.
  ///
  /// In en, this message translates to:
  /// **'Save Live Photo'**
  String get livePhotoSave;

  /// Status while the frames render.
  ///
  /// In en, this message translates to:
  /// **'Making your Live Photo'**
  String get livePhotoRendering;

  /// Progress under the bar. {percent} is a formatted percentage such as 40%.
  ///
  /// In en, this message translates to:
  /// **'{percent} done'**
  String livePhotoProgress(String percent);

  /// Status after the frames render, while iOS saves the Live Photo.
  ///
  /// In en, this message translates to:
  /// **'Saving to Photos'**
  String get livePhotoSaving;

  /// Status after the user taps Cancel, until the render stops.
  ///
  /// In en, this message translates to:
  /// **'Stopping'**
  String get livePhotoCancelling;

  /// Title when the user refused Photos access.
  ///
  /// In en, this message translates to:
  /// **'Prism can\'t add to Photos'**
  String get livePhotoRefusedTitle;

  /// Body when the user refused Photos access. Settings, Photos and Add Photos Only are iOS labels: use the iOS words of this language.
  ///
  /// In en, this message translates to:
  /// **'To save a Live Photo, allow Prism to add photos. In Settings, tap Photos, then Add Photos Only.'**
  String get livePhotoRefusedBody;

  /// Body when a device policy blocks Photos access.
  ///
  /// In en, this message translates to:
  /// **'Photos access is blocked on this iPhone, for example by Screen Time. Check Settings, or ask the person who manages this iPhone.'**
  String get livePhotoRestrictedBody;

  /// Secondary button that closes the Photos access message.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get livePhotoNotNow;

  /// Title when the export failed.
  ///
  /// In en, this message translates to:
  /// **'Unable to make the Live Photo'**
  String get livePhotoFailedTitle;

  /// Error when the wall image could not be downloaded or read.
  ///
  /// In en, this message translates to:
  /// **'Unable to load this wall. Check your connection and try again.'**
  String get livePhotoFailedSource;

  /// Error when the render hit its time limit.
  ///
  /// In en, this message translates to:
  /// **'This took too long. Try again, or pick another style.'**
  String get livePhotoFailedTimeout;

  /// Error when iOS refused the save or saved it without motion.
  ///
  /// In en, this message translates to:
  /// **'Photos did not save the Live Photo. Try again.'**
  String get livePhotoFailedSave;

  /// Error for any other render or encode failure.
  ///
  /// In en, this message translates to:
  /// **'Unable to render the Live Photo. Try again.'**
  String get livePhotoFailedGeneric;

  /// Button that goes back to the style picker after an error.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get livePhotoTryAgain;

  /// Title of the guide sheet after the Live Photo is saved.
  ///
  /// In en, this message translates to:
  /// **'Set it as your Lock Screen'**
  String get livePhotoGuideTitle;

  /// Text under the guide title. Followed by numbered steps.
  ///
  /// In en, this message translates to:
  /// **'Your Live Photo is in Photos. iOS does not let apps change your wallpaper, so finish there:'**
  String get livePhotoGuideBody;

  /// Guide step 1. LIVE is the badge iOS shows on Live Photos: use the badge text iOS shows in this language.
  ///
  /// In en, this message translates to:
  /// **'Open Photos. The new photo has a LIVE badge.'**
  String get livePhotoGuideStep1;

  /// Guide step 2. Share and Use as Wallpaper are iOS menu labels: use the iOS words of this language.
  ///
  /// In en, this message translates to:
  /// **'Tap Share, then Use as Wallpaper.'**
  String get livePhotoGuideStep2;

  /// Guide step 3. Live Photo and Add are iOS labels in the wallpaper editor.
  ///
  /// In en, this message translates to:
  /// **'Make sure the Live Photo button at the bottom is on, then tap Add.'**
  String get livePhotoGuideStep3;

  /// Heading above the honest notes in the guide.
  ///
  /// In en, this message translates to:
  /// **'Good to know'**
  String get livePhotoGuideNotesTitle;

  /// Guide note about where motion plays.
  ///
  /// In en, this message translates to:
  /// **'Motion plays on the Lock Screen when you wake your iPhone. The Home Screen shows the still photo.'**
  String get livePhotoGuideNoteWake;

  /// Guide note. Low Power Mode is the iOS setting name.
  ///
  /// In en, this message translates to:
  /// **'Low Power Mode turns off Lock Screen motion.'**
  String get livePhotoGuideNoteLowPower;

  /// Guide note. Motion not available is the message iOS shows: use the iOS words of this language.
  ///
  /// In en, this message translates to:
  /// **'If iOS says Motion not available, use it as a still wallpaper or try another style.'**
  String get livePhotoGuideNoteNotAvailable;

  /// Guide note about the minimum iOS version.
  ///
  /// In en, this message translates to:
  /// **'Lock Screen motion needs iOS 17 or later.'**
  String get livePhotoGuideNoteVersion;

  /// Crop preset chip for a watch screen. Not shown in the editor.
  ///
  /// In en, this message translates to:
  /// **'Watch'**
  String get watchSetCropPreset;

  /// Row on the wallpaper detail screen. Opens the watch set sheet.
  ///
  /// In en, this message translates to:
  /// **'Watch set'**
  String get watchSetRowTitle;

  /// Subtitle of the Watch set row when the wall has no desktop version.
  ///
  /// In en, this message translates to:
  /// **'Phone and watch, one save'**
  String get watchSetRowSubtitle;

  /// Subtitle of the Watch set row when the wall has a desktop version.
  ///
  /// In en, this message translates to:
  /// **'Phone, watch and desktop, one save'**
  String get watchSetRowSubtitleDesktop;

  /// Title of the watch set sheet.
  ///
  /// In en, this message translates to:
  /// **'Watch set'**
  String get watchSetSheetTitle;

  /// Body of the watch set sheet when the wall has no desktop version.
  ///
  /// In en, this message translates to:
  /// **'Save this wall for your phone and a crop that fits your watch.'**
  String get watchSetSheetMessage;

  /// Body of the watch set sheet when the wall has a desktop version.
  ///
  /// In en, this message translates to:
  /// **'Save this wall for your phone, a crop that fits your watch, and the desktop version.'**
  String get watchSetSheetMessageDesktop;

  /// Label under the phone preview in the watch set sheet.
  ///
  /// In en, this message translates to:
  /// **'Phone'**
  String get watchSetItemPhone;

  /// Label under the watch preview in the watch set sheet.
  ///
  /// In en, this message translates to:
  /// **'Watch'**
  String get watchSetItemWatch;

  /// Label under the desktop preview in the watch set sheet.
  ///
  /// In en, this message translates to:
  /// **'Desktop'**
  String get watchSetItemDesktop;

  /// Size line under the phone preview when the pixel size is not known.
  ///
  /// In en, this message translates to:
  /// **'Full size'**
  String get watchSetItemFullSize;

  /// Screen reader label of the phone preview.
  ///
  /// In en, this message translates to:
  /// **'Phone wallpaper preview'**
  String get watchSetPhonePreviewSemantic;

  /// Screen reader label of the watch preview. {watch} is the watch type.
  ///
  /// In en, this message translates to:
  /// **'Watch image preview for {watch}'**
  String watchSetWatchPreviewSemantic(String watch);

  /// Screen reader label of the desktop preview.
  ///
  /// In en, this message translates to:
  /// **'Desktop version preview'**
  String get watchSetDesktopPreviewSemantic;

  /// Label of the button that saves the whole watch set. The price is added after it.
  ///
  /// In en, this message translates to:
  /// **'Save set'**
  String get watchSetSave;

  /// Button in the watch set sheet. Opens the crop screen.
  ///
  /// In en, this message translates to:
  /// **'Adjust watch crop'**
  String get watchSetAdjustCrop;

  /// Subtitle of the row that shows the picked watch in the watch set sheet. Tapping the row opens the watch list.
  ///
  /// In en, this message translates to:
  /// **'Change watch'**
  String get watchSetChangeWatch;

  /// Button in the watch set sheet. Opens the watch face guide.
  ///
  /// In en, this message translates to:
  /// **'How to use it on your watch'**
  String get watchSetHowTo;

  /// Toast after the watch set is saved.
  ///
  /// In en, this message translates to:
  /// **'Watch set saved'**
  String get watchSetSaved;

  /// Toast when the desktop version of a set did not save.
  ///
  /// In en, this message translates to:
  /// **'Phone and watch images saved. The desktop version did not save. Try again in a few minutes.'**
  String get watchSetDesktopNotSaved;

  /// Shown in the watch set sheet when the preview image does not load.
  ///
  /// In en, this message translates to:
  /// **'Could not load the wall. Check your connection and try again.'**
  String get watchSetPreviewFailed;

  /// Title of the watch type list.
  ///
  /// In en, this message translates to:
  /// **'Which watch do you have?'**
  String get watchSetPickerTitle;

  /// Body of the watch type list.
  ///
  /// In en, this message translates to:
  /// **'Prism saves the watch image at your screen size. You can change it later.'**
  String get watchSetPickerMessage;

  /// Section header in the watch type list.
  ///
  /// In en, this message translates to:
  /// **'Apple Watch'**
  String get watchSetPlatformApple;

  /// Section header in the watch type list.
  ///
  /// In en, this message translates to:
  /// **'Wear OS'**
  String get watchSetPlatformWearOs;

  /// Hint under the Apple Watch list.
  ///
  /// In en, this message translates to:
  /// **'To find your model, open the Watch app on your iPhone, then tap General, then About.'**
  String get watchSetPickerHintApple;

  /// Hint under the Wear OS list.
  ///
  /// In en, this message translates to:
  /// **'To find your model, open Settings on your watch, then tap System, then About.'**
  String get watchSetPickerHintWearOs;

  /// Apple Watch model group and case size. Keep the model names in English.
  ///
  /// In en, this message translates to:
  /// **'Series 4 to 6 and SE, 40 mm'**
  String get watchFormatApple40;

  /// Apple Watch model group and case size. Keep the model names in English.
  ///
  /// In en, this message translates to:
  /// **'Series 4 to 6 and SE, 44 mm'**
  String get watchFormatApple44;

  /// Apple Watch model group and case size. Keep the model names in English.
  ///
  /// In en, this message translates to:
  /// **'Series 7 to 9, 41 mm'**
  String get watchFormatApple41;

  /// Apple Watch model group and case size. Keep the model names in English.
  ///
  /// In en, this message translates to:
  /// **'Series 7 to 9, 45 mm'**
  String get watchFormatApple45;

  /// Apple Watch model group and case size. Keep the model names in English.
  ///
  /// In en, this message translates to:
  /// **'Series 10 to 12, 42 mm'**
  String get watchFormatApple42;

  /// Apple Watch model group and case size. Keep the model names in English.
  ///
  /// In en, this message translates to:
  /// **'Series 10 to 12, 46 mm'**
  String get watchFormatApple46;

  /// Apple Watch model group. Keep the model names in English.
  ///
  /// In en, this message translates to:
  /// **'Ultra and Ultra 2'**
  String get watchFormatAppleUltra;

  /// Apple Watch model group. Keep the model names in English.
  ///
  /// In en, this message translates to:
  /// **'Ultra 3 and Ultra 4'**
  String get watchFormatAppleUltra3;

  /// Wear OS watch group. Keep the model name in English.
  ///
  /// In en, this message translates to:
  /// **'Pixel Watch'**
  String get watchFormatPixelWatch;

  /// Wear OS watch group and case size. Keep the model names in English.
  ///
  /// In en, this message translates to:
  /// **'Galaxy Watch, 40 mm or Classic'**
  String get watchFormatGalaxySmall;

  /// Wear OS watch group and case size. Keep the model names in English.
  ///
  /// In en, this message translates to:
  /// **'Galaxy Watch, 44 mm or Ultra'**
  String get watchFormatGalaxyLarge;

  /// Title of the watch crop screen.
  ///
  /// In en, this message translates to:
  /// **'Watch crop'**
  String get watchCropTitle;

  /// Hint under the watch crop frame.
  ///
  /// In en, this message translates to:
  /// **'Drag to move the frame. Pinch or drag a corner to resize it.'**
  String get watchCropHint;

  /// Header action on the watch crop screen. Goes back to the first crop.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get watchCropReset;

  /// Button on the watch crop screen. Keeps the crop and goes back.
  ///
  /// In en, this message translates to:
  /// **'Use this crop'**
  String get watchCropDone;

  /// Title of the watch face guide.
  ///
  /// In en, this message translates to:
  /// **'Put it on your watch'**
  String get watchGuideTitle;

  /// Body of the watch face guide on iPhone.
  ///
  /// In en, this message translates to:
  /// **'The set is in Photos, in Recents. Make a Photos watch face from the watch image.'**
  String get watchGuideBodyIos;

  /// Body of the watch face guide on Android.
  ///
  /// In en, this message translates to:
  /// **'The set is in Gallery, in Pictures, Prism, Downloads. Add the watch image to a photo watch face.'**
  String get watchGuideBodyAndroid;

  /// Button in the watch face guide on iPhone. Opens the share sheet with the watch image.
  ///
  /// In en, this message translates to:
  /// **'Share watch image'**
  String get watchGuideShare;

  /// Step 1 of the iPhone watch face guide.
  ///
  /// In en, this message translates to:
  /// **'Open Photos and tap the watch image.'**
  String get watchGuideIosStep1;

  /// Step 2 of the iPhone watch face guide. Use the iOS label for Create Watch Face.
  ///
  /// In en, this message translates to:
  /// **'Tap Share, swipe up, then tap Create Watch Face.'**
  String get watchGuideIosStep2;

  /// Step 3 of the iPhone watch face guide. Use the iOS labels.
  ///
  /// In en, this message translates to:
  /// **'Tap Photos Watch Face, then tap Add.'**
  String get watchGuideIosStep3;

  /// Other way to make the face on iPhone.
  ///
  /// In en, this message translates to:
  /// **'You can also open the Watch app on your iPhone. Tap Face Gallery, tap Photos, then tap Choose Photos.'**
  String get watchGuideIosAlternative;

  /// Heading in the Android watch face guide.
  ///
  /// In en, this message translates to:
  /// **'Pixel Watch'**
  String get watchGuidePixelTitle;

  /// Step 1 for Pixel Watch. Use the app's labels.
  ///
  /// In en, this message translates to:
  /// **'Open the Pixel Watch app. Tap Watch faces, then tap Add new.'**
  String get watchGuidePixelStep1;

  /// Step 2 for Pixel Watch.
  ///
  /// In en, this message translates to:
  /// **'Tap Photos, then pick the watch image in Google Photos.'**
  String get watchGuidePixelStep2;

  /// Step 3 for Pixel Watch.
  ///
  /// In en, this message translates to:
  /// **'Tap Add, then tap Save.'**
  String get watchGuidePixelStep3;

  /// Heading in the Android watch face guide.
  ///
  /// In en, this message translates to:
  /// **'Galaxy Watch'**
  String get watchGuideGalaxyTitle;

  /// Step 1 for Galaxy Watch. Use the app's labels.
  ///
  /// In en, this message translates to:
  /// **'Open the Galaxy Wearable app and tap Watch faces.'**
  String get watchGuideGalaxyStep1;

  /// Step 2 for Galaxy Watch. Keep My Photo+ as it is.
  ///
  /// In en, this message translates to:
  /// **'Tap My Photo+, then tap Customize.'**
  String get watchGuideGalaxyStep2;

  /// Step 3 for Galaxy Watch.
  ///
  /// In en, this message translates to:
  /// **'Pick the watch image from Gallery, then tap Save.'**
  String get watchGuideGalaxyStep3;

  /// Heading above the honest notes in the watch face guide.
  ///
  /// In en, this message translates to:
  /// **'What Prism can\'t do'**
  String get watchGuideNotesTitle;

  /// Note in the watch face guide.
  ///
  /// In en, this message translates to:
  /// **'Prism can\'t put the image on your watch. Your watch app does that.'**
  String get watchGuideNoteNoTransfer;

  /// Note in the iPhone watch face guide.
  ///
  /// In en, this message translates to:
  /// **'Create Watch Face is only in the Photos app. Prism can\'t add it to its own share sheet.'**
  String get watchGuideNoteShareSheet;

  /// Note in the iPhone watch face guide.
  ///
  /// In en, this message translates to:
  /// **'Prism saves to Recents, not to a Prism album. An album needs full access to your photos, and Prism only asks to add photos.'**
  String get watchGuideNoteAlbum;

  /// Note in the watch face guide.
  ///
  /// In en, this message translates to:
  /// **'Each watch face has its own clock and layout, so it can cover part of the image.'**
  String get watchGuideNoteLayout;

  /// Note in the Android watch face guide.
  ///
  /// In en, this message translates to:
  /// **'Pixel Watch reads Google Photos. If the image doesn\'t show, back it up to Google Photos first.'**
  String get watchGuideNoteGooglePhotos;

  /// Tooltip of the camera roll button in the search bar, and title of the photo search privacy sheet.
  ///
  /// In en, this message translates to:
  /// **'Search by photo'**
  String get searchByPhoto;

  /// Shown once before a signed-in user's first photo search.
  ///
  /// In en, this message translates to:
  /// **'Prism reads the photo\'s colours on your phone. To find what\'s in the photo, a small copy goes to Google Cloud Vision. It isn\'t stored.'**
  String get searchPhotoPrivacy;

  /// Button on the photo search privacy sheet. Opens the camera roll.
  ///
  /// In en, this message translates to:
  /// **'Choose photo'**
  String get searchPhotoChoose;

  /// Screen reader label of the small photo thumbnail above photo search results.
  ///
  /// In en, this message translates to:
  /// **'Your photo'**
  String get searchPhotoChipLabel;

  /// Button next to the photo thumbnail. Ends the photo search.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get searchPhotoClear;

  /// Tooltip and screen reader label of the Clear button next to the photo thumbnail.
  ///
  /// In en, this message translates to:
  /// **'Clear photo'**
  String get searchPhotoClearTooltip;

  /// Line above photo search results. labels is a comma-separated list of words that describe the photo, in English.
  ///
  /// In en, this message translates to:
  /// **'Matches for {labels}'**
  String searchPhotoMatchesFor(String labels);

  /// Line above photo search results when the photo has no labels.
  ///
  /// In en, this message translates to:
  /// **'Matches by colour'**
  String get searchPhotoColourMatches;

  /// Screen reader label of the colour dots next to the photo thumbnail.
  ///
  /// In en, this message translates to:
  /// **'Main colours: {colours}'**
  String searchPhotoMainColours(String colours);

  /// Note under the photo thumbnail after the photo was sent for labels.
  ///
  /// In en, this message translates to:
  /// **'A small copy went to Google Cloud Vision to find what\'s in it. It isn\'t stored.'**
  String get searchPhotoSentNote;

  /// Note under the photo thumbnail for a guest. A guest's photo never leaves the phone.
  ///
  /// In en, this message translates to:
  /// **'Colour matches only. Sign in to match what\'s in the photo too.'**
  String get searchPhotoGuestNote;

  /// Note under the photo thumbnail when the daily photo search limit is reached.
  ///
  /// In en, this message translates to:
  /// **'You\'ve used today\'s {count} photo searches. Matching by colour until tomorrow.'**
  String searchPhotoCappedNote(int count);

  /// Note under the photo thumbnail when the labels call failed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read what\'s in the photo. Matching by colour only.'**
  String get searchPhotoUnavailableNote;

  /// Empty state title for a photo search.
  ///
  /// In en, this message translates to:
  /// **'No walls match this photo'**
  String get searchPhotoNoMatches;

  /// Empty state body for a photo search.
  ///
  /// In en, this message translates to:
  /// **'Try a photo with bolder colours.'**
  String get searchPhotoNoMatchesBody;

  /// Empty state button for a photo search. Opens the camera roll.
  ///
  /// In en, this message translates to:
  /// **'Choose another photo'**
  String get searchPhotoChooseAnother;

  /// Toast when the picked photo cannot be decoded.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open that photo. Try another one.'**
  String get searchPhotoCouldNotOpen;

  /// Section header for extra wallpaper results in search.
  ///
  /// In en, this message translates to:
  /// **'More wallpapers'**
  String get searchMoreWallpapers;

  /// Calendar widget text in the wallpaper phone preview when there are no events.
  ///
  /// In en, this message translates to:
  /// **'No events today'**
  String get wallpaperPreviewNoEvents;

  /// Label under a profile's follower count. The number is shown separately.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Follower} other{Followers}}'**
  String accountFollowersLabel(int count);

  /// Chip on a profile that opens the list of earned badges.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 badge} other{{count} badges}}'**
  String profileBadgeCount(int count);

  /// Section heading above the global top 5 on the Following leaderboard.
  ///
  /// In en, this message translates to:
  /// **'Top this week'**
  String get economyLeaderboardTopThisWeek;

  /// Button label that starts saving all wallpapers in a folder.
  ///
  /// In en, this message translates to:
  /// **'Save all'**
  String get foldersSaveAll;

  /// Title of the Save all plan sheet.
  ///
  /// In en, this message translates to:
  /// **'Save all wallpapers'**
  String get foldersSaveAllTitle;

  /// Shown while the app checks which wallpapers in the folder can be saved.
  ///
  /// In en, this message translates to:
  /// **'Checking the wallpapers…'**
  String get foldersSaveAllChecking;

  /// Message when the Save all check fails.
  ///
  /// In en, this message translates to:
  /// **'Could not check the wallpapers. Try again.'**
  String get foldersSaveAllPlanFailed;

  /// Message when another folder is already saving.
  ///
  /// In en, this message translates to:
  /// **'Another folder is saving. Try again when it ends.'**
  String get foldersSaveAllBusy;

  /// Plan sheet row: number of free wallpapers.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 wallpaper is free} other{{count} wallpapers are free}}'**
  String foldersSaveAllRowFree(int count);

  /// Plan sheet row: number of paid wallpapers and their coin price.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 wallpaper costs {price} coins} other{{count} wallpapers cost {price} coins each}}'**
  String foldersSaveAllRowCoins(int count, int price);

  /// Plan sheet row: number of wallpapers that need Pro.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 wallpaper needs Pro} other{{count} wallpapers need Pro}}'**
  String foldersSaveAllRowPro(int count);

  /// Plan sheet row: number of wallpapers already in Downloads.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 wallpaper is already in Downloads} other{{count} wallpapers are already in Downloads}}'**
  String foldersSaveAllRowSaved(int count);

  /// Plan sheet row: number of wallpapers that cannot be saved.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 wallpaper is not available to save} other{{count} wallpapers are not available to save}}'**
  String foldersSaveAllRowBlocked(int count);

  /// Plan sheet line: how many paid wallpapers the user's coins cover.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{You do not have enough coins for a paid wallpaper.} =1{Your coins cover 1 paid wallpaper.} other{Your coins cover {count} paid wallpapers.}}'**
  String foldersSaveAllAffordable(int count);

  /// Plan sheet note on iOS: where saved wallpapers go. {name} is the album name.
  ///
  /// In en, this message translates to:
  /// **'They go to the “{name}” album in Photos and to Downloads.'**
  String foldersSaveAllPhotosAlbum(String name);

  /// Plan sheet note on Android: where saved wallpapers go. {name} is the folder name.
  ///
  /// In en, this message translates to:
  /// **'They go to Pictures/Prism/{name} in your gallery and to Downloads.'**
  String foldersSaveAllGalleryAlbum(String name);

  /// Plan sheet note: saving continues when the user leaves the page, and what to do if Prism closes.
  ///
  /// In en, this message translates to:
  /// **'You can leave this page while it saves. If you close Prism, tap Save all again to finish.'**
  String get foldersSaveAllLeaveNote;

  /// Shown when no wallpaper in the folder can be saved.
  ///
  /// In en, this message translates to:
  /// **'There is nothing new to save in this folder.'**
  String get foldersSaveAllNothing;

  /// Primary button when only free wallpapers can be saved.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Save the free wallpaper} other{Save the {count} free wallpapers}}'**
  String foldersSaveAllFreeButton(int count);

  /// Primary button that saves as many paid wallpapers as the coins allow.
  ///
  /// In en, this message translates to:
  /// **'{coins, plural, =1{Save all I can (1 coin)} other{Save all I can ({coins} coins)}}'**
  String foldersSaveAllPaidButton(int coins);

  /// Primary button that saves a set number of wallpapers.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Save 1 wallpaper} other{Save {count} wallpapers}}'**
  String foldersSaveAllCountButton(int count);

  /// Progress row text while wallpapers are saving.
  ///
  /// In en, this message translates to:
  /// **'Saving {done} of {total}'**
  String foldersSaveAllProgress(int done, int total);

  /// Screen reader label for the save progress row.
  ///
  /// In en, this message translates to:
  /// **'{total, plural, =1{Saving {done} of 1 wallpaper} other{Saving {done} of {total} wallpapers}}'**
  String foldersSaveAllProgressSemantics(int total, int done);

  /// Progress row text after the user taps Cancel.
  ///
  /// In en, this message translates to:
  /// **'Stopping…'**
  String get foldersSaveAllStopping;

  /// Button that stops a Save all run.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get foldersSaveAllCancel;

  /// Hint under the Cancel button: wallpapers that have not started cost nothing.
  ///
  /// In en, this message translates to:
  /// **'Stops the wallpapers that have not started. They cost nothing.'**
  String get foldersSaveAllCancelHint;

  /// Summary card title after a Save all run finishes.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No wallpapers saved} =1{1 wallpaper saved} other{{count} wallpapers saved}}'**
  String foldersSaveAllSavedTitle(int count);

  /// Summary card title after the user stops a Save all run.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Stopped. No wallpapers saved} =1{Stopped. 1 wallpaper saved} other{Stopped. {count} wallpapers saved}}'**
  String foldersSaveAllStoppedTitle(int count);

  /// Summary card row: wallpapers skipped because they were already in Downloads.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 already in Downloads} other{{count} already in Downloads}}'**
  String foldersSaveAllSkipped(int count);

  /// Summary card row: wallpapers that failed to save.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 failed} other{{count} failed}}'**
  String foldersSaveAllFailed(int count);

  /// Summary card row: wallpapers that did not start because the run stopped.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 not started} other{{count} not started}}'**
  String foldersSaveAllNotStarted(int count);

  /// Summary card button that retries the wallpapers that failed.
  ///
  /// In en, this message translates to:
  /// **'Retry failed'**
  String get foldersSaveAllRetry;

  /// Summary card button that closes the summary.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get foldersSaveAllDone;

  /// Toast after a Save all run. {name} is the folder name.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No wallpapers saved from {name}.} =1{Saved 1 wallpaper from {name}.} other{Saved {count} wallpapers from {name}.}}'**
  String foldersSaveAllToast(int count, String name);

  /// Toast after a Save all run with failures. {saved} is the number saved, {failed} the number failed, {name} the folder name.
  ///
  /// In en, this message translates to:
  /// **'{failed, plural, =1{Saved {saved} from {name}. 1 failed. Open the folder to retry.} other{Saved {saved} from {name}. {failed} failed. Open the folder to retry.}}'**
  String foldersSaveAllToastFailed(int failed, int saved, String name);

  /// Button that makes an invite link for a shared folder.
  ///
  /// In en, this message translates to:
  /// **'Invite'**
  String get foldersInvite;

  /// Text shared with a folder invite link.
  ///
  /// In en, this message translates to:
  /// **'Add wallpapers with me in {name} on Prism: {link}'**
  String foldersInviteShareText(String name, String link);

  /// Title of the link preview for a folder invite.
  ///
  /// In en, this message translates to:
  /// **'Join {name} on Prism'**
  String foldersInvitePreviewTitle(String name);

  /// Description of the link preview for a folder invite.
  ///
  /// In en, this message translates to:
  /// **'Add and remove wallpapers in this folder together.'**
  String get foldersInvitePreviewDescription;

  /// Error when the invite link cannot be made.
  ///
  /// In en, this message translates to:
  /// **'Could not make an invite link. Try again.'**
  String get foldersInviteFailed;

  /// Error when the owner invites into a folder that has the most editors.
  ///
  /// In en, this message translates to:
  /// **'This folder is full. Remove someone to invite more people.'**
  String get foldersInviteFull;

  /// Error when the owner hits the daily invite limit.
  ///
  /// In en, this message translates to:
  /// **'You made too many invites today. Try again tomorrow.'**
  String get foldersInviteLimit;

  /// Title of the sheet that lists the people in a shared folder.
  ///
  /// In en, this message translates to:
  /// **'People'**
  String get foldersPeople;

  /// Hint for the owner in the people sheet.
  ///
  /// In en, this message translates to:
  /// **'Invite up to {count} people to add and remove wallpapers. Only you can rename, share or delete this folder.'**
  String foldersPeopleHintOwner(int count);

  /// Hint for an editor in the people sheet.
  ///
  /// In en, this message translates to:
  /// **'You can add and remove wallpapers. Only the owner can rename, share or delete this folder.'**
  String get foldersPeopleHintEditor;

  /// Number of people in a shared folder, with the owner.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 person} other{{count} people}}'**
  String foldersPeopleCount(int count);

  /// Screen reader label for the member avatars on a folder.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 person in this folder. Show people} other{{count} people in this folder. Show people}}'**
  String foldersPeopleButtonLabel(int count);

  /// Role of the folder owner.
  ///
  /// In en, this message translates to:
  /// **'Owner'**
  String get foldersRoleOwner;

  /// Role of a person the owner invited.
  ///
  /// In en, this message translates to:
  /// **'Can add and remove'**
  String get foldersRoleEditor;

  /// A member row for the current user.
  ///
  /// In en, this message translates to:
  /// **'{name} (you)'**
  String foldersPersonYou(String name);

  /// Name shown when a member's profile cannot be read.
  ///
  /// In en, this message translates to:
  /// **'Prism user'**
  String get foldersUnknownPerson;

  /// Button that removes a person from a shared folder.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get foldersRemovePerson;

  /// Title of the confirm before the owner removes a person.
  ///
  /// In en, this message translates to:
  /// **'Remove {name}?'**
  String foldersRemovePersonTitle(String name);

  /// Message of the confirm before the owner removes a person.
  ///
  /// In en, this message translates to:
  /// **'They can no longer add or remove wallpapers here. The wallpapers they added stay.'**
  String get foldersRemovePersonMessage;

  /// Confirm button that removes a person from a shared folder.
  ///
  /// In en, this message translates to:
  /// **'Remove person'**
  String get foldersRemovePersonConfirm;

  /// Toast after the owner removes a person.
  ///
  /// In en, this message translates to:
  /// **'Removed {name}.'**
  String foldersPersonRemoved(String name);

  /// Button for an editor to leave a shared folder.
  ///
  /// In en, this message translates to:
  /// **'Leave folder'**
  String get foldersLeave;

  /// Title of the confirm before an editor leaves.
  ///
  /// In en, this message translates to:
  /// **'Leave {name}?'**
  String foldersLeaveTitle(String name);

  /// Message of the confirm before an editor leaves.
  ///
  /// In en, this message translates to:
  /// **'You can no longer add or remove wallpapers here. The wallpapers you added stay.'**
  String get foldersLeaveMessage;

  /// Toast after an editor leaves a folder.
  ///
  /// In en, this message translates to:
  /// **'You left the folder.'**
  String get foldersLeft;

  /// Error when a remove or leave fails.
  ///
  /// In en, this message translates to:
  /// **'Could not update the people in this folder. Try again.'**
  String get foldersPeopleFailed;

  /// Library section of folders other people invited the user to.
  ///
  /// In en, this message translates to:
  /// **'Shared with you'**
  String get foldersSharedWithYou;

  /// Screen reader label for the shared icon on a folder card.
  ///
  /// In en, this message translates to:
  /// **'Shared'**
  String get foldersSharedLabel;

  /// Who added a wallpaper to a shared folder.
  ///
  /// In en, this message translates to:
  /// **'Added by {name}'**
  String foldersAddedBy(String name);

  /// The current user added this wallpaper to a shared folder.
  ///
  /// In en, this message translates to:
  /// **'Added by you'**
  String get foldersAddedByYou;

  /// Button that removes a wallpaper from a folder.
  ///
  /// In en, this message translates to:
  /// **'Remove from folder'**
  String get foldersRemoveFromFolder;

  /// Message of the delete confirm for a folder with editors.
  ///
  /// In en, this message translates to:
  /// **'The people you invited lose it too. Wallpapers that are in your favourites stay there.'**
  String get foldersDeleteSharedMessage;

  /// Title of the page that opens a folder invite link.
  ///
  /// In en, this message translates to:
  /// **'Folder invite'**
  String get foldersJoinTitle;

  /// Headline on the folder invite page.
  ///
  /// In en, this message translates to:
  /// **'Join {name}'**
  String foldersJoinHeadline(String name);

  /// Body on the folder invite page.
  ///
  /// In en, this message translates to:
  /// **'{name} invited you to add and remove wallpapers in this folder.'**
  String foldersJoinInvitedBy(String name);

  /// Button that joins a shared folder.
  ///
  /// In en, this message translates to:
  /// **'Join folder'**
  String get foldersJoin;

  /// Button on the invite page for a guest.
  ///
  /// In en, this message translates to:
  /// **'Sign in to join'**
  String get foldersJoinSignIn;

  /// Button on the invite page when the user is already in the folder.
  ///
  /// In en, this message translates to:
  /// **'Open folder'**
  String get foldersJoinOpen;

  /// Note on the invite page when the user is already a member.
  ///
  /// In en, this message translates to:
  /// **'You are already in this folder.'**
  String get foldersJoinAlreadyIn;

  /// Toast after the user joins a folder.
  ///
  /// In en, this message translates to:
  /// **'You joined {name}.'**
  String foldersJoined(String name);

  /// Error when a join fails for a network or server reason.
  ///
  /// In en, this message translates to:
  /// **'Could not join this folder. Try again.'**
  String get foldersJoinFailed;

  /// Error when the invite page cannot load.
  ///
  /// In en, this message translates to:
  /// **'Could not load this invite.'**
  String get foldersJoinLoadFailed;

  /// Title when an invite is older than 7 days.
  ///
  /// In en, this message translates to:
  /// **'This invite expired'**
  String get foldersJoinExpiredTitle;

  /// Body when an invite expired.
  ///
  /// In en, this message translates to:
  /// **'Invites work for 7 days. Ask the owner for a new link.'**
  String get foldersJoinExpiredBody;

  /// Title when someone already used the invite.
  ///
  /// In en, this message translates to:
  /// **'This invite was already used'**
  String get foldersJoinUsedTitle;

  /// Body when an invite was used.
  ///
  /// In en, this message translates to:
  /// **'Each invite works once. Ask the owner for a new link.'**
  String get foldersJoinUsedBody;

  /// Title when the folder has the most people it can have.
  ///
  /// In en, this message translates to:
  /// **'This folder is full'**
  String get foldersJoinFullTitle;

  /// Body when the folder is full.
  ///
  /// In en, this message translates to:
  /// **'Ask the owner to remove someone, then open the link again.'**
  String get foldersJoinFullBody;

  /// Title for a missing folder, a block or a closed account. It does not say which.
  ///
  /// In en, this message translates to:
  /// **'This invite is not available'**
  String get foldersJoinUnavailableTitle;

  /// Body for an unavailable invite.
  ///
  /// In en, this message translates to:
  /// **'The folder may have been deleted, or you cannot join it.'**
  String get foldersJoinUnavailableBody;

  /// Confirm message when the owner makes a folder with editors private. The editors keep access.
  ///
  /// In en, this message translates to:
  /// **'Only you and the people you invited will see it. Its link stops working and its followers lose it.'**
  String get foldersMakePrivateMessageShared;

  /// One-time hint over a wallpaper tile: long-press it for quick actions such as save.
  ///
  /// In en, this message translates to:
  /// **'Hold to save'**
  String get gestureHintHoldToSave;

  /// One-time hint over the wallpaper detail image: swipe up to see similar wallpapers.
  ///
  /// In en, this message translates to:
  /// **'Swipe up for similar walls'**
  String get gestureHintSwipeForSimilar;

  /// Folder page menu item and name sheet button that add a named section to a folder.
  ///
  /// In en, this message translates to:
  /// **'Add section'**
  String get foldersSectionAdd;

  /// Title of the sheet where the user types a name for a new folder section. Also a row in the Move to sheet.
  ///
  /// In en, this message translates to:
  /// **'New section'**
  String get foldersSectionNewTitle;

  /// Hint in the section name field.
  ///
  /// In en, this message translates to:
  /// **'For example, Lock screens'**
  String get foldersSectionNameHint;

  /// Title of the sheet that renames a folder section.
  ///
  /// In en, this message translates to:
  /// **'Rename section'**
  String get foldersSectionRenameTitle;

  /// Section menu item and confirm button that delete a folder section. Its wallpapers stay in the folder.
  ///
  /// In en, this message translates to:
  /// **'Delete section'**
  String get foldersSectionDelete;

  /// Title of the confirm before deleting a folder section. name is the section name.
  ///
  /// In en, this message translates to:
  /// **'Delete {name}?'**
  String foldersSectionDeleteTitle(String name);

  /// Body of the confirm before deleting a folder section. count is the number of wallpapers in it. Unsorted is the group of wallpapers with no section.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{The section is empty.} =1{Its wallpaper moves to Unsorted.} other{Its {count} wallpapers move to Unsorted.}}'**
  String foldersSectionDeleteMessage(int count);

  /// Name of the group at the top of a folder that holds the wallpapers that are in no section.
  ///
  /// In en, this message translates to:
  /// **'Unsorted'**
  String get foldersSectionUnsorted;

  /// Folder page menu item and sheet title for changing the order of the sections.
  ///
  /// In en, this message translates to:
  /// **'Reorder sections'**
  String get foldersSectionReorder;

  /// Tooltip of the drag handle on a section in the Reorder sections sheet. name is the section name.
  ///
  /// In en, this message translates to:
  /// **'Drag to move {name}'**
  String foldersSectionDragHandle(String name);

  /// Count under a section name.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No wallpapers} =1{1 wallpaper} other{{count} wallpapers}}'**
  String foldersSectionWallCount(int count);

  /// Screen reader label of a section header. Double tap collapses or expands it. name is the section name.
  ///
  /// In en, this message translates to:
  /// **'{name}, {count, plural, =0{no wallpapers} =1{1 wallpaper} other{{count} wallpapers}}'**
  String foldersSectionHeaderLabel(String name, int count);

  /// Screen reader label of a chip in the section strip at the top of a folder. Tapping it scrolls to the section.
  ///
  /// In en, this message translates to:
  /// **'Go to {name}, {count, plural, =0{no wallpapers} =1{1 wallpaper} other{{count} wallpapers}}'**
  String foldersSectionJumpTo(String name, int count);

  /// Tooltip of the menu button on a section header. name is the section name.
  ///
  /// In en, this message translates to:
  /// **'More options for {name}'**
  String foldersSectionOptions(String name);

  /// Section menu item that saves all wallpapers of one section to the device, like Save all for the whole folder.
  ///
  /// In en, this message translates to:
  /// **'Save section'**
  String get foldersSectionSaveAll;

  /// Button in the wallpaper menu and the selection bar. It opens a list of the sections.
  ///
  /// In en, this message translates to:
  /// **'Move to section'**
  String get foldersSectionMoveTo;

  /// Title of the sheet that lists Unsorted and the sections of a folder.
  ///
  /// In en, this message translates to:
  /// **'Move to'**
  String get foldersSectionMoveTitle;

  /// Toast after wallpapers move to a section. name is the section name, or Unsorted.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Moved 1 wallpaper to {name}.} other{Moved {count} wallpapers to {name}.}}'**
  String foldersSectionMoved(int count, String name);

  /// Folder page menu item that starts selecting wallpapers to move them.
  ///
  /// In en, this message translates to:
  /// **'Select wallpapers'**
  String get foldersSectionSelect;

  /// Text in the selection bar at the bottom of a folder.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Tap wallpapers to select them} =1{1 selected} other{{count} selected}}'**
  String foldersSectionSelected(int count);

  /// Error toast when the user tries to add a section to a folder that has the most sections.
  ///
  /// In en, this message translates to:
  /// **'A folder can have up to {max} sections.'**
  String foldersSectionsFull(int max);

  /// Text under an empty section for a reader who cannot organize the folder.
  ///
  /// In en, this message translates to:
  /// **'No wallpapers yet.'**
  String get foldersSectionEmpty;

  /// Text under an empty section for the owner and editors. Only the section name (the header) and its chip in the strip accept a drop, not this text. Move to section is the name of a button.
  ///
  /// In en, this message translates to:
  /// **'Drag wallpapers onto the section name, or use Move to section.'**
  String get foldersSectionEmptyHint;

  /// Folder page menu item. Prism groups the Unsorted wallpapers by mood, category or colour on the device.
  ///
  /// In en, this message translates to:
  /// **'Suggest sections'**
  String get foldersSectionSuggest;

  /// Title of the sheet with the suggested sections.
  ///
  /// In en, this message translates to:
  /// **'Suggested sections'**
  String get foldersSuggestTitle;

  /// Message under the title of the suggested sections sheet.
  ///
  /// In en, this message translates to:
  /// **'Groups of your Unsorted wallpapers. Keep the ones you want.'**
  String get foldersSuggestBody;

  /// Segment in the suggested sections sheet: group by mood.
  ///
  /// In en, this message translates to:
  /// **'Mood'**
  String get foldersSuggestByMood;

  /// Segment in the suggested sections sheet: group by category.
  ///
  /// In en, this message translates to:
  /// **'Category'**
  String get foldersSuggestByCategory;

  /// Segment in the suggested sections sheet: group by main colour.
  ///
  /// In en, this message translates to:
  /// **'Colour'**
  String get foldersSuggestByColour;

  /// Line under a suggested group whose name matches a section that exists. count is a wallpaper count, for example "3 wallpapers".
  ///
  /// In en, this message translates to:
  /// **'{count}. Goes into your section with this name.'**
  String foldersSuggestJoins(String count);

  /// Main button of the suggested sections sheet. count is the number of new sections it makes.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Add sections} =1{Add 1 section} other{Add {count} sections}}'**
  String foldersSuggestAdd(int count);

  /// Main button of the suggested sections sheet when every kept group goes into a section that exists.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Sort 1 wallpaper} other{Sort {count} wallpapers}}'**
  String foldersSuggestSort(int count);

  /// Toast after the user keeps suggested sections.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Sorted 1 wallpaper.} other{Sorted {count} wallpapers.}}'**
  String foldersSuggestSorted(int count);

  /// Empty state in the suggested sections sheet.
  ///
  /// In en, this message translates to:
  /// **'No groups to suggest'**
  String get foldersSuggestEmptyTitle;

  /// Body of the empty state in the suggested sections sheet.
  ///
  /// In en, this message translates to:
  /// **'A group needs 2 or more Prism wallpapers in Unsorted with the same mood, category or colour.'**
  String get foldersSuggestEmptyBody;

  /// Error state in the suggested sections sheet.
  ///
  /// In en, this message translates to:
  /// **'Could not load suggestions'**
  String get foldersSuggestError;

  /// Entry card on the AI tab that opens photo to wallpaper.
  ///
  /// In en, this message translates to:
  /// **'From your photo'**
  String get photoWallEntryTitle;

  /// Subtitle of the From your photo entry card.
  ///
  /// In en, this message translates to:
  /// **'Fit a photo to your screen, or restyle it'**
  String get photoWallEntrySubtitle;

  /// Button that opens the photo gallery.
  ///
  /// In en, this message translates to:
  /// **'Choose a photo'**
  String get photoWallPickPhoto;

  /// Button that replaces the picked photo.
  ///
  /// In en, this message translates to:
  /// **'Choose another photo'**
  String get photoWallPickAnother;

  /// Privacy note under the photo picker.
  ///
  /// In en, this message translates to:
  /// **'Your photo goes to our AI provider, fal.ai, and to Google Cloud Vision for this job only. Prism keeps the finished wallpaper, not your photo, and asks fal.ai to delete the photo after the job.'**
  String get photoWallPrivacyNote;

  /// Label of the phone or desktop choice.
  ///
  /// In en, this message translates to:
  /// **'Make it for'**
  String get photoWallTargetLabel;

  /// Choice: make a phone wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Phone'**
  String get photoWallTargetPhone;

  /// Choice: make a 16:10 desktop wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Desktop version'**
  String get photoWallTargetDesktop;

  /// Plan shown when the photo has the wrong shape for a phone.
  ///
  /// In en, this message translates to:
  /// **'Extend to fit your screen'**
  String get photoWallPlanExtend;

  /// Plan shown when the photo has the wrong shape for a desktop.
  ///
  /// In en, this message translates to:
  /// **'Extend to fit a desktop screen'**
  String get photoWallPlanExtendDesktop;

  /// Detail under the Extend plan.
  ///
  /// In en, this message translates to:
  /// **'AI fills in the missing edges around your photo.'**
  String get photoWallPlanExtendDetail;

  /// Plan shown when the photo is too small.
  ///
  /// In en, this message translates to:
  /// **'Upscale'**
  String get photoWallPlanUpscale;

  /// Detail under the Upscale plan.
  ///
  /// In en, this message translates to:
  /// **'AI adds detail so the photo stays sharp on your screen.'**
  String get photoWallPlanUpscaleDetail;

  /// Shown when no AI job is needed for a phone.
  ///
  /// In en, this message translates to:
  /// **'This photo already fits your screen'**
  String get photoWallPlanFits;

  /// Shown when no AI job is needed for a desktop.
  ///
  /// In en, this message translates to:
  /// **'This photo already fits a desktop screen'**
  String get photoWallPlanFitsDesktop;

  /// Detail when no AI job is needed.
  ///
  /// In en, this message translates to:
  /// **'It has the right shape and size. Choose another photo or switch the target.'**
  String get photoWallPlanFitsDetail;

  /// Main button. Starts an Extend job and shows its coin cost.
  ///
  /// In en, this message translates to:
  /// **'{coins, plural, =1{Extend · 1 coin} other{Extend · {coins} coins}}'**
  String photoWallRunExtend(int coins);

  /// Main button. Starts an Upscale job and shows its coin cost.
  ///
  /// In en, this message translates to:
  /// **'{coins, plural, =1{Upscale · 1 coin} other{Upscale · {coins} coins}}'**
  String photoWallRunUpscale(int coins);

  /// Segment on Photo to wallpaper. Extends or upscales the photo to fit the screen.
  ///
  /// In en, this message translates to:
  /// **'Fit to screen'**
  String get photoWallToolFit;

  /// Segment on Photo to wallpaper. Redraws the photo in an AI style.
  ///
  /// In en, this message translates to:
  /// **'Restyle'**
  String get photoWallToolRestyle;

  /// Header above the Restyle style tiles.
  ///
  /// In en, this message translates to:
  /// **'Style'**
  String get photoWallStyleTitle;

  /// Plan card title for Restyle. style is the style name, for example Anime.
  ///
  /// In en, this message translates to:
  /// **'Restyle as {style}'**
  String photoWallPlanRestyle(String style);

  /// Plan card detail for Restyle.
  ///
  /// In en, this message translates to:
  /// **'AI redraws your photo in this style and aims to keep the layout and the faces.'**
  String get photoWallPlanRestyleDetail;

  /// Main button. Starts a Restyle job and shows its coin cost.
  ///
  /// In en, this message translates to:
  /// **'{coins, plural, =1{Restyle · 1 coin} other{Restyle · {coins} coins}}'**
  String photoWallRunRestyle(int coins);

  /// Shown while a Restyle job runs.
  ///
  /// In en, this message translates to:
  /// **'Restyling your photo'**
  String get photoWallWorkingRestyle;

  /// Main button when the balance is too low. Opens Rewards.
  ///
  /// In en, this message translates to:
  /// **'Get coins · need {coins}'**
  String photoWallGetCoins(int coins);

  /// Header over the placement frame.
  ///
  /// In en, this message translates to:
  /// **'Place your photo'**
  String get photoWallPlaceTitle;

  /// Hint under the placement frame.
  ///
  /// In en, this message translates to:
  /// **'Drag to move. Pinch to make it smaller.'**
  String get photoWallPlaceHint;

  /// Button that puts the photo back in the centre at full size.
  ///
  /// In en, this message translates to:
  /// **'Reset position'**
  String get photoWallPlaceReset;

  /// Screen reader label of the placement frame.
  ///
  /// In en, this message translates to:
  /// **'Photo position in the frame'**
  String get photoWallPlaceSemantics;

  /// Screen reader action: move the photo to the top or left edge.
  ///
  /// In en, this message translates to:
  /// **'Move to start'**
  String get photoWallPlaceMoveStart;

  /// Screen reader action: move the photo to the centre.
  ///
  /// In en, this message translates to:
  /// **'Move to centre'**
  String get photoWallPlaceMoveCentre;

  /// Screen reader action: move the photo to the bottom or right edge.
  ///
  /// In en, this message translates to:
  /// **'Move to end'**
  String get photoWallPlaceMoveEnd;

  /// Progress title during an Extend job.
  ///
  /// In en, this message translates to:
  /// **'Extending your photo'**
  String get photoWallWorkingExtend;

  /// Progress title during an Upscale job.
  ///
  /// In en, this message translates to:
  /// **'Upscaling your photo'**
  String get photoWallWorkingUpscale;

  /// Progress detail.
  ///
  /// In en, this message translates to:
  /// **'This usually takes under a minute.'**
  String get photoWallWorkingDetail;

  /// Label on the original side of the compare slider.
  ///
  /// In en, this message translates to:
  /// **'Before'**
  String get photoWallBefore;

  /// Label on the result side of the compare slider.
  ///
  /// In en, this message translates to:
  /// **'After'**
  String get photoWallAfter;

  /// Screen reader label of the compare slider.
  ///
  /// In en, this message translates to:
  /// **'Before and after. Swipe up or down to compare.'**
  String get photoWallCompareSemantics;

  /// Result button that sets the wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Set as wallpaper'**
  String get photoWallSet;

  /// Result button that saves the wallpaper to the device.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get photoWallDownload;

  /// Toast after Download.
  ///
  /// In en, this message translates to:
  /// **'Saved to your device'**
  String get photoWallSaved;

  /// Note under the photo wallpaper plan, before a user without Pro pays. Pro does not remove the watermark later.
  ///
  /// In en, this message translates to:
  /// **'Without Pro, this wallpaper gets a Prism watermark.'**
  String get photoWallWillWatermark;

  /// Note above a finished photo wallpaper that has the watermark. Pro does not remove it from this one.
  ///
  /// In en, this message translates to:
  /// **'This wallpaper has a Prism watermark. Photo wallpapers you make with Pro have none.'**
  String get photoWallWatermarked;

  /// Result button that returns to the picker.
  ///
  /// In en, this message translates to:
  /// **'Use another photo'**
  String get photoWallStartOver;

  /// Error when the content filter blocks the input photo.
  ///
  /// In en, this message translates to:
  /// **'This photo can\'t be used. Choose another photo.'**
  String get photoWallErrorUnsafeInput;

  /// Error when the content filter blocks the result.
  ///
  /// In en, this message translates to:
  /// **'The result was blocked. Try again or choose another photo.'**
  String get photoWallErrorUnsafeOutput;

  /// Error when the daily cap is reached.
  ///
  /// In en, this message translates to:
  /// **'You reached today\'s limit of {count} photo wallpapers.'**
  String photoWallErrorLimit(int count);

  /// Error when the global daily cap is reached.
  ///
  /// In en, this message translates to:
  /// **'Photo wallpapers are very busy right now. Try again later.'**
  String get photoWallErrorBusy;

  /// Error when the photo does not decode.
  ///
  /// In en, this message translates to:
  /// **'This photo can\'t be opened. Choose another photo.'**
  String get photoWallErrorUnreadable;

  /// Error when the same job is still running.
  ///
  /// In en, this message translates to:
  /// **'Still working on your last photo.'**
  String get photoWallErrorInProgress;

  /// Error for any other failure.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t make the wallpaper. Try again.'**
  String get photoWallErrorGeneric;

  /// Added after an error when the server refunded the coins.
  ///
  /// In en, this message translates to:
  /// **'{coins, plural, =1{Your coin was returned.} other{Your {coins} coins were returned.}}'**
  String photoWallRefunded(int coins);

  /// Added after an error when the refund is not confirmed yet.
  ///
  /// In en, this message translates to:
  /// **'Your coins will be returned.'**
  String get photoWallRefundPending;

  /// Button on the error card that runs the same job again.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get photoWallTryAgain;

  /// Title of the sheet shown after the user shares an image to Prism.
  ///
  /// In en, this message translates to:
  /// **'Use this image'**
  String get shareInImageTitle;

  /// Action on the share sheet: crop the shared image and set it.
  ///
  /// In en, this message translates to:
  /// **'Set as wallpaper'**
  String get shareInSet;

  /// Detail under the Set as wallpaper action.
  ///
  /// In en, this message translates to:
  /// **'Crop it, then set it on your screen.'**
  String get shareInSetDetail;

  /// Action on the share sheet: AI extends or upscales the image. Shows the coin cost.
  ///
  /// In en, this message translates to:
  /// **'{coins, plural, =1{Make it fit · 1 coin} other{Make it fit · {coins} coins}}'**
  String shareInFit(int coins);

  /// Action on the share sheet when the image needs no change, so there is no cost.
  ///
  /// In en, this message translates to:
  /// **'Make it fit'**
  String get shareInFitTitle;

  /// Detail under Make it fit.
  ///
  /// In en, this message translates to:
  /// **'AI extends or sharpens it to fit your screen.'**
  String get shareInFitDetail;

  /// Detail under Make it fit when the image needs no change.
  ///
  /// In en, this message translates to:
  /// **'Already fits your screen'**
  String get shareInFitNotNeeded;

  /// Action on the share sheet: start the normal upload with review.
  ///
  /// In en, this message translates to:
  /// **'Upload to Prism'**
  String get shareInUpload;

  /// Detail under Upload to Prism.
  ///
  /// In en, this message translates to:
  /// **'Others can see it after a review.'**
  String get shareInUploadDetail;

  /// Detail under an action that needs an account, shown to guests.
  ///
  /// In en, this message translates to:
  /// **'Sign in to use this.'**
  String get shareInSignInDetail;

  /// Shown while Prism looks for an image on a shared web page.
  ///
  /// In en, this message translates to:
  /// **'Finding the image in this link'**
  String get shareInLooking;

  /// Title when a shared link has no image Prism can use.
  ///
  /// In en, this message translates to:
  /// **'Prism cannot use this link.'**
  String get shareInLinkUnusable;

  /// Detail under shareInLinkUnusable.
  ///
  /// In en, this message translates to:
  /// **'Share an image, or a link to a page with an image.'**
  String get shareInLinkUnusableDetail;

  /// Title when the shared image cannot be read.
  ///
  /// In en, this message translates to:
  /// **'Prism cannot open this image.'**
  String get shareInImageUnreadable;

  /// Detail under shareInImageUnreadable.
  ///
  /// In en, this message translates to:
  /// **'Share it again, or share a different image.'**
  String get shareInImageUnreadableDetail;

  /// Screen reader label for the preview of the shared image.
  ///
  /// In en, this message translates to:
  /// **'Shared image'**
  String get shareInPreviewSemantics;

  /// Button that closes a feature hint callout.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get hintGotIt;

  /// One-line feature hint, shown once next to the control it names.
  ///
  /// In en, this message translates to:
  /// **'Hold the heart to save this wallpaper to a folder.'**
  String get hintFolderHold;

  /// One-line feature hint, shown once next to the control it names.
  ///
  /// In en, this message translates to:
  /// **'Tap a dot to see this wallpaper in another colour.'**
  String get hintVariantDots;

  /// One-line feature hint, shown once next to the control it names.
  ///
  /// In en, this message translates to:
  /// **'Find wallpapers that match a photo from your gallery.'**
  String get hintPhotoSearch;

  /// One-line feature hint, shown once next to the control it names.
  ///
  /// In en, this message translates to:
  /// **'Follow this category to see when it gets new wallpapers.'**
  String get hintFollowCategory;

  /// One-line feature hint, shown once next to the control it names.
  ///
  /// In en, this message translates to:
  /// **'A smart folder fills itself with wallpapers that match your rules.'**
  String get hintSmartFolders;

  /// One-line feature hint, shown once next to the control it names.
  ///
  /// In en, this message translates to:
  /// **'Open More options, then Suggest sections, to sort this folder.'**
  String get hintFolderSections;

  /// One-line feature hint, shown once next to the control it names.
  ///
  /// In en, this message translates to:
  /// **'Turn your own photo into a wallpaper that fits your screen.'**
  String get hintPhotoFit;

  /// One-line feature hint, shown once next to the control it names.
  ///
  /// In en, this message translates to:
  /// **'Save this wallpaper as a Live Photo for a moving Lock Screen.'**
  String get hintLivePhoto;

  /// Settings switch that turns feature hints on or off.
  ///
  /// In en, this message translates to:
  /// **'Show tips'**
  String get settingsShowTipsTitle;

  /// Subtitle of the Show tips switch.
  ///
  /// In en, this message translates to:
  /// **'Short hints about features you have not used yet.'**
  String get settingsShowTipsBody;

  /// Settings row that lets every feature hint show again.
  ///
  /// In en, this message translates to:
  /// **'Reset tips'**
  String get settingsResetTipsTitle;

  /// Subtitle of the Reset tips row.
  ///
  /// In en, this message translates to:
  /// **'Show every tip again.'**
  String get settingsResetTipsBody;

  /// Toast after the user resets feature hints.
  ///
  /// In en, this message translates to:
  /// **'Tips will show again.'**
  String get settingsResetTipsDone;

  /// Small chip on the Set screen next to the lock screen clock when the wallpaper makes the clock hard to read.
  ///
  /// In en, this message translates to:
  /// **'Clock may be hard to read'**
  String get readabilityClockChip;

  /// Small chip on the Set screen near the home screen icons when the wallpaper makes icon labels hard to read.
  ///
  /// In en, this message translates to:
  /// **'Icons may be hard to read'**
  String get readabilityIconsChip;

  /// Screen reader hint for the readability chip.
  ///
  /// In en, this message translates to:
  /// **'Shows a before and after preview'**
  String get readabilityChipHint;

  /// Body of the readability sheet for the clock.
  ///
  /// In en, this message translates to:
  /// **'The clock may be hard to read on this wallpaper. The original wallpaper stays as it is.'**
  String get readabilityClockBody;

  /// Body of the readability sheet for the icons.
  ///
  /// In en, this message translates to:
  /// **'Icons may be hard to read on this wallpaper. The original wallpaper stays as it is.'**
  String get readabilityIconsBody;

  /// Sheet title when the fix is a soft dark shade behind the clock.
  ///
  /// In en, this message translates to:
  /// **'Dim behind the clock?'**
  String get readabilityDimClockTitle;

  /// Sheet title when the fix is a small blur behind the clock.
  ///
  /// In en, this message translates to:
  /// **'Soften behind the clock?'**
  String get readabilityBlurClockTitle;

  /// Sheet title when the fix is a soft dark shade behind the icons.
  ///
  /// In en, this message translates to:
  /// **'Dim behind the icons?'**
  String get readabilityDimIconsTitle;

  /// Sheet title when the fix is a small blur behind the icons.
  ///
  /// In en, this message translates to:
  /// **'Soften behind the icons?'**
  String get readabilityBlurIconsTitle;

  /// Label under the wallpaper preview without the fix.
  ///
  /// In en, this message translates to:
  /// **'Before'**
  String get readabilityBefore;

  /// Label under the wallpaper preview with the fix.
  ///
  /// In en, this message translates to:
  /// **'After'**
  String get readabilityAfter;

  /// Screen reader label of the before preview image.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper without the fix'**
  String get readabilityBeforeSemantic;

  /// Screen reader label of the after preview image.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper with the fix'**
  String get readabilityAfterSemantic;

  /// Button that applies the readability fix to the wallpaper the user sets.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get readabilityApply;

  /// Button that closes the sheet and keeps the wallpaper unchanged.
  ///
  /// In en, this message translates to:
  /// **'Keep as is'**
  String get readabilityKeep;

  /// Error toast when the fix could not be rendered.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t apply the fix. Try again.'**
  String get readabilityApplyFailed;

  /// Title of the sheet where the user picks a screenshot of their Home Screen so Prism can rank walls that suit their icons.
  ///
  /// In en, this message translates to:
  /// **'Fits your Home Screen'**
  String get homeFitTitle;

  /// Intro text on the Home Screen fit sheet.
  ///
  /// In en, this message translates to:
  /// **'Pick a screenshot of your Home Screen. Prism finds your icons and widgets, then shows walls whose busy parts land in the empty spaces first.'**
  String get homeFitIntro;

  /// Privacy note on the Home Screen fit sheet.
  ///
  /// In en, this message translates to:
  /// **'Your screenshot stays on this phone. Prism keeps only a small grid of where your icons are, and never uploads it.'**
  String get homeFitPrivacy;

  /// Button that opens the photo picker to choose a Home Screen screenshot.
  ///
  /// In en, this message translates to:
  /// **'Pick screenshot'**
  String get homeFitPick;

  /// Button to choose a different Home Screen screenshot.
  ///
  /// In en, this message translates to:
  /// **'Pick another'**
  String get homeFitPickAgain;

  /// Help text under the detected grid. Each tap cycles the square through empty, icon and widget.
  ///
  /// In en, this message translates to:
  /// **'Tap a square to fix it: empty, icon or widget.'**
  String get homeFitFixHint;

  /// Button that saves the Home Screen grid.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get homeFitSave;

  /// Short toast after the grid is saved.
  ///
  /// In en, this message translates to:
  /// **'Home Screen saved'**
  String get homeFitSaved;

  /// Button that deletes the saved grid from this phone.
  ///
  /// In en, this message translates to:
  /// **'Forget my Home Screen'**
  String get homeFitForget;

  /// Error when the picked image cannot be decoded.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read that image. Try another screenshot.'**
  String get homeFitReadError;

  /// Sort option in the feed settings and search filters: puts walls that suit the user's icons first.
  ///
  /// In en, this message translates to:
  /// **'Fits my Home Screen'**
  String get homeFitSort;

  /// Subtitle under the feed sort switch.
  ///
  /// In en, this message translates to:
  /// **'Walls that suit your icons come first'**
  String get homeFitSortSubtitle;

  /// Row in the feed settings that opens the Home Screen fit sheet when no grid is saved.
  ///
  /// In en, this message translates to:
  /// **'Set up your Home Screen'**
  String get homeFitSetUp;

  /// Row in the feed settings that opens the Home Screen fit sheet when a grid is saved.
  ///
  /// In en, this message translates to:
  /// **'Change your Home Screen'**
  String get homeFitChange;

  /// Small badge on the wallpaper detail page: how well the wall suits the user's Home Screen.
  ///
  /// In en, this message translates to:
  /// **'{score}% fit'**
  String homeFitBadge(int score);

  /// Tooltip and screen reader label for the fit badge.
  ///
  /// In en, this message translates to:
  /// **'How well this wall suits your Home Screen icons'**
  String get homeFitBadgeTooltip;

  /// Chip in the wallpaper preview that draws the user's own Home Screen icons over the wall.
  ///
  /// In en, this message translates to:
  /// **'My icons'**
  String get homeFitMyIcons;

  /// Screen reader name of an empty square in the Home Screen grid.
  ///
  /// In en, this message translates to:
  /// **'Empty'**
  String get homeFitCellEmpty;

  /// Screen reader name of a square with an app icon.
  ///
  /// In en, this message translates to:
  /// **'Icon'**
  String get homeFitCellIcon;

  /// Screen reader name of a square covered by a widget.
  ///
  /// In en, this message translates to:
  /// **'Widget'**
  String get homeFitCellWidget;

  /// Screen reader label of one square in the Home Screen grid. Tapping changes it.
  ///
  /// In en, this message translates to:
  /// **'Row {row}, column {column}: {kind}'**
  String homeFitCellLabel(int row, int column, String kind);

  /// Settings switch that turns readability tips on or off.
  ///
  /// In en, this message translates to:
  /// **'Readability tips'**
  String get settingsReadabilityTipsTitle;

  /// Subtitle of the Readability tips switch.
  ///
  /// In en, this message translates to:
  /// **'Show a tip when the clock or icons may be hard to read on a wallpaper.'**
  String get settingsReadabilityTipsBody;

  /// Option: upload a still image wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Photo'**
  String get uploadKindPhoto;

  /// Subtitle of the Photo option.
  ///
  /// In en, this message translates to:
  /// **'A still image'**
  String get uploadKindPhotoBody;

  /// Option: upload a short looping video wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Live'**
  String get uploadKindLive;

  /// Subtitle of the Live option.
  ///
  /// In en, this message translates to:
  /// **'A looping video, up to 15 seconds'**
  String get uploadKindLiveBody;

  /// Shown while the app reads the picked video and makes the poster frame.
  ///
  /// In en, this message translates to:
  /// **'Checking your video'**
  String get liveUploadChecking;

  /// Facts of the picked video: length in seconds, then the size in pixels.
  ///
  /// In en, this message translates to:
  /// **'{seconds} s · {width} × {height}'**
  String liveUploadFacts(String seconds, int width, int height);

  /// Error: the picked file is not an MP4 video.
  ///
  /// In en, this message translates to:
  /// **'Use an MP4 video. Prism can\'t read this file.'**
  String get liveUploadErrorFormat;

  /// Error: the video uses another codec, such as HEVC.
  ///
  /// In en, this message translates to:
  /// **'This video isn\'t in H.264. Export it as H.264 MP4, then try again.'**
  String get liveUploadErrorCodec;

  /// Error: the video is too long.
  ///
  /// In en, this message translates to:
  /// **'This clip is longer than 15 seconds. Trim it, then try again.'**
  String get liveUploadErrorTooLong;

  /// Error: the video file is too big.
  ///
  /// In en, this message translates to:
  /// **'This clip is larger than 20 MB. Use a shorter or smaller clip.'**
  String get liveUploadErrorTooLarge;

  /// Error: the video is landscape or square.
  ///
  /// In en, this message translates to:
  /// **'Use a portrait clip that is taller than it is wide.'**
  String get liveUploadErrorLandscape;

  /// Error: the video frame is too big.
  ///
  /// In en, this message translates to:
  /// **'This clip is larger than 1440 × 3200 pixels. Use a smaller clip.'**
  String get liveUploadErrorFrameSize;

  /// Error: the video is damaged or could not be read.
  ///
  /// In en, this message translates to:
  /// **'Prism couldn\'t read this video. Try another clip.'**
  String get liveUploadErrorUnreadable;

  /// Button: pick a different video after an error.
  ///
  /// In en, this message translates to:
  /// **'Choose another video'**
  String get liveUploadPickAnother;

  /// Badge on a wallpaper tile that is a looping video.
  ///
  /// In en, this message translates to:
  /// **'Live'**
  String get coreLiveBadge;

  /// Screen reader label of the Live badge.
  ///
  /// In en, this message translates to:
  /// **'Live wallpaper'**
  String get coreLiveBadgeSemantic;

  /// Button and screen reader label: start the silent video of a live wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Play video'**
  String get liveWallPlay;

  /// Button and screen reader label: pause the silent video of a live wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Pause video'**
  String get liveWallPause;

  /// Android button: set the video as a live wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Set live wallpaper'**
  String get liveWallSetLive;

  /// Shown while the app downloads the video before it opens the system preview.
  ///
  /// In en, this message translates to:
  /// **'Getting the video'**
  String get liveWallPreparing;

  /// Error after a failed live wallpaper set.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t set the live wallpaper. Try again.'**
  String get liveWallSetFailed;

  /// Title of the iPhone sheet with the options for a live wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Use this live wallpaper'**
  String get liveWallIosTitle;

  /// Body of the iPhone sheet.
  ///
  /// In en, this message translates to:
  /// **'iPhone can\'t use a video as a wallpaper. Save the video, or set the poster as a still wallpaper.'**
  String get liveWallIosBody;

  /// Button: save the video to Photos.
  ///
  /// In en, this message translates to:
  /// **'Save video'**
  String get liveWallSaveVideo;

  /// Message after the video is saved.
  ///
  /// In en, this message translates to:
  /// **'Video saved to Photos.'**
  String get liveWallSaveVideoDone;

  /// Error after a failed video save.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save the video. Allow Photos access in Settings, then try again.'**
  String get liveWallSaveVideoFailed;

  /// Android button on a live wallpaper when the phone cannot play it: sets a still image. Keep it short.
  ///
  /// In en, this message translates to:
  /// **'Set still image'**
  String get liveWallSetStill;

  /// Button: set the still poster frame as the wallpaper.
  ///
  /// In en, this message translates to:
  /// **'Set poster as wallpaper'**
  String get liveWallSetPoster;

  /// Review queue: the server has not checked the video yet.
  ///
  /// In en, this message translates to:
  /// **'Checking the video'**
  String get adminLiveChecking;

  /// Review queue: the server refused the video. The admin can only reject it.
  ///
  /// In en, this message translates to:
  /// **'The video failed the server check'**
  String get adminLiveFailed;

  /// Review queue: length of the live video in seconds.
  ///
  /// In en, this message translates to:
  /// **'Live · {seconds} s'**
  String adminLiveFacts(String seconds);

  /// Search filter sheet: heading over the filters that only Prism walls have.
  ///
  /// In en, this message translates to:
  /// **'Prism walls'**
  String get searchFilterPrismSection;

  /// Search filter: switch, and active filter chip, that hides Wallhaven and Pexels results.
  ///
  /// In en, this message translates to:
  /// **'Prism walls only'**
  String get searchFilterPrismOnly;

  /// Search filter sheet: subtitle of the Prism walls only switch.
  ///
  /// In en, this message translates to:
  /// **'Hide Wallhaven and Pexels results'**
  String get searchFilterPrismOnlySubtitle;

  /// Search filter chip: live walls, which are short looping videos.
  ///
  /// In en, this message translates to:
  /// **'Live'**
  String get searchKindLive;

  /// Search filter chip: walls that also have a wide desktop version.
  ///
  /// In en, this message translates to:
  /// **'Desktop version'**
  String get searchKindDesktop;

  /// Search filter chip: walls that come in colour variants, so one can be used by day and one by night.
  ///
  /// In en, this message translates to:
  /// **'Light and dark'**
  String get searchKindLightDark;

  /// Search: action that turns off every search filter.
  ///
  /// In en, this message translates to:
  /// **'Clear all'**
  String get searchFilterClearAll;

  /// Search: tooltip and screen reader label of the filter button with the number of filters that are on.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Filters} =1{Filters, 1 on} other{Filters, {count} on}}'**
  String searchFiltersCount(int count);

  /// Search results: one line under the active filters when a Prism wall kind filter (Live, Desktop version, Light and dark) is on.
  ///
  /// In en, this message translates to:
  /// **'Only Prism walls have these kinds, so Wallhaven and Pexels results are hidden.'**
  String get searchKindsPrismOnlyNote;

  /// Search results: tooltip of an active filter chip. A tap removes that filter.
  ///
  /// In en, this message translates to:
  /// **'Remove {filter}'**
  String searchRemoveFilter(String filter);

  /// Search discover: row that opens the live walls.
  ///
  /// In en, this message translates to:
  /// **'Live walls'**
  String get discoverLiveWallsTitle;

  /// Search discover: subtitle of the Live walls row.
  ///
  /// In en, this message translates to:
  /// **'Looping videos from Prism creators'**
  String get discoverLiveWallsSubtitle;

  /// Banner title for a weekly weekend coin event that multiplies ad rewards.
  ///
  /// In en, this message translates to:
  /// **'Weekend {multiplier}x'**
  String coinEventTitleWeekend(int multiplier);

  /// Banner title for a one-off coin event that multiplies ad rewards.
  ///
  /// In en, this message translates to:
  /// **'{multiplier}x coins'**
  String coinEventTitle(int multiplier);

  /// Banner body while a coin event is live. time is the local end time, like Sun 23:59.
  ///
  /// In en, this message translates to:
  /// **'Ads pay {multiplier}x coins until {time}.'**
  String coinEventLiveBody(int multiplier, String time);

  /// Banner body before a coin event starts. time is the local start time, like Sat 00:00.
  ///
  /// In en, this message translates to:
  /// **'Starts {time}. Ads will pay {multiplier}x coins.'**
  String coinEventNextBody(int multiplier, String time);

  /// Countdown to the end of a live coin event. time is a short duration, like 4d 2h.
  ///
  /// In en, this message translates to:
  /// **'Ends in {time}'**
  String coinEventEndsIn(String time);

  /// Countdown to the start of a coin event. time is a short duration, like 4d 2h.
  ///
  /// In en, this message translates to:
  /// **'Starts in {time}'**
  String coinEventStartsIn(String time);

  /// Short badge on the watch-ad row while a coin event is live, like 2x.
  ///
  /// In en, this message translates to:
  /// **'{multiplier}x'**
  String coinEventAdBadge(int multiplier);

  /// Screen reader label for the coin event badge on the watch-ad row.
  ///
  /// In en, this message translates to:
  /// **'{multiplier}x coin event'**
  String coinEventAdBadgeLabel(int multiplier);

  /// Coin history line for an ad paid during a weekend coin event. action is the base label, like Watched a video.
  ///
  /// In en, this message translates to:
  /// **'{action} · {multiplier}x weekend'**
  String coreCoinEventWeekend(String action, int multiplier);

  /// Coin history line for an ad paid during a one-off coin event. action is the base label, like Watched a video.
  ///
  /// In en, this message translates to:
  /// **'{action} · {multiplier}x event'**
  String coreCoinEventGeneric(String action, int multiplier);

  /// Creator fund section title on the creator stats page.
  ///
  /// In en, this message translates to:
  /// **'Creator fund'**
  String get creatorFundTitle;

  /// Explains how the weekly Creator fund share is calculated.
  ///
  /// In en, this message translates to:
  /// **'Each week, a pool of Prism Coins is shared among creators. Your share depends on how many people save, set, download, remix, and add your walls to folders.'**
  String get creatorFundAbout;

  /// Creator fund: coins earned last week.
  ///
  /// In en, this message translates to:
  /// **'{coins, plural, =1{You earned 1 coin last week} other{You earned {coins} coins last week}}'**
  String creatorFundPaid(int coins);

  /// Creator fund: the user's share of the fund as a percentage.
  ///
  /// In en, this message translates to:
  /// **'That is {share} of the fund.'**
  String creatorFundShare(String share);

  /// Creator fund is not running this week.
  ///
  /// In en, this message translates to:
  /// **'The Creator fund is not running right now.'**
  String get creatorFundOff;

  /// Creator fund: the fund is on, but last week's results are not ready yet.
  ///
  /// In en, this message translates to:
  /// **'Results for each week come out on Monday.'**
  String get creatorFundPending;

  /// Creator fund not qualified: no engagement last week.
  ///
  /// In en, this message translates to:
  /// **'No one engaged with your walls last week.'**
  String get creatorFundNoActivity;

  /// Creator fund not qualified: too few people engaged.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Last week, 1 person engaged with your walls. You need at least {min} to qualify.} other{Last week, {count} people engaged with your walls. You need at least {min} to qualify.}}'**
  String creatorFundFewUsers(int count, int min);

  /// Creator fund not qualified: share below the minimum payout.
  ///
  /// In en, this message translates to:
  /// **'{min, plural, =1{Your share last week was less than the minimum payout of 1 coin.} other{Your share last week was less than the minimum payout of {min} coins.}}'**
  String creatorFundSmallShare(int min);

  /// Creator fund not qualified: a wall was held for moderation review.
  ///
  /// In en, this message translates to:
  /// **'Last week does not count, because reports held one of your walls for review.'**
  String get creatorFundModeration;

  /// Creator fund not qualified: team account.
  ///
  /// In en, this message translates to:
  /// **'Prism team accounts are not part of the Creator fund.'**
  String get creatorFundTeam;

  /// Creator fund failed to load.
  ///
  /// In en, this message translates to:
  /// **'Unable to load the Creator fund. Check your connection and try again.'**
  String get creatorFundError;

  /// Coin history label for a Creator fund payout.
  ///
  /// In en, this message translates to:
  /// **'Creator fund'**
  String get coreCoinCreatorFund;

  /// Push notification title for a Creator fund payout.
  ///
  /// In en, this message translates to:
  /// **'{coins, plural, =1{You earned 1 coin from the Creator fund} other{You earned {coins} coins from the Creator fund}}'**
  String notifPushCreatorFundPaidTitle(int coins);

  /// Push notification body for a Creator fund payout.
  ///
  /// In en, this message translates to:
  /// **'See your share in Creator stats.'**
  String get notifPushCreatorFundPaidBody;

  /// No description provided for @creatorWallPriceTitle.
  ///
  /// In en, this message translates to:
  /// **'Sell this wall'**
  String get creatorWallPriceTitle;

  /// No description provided for @creatorWallPriceHelp.
  ///
  /// In en, this message translates to:
  /// **'Buyers pay once and keep the full-quality original. You get 70% of the coins.'**
  String get creatorWallPriceHelp;

  /// No description provided for @creatorWallPriceFree.
  ///
  /// In en, this message translates to:
  /// **'Free'**
  String get creatorWallPriceFree;

  /// No description provided for @creatorWallPriceOption.
  ///
  /// In en, this message translates to:
  /// **'{price} coins'**
  String creatorWallPriceOption(int price);

  /// No description provided for @creatorWallPriceSaved.
  ///
  /// In en, this message translates to:
  /// **'Price saved'**
  String get creatorWallPriceSaved;

  /// No description provided for @creatorWallPriceRemoved.
  ///
  /// In en, this message translates to:
  /// **'This wall is free now'**
  String get creatorWallPriceRemoved;

  /// No description provided for @creatorWallPriceFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save the price. Try again.'**
  String get creatorWallPriceFailed;

  /// No description provided for @creatorWallPriceIneligible.
  ///
  /// In en, this message translates to:
  /// **'You can sell walls when your email is verified, your account is 7 days old, and you have an approved wall.'**
  String get creatorWallPriceIneligible;

  /// No description provided for @creatorWallPriceNotOriginal.
  ///
  /// In en, this message translates to:
  /// **'Only your own original uploads can be sold.'**
  String get creatorWallPriceNotOriginal;

  /// No description provided for @creatorWallChipSemantics.
  ///
  /// In en, this message translates to:
  /// **'Premium wall, {price, plural, =1{1 coin} other{{price} coins}}'**
  String creatorWallChipSemantics(int price);

  /// No description provided for @creatorWallUnlockTitle.
  ///
  /// In en, this message translates to:
  /// **'Unlock this wall'**
  String get creatorWallUnlockTitle;

  /// No description provided for @creatorWallUnlockMessage.
  ///
  /// In en, this message translates to:
  /// **'Get the full-quality original. It is yours forever, on every device. {creatorName} gets 70% of the coins.'**
  String creatorWallUnlockMessage(String creatorName);

  /// No description provided for @creatorWallUnlockButton.
  ///
  /// In en, this message translates to:
  /// **'Unlock for {price, plural, =1{1 coin} other{{price} coins}}'**
  String creatorWallUnlockButton(int price);

  /// No description provided for @creatorWallBalance.
  ///
  /// In en, this message translates to:
  /// **'Your balance: {balance, plural, =1{1 coin} other{{balance} coins}}'**
  String creatorWallBalance(int balance);

  /// No description provided for @creatorWallShortBy.
  ///
  /// In en, this message translates to:
  /// **'You need {amount, plural, =1{1 more coin} other{{amount} more coins}}.'**
  String creatorWallShortBy(int amount);

  /// No description provided for @creatorWallGetCoins.
  ///
  /// In en, this message translates to:
  /// **'Get coins'**
  String get creatorWallGetCoins;

  /// No description provided for @creatorWallUnlockedTitle.
  ///
  /// In en, this message translates to:
  /// **'Unlocked'**
  String get creatorWallUnlockedTitle;

  /// No description provided for @creatorWallUnlockedMessage.
  ///
  /// In en, this message translates to:
  /// **'The original is yours. Download or set it any time.'**
  String get creatorWallUnlockedMessage;

  /// No description provided for @creatorWallUnlockedBadge.
  ///
  /// In en, this message translates to:
  /// **'Unlocked'**
  String get creatorWallUnlockedBadge;

  /// No description provided for @creatorWallDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get creatorWallDone;

  /// No description provided for @creatorWallPriceChanged.
  ///
  /// In en, this message translates to:
  /// **'The price changed to {price, plural, =1{1 coin} other{{price} coins}}. Check it and try again.'**
  String creatorWallPriceChanged(int price);

  /// No description provided for @creatorWallDailyLimit.
  ///
  /// In en, this message translates to:
  /// **'You reached today\'s unlock limit. Try again tomorrow.'**
  String get creatorWallDailyLimit;

  /// No description provided for @creatorWallPairLimit.
  ///
  /// In en, this message translates to:
  /// **'You unlocked 3 walls from {creatorName} today. Try again tomorrow.'**
  String creatorWallPairLimit(String creatorName);

  /// No description provided for @creatorWallCreatorLimit.
  ///
  /// In en, this message translates to:
  /// **'{creatorName} reached today\'s sales limit. Try again tomorrow.'**
  String creatorWallCreatorLimit(String creatorName);

  /// No description provided for @creatorWallBuyerTooNew.
  ///
  /// In en, this message translates to:
  /// **'Your account must be 7 days old to unlock walls.'**
  String get creatorWallBuyerTooNew;

  /// No description provided for @creatorWallBuyerIneligible.
  ///
  /// In en, this message translates to:
  /// **'Verify your email to unlock walls.'**
  String get creatorWallBuyerIneligible;

  /// No description provided for @creatorWallUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This wall is not for sale right now.'**
  String get creatorWallUnavailable;

  /// No description provided for @creatorWallUnlockFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not unlock the wall. You were not charged.'**
  String get creatorWallUnlockFailed;

  /// No description provided for @creatorWallNotEnoughCoins.
  ///
  /// In en, this message translates to:
  /// **'Not enough coins.'**
  String get creatorWallNotEnoughCoins;

  /// No description provided for @creatorStatsSalesTitle.
  ///
  /// In en, this message translates to:
  /// **'Sales'**
  String get creatorStatsSalesTitle;

  /// No description provided for @creatorStatsSalesUnlocks.
  ///
  /// In en, this message translates to:
  /// **'Unlocks'**
  String get creatorStatsSalesUnlocks;

  /// No description provided for @creatorStatsSalesCoins.
  ///
  /// In en, this message translates to:
  /// **'Coins earned'**
  String get creatorStatsSalesCoins;

  /// No description provided for @creatorStatsSalesEmpty.
  ///
  /// In en, this message translates to:
  /// **'No sales yet. Put a price on one of your walls to sell it.'**
  String get creatorStatsSalesEmpty;

  /// No description provided for @creatorStatsSalesWall.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 unlock} other{{count} unlocks}}, {coins, plural, =1{1 coin} other{{coins} coins}}'**
  String creatorStatsSalesWall(int count, int coins);

  /// No description provided for @coreCoinCreatorWallUnlock.
  ///
  /// In en, this message translates to:
  /// **'Creator wall'**
  String get coreCoinCreatorWallUnlock;

  /// No description provided for @coreCoinCreatorWallSale.
  ///
  /// In en, this message translates to:
  /// **'Wall sale'**
  String get coreCoinCreatorWallSale;

  /// No description provided for @coreCoinCreatorWallRefund.
  ///
  /// In en, this message translates to:
  /// **'Creator wall refund'**
  String get coreCoinCreatorWallRefund;

  /// No description provided for @coreCoinCreatorWallSaleReversal.
  ///
  /// In en, this message translates to:
  /// **'Wall sale reversed'**
  String get coreCoinCreatorWallSaleReversal;

  /// Title of the sheet that sells coin packs.
  ///
  /// In en, this message translates to:
  /// **'Get coins'**
  String get coinPacksTitle;

  /// Short line under the coin pack sheet title.
  ///
  /// In en, this message translates to:
  /// **'Spend coins on downloads, AI wallpapers, Drops and tips.'**
  String get coinPacksSubtitle;

  /// Coins in one pack.
  ///
  /// In en, this message translates to:
  /// **'{coins} coins'**
  String coinPacksCoins(int coins);

  /// Bonus coins a pack adds, as a percent.
  ///
  /// In en, this message translates to:
  /// **'+{percent}% bonus'**
  String coinPacksBonus(int percent);

  /// Accessibility label of one pack row.
  ///
  /// In en, this message translates to:
  /// **'Buy {coins} coins for {price}'**
  String coinPacksBuyLabel(int coins, String price);

  /// The coin packs could not load.
  ///
  /// In en, this message translates to:
  /// **'Coin packs did not load. Check your connection and try again.'**
  String get coinPacksLoadFailed;

  /// Button that loads the coin packs again.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get coinPacksRetry;

  /// No coin packs are for sale now.
  ///
  /// In en, this message translates to:
  /// **'No coin packs are for sale right now.'**
  String get coinPacksEmpty;

  /// The store purchase is in progress.
  ///
  /// In en, this message translates to:
  /// **'Waiting for the store…'**
  String get coinPacksPurchasing;

  /// The server is checking the purchase and adding coins.
  ///
  /// In en, this message translates to:
  /// **'Adding your coins…'**
  String get coinPacksVerifying;

  /// Coins were added after a purchase.
  ///
  /// In en, this message translates to:
  /// **'{coins} coins added. Your balance is {balance}.'**
  String coinPacksSuccess(int coins, int balance);

  /// The store has not confirmed the purchase yet.
  ///
  /// In en, this message translates to:
  /// **'Your purchase is pending. Your coins arrive when the store confirms it.'**
  String get coinPacksPending;

  /// Coins could not be added for a purchase.
  ///
  /// In en, this message translates to:
  /// **'We could not add coins for this purchase. If the store charged you, contact support in Settings.'**
  String get coinPacksFailed;

  /// A TestFlight or Play test purchase. The store took no money and the user gets no coins.
  ///
  /// In en, this message translates to:
  /// **'This was a test purchase. You were not charged, and no coins were added.'**
  String get coinPacksTestPurchase;

  /// Button that closes the coin pack sheet.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get coinPacksDone;

  /// Button that opens the coin pack sheet.
  ///
  /// In en, this message translates to:
  /// **'Buy coins'**
  String get coinPacksBuyCoins;

  /// Link from the coin pack sheet to the free ways to earn coins.
  ///
  /// In en, this message translates to:
  /// **'Earn coins for free in Rewards'**
  String get coinPacksEarnInRewards;

  /// Coin history label for a bought coin pack.
  ///
  /// In en, this message translates to:
  /// **'Coin pack'**
  String get coreCoinCoinPack;

  /// Coin history label for a refunded coin pack.
  ///
  /// In en, this message translates to:
  /// **'Coin pack refund'**
  String get coreCoinCoinPackRefund;

  /// A setup is a home screen design: wallpaper, icons, widgets and launcher together. Tab and page title.
  ///
  /// In en, this message translates to:
  /// **'Setups'**
  String get setupsTitle;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Explore'**
  String get setupsExplore;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Sort'**
  String get setupsSort;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Newest'**
  String get setupsSortNewest;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Most saved'**
  String get setupsSortSaved;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Phone'**
  String get setupsPhone;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Show setups for'**
  String get setupsPhoneTitle;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'iPhone'**
  String get setupsPlatformIphone;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Android'**
  String get setupsPlatformAndroid;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'All phones'**
  String get setupsPlatformAll;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Style'**
  String get setupsStyle;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Minimal'**
  String get setupsStyleMinimal;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get setupsStyleDark;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Soft'**
  String get setupsStyleSoft;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Colourful'**
  String get setupsStyleColourful;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Text only'**
  String get setupsStyleTextOnly;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Lots of widgets'**
  String get setupsStyleWidgets;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Style, up to two'**
  String get setupsStylePick;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Icons'**
  String get setupsIcons;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Default icons'**
  String get setupsIconsDefault;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Dark icons'**
  String get setupsIconsDark;

  /// The Clear icon look of iOS.
  ///
  /// In en, this message translates to:
  /// **'Clear icons'**
  String get setupsIconsClear;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Tinted icons'**
  String get setupsIconsTinted;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Shortcuts icons'**
  String get setupsIconsShortcuts;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Themed icons'**
  String get setupsIconsThemed;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'App names, no icons'**
  String get setupsIconsNone;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Search or type a name'**
  String get setupsIconsHintIphone;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Icon pack name'**
  String get setupsIconsHintAndroid;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Colour'**
  String get setupsColour;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Apps people use'**
  String get setupsApps;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Widget'**
  String get setupsWidget;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Widgets'**
  String get setupsWidgets;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Launcher'**
  String get setupsLauncher;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper'**
  String get setupsWallpaper;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Wallpapers'**
  String get setupsWallpapers;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'App, icon pack, name or creator'**
  String get setupsSearchHint;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'No setups found'**
  String get setupsSearchEmptyTitle;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Try an app name like KWGT, or a creator.'**
  String get setupsSearchEmptyBody;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Setups did not load'**
  String get setupsLoadError;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'No setups here yet'**
  String get setupsEmptyTitle;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Share your Home Screen and be the first.'**
  String get setupsEmptyBody;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Nobody has shared one like this for {phone}.'**
  String setupsEmptyPhoneBody(String phone);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Show all phones'**
  String get setupsShowAllPhones;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Setup of the week'**
  String get setupsWeek;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Setup of the week: {name} by {creator}'**
  String setupsWeekLabel(String name, String creator);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'{name} by {creator}, {phone}'**
  String setupsTileLabel(String name, String creator, String phone);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} setup} other{{count} setups}}'**
  String setupsCount(int count);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No saves yet} one{{count} save} other{{count} saves}}'**
  String setupsSaves(int count);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Save {name}'**
  String setupsSave(String name);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Remove {name} from saved'**
  String setupsUnsave(String name);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Sign in to save setups'**
  String get setupsSaveSignIn;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'That did not save. Try again.'**
  String get setupsSaveError;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'This setup is gone'**
  String get setupsGoneTitle;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Its creator may have removed it.'**
  String get setupsGoneBody;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Report setup'**
  String get setupsReport;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Block {name}'**
  String setupsBlock(String name);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Get this setup'**
  String get setupsGet;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Use the wallpaper'**
  String get setupsUseWallpaper;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'What\'s in it'**
  String get setupsParts;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Like this, for {phone}'**
  String setupsSimilarForPhone(String phone);

  /// Switch next to Lock: shows the Home Screen of a setup.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get setupsHome;

  /// Switch next to Home: shows the Lock Screen of a setup.
  ///
  /// In en, this message translates to:
  /// **'Lock'**
  String get setupsLock;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Home Screen'**
  String get setupsHomeScreen;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Lock Screen'**
  String get setupsLockScreen;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'{screen}, open full size'**
  String setupsOpenFull(String screen);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Made on {phone}'**
  String setupsMadeOn(String phone);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Made for {phone}'**
  String setupsMadeFor(String phone);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'The wallpaper works on your phone. The rest needs {phone}.'**
  String setupsOtherPhoneWallpaper(String phone);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'These parts need {phone}. Look below for setups that work on your phone.'**
  String setupsOtherPhoneNothing(String phone);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'App Store'**
  String get setupsAppStore;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Google Play'**
  String get setupsGooglePlay;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'{part}, comes with the phone'**
  String setupsBuiltIn(String part);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'{part}, on {store}'**
  String setupsInStore(String part, String store);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'The store did not open. Search for the app there.'**
  String get setupsStoreError;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper on Prism'**
  String get setupsWallOnPrism;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper by {creator}'**
  String setupsWallBy(String creator);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Another wallpaper'**
  String get setupsWallOther;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Not on Prism'**
  String get setupsWallNotOnPrism;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Setups with this wallpaper'**
  String get setupsWithWallpaper;

  /// Page title of the checklist that copies a setup.
  ///
  /// In en, this message translates to:
  /// **'Get the look'**
  String get setupsGetTheLook;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Finish {name}'**
  String setupsFinish(String name);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'{done} of {total} steps done'**
  String setupsStepsDone(int done, int total);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'{done} of {total} steps done. You can leave and come back.'**
  String setupsStepsDoneBody(int done, int total);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'All steps are done.'**
  String get setupsAllDone;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Setup progress'**
  String get setupsProgress;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Mark as done: {step}'**
  String setupsMarkDone(String step);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Mark as not done: {step}'**
  String setupsMarkNotDone(String step);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Set the wallpaper'**
  String get setupsStepWallpaper;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Open {name} and use it on your Home and Lock Screen.'**
  String setupsStepWallpaperHow(String name);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Open wallpaper'**
  String get setupsOpenWallpaper;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Install {name}'**
  String setupsStepLauncher(String name);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Then choose it as your home app in Settings.'**
  String get setupsStepLauncherHow;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Change your icons: {name}'**
  String setupsStepIcons(String name);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Touch and hold an empty spot, tap Edit, then Customize. Pick this look there.'**
  String get setupsStepIconsIphoneHow;

  /// Shortcuts is the Apple app.
  ///
  /// In en, this message translates to:
  /// **'In the Shortcuts app, make one shortcut for each app and add it to your Home Screen with a picture.'**
  String get setupsStepShortcutsHow;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Open the wallpaper and style settings of your phone or launcher, and turn it on there.'**
  String get setupsStepIconsAndroidHow;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Install the icon pack, then choose it in the settings of your launcher.'**
  String get setupsStepIconPackHow;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Add the widget: {name}'**
  String setupsStepWidget(String name);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Install the app, make the widget there, then place it on your Home Screen.'**
  String get setupsStepWidgetStoreHow;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Touch and hold an empty spot, tap Edit, then Add Widget, and search for it.'**
  String get setupsStepWidgetIphoneHow;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Touch and hold an empty spot, tap Widgets, then drag it to your Home Screen.'**
  String get setupsStepWidgetAndroidHow;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Open App Store'**
  String get setupsOpenAppStore;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Open Google Play'**
  String get setupsOpenGooglePlay;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'That\'s the look'**
  String get setupsDoneTitle;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Changed something? Show people your version.'**
  String get setupsDoneBody;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Setup'**
  String get setupsCreate;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Your Home Screen and what is on it'**
  String get setupsCreateBody;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Share your setup'**
  String get setupsShareTitle;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Fix your setup'**
  String get setupsFixTitle;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Step {step} of {total}'**
  String setupsStepOf(int step, int total);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get setupsNext;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Send for review'**
  String get setupsSend;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Add your screens'**
  String get setupsScreensTitle;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Tap anything you want to hide. It is blurred before anyone sees it.'**
  String get setupsScreensHide;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Take a screenshot of your Home Screen first. Press the side button and volume up.'**
  String get setupsScreensIphone;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Take a screenshot of your Home Screen first. Press power and volume down.'**
  String get setupsScreensAndroid;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Your screenshots stay on this phone until you send them. What you blur is sent only as a blur.'**
  String get setupsScreensPrivacy;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Choose a screenshot'**
  String get setupsChooseScreenshot;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Optional'**
  String get setupsOptional;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Add your Home Screen'**
  String get setupsAddHome;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Add your Lock Screen, optional'**
  String get setupsAddLock;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Change the Home Screen picture'**
  String get setupsReplaceHome;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Change the Lock Screen picture'**
  String get setupsReplaceLock;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Remove the Lock Screen'**
  String get setupsRemoveLock;

  /// Home screen setups. A square of the screenshot, for screen readers.
  ///
  /// In en, this message translates to:
  /// **'Blur row {row}, column {column}'**
  String setupsHideSquare(int row, int column);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Blur widget {number}'**
  String setupsHideWidget(int number);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'What\'s in it?'**
  String get setupsPartsTitle;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'People copy your setup from this list.'**
  String get setupsPartsBody;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'The last wallpaper you used from Prism. Tap to change it.'**
  String get setupsWallGuess;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Pick the one in your screenshot. These are the ones you set or downloaded.'**
  String get setupsWallPick;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Set or download a wallpaper in Prism and you can pick it here.'**
  String get setupsWallNoHistory;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper {number}'**
  String setupsWallNumber(int number);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Add your launcher'**
  String get setupsAddLauncher;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Launcher name'**
  String get setupsLauncherHint;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Add your icons'**
  String get setupsAddIcons;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Add a widget'**
  String get setupsAddWidget;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Which app is it from?'**
  String get setupsWidgetHint;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Prism sees {count} widget in your screenshot. Which app is it from?} other{Prism sees {count} widgets in your screenshot. Which apps are they from?}}'**
  String setupsWidgetsFound(int count);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Remove {name}'**
  String setupsRemovePart(String name);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Use \"{name}\"'**
  String setupsUseName(String name);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Comes with the phone'**
  String get setupsOnPhone;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'From the app store'**
  String get setupsFromStore;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Name it'**
  String get setupsNameTitle;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'People find setups by name, style and the apps you used.'**
  String get setupsNameBody;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get setupsName;

  /// Example name of a setup, shown in the empty name field.
  ///
  /// In en, this message translates to:
  /// **'Evening Post'**
  String get setupsNameHint;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Tip for people who copy it (optional)'**
  String get setupsNote;

  /// Label of the tip in the admin review of a home screen setup.
  ///
  /// In en, this message translates to:
  /// **'Tip'**
  String get setupsNoteFact;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Keep page two empty'**
  String get setupsNoteHint;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'A person checks every setup. You get a message in Prism with the decision.'**
  String get setupsReviewNote;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'{name} is in review'**
  String setupsSentTitle(String name);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'You get a message in Prism with the decision.'**
  String get setupsSentBody;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'See your uploads'**
  String get setupsSeeUploads;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Leave without sending?'**
  String get setupsLeaveTitle;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'What you added here is not kept.'**
  String get setupsLeaveBody;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Leave'**
  String get setupsLeave;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'That is not a phone screenshot in portrait. Pick another one.'**
  String get setupsErrorNotPhone;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'That picture is too small. Pick the original screenshot.'**
  String get setupsErrorTooSmall;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Prism could not open that picture. Pick another one.'**
  String get setupsErrorUnreadable;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'A name or note has a word that is not allowed. Change it and send again.'**
  String get setupsErrorText;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'You have 5 setups in review. Wait for one or withdraw it first.'**
  String get setupsErrorTooMany;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'You reached today\'s upload limit. Try again tomorrow.'**
  String get setupsErrorDaily;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'That wallpaper is no longer on Prism. Pick another one.'**
  String get setupsErrorWallGone;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Your setup was not sent. Check your connection and try again.'**
  String get setupsErrorSend;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'You have not shared a setup'**
  String get setupsMineEmptyTitle;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Share one and follow its review here.'**
  String get setupsMineEmptyBody;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Needs a change'**
  String get setupsNeedsChange;

  /// Section of setups that are public.
  ///
  /// In en, this message translates to:
  /// **'Live'**
  String get setupsLive;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'We message you when it is live.'**
  String get setupsReviewWait;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Fix it'**
  String get setupsFix;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Withdraw'**
  String get setupsWithdraw;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get setupsDelete;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Withdraw {name}?'**
  String setupsWithdrawTitle(String name);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Delete {name}?'**
  String setupsDeleteTitle(String name);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'This removes the setup and its screenshots. You cannot undo it.'**
  String get setupsDeleteBody;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'The setup is still there. Check your connection and try again.'**
  String get setupsDeleteError;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'No setups saved'**
  String get setupsSavedEmptyTitle;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Tap the heart on a setup to keep it here.'**
  String get setupsSavedEmptyBody;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Browse setups'**
  String get setupsBrowse;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Setup'**
  String get setupsContentType;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'New setups wait here for your decision.'**
  String get setupsAdminEmpty;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Setup approved'**
  String get setupsAdminApproved;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Reject setup'**
  String get setupsAdminReject;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Take down'**
  String get setupsAdminTakeDown;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Open setup'**
  String get setupsAdminOpen;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'Your setup is live'**
  String get notifPushSetupApprovedTitle;

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'People can now find \"{setupName}\" in Setups.'**
  String notifPushSetupApprovedBody(String setupName);

  /// Home screen setups.
  ///
  /// In en, this message translates to:
  /// **'\"{setupName}\" needs a change'**
  String notifPushSetupRejectedTitle(String setupName);
}

class _AppLocalizationsDelegate extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) => <String>['de', 'en', 'es', 'hi', 'id', 'pt'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when language+country codes are specified.
  switch (locale.languageCode) {
    case 'pt':
      {
        switch (locale.countryCode) {
          case 'BR':
            return AppLocalizationsPtBr();
        }
        break;
      }
  }

  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'de':
      return AppLocalizationsDe();
    case 'en':
      return AppLocalizationsEn();
    case 'es':
      return AppLocalizationsEs();
    case 'hi':
      return AppLocalizationsHi();
    case 'id':
      return AppLocalizationsId();
    case 'pt':
      return AppLocalizationsPt();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
