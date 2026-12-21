import 'package:debt_ridder/data/finance_data.dart';
import 'package:debt_ridder/data/repository.dart';
import 'package:debt_ridder/logic/credit_score.dart';
import 'package:debt_ridder/logic/default_categories.dart';
import 'package:debt_ridder/logic/monthly.dart';
import 'package:debt_ridder/logic/reminders.dart';
import 'package:debt_ridder/logic/score_reader.dart';
import 'package:debt_ridder/models/budget.dart';
import 'package:debt_ridder/models/credit_score.dart';
import 'package:debt_ridder/screens/credit_score_screen.dart';
import 'package:debt_ridder/services/reminders.dart';
import 'package:debt_ridder/services/score_scanner.dart';
import 'package:debt_ridder/theme.dart';
import 'package:debt_ridder/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final today = DateTime(2026, 12, 21);

/// A Credit Karma-style screen: two big scores, a gauge, small text.
const karma = [
  OcrLine('9:41', 30),
  OcrLine('TransUnion', 40),
  OcrLine('742', 160),
  OcrLine('300', 20),
  OcrLine('850', 20),
  OcrLine('+5 pts since Nov 12', 28),
  OcrLine('Equifax', 40),
  OcrLine('738', 150),
  OcrLine('VantageScore® 3.0', 24),
  OcrLine('Credit Karma', 30),
];

class FakeScanner implements ScoreScanner {
  FakeScanner(this.reading);

  final ScoreReading reading;
  final paths = <String>[];

  @override
  Future<String?> pickImage() async => 'picked.png';

  @override
  Future<ScoreReading> read(String imagePath) async {
    paths.add(imagePath);
    return reading;
  }
}

class FakeReminders implements ReminderService {
  final calls = <List<Reminder>>[];

  @override
  Future<bool> enable() async => true;

  @override
  Future<void> replaceAll(List<Reminder> reminders) async => calls.add(reminders);
}

Future<MemoryRepository> pump(WidgetTester tester, Widget screen, {List<CreditScore> scores = const []}) async {
  tester.view.physicalSize = const Size(1440, 3088);
  tester.view.devicePixelRatio = 3.5;
  addTearDown(tester.view.reset);
  final repo = MemoryRepository(categories: defaultCategories, creditScores: scores);
  final data = FinanceData(repo, clock: () => today);
  addTearDown(data.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Brightness.light),
      home: AppScope(data: data, child: screen),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  group('reading a screenshot', () {
    test('the big numbers win; gauge ends, times and small text don\'t', () {
      final r = readScore(karma);
      expect(r.scores, [742, 738]);
      expect(r.source, 'TransUnion VantageScore 3.0');
    });

    test('a score named in a sentence, next to dollar amounts', () {
      final r = readScore(const [
        OcrLine('Balance \$1,250', 80),
        OcrLine('\$742', 90),
        OcrLine('Your FICO® Score 8 is 715', 30),
        OcrLine('Data from Experian', 20),
      ]);
      expect(r.scores, [715]);
      expect(r.source, 'Experian FICO 8');
    });

    test('nothing that looks like a score', () {
      final r = readScore(const [OcrLine('Payments', 40), OcrLine('\$1,234.56', 80), OcrLine('12/21', 30)]);
      expect(r.found, isFalse);
      expect(r.source, isNull);
    });

    test('a gauge with only one end showing still keeps a real score', () {
      expect(readScore(const [OcrLine('680', 60), OcrLine('850', 20)]).scores, [680]);
      expect(readScore(const [OcrLine('680', 60), OcrLine('300', 20), OcrLine('850', 20)]).scores, [680]);
    });

    test('where it came from', () {
      expect(scoreSource('Experian FICO Score 8'), 'Experian FICO 8');
      expect(scoreSource('Your FICO score from Equifax'), 'Equifax FICO');
      expect(scoreSource('Credit Karma'), 'Credit Karma');
      expect(scoreSource('CreditWise from Capital One'), 'CreditWise');
      expect(scoreSource('Nothing here'), isNull);
    });
  });

  group('monthly reminder', () {
    test('next three months on the chosen day; this month once its score is in', () {
      final none = ScoreHistory([]);
      final early = scoreReminders(history: none, now: DateTime(2026, 12, 3, 8), day: 5);
      expect(
        [for (final r in early) r.at],
        [DateTime(2026, 12, 5, 9), DateTime(2027, 1, 5, 9), DateTime(2027, 2, 5, 9)],
      );
      expect(early.every((r) => r.payload == addScorePayload), isTrue);
      expect(early.map((r) => r.id).toSet().length, 3);

      final done = ScoreHistory([CreditScore(month: Month(2026, 12), score: 700)]);
      final later = scoreReminders(history: done, now: DateTime(2026, 12, 3, 8), day: 5);
      expect(later.first.at, DateTime(2027, 1, 5, 9));
      expect(later.length, 3);

      final past = scoreReminders(history: none, now: DateTime(2026, 12, 5, 10), day: 5);
      expect(past.first.at, DateTime(2027, 1, 5, 9), reason: 'today\'s 9 AM has passed');
    });

    test('the day is kept with the other settings', () {
      final p = UserPrefs.fromMap(const UserPrefs(scoreReminderDay: 12).toMap());
      expect(p.scoreReminderDay, 12);
      expect(p.copyWith(clearScoreReminder: true).scoreReminderDay, isNull);
      expect(UserPrefs.fromMap(const {'scoreReminderDay': 31}).scoreReminderDay, 28);
    });

    testWidgets('scheduled with the other reminders', (tester) async {
      final reminders = FakeReminders();
      final repo = MemoryRepository(categories: defaultCategories, prefs: const UserPrefs(scoreReminderDay: 5));
      final data = FinanceData(repo, reminders: reminders, clock: () => today);
      addTearDown(data.dispose);
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(reminders.calls.last.map((r) => r.title), everyElement('Time to add your credit score'));
      expect(reminders.calls.last.first.at, DateTime(2027, 1, 5, 9));

      await data.setScoreReminder(null);
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(reminders.calls.last, isEmpty);
    });

    testWidgets('turned on from the credit score screen', (tester) async {
      final repo = await pump(tester, CreditScoreScreen(today: today, scanner: FakeScanner(const ScoreReading())));
      await tester.tap(find.byKey(const Key('scoreReminder')));
      await tester.pumpAndSettle();
      expect(repo.prefs.scoreReminderDay, 5);
      expect(find.byKey(const Key('scoreReminderDay')), findsOneWidget);
      await tester.tap(find.byKey(const Key('scoreReminder')));
      await tester.pumpAndSettle();
      expect(repo.prefs.scoreReminderDay, isNull);
    });
  });

  group('adding from a screenshot', () {
    testWidgets('"From a screenshot" fills in the score and source; a second score is a tap away', (tester) async {
      final scanner = FakeScanner(readScore(karma));
      final repo = await pump(tester, CreditScoreScreen(today: today, scanner: scanner));
      await tester.tap(find.byKey(const Key('addScore')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('scoreFromImage')));
      await tester.pumpAndSettle();
      expect(scanner.paths, ['picked.png']);
      expect(tester.widget<TextField>(find.byKey(const Key('scoreField'))).controller!.text, '742');
      expect(find.text('Found more than one: tap the right one.'), findsOneWidget);
      await tester.tap(find.byKey(const Key('found_738')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('saveScore')));
      await tester.pumpAndSettle();
      final saved = repo.creditScores['2026-12']!;
      expect((saved.score, saved.source), (738, 'TransUnion VantageScore 3.0'));
    });

    testWidgets('a shared screenshot opens the entry already filled in', (tester) async {
      final scanner = FakeScanner(const ScoreReading(scores: [701], source: 'Experian FICO 8'));
      final repo = await pump(
        tester,
        CreditScoreScreen(today: today, add: true, imagePath: 'shared.png', scanner: scanner),
      );
      expect(scanner.paths, ['shared.png']);
      expect(tester.widget<TextField>(find.byKey(const Key('scoreField'))).controller!.text, '701');
      expect(find.text('Read from the picture. Check it.'), findsOneWidget);
      await tester.tap(find.byKey(const Key('saveScore')));
      await tester.pumpAndSettle();
      expect(repo.creditScores['2026-12']!.score, 701);
    });

    testWidgets('no score found: says so and leaves it to type', (tester) async {
      await pump(
        tester,
        CreditScoreScreen(today: today, add: true, imagePath: 'cat.png', scanner: FakeScanner(const ScoreReading())),
      );
      expect(find.text('Couldn\'t find a score in that picture. Type it in.'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byKey(const Key('saveScore'))).onPressed, isNull);
    });
  });
}
