import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:taskdam/models/task.dart';
import 'package:taskdam/services/google_calendar_service.dart';

void main() {
  test('Calendar starts disconnected and Supabase sign-out clears its session',
      () {
    final service = GoogleCalendarService();

    expect(service.isConnected, isFalse);
    expect(service.connectedEmail, isNull);

    service.pauseForSupabaseSignOut();

    expect(service.isConnected, isFalse);
    expect(service.connectedEmail, isNull);
  });

  test('disconnect is safe when Calendar is not connected', () async {
    final service = GoogleCalendarService();

    await service.disconnect();

    expect(service.isConnected, isFalse);
    expect(service.connectedEmail, isNull);
  });

  test('sync requires a Calendar session', () {
    final service = GoogleCalendarService();
    final task = TaskItem(
      id: 'task-1',
      day: 'Lunes',
      subject: 'Matemáticas',
      message: 'Repasar',
      color: '#2787A0',
      weekStart: DateTime(2026, 10, 5),
      isExam: false,
      completed: false,
    );

    expect(
      service.syncTask(task, update: false),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          'Conecta Google Calendar primero.',
        ),
      ),
    );
  });

  test('maps Saturday and Sunday tasks to their dates after Monday', () {
    final saturday = TaskItem(
      id: 'task-saturday',
      day: 'Sábado',
      subject: 'Matemáticas',
      message: 'Repasar',
      color: '#2787A0',
      weekStart: DateTime(2026, 10, 12),
      isExam: false,
      completed: false,
    );
    final sunday = TaskItem(
      id: 'task-sunday',
      day: 'Domingo',
      subject: 'Matemáticas',
      message: 'Entregar',
      color: '#2787A0',
      weekStart: DateTime(2026, 10, 12),
      isExam: false,
      completed: false,
    );

    expect(googleCalendarDateForTask(saturday), DateTime.utc(2026, 10, 17));
    expect(googleCalendarDateForTask(sunday), DateTime.utc(2026, 10, 18));
  });

  test('moving a task deletes its old event and creates it on the new date',
      () async {
    final requests = <http.Request>[];
    final service = GoogleCalendarService(
      googleSignIn: _FakeGoogleSignIn(),
      client: MockClient((request) async {
        requests.add(request);
        return http.Response('', request.method == 'DELETE' ? 204 : 200);
      }),
    );
    await service.connect('student@example.com');

    await service.moveTask(
      TaskItem(
        id: 'task-1',
        day: 'Martes',
        subject: 'Matemáticas',
        message: 'Repasar',
        color: '#2787A0',
        weekStart: DateTime(2026, 10, 5),
        isExam: false,
        completed: false,
      ),
    );

    expect(requests.map((request) => request.method), ['DELETE', 'POST']);
    expect(requests.first.url.path, endsWith('/events/7461736b2d31'));
    expect(requests.last.url.path, endsWith('/events'));
    final createdEvent = jsonDecode(requests.last.body) as Map<String, dynamic>;
    expect(createdEvent['start']['date'], '2026-10-06');
    expect(createdEvent['end']['date'], '2026-10-07');
  });
}

class _FakeGoogleSignIn implements GoogleSignIn {
  @override
  Future<GoogleSignInAccount?> signIn() async => _FakeGoogleSignInAccount();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeGoogleSignInAccount implements GoogleSignInAccount {
  @override
  String get email => 'student@example.com';

  @override
  Future<GoogleSignInAuthentication> get authentication async =>
      _FakeGoogleSignInAuthentication();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeGoogleSignInAuthentication implements GoogleSignInAuthentication {
  @override
  String? get accessToken => 'access-token';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
