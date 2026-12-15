import 'package:flutter/material.dart';

import '../models/group.dart';
import '../models/group_member.dart';
import '../services/api_client.dart';
import '../services/groups_service.dart';

Future<bool> showGroupLeaveDialog({
  required BuildContext context,
  required Group group,
  required String currentUserId,
  required GroupsService service,
}) async {
  return await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _GroupLeaveDialog(
          group: group,
          currentUserId: currentUserId,
          service: service,
        ),
      ) ??
      false;
}

Future<bool> showGroupDeleteDialog({
  required BuildContext context,
  required Group group,
  required GroupsService service,
}) async {
  return await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _GroupDeleteDialog(group: group, service: service),
      ) ??
      false;
}

class GroupSettingsActions extends StatelessWidget {
  final Group group;
  final String? currentUserId;
  final VoidCallback onLeave;
  final VoidCallback? onDelete;

  const GroupSettingsActions({
    super.key,
    required this.group,
    required this.currentUserId,
    required this.onLeave,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final isCreator =
        currentUserId?.isNotEmpty == true && group.creatorId == currentUserId;
    return Column(
      children: [
        const Divider(height: 24),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.exit_to_app_rounded),
          title: const Text('Leave group'),
          onTap: onLeave,
        ),
        if (isCreator)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              Icons.delete_outline_rounded,
              color: Theme.of(context).colorScheme.error,
            ),
            title: Text(
              'Delete group',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            onTap: onDelete,
          ),
      ],
    );
  }
}

class _GroupLeaveDialog extends StatefulWidget {
  final Group group;
  final String currentUserId;
  final GroupsService service;

  const _GroupLeaveDialog({
    required this.group,
    required this.currentUserId,
    required this.service,
  });

  @override
  State<_GroupLeaveDialog> createState() => _GroupLeaveDialogState();
}

class _GroupLeaveDialogState extends State<_GroupLeaveDialog> {
  List<GroupMember> _successors = [];
  String? _selectedSuccessorId;
  bool _loadingMembers = false;
  bool _membersLoaded = false;
  bool _submitting = false;
  String? _membersError;
  String? _actionError;

  bool get _isCreator =>
      widget.currentUserId.isNotEmpty &&
      widget.group.creatorId == widget.currentUserId;

  bool get _requiresSuccessor => _isCreator && widget.group.memberCount > 1;

  bool get _isSoloCreator => _isCreator && widget.group.memberCount <= 1;

  bool get _canSubmit =>
      !_submitting &&
      !_loadingMembers &&
      (!_requiresSuccessor ||
          (_membersLoaded &&
              _membersError == null &&
              _selectedSuccessorId != null));

  @override
  void initState() {
    super.initState();
    if (_requiresSuccessor) _loadSuccessors();
  }

  Future<void> _loadSuccessors() async {
    if (_loadingMembers) return;
    setState(() {
      _loadingMembers = true;
      _membersError = null;
      _actionError = null;
    });
    try {
      final members = await widget.service.listMembers(widget.group.id);
      if (!mounted) return;
      final successors = members
          .where(
            (member) =>
                member.status?.toUpperCase() == 'ACTIVE' &&
                member.id.isNotEmpty &&
                member.id != widget.currentUserId,
          )
          .toList();
      setState(() {
        _successors = successors;
        _membersLoaded = true;
        if (successors.isEmpty) {
          _membersError = 'No other active members are available to take over.';
        }
      });
    } on ApiException catch (error) {
      if (mounted) setState(() => _membersError = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _membersError = 'Could not load active group members.');
      }
    } finally {
      if (mounted) setState(() => _loadingMembers = false);
    }
  }

  Future<void> _leave() async {
    if (!_canSubmit) return;
    setState(() {
      _submitting = true;
      _actionError = null;
    });
    try {
      await widget.service.leave(
        widget.group.id,
        newCreatorId: _requiresSuccessor ? _selectedSuccessorId : null,
      );
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (mounted) setState(() => _actionError = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _actionError = 'Could not leave this group right now.');
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = _isSoloCreator
        ? 'Delete group by leaving?'
        : _requiresSuccessor
        ? 'Transfer ownership and leave?'
        : 'Leave group?';
    final message = _isSoloCreator
        ? 'You are the only active member. Leaving will permanently delete '
              '${widget.group.name} and its data. This cannot be undone.'
        : _requiresSuccessor
        ? 'Choose an active member to become the new creator. Ownership '
              'transfer and your departure happen together.'
        : 'You will leave ${widget.group.name} and lose access to its group activity.';

    return AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(message),
            if (_requiresSuccessor) ...[
              const SizedBox(height: 18),
              if (_loadingMembers)
                const Center(child: CircularProgressIndicator())
              else if (_membersError != null) ...[
                Text(
                  _membersError!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: _loadSuccessors,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Retry loading members'),
                ),
              ] else
                DropdownButtonFormField<String>(
                  value: _selectedSuccessorId,
                  decoration: const InputDecoration(
                    labelText: 'New creator',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final member in _successors)
                      DropdownMenuItem(
                        value: member.id,
                        child: Text(member.displayName),
                      ),
                  ],
                  onChanged: _submitting
                      ? null
                      : (value) => setState(() {
                          _selectedSuccessorId = value;
                          _actionError = null;
                        }),
                ),
            ],
            if (_actionError != null) ...[
              const SizedBox(height: 12),
              Text(
                _actionError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _canSubmit ? _leave : null,
          child: _submitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(
                  _isSoloCreator
                      ? 'Delete group'
                      : _requiresSuccessor
                      ? 'Transfer and leave'
                      : 'Leave group',
                ),
        ),
      ],
    );
  }
}

class _GroupDeleteDialog extends StatefulWidget {
  final Group group;
  final GroupsService service;

  const _GroupDeleteDialog({required this.group, required this.service});

  @override
  State<_GroupDeleteDialog> createState() => _GroupDeleteDialogState();
}

class _GroupDeleteDialogState extends State<_GroupDeleteDialog> {
  bool _submitting = false;
  String? _error;

  Future<void> _delete() async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await widget.service.deleteGroup(widget.group.id);
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not delete this group right now.');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Delete group?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Permanently delete ${widget.group.name}, its messages, '
            'memberships, invitations, and group notifications? This cannot '
            'be undone.',
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submitting ? null : _delete,
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
          child: _submitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Delete group'),
        ),
      ],
    );
  }
}