import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pbs_pawsitivecode/core/ai/ai_quota.dart';
import 'package:pbs_pawsitivecode/core/ai/gemini_day_finder.dart';
import 'package:pbs_pawsitivecode/core/domain/ai_day_finder.dart';

/// Pretends days 1 to 20 after [fromDate] are open, except that evenings
/// are only open on even dates.
class _OpenDays implements AiDayFinderService {
  @override
  List<SuggestedDay> suggestDays({
    required String sessionType,
    required String timeOfDay,
    required DateTime fromDate,
    DateTime? maternityDueDate,
    String? location,
    Duration duration = const Duration(hours: 1),
    int limit = 3,
  }) => [
    for (var i = 1; i <= limit; i++)
      if (timeOfDay != 'Evening' || (fromDate.day + i).isEven)
        SuggestedDay(
          date: DateTime(fromDate.year, fromDate.month, fromDate.day + i),
          reason: 'Open studio availability',
          recommendedTime: '9:00 AM',
        ),
  ];
}

void main() {
  final today = DateTime(2026, 12, 22);
  String picks(List<Map<String, String>> list) => jsonEncode({'picks': list});

  Future<DayFinderResult> ask(
    GeminiCall call, {
    String wish = 'a weekend after Christmas',
  }) => GeminiDayFinder(fallback: _OpenDays(), callGemini: call).suggest(
    sessionType: 'Graduation',
    timeOfDay: 'Morning',
    fromDate: today,
    wish: wish,
  );

  test('Gemini picks open days and its reasons are shown', () async {
    String? prompt;
    final result = await ask((p) async {
      prompt = p;
      return picks([
        {
          'date': '2026-12-26',
          'timeOfDay': 'Morning',
          'reason': 'Saturday after Christmas',
        },
        {
          'date': '2026-12-27',
          'timeOfDay': 'Morning',
          'reason': 'Sunday after Christmas',
        },
      ]);
    });
    expect(result.usedGemini, isTrue);
    expect(result.days.map((d) => d.date), [
      DateTime(2026, 12, 26),
      DateTime(2026, 12, 27),
    ]);
    expect(result.days.first.reason, 'Saturday after Christmas');
    expect(prompt, contains('2026-12-26 (Saturday): Morning'));
    expect(result.days.first.recommendedTime, '9:00 AM');
    expect(prompt, contains('a weekend after Christmas'));
  });

  test('days Gemini makes up are ignored', () async {
    final result = await ask(
      (_) async => picks([
        {'date': '2027-03-01', 'timeOfDay': 'Morning', 'reason': 'Not open'},
        {'date': '2026-12-27', 'timeOfDay': 'Evening', 'reason': 'Closed'},
        {'date': '2026-12-25', 'timeOfDay': 'Morning', 'reason': 'Xmas'},
      ]),
    );
    expect(result.days.map((d) => d.date), [DateTime(2026, 12, 25)]);
  });

  test('Gemini can switch to the evening when the customer asks', () async {
    String? prompt;
    final result = await ask((p) async {
      prompt = p;
      return picks([
        {'date': '2026-12-24', 'timeOfDay': 'Evening', 'reason': 'Evening'},
      ]);
    }, wish: 'any evening');
    expect(
      prompt,
      contains(
        '2026-12-24 (Thursday): Morning, Afternoon, Golden Hour, Evening',
      ),
    );
    expect(
      prompt,
      contains('2026-12-23 (Wednesday): Morning, Afternoon, Golden Hour\n'),
    );
    expect(result.usedGemini, isTrue);
    expect(result.days.single.date, DateTime(2026, 12, 24));
    expect(result.days.single.recommendedTime, '7:00 PM');
  });

  test('falls back to the nearest open days when Gemini fails', () async {
    final result = await ask((_) async => throw Exception('quota exceeded'));
    expect(result.usedGemini, isFalse);
    expect(result.days, hasLength(3));
    expect(result.days.first.date, DateTime(2026, 12, 23));
    expect(result.notice, contains('unavailable'));
  });

  test('falls back when Gemini is too slow', () async {
    final result =
        await GeminiDayFinder(
          fallback: _OpenDays(),
          timeout: const Duration(milliseconds: 10),
          callGemini: (_) => Completer<String?>().future,
        ).suggest(
          sessionType: 'Family',
          timeOfDay: 'Morning',
          fromDate: today,
          wish: 'any Friday',
        );
    expect(result.usedGemini, isFalse);
    expect(result.days, hasLength(3));
  });

  test('a reply that is not JSON falls back', () async {
    final result = await ask((_) async => 'Sure! How about Saturday?');
    expect(result.usedGemini, isFalse);
    expect(result.days, hasLength(3));
  });

  test('without a wish Gemini is not called', () async {
    var called = false;
    final result = await ask((_) async {
      called = true;
      return null;
    }, wish: '  ');
    expect(called, isFalse);
    expect(result.days, hasLength(3));
    expect(result.notice, isNull);
  });

  group('5-second fallback (SRS AI06)', () {
    test('the normal timeout is 5 seconds', () {
      expect(GeminiDayFinder.defaultTimeout, const Duration(seconds: 5));
      expect(
        GeminiDayFinder(fallback: _OpenDays()).timeout,
        const Duration(seconds: 5),
      );
    });

    /// Asks with the normal 5-second timeout while Gemini takes [delay] to
    /// answer. The test clock is fake, so no real time passes.
    List<DayFinderResult> askWithDelay(Duration delay) {
      final results = <DayFinderResult>[];
      GeminiDayFinder(
            fallback: _OpenDays(),
            callGemini: (_) => Future.delayed(
              delay,
              () => picks([
                {
                  'date': '2026-12-26',
                  'timeOfDay': 'Morning',
                  'reason': 'Weekend after Christmas',
                },
              ]),
            ),
          )
          .suggest(
            sessionType: 'Graduation',
            timeOfDay: 'Morning',
            fromDate: today,
            wish: 'a weekend after Christmas',
          )
          .then(results.add);
      return results;
    }

    testWidgets('an answer at 4.8 seconds is used', (tester) async {
      final results = askWithDelay(const Duration(milliseconds: 4800));
      await tester.pump(const Duration(milliseconds: 4900));
      expect(results.single.usedGemini, isTrue);
      expect(results.single.days.single.date, DateTime(2026, 12, 26));
    });

    testWidgets('no answer by 5 seconds shows the nearest open days', (
      tester,
    ) async {
      final results = askWithDelay(const Duration(seconds: 8));
      await tester.pump(const Duration(milliseconds: 4900));
      expect(results, isEmpty, reason: 'still waiting at 4.9 seconds');

      await tester.pump(const Duration(milliseconds: 200));
      final result = results.single;
      expect(result.usedGemini, isFalse);
      expect(result.notice, contains('unavailable'));
      expect(result.days, hasLength(3), reason: 'local days to pick from');
      // Let Gemini's late answer finish; it is ignored.
      await tester.pump(const Duration(seconds: 3));
      expect(results, hasLength(1));
    });
  });

  group('one 5-second deadline for the quota check and Gemini', () {
    /// The quota check takes [quotaDelay], then Gemini takes [geminiDelay].
    List<DayFinderResult> askSlowly(Duration quotaDelay, Duration geminiDelay) {
      final results = <DayFinderResult>[];
      GeminiDayFinder(
            fallback: _OpenDays(),
            quota: () => Future.delayed(quotaDelay, () => null),
            callGemini: (_) => Future.delayed(
              geminiDelay,
              () => picks([
                {'date': '2026-12-26', 'timeOfDay': 'Morning', 'reason': 'x'},
              ]),
            ),
          )
          .suggest(
            sessionType: 'Graduation',
            timeOfDay: 'Morning',
            fromDate: today,
            wish: 'a weekend after Christmas',
          )
          .then(results.add);
      return results;
    }

    testWidgets('a 3-second quota check plus a slow reply falls back at 5 s', (
      tester,
    ) async {
      final results = askSlowly(
        const Duration(seconds: 3),
        const Duration(seconds: 5),
      );
      await tester.pump(const Duration(milliseconds: 4900));
      expect(results, isEmpty, reason: 'still waiting at 4.9 seconds');

      await tester.pump(const Duration(milliseconds: 200));
      expect(results.single.usedGemini, isFalse);
      expect(results.single.notice, contains('unavailable'));
      await tester.pump(const Duration(seconds: 4));
      expect(results, hasLength(1));
    });

    testWidgets('a 3-second quota check plus a 1-second reply is used', (
      tester,
    ) async {
      final results = askSlowly(
        const Duration(seconds: 3),
        const Duration(seconds: 1),
      );
      await tester.pump(const Duration(milliseconds: 4100));
      expect(results.single.usedGemini, isTrue);
    });
  });

  group('daily AI limit (SRS NFR-AI-03)', () {
    test('a refused request shows the nearest open days', () async {
      var called = false;
      final result =
          await GeminiDayFinder(
            fallback: _OpenDays(),
            quota: () async => AiQuotaRefusal.daily,
            callGemini: (_) async {
              called = true;
              return null;
            },
          ).suggest(
            sessionType: 'Graduation',
            timeOfDay: 'Morning',
            fromDate: today,
            wish: 'any Friday',
          );
      expect(called, isFalse);
      expect(result.usedGemini, isFalse);
      expect(result.days, hasLength(3));
      expect(result.notice, contains("today's AI suggestions"));
    });

    test('an allowed request goes to Gemini', () async {
      var used = 0;
      final result =
          await GeminiDayFinder(
            fallback: _OpenDays(),
            quota: () async {
              used++;
              return null;
            },
            callGemini: (_) async => picks([
              {'date': '2026-12-24', 'timeOfDay': 'Morning', 'reason': 'Soon'},
            ]),
          ).suggest(
            sessionType: 'Graduation',
            timeOfDay: 'Morning',
            fromDate: today,
            wish: 'any Thursday',
          );
      expect(used, 1);
      expect(result.usedGemini, isTrue);
    });
  });
}
