import 'dart:async';

import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/features/startup/biz/bloc/startup_bloc.j.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Sends the user to the obsolete-version screen when bootstrap reports it after the splash was already skipped.
class ObsoleteVersionGate extends StatefulWidget {
  const ObsoleteVersionGate({super.key, required this.router, required this.child});

  final AppRouter router;
  final Widget child;

  @override
  State<ObsoleteVersionGate> createState() => _ObsoleteVersionGateState();
}

class _ObsoleteVersionGateState extends State<ObsoleteVersionGate> {
  @override
  void initState() {
    super.initState();
    widget.router.addListener(_onRouterChanged);
  }

  @override
  void didUpdateWidget(ObsoleteVersionGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.router != widget.router) {
      oldWidget.router.removeListener(_onRouterChanged);
      widget.router.addListener(_onRouterChanged);
    }
  }

  @override
  void dispose() {
    widget.router.removeListener(_onRouterChanged);
    super.dispose();
  }

  void _onRouterChanged() => scheduleMicrotask(_enforceIfObsolete);

  void _enforceIfObsolete() {
    if (!mounted) return;
    final StartupState state = context.read<StartupBloc>().state;
    if (state.status == LoadStatus.success &&
        state.isObsoleteVersion &&
        widget.router.topRoute.name != SplashWidgetRoute.name) {
      widget.router.replaceAll([const SplashWidgetRoute()]);
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<StartupBloc, StartupState>(
      listenWhen: (previous, current) => !previous.isObsoleteVersion && current.isObsoleteVersion,
      listener: (context, state) => _enforceIfObsolete(),
      child: widget.child,
    );
  }
}
