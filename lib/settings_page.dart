import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kelp/mpd_settings.dart';
import 'package:kelp/mpd_test.dart';
import 'package:kelp/stations_file.dart';

/// Settings: MPD server host/port (with a test button), and the radio
/// stations source (bundled default or a custom .m3u8).
///
/// Host/port are a classic form: it takes the current [initial] settings and
/// reports edits via [onSave].
///
/// The stations source is not passed in at all: the single internal
/// stations file is the source of truth (see stations_file.dart), and its
/// first-line marker comment records whether its content is a custom import
/// or the bundled default. "Load" imports a picked .m3u8 into that file,
/// "Restore default" overwrites it with the bundled playlist, and both just
/// call [onStationsChanged] so the app reloads. Because the page re-reads
/// the marker every time it is shown, the displayed state can never diverge
/// from what is actually applied — in-session or after a restart.
///
/// The connection test uses a throwaway [MpdClient] internally (see
/// mpd_test.dart).
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.initial,
    required this.onSave,
    required this.onStationsChanged,
  });

  final MpdSettings initial;
  final Future<void> Function(MpdSettings settings) onSave;
  final Future<void> Function() onStationsChanged;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _hostController = TextEditingController();
  final _portController = TextEditingController();
  bool _testing = false;
  bool _saving = false;
  bool _stationsBusy = false;
  // True while the initial marker read of the internal stations file runs.
  bool _stationsLoading = true;
  // Origin marker of the internal stations file: sourceCustom / sourceDefault.
  String? _stationsSource;

  // Last saved settings; the baseline for deciding whether Save is enabled.
  // Nullable with a fallback to widget.initial so that build never depends on
  // initState having run (it does not re-run on hot reload).
  MpdSettings? _saved;

  @override
  void initState() {
    super.initState();
    _saved = widget.initial;
    _hostController.text = widget.initial.host;
    _portController.text = widget.initial.port.toString();
    _refreshStationsSource();
  }

  /// Reads the origin marker of the internal stations file so the stations
  /// card always reflects the applied state, whenever the page is (re)created.
  Future<void> _refreshStationsSource() async {
    final source = await stationsFileSource();
    if (!mounted) return;
    setState(() {
      _stationsSource = source;
      _stationsLoading = false;
    });
  }

  // Current field values, normalized the same way they are persisted.
  MpdSettings get _currentSettings {
    return MpdSettings(
      host: _hostController.text.trim(),
      port: int.tryParse(_portController.text.trim()) ?? 6600,
    );
  }

  // True when the fields differ from the last saved settings.
  bool get _dirty {
    final saved = _saved ?? widget.initial;
    final s = _currentSettings;
    return s.host != saved.host || s.port != saved.port;
  }

  @override
  void dispose() {
    _hostController.dispose();
    _portController.dispose();
    super.dispose();
  }

  Future<void> _testConnection() async {
    final host = _hostController.text.trim();
    final port = int.tryParse(_portController.text.trim()) ?? 6600;
    setState(() => _testing = true);

    // Show the dialog immediately with a spinner, then swap in the result.
    String? message;
    void Function(void Function())? updateDialog;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          updateDialog = setDialogState;
          return AlertDialog(
            title: const Text('MPD connection test'),
            content: message == null
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      ),
                      const SizedBox(width: 16),
                      Flexible(
                        child: Text('Testing connection to $host:$port…'),
                      ),
                    ],
                  )
                : Text(message),
            actions: [
              TextButton(
                onPressed: message == null
                    ? null
                    : () => Navigator.of(dialogContext).pop(),
                child: const Text('OK'),
              ),
            ],
          );
        },
      ),
    );

    try {
      message = await testMpdConnection(host, port);
    } catch (e) {
      message = 'Connection failed: $e';
    } finally {
      if (mounted) setState(() => _testing = false);
    }
    // Refresh the dialog content now that we have a result. If the page was
    // disposed mid-test, the dialog may live on the root navigator, so guard
    // via the captured dialog state instead of this widget's context.
    updateDialog?.call(() {});
  }

  /// Opens the file picker and writes the chosen .m3u8's content into the
  /// internal stations file (marked custom), then asks the app to reload.
  /// If the picker is canceled, nothing changes.
  Future<void> _loadStationsFile() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['m3u', 'm3u8'],
    );
    if (files == null || files.isEmpty) return; // canceled
    setState(() => _stationsBusy = true);
    try {
      await importStationsFile(files.first);
      if (!mounted) return;
      setState(() => _stationsSource = sourceCustom);
      await widget.onStationsChanged();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Stations file loaded')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to import stations file: $e')),
      );
    } finally {
      if (mounted) setState(() => _stationsBusy = false);
    }
  }

  /// Overwrites the internal stations file with the bundled default playlist
  /// (marked default) and reloads.
  Future<void> _restoreDefaultStations() async {
    setState(() => _stationsBusy = true);
    try {
      await restoreDefaultStations();
      if (!mounted) return;
      setState(() => _stationsSource = sourceDefault);
      await widget.onStationsChanged();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to restore default stations: $e')),
      );
    } finally {
      if (mounted) setState(() => _stationsBusy = false);
    }
  }

  Future<void> _save() async {
    final settings = _currentSettings;
    setState(() => _saving = true);
    try {
      await widget.onSave(settings);
      _saved = settings;
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Settings saved')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to save settings: $e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final usingCustom = _stationsSource == sourceCustom;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Card provides the Material ancestor that TextFields require.
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'MPD server',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _hostController,
                  decoration: const InputDecoration(
                    labelText: 'Host',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _portController,
                  decoration: const InputDecoration(
                    labelText: 'Port',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  keyboardType: TextInputType.number,
                ),
                const SizedBox(height: 8),
                // Rebuilds only the buttons when any field changes, so Save
                // enables/disables live without listeners registered in
                // initState (which would not survive a hot reload).
                ListenableBuilder(
                  listenable: Listenable.merge([
                    _hostController,
                    _portController,
                  ]),
                  builder: (context, _) {
                    final dirty = _dirty;
                    return Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: (_testing || _saving)
                                ? null
                                : _testConnection,
                            icon: const Icon(Icons.network_check),
                            label: const Text('Test'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: (_testing || _saving || !dirty)
                                ? null
                                : _save,
                            icon: _saving
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.save),
                            label: const Text('Save'),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Radio stations',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                if (_stationsLoading)
                  const Text('Checking stations file…')
                else
                  Text(
                    usingCustom
                        ? 'Custom stations file'
                        : 'Default (bundled) stations',
                  ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _stationsBusy ? null : _loadStationsFile,
                        icon: const Icon(Icons.folder_open),
                        label: const Text('Load .m3u8…'),
                      ),
                    ),
                    if (usingCustom && !_stationsLoading) ...[
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: _stationsBusy
                            ? null
                            : _restoreDefaultStations,
                        child: const Text('Restore default'),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
