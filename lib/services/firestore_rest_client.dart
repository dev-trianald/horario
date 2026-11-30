import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'app_auth_service.dart';

class FirestoreRestException implements Exception {
  const FirestoreRestException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class FirestoreRestClient {
  FirestoreRestClient({
    required String projectId,
    required AppAuthService auth,
    http.Client? client,
  })  : _projectId = projectId,
        _auth = auth,
        _client = client ?? http.Client();

  final String _projectId;
  final AppAuthService _auth;
  final http.Client _client;
  final Random _random = Random.secure();

  String newDocumentId() {
    const alphabet =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
    return List.generate(20, (_) => alphabet[_random.nextInt(alphabet.length)])
        .join();
  }

  Future<Map<String, dynamic>?> getDocument(String path) async {
    final response = await _client.get(
      _documentUri(path),
      headers: await _headers(),
    );
    if (response.statusCode == 404) return null;
    final decoded = _decodeResponse(response);
    final fields = decoded['fields'];
    if (fields is! Map<String, dynamic>) return <String, dynamic>{};
    return _decodeFields(fields);
  }

  Future<List<FirestoreRestDocument>> queryCollection(
    String collectionPath, {
    String? orderBy,
    bool descending = false,
    String? filterField,
    Object? filterEquals,
  }) async {
    final segments = collectionPath.split('/');
    if (segments.length.isEven) {
      throw ArgumentError.value(collectionPath, 'collectionPath');
    }
    final collectionId = segments.removeLast();
    final parentPath = segments.join('/');
    final structuredQuery = <String, dynamic>{
      'from': [
        {'collectionId': collectionId}
      ],
    };
    if (filterField != null) {
      structuredQuery['where'] = {
        'fieldFilter': {
          'field': {'fieldPath': filterField},
          'op': 'EQUAL',
          'value': _encodeValue(filterEquals),
        },
      };
    }
    if (orderBy != null) {
      structuredQuery['orderBy'] = [
        {
          'field': {'fieldPath': orderBy},
          'direction': descending ? 'DESCENDING' : 'ASCENDING',
        }
      ];
    }
    final collectionUri = Uri.https(
      'firestore.googleapis.com',
      parentPath.isEmpty
          ? 'v1/projects/$_projectId/databases/(default)/documents:runQuery'
          : 'v1/projects/$_projectId/databases/(default)/documents/$parentPath:runQuery',
    );
    final response = await _client.post(
      collectionUri,
      headers: await _headers(),
      body: jsonEncode({'structuredQuery': structuredQuery}),
    );
    if (response.body.isEmpty) return const [];
    final decoded = jsonDecode(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _restError(response.statusCode, decoded);
    }
    if (decoded is! List) {
      throw const FormatException('Respuesta inesperada de Firestore REST.');
    }
    return decoded
        .whereType<Map<String, dynamic>>()
        .where((row) => row['document'] is Map<String, dynamic>)
        .map((row) => _parseDocument(row['document'] as Map<String, dynamic>))
        .toList();
  }

  Future<void> commit(List<FirestoreRestWrite> writes) async {
    if (writes.isEmpty) return;
    final response = await _client.post(
      Uri.https(
        'firestore.googleapis.com',
        'v1/projects/$_projectId/databases/(default)/documents:commit',
      ),
      headers: await _headers(),
      body: jsonEncode({
        'writes': writes.map(_encodeWrite).toList(),
      }),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final decoded = response.body.isEmpty
          ? const <String, dynamic>{}
          : jsonDecode(response.body);
      throw _restError(response.statusCode, decoded);
    }
  }

  Future<Map<String, String>> _headers() async => {
        'Authorization': 'Bearer ${await _auth.getIdToken()}',
        'Content-Type': 'application/json',
      };

  Uri _documentUri(String path) => Uri.https(
        'firestore.googleapis.com',
        'v1/projects/$_projectId/databases/(default)/documents/$path',
      );

  Map<String, dynamic> _decodeResponse(http.Response response) {
    final decoded = jsonDecode(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _restError(response.statusCode, decoded);
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Respuesta inesperada de Firestore REST.');
    }
    return decoded;
  }

  FirestoreRestDocument _parseDocument(Map<String, dynamic> document) {
    final name = document['name'] as String?;
    if (name == null) {
      throw const FormatException('Firestore devolvió un documento sin ruta.');
    }
    final marker = '/documents/';
    final markerIndex = name.indexOf(marker);
    if (markerIndex < 0) {
      throw const FormatException('Firestore devolvió una ruta no válida.');
    }
    final path = name.substring(markerIndex + marker.length);
    final fields = document['fields'];
    return FirestoreRestDocument(
      id: path.split('/').last,
      path: path,
      data: fields is Map<String, dynamic> ? _decodeFields(fields) : {},
    );
  }

  Map<String, dynamic> _decodeFields(Map<String, dynamic> fields) => {
        for (final entry in fields.entries)
          entry.key: _decodeValue(entry.value),
      };

  Object? _decodeValue(Object? encoded) {
    if (encoded is! Map<String, dynamic>) return encoded;
    if (encoded.containsKey('nullValue')) return null;
    if (encoded.containsKey('booleanValue')) return encoded['booleanValue'];
    if (encoded.containsKey('stringValue')) return encoded['stringValue'];
    if (encoded.containsKey('integerValue')) {
      return int.parse(encoded['integerValue'].toString());
    }
    if (encoded.containsKey('doubleValue')) return encoded['doubleValue'];
    if (encoded.containsKey('timestampValue')) {
      return DateTime.parse(encoded['timestampValue'] as String).toLocal();
    }
    if (encoded.containsKey('arrayValue')) {
      final array = encoded['arrayValue'] as Map<String, dynamic>;
      return (array['values'] as List<dynamic>? ?? const [])
          .map(_decodeValue)
          .toList();
    }
    if (encoded.containsKey('mapValue')) {
      final map = encoded['mapValue'] as Map<String, dynamic>;
      final fields = map['fields'];
      return fields is Map<String, dynamic> ? _decodeFields(fields) : {};
    }
    throw FormatException('Tipo de dato Firestore no reconocido: $encoded');
  }

  Map<String, dynamic> _encodeWrite(FirestoreRestWrite write) {
    final documentName =
        'projects/$_projectId/databases/(default)/documents/${write.path}';
    if (write.delete) {
      return {
        'delete': documentName,
        if (write.mustNotExist) 'currentDocument': {'exists': false},
      };
    }
    final fields = _encodeFields({
      for (final entry in write.data!.entries)
        if (!write.serverTimestampFields.contains(entry.key))
          entry.key: entry.value,
    });
    final update = <String, dynamic>{
      'update': {'name': documentName, 'fields': fields},
      if (fields.isNotEmpty)
        'updateMask': {
          'fieldPaths': fields.keys
              .where((field) => !write.serverTimestampFields.contains(field))
              .toList()
        },
      if (write.mustNotExist) 'currentDocument': {'exists': false},
    };
    if (write.serverTimestampFields.isNotEmpty) {
      update['updateTransforms'] = write.serverTimestampFields
          .map((field) => {
                'fieldPath': field,
                'setToServerValue': 'REQUEST_TIME',
              })
          .toList();
    }
    return update;
  }

  Map<String, dynamic> _encodeFields(Map<String, dynamic> fields) => {
        for (final entry in fields.entries)
          entry.key: _encodeValue(entry.value),
      };

  Map<String, dynamic> _encodeValue(Object? value) {
    if (value == null) return {'nullValue': null};
    if (value is bool) return {'booleanValue': value};
    if (value is String) return {'stringValue': value};
    if (value is int) return {'integerValue': value.toString()};
    if (value is double) return {'doubleValue': value};
    if (value is DateTime) {
      return {'timestampValue': value.toUtc().toIso8601String()};
    }
    if (value is List) {
      return {
        'arrayValue': {
          'values': value.map(_encodeValue).toList(),
        }
      };
    }
    if (value is Map<String, dynamic>) {
      return {
        'mapValue': {'fields': _encodeFields(value)}
      };
    }
    throw ArgumentError.value(value, 'value', 'Tipo Firestore no soportado.');
  }

  FirestoreRestException _restError(int statusCode, Object? body) {
    final error =
        body is Map<String, dynamic> && body['error'] is Map<String, dynamic>
            ? body['error'] as Map<String, dynamic>
            : null;
    final message = error?['message']?.toString() ??
        'Firestore REST respondió con HTTP $statusCode.';
    return FirestoreRestException(message, statusCode: statusCode);
  }
}

class FirestoreRestDocument {
  const FirestoreRestDocument({
    required this.id,
    required this.path,
    required this.data,
  });

  final String id;
  final String path;
  final Map<String, dynamic> data;
}

class FirestoreRestWrite {
  const FirestoreRestWrite.set(
    this.path,
    this.data, {
    this.mustNotExist = false,
    this.serverTimestampFields = const {},
  }) : delete = false;

  const FirestoreRestWrite.deletePath(this.path)
      : data = null,
        mustNotExist = false,
        serverTimestampFields = const {},
        delete = true;

  final String path;
  final Map<String, dynamic>? data;
  final bool mustNotExist;
  final Set<String> serverTimestampFields;
  final bool delete;
}
