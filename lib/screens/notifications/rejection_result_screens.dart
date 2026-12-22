import 'package:flutter/material.dart' hide SnackBar;
import 'package:provider/provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' hide Provider;

import '../../models/challenge.dart';
import '../../models/challenge_detail.dart';
import '../../models/evidence_submission.dart';
import '../../models/participation.dart';
import '../../models/daily_quest.dart';
import '../../providers/app_state_providers.dart';
import '../../providers/auth_provider.dart';
import '../../services/api_client.dart';
import '../../services/challenges_service.dart';
import '../../services/daily_quests_service.dart';
import '../../services/evidence_service.dart';
import '../evidence/submit_evidence_screen.dart';
import '../../utils/notification_result_target.dart';

Future<void> openNotificationResult(
  NavigatorState navigator,
  NotificationResultTarget target, {
  String? preview,
  String? challengeSlug,
}) async {
  final screen = switch (target.kind) {
    NotificationResultKind.challengeEvidence =>
      ChallengeEvidenceRejectionScreen(
        submissionId: target.id,
        challengeSlug: challengeSlug,
        preview: preview,
      ),
    NotificationResultKind.dailyQuest => DailyQuestRejectionScreen(
      attemptId: target.id,
      preview: preview,
    ),
  };
  await navigator.push<void>(MaterialPageRoute<void>(builder: (_) => screen));
}

class ChallengeEvidenceRejectionScreen extends ConsumerStatefulWidget {
  final String submissionId;
  final String? challengeSlug;
  final String? preview;

  const ChallengeEvidenceRejectionScreen({
    super.key,
    required this.submissionId,
    this.challengeSlug,
    this.preview,
  });

  @override
  ConsumerState<ChallengeEvidenceRejectionScreen> createState() =>
      _ChallengeEvidenceRejectionScreenState();
}

class _ChallengeEvidenceRejectionScreenState
    extends ConsumerState<ChallengeEvidenceRejectionScreen> {
  EvidenceSubmission? _submission;
  String? _note;
  String? _error;
  String? _retryError;
  _ChallengeRetryContext? _retryContext;
  bool _rejected = true;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _retryError = null;
      _submission = null;
      _note = null;
      _retryContext = null;
      _rejected = true;
    });

    try {
      final evidenceService = context.read<EvidenceService>();
      final submission = await evidenceService.getSubmission(
        widget.submissionId,
      );
      if (!mounted) return;
      if (submission == null) {
        throw ApiException(404, 'This evidence result is no longer available.');
      }

      EvidenceApprovalStatus? approval;
      String? verdictError;
      try {
        approval = await evidenceService.getApprovalStatus(submission.id);
      } on ApiException catch (error) {
        verdictError = _friendlyError(error);
      }
      if (!mounted) return;

      final note = _firstNonEmpty([
        approval?.note,
        submission.reviewReason,
      ]);
      setState(() {
        _submission = submission;
        _note = note;
        _rejected =
            submission.status.toUpperCase() == 'REJECTED' ||
            approval?.isApproved == false;
        _loading = false;
        if (note == null) _error = verdictError;
      });

      if (submission.status.toUpperCase() == 'REJECTED' ||
          approval?.isApproved == false) {
        await _loadRetryContext(submission);
      }
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = _friendlyError(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadRetryContext(EvidenceSubmission submission) async {
    try {
      final challenge = await _findChallenge(submission.challengeId);
      if (challenge == null) {
        if (mounted) {
          setState(
            () => _retryError = 'Challenge retry information is unavailable.',
          );
        }
        return;
      }
      final detail = await context
          .read<ChallengesService>()
          .getDetailBySlug(challenge.slug);
      if (!mounted || !detail.verificationState.canRetry) return;

      var participations =
          ref.read(participationControllerProvider).valueOrNull;
      if (participations == null ||
          !participations.any((item) => item.id == submission.participantId)) {
        await ref.read(participationControllerProvider.notifier).refresh();
        if (!mounted) return;
        participations = ref.read(participationControllerProvider).valueOrNull;
      }
      final participation = participations
          ?.where((item) => item.id == submission.participantId)
          .firstOrNull;
      if (participation == null) {
        setState(
          () => _retryError = 'Retry availability could not be verified.',
        );
        return;
      }
      setState(
        () => _retryContext = _ChallengeRetryContext(
          challenge: challenge,
          detail: detail,
          participation: participation,
        ),
      );
    } on ApiException catch (error) {
      if (mounted) setState(() => _retryError = _friendlyError(error));
    }
  }

  Future<Challenge?> _findChallenge(String challengeId) async {
    final service = context.read<ChallengesService>();
    final slug = widget.challengeSlug;
    if (slug != null && slug.isNotEmpty) {
      return service.getBySlug(slug);
    }

    const pageSize = 100;
    for (var offset = 0; offset < 10000; offset += pageSize) {
      final challenges = await service.list(limit: pageSize, offset: offset);
      final match = challenges.where((item) => item.id == challengeId).firstOrNull;
      if (match != null) return match;
      if (challenges.length < pageSize) return null;
    }
    return null;
  }

  Future<void> _retryEvidence() async {
    final submission = _submission;
    final retry = _retryContext;
    if (submission == null || retry == null) return;
    final rank = ref.read(myStatsProvider).valueOrNull?.rank;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SubmitEvidenceScreen(
          participation: retry.participation,
          challengeTitle: retry.challenge.title,
          challengeAura: retry.challenge.auraPoints,
          username: context.read<AuthProvider>().username ?? 'you',
          rank: rank,
          verificationType: retry.detail.verification.kind,
          instructions: retry.detail.verification.instructions,
          provider: retry.detail.verification.provider,
          evidenceRules: retry.detail.verification.evidence,
          submissionId: submission.id,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return _RejectionResultView(
      title: _rejected ? 'Evidence rejected' : 'Evidence result',
      preview: widget.preview,
      note: _note,
      loading: _loading,
      error: _error,
      retryError: _retryError,
      onReload: _load,
      retryLabel: _retryContext == null ? null : 'Submit new evidence',
      onRetry: _retryContext == null ? null : _retryEvidence,
    );
  }
}

class DailyQuestRejectionScreen extends StatefulWidget {
  final String attemptId;
  final String? preview;

  const DailyQuestRejectionScreen({
    super.key,
    required this.attemptId,
    this.preview,
  });

  @override
  State<DailyQuestRejectionScreen> createState() =>
      _DailyQuestRejectionScreenState();
}

class _DailyQuestRejectionScreenState
    extends State<DailyQuestRejectionScreen> {
  DailyQuestAttemptResult? _result;
  String? _note;
  String? _error;
  bool _rejected = true;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _result = null;
      _note = null;
      _rejected = true;
    });
    try {
      final result = await context
          .read<DailyQuestsService>()
          .getAttemptResult(widget.attemptId);
      if (!mounted) return;
      setState(() {
        _result = result;
        _note = _firstNonEmpty([result.reviewNote]);
        _rejected = result.status.toUpperCase().contains('REJECT');
      });
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = _friendlyError(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _RejectionResultView(
      title: _rejected
          ? 'Daily Quest evidence rejected'
          : 'Daily Quest result',
      preview: widget.preview,
      note: _note,
      loading: _loading,
      error: _error,
      onReload: _load,
    );
  }
}

class _RejectionResultView extends StatelessWidget {
  final String title;
  final String? preview;
  final String? note;
  final bool loading;
  final String? error;
  final String? retryError;
  final VoidCallback onReload;
  final String? retryLabel;
  final VoidCallback? onRetry;

  const _RejectionResultView({
    required this.title,
    required this.preview,
    required this.note,
    required this.loading,
    required this.error,
    this.retryError,
    required this.onReload,
    this.retryLabel,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final previewText = preview?.trim();
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    Icons.rate_review_outlined,
                    color: colors.error,
                    size: 52,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'Admin note',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (loading && note == null)
                    const LinearProgressIndicator(),
                  if (note != null)
                    Text(
                      note!,
                      style: Theme.of(context).textTheme.bodyLarge,
                    )
                  else if (!loading)
                    Text(
                      'No review note was provided.',
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  if (loading && previewText != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      'Notification preview',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    const SizedBox(height: 4),
                    Text(previewText),
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      error!,
                      style: TextStyle(color: colors.error),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: loading ? null : onReload,
                      child: const Text('Try again'),
                    ),
                    if (!loading && previewText != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Notification preview: $previewText',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ],
                  if (retryError != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      retryError!,
                      style: TextStyle(color: colors.error),
                    ),
                  ],
                  if (retryLabel != null && onRetry != null) ...[
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: onRetry,
                      child: Text(retryLabel!),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ChallengeRetryContext {
  final Challenge challenge;
  final ChallengeDetail detail;
  final Participation participation;

  const _ChallengeRetryContext({
    required this.challenge,
    required this.detail,
    required this.participation,
  });
}

String? _firstNonEmpty(Iterable<String?> values) {
  for (final value in values) {
    final trimmed = value?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
  }
  return null;
}

String _friendlyError(ApiException error) => switch (error.statusCode) {
  401 => 'Your session has expired. Sign in again to view this result.',
  403 => 'You do not have permission to view this result.',
  404 => 'This result is no longer available.',
  _ => error.message,
};
