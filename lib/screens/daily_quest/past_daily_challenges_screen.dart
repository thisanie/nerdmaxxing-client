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
        automaticallyImplyLeading: false,
        toolbarHeight: 60,
        titleSpacing: 20,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'NERD',
              style: AppFonts.body(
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
                style: AppFonts.body(
                  color: HomePalette.ink,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  letterSpacingEm: 0.05,
                ),
              ),
            ),
          ],
        ),
        backgroundColor: HomePalette.background(brightness),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      body: RefreshIndicator(
        onRefresh: () => _loadArchive(reset: true),
        color: HomePalette.link(brightness),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
          children: [
            _buildPageHeading(brightness),
            const SizedBox(height: 14),
            _buildArchiveHero(),
            const SizedBox(height: 16),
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
              const SizedBox(height: 18),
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
                    style: OutlinedButton.styleFrom(
                      foregroundColor: HomePalette.link(brightness),
                      side: BorderSide(color: HomePalette.border(brightness)),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    icon: _loadingMore
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: HomePalette.primary,
                            ),
                          )
                        : const Icon(Icons.expand_more_rounded),
                    label: _loadingMore
                        ? Text(
                            'Loading older challenges',
                            style: AppFonts.body(
                              color: HomePalette.textSecondary(brightness),
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          )
                        : Text(
                            'Load older challenges',
                            style: AppFonts.body(
                              color: HomePalette.textPrimary(brightness),
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPageHeading(Brightness brightness) {
    return Row(
      children: [
        Tooltip(
          message: 'Back to Discover',
          child: Material(
            color: HomePalette.surfaceAlt(brightness),
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => Navigator.of(context).maybePop(),
              child: SizedBox(
                width: 40,
                height: 40,
                child: Icon(
                  Icons.arrow_back_rounded,
                  size: 19,
                  color: HomePalette.textPrimary(brightness),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            'Past challenges',
            style: AppFonts.display(
              color: HomePalette.textPrimary(brightness),
              fontSize: 26,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildArchiveHero() {
    return Container(
      clipBehavior: Clip.hardEdge,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [HomePalette.primary, HomePalette.mint],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Stack(
        children: [
          Positioned(
            top: -42,
            right: -28,
            child: Container(
              width: 132,
              height: 132,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: HomePalette.ink.withValues(alpha: .12),
                ),
                boxShadow: [
                  BoxShadow(
                    color: HomePalette.ink.withValues(alpha: .06),
                    spreadRadius: 14,
                    blurRadius: 0,
                  ),
                  BoxShadow(
                    color: HomePalette.ink.withValues(alpha: .04),
                    spreadRadius: 30,
                    blurRadius: 0,
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'YOUR CHALLENGE ARCHIVE',
                            style: AppFonts.label(
                              color: HomePalette.ink.withValues(alpha: .62),
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                            ).copyWith(letterSpacing: 1.25),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            'Make any day a little more interesting.',
                            style: AppFonts.display(
                              color: HomePalette.ink,
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              height: 1.08,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Pick up a challenge you missed and earn 20 Aura when you complete it.',
                            style: AppFonts.body(
                              color: HomePalette.ink.withValues(alpha: .78),
                              fontSize: 11,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: HomePalette.ink.withValues(alpha: .1),
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: const Icon(
                        Icons.bolt_rounded,
                        color: HomePalette.ink,
                        size: 23,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: HomePalette.ink,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.bolt_rounded,
                        color: HomePalette.primary,
                        size: 14,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'Past challenges never affect your daily streak',
                          style: AppFonts.body(
                            color: HomePalette.primary,
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                            height: 1.25,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildArchiveFilters(Brightness brightness) {
    return Wrap(
      spacing: 7,
      runSpacing: 7,
      children: [
        for (final filter in _ArchiveFilter.values)
          ChoiceChip(
            label: Text(filter.label),
            selected: _selectedFilter == filter,
            showCheckmark: false,
            onSelected: (_) => setState(() => _selectedFilter = filter),
            labelStyle: AppFonts.body(
              color: _selectedFilter == filter
                  ? HomePalette.ink
                  : HomePalette.textSecondary(brightness),
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
            backgroundColor: HomePalette.surfaceAlt(brightness),
            selectedColor: HomePalette.primary,
            side: BorderSide(
              color: _selectedFilter == filter
                  ? Colors.transparent
                  : HomePalette.border(brightness),
            ),
            shape: const StadiumBorder(),
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
      ],
    );
  }

  Widget _buildFilterEmptyState(Brightness brightness) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
      decoration: BoxDecoration(
        color: HomePalette.surface(brightness),
        borderRadius: BorderRadius.circular(19),
        border: Border.all(color: HomePalette.border(brightness)),
      ),
      child: Text(
        'No challenges match this filter.',
        textAlign: TextAlign.center,
        style: AppFonts.body(
          color: HomePalette.textSecondary(brightness),
          fontSize: 12,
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
          padding: const EdgeInsets.fromLTRB(2, 2, 2, 9),
          child: Row(
            children: [
              Text(
                'MONTH',
                style: AppFonts.label(
                  color: HomePalette.textSecondary(brightness),
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                ).copyWith(letterSpacing: 1.1),
              ),
              const SizedBox(width: 8),
              Text(
                entry.key,
                style: AppFonts.display(
                  color: HomePalette.textPrimary(brightness),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(child: Divider(color: HomePalette.border(brightness))),
            ],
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
        ? '${item.quest.auraReward} Aura after approval'
        : item.canReplay
        ? '${item.quest.auraReward} Aura'
        : 'Not available to replay';
    final (rewardColor, _) = _archiveRewardColors(item, brightness);
    final isOpening = _openingDate == item.localDate;
    final actionLabel = isCompleted
        ? 'Completed'
        : isPending
        ? 'In review'
        : isInProgress
        ? 'Continue'
        : canContinue
        ? 'Replay'
        : 'Unavailable';

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: HomePalette.surface(brightness),
        borderRadius: BorderRadius.circular(19),
        border: Border.all(color: HomePalette.border(brightness)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildArchiveArt(item),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        dateLabel.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppFonts.label(
                          color: HomePalette.textSecondary(brightness),
                          fontSize: 8,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: statusBackground,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        statusLabel.toUpperCase(),
                        maxLines: 1,
                        style: AppFonts.label(
                          color: statusColor,
                          fontSize: 7,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  item.quest.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.display(
                    color: HomePalette.textPrimary(brightness),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                  ),
                ),
                if (item.quest.description.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    item.quest.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.body(
                      color: HomePalette.textSecondary(brightness),
                      fontSize: 9,
                      height: 1.35,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Icon(
                            isPending
                                ? Icons.hourglass_top_rounded
                                : isCompleted
                                ? Icons.check_circle_rounded
                                : Icons.bolt_rounded,
                            size: 12,
                            color: rewardColor,
                          ),
                          const SizedBox(width: 3),
                          Flexible(
                            child: Text(
                              rewardLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppFonts.body(
                                color: rewardColor,
                                fontSize: 8,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    FilledButton(
                      onPressed: canContinue && !isOpening
                          ? () => _openChallenge(item)
                          : null,
                      style: FilledButton.styleFrom(
                        backgroundColor: HomePalette.primary,
                        foregroundColor: HomePalette.ink,
                        disabledBackgroundColor: isOpening
                            ? HomePalette.primary
                            : HomePalette.surfaceAlt(brightness),
                        disabledForegroundColor: isOpening
                            ? HomePalette.ink
                            : HomePalette.textSecondary(brightness),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 7,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isOpening) ...[
                            SizedBox(
                              width: 11,
                              height: 11,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.5,
                                color: HomePalette.ink,
                              ),
                            ),
                            const SizedBox(width: 4),
                          ],
                          Text(
                            actionLabel,
                            style: AppFonts.body(
                              color: isOpening || canContinue
                                  ? HomePalette.ink
                                  : HomePalette.textSecondary(brightness),
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (canContinue && !isOpening) ...[
                            const SizedBox(width: 3),
                            const Icon(
                              Icons.arrow_forward_rounded,
                              size: 12,
                            ),
                          ],
                        ],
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

  (Color, Color) _archiveStatusColors(
    DailyQuestArchiveItem item,
    Brightness brightness,
  ) {
    if (item.isCompleted) {
      final colors = DiscoverPalette.topicColors('Games', brightness);
      return (colors.foreground, colors.background);
    }
    if (item.isPendingReview) {
      final colors = DiscoverPalette.topicColors('Cooking', brightness);
      return (colors.foreground, colors.background);
    }
    if (item.isInProgress) {
      final colors = DiscoverPalette.topicColors('Fitness', brightness);
      return (colors.foreground, colors.background);
    }
    if (item.canReplay) {
      return (HomePalette.link(brightness), HomePalette.primaryMuted(brightness));
    }
    return (
      HomePalette.textSecondary(brightness),
      HomePalette.surfaceAlt(brightness),
    );
  }

  (Color, Color) _archiveRewardColors(
    DailyQuestArchiveItem item,
    Brightness brightness,
  ) {
    if (item.isCompleted && item.auraAwarded > 0) {
      final colors = DiscoverPalette.topicColors('Games', brightness);
      return (colors.foreground, colors.background);
    }
    if (item.isPendingReview) {
      final colors = DiscoverPalette.topicColors('Cooking', brightness);
      return (colors.foreground, colors.background);
    }
    if (item.canReplay && !item.isCompleted) {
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
      width: 48,
      height: 48,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(15),
        gradient: RadialGradient(
          center: const Alignment(-.35, -.4),
          radius: 1.15,
          colors: colors,
        ),
      ),
      child: Text(
        _archiveArtEmoji(item),
        style: const TextStyle(fontSize: 24),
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
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: HomePalette.surface(brightness),
        borderRadius: BorderRadius.circular(24),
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
            style: AppFonts.display(
              color: HomePalette.textPrimary(brightness),
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Your previous daily challenges will show up here.',
            textAlign: TextAlign.center,
            style: AppFonts.body(
              color: HomePalette.textSecondary(brightness),
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildError(Brightness brightness) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: HomePalette.surface(brightness),
        borderRadius: BorderRadius.circular(20),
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
            style: AppFonts.body(
              color: HomePalette.textPrimary(brightness),
              fontSize: 13,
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
            style: AppFonts.body(
              color: HomePalette.textPrimary(brightness),
              fontSize: 12,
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
