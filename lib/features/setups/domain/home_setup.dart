import 'package:Prism/core/wallpaper/parse_helpers.dart';
import 'package:flutter/foundation.dart';

/// Limits that `submitHomeSetup` enforces. Must match functions/src/homeSetups.ts.
const int setupMaxStyles = 2;
const int setupMaxWidgets = 6;
const int setupMaxName = 40;
const int setupMaxNote = 200;
const int setupMaxPart = 40;

enum SetupPlatform {
  ios,
  android;

  static SetupPlatform get device => defaultTargetPlatform == TargetPlatform.iOS ? ios : android;

  SetupPlatform get other => this == ios ? android : ios;
}

/// The names go over the wire. Must match SETUP_STYLES in functions/src/homeSetups.ts.
enum SetupStyle { minimal, dark, soft, colourful, textOnly, widgets }

enum SetupState { pending, approved, rejected }

/// A widget, a launcher or an icon pack, by the name its creator gave. There is no link: the app searches the store.
@immutable
class SetupPart {
  const SetupPart(this.name, {this.builtIn = false});

  final String name;

  /// Part of the phone, so there is nothing to install.
  final bool builtIn;

  Map<String, Object?> toWire() => <String, Object?>{'name': name, 'builtIn': builtIn};

  static SetupPart? tryParse(Object? raw) {
    if (raw is! Map || raw['name'] is! String || (raw['name'] as String).isEmpty) return null;
    return SetupPart(raw['name'] as String, builtIn: raw['builtIn'] == true);
  }

  @override
  bool operator ==(Object other) => other is SetupPart && other.name == name && other.builtIn == builtIn;

  @override
  int get hashCode => Object.hash(name, builtIn);
}

@immutable
sealed class SetupWallpaper {
  const SetupWallpaper();

  String get title;
  Map<String, Object?> toWire();
}

/// A wallpaper on Prism. The server fills in the title, the artist and the picture from the wall.
class PrismSetupWallpaper extends SetupWallpaper {
  const PrismSetupWallpaper({required this.wallId, required this.title, this.by = '', this.thumbUrl = ''});

  final String wallId;
  @override
  final String title;
  final String by;
  final String thumbUrl;

  @override
  Map<String, Object?> toWire() => <String, Object?>{'kind': 'prism', 'wallId': wallId};

  @override
  bool operator ==(Object other) => other is PrismSetupWallpaper && other.wallId == wallId;

  @override
  int get hashCode => wallId.hashCode;
}

/// Any other wallpaper, with an optional line that says what it is.
class OtherSetupWallpaper extends SetupWallpaper {
  const OtherSetupWallpaper([this.title = '']);

  @override
  final String title;

  @override
  Map<String, Object?> toWire() => <String, Object?>{'kind': 'other', 'label': title};

  @override
  bool operator ==(Object other) => other is OtherSetupWallpaper && other.title == title;

  @override
  int get hashCode => title.hashCode;
}

/// One screenshot: [fullUrl] for the setup page and [thumbUrl] for a tile.
@immutable
class SetupScreen {
  const SetupScreen({required this.fullUrl, required this.thumbUrl, required this.aspectRatio});

  final String fullUrl;
  final String thumbUrl;

  /// Width over height.
  final double aspectRatio;

  static SetupScreen? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final Object? full = raw['full'];
    final Object? thumb = raw['thumb'];
    if (full is! Map || thumb is! Map || full['url'] is! String || thumb['url'] is! String) return null;
    final Object? width = full['width'];
    final Object? height = full['height'];
    return SetupScreen(
      fullUrl: full['url'] as String,
      thumbUrl: thumb['url'] as String,
      aspectRatio: width is num && height is num && width > 0 && height > 0 ? width / height : 9 / 19.5,
    );
  }
}

/// One home screen setup, as `homeSetups/{id}` holds it.
@immutable
class HomeSetup {
  const HomeSetup({
    required this.id,
    required this.platform,
    required this.name,
    required this.note,
    required this.styles,
    required this.wallpaper,
    required this.launcher,
    required this.icons,
    required this.widgets,
    required this.home,
    required this.lock,
    required this.colors,
    required this.creatorUid,
    required this.creatorName,
    required this.creatorPhoto,
    required this.saveCount,
    required this.state,
    required this.reason,
    required this.approvedAt,
    required this.submittedAt,
  });

  final String id;
  final SetupPlatform platform;
  final String name;
  final String note;
  final List<SetupStyle> styles;
  final SetupWallpaper wallpaper;
  final String launcher;
  final SetupPart? icons;
  final List<SetupPart> widgets;
  final SetupScreen home;
  final SetupScreen? lock;
  final List<String> colors;
  final String creatorUid;
  final String creatorName;
  final String creatorPhoto;
  final int saveCount;
  final SetupState state;
  final String reason;
  final DateTime? approvedAt;
  final DateTime? submittedAt;

  /// Null for a document the app cannot show: an upload that has not finished, or an unknown platform.
  static HomeSetup? fromData(String id, Map<String, dynamic> data) {
    final SetupPlatform? platform = SetupPlatform.values.asNameMap()[data['platform']];
    final SetupState? state = SetupState.values.asNameMap()[data['state']];
    final SetupScreen? home = SetupScreen.tryParse(data['home']);
    if (platform == null || state == null || home == null) return null;
    String text(Object? value) => value is String ? value : '';
    List<Object?> list(Object? value) => value is List ? value : const <Object?>[];
    final Object? wall = data['wallpaper'];
    final Object? saves = data['saveCount'];
    return HomeSetup(
      id: id,
      platform: platform,
      name: text(data['name']),
      note: text(data['note']),
      styles: list(
        data['styles'],
      ).map((Object? s) => SetupStyle.values.asNameMap()[s]).nonNulls.toList(growable: false),
      wallpaper: wall is Map && wall['kind'] == 'prism' && text(wall['wallId']).isNotEmpty
          ? PrismSetupWallpaper(
              wallId: text(wall['wallId']),
              title: text(wall['title']),
              by: text(wall['by']),
              thumbUrl: text(wall['thumb']),
            )
          : OtherSetupWallpaper(wall is Map ? text(wall['label']) : ''),
      launcher: text(data['launcher']),
      icons: SetupPart.tryParse(data['icons']),
      widgets: list(data['widgets']).map(SetupPart.tryParse).nonNulls.toList(growable: false),
      home: home,
      lock: SetupScreen.tryParse(data['lock']),
      colors: list(data['colors']).whereType<String>().toList(growable: false),
      creatorUid: text(data['creatorUid']),
      creatorName: text(data['creatorName']),
      creatorPhoto: text(data['creatorPhoto']),
      saveCount: saves is num ? saves.toInt() : 0,
      state: state,
      reason: text(data['reason']),
      approvedAt: parseDateTime(data['approvedAt']),
      submittedAt: parseDateTime(data['submittedAt']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is HomeSetup &&
      other.id == id &&
      other.state == state &&
      other.saveCount == saveCount &&
      other.submittedAt == submittedAt;

  @override
  int get hashCode => Object.hash(id, state, saveCount, submittedAt);
}

/// The iPhone's own icon looks. Apple's names, as the server stores them.
const List<SetupPart> iosIconLooks = <SetupPart>[
  SetupPart('Default', builtIn: true),
  SetupPart('Dark', builtIn: true),
  SetupPart('Clear', builtIn: true),
  SetupPart('Tinted', builtIn: true),
  SetupPart('Shortcuts icons', builtIn: true),
];

/// The looks an Android phone or launcher has without an icon pack.
const List<SetupPart> androidIconLooks = <SetupPart>[
  SetupPart('Default', builtIn: true),
  SetupPart('Themed icons', builtIn: true),
  SetupPart('No icons', builtIn: true),
];

const List<String> androidIconPacks = <String>['Arcticons', 'Lawnicons', 'Whicons'];

const List<String> androidLaunchers = <String>[
  'Pixel Launcher',
  'One UI Home',
  'Nova Launcher',
  'Lawnchair',
  'Niagara Launcher',
  'Smart Launcher',
  'Olauncher',
];

/// These launchers come with the phone, so the checklist has nothing to install.
const Set<String> builtInLaunchers = <String>{'Pixel Launcher', 'One UI Home'};

List<SetupPart> widgetSuggestions(SetupPlatform platform) => <SetupPart>[
  for (final String name in const <String>['Weather', 'Calendar', 'Clock', 'Photos', 'Music', 'Battery', 'Notes'])
    SetupPart(name, builtIn: true),
  if (platform == SetupPlatform.ios) const SetupPart('Widgetsmith') else const SetupPart('KWGT'),
];

/// Letters with an accent built in, and the base letter of each. The server drops accents the same way, with NFKD
/// (textWords in textSafety.ts), which Dart lacks. Latin, Greek, Cyrillic, Arabic, Indic and Japanese letters are covered.
const String _accented =
    'àáâãäåçèéêëìíîïñòóôõöùúûüýÿāăąćĉċčďēĕėęěĝğġģĥĩīĭįĵķĺļľńņňōŏőŕŗřśŝşšţťũūŭůűųŵŷźżžſơưǎǐǒǔǖǘǚ'
    'ǜǟǡǣǧǩǫǭǯǰǵǹǻǽǿȁȃȅȇȉȋȍȏȑȓȕȗșțȟȧȩȫȭȯȱȳʹΐάέήίΰϊϋόύώϐϑϒϓϔϕϖϰϱϲϵйѐёѓїќѝўѷӂӑӓӗӛӝӟӣӥӧӫӭӯӱӳӵӹऩऱऴक़'
    'ख़ग़ज़ड़ढ़फ़य़ḁḃḅḇḉḋḍḏḑḓḕḗḙḛḝḟḡḣḥḧḩḫḭḯḱḳḵḷḹḻḽḿṁṃṅṇṉṋṍṏṑṓṕṗṙṛṝṟṡṣṥṧṩṫṭṯṱṳṵṷṹṻṽṿẁẃẅẇẉẋẍẏẑẓẕẖẗẘẙẛạảấ'
    'ầẩẫậắằẳẵặẹẻẽếềểễệỉịọỏốồổỗộớờởỡợụủứừửữựỳỵỷỹἀἁἂἃἄἅἆἇἐἑἒἓἔἕἠἡἢἣἤἥἦἧἰἱἲἳἴἵἶἷὀὁὂὃὄὅὐὑὒὓὔὕὖὗὠὡὢὣ'
    'ὤὥὦὧὰάὲέὴήὶίὸόὺύὼώᾀᾁᾂᾃᾄᾅᾆᾇᾐᾑᾒᾓᾔᾕᾖᾗᾠᾡᾢᾣᾤᾥᾦᾧᾰᾱᾲᾳᾴᾶᾷιῂῃῄῆῇῐῑῒΐῖῗῠῡῢΰῤῥῦῧῲῳῴῶῷ'
    'ªµºآأؤإئۀۂۓড়ঢ়য়ਲ਼ਸ਼ਖ਼ਗ਼ਜ਼ਫ਼ଡ଼ଢ଼ஔがぎぐげござじずぜぞだぢづでどばぱびぴぶぷべぺぼぽゔゞガギグゲゴザジズゼゾダヂヅデドバパビピブプベペボポヴヷヸヹヺヾ';
const String _plain =
    'aaaaaaceeeeiiiinooooouuuuyyaaaccccdeeeeegggghiiiijklllnnnooorrrssssttuuuuuuwyzzzsouaiouuuu'
    'uaaægkooʒjgnaæøaaeeiioorruusthaeooooyʹιαεηιυιυουωβθυυυφπκρςεиеегікиуѵжааеәжзииоөэууучыनरळक'
    'खगजडढफयabbbcdddddeeeeefghhhhhiikkkllllmmmnnnnoooopprrrrsssssttttuuuuuvvwwwwwxxyzzzhtwysaaa'
    'aaaaaaaaaeeeeeeeeiioooooooooooouuuuuuuyyyyααααααααεεεεεεηηηηηηηηιιιιιιιιοοοοοουυυυυυυυωωωω'
    'ωωωωααεεηηιιοουυωωααααααααηηηηηηηηωωωωωωωωαααααααιηηηηηιιιιιιυυυυρρυυωωωωω'
    'aμoااوايەہےডঢযਲਸਖਗਜਫଡଢஒかきくけこさしすせそたちつてとははひひふふへへほほうゝカキクケコサシスセソタチツテトハハヒヒフフヘヘホホウワヰヱヲヽ';

final Map<String, String> _baseLetters = Map<String, String>.fromIterables(_accented.split(''), _plain.split(''));
final RegExp _marks = RegExp(r'\p{M}', unicode: true);

/// JavaScript lowercases a last capital sigma to ς, and Dart to σ. Only letters with a case count as neighbours.
/// Σ comes first in the pattern, so a long text without one costs nothing.
final RegExp _finalSigma = RegExp(
  r'Σ(?<=\p{Cased}\p{Case_Ignorable}*Σ)(?!\p{Case_Ignorable}*\p{Cased})',
  unicode: true,
);

/// Accents that stand alone, such as ΄ and ´. NFKD makes a space of each, so they end a word.
final RegExp _loneAccents = RegExp(
  '[\u00A8\u00AF\u00B4\u00B8\u02D8-\u02DD\u0384\u0385\u1FBD\u1FBF-\u1FC1\u1FCD-\u1FCF\u1FDD-\u1FDF\u1FED\u1FEE\u1FFD\u1FFE\u309B\u309C\uFFE3]',
);
final RegExp _hangul = RegExp('[\uAC00-\uD7A3]');

/// The letters of a Korean syllable, which is how NFKD writes it.
String _hangulLetters(Match syllable) {
  final int at = syllable[0]!.codeUnitAt(0) - 0xAC00;
  return String.fromCharCodes(<int>[0x1100 + at ~/ 588, 0x1161 + at % 588 ~/ 28, if (at % 28 > 0) 0x11A7 + at % 28]);
}

/// The words of [text] as the server stores them for search.
List<String> setupWords(String text) {
  return text
      .replaceAll('™', 'TM')
      .replaceAll(_loneAccents, ' ')
      .replaceAll(_finalSigma, 'ς')
      .toLowerCase()
      .split('')
      .map((String char) => _baseLetters[char] ?? char)
      .join()
      .replaceAll(_marks, '')
      .replaceAllMapped(_hangul, _hangulLetters)
      .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
      .where((String word) => word.isNotEmpty)
      .toList(growable: false);
}

/// What a shelf of setups has in common. [value] is one entry of the server's `facets` field.
@immutable
class SetupFacet {
  const SetupFacet._(this.value);

  SetupFacet.style(SetupStyle style) : value = 'style:${style.name}';
  const SetupFacet.color(String id) : value = 'color:$id';
  SetupFacet.icons(String name) : value = 'icons:${setupWords(name).join('-')}';
  SetupFacet.app(String name) : value = 'app:${setupWords(name).join('-')}';
  const SetupFacet.wall(String wallId) : value = 'wall:$wallId';

  final String value;

  /// The one entry to filter on for [platform], or for every phone.
  static String? query(SetupFacet? facet, SetupPlatform? platform) => switch ((facet, platform)) {
    (null, null) => null,
    (null, final SetupPlatform platform) => 'platform:${platform.name}',
    (final SetupFacet facet, null) => facet.value,
    (final SetupFacet facet, final SetupPlatform platform) => '${platform.name}/${facet.value}',
  };

  /// The longest word of [text], the one that narrows the list the most. The caller checks the other words.
  static SetupFacet? word(String text) {
    final List<String> words = setupWords(text)..sort((String a, String b) => b.length.compareTo(a.length));
    return words.isEmpty ? null : SetupFacet._('word:${words.first}');
  }

  @override
  bool operator ==(Object other) => other is SetupFacet && other.value == value;

  @override
  int get hashCode => value.hashCode;
}

/// Every word that [setup] can be found by.
Set<String> setupSearchWords(HomeSetup setup) => <String>{
  for (final String text in <String>[
    setup.name,
    setup.creatorName,
    setup.launcher,
    setup.icons?.name ?? '',
    for (final SetupPart widget in setup.widgets) widget.name,
  ])
    ...setupWords(text),
};
