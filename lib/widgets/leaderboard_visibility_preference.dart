import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/app_state_providers.dart';
import 'app_error.dart';

class LeaderboardVisibilityPreference extends ConsumerStatefulWidget {
  const LeaderboardVisibilityPreference({super.key});

  @override
  ConsumerState<LeaderboardVisibilityPreference> createState() =>
      _LeaderboardVisibilityPreferenceState();
}

class _LeaderboardVisibilityPreferenceState
    extends ConsumerState<LeaderboardVisibilityPreference> {
  bool? _showOnLeaderboard;
  bool _isLoading = true;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _loadPreference();
  }

  Future<void> _loadPreference() async {
    setState(() => _isLoading = true);
    try {
      final profile = await ref.read(profileServiceProvider).getMyProfile();
      if (!mounted) return;
      setState(() {
        _showOnLeaderboard = profile.showOnLeaderboard;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      AppErrorSnackbar.show(context, error);
    }
  }

  Future<void> _updatePreference(bool value) async {
    final previous = _showOnLeaderboard;
    if (previous == null || _isSaving) return;

    setState(() {
      _showOnLeaderboard = value;
      _isSaving = true;
    });
    try {
      final savedValue = await ref
          .read(profileServiceProvider)
          .updateLeaderboardPreference(value);
      if (!mounted) return;
      setState(() => _showOnLeaderboard = savedValue);
      ref.invalidate(leaderboardProvider);
    } catch (error) {
      if (!mounted) return;
      setState(() => _showOnLeaderboard = previous);
      AppErrorSnackbar.show(context, error);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const ListTile(
        title: Text('Show me on leaderboards'),
        subtitle: Text('Loading preference...'),
        trailing: SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }

    if (_showOnLeaderboard == null) {
      return ListTile(
        title: const Text('Show me on leaderboards'),
        subtitle: const Text('Could not load this preference.'),
        trailing: IconButton(
          tooltip: 'Retry loading leaderboard preference',
          onPressed: _loadPreference,
          icon: const Icon(Icons.refresh_rounded),
        ),
      );
    }

    return SwitchListTile.adaptive(
      title: const Text('Show me on leaderboards'),
      subtitle: const Text(
        'Turning this off hides you from public lists, but you can still see your rank.',
      ),
      value: _showOnLeaderboard!,
      onChanged: _isSaving ? null : _updatePreference,
      secondary: _isSaving
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : null,
    );
  }
}