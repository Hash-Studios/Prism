import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/updates/store_update_policy.dart';
import 'package:Prism/core/usecase/usecase.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/utils/version_compare.dart';
import 'package:Prism/features/startup/data/repositories/startup_repository_impl.dart';
import 'package:Prism/features/startup/domain/entities/startup_config_entity.dart';
import 'package:Prism/features/startup/domain/usecases/bootstrap_app_usecase.dart';
import 'package:bloc/bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:injectable/injectable.dart';

part 'startup_event.j.dart';
part 'startup_state.j.dart';
part 'startup_bloc.j.freezed.dart';

@injectable
class StartupBloc extends Bloc<StartupEvent, StartupState> {
  StartupBloc(this._bootstrapAppUseCase) : super(StartupState.initial()) {
    on<_Started>(_onStarted);
  }

  final BootstrapAppUseCase _bootstrapAppUseCase;

  Future<void> _onStarted(_Started event, Emitter<StartupState> emit) async {
    emit(state.copyWith(status: LoadStatus.loading));
    final Stopwatch stopwatch = Stopwatch()..start();

    final bool resolveRuntimeVersion = event.currentVersion == null && event.currentBuild == null;
    final (result, _) = await (
      _bootstrapAppUseCase(const NoParams()),
      resolveRuntimeVersion ? app_state.runtimeAppVersionReady : Future<void>.value(),
    ).wait;

    final String currentVersion =
        event.currentVersion ?? (resolveRuntimeVersion ? app_state.currentAppVersion : '0.0.0');
    final String currentBuild = event.currentBuild ?? (resolveRuntimeVersion ? app_state.currentAppVersionCode : '');

    result.fold(
      onSuccess: (config) {
        final bool isObsolete =
            isVersionOlder(currentVersion, config.obsoleteAppVersion) ||
            storeUpdateFor(
                  currentBuild: currentBuild,
                  minBuild: config.minStoreBuild,
                  blocking: config.storeUpdateBlocking,
                ) ==
                StoreUpdate.required;
        unawaited(
          analytics.track(
            StartupBootstrapCompletedEvent(
              result: BinaryResultValue.success,
              durationMs: stopwatch.elapsedMilliseconds,
              isObsolete: isObsolete,
              isFirebaseReady: StartupRepositoryImpl.lastFirebaseReady,
              remoteConfigStatus: StartupRepositoryImpl.lastRemoteConfigStatus,
            ),
          ),
        );
        emit(state.copyWith(status: LoadStatus.success, config: config, isObsoleteVersion: isObsolete));
      },
      onFailure: (_) {
        unawaited(
          analytics.track(
            StartupBootstrapCompletedEvent(
              result: BinaryResultValue.failure,
              durationMs: stopwatch.elapsedMilliseconds,
              isObsolete: false,
              isFirebaseReady: StartupRepositoryImpl.lastFirebaseReady,
              remoteConfigStatus: StartupRepositoryImpl.lastRemoteConfigStatus,
            ),
          ),
        );
        emit(state.copyWith(status: LoadStatus.failure));
      },
    );
  }
}
