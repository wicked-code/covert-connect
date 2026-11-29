import 'package:flutter/services.dart';

/// Android VPN consent. The VPN service itself is started and stopped by the Rust client.
class AndroidVpn {
  static const _channel = MethodChannel('covert_connect/vpn');

  /// Shows the system VPN consent dialog if permission isn't granted yet. Returns true when granted.
  static Future<bool> prepare() async => await _channel.invokeMethod<bool>('prepare') ?? false;
}
