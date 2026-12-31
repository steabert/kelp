import 'dart:async';
import 'dart:io';

import 'package:dart_mpd/dart_mpd.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kelp/albums_page.dart';
import 'package:kelp/mpd_controller.dart';
import 'package:kelp/mpd_settings.dart';
import 'package:kelp/radio.dart';
import 'package:kelp/radio_page.dart';
import 'package:kelp/queue_page.dart';
import 'package:kelp/settings_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  runApp(const Kelp());
}

class Kelp extends StatefulWidget {
  const Kelp({super.key});

  @override
  State<Kelp> createState() => _KelpState();
}

class _KelpState extends State<Kelp> with SingleTickerProviderStateMixin {
  // Replace with your MPD server's address (or 10.0.2.2 for Android Emulator)
  static const _host = '192.168.1.182';
  static const _port = 6600;

  late final MpdController _mpd;
  late final TabController _tabController = TabController(
    length: 4,
    vsync: this,
  );
  final GlobalKey<AlbumsPageState> _albumsKey = GlobalKey<AlbumsPageState>();
  final GlobalKey<RadioPageState> _radioKey = GlobalKey<RadioPageState>();

  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _mpd = MpdController(
      connectionDetails: MpdConnectionDetails(
        host: _host,
        port: _port,
        timeout: const Duration(seconds: 2),
      ),
    );
    _mpd.refresh();
    // Load the album index and radio stations eagerly at startup, so e.g.
    // a radio stream already in MPD's queue gets its logo on first render.
    _mpd.getAlbums();
    _mpd.getStations();
    _tabController.addListener(_onTabSettled);
    _loadPrefs();
  }

  /// Apply persisted settings (MPD server, custom radio file), if any.
  Future<void> _loadPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final host = prefs.getString('mpd_host');
    final port = prefs.getInt('mpd_port');
    final file = prefs.getString('radio_file');
    if (host != null && host.isNotEmpty && port != null) {
      await _mpd.applyServer(host, port);
    }
    if (file != null && file.isNotEmpty) {
      // The persisted path is our own app-private copy of the playlist. If
      // it's gone (e.g. app data was cleared), fall back to the bundled
      // default instead of showing a load error on the radio page.
      if (await File(file).exists()) {
        await _mpd.setStationsSource(file);
      } else {
        await prefs.remove('radio_file');
      }
    }
  }

  /// Persist new settings, then apply them to the live MPD controller.
  /// Called by the settings page via its onSave callback.
  Future<void> _onSettingsSaved(MpdSettings s) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('mpd_host', s.host);
    await prefs.setInt('mpd_port', s.port);
    await prefs.setString('radio_file', s.stationsFile ?? '');
    // The network-bound apply runs in the background; connection errors are
    // also reflected in _mpd.error (shown on the queue page).
    unawaited(_applySettings(s));
  }

  Future<void> _applySettings(MpdSettings s) async {
    try {
      await _mpd.applyServer(s.host, s.port);
      await _mpd.setStationsSource(s.stationsFile);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to apply settings: $e')));
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _mpd.dispose(); // closes both MPD connections
    super.dispose();
  }

  void _onTabSettled() {
    if (_tabController.indexIsChanging) return;
    switch (_tabController.index) {
      case 1:
        // Show cached albums (only fetches the library if the cache is empty).
        _mpd.getAlbums();
      case 2:
        // Show cached stations (only parses the file if the cache is empty).
        _mpd.getStations();
      default:
        // Leaving a tab with a text field: clear focus app-wide so the
        // keyboard doesn't stay open on the other page.
        FocusManager.instance.primaryFocus?.unfocus();
    }
  }

  void _goTo(int index) {
    _tabController.animateTo(index);
    // Ask for the soft keyboard right away when opening a filter page.
    if (index == 1) _albumsKey.currentState?.focusSearch();
    if (index == 2) _radioKey.currentState?.focusSearch();
  }

  Future<void> _onAlbumSelected(Album album) async {
    setState(() => _busy = true);
    try {
      await _mpd.loadAlbum(album);
      if (!mounted) return;
      // Album songs are now the current queue — switch back to the queue tab.
      _goTo(0);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to load album "${album.name}": $e')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _onStationSelected(RadioStation station) async {
    setState(() => _busy = true);
    try {
      await _mpd.playStation(station);
      if (!mounted) return;
      // The stream is now the current queue — switch to the queue tab.
      _goTo(0);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to play "${station.name}": $e')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'kelp',
      // Follow the system light/dark setting automatically.
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.deepPurple,
          brightness: Brightness.dark,
        ),
      ),
      themeMode: ThemeMode.system,
      home: Scaffold(
        // Top navigation: TabBar in the AppBar; TabBarView below gives
        // left/right swiping between pages for free.
        appBar: AppBar(
          // No title row: collapse the toolbar so only the TabBar's height
          // is used (the AppBar still handles the status-bar inset).
          toolbarHeight: 0,
          bottom: TabBar(
            controller: _tabController,
            onTap: _goTo,
            tabs: const [
              Tab(icon: Icon(Icons.queue_music), text: 'Queue'),
              Tab(icon: Icon(Icons.album), text: 'Albums'),
              Tab(icon: Icon(Icons.radio), text: 'Radio'),
              Tab(icon: Icon(Icons.settings), text: 'Settings'),
            ],
          ),
        ),
        body: Stack(
          children: [
            TabBarView(
              controller: _tabController,
              children: [
                QueuePage(mpd: _mpd),
                AlbumsPage(
                  key: _albumsKey,
                  mpd: _mpd,
                  onAlbumSelected: _onAlbumSelected,
                ),
                RadioPage(
                  key: _radioKey,
                  mpd: _mpd,
                  onStationSelected: _onStationSelected,
                ),
                SettingsPage(
                  initial: MpdSettings(
                    host: _mpd.host,
                    port: _mpd.port,
                    stationsFile: _mpd.stationsFilePath,
                  ),
                  onSave: _onSettingsSaved,
                ),
              ],
            ),
            if (_busy)
              Positioned.fill(
                child: Container(
                  color: Colors.black.withValues(alpha: 0.4),
                  child: const Center(child: CircularProgressIndicator()),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
