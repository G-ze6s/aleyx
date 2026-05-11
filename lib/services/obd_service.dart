// OBD-II Service for Vehicle Data Analysis
// Simulates OBD-II dongle connection for demo purposes

import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';

/// OBD-II PIDs (Parameter IDs) for EV-specific data
class OBDParameters {
  final double batteryVoltage;      // V
  final double batteryCurrent;      // A
  final double stateOfCharge;       // %
  final double batteryTemp;         // °C
  final double motorTemp;           // °C
  final double ambientTemp;         // °C
  final double odometer;            // km
  final double speed;               // km/h
  final double energyConsumption;   // kWh/100km
  final double regeneration;        // kWh recovered
  final double hvacPower;           // kW
  final double auxiliaryPower;      // kW
  final bool isConnected;
  final DateTime timestamp;

  OBDParameters({
    this.batteryVoltage = 0,
    this.batteryCurrent = 0,
    this.stateOfCharge = 0,
    this.batteryTemp = 25,
    this.motorTemp = 40,
    this.ambientTemp = 28,
    this.odometer = 0,
    this.speed = 0,
    this.energyConsumption = 15.0,
    this.regeneration = 0,
    this.hvacPower = 0,
    this.auxiliaryPower = 0.3,
    this.isConnected = false,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();

  /// Battery health estimation (0-100%)
  double get batteryHealth {
    // Simulated based on odometer and temp history
    if (odometer < 10000) return 100;
    if (odometer < 50000) return 98 - (odometer / 50000) * 5;
    if (odometer < 100000) return 93 - ((odometer - 50000) / 50000) * 8;
    return max(75, 85 - ((odometer - 100000) / 100000) * 10);
  }

  /// Efficiency score (0-100)
  double get efficiencyScore {
    // Lower consumption = higher score
    if (energyConsumption < 12) return 100;
    if (energyConsumption < 15) return 90;
    if (energyConsumption < 18) return 75;
    if (energyConsumption < 22) return 60;
    return 40;
  }
}

/// Trip data for AI analysis
class TripRecord {
  final String id;
  final DateTime startTime;
  final DateTime endTime;
  final double distanceKm;
  final double startSoc;
  final double endSoc;
  final double energyUsedKwh;
  final double avgSpeed;
  final double maxSpeed;
  final double avgConsumption; // kWh/100km
  final String drivingStyle; // "eco", "normal", "sporty"
  final double ambientTemp;
  final bool hvacUsed;
  final double elevationChangeM;

  TripRecord({
    required this.id,
    required this.startTime,
    required this.endTime,
    required this.distanceKm,
    required this.startSoc,
    required this.endSoc,
    required this.energyUsedKwh,
    required this.avgSpeed,
    required this.maxSpeed,
    required this.avgConsumption,
    required this.drivingStyle,
    required this.ambientTemp,
    required this.hvacUsed,
    this.elevationChangeM = 0,
  });

  Duration get duration => endTime.difference(startTime);
  
  double get efficiencyKmPerKwh => distanceKm / max(energyUsedKwh, 0.1);
}

/// OBD-II Service Provider
class OBDService extends ChangeNotifier {
  static final OBDService _instance = OBDService._internal();
  factory OBDService() => _instance;
  OBDService._internal();

  bool _isConnected = false;
  OBDParameters _currentParams = OBDParameters();
  final List<TripRecord> _tripHistory = [];
  Timer? _updateTimer;
  final Random _random = Random();

  bool get isConnected => _isConnected;
  OBDParameters get currentParams => _currentParams;
  List<TripRecord> get tripHistory => List.unmodifiable(_tripHistory);

  /// Vehicle specifications (default: mid-range EV)
  final double batteryCapacityKwh = 60.0; // kWh
  final double maxRangeKm = 400.0; // WLTP range

  /// Connect to OBD-II adapter (simulated)
  Future<bool> connect() async {
    // Simulate connection delay
    await Future.delayed(const Duration(milliseconds: 800));
    
    _isConnected = true;
    _generateMockTripHistory();
    _startDataUpdates();
    notifyListeners();
    
    return true;
  }

  /// Disconnect from OBD-II
  void disconnect() {
    _updateTimer?.cancel();
    _isConnected = false;
    notifyListeners();
  }

  /// Start periodic data updates
  void _startDataUpdates() {
    _updateTimer?.cancel();
    _updateTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      _updateParameters();
    });
  }

  /// Update vehicle parameters (simulated)
  void _updateParameters() {
    final prevSoc = _currentParams.stateOfCharge;
    
    _currentParams = OBDParameters(
      batteryVoltage: 350 + _random.nextDouble() * 50,
      batteryCurrent: _random.nextDouble() * 10,
      stateOfCharge: prevSoc > 0 ? prevSoc : 50 + _random.nextDouble() * 40,
      batteryTemp: 25 + _random.nextDouble() * 15,
      motorTemp: 35 + _random.nextDouble() * 25,
      ambientTemp: 25 + _random.nextDouble() * 10,
      odometer: 15000 + _random.nextDouble() * 1000,
      speed: 0,
      energyConsumption: 14 + _random.nextDouble() * 4,
      regeneration: _random.nextDouble() * 0.5,
      hvacPower: _random.nextDouble() * 2,
      auxiliaryPower: 0.2 + _random.nextDouble() * 0.3,
      isConnected: true,
    );
    
    notifyListeners();
  }

  /// Update SOC from charging session
  void updateSocFromCharging(double newSoc) {
    _currentParams = OBDParameters(
      batteryVoltage: _currentParams.batteryVoltage,
      batteryCurrent: _currentParams.batteryCurrent,
      stateOfCharge: newSoc,
      batteryTemp: _currentParams.batteryTemp,
      motorTemp: _currentParams.motorTemp,
      ambientTemp: _currentParams.ambientTemp,
      odometer: _currentParams.odometer,
      speed: _currentParams.speed,
      energyConsumption: _currentParams.energyConsumption,
      regeneration: _currentParams.regeneration,
      hvacPower: _currentParams.hvacPower,
      auxiliaryPower: _currentParams.auxiliaryPower,
      isConnected: _currentParams.isConnected,
    );
    notifyListeners();
  }

  /// Generate mock trip history for AI analysis
  void _generateMockTripHistory() {
    _tripHistory.clear();
    final now = DateTime.now();
    
    // Generate 10 past trips with varying conditions
    final tripData = [
      {'dist': 45.0, 'style': 'eco', 'temp': 28.0, 'hvac': true, 'cons': 13.5},
      {'dist': 120.0, 'style': 'normal', 'temp': 32.0, 'hvac': true, 'cons': 16.2},
      {'dist': 25.0, 'style': 'sporty', 'temp': 25.0, 'hvac': false, 'cons': 19.8},
      {'dist': 80.0, 'style': 'eco', 'temp': 22.0, 'hvac': false, 'cons': 12.8},
      {'dist': 55.0, 'style': 'normal', 'temp': 35.0, 'hvac': true, 'cons': 17.5},
      {'dist': 30.0, 'style': 'eco', 'temp': 26.0, 'hvac': false, 'cons': 11.9},
      {'dist': 95.0, 'style': 'normal', 'temp': 30.0, 'hvac': true, 'cons': 15.8},
      {'dist': 40.0, 'style': 'sporty', 'temp': 28.0, 'hvac': true, 'cons': 21.2},
      {'dist': 65.0, 'style': 'eco', 'temp': 24.0, 'hvac': false, 'cons': 12.2},
      {'dist': 110.0, 'style': 'normal', 'temp': 29.0, 'hvac': true, 'cons': 15.0},
    ];

    for (int i = 0; i < tripData.length; i++) {
      final data = tripData[i];
      final dist = data['dist'] as double;
      final cons = data['cons'] as double;
      final energyUsed = dist * cons / 100;
      final startSoc = 80 + _random.nextDouble() * 15;
      final endSoc = startSoc - (energyUsed / batteryCapacityKwh * 100);
      
      _tripHistory.add(TripRecord(
        id: 'trip_${i + 1}',
        startTime: now.subtract(Duration(days: i + 1, hours: _random.nextInt(12))),
        endTime: now.subtract(Duration(days: i + 1, hours: _random.nextInt(2))),
        distanceKm: dist,
        startSoc: startSoc,
        endSoc: max(endSoc, 10),
        energyUsedKwh: energyUsed,
        avgSpeed: 35 + _random.nextDouble() * 40,
        maxSpeed: 80 + _random.nextDouble() * 40,
        avgConsumption: cons,
        drivingStyle: data['style'] as String,
        ambientTemp: data['temp'] as double,
        hvacUsed: data['hvac'] as bool,
      ));
    }
  }

  /// Get average consumption from trip history
  double getAverageConsumption({String? drivingStyle, bool? hvacUsed}) {
    var trips = _tripHistory.toList();
    
    if (drivingStyle != null) {
      trips = trips.where((t) => t.drivingStyle == drivingStyle).toList();
    }
    if (hvacUsed != null) {
      trips = trips.where((t) => t.hvacUsed == hvacUsed).toList();
    }
    
    if (trips.isEmpty) return 15.0; // Default
    
    return trips.map((t) => t.avgConsumption).reduce((a, b) => a + b) / trips.length;
  }

  /// Get efficiency (km per kWh) from history
  double getAverageEfficiency() {
    if (_tripHistory.isEmpty) return batteryCapacityKwh > 0 ? maxRangeKm / batteryCapacityKwh : 6.5;
    
    double totalKm = 0;
    double totalKwh = 0;
    
    for (var trip in _tripHistory) {
      totalKm += trip.distanceKm;
      totalKwh += trip.energyUsedKwh;
    }
    
    return totalKwh > 0 ? totalKm / totalKwh : 6.5;
  }

  @override
  void dispose() {
    _updateTimer?.cancel();
    super.dispose();
  }
}
