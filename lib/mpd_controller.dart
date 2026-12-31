import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dart_mpd/dart_mpd.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:kelp/radio.dart';

/// One album: its name, albumartist (empty if none — "Various" is only a
/// display fallback), its songs, and the total duration computed once when
/// the album is built.
class Album {
  Album({
    required this.name,
    required this.albumArtist,
    required List<MpdSong> songs,
  }) : songs = List.unmodifiable(songs),
       totalDuration = songs.fold(
         Duration.zero,
         (sum, s) => sum + (s.duration ?? Duration.zero),
       );

  final String name;
  final String albumArtist;
  final List<MpdSong> songs;
  final Duration totalDuration;
}

/// Shared state + MPD commands for the whole app.
///
/// Both the queue page and the albums page listen to this controller, so
/// loading an album from the albums page is immediately visible on the queue
/// page when we switch back to it.
class MpdController extends ChangeNotifier {
  MpdController({required MpdConnectionDetails connectionDetails}) {
    _connectionDetails = connectionDetails;
    _createClients();
    // Local ticker: advances the displayed elapsed time between MPD events
    // (no network traffic).
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) => _tick());
    unawaited(_eventLoop());
  }

  late MpdConnectionDetails _connectionDetails;

  /// Main connection: all commands go through here.
  late MpdClient client;

  /// Second connection dedicated to the MPD `idle` event loop, so a pending
  /// idle never blocks commands on [client].
  late MpdClient _eventsClient;

  int _eventGen = 0; // invalidates the old idle loop on reconnect
  Timer? _ticker;
  bool _disposed = false;

  String get host => _connectionDetails.host;
  int get port => _connectionDetails.port;

  void _createClients() {
    client = MpdClient(connectionDetails: _connectionDetails);
    _eventsClient = MpdClient(connectionDetails: _connectionDetails);
  }

  /// Apply a new MPD server: reconnect both connections and refresh state.
  Future<void> applyServer(String host, int port) async {
    _connectionDetails = MpdConnectionDetails(
      host: host,
      port: port,
      timeout: _connectionDetails.timeout,
    );
    client.connection.close();
    _eventsClient.connection.close();
    _eventGen++; // stop the old idle loop
    _createClients();
    unawaited(_eventLoop());
    await refresh();
  }

  // Queue state
  List<MpdSong> playlist = const [];
  int? currentSongPos;
  bool isLoading = false;
  String? error;

  // Playback state (for the progress bar and play/pause button).
  // [elapsed] is synced from MPD on events and advanced locally by the ticker.
  MpdState? playState;
  double elapsed = 0;
  double duration = 0;
  double _elapsedBase = 0;
  DateTime? _elapsedBaseAt;

  // Album browser state: the cached song library and an index of it,
  // keyed by (album, albumartist) for O(1) grouping/lookup. Same-name albums
  // with different albumartists are distinct keys.
  List<MpdSong> library = const [];
  Map<(String, String), Album> albumsByKey = const {};
  List<Album> albums = const []; // albumsByKey.values, sorted by name
  bool albumsLoading = false;
  String? albumsError;

  // Cover art of the currently playing song. Either [coverArt] (bytes, from
  // MPD) or [coverArtUrl] (a remote image, e.g. a radio station logo).
  Uint8List? coverArt;
  String? coverArtUrl;
  String? coverArtFor; // song file the current cover belongs to
  bool coverLoading = false;

  // Radio stations (parsed from the bundled .m3u8 or a custom file;
  // cached like the albums)
  List<RadioStation> stations = const [];
  bool stationsLoading = false;
  String? stationsError;
  String? stationsFilePath; // custom .m3u8 path; null = bundled asset
  int _stationsGen = 0; // invalidates in-flight loads on source change

  /// Switch the station source (custom .m3u8 path, or null for the bundled
  /// default) and re-parse.
  Future<void> setStationsSource(String? path) async {
    stationsFilePath = (path != null && path.isNotEmpty) ? path : null;
    _stationsGen++; // discard any in-flight load from the previous source
    stations = const [];
    await loadStations();
  }

  /// Fetch the current queue and the position of the playing song.
  Future<void> refresh() async {
    // Only show the spinner when there is no list yet — otherwise keep the
    // current list (and its scroll position) visible while refreshing.
    isLoading = playlist.isEmpty;
    error = null;
    notifyListeners();
    try {
      final status = await client.status();
      final songs = await client.playlistinfo();
      _applyStatus(status);
      playlist = songs;
      isLoading = false;
    } catch (e) {
      error = 'MPD Error: $e';
      isLoading = false;
    }
    unawaited(_updateCoverArt());
    notifyListeners();
  }

  /// Fetch the whole song library once (match-all filter: every song has a
  /// file) and build the album index from it. Songs are parsed per song by
  /// dart_mpd, so album/albumartist come along reliably — no grouped `list`.
  /// Returns the cached albums, fetching the library first only if the
  /// cache is empty. Called when the albums tab is shown.
  Future<void> getAlbums() async {
    if (albumsByKey.isNotEmpty) return;
    await loadAlbums();
  }

  /// Always re-fetches the song library and rebuilds the album index.
  /// For explicit refreshes, not for tab visits.
  Future<void> loadAlbums() async {
    albumsLoading = true;
    albumsError = null;
    notifyListeners();
    try {
      library = await client.find('(file != "")');

      final songsByKey = <(String, String), List<MpdSong>>{};
      for (final song in library) {
        final albumName = _firstTagValue(song.album);
        if (albumName == null) continue; // not part of any album
        // Fall back to the track's artist when albumartist is missing.
        final albumArtist =
            _firstTagValue(song.albumArtist) ?? _firstTagValue(song.artist) ?? '';
        final key = (albumName, albumArtist);
        songsByKey.putIfAbsent(key, () => []).add(song);
      }

      albumsByKey = {
        for (final e in songsByKey.entries)
          e.key: Album(
            name: e.key.$1,
            albumArtist: e.key.$2,
            songs: e.value,
          ),
      };
      albums = albumsByKey.values.toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      albumsLoading = false;
    } catch (e) {
      albumsError = 'MPD Error: $e';
      albumsLoading = false;
    }
    notifyListeners();
  }

  /// Returns the cached stations, loading them first only if empty.
  Future<void> getStations() async {
    if (stations.isNotEmpty) return;
    await loadStations();
  }

  /// (Re)loads the radio stations from the custom file if one is set,
  /// otherwise from the bundled default .m3u8 asset.
  Future<void> loadStations() async {
    final gen = _stationsGen;
    stationsLoading = true;
    stationsError = null;
    notifyListeners();
    try {
      final String content;
      final path = stationsFilePath;
      if (path != null) {
        content = await File(path).readAsString();
      } else {
        content = await rootBundle.loadString(
          'assets/default-radio-stations.m3u8',
        );
      }
      if (gen != _stationsGen) return; // superseded by a newer source
      stations = parseM3u8(content);
      stationsLoading = false;
    } catch (e) {
      if (gen != _stationsGen) return; // superseded by a newer source
      stationsError = 'Failed to load radio stations: $e';
      stationsLoading = false;
    }
    notifyListeners();
  }

  /// Play a radio stream: replace the queue with just this stream.
  Future<void> playStation(RadioStation station) async {
    await client.clear();
    await client.add(station.url);
    await client.play(0);
    await refresh();
  }

  static String? _firstTagValue(List<String>? values) {
    if (values == null) return null;
    for (final v in values) {
      if (v.trim().isNotEmpty) return v;
    }
    return null;
  }

  /// Clear the current queue.
  Future<void> clearQueue() async {
    await client.clear();
    await refresh();
  }

  /// Start playing the song at [pos] in the current queue.
  Future<void> playAt(int pos) async {
    try {
      await client.play(pos);
      currentSongPos = pos;
      error = null;
      unawaited(_updateCoverArt());
    } catch (e) {
      error = 'MPD Error: $e';
    }
    notifyListeners();
  }

  /// Apply an MPD status: playback state + the elapsed-time base point.
  void _applyStatus(MpdStatus status) {
    currentSongPos = status.song;
    playState = status.state;
    duration = status.duration ?? 0;
    elapsed = status.elapsed ?? 0;
    _elapsedBase = elapsed;
    _elapsedBaseAt = DateTime.now();
  }

  /// Local-only tick: advance the displayed elapsed while playing.
  void _tick() {
    final at = _elapsedBaseAt; // local copy so it can be promoted
    if (playState == MpdState.play && at != null) {
      elapsed =
          _elapsedBase + DateTime.now().difference(at).inMilliseconds / 1000;
      notifyListeners();
    }
  }

  /// MPD `idle` event loop on the dedicated second connection.
  Future<void> _eventLoop() async {
    final gen = ++_eventGen;
    const subsystems = {
      MpdSubsystem.player,
      MpdSubsystem.playlist,
      MpdSubsystem.database,
      MpdSubsystem.mixer,
      MpdSubsystem.options,
    };
    while (!_disposed && gen == _eventGen) {
      try {
        final changed = await _eventsClient.idle(subsystems);
        if (_disposed) return;
        if (changed.contains(MpdSubsystem.playlist)) {
          unawaited(refresh());
        }
        if (changed.contains(MpdSubsystem.player) ||
            changed.contains(MpdSubsystem.mixer) ||
            changed.contains(MpdSubsystem.options)) {
          unawaited(pollStatus());
        }
        if (changed.contains(MpdSubsystem.database)) {
          unawaited(loadAlbums());
        }
      } catch (_) {
        // Connection hiccup: back off and retry the idle loop.
        await Future.delayed(const Duration(seconds: 2));
      }
    }
  }

  /// Light-weight status fetch on state events (no playlist fetch).
  Future<void> pollStatus() async {
    try {
      final status = await client.status();
      _applyStatus(status);
      unawaited(_updateCoverArt());
    } catch (_) {
      // ignore transient errors
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _ticker?.cancel();
    client.connection.close();
    _eventsClient.connection.close();
    super.dispose();
  }

  /// Toggle play/pause (MPD's `pause` without argument toggles). If nothing
  /// is selected, pressing play starts the first song in the queue.
  Future<void> togglePlayPause() async {
    try {
      if (playState != MpdState.play &&
          currentSongPos == null &&
          playlist.isNotEmpty) {
        await client.play(0);
      } else {
        await client.pause(); // no argument toggles
      }
      await pollStatus();
    } catch (e) {
      error = 'MPD Error: $e';
      notifyListeners();
    }
  }

  Future<void> next() async {
    try {
      await client.next();
      await refresh();
    } catch (e) {
      error = 'MPD Error: $e';
      notifyListeners();
    }
  }

  Future<void> previous() async {
    try {
      await client.previous();
      await refresh();
    } catch (e) {
      error = 'MPD Error: $e';
      notifyListeners();
    }
  }

  /// Seek the current song to [seconds].
  Future<void> seekTo(double seconds) async {
    final pos = currentSongPos;
    if (pos == null) return;
    try {
      await client.seek(pos, seconds);
      await pollStatus();
    } catch (e) {
      error = 'MPD Error: $e';
      notifyListeners();
    }
  }

  /// Replace the current queue with all songs of [album]. Uses the cached
  /// song list (added by file URI), so it's exact regardless of whether the
  /// artist tag came from albumartist or the artist fallback.
  Future<void> loadAlbum(Album album) async {
    await client.clear();
    for (final song in album.songs) {
      await client.add(song.file);
    }
    await refresh();
  }

  /// Load the cover art for the currently playing song, or — when nothing
  /// is playing — for the first song in the queue (cached per song file).
  Future<void> _updateCoverArt() async {
    final pos = currentSongPos;
    MpdSong? song;
    if (pos != null) {
      for (final s in playlist) {
        if (s.pos == pos) {
          song = s;
          break;
        }
      }
    }
    // No current song: fall back to the first in the queue for the cover.
    song ??= playlist.isNotEmpty ? playlist.first : null;
    final key = song?.file;
    if (key == null) {
      coverArt = null;
      coverArtUrl = null;
      coverArtFor = null;
      coverLoading = false;
      notifyListeners();
      return;
    }
    if (coverArtFor == key) return; // already showing this song's cover
    coverArtFor = key;
    coverArt = null;
    coverArtUrl = null;
    coverLoading = true;
    notifyListeners();
    coverArt = await _fetchLocalCoverArt(key);
    if (coverArt == null) {
      // No album art: if this queue entry is a radio stream, use its logo.
      coverArtUrl = _stationLogoFor(key);
    }
    coverLoading = false;
    notifyListeners();
  }

  /// Cover art from MPD for song file [uri]: embedded picture first
  /// (`readpicture`), then a `cover.*` file in the same directory
  /// (`albumart`). Returns null if the song has no art.
  Future<Uint8List?> _fetchLocalCoverArt(String uri) async {
    for (final embedded in [true, false]) {
      final bytes = await _readImageChunks(uri, embedded: embedded);
      if (bytes != null && bytes.isNotEmpty) return bytes;
    }
    return null;
  }

  /// If [uri] is a known radio stream URL, returns that station's logo URL.
  String? _stationLogoFor(String uri) {
    for (final station in stations) {
      if (station.url == uri) return station.logoUrl;
    }
    return null;
  }

  /// Read a (possibly chunked) image command to completion.
  Future<Uint8List?> _readImageChunks(String uri, {required bool embedded}) async {
    try {
      final first = embedded
          ? await client.readpicture(uri, 0)
          : await client.albumart(uri, 0);
      if (first == null || first.bytes.isEmpty) return null;
      final builder = BytesBuilder();
      var chunk = first; // non-nullable: checked above
      var offset = 0;
      var iterations = 0;
      while (iterations++ < 10000) {
        builder.add(chunk.bytes);
        offset += chunk.binary ?? chunk.bytes.length;
        if (chunk.bytes.isEmpty || (chunk.size != null && offset >= chunk.size!)) {
          break;
        }
        final MpdImage? next = embedded
            ? await client.readpicture(uri, offset)
            : await client.albumart(uri, offset);
        if (next == null || next.bytes.isEmpty) break;
        chunk = next;
      }
      return builder.toBytes();
    } catch (_) {
      // e.g. MPD answers ACK when there is no albumart file
      return null;
    }
  }
}
