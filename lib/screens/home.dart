import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../services/file_open.dart';
import '../services/playlists.dart';
import '../services/updater.dart';
import '../widgets/update_dialog.dart';
import '../services/smb_hub.dart';
import '../services/sources.dart';
import '../theme.dart';
import '../widgets/mini_player.dart';
import 'add_source.dart';
import 'browser.dart';
import 'playlist.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  Future<void> _openFiles(BuildContext context) async {
    final files = await FilePicker.pickFiles(type: FileType.any);
    if (files.isEmpty || !context.mounted) return;
    FileOpen.instance.open([for (final f in files) if (f.path != null) f.path!]);
  }

  Future<void> _makeDefault(BuildContext context) async {
    final msg = await FileOpen.instance.makeDefault();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 8)));
    }
  }

  Future<void> _playlistStorage(BuildContext context) async {
    final ps = PlaylistStore.instance;
    final sources = SourceStore.instance.sources;
    final current = ps.storageSourceId;
    final pick = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Where playlists are saved'),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text('On a NAS share, every device with that share added sees the same playlists '
                '(kept in an "Orpheus" folder on the share).',
                style: TextStyle(color: OrpheusColors.dim, fontSize: 13)),
          ),
          for (final s in sources)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, s.id),
              child: Row(children: [
                Icon(current == s.id ? Icons.radio_button_checked : Icons.radio_button_off, color: OrpheusColors.gold, size: 20),
                const SizedBox(width: 12),
                Expanded(child: Text('${s.name}  (${s.host} · ${s.share})')),
              ]),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, ''),
            child: Row(children: [
              Icon(current == null ? Icons.radio_button_checked : Icons.radio_button_off, color: OrpheusColors.gold, size: 20),
              const SizedBox(width: 12),
              const Text('Only this device'),
            ]),
          ),
        ],
      ),
    );
    if (pick == null) return;
    await ps.setStorage(pick.isEmpty ? null : pick);
    if (context.mounted && ps.syncError != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ps.syncError!)));
    }
  }

  Future<void> _remove(BuildContext context, NasSource s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove ${s.name}?'),
        content: const Text('Orpheus forgets this share and its saved password. Nothing on the NAS is touched.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remove')),
        ],
      ),
    );
    if (ok == true) {
      await SmbHub.instance.forget(s.id);
      await SourceStore.instance.remove(s.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = SourceStore.instance;
    return Scaffold(
      appBar: AppBar(
        title: const Row(children: [
          Icon(Icons.graphic_eq, color: OrpheusColors.gold),
          SizedBox(width: 10),
          Text('Orpheus', style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: .3)),
        ]),
        actions: [
          IconButton(tooltip: 'Open files on this device', icon: const Icon(Icons.folder_open_outlined), onPressed: () => _openFiles(context)),
          if (FileOpen.canBeDefault)
            IconButton(tooltip: 'Make Orpheus the default player', icon: const Icon(Icons.star_border_rounded), onPressed: () => _makeDefault(context)),
          PopupMenuButton<String>(
            tooltip: 'More',
            color: OrpheusColors.surfaceHigh,
            onSelected: (v) {
              if (v == 'update') showUpdateDialog(context);
              if (v == 'playlists') _playlistStorage(context);
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'playlists', child: ListTile(dense: true, leading: Icon(Icons.queue_music_rounded), title: Text('Where playlists are saved'))),
              const PopupMenuItem(value: 'update', child: ListTile(dense: true, leading: Icon(Icons.system_update_alt_rounded), title: Text('Check for updates'))),
              PopupMenuItem(
                enabled: false,
                child: FutureBuilder<String>(
                  future: Updater.currentVersion(),
                  builder: (_, v) => Text('Orpheus ${v.data ?? ''}', style: const TextStyle(color: OrpheusColors.dim, fontSize: 12)),
                ),
              ),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute<bool>(builder: (_) => const AddSourceScreen())),
        icon: const Icon(Icons.add),
        label: const Text('Add NAS'),
      ),
      bottomNavigationBar: const MiniPlayer(),
      body: ListenableBuilder(
        listenable: Listenable.merge([store, PlaylistStore.instance]),
        builder: (context, _) {
          final lists = PlaylistStore.instance.playlists;
          if (store.sources.isEmpty && lists.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.dns_outlined, size: 48, color: OrpheusColors.goldDim),
                  SizedBox(height: 16),
                  Text('No NAS shares yet', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                  SizedBox(height: 8),
                  Text('Add your NAS to browse its videos and music,\nor open files on this device from the top bar.',
                      textAlign: TextAlign.center, style: TextStyle(color: OrpheusColors.dim)),
                ]),
              ),
            );
          }
          return ListView(padding: const EdgeInsets.symmetric(vertical: 8), children: [
            if (lists.isNotEmpty) ...[
              _Header('Playlists', trailing: _SyncBadge(PlaylistStore.instance)),
              for (final l in lists)
                ListTile(
                  leading: const Icon(Icons.queue_music_rounded, color: OrpheusColors.gold),
                  title: Text(l.name),
                  subtitle: Text('${l.items.length} song${l.items.length == 1 ? '' : 's'}', style: const TextStyle(color: OrpheusColors.dim)),
                  trailing: IconButton(
                    tooltip: 'Play',
                    icon: const Icon(Icons.play_circle_outline_rounded, color: OrpheusColors.dim),
                    onPressed: () => PlaylistScreen.play(l),
                  ),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PlaylistScreen(id: l.id))),
                ),
              if (store.sources.isNotEmpty) const _Header('NAS shares'),
            ],
            for (final s in store.sources)
              ListTile(
                leading: const Icon(Icons.dns_rounded, color: OrpheusColors.gold),
                title: Text(s.name),
                subtitle: Text('${s.host} · ${s.share}', style: const TextStyle(color: OrpheusColors.dim)),
                trailing: PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert, color: OrpheusColors.dim),
                  color: OrpheusColors.surfaceHigh,
                  onSelected: (_) => _remove(context, s),
                  itemBuilder: (_) => const [PopupMenuItem(value: 'remove', child: Text('Remove'))],
                ),
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => BrowserScreen(source: s))),
              ),
          ]);
        },
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text, {this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Row(children: [
          Text(text.toUpperCase(), style: const TextStyle(color: OrpheusColors.dim, fontSize: 12, letterSpacing: 1.2, fontWeight: FontWeight.w600)),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        ]),
      );
}

/// Small sign next to PLAYLISTS: syncing, shared on the NAS, or couldn't reach it.
class _SyncBadge extends StatelessWidget {
  const _SyncBadge(this.ps);
  final PlaylistStore ps;

  @override
  Widget build(BuildContext context) {
    final sid = ps.storageSourceId;
    if (sid == null) {
      return const Tooltip(message: 'Saved on this device only', child: Icon(Icons.smartphone_rounded, size: 14, color: OrpheusColors.dim));
    }
    if (ps.syncing) return const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.5));
    if (ps.syncError != null) {
      return Tooltip(message: ps.syncError!, child: const Icon(Icons.cloud_off_rounded, size: 14, color: OrpheusColors.error));
    }
    final s = SourceStore.instance.byId(sid);
    return Tooltip(
      message: 'Shared through ${s?.name ?? 'the NAS'}: every device with this share sees them',
      child: const Icon(Icons.cloud_done_rounded, size: 14, color: OrpheusColors.dim),
    );
  }
}
