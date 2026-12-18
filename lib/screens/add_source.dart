import 'dart:math';

import 'package:dart_smb2/dart_smb2.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../services/playlists.dart';
import '../services/smb_hub.dart';
import '../services/sources.dart';
import '../theme.dart';
import '../widgets/home_button.dart';

/// Add a NAS share: address + login → pick a share → name it.
class AddSourceScreen extends StatefulWidget {
  const AddSourceScreen({super.key});

  @override
  State<AddSourceScreen> createState() => _AddSourceScreenState();
}

class _AddSourceScreenState extends State<AddSourceScreen> {
  final _host = TextEditingController();
  final _user = TextEditingController();
  final _pass = TextEditingController();
  final _domain = TextEditingController();
  final _name = TextEditingController();
  List<String>? _shares;
  String? _share;
  String? _error;
  bool _busy = false;
  bool _showPass = false;

  String _friendly(Object e) {
    if (e is Smb2Exception) {
      return switch (e.type) {
        Smb2ErrorType.auth => 'The NAS refused that user name or password.',
        Smb2ErrorType.connection || Smb2ErrorType.timeout => "Can't reach that address. Check it, and that you're on your home network.",
        _ => e.message,
      };
    }
    return e.toString();
  }

  Future<void> _findShares() async {
    if (_host.text.trim().isEmpty) return setState(() => _error = 'Enter the NAS address first.');
    setState(() {
      _busy = true;
      _error = null;
      _shares = null;
      _share = null;
    });
    try {
      final shares = await SmbHub.shares(
        host: _host.text.trim(),
        user: _user.text.trim().isEmpty ? null : _user.text.trim(),
        password: _pass.text,
        domain: _domain.text.trim().isEmpty ? null : _domain.text.trim(),
      );
      setState(() => _shares = shares);
      if (shares.isEmpty) setState(() => _error = 'Connected, but this login can\'t see any shares.');
    } catch (e) {
      setState(() => _error = _friendly(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final share = _share;
    if (share == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final id = List.generate(8, (_) => Random.secure().nextInt(16).toRadixString(16)).join();
    final source = NasSource(
      id: id,
      name: _name.text.trim().isEmpty ? share : _name.text.trim(),
      host: _host.text.trim(),
      share: share,
      user: _user.text.trim(),
      domain: _domain.text.trim(),
    );
    try {
      await SourceStore.instance.add(source, _pass.text);
      await SmbHub.instance.list(id, ''); // prove it works before closing
      PlaylistStore.instance.sync(); // shared playlists may live on this share
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      await SourceStore.instance.remove(id);
      await SmbHub.instance.forget(id);
      setState(() => _error = _friendly(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Add a NAS share'), actions: const [HomeButton()]),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(padding: const EdgeInsets.all(20), children: [
              TextField(
                controller: _host,
                decoration: const InputDecoration(labelText: 'NAS address', hintText: '192.168.1.50 or nas.local'),
                keyboardType: TextInputType.url,
                autocorrect: false,
              ),
              const SizedBox(height: 12),
              TextField(controller: _user, decoration: const InputDecoration(labelText: 'User name'), autocorrect: false),
              const SizedBox(height: 12),
              TextField(
                controller: _pass,
                obscureText: !_showPass,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: 'Password',
                  suffixIcon: IconButton(
                    icon: Icon(_showPass ? Icons.visibility_off : Icons.visibility),
                    onPressed: () => setState(() => _showPass = !_showPass),
                  ),
                ),
                onSubmitted: (_) => _findShares(),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _domain,
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'Domain (usually leave blank)'),
              ),
              const SizedBox(height: 16),
              FilledButton.tonal(
                onPressed: _busy ? null : _findShares,
                child: const Padding(padding: EdgeInsets.all(10), child: Text('Find shares')),
              ),
              if (_busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Text(_error!, style: const TextStyle(color: OrpheusColors.error)),
                ),
              if (_shares != null && _shares!.isNotEmpty) ...[
                const SizedBox(height: 22),
                const Text('Pick a share', style: TextStyle(color: OrpheusColors.dim, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final s in _shares!)
                    ChoiceChip(
                      label: Text(s),
                      selected: _share == s,
                      onSelected: (_) => setState(() {
                        _share = s;
                        if (_name.text.isEmpty || (_shares!.contains(_name.text))) _name.text = s;
                      }),
                    ),
                ]),
                if (_share != null) ...[
                  const SizedBox(height: 18),
                  TextField(controller: _name, decoration: const InputDecoration(labelText: 'Name in Orpheus')),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _busy ? null : _save,
                    child: const Padding(padding: EdgeInsets.all(10), child: Text('Save')),
                  ),
                ],
              ],
            ]),
          ),
        ),
      ),
    );
  }
}
