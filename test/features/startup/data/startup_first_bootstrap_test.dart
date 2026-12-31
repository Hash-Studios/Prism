import 'dart:async';

import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/startup/firebase_init.dart';
import 'package:Prism/features/startup/data/repositories/startup_repository_impl.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // On a new iOS install the tracking prompt waits for this, at most 8 seconds.
  testWidgets('the first bootstrap ends within 8 seconds when Firebase never answers', (tester) async {
    await getIt.reset();
    FirebaseInit.setFuture(Completer<bool>().future);
    bool ended = false;
    unawaited(StartupRepositoryImpl.firstBootstrapEnded.then((_) => ended = true));

    unawaited(StartupRepositoryImpl().bootstrap());
    await tester.pump(const Duration(seconds: 1));
    expect(ended, isFalse);
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    expect(ended, isTrue);
  });
}
