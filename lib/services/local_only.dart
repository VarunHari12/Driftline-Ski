import 'dart:io';

/// Installed in both Dart entry points before creating any HTTP client.
/// The native application only accepts direct camera sockets. In particular
/// no deferred request, DNS lookup, proxy, redirect or stored URL can reach
/// the internet through Dart HTTP. Friends uses separate private UDP sockets.
final class LocalOnly extends HttpOverrides {
  static bool _active = false;
  static bool get active => _active;
  static void install() {
    HttpOverrides.global = LocalOnly();
    _active = true;
  }

  static bool camera(Uri u) =>
      u.scheme == 'http' &&
      u.userInfo.isEmpty &&
      (u.host == '10.5.5.9' && u.port == 8080 ||
          u.host == '192.168.42.1' && u.port == 80);
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    client.findProxy = (_) => 'DIRECT';
    client.connectionFactory = (url, proxy, port) async {
      if (proxy != null || !camera(url)) {
        throw const SocketException(
          'Offline edition: hosted network requests disabled',
        );
      }
      return Socket.startConnect(InternetAddress(url.host), url.port);
    };
    return client;
  }
}
