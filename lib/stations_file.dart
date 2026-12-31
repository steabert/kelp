import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';

/// File name of the app-private copy of the user's custom stations playlist.
const String customStationsFileName = 'custom-stations.m3u8';

/// Imports a user-picked playlist: copies its content into the app's private
/// documents directory and returns that stable internal path.
///
/// The path returned by the system file picker is not guaranteed to stay
/// readable on Android (SAF / scoped storage may hand out a content URI or a
/// path without read permission), so the app keeps its own copy and only
/// ever refers to this internal path — in the UI, in SharedPreferences, and
/// when loading stations.
Future<String> importStationsFile(PlatformFile file) async {
  // readAsBytes() goes through the picker's own access path (on Android the
  // content resolver), so it works even when file.path is null or unreadable.
  final bytes = await file.readAsBytes();
  final dir = await getApplicationDocumentsDirectory();
  final target = File('${dir.path}/$customStationsFileName');
  await target.writeAsBytes(bytes, flush: true);
  return target.path;
}
