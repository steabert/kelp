import 'package:material_ui/material_ui.dart';
import 'package:kelp/mpd_controller.dart';
import 'package:kelp/radio.dart';

/// List of radio stations parsed from the .m3u8 playlist, with a filter
/// field pinned to the bottom (same as the albums page). Tapping a station
/// plays its stream (handled by [onStationSelected]).
class RadioPage extends StatefulWidget {
  const RadioPage({
    super.key,
    required this.mpd,
    required this.onStationSelected,
  });

  final MpdController mpd;
  final void Function(RadioStation station) onStationSelected;

  @override
  State<RadioPage> createState() => RadioPageState();
}

class RadioPageState extends State<RadioPage> {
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
    return ListenableBuilder(
      listenable: widget.mpd,
      builder: (context, _) {
        final q = _query.trim().toLowerCase();
        final stations = q.isEmpty
            ? widget.mpd.stations
            : widget.mpd.stations
                  .where(
                    (s) =>
                        s.name.toLowerCase().contains(q) ||
                        s.url.toLowerCase().contains(q),
                  )
                  .toList();
        return Column(
          children: [
            Expanded(child: _buildList(stations)),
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
                    hintText: 'Filter stations…',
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
    );
  }

  Widget _buildList(List<RadioStation> stations) {
    final mpd = widget.mpd;
    if (mpd.stationsLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (mpd.stationsError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                mpd.stationsError!,
                style: const TextStyle(color: Colors.red),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              const Text(
                'Re-pick the stations file in Settings.',
                style: TextStyle(fontSize: 12),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }
    if (stations.isEmpty) {
      return Center(
        child: Text(
          _query.isEmpty
              ? 'No stations in the current playlist file'
              : 'No matching stations',
        ),
      );
    }
    return ListView.builder(
      reverse: true,
      itemCount: stations.length,
      itemBuilder: (context, index) {
        final station = stations[index];
        return ListTile(
          leading: station.logoUrl != null
              ? Image.network(
                  station.logoUrl!,
                  width: 48,
                  height: 48,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const Icon(Icons.radio),
                )
              : const Icon(Icons.radio),
          title: Text(station.name),
          onTap: () => widget.onStationSelected(station),
        );
      },
    );
  }
}
