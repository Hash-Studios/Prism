import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/ai_wallpaper/views/widgets/ai_duo_fields.dart';
import 'package:Prism/features/ai_wallpaper/views/widgets/ai_remix_chip.dart';
import 'package:Prism/features/user_search/views/widgets/prism_search_field.dart';
import 'package:Prism/features/wall_comments/biz/wall_comments_cubit.dart';
import 'package:Prism/features/wall_comments/views/wall_comments_sheet.dart';
import 'package:Prism/features/wall_remix/domain/wall_remix.dart';
import 'package:Prism/features/wallpaper_upload/biz/variant_seed.dart';
import 'package:Prism/features/wallpaper_upload/views/widgets/submission_metadata_form.dart';
import 'package:Prism/features/wallpaper_upload/views/widgets/variant_context_chip.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/prism_theme_options.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../features/wall_comments/fake_wall_comments_repository.dart';
import '../../../support/profile_user_fixture.dart';

Widget _host(Widget child, {double scale = 1}) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,

  theme: prismLightThemes.first.theme,
  builder: (context, app) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: app!,
  ),
  home: Scaffold(
    body: Padding(
      padding: const EdgeInsets.all(20),
      child: Align(alignment: Alignment.topCenter, child: child),
    ),
  ),
);

void main() {
  for (final String text in <String>['', 'Aurora']) {
    testWidgets('the search pill centres ${text.isEmpty ? 'the hint' : 'the text'} between its edges', (tester) async {
      final TextEditingController controller = TextEditingController(text: text);
      addTearDown(controller.dispose);
      await tester.pumpWidget(_host(PrismSearchField(controller: controller, hint: 'Search creators')));

      final Rect pill = tester.getRect(find.byType(PrismSearchField));
      final Rect input = tester.getRect(find.byType(EditableText));
      expect(input.center.dy, closeTo(pill.center.dy, 0.5));
      // The text starts one small gap after the icon, with no extra field padding.
      final Rect icon = tester.getRect(find.byIcon(PrismIcons.search));
      expect(input.left - icon.right, PrismSpace.xs);
    });
  }

  testWidgets('a single-line text field centres its text', (tester) async {
    await tester.pumpWidget(_host(const SizedBox(width: 300, child: PrismTextField(hint: 'Username'))));

    final Rect field = tester.getRect(find.byType(TextField));
    expect(tester.getRect(find.byType(EditableText)).center.dy, closeTo(field.center.dy, 0.5));
  });

  void expectNotPill(WidgetTester tester, Finder fieldFinder) {
    final InputDecorator decorator = tester.widget<InputDecorator>(
      find.descendant(of: fieldFinder, matching: find.byType(InputDecorator)),
    );
    final InputDecoration effective = decorator.decoration.applyDefaults(
      prismLightThemes.first.theme.inputDecorationTheme,
    );
    for (final InputBorder? border in <InputBorder?>[effective.enabledBorder, effective.focusedBorder]) {
      expect(border, isA<OutlineInputBorder>());
      final BorderRadius radius = (border! as OutlineInputBorder).borderRadius;
      expect(radius.topLeft.x, lessThanOrEqualTo(PrismRadius.card));
    }
  }

  testWidgets('multiline raw TextFields do not inherit the pill border from the theme', (tester) async {
    final TextEditingController folded = TextEditingController();
    final TextEditingController revealed = TextEditingController();
    addTearDown(folded.dispose);
    addTearDown(revealed.dispose);
    await tester.pumpWidget(
      _host(
        SingleChildScrollView(
          child: Column(
            children: <Widget>[
              AiDuoFields(folded: folded, revealed: revealed, enabled: true),
              SubmissionMetadataForm(onChanged: (_) {}),
            ],
          ),
        ),
      ),
    );
    expectNotPill(tester, find.byType(TextField).at(0));
    expectNotPill(tester, find.byType(TextField).at(1));
    // Description field in SubmissionMetadataForm (second TextField inside it; index 3 overall).
    expectNotPill(
      tester,
      find.descendant(of: find.byType(SubmissionMetadataForm), matching: find.byType(TextField)).at(1),
    );
  });

  testWidgets('CommentComposer overrides enabled and focused borders so the theme pill does not apply', (tester) async {
    final previousUser = app_state.prismUser;
    app_state.prismUser = profileUser(id: 'me');
    addTearDown(() => app_state.prismUser = previousUser);
    final WallCommentsCubit cubit = WallCommentsCubit(
      wallId: 'w1',
      repository: FakeWallCommentsRepository(),
      viewer: (uid: 'me', name: 'Me', photo: ''),
      newRequestId: () => 'r1',
    );
    addTearDown(cubit.close);
    await tester.pumpWidget(
      _host(
        BlocProvider<WallCommentsCubit>.value(
          value: cubit,
          child: const CommentComposer(wall: (wallId: 'w1', statsId: 'S1', creatorUid: 'maker')),
        ),
      ),
    );
    expectNotPill(tester, find.byType(TextField));
  });

  testWidgets('close buttons inside chips stay unfilled', (tester) async {
    await tester.pumpWidget(
      _host(
        Column(
          children: <Widget>[
            AiRemixChip(
              seed: const AiRemixSeed(
                wallDocId: 'w1',
                thumbnailUrl: '',
                prompt: 'sunset',
                title: 'Dusk',
                creatorName: 'Asha',
                sourceType: RemixSourceType.user,
              ),
              onDrop: () {},
            ),
            const SizedBox(height: PrismSpace.sm),
            VariantContextChip(
              seed: const VariantSeed(wallDocId: 'w1', thumbnailUrl: '', title: 'Dusk'),
              onRemove: () {},
            ),
          ],
        ),
      ),
    );
    for (final PrismIconButton button in tester.widgetList<PrismIconButton>(find.byType(PrismIconButton))) {
      expect(button.filled, isFalse);
    }
  });
}
