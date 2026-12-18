import 'package:flutter/material.dart';

import '../services/audio.dart';
import '../theme.dart';
import '../widgets/cover.dart';
import '../widgets/save_playlist.dart';
import '../widgets/home_button.dart';

class NowPlayingScreen extends StatelessWidget {
  const NowPlayingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final audio = AudioController.instance;
    final p = audio.player;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Now playing'),
        actions: [
          const HomeButton(),
          ListenableBuilder(
            listenable: audio,
            builder: (context, _) => IconButton(
              tooltip: 'Save as playlist',
              icon: const Icon(Icons.playlist_add_rounded),
              onPressed: audio.active ? () => saveQueueAsPlaylist(context) : null,
            ),
          ),
          IconButton(
            tooltip: 'Stop',
            icon: const Icon(Icons.stop_rounded),
            onPressed: () {
              audio.stop();
              Navigator.of(context).maybePop();
            },
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: audio,
        builder: (context, _) {
          if (!audio.active) return const Center(child: Text('Nothing playing', style: TextStyle(color: OrpheusColors.dim)));
          final info = audio.info;
          final wide = MediaQuery.sizeOf(context).width > 820;
          final art = LayoutBuilder(builder: (context, c) {
            final s = (c.maxWidth < c.maxHeight ? c.maxWidth : c.maxHeight).clamp(120.0, 420.0);
            return Center(child: Cover(item: audio.current, size: s, radius: 14));
          });
          final controls = Column(mainAxisSize: MainAxisSize.min, children: [
            Text(info.title, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text([info.artist, info.album].where((s) => s.isNotEmpty).join(' — '),
                textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: OrpheusColors.dim, fontSize: 15)),
            const SizedBox(height: 18),
            StreamBuilder<Duration>(
              stream: p.stream.position,
              builder: (context, snap) {
                final pos = snap.data ?? p.state.position;
                final dur = p.state.duration;
                final max = dur.inMilliseconds.toDouble();
                return Column(children: [
                  Slider(
                    value: max <= 0 ? 0 : pos.inMilliseconds.clamp(0, max).toDouble(),
                    max: max <= 0 ? 1 : max,
                    onChanged: max <= 0 ? null : (v) => p.seek(Duration(milliseconds: v.round())),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      Text(_fmt(pos), style: const TextStyle(color: OrpheusColors.dim, fontSize: 12)),
                      Text(_fmt(dur), style: const TextStyle(color: OrpheusColors.dim, fontSize: 12)),
                    ]),
                  ),
                ]);
              },
            ),
            const SizedBox(height: 8),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconButton(
                iconSize: 26,
                tooltip: audio.shuffle ? 'Shuffle: on' : 'Shuffle: off',
                isSelected: audio.shuffle,
                color: audio.shuffle ? OrpheusColors.gold : OrpheusColors.dim,
                icon: const Icon(Icons.shuffle_rounded),
                onPressed: audio.toggleShuffle,
              ),
              const SizedBox(width: 8),
              IconButton(iconSize: 36, tooltip: 'Previous', icon: const Icon(Icons.skip_previous_rounded), onPressed: audio.previous),
              const SizedBox(width: 12),
              IconButton.filled(
                iconSize: 44,
                tooltip: p.state.playing ? 'Pause' : 'Play',
                icon: Icon(p.state.playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                onPressed: audio.toggle,
              ),
              const SizedBox(width: 12),
              IconButton(iconSize: 36, tooltip: 'Next', icon: const Icon(Icons.skip_next_rounded), onPressed: audio.next),
              const SizedBox(width: 8),
              IconButton(
                iconSize: 26,
                tooltip: switch (audio.repeat) {
                  LoopMode.off => 'Repeat: off',
                  LoopMode.all => 'Repeat: all',
                  LoopMode.one => 'Repeat: this song',
                },
                color: audio.repeat == LoopMode.off ? OrpheusColors.dim : OrpheusColors.gold,
                icon: Icon(audio.repeat == LoopMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded),
                onPressed: audio.cycleRepeat,
              ),
            ]),
          ]);
          final queue = ListView.builder(
            itemCount: audio.queue.length,
            itemBuilder: (context, i) {
              final it = audio.queue[i];
              final now = i == audio.index;
              return ListTile(
                dense: true,
                leading: SizedBox(
                  width: 28,
                  child: now
                      ? const Icon(Icons.graphic_eq, color: OrpheusColors.gold, size: 20)
                      : Text('${i + 1}', textAlign: TextAlign.right, style: const TextStyle(color: OrpheusColors.dim)),
                ),
                title: Text(it.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: now ? OrpheusColors.gold : OrpheusColors.text)),
                trailing: now
                    ? null
                    : IconButton(
                        tooltip: 'Remove from queue',
                        icon: const Icon(Icons.close_rounded, size: 18, color: OrpheusColors.dim),
                        onPressed: () => audio.removeAt(i),
                      ),
                onTap: () => p.jump(i),
              );
            },
          );
          if (wide) {
            return Row(children: [
              Expanded(
                flex: 5,
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(children: [Expanded(child: art), const SizedBox(height: 24), controls]),
                ),
              ),
              const VerticalDivider(width: 1),
              Expanded(flex: 4, child: queue),
            ]);
          }
          return Column(children: [
            Expanded(flex: 5, child: Padding(padding: const EdgeInsets.fromLTRB(24, 8, 24, 16), child: art)),
            controls,
            const SizedBox(height: 8),
            const Divider(),
            Expanded(flex: 3, child: queue),
          ]);
        },
      ),
    );
  }
}

String _fmt(Duration d) {
  final m = d.inMinutes, s = d.inSeconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}
