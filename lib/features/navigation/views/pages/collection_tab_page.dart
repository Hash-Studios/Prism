import 'package:Prism/features/category_feed/views/pages/collection_screen.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';

@RoutePage()
class CollectionTabPage extends StatelessWidget {
  const CollectionTabPage({super.key});

  static const int _tabIndex = 3;

  @override
  Widget build(BuildContext context) {
    // A hidden tab stays alive, so without this its loading and offline states draw a frame 60 times a second.
    final TabsRouter? tabs = TabsRouterScope.of(context, watch: true)?.controller;
    return TickerMode(enabled: tabs == null || tabs.activeIndex == _tabIndex, child: const _CollectionTabScaffold());
  }
}

class _CollectionTabScaffold extends StatelessWidget {
  const _CollectionTabScaffold();

  @override
  Widget build(BuildContext context) {
    return Scaffold(backgroundColor: Theme.of(context).colorScheme.surface, body: const CollectionScreen());
  }
}
