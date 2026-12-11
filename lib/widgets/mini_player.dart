import 'package:flutter/material.dart';

import '../screens/now_playing.dart';
import '../services/audio.dart';
import '../theme.dart';
import 'cover.dart';

/// The bar along the bottom while music plays. Tap it for the full Now Playing screen.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final audio = AudioController.instance;
    return ListenableBuilder(
      listenable: audio,
      builder: (context, _) {
        if (!audio.active) return const SizedBox.shrink();
        final info = audio.info;
        return Material(
          color: OrpheusColors.surface,
          child: InkWell(
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const NowPlayingScreen())),
            child: SafeArea(
              top: false,
              child: Container(
                decoration: const BoxDecoration(border: Border(top: BorderSide(color: OrpheusColors.line))),
                padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                child: Row(children: [
                  Cover(item: audio.current, size: 44, radius: 6),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(info.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                      if (info.artist.isNotEmpty)
                        Text(info.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: OrpheusColors.dim, fontSize: 13)),
                    ]),
                  ),
                  IconButton(
                    tooltip: audio.player.state.playing ? 'Pause' : 'Play',
                    icon: Icon(audio.player.state.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 30),
                    onPressed: audio.toggle,
                  ),
                  IconButton(tooltip: 'Next', icon: const Icon(Icons.skip_next_rounded), onPressed: audio.next),
                ]),
              ),
            ),
          ),
        );
      },
    );
  }
}
