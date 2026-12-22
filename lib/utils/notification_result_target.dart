enum NotificationResultKind { challengeEvidence, dailyQuest }

class NotificationResultTarget {
  final NotificationResultKind kind;
  final String id;

  const NotificationResultTarget({required this.kind, required this.id});

  static NotificationResultTarget? fromData(Map<String, Object?> data) {
    final type = [
      data['type'],
      data['notification_type'],
      data['event_type'],
    ].map((value) => value?.toString().trim() ?? '').firstWhere(
      (value) => value.isNotEmpty,
      orElse: () => '',
    ).toUpperCase();
    final link = data['deep_link']?.toString();
    final isExistingResultType =
        type.contains('APPROV') || type.contains('COMPLET');
    if (!isExistingResultType && link != null && link.isNotEmpty) {
      final uri = Uri.tryParse(link);
      if (uri != null && uri.scheme == 'nerdmaxxing') {
        final segments = uri.pathSegments;
        if (segments.length == 2 && segments.first == 'result') {
          if (uri.host == 'evidence' && segments[1].isNotEmpty) {
            return NotificationResultTarget(
              kind: NotificationResultKind.challengeEvidence,
              id: segments[1],
            );
          }
          if (uri.host == 'daily-quest' && segments[1].isNotEmpty) {
            return NotificationResultTarget(
              kind: NotificationResultKind.dailyQuest,
              id: segments[1],
            );
          }
        }
      }
    }

    if (type == 'EVIDENCE_REJECTED') {
      final id =
          data['submission_id'] ?? data['evidence_submission_id'];
      return id == null || id.toString().isEmpty
          ? null
          : NotificationResultTarget(
              kind: NotificationResultKind.challengeEvidence,
              id: id.toString(),
            );
    }
    if (type == 'DAILY_QUEST_REJECTED') {
      final id = data['daily_quest_attempt_id'];
      return id == null || id.toString().isEmpty
          ? null
          : NotificationResultTarget(
              kind: NotificationResultKind.dailyQuest,
              id: id.toString(),
            );
    }
    return null;
  }
}
