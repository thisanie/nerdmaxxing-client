import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:nerdmaxxing_client/models/challenge.dart';
import 'package:nerdmaxxing_client/models/challenge_detail.dart';
import 'package:nerdmaxxing_client/models/daily_quest.dart';
import 'package:nerdmaxxing_client/models/evidence_submission.dart';
import 'package:nerdmaxxing_client/models/notification.dart';
import 'package:nerdmaxxing_client/providers/notification_badge_provider.dart';
import 'package:nerdmaxxing_client/screens/notifications/notifications_screen.dart';
import 'package:nerdmaxxing_client/services/api_client.dart';
import 'package:nerdmaxxing_client/services/challenges_service.dart';
import 'package:nerdmaxxing_client/services/daily_quests_service.dart';
import 'package:nerdmaxxing_client/services/evidence_service.dart';
import 'package:nerdmaxxing_client/services/notifications_service.dart';
import 'package:nerdmaxxing_client/services/token_storage.dart';
import 'package:nerdmaxxing_client/utils/notification_result_target.dart';

void main() {
  test('resolves both rejection deep-link formats and legacy identifiers', () {
    final challengeTarget = NotificationResultTarget.fromData({
      'deep_link': 'nerdmaxxing://evidence/result/submission-1',
    });
    expect(challengeTarget?.kind, NotificationResultKind.challengeEvidence);
    expect(challengeTarget?.id, 'submission-1');
    final questTarget = NotificationResultTarget.fromData({
      'deep_link': 'nerdmaxxing://daily-quest/result/attempt-1',
    });
    expect(questTarget?.kind, NotificationResultKind.dailyQuest);
    expect(questTarget?.id, 'attempt-1');
    expect(
      NotificationResultTarget.fromData({
        'type': 'EVIDENCE_REJECTED',
        'submission_id': 'legacy-submission',
      })?.id,
      'legacy-submission',
    );
    expect(
      NotificationResultTarget.fromData({
        'type': 'DAILY_QUEST_REJECTED',
        'daily_quest_attempt_id': 'legacy-attempt',
      })?.id,
      'legacy-attempt',
    );
    expect(
      NotificationResultTarget.fromData({
        'type': 'EVIDENCE_APPROVED',
        'deep_link': 'nerdmaxxing://evidence/result/approved-submission',
      }),
      isNull,
    );
  });

  test('parses a Daily Quest review note from the result response', () {
    final result = DailyQuestAttemptResult.fromJson({
      'attempt_id': 'attempt-1',
      'status': 'REJECTED',
      'review_note': 'Please submit a clearer image.',
    });

    expect(result.reviewNote, 'Please submit a clearer image.');
  });

  testWidgets('tapping rejected challenge notification loads the full note', (
    tester,
  ) async {
    final notificationService = _FakeNotificationsService([
      AppNotification.fromJson({
        'id': 'notification-1',
        'type': 'EVIDENCE_REJECTED',
        'body': 'Short challenge feedback preview',
        'data': {
          'submission_id': 'submission-1',
          'deep_link': 'nerdmaxxing://evidence/result/submission-1',
        },
      }),
    ]);
    final evidenceService = _FakeEvidenceService();
    await _pumpNotifications(
      tester,
      notificationService: notificationService,
      evidenceService: evidenceService,
      challengesService: _FakeChallengesService(),
      dailyQuestsService: _FakeDailyQuestsService(),
    );

    await tester.tap(find.text('Short challenge feedback preview'));
    await tester.pumpAndSettle();

    expect(find.text('Evidence rejected'), findsWidgets);
    expect(find.text('Full challenge feedback'), findsOneWidget);
    expect(find.text('Submit new evidence'), findsNothing);
    expect(evidenceService.submissionFetches, 1);
    expect(evidenceService.verdictFetches, 1);
    expect(notificationService.markedRead, ['notification-1']);
  });

  testWidgets('tapping rejected Daily Quest notification loads full note', (
    tester,
  ) async {
    final notificationService = _FakeNotificationsService([
      AppNotification.fromJson({
        'id': 'notification-2',
        'type': 'DAILY_QUEST_REJECTED',
        'body': 'Short Daily Quest feedback preview',
        'data': {
          'daily_quest_attempt_id': 'attempt-1',
          'deep_link': 'nerdmaxxing://daily-quest/result/attempt-1',
        },
      }),
    ]);
    final dailyQuestsService = _FakeDailyQuestsService(
      result: const DailyQuestAttemptResult(
        attemptId: 'attempt-1',
        status: 'REJECTED',
        completionStatus: 'REJECTED',
        auraAwarded: 0,
        dayStreak: 0,
        timezone: 'UTC',
        reviewNote: 'Full Daily Quest feedback',
      ),
    );
    await _pumpNotifications(
      tester,
      notificationService: notificationService,
      evidenceService: _FakeEvidenceService(),
      challengesService: _FakeChallengesService(),
      dailyQuestsService: dailyQuestsService,
    );

    await tester.tap(find.text('Short Daily Quest feedback preview'));
    await tester.pumpAndSettle();

    expect(find.text('Daily Quest evidence rejected'), findsWidgets);
    expect(find.text('Full Daily Quest feedback'), findsOneWidget);
    expect(find.text('Submit new evidence'), findsNothing);
    expect(dailyQuestsService.requestedAttemptIds, ['attempt-1']);
    expect(notificationService.markedRead, ['notification-2']);
  });

  testWidgets('shows missing review note and preview when no note is returned', (
    tester,
  ) async {
    await _pumpNotifications(
      tester,
      notificationService: _FakeNotificationsService([
        AppNotification.fromJson({
          'id': 'notification-3',
          'type': 'DAILY_QUEST_REJECTED',
          'body': 'Preview only',
          'data': {'daily_quest_attempt_id': 'attempt-2'},
        }),
      ]),
      evidenceService: _FakeEvidenceService(),
      challengesService: _FakeChallengesService(),
      dailyQuestsService: _FakeDailyQuestsService(
        result: const DailyQuestAttemptResult(
          attemptId: 'attempt-2',
          status: 'REJECTED',
          completionStatus: 'REJECTED',
          auraAwarded: 0,
          dayStreak: 0,
          timezone: 'UTC',
        ),
      ),
    );

    await tester.tap(find.text('Preview only'));
    await tester.pumpAndSettle();

    expect(find.text('No review note was provided.'), findsOneWidget);
  });

  testWidgets('shows a retryable error and preview when result fetch fails', (
    tester,
  ) async {
    await _pumpNotifications(
      tester,
      notificationService: _FakeNotificationsService([
        AppNotification.fromJson({
          'id': 'notification-4',
          'type': 'DAILY_QUEST_REJECTED',
          'body': 'Preview before fetch failure',
          'data': {
            'daily_quest_attempt_id': 'missing-attempt',
            'deep_link':
                'nerdmaxxing://daily-quest/result/missing-attempt',
          },
        }),
      ]),
      evidenceService: _FakeEvidenceService(),
      challengesService: _FakeChallengesService(),
      dailyQuestsService: _FakeDailyQuestsService(
        error: ApiException(404, 'not found'),
      ),
    );

    await tester.tap(find.text('Preview before fetch failure'));
    await tester.pumpAndSettle();

    expect(find.text('This result is no longer available.'), findsOneWidget);
    expect(find.text('Preview before fetch failure'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });
}

Future<void> _pumpNotifications(
  WidgetTester tester, {
  required _FakeNotificationsService notificationService,
  required _FakeEvidenceService evidenceService,
  required _FakeChallengesService challengesService,
  required _FakeDailyQuestsService dailyQuestsService,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MultiProvider(
        providers: [
          Provider<NotificationsService>.value(value: notificationService),
          Provider<NotificationBadgeController>.value(
            value: NotificationBadgeController(notificationService),
          ),
          Provider<EvidenceService>.value(value: evidenceService),
          Provider<ChallengesService>.value(value: challengesService),
          Provider<DailyQuestsService>.value(value: dailyQuestsService),
        ],
        child: const MaterialApp(home: NotificationsScreen()),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class _FakeApiClient extends ApiClient {
  _FakeApiClient() : super(tokenStorage: TokenStorage());
}

class _FakeNotificationsService extends NotificationsService {
  _FakeNotificationsService(this.notifications) : super(_FakeApiClient());

  final List<AppNotification> notifications;
  final List<String> markedRead = [];

  @override
  Future<List<AppNotification>> list({
    bool unreadOnly = false,
    int limit = 50,
    int offset = 0,
  }) async => notifications;

  @override
  Future<void> markRead(String notificationId) async {
    markedRead.add(notificationId);
  }
}

class _FakeEvidenceService extends EvidenceService {
  _FakeEvidenceService() : super(_FakeApiClient());

  int submissionFetches = 0;
  int verdictFetches = 0;

  @override
  Future<EvidenceSubmission?> getSubmission(String submissionId) async {
    submissionFetches++;
    return EvidenceSubmission(
      id: submissionId,
      challengeId: 'challenge-1',
      participantId: 'participation-1',
      userId: 'owner-1',
      status: 'REJECTED',
      reviewReason: 'Full challenge feedback',
    );
  }

  @override
  Future<EvidenceApprovalStatus> getApprovalStatus(String submissionId) async {
    verdictFetches++;
    return const EvidenceApprovalStatus(
      isApproved: false,
      note: 'Full challenge feedback',
    );
  }
}

class _FakeChallengesService extends ChallengesService {
  _FakeChallengesService() : super(_FakeApiClient());

  final Challenge challenge = Challenge.fromJson({
    'id': 'challenge-1',
    'slug': 'test-challenge',
    'title': 'Test challenge',
  });

  @override
  Future<List<Challenge>> list({
    int limit = 20,
    int offset = 0,
    String? category,
  }) async => [challenge];

  @override
  Future<ChallengeDetail> getDetailBySlug(String slug) async =>
      ChallengeDetail.fromJson({
        'challenge': {
          'id': 'challenge-1',
          'slug': slug,
          'title': 'Test challenge',
        },
        'verification': {'type': 'SELF_REPORTED'},
        'verification_state': {'status': 'REJECTED', 'can_retry': false},
      });
}

class _FakeDailyQuestsService extends DailyQuestsService {
  _FakeDailyQuestsService({this.result, this.error}) : super(_FakeApiClient());

  final DailyQuestAttemptResult? result;
  final ApiException? error;
  final List<String> requestedAttemptIds = [];

  @override
  Future<DailyQuestAttemptResult> getAttemptResult(String attemptId) async {
    requestedAttemptIds.add(attemptId);
    if (error != null) throw error!;
    return result ??
        DailyQuestAttemptResult(
          attemptId: attemptId,
          status: 'REJECTED',
          completionStatus: 'REJECTED',
          auraAwarded: 0,
          dayStreak: 0,
          timezone: 'UTC',
        );
  }
}
