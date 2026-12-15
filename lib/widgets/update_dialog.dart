import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/updater.dart';
import '../theme.dart';

/// Check for updates → (newer version) → download with progress → verify → install.
Future<void> showUpdateDialog(BuildContext context) =>
    showDialog<void>(context: context, barrierDismissible: false, builder: (_) => const _UpdateDialog());

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog();
  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

enum _Step { checking, upToDate, available, downloading, installing, error, manual }

class _UpdateDialogState extends State<_UpdateDialog> {
  _Step step = _Step.checking;
  String current = '';
  Release? release;
  double progress = 0;
  String error = '';

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    try {
      current = await Updater.currentVersion();
      final r = await Updater.latest();
      setState(() {
        release = r;
        step = !Updater.isNewer(r.version, current)
            ? _Step.upToDate
            : Updater.assetName == null
                ? _Step.manual
                : _Step.available;
      });
    } catch (e) {
      setState(() {
        step = _Step.error;
        error = e.toString();
      });
    }
  }

  Future<void> _update() async {
    setState(() => step = _Step.downloading);
    try {
      final file = await Updater.download(release!, (p) => setState(() => progress = p));
      setState(() => step = _Step.installing);
      final mustExit = await Updater.install(file);
      if (mustExit) {
        await Future<void>.delayed(const Duration(milliseconds: 400));
        exit(0); // the helper waits for this process, swaps the files and starts the new version
      }
      if (mounted) Navigator.pop(context); // Android: the system installer takes over
    } catch (e) {
      setState(() {
        step = _Step.error;
        error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = release;
    Widget body;
    List<Widget> actions;
    switch (step) {
      case _Step.checking:
        body = const Row(children: [
          SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
          SizedBox(width: 16),
          Text('Checking GitHub for a newer version…'),
        ]);
        actions = [];
      case _Step.upToDate:
        body = Text('You\'re up to date (version $current).');
        actions = [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))];
      case _Step.available:
      case _Step.manual:
        body = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Version ${r!.version} is available (you have $current).', style: const TextStyle(fontWeight: FontWeight.w600)),
          if (r.notes.isNotEmpty) ...[
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: SingleChildScrollView(child: Text(r.notes, style: const TextStyle(color: OrpheusColors.dim))),
            ),
          ],
          if (step == _Step.manual) ...[
            const SizedBox(height: 12),
            const Text('This device can\'t update itself. Download it from:'),
            SelectableText(Updater.releasesPage, style: const TextStyle(color: OrpheusColors.gold)),
          ] else if (Platform.isAndroid) ...[
            const SizedBox(height: 12),
            const Text('Android will ask to install it. The first time, allow Orpheus to install apps.',
                style: TextStyle(color: OrpheusColors.dim, fontSize: 13)),
          ] else ...[
            const SizedBox(height: 12),
            const Text('Orpheus will close, update and reopen by itself.', style: TextStyle(color: OrpheusColors.dim, fontSize: 13)),
          ],
        ]);
        actions = [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Later')),
          if (step == _Step.manual)
            FilledButton(
              onPressed: () {
                Clipboard.setData(const ClipboardData(text: Updater.releasesPage));
                Navigator.pop(context);
              },
              child: const Text('Copy link'),
            )
          else
            FilledButton(onPressed: _update, child: const Text('Update now')),
        ];
      case _Step.downloading:
        body = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Downloading ${r!.version}…'),
          const SizedBox(height: 14),
          LinearProgressIndicator(value: progress > 0 ? progress : null),
          const SizedBox(height: 6),
          Text('${(progress * 100).round()}%', style: const TextStyle(color: OrpheusColors.dim, fontSize: 12)),
        ]);
        actions = [];
      case _Step.installing:
        body = const Row(children: [
          SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
          SizedBox(width: 16),
          Expanded(child: Text('Checked. Installing…')),
        ]);
        actions = [];
      case _Step.error:
        body = Text(error);
        actions = [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))];
    }
    return AlertDialog(title: const Text('Updates'), content: body, actions: actions);
  }
}
