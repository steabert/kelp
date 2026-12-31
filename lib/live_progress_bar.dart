import 'package:material_ui/material_ui.dart';

/// Endless progress bar for live streams (no duration). Animates while
/// [playing], stops at a fixed value otherwise. Sized to the Slider's touch
/// target (kMinInteractiveDimension) so it lines up with the song slider.
class LiveProgressBar extends StatelessWidget {
  const LiveProgressBar({super.key, required this.playing});

  final bool playing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsetsGeometry.symmetric(horizontal: 16),
      child: SizedBox(
        height: kMinInteractiveDimension,
        child: Center(
          child: LinearProgressIndicator(
            // null = endless animation while playing; a fixed value stops it.
            value: playing ? null : 0.0,
          ),
        ),
      ),
    );
  }
}
