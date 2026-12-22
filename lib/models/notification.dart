import 'dart:convert';

class AppNotification {
  final String id;
  final String type;
  final String? title;
  final String body;
  final bool isRead;
  final DateTime? createdAt;
  final Map<String, dynamic> data;
  final String? invitationStatus;

  AppNotification({
    required this.id,
    required this.type,
    this.title,
    required this.body,
    required this.isRead,
    required this.createdAt,
    required this.data,
    this.invitationStatus,
  });

  factory AppNotification.fromJson(Map<String, dynamic> json) {
    final rawDataValue =
        json['data'] ??
        json['metadata'] ??
        json['payload'] ??
        json['extra_data'];
    final rawData = rawDataValue is String
        ? _decodeMap(rawDataValue)
        : rawDataValue;
    final rawChallenge =
        json['challenge'] ?? (rawData is Map ? rawData['challenge'] : null);
    final rawActor =
        json['actor'] ?? (rawData is Map ? rawData['actor'] : null);
    final rawGroup =
        json['group'] ?? (rawData is Map ? rawData['group'] : null);
    final actorData = rawActor is Map
        ? rawActor.cast<String, dynamic>()
        : const <String, dynamic>{};
    final challengeData = rawChallenge is Map
        ? rawChallenge.cast<String, dynamic>()
        : const <String, dynamic>{};
    final groupData = rawGroup is Map
        ? rawGroup.cast<String, dynamic>()
        : const <String, dynamic>{};
    final mergedData = <String, dynamic>{
      if (rawData is Map) ...rawData.cast<String, dynamic>(),
      ...challengeData,
      ...actorData,
      ...groupData,
      if (actorData['id'] != null && json['actor_id'] == null)
        'actor_id': actorData['id'],
      if (actorData['username'] != null && json['actor_username'] == null)
        'actor_username': actorData['username'],
      if (actorData['name'] != null && json['actor_name'] == null)
        'actor_name': actorData['name'],
      if (json['invitation_id'] != null) 'invitation_id': json['invitation_id'],
      if (json['notification_type'] != null)
        'notification_type': json['notification_type'],
      if (json['event_type'] != null) 'event_type': json['event_type'],
      if (json['challenge_slug'] != null)
        'challenge_slug': json['challenge_slug'],
      if (json['challenge_title'] != null)
        'challenge_title': json['challenge_title'],
      if (json['challenge_id'] != null) 'challenge_id': json['challenge_id'],
      if (json['discussion_id'] != null) 'discussion_id': json['discussion_id'],
      if (json['comment_id'] != null) 'comment_id': json['comment_id'],
      if (json['parent_id'] != null) 'parent_id': json['parent_id'],
      if (json['reply_id'] != null) 'reply_id': json['reply_id'],
      if (json['comment_reply_id'] != null)
        'comment_reply_id': json['comment_reply_id'],
      if (json['related_id'] != null) 'related_id': json['related_id'],
      if (json['entity_id'] != null) 'entity_id': json['entity_id'],
      if (json['resource_id'] != null) 'resource_id': json['resource_id'],
      if (json['target_id'] != null) 'target_id': json['target_id'],
      if (json['group_id'] != null) 'group_id': json['group_id'],
      if (json['group_name'] != null) 'group_name': json['group_name'],
      if (json['daily_quest_id'] != null)
        'daily_quest_id': json['daily_quest_id'],
      if (json['daily_quest_title'] != null)
        'daily_quest_title': json['daily_quest_title'],
      if (json['quest_title'] != null) 'quest_title': json['quest_title'],
      if (json['daily_quest_local_date'] != null)
        'daily_quest_local_date': json['daily_quest_local_date'],
      if (json['daily_quest_attempt_id'] != null)
        'daily_quest_attempt_id': json['daily_quest_attempt_id'],
      if (json['submission_id'] != null)
        'submission_id': json['submission_id'],
      if (json['evidence_submission_id'] != null)
        'evidence_submission_id': json['evidence_submission_id'],
      if (json['aura_rewared'] != null)
        'aura_rewared': json['aura_rewared'],
      if (json['aura_rewarded'] != null)
        'aura_rewarded': json['aura_rewarded'],
      if (json['day_streak'] != null) 'day_streak': json['day_streak'],
      if (json['deep_link'] != null) 'deep_link': json['deep_link'],
      if (groupData['id'] != null && json['group_id'] == null)
        'group_id': groupData['id'],
      if (groupData['name'] != null && json['group_name'] == null)
        'group_name': groupData['name'],
      if (json['actor_id'] != null) 'actor_id': json['actor_id'],
      if (json['actor_username'] != null)
        'actor_username': json['actor_username'],
      if (json['actor_name'] != null) 'actor_name': json['actor_name'],
      if (json['invitation_status'] != null)
        'invitation_status': json['invitation_status'],
    };
    return AppNotification(
      id: json['id']?.toString() ?? '',
      type:
          json['type']?.toString() ??
          json['notification_type']?.toString() ??
          '',
        title: json['title']?.toString(),
      body: json['body']?.toString() ?? json['message']?.toString() ?? '',
      isRead: json['is_read'] == true || json['read_at'] != null,
      createdAt: json['created_at'] == null
          ? null
          : DateTime.tryParse(json['created_at'].toString()),
      data: mergedData,
      invitationStatus:
          mergedData['invitation_status']?.toString() ??
          (mergedData['status']?.toString()),
    );
  }

  String? get invitationId =>
      _value('invitation_id') ??
      (_isInvitationType ? _value('related_id') : null);
  String? get challengeId =>
      _value('challenge_id') ?? _value('resource_id') ?? _value('target_id');
  String? get challengeSlug =>
      _value('challenge_slug') ?? _value('challengeSlug') ?? _value('slug');
  String? get challengeTitle => _value('challenge_title') ?? _value('title');
  String? get actorId => _value('actor_id');
  String? get actorUsername => _value('actor_username');
  String? get discussionId =>
      _value('discussion_id') ?? _value('comment_id') ?? _value('parent_id');
  String? get replyId => _value('reply_id') ?? _value('comment_reply_id');
  String? get actorName =>
      _value('actor_name') ?? _value('name') ?? _value('actor_username');
  String? get groupId =>
      _value('group_id') ??
      _value('groupId') ??
      (isGroupMessage ? _value('related_id') ?? _value('entity_id') : null);
  String? get groupName => _value('group_name') ?? _value('groupName');
  String? get dailyQuestId => _value('daily_quest_id');
  String? get dailyQuestTitle {
    final quest = data['daily_quest'] ?? data['quest'];
    final nestedTitle = quest is Map ? quest['title']?.toString() : null;
    return _value('daily_quest_title') ?? _value('quest_title') ?? nestedTitle;
  }
  String? get dailyQuestLocalDate => _value('daily_quest_local_date');
  String? get dailyQuestAttemptId => _value('daily_quest_attempt_id');
  String? get evidenceSubmissionId =>
      _value('submission_id') ?? _value('evidence_submission_id');
  String? get deepLink => _value('deep_link');

  bool get isDailyQuest =>
      dailyQuestId != null ||
      dailyQuestAttemptId != null ||
      type.toUpperCase().contains('DAILY_QUEST');

  bool get isFollow {
    final values = [
      type,
      data['notification_type']?.toString(),
      data['event_type']?.toString(),
    ];
    return values.any((value) => value?.toUpperCase() == 'FOLLOW');
  }

  bool get isEvidenceApproved => type.toUpperCase() == 'EVIDENCE_APPROVED';

  bool get isEvidenceRejected => type.toUpperCase() == 'EVIDENCE_REJECTED';

  bool get isDailyQuestRejected =>
      type.toUpperCase() == 'DAILY_QUEST_REJECTED' ||
      _value('notification_type')?.toUpperCase() == 'DAILY_QUEST_REJECTED' ||
      _value('event_type')?.toUpperCase() == 'DAILY_QUEST_REJECTED';

  bool get isFollowingChallengeCompleted =>
      type.toUpperCase() == 'FOLLOWING_CHALLENGE_COMPLETED';

  bool get isReply {
    final values = [
      type,
      data['notification_type']?.toString(),
      data['event_type']?.toString(),
    ];
    return values.any((value) {
      final normalized = value?.toUpperCase() ?? '';
      return normalized.contains('REPLY') ||
          normalized.contains('COMMENT') ||
          normalized.contains('DISCUSSION');
    });
  }

  bool get isGroupMessage {
    final values = [
      type,
      data['notification_type']?.toString(),
      data['event_type']?.toString(),
    ];
    return values.any((value) {
          final normalized = value?.toUpperCase() ?? '';
          return normalized.contains('GROUP_MESSAGE') ||
              normalized.contains('GROUPMESSAGE') ||
              (normalized.contains('GROUP') && normalized.contains('MESSAGE'));
        }) ||
        data['group_id'] != null ||
        data['groupId'] != null;
  }

  bool get isChallengeInvitation => _isInvitationType || invitationId != null;

  bool get _isInvitationType =>
      type.toUpperCase().contains('INVITATION') ||
      _value('notification_type')?.toUpperCase().contains('INVITATION') ==
          true ||
      _value('event_type')?.toUpperCase().contains('INVITATION') == true ||
      _value('invitation_status') != null;

  bool get isPendingInvitation =>
      isChallengeInvitation &&
      invitationStatus?.toUpperCase() != 'ACCEPTED' &&
      invitationStatus?.toUpperCase() != 'DECLINED';

  AppNotification copyWith({bool? isRead, String? invitationStatus}) {
    return AppNotification(
      id: id,
      type: type,
      title: title,
      body: body,
      isRead: isRead ?? this.isRead,
      createdAt: createdAt,
      data: data,
      invitationStatus: invitationStatus ?? this.invitationStatus,
    );
  }

  String? _value(String key) => data[key]?.toString();

  static Map<String, dynamic>? _decodeMap(String value) {
    try {
      final decoded = jsonDecode(value);
      return decoded is Map ? decoded.cast<String, dynamic>() : null;
    } catch (_) {
      return null;
    }
  }
}
