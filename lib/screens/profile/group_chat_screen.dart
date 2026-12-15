import 'package:flutter/material.dart' hide SnackBar;
import '../../widgets/app_snack_bar.dart';
import 'package:provider/provider.dart';

import '../../models/group.dart';
import '../../models/group_member.dart';
import '../../models/group_message.dart';
import '../../providers/auth_provider.dart';
import '../../services/api_client.dart';
import '../../services/groups_service.dart';
import '../../services/invitations_service.dart';
import '../../services/profile_service.dart';
import '../../services/token_storage.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_error.dart';
import '../../widgets/group_management_dialogs.dart';
import '../challenge/challenge_detail_screen.dart';

class GroupChatScreen extends StatefulWidget {
  final Group group;

  const GroupChatScreen({super.key, required this.group});

  @override
  State<GroupChatScreen> createState() => _GroupChatScreenState();
}

class _GroupChatScreenState extends State<GroupChatScreen> {
  final _messageController = TextEditingController();
  final _scrollController = ScrollController();
  List<GroupMessage> _messages = [];
  bool _loading = true;
  bool _sending = false;
  set _error(String? value) {
    if (value == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppErrorSnackbar.show(context, value, message: value);
    });
  }
  String? _currentUserId;
  String? _respondingInvitationId;

  @override
  void initState() {
    super.initState();
    _loadCurrentUserId();
    _loadMessages();
  }

  Future<void> _loadCurrentUserId() async {
    final profileService = context.read<ProfileService>();
    final authUserId = context.read<AuthProvider>().userId;
    if (authUserId != null && authUserId.isNotEmpty) {
      setState(() => _currentUserId = authUserId);
    }
    final storedId = await TokenStorage().userId;
    if (mounted &&
        _currentUserId == null &&
        storedId != null &&
        storedId.isNotEmpty) {
      setState(() => _currentUserId = storedId);
    }
    // The stored id can be empty after a token refresh or older sign-in.
    try {
      final profile = await profileService.getMyProfile();
      if (mounted) setState(() => _currentUserId = profile.id);
    } catch (_) {}
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadMessages() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final messages = await context.read<GroupsService>().listMessages(
        widget.group.id,
      );
      if (!mounted) return;
      setState(() => _messages = messages);
      _scrollToEnd();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _sendMessage() async {
    final body = _messageController.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final message = await context.read<GroupsService>().createMessage(
        widget.group.id,
        body: body,
      );
      if (!mounted) return;
      _messageController.clear();
      setState(() {
        _messages = [..._messages, message];
        _error = null;
      });
      _scrollToEnd();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _respondToInvitation(
    GroupChallengeInvitationPayload invitation,
    String response,
  ) async {
    if (_respondingInvitationId != null) return;
    setState(() => _respondingInvitationId = invitation.id);
    try {
      await context.read<InvitationsService>().respondToGroupInvitation(
        invitation.id,
        response: response,
      );
      await _loadMessages();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _respondingInvitationId = null);
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _showGroupDetails() {
    final currentUserId =
        _currentUserId ?? context.read<AuthProvider>().userId;
    final membersFuture = context.read<GroupsService>().listMembers(
      widget.group.id,
    );
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => Theme(
        data: AppTheme.neutralActionTheme(Theme.of(context)),
        child: Builder(
          builder: (context) {
        final theme = Theme.of(context);
        final group = widget.group;
        return SafeArea(
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(group.name, style: theme.textTheme.headlineSmall),
                  if (group.description?.isNotEmpty == true) ...[
                    const SizedBox(height: 8),
                    Text(group.description!),
                  ],
                  const SizedBox(height: 20),
                  _GroupDetailRow(
                    icon: Icons.people_rounded,
                    label: 'Members',
                    value:
                        '${group.memberCount} ${group.memberCount == 1 ? 'member' : 'members'}',
                  ),
                  _GroupDetailRow(
                    icon: group.visibility == 'PRIVATE'
                        ? Icons.lock_rounded
                        : Icons.public,
                    label: 'Visibility',
                    value: group.visibility == 'PRIVATE' ? 'Private' : 'Public',
                  ),
                  _GroupDetailRow(
                    icon: Icons.calendar_today_rounded,
                    label: 'Created',
                    value: group.createdAt == null
                        ? 'Unknown'
                        : _formatDate(group.createdAt!),
                  ),
                  const SizedBox(height: 6),
                  Text('Members', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  FutureBuilder<List<GroupMember>>(
                    future: membersFuture,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const Padding(
                          padding: EdgeInsets.symmetric(vertical: 16),
                          child: Center(child: CircularProgressIndicator()),
                        );
                      }
                      if (snapshot.hasError) {
                        return Text(
                          'Could not load group members: ${snapshot.error}',
                        );
                      }
                      final members = snapshot.data ?? const <GroupMember>[];
                      if (members.isEmpty) {
                        return Text(
                          'No member data returned from '
                          '/groups/${group.id}/members.',
                        );
                      }
                      return ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 220),
                        child: ListView.builder(
                          shrinkWrap: true,
                          itemCount: members.length,
                          itemBuilder: (context, index) {
                            final member = members[index];
                            return ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: CircleAvatar(
                                child: Text(
                                  member.displayName[0].toUpperCase(),
                                ),
                              ),
                              title: Text(member.displayName),
                              subtitle: member.username == null
                                  ? null
                                  : Text('@${member.username}'),
                              trailing: member.status == null
                                  ? null
                                  : Text(member.status!),
                            );
                          },
                        ),
                      );
                    },
                  ),
                  GroupSettingsActions(
                    group: group,
                    currentUserId: currentUserId,
                    onLeave: () => _leaveFromSettings(context, currentUserId),
                    onDelete: currentUserId == group.creatorId
                        ? () => _deleteFromSettings(context)
                        : null,
                  ),
                ],
              ),
            ),
          ),
        );
          },
        ),
      ),
    );
  }

  Future<void> _leaveFromSettings(
    BuildContext sheetContext,
    String? currentUserId,
  ) async {
    final didLeave = await showGroupLeaveDialog(
      context: sheetContext,
      group: widget.group,
      currentUserId: currentUserId ?? '',
      service: context.read<GroupsService>(),
    );
    if (!didLeave || !mounted) return;
    Navigator.of(sheetContext).pop();
    Navigator.of(context).pop(true);
  }

  Future<void> _deleteFromSettings(BuildContext sheetContext) async {
    final didDelete = await showGroupDeleteDialog(
      context: sheetContext,
      group: widget.group,
      service: context.read<GroupsService>(),
    );
    if (!didDelete || !mounted) return;
    Navigator.of(sheetContext).pop();
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.group.name),
        actions: [
          IconButton(
            tooltip: 'Refresh messages',
            onPressed: _loading ? null : _loadMessages,
            icon: const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            tooltip: 'Group details',
            onPressed: _showGroupDetails,
            icon: const Icon(Icons.info_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(child: _buildMessages()),
          _buildComposer(),
        ],
      ),
    );
  }

  Widget _buildMessages() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_messages.isEmpty) {
      return const Center(
        child: Text('No messages yet. Start the conversation.'),
      );
    }
    return RefreshIndicator(
      onRefresh: _loadMessages,
      child: ListView.builder(
        controller: _scrollController,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        itemCount: _messages.length,
        itemBuilder: (context, index) {
          final message = _messages[index];
          return _MessageBubble(
            message: message,
            isMine:
                _currentUserId != null &&
                _currentUserId!.isNotEmpty &&
                message.author.id == _currentUserId,
            responding:
                message.challengeInvitation?.id == _respondingInvitationId,
            onInvitationResponse: message.challengeInvitation == null
                ? null
                : (response) => _respondToInvitation(
                    message.challengeInvitation!,
                    response,
                  ),
          );
        },
      ),
    );
  }

  Widget _buildComposer() {
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: _messageController,
                maxLength: 4000,
                maxLines: 4,
                minLines: 1,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  hintText: 'Write a message',
                  counterText: '',
                ),
                onSubmitted: (_) => _sendMessage(),
              ),
            ),
            IconButton(
              tooltip: 'Send message',
              onPressed: _sending ? null : _sendMessage,
              icon: _sending
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.send_rounded),
            ),
          ],
        ),
      ),
    );
  }

  String _formatDate(DateTime date) {
    final local = date.toLocal();
    return '${local.month}/${local.day}/${local.year}';
  }
}

class _GroupDetailRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _GroupDetailRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          Icon(icon, size: 20),
          const SizedBox(width: 12),
          Expanded(child: Text(label)),
          Text(value, style: Theme.of(context).textTheme.labelLarge),
        ],
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  final GroupMessage message;
  final bool isMine;
  final bool responding;
  final ValueChanged<String>? onInvitationResponse;

  const _MessageBubble({
    required this.message,
    required this.isMine,
    this.responding = false,
    this.onInvitationResponse,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isLight = Theme.of(context).brightness == Brightness.light;
    final bubbleColor = isMine
        ? (isLight ? Colors.black : colors.primary)
        : colors.surfaceContainerHighest;
    final textColor = isMine
        ? (isLight ? Colors.white : colors.onPrimary)
        : colors.onSurface;
    return Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.78,
        ),
        child: IntrinsicWidth(
          child: Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.fromLTRB(14, 9, 12, 7),
            decoration: BoxDecoration(
              color: bubbleColor,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(18),
                topRight: const Radius.circular(18),
                bottomLeft: Radius.circular(isMine ? 18 : 4),
                bottomRight: Radius.circular(isMine ? 4 : 18),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!isMine)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text(
                      message.author.displayName,
                      style: TextStyle(
                        color: colors.primary,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                Text(
                  message.body,
                  style: TextStyle(color: textColor, fontSize: 15),
                ),
                if (message.challengeInvitation != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: InkWell(
                      onTap: message.challengeInvitation!.challengeSlug.isEmpty
                          ? null
                          : () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => ChallengeDetailScreen(
                                  slug: message
                                      .challengeInvitation!
                                      .challengeSlug,
                                ),
                              ),
                            ),
                      borderRadius: BorderRadius.circular(10),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 3,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.flag_rounded,
                              size: 17,
                              color: textColor,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                message.challengeInvitation!.challengeTitle,
                                style: TextStyle(
                                  color: textColor,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  decoration: TextDecoration.underline,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (message.challengeInvitation != null)
                  _InvitationActions(
                    invitation: message.challengeInvitation!,
                    isMine: isMine,
                    responding: responding,
                    onResponse: onInvitationResponse,
                    textColor: textColor,
                  ),
                if (message.createdAt != null)
                  Align(
                    alignment: Alignment.centerRight,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        _timeLabel(message.createdAt!),
                        style: TextStyle(
                          color: textColor.withValues(alpha: 0.7),
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _timeLabel(DateTime date) {
    final local = date.toLocal();
    final hour = local.hour == 0
        ? 12
        : local.hour > 12
        ? local.hour - 12
        : local.hour;
    final minute = local.minute.toString().padLeft(2, '0');
    return '$hour:$minute ${local.hour >= 12 ? 'PM' : 'AM'}';
  }
}

class _InvitationActions extends StatelessWidget {
  final GroupChallengeInvitationPayload invitation;
  final bool isMine;
  final bool responding;
  final ValueChanged<String>? onResponse;
  final Color textColor;

  const _InvitationActions({
    required this.invitation,
    required this.isMine,
    required this.responding,
    required this.onResponse,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    if (isMine) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: OutlinedButton(
          style: OutlinedButton.styleFrom(
            foregroundColor: Theme.of(context).brightness == Brightness.light
                ? Colors.white
                : Colors.black,
          ),
          onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Rollback will be available soon.')),
          ),
          child: const Text('Rollback'),
        ),
      );
    }
    if (!invitation.isPendingForCurrentUser) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          invitation.myResponse == 'ACCEPTED'
              ? 'You accepted this invitation'
              : invitation.myResponse == 'DECLINED'
              ? 'You declined this invitation'
              : 'Invitation is ${invitation.status.toLowerCase()}',
          style: TextStyle(
            color: textColor.withValues(alpha: 0.8),
            fontSize: 12,
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          OutlinedButton(
            onPressed: responding ? null : () => onResponse?.call('DECLINED'),
            child: const Text('Reject'),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: responding ? null : () => onResponse?.call('ACCEPTED'),
            child: responding
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Accept'),
          ),
        ],
      ),
    );
  }
}
