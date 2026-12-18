import 'package:flutter_test/flutter_test.dart';
import 'package:nerdmaxxing_client/services/api_client.dart';
import 'package:nerdmaxxing_client/services/challenges_service.dart';
import 'package:nerdmaxxing_client/services/token_storage.dart';

void main() {
  test('Chess.com diagnostic uses the unauthenticated check endpoint only', () async {
    final api = _FakeApiClient({
      'username': 'Thisanie',
      'profile_location': 'user-123',
      'rapid_rating': 1250,
      'rating_meets_1000': true,
    });
    final service = ChallengesService(api);

    final result = await service.checkChessComProfile(' Thisanie ');

    expect(api.path, '/integrations/chess_com/check');
    expect(api.body, {'username': 'Thisanie'});
    expect(api.skipAuth, isTrue);
    expect(result.username, 'Thisanie');
    expect(result.profileLocation, 'user-123');
    expect(result.rapidRating, 1250);
    expect(result.ratingMeets1000, isTrue);
  });

  test('posts configured input to provider URL with participation substituted', () async {
    final api = _FakeApiClient(true);
    final service = ChallengesService(api);

    final result = await service.verifyProvider(
      verifyUrl: '/evidence/participation/{participant_id}/chess',
      participantId: 'participation-1',
      input: {'chess_com_user_id': 'player_handle'},
    );

    expect(result, isTrue);
    expect(api.path, '/evidence/participation/participation-1/chess');
    expect(api.body, {'chess_com_user_id': 'player_handle'});
  });

  test('removes the API base path when present in the configured URL', () async {
    final api = _FakeApiClient(true);
    final service = ChallengesService(api);
    final basePath = Uri.parse(ApiClient.baseUrl).path.replaceFirst(
      RegExp(r'/+$'),
      '',
    );

    await service.verifyProvider(
      verifyUrl: '$basePath/evidence/participation/{participant_id}/chess_com/verify',
      participantId: 'participation-1',
      input: {'chess_com_user_id': 'player_handle'},
    );

    expect(
      api.path,
      '/evidence/participation/participation-1/chess_com/verify',
    );
  });

  test('preserves a false verification result', () async {
    final service = ChallengesService(_FakeApiClient(false));

    expect(
      await service.verifyProvider(
        verifyUrl: '/verify/{participant_id}',
        participantId: 'participation-1',
        input: {'chess_com_user_id': 'player_handle'},
      ),
      isFalse,
    );
  });

  test('does not convert API errors into failed verification results', () async {
    final error = ApiException(400, 'Chess.com account was not found.');
    final service = ChallengesService(_FakeApiClient(error));

    await expectLater(
      service.verifyProvider(
        verifyUrl: '/verify/{participant_id}',
        participantId: 'participation-1',
        input: {'chess_com_user_id': 'player_handle'},
      ),
      throwsA(same(error)),
    );
  });

  test('requires a raw JSON boolean response', () async {
    final service = ChallengesService(_FakeApiClient({'verified': true}));

    await expectLater(
      service.verifyProvider(
        verifyUrl: '/verify/{participant_id}',
        participantId: 'participation-1',
        input: {'chess_com_user_id': 'player_handle'},
      ),
      throwsA(isA<ApiException>()),
    );
  });

  test('rejects verification URLs without the participant placeholder', () async {
    final api = _FakeApiClient(true);
    final service = ChallengesService(api);

    await expectLater(
      service.verifyProvider(
        verifyUrl: '/verify',
        participantId: 'participation-1',
        input: {'chess_com_user_id': 'player_handle'},
      ),
      throwsA(isA<ApiException>()),
    );
    expect(api.path, isNull);
  });
}

class _FakeApiClient extends ApiClient {
  _FakeApiClient(this.response) : super(tokenStorage: TokenStorage());

  final Object response;
  String? path;
  Object? body;
  bool? skipAuth;

  @override
  Future<dynamic> post(
    String path, {
    Object? data,
    Map<String, dynamic>? query,
    bool skipAuth = false,
  }) async {
    this.path = path;
    body = data;
    this.skipAuth = skipAuth;
    if (response is Exception) throw response;
    return response;
  }
}
