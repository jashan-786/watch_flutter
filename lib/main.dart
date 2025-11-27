import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

void main() {
  runApp(const MovesenseApp());
}

class MovesenseApp extends StatelessWidget {
  const MovesenseApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Movesense BLE',
      theme: ThemeData(primarySwatch: Colors.blue),
      home: const MovesenseScanner(),
    );
  }
}

// -------------------------------------------------------------
//  SCANNER SCREEN
// -------------------------------------------------------------
class MovesenseScanner extends StatefulWidget {
  const MovesenseScanner({super.key});

  @override
  State<MovesenseScanner> createState() => _MovesenseScannerState();
}

class _MovesenseScannerState extends State<MovesenseScanner> {
  Future<void> _requestPermissionsAndScan() async {
    if (Platform.isAndroid) {
      // Android permissions
      final permissions = [
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
        Permission.bluetoothAdvertise,
        Permission.locationWhenInUse,
      ];
      await permissions.request();
    } else if (Platform.isIOS) {
      // iOS/Apple permissions
      await Permission.bluetooth.request();
    }

    // Start scanning after permissions are granted
    if (mounted) {
      FlutterBluePlus.startScan(timeout: const Duration(seconds: 5));
    }
  }

  @override
  void initState() {
    super.initState();
    _requestPermissionsAndScan();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Scan for Movesense')),
      body: StreamBuilder<List<ScanResult>>(
        stream: FlutterBluePlus.scanResults,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final results = snapshot.data!.where(
            (r) => r.device.name.contains("Movesense"),
          );

          if (results.isEmpty) {
            return const Center(child: Text("No Movesense found"));
          }

          return ListView(
            children: results.map((r) {
              return ListTile(
                title: Text(r.device.name),
                subtitle: Text(r.device.id.toString()),
                onTap: () async {
                  FlutterBluePlus.stopScan();
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => MovesensePage(device: r.device),
                    ),
                  );
                },
              );
            }).toList(),
          );
        },
      ),
    );
  }
}

// -------------------------------------------------------------
//  MOVESENSE DEVICE PAGE
// -------------------------------------------------------------
class MovesensePage extends StatefulWidget {
  final BluetoothDevice device;

  const MovesensePage({super.key, required this.device});

  @override
  State<MovesensePage> createState() => _MovesensePageState();
}

class _MovesensePageState extends State<MovesensePage> {
  BluetoothCharacteristic? movesenseChar;
  List<String> logs = [];
  bool isConnected = false;
  StreamSubscription? _valueSubscription;

  @override
  void initState() {
    super.initState();
    connectToDevice();
  }

  @override
  void dispose() {
    _valueSubscription?.cancel();
    widget.device.disconnect();
    super.dispose();
  }

  Future<void> connectToDevice() async {
    await widget.device.connect();
    setState(() => isConnected = true);

    final services = await widget.device.discoverServices();

    for (var service in services) {
      if (service.uuid.toString().toLowerCase() ==
          "f00000fe-0451-4000-b000-000000000000") {
        for (var c in service.characteristics) {
          if (c.uuid.toString().toLowerCase() ==
              "f00000ff-0451-4000-b000-000000000000") {
            movesenseChar = c;

            await c.setNotifyValue(true);

            _valueSubscription = c.onValueReceived.listen((data) {
              final jsonStr = utf8.decode(data);
              try {
                final decoded = jsonDecode(jsonStr);
                setState(() => logs.add(decoded.toString()));
              } catch (e) {
                setState(() => logs.add("RAW: $jsonStr"));
              }
            });
          }
        }
      }
    }
  }

  // -------------------------------------------------------------
  //  SEND MOVESENSE COMMAND TO START ACCEL STREAM
  // -------------------------------------------------------------
  Future<void> startAccel() async {
    if (movesenseChar == null) return;

    const cmd = '{"Uri":"/Meas/IMU/Accel/52"}'; // 52 Hz stream
    await movesenseChar!.write(cmd.codeUnits);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Movesense: ${widget.device.name}')),
      body: Column(
        children: [
          const SizedBox(height: 12),

          // Connection status
          Text(
            isConnected ? "Connected" : "Connecting...",
            style: const TextStyle(fontSize: 18, color: Colors.green),
          ),

          const SizedBox(height: 12),

          // Start streaming button
          ElevatedButton(
            onPressed: startAccel,
            child: const Text("Start Accelerometer Stream"),
          ),

          const Divider(),

          // Logs
          Expanded(
            child: ListView.builder(
              itemCount: logs.length,
              itemBuilder: (context, index) {
                return Padding(
                  padding: const EdgeInsets.all(6.0),
                  child: Text(logs[index]),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
