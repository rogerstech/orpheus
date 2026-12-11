import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../models.dart';
import 'smb_hub.dart';

/// A tiny HTTP server on 127.0.0.1 that streams NAS files to the player.
///
/// mpv plays http:// URLs with full seeking, so every NAS file is handed to it as
/// `http://127.0.0.1:<port>/<token>/<sourceId>/<path>`. Range requests become SMB reads
/// at that offset, so seeking jumps straight there without downloading the rest.
/// Only this device can connect, and every URL carries a random per-launch token.
class StreamServer {
  StreamServer._();
  static final instance = StreamServer._();

  static const _chunk = 1 << 20; // 1 MiB per SMB read
  static const _ahead = 3; // reads kept in flight

  HttpServer? _server;
  late final String _token = _randomToken();

  Future<void> start() async {
    if (_server != null) return;
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server!.listen(_handle, onError: (Object e) => debugPrint('stream server: $e'));
  }

  /// URL the player should open for [item].
  String urlFor(MediaItem item) {
    if (item.isLocal) return item.path;
    return urlForPath(item.sourceId!, item.path);
  }

  String urlForPath(String sourceId, String path) {
    final port = _server!.port;
    final encoded = path.split('/').map(Uri.encodeComponent).join('/');
    return 'http://127.0.0.1:$port/$_token/${Uri.encodeComponent(sourceId)}/$encoded';
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    try {
      final segs = req.uri.pathSegments;
      if (segs.length < 3 || segs[0] != _token) {
        res.statusCode = HttpStatus.notFound;
        return await res.close();
      }
      if (req.method != 'GET' && req.method != 'HEAD') {
        res.statusCode = HttpStatus.methodNotAllowed;
        return await res.close();
      }
      final sourceId = segs[1];
      final path = segs.sublist(2).join('/');
      final pool = await SmbHub.instance.pool(sourceId);
      final (handle, size) = await pool.openFileWithSize(path);
      try {
        var start = 0, end = size - 1;
        final range = req.headers.value(HttpHeaders.rangeHeader);
        final m = range == null ? null : RegExp(r'bytes=(\d*)-(\d*)').firstMatch(range);
        if (m != null) {
          if (m[1]!.isEmpty && m[2]!.isNotEmpty) {
            start = size - int.parse(m[2]!); // suffix range: last N bytes
            if (start < 0) start = 0;
          } else {
            start = int.parse(m[1]!.isEmpty ? '0' : m[1]!);
            if (m[2]!.isNotEmpty) end = int.parse(m[2]!).clamp(0, size - 1);
          }
          if (start >= size || start > end) {
            res.statusCode = HttpStatus.requestedRangeNotSatisfiable;
            res.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$size');
            return await res.close();
          }
          res.statusCode = HttpStatus.partialContent;
          res.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$size');
        }
        res.headers
          ..set(HttpHeaders.acceptRangesHeader, 'bytes')
          ..contentLength = end - start + 1
          ..contentType = ContentType.binary;
        res.bufferOutput = false;
        if (req.method == 'HEAD') return await res.close();

        // Keep a few reads in flight so the network never waits on the player.
        var next = start;
        final inflight = <Future<Uint8List>>[];
        void fill() {
          while (inflight.length < _ahead && next <= end) {
            final len = (end - next + 1) < _chunk ? (end - next + 1) : _chunk;
            inflight.add(pool.readFromHandle(handle, offset: next, length: len));
            next += len;
          }
        }

        fill();
        while (inflight.isNotEmpty) {
          final data = await inflight.removeAt(0);
          if (data.isEmpty) break;
          fill();
          res.add(data);
          await res.flush(); // back-pressure: stop reading when the player stops
        }
        await res.close();
      } finally {
        unawaited(pool.closeHandle(handle).catchError((_) {}));
      }
    } on SocketException {
      // The player closed the connection (seek, stop, next track). Normal.
    } on HttpException {
      // Same, reported differently.
    } catch (e) {
      debugPrint('stream error ${req.uri.path}: $e');
      try {
        res.statusCode = HttpStatus.badGateway;
        await res.close();
      } catch (_) {}
    }
  }

  static String _randomToken() {
    final r = Random.secure();
    return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }
}
