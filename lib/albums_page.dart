import 'package:material_ui/material_ui.dart';
import 'package:kelp/mpd_controller.dart';

/// Lists all albums known to MPD. The search field is pinned to the bottom
/// so it is easy to reach one-handed. Tapping an album loads its songs into
/// the current queue (handled by [onAlbumSelected]).
class AlbumsPage extends StatefulWidget {
  const AlbumsPage({
    super.key,
    required this.mpd,
    required this.onAlbumSelected,
  });

  final MpdController mpd;
  final void Function(Album album) onAlbumSelected;

  @override
  State<AlbumsPage> createState() => AlbumsPageState();
}

class AlbumsPageState extends State<AlbumsPage> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  String _query = '';

  /// Focus the filter field (e.g. right after switching to this tab),
  /// which makes the soft keyboard pop up.
  void focusSearch() => _searchFocus.requestFocus();

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // No Scaffold/AppBar: the outer Scaffold in main.dart owns the shared
    // chrome (top navigation bar) and the status-bar inset.
    return Stack(
      children: [
        ListenableBuilder(
        listenable: widget.mpd,
        builder: (context, _) {
          final q = _query.trim().toLowerCase();
          final albums = q.isEmpty
              ? widget.mpd.albums
              : widget.mpd.albums
                    .where((a) {
                      final artist = a.albumArtist.isEmpty
                          ? 'various'
                          : a.albumArtist.toLowerCase();
                      return a.name.toLowerCase().contains(q) ||
                          artist.contains(q);
                    })
                    .toList();
          return Column(
            children: [
              Expanded(child: _buildList(albums)),
              const Divider(height: 1),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: TextField(
                    controller: _searchController,
                    focusNode: _searchFocus,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: 'Filter albums…',
                      prefixIcon: const Icon(Icons.search),
                      // Clear button only while there is text. clear() fires
                      // onChanged(''), which updates _query via setState.
                      suffixIcon: _searchController.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear),
                              tooltip: 'Clear filter',
                              onPressed: _searchController.clear,
                            )
                          : null,
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (value) => setState(() => _query = value),
                  ),
                ),
              ),
            ],
          );
        },
        ),
        // Floating refresh button, top right (same placement as on the queue page).
        Positioned(
          top: 8,
          right: 8,
          child: IconButton(
            tooltip: 'Reload album library',
            style: IconButton.styleFrom(
              backgroundColor: Theme.of(
                context,
              ).colorScheme.surface.withValues(alpha: 0.7),
            ),
            icon: const Icon(Icons.refresh),
            onPressed: () => widget.mpd.loadAlbums(),
          ),
        ),
      ],
    );
  }

  static String _formatDuration(Duration d) {
    final s = d.inSeconds;
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final rem = s % 60;
    final mm = h > 0 ? m.toString().padLeft(2, '0') : '$m';
    final ss = rem.toString().padLeft(2, '0');
    return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
  }

  Widget _buildList(List<Album> albums) {
    final mpd = widget.mpd;
    if (mpd.albumsLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (mpd.albumsError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            mpd.albumsError!,
            style: const TextStyle(color: Colors.red),
          ),
        ),
      );
    }
    if (albums.isEmpty) {
      return Center(
        child: Text(_query.isEmpty ? 'No albums found' : 'No matching albums'),
      );
    }
    return ListView.builder(
      itemCount: albums.length,
      // Start the list from the bottom, growing upward towards the top,
      // so results sit right above the search field.
      reverse: true,
      itemBuilder: (context, index) {
        final album = albums[index];
        return ListTile(
          // No icons on the left; total album time on the right.
          // "Various" is only a display fallback for a missing album artist.
          title: Text(album.name),
          subtitle: Text(
            album.albumArtist.isEmpty ? 'Various' : album.albumArtist,
          ),
          trailing: Text(_formatDuration(album.totalDuration)),
          onTap: () => widget.onAlbumSelected(album),
        );
      },
    );
  }
}
