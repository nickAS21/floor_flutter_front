import 'dart:convert';
import 'dart:typed_data';

class BleHelperBl602 {
  // === CLI КОМАНДИ BL602 ===
  static const String cmdWifiScan = "wifi_scan\r\n";
  static const String cmdReboot = "reboot\r\n";
  static const String cmdReset = "reset\r\n";
  static const String cmdStaInfo = "wifi_sta_info\r\n";
  static const String cmdStaState = "wifi_sta_get_state\r\n";
  static const String cmdWifiConnectStr = "wifi_sta_connect";
  static const String bleSetDeviceName = "ble_set_device_name";

  static String cmdWifiConnect(String ssid, String pass) =>
      "$cmdWifiConnectStr $ssid $pass\r\n";

  static String cmdSetDeviceName(String name) =>
      "$bleSetDeviceName ${name.length}$name\r\n";

  static Uint8List buildWifiCredentialsPayload(String ssid, String pass) =>
      Uint8List.fromList(utf8.encode(cmdWifiConnect(ssid, pass)));

  static Uint8List buildRebootCommand() =>
      Uint8List.fromList(utf8.encode(cmdReboot));
}