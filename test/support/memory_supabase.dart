import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class MemorySupabase {
  final Map<String, List<Map<String, dynamic>>> _tables = {};
  final Map<String, String> _accessTokensByRefreshToken = {};
  int _nextId = 0;
  bool isOffline = false;

  Future<SupabaseClient> clientFor({
    String? uid,
    String? email,
    String? displayName,
  }) async {
    final client = SupabaseClient(
      'http://localhost:54321',
      'test-publishable-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        if (isOffline) {
          throw http.ClientException('Network unavailable');
        }
        final response = await _handle(request);
        return http.Response.bytes(
          response.bodyBytes,
          response.statusCode,
          headers: response.headers,
          request: request,
        );
      }),
    );
    if (uid != null) {
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final token = _jwt({
        'sub': uid,
        'email': email,
        'exp': now + 3600,
        'iat': now,
        'aud': 'authenticated',
        'role': 'authenticated',
        'app_metadata': {
          'provider': 'email',
          'providers': ['email'],
        },
        'user_metadata': {
          if (displayName != null) 'full_name': displayName,
        },
      });
      final refreshToken = 'refresh-$uid';
      _accessTokensByRefreshToken[refreshToken] = token;
      await client.auth.setSession(refreshToken);
    }
    return client;
  }

  List<Map<String, dynamic>> rows(
    String table, {
    Map<String, Object?> where = const {},
  }) =>
      _table(table)
          .where((row) =>
              where.entries.every((entry) => row[entry.key] == entry.value))
          .map(Map<String, dynamic>.from)
          .toList();

  Map<String, dynamic>? row(
    String table, {
    required String id,
  }) {
    for (final record in _table(table)) {
      if (record['id'] == id) return Map<String, dynamic>.from(record);
    }
    return null;
  }

  void seed(String table, Map<String, dynamic> row) {
    _table(table).add(Map<String, dynamic>.from(row));
  }

  void update(
    String table, {
    required String id,
    required Map<String, dynamic> values,
  }) {
    final row = _table(table).firstWhere((record) => record['id'] == id);
    row.addAll(values);
  }

  void remove(
    String table, {
    required Map<String, Object?> where,
  }) {
    _table(table).removeWhere(
        (row) => where.entries.every((entry) => row[entry.key] == entry.value));
  }

  List<Map<String, dynamic>> _table(String table) =>
      _tables.putIfAbsent(table, () => []);

  Future<http.Response> _handle(http.Request request) async {
    final path = request.url.path;
    if (path == '/auth/v1/token' && request.method == 'POST') {
      final refreshToken =
          (jsonDecode(request.body) as Map<String, dynamic>)['refresh_token'];
      final token = _accessTokensByRefreshToken[refreshToken];
      if (token == null) {
        return _json({'message': 'Invalid refresh token'}, 400);
      }
      return _json({
        'access_token': token,
        'token_type': 'bearer',
        'expires_in': 3600,
        'refresh_token': refreshToken,
        'user': _userFromJwt(token),
      });
    }
    if (path == '/auth/v1/user') {
      final token =
          request.headers['authorization']?.replaceFirst('Bearer ', '');
      if (token == null) return _json({'message': 'Missing token'}, 401);
      return _json(_userFromJwt(token));
    }
    if (path == '/auth/v1/logout') return http.Response('', 204);
    if (path.startsWith('/rest/v1/rpc/')) return _rpc(request);

    final pathParts = path.split('/');
    if (pathParts.length < 4 ||
        pathParts[1] != 'rest' ||
        pathParts[2] != 'v1') {
      return _json({'message': 'Not found: $path'}, 404);
    }
    final table = pathParts[3];
    switch (request.method) {
      case 'GET':
        return _json(_filteredRows(table, request.url));
      case 'POST':
        return _insert(request, table);
      case 'PATCH':
        return _update(request, table);
      case 'DELETE':
        _table(table).removeWhere((row) => _matches(row, request.url));
        return _json([]);
      default:
        return _json({'message': 'Unsupported method'}, 405);
    }
  }

  Future<http.Response> _rpc(http.Request request) async {
    final name = request.url.pathSegments.last;
    final params = jsonDecode(request.body) as Map<String, dynamic>;
    if (name == 'create_class') {
      final code = params['p_access_code'];
      if (_table('classes').any((row) => row['access_code'] == code)) {
        return _json({
          'code': '23505',
          'message': 'duplicate key',
          'details': '',
          'hint': '',
        }, 409);
      }
      final id = 'class-${++_nextId}';
      final now = DateTime.now().toUtc().toIso8601String();
      _table('classes').add({
        'id': id,
        'name': params['p_name'],
        'access_code': code,
        'owner_id': _currentUserId(request),
        'has_schedule': params['p_has_schedule'],
        'subjects': params['p_subjects'],
        'cells': params['p_cells'],
        'times': params['p_times'],
        'created_at': now,
      });
      _table('class_members').add({
        'class_id': id,
        'user_id': _currentUserId(request),
        'access_code': code,
        'display_name': _currentUserName(request),
        'schedule': null,
        'created_at': now,
      });
      return _json(id);
    }
    if (name == 'join_class_by_code') {
      final code = (params['p_access_code'] as String).toUpperCase();
      final matchingClasses =
          _table('classes').where((row) => row['access_code'] == code);
      final classItem = matchingClasses.isEmpty ? null : matchingClasses.first;
      if (classItem == null) {
        return _json({
          'code': 'P0001',
          'message': 'No se ha encontrado ninguna clase con ese código.',
          'details': '',
          'hint': '',
        }, 400);
      }
      final userId = _currentUserId(request);
      final alreadyMember = _table('class_members').any((row) =>
          row['class_id'] == classItem['id'] && row['user_id'] == userId);
      if (!alreadyMember) {
        _table('class_members').add({
          'class_id': classItem['id'],
          'user_id': userId,
          'access_code': code,
          'display_name': params['p_display_name'],
          'schedule': null,
          'created_at': DateTime.now().toUtc().toIso8601String(),
        });
      }
      return _json(classItem['id']);
    }
    return _json({'message': 'Unknown RPC: $name'}, 404);
  }

  http.Response _insert(http.Request request, String table) {
    final body = jsonDecode(request.body);
    final values = body is List
        ? body.cast<Map<String, dynamic>>()
        : [Map<String, dynamic>.from(body as Map)];
    final inserted = <Map<String, dynamic>>[];
    for (final value in values) {
      final row = Map<String, dynamic>.from(value);
      row.putIfAbsent('id', () => 'row-${++_nextId}');
      row.putIfAbsent(
          'created_at', () => DateTime.now().toUtc().toIso8601String());
      _table(table).add(row);
      inserted.add(row);
    }
    final responseBody =
        request.headers['accept']?.contains('application/vnd.pgrst.object') ==
                true
            ? inserted.single
            : inserted;
    return _json(responseBody);
  }

  http.Response _update(http.Request request, String table) {
    final patch = jsonDecode(request.body) as Map<String, dynamic>;
    for (final row
        in _table(table).where((row) => _matches(row, request.url))) {
      row.addAll(patch);
    }
    return _json([]);
  }

  List<Map<String, dynamic>> _filteredRows(String table, Uri uri) {
    final rows = _table(table).where((row) => _matches(row, uri)).toList();
    final order = uri.queryParameters['order'];
    if (order != null) {
      final bits = order.split('.');
      final field = bits.first;
      final descending = bits.length > 1 && bits[1] == 'desc';
      rows.sort((a, b) {
        final comparison = '${a[field] ?? ''}'.compareTo('${b[field] ?? ''}');
        return descending ? -comparison : comparison;
      });
    }
    return rows.map(Map<String, dynamic>.from).toList();
  }

  bool _matches(Map<String, dynamic> row, Uri uri) {
    for (final entry in uri.queryParameters.entries) {
      if (entry.key == 'select' ||
          entry.key == 'order' ||
          entry.key == 'limit' ||
          entry.key == 'offset') {
        continue;
      }
      final filter = entry.value;
      if (filter.startsWith('eq.')) {
        if ('${row[entry.key]}' != filter.substring(3)) return false;
      } else if (filter.startsWith('in.(')) {
        final values = filter
            .substring(4, filter.length - 1)
            .split(',')
            .map((value) => value.startsWith('"') && value.endsWith('"')
                ? value.substring(1, value.length - 1)
                : value)
            .toList();
        if (!values.contains('${row[entry.key]}')) return false;
      }
    }
    return true;
  }

  String _currentUserId(http.Request request) {
    final token = request.headers['authorization']?.replaceFirst('Bearer ', '');
    if (token == null) throw StateError('Expected auth token in request.');
    return _decodeJwt(token)['sub'] as String;
  }

  Map<String, dynamic> _userFromJwt(String token) {
    final claims = _decodeJwt(token);
    final now = DateTime.now().toUtc().toIso8601String();
    return {
      'id': claims['sub'],
      'aud': claims['aud'],
      'role': claims['role'],
      'email': claims['email'],
      'app_metadata': claims['app_metadata'],
      'user_metadata': claims['user_metadata'],
      'created_at': now,
      'updated_at': now,
      'identities': [],
    };
  }

  String _currentUserName(http.Request request) {
    final token = request.headers['authorization']?.replaceFirst('Bearer ', '');
    if (token == null) throw StateError('Expected auth token in request.');
    final claims = _decodeJwt(token);
    final metadata = claims['user_metadata'] as Map<String, dynamic>?;
    final name = metadata?['full_name'] as String?;
    if (name != null && name.trim().isNotEmpty) return name.trim();
    final email = claims['email'] as String?;
    if (email != null && email.contains('@')) return email.split('@').first;
    return 'Usuario';
  }

  Map<String, dynamic> _decodeJwt(String token) {
    final parts = token.split('.');
    return jsonDecode(
            utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))))
        as Map<String, dynamic>;
  }

  String _jwt(Map<String, dynamic> claims) {
    String encode(Object value) =>
        base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
    return '${encode({'alg': 'none', 'typ': 'JWT'})}.${encode(claims)}.';
  }

  http.Response _json(Object? body, [int statusCode = 200]) => http.Response(
        body == null ? '' : jsonEncode(body),
        statusCode,
        headers: {'content-type': 'application/json'},
      );
}
