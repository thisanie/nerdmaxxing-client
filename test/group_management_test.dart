import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nerdmaxxing_client/models/group.dart';
import 'package:nerdmaxxing_client/services/api_client.dart';
import 'package:nerdmaxxing_client/services/groups_service.dart';
import 'package:nerdmaxxing_client/services/token_storage.dart';
import 'package:nerdmaxxing_client/widgets/group_management_dialogs.dart';

void main() {
  test('non-creator leave sends DELETE without a request body', () async {
    final api = _FakeApiClient();

    await GroupsService(api).leave('group 1');

    expect(api.deleteRequests.single.path, '/groups/group%201/leave');
    expect(api.deleteRequests.single.data, isNull);
  });

  test('creator leave sends the selected successor in the request body', () async {
    final api = _FakeApiClient();

    await GroupsService(api).leave('group-1', newCreatorId: 'member-2');

    expect(api.deleteRequests.single.path, '/groups/group-1/leave');
    expect(api.deleteRequests.single.data, {'new_creator_id': 'member-2'});
  });

  test('explicit group deletion uses DELETE on the group endpoint', () async {
    final api = _FakeApiClient();

    await GroupsService(api).deleteGroup('group-1');

    expect(api.deleteRequests.single.path, '/groups/group-1');
    expect(api.deleteRequests.single.data, isNull);
  });

  testWidgets('non-creator confirms leaving without loading members', (
    tester,
  ) async {
    final api = _FakeApiClient();
    final service = GroupsService(api);
    await tester.pumpWidget(_leaveHarness(
      group: _group(memberCount: 2),
      currentUserId: 'member-2',
      service: service,
    ));

    await tester.tap(find.text('Open leave'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Leave group'));
    await tester.pumpAndSettle();

    expect(api.getRequests, isEmpty);
    expect(api.deleteRequests.single.path, '/groups/group-1/leave');
    expect(api.deleteRequests.single.data, isNull);
    expect(find.text('Leave group?'), findsNothing);
  });

  testWidgets('solo creator is warned leaving permanently deletes group data', (
    tester,
  ) async {
    final api = _FakeApiClient();
    final service = GroupsService(api);
    await tester.pumpWidget(_leaveHarness(
      group: _group(memberCount: 1),
      currentUserId: 'creator-1',
      service: service,
    ));

    await tester.tap(find.text('Open leave'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('permanently delete The Curious Crew and its data'),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Delete group'));
    await tester.pumpAndSettle();

    expect(api.getRequests, isEmpty);
    expect(api.deleteRequests.single.path, '/groups/group-1/leave');
    expect(api.deleteRequests.single.data, isNull);
  });

  testWidgets('creator must select another active member to transfer and leave', (
    tester,
  ) async {
    final api = _FakeApiClient()
      ..membersResponse = [
        {
          'id': 'membership-creator-1',
          'user_id': 'creator-1',
          'username': 'creator',
          'status': 'ACTIVE',
        },
        {
          'id': 'membership-2',
          'user_id': 'member-2',
          'username': 'successor',
          'membership_status': 'ACTIVE',
        },
        {
          'id': 'membership-3',
          'user_id': 'pending-3',
          'username': 'pending',
          'status': 'PENDING',
        },
      ];
    final service = GroupsService(api);
    await tester.pumpWidget(_leaveHarness(
      group: _group(memberCount: 3),
      currentUserId: 'creator-1',
      service: service,
    ));

    await tester.tap(find.text('Open leave'));
    await tester.pumpAndSettle();

    expect(api.getRequests, ['/groups/group-1/members']);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Transfer and leave'),
          )
          .onPressed,
      isNull,
    );

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
  expect(find.text('successor'), findsOneWidget);
  expect(find.text('creator'), findsNothing);
  expect(find.text('pending'), findsNothing);
    await tester.tap(find.text('successor').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Transfer and leave'));
    await tester.pumpAndSettle();

    expect(api.deleteRequests.single.path, '/groups/group-1/leave');
    expect(api.deleteRequests.single.data, {'new_creator_id': 'member-2'});
  });

  testWidgets('only creator sees explicit delete and must confirm it', (
    tester,
  ) async {
    final api = _FakeApiClient();
    final service = GroupsService(api);

    await tester.pumpWidget(_settingsHarness(
      currentUserId: 'member-2',
      service: service,
    ));
    expect(find.text('Delete group'), findsNothing);

    await tester.pumpWidget(_settingsHarness(
      currentUserId: 'creator-1',
      service: service,
    ));
    expect(find.text('Delete group'), findsOneWidget);
    await tester.tap(find.text('Delete group'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Permanently delete The Curious Crew'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Delete group'));
    await tester.pumpAndSettle();

    expect(api.deleteRequests.single.path, '/groups/group-1');
    expect(api.deleteRequests.single.data, isNull);
  });

  testWidgets('leave dialog stays open and shows API error on failure', (
    tester,
  ) async {
    final api = _FakeApiClient()
      ..deleteFailure = ApiException(500, 'leave failed');
    await tester.pumpWidget(_leaveHarness(
      group: _group(memberCount: 2),
      currentUserId: 'member-2',
      service: GroupsService(api),
    ));

    await tester.tap(find.text('Open leave'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Leave group'));
    await tester.pumpAndSettle();

    expect(find.text('Leave group?'), findsOneWidget);
    expect(find.text('leave failed'), findsOneWidget);
  });
}

Widget _leaveHarness({
  required Group group,
  required String currentUserId,
  required GroupsService service,
}) {
  return MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => showGroupLeaveDialog(
            context: context,
            group: group,
            currentUserId: currentUserId,
            service: service,
          ),
          child: const Text('Open leave'),
        ),
      ),
    ),
  );
}

Widget _settingsHarness({
  required String currentUserId,
  required GroupsService service,
}) {
  final group = _group(memberCount: 2);
  return MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: GroupSettingsActions(
          group: group,
          currentUserId: currentUserId,
          onLeave: () {},
          onDelete: () => showGroupDeleteDialog(
            context: context,
            group: group,
            service: service,
          ),
        ),
      ),
    ),
  );
}

Group _group({required int memberCount}) => Group(
  id: 'group-1',
  name: 'The Curious Crew',
  visibility: 'PUBLIC',
  creatorId: 'creator-1',
  memberCount: memberCount,
);

class _DeleteRequest {
  final String path;
  final Object? data;

  const _DeleteRequest(this.path, this.data);
}

class _FakeApiClient extends ApiClient {
  _FakeApiClient() : super(tokenStorage: TokenStorage());

  final List<_DeleteRequest> deleteRequests = [];
  final List<String> getRequests = [];
  dynamic membersResponse = const [];
  ApiException? deleteFailure;

  @override
  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? query,
    bool skipAuth = false,
  }) async {
    getRequests.add(path);
    return membersResponse;
  }

  @override
  Future<dynamic> delete(
    String path, {
    Object? data,
    bool skipAuth = false,
  }) async {
    deleteRequests.add(_DeleteRequest(path, data));
    if (deleteFailure case final error?) throw error;
  }
}