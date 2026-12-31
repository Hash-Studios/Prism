import 'package:Prism/features/setups/domain/home_setup.dart';
import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;

/// A `homeSetups` document as the server writes it.
Map<String, dynamic> setupDoc({
  String platform = 'android',
  String name = 'Night Harvest',
  String state = 'approved',
  String creatorUid = 'maker',
  String creatorName = 'Mira Sol',
  List<String> styles = const <String>['dark', 'widgets'],
  int saveCount = 3,
  bool lock = true,
  Map<String, dynamic>? wallpaper,
  String launcher = 'Nova Launcher',
  Map<String, dynamic>? icons = const <String, dynamic>{'name': 'Arcticons', 'builtIn': false},
  List<Map<String, dynamic>> widgets = const <Map<String, dynamic>>[
    <String, dynamic>{'name': 'KWGT', 'builtIn': false},
    <String, dynamic>{'name': 'Clock', 'builtIn': true},
  ],
  String reason = '',
  DateTime? approvedAt,
}) {
  Map<String, dynamic> image(String id) => <String, dynamic>{
    'object': 'previews/setup-$id.jpg',
    'url': 'https://img.example.com/$id.jpg',
    'width': 1080,
    'height': 2340,
  };
  Map<String, dynamic> screen(String id) => <String, dynamic>{'full': image('$id-full'), 'thumb': image('$id-thumb')};
  return <String, dynamic>{
    'platform': platform,
    'name': name,
    'note': 'One page only.',
    'styles': styles,
    'wallpaper':
        wallpaper ??
        <String, dynamic>{
          'kind': 'prism',
          'wallId': 'WALL1',
          'title': 'Dunes',
          'by': 'Noor',
          'thumb': 'https://img.example.com/dunes.jpg',
        },
    'launcher': launcher,
    'icons': icons,
    'widgets': widgets,
    'home': screen('home'),
    'lock': lock ? screen('lock') : null,
    'colors': <String>['purple'],
    'creatorUid': creatorUid,
    'creatorName': creatorName,
    'creatorPhoto': '',
    'saveCount': saveCount,
    'state': state,
    'reason': reason,
    'approvedAt': Timestamp.fromDate(approvedAt ?? DateTime(2026, 12, 30)),
    'submittedAt': Timestamp.fromDate(DateTime(2026, 12, 29)),
  };
}

HomeSetup setupOf(String id, [Map<String, dynamic>? data]) => HomeSetup.fromData(id, data ?? setupDoc())!;
