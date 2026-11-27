import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:rig_monitor/host/lhm.dart';
import 'package:rig_monitor/host/sensors.dart';
import 'package:rig_monitor/shared/protocol.dart';
import 'package:rig_monitor/shared/snapshot.dart';

void main() {
  test('nvidia-smi row with laptop N/A fields', () {
    final gpu = parseNvidiaRow(
      'NVIDIA GeForce RTX 4060 Laptop GPU, 46.19, 11, 210, 405, [N/A], 761, 8188, 2.94, [N/A]',
    )!;
    expect(gpu.name, 'NVIDIA GeForce RTX 4060 Laptop GPU');
    expect(gpu.tempC, 46.19);
    expect(gpu.load, 11);
    expect(gpu.fanPercent, isNull);
    expect(gpu.powerLimitW, isNull);
    expect(gpu.vramFraction, closeTo(761 / 8188, 1e-9));
    expect(parseNvidiaRow('garbage'), isNull);
  });

  test('LibreHardwareMonitor tree picks Tctl/Tdie, package power, hot spot', () {
    final tree = {
      'Text': 'Sensor',
      'Children': [
        {
          'Text': 'RIG',
          'Children': [
            {
              'Text': 'AMD Ryzen 7 7435HS',
              'Children': [
                {
                  'Text': 'Temperatures',
                  'Children': [
                    {'Text': 'Core (Tctl/Tdie)', 'SensorId': '/amdcpu/0/temperature/2', 'Type': 'Temperature', 'Value': '71,5 °C'},
                    {'Text': 'CCD1 (Tdie)', 'SensorId': '/amdcpu/0/temperature/3', 'Type': 'Temperature', 'Value': '69.0 °C'},
                  ],
                },
                {
                  'Text': 'Powers',
                  'Children': [
                    {'Text': 'Package', 'SensorId': '/amdcpu/0/power/0', 'Type': 'Power', 'Value': '35.2 W'},
                  ],
                },
              ],
            },
            {
              'Text': 'NVIDIA GeForce RTX 4060 Laptop GPU',
              'Children': [
                {'Text': 'GPU Core', 'SensorId': '/gpu-nvidia/0/temperature/0', 'Type': 'Temperature', 'Value': '58.0 °C'},
                {'Text': 'GPU Memory Junction', 'SensorId': '/gpu-nvidia/0/temperature/3', 'Type': 'Temperature', 'Value': '64.0 °C'},
                {'Text': 'GPU Hot Spot', 'SensorId': '/gpu-nvidia/0/temperature/2', 'Type': 'Temperature', 'Value': '66.4 °C'},
              ],
            },
            {
              'Text': 'Motherboard',
              'Children': [
                {'Text': 'Fan #1', 'SensorId': '/lpc/nct6798d/0/fan/0', 'Type': 'Fan', 'Value': '1,240 RPM'},
                {'Text': 'Fan #2', 'SensorId': '/lpc/nct6798d/0/fan/1', 'Type': 'Fan', 'Value': '0 RPM'},
              ],
            },
          ],
        },
      ],
    };
    final readings = LhmReadings.parse(jsonDecode(jsonEncode(tree)));
    expect(readings.cpuTempC, 71.5);
    expect(readings.cpuPowerW, 35.2);
    expect(readings.gpuTempC, 58.0);
    expect(readings.gpuHotspotC, 66.4);
    expect(readings.fans.single.name, 'Fan #1');
  });

  test('snapshot JSON round-trip keeps nulls as unavailable', () {
    final snapshot = RigSnapshot(
      at: DateTime.fromMillisecondsSinceEpoch(1700000000000),
      host: 'RIG',
      cpu: const CpuReading(load: 33.33, coreLoads: [10, 90.4]),
      gpu: const GpuReading(tempC: 61.27, fanPercent: null),
      ramUsedMb: 9000,
      ramTotalMb: 16000,
      sources: const {'windows'},
    );
    final back = RigSnapshot.fromJson(
      jsonDecode(jsonEncode(snapshot.toJson())) as Map<String, dynamic>,
    );
    expect(back.cpu.tempC, isNull);
    expect(back.cpu.load, 33.3);
    expect(back.cpu.coreLoads, [10, 90]);
    expect(back.gpu.tempC, 61.3);
    expect(back.gpu.fanPercent, isNull);
    expect(back.ramFraction, closeTo(0.5625, 1e-9));
    expect(back.sources, {'windows'});
  });

  test('pairing codes are normalised and proofs bind the certificate', () {
    final code = RigProtocol.newPairingCode();
    expect(code, matches(RegExp(r'^[0-9A-Z]{3}-[0-9A-Z]{3}-[0-9A-Z]{3}$')));
    expect(RigProtocol.normaliseCode(' 7kq m2x p9d '), '7KQ-M2X-P9D');
    expect(RigProtocol.normaliseCode('oil-0il-o1l'), '011-011-011');
    expect(RigProtocol.normaliseCode('7KQ-M2X'), isNull);
    expect(RigProtocol.normaliseCode('7KQ-M2X-P9U'), isNull);
    final a = RigProtocol.pairProof(code, 'aa', 'dev');
    expect(a, isNot(RigProtocol.pairProof(code, 'bb', 'dev')));
    expect(a, isNot(RigProtocol.pairProof(code, 'aa', 'other')));
  });

  test('endpoint parsing only accepts private IPv4', () {
    expect(RigProtocol.endpoint('192.168.1.20').port, RigProtocol.tlsPort);
    expect(RigProtocol.endpoint('10.0.0.5:4000').port, 4000);
    expect(() => RigProtocol.endpoint('8.8.8.8'), throwsFormatException);
    expect(() => RigProtocol.endpoint('example.com'), throwsFormatException);
    expect(() => RigProtocol.endpoint('192.168.1.2/x'), throwsFormatException);
  });
}
