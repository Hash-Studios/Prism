import 'dart:async';

import 'package:Prism/core/startup/startup_sheet.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(StartupModalSlot.reset);
  tearDown(StartupModalSlot.reset);

  test('no other prompt opens while a held sheet is open, and one may open after it closes', () async {
    final Completer<void> sheet = Completer<void>();
    final Future<void> held = StartupModalSlot.holdWhile(() => sheet.future);
    expect(StartupModalSlot.lastPromptAt.value, isNotNull);
    expect(StartupModalSlot.tryClaim(), isFalse);
    sheet.complete();
    await held;
    expect(StartupModalSlot.tryClaim(), isTrue);
  });

  test('a held sheet does not free a slot another prompt already took', () async {
    expect(StartupModalSlot.tryClaim(), isTrue);
    await StartupModalSlot.holdWhile(() async {});
    expect(StartupModalSlot.tryClaim(), isFalse);
  });

  test('overlapping held sheets keep other prompts out until every held sheet closes', () async {
    final Completer<void> first = Completer<void>();
    final Completer<void> second = Completer<void>();
    final Future<void> holdFirst = StartupModalSlot.holdWhile(() => first.future);
    final Future<void> holdSecond = StartupModalSlot.holdWhile(() => second.future);
    first.complete();
    await holdFirst;
    expect(StartupModalSlot.tryClaim(), isFalse);
    second.complete();
    await holdSecond;
    expect(StartupModalSlot.tryClaim(), isTrue);
  });
}
