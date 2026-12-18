import 'dart:math';

import 'package:dart_smb2/dart_smb2.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../services/audio.dart';
import '../services/smb_hub.dart';
import '../theme.dart';
import '../widgets/mini_player.dart';
import 'video_player.dart';
import '../widgets/home_button.dart';

/// One folder on a NAS share. Shows folders, videos and music; everything else stays hidden.
class BrowserScreen extends StatefulWidget {
  final NasSource source;
  final String path;
  const BrowserScreen({super.key, required this.source, this.path = ''});

  @override
  State<BrowserScreen> createState() => _BrowserScreenState();
}

class _BrowserScreenState extends State<BrowserScreen> {
  late Future<List<Smb2DirEntry>> _entries = _load();

  Future<List<Smb2DirEntry>> _load() => SmbHub.instance.list(widget.source.id, widget.path);

  Future<void> _refresh() async {
    final f = _load();
    setState(() => _entries = f);
    await f.catchError((_) => <Smb2DirEntry>[]);
  }

  MediaItem _item(Smb2DirEntry e) => MediaItem(sourceId: widget.source.id, path: SmbHub.join(widget.path, e.name));

  void _open(Smb2DirEntry e, List<Smb2DirEntry> all) {
    if (e.isDirectory) {
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => BrowserScreen(source: widget.source, path: SmbHub.join(widget.path, e.name)),
      ));
      return;
    }
    final kind = kindOf(e.name);
    final same = all.where((x) => !x.isDirectory && kindOf(x.name) == kind).toList();
    final items = same.map(_item).toList();
    final start = same.indexOf(e);
    if (kind == MediaKind.video) {
      final subs = all.where((x) => !x.isDirectory && kindOf(x.name) == MediaKind.subtitle).map(_item).toList();
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => VideoPlayerScreen(items: items, start: start, subtitles: subs),
      ));
    } else if (kind == MediaKind.audio) {
      AudioController.instance.playQueue(items, start);
    }
  }

  Future<void> _playAll(List<Smb2DirEntry> audio, {bool shuffle = false}) async {
    final a = AudioController.instance;
    final items = audio.map(_item).toList();
    if (shuffle) {
      // "Shuffle" turns shuffle on (like the button in Now Playing) and starts on a random song
      if (!a.shuffle) await a.toggleShuffle();
      await a.playQueue(items, Random().nextInt(items.length));
    } else {
      await a.playQueue(items, 0);
    }
  }

  void _enqueue(List<Smb2DirEntry> entries, {required bool next}) {
    final a = AudioController.instance;
    final wasPlaying = a.active;
    a.enqueue(entries.map(_item).toList(), next: next);
    final what = entries.length == 1 ? '"${entries.first.name}"' : '${entries.length} songs';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      duration: const Duration(seconds: 2),
      content: Text(!wasPlaying ? 'Playing $what' : next ? '$what will play next' : 'Added $what to the queue'),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.path.isEmpty ? widget.source.name : widget.path.split('/').last;
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
          Text(
            widget.path.isEmpty ? '${widget.source.host} · ${widget.source.share}' : '${widget.source.name} / ${widget.path}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, color: OrpheusColors.dim),
          ),
        ]),
        actions: [const HomeButton(), IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: _refresh)],
      ),
      bottomNavigationBar: const MiniPlayer(),
      body: FutureBuilder<List<Smb2DirEntry>>(
        future: _entries,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return _ErrorView(error: snap.error!, onRetry: _refresh);
          }
          final all = snap.data!;
          final shown = all.where((e) => e.isDirectory || kindOf(e.name) == MediaKind.video || kindOf(e.name) == MediaKind.audio).toList();
          final audio = shown.where((e) => !e.isDirectory && kindOf(e.name) == MediaKind.audio).toList();
          if (shown.isEmpty) {
            return RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(children: const [
                SizedBox(height: 120),
                Center(child: Text('No folders, videos or music here', style: TextStyle(color: OrpheusColors.dim))),
              ]),
            );
          }
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView.builder(
              itemCount: shown.length + (audio.length > 1 ? 1 : 0),
              itemBuilder: (context, i) {
                if (audio.length > 1) {
                  if (i == 0) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                      child: Wrap(spacing: 0, runSpacing: 8, children: [
                        FilledButton.icon(
                          onPressed: () => _playAll(audio),
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: Text('Play all ${audio.length}'),
                        ),
                        const SizedBox(width: 10),
                        OutlinedButton.icon(
                          onPressed: () => _playAll(audio, shuffle: true),
                          icon: const Icon(Icons.shuffle_rounded),
                          label: const Text('Shuffle'),
                        ),
                        const SizedBox(width: 10),
                        OutlinedButton.icon(
                          onPressed: () => _enqueue(audio, next: false),
                          icon: const Icon(Icons.queue_music_rounded),
                          label: const Text('Add all to queue'),
                        ),
                      ]),
                    );
                  }
                  i -= 1;
                }
                final e = shown[i];
                final kind = e.isDirectory ? null : kindOf(e.name);
                return ListTile(
                  leading: Icon(
                    e.isDirectory
                        ? Icons.folder_rounded
                        : kind == MediaKind.video
                            ? Icons.movie_outlined
                            : Icons.music_note_outlined,
                    color: e.isDirectory ? OrpheusColors.gold : OrpheusColors.dim,
                  ),
                  title: Text(e.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                  subtitle: e.isDirectory ? null : Text(_size(e.size), style: const TextStyle(color: OrpheusColors.dim, fontSize: 12)),
                  trailing: e.isDirectory
                      ? const Icon(Icons.chevron_right, color: OrpheusColors.dim)
                      : kind == MediaKind.audio
                          ? PopupMenuButton<String>(
                              tooltip: 'Queue',
                              icon: const Icon(Icons.more_vert, color: OrpheusColors.dim),
                              color: OrpheusColors.surfaceHigh,
                              onSelected: (v) => _enqueue([e], next: v == 'next'),
                              itemBuilder: (_) => const [
                                PopupMenuItem(value: 'next', child: ListTile(dense: true, leading: Icon(Icons.playlist_play_rounded), title: Text('Play next'))),
                                PopupMenuItem(value: 'end', child: ListTile(dense: true, leading: Icon(Icons.playlist_add_rounded), title: Text('Add to queue'))),
                              ],
                            )
                          : null,
                  onLongPress: kind == MediaKind.audio ? () => _enqueue([e], next: false) : null,
                  onTap: () => _open(e, all),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

String _size(int b) {
  if (b >= 1 << 30) return '${(b / (1 << 30)).toStringAsFixed(1)} GB';
  if (b >= 1 << 20) return '${(b / (1 << 20)).toStringAsFixed(1)} MB';
  return '${(b / 1024).ceil()} KB';
}

class _ErrorView extends StatelessWidget {
  final Object error;
  final VoidCallback onRetry;
  const _ErrorView({required this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    var msg = error.toString();
    if (error is Smb2Exception) {
      final e = error as Smb2Exception;
      msg = switch (e.type) {
        Smb2ErrorType.auth => 'The NAS refused the user name or password.',
        Smb2ErrorType.notFound => 'That folder is gone.',
        Smb2ErrorType.connection || Smb2ErrorType.timeout => "Can't reach the NAS. Are you on your home network?",
        _ => e.message,
      };
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.cloud_off_rounded, size: 40, color: OrpheusColors.dim),
          const SizedBox(height: 12),
          Text(msg, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
        ]),
      ),
    );
  }
}
