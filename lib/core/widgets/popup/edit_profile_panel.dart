import 'dart:async';
import 'dart:io';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/auth/google_profile_sync.dart';
import 'package:Prism/auth/user_model.dart';
import 'package:Prism/core/account/username_service.dart';
import 'package:Prism/core/analytics/analytics_error_code.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/constants/profile_links.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_runtime.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/profile/profile_link_type_label.dart';
import 'package:Prism/core/startup/firebase_init.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/data/upload/github_content_api.dart';
import 'package:Prism/data/upload/upload_image_encoder.dart';
import 'package:Prism/env/env.dart';
import 'package:Prism/features/public_profile/views/widgets/edit_profile_header.dart';
import 'package:Prism/features/public_profile/views/widgets/edit_profile_link_field.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:auto_route/auto_route.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as path;

/// `profile_<uid>_<epochMs>_<basename>`: unique per user and per upload, and matches `isProfileAssetPath` for direct
/// presigned R2 uploads (`requestOwnedUploadUrl` with `purpose: 'profile'`).
@visibleForTesting
String uploadFileName(String uid, String basename, {int? epochMs}) =>
    'profile_${uid}_${epochMs ?? DateTime.now().millisecondsSinceEpoch}_$basename';

/// Encodes and uploads a profile avatar or cover as EXIF-stripped WebP under a unique path with `purpose: 'profile'`.
@visibleForTesting
Future<String> uploadProfileImage({
  required File file,
  required int minWidth,
  required String ownerId,
  required bool Function() ownsSession,
  Future<EncodedUploadImage> Function(File file, {required int minWidth}) encode = encodeUploadWebpFile,
  GitHubContentApi? githubApi,
  int? epochMs,
}) async {
  final EncodedUploadImage encoded = await encode(file, minWidth: minWidth);
  if (!ownsSession()) throw StateError('The profile session changed during image compression.');
  final String rawBasename = path.basename(file.path);
  final String basename = encoded.format == CompressFormat.webp ? webpUploadBasename(rawBasename) : rawBasename;
  final String fileName = uploadFileName(ownerId, basename, epochMs: epochMs);
  final GitHubContent value = await (githubApi ?? GitHubContentApi()).putBinaryFile(
    repo: Env.normalize(Env.ghRepoWalls),
    message: fileName,
    bytes: encoded.bytes,
    path: fileName,
    purpose: 'profile',
  );
  final String? downloadUrl = value.downloadUrl;
  if (downloadUrl == null || downloadUrl.isEmpty) {
    throw StateError('The profile upload returned no download URL.');
  }
  return downloadUrl;
}

/// The photo on the signed-in Firebase user. Google sign-in keeps it equal to the Google account photo.
@visibleForTesting
String? Function() signedInAccountPhoto = () =>
    FirebaseInit.hasDefaultApp ? FirebaseAuth.instance.currentUser?.photoURL : null;

@RoutePage(name: 'EditProfilePanelRoute')
class EditProfilePanel extends StatefulWidget {
  const EditProfilePanel({super.key});

  @override
  _EditProfilePanelState createState() => _EditProfilePanelState();
}

class _EditProfilePanelState extends State<EditProfilePanel> {
  String get _usernameRule => context.l10n.coreEditUsernameRule(minUsernameLength);

  final TextEditingController linkController = TextEditingController();
  late TextEditingController bioController;
  late TextEditingController usernameController;
  late TextEditingController nameController;
  bool isLoading = false;
  bool pfpEdit = false;
  bool coverEdit = false;
  bool usernameEdit = false;
  bool nameEdit = false;
  bool bioEdit = false;
  bool linkEdit = false;
  bool enabled = false;
  bool? available;
  String? _usernameError;

  /// The rejected text per link kind. A kind stays here until its field is valid or empty.
  final Map<String, String> _invalidLinks = <String, String>{};
  bool isCheckingUsername = false;
  Timer? _usernameDebounce;
  int _usernameCheckId = 0;
  File? _pfp;
  File? _cover;
  final picker2 = ImagePicker();
  bool _picking = false;
  Future<void> _fieldMutationTail = Future<void>.value();

  /// Active and succeeded edits of each profile field, oldest to newest, across panels. A save can outlive its panel,
  /// so it checks the newest edit before it writes and leaves out a field that a reopened panel changed since.
  static final Map<String, List<int>> _latestEdit = <String, List<int>>{};
  static int _editCount = 0;

  static int _latestOf(String field) => _latestEdit[field]?.lastOrNull ?? 0;

  /// Makes a new edit the newest one of [fields]. When it fails, `release` removes it so any older save that still runs
  /// can take over again, even when another edit failed before it.
  static ({int edit, VoidCallback release}) _markEdited(Iterable<String> fields) {
    final int edit = ++_editCount;
    final Set<String> unique = fields.toSet();
    for (final String field in unique) {
      (_latestEdit[field] ??= <int>[]).add(edit);
    }
    return (
      edit: edit,
      release: () {
        for (final String field in unique) {
          final List<int>? stack = _latestEdit[field];
          if (stack == null) continue;
          stack.remove(edit);
          if (stack.isEmpty) _latestEdit.remove(field);
        }
      },
    );
  }

  static void _pruneOlderEdits(Iterable<String> fields, int edit) {
    for (final String field in fields) {
      _latestEdit[field]?.removeWhere((int id) => id < edit);
    }
  }

  /// The username claim that runs now. The next one waits for it, so the last name submitted is the one the server keeps.
  static Future<void>? _runningClaim;

  static Future<String> _claimUsername(String username, {required bool Function() ownsSession}) async {
    while (_runningClaim != null) {
      await _runningClaim;
    }
    if (!ownsSession()) throw StateError('The profile session changed before the username claim.');
    final Completer<void> done = Completer<void>();
    _runningClaim = done.future;
    try {
      return await UsernameService.instance.claim(username, ownsSession: ownsSession);
    } finally {
      _runningClaim = null;
      done.complete();
    }
  }

  /// The server-held and last locally shown value for each field with a write in flight, by owner and field.
  /// Overlapping saves and removals share it, so rollbacks and late completions never restore a failed write's value.
  static final Map<(String, String), ({int writes, String? saved, String? shown})> _inFlight =
      <(String, String), ({int writes, String? saved, String? shown})>{};

  static void _enterFlight(String ownerId, String field, String? before) {
    final ({int writes, String? saved, String? shown})? other = _inFlight[(ownerId, field)];
    _inFlight[(ownerId, field)] = (
      writes: (other?.writes ?? 0) + 1,
      saved: other == null ? before : other.saved,
      shown: other == null ? before : other.shown,
    );
  }

  static void _updateFlightShown(String ownerId, String field, String? shown) {
    final ({int writes, String? saved, String? shown})? flight = _inFlight[(ownerId, field)];
    if (flight != null) {
      _inFlight[(ownerId, field)] = (writes: flight.writes, saved: flight.saved, shown: shown);
    }
  }

  static ({String? prevSaved, String? saved, String? shown}) _settleFlight(
    String ownerId,
    String field, {
    required bool written,
    String? value,
  }) {
    final ({int writes, String? saved, String? shown}) flight = _inFlight.remove((ownerId, field))!;
    final String? saved = written ? value : flight.saved;
    if (flight.writes > 1) {
      _inFlight[(ownerId, field)] = (writes: flight.writes - 1, saved: saved, shown: flight.shown);
    }
    return (prevSaved: flight.saved, saved: saved, shown: flight.shown);
  }

  /// Whether a failed [edit] must put [field] back: nothing newer took it over, or the newer edit has shown nothing yet.
  /// Call it after [_settleFlight].
  static bool _mustRestore(String ownerId, String field, int edit) =>
      _latestOf(field) == edit || !_inFlight.containsKey((ownerId, field));

  static String _linkField(String name) => 'links.$name';

  final String _ownerId = app_state.prismUser.id;
  late final Map<String, String> _linkValues = <String, String>{
    for (final ProfileLinkKind kind in profileLinkKinds) kind.name: app_state.prismUser.links[kind.name] ?? '',
  };

  /// The link kinds typed in this panel. Only these are sent, so an older value here never undoes a newer save.
  final Set<String> _touchedLinks = <String>{};
  ProfileLinkKind _link = profileLinkKinds.firstWhere((kind) => kind.name == customLinkName);

  @override
  void initState() {
    bioController = TextEditingController(text: app_state.prismUser.bio);
    usernameController = TextEditingController(text: app_state.prismUser.username);
    nameController = TextEditingController(text: app_state.prismUser.name);
    linkController.text = _linkValues[_link.name] ?? '';
    super.initState();
  }

  @override
  void dispose() {
    _usernameDebounce?.cancel();
    linkController.dispose();
    bioController.dispose();
    usernameController.dispose();
    nameController.dispose();
    super.dispose();
  }

  Future<void> _pickImage(ValueSetter<File> onPicked) async {
    if (_picking) return;
    _picking = true;
    PrismHaptics.tap();
    try {
      final pickedFile = await picker2.pickImage(source: ImageSource.gallery);
      if (pickedFile != null && mounted) {
        setState(() => onPicked(File(pickedFile.path)));
      }
    } on PlatformException catch (error) {
      // already_active means another screen has the gallery open, and the user is choosing there.
      if (error.code != 'already_active') rethrow;
    } finally {
      _picking = false;
    }
  }

  /// Uploads [file] under a name no other user or upload can share and returns its download URL.
  Future<String> _uploadImage(
    File file, {
    required int minWidth,
    required String ownerId,
    required bool Function() ownsSession,
  }) => uploadProfileImage(file: file, minWidth: minWidth, ownerId: ownerId, ownsSession: ownsSession);

  /// Asks before removing [removeWhat], then runs [remove].
  Future<void> _confirmRemove(Future<void> Function() remove, String removeWhat, {String? title}) async {
    final AppLocalizations l10n = context.l10n;
    final bool ok = await showPrismConfirm(
      context,
      title: title ?? l10n.coreEditRemoveTitle(removeWhat),
      message: l10n.corePopupCannotUndo,
      confirmLabel: l10n.coreEditRemoveConfirm,
      destructive: true,
    );
    if (ok && mounted) await remove();
  }

  /// Runs a field removal optimistically at 0ms, serializes the Firestore write, and rolls back on failure.
  Future<void> _runOptimisticRemoval({
    required String field,
    required Map<String, dynamic> Function() buildFirestoreData,
    required String sourceTag,
    required VoidCallback applyOptimistic,
    required void Function(String? saved, bool restoredUser) rollback,
  }) async {
    final String ownerId = _ownerId;
    bool ownsSession() => ownerId.isNotEmpty && app_state.prismUser.loggedIn && app_state.prismUser.id == ownerId;
    if (!ownsSession()) return;
    final AppLocalizations l10n = context.l10n;
    final Future<void> previous = _fieldMutationTail;
    final Completer<void> done = Completer<void>();
    _fieldMutationTail = done.future;
    final String? before = _readField(app_state.prismUser, field);
    final (:int edit, :VoidCallback release) = _markEdited(<String>[field]);
    _enterFlight(ownerId, field, before);
    String? after = before;

    try {
      if (mounted) {
        setState(applyOptimistic);
      } else {
        applyOptimistic();
      }
      after = _readField(app_state.prismUser, field);
      _updateFlightShown(ownerId, field, after);
      unawaited(app_state.persistPrismUser());

      await previous;
      if (!ownsSession()) {
        _settleFlight(ownerId, field, written: false);
        release();
        return;
      }
      await firestoreClient.updateDoc(FirebaseCollections.usersV2, ownerId, buildFirestoreData(), sourceTag: sourceTag);
    } catch (e) {
      logger.d(e.toString());
      final ({String? prevSaved, String? saved, String? shown}) flight = _settleFlight(ownerId, field, written: false);
      try {
        if (ownsSession()) {
          final PrismUsersV2 user = app_state.prismUser;
          final String? current = _readField(user, field);
          final bool restoreUser = _mustRestore(ownerId, field, edit) && (current == after || current == flight.shown);
          void restore() {
            if (restoreUser) {
              _writeField(user, field, flight.saved);
              _updateFlightShown(ownerId, field, flight.saved);
            }
            if (mounted) rollback(flight.saved, restoreUser);
          }

          if (mounted) {
            setState(restore);
          } else {
            restore();
          }
          if (restoreUser) unawaited(app_state.persistPrismUser());
          toasts.error(l10n.coreProfileSaveFailed);
        }
      } finally {
        release();
      }
      return;
    } finally {
      done.complete();
    }
    final ({String? prevSaved, String? saved, String? shown}) flight = _settleFlight(
      ownerId,
      field,
      written: true,
      value: after,
    );
    _pruneOlderEdits(<String>[field], edit);
    if (ownsSession() && _latestOf(field) == edit) {
      final PrismUsersV2 user = app_state.prismUser;
      final String? current = _readField(user, field);
      if (current == before || current == flight.prevSaved || current == flight.shown) {
        if (current != after) {
          _writeField(user, field, after);
          unawaited(app_state.persistPrismUser());
        }
        _updateFlightShown(ownerId, field, after);
      }
    }
  }

  /// Puts back the Google account photo, or the placeholder when there is none. Later Google sign-ins keep it current.
  /// The custom photo stays when the write fails.
  Future<void> _removePhoto() {
    final String photo = photoOrPlaceholder(signedInAccountPhoto());
    return _runOptimisticRemoval(
      field: 'profilePhoto',
      buildFirestoreData: () => <String, dynamic>{'profilePhoto': photo},
      sourceTag: 'profile.edit.removePhoto',
      applyOptimistic: () => app_state.prismUser.profilePhoto = photo,
      rollback: (_, _) {},
    );
  }

  Future<void> _removeCover() {
    final File? previousFile = _cover;
    final bool previousEdit = coverEdit;
    return _runOptimisticRemoval(
      field: 'coverPhoto',
      buildFirestoreData: () => <String, dynamic>{'coverPhoto': null},
      sourceTag: 'profile.edit.removeCoverPhoto',
      applyOptimistic: () {
        _cover = null;
        coverEdit = false;
        app_state.prismUser.coverPhoto = null;
      },
      rollback: (_, bool restoredUser) {
        if (!restoredUser) return;
        _cover = previousFile;
        coverEdit = previousEdit;
      },
    );
  }

  Future<void> _clearBio() {
    final String previousText = bioController.text;
    final bool previousEdit = bioEdit;
    return _runOptimisticRemoval(
      field: 'bio',
      buildFirestoreData: () => <String, dynamic>{'bio': ''},
      sourceTag: 'profile.edit.clearBio',
      applyOptimistic: () {
        bioController.text = '';
        bioEdit = false;
        app_state.prismUser.bio = '';
      },
      rollback: (String? saved, bool restoredUser) {
        if (!restoredUser) return;
        if (bioController.text.isEmpty) bioController.text = previousEdit ? previousText : (saved ?? '');
        bioEdit = previousEdit;
      },
    );
  }

  Future<void> _removeLink() {
    final String linkName = _link.name;
    final bool previousTouched = _touchedLinks.contains(linkName);
    final String previousValue = _linkValues[linkName] ?? '';
    final String? previousInvalid = _invalidLinks[linkName];
    final String previousText = linkController.text;
    return _runOptimisticRemoval(
      field: _linkField(linkName),
      // Build the payload right before sending so any earlier failed removal rollback is reflected.
      buildFirestoreData: () => <String, dynamic>{'links': Map<String, String>.from(app_state.prismUser.links)},
      sourceTag: 'profile.edit.removeLink',
      applyOptimistic: () {
        linkController.text = '';
        _linkValues[linkName] = '';
        _touchedLinks.remove(linkName);
        _invalidLinks.remove(linkName);
        final Map<String, String> nextLinks = Map<String, String>.from(app_state.prismUser.links)..remove(linkName);
        app_state.prismUser.links = nextLinks;
        linkEdit = _editedLinks().isNotEmpty;
      },
      rollback: (String? saved, bool restoredUser) {
        if (!restoredUser) return;
        if ((_linkValues[linkName] ?? '').isEmpty) {
          _linkValues[linkName] = previousTouched ? previousValue : (saved ?? '');
          if (previousTouched) _touchedLinks.add(linkName);
          if (previousInvalid != null) _invalidLinks[linkName] = previousInvalid;
          if (_link.name == linkName) {
            linkController.text = previousTouched || previousInvalid != null ? previousText : (saved ?? '');
          }
        }
        linkEdit = _editedLinks().isNotEmpty;
      },
    );
  }

  Future<bool> _isUsernameAvailable(String username) {
    return UsernameService.instance.isAvailable(username, app_state.prismUser.id);
  }

  bool get _hasChanges {
    final bool usernameOk = !usernameEdit || (enabled && available == true && !isCheckingUsername);
    return (usernameEdit || pfpEdit || bioEdit || linkEdit || coverEdit || nameEdit) &&
        usernameOk &&
        _invalidLinks.isEmpty;
  }

  bool get _hasUnsavedChanges =>
      pfpEdit || bioEdit || linkEdit || coverEdit || nameEdit || usernameEdit || _invalidLinks.isNotEmpty;

  Map<String, String> _editedLinks() => <String, String>{
    for (final MapEntry<String, String>(key: name, :value) in _linkValues.entries)
      if (value.isNotEmpty && _touchedLinks.contains(name)) name: value,
  };

  static String _fieldsChanged(Iterable<String> updateKeys, {bool username = false}) => (<String>[
    for (final String key in updateKeys)
      switch (key) {
        'coverPhoto' => 'cover',
        'profilePhoto' => 'photo',
        _ => key,
      },
    if (username) 'username',
  ]..sort()).join(',');

  Future<void> _saveProfile() async {
    final AppLocalizations l10n = context.l10n;
    if (usernameEdit && available != true) {
      toasts.error(l10n.coreChooseUsername);
      return;
    }

    // Everything the save needs is read here. It can outlive the panel, so nothing after the first await may read the
    // controllers or the edit flags.
    final String ownerId = _ownerId;
    // A session refresh can replace the user object of the same account, so compare the id.
    bool ownsSession() => ownerId.isNotEmpty && app_state.prismUser.loggedIn && app_state.prismUser.id == ownerId;
    if (!ownsSession()) return;
    final String? username = usernameEdit && usernameController.text.length >= minUsernameLength
        ? usernameController.text
        : null;
    final File? photo = pfpEdit ? _pfp : null;
    final File? cover = coverEdit ? _cover : null;
    final String? bio = bioEdit ? bioController.text : null;
    final String? name = nameEdit && nameController.text.isNotEmpty ? nameController.text : null;
    final Map<String, String>? links = linkEdit ? _editedLinks() : null;
    final (:int edit, :VoidCallback release) = _markEdited(<String>[
      if (photo != null) 'profilePhoto',
      if (cover != null) 'coverPhoto',
      if (bio != null) 'bio',
      if (name != null) 'name',
      ...?links?.keys.map(_linkField),
    ]);

    // Text-only saves (name, bio, links) apply optimistically at 0ms, pop immediately, and sync in the background
    // with automatic rollback on failure.
    if (username == null && photo == null && cover == null) {
      _saveText(
        edit: edit,
        release: release,
        bio: bio,
        name: name,
        links: links,
        ownerId: ownerId,
        ownsSession: ownsSession,
        l10n: l10n,
      );
      return;
    }

    bool isLatest(String field) => _latestOf(field) == edit;

    // What this save set out to change. Once [updates] is complete it holds what the save writes instead, because a
    // newer save can take over a field while the username claim and the uploads run.
    String fieldsChanged = _fieldsChanged(<String>[
      if (photo != null) 'profilePhoto',
      if (cover != null) 'coverPhoto',
      if (bio != null) 'bio',
      if (name != null) 'name',
      if (links != null && links.isNotEmpty) 'links',
    ], username: username != null);

    setState(() => isLoading = true);
    try {
      if (username != null) {
        final String claimed = await _claimUsername(username, ownsSession: ownsSession);
        if (!ownsSession()) {
          release();
          return;
        }
        app_state.prismUser.username = claimed;
        await app_state.persistPrismUser();
        if (!ownsSession()) {
          release();
          return;
        }
        if (mounted) {
          usernameController.text = claimed;
          usernameEdit = false;
          available = null;
        }
      }
      String? photoUrl;
      if (photo != null && isLatest('profilePhoto')) {
        photoUrl = await _uploadImage(photo, minWidth: 400, ownerId: ownerId, ownsSession: ownsSession);
        if (!ownsSession()) {
          release();
          return;
        }
      }
      String? coverUrl;
      if (cover != null && isLatest('coverPhoto')) {
        coverUrl = await _uploadImage(cover, minWidth: 1080, ownerId: ownerId, ownsSession: ownsSession);
        if (!ownsSession()) {
          release();
          return;
        }
      }

      final Map<String, String> latestLinks = <String, String>{
        for (final MapEntry<String, String>(key: kind, :value) in (links ?? const <String, String>{}).entries)
          if (isLatest(_linkField(kind))) kind: value,
      };
      final Map<String, Object> fields = <String, Object>{
        if (photoUrl != null && isLatest('profilePhoto')) 'profilePhoto': photoUrl,
        if (coverUrl != null && isLatest('coverPhoto')) 'coverPhoto': coverUrl,
        if (bio != null && isLatest('bio')) 'bio': bio,
        if (name != null && isLatest('name')) 'name': name,
        if (latestLinks.isNotEmpty) 'links': latestLinks,
      };
      fieldsChanged = _fieldsChanged(fields.keys, username: username != null);
      if (fields.isNotEmpty) {
        await _writeFields(fields, edit: edit, ownerId: ownerId, ownsSession: ownsSession);
        if (!ownsSession()) return;
      }

      // Empty when newer saves took over every field. They report their own result.
      if (fieldsChanged.isNotEmpty) {
        unawaited(analytics.track(ProfileSavedEvent(fieldsChanged: fieldsChanged, result: BinaryResultValue.success)));
        unawaited(CoinsService.instance.maybeAwardProfileCompletion());
      }
      if (mounted) {
        // The panel stays mounted while it animates out, or under a newer screen. A pop would then close another screen.
        if (ModalRoute.of(context)?.isCurrent ?? false) {
          Navigator.pop(context);
        } else {
          // Everything is saved, so Back must not ask about it when the user returns to the panel.
          pfpEdit = coverEdit = usernameEdit = nameEdit = bioEdit = linkEdit = false;
          _pfp = _cover = null;
          available = null;
          _touchedLinks.clear();
        }
        toasts.success(l10n.coreProfileUpdated);
      }
    } catch (e) {
      logger.d(e.toString());
      release();
      if (!ownsSession()) return;
      unawaited(
        analytics.track(
          ProfileSavedEvent(
            fieldsChanged: fieldsChanged,
            result: BinaryResultValue.failure,
            errorCode: analyticsErrorCode(e),
          ),
        ),
      );
      if (mounted) toasts.error(l10n.coreProfileSaveFailed);
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  void _saveText({
    required int edit,
    required VoidCallback release,
    required String? bio,
    required String? name,
    required Map<String, String>? links,
    required String ownerId,
    required bool Function() ownsSession,
    required AppLocalizations l10n,
  }) {
    final Map<String, Object> fields = <String, Object>{'bio': ?bio, 'name': ?name, 'links': ?links};
    if (fields.isEmpty) {
      Navigator.pop(context);
      return;
    }
    final String fieldsChanged = _fieldsChanged(fields.keys);

    unawaited(() async {
      try {
        await _writeFields(fields, edit: edit, ownerId: ownerId, ownsSession: ownsSession);
        if (!ownsSession()) return;
        unawaited(analytics.track(ProfileSavedEvent(fieldsChanged: fieldsChanged, result: BinaryResultValue.success)));
        unawaited(CoinsService.instance.maybeAwardProfileCompletion());
      } catch (e) {
        logger.d(e.toString());
        release();
        // Another account is active now, so this result is not its event.
        if (!ownsSession()) return;
        unawaited(
          analytics.track(
            ProfileSavedEvent(
              fieldsChanged: fieldsChanged,
              result: BinaryResultValue.failure,
              errorCode: analyticsErrorCode(e),
            ),
          ),
        );
        toasts.error(l10n.coreProfileSaveFailed);
      }
    }());

    Navigator.pop(context);
    toasts.success(l10n.coreProfileUpdated);
  }

  /// Shows [fields] on the signed-in user at once, writes them, and puts the old values back when the write fails.
  /// `links` holds only the edited kinds. A field that a newer edit took over, or that changed since, is left alone.
  static Future<void> _writeFields(
    Map<String, Object> fields, {
    required int edit,
    required String ownerId,
    required bool Function() ownsSession,
  }) async {
    final Map<String, String> links = fields['links'] as Map<String, String>? ?? const <String, String>{};
    final Map<String, String?> values = <String, String?>{
      for (final MapEntry<String, Object>(:key, :value) in fields.entries)
        if (key != 'links') key: value as String,
      for (final MapEntry<String, String>(:key, :value) in links.entries) _linkField(key): value,
    };
    final Map<String, String?> before = <String, String?>{
      for (final String field in values.keys) field: _readField(app_state.prismUser, field),
    };
    for (final String field in values.keys) {
      _enterFlight(ownerId, field, before[field]);
    }
    // A session refresh can replace the user object, so each call reads it again.
    void applyIf(bool Function(String field, String? current) match, Map<String, String?> to, {bool restore = false}) {
      final PrismUsersV2 user = app_state.prismUser;
      bool changed = false;
      for (final String field in values.keys) {
        final String? current = _readField(user, field);
        final String? next = to[field];
        final bool owns = restore ? _mustRestore(ownerId, field, edit) : _latestOf(field) == edit;
        if (owns && match(field, current)) {
          if (current != next) {
            _writeField(user, field, next);
            changed = true;
          }
          _updateFlightShown(ownerId, field, next);
        }
      }
      if (changed) unawaited(app_state.persistPrismUser());
    }

    try {
      applyIf((String field, String? current) => current == before[field], values);
      await firestoreClient.updateDoc(FirebaseCollections.usersV2, ownerId, <String, dynamic>{
        ...fields,
        if (fields.containsKey('links')) 'links': <String, String>{...app_state.prismUser.links, ...links},
      }, sourceTag: 'profile.edit.save');
    } catch (_) {
      final Map<String, ({String? prevSaved, String? saved, String? shown})> settled =
          <String, ({String? prevSaved, String? saved, String? shown})>{
            for (final String field in values.keys) field: _settleFlight(ownerId, field, written: false),
          };
      if (ownsSession()) {
        applyIf(
          (String field, String? current) => current == values[field] || current == settled[field]!.shown,
          settled.map(
            (String field, ({String? prevSaved, String? saved, String? shown}) s) =>
                MapEntry<String, String?>(field, s.saved),
          ),
          restore: true,
        );
      }
      rethrow;
    }
    final Map<String, ({String? prevSaved, String? saved, String? shown})> settled =
        <String, ({String? prevSaved, String? saved, String? shown})>{
          for (final MapEntry<String, String?>(:key, :value) in values.entries)
            key: _settleFlight(ownerId, key, written: true, value: value),
        };
    _pruneOlderEdits(values.keys, edit);
    // A refresh or failed newer write during the write can bring an older value back.
    if (ownsSession()) {
      applyIf(
        (String field, String? current) =>
            current == before[field] || current == settled[field]!.prevSaved || current == settled[field]!.shown,
        values,
      );
    }
  }

  static String? _readField(PrismUsersV2 user, String field) => switch (field) {
    'profilePhoto' => user.profilePhoto,
    'coverPhoto' => user.coverPhoto,
    'bio' => user.bio,
    'name' => user.name,
    _ => user.links[field.substring(_linkField('').length)],
  };

  static void _writeField(PrismUsersV2 user, String field, String? value) {
    switch (field) {
      case 'profilePhoto':
        user.profilePhoto = value!;
      case 'coverPhoto':
        user.coverPhoto = value;
      case 'bio':
        user.bio = value!;
      case 'name':
        user.name = value!;
      default:
        final String kind = field.substring(_linkField('').length);
        user.links = <String, String>{
          for (final MapEntry<String, String>(:key, value: link) in user.links.entries)
            if (key != kind) key: link,
          kind: ?value,
        };
    }
  }

  void _onUsernameChanged(String value) {
    _usernameDebounce?.cancel();
    final bool longEnough = value.length >= minUsernameLength;
    final bool validChars = RegExp(r'^\w{1,30}$').hasMatch(value);
    final bool allCaps = isAllCapsUsername(value);
    final bool valid = longEnough && validChars && !allCaps;
    final int checkId = ++_usernameCheckId;
    setState(() {
      enabled = valid;
      available = null;
      _usernameError = value.isEmpty || value == app_state.prismUser.username
          ? null
          : !longEnough
          ? context.l10n.coreEditUsernameMinLength(minUsernameLength)
          : !validChars
          ? context.l10n.coreEditUsernameChars
          : allCaps
          ? context.l10n.coreEditUsernameAllCaps
          : null;
      isCheckingUsername = valid && value != app_state.prismUser.username;
      usernameEdit = value.isNotEmpty && value != app_state.prismUser.username;
    });
    if (!isCheckingUsername) return;
    _usernameDebounce = Timer(const Duration(milliseconds: 400), () async {
      bool? isAvailable;
      try {
        isAvailable = await _isUsernameAvailable(value);
      } catch (e) {
        logger.d(e.toString());
      }
      // A newer keystroke owns the result now.
      if (!mounted || checkId != _usernameCheckId) return;
      setState(() {
        available = isAvailable;
        isCheckingUsername = false;
        if (isAvailable == false) _usernameError = context.l10n.coreEditUsernameTaken;
      });
      if (isAvailable == null) toasts.error(context.l10n.coreUsernameCheckFailed);
    });
  }

  String? get _linkError => _invalidLinks.containsKey(_link.name) ? _linkErrorText(_link) : null;

  String? get _hiddenLinkError {
    final ProfileLinkKind? hidden = profileLinkKinds
        .where((kind) => kind.name != _link.name && _invalidLinks.containsKey(kind.name))
        .firstOrNull;
    return hidden == null ? null : context.l10n.coreEditFixLink(_linkDisplayName(hidden));
  }

  String _linkDisplayName(ProfileLinkKind kind) => profileLinkTypeLabel(context.l10n, kind.type);

  String _linkErrorText(ProfileLinkKind kind) => switch (kind.name) {
    'email' => context.l10n.coreEditEmailInvalid,
    customLinkName => context.l10n.coreEditLinkInvalid,
    _ => context.l10n.coreEditKindLinkInvalid(_linkDisplayName(kind)),
  };

  Future<void> _pickLinkKind() async {
    final ProfileLinkKind? picked = await showLinkKindSheet(
      context,
      selected: _link,
      values: <String, String>{..._linkValues, ..._invalidLinks},
    );
    if (picked == null || !mounted) return;
    setState(() => _link = picked);
    linkController.text = _invalidLinks[_link.name] ?? _linkValues[_link.name] ?? '';
  }

  void _onLinkChanged(String value) {
    _touchedLinks.add(_link.name);
    final String? clean = value.trim().isEmpty ? '' : sanitizeProfileLink(_link, value);
    if (clean == null) {
      _invalidLinks[_link.name] = value;
    } else {
      _invalidLinks.remove(_link.name);
      _linkValues[_link.name] = clean;
    }
    final changed = _linkValues.values.any((v) => v.isNotEmpty);
    setState(() => linkEdit = changed);
  }

  Future<void> _confirmDiscard() async {
    final AppLocalizations l10n = context.l10n;
    final bool discard = await showPrismConfirm(
      context,
      title: l10n.coreEditDiscardTitle,
      message: l10n.coreEditDiscardBody,
      confirmLabel: l10n.corePopupDiscard,
      destructive: true,
    );
    if (discard && mounted) Navigator.pop(context);
  }

  Widget _availabilityIndicator(ColorScheme cs) {
    return SizedBox(
      width: 48,
      height: 48,
      child: Center(
        child: AnimatedSwitcher(
          duration: context.motion(PrismDurations.fast),
          child: isCheckingUsername
              ? SizedBox.square(
                  key: const ValueKey('checking'),
                  dimension: 18,
                  child: PrismSpinner(color: cs.onSurfaceVariant),
                )
              : available == null
              ? const SizedBox.shrink(key: ValueKey('none'))
              : Icon(
                  available! ? Icons.check_circle_rounded : Icons.cancel_rounded,
                  key: ValueKey(available),
                  color: available! ? cs.primary : cs.error,
                  size: 22,
                  semanticLabel: available!
                      ? context.l10n.coreEditUsernameAvailable
                      : context.l10n.coreEditUsernameTakenSemantic,
                ),
        ),
      ),
    );
  }

  /// The save took its values when it started, so an edit made while it runs would be lost when the panel closes.
  Widget _lockWhileSaving(Widget form) => ExcludeFocus(
    excluding: isLoading,
    child: AbsorbPointer(absorbing: isLoading, child: form),
  );

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final AppLocalizations l10n = context.l10n;
    const double fieldGap = PrismSpace.md;
    return PopScope(
      canPop: !_hasUnsavedChanges || isLoading,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop) _confirmDiscard();
      },
      child: PrismPage(
        title: l10n.coreEditProfile,
        // Save sits in the header, where it stays in reach above the keyboard. A short label leaves room for the title.
        actions: <Widget>[
          const SizedBox(width: PrismSpace.xs),
          PrismButton(
            label: l10n.wallpaperSave,
            size: PrismButtonSize.compact,
            loading: isLoading,
            onPressed: _hasChanges ? _saveProfile : null,
          ),
        ],
        // Pinned, so the line stays in view while the keyboard is up and the form is scrolled.
        headerBottom: switch (_hiddenLinkError) {
          final String hint => Padding(
            padding: const EdgeInsets.fromLTRB(PrismSpace.page, 0, PrismSpace.page, PrismSpace.xs),
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Semantics(
                liveRegion: true,
                child: Text(
                  hint,
                  textAlign: TextAlign.end,
                  style: PrismTextStyles.caption(context).copyWith(color: cs.error),
                ),
              ),
            ),
          ),
          null => null,
        },
        body: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.only(top: PrismSpace.xs, bottom: PrismSpace.xl + MediaQuery.paddingOf(context).bottom),
          child: _lockWhileSaving(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                EditProfileHeader(
                  coverUrl: app_state.prismUser.coverPhoto,
                  coverFile: _cover,
                  avatarUrl: app_state.prismUser.profilePhoto,
                  avatarFile: _pfp,
                  name: nameController.text,
                  onChangeCover: () => _pickImage((file) {
                    _cover = file;
                    coverEdit = true;
                  }),
                  onRemoveCover: () => _confirmRemove(_removeCover, l10n.corePopupCoverPhoto),
                  onChangePhoto: () => _pickImage((file) {
                    _pfp = file;
                    pfpEdit = true;
                  }),
                  onRemovePhoto: _pfp == null && isCustomProfilePhoto(app_state.prismUser.profilePhoto)
                      ? () => _confirmRemove(_removePhoto, l10n.corePopupProfilePhoto)
                      : null,
                ),
                const SizedBox(height: fieldGap),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: PrismSpace.page),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      PrismTextField(
                        label: l10n.coreName,
                        controller: nameController,
                        textCapitalization: TextCapitalization.words,
                        textInputAction: TextInputAction.next,
                        onChanged: (value) => setState(() {
                          nameEdit = value.isNotEmpty && value != app_state.prismUser.name;
                        }),
                      ),
                      const SizedBox(height: fieldGap),
                      PrismTextField(
                        label: l10n.coreUsername,
                        controller: usernameController,
                        prefixIcon: Icons.alternate_email_rounded,
                        helper: available == true ? l10n.coreEditUsernameAvailable : _usernameRule,
                        error: _usernameError,
                        suffix: _availabilityIndicator(cs),
                        autocorrect: false,
                        textInputAction: TextInputAction.next,
                        onChanged: _onUsernameChanged,
                      ),
                      const SizedBox(height: fieldGap),
                      PrismTextField(
                        label: l10n.coreBio,
                        hint: l10n.coreEditBioHint,
                        controller: bioController,
                        maxLength: 150,
                        minLines: 3,
                        maxLines: 3,
                        textCapitalization: TextCapitalization.sentences,
                        suffix: bioController.text.isEmpty
                            ? null
                            : PrismIconButton(
                                icon: Icons.close_rounded,
                                tooltip: l10n.coreRemoveBio,
                                iconSize: 20,
                                onPressed: () =>
                                    _confirmRemove(_clearBio, l10n.coreBio, title: l10n.coreEditRemoveBioTitle),
                              ),
                        onChanged: (value) => setState(() {
                          bioEdit = value != app_state.prismUser.bio;
                        }),
                      ),
                      const SizedBox(height: fieldGap),
                      EditProfileLinkField(
                        kind: _link,
                        controller: linkController,
                        error: _linkError,
                        onPickKind: _pickLinkKind,
                        onChanged: _onLinkChanged,
                        onRemove: () => _confirmRemove(_removeLink, l10n.coreEditProfileLink(_linkDisplayName(_link))),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
