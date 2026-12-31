/// Waits for [isReady] while real disk reads finish, which a fixed number of event loop turns cannot promise.
/// It gives up after [timeout] without failing, so the test's own expectations report what is wrong.
Future<void> waitUntil(bool Function() isReady, {Duration timeout = const Duration(seconds: 10)}) async {
  final Stopwatch stopwatch = Stopwatch()..start();
  while (!isReady() && stopwatch.elapsed < timeout) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}
