import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'ble_wifi_network.dart';

/// Команди BLE-протоколу (1:1 з C-enum у прошивці)
enum BleCmd {
  CMD_ACK(0),
  CMD_SET_SEC_MODE(1),
  CMD_SET_OP_MODE(2),
  CMD_CONNECT_WIFI(3),
  CMD_DISCONNECT_WIFI(4),
  CMD_GET_WIFI_STATUS(5),
  CMD_DEAUTHENTICATE(6),
  CMD_GET_VERSION(7),
  CMD_CLOSE_CONNECTION(8),
  CMD_WIFI_SCAN(9),
  CMD_DATA_GET_PREPARE(10),
  CMD_WIFI_DATA_GET(11),
  CMD_PROV_STOP(12),
  CMD_WIFI_STATE_GET(13),
  CMD_BLE_DATA_GET(14),
  CMD_RS485_DATA_GET(15);

  final int rawValue;
  const BleCmd(this.rawValue);
}

/// Типи даних/полів BLE-протоколу (1:1 з C-enum у прошивці)
enum BleData {
  DATA_ACK(0x00),
  DATA_STA_WIFI_BSSID(0x01),
  DATA_STA_WIFI_SSID(0x02),
  DATA_STA_WIFI_PASSWORD(0x03),
  DATA_SOFTAP_WIFI_SSID(0x04),
  DATA_SOFTAP_WIFI_PASSWORD(0x05),
  DATA_SOFTAP_MAX_CONNECTION_COUNT(0x06),
  DATA_SOFTAP_AUTH_MODE(0x07),
  DATA_SOFTAP_CHANNEL(0x08),
  DATA_USERNAME(0x09),
  DATA_CA_CERTIFICATION(0x0A),
  DATA_CLIENT_CERTIFICATION(0x0B),
  DATA_SERVER_CERTIFICATION(0x0C),
  DATA_CLIENT_PRIVATE_KEY(0x0D),
  DATA_SERVER_PRIVATE_KEY(0x0E),
  DATA_WIFI_CONNECTION_STATE(0x0F),
  DATA_VERSION(0x10),
  DATA_WIFI_LIST(0x11),
  DATA_ERROR(0x12),
  DATA_CUSTOM_DATA(0x13),
  DATA_BLE_LIST(0x14),
  DATA_RS485_LIST(0x15);

  final int rawValue;
  const BleData(this.rawValue);
}

/// Стани Wi-Fi підключення Ble NODE
enum BleWifiState {
  WIFI_STATE_UNKNOWN(0x00),
  WIFI_STATE_IDLE(0x01),
  WIFI_STATE_CONNECTING(0x02),
  WIFI_STATE_CONNECTED_IP_GETTING(0x03),
  WIFI_STATE_CONNECTED_IP_GOT(0x04),
  WIFI_STATE_DISCONNECT(0x05),
  WIFI_STATE_WITH_AP_IDLE(0x11),
  WIFI_STATE_WITH_AP_CONNECTING(0x12),
  WIFI_STATE_WITH_AP_CONNECTED_IP_GETTING(0x13),
  WIFI_STATE_WITH_AP_CONNECTED_IP_GOT(0x14),
  WIFI_STATE_WITH_AP_DISCONNECT(0x15),
  WIFI_STATE_IFDOWN(0x06),
  WIFI_STATE_SNIFFER(0x07),
  WIFI_STATE_PSK_ERROR(0x08),
  WIFI_STATE_NO_AP_FOUND(0x09);

  final int rawValue;
  const BleWifiState(this.rawValue);

  factory BleWifiState.fromRaw(int value) {
    return BleWifiState.values.firstWhere(
          (e) => e.rawValue == value,
      orElse: () => BleWifiState.WIFI_STATE_UNKNOWN,
    );
  }

  bool get isConnected =>
      this == BleWifiState.WIFI_STATE_CONNECTED_IP_GOT ||
          this == BleWifiState.WIFI_STATE_WITH_AP_CONNECTED_IP_GOT;

  bool get isErrorPwd => this == BleWifiState.WIFI_STATE_PSK_ERROR;
  bool get isErrorNoAp => this == BleWifiState.WIFI_STATE_NO_AP_FOUND;
}

class BleHelper {
  static const int BLE_TYPE_CMD = 0x00;
  static const int BLE_TYPE_DATA = 0x01;
  static const int BLE_CTRL_TYPE_BIT = 4;
  static const int BLE_CTRL_TYPE_MASK = 0x30;

  static const String BASE_UUID_HOST_SERVER = "FFFF";
  static const String BASE_UUID_HOST_NOTIFY = "FF02";
  static const String BASE_UUID_HOST_WRITE = "FF01";
  static const int WIFI_SCAN_ITEMS_MAX = 50;

  static const String BLUEZ_SERVICE = "org.bluez";
  static const String BLUEZ_DEVICE_INTERFACE = "org.bluez.Device1";
  static const String BLUEZ_GATT_CHAR_INTERFACE = "org.bluez.GattCharacteristic1";
  static const String BLUEZ_PROPERTIES_INTERFACE = "org.freedesktop.DBus.Properties";
  static const String BLUEZ_OBJECT_MANAGER_INTERFACE = "org.freedesktop.DBus.ObjectManager";

  static int buildProtocolCtrl(int type) =>
      (type << BLE_CTRL_TYPE_BIT) & BLE_CTRL_TYPE_MASK;

  /// Універсальний конструктор DATA-пакетів (PROTOCOL_EVENT_DATA = 0x01)
  static Uint8List buildDataPacket(BleData dataType, String value) {
    final bytes = utf8.encode('$value\x00');
    final packet = Uint8List(18 + bytes.length);

    packet[0] = buildProtocolCtrl(BLE_TYPE_DATA);
    packet[4] = bytes.length & 0xFF;
    packet[5] = (bytes.length >> 8) & 0xFF;
    packet[6] = 11 + bytes.length;
    packet[16] = bytes.length & 0xFF;
    packet[17] = dataType.rawValue;
    packet.setRange(18, 18 + bytes.length, bytes);
    return packet;
  }

  /// Універсальний конструктор CMD-пакетів (PROTOCOL_EVENT_CMD = 0x00)
  static Uint8List buildCommandPacket(int commandId) {
    final packet = Uint8List(21);

    packet[0] = buildProtocolCtrl(BLE_TYPE_CMD);
    packet[4] = 0x04;
    packet[6] = 0x0E;
    packet[16] = commandId & 0xFF;
    return packet;
  }

  static Uint8List buildWifiSsidPacket(String ssid) =>
      buildDataPacket(BleData.DATA_STA_WIFI_SSID, ssid);

  static Uint8List buildWifiPasswordPacket(String password) =>
      buildDataPacket(BleData.DATA_STA_WIFI_PASSWORD, password);

  static Uint8List buildSettingsPayload(String jsonPayload) =>
      buildDataPacket(BleData.DATA_CUSTOM_DATA, jsonPayload);

  static Uint8List buildWifiScanCommand() =>
      buildCommandPacket(BleCmd.CMD_WIFI_SCAN.rawValue);

  static Uint8List buildWifiDataGetCommand() =>
      buildCommandPacket(BleCmd.CMD_WIFI_DATA_GET.rawValue);

  static Uint8List buildBleDataGetCommand() =>
      buildCommandPacket(BleCmd.CMD_BLE_DATA_GET.rawValue);

  static Uint8List buildRs485DataGetCommand() =>
      buildCommandPacket(BleCmd.CMD_RS485_DATA_GET.rawValue);

  static Uint8List buildWifiConnectSetCommand() =>
      buildCommandPacket(BleCmd.CMD_CONNECT_WIFI.rawValue);

  static Uint8List buildWifiStateGetCommand() =>
      buildCommandPacket(BleCmd.CMD_WIFI_STATE_GET.rawValue);

  static Map<String, dynamic>? extractJsonPayload(Uint8List response, String tag) {
    if (response.length < 18) return null;

    final payloadLength = response[4] | (response[5] << 8);
    const jsonStart = 18;

    if (payloadLength <= 0 || response.length < jsonStart + payloadLength) {
      return null;
    }

    try {
      final jsonString = utf8.decode(
        response.sublist(jsonStart, jsonStart + payloadLength),
      );
      final decoded = jsonDecode(jsonString);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
    } catch (e) {
      debugPrint('[BLE][$tag][PARSE_ERROR] $e');
    }
    return null;
  }

  static BleWifiNetwork? parseWifiDataResponse(Uint8List data) {
    final decoded = extractJsonPayload(data, 'WIFI_SCAN');
    return decoded == null ? null : BleWifiNetwork.fromJson(decoded);
  }

  static BleWifiNetwork? parseWifiStateResponse(Uint8List response) {
    final decoded = extractJsonPayload(response, 'WIFI_STATE');
    return decoded == null ? null : BleWifiNetwork.fromJson(decoded);
  }


}