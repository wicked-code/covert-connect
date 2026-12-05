import 'dart:io';

import 'package:covert_connect/src/rust/api/service.dart';
import 'package:covert_connect/src/rust/api/wrappers.dart';
import 'package:covert_connect/src/services/android_vpn.dart';
import 'package:covert_connect/src/services/router_service.dart';

class RouterServiceImpl implements RouterServiceBase {
  static Future<RouterServiceBase> create() async {
    final router = RouterServiceImpl();
    await router.init();
    return router;
  }

  final router = ClientService();
  bool _disposed = false;

  Future<void> init() async {
    await router.start();
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;

    try {
      await router.shutdown();
    } finally {
      router.dispose();
    }
  }

  @override
  Future<ClientState> getState() => router.getState();

  @override
  Future<ClientStatus> getStatus() => router.getStatus();

  @override
  Future<void> setState(ClientState state) async {
    if (Platform.isAndroid && state != ClientState.off) {
      if (!await AndroidVpn.prepare()) {
        return; // VPN permission denied, keep the current state
      }
      // Android needs to restart VPN whenever the VPN app list changes
      // If the VPN is running and the desired state changes, restart the VPN to apply the new app list
      final current = await router.getState();
      if (current != ClientState.off && current != state) {
        await router.setState(state: ClientState.off);
      }
    }
    await router.setState(state: state);
  }

  Future<void> _changeVpnApps(Future<void> Function() change) async {
    final state = Platform.isAndroid ? await router.getState() : ClientState.off;
    await change();
    if (state != ClientState.off) {
      await router.setState(state: ClientState.off);
      await router.setState(state: state);
    }
  }

  @override
  Future<void> setServerEnabled(String host, bool value) async {
    await _changeVpnApps(() => router.setServerEnabled(host: host, value: value));
  }

  @override
  Future<ProtocolConfig> getServerProtocol(String host, String key) async {
    return router.getServerProtocol(server: host, key: key);
  }

  @override
  Future<List<String>> getDomains() {
    return router.getDirectDomains();
  }

  @override
  Future<List<String>> getApps() {
    return router.getDirectApps();
  }

  @override
  Future<void> setDomain(String domain, String serverHost) async {
    await router.setDomain(domain: domain, serverHost: serverHost);
  }

  @override
  Future<void> removeDomain(String domain) async {
    await router.removeDomain(domain: domain);
  }

  @override
  Future<void> setApp(String app, String serverHost) async {
    await _changeVpnApps(() => router.setApp(app: app, serverHost: serverHost));
  }

  @override
  Future<void> setApps(List<String> apps, String serverHost) async {
    await _changeVpnApps(() async {
      for (final app in apps) {
        await router.setApp(app: app, serverHost: serverHost);
      }
    });
  }

  @override
  Future<void> removeApp(String app) async {
    await _changeVpnApps(() => router.removeApp(app: app));
  }

  @override
  Future<bool> checkDomain(String domain) {
    return ClientService.checkDomain(domain: domain);
  }

  @override
  Future<void> addServer(ServerConfig config) async {
    await router.addServer(config: config);
  }

  @override
  Future<void> updateServer(String origHost, ServerConfig newConfig) async {
    await router.updateServer(origHost: origHost, newConfig: newConfig);
  }

  @override
  Future<void> deleteServer(String host) async {
    await router.deleteServer(host: host);
  }

  @override
  Future<int> getTTFB(String server, String domain) async {
    return router.getTtfb(server: server, domain: domain);
  }

  @override
  Future<List<LogLine>> getLog(BigInt? start, BigInt? end, int limit) =>
      router.getLog(start: start, end: end, limit: BigInt.from(limit));
}
