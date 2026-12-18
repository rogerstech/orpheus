import 'dart:math';

import 'package:flutter/material.dart';

import '../services/audio.dart';
import '../services/playlists.dart';
import '../theme.dart';
import '../widgets/mini_player.dart';
import '../widgets/save_playlist.dart';
import '../widgets/home_button.dart';

/// One saved playlist: play or shuffle it, play from a song, take songs out, rename or delete.
class PlaylistScreen extends StatelessWidget {
  const PlaylistScreen({super.key, required this.id});
  final String id;

  /// Plays the songs this device can reach (songs on a share not added here are skipped).
  static Future<void> play(SavedPlaylist l, {int start = 0, bool shuffle = false}) async {
    final startItem = start < l.items.length ? l.items[start] : null;
    final items = l.items.where(PlaylistStore.playable).toList();
    if (items.isEmpty) return;
    final a = AudioController.instance;
    if (shuffle) {
      if (!a.shuffle) await a.toggleShuffle();
      await a.playQueue(items, Random().nextInt(items.length));
    } else {
      final at = startItem == null ? 0 : items.indexOf(startItem);
      await a.playQueue(items, at < 0 ? 0 : at);
    }
  }

  Future<void> _rename(BuildContext context, SavedPlaylist l) async {
    final name = await askPlaylistName(context, title: 'Rename playlist', action: 'Rename', initial: l.name);
    if (name == null || name == l.name || !context.mounted) return;
    final clash = PlaylistStore.instance.byName(name);
    if (clash != null && clash.id != l.id) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('There is already a playlist called "${clash.name}".')));
      return;
    }
    await PlaylistStore.instance.rename(l, name);
  }

  Future<void> _delete(BuildContext context, SavedPlaylist l) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete "${l.name}"?'),
        content: const Text('Only the playlist is deleted. The songs stay on your NAS.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) {
      await PlaylistStore.instance.delete(l);
      if (context.mounted) Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = PlaylistStore.instance;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final l = store.byId(id);
        if (l == null) return const Scaffold(body: SizedBox());
        return Scaffold(
          appBar: AppBar(
            title: Text(l.name),
            actions: [
              const HomeButton(),
              PopupMenuButton<String>(
                tooltip: 'More',
                color: OrpheusColors.surfaceHigh,
                onSelected: (v) => v == 'rename' ? _rename(context, l) : _delete(context, l),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'rename', child: Text('Rename')),
                  PopupMenuItem(value: 'delete', child: Text('Delete playlist')),
                ],
              ),
            ],
          ),
          bottomNavigationBar: const MiniPlayer(),
          body: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(children: [
                Text('${l.items.length} song${l.items.length == 1 ? '' : 's'}', style: const TextStyle(color: OrpheusColors.dim)),
                const Spacer(),
                OutlinedButton.icon(
                  onPressed: l.items.isEmpty ? null : () => play(l, shuffle: true),
                  icon: const Icon(Icons.shuffle_rounded),
                  label: const Text('Shuffle'),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: l.items.isEmpty ? null : () => play(l),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('Play'),
                ),
              ]),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.builder(
                itemCount: l.items.length,
                itemBuilder: (context, i) {
                  final it = l.items[i];
                  return ListTile(
                    dense: true,
                    leading: SizedBox(width: 28, child: Text('${i + 1}', textAlign: TextAlign.right, style: const TextStyle(color: OrpheusColors.dim))),
                    title: Text(it.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: PlaylistStore.playable(it) ? OrpheusColors.text : OrpheusColors.dim)),
                    subtitle: PlaylistStore.playable(it)
                        ? null
                        : Text('On ${it.sourceId!.split('|').skip(1).join(' / ')}: add that NAS share on this device to play it',
                            style: const TextStyle(color: OrpheusColors.dim, fontSize: 12)),
                    trailing: IconButton(
                      tooltip: 'Remove from playlist',
                      icon: const Icon(Icons.close_rounded, size: 18, color: OrpheusColors.dim),
                      onPressed: () => store.removeSong(l, i),
                    ),
                    onTap: PlaylistStore.playable(it) ? () => play(l, start: i) : null,
                  );
                },
              ),
            ),
          ]),
        );
      },
    );
  }
}
