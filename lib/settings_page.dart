import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kelp/mpd_settings.dart';
import 'package:kelp/mpd_test.dart';
import 'package:kelp/stations_file.dart';

/// Settings: MPD server host/port (with a test button), and the radio
/// station playlist file (bundled default or a custom .m3u8).
///
/// Host/port are a classic form: edited in place, committed with Save.
/// The stations file choice is self-committing: picking a file (or turning
/// the toggle off) imports it into app-private storage and immediately saves
/// + applies via [onSave], so the Radio page and the persisted settings can
/// never diverge from what the toggle shows.
///
/// The page takes the current [initial] settings and reports edits via
/// [onSave]; it holds no MPD controller. The connection test uses a
/// throwaway [MpdClient] internally (see mpd_test.dart).
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.initial, required this.onSave});

  final MpdSettings initial;
  final Future<void> Function(MpdSettings settings) onSave;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _hostController = TextEditingController();
  final _portController = TextEditingController();
  // Shows the picked file's display name; the saved path is [_customPath].
  final _fileController = TextEditingController();
  bool _testing = false;
  bool _saving = false;
  // Whether the stations file is a custom .m3u8 (vs the bundled default).
  bool _useCustomFile = false;
  // App-private path of the imported custom .m3u8 (null = bundled default).
  String? _customPath;

  // Last saved settings; the baseline for deciding whether Save is enabled.
  // Nullable with a fallback to widget.initial so that build never depends on
  // initState having run (it does not re-run on hot reload).
  MpdSettings? _saved;

  @override
  void initState() {
    super.initState();
    _saved = widget.initial;
    _customPath = widget.initial.stationsFile;
    _useCustomFile = _customPath != null;
    _hostController.text = widget.initial.host;
    _portController.text = widget.initial.port.toString();
    _fileController.text = _customPath == null
        ? ''
        : _customPath!.split('/').last;
  }

  // Current field values, normalized the same way they are persisted.
  MpdSettings get _currentSettings {
    final file = _useCustomFile ? (_customPath ?? '') : '';
    return MpdSettings(
      host: _hostController.text.trim(),
      port: int.tryParse(_portController.text.trim()) ?? 6600,
      stationsFile: file.isEmpty ? null : file,
    );
  }

  // True when the fields differ from the last saved settings.
  bool get _dirty {
    final saved = _saved ?? widget.initial;
    final s = _currentSettings;
    return s.host != saved.host ||
        s.port != saved.port ||
        s.stationsFile != saved.stationsFile;
  }

  @override
  void dispose() {
    _hostController.dispose();
    _portController.dispose();
    _fileController.dispose();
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

  /// Opens the file picker, imports the chosen .m3u8 into app-private
  /// storage, and immediately saves + applies it. If the picker is
  /// canceled, nothing changes.
  Future<void> _pickAndApply() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['m3u', 'm3u8'],
    );
    if (files == null || files.isEmpty) return; // canceled
    final picked = files.first;
    try {
      final internalPath = await importStationsFile(picked);
      if (!mounted) return;
      setState(() {
        _useCustomFile = true;
        _customPath = internalPath;
        _fileController.text = picked.name;
      });
      await _save(); // self-commit: persist + apply right away
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to import stations file: $e')),
      );
    }
  }

  /// Switch handler: turning it on means a custom file, so pick one right
  /// away; if the picker is canceled, stay on the default. Turning it off
  /// returns to the bundled playlist and persists that immediately.
  Future<void> _onUseCustomChanged(bool v) async {
    if (!v) {
      setState(() {
        _useCustomFile = false;
        _customPath = null;
        _fileController.clear();
      });
      await _save();
      return;
    }
    await _pickAndApply();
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
                    _fileController,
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
                  'Radio stations file',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text('Use custom .m3u8 file'),
                  subtitle: Text(
                    _useCustomFile
                        ? 'Chosen file can be changed below'
                        : 'Default (bundled) stations',
                  ),
                  value: _useCustomFile,
                  onChanged: _onUseCustomChanged,
                ),
                if (_useCustomFile) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _fileController,
                          readOnly: true,
                          decoration: const InputDecoration(
                            hintText: 'No file chosen',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: 'Pick .m3u8 file',
                        icon: const Icon(Icons.folder_open),
                        onPressed: _saving ? null : _pickAndApply,
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}
