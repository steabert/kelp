/// Plain settings state edited by the settings page and applied by the app.
class MpdSettings {
  const MpdSettings({
    required this.host,
    required this.port,
    this.stationsFile,
  });

  final String host;
  final int port;
  final String? stationsFile; // custom .m3u8 path; null = bundled asset
}
