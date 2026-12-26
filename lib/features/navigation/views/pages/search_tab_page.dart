import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';

@RoutePage()
class SearchTabPage extends StatelessWidget {
  const SearchTabPage({super.key});

  static const int _tabIndex = 1;

  @override
  Widget build(BuildContext context) {
    // A hidden tab stays alive, so without this its loading and empty states draw a frame 60 times a second.
    final TabsRouter? tabs = TabsRouterScope.of(context, watch: true)?.controller;
    return TickerMode(enabled: tabs == null || tabs.activeIndex == _tabIndex, child: const AutoRouter());
  }
}
