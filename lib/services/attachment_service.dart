import 'package:file_picker/file_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/task.dart';

class AttachmentService {
  AttachmentService(this._auth, this._storage);

  static const int maxPdfBytes = 10 * 1024 * 1024;

  final FirebaseAuth _auth;
  final FirebaseStorage _storage;

  String get _userId {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('Inicia sesión para adjuntar archivos.');
    }
    return user.uid;
  }

  Future<PlatformFile?> pickPdf() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
    );
    if (file == null) return null;
    if (file.extension?.toLowerCase() != 'pdf') {
      throw ArgumentError('Solo puedes adjuntar archivos PDF.');
    }
    final size = await file.length();
    if (size == null) {
      throw StateError('No se pudo determinar el tamaño del PDF.');
    }
    if (size > maxPdfBytes) {
      throw ArgumentError('El PDF no puede superar los 10 MB.');
    }
    try {
      await file.readAsBytes();
    } catch (_) {
      throw StateError('No se pudieron leer los datos del PDF.');
    }
    return file;
  }

  Future<AttachmentItem> uploadPdf(PlatformFile file) async {
    if (file.extension?.toLowerCase() != 'pdf') {
      throw ArgumentError('Solo puedes adjuntar archivos PDF.');
    }
    final size = await file.length();
    if (size == null) {
      throw StateError('No se pudo determinar el tamaño del PDF.');
    }
    if (size > maxPdfBytes) {
      throw ArgumentError('El PDF no puede superar los 10 MB.');
    }
    final bytes = await file.readAsBytes();

    final id =
        '${DateTime.now().microsecondsSinceEpoch}_${file.name.hashCode.abs()}';
    final storagePath = 'users/$_userId/attachments/$id.pdf';
    final reference = _storage.ref(storagePath);
    await reference.putData(
      bytes,
      SettableMetadata(
        contentType: 'application/pdf',
        customMetadata: const {'scope': 'private'},
      ),
    );

    return AttachmentItem(
      id: id,
      name: file.name,
      storagePath: storagePath,
      sizeBytes: size,
      mimeType: 'application/pdf',
    );
  }

  Future<void> deleteAttachment(AttachmentItem attachment) async {
    await _storage.ref(attachment.storagePath).delete();
  }

  Future<void> openAttachment(AttachmentItem attachment) async {
    final url = await _storage.ref(attachment.storagePath).getDownloadURL();
    final launched = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
    if (!launched) {
      throw StateError('No se pudo abrir el PDF.');
    }
  }
}
