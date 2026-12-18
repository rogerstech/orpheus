import 'package:flutter/material.dart';

/// Back to the start screen (playlists and NAS shares) from anywhere, however deep.
void goHome(BuildContext context) => Navigator.of(context).popUntil((route) => route.isFirst);

/// The little house in every screen's top bar except the start screen itself.
class HomeButton extends StatelessWidget {
  const HomeButton({super.key});

  @override
  Widget build(BuildContext context) =>
      IconButton(tooltip: 'Home', icon: const Icon(Icons.home_rounded), onPressed: () => goHome(context));
}
