import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';

Future<String?> saveInvoicePdfToDevice(Uint8List bytes, String fileName) async {
  try {
    final publicDownload = Directory('/storage/emulated/0/Download');
    if (await publicDownload.exists()) {
      final targetFile = File('${publicDownload.path}/$fileName');
      await targetFile.writeAsBytes(bytes, flush: true);
      return targetFile.path;
    }
  } catch (_) {}

  try {
    final dir = await getExternalStorageDirectory() ?? await getApplicationDocumentsDirectory();
    final targetFile = File('${dir.path}/$fileName');
    await targetFile.writeAsBytes(bytes, flush: true);
    return targetFile.path;
  } catch (_) {
    return null;
  }
}
