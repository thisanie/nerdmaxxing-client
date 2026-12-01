import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nerdmaxxing_client/models/leaderboard.dart';
import 'package:nerdmaxxing_client/models/user_stats.dart';
import 'package:nerdmaxxing_client/providers/app_state_providers.dart';
import 'package:nerdmaxxing_client/screens/skills/skills_screen.dart';
import 'package:nerdmaxxing_client/services/api_client.dart';
import 'package:nerdmaxxing_client/services/leaderboard_service.dart';
import 'package:nerdmaxxing_client/services/profile_service.dart';
import 'package:nerdmaxxing_client/services/token_storage.dart';
import 'package:nerdmaxxing_client/widgets/leaderboard_visibility_preference.dart';

void main() {
  test('loads the preference from the authenticated profile endpoint', () async {
    final api = _FakeApiClient()..showOnLeaderboard = false;
    final profile = await ProfileService(api).getMyProfile();

    expect(api.requests.single, 'GET /users/me/profile');
    expect(profile.showOnLeaderboard, isFalse);
  });

  test('sends both preference values and uses the server response', () async {
    final api = _FakeApiClient();
    final service = ProfileService(api);

    expect(await service.updateLeaderboardPreference(false), isFalse);
    expect(await service.updateLeaderboardPreference(true), isTrue);
    expect(api.preferenceUpdates, [false, true]);
    expect(api.requests, [
      'PATCH /users/me/leaderboard-preference',
      'PATCH /users/me/leaderboard-preference',
    ]);
  });

  testWidgets('loads and toggles the setting in both directions', (
    tester,
  ) async {
    final api = _FakeApiClient();
    await tester.pumpWidget(_preferenceApp(api));
    await tester.pumpAndSettle();

    expect(api.requests.first, 'GET /users/me/profile');
    expect(_switchValue(tester), isTrue);

    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(api.preferenceUpdates, [false]);
    expect(_switchValue(tester), isFalse);

    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(api.preferenceUpdates, [false, true]);
    expect(_switchValue(tester), isTrue);
  });

  testWidgets('reuses the Riverpod preference when the setting is reopened', (
    tester,
  ) async {
    final api = _FakeApiClient();
    final container = ProviderContainer(
      overrides: [
        profileServiceProvider.overrideWithValue(ProfileService(api)),
      ],
    );
    addTearDown(container.dispose);

    Widget settings() => UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(
          body: LeaderboardVisibilityPreference(userId: 'viewer'),
        ),
      ),
    );

    await tester.pumpWidget(settings());
    await tester.pumpAndSettle();
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const SizedBox()),
    );
    await tester.pumpWidget(settings());
    await tester.pumpAndSettle();

    expect(api.requests.where((request) => request == 'GET /users/me/profile'),
        hasLength(1));
    expect(_switchValue(tester), isTrue);
  });

  testWidgets('restores the previous value and reports a failed save', (
    tester,
  ) async {
    final api = _FakeApiClient()
      ..patchFailure = ApiException(500, 'preference update failed');
    await tester.pumpWidget(_preferenceApp(api));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();

    expect(_switchValue(tester), isTrue);
    expect(find.text('Our servers need a minute. Try again.'), findsOneWidget);
  });

  testWidgets('refreshes public entries and keeps the private viewer rank', (
    tester,
  ) async {
    final api = _FakeApiClient();
    final profileService = ProfileService(api);
    final leaderboardService = _FakeLeaderboardService(api);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          profileServiceProvider.overrideWithValue(profileService),
          leaderboardServiceProvider.overrideWithValue(leaderboardService),
          myStatsProvider.overrideWith(() => _TestMyStatsController()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                const LeaderboardVisibilityPreference(userId: 'viewer'),
                const Expanded(child: SkillsScreen()),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Leaderboard').first);
    await tester.pumpAndSettle();

    expect(find.text('Current User'), findsOneWidget);
    expect(find.text('25 players'), findsOneWidget);

    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();

    expect(find.text('Current User'), findsNothing);
    expect(find.text('You · #8'), findsOneWidget);
    expect(find.text('24 players'), findsOneWidget);
    expect(find.text('7'), findsOneWidget);

    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();

    expect(find.text('Current User'), findsOneWidget);
    expect(find.text('You · #2'), findsOneWidget);
    expect(find.text('25 players'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(leaderboardService.requests, greaterThanOrEqualTo(3));
  });
}

Widget _preferenceApp(_FakeApiClient api) {
  return ProviderScope(
    overrides: [
      profileServiceProvider.overrideWithValue(ProfileService(api)),
    ],
    child: const MaterialApp(
      home: Scaffold(
        body: LeaderboardVisibilityPreference(userId: 'viewer'),
      ),
    ),
  );
}

bool _switchValue(WidgetTester tester) =>
    tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value;

class _FakeApiClient extends ApiClient {
  _FakeApiClient() : super(tokenStorage: TokenStorage());

  final List<String> requests = [];
  final List<bool> preferenceUpdates = [];
  bool showOnLeaderboard = true;
  ApiException? patchFailure;

  @override
  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? query,
    bool skipAuth = false,
  }) async {
    requests.add('GET $path');
    return {'show_on_leaderboard': showOnLeaderboard};
  }

  @override
  Future<dynamic> patch(
    String path, {
    Object? data,
    bool skipAuth = false,
  }) async {
    requests.add('PATCH $path');
    final value = (data as Map<String, dynamic>)['show_on_leaderboard'] as bool;
    preferenceUpdates.add(value);
    if (patchFailure case final error?) throw error;
    showOnLeaderboard = value;
    return {'show_on_leaderboard': value};
  }
}

class _FakeLeaderboardService extends LeaderboardService {
  _FakeLeaderboardService(this.api) : super(api);

  final _FakeApiClient api;
  int requests = 0;

  @override
  Future<Leaderboard> getLeaderboard({
    String period = 'week',
    String metric = 'aura',
    String? playerRank,
    int limit = 20,
    int offset = 0,
  }) async {
    requests++;
    final visible = api.showOnLeaderboard;
    final entries = visible
        ? [
            _entry(
              rank: 2,
              userId: 'viewer',
              username: 'current',
              displayName: 'Current User',
              isCurrentUser: true,
            ),
            _entry(
              rank: 7,
              userId: 'other',
              username: 'other',
              displayName: 'Other User',
            ),
          ]
        : [
            _entry(
              rank: 7,
              userId: 'other',
              username: 'other',
              displayName: 'Other User',
            ),
          ];
    return Leaderboard(
      period: period,
      metric: metric,
      entries: entries,
      viewer: LeaderboardViewer(
        rank: visible ? 2 : 8,
        metricValue: 90,
        userId: 'viewer',
      ),
      total: visible ? 25 : 24,
    );
  }
}

LeaderboardEntry _entry({
  required int rank,
  required String userId,
  required String username,
  required String displayName,
  bool isCurrentUser = false,
}) {
  return LeaderboardEntry(
    rank: rank,
    userId: userId,
    username: username,
    displayName: displayName,
    avatarUrl: null,
    playerRank: 'E',
    auraPoints: 90,
    completedChallengeCount: 0,
    dayStreak: 0,
    metricValue: 90,
    isCurrentUser: isCurrentUser,
  );
}

class _TestMyStatsController extends MyStatsController {
  @override
  Future<UserStats> build() async => const UserStats(
    activeChallengeCount: 0,
    completedChallengeCount: 0,
    dayStreak: 0,
    auraPoints: 90,
    rank: 'E',
    rankProgress: 0,
    nextRank: null,
    auraToNextRank: 0,
  );
}