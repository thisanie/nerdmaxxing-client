import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/challenge.dart';
import '../../models/challenge_detail.dart';
import '../../services/api_client.dart';
import '../../services/challenges_service.dart';
import '../../theme/app_theme.dart';

class ProviderVerificationScreen extends StatefulWidget {
  final String participantId;
  final String challengeTitle;
  final int challengeAura;
  final ChallengeVerification verification;
  final Future<void> Function() onVerified;

  const ProviderVerificationScreen({
    super.key,
    required this.participantId,
    required this.challengeTitle,
    required this.challengeAura,
    required this.verification,
    required this.onVerified,
  });

  @override
  State<ProviderVerificationScreen> createState() =>
      _ProviderVerificationScreenState();
}

class _ProviderVerificationScreenState
    extends State<ProviderVerificationScreen> {
  final _formKey = GlobalKey<FormState>();
  final Map<String, TextEditingController> _controllers = {};
  bool _submitting = false;
  bool _checkingDiagnostic = false;
  bool _verified = false;
  String? _error;
  String? _refreshError;
  String? _diagnosticError;
  ChessComDiagnosticResult? _diagnosticResult;

  VerificationProvider? get _provider => widget.verification.provider;

  bool get _isChessCom => _provider?.id.toLowerCase() == 'chess_com';

  @override
  void initState() {
    super.initState();
    for (final field in _provider?.inputFields ?? const []) {
      final initialValue =
          field.key == 'chess_com_user_id' && _provider?.connected == true
          ? _provider?.account?.username ?? ''
          : '';
      _controllers[field.key] = TextEditingController(text: initialValue);
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _verify() async {
    if (!_formKey.currentState!.validate()) return;
    final provider = _provider;
    final verifyUrl = provider?.verifyUrl;
    if (provider == null || verifyUrl == null || verifyUrl.trim().isEmpty) {
      setState(() => _error = 'Provider verification is not configured.');
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
      _refreshError = null;
    });
    try {
      final input = <String, dynamic>{
        for (final field in provider.inputFields)
          field.key: _controllers[field.key]!.text.trim(),
      };
      final verified = await context.read<ChallengesService>().verifyProvider(
        verifyUrl: verifyUrl,
        participantId: widget.participantId,
        input: input,
      );
      if (!mounted) return;
      if (!verified) {
        setState(
          () => _error =
              'Verification did not succeed. Check your Chess.com username, public profile Location, Rapid rating, and whether the account is already linked elsewhere.',
        );
        return;
      }

      setState(() => _verified = true);
      try {
        await widget.onVerified();
      } on ApiException catch (error) {
        if (mounted) {
          setState(
            () => _refreshError =
                'Verification succeeded, but challenge data could not refresh: ${error.message}',
          );
        }
      }
    } on ApiException catch (error) {
      if (mounted) {
        setState(
          () => _error = error.statusCode == null
              ? error.message
              : 'HTTP ${error.statusCode}: ${error.message}',
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _checkChessComProfile() async {
    final username = _controllers['chess_com_user_id']?.text.trim() ?? '';
    if (username.isEmpty) {
      setState(() => _diagnosticError = 'Enter your Chess.com username first.');
      return;
    }

    setState(() {
      _checkingDiagnostic = true;
      _diagnosticError = null;
      _diagnosticResult = null;
    });
    try {
      final result = await context
          .read<ChallengesService>()
          .checkChessComProfile(username);
      if (mounted) setState(() => _diagnosticResult = result);
    } on ApiException catch (error) {
      if (mounted) {
        setState(
          () => _diagnosticError = error.statusCode == null
              ? error.message
              : 'HTTP ${error.statusCode}: ${error.message}',
        );
      }
    } finally {
      if (mounted) setState(() => _checkingDiagnostic = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Verify challenge')),
      body: SafeArea(
        child: _verified ? _buildSuccess() : _buildForm(),
      ),
    );
  }

  Widget _buildForm() {
    final provider = _provider;
    final inputFields = provider?.inputFields ?? const [];
    final requirements = widget.verification.requirements;
    return Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            widget.challengeTitle,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          if (widget.verification.instructions.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              widget.verification.instructions,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ],
          if (_isChessCom) ...[
            const SizedBox(height: 10),
            Text(
              provider?.connected == true
                  ? 'For this already-linked Chess.com account, you may remove the NerdMaxxing Location marker. The marker is needed again only when linking a different account.'
                  : 'For a first-time link or account change, temporarily set your NerdMaxxing user ID as the public Location on your Chess.com profile.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
          if (requirements.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text('Requirements', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            for (final requirement in requirements)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.check_circle_outline),
                title: Text(
                  requirement.label.isNotEmpty
                      ? requirement.label
                      : requirement.metricKey,
                ),
                subtitle: requirement.value == null
                    ? null
                    : Text(
                        '${_formatValue(requirement.value!)} ${requirement.unit}'
                            .trim(),
                      ),
              ),
          ],
          if (provider?.connected == true &&
              provider?.account?.username.isNotEmpty == true) ...[
            const SizedBox(height: 12),
            Text(
              'Currently linked: ${provider!.account!.username}',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
          const SizedBox(height: 16),
          if (inputFields.isEmpty)
            const Text('No provider verification fields are configured.')
          else
            for (final field in inputFields) ...[
              TextFormField(
                controller: _controllers[field.key],
                keyboardType: _keyboardType(field.type),
                textCapitalization: TextCapitalization.none,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: _label(field),
                  hintText: _hint(field),
                  helperText: _helperText(field),
                ),
                validator: (value) => field.required &&
                        (value == null || value.trim().isEmpty)
                    ? 'Required'
                    : null,
              ),
              const SizedBox(height: 12),
            ],
          if (_isChessCom) ...[
            OutlinedButton(
              onPressed: _checkingDiagnostic ? null : _checkChessComProfile,
              child: Text(
                _checkingDiagnostic
                    ? 'Checking Chess.com profile...'
                    : 'Check Chess.com profile',
              ),
            ),
            if (_diagnosticError != null) ...[
              const SizedBox(height: 8),
              Text(
                _diagnosticError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            if (_diagnosticResult case final result?) ...[
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Chess.com diagnostic',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      _diagnosticRow('Username', result.username),
                      _diagnosticRow('Profile Location', result.profileLocation),
                      _diagnosticRow(
                        'Rapid rating',
                        result.rapidRating?.toString(),
                      ),
                      _diagnosticRow(
                        'Rating meets 1000',
                        result.ratingMeets1000.toString(),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Diagnostic only; this does not verify the challenge or award Aura.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _submitting || inputFields.isEmpty ? null : _verify,
            style: FilledButton.styleFrom(
              backgroundColor: HomePalette.ink,
              foregroundColor: HomePalette.primary,
              disabledBackgroundColor: HomePalette.ink.withValues(alpha: .35),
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
            child: Text(_submitting ? 'Verifying...' : 'Verify challenge'),
          ),
        ],
      ),
    );
  }

  Widget _buildSuccess() => Center(
    child: ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.all(24),
      children: [
        Icon(
          Icons.verified_rounded,
          size: 64,
          color: Theme.of(context).colorScheme.primary,
        ),
        const SizedBox(height: 16),
        Text(
          'Challenge verified!',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        Text(
          'You completed ${widget.challengeTitle} and earned ${widget.challengeAura} Aura.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        if (_refreshError != null) ...[
          const SizedBox(height: 16),
          Text(
            _refreshError!,
            textAlign: TextAlign.center,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        const SizedBox(height: 24),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Done'),
        ),
      ],
    ),
  );

  Widget _diagnosticRow(String label, String? value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            value ?? 'Not returned',
            textAlign: TextAlign.end,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
      ],
    ),
  );

  String _label(VerificationInputField field) {
    if (_isChessCom && field.key == 'chess_com_user_id') {
      return 'Chess.com username / profile handle';
    }
    return field.label;
  }

  String? _hint(VerificationInputField field) {
    if (_isChessCom && field.key == 'chess_com_user_id') {
      return 'Enter your Chess.com username, not a numeric player ID';
    }
    return field.placeholder.isEmpty ? null : field.placeholder;
  }

  String? _helperText(VerificationInputField field) {
    if (_isChessCom && field.key == 'chess_com_user_id') {
      return 'Use the handle from your Chess.com profile URL.';
    }
    return field.description.isEmpty ? null : field.description;
  }

  TextInputType _keyboardType(String type) => switch (type.toLowerCase()) {
    'email' => TextInputType.emailAddress,
    'number' || 'numeric' => TextInputType.number,
    'url' => TextInputType.url,
    _ => TextInputType.text,
  };

  String _formatValue(double value) =>
      value == value.roundToDouble() ? value.toInt().toString() : '$value';
}
