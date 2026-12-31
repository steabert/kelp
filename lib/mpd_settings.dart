/// Plain settings edited by the settings page and applied by the app.
/// Only the MPD server lives here; the radio stations source is not a
/// setting — it is the app-private stations file itself (see
/// stations_file.dart), so there is nothing to pass around or persist.
class MpdSettings {
  const MpdSettings({required this.host, required this.port});

  final String host;
  final int port;
}
