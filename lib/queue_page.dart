import 'package:dart_mpd/dart_mpd.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kelp/live_progress_bar.dart';
import 'package:kelp/mpd_controller.dart';

/// The current MPD queue: cover art of the playing song on top, the queue in
/// the middle, and playback controls (progress bar, play/pause, skip) at the
/// bottom. Tapping a song plays it.
class QueuePage extends StatefulWidget {
  const QueuePage({super.key, required this.mpd});

  final MpdController mpd;

  @override
  State<QueuePage> createState() => _QueuePageState();
}

class _QueuePageState extends State<QueuePage> {
  double? _dragValue; // non-null while the slider is being dragged
  final ScrollController _scrollController = ScrollController();
  int? _lastSongPos;

  MpdController get mpd => widget.mpd;

  @override
  void initState() {
    super.initState();
    // Keep the playing song visible when it changes (tap, next/prev, auto).
    // (Progress/elapsed updates now come from MPD idle events + a local
    // ticker in the controller, not from polling here.)
    mpd.addListener(_onMpdChanged);
  }

  @override
  void dispose() {
    mpd.removeListener(_onMpdChanged);
    _scrollController.dispose();
    super.dispose();
  }

  void _onMpdChanged() {
    final pos = mpd.currentSongPos;
    if (pos != null && pos != _lastSongPos) {
      _lastSongPos = pos;
      _scrollToSong(pos);
    }
  }

  /// Scroll so the song at queue position [pos] is visible — but only if it
  /// isn't already fully visible (behaviour a).
  void _scrollToSong(int pos) {
    if (!_scrollController.hasClients || mpd.playlist.isEmpty) return;
    final position = _scrollController.position;
    // Rows are uniform (maxLines: 1 + prototypeItem), so the average row
    // height derived from the estimated content extent is exact.
    final itemHeight =
        (position.maxScrollExtent + position.viewportDimension) /
        mpd.playlist.length;
    final top = pos * itemHeight;
    final bottom = top + itemHeight;
    if (top >= position.pixels &&
        bottom <= position.pixels + position.viewportDimension) {
      return; // already fully visible
    }
    final target = (top + itemHeight / 2 - position.viewportDimension / 2)
        .clamp(position.minScrollExtent, position.maxScrollExtent);
    _scrollController.animateTo(
      target.toDouble(),
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    // No Scaffold/AppBar: the outer Scaffold in main.dart owns the shared
    // chrome (top navigation bar) and the status-bar inset.
    return ListenableBuilder(
      listenable: mpd,
      builder: (context, _) => _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    return Stack(
      children: [
        Column(
          children: [
            // Flexible so the cover shrinks (breaking the square) when the
            // keyboard leaves too little vertical space, instead of overflowing.
            Flexible(child: _buildCoverArt(context)),
            const Divider(height: 1),
            Expanded(child: _buildQueue(context)),
            const Divider(height: 1),
            _buildControls(),
          ],
        ),
        // Refresh stays available, but out of the way so it can't offset
        // the centered controls.
        Positioned(
          top: 8,
          right: 8,
          child: IconButton(
            tooltip: 'Clear queue',
            style: IconButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.surface
                  .withValues(alpha: 0.7),
            ),
            icon: const Icon(Icons.clear_all),
            onPressed: mpd.clearQueue,
          ),
        ),
      ],
    );
  }

  /// Square cover art of the currently playing song, full width.
  Widget _buildCoverArt(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1,
      child: Container(
        width: double.infinity,
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: mpd.coverLoading
            ? const Center(child: CircularProgressIndicator())
            : mpd.coverArtUrl != null
            ? Image.network(
                mpd.coverArtUrl!,
                fit: BoxFit.cover,
                width: double.infinity,
                height: double.infinity,
                errorBuilder: (_, _, _) => _coverPlaceholder(),
              )
            : mpd.coverArt != null
            ? Image.memory(
                mpd.coverArt!,
                fit: BoxFit.cover,
                width: double.infinity,
                height: double.infinity,
                errorBuilder: (_, _, _) => _coverPlaceholder(),
              )
            : _coverPlaceholder(),
      ),
    );
  }

  Widget _coverPlaceholder() {
    return const Center(child: Icon(Icons.album, size: 64));
  }

  /// Playback controls at the bottom: current song name (when playing),
  /// progress slider + skip/play/pause.
  Widget _buildControls() {
    final playing = mpd.playState == MpdState.play;
    final duration = mpd.duration;
    // Live only when a song is actually selected and has no known duration
    // (a radio stream). With nothing selected, duration is also 0 — show the
    // regular slider then.
    final isLive = mpd.currentSongPos != null && duration <= 0;
    final max = isLive ? 1.0 : duration;
    // For live streams the elapsed just counts up (unclamped).
    final elapsed = isLive
        ? mpd.elapsed
        : mpd.elapsed.clamp(0.0, max).toDouble();

    // Title of the current song, if one is selected/playing.
    MpdSong? current;
    final pos = mpd.currentSongPos;
    if (pos != null) {
      for (final s in mpd.playlist) {
        if (s.pos == pos) {
          current = s;
          break;
        }
      }
    }
    // Title only when MPD reports a current song.
    final currentTitle = current != null
        ? current.title?.join(', ') ?? current.file.split('/').last
        : null;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(32, 16, 32, 0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Current song name above the progress bar, only when playing.
            if (currentTitle != null)
              Text(
                currentTitle,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            // Flanking layout: elapsed on the left, progress control in the
            // middle, total on the right. For songs the elapsed label follows
            // the drag position while the slider is being dragged; for live
            // streams there is no slider, just the counting-up elapsed and a
            // LIVE badge.
            Row(
              children: [
                Text(
                  _formatDuration(isLive ? elapsed : (_dragValue ?? elapsed)),
                ),
                Expanded(
                  child: isLive
                      ? LiveProgressBar(playing: playing)
                      : Slider(
                          value: _dragValue ?? elapsed,
                          max: max,
                          onChanged: (v) => setState(() => _dragValue = v),
                          onChangeEnd: (v) {
                            mpd.seekTo(v);
                            setState(() => _dragValue = null);
                          },
                        ),
                ),
                if (isLive)
                  _liveBadge(context)
                else
                  Text(_formatDuration(duration)),
              ],
            ),
            // Three equal-width thirds: the play/pause button sits exactly
            // in the horizontal center of the controls.
            Row(
              children: [
                Expanded(
                  child: Center(
                    child: IconButton(
                      icon: const Icon(Icons.skip_previous),
                      onPressed: mpd.previous,
                    ),
                  ),
                ),
                Expanded(
                  child: Center(
                    child: IconButton(
                      iconSize: 40,
                      icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                      onPressed: mpd.togglePlayPause,
                    ),
                  ),
                ),
                Expanded(
                  child: Center(
                    child: IconButton(
                      icon: const Icon(Icons.skip_next),
                      onPressed: mpd.next,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Red "LIVE" badge shown instead of the total duration for live streams.
  Widget _liveBadge(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: cs.error,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        'LIVE',
        style: TextStyle(
          color: cs.onError,
          fontWeight: FontWeight.bold,
          fontSize: 12,
        ),
      ),
    );
  }

  static String _formatDuration(double seconds) {
    final s = seconds.round();
    final m = s ~/ 60;
    final rem = s % 60;
    return '$m:${rem.toString().padLeft(2, '0')}';
  }

  Widget _buildQueue(BuildContext context) {
    // While refreshing, keep the existing list on screen (only show the
    // spinner / error when there is nothing to show yet).
    if (mpd.isLoading && mpd.playlist.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (mpd.error != null && mpd.playlist.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(mpd.error!, style: const TextStyle(color: Colors.red)),
        ),
      );
    }
    if (mpd.playlist.isEmpty) {
      return const Center(child: Text('Queue is empty'));
    }

    // Own Material: clips the tiles' ink decorations (tileColor) to the
    // list's bounds so the playing-row highlight can't bleed behind the
    // control panel or into the system navigation strip.
    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: ListView.builder(
        controller: _scrollController,
        // Two-line prototype matching our rows; combined with maxLines: 1 on
        // the row texts this keeps every row the same height.
        prototypeItem: const ListTile(title: Text(''), subtitle: Text('')),
        itemCount: mpd.playlist.length,
        itemBuilder: (context, index) {
          final song = mpd.playlist[index];
          final isPlaying = song.pos != null && song.pos == mpd.currentSongPos;

          // dart_mpd returns tag fields like title and artist as List<String>?
          final title = song.title?.join(', ') ?? song.file.split('/').last;
          // Empty string when there is no artist: keeps the two-line row
          // height, just leaves the subtitle blank.
          final artist = song.artist?.join(', ') ?? '';

          final durationText = song.duration != null
              ? _formatDuration(song.duration!.inSeconds.toDouble())
              : null;
          final cs = Theme.of(context).colorScheme;
          final track = song.track?.join(', ');
          return ListTile(
            // Track number on the left (no icon); the playing track is
            // highlighted as a whole row using the theme's selection colors.
            leading: track != null && track.isNotEmpty
                ? Text("$track.", textAlign: TextAlign.right)
                : null,
            tileColor: isPlaying ? cs.secondaryContainer : null,
            title: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: isPlaying
                  ? TextStyle(
                      fontWeight: FontWeight.bold,
                      color: cs.onSecondaryContainer,
                    )
                  : null,
            ),
            subtitle: Text(
              artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: durationText != null ? Text(durationText) : null,
            onTap: () async {
              if (song.pos == null) return;
              try {
                await mpd.playAt(song.pos!);
              } catch (e) {
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Failed to play track: $e')),
                );
              }
            },
          );
        },
      ),
    );
  }
}
