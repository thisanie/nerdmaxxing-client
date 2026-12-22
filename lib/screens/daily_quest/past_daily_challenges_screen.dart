import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../models/daily_quest.dart';
import '../../services/api_client.dart';
import '../../services/daily_quests_service.dart';
import '../../theme/app_theme.dart';
import 'daily_quest_screen.dart';

class PastDailyChallengesScreen extends StatefulWidget {
  const PastDailyChallengesScreen({super.key});

  @override
  State<PastDailyChallengesScreen> createState() =>
      _PastDailyChallengesScreenState();
}

enum _ArchiveFilter {
  all('All'),
  available('Available'),
  inProgress('In progress'),
  pending('Pending'),
  completed('Completed'),
  unavailable('Unavailable');

  const _ArchiveFilter(this.label);

  final String label;

  bool matches(DailyQuestArchiveItem item) {
    switch (this) {
      case _ArchiveFilter.all:
        return true;
      case _ArchiveFilter.available:
        return item.canReplay &&
            !item.isCompleted &&
            !item.isPendingReview &&
            !item.isInProgress;
      case _ArchiveFilter.inProgress:
        return item.isInProgress;
      case _ArchiveFilter.pending:
        return item.isPendingReview;
      case _ArchiveFilter.completed:
        return item.isCompleted;
      case _ArchiveFilter.unavailable:
        return !item.canReplay &&
            !item.isCompleted &&
            !item.isPendingReview &&
            !item.isInProgress;
    }
  }
}

class _PastDailyChallengesScreenState extends State<PastDailyChallengesScreen> {
  final List<DailyQuestArchiveItem> _items = [];
  _ArchiveFilter _selectedFilter = _ArchiveFilter.all;
  String? _timezone;
  String? _nextBefore;
  String? _error;
  bool _loading = false;
  bool _loadingMore = false;
  bool _hasLoaded = false;
  String? _openingDate;

  @override
  void initState() {
    super.initState();
    _loadArchive(reset: true);
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final filteredItems = _items.where(_selectedFilter.matches).toList();
    return Scaffold(
      backgroundColor: HomePalette.background(brightness),
      appBar: AppBar(
        title: const Text('Past challenges'),
        backgroundColor: HomePalette.background(brightness),
        surfaceTintColor: Colors.transparent,
      ),
      body: RefreshIndicator(
        onRefresh: () => _loadArchive(reset: true),
        color: HomePalette.link(brightness),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: [
            _buildArchiveHero(),
            const SizedBox(height: 20),
            if (_loading && !_hasLoaded)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 56),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null && _items.isEmpty)
              _buildError(brightness)
            else if (_items.isEmpty)
              _buildEmptyState(brightness)
            else ...[
              _buildArchiveFilters(brightness),
              const SizedBox(height: 22),
              if (filteredItems.isEmpty)
                _buildFilterEmptyState(brightness)
              else
                ..._buildMonthGroups(brightness, filteredItems),
              if (_error != null) _buildInlineError(brightness),
              if (_nextBefore != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: OutlinedButton.icon(
                    onPressed: _loadingMore ? null : _loadMore,
                    icon: _loadingMore
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: HomePalette.link(brightness),
                            ),
                          )
                        : const Icon(Icons.expand_more_rounded),
                    label: Text(
                      _loadingMore
                          ? 'Loading older challenges'
                          : 'Load older challenges',
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildArchiveHero() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [HomePalette.primary, HomePalette.mint],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'YOUR CHALLENGE ARCHIVE',
            style: AppFonts.home(
              color: HomePalette.ink.withValues(alpha: .65),
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              letterSpacingEm: 0.13,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Make any day a little more interesting.',
            style: AppFonts.home(
              color: HomePalette.ink,
              fontSize: 20,
              fontWeight: FontWeight.w700,
              height: 1.15,
              letterSpacingEm: -0.01,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Pick up a challenge you missed and earn 20 Aura when you complete it. '
            'Past challenges never affect your daily streak.',
            style: AppFonts.home(
              color: HomePalette.ink.withValues(alpha: .78),
              fontSize: 14,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildArchiveFilters(Brightness brightness) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(
        children: [
          for (final filter in _ArchiveFilter.values) ...[
            if (filter != _ArchiveFilter.values.first) const SizedBox(width: 9),
            ChoiceChip(
              label: Text(filter.label),
              selected: _selectedFilter == filter,
              showCheckmark: false,
              onSelected: (_) => setState(() => _selectedFilter = filter),
              labelStyle: AppFonts.home(
                color: _selectedFilter == filter
                    ? HomePalette.ink
                    : HomePalette.textSecondary(brightness),
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
              backgroundColor: HomePalette.surfaceAlt(brightness),
              selectedColor: HomePalette.primary,
              side: BorderSide(
                color: _selectedFilter == filter
                    ? Colors.transparent
                    : HomePalette.border(brightness),
              ),
              shape: const StadiumBorder(),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFilterEmptyState(Brightness brightness) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: HomePalette.surface(brightness),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: HomePalette.border(brightness)),
      ),
      child: Text(
        'No challenges match this filter.',
        textAlign: TextAlign.center,
        style: AppFonts.home(
          color: HomePalette.textSecondary(brightness),
          fontSize: 15,
        ),
      ),
    );
  }

  List<Widget> _buildMonthGroups(
    Brightness brightness,
    List<DailyQuestArchiveItem> items,
  ) {
    final sortedItems = [...items]
      ..sort((a, b) => b.localDate.compareTo(a.localDate));
    final groups = <String, List<DailyQuestArchiveItem>>{};
    for (final item in sortedItems) {
      final date = DateTime.tryParse(item.localDate);
      final month = date == null
          ? 'Earlier challenges'
          : DateFormat('MMMM yyyy').format(date);
      groups.putIfAbsent(month, () => []).add(item);
    }

    return [
      for (final entry in groups.entries) ...[
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Text(
            entry.key,
            style: AppFonts.home(
              color: HomePalette.textPrimary(brightness),
              fontSize: 18,
              fontWeight: FontWeight.w700,
              letterSpacingEm: -0.01,
            ),
          ),
        ),
        for (final item in entry.value) _buildArchiveItem(item, brightness),
      ],
    ];
  }

  Widget _buildArchiveItem(
    DailyQuestArchiveItem item,
    Brightness brightness,
  ) {
    final isCompleted = item.isCompleted;
    final isPending = item.isPendingReview;
    final isInProgress = item.isInProgress;
    final statusLabel = isCompleted
        ? 'Completed'
        : isPending
        ? 'Pending review'
        : isInProgress
        ? 'In progress'
        : item.canReplay
        ? 'Available'
        : 'Unavailable';
    final canContinue =
        item.canReplay && !isCompleted && !isPending;
    final date = DateTime.tryParse(item.localDate);
    final dateLabel = date == null
        ? item.localDate
        : DateFormat('EEE · MMM d').format(date);
    final (statusColor, statusBackground) =
        _archiveStatusColors(item, brightness);
    final rewardLabel = isCompleted
        ? item.auraAwarded > 0
              ? '${item.auraAwarded} Aura earned'
              : 'No Aura awarded'
        : isPending
        ? '${item.quest.auraReward} Aura after review'
        : item.canReplay
        ? '${item.quest.auraReward} Aura'
        : 'Not available to replay';
    final isOpening = _openingDate == item.localDate;
    final onOpen = canContinue && !isOpening
        ? () => _openChallenge(item)
        : null;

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
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildArchiveArt(item),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            dateLabel,
                            style: AppFonts.home(
                              color: HomePalette.textSecondary(brightness),
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            item.quest.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppFonts.home(
                              color: HomePalette.textPrimary(brightness),
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              height: 1.25,
                            ),
                          ),
                          if (item.quest.description.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              item.quest.description,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppFonts.home(
                                color: HomePalette.textSecondary(brightness),
                                fontSize: 13,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          _buildPill(
                            label: statusLabel,
                            foreground: statusColor,
                            background: statusBackground,
                          ),
                          _buildPill(
                            icon: isPending
                                ? Icons.hourglass_top_rounded
                                : isCompleted
                                ? Icons.check_circle_rounded
                                : Icons.bolt_rounded,
                            label: rewardLabel,
                            foreground: HomePalette.textSecondary(brightness),
                            background: HomePalette.surfaceAlt(brightness),
                          ),
                        ],
                      ),
                    ),
                    if (canContinue) ...[
                      const SizedBox(width: 8),
                      _buildArchiveAction(
                        label: isInProgress ? 'Continue' : 'Replay',
                        isOpening: isOpening,
                        onPressed: onOpen,
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPill({
    required String label,
    required Color foreground,
    required Color background,
    IconData? icon,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 15, color: foreground),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              style: AppFonts.home(
                color: foreground,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildArchiveAction({
    required String label,
    required bool isOpening,
    required VoidCallback? onPressed,
  }) {
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: HomePalette.primary,
        foregroundColor: HomePalette.ink,
        disabledBackgroundColor: HomePalette.primary,
        disabledForegroundColor: HomePalette.ink,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        minimumSize: const Size(0, 40),
        shape: const StadiumBorder(),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isOpening) ...[
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: HomePalette.ink,
              ),
            ),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: AppFonts.home(
              color: HomePalette.ink,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (!isOpening) ...[
            const SizedBox(width: 4),
            const Icon(Icons.arrow_forward_rounded, size: 16),
          ],
        ],
      ),
    );
  }

  (Color, Color) _archiveStatusColors(
    DailyQuestArchiveItem item,
    Brightness brightness,
  ) {
    if (item.isCompleted) {
      final colors = DiscoverPalette.topicColors('Games', brightness);
      return (colors.$1, colors.$2);
    }
    if (item.isPendingReview) {
      final colors = DiscoverPalette.topicColors('Cooking', brightness);
      return (colors.$1, colors.$2);
    }
    if (item.isInProgress) {
      final colors = DiscoverPalette.topicColors('Fitness', brightness);
      return (colors.$1, colors.$2);
    }
    if (item.canReplay) {
      return (HomePalette.link(brightness), HomePalette.primaryMuted(brightness));
    }
    return (
      HomePalette.textSecondary(brightness),
      HomePalette.surfaceAlt(brightness),
    );
  }

  Widget _buildArchiveArt(DailyQuestArchiveItem item) {
    final colors = _archiveArtColors(item);
    return Container(
      width: 66,
      height: 66,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: RadialGradient(
          center: const Alignment(-.35, -.4),
          radius: 1.15,
          colors: colors,
        ),
      ),
      child: Text(
        _archiveArtEmoji(item),
        style: const TextStyle(fontSize: 30),
      ),
    );
  }

  List<Color> _archiveArtColors(DailyQuestArchiveItem item) {
    final value = '${item.quest.category} ${item.quest.title}'.toLowerCase();
    if (value.contains('brain') || value.contains('memory')) {
      return const [
        HomePalette.challengePurple,
        HomePalette.challengePurpleDeep,
      ];
    }
    if (value.contains('science') ||
        value.contains('space') ||
        value.contains('black hole') ||
        value.contains('physics')) {
      return const [HomePalette.challengeBlue, HomePalette.challengeBlueDeep];
    }
    if (value.contains('plant') ||
        value.contains('biology') ||
        value.contains('garden')) {
      return const [HomePalette.challengeGreen, HomePalette.challengeGreenDeep];
    }
    if (value.contains('bridge') ||
        value.contains('build') ||
        value.contains('engineering') ||
        value.contains('craft')) {
      return const [HomePalette.challengeEmber, HomePalette.challengeEmberDeep];
    }
    if (value.contains('logic') ||
        value.contains('puzzle') ||
        value.contains('game')) {
      return const [
        HomePalette.challengePurple,
        HomePalette.challengePurpleDeep,
      ];
    }
    if (value.contains('fitness') || value.contains('sport')) {
      return const [HomePalette.challengeBlue, HomePalette.challengeBlueDeep];
    }
    return HomePalette.challengeGradient(item.quest.title);
  }

  String _archiveArtEmoji(DailyQuestArchiveItem item) {
    final value = '${item.quest.title} ${item.quest.category}'.toLowerCase();
    if (value.contains('black hole') ||
        value.contains('space') ||
        value.contains('planet') ||
        value.contains('science')) {
      return '🌌';
    }
    if (value.contains('bridge')) return '🌉';
    if (value.contains('plant') ||
        value.contains('cell') ||
        value.contains('garden') ||
        value.contains('biology')) {
      return '🌱';
    }
    if (value.contains('memory') || value.contains('brain')) return '🧠';
    if (value.contains('logic') ||
        value.contains('puzzle') ||
        value.contains('fallacy')) {
      return '🧩';
    }
    if (value.contains('fitness') ||
        value.contains('sport') ||
        value.contains('exercise')) {
      return '💪';
    }
    if (value.contains('cook') ||
        value.contains('meal') ||
        value.contains('recipe')) {
      return '🍳';
    }
    if (value.contains('draw') ||
        value.contains('sketch') ||
        value.contains('art')) {
      return '🎨';
    }
    return '✨';
  }

  Widget _buildEmptyState(Brightness brightness) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: HomePalette.surface(brightness),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: HomePalette.border(brightness)),
      ),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: HomePalette.primaryMuted(brightness),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.calendar_month_outlined,
              size: 28,
              color: HomePalette.link(brightness),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'No past challenges yet',
            style: AppFonts.home(
              color: HomePalette.textPrimary(brightness),
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Your previous daily challenges will show up here.',
            textAlign: TextAlign.center,
            style: AppFonts.home(
              color: HomePalette.textSecondary(brightness),
              fontSize: 15,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildError(Brightness brightness) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: HomePalette.surface(brightness),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: HomePalette.border(brightness)),
      ),
      child: Column(
        children: [
          Icon(
            Icons.cloud_off_rounded,
            color: Theme.of(context).colorScheme.error,
            size: 28,
          ),
          const SizedBox(height: 10),
          Text(
            _error!,
            textAlign: TextAlign.center,
            style: AppFonts.home(
              color: HomePalette.textPrimary(brightness),
              fontSize: 15,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _loading ? null : () => _loadArchive(reset: true),
            style: FilledButton.styleFrom(
              backgroundColor: HomePalette.primary,
              foregroundColor: HomePalette.ink,
            ),
            child: Text(
              'Try again',
              style: AppFonts.home(
                color: HomePalette.ink,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInlineError(Brightness brightness) => Container(
    margin: const EdgeInsets.only(top: 12),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: HomePalette.surfaceAlt(brightness),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: HomePalette.border(brightness)),
    ),
    child: Row(
      children: [
        Icon(
          Icons.error_outline_rounded,
          size: 18,
          color: Theme.of(context).colorScheme.error,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            _error!,
            style: AppFonts.home(
              color: HomePalette.textPrimary(brightness),
              fontSize: 13,
            ),
          ),
        ),
      ],
    ),
  );

  Future<void> _loadArchive({required bool reset}) async {
    if (_loading || _loadingMore) return;
    final loadMore = !reset && _hasLoaded;
    setState(() {
      if (loadMore) {
        _loadingMore = true;
      } else {
        _loading = true;
      }
      _error = null;
    });
    try {
      final timezone =
          _timezone ?? await context.read<DailyQuestsService>().getLocalTimezone();
      final page = await context.read<DailyQuestsService>().getArchive(
        timezone: timezone,
        before: reset ? null : _nextBefore,
      );
      if (!mounted) return;
      setState(() {
        _timezone = timezone;
        if (reset) {
          _items
            ..clear()
            ..addAll(page.items);
        } else {
          final existingDates = _items.map((item) => item.localDate).toSet();
          _items.addAll(
            page.items.where((item) => !existingDates.contains(item.localDate)),
          );
        }
        _nextBefore = page.nextBefore;
        _hasLoaded = true;
      });
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  Future<void> _loadMore() => _loadArchive(reset: false);

  Future<void> _openChallenge(DailyQuestArchiveItem item) async {
    if (!item.canReplay || item.isCompleted || item.isPendingReview) return;
    setState(() => _openingDate = item.localDate);
    try {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => DailyQuestScreen.archive(
            item: item,
            timezone: _timezone ?? 'UTC',
          ),
        ),
      );
      if (mounted) await _loadArchive(reset: true);
    } finally {
      if (mounted) setState(() => _openingDate = null);
    }
  }
}
