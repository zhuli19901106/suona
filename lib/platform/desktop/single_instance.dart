import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

/// 桌面单实例：第一个实例监听本地回环端口；后续实例把命令行参数转发过去后退出。
class SingleInstance {
  SingleInstance._(this._server, this.port);

  static const int defaultPort = 47821;

  final ServerSocket _server;
  final int port;
  final StreamController<List<String>> _incoming =
      StreamController<List<String>>.broadcast();

  Stream<List<String>> get incoming => _incoming.stream;

  /// 尝试成为主实例；若端口被占用则返回 null（调用方再尝试 [notifyExisting]）。
  static Future<SingleInstance?> tryAcquire({int port = defaultPort}) async {
    try {
      final server = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        port,
        shared: false,
      );
      final instance = SingleInstance._(server, port);
      server.listen(instance._handleClient);
      return instance;
    } on SocketException {
      return null;
    }
  }

  /// 把启动参数发给已存在的主实例；成功返回 true。
  static Future<bool> notifyExisting(
    List<String> args, {
    int port = defaultPort,
  }) async {
    try {
      final socket = await Socket.connect(
        InternetAddress.loopbackIPv4,
        port,
        timeout: const Duration(seconds: 2),
      );
      socket.add(utf8.encode(jsonEncode(<String, dynamic>{'argv': args})));
      await socket.flush();
      await socket.close();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _handleClient(Socket socket) async {
    final buffer = BytesBuilder(copy: false);
    try {
      await for (final chunk in socket) {
        buffer.add(chunk);
        if (buffer.length > 256 * 1024) break;
      }
      final text = utf8.decode(buffer.takeBytes(), allowMalformed: true);
      final decoded = jsonDecode(text);
      if (decoded is Map && decoded['argv'] is List) {
        final args = (decoded['argv'] as List).whereType<String>().toList(
          growable: false,
        );
        if (!_incoming.isClosed) _incoming.add(args);
      }
    } catch (_) {
      // 忽略非法消息。
    } finally {
      try {
        await socket.close();
      } catch (_) {}
    }
  }

  Future<void> dispose() async {
    await _server.close();
    await _incoming.close();
  }
}
