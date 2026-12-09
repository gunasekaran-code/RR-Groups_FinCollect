import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';

/// Native (Android/iOS/macOS/Windows/Linux): writes the `.xlsx` file to the
/// Downloads directory (falling back to app documents directory) without
/// overwriting existing exports.
Future<String?> saveExcel(String fileName, Uint8List bytes) async {
  Directory? dir;
  try {
    dir = await getDownloadsDirectory();
  } catch (_) {
    dir = null;
  }
  dir ??= await getApplicationDocumentsDirectory();

  var file = File('${dir.path}${Platform.pathSeparator}$fileName.xlsx');
  for (var n = 1; await file.exists(); n++) {
    file = File('${dir.path}${Platform.pathSeparator}$fileName ($n).xlsx');
  }
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}
