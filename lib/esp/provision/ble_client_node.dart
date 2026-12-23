import 'dart:async';
import 'dart:typed_data';
import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';

import '../../page/usr_wifi/info/data_usr_wifi_info.dart';
import '../../page/usr_wifi/provision/client/connect_interface_type.dart';
import '../../page/usr_wifi/provision/client/usr_client.dart';
import '../../page/usr_wifi/provision/client/usr_client_node_type.dart';
import '../info/data_esp_bms_info.dart';
import 'ble_helper_bl602.dart';
import 'ble_helper.dart';

class BleClientNode implements UsrClient {
  UsrClientNodeType deviceType;

  Future<List<DataEspBmsInfo>> scanBleTargetDevices() async {
    final result = <DataEspBmsInfo>[];
    if (!await _startBleNotifications()) return result;

    try {
      for (var i = 0; i < BleHelper.WIFI_SCAN_ITEMS_MAX; i++) {
        _resetNotifyCompleter();

        final cmd = BleHelper.buildBleDataGetCommand();
        if (!await _writeToNodeCharacteristic(cmd)) break;

        final resp = await _readFromBleCharacteristic();
        if (resp.isEmpty) break;

        final jsonMap = BleHelper.extractJsonPayload(resp, 'BLE_LIST');
        if (jsonMap == null || jsonMap.isEmpty) {
          if (result.isEmpty) {
            await Future.delayed(const Duration(milliseconds: 300));
            continue; // <-- тут замість break
          }
          break;
        }

        result.add(
          DataEspBmsInfo(
            mac: (jsonMap['mac'] ?? '').toString(),
            name: (jsonMap['name'] ?? '').toString(),
            interfaceType: ConnectInterfaceType.ble,
          ),
        );
        await Future.delayed(const Duration(milliseconds: 200));
      }
      return result;
    } finally {
      await _stopBleNotifications();
    }
  }

  Future<List<DataEspBmsInfo>> scanRs485TargetDevices() async {
    final result = <DataEspBmsInfo>[];
    if (!await _startBleNotifications()) return result;

    try {
      for (var i = 0; i < BleHelper.WIFI_SCAN_ITEMS_MAX; i++) {
        _resetNotifyCompleter();

        final cmd = BleHelper.buildRs485DataGetCommand();
        if (!await _writeToNodeCharacteristic(cmd)) break;

        final resp = await _readFromBleCharacteristic();
        if (resp.isEmpty) break;

        final jsonMap = BleHelper.extractJsonPayload(resp, 'RS485_LIST');
        if (jsonMap == null || jsonMap.isEmpty) {
          if (result.isEmpty) {
            await Future.delayed(const Duration(milliseconds: 300));
            continue; // <-- тут замість break
          }
          break;
        }

        final rawAddr = jsonMap['addr'] ?? jsonMap['addressRs485'];
        final addr = rawAddr is int ? rawAddr : int.tryParse('$rawAddr') ?? 1;

        result.add(
          DataEspBmsInfo(
            mac: (jsonMap['mac'] ?? '').toString(),
            name: (jsonMap['name'] ?? 'Daren-RS485-1').toString(),
            interfaceType: ConnectInterfaceType.rs485,
            addressRs485: addr,
          ),
        );
        await Future.delayed(const Duration(milliseconds: 200));
      }
      return result;
    } finally {
      await _stopBleNotifications();
    }
  }

  DBusClient? _notifyClient;
  StreamSubscription<DBusSignal>? _notifySubscription;
  Completer<Uint8List>? _notifyCompleter;
  String? _notifyCharPath;

  BleClientNode({this.deviceType = UsrClientNodeType.bl602});

  @override
  String? mac;

  @override
  String? ssidName;

  /// Список знайдених кінцевих девайсів (BMS по BLE та RS485)
  List<DataEspBmsInfo> bmsList = [];

  /// Вибраний кінцевий пристрій з списку bmsList
  DataEspBmsInfo? selectedBms;

  @override
  Future<String?> getMacAddress() async {
    try {
      return mac;
    } catch (e) {
      debugPrint("BLE getMacAddress Error: $e");
      return null;
    }
  }

  /// Сканування Wi-Fi мереж через BLE D-Bus
  Future<List<Map<String, dynamic>>> getScanResults() async {
    try {
      return await _getScanResultsViaNotify();
    } catch (e, stackTrace) {
      debugPrint('[BLE][WIFI_SCAN][ERROR], error=$e');
      debugPrintStack(stackTrace: stackTrace);
      throw StateError('Не вдалося надіслати для Ble Node -> CMD_WIFI_SCAN, error=$e');
    }
  }

  Future<List<Map<String, dynamic>>> _getScanResultsViaNotify() async {
    final scanCommand = BleHelper.buildWifiScanCommand();

    debugPrint('КРОК 5.3: [BLE_NODE_BL602][CMD_WIFI_SCAN] -> (9) - START');
    // TODO Debug
    final cmdId = scanCommand.length > 16 ? scanCommand[16] : -1;
    final ctrl = scanCommand.isNotEmpty ? scanCommand[0] : -1;
    debugPrint(
      'Debug КРОК 5.3.0.1: [BLE][TX][SCAN] ctrl=0x${ctrl.toRadixString(16).padLeft(2, '0')} '
          'cmd=$cmdId len=${scanCommand.length} '
          'hex=${scanCommand.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ')}',
    );

    if (!await _startBleNotifications()) {
      throw StateError('Не вдалося запустити BLE Notifications (FF02).');
    }

    try {
      if (!await _writeToNodeCharacteristic(scanCommand)) {
        throw StateError('Не вдалося надіслати CMD_WIFI_SCAN то BLE_NODE_BL602.');
      }

      await Future.delayed(const Duration(milliseconds: 7000));

      final networks = <Map<String, dynamic>>[];
      final seenBssids = <String>{};

    for (var i = 0; i < BleHelper.WIFI_SCAN_ITEMS_MAX; i++) {
      _resetNotifyCompleter();

      final command = BleHelper.buildWifiDataGetCommand();
      // TODO Debug
      debugPrint(
        'Debug КРОК 5.3.0.2: [BLE][TX][DATA_GET#$i] cmd=${command.length > 16 ? command[16] : -1} '
            'hex=${command.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ')}',
      );
      if (!await _writeToNodeCharacteristic(command)) {
      debugPrint('[BLE_NODE][WIFI_SCAN][ABORT] Запис не вдався. Зупинка циклу.');
        break;
      }

      final response = await _readFromBleCharacteristic();
      if (response.isEmpty) {
        break;
      }

      final networkModel = BleHelper.parseWifiDataResponse(response);
      if (networkModel == null || networkModel.ssid.isEmpty) {
        if (networks.isEmpty) {
          await Future.delayed(const Duration(milliseconds: 300));
          continue; // <-- тут замість break
        }
        break;
      }

      final key = networkModel.bssid.isNotEmpty ? networkModel.bssid : networkModel.ssid;
      if (seenBssids.add(key)) {
      networks.add(networkModel.toJson());
      }

      await Future.delayed(const Duration(milliseconds: 200));
    }

    debugPrint(
    'КРОК 5.4: [BLE_NODE_BL602][CMD_WIFI_SCAN] -> (9) - RESULT, networks=${networks.length}',
    );

      return networks;
    } finally {
      await _stopBleNotifications();
    }
  }
  // Future<List<Map<String, dynamic>>> _getEspMiniScanResultsViaNotify() async {
  //   final deviceMac = mac;
  //   if (deviceMac == null || deviceMac.isEmpty) {
  //     throw StateError('BLE MAC-адреса не задана.');
  //   }
  //
  //   final devicePath =
  //       '/org/bluez/hci0/dev_${deviceMac.replaceAll(':', '_').toUpperCase()}';
  //
  //   debugPrint('КРОК 5.3.1: [BLE_NODE_ESP][CMD_WIFI_SCAN] -> (9) - START');
  //   await _stopBleNotifications();
  //   final client = DBusClient.system();
  //   _notifyClient = client;
  //
  //   final charPath = await _findCharacteristicPath(
  //     client,
  //     devicePath,
  //     forWrite: true,
  //   );
  //   if (charPath == null) {
  //     await _stopBleNotifications();
  //     throw StateError('Характеристику notify для ESP не знайдено.');
  //   }
  //
  //   _notifyCharPath = charPath;
  //   final buffer = StringBuffer();
  //   final done = Completer<List<Map<String, dynamic>>>();
  //
  //   final stream = DBusSignalStream(
  //     client,
  //     sender: 'org.bluez',
  //     interface: 'org.freedesktop.DBus.Properties',
  //     name: 'PropertiesChanged',
  //     path: DBusObjectPath(charPath),
  //   );
  //
  //   _notifySubscription = stream.listen((signal) {
  //     if (done.isCompleted) return;
  //     if (signal.values.length < 2) {
  //       debugPrint('[BLE_ESP][NOTIFY][DBG] short signal values=${signal.values.length}');
  //       return;
  //     }
  //     final iface = signal.values[0];
  //     final propsVal = signal.values[1];
  //     if (iface is! DBusString ||
  //         iface.value != 'org.bluez.GattCharacteristic1' ||
  //         propsVal is! DBusDict) {
  //       debugPrint('[BLE_ESP][NOTIFY][DBG] skip iface=$iface propsType=${propsVal.runtimeType}');
  //       return;
  //     }
  //
  //     final rawVal = propsVal.mapStringVariant()['Value'];
  //     final arr = rawVal is DBusVariant ? rawVal.value : rawVal;
  //     if (arr is! DBusArray) return;
  //
  //     final bytes = <int>[];
  //     for (final item in arr.children) {
  //       if (item is! DBusByte) return;
  //       bytes.add(item.value);
  //     }
  //     if (bytes.isEmpty) return;
  //
  //     buffer.write(utf8.decode(bytes, allowMalformed: true));
  //     final raw = buffer.toString();
  //     final start = raw.indexOf('{');
  //     final end = raw.lastIndexOf('}');
  //     if (start == -1 || end <= start) return;
  //
  //     try {
  //       final decoded = jsonDecode(raw.substring(start, end + 1));
  //       if (decoded is Map<String, dynamic>) {
  //         final wifiRaw = (decoded['wifiList'] as List?) ?? const [];
  //         done.complete(
  //           wifiRaw
  //               .whereType()
  //               .map((e) => Map<String, dynamic>.from(e))
  //               .toList(),
  //         );
  //       }
  //     } catch (_) {
  //       // Неповний JSON — чекаємо наступний notify
  //     }
  //   });
  //
  //   final charObj = DBusRemoteObject(
  //     client,
  //     name: 'org.bluez',
  //     path: DBusObjectPath(charPath),
  //   );
  //
  //   try {
  //     await charObj.callMethod('org.bluez.GattCharacteristic1', 'StartNotify', []);
  //
  //     final scanCmd = Uint8List.fromList('SCAN'.codeUnits);
  //     if (!await _writeToEspMiniCharacteristic(scanCmd)) {
  //       throw StateError('Не вдалося надіслати SCAN на ESP.');
  //     }
  //
  //     final networks = await done.future.timeout(const Duration(seconds: 25));
  //     debugPrint(
  //       'КРОК 5.4.1: [BLE_NODE_ESP][CMD_WIFI_SCAN] -> (9) - RESULT, networks=${networks.length}',
  //     );
  //     return networks;
  //   } on TimeoutException {
  //     return const [];
  //   } finally {
  //     await _stopBleNotifications();
  //   }
  // }

  /// Підключення до BLE Node та пошук GATT-характеристики за UUID
  Future<String?> _findCharacteristicPath(
      DBusClient client,
      String devicePath, {
        bool forWrite = true,
      }) async {
    const deviceInterface = 'org.bluez.Device1';
    const propertiesInterface = 'org.freedesktop.DBus.Properties';
    const characteristicInterface = 'org.bluez.GattCharacteristic1';

    final targetUuid = (forWrite ? BleHelper.BASE_UUID_HOST_WRITE : BleHelper.BASE_UUID_HOST_NOTIFY).toLowerCase();

    final deviceMac = devicePath.split('dev_').last.replaceAll('_', ':');

    final deviceObject = DBusRemoteObject(
      client,
      name: 'org.bluez',
      path: DBusObjectPath(devicePath),
    );

    final objectManager = DBusRemoteObject(
      client,
      name: 'org.bluez',
      path: DBusObjectPath('/'),
    );

    Future<bool?> getConnected() async {
      try {
        final result = await deviceObject.callMethod(
          propertiesInterface,
          'Get',
          [
            const DBusString(deviceInterface),
            const DBusString('Connected'),
          ],
        );

        if (result.returnValues.isEmpty) {
          return null;
        }

        final variant = result.returnValues.first;
        if (variant is DBusVariant && variant.value is DBusBoolean) {
          return (variant.value as DBusBoolean).value;
        }
      } catch (e) {
        if (e.toString().contains('UnknownObject')) {
          // TODO Debug
          debugPrint('Debug КРОК 5.3.0.4: [BLE][GATT][DUMP] MAC=$deviceMac target=$targetUuid — характеристик не знайдено');
          throw StateError('Пристрій $deviceMac зник з Bluetooth-ефіру (UnknownObject).');
        }
        debugPrint('[BLE][PROPERTY][ERROR] MAC=$deviceMac, property=Connected, error=$e');
      }

      return null;
    }

    // 1. ПЕРЕВІРКА ТА ВСТАНОВЛЕННЯ З'ЄДНАННЯ
    var connected = await getConnected() ?? false;

    if (!connected) {
      debugPrint('КРОК 5.3.1 [BLE][CONNECT] MAC=$deviceMac: підключення...');

      try {
        await deviceObject.callMethod(
          deviceInterface,
          'Connect',
          [],
        );
      } catch (e) {
        final errStr = e.toString();
        debugPrint('[BLE][CONNECT][ERROR] MAC=$deviceMac, result=$errStr');

        if (!errStr.contains('InProgress')) {
          throw Exception('Не вдалося ініціювати BLE-з`єднання ($deviceMac): $e');
        }
      }
    }

    final connectDeadline = DateTime.now().add(const Duration(seconds: 10));
    while (DateTime.now().isBefore(connectDeadline)) {
      connected = await getConnected() ?? false;
      if (connected) {
        break;
      }
      await Future.delayed(const Duration(milliseconds: 300));
    }

    if (!connected) {
      debugPrint('[BLE][CONNECT][ERROR] MAC=$deviceMac: тайм-аут підключення.');
      throw TimeoutException('Тайм-аут підключення до BLE Node ($deviceMac). Пристрій вимкнено або поза зоною.');
    }

    // 2. ПОШУК GATT-ХАРАКТЕРИСТИКИ
    final discoveryDeadline = DateTime.now().add(const Duration(seconds: 10));

    while (DateTime.now().isBefore(discoveryDeadline)) {
      connected = await getConnected() ?? false;

      if (!connected) {
        throw StateError('BLE-з`єднання з $deviceMac раптово втрачено під час пошуку характеристики.');
      }

      try {
        final managedObjects = await objectManager.callMethod(
          'org.freedesktop.DBus.ObjectManager',
          'GetManagedObjects',
          [],
        );

        if (managedObjects.returnValues.isNotEmpty) {
          final objectsMap = managedObjects.returnValues.first as DBusDict;

          for (final entry in objectsMap.children.entries) {
            final objectPath = (entry.key as DBusObjectPath).value;

            if (!objectPath.startsWith('$devicePath/')) {
              continue;
            }

            final interfaces = entry.value as DBusDict;
            final characteristicValue =
            interfaces.children[const DBusString(characteristicInterface)];

            if (characteristicValue is! DBusDict) {
              continue;
            }

            final uuidValue = characteristicValue.children[const DBusString('UUID')];

            if (uuidValue is! DBusVariant || uuidValue.value is! DBusString) {
              continue;
            }

            final uuid = (uuidValue.value as DBusString).value.toLowerCase();

            if (uuid == targetUuid|| uuid.startsWith('0000$targetUuid')) {
              return objectPath;
            }
          }
        }
      } catch (e, stackTrace) {
        debugPrint('[BLE][GATT][DISCOVERY][ERROR] MAC=$deviceMac, UUID=$targetUuid, error=$e');
        debugPrintStack(stackTrace: stackTrace);
      }

      await Future.delayed(const Duration(milliseconds: 300));
    }

    // TODO Debug

    throw StateError('Характеристику $targetUuid не знайдено на пристрої $deviceMac.');
  }
  /// Очікування байтів із BLE GATT-характеристики FF02 через Notifications
  Future<Uint8List> _readFromBleCharacteristic() async {
    final deviceMac = mac;

    if (deviceMac == null || deviceMac.isEmpty) {
      debugPrint('[BLE][READ][ERROR] MAC-адреса пристрою не задана.');
      return Uint8List(0);
    }

    final completer = _notifyCompleter;

    if (completer == null) {
      debugPrint(
        '[BLE][READ][ERROR] MAC=$deviceMac, UUID=${BleHelper.BASE_UUID_HOST_NOTIFY}: '
            'Notifications не запущені.',
      );
      return Uint8List(0);
    }

    try {
      final bytes = await completer.future.timeout(
        const Duration(seconds: 20),
        onTimeout: () {
          debugPrint(
            '[BLE][NOTIFY][TIMEOUT] '
                'MAC=$deviceMac, UUID=${BleHelper.BASE_UUID_HOST_NOTIFY}: '
                'відповідь не отримано за 20 секунд.',
          );
          return Uint8List(0);
        },
      );

      debugPrint(
        '[BLE][READ][OK] MAC=$deviceMac, UUID=${BleHelper.BASE_UUID_HOST_NOTIFY}, '
            'bytes=${bytes.length}, '
            'hex=${bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ')}',
      );

      return bytes;
    } catch (e, stackTrace) {
      debugPrint(
        '[BLE][READ][ERROR] MAC=$deviceMac, UUID=${BleHelper.BASE_UUID_HOST_NOTIFY}, error=$e',
      );
      debugPrintStack(stackTrace: stackTrace);
      return Uint8List(0);
    }
  }

  @override
  Future<void> onSaveUpdate({
    required String targetSsid,
    required String targetBssid,
    required String targetPass,
    required String moduleSsid,
    required String ipA,
    required int portA,
    required String ipB,
    required int portB,
    required int bitrate,
    bool isRs485Enabled = true,
  }) async {
    // 1. Запуск сповіщень FF02 (строго по mac)
    if (!await _startBleNotifications()) {
      throw Exception('Не вдалося запустити BLE Notifications (FF02).');
    }

    // 2. Передача Target Wi-Fi SSID
    final ssidSent = await _writeToNodeCharacteristic(
      BleHelper.buildWifiSsidPacket(targetSsid),
    );
    if (!ssidSent) throw Exception('Не вдалося передати SSID через BLE.');

    // 3. Передача Target Wi-Fi Password
    final passwordSent = await _writeToNodeCharacteristic(
      BleHelper.buildWifiPasswordPacket(targetPass),
    );
    if (!passwordSent) throw Exception('Не вдалося передати пароль через BLE.');

    // 4. Формування та відправка JSON-конфігурації ноди (Settings Provisioning)
    final nodeInfo = DataUsrWiFiInfo(
      bssidMac: mac ?? '',
      ssidWifiBms: moduleSsid,
      netIpA: ipA,
      netAPort: portA,
      netIpB: ipB,
      netBPort: portB,
      bitrate: bitrate,
      bmsList: bmsList,
    );

    final jsonPayload = nodeInfo.toNodeConfigJson();
    final settingsPacket = BleHelper.buildSettingsPayload(jsonPayload);

    final settingsSent = await _writeToNodeCharacteristic(settingsPacket);
    if (!settingsSent) {
      throw Exception('Не вдалося записати налаштування ноди (${deviceType.name}).');
    }
    debugPrint('[BLE][SETTINGS] Конфігурацію успішно передано: $jsonPayload');

    // 5. Запуск підключення до Wi-Fi
    final connectSent = await _writeToNodeCharacteristic(
        BleHelper.buildWifiConnectSetCommand(),
    );
    if (!connectSent) throw Exception('Не вдалося надіслати команду підключення до Wi-Fi.');

    // 6. Очікування статусу підключення
    final connectedSsid = await _waitForWifiConnected(targetSsid, targetPass, targetBssid);
    debugPrint('Підключено до SSID=$connectedSsid');
  }

  @override
  Future<String> postRestart() async {
    try {
      final Uint8List rebootCmd = BleHelperBl602.buildRebootCommand();

      final success = await _writeToNodeCharacteristic(rebootCmd);
      return success ? "ok" : "Restart Error: Write failed";
    } catch (e) {
      return "Restart Error: $e";
    }
  }

  Future<List<DataEspBmsInfo>> scanTargetDevices() async {
    bmsList.clear();
    final bleBmsItems = await scanBleTargetDevices();
    bmsList.addAll(bleBmsItems);
    final rs485BmsItems = await scanRs485TargetDevices();
    bmsList.addAll(rs485BmsItems);
    return bmsList;
  }

  Future<bool> _startBleNotifications() async {
    final deviceMac = mac;
    if (deviceMac == null || deviceMac.isEmpty) {
      debugPrint('[BLE][NOTIFY][ERROR] MAC не задано.');
      return false;
    }

    final devicePath =
        '/org/bluez/hci0/dev_${deviceMac.replaceAll(':', '_').toUpperCase()}';

    try {
      await _stopBleNotifications();

      final client = DBusClient.system();
      _notifyClient = client;

      final charPath = await _findCharacteristicPath(
        client,
        devicePath,
        forWrite: false,
      );

      if (charPath == null) {
        debugPrint(
          '[BLE][NOTIFY][ERROR] '
              'MAC=$deviceMac, UUID=${BleHelper.BASE_UUID_HOST_NOTIFY}: характеристику не знайдено.',
        );
        await _stopBleNotifications();
        return false;
      }

      _notifyCharPath = charPath;
      _notifyCompleter = Completer<Uint8List>();

      final stream = DBusSignalStream(
        client,
        sender: 'org.bluez',
        interface: 'org.freedesktop.DBus.Properties',
        name: 'PropertiesChanged',
        path: DBusObjectPath(charPath),
      );

      _notifySubscription = stream.listen(
            (signal) {
          if (signal.values.length < 2) return;

          final interfaceValue = signal.values[0];
          final propertiesValue = signal.values[1];

          if (interfaceValue is! DBusString ||
              interfaceValue.value != 'org.bluez.GattCharacteristic1' ||
              propertiesValue is! DBusDict) {
            return;
          }

          final properties = propertiesValue.mapStringVariant();
          final value = properties['Value'];

          if (value == null) return;

          final rawValue = value is DBusVariant ? value.value : value;

          if (rawValue is! DBusArray) return;

          final bytes = <int>[];

          for (final item in rawValue.children) {
            if (item is! DBusByte) return;
            bytes.add(item.value);
          }

          if (bytes.isEmpty) return;
          // TODO Debug
          // debugPrint(
          //   '[BLE][NOTIFY][RX] MAC=$deviceMac, '
          //       'bytes=${bytes.length}, '
          //       'hex=${bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ')}',
          // );

          final completer = _notifyCompleter;

          if (completer != null && !completer.isCompleted) {
            completer.complete(Uint8List.fromList(bytes));
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          debugPrint('[BLE][NOTIFY][STREAM][ERROR] $error');
          debugPrintStack(stackTrace: stackTrace);
        },
      );

      final charObject = DBusRemoteObject(
        client,
        name: 'org.bluez',
        path: DBusObjectPath(charPath),
      );

      await charObject.callMethod(
        'org.bluez.GattCharacteristic1',
        'StartNotify',
        [],
      );
      // TODO Debug
      // debugPrint(
      //   '[BLE][NOTIFY][OK] MAC=$deviceMac, '
      //       'UUID=${BleHelperBl602.BASE_UUID_HOST_READ}, path=$charPath',
      // );

      return true;
    } catch (e, stackTrace) {
      debugPrint('[BLE][NOTIFY][ERROR] MAC=$deviceMac, error=$e');
      debugPrintStack(stackTrace: stackTrace);

      await _stopBleNotifications();
      return false;
    }
  }

  Future<bool> _writeToNodeCharacteristic(Uint8List bytes) async {
    if (bytes.isEmpty) return false;

    final deviceMac = mac;
    if (deviceMac == null || deviceMac.isEmpty) {
      throw StateError('BLE MAC-адреса не задана.');
    }

    final devicePath = '/org/bluez/hci0/dev_${deviceMac.replaceAll(':', '_').toUpperCase()}';
    DBusClient? client;

    try {
      client = DBusClient.system();

      // Якщо тут немає коннекту — метод одразу викине exception і не піде далі
      final characteristicPath = await _findCharacteristicPath(
        client,
        devicePath,
        forWrite: true,
      );

      if (characteristicPath == null) return false;

      final object = DBusRemoteObject(
        client,
        name: 'org.bluez',
        path: DBusObjectPath(characteristicPath),
      );

      // TODO Debug
      final isCmd = bytes.length >= 18 && ((bytes[0] & 0x30) == 0x00);
      final kind = isCmd ? 'CMD' : 'DATA';
      final code = bytes.length > 17 ? (isCmd ? bytes[16] : bytes[17]) : -1;
      debugPrint(
        'Debug КРОК 5.3.0.3: [BLE][TX][WRITE] path=$characteristicPath kind=$kind code=$code '
            'len=${bytes.length} '
            'hex=${bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ')}',
      );
      await object.callMethod(
        'org.bluez.GattCharacteristic1',
        'WriteValue',
        [
          DBusArray.byte(bytes),
          DBusDict.stringVariant({}),
        ],
      );

      return true;
    } catch (e) {
      debugPrint('[BLE][WRITE][ERROR] MAC=$deviceMac, error=$e');
      rethrow; // <-- Обов'язково прокидаємо далі, щоб перервати ретраї на верхньому рівні!
    } finally {
      await client?.close();
    }
  }

  Future<bool> _writeToEspMiniCharacteristic(
      Uint8List bytes, {
        List<String> writeTypes = const ['command', 'request'],
      }) async {
    if (bytes.isEmpty) return false;

    final deviceMac = mac;
    if (deviceMac == null || deviceMac.isEmpty) {
      throw StateError('BLE MAC-адреса не задана.');
    }

    final devicePath =
        '/org/bluez/hci0/dev_${deviceMac.replaceAll(':', '_').toUpperCase()}';

    final activeClient = _notifyClient;
    final activePath = _notifyCharPath;

    Future<bool> writeWithClient(DBusClient client, String charPath) async {
      final object = DBusRemoteObject(
        client,
        name: 'org.bluez',
        path: DBusObjectPath(charPath),
      );

      Object? lastError;
      for (final mode in writeTypes) {
        try {
          await object.callMethod(
            'org.bluez.GattCharacteristic1',
            'WriteValue',
            [
              DBusArray.byte(bytes),
              DBusDict.stringVariant({'type': DBusString(mode)}),
            ],
          );
          return true;
        } catch (e) {
          lastError = e;
          debugPrint(
            '[BLE_ESP][WRITE][RETRY] MAC=$deviceMac path=$charPath mode=$mode error=$e',
          );
        }
      }

      debugPrint(
        '[BLE_ESP][WRITE][ERROR] MAC=$deviceMac path=$charPath error=$lastError',
      );
      return false;
    }

    if (activeClient != null && activePath != null) {
      final ok = await writeWithClient(activeClient, activePath);
      if (ok) return true;
    }

    final fallbackClient = DBusClient.system();
    try {
      final charPath = await _findCharacteristicPath(
        fallbackClient,
        devicePath,
        forWrite: true,
      );
      if (charPath == null) return false;
      return await writeWithClient(fallbackClient, charPath);
    } catch (e) {
      debugPrint('[BLE_ESP][WRITE][ERROR] MAC=$deviceMac error=$e');
      rethrow;
    } finally {
      await fallbackClient.close();
    }
  }

  Future<void> _stopBleNotifications() async {
    final client = _notifyClient;
    final charPath = _notifyCharPath;
    final subscription = _notifySubscription;

    _notifyClient = null;
    _notifyCharPath = null;
    _notifySubscription = null;
    _notifyCompleter = null;

    try {
      await subscription?.cancel();
    } catch (e) {
      debugPrint('[BLE][NOTIFY][CANCEL][ERROR] $e');
    }

    if (client != null && charPath != null) {
      try {
        final charObject = DBusRemoteObject(
          client,
          name: 'org.bluez',
          path: DBusObjectPath(charPath),
        );

        await charObject.callMethod(
          'org.bluez.GattCharacteristic1',
          'StopNotify',
          [],
        );
      } catch (e) {
        debugPrint('[BLE][NOTIFY][STOP][ERROR] $e');
      }
    }

    try {
      await client?.close();
    } catch (e) {
      debugPrint('[BLE][DBUS][CLOSE][ERROR] $e');
    }
  }

  /// Читає відповідь із FF02 через GATT ReadValue.
  Future<Uint8List> _readBleCharacteristic() async {
    final deviceMac = mac;
    if (deviceMac == null || deviceMac.isEmpty) {
      throw StateError('BLE MAC-адреса не задана.');
    }

    final devicePath =
        '/org/bluez/hci0/dev_${deviceMac.replaceAll(':', '_').toUpperCase()}';

    final client = DBusClient.system();

    try {
      final characteristicPath = await _findCharacteristicPath(
        client,
        devicePath,
        forWrite: false,
      );

      if (characteristicPath == null) {
        throw StateError(
          'BLE characteristic ${BleHelper.BASE_UUID_HOST_NOTIFY} не знайдена.',
        );
      }

      final object = DBusRemoteObject(
        client,
        name: 'org.bluez',
        path: DBusObjectPath(characteristicPath),
      );

      final result = await object.callMethod(
        'org.bluez.GattCharacteristic1',
        'ReadValue',
        [DBusDict.stringVariant({})],
      );

      if (result.returnValues.isEmpty ||
          result.returnValues.first is! DBusArray) {
        return Uint8List(0);
      }

      final array = result.returnValues.first as DBusArray;
      final bytes = <int>[];

      for (final item in array.children) {
        if (item is DBusByte) {
          bytes.add(item.value);
        }
      }

      return Uint8List.fromList(bytes);
    } finally {
      await client.close();
    }
  }

  void _resetNotifyCompleter() {
    _notifyCompleter = Completer<Uint8List>();
  }

  Future<bool> connectWifiViaBle({
    required String ssid,
    required String password,
  }) async {
    final command = 'wifi_sta_connect $ssid $password\r\n';
    final bytes = Uint8List.fromList(command.codeUnits);

    debugPrint('[BLE][WIFI_CONNECT][TX] $command');

    final result = await _writeToNodeCharacteristic(bytes);

    debugPrint('[BLE][WIFI_CONNECT][RESULT] success=$result');

    return result;
  }

  Future<String> _waitForWifiConnected(String targetSsid, String targetPass, String targetBssid, {
    Duration timeout = const Duration(seconds: 60),
    Duration interval = const Duration(seconds: 2),
  }) async {
    final deadline = DateTime.now().add(timeout);

    while (DateTime.now().isBefore(deadline)) {
      // 1. Запит фактичного стану Wi-Fi
      final command = BleHelper.buildWifiStateGetCommand();

      if (!await _writeToNodeCharacteristic(command)) {
        throw Exception('Не вдалося надіслати CMD_WIFI_STATE_GET.');
      }

      // 2. Отримати відповідь через FF02
      final response = await _readBleCharacteristic();

      if (response.isNotEmpty) {
        final wifiNetwork = BleHelper.parseWifiStateResponse(response);

        if (wifiNetwork != null) {
          // 3. Перевірки через геттери моделі та enum
          if (wifiNetwork.bssid.toUpperCase() == targetBssid.toUpperCase()) {
            switch (wifiNetwork.state) {
            // 1. Успіх
              case BleWifiState.WIFI_STATE_CONNECTED_IP_GOT:
              case BleWifiState.WIFI_STATE_WITH_AP_CONNECTED_IP_GOT:
                return wifiNetwork.ssid;

            // 2. Явна помилка пароля
              case BleWifiState.WIFI_STATE_PSK_ERROR:
                throw Exception('Невірний пароль Wi-Fi (PSK_ERROR).');

            // 3. Явна відсутність AP
              case BleWifiState.WIFI_STATE_NO_AP_FOUND:
                throw Exception('Точку доступу не знайдено в ефірі.');

            // 4. Відмова роутера (Deauth by AP -> повернення в IDLE або DISCONNECT)
              case BleWifiState.WIFI_STATE_IDLE:
              case BleWifiState.WIFI_STATE_DISCONNECT:
              case BleWifiState.WIFI_STATE_WITH_AP_DISCONNECT:
                throw Exception('Роутер відхилив підключення \n- !!!Деавтентифікація з боку Мережі: Перевір Назву та Пароль [$targetPass].');

            // 5. Проміжні стани підключення (CONNECTING 0x02, GETTING_IP 0x03)
              default:
              // Чекаємо наступної ітерації циклу
                break;
            }
          }
        }
      }
      await Future.delayed(interval);
    }

    throw TimeoutException(
      'Таймаут [${timeout.inSeconds} сек] очікування підключення до Мережі [$targetSsid].',
    );
  }
}