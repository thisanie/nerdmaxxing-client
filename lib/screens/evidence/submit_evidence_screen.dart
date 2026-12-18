import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' hide Provider;
import 'package:image_picker/image_picker.dart';

import '../../models/evidence_submission.dart';
import '../../models/challenge_detail.dart';
import '../../models/participation.dart';
import '../../providers/app_state_providers.dart';
import '../../services/api_client.dart';
import '../../services/evidence_service.dart';
import '../../services/integrations_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/achievement_card.dart';

enum EvidenceMode { account, video, text, image, selfReported }

EvidenceMode evidenceModeForVerification(
  String verificationType,
  Iterable<String> allowedTypes,
) {
  EvidenceMode? modeForSignal(String signal) {
    final normalized = signal.toUpperCase();
    if (normalized.contains('VIDEO')) return EvidenceMode.video;
    if (normalized.contains('IMAGE')) return EvidenceMode.image;
    if (normalized.contains('TEXT')) return EvidenceMode.text;
    if (normalized.contains('ACCOUNT') || normalized.contains('CHESS')) {
      return EvidenceMode.account;
    }
    return null;
  }

  final verificationMode = modeForSignal(verificationType);
  if (verificationMode != null) return verificationMode;
  for (final allowedType in allowedTypes) {
    final mode = modeForSignal(allowedType);
    if (mode != null) return mode;
  }
  return EvidenceMode.selfReported;
}

class SubmitEvidenceScreen extends ConsumerStatefulWidget {
  final Participation participation;
  final String challengeTitle;
  final int challengeAura;
  final String username;
  final String? rank;
  final String verificationType;
  final String instructions;
  final VerificationProvider? provider;
  final VerificationEvidenceRules evidenceRules;
  final String? submissionId;

  const SubmitEvidenceScreen({
    super.key,
    required this.participation,
    this.challengeTitle = 'this challenge',
    this.challengeAura = 0,
    this.username = 'you',
    this.rank,
    this.verificationType = 'SELF_REPORTED',
    this.instructions = '',
    this.provider,
    this.evidenceRules = const VerificationEvidenceRules(),
    this.submissionId,
  });

  @override
  ConsumerState<SubmitEvidenceScreen> createState() =>
      _SubmitEvidenceScreenState();
}

class _SubmitEvidenceScreenState extends ConsumerState<SubmitEvidenceScreen> {
  final _formKey = GlobalKey<FormState>();
  final _explanation = TextEditingController();
  final _textContent = TextEditingController();
  final _link = TextEditingController();
  final _picker = ImagePicker();

  bool _submitting = false;
  bool _loadingStatus = true;
  bool _accountConnected = false;
  String? _error;
  XFile? _video;
  XFile? _image;
  VerificationAccount? _account;
  EvidenceSubmission? _submission;
  bool _hasSubmitted = false;
  String? _rejectedNote;
  String? _approvalNote;

  @override
  void initState() {
    super.initState();
    _accountConnected = widget.provider?.connected == true;
    _account = widget.provider?.account;
    _loadStatus();
  }

  Future<void> _loadStatus() async {
    final service = context.read<EvidenceService>();
    final cacheKey = widget.participation.id;
    final cached = await service.getCachedStatus(cacheKey);
    final cachedSubmitted = cached != null ||
        await service.getCachedSubmittedFlag(cacheKey) == true;
    if (!mounted) return;
    try {
      final hasSubmitted = await service.hasSubmitted(
        widget.participation.challengeId,
        cacheKey: cacheKey,
      );
      EvidenceSubmission? freshSubmission = cached;
      final submissionId = widget.submissionId ?? cached?.id;
      if (submissionId != null) {
        freshSubmission = await service.getSubmission(submissionId);
      }
      EvidenceApprovalStatus? approvalStatus;
      if (freshSubmission != null) {
        try {
          approvalStatus = await service.getApprovalStatus(freshSubmission.id);
        } on ApiException {
          // The evidence response already contains a review reason when available.
        }
      }
      final isVerified = const {'VERIFIED', 'APPROVED'}
          .contains(freshSubmission?.status.toUpperCase());
      if (isVerified) {
        ref.invalidate(myStatsProvider);
        try {
          await ref.read(myStatsProvider.future);
        } catch (_) {
          // Keep the approved state visible even if stats are temporarily unavailable.
        }
      }
      final wasRejected =
          freshSubmission?.status.toUpperCase() == 'REJECTED';
      if (mounted) {
        setState(() {
          _hasSubmitted = !wasRejected && (hasSubmitted || freshSubmission != null);
          _submission = wasRejected ? null : freshSubmission;
          _rejectedNote = wasRejected
              ? approvalStatus?.note ??
                freshSubmission?.reviewReason ??
                'Your previous submission was rejected. You can submit new evidence.'
              : null;
          _approvalNote = approvalStatus?.note ?? freshSubmission?.reviewReason;
        });
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      if (cachedSubmitted) {
        setState(() {
          _hasSubmitted = true;
          _submission = cached;
        });
      } else {
        setState(() => _error = e.message);
      }
    } finally {
      if (mounted) setState(() => _loadingStatus = false);
    }
  }

  EvidenceMode get _mode {
    return evidenceModeForVerification(
      widget.verificationType,
      widget.evidenceRules.allowedTypes,
    );
  }

  @override
  void dispose() {
    _explanation.dispose();
    _textContent.dispose();
    _link.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final service = context.read<EvidenceService>();
    final selectedFile = _mode == EvidenceMode.video ? _video : _image;
    if (_mode == EvidenceMode.video &&
        widget.evidenceRules.requiresFile &&
        _video == null) {
      setState(() => _error = 'Choose a video before submitting.');
      return;
    }
    if (_mode == EvidenceMode.image && _image == null) {
      setState(() => _error = 'Choose an image before submitting.');
      return;
    }
    if (_mode == EvidenceMode.text && widget.evidenceRules.requiresFile) {
      setState(
        () => _error =
            'This challenge requires a file and cannot accept text-only evidence.',
      );
      return;
    }
    final maxSize = widget.evidenceRules.maxFileSizeBytes;
    if (selectedFile != null &&
        maxSize != null &&
        await selectedFile.length() > maxSize) {
      final fileType = _mode == EvidenceMode.video ? 'Video' : 'Image';
      setState(
        () => _error =
            '$fileType is too large. Max size is ${_formatBytes(maxSize)}.',
      );
      return;
    }
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final submission = _mode == EvidenceMode.text
          ? await service.submitText(
              widget.participation.id,
              textContent: _textContent.text,
              explanation: _explanation.text,
              requiresExplanation:
                  widget.evidenceRules.requiresExplanation,
            )
          : await service.submit(
              widget.participation.id,
              explanation: _explanation.text.trim(),
              textContent: _mode == EvidenceMode.account
                  ? 'Connected ${widget.provider?.name ?? 'external'} account: ${_account?.username ?? 'connected account'}'
                  : null,
              externalUrl: _mode == EvidenceMode.selfReported
                  ? _link.text.trim()
                  : null,
              fileBytes: selectedFile == null
                  ? null
                  : await selectedFile.readAsBytes(),
              fileName: selectedFile?.name,
              videoUpload: _mode == EvidenceMode.video && _video != null,
              fileContentType: _mode != EvidenceMode.video || _video == null
                  ? null
                  : _video!.mimeType ?? _videoContentType(_video!.name),
            );
      ref
          .read(participationControllerProvider.notifier)
          .markEvidenceSubmitted(widget.participation.id);
      if (!mounted) return;
      setState(() {
        _hasSubmitted = true;
        _submission = submission;
        _rejectedNote = null;
        _approvalNote = null;
      });
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  static String _formatBytes(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(bytes % (1024 * 1024) == 0 ? 0 : 1)} MB';
    }
    return '${(bytes / 1024).round()} KB';
  }

  static String _videoContentType(String fileName) {
    final extension = fileName.split('.').last.toLowerCase();
    return switch (extension) {
      'mov' => 'video/quicktime',
      'webm' => 'video/webm',
      'avi' => 'video/x-msvideo',
      '3gp' => 'video/3gpp',
      'm4v' => 'video/x-m4v',
      _ => 'video/mp4',
    };
  }

  List<String> get _requirements {
    final rules = widget.evidenceRules;
    return [
      if (_mode == EvidenceMode.account) 'Connected account',
      if (_mode == EvidenceMode.video) 'Video upload',
      if (_mode == EvidenceMode.text) 'Text evidence',
      if (_mode == EvidenceMode.image) 'Image upload',
      if (rules.requiresExplanation || _mode == EvidenceMode.selfReported)
        'Written explanation',
      if (rules.maxDurationSeconds != null)
        'Up to ${rules.maxDurationSeconds! >= 60 ? '${(rules.maxDurationSeconds! / 60).ceil()} min' : '${rules.maxDurationSeconds}s'}',
      if (rules.maxFileSizeBytes != null)
        'Max ${_formatBytes(rules.maxFileSizeBytes!)}',
    ];
  }

  Widget _requirementChips() {
    final items = _requirements;
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final item in items)
            Chip(
              avatar: const Icon(Icons.check_rounded, size: 16),
              label: Text(item),
              visualDensity: VisualDensity.compact,
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Submit Evidence')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: _loadingStatus && _submission == null
          ? const Center(child: CircularProgressIndicator())
          : !_hasSubmitted && _submission == null
          ? _buildForm()
          : _buildVerify(),
      ),
    );
  }

  Widget _buildForm() {
    final description = widget.instructions.isNotEmpty
        ? widget.instructions
        : switch (_mode) {
            EvidenceMode.account =>
              'Connect the account that proves your result.',
            EvidenceMode.video =>
              'Record a short video showing the completed challenge.',
            EvidenceMode.text =>
              'Enter the text evidence for this challenge.',
            EvidenceMode.image =>
              'Choose an image that shows your completed challenge.',
            EvidenceMode.selfReported =>
              'Tell us what you did. This is your moment to document an accomplishment.',
          };
    return Form(
      key: _formKey,
      child: ListView(
        children: [
          Text(
            widget.challengeTitle,
            style: AppFonts.display(
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: 30,
              height: 1.05,
            ),
          ),
          const SizedBox(height: 10),
          if (_rejectedNote != null) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              margin: const EdgeInsets.only(bottom: 16),
              color: Theme.of(context).colorScheme.errorContainer,
              child: Text(
                _rejectedNote!,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onErrorContainer,
                ),
              ),
            ),
          ],
          Text(
            description,
            style: AppFonts.body(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 16),
          _requirementChips(),
          if (_mode == EvidenceMode.account) _buildAccountProof(),
          if (_mode == EvidenceMode.video) _buildVideoProof(),
          if (_mode == EvidenceMode.text) _buildTextProof(),
          if (_mode == EvidenceMode.image) _buildImageProof(),
          if (_mode == EvidenceMode.selfReported) _buildSelfReportedProof(),
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            height: 54,
            child: FilledButton(
              onPressed: _submitting ||
                      (_mode == EvidenceMode.account && !_accountConnected)
                  ? null
                  : _submit,
              style: FilledButton.styleFrom(
                backgroundColor: HomePalette.ink,
                foregroundColor: HomePalette.primary,
                disabledBackgroundColor: HomePalette.ink.withValues(
                  alpha: .35,
                ),
                disabledForegroundColor: HomePalette.primary.withValues(
                  alpha: .6,
                ),
                minimumSize: const Size.fromHeight(54),
                shape: const StadiumBorder(),
                textStyle: AppFonts.body(
                  color: HomePalette.primary,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: Text(_submitting ? 'Submitting...' : 'Submit evidence'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAccountProof() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _proofCard(
        icon: Icons.extension_rounded,
        title: '${widget.provider?.name ?? 'External'} account',
        detail: _accountConnected
            ? 'Connected as ${_account?.username ?? 'connected account'}'
            : 'Connect the account used to verify your result.',
        action: _accountConnected
            ? Icon(
                Icons.check_circle_rounded,
                color: HomePalette.link(Theme.of(context).brightness),
              )
            : FilledButton.icon(
                onPressed: _submitting ? null : _connectAccount,
                icon: const Icon(Icons.link_rounded),
                label: const Text('Connect account'),
                style: FilledButton.styleFrom(
                  backgroundColor: HomePalette.ink,
                  foregroundColor: HomePalette.primary,
                  disabledBackgroundColor: HomePalette.ink.withValues(
                    alpha: .35,
                  ),
                  disabledForegroundColor: HomePalette.primary.withValues(
                    alpha: .6,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 14,
                  ),
                  shape: const StadiumBorder(),
                  textStyle: AppFonts.body(
                    color: HomePalette.primary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
        uploadStyle: true,
        selected: _accountConnected,
      ),
      const SizedBox(height: 18),
      TextFormField(
        controller: _explanation,
        maxLines: 3,
        decoration: InputDecoration(
          labelText: widget.evidenceRules.requiresExplanation
              ? 'Add context'
              : 'Add context (optional)',
        ),
        validator: _explanationValidator,
      ),
    ],
  );

  Widget _buildVideoProof() {
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final selected = _video != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _uploadStylePanel(
          selected: selected,
          child: InkWell(
            onTap: _submitting ? null : _pickVideo,
            child: SizedBox(
              width: double.infinity,
              height: 160,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    selected
                        ? Icons.check_circle_rounded
                        : Icons.video_library_outlined,
                    color: selected
                        ? HomePalette.link(brightness)
                        : theme.colorScheme.onSurface,
                    size: 40,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    selected ? 'Video selected' : 'Tap to choose a video',
                    style: AppFonts.body(
                      color: theme.colorScheme.onSurface,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Text(
                      selected
                          ? _video!.name
                          : 'Choose a video from your device',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.body(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 18),
        TextFormField(
          controller: _explanation,
          maxLines: 3,
          decoration: InputDecoration(
            labelText: widget.evidenceRules.requiresExplanation
                ? 'What should we notice?'
                : 'What should we notice? (optional)',
          ),
          validator: _explanationValidator,
        ),
      ],
    );
  }

  String? _explanationValidator(String? v) =>
      widget.evidenceRules.requiresExplanation && (v == null || v.trim().isEmpty)
          ? 'Required'
          : null;

  Widget _buildTextProof() {
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final hasText = _textContent.text.trim().isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _uploadStylePanel(
          selected: hasText,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      hasText
                          ? Icons.check_circle_rounded
                          : Icons.text_fields_rounded,
                      size: 32,
                      color: hasText
                          ? HomePalette.link(brightness)
                          : theme.colorScheme.onSurface,
                    ),
                    const SizedBox(width: 12),
                    Text(
                      'Write your evidence',
                      style: AppFonts.body(
                        color: theme.colorScheme.onSurface,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _textContent,
                  onChanged: (_) => setState(() {}),
                  maxLines: 5,
                  maxLength: 20000,
                  decoration: const InputDecoration(
                    labelText: 'Text evidence',
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    errorBorder: InputBorder.none,
                    focusedErrorBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                  ),
                  validator: (value) =>
                      value == null || value.trim().isEmpty ? 'Required' : null,
                ),
              ],
            ),
          ),
        ),
        if (widget.evidenceRules.requiresExplanation) ...[
          const SizedBox(height: 16),
          TextFormField(
            controller: _explanation,
            maxLines: 3,
            maxLength: 5000,
            decoration: const InputDecoration(labelText: 'Explanation'),
            validator: _explanationValidator,
          ),
        ],
      ],
    );
  }

  Widget _buildImageProof() {
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final selected = _image != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _uploadStylePanel(
          selected: selected,
          child: InkWell(
            onTap: _submitting ? null : _pickImage,
            child: SizedBox(
              width: double.infinity,
              height: 160,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    selected
                        ? Icons.check_circle_rounded
                        : Icons.image_outlined,
                    color: selected
                        ? HomePalette.link(brightness)
                        : theme.colorScheme.onSurface,
                    size: 40,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    selected ? 'Image selected' : 'Tap to choose an image',
                    style: AppFonts.body(
                      color: theme.colorScheme.onSurface,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Text(
                      selected
                          ? _image!.name
                          : 'Choose an image from your device',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.body(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (widget.evidenceRules.requiresExplanation) ...[
          const SizedBox(height: 18),
          TextFormField(
            controller: _explanation,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Add context'),
            validator: _explanationValidator,
          ),
        ],
      ],
    );
  }

  Widget _buildSelfReportedProof() => Column(
    children: [
      TextFormField(
        controller: _explanation,
        maxLines: 4,
        decoration: const InputDecoration(labelText: 'What did you complete?'),
        validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
      ),
      const SizedBox(height: 16),
      TextFormField(
        controller: _link,
        decoration: const InputDecoration(labelText: 'Link to your work (optional)'),
      ),
    ],
  );

  Widget _proofCard({
    required IconData icon,
    required String title,
    required String detail,
    required Widget action,
    bool uploadStyle = false,
    bool selected = false,
  }) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final backgroundColor = uploadStyle
        ? selected
              ? HomePalette.primaryMuted(brightness)
              : HomePalette.surfaceAlt(brightness)
        : theme.colorScheme.surfaceContainerHighest;
    final borderColor = uploadStyle
        ? selected
              ? HomePalette.primary
              : HomePalette.border(brightness)
        : theme.colorScheme.outlineVariant;
    final iconColor = uploadStyle
        ? selected
              ? HomePalette.link(brightness)
              : theme.colorScheme.onSurface
        : theme.colorScheme.primary;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(uploadStyle ? 24 : 16),
        border: Border.all(
          color: borderColor,
          width: uploadStyle && selected ? 2 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: uploadStyle ? 32 : 30, color: iconColor),
          const SizedBox(height: 14),
          Text(
            title,
            style: uploadStyle
                ? AppFonts.body(
                    color: theme.colorScheme.onSurface,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  )
                : theme.textTheme.titleLarge,
          ),
          const SizedBox(height: 6),
          Text(
            detail,
            style: uploadStyle
                ? AppFonts.body(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontSize: 14,
                  )
                : theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          action,
        ],
      ),
    );
  }

  Widget _uploadStylePanel({
    required bool selected,
    required Widget child,
  }) {
    final brightness = Theme.of(context).brightness;
    return Material(
      color: selected
          ? HomePalette.primaryMuted(brightness)
          : HomePalette.surfaceAlt(brightness),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(
          color: selected
              ? HomePalette.primary
              : HomePalette.border(brightness),
          width: selected ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }

  Future<void> _pickVideo() async {
    final video = await _picker.pickVideo(source: ImageSource.gallery);
    if (video != null && mounted) setState(() => _video = video);
  }

  Future<void> _pickImage() async {
    final image = await _picker.pickImage(source: ImageSource.gallery);
    if (image != null && mounted) setState(() => _image = image);
  }

  Future<void> _connectAccount() async {
    final providerId = widget.provider?.id;
    if (providerId == null || providerId.isEmpty) {
      setState(() => _error = 'This challenge has no account provider configured.');
      return;
    }
    final service = context.read<IntegrationsService>();
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final provider = await service.connect(providerId);
      if (!mounted) return;
      setState(() {
        _accountConnected = provider.connected;
        _account = provider.account;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Widget _buildVerify() {
    final status = _submission?.status.toUpperCase();
    final verified = status == 'VERIFIED' || status == 'APPROVED';
    final stats = ref.watch(myStatsProvider).valueOrNull;
    final auraAwarded = _submission?.auraAwarded ?? widget.challengeAura;
    final dayStreak = _submission?.dayStreak ?? stats?.dayStreak ?? 0;
    return ListView(
      children: [
        Text('Evidence progress', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 8),
        Text(
          verified
              ? 'Your evidence has been approved and this challenge is complete.'
              : 'Your evidence was submitted and is waiting for admin review.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 32),
        _buildEvidenceSteps(verified),
        if (_error != null) ...[
          const SizedBox(height: 16),
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        const SizedBox(height: 16),
        _proofCard(
          icon: Icons.verified_rounded,
          title: widget.challengeTitle,
          detail: verified
              ? 'Your challenge is complete.'
              : 'You will be notified after your evidence is reviewed.',
          action: const SizedBox.shrink(),
        ),
        if (verified) ...[
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: _completionReward(
                  label: 'AURA EARNED',
                  value: '+$auraAwarded',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _completionReward(
                  label: 'DAY STREAK',
                  value: '$dayStreak days',
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => showAchievementCardShareSheet(
                context,
                type: CardType.challenge,
                title: widget.challengeTitle,
                aura: auraAwarded,
                username: widget.username,
                rank: widget.rank,
              ),
              icon: const Icon(Icons.ios_share_rounded),
              label: const Text('View & share achievement'),
            ),
          ),
        ],
        if (_approvalNote?.isNotEmpty == true) ...[
          const SizedBox(height: 16),
          Text('Reviewer note', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 6),
          Text(_approvalNote!),
        ],
      ],
    );
  }

  Widget _completionReward({required String label, required String value}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.labelSmall),
          const SizedBox(height: 4),
          Text(value, style: Theme.of(context).textTheme.titleMedium),
        ],
      ),
    );
  }

  Widget _buildEvidenceSteps(bool verified) {
    final scheme = Theme.of(context).colorScheme;
    final activeColor = scheme.primary;
    final inactiveColor = Theme.of(context).colorScheme.outline;
    return Column(
      children: [
        Row(
          children: [
            _stepCircle(1, completed: true),
            Expanded(
              child: Container(
                height: 2,
                color: verified ? activeColor : inactiveColor,
              ),
            ),
            _stepCircle(2, completed: verified),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Submitted', style: Theme.of(context).textTheme.titleSmall),
            Text(
              'Approved',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: verified ? null : inactiveColor,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _stepCircle(int number, {required bool completed}) {
    final scheme = Theme.of(context).colorScheme;
    final color = completed ? scheme.primary : scheme.outline;
    return Container(
      width: 36,
      height: 36,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: completed ? color : Colors.transparent,
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 2),
      ),
      child: completed
          ? Icon(Icons.check_rounded, color: scheme.onPrimary, size: 20)
          : Text(
              '$number',
              style: TextStyle(color: color, fontWeight: FontWeight.w700),
            ),
    );
  }
}
