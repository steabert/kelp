import 'package:flutter_test/flutter_test.dart';
import 'package:kelp/radio.dart';

void main() {
  test('parseM3u8 parses logo, name and url; skips .pls and header', () {
    const sample = '''
#EXTM3U
#EXTLOGO:https://example.com/logo.png
#EXTINF:-1,Test Radio
https://example.com/stream.mp3
#EXTINF:-1,No Logo
https://example.com/stream2
#EXTLOGO:https://example.com/x.png
#EXTINF:-1,Pls Station
http://example.com/listen.pls
''';
    final stations = parseM3u8(sample);
    expect(stations, hasLength(2)); // the .pls entry is skipped
    expect(stations[0].name, 'Test Radio');
    expect(stations[0].url, 'https://example.com/stream.mp3');
    expect(stations[0].logoUrl, 'https://example.com/logo.png');
    expect(stations[1].name, 'No Logo');
    expect(stations[1].logoUrl, isNull);
  });
}
