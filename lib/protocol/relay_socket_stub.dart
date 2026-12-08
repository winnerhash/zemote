import 'package:web_socket_channel/web_socket_channel.dart';

/// Fallback for platforms without dart:io (web builds): keeps the previous
/// web_socket_channel transport. Browser WebSockets negotiate
/// permessage-deflate natively, so the web leg stays compressed on its own.
class RelaySocket {
  final WebSocketChannel _channel;

  RelaySocket._(this._channel);

  static Future<RelaySocket> connect(Uri uri) async {
    final channel = WebSocketChannel.connect(uri);
    await channel.ready;
    return RelaySocket._(channel);
  }

  Stream<dynamic> get stream => _channel.stream;

  int? get closeCode => _channel.closeCode;

  String? get closeReason => _channel.closeReason;

  void add(String text) => _channel.sink.add(text);

  Future<void> close([int? code, String? reason]) =>
      _channel.sink.close(code, reason);
}
