import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../discover/discover_screen.dart';
import '../discover/people_discover_screen.dart';
import '../challenge/challenge_detail_screen.dart';
import '../daily_quest/daily_quest_screen.dart';
import '../profile/profile_screen.dart';
import '../profile/group_chat_screen.dart';
import '../skills/skills_screen.dart';
import '../evidence/admin_hub_screen.dart';
import '../../providers/notification_badge_provider.dart';
import '../../providers/auth_provider.dart';
import '../notifications/notifications_screen.dart';
import '../../services/api_client.dart';
import '../../services/groups_service.dart';
import '../../services/daily_quests_service.dart';
import '../../services/profile_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/notification_result_target.dart';
import '../notifications/rejection_result_screens.dart';

class HomeShell extends StatefulWidget {
  final int initialIndex;
  final String? initialChallengeSlug;

  const HomeShell({
    super.key,
    this.initialIndex = 0,
    this.initialChallengeSlug,
  });

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  late int _index;
  bool _isAdmin = false;
  late final List<bool> _tabAtRoot;
  late final List<Widget> _screens;
  late final List<GlobalKey<NavigatorState>> _navigatorKeys;
  late final List<Widget> _tabNavigators;

  List<Widget> get _baseScreens => [
    HomeScreen(onDiscover: () => _onNavigationTap(1)),
    PeopleDiscoverScreen(),
    SkillsScreen(),
    ProfileScreen(),
  ];

  @override
  void initState() {
    super.initState();
    _index = widget.initialChallengeSlug != null
        ? 0
        : widget.initialIndex.clamp(0, _baseScreens.length - 1);
    _screens = [..._baseScreens, const SizedBox.shrink()];
    _tabAtRoot = List.filled(_screens.length, true);
    _navigatorKeys = [
      for (var i = 0; i < _screens.length; i++) GlobalKey<NavigatorState>(),
    ];
    _tabNavigators = [
      for (var i = 0; i < _screens.length; i++) _createTabNavigator(i),
    ];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final navigation = context.read<NotificationNavigationController>();
      navigation.addListener(_handleNotificationRequest);
      _handleNotificationRequest();
      _openInitialChallenge();
      _loadAdminAccess();
    });
  }

  void _openInitialChallenge() {
    final slug = widget.initialChallengeSlug;
    if (slug == null) return;
    _navigatorKeys[0].currentState?.push(
      MaterialPageRoute<void>(
        builder: (_) => ChallengeDetailScreen(slug: slug),
      ),
    );
  }

  Widget _createTabNavigator(int index) {
    return Navigator(
      key: _navigatorKeys[index],
      observers: [
        _TabNavigatorObserver(
          onRouteDepthChanged: (isRoot) {
            if (mounted && _tabAtRoot[index] != isRoot) {
              setState(() => _tabAtRoot[index] = isRoot);
            }
          },
        ),
      ],
      onGenerateRoute: (_) =>
          MaterialPageRoute(builder: (_) => _screens[index]),
    );
  }

  Future<void> _loadAdminAccess() async {
    try {
      final profile = await context.read<ProfileService>().getMyProfile();
      if (!mounted || !profile.isAdmin) return;
      final adminNavigator = _navigatorKeys.last.currentState;
      if (adminNavigator == null) return;
      adminNavigator.pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => const AdminHubScreen(),
        ),
      );
      setState(() {
        _isAdmin = true;
      });
    } on ApiException {
      // Keep the admin destination hidden if the current profile is unavailable.
    }
  }

  @override
  void dispose() {
    context.read<NotificationNavigationController>().removeListener(
      _handleNotificationRequest,
    );
    super.dispose();
  }

  void _handleNotificationRequest() {
    final navigation = context.read<NotificationNavigationController>();
    if (!navigation.openNotificationsRequested || !mounted) return;
    final data = navigation.pendingData;
    navigation.consumeNotificationsRequest();
    _index = 0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _openNotificationRoute(data);
    });
    setState(() {});
  }

  Future<void> _openNotificationRoute(Map<String, String> data) async {
    final resultTarget = NotificationResultTarget.fromData(data);
    if (resultTarget != null) {
      final navigator = _navigatorKeys[0].currentState;
      if (navigator == null) return;
      await openNotificationResult(
        navigator,
        resultTarget,
        preview: data['body'],
        challengeSlug: data['challenge_slug'],
      );
      return;
    }

    final groupId =
        data['group_id'] ??
        data['groupId'] ??
        data['related_id'] ??
        data['entity_id'];
    if (groupId != null && groupId.isNotEmpty) {
      try {
        final group = await context.read<GroupsService>().get(groupId);
        if (!mounted) return;
        _navigatorKeys[0].currentState?.push(
          MaterialPageRoute(builder: (_) => GroupChatScreen(group: group)),
        );
        return;
      } on ApiException catch (_) {
        // Fall back to the notifications list when the group is unavailable.
      }
    }
    final dailyQuestAttemptId = data['daily_quest_attempt_id'];
    final dailyQuestId = data['daily_quest_id'];
    final deepLink = data['deep_link']?.toLowerCase() ?? '';
    if ((dailyQuestAttemptId?.isNotEmpty ?? false) ||
        (dailyQuestId?.isNotEmpty ?? false) ||
        deepLink.contains('daily-quest')) {
      try {
        final dailyQuests = context.read<DailyQuestsService>();
        if (dailyQuestAttemptId != null && dailyQuestAttemptId.isNotEmpty) {
          final result = await dailyQuests.getAttemptResult(dailyQuestAttemptId);
          if (!mounted) return;
          _navigatorKeys[0].currentState?.push(
            MaterialPageRoute(
              builder: (_) => DailyQuestRewardScreen(
                result: result,
                username: context.read<AuthProvider>().username ?? 'you',
                rewardAlreadyApplied: true,
              ),
            ),
          );
          return;
        }
        final today = await dailyQuests.getToday();
        final localDate = data['daily_quest_local_date'];
        if (!mounted) return;
        if ((dailyQuestId == null || dailyQuestId == today.quest?.id) &&
            (localDate == null || localDate == today.localDate)) {
          _navigatorKeys[0].currentState?.push(
            MaterialPageRoute(builder: (_) => DailyQuestScreen(today: today)),
          );
          return;
        }
      } on ApiException {
        // Fall through to the notifications list if the quest result is unavailable.
      }
    }
    if (!mounted) return;
    _navigatorKeys[0].currentState?.push(
      MaterialPageRoute(builder: (_) => const NotificationsScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop:
          _index == 0 &&
          !(_navigatorKeys[_index].currentState?.canPop() ?? false),
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        final navigator = _navigatorKeys[_index].currentState;
        if (navigator?.canPop() ?? false) {
          navigator!.pop();
        } else if (_index != 0) {
          setState(() => _index = 0);
        }
      },
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: Column(
          children: [
            Expanded(
              child: SafeArea(
                bottom: false,
                child: IndexedStack(
                  index: _navigationIndex,
                  children: _tabNavigators,
                ),
              ),
            ),
            _BottomNavigationBar(
              currentIndex: _navigationIndex,
              onTap: _onNavigationTap,
              isAdmin: _isAdmin,
            ),
          ],
        ),
      ),
    );
  }

  int get _navigationIndex => _index.clamp(0, _tabNavigators.length - 1);

  void _onNavigationTap(int navigationIndex) {
    if (navigationIndex < 0 ||
        navigationIndex >= _tabNavigators.length ||
        (navigationIndex == _tabNavigators.length - 1 && !_isAdmin)) {
      return;
    }
    _resetTabStacks();
    setState(() => _index = navigationIndex);
  }

  void _resetTabStacks() {
    for (final key in _navigatorKeys) {
      key.currentState?.popUntil((route) => route.isFirst);
    }
  }
}

class _BottomNavigationBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;
  final bool isAdmin;

  const _BottomNavigationBar({
    required this.currentIndex,
    required this.onTap,
    required this.isAdmin,
  });

  static const _items = [
    (Icons.home_outlined, Icons.home_rounded, 'Home'),
    (Icons.explore_outlined, Icons.explore_rounded, 'Discover'),
    (Icons.emoji_events_outlined, Icons.emoji_events_rounded, 'Rank'),
    (Icons.account_circle_outlined, Icons.account_circle_rounded, 'Profile'),
  ];

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.viewInsetsOf(context).bottom > 0) {
      return const SizedBox.shrink();
    }
    final brightness = Theme.of(context).brightness;
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final items = [
      ..._items,
      if (isAdmin)
        (Icons.fact_check_outlined, Icons.fact_check_rounded, 'Admin'),
    ];
    const horizontalMargin = 14.0;
    const itemInset = 8.0;
    return SafeArea(
      top: false,
      child: SizedBox(
        height: 84,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            horizontalMargin,
            0,
            horizontalMargin,
            12,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(),
              child: Container(
                width: double.infinity,
                height: 72,
                decoration: BoxDecoration(
                  color: brightness == Brightness.dark
                      ? HomePalette.darkSurfaceAlt
                      : HomePalette.lightSurface,
                  border: Border.all(color: HomePalette.border(brightness)),
                  borderRadius: BorderRadius.circular(30),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: brightness == Brightness.dark ? .24 : .08,
                      ),
                      blurRadius: 20,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: itemInset,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      for (var index = 0; index < items.length; index++)
                        _NavigationItem(
                          icon: currentIndex == index
                              ? items[index].$2
                              : items[index].$1,
                          label: items[index].$3,
                          selected: currentIndex == index,
                          reduceMotion: reduceMotion,
                          onTap: () => onTap(index),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavigationItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final bool reduceMotion;
  final VoidCallback onTap;

  const _NavigationItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.reduceMotion,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final selectedBackground = brightness == Brightness.dark
        ? HomePalette.primary
        : HomePalette.ink;
    final selectedForeground = brightness == Brightness.dark
        ? HomePalette.ink
        : HomePalette.primary;
    final color = selected
        ? selectedForeground
        : HomePalette.textSecondary(brightness);
    final animationDuration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 450);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(22),
          child: AnimatedContainer(
            duration: animationDuration,
            curve: Curves.easeOutBack,
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            padding: EdgeInsets.symmetric(horizontal: selected ? 14 : 12),
            decoration: BoxDecoration(
              color: selected ? selectedBackground : Colors.transparent,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TweenAnimationBuilder<double>(
                  key: ValueKey('icon-$selected'),
                  tween: Tween(begin: selected ? 0.7 : 1, end: 1),
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 500),
                  curve: Curves.elasticOut,
                  builder: (context, scale, child) => Transform.scale(
                    scale: scale,
                    child: child,
                  ),
                  child: Icon(icon, size: 28, color: color),
                ),
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: selected ? 1 : 0),
                  duration: animationDuration,
                  curve: Curves.easeOutBack,
                  builder: (context, reveal, child) => ClipRect(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      widthFactor: reveal.clamp(0, 1),
                      child: Opacity(opacity: reveal.clamp(0, 1), child: child),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Text(
                      label,
                      maxLines: 1,
                      softWrap: false,
                      style: AppFonts.home(
                        color: color,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TabNavigatorObserver extends NavigatorObserver {
  final ValueChanged<bool> onRouteDepthChanged;
  int _depth = 0;

  _TabNavigatorObserver({required this.onRouteDepthChanged});

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    _depth++;
    onRouteDepthChanged(_depth <= 1);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    _depth = (_depth - 1).clamp(0, 999999);
    onRouteDepthChanged(_depth <= 1);
  }
}
