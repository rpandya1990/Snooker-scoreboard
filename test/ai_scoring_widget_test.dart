import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snooker_scoreboard/ai_scoring/coordinator.dart';
import 'package:snooker_scoreboard/pages/scoreboard_page.dart';

class WidgetObserverTransport implements ObserverTransport {
  final DateTime Function() clock;
  Map<String, dynamic> Function()? prediction;
  final List<Map<String, dynamic>> events = [];
  WidgetObserverTransport(this.clock);
  @override
  Future<Map<String, dynamic>> request(
      String method, String path, Map<String, dynamic>? body) async {
    if (path.endsWith('/events')) events.add(Map.from(body!));
    if (path.endsWith('/heartbeat'))
      return {'serverTimestamp': clock().toIso8601String()};
    return path.endsWith('/prediction') ? prediction!() : {};
  }
}

void main() {
  testWidgets(
      'scoreboard keeps the five most recent breaks and edits the score',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(
      home: ScoreboardPage(player1Name: 'A', player2Name: 'B'),
    ));
    await tester.pumpAndSettle();
    for (var points = 1; points <= 6; points++) {
      await tester.tap(find.text('Add break').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '$points');
      await tester.pump();
      await tester.tap(find.text('Add points'));
      await tester.pumpAndSettle();
    }
    expect(
        find.text('Last 5 breaks · 6  ·  5  ·  4  ·  3  ·  2'), findsOneWidget);
    expect(find.text('Best break · Frame 6  ·  Session 6  ·  All-time 6'),
        findsOneWidget);
    await tester.tap(find.byTooltip('Edit score for A'));
    await tester.pumpAndSettle();
    expect(find.text('Edit score for A'), findsOneWidget);
    expect(find.byIcon(Icons.auto_awesome), findsNothing);
    await tester.enterText(find.byType(TextField), '25');
    await tester.pump();
    await tester.tap(find.text('Save score'));
    await tester.pumpAndSettle();
    expect(find.text('25'), findsOneWidget);
    expect(
        find.text('Last 5 breaks · 6  ·  5  ·  4  ·  3  ·  2'), findsOneWidget);
  });

  testWidgets('dry-run grouped taps keep one complete entry', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final observer = AiCoordinator(const AiConfig(mode: AiMode.dryRun));
    await tester.pumpWidget(MaterialApp(
        home: ScoreboardPage(
            player1Name: 'A', player2Name: 'B', observer: observer)));
    await tester.pump();
    expect(find.byIcon(Icons.auto_awesome), findsNothing);
    await tester.tap(find.text('+1').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final state = tester.state(find.byType(ScoreboardPage)) as dynamic;
    expect(state.player1.showScore, isFalse);
    expect(
      find.ancestor(
        of: find.text('1'),
        matching: find.byWidgetPredicate(
          (widget) => widget is Opacity && widget.opacity == 0,
        ),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('+1').first);
    await tester.pump();
    await tester.pump(const Duration(seconds: 6));
    final entries =
        observer.pending.where((e) => e['type'] == 'break_committed').toList();
    expect(entries.length, 1);
    expect(entries.single['submittedPoints'], 2);
    expect(entries.single['appliedScoreDelta'], 2);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('cancel additive input emits no entry and no AI in dry-run',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final observer = AiCoordinator(const AiConfig(mode: AiMode.dryRun));
    await tester.pumpWidget(MaterialApp(
        home: ScoreboardPage(
            player1Name: 'A', player2Name: 'B', observer: observer)));
    await tester.pump();
    await tester.tap(find.text('Add break').first);
    await tester.pumpAndSettle();
    expect(find.text('Add break for A'), findsOneWidget);
    expect(find.text('AI suggestion unavailable'), findsNothing);
    expect(find.byIcon(Icons.auto_awesome), findsNothing);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(
        observer.pending.where((e) => e['type'] == 'break_committed'), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
      'assist fills frozen score, waits for confirmation and records edited mismatch',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final time = DateTime.utc(2026, 10, 5);
    final transport = WidgetObserverTransport(() => time);
    final observer = AiCoordinator(const AiConfig(mode: AiMode.assist),
        transport: transport, clock: () => time);
    transport.prediction = () => {
          'predictionId': 'frozen-15',
          'status': 'available',
          'points': 15,
          'frameId': observer.frameId,
          'runId': observer.runId,
          'lastAppliedEventSequence': 1,
          'observationEpoch': 'camera-epoch',
          'activityVersion': 1,
          'expiresAt': time.add(const Duration(minutes: 1)).toIso8601String()
        };
    await tester.pumpWidget(MaterialApp(
        home: ScoreboardPage(
            player1Name: 'A', player2Name: 'B', observer: observer)));
    await tester.pump();
    await observer.sync();
    final state = tester.state(find.byType(ScoreboardPage)) as dynamic;
    state.openScoreInput(state.player1, true);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.auto_awesome), findsOneWidget);
    expect(find.text('Use AI suggestion · 15'), findsOneWidget);
    await tester.tap(find.widgetWithText(ActionChip, 'Use AI suggestion · 15'));
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '15');
    expect(state.player1.score, 0);
    expect(
        transport.events.where((e) => e['type'] == 'break_committed'), isEmpty);
    await tester.enterText(find.byType(TextField), '12');
    await tester.pump();
    await tester.tap(find.text('Add points'));
    await tester.pumpAndSettle();
    await observer.sync();
    expect(state.player1.score, 12);
    final entries = [...transport.events, ...observer.pending]
        .where((e) => e['type'] == 'break_committed')
        .toList();
    expect(entries, hasLength(1));
    expect(entries.single['predictionId'], 'frozen-15');
    expect(entries.single['submittedPoints'], 12);
    expect(entries.single['source'], 'ai_selected_edited');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('frozen suggestion expires while input stays manual and editable',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    var time = DateTime.utc(2026, 10, 5);
    final expires = time.add(const Duration(seconds: 5));
    final transport = WidgetObserverTransport(() => time);
    final observer = AiCoordinator(const AiConfig(mode: AiMode.assist),
        transport: transport, clock: () => time);
    transport.prediction = () => {
          'predictionId': 'expires',
          'status': 'available',
          'points': 15,
          'frameId': observer.frameId,
          'runId': observer.runId,
          'lastAppliedEventSequence': 1,
          'observationEpoch': 'camera-epoch',
          'activityVersion': 1,
          'expiresAt': expires.toIso8601String()
        };
    await tester.pumpWidget(MaterialApp(
        home: ScoreboardPage(
            player1Name: 'A', player2Name: 'B', observer: observer)));
    await tester.pump();
    await observer.sync();
    final state = tester.state(find.byType(ScoreboardPage)) as dynamic;
    state.openScoreInput(state.player1, true);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.auto_awesome), findsOneWidget);
    time = time.add(const Duration(seconds: 10));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byIcon(Icons.auto_awesome), findsNothing);
    expect(find.text('AI suggestion unavailable'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '9');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(state.player1.score, 9);
    final entries = [...transport.events, ...observer.pending]
        .where((e) => e['type'] == 'break_committed')
        .toList();
    expect(entries.single['source'], 'manual');
    expect(entries.single['predictionId'], 'expires');
    await tester.pumpWidget(const SizedBox());
  });
}
