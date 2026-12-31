import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

/// What a rule says. [name] is also its key in the baseline.
enum PrismRule {
  tokenColour('prism_token_colour', 'A fixed colour does not follow the theme. Use Theme.of(context).colorScheme.'),
  tokenType('prism_token_type', 'Text styles come from PrismTextStyles, and change only the colour or the weight.'),
  tokenRadius('prism_token_radius', 'Corners come from PrismRadius.'),
  tokenMotion('prism_token_motion', 'Durations and curves come from PrismDurations and PrismCurves.'),
  systemIcon('prism_system_icon', 'Icons come from PrismIcons. Add a missing one to design/icons.txt.'),
  systemWidget('prism_system_widget', 'The design system has its own widget for this.'),
  iconLabel('prism_icon_label', 'An IconButton needs a tooltip. It is also the screen reader label.');

  const PrismRule(this.id, this.message);

  final String id;
  final String message;
}

typedef Hit = ({PrismRule rule, AstNode node, String? note});

/// Flutter names the app must not use, and what to use in their place.
const Map<String, String> bannedWidgets = <String, String>{
  'AlertDialog': 'showPrismConfirm',
  'ElevatedButton': 'PrismButton',
  'ListTile': 'PrismRow',
  'MaterialButton': 'PrismButton',
  'RefreshIndicator': 'PrismRefresh',
  'Slider': 'PrismSlider',
  'SnackBar': 'toasts.success or toasts.error',
  'TabBar': 'PrismTabBar',
  'showDialog': 'showPrismConfirm or showPrismSheet',
  'showModalBottomSheet': 'showPrismSheet',
};

/// Every hit in one file. It reads names only, not types, so the command line check needs no build of the app.
List<Hit> scan(CompilationUnit unit, String path) {
  final _Scanner scanner = _Scanner();
  if (applies(path)) unit.accept(scanner);
  return scanner.hits;
}

/// The rules hold for the app's own widgets. Themes, generated code and tests may name raw values.
bool applies(String path) {
  if (RegExp(r'\.(g|gr|freezed|config)\.dart$').hasMatch(path)) return false;
  return path.startsWith('lib/features/') || path.startsWith('lib/core/widgets/');
}

class _Scanner extends RecursiveAstVisitor<void> {
  final List<Hit> hits = <Hit>[];

  void _hit(PrismRule rule, AstNode node, [String? note]) => hits.add((rule: rule, node: node, note: note));

  /// `Foo(...)`, `Foo.bar(...)` and `foo(...)`, with or without `const`.
  void _call(AstNode node, String type, String? member, ArgumentList arguments) {
    final String? fix = member == null ? bannedWidgets[type] : null;
    if (fix != null) _hit(PrismRule.systemWidget, node, 'Use $fix.');
    if (type == 'Color' && member == null) _hit(PrismRule.tokenColour, node);
    if (type == 'TextStyle' && member == null) _hit(PrismRule.tokenType, node);
    if ((type == 'BorderRadius' || type == 'Radius') && member == 'circular' && _hasNumber(arguments)) {
      _hit(PrismRule.tokenRadius, node);
    }
    if (type == 'Duration' && member == null && _isAnimation(node)) _hit(PrismRule.tokenMotion, node);
    if (type == 'IconButton' &&
        member != 'styleFrom' &&
        !arguments.arguments.any((Object a) => '$a'.startsWith('tooltip:'))) {
      _hit(PrismRule.iconLabel, node);
    }
  }

  static bool _hasNumber(ArgumentList list) =>
      list.arguments.any((Object a) => a is IntegerLiteral && a.value != 0 || a is DoubleLiteral);

  /// `duration: Duration(...)` next to a `curve:`, which is how every implicit animation looks.
  static bool _isAnimation(AstNode node) {
    final ArgumentList? list = node.thisOrAncestorOfType<ArgumentList>();
    return list != null && list.arguments.any((Object a) => '$a'.startsWith('curve:'));
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final Expression? target = node.target;
    if (target == null) {
      _call(node, node.methodName.name, null, node.argumentList);
    } else if (target is SimpleIdentifier) {
      _call(node, target.name, node.methodName.name, node.argumentList);
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    // Without types, `const BorderRadius.circular(8)` parses as the type `circular` with the prefix `BorderRadius`.
    final List<String> name = node.constructorName.toSource().split('<').first.split('.');
    _call(node, name.first, name.length > 1 ? name[1] : null, node.argumentList);
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    final String member = node.identifier.name;
    switch (node.prefix.name) {
      case 'Colors' when member != 'transparent':
        _hit(PrismRule.tokenColour, node);
      case 'Icons':
        _hit(PrismRule.systemIcon, node);
      case 'Curves' when member != 'linear':
        _hit(PrismRule.tokenMotion, node);
      case 'FontWeight' when RegExp(r'^w[1-3]00$').hasMatch(member):
        _hit(PrismRule.tokenType, node, 'w400 is the lightest weight of the app font.');
    }
    super.visitPrefixedIdentifier(node);
  }
}
