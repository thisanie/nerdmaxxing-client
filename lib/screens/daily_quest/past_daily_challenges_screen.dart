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
      backgroundColor: DailyQuestPalette.background(brightness),
      appBar: AppBar(
        title: Text(
          'Past challenges',
          style: AppFonts.home(
            color: DailyQuestPalette.text(brightness),
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
        ),
        backgroundColor: DailyQuestPalette.background(brightness),
        surfaceTintColor: Colors.transparent,
      ),
      body: RefreshIndicator(
        onRefresh: () => _loadArchive(reset: true),
        color: DailyQuestPalette.iconAccent(brightness),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
          children: [
            _buildRewardNote(brightness),
            const SizedBox(height: 18),
            if (_loading && !_hasLoaded)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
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
                  padding: const EdgeInsets.only(top: 18),
                  child: OutlinedButton(
                    onPressed: _loadingMore ? null : _loadMore,
                    child: _loadingMore
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Load older challenges'),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildRewardNote(Brightness brightness) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: DailyQuestPalette.card(brightness),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: DailyQuestPalette.border(brightness)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.bolt_rounded,
            color: DailyQuestPalette.iconAccent(brightness),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Replay a past challenge for its listed Aura reward. Past challenges never affect your daily streak.',
              style: AppFonts.body(
                color: DailyQuestPalette.text(brightness),
                fontSize: 13,
                height: 1.4,
              ),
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
          padding: const EdgeInsets.only(top: 12, bottom: 8),
          child: Text(
            entry.key.toUpperCase(),
            style: AppFonts.home(
              color: DailyQuestPalette.muted(brightness),
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacingEm: .08,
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
        : DateFormat('EEE, MMM d').format(date);
    final statusColor = isCompleted
        ? Colors.green
        : isPending
        ? Colors.orange
        : DailyQuestPalette.muted(brightness);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: DailyQuestPalette.card(brightness),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: DailyQuestPalette.border(brightness)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  dateLabel.toUpperCase(),
                  style: AppFonts.home(
                    color: DailyQuestPalette.muted(brightness),
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: .13),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  statusLabel.toUpperCase(),
                  style: AppFonts.home(
                    color: statusColor,
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Text(
            item.quest.title,
            style: AppFonts.home(
              color: DailyQuestPalette.text(brightness),
              fontSize: 16,
              fontWeight: FontWeight.w700,
              height: 1.25,
            ),
          ),
          if (item.quest.description.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              item.quest.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppFonts.body(
                color: DailyQuestPalette.muted(brightness),
                fontSize: 12,
                height: 1.35,
              ),
            ),
          ],
          const SizedBox(height: 13),
          Row(
            children: [
              Icon(
                Icons.bolt_rounded,
                size: 17,
                color: DailyQuestPalette.iconAccent(brightness),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  isCompleted
                      ? '${item.auraAwarded} Aura earned'
                      : isPending
                      ? '${item.quest.auraReward} Aura after approval'
                      : '${item.quest.auraReward} Aura · No streak',
                  style: AppFonts.home(
                    color: DailyQuestPalette.text(brightness),
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (canContinue)
                TextButton(
                  onPressed: _openingDate == item.localDate
                      ? null
                      : () => _openChallenge(item),
                  child: _openingDate == item.localDate
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(isInProgress ? 'Continue' : 'Replay'),
                )
              else if (isPending)
                Text(
                  'In review',
                  style: AppFonts.body(
                    color: DailyQuestPalette.muted(brightness),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(Brightness brightness) {
    return Container(
      margin: const EdgeInsets.only(top: 20),
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: DailyQuestPalette.card(brightness),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: DailyQuestPalette.border(brightness)),
      ),
      child: Column(
        children: [
          Icon(
            Icons.calendar_month_outlined,
            size: 36,
            color: DailyQuestPalette.iconAccent(brightness),
          ),
          const SizedBox(height: 12),
          Text(
            'No past challenges yet',
            style: AppFonts.home(
              color: DailyQuestPalette.text(brightness),
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Your previous daily challenges will show up here.',
            textAlign: TextAlign.center,
            style: AppFonts.body(
              color: DailyQuestPalette.muted(brightness),
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildError(Brightness brightness) {
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        children: [
          Text(
            _error!,
            textAlign: TextAlign.center,
            style: AppFonts.body(
              color: DailyQuestPalette.text(brightness),
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _loading ? null : () => _loadArchive(reset: true),
            child: const Text('Try again'),
          ),
        ],
      ),
    );
  }

  Widget _buildInlineError(Brightness brightness) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Text(
      _error!,
      style: AppFonts.body(
        color: Theme.of(context).colorScheme.error,
        fontSize: 12,
      ),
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
