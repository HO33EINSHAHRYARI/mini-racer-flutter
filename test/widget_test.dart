import 'package:flutter_test/flutter_test.dart';
import 'package:mini_racer/engine/track_builder.dart';
import 'package:mini_racer/main.dart';
import 'package:mini_racer/models/game_data.dart';
import 'package:mini_racer/services/api_service.dart';

void main() {
  test('Track builder and calendar configs generate valid non-negative tracks', () {
    final daily = getDailyConfig(0);
    final weekly = getWeeklyConfig();
    expect(daily.id.startsWith('daily_'), isTrue);
    expect(weekly.id.startsWith('weekly_'), isTrue);
    expect(weekly.id.contains('-'), isFalse);

    for (final cfg in [daily, weekly, ...kAlwaysOnModes]) {
      final built = buildTrack(cfg);
      expect(built.pts.length, greaterThan(100));
      expect(built.totalLen, greaterThan(1500));
      expect(built.goldMs, lessThan(built.silverMs));
      expect(built.silverMs, lessThan(built.bronzeMs));

      final near = findNearestTrackPoint(built, built.pts.first.x, built.pts.first.y, 0);
      expect(near.idx, 0);
      expect(near.dist, lessThan(1.0));
    }
  });

  test('GhostData.fromJson skips malformed frames without throwing', () {
    final ghost = GhostData.fromJson({
      'player': 'Tester',
      'time_ms': 12345,
      'car': 'f1_standard',
      'frames': [
        [0.0, 10.0, 20.0, 0.5],
        [0.04, null, 21.0, 0.5],
        ['bad', 12.0, 22.0, 0.5],
        [0.08, 13.0],
        [0.12, 14.0, 24.0, 0.6],
      ],
    });
    expect(ghost.frames.length, 2);
    expect(ghost.frames.first, [0.0, 10.0, 20.0, 0.5]);
    expect(ghost.frames.last, [0.12, 14.0, 24.0, 0.6]);
  });

  testWidgets('MiniRacerApp renders SplashScreen branding cleanly', (WidgetTester tester) async {
    await tester.pumpWidget(const MiniRacerApp());
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.textContaining('APEX'), findsOneWidget);
  });
}
