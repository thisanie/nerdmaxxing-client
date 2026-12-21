import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' hide Consumer, Provider;
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/challenge.dart';
import '../../models/challenge_detail.dart';
import '../../models/daily_quest.dart';
import '../../screens/notifications/notifications_screen.dart';
import '../../models/user_profile.dart';
import '../../providers/auth_provider.dart';
import '../../providers/app_state_providers.dart';
import '../../providers/notification_badge_provider.dart';
import '../../models/participation.dart';
import '../../models/user_stats.dart';
import '../../services/challenges_service.dart';
import '../../services/daily_quests_service.dart';
import '../../services/participation_service.dart';
import '../../services/profile_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/compact_number_formatter.dart';
import '../../widgets/app_error.dart';
import '../challenge/challenge_detail_screen.dart';
import '../daily_quest/daily_quest_screen.dart';
import '../daily_quest/past_daily_challenges_screen.dart';
import '../profile/profile_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  final VoidCallback? onDiscover;

  const HomeScreen({super.key, this.onDiscover});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  UserProfile? _profile;
  Map<String, Challenge> _challengesById = {};
  Challenge? _mostPopularChallenge;
  Participation? _resumeParticipation;
  ChallengeDetail? _resumeDetail;
  DailyQuestToday? _dailyQuestToday;
  Object? _dailyQuestError;
  bool _dailyQuestDismissed = false;
  Object? _homeError;
  bool _isScrolled = false;
  Timer? _dailyQuestTicker;

  @override
  void initState() {
    super.initState();
    _dailyQuestTicker = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && _dailyQuestToday?.expiresAt != null) setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadHomeData();
      _loadDailyQuest();
      context.read<NotificationBadgeController>().refresh();
    });
  }

  @override
  void dispose() {
    _dailyQuestTicker?.cancel();
    super.dispose();
  }

  Future<void> _loadHomeData() async {
    if (mounted && _homeError != null) {
      setState(() => _homeError = null);
    }
    final auth = context.read<AuthProvider>();
    final username = auth.username;
    final profileService = context.read<ProfileService>();
    final challengesService = context.read<ChallengesService>();
    final participationService = context.read<ParticipationService>();
    final profileFuture = username != null && username.isNotEmpty
        ? profileService.getProfile(username)
        : null;
    final challengesFuture = challengesService.list(limit: 100);

    final cachedProfile = username != null && username.isNotEmpty
        ? await profileService.getCachedProfile(username)
        : null;
    final cachedChallenges = await challengesService.getCachedInitial();
    final cachedParticipation =
      ref.read(participationControllerProvider).valueOrNull ??
      await participationService.getCachedMine();
    if (mounted &&
      (cachedProfile != null ||
        cachedChallenges != null ||
        cachedParticipation != null)) {
      final cachedItems = cachedChallenges ?? const [];
      final cachedMap = {
        for (final challenge in cachedItems) challenge.id: challenge,
      };
      final cachedActive = (cachedParticipation ?? const [])
        .where((p) => p.status != 'COMPLETED' && p.status != 'REMOVED')
        .toList();
      final cachedPopular = cachedItems
          .where((challenge) => challenge.enrollmentCount != null)
          .fold<Challenge?>(
            null,
            (popular, challenge) =>
                popular == null ||
                    challenge.enrollmentCount! > popular.enrollmentCount!
                ? challenge
                : popular,
          );
      setState(() {
        _profile = cachedProfile ?? _profile;
        if (cachedChallenges != null) {
          _challengesById = cachedMap;
          _mostPopularChallenge = cachedPopular;
        }
        _resumeParticipation = _selectResumeParticipation(cachedActive);
      });
      final cachedResume = _resumeParticipation;
      final cachedResumeChallenge = cachedResume == null
          ? null
          : cachedMap[cachedResume.challengeId];
      if (cachedResumeChallenge != null) {
        final cachedDetail = await challengesService.getCachedDetailBySlug(
          cachedResumeChallenge.slug,
        );
        if (mounted && cachedDetail != null) {
          setState(() => _resumeDetail = cachedDetail);
        }
      }
    }
    try {
      await ref.read(participationControllerProvider.future);
      final profile = profileFuture == null ? null : await profileFuture;
      final challenges = await challengesFuture;
      if (!mounted) return;
      final challengeMap = {
        for (final challenge in challenges) challenge.id: challenge,
      };
      final mostPopular = challenges
          .where((challenge) => challenge.enrollmentCount != null)
          .fold<Challenge?>(
            null,
            (popular, challenge) =>
                popular == null ||
                    challenge.enrollmentCount! > popular.enrollmentCount!
                ? challenge
                : popular,
          );
      final active =
          (ref.read(participationControllerProvider).valueOrNull ?? [])
              .where((p) => p.status != 'COMPLETED' && p.status != 'REMOVED')
              .toList();
      final resumeParticipation = _selectResumeParticipation(active);
      ChallengeDetail? resumeDetail;
      final resumeChallenge = resumeParticipation == null
          ? null
          : challengeMap[resumeParticipation.challengeId];
      if (resumeChallenge != null) {
        try {
          resumeDetail = await context
              .read<ChallengesService>()
              .getDetailBySlug(resumeChallenge.slug);
        } catch (_) {
          // The resume card can still render without personal progress.
        }
      }
      setState(() {
        _profile = profile ?? _profile;
        _challengesById = challengeMap;
        _mostPopularChallenge = mostPopular;
        _resumeParticipation = resumeParticipation;
        _resumeDetail = resumeDetail;
      });
    } catch (error) {
      // Cached home data can remain visible, but the failed refresh should be
      // actionable instead of disappearing silently.
      if (mounted) {
        AppErrorSnackbar.show(context, error);
        if (_profile == null &&
            _challengesById.isEmpty &&
            _resumeParticipation == null) {
          setState(() => _homeError = error);
        }
      }
    }
  }

  Future<void> _loadDailyQuest() async {
    if (mounted) {
      setState(() => _dailyQuestError = null);
    }
    try {
      final username = context.read<AuthProvider>().username ?? 'current';
      final dailyQuests = context.read<DailyQuestsService>();
      final today = await dailyQuests.getToday();
      final preferences = await SharedPreferences.getInstance();
      final dismissedDate = preferences.getString(
        'daily_quest_hidden_date_$username',
      );
      if (!mounted) return;
      setState(() {
        _dailyQuestToday = today;
        _dailyQuestDismissed = dismissedDate == today.localDate;
        _dailyQuestError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _dailyQuestError = error);
    }
  }

  Future<void> _dismissDailyQuest() async {
    final today = _dailyQuestToday;
    if (today == null) return;
    final username = context.read<AuthProvider>().username ?? 'current';
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      'daily_quest_hidden_date_$username',
      today.localDate,
    );
    if (mounted) setState(() => _dailyQuestDismissed = true);
  }

  static Participation? _selectResumeParticipation(
    List<Participation> participations,
  ) {
    if (participations.isEmpty) return null;

    final attempted =
        participations
            .where((participation) => participation.lastActivityAt != null)
            .toList()
          ..sort(_newestActivityFirst);
    if (attempted.isNotEmpty) return attempted.first;

    final joined = [...participations]..sort(_newestJoinedFirst);
    return joined.first;
  }

  static int _newestActivityFirst(Participation a, Participation b) {
    final aDate = a.lastActivityAt;
    final bDate = b.lastActivityAt;
    if (aDate == null && bDate == null) return 0;
    if (aDate == null) return 1;
    if (bDate == null) return -1;
    return bDate.compareTo(aDate);
  }

  static int _newestJoinedFirst(Participation a, Participation b) {
    final aDate = a.startedAt;
    final bDate = b.startedAt;
    if (aDate == null && bDate == null) return 0;
    if (aDate == null) return 1;
    if (bDate == null) return -1;
    return bDate.compareTo(aDate);
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final participation = ref.watch(participationControllerProvider);
    final participationItems = participation.valueOrNull ?? const [];
    final name = _profile?.name ?? auth.displayName ?? auth.username ?? 'You!';
    final active = participationItems
        .where((p) => p.status != 'COMPLETED' && p.status != 'REMOVED')
        .take(2)
        .toList();
    final stats = ref.watch(myStatsProvider).valueOrNull;
    final showActivityWeek =
        _dailyQuestDismissed ||
        _dailyQuestToday == null ||
        _dailyQuestToday?.attempt?.isCompleted == true;

    if (_homeError != null &&
        _profile == null &&
        _challengesById.isEmpty &&
        _resumeParticipation == null) {
      return Scaffold(
        body: AppErrorView(error: _homeError!, onRetry: _loadHomeData),
      );
    }
    final brightness = Theme.of(context).brightness;
    return Scaffold(
      backgroundColor: HomePalette.background(brightness),
      appBar: AppBar(
        automaticallyImplyLeading: false,
        toolbarHeight: 60,
        backgroundColor: HomePalette.background(brightness)
          .withValues(alpha: _isScrolled ? 0.88 : 1),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        titleSpacing: 20,
        title: _HomeBrandHeader(
          onNotificationsTap: () {
            final badge = context.read<NotificationBadgeController>();
            badge.markAllRead();
            Navigator.of(context)
                .push(
                  MaterialPageRoute(
                    builder: (_) => const NotificationsScreen(),
                  ),
                )
                .then((_) => badge.refresh());
          },
        ),
      ),
      body: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          final isScrolled = notification.metrics.pixels > 4;
          if (isScrolled != _isScrolled) {
            setState(() => _isScrolled = isScrolled);
          }
          return false;
        },
        child: RefreshIndicator(
          onRefresh: () async {
            await Future.wait([_loadHomeData(), _loadDailyQuest()]);
          },
          color: brightness == Brightness.dark
              ? HomePalette.primary
              : HomePalette.ink,
          backgroundColor: HomePalette.surface(brightness),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(26, 20, 26, 32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Greeting(name: name, streak: stats?.dayStreak ?? 0),
                      if (showActivityWeek)
                        _WeekStrip(
                          activityDays: stats?.activityDays ?? const [],
                        )
                      else if (_dailyQuestToday != null &&
                          _dailyQuestToday?.attempt?.isCompleted != true) ...[
                        const SizedBox(height: 16),
                        Dismissible(
                          key: ValueKey(
                            'daily-quest-${_dailyQuestToday!.localDate}',
                          ),
                          direction: DismissDirection.endToStart,
                          dismissThresholds: const {
                            DismissDirection.endToStart: 0.5,
                          },
                          onDismissed: (_) => _dismissDailyQuest(),
                          background: Container(
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.only(right: 24),
                            decoration: BoxDecoration(
                              color: HomePalette.primaryMuted(brightness),
                              borderRadius: BorderRadius.circular(30),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.visibility_off_outlined,
                                  color: HomePalette.textPrimary(brightness),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'Dismiss',
                                  style: AppFonts.home(
                                    color: HomePalette.textPrimary(brightness),
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          child: _DailyQuestCard(
                            today: _dailyQuestToday,
                            error: _dailyQuestError,
                            onRetry: _loadDailyQuest,
                            onTap: _dailyQuestToday?.quest == null
                                ? null
                                : () => _openDailyQuest(_dailyQuestToday!),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      _PastDailyChallengesCard(
                        onTap: _openPastDailyChallenges,
                      ),
                      const SizedBox(height: 20),
                      _AuraCard(stats: stats),
                      const SizedBox(height: 20),
                      _ResumeCard(
                        challenge: _resumeParticipation == null
                            ? null
                            : _challengesById[_resumeParticipation!
                                  .challengeId],
                        detail: _resumeDetail,
                        onTap: _resumeParticipation == null
                          ? widget.onDiscover
                            : () => _openParticipation(_resumeParticipation!),
                      ),
                      const SizedBox(height: 22),
                      _SectionHeader(
                        title: 'Your challenges',
                        action: 'View all',
                        onAction: _openMyChallenges,
                      ),
                      const SizedBox(height: 14),
                      if (active.isEmpty)
                        const _EmptyChallengeRow()
                      else
                        ...active.map(
                          (item) => _ChallengeRow(
                            participation: item,
                            challenge: _challengesById[item.challengeId],
                            onTap: () => _openParticipation(item),
                          ),
                        ),
                      const SizedBox(height: 28),
                      const _SectionHeader(
                        title: 'Maybe try next',
                        action: 'Discover',
                      ),
                      const SizedBox(height: 14),
                      _NudgeCard(
                        challenge: _mostPopularChallenge,
                        onTap: _mostPopularChallenge == null
                            ? null
                            : () => _openChallenge(_mostPopularChallenge!),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openParticipation(Participation participation) async {
    final challenge = _challengesById[participation.challengeId];
    if (challenge == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChallengeDetailScreen(
          slug: challenge.slug,
          initialChallenge: challenge,
        ),
      ),
    );
    if (mounted) await _loadHomeData();
  }

  Future<void> _openDailyQuest(DailyQuestToday today) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DailyQuestScreen(
          today: today,
          onPastChallenges: () {
            _openPastDailyChallenges();
          },
        ),
      ),
    );
    if (!mounted) return;
    ref.invalidate(myStatsProvider);
    await _loadDailyQuest();
  }

  Future<void> _openPastDailyChallenges() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const PastDailyChallengesScreen(),
      ),
    );
    if (mounted) ref.invalidate(myStatsProvider);
  }

  void _openChallenge(Challenge challenge) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChallengeDetailScreen(
          slug: challenge.slug,
          initialChallenge: challenge,
        ),
      ),
    );
  }

  void _openMyChallenges() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const ProfileScreen()),
    );
  }
}

class _HomeBrandHeader extends StatelessWidget {
  final VoidCallback onNotificationsTap;

  const _HomeBrandHeader({required this.onNotificationsTap});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'NERD',
              style: AppFonts.home(
                color: HomePalette.textPrimary(brightness),
                fontSize: 18,
                fontWeight: FontWeight.w500,
                letterSpacingEm: 0.05,
              ),
            ),
            const SizedBox(width: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: HomePalette.bright,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'MAXXING',
                style: AppFonts.home(
                  color: HomePalette.ink,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  letterSpacingEm: 0.05,
                ),
              ),
            ),
          ],
        ),
        Consumer<NotificationBadgeController>(
          builder: (context, badge, _) => Stack(
            clipBehavior: Clip.none,
            children: [
              IconButton(
                onPressed: onNotificationsTap,
                tooltip: 'Notifications',
                icon: const Icon(Icons.notifications_none_rounded),
                color: colorScheme.onSurface,
                visualDensity: VisualDensity.compact,
              ),
              if (badge.unreadCount > 0)
                Positioned(
                  top: 7,
                  right: 7,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: AppColors.danger,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: colorScheme.surface,
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Greeting extends StatelessWidget {
  final String name;
  final int streak;

  const _Greeting({required this.name, required this.streak});

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Hey $name',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppFonts.home(
                  color: HomePalette.textPrimary(brightness),
                  fontSize: 32,
                  fontWeight: FontWeight.w700,
                  height: 1.05,
                  letterSpacingEm: -0.02,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Keep learning. Keep levelling up.',
                style: AppFonts.home(
                  color: HomePalette.textSecondary(brightness),
                  fontSize: 15,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: HomePalette.peachWash(brightness),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.local_fire_department_rounded,
                size: 19,
                color: HomePalette.peachText(brightness),
              ),
              const SizedBox(width: 4),
              Text(
                '$streak ${streak == 1 ? 'day' : 'days'}',
                style: AppFonts.home(
                  color: HomePalette.peachText(brightness),
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _WeekStrip extends StatelessWidget {
  final List<UserActivityDay> activityDays;

  const _WeekStrip({required this.activityDays});

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final days = activityDays
        .map(
          (activity) => (
            activity: activity,
            date: DateTime.tryParse(activity.date),
          ),
        )
        .where((entry) => entry.date != null)
        .toList()
      ..sort((a, b) => a.date!.compareTo(b.date!));
    if (days.isEmpty ||
        !days.any((entry) => entry.activity.active)) {
      return const SizedBox.shrink();
    }
    final today = DateTime.now();
    const weekdayLabels = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (final entry in days)
            Builder(
              builder: (context) {
                final date = entry.date!;
                final isToday =
                  date.year == today.year &&
                  date.month == today.month &&
                  date.day == today.day;
                final isActive = entry.activity.active;
                return Column(
                  children: [
                    SizedBox(
                      width: 40,
                      height: 40,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          if (isActive)
                            const DecoratedBox(
                              decoration: BoxDecoration(
                                color: HomePalette.primary,
                                shape: BoxShape.circle,
                              ),
                              child: SizedBox.expand(),
                            )
                          else
                            CustomPaint(
                              size: const Size.square(40),
                              painter: _DottedCirclePainter(
                                color: HomePalette.borderStrong(brightness),
                              ),
                            ),
                          if (isActive)
                            const Icon(
                              Icons.check_rounded,
                              size: 20,
                              color: HomePalette.ink,
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      isToday ? 'Today' : weekdayLabels[date.weekday - 1],
                      style: AppFonts.home(
                        color: isToday
                            ? HomePalette.textPrimary(brightness)
                            : HomePalette.textSecondary(brightness),
                        fontSize: isToday ? 11 : 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}

class _DailyQuestCard extends StatelessWidget {
  final DailyQuestToday? today;
  final Object? error;
  final VoidCallback onRetry;
  final VoidCallback? onTap;

  const _DailyQuestCard({
    required this.today,
    required this.error,
    required this.onRetry,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final quest = today?.quest;
    final attempt = today?.attempt;
    final foreground = Colors.white.withValues(alpha: .92);
    final subtitle = Colors.white.withValues(alpha: .65);
    final expiry = today?.expiresAt;
    final remaining = expiry?.difference(DateTime.now());
    final countdown = remaining == null
        ? 'Today'
        : remaining.isNegative
        ? 'Expired'
        : '${remaining.inHours}h ${remaining.inMinutes.remainder(60)}m left';

    return Material(
      color: HomePalette.ink,
      borderRadius: BorderRadius.circular(28),
      child: InkWell(
        onTap: quest == null ? null : onTap,
        borderRadius: BorderRadius.circular(28),
        child: Ink(
          decoration: BoxDecoration(
            color: HomePalette.ink,
            borderRadius: BorderRadius.circular(28),
          ),
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: quest != null
              ? _buildQuest(quest, attempt, countdown, foreground, subtitle)
              : error != null
              ? _buildUnavailable(foreground, subtitle)
              : _buildUnscheduled(foreground, subtitle),
          ),
        ),
      ),
    );
  }

  Widget _buildUnavailable(Color foreground, Color subtitle) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _topLine('Daily quest', 'Unavailable'),
      const SizedBox(height: 18),
      Text(
        'Could not load today\'s quest',
        style: AppFonts.home(
          color: foreground,
          fontSize: 17,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 6),
      Text(
        'Check your connection and try again.',
        style: AppFonts.home(color: subtitle, fontSize: 12),
      ),
      Align(
        alignment: Alignment.centerRight,
        child: IconButton(
          onPressed: onRetry,
          tooltip: 'Retry loading quest',
          color: HomePalette.primary,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ),
    ],
  );

  Widget _buildUnscheduled(Color foreground, Color subtitle) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _topLine('Daily quest', 'Today'),
      const SizedBox(height: 18),
      Text(
        'A new quest is on its way',
        style: AppFonts.home(
          color: foreground,
          fontSize: 17,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 6),
      Text(
        'There is no quest scheduled for your local date yet.',
        style: AppFonts.home(color: subtitle, fontSize: 12, height: 1.4),
      ),
    ],
  );

  Widget _buildQuest(
    DailyQuest quest,
    DailyQuestAttempt? attempt,
    String countdown,
    Color foreground,
    Color subtitle,
  ) {
    final statusLabel = attempt?.isCompleted == true
        ? 'COMPLETED'
        : attempt?.isPendingReview == true
        ? 'In review'
        : countdown;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _topLine(
          'Daily quest',
          statusLabel,
          showClock: attempt?.isPendingReview != true,
        ),
        const SizedBox(height: 22),
        Text(
          quest.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppFonts.home(
            color: foreground,
            fontSize: 26,
            fontWeight: FontWeight.w600,
            height: 1.15,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '${_capitalize(quest.category)} · '
          '${_capitalize(quest.verificationType)} · '
          '${quest.estimatedMinutes} min',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppFonts.home(
            color: subtitle,
            fontSize: 15,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 24),
        Row(
          children: [
            Icon(Icons.bolt_rounded, color: HomePalette.primary, size: 22),
            const SizedBox(width: 6),
            Text(
              '+${quest.auraReward} aura',
              style: AppFonts.home(
                color: HomePalette.primary,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
              decoration: BoxDecoration(
                color: HomePalette.primary,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    attempt?.isPendingReview == true
                        ? 'View quest'
                        : 'Start quest',
                    style: AppFonts.home(
                      color: HomePalette.ink,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(
                    Icons.arrow_forward_rounded,
                    size: 18,
                    color: HomePalette.ink,
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _topLine(String label, String trailing, {bool showClock = false}) =>
      Row(
        children: [
          Text(
            label,
            style: AppFonts.home(
              color: HomePalette.primary,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          const Spacer(),
          if (showClock) ...[
            Icon(
              Icons.access_time_rounded,
              color: Colors.white.withValues(alpha: .75),
              size: 18,
            ),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Text(
              trailing,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: AppFonts.home(
                color: Colors.white.withValues(alpha: .85),
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      );

  String _capitalize(String value) => value.isEmpty
      ? value
      : '${value[0]}${value.substring(1).toLowerCase()}';
}

class _PastDailyChallengesCard extends StatelessWidget {
  final VoidCallback onTap;

  const _PastDailyChallengesCard({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return Material(
      color: HomePalette.surface(brightness),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: HomePalette.border(brightness)),
          ),
          child: Row(
            children: [
              Icon(
                Icons.history_rounded,
                color: HomePalette.primary,
                size: 22,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Past challenges',
                      style: AppFonts.home(
                        color: HomePalette.textPrimary(brightness),
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Replay for Aura · No streak impact',
                      style: AppFonts.body(
                        color: HomePalette.textSecondary(brightness),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.arrow_forward_ios_rounded,
                color: HomePalette.textSecondary(brightness),
                size: 15,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DottedCirclePainter extends CustomPainter {
  final Color color;

  const _DottedCirclePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2 - 1;
    final paint = Paint()..color = color;
    const dotCount = 16;
    for (var index = 0; index < dotCount; index++) {
      final angle = (index * 2 * math.pi / dotCount) - math.pi / 2;
      canvas.drawCircle(
        Offset(
          center.dx + radius * math.cos(angle),
          center.dy + radius * math.sin(angle),
        ),
        1.2,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DottedCirclePainter oldDelegate) =>
      oldDelegate.color != color;
}


class _AuraCard extends StatelessWidget {
  final UserStats? stats;

  const _AuraCard({required this.stats});

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final progress = ((stats?.rankProgress ?? 0).clamp(0, 100)) / 100;
    final nextRank = stats?.nextRank;

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: HomePalette.surfaceAlt(brightness),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: HomePalette.border(brightness)),
      ),
      child: Stack(
        children: [
          Positioned(
            top: -40,
            right: -40,
            child: Container(
              width: 150,
              height: 150,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    HomePalette.primary.withValues(
                      alpha: brightness == Brightness.dark ? 0.22 : 0.55,
                    ),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'TOTAL AURA',
                      style: AppFonts.home(
                        color: HomePalette.textSecondary(brightness),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacingEm: 0.14,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: brightness == Brightness.dark
                            ? HomePalette.primaryMuted(brightness)
                            : HomePalette.primary,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'Rank ${stats?.rank ?? 'E'}',
                        style: AppFonts.home(
                          color: HomePalette.rankText(brightness),
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  formatCompactCount(stats?.auraPoints ?? 0),
                  style: AppFonts.home(
                    color: brightness == Brightness.dark
                        ? HomePalette.primary
                        : HomePalette.ink,
                    fontSize: 56,
                    fontWeight: FontWeight.w700,
                    height: 1,
                    letterSpacingEm: -0.03,
                  ),
                ),
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: stats == null ? null : progress,
                    minHeight: 8,
                    backgroundColor: HomePalette.border(brightness),
                    color: HomePalette.primary,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        nextRank == null
                            ? 'Highest rank reached'
                            : '${stats!.auraToNextRank} AP to Rank $nextRank',
                        style: AppFonts.home(
                          color: HomePalette.textSecondary(brightness),
                          fontSize: 13,
                        ),
                      ),
                    ),
                    Text(
                      '${stats?.rankProgress ?? 0}%',
                      style: AppFonts.home(
                        color: HomePalette.textSecondary(brightness),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _AuraStat(
                        value: '${stats?.activeChallengeCount ?? 0}',
                        label: 'Active',
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _AuraStat(
                        value: '${stats?.completedChallengeCount ?? 0}',
                        label: 'Completed',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AuraStat extends StatelessWidget {
  final String value;
  final String label;

  const _AuraStat({required this.value, required this.label});

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: BoxDecoration(
        color: HomePalette.surface(brightness),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: HomePalette.border(brightness)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: AppFonts.home(
              color: HomePalette.textPrimary(brightness),
              fontSize: 24,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            label,
            style: AppFonts.home(
              color: HomePalette.textSecondary(brightness),
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final String action;
  final VoidCallback? onAction;

  const _SectionHeader({
    required this.title,
    required this.action,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Expanded(child: _SectionTitle(title)),
        TextButton(
          onPressed: onAction,
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: Text(
            action,
            style: AppFonts.home(
              color: HomePalette.link(brightness),
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String title;

  const _SectionTitle(this.title);

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return Text(
      title,
      style: AppFonts.home(
        color: HomePalette.textPrimary(brightness),
        fontSize: 20,
        fontWeight: FontWeight.w700,
        letterSpacingEm: -0.01,
      ),
    );
  }
}

class _ResumeCard extends StatelessWidget {
  final Challenge? challenge;
  final ChallengeDetail? detail;
  final VoidCallback? onTap;

  const _ResumeCard({
    required this.challenge,
    required this.detail,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final title = challenge?.title ?? 'No active challenge yet';
    final metric = detail?.primaryMetric;
    final baseline = _number(
      detail?.progress.baselineValue,
      fallback: metric?.baseline ?? 0,
    );
    final current = _number(
      detail?.progress.bestValue,
      fallback: _number(
        detail?.progress.currentValue,
        fallback: metric?.current ?? baseline,
      ),
    );
    final target =
        metric?.target ??
        _number(detail?.progress.targetValue, fallback: current);
    final span = target - baseline;
    final progressValue = span <= 0
        ? 0.0
        : ((current - baseline) / span).clamp(0.0, 1.0).toDouble();
    final ringProgress = detail == null
      ? 0.04
      : math.max(progressValue, 0.04).toDouble();
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [HomePalette.primary, HomePalette.mint],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.all(Radius.circular(24)),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(24),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                SizedBox(
                  width: 88,
                  height: 88,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox.expand(
                        child: CircularProgressIndicator(
                          value: ringProgress,
                          strokeWidth: 6,
                          strokeCap: StrokeCap.round,
                          backgroundColor: HomePalette.ink.withValues(
                            alpha: .16,
                          ),
                          valueColor: const AlwaysStoppedAnimation(
                            HomePalette.ink,
                          ),
                        ),
                      ),
                      Container(
                        width: 70,
                        height: 70,
                        decoration: const BoxDecoration(
                          color: Color(0xFFE8FFBC),
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: Text(
                            detail == null
                              ? '--'
                              : '${(progressValue * 100).round()}%',
                          style: AppFonts.home(
                            color: HomePalette.ink,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'CONTINUE',
                        style: AppFonts.home(
                          color: HomePalette.ink.withValues(alpha: 0.65),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          letterSpacingEm: 0.13,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppFonts.home(
                          color: HomePalette.ink,
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          height: 1.15,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: HomePalette.ink,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          challenge == null ? 'Discover' : 'Resume  →',
                          style: AppFonts.home(
                            color: HomePalette.primary,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static double _number(Object? value, {required double fallback}) {
    if (value is num) return value.toDouble();
    return double.tryParse('$value') ?? fallback;
  }

}

class _ChallengeRow extends StatelessWidget {
  final Participation participation;
  final Challenge? challenge;
  final VoidCallback onTap;

  const _ChallengeRow({
    required this.participation,
    required this.challenge,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isPaused = participation.status == 'PAUSED';
    final brightness = Theme.of(context).brightness;
    final title = challenge?.title ?? 'Your challenge';
    final imageUrl = challenge?.imageUrl?.trim();
    final gradient = HomePalette.challengeGradient(title);
    final icon = title.toLowerCase().contains('fire')
        ? Icons.local_fire_department_rounded
        : title.toLowerCase().contains('lock')
        ? Icons.lock_outline_rounded
        : title.toLowerCase().contains('chess')
        ? Icons.extension_rounded
        : Icons.grid_view_rounded;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        color: HomePalette.surface(brightness),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: HomePalette.border(brightness)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    width: 66,
                    height: 66,
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        colors: gradient,
                        center: const Alignment(-0.45, -0.5),
                      ),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (imageUrl != null && imageUrl.isNotEmpty)
                          Image.network(
                            imageUrl,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => Icon(
                              icon,
                              color: HomePalette.imageText,
                              size: 28,
                            ),
                          )
                        else
                          Icon(
                            icon,
                            color: HomePalette.imageText,
                            size: 28,
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppFonts.home(
                          color: HomePalette.textPrimary(brightness),
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          _StatusPill(
                            label: isPaused ? 'Paused' : 'Active',
                            paused: isPaused,
                          ),
                          _InfoChip(
                            icon: Icons.bolt_rounded,
                            label: '${challenge?.auraPoints ?? 0} aura',
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.chevron_right_rounded,
                  color: HomePalette.textSecondary(brightness),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

}

class _InfoChip extends StatelessWidget {
  final IconData? icon;
  final String label;

  const _InfoChip({this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: HomePalette.surfaceAlt(brightness),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 17, color: HomePalette.textSecondary(brightness)),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: AppFonts.home(
              color: HomePalette.textSecondary(brightness),
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  final String label;
  final bool paused;

  const _StatusPill({required this.label, required this.paused});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final brightness = Theme.of(context).brightness;
    final bg = paused
      ? (isDark
          ? HomePalette.pausedDarkBackground
          : HomePalette.pausedLightBackground)
      : HomePalette.primaryMuted(brightness);
    final fg = paused
      ? (isDark ? HomePalette.pausedDarkText : HomePalette.pausedLightText)
      : (isDark ? HomePalette.primary : HomePalette.lightLink);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        label,
        style: AppFonts.home(
          color: fg,
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

class _EmptyChallengeRow extends StatelessWidget {
  const _EmptyChallengeRow();

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: HomePalette.surface(brightness),
        border: Border.all(color: HomePalette.border(brightness)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        'No active challenges yet. Pick one in Discover.',
        style: AppFonts.home(
          color: HomePalette.textSecondary(brightness),
          fontSize: 15,
        ),
      ),
    );
  }
}

class _NudgeCard extends StatelessWidget {
  final Challenge? challenge;
  final VoidCallback? onTap;

  const _NudgeCard({required this.challenge, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final title = challenge?.title ?? 'Discover a challenge';
    final imageUrl = challenge?.imageUrl?.trim();
    final gradient = HomePalette.challengeGradient(title);
    final icon = title.toLowerCase().contains('handstand')
        ? Icons.accessibility_new_rounded
        : title.toLowerCase().contains('juggle')
        ? Icons.sports_gymnastics_rounded
        : title.toLowerCase().contains('lift')
        ? Icons.fitness_center_rounded
        : Icons.local_fire_department_rounded;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        height: 180,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: RadialGradient(
            center: const Alignment(-0.45, -0.55),
            colors: gradient,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(22),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (imageUrl != null && imageUrl.isNotEmpty)
                Image.network(
                  imageUrl,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox.expand(),
                ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.all(Radius.circular(22)),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, HomePalette.imageOverlay],
                    stops: [0.35, 1],
                  ),
                ),
              ),
              if (imageUrl == null || imageUrl.isEmpty)
                Positioned(
                  top: 18,
                  right: 24,
                  child: Icon(
                    icon,
                    size: 64,
                    color: HomePalette.imageText.withValues(alpha: 0.75),
                  ),
                ),
              Positioned(
                top: 16,
                left: 16,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: HomePalette.primary,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    challenge == null ? 'START HERE' : '#1 MOST JOINED',
                    style: AppFonts.home(
                      color: HomePalette.ink,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      letterSpacingEm: 0.04,
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 18,
                right: 18,
                bottom: 16,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.home(
                        color: HomePalette.imageText,
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        height: 1.15,
                      ),
                    ),
                    if (challenge != null &&
                        (challenge!.auraPoints > 0 ||
                            challenge!.enrollmentCount != null)) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          if (challenge!.auraPoints > 0)
                            _ImageChip(label: '${challenge!.auraPoints} aura'),
                          if (challenge!.enrollmentCount != null)
                            _ImageChip(
                              label: '${challenge!.enrollmentCount} joined',
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ImageChip extends StatelessWidget {
  final String label;

  const _ImageChip({required this.label});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.16),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      label,
      style: AppFonts.home(
        color: HomePalette.imageText,
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}
