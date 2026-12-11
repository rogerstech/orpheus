import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

import 'screens/home.dart';
import 'services/resume.dart';
import 'services/sources.dart';
import 'services/stream_server.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: OrpheusColors.bg,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
    systemNavigationBarColor: OrpheusColors.bg,
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  await Future.wait([
    SourceStore.instance.load(),
    ResumeStore.instance.load(),
    StreamServer.instance.start(),
  ]);
  runApp(const OrpheusApp());
}

class OrpheusApp extends StatelessWidget {
  const OrpheusApp({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = orpheusTheme();
    return MaterialApp(
      title: 'Orpheus',
      debugShowCheckedModeBanner: false,
      theme: theme, // dark only: there is no light theme to switch to
      darkTheme: theme,
      themeMode: ThemeMode.dark,
      color: OrpheusColors.bg,
      home: const HomeScreen(),
    );
  }
}
