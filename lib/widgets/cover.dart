import 'package:flutter/material.dart';

import '../models.dart';
import '../services/audio.dart';
import '../theme.dart';

/// Album art from the song's folder, or a quiet placeholder.
class Cover extends StatelessWidget {
  final MediaItem? item;
  final double size;
  final double radius;
  const Cover({super.key, required this.item, required this.size, this.radius = 8});

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: OrpheusColors.surfaceHigh,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: OrpheusColors.line),
      ),
      child: Icon(Icons.music_note, color: OrpheusColors.goldDim, size: size * 0.45),
    );
    if (item == null) return placeholder;
    return FutureBuilder<String?>(
      future: AudioController.instance.coverFor(item!),
      builder: (context, snap) {
        final url = snap.data;
        if (url == null) return placeholder;
        return ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: Image.network(
            url,
            width: size,
            height: size,
            fit: BoxFit.cover,
            cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
            errorBuilder: (_, _, _) => placeholder,
            frameBuilder: (_, child, frame, _) => frame == null ? placeholder : child,
          ),
        );
      },
    );
  }
}
