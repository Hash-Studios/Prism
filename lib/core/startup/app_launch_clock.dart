/// Time since the app started, also in release builds. It does not follow changes to the phone clock.
abstract final class AppLaunchClock {
  static final Stopwatch _sinceLaunch = Stopwatch();

  /// Called first in `main`. A second call changes nothing.
  static void start() => _sinceLaunch.start();

  static int get elapsedMs => _sinceLaunch.elapsedMilliseconds;
}
