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

class _PastDailyChallengesScreenState extends State<PastDailyChallengesScreen> {
  final List<DailyQuestArchiveItem> _items = [];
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
    return Scaffold(
      backgroundColor: HomePalette.background(brightness),
      appBar: AppBar(
        title: Text(
          'Past challenges',
          style: AppFonts.display(
            color: HomePalette.textPrimary(brightness),
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
        ),
        backgroundColor: HomePalette.background(brightness),
        foregroundColor: HomePalette.textPrimary(brightness),
        surfaceTintColor: Colors.transparent,
      ),
      body: RefreshIndicator(
        onRefresh: () => _loadArchive(reset: true),
        color: HomePalette.link(brightness),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            _buildArchiveHero(),
            const SizedBox(height: 24),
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
              ..._buildMonthGroups(brightness),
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

  Widget _buildArchiveHero() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: HomePalette.ink,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: HomePalette.primary.withValues(alpha: .18),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: HomePalette.darkPrimaryMuted,
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.bolt_rounded,
              color: HomePalette.primary,
              size: 23,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'YOUR CHALLENGE ARCHIVE',
                  style: AppFonts.label(
                    color: HomePalette.primary,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  'Pick up where you left off.',
                  style: AppFonts.display(
                    color: Colors.white,
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Replay a past challenge for Aura. These replays never count toward your daily streak.',
                  style: AppFonts.body(
                    color: Colors.white.withValues(alpha: .72),
                    fontSize: 12,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildMonthGroups(Brightness brightness) {
    final sortedItems = [..._items]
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
          padding: const EdgeInsets.fromLTRB(2, 6, 2, 10),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  entry.key,
                  style: AppFonts.display(
                    color: HomePalette.textPrimary(brightness),
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                '${entry.value.length} ${entry.value.length == 1 ? 'CHALLENGE' : 'CHALLENGES'}',
                style: AppFonts.label(
                  color: HomePalette.textSecondary(brightness),
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                ),
              ),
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
        : DateFormat('EEE, MMM d').format(date);
    final statusColor = isCompleted
        ? HomePalette.link(brightness)
        : isPending
        ? HomePalette.peachText(brightness)
        : isInProgress
        ? HomePalette.link(brightness)
        : HomePalette.textSecondary(brightness);
    final statusBackground = isCompleted
        ? HomePalette.primaryMuted(brightness)
        : isPending
        ? HomePalette.peachWash(brightness)
        : HomePalette.surfaceAlt(brightness);
    final (categoryForeground, categoryBackground) =
        DiscoverPalette.topicColors(item.quest.category, brightness);
    final rewardLabel = isCompleted
        ? item.auraAwarded > 0
              ? '${item.auraAwarded} Aura earned'
              : 'No Aura awarded'
        : isPending
        ? '${item.quest.auraReward} Aura after approval'
        : item.canReplay
        ? '${item.quest.auraReward} Aura · No streak'
        : 'Not available to replay';
    final rewardIsActive = item.canReplay && !isPending;
    final rewardBackground = isCompleted || rewardIsActive
        ? HomePalette.primaryMuted(brightness)
        : isPending
        ? HomePalette.peachWash(brightness)
        : HomePalette.surfaceAlt(brightness);
    final rewardColor = isCompleted || rewardIsActive
        ? HomePalette.link(brightness)
        : isPending
        ? HomePalette.peachText(brightness)
        : HomePalette.textSecondary(brightness);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: HomePalette.surface(brightness),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: HomePalette.border(brightness)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Icon(
                      Icons.calendar_today_rounded,
                      size: 14,
                      color: HomePalette.textSecondary(brightness),
                    ),
                    const SizedBox(width: 7),
                    Text(
                      dateLabel,
                      style: AppFonts.label(
                        color: HomePalette.textSecondary(brightness),
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: statusBackground,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  statusLabel.toUpperCase(),
                  style: AppFonts.label(
                    color: statusColor,
                    fontSize: 8,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 13),
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: categoryBackground,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                item.quest.category,
                style: AppFonts.label(
                  color: categoryForeground,
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            item.quest.title,
            style: AppFonts.display(
              color: HomePalette.textPrimary(brightness),
              fontSize: 18,
              fontWeight: FontWeight.w700,
              height: 1.2,
            ),
          ),
          if (item.quest.description.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              item.quest.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppFonts.body(
                color: HomePalette.textSecondary(brightness),
                fontSize: 13,
                height: 1.4,
              ),
            ),
          ],
          const SizedBox(height: 15),
          Divider(height: 1, color: HomePalette.border(brightness)),
          const SizedBox(height: 11),
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: rewardBackground,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isCompleted
                            ? Icons.check_circle_rounded
                            : isPending
                            ? Icons.hourglass_top_rounded
                            : Icons.bolt_rounded,
                        size: 16,
                        color: rewardColor,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          rewardLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppFonts.home(
                            color: HomePalette.textPrimary(brightness),
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (canContinue)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: HomePalette.primary,
                      foregroundColor: HomePalette.ink,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  onPressed: _openingDate == item.localDate
                      ? null
                      : () => _openChallenge(item),
                    icon: _openingDate == item.localDate
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: HomePalette.ink,
                            ),
                          )
                        : Icon(
                            isInProgress
                                ? Icons.play_arrow_rounded
                                : Icons.replay_rounded,
                            size: 17,
                          ),
                    label: Text(
                      isInProgress ? 'Continue' : 'Replay',
                      style: AppFonts.home(
                        color: HomePalette.ink,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                )
            ],
          ),
        ],
      ),
    );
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
