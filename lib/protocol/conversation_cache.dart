import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

/// Local conversation-snapshot cache (Relay V2 / Conversation V4).
///
/// Opening a long-context conversation is slow because the desktop must
/// cold-restore the session and ship the tail-window snapshot over the
/// relay. The protocol's watermark resume (`subscribe` with
/// `base: {logEpoch, seq}`) lets a client that already holds a consistent
/// state receive ONLY the deltas since then. This cache persists that
/// state between app launches: the chat page renders the cached rows
/// instantly, subscribes with the cached watermark, and either applies a
/// few deltas (resume) or falls back to a fresh snapshot when the server
/// log has rolled past the watermark — both land through the normal frame
/// path, so a stale cache can never corrupt state.
class ConversationCache {
  /// Cached sessions kept on disk (LRU).
  static const _maxEntries = 16;

  /// Per-session serialized cap; the oldest loaded rows are dropped first
  /// (missing older history is the normal "load older on demand" state).
  static const _maxFileBytes = 1536 * 1024;
  static const _maxRows = 400;

  final Directory baseDir;

  ConversationCache(this.baseDir);

  Directory get _dir {
    final d = Directory(
        '${baseDir.path}${Platform.pathSeparator}conversation_cache');
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  File _file(String key) =>
      File('${_dir.path}${Platform.pathSeparator}$key.json');

  File get _indexFile =>
      File('${_dir.path}${Platform.pathSeparator}index.json');

  static String keyFor(String workspaceKey, String sessionId) =>
      md5.convert(utf8.encode('$workspaceKey\u0000$sessionId')).toString();

  /// Reads a cache entry written by [save]; null when absent/corrupt.
  Map<String, dynamic>? load(String workspaceKey, String sessionId) {
    try {
      final f = _file(keyFor(workspaceKey, sessionId));
      if (!f.existsSync()) return null;
      final decoded = jsonDecode(f.readAsStringSync());
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  /// Persists [entry] (see ConversationState.toCache). Best-effort: cache
  /// failures must never break the conversation itself.
  void save(String workspaceKey, String sessionId, Map<String, dynamic> entry) {
    try {
      final key = keyFor(workspaceKey, sessionId);
      var map = Map<String, dynamic>.from(entry);
      var rows = map['rows'];
      if (rows is! List) return;
      // Size caps: drop the OLDEST loaded rows first — the remaining hole
      // toward older history is the regular load-older-on-demand state.
      while (rows.length > _maxRows ||
          jsonEncode(map).codeUnits.length > _maxFileBytes) {
        if (rows.isEmpty) break;
        rows = rows.sublist(1);
        map = {...map, 'rows': rows};
      }
      _file(key).writeAsStringSync(jsonEncode(map), flush: true);
      _touchIndex(key);
      _pruneIndex();
    } catch (_) {
      // Disk full / permissions — ignore.
    }
  }

  Map<String, dynamic> _readIndex() {
    try {
      if (!_indexFile.existsSync()) return {'entries': <String, int>{}};
      final v = jsonDecode(_indexFile.readAsStringSync());
      return v is Map<String, dynamic> ? v : {'entries': <String, int>{}};
    } catch (_) {
      return {'entries': <String, int>{}};
    }
  }

  void _touchIndex(String key) {
    final index = _readIndex();
    final entries = (index['entries'] as Map?)?.cast<String, dynamic>() ?? {};
    entries[key] = DateTime.now().millisecondsSinceEpoch;
    _indexFile.writeAsStringSync(jsonEncode({'entries': entries}), flush: true);
  }

  void _pruneIndex() {
    final entries = (_readIndex()['entries'] as Map?)?.cast<String, dynamic>() ?? {};
    if (entries.length <= _maxEntries) return;
    final sorted = entries.keys.toList()
      ..sort((a, b) => (entries[a] as num? ?? 0).compareTo(entries[b] as num? ?? 0));
    for (final key in sorted.take(entries.length - _maxEntries)) {
      entries.remove(key);
      try {
        _file(key).deleteSync();
      } catch (_) {}
    }
    try {
      _indexFile.writeAsStringSync(jsonEncode({'entries': entries}), flush: true);
    } catch (_) {}
  }
}
