import 'package:analysis_server_plugin/plugin.dart';
import 'package:analysis_server_plugin/registry.dart';
import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';
import 'package:prism_lint/src/baseline.g.dart';
import 'package:prism_lint/src/scan.dart';

final Plugin plugin = _PrismLint();

class _PrismLint extends Plugin {
  @override
  String get name => 'prism_lint';

  @override
  void register(PluginRegistry registry) {
    PrismRule.values.map(_Rule.new).forEach(registry.registerWarningRule);
  }
}

/// Shows a rule's hits in the editor, in a file that has more of them than the baseline allows.
class _Rule extends AnalysisRule {
  _Rule(this.rule) : super(name: rule.id, description: rule.message);

  final PrismRule rule;

  @override
  late final LintCode diagnosticCode = LintCode(rule.id, '{0}', severity: DiagnosticSeverity.WARNING);

  @override
  void registerNodeProcessors(RuleVisitorRegistry registry, RuleContext context) =>
      registry.addCompilationUnit(this, _Visitor(this, context));
}

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule, this.context);

  final _Rule rule;
  final RuleContext context;

  @override
  void visitCompilationUnit(CompilationUnit node) {
    final String full = (context.currentUnit?.file.path ?? '').replaceAll(r'\', '/');
    final int at = full.lastIndexOf('/lib/');
    if (at < 0) return;
    final String path = full.substring(at + 1);
    final List<Hit> hits = scan(node, path).where((Hit hit) => hit.rule == rule.rule).toList();
    if (hits.length <= (baseline[rule.name]?[path] ?? 0)) return;
    for (final Hit hit in hits) {
      rule.reportAtNode(
        hit.node,
        arguments: <Object>[
          <String>[rule.rule.message, ?hit.note].join(' '),
        ],
      );
    }
  }
}
