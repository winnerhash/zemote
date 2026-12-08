import 'dart:io';

/// Relay V2 terminal socket on VM platforms (Android/Windows/desktop).
///
/// Uses dart:io's native WebSocket so the permessage-deflate extension is
/// negotiated with the relay. The web_socket_channel 3.x stack delegates to
/// package:web_socket, whose hand-rolled upgrade handshake has NO compression
/// support — long-context conversation snapshots (multi-MB base64 JSON)
/// would otherwise transfer uncompressed while the desktop<->relay leg runs
/// compressed (Node ws, perMessageDeflate: true). dart:io falls back to
/// no compression automatically when the relay rejects the extension.
class RelaySocket {
  final WebSocket _socket;

  RelaySocket._(this._socket);

  static Future<RelaySocket> connect(Uri uri) async {
    final socket = await WebSocket.connect(
      uri.toString(),
      compression: CompressionOptions.compressionDefault,
    );
    return RelaySocket._(socket);
  }

  /// Text frames from the relay (single-subscription; one listener per
  /// socket, matching RelayClient's usage).
  Stream<dynamic> get stream => _socket;

  int? get closeCode => _socket.closeCode;

  String? get closeReason => _socket.closeReason;

  /// Sends one text frame.
  void add(String text) => _socket.add(text);

  Future<void> close([int? code, String? reason]) => _socket.close(code, reason);
}
