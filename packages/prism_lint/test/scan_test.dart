import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:prism_lint/src/scan.dart';
import 'package:test/test.dart';

List<PrismRule> hits(String expression, {String path = 'lib/features/a/b.dart'}) => <PrismRule>[
  for (final Hit hit in scan(parseString(content: 'final x = $expression;').unit, path)) hit.rule,
];

void main() {
  const Map<String, PrismRule> bad = <String, PrismRule>{
    'Color(0xFF112233)': PrismRule.tokenColour,
    'const Color(0xFF112233)': PrismRule.tokenColour,
    'Colors.white': PrismRule.tokenColour,
    'TextStyle(fontSize: 12)': PrismRule.tokenType,
    'const TextStyle()': PrismRule.tokenType,
    'FontWeight.w300': PrismRule.tokenType,
    'BorderRadius.circular(8)': PrismRule.tokenRadius,
    'const BorderRadius.all(Radius.circular(8.5))': PrismRule.tokenRadius,
    'Curves.easeIn': PrismRule.tokenMotion,
    'Icons.add': PrismRule.systemIcon,
    'TabBar(tabs: a)': PrismRule.systemWidget,
    'showModalBottomSheet<void>(context: c)': PrismRule.systemWidget,
    'IconButton(icon: a)': PrismRule.iconLabel,
  };
  bad.forEach(
    (String code, PrismRule rule) => test('$code breaks ${rule.id}', () => expect(hits(code), <PrismRule>[rule])),
  );

  test('an animation with its own duration breaks prism_token_motion', () {
    expect(hits('A(curve: c, duration: const Duration(milliseconds: 9))'), <PrismRule>[PrismRule.tokenMotion]);
    expect(hits('Timer(const Duration(seconds: 1), f)'), isEmpty);
  });

  for (final String code in const <String>[
    'Colors.transparent',
    'cs.primary',
    'BorderRadius.circular(PrismRadius.tile)',
    'BorderRadius.circular(0)',
    'PrismIcons.add',
    "IconButton(tooltip: 'Add', icon: a)",
    'IconButton.styleFrom(padding: a)',
    "'Colors.white'",
  ]) {
    test('$code is fine', () => expect(hits(code), isEmpty));
  }

  test('generated files, themes and tests are free', () {
    for (final String path in const <String>['lib/features/a.g.dart', 'lib/theme/theme.dart', 'test/a_test.dart']) {
      expect(hits('Colors.white', path: path), isEmpty);
    }
  });
}
