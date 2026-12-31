import 'package:dart_mpd/dart_mpd.dart';

/// Test a connection to [host]:[port] using a throwaway [MpdClient];
/// returns server info, throws on error.
Future<String> testMpdConnection(String host, int port) async {
  final c = MpdClient(
    connectionDetails: MpdConnectionDetails(
      host: host,
      port: port,
      timeout: const Duration(seconds: 3),
    ),
  );
  try {
    final stats = await c.stats();
    return 'Connected.\n'
        'Songs: ${stats.songs}, artists: ${stats.artists}, '
        'albums: ${stats.albums}\n'
        'Uptime: ${stats.uptime}, db playtime: ${stats.dbPlaytime}';
  } finally {
    c.connection.close();
  }
}
