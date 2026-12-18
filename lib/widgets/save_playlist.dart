import 'package:flutter/material.dart';

import '../services/audio.dart';
import '../services/playlists.dart';
import '../theme.dart';

/// "Save as playlist" for what's playing: asks for a name, warns before replacing a
/// playlist with the same name, then saves the queue (in its unshuffled order).
Future<void> saveQueueAsPlaylist(BuildContext context) async {
  final audio = AudioController.instance;
  final items = audio.unshuffledQueue;
  if (items.isEmpty) return;
  final store = PlaylistStore.instance;
  final name = await showDialog<String>(
    context: context,
    builder: (ctx) => _NameDialog(
      title: 'Save as playlist',
      action: 'Save',
      initial: audio.info.album.isNotEmpty ? audio.info.album : '',
      note: '${items.length} song${items.length == 1 ? '' : 's'} from the queue',
    ),
  );
  if (name == null || !context.mounted) return;
  final existing = store.byName(name);
  if (existing != null) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Replace "${existing.name}"?'),
        content: Text('You already have a playlist called "${existing.name}" '
            '(${existing.items.length} songs). Saving replaces its songs with the ${items.length} in the queue.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Replace')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
  }
  final saved = await store.save(name, items);
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Saved playlist "${saved.name}" (${saved.items.length} songs)')));
  }
}

/// Asks for a playlist name. Returns the trimmed name, or null when cancelled.
Future<String?> askPlaylistName(BuildContext context, {required String title, required String action, String initial = ''}) =>
    showDialog<String>(context: context, builder: (_) => _NameDialog(title: title, action: action, initial: initial));

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.title, required this.action, this.initial = '', this.note});
  final String title, action, initial;
  final String? note;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _c = TextEditingController(text: widget.initial)..selection = TextSelection(baseOffset: 0, extentOffset: widget.initial.length);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _done() {
    final v = _c.text.trim();
    if (v.isNotEmpty) Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(
            controller: _c,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Playlist name'),
            textCapitalization: TextCapitalization.sentences,
            onSubmitted: (_) => _done(),
            onChanged: (_) => setState(() {}),
          ),
          if (widget.note != null) ...[
            const SizedBox(height: 10),
            Text(widget.note!, style: const TextStyle(color: OrpheusColors.dim, fontSize: 13)),
          ],
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: _c.text.trim().isEmpty ? null : _done, child: Text(widget.action)),
        ],
      );
}
