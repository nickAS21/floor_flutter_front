import 'ble_helper.dart';

/// Модель даних мережі / стану Wi-Fi для BL602
class BleWifiNetwork {
  final String ssid;
  final String bssid;
  final int rssi;
  final int channel;
  final int auth;
  final BleWifiState state;
  final String ip;
  final String gw;
  final String mask;

  const BleWifiNetwork({
    required this.ssid,
    required this.bssid,
    required this.rssi,
    required this.channel,
    required this.auth,
    required this.state,
    this.ip = '',
    this.gw = '',
    this.mask = '',
  });

  int get level => rssi;

  factory BleWifiNetwork.fromJson(Map<String, dynamic> json) {
    final rawState = json['state'] as int? ?? 0;

    return BleWifiNetwork(
      ssid: json['ssid'] as String? ?? '',
      bssid: json['bssid'] as String? ?? '',
      rssi: json['rssi'] as int? ?? -100,
      // Підтримуємо і 'chan' з сканування, і 'channel' якщо десь зміниться
      channel: (json['chan'] ?? json['channel']) as int? ?? 0,
      auth: json['auth'] as int? ?? 255,
      state: BleWifiState.fromRaw(rawState),
      // Додаткові поля, які повертає CMD_WIFI_STATE_GET
      ip: json['ip'] as String? ?? '',
      gw: json['gw'] as String? ?? '',
      mask: json['mask'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
    'ssid': ssid,
    'bssid': bssid,
    'rssi': rssi,
    'level': level,
    'channel': channel,
    'auth': auth,
    'state': state.rawValue,
    if (ip.isNotEmpty) 'ip': ip,
    if (gw.isNotEmpty) 'gw': gw,
    if (mask.isNotEmpty) 'mask': mask,
  };
}