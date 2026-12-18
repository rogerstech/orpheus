import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../models.dart';
import '../services/audio.dart';
import '../services/resume.dart';
import '../services/stream_server.dart';
import '../theme.dart';
import '../widgets/home_button.dart';

/// Full-screen video. Plays [items] from [start] onward, resumes where you left off,
/// and loads subtitle files that sit next to the video ([subtitles], by base name).
class VideoPlayerScreen extends StatefulWidget {
  final List<MediaItem> items;
  final int start;
  final List<MediaItem> subtitles;

  const VideoPlayerScreen({super.key, required this.items, required this.start, this.subtitles = const []});

  @override
  State<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends State<VideoPlayerScreen> {
  late final Player player = Player(configuration: const PlayerConfiguration(title: 'Orpheus'));
  late final VideoController controller = VideoController(player);
  final _subs = <StreamSubscription<dynamic>>[];
  int _index = 0;
  DateTime _lastSave = DateTime.fromMillisecondsSinceEpoch(0);

  MediaItem get _current => widget.items[_index];

  @override
  void initState() {
    super.initState();
    AudioController.instance.pause(); // music stops while a video plays
    _index = widget.start;
    _open();
  }

  Future<void> _open() async {
    final native = player.platform;
    if (native is NativePlayer) {
      await native.setProperty('cache', 'yes');
      await native.setProperty('demuxer-max-bytes', '256MiB'); // smooth over Wi-Fi hiccups
      await native.setProperty('demuxer-max-back-bytes', '64MiB');
      await native.setProperty('hwdec', 'auto-safe');
      await native.setProperty('sub-auto', 'fuzzy'); // local files: pick up subtitles automatically
    }
    _subs.add(player.stream.playlist.listen((pl) {
      if (pl.index != _index && pl.index >= 0 && pl.index < widget.items.length) {
        setState(() => _index = pl.index);
      }
    }));
    _subs.add(player.stream.duration.listen((d) async {
      if (d > Duration.zero) await _onLoaded();
    }));
    _subs.add(player.stream.position.listen(_maybeSave));
    await player.open(Playlist(
      [for (final i in widget.items) Media(StreamServer.instance.urlFor(i))],
      index: widget.start,
    ));
  }

  String? _loadedFor;
  Future<void> _onLoaded() async {
    final item = _current;
    if (_loadedFor == item.key) return;
    _loadedFor = item.key;
    // Subtitle files next to the video: "Movie.srt", "Movie.en.srt", "Movie.English.ass"…
    final native = player.platform;
    if (native is NativePlayer && !item.isLocal) {
      final base = item.title.toLowerCase();
      final found = <(MediaItem, String)>[];
      for (final s in widget.subtitles) {
        if (s.title.toLowerCase().startsWith(base)) {
          final rest = s.title.substring(item.title.length).replaceAll(RegExp(r'^[ ._-]+'), '');
          found.add((s, rest.isEmpty ? 'External' : rest));
        }
      }
      // English (or an unlabelled file) first; that one is switched on, the rest wait in the menu.
      bool english(String l) => RegExp(r'^(en|eng|english|external)\b', caseSensitive: false).hasMatch(l);
      found.sort((a, b) => (english(a.$2) ? 0 : 1).compareTo(english(b.$2) ? 0 : 1));
      for (var i = 0; i < found.length; i++) {
        final (s, label) = found[i];
        await native.command(['sub-add', StreamServer.instance.urlFor(s), i == 0 ? 'select' : 'auto', label]);
      }
    }
    // Resume.
    final at = ResumeStore.instance.get(item.key);
    if (at != null && mounted) {
      final messenger = ScaffoldMessenger.of(context);
      await player.seek(at);
      messenger.showSnackBar(SnackBar(
        content: Text('Resumed at ${_fmt(at)}'),
        action: SnackBarAction(label: 'Start over', onPressed: () => player.seek(Duration.zero)),
        duration: const Duration(seconds: 5),
      ));
    }
  }

  void _maybeSave(Duration pos) {
    if (DateTime.now().difference(_lastSave) < const Duration(seconds: 5)) return;
    _lastSave = DateTime.now();
    ResumeStore.instance.save(_current.key, pos, player.state.duration);
  }

  @override
  void dispose() {
    ResumeStore.instance.save(_current.key, player.state.position, player.state.duration);
    for (final s in _subs) {
      s.cancel();
    }
    player.dispose();
    super.dispose();
  }

  Future<void> _showTracks() async {
    final tracks = player.state.tracks;
    // What mpv is actually playing ("auto" in media_kit's state says nothing about that).
    var aid = '', sid = 'no';
    final native = player.platform;
    if (native is NativePlayer) {
      try {
        aid = await native.getProperty('aid');
        sid = await native.getProperty('sid');
      } catch (_) {}
    }
    if (!mounted) return;
    final cur = (audio: (id: aid), subtitle: (id: sid == 'no' || sid.isEmpty ? 'no' : sid));
    String label(String? title, String? lang, String id) {
      final parts = [if (title != null && title.isNotEmpty) title, if (lang != null && lang.isNotEmpty) lang.toUpperCase()];
      return parts.isEmpty ? 'Track $id' : parts.join(' · ');
    }

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: OrpheusColors.surfaceHigh,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const _SheetHeader('Audio'),
            for (final t in tracks.audio.where((t) => t.id != 'auto' && t.id != 'no'))
              _TrackTile(
                text: label(t.title, t.language, t.id),
                selected: cur.audio.id == t.id,
                onTap: () {
                  player.setAudioTrack(t);
                  Navigator.pop(ctx);
                },
              ),
            const _SheetHeader('Subtitles'),
            _TrackTile(
              text: 'Off',
              selected: cur.subtitle.id == 'no',
              onTap: () {
                player.setSubtitleTrack(SubtitleTrack.no());
                Navigator.pop(ctx);
              },
            ),
            for (final t in tracks.subtitle.where((t) => t.id != 'auto' && t.id != 'no'))
              _TrackTile(
                text: label(t.title, t.language, t.id),
                selected: cur.subtitle.id == t.id,
                onTap: () {
                  player.setSubtitleTrack(t);
                  Navigator.pop(ctx);
                },
              ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final desktop = Platform.isWindows || Platform.isLinux || Platform.isMacOS;
    final top = [
      MaterialCustomButton(icon: const Icon(Icons.arrow_back), onPressed: () => Navigator.of(context).maybePop()),
      MaterialCustomButton(icon: const Icon(Icons.home_rounded), onPressed: () => goHome(context)),
      const SizedBox(width: 8),
      Expanded(
        child: Text(_current.title,
            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: OrpheusColors.text, fontSize: 16)),
      ),
    ];
    final tracksButton = MaterialCustomButton(icon: const Icon(Icons.subtitles_outlined), onPressed: _showTracks);
    final multi = widget.items.length > 1;

    final video = Video(controller: controller, controls: AdaptiveVideoControls, fill: Colors.black);
    return Scaffold(
      backgroundColor: Colors.black,
      body: desktop
          ? MaterialDesktopVideoControlsTheme(
              normal: _desktopTheme(top, tracksButton, multi),
              fullscreen: _desktopTheme(top, tracksButton, multi),
              child: video,
            )
          : MaterialVideoControlsTheme(
              normal: _mobileTheme(top, tracksButton, multi),
              fullscreen: _mobileTheme(top, tracksButton, multi),
              child: SafeArea(child: video),
            ),
    );
  }

  MaterialDesktopVideoControlsThemeData _desktopTheme(List<Widget> top, Widget tracks, bool multi) =>
      MaterialDesktopVideoControlsThemeData(
        topButtonBar: top,
        seekBarPositionColor: OrpheusColors.gold,
        seekBarThumbColor: OrpheusColors.gold,
        volumeBarActiveColor: OrpheusColors.gold,
        volumeBarThumbColor: OrpheusColors.gold,
        buttonBarButtonColor: OrpheusColors.text,
        bottomButtonBar: [
          if (multi) const MaterialDesktopSkipPreviousButton(),
          const MaterialDesktopPlayOrPauseButton(),
          if (multi) const MaterialDesktopSkipNextButton(),
          const MaterialDesktopVolumeButton(),
          const MaterialDesktopPositionIndicator(),
          const Spacer(),
          tracks,
          const MaterialDesktopFullscreenButton(),
        ],
      );

  MaterialVideoControlsThemeData _mobileTheme(List<Widget> top, Widget tracks, bool multi) => MaterialVideoControlsThemeData(
        topButtonBar: top,
        seekBarPositionColor: OrpheusColors.gold,
        seekBarThumbColor: OrpheusColors.gold,
        buttonBarButtonColor: OrpheusColors.text,
        seekGesture: true,
        volumeGesture: true,
        brightnessGesture: true,
        automaticallyImplySkipNextButton: multi,
        automaticallyImplySkipPreviousButton: multi,
        bottomButtonBar: [
          const MaterialPositionIndicator(),
          const Spacer(),
          tracks,
          const MaterialFullscreenButton(),
        ],
      );
}

String _fmt(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
}

class _SheetHeader extends StatelessWidget {
  final String text;
  const _SheetHeader(this.text);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
        child: Text(text, style: const TextStyle(color: OrpheusColors.dim, fontSize: 13, fontWeight: FontWeight.w600)),
      );
}

class _TrackTile extends StatelessWidget {
  final String text;
  final bool selected;
  final VoidCallback onTap;
  const _TrackTile({required this.text, required this.selected, required this.onTap});
  @override
  Widget build(BuildContext context) => ListTile(
        dense: true,
        title: Text(text),
        trailing: selected ? const Icon(Icons.check, color: OrpheusColors.gold) : null,
        onTap: onTap,
      );
}
