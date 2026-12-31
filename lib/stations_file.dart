import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';

/// File name of the single internal stations playlist that the app always
/// reads. Its first line is a marker comment recording where the content
/// came from.
const String internalStationsFileName = 'stations.m3u8';

/// Bundled default playlist asset.
const String defaultStationsAsset = 'assets/default-radio-stations.m3u8';

/// Marker comment written as the first line of the internal stations file,
/// e.g. `#KELP-SOURCE:custom`. The m3u8 parser ignores unknown `#` lines, so
/// the marker never shows up as a station.
const String sourceMarkerPrefix = '#KELP-SOURCE:';

/// Marker values for [stationsFileSource].
const String sourceCustom = 'custom'; // imported from a user-picked file
const String sourceDefault = 'default'; // bundled playlist

Future<File> _internalStationsFile() async {
  final dir = await getApplicationDocumentsDirectory();
  return File('${dir.path}/$internalStationsFileName');
}

/// Path of the internal stations file (whether or not it exists yet).
Future<String> internalStationsPath() async => (await _internalStationsFile()).path;

Future<void> _writeInternalStations(String content, String source) async {
  final file = await _internalStationsFile();
  await file.writeAsString(
    '$sourceMarkerPrefix$source\n$content',
    flush: true,
  );
}

/// Imports a user-picked playlist: its content becomes the internal stations
/// file, marked as custom. Reading the picked document via [PlatformFile]
/// works on Android even when its path is not readable via dart:io.
Future<void> importStationsFile(PlatformFile file) async {
  // readAsBytes() goes through the picker's own access path (on Android the
  // content resolver), so it works even when file.path is null/unreadable.
  final content = utf8.decode(await file.readAsBytes());
  await _writeInternalStations(content, sourceCustom);
}

/// Restores the bundled default playlist as the content of the internal
/// stations file, marked as default.
Future<void> restoreDefaultStations() async {
  final content = await rootBundle.loadString(defaultStationsAsset);
  await _writeInternalStations(content, sourceDefault);
}

/// Seeds the internal stations file with the bundled default on first
/// launch; afterwards the file always exists and is always what the app
/// reads.
Future<void> ensureStationsFile() async {
  final file = await _internalStationsFile();
  if (!await file.exists()) {
    await restoreDefaultStations();
  }
}

/// Reads the origin marker from the internal stations file: [sourceCustom],
/// [sourceDefault], or null if the file is missing or the marker is
/// unrecognized.
Future<String?> stationsFileSource() async {
  final file = await _internalStationsFile();
  if (!await file.exists()) return null;
  final firstLine = (await file.readAsString()).split('\n').first.trim();
  if (!firstLine.startsWith(sourceMarkerPrefix)) return null;
  return firstLine.substring(sourceMarkerPrefix.length).trim();
}
