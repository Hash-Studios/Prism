import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'find_unused_code.dart' as tool;

class _Capture implements Stdout {
  final StringBuffer text = StringBuffer();

  @override
  void writeln([Object? object = '']) => text.writeln(object);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Runs the tool on a small project and returns its JSON report.
Map<String, Object?> _report(Map<String, String> files) {
  final Directory root = Directory.systemTemp.createTempSync('find_unused');
  addTearDown(() => root.deleteSync(recursive: true));
  File('${root.path}/pubspec.yaml').writeAsStringSync('name: Prism\n');
  files.forEach((String path, String source) {
    File('${root.path}/lib/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(source);
  });
  final _Capture out = _Capture();
  IOOverrides.runZoned(() => tool.main(<String>['--json']), getCurrentDirectory: () => root, stdout: () => out);
  final String text = out.text.toString();
  final Map<String, Object?> report = jsonDecode(text.substring(0, text.lastIndexOf('}') + 1)) as Map<String, Object?>;
  // The tool reports `main` too: nothing else in these small projects calls it.
  (report['unused_symbols']! as Map<String, Object?>).remove('lib/main.dart');
  return report;
}

void main() {
  test('reports paths with / and follows package, relative and part links', () {
    final Map<String, Object?> report = _report(<String, String>{
      'main.dart': "import 'package:Prism/a/one.dart';\nvoid main() => One();\n",
      'a/one.dart': "import '../b/two.dart';\npart 'one_part.dart';\nclass One extends Two {}\n",
      'a/one_part.dart': "part of 'one.dart';\n",
      'b/two.dart': 'class Two {}\n',
      'b/orphan.dart': 'class Orphan {}\n',
    });
    expect(report['unreachable_files'], <String>['lib/b/orphan.dart']);
    expect(report['unused_symbols'], isEmpty);
  });

  test('finds unused symbols, and does not count comments, longer names or own helpers as use', () {
    final Map<String, Object?> report = _report(<String, String>{
      'main.dart': "import 'a.dart';\n// Commented is only named here.\nvoid main() => UsedLonger().shout();\n",
      'a.dart': '''
class Used {}
class UsedLonger {}
class Commented {}
class Panel {
  _PanelState create() => _PanelState();
}
class _PanelState {
  Panel? panel;
}
class SameFile {}
final Object keep = SameFile();
extension Loud on UsedLonger {
  void shout() {}
}
extension Quiet on UsedLonger {
  void whisper() {}
}
''',
    });
    expect(report['unused_symbols'], <String, Object?>{
      'lib/a.dart': <String>['Used', 'Commented', 'Panel', 'Quiet'],
    });
  });
}
