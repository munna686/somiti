import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Writes [bytes] to a temporary file and opens the share sheet.
Future<void> saveFile(String name, List<int> bytes, String mimeType, {String? subject}) async {
  final dir = await getTemporaryDirectory();
  final file = await File('${dir.path}/$name').writeAsBytes(bytes, flush: true);
  await Share.shareXFiles([XFile(file.path, mimeType: mimeType)], subject: subject);
}
