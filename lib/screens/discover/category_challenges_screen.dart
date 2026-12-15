import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/challenge.dart';
import '../../services/api_client.dart';
import '../../services/challenges_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/challenge_card.dart';
import '../challenge/challenge_detail_screen.dart';

class CategoryChallengesScreen extends StatefulWidget {
  final String name;
  final String? slug;

  const CategoryChallengesScreen({
    super.key,
    required this.name,
    required this.slug,
  });

  @override
  State<CategoryChallengesScreen> createState() =>
      _CategoryChallengesScreenState();
}

class _CategoryChallengesScreenState extends State<CategoryChallengesScreen> {
  static const _pageSize = 20;

  List<Challenge> _challenges = [];
  int _offset = 0;
  bool _hasMore = true;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadChallenges(refresh: true);
  }

  Future<void> _loadChallenges({bool refresh = false}) async {
    if (_loadingMore || (_loading && !refresh)) return;
    if (refresh) {
      setState(() {
        _loading = true;
        _error = null;
      });
    } else {
      setState(() => _loadingMore = true);
    }

    final requestOffset = refresh ? 0 : _offset;
    try {
      final page = await context.read<ChallengesService>().list(
        limit: _pageSize,
        offset: requestOffset,
        category: widget.slug,
      );
      if (!mounted) return;
      setState(() {
        _challenges = refresh ? page : [..._challenges, ...page];
        _offset = requestOffset + page.length;
        _hasMore = page.length == _pageSize;
        _error = null;
      });
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not load challenges right now.');
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.name)),
      body: _loading && _challenges.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : _challenges.isEmpty && _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _error!,
                    style: const TextStyle(color: AppColors.danger),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: () => _loadChallenges(refresh: true),
                    child: const Text('Try again'),
                  ),
                ],
              ),
            )
          : _challenges.isEmpty
          ? const Center(child: Text('No challenges in this skill yet.'))
          : ListView.separated(
              padding: const EdgeInsets.all(20),
              itemCount: _challenges.length + (_hasMore || _error != null ? 1 : 0),
              separatorBuilder: (_, _) => const SizedBox(height: 14),
              itemBuilder: (context, index) {
                if (index == _challenges.length) {
                  return Column(
                    children: [
                      if (_error != null) ...[
                        Text(
                          _error!,
                          style: const TextStyle(color: AppColors.danger),
                        ),
                        const SizedBox(height: 8),
                      ],
                      OutlinedButton(
                        onPressed: _loadingMore
                            ? null
                            : () => _loadChallenges(),
                        child: Text(_loadingMore ? 'Loading...' : 'Load more'),
                      ),
                    ],
                  );
                }
                final challenge = _challenges[index];
                return ChallengeCard(
                  challenge: challenge,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ChallengeDetailScreen(slug: challenge.slug),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
