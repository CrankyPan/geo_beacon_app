import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

void main() {
  runApp(const MaterialApp(home: BeaconScanner(), debugShowCheckedModeBanner: false));
}

class BeaconScanner extends StatefulWidget {
  const BeaconScanner({super.key});
  @override
  State<BeaconScanner> createState() => _BeaconScannerState();
}

class _BeaconScannerState extends State<BeaconScanner> {
  // We use a Map to store beacons so we can update them by ID instead of duplicating
  Map<String, Map<String, dynamic>> _beacons = {};
  bool _isScanning = false;

  @override
  void initState() {
    super.initState();
    _startScanning();
  }

  Future<void> _startScanning() async {
    // 1. Request Permissions
    await [Permission.location, Permission.bluetoothScan, Permission.bluetoothConnect].request();

    // 2. Listen to Scan Results
    FlutterBluePlus.scanResults.listen((results) {
      for (ScanResult r in results) {
        _processScanResult(r);
      }
    });

    // 3. Start scanning (androidUsesFineLocation is the critical fix for Android 12+)
    await FlutterBluePlus.startScan(androidUsesFineLocation: true);
    setState(() => _isScanning = true);
  }

  void _processScanResult(ScanResult r) {
    // Apple's Manufacturer ID is 76 (0x004C)
    if (r.advertisementData.manufacturerData.containsKey(76)) {
      List<int> data = r.advertisementData.manufacturerData[76]!;

      // iBeacon standard: packet must start with 0x02, 0x15 and be 23 bytes long
      if (data.length >= 23 && data[0] == 0x02 && data[1] == 0x15) {
        
        // Extract UUID (Bytes 2-17)
        String uuid = data.sublist(2, 18).map((e) => e.toRadixString(16).padLeft(2, '0')).join().toUpperCase();
        // Extract Major (Bytes 18-19)
        int major = (data[18] << 8) + data[19];
        // Extract Minor (Bytes 20-21)
        int minor = (data[20] << 8) + data[21];
        // Extract TX Power (Byte 22) - used for distance
        int txPower = data[22] - 256; 

        setState(() {
          _beacons[r.device.remoteId.str] = {
            'uuid': uuid,
            'major': major,
            'minor': minor,
            'rssi': r.rssi,
            'distance': _calculateDistance(r.rssi, txPower),
            'lastSeen': DateTime.now(),
          };
        });
      }
    }
  }

  // The professional formula for distance using TX Power
  String _calculateDistance(int rssi, int txPower) {
    if (rssi == 0) return "0.00";
    double ratio = rssi * 1.0 / txPower;
    double distance;
    if (ratio < 1.0) {
      distance = pow(ratio, 10).toDouble();
    } else {
      distance = (0.89976) * pow(ratio, 7.7095) + 0.111;
    }
    return distance.toStringAsFixed(2);
  }

  @override
  Widget build(BuildContext context) {
    var beaconList = _beacons.values.toList();

    return Scaffold(
      appBar: AppBar(title: const Text("iPhone iBeacon Radar"), backgroundColor: Colors.indigo, foregroundColor: Colors.white),
      body: Column(
        children: [
          if (_isScanning) const LinearProgressIndicator(),
          Expanded(
            child: beaconList.isEmpty
                ? const Center(child: Text("Waiting for iPhone iBeacon...\n(Ensure 'Locate Beacon' is broadcasting)"))
                : ListView.builder(
                    itemCount: beaconList.length,
                    itemBuilder: (context, i) {
                      final b = beaconList[i];
                      return Card(
                        margin: const EdgeInsets.all(10),
                        elevation: 4,
                        child: ListTile(
                          leading: const CircleAvatar(backgroundColor: Colors.indigo, child: Icon(Icons.apple, color: Colors.white)),
                          title: Text("UUID: ${b['uuid']}", style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          subtitle: Text("Major: ${b['major']}  Minor: ${b['minor']}\nDistance: ~${b['distance']}m"),
                          trailing: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text("${b['rssi']} dBm", style: TextStyle(color: b['rssi'] > -70 ? Colors.green : Colors.red)),
                              const Icon(Icons.signal_cellular_alt),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}