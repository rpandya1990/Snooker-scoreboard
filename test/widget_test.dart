import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:snooker_scoreboard/main.dart';
import 'package:snooker_scoreboard/pages/player.dart';
import 'package:snooker_scoreboard/pages/scoreboard_page.dart';

void main() {
  test('rating changes are slightly larger for an upset', () {
    expect(frameRatingSwing(1400, 1600), 14);
    expect(frameRatingSwing(1600, 1400), 4);
    expect(frameRatingSwing(1500, 1500), 8);
  });
  testWidgets('scoreboard uses more available width on large landscape screens', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(size: Size(1600, 900)),
        child: MaterialApp(
          home: ScoreboardPage(
            player1Name: 'Raghav',
            player2Name: 'Carkey',
          ),
        ),
      ),
    );

    final largeLandscapeConstraint = tester.widgetList<ConstrainedBox>(find.byType(ConstrainedBox)).any(
      (box) => box.constraints.maxWidth > 1400,
    );

    expect(largeLandscapeConstraint, isTrue);
  });

  testWidgets('app loads and shows main menu options', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(SnookerScoreboardApp());

    expect(find.text('Rated Match'), findsOneWidget);
    expect(find.text('Practice'), findsOneWidget);
    expect(find.text('Manage Players'), findsOneWidget);
    expect(find.text('Leaderboard'), findsOneWidget);
  });

  testWidgets('end frame button is disabled when both players are tied', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ScoreboardPage(
          player1Name: 'Raghav',
          player2Name: 'Carkey',
        ),
      ),
    );

    await tester.pumpAndSettle();

    final button = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Finish frame'),
    );

    expect(button.onPressed, isNull);
  });

  testWidgets('app palette applies to other pages and is restored', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(SnookerScoreboardApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.palette_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.ancestor(
      of: find.text('Ivory'),
      matching: find.byWidgetPredicate((widget) => widget is PopupMenuEntry),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Leaderboard'));
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(find.text('Leaderboard'))).brightness,
        Brightness.light);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(SnookerScoreboardApp());
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(find.text('Rated Match'))).brightness,
        Brightness.light);
  });

  testWidgets('end frame button is enabled when scores differ', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ScoreboardPage(
          player1Name: 'Raghav',
          player2Name: 'Carkey',
        ),
      ),
    );

    await tester.pumpAndSettle();

    final state = tester.state(find.byType(ScoreboardPage)) as dynamic;
    state.player1.score = 10;
    state.player2.score = 4;
    state.setState(() {});
    await tester.pump();

    expect(find.text('Raghav leads by 6 points'), findsOneWidget);
    final button = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Finish frame'),
    );

    expect(button.onPressed, isNotNull);
  });
}
