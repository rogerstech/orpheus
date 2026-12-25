import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

import 'screens/home.dart';
import 'services/file_open.dart';
import 'services/nas_path.dart';
import 'services/playlists.dart';
import 'services/resume.dart';
import 'services/sources.dart';
import 'services/stream_server.dart';
import 'theme.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: OrpheusColors.bg,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
    systemNavigationBarColor: OrpheusColors.bg,
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  await SourceStore.instance.load(); // playlists match songs to the shares added here
  await NasPath.refresh(); // mapped drives / mounts, so playlists save NAS paths
  await Future.wait([
    PlaylistStore.instance.load(),
    ResumeStore.instance.load(),
    StreamServer.instance.start(),
  ]);
  FileOpen.instance.init(args);
  runApp(const OrpheusApp());
  WidgetsBinding.instance.addPostFrameCallback((_) => FileOpen.instance.ready());
  FileOpen.instance.registerWindows(); // no-op off Windows; doesn't block startup
  // shared playlists: fetch now and whenever the app comes back to the front
  PlaylistStore.instance.sync();
  _lifecycle = AppLifecycleListener(onResume: () async {
    await NasPath.refresh();
    await PlaylistStore.instance.sync();
  });
}

// ignore: unused_element
AppLifecycleListener? _lifecycle;

class OrpheusApp extends StatelessWidget {
  const OrpheusApp({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = orpheusTheme();
    return MaterialApp(
      title: 'Orpheus',
      navigatorKey: FileOpen.instance.navigatorKey,
      debugShowCheckedModeBanner: false,
      theme: theme, // dark only: there is no light theme to switch to
      darkTheme: theme,
      themeMode: ThemeMode.dark,
      color: OrpheusColors.bg,
      home: const HomeScreen(),
    );
  }
}
