import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/participation.dart';
import '../models/progress_log.dart';
import '../models/user_stats.dart';
import '../models/leaderboard.dart';
import '../services/leaderboard_service.dart';
import '../services/participation_service.dart';
import '../services/profile_service.dart';

final participationServiceProvider = Provider<ParticipationService>(
  (ref) => throw UnimplementedError('ParticipationService is not configured.'),
);

final profileServiceProvider = Provider<ProfileService>(
  (ref) => throw UnimplementedError('ProfileService is not configured.'),
);

final leaderboardServiceProvider = Provider<LeaderboardService>(
  (ref) => throw UnimplementedError('LeaderboardService is not configured.'),
);

final participationControllerProvider =
    AsyncNotifierProvider<ParticipationController, List<Participation>>(
      ParticipationController.new,
    );

final progressLogsProvider = FutureProvider.autoDispose
    .family<List<ProgressLog>, String>((ref, participantId) async {
      final service = ref.watch(participationServiceProvider);
      return service.listProgress(participantId, limit: 100);
    });

final myStatsProvider = AsyncNotifierProvider.autoDispose<MyStatsController, UserStats>(
  MyStatsController.new,
);

final leaderboardVisibilityProvider = AsyncNotifierProvider.family<
  LeaderboardVisibilityController,
  bool,
  String
>(LeaderboardVisibilityController.new);

final leaderboardProvider = FutureProvider.autoDispose
    .family<Leaderboard, ({String period, String metric, String? playerRank})>((
      ref,
      filters,
    ) {
      return ref
          .watch(leaderboardServiceProvider)
          .getLeaderboard(
            period: filters.period,
            metric: filters.metric,
            playerRank: filters.playerRank,
          );
    });

final myCompletedChallengesProvider = FutureProvider.autoDispose((ref) {
  return ref.watch(profileServiceProvider).listMyCompletedChallenges();
});

final myCreatedChallengesProvider = FutureProvider.autoDispose((ref) {
  return ref.watch(profileServiceProvider).listMyCreatedChallenges();
});

class ParticipationController extends AsyncNotifier<List<Participation>> {
  ParticipationService get _service => ref.read(participationServiceProvider);

  @override
  Future<List<Participation>> build() async {
    final cached = await _service.getCachedMine();
    if (cached != null) state = AsyncData(cached);
    try {
      return await _service.listMine();
    } catch (_) {
      if (cached != null) return cached;
      rethrow;
    }
  }

  Future<void> refresh() async {
    final cached = state.valueOrNull;
    state = await AsyncValue.guard(() async {
      try {
        return await _service.listMine();
      } catch (_) {
        if (cached != null) return cached;
        rethrow;
      }
    });
  }

  Future<Participation> accept(String slug) async {
    final participation = await _service.accept(slug);
    _replace(participation);
    return participation;
  }

  Future<Participation> updateStatus(
    String participantId,
    String status,
  ) async {
    final participation = await _service.updateStatus(participantId, status);
    _replace(participation);
    return participation;
  }

  Future<ProgressLog> logProgress(
    String participantId, {
    required double hoursSpent,
    String? note,
  }) async {
    await _moveToInProgressUnlessSubmitted(participantId);
    final log = await _service.logProgress(
      participantId,
      hoursSpent: hoursSpent,
      note: note,
    );
    ref.invalidate(progressLogsProvider(participantId));
    ref.invalidate(myStatsProvider);
    ref.invalidate(myCompletedChallengesProvider);
    ref.invalidate(myCreatedChallengesProvider);
    return log;
  }

  Future<ResourceCompletion> completeResource(
    String participantId, {
    required String milestoneId,
    required String resourceId,
    int? resourceMinutes,
    String? note,
  }) async {
    await _moveToInProgressUnlessSubmitted(participantId);
    final result = await _service.completeResource(
      participantId,
      milestoneId: milestoneId,
      resourceId: resourceId,
      resourceMinutes: resourceMinutes,
      note: note,
    );
    ref.invalidate(progressLogsProvider(participantId));
    ref.invalidate(myStatsProvider);
    ref.invalidate(myCompletedChallengesProvider);
    ref.invalidate(myCreatedChallengesProvider);
    return result;
  }

  Future<MetricAttempt> logMetricAttempt(
    String participantId, {
    required String metricKey,
    required double value,
    required String unit,
    String? note,
  }) async {
    await _moveToInProgressUnlessSubmitted(participantId);
    final result = await _service.logMetricAttempt(
      participantId,
      metricKey: metricKey,
      value: value,
      unit: unit,
      note: note,
    );
    ref.invalidate(myStatsProvider);
    ref.invalidate(myCompletedChallengesProvider);
    ref.invalidate(myCreatedChallengesProvider);
    return result;
  }

  void add(Participation participation) => _replace(participation);

  Future<void> _moveToInProgressUnlessSubmitted(String participantId) async {
    final participation = state.valueOrNull
        ?.where((item) => item.id == participantId)
        .firstOrNull;
    final status = participation?.status.toUpperCase();
    if (status == 'ACCEPTED' || status == 'PAUSED') {
      await updateStatus(participantId, 'IN_PROGRESS');
    }
  }

  void markEvidenceSubmitted(String participantId) {
    final participation = state.valueOrNull
        ?.where((item) => item.id == participantId)
        .firstOrNull;
    if (participation == null) return;
    _replace(
      participation.copyWith(
        status: 'SUBMITTED',
        verificationStatus: 'PENDING',
      ),
    );
  }

  Participation? forChallenge(String challengeId) {
    final items = state.valueOrNull ?? const <Participation>[];
    for (final participation in items) {
      if (participation.challengeId == challengeId) return participation;
    }
    return null;
  }

  void _replace(Participation participation) {
    final current = state.valueOrNull ?? const <Participation>[];
    state = AsyncData([
      participation,
      ...current.where((item) => item.id != participation.id),
    ]);
    ref.invalidate(myStatsProvider);
  }
}

class MyStatsController extends AutoDisposeAsyncNotifier<UserStats> {
  ProfileService get _service => ref.read(profileServiceProvider);

  @override
  Future<UserStats> build() async {
    final cached = await _service.getCachedMyStats();
    if (cached != null) state = AsyncData(cached);
    try {
      return await _service.getMyStats();
    } catch (_) {
      if (cached != null) return cached;
      rethrow;
    }
  }
}

class LeaderboardVisibilityController extends FamilyAsyncNotifier<bool, String> {
  ProfileService get _service => ref.read(profileServiceProvider);

  @override
  Future<bool> build(String userId) async {
    return (await _service.getMyProfile()).showOnLeaderboard;
  }

  Future<void> updatePreference(bool value) async {
    final previous = state.valueOrNull;
    if (previous == null || previous == value) return;

    state = AsyncData(value);
    try {
      final savedValue = await _service.updateLeaderboardPreference(value);
      state = AsyncData(savedValue);
      ref.invalidate(leaderboardProvider);
    } catch (_) {
      state = AsyncData(previous);
      rethrow;
    }
  }
}
