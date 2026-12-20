import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

class ExportFilesHelper {
  static Future<Directory?> getDownloadsDir() async {
    if (Platform.isLinux) {
      return await getDownloadsDirectory();
    } else if (Platform.isAndroid) {
      final dir = Directory('/storage/emulated/0/Download');
      if (await dir.exists()) {
        return dir;
      }
      return await getExternalStorageDirectory();
    }
    return await getDownloadsDirectory();
  }

  /// Завантажує вміст із [sourceUrl] (джерело) та зберігає під ім'ям [targetFileName].
  static Future<File> exportFromUrl({
    required String sourceUrl,
    required String targetFileName,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final response = await http
        .get(Uri.parse(sourceUrl), headers: headers)
        .timeout(timeout);

    if (response.statusCode != 200) {
      throw Exception("Статус сервера: ${response.statusCode}");
    }

    final body = response.body;
    if (body.trim().isEmpty || body.trim() == 'null') {
      throw EmptyExportSourceException("Джерело повернуло порожні дані або null");
    }

    return exportStringContent(
      content: body,
      targetFileName: targetFileName,
    );
  }

  /// Зберігає вже готовий рядковий [content] під ім'ям [targetFileName].
  static Future<File> exportStringContent({
    required String content,
    required String targetFileName,
  }) async {
    final dir = await getDownloadsDir();
    if (dir == null) {
      throw Exception("Не вдалося визначити папку Downloads");
    }

    final file = File('${dir.path}/$targetFileName');
    return await file.writeAsString(content);
  }

  /// Зберігає сирі байти [bytes] (наприклад, ZIP-архів) під ім'ям [targetFileName].
  static Future<File> exportBytesContent({
    required Uint8List bytes,
    required String targetFileName,
  }) async {
    final dir = await getDownloadsDir();
    if (dir == null) {
      throw Exception("Не вдалося визначити папку Downloads");
    }

    final file = File('${dir.path}/$targetFileName');
    return await file.writeAsBytes(bytes, flush: true);
  }
}

class EmptyExportSourceException implements Exception {
  final String message;
  EmptyExportSourceException(this.message);

  @override
  String toString() => message;
}