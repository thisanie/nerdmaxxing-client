import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/app_state_providers.dart';
import 'app_error.dart';

class LeaderboardVisibilityPreference extends ConsumerStatefulWidget {
  final String userId;

  const LeaderboardVisibilityPreference({
    super.key,
    required this.userId,
  });

  @override
  ConsumerState<LeaderboardVisibilityPreference> createState() =>
      _LeaderboardVisibilityPreferenceState();
}

class _LeaderboardVisibilityPreferenceState
    extends ConsumerState<LeaderboardVisibilityPreference> {
  bool _isSaving = false;

  Future<void> _updatePreference(bool value) async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      await ref
          .read(leaderboardVisibilityProvider(widget.userId).notifier)
          .updatePreference(value);
    } catch (error) {
      if (!mounted) return;
      AppErrorSnackbar.show(context, error);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final preference = ref.watch(leaderboardVisibilityProvider(widget.userId));
    final colorScheme = Theme.of(context).colorScheme;
    return preference.when(
      loading: () => const ListTile(
        title: Text('Show me on leaderboards'),
        trailing: SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
      error: (_, _) => ListTile(
        title: const Text('Show me on leaderboards'),
        trailing: IconButton(
          tooltip: 'Retry loading preference',
          onPressed: () => ref.invalidate(
            leaderboardVisibilityProvider(widget.userId),
          ),
          icon: const Icon(Icons.refresh_rounded),
        ),
      ),
      data: (showOnLeaderboard) => SwitchListTile.adaptive(
        secondary: Icon(
          Icons.leaderboard_outlined,
          color: colorScheme.onSurface,
        ),
        title: const Text('Show me on leaderboards'),
        subtitle: const Text('You can still see your rank.'),
        value: showOnLeaderboard,
        onChanged: _isSaving ? null : _updatePreference,
        activeThumbColor: colorScheme.surface,
        activeTrackColor: colorScheme.onSurface,
        inactiveThumbColor: colorScheme.onSurfaceVariant,
        inactiveTrackColor: colorScheme.surfaceContainerHighest,
      ),
    );
  }
}