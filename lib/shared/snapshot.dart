/// One second of PC telemetry. Every reading is optional: a sensor that the
/// PC cannot read is sent as null and shown as unavailable, never as zero.
class RigSnapshot {
  const RigSnapshot({
    required this.at,
    required this.host,
    this.cpu = const CpuReading(),
    this.gpu = const GpuReading(),
    this.ramUsedMb,
    this.ramTotalMb,
    this.netDownBps,
    this.netUpBps,
    this.fans = const [],
    this.sources = const {},
  });

  final DateTime at;
  final String host;
  final CpuReading cpu;
  final GpuReading gpu;
  final double? ramUsedMb;
  final double? ramTotalMb;
  final double? netDownBps;
  final double? netUpBps;
  final List<FanReading> fans;

  /// Which sensor sources contributed, e.g. `{'windows', 'nvidia', 'lhm'}`.
  final Set<String> sources;

  double? get ramFraction => ramUsedMb != null && (ramTotalMb ?? 0) > 0
      ? ramUsedMb! / ramTotalMb!
      : null;

  Map<String, dynamic> toJson() => {
    'v': 1,
    't': at.millisecondsSinceEpoch,
    'host': host,
    'cpu': cpu.toJson(),
    'gpu': gpu.toJson(),
    'ram': [ramUsedMb, ramTotalMb],
    'net': [netDownBps, netUpBps],
    'fans': [for (final fan in fans) fan.toJson()],
    'src': sources.toList()..sort(),
  };

  factory RigSnapshot.fromJson(Map<String, dynamic> json) {
    final ram = (json['ram'] as List?) ?? const [];
    final net = (json['net'] as List?) ?? const [];
    return RigSnapshot(
      at: DateTime.fromMillisecondsSinceEpoch(json['t'] as int),
      host: (json['host'] as String?) ?? 'PC',
      cpu: CpuReading.fromJson((json['cpu'] as Map?)?.cast() ?? const {}),
      gpu: GpuReading.fromJson((json['gpu'] as Map?)?.cast() ?? const {}),
      ramUsedMb: _num(ram, 0),
      ramTotalMb: _num(ram, 1),
      netDownBps: _num(net, 0),
      netUpBps: _num(net, 1),
      fans: [
        for (final fan in (json['fans'] as List?) ?? const [])
          FanReading.fromJson((fan as Map).cast()),
      ],
      sources: {
        for (final s in (json['src'] as List?) ?? const []) s as String,
      },
    );
  }
}

class CpuReading {
  const CpuReading({
    this.name,
    this.tempC,
    this.load,
    this.clockMhz,
    this.powerW,
    this.coreLoads = const [],
  });

  final String? name;
  final double? tempC;

  /// 0–100.
  final double? load;
  final double? clockMhz;
  final double? powerW;
  final List<double> coreLoads;

  CpuReading copyWith({
    String? name,
    double? tempC,
    double? load,
    double? clockMhz,
    double? powerW,
    List<double>? coreLoads,
  }) => CpuReading(
    name: name ?? this.name,
    tempC: tempC ?? this.tempC,
    load: load ?? this.load,
    clockMhz: clockMhz ?? this.clockMhz,
    powerW: powerW ?? this.powerW,
    coreLoads: coreLoads ?? this.coreLoads,
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    'temp': _round(tempC),
    'load': _round(load),
    'clock': _round(clockMhz, 0),
    'power': _round(powerW),
    'cores': [for (final c in coreLoads) _round(c, 0)],
  };

  factory CpuReading.fromJson(Map<String, dynamic> json) => CpuReading(
    name: json['name'] as String?,
    tempC: _d(json['temp']),
    load: _d(json['load']),
    clockMhz: _d(json['clock']),
    powerW: _d(json['power']),
    coreLoads: [
      for (final c in (json['cores'] as List?) ?? const []) _d(c) ?? 0,
    ],
  );
}

class GpuReading {
  const GpuReading({
    this.name,
    this.tempC,
    this.hotspotC,
    this.load,
    this.clockMhz,
    this.memClockMhz,
    this.fanPercent,
    this.vramUsedMb,
    this.vramTotalMb,
    this.powerW,
    this.powerLimitW,
  });

  final String? name;
  final double? tempC;
  final double? hotspotC;
  final double? load;
  final double? clockMhz;
  final double? memClockMhz;
  final double? fanPercent;
  final double? vramUsedMb;
  final double? vramTotalMb;
  final double? powerW;
  final double? powerLimitW;

  double? get vramFraction => vramUsedMb != null && (vramTotalMb ?? 0) > 0
      ? vramUsedMb! / vramTotalMb!
      : null;

  GpuReading copyWith({
    String? name,
    double? tempC,
    double? hotspotC,
    double? load,
    double? clockMhz,
    double? memClockMhz,
    double? fanPercent,
    double? vramUsedMb,
    double? vramTotalMb,
    double? powerW,
    double? powerLimitW,
  }) => GpuReading(
    name: name ?? this.name,
    tempC: tempC ?? this.tempC,
    hotspotC: hotspotC ?? this.hotspotC,
    load: load ?? this.load,
    clockMhz: clockMhz ?? this.clockMhz,
    memClockMhz: memClockMhz ?? this.memClockMhz,
    fanPercent: fanPercent ?? this.fanPercent,
    vramUsedMb: vramUsedMb ?? this.vramUsedMb,
    vramTotalMb: vramTotalMb ?? this.vramTotalMb,
    powerW: powerW ?? this.powerW,
    powerLimitW: powerLimitW ?? this.powerLimitW,
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    'temp': _round(tempC),
    'hot': _round(hotspotC),
    'load': _round(load),
    'clock': _round(clockMhz, 0),
    'mclock': _round(memClockMhz, 0),
    'fan': _round(fanPercent, 0),
    'vram': [_round(vramUsedMb, 0), _round(vramTotalMb, 0)],
    'power': [_round(powerW), _round(powerLimitW)],
  };

  factory GpuReading.fromJson(Map<String, dynamic> json) {
    final vram = (json['vram'] as List?) ?? const [];
    final power = (json['power'] as List?) ?? const [];
    return GpuReading(
      name: json['name'] as String?,
      tempC: _d(json['temp']),
      hotspotC: _d(json['hot']),
      load: _d(json['load']),
      clockMhz: _d(json['clock']),
      memClockMhz: _d(json['mclock']),
      fanPercent: _d(json['fan']),
      vramUsedMb: _num(vram, 0),
      vramTotalMb: _num(vram, 1),
      powerW: _num(power, 0),
      powerLimitW: _num(power, 1),
    );
  }
}

class FanReading {
  const FanReading(this.name, {this.rpm, this.percent});
  final String name;
  final double? rpm;
  final double? percent;

  Map<String, dynamic> toJson() => {
    'name': name,
    'rpm': _round(rpm, 0),
    'pct': _round(percent, 0),
  };

  factory FanReading.fromJson(Map<String, dynamic> json) => FanReading(
    json['name'] as String? ?? 'Fan',
    rpm: _d(json['rpm']),
    percent: _d(json['pct']),
  );
}

double? _d(Object? value) => value is num && value.isFinite ? value.toDouble() : null;

double? _num(List list, int index) => index < list.length ? _d(list[index]) : null;

num? _round(double? value, [int digits = 1]) {
  if (value == null || !value.isFinite) return null;
  if (digits == 0) return value.round();
  final scale = digits == 1 ? 10 : 100;
  return (value * scale).round() / scale;
}
