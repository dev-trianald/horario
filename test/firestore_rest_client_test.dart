import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:taskdam/services/app_auth_service.dart';
import 'package:taskdam/services/firestore_rest_client.dart';

void main() {
  test('decodes Firestore fields and attaches the Firebase ID token', () async {
    late http.Request request;
    final client = FirestoreRestClient(
      projectId: 'test-project',
      auth: _FakeAuth(),
      client: MockClient((incoming) async {
        request = incoming;
        return http.Response(
          jsonEncode({
            'name':
                'projects/test-project/databases/(default)/documents/users/u1/tasks/t1',
            'fields': {
              'completed': {'booleanValue': true},
              'created_at': {'timestampValue': '2026-01-02T03:04:05Z'},
              'details': {
                'mapValue': {
                  'fields': {
                    'tags': {
                      'arrayValue': {
                        'values': [
                          {'stringValue': 'study'},
                          {'stringValue': 'exam'},
                        ],
                      },
                    },
                  },
                },
              },
            },
          }),
          200,
        );
      }),
    );

    final document = await client.getDocument('users/u1/tasks/t1');

    expect(request.headers['authorization'], 'Bearer firebase-id-token');
    expect(document, {
      'completed': true,
      'created_at': DateTime.parse('2026-01-02T03:04:05Z').toLocal(),
      'details': {
        'tags': ['study', 'exam'],
      },
    });
  });

  test('queries a subcollection with an equality filter', () async {
    late http.Request request;
    final client = FirestoreRestClient(
      projectId: 'test-project',
      auth: _FakeAuth(),
      client: MockClient((incoming) async {
        request = incoming;
        return http.Response(
          jsonEncode([
            {
              'document': {
                'name':
                    'projects/test-project/databases/(default)/documents/users/u1/tasks/t1',
                'fields': {
                  'schedule_id': {'stringValue': 'class-1'},
                },
              },
            },
          ]),
          200,
        );
      }),
    );

    final documents = await client.queryCollection(
      'users/u1/tasks',
      filterField: 'schedule_id',
      filterEquals: 'class-1',
    );

    final query = jsonDecode(request.body) as Map<String, dynamic>;
    expect(request.url.path, endsWith('/documents/users/u1:runQuery'));
    expect(
      query['structuredQuery']['where']['fieldFilter']['value'],
      {'stringValue': 'class-1'},
    );
    expect(documents.single.id, 't1');
  });

  test('commits server timestamps without sending a client timestamp value',
      () async {
    late Map<String, dynamic> body;
    final client = FirestoreRestClient(
      projectId: 'test-project',
      auth: _FakeAuth(),
      client: MockClient((request) async {
        body = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response('{}', 200);
      }),
    );

    await client.commit([
      FirestoreRestWrite.set(
        'users/u1/tasks/task-1',
        {'subject': 'IP2', 'created_at': DateTime(2026)},
        mustNotExist: true,
        serverTimestampFields: const {'created_at'},
      ),
    ]);

    final write = (body['writes'] as List).single as Map<String, dynamic>;
    expect(write['currentDocument'], {'exists': false});
    expect(write['update']['fields'], {
      'subject': {'stringValue': 'IP2'},
    });
    expect(write['updateTransforms'], [
      {
        'fieldPath': 'created_at',
        'setToServerValue': 'REQUEST_TIME',
      },
    ]);
  });

  test('preserves Firestore authorization errors', () async {
    final client = FirestoreRestClient(
      projectId: 'test-project',
      auth: _FakeAuth(),
      client: MockClient((_) async => http.Response(
            jsonEncode({
              'error': {'message': 'Missing or insufficient permissions.'},
            }),
            403,
          )),
    );

    await expectLater(
      client.getDocument('users/u1/tasks/t1'),
      throwsA(
        isA<FirestoreRestException>()
            .having((error) => error.statusCode, 'statusCode', 403)
            .having(
              (error) => error.message,
              'message',
              'Missing or insufficient permissions.',
            ),
      ),
    );
  });
}

class _FakeAuth implements AppAuthService {
  @override
  AppUser? get currentUser => const AppUser(uid: 'u1', email: 'u@example.com');

  @override
  Stream<AppUser?> authStateChanges() => Stream.value(currentUser);

  @override
  Future<GoogleIdentityTokens> authorizeGoogleCalendar() =>
      throw UnimplementedError();

  @override
  Future<AppUser> createUserWithEmailAndPassword(
          String email, String password) =>
      throw UnimplementedError();

  @override
  Future<String> getIdToken() async => 'firebase-id-token';

  @override
  Future<AppUser> signInWithEmailAndPassword(String email, String password) =>
      throw UnimplementedError();

  @override
  Future<AppUser> signInWithGoogle() => throw UnimplementedError();

  @override
  Future<void> signOut() => throw UnimplementedError();
}
