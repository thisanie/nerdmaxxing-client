import 'package:flutter_test/flutter_test.dart';
import 'package:nerdmaxxing_client/models/daily_quest.dart';

void main() {
  Map<String, dynamic> archiveItem({
    String? status,
    String? attemptId,
    int auraAwarded = 0,
    bool canReplay = true,
  }) => {
    'local_date': '2026-12-20',
    'quest': {
      'id': 'quest-20',
      'title': 'Explain a Black Hole',
      'short_description': 'Explain the idea in your own words.',
      'instructions': 'Learn about black holes and explain one key idea.',
      'category': 'KNOWLEDGE',
      'estimated_minutes': 10,
      'verification_type': 'QUIZ',
      'aura_reward': 20,
    },
    'attempt_id': attemptId,
    'status': status,
    'aura_awarded': auraAwarded,
    'can_replay': canReplay,
  };

  test('parses an available archive item and its backend reward', () {
    final item = DailyQuestArchiveItem.fromJson(archiveItem());

    expect(item.localDate, '2026-12-20');
    expect(item.quest.title, 'Explain a Black Hole');
    expect(item.quest.auraReward, 20);
    expect(item.status, isNull);
    expect(item.auraAwarded, 0);
    expect(item.canReplay, isTrue);
    expect(item.attempt, isNull);
  });

  test('uses backend completion state and awarded Aura', () {
    final item = DailyQuestArchiveItem.fromJson(
      archiveItem(
        status: 'completed',
        attemptId: 'attempt-20',
        auraAwarded: 20,
        canReplay: false,
      ),
    );

    expect(item.isCompleted, isTrue);
    expect(item.canReplay, isFalse);
    expect(item.auraAwarded, 20);
    expect(item.attempt?.isCompleted, isTrue);
  });

  test('preserves pending-review state without treating it as complete', () {
    final item = DailyQuestArchiveItem.fromJson(
      archiveItem(
        status: 'PENDING_REVIEW',
        attemptId: 'attempt-review',
        canReplay: false,
      ),
    );

    expect(item.isPendingReview, isTrue);
    expect(item.isCompleted, isFalse);
    expect(item.attempt?.isPendingReview, isTrue);
  });

  test('rejects archive responses without an authoritative replay flag', () {
    final response = archiveItem()..remove('can_replay');

    expect(
      () => DailyQuestArchiveItem.fromJson(response),
      throwsFormatException,
    );
  });
}
