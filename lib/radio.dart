/// A radio station parsed from an .m3u8 (extended M3U) playlist.
class RadioStation {
  const RadioStation({required this.name, required this.url, this.logoUrl});

  final String name;
  final String url;
  final String? logoUrl;
}

/// Parses extended M3U content: each station is an `#EXTINF:-1,<name>` line,
/// optionally preceded by `#EXTLOGO:<url>`, followed by a bare URL line.
/// Other directives and the `#EXTM3U` header are ignored. Entries whose URL
/// ends in `.pls` are skipped (MPD cannot stream playlist files directly).
/// A UTF-8 BOM is tolerated, and a bare URL without a preceding `#EXTINF`
/// is kept with the URL itself as the display name, so real-world playlists
/// that omit names still show up instead of silently parsing to nothing.
List<RadioStation> parseM3u8(String content) {
  final stations = <RadioStation>[];
  String? pendingLogo;
  String? pendingName;
  // Strip a UTF-8 BOM so the first directive is recognized.
  final text = content.startsWith('\uFEFF') ? content.substring(1) : content;
  for (final rawLine in text.split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;
    if (line.startsWith('#EXTLOGO:')) {
      pendingLogo = line.substring('#EXTLOGO:'.length).trim();
    } else if (line.startsWith('#EXTINF:')) {
      final comma = line.indexOf(',');
      pendingName = comma >= 0 ? line.substring(comma + 1).trim() : '';
    } else if (line.startsWith('#')) {
      // header or other directive
    } else {
      final url = line;
      if (!url.endsWith('.pls')) {
        final name =
            (pendingName != null && pendingName.isNotEmpty) ? pendingName : url;
        stations.add(RadioStation(name: name, url: url, logoUrl: pendingLogo));
      }
      pendingLogo = null;
      pendingName = null;
    }
  }
  return stations;
}
