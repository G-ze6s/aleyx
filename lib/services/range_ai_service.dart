// Smart Range AI Service
// Analyzes battery percentage to provide realistic range estimates

import 'package:flutter/foundation.dart';

/// Speed-based range scenario
class SpeedScenario {
  final String label;
  final String speedRange;
  final double rangeKm;
  final double efficiencyKmPerKwh;
  final String description;
  final IconLabel icon;

  SpeedScenario({
    required this.label,
    required this.speedRange,
    required this.rangeKm,
    required this.efficiencyKmPerKwh,
    required this.description,
    required this.icon,
  });
}

enum IconLabel { slow, city, highway, fast }

/// Nearby charger suggestion
class ChargerSuggestion {
  final String name;
  final double distanceKm;
  final String type; // L1, L2, DC Fast
  final bool isP2P;
  final double pricePerKwh;

  ChargerSuggestion({
    required this.name,
    required this.distanceKm,
    required this.type,
    this.isP2P = false,
    required this.pricePerKwh,
  });
}

/// AI Range Estimation Result
class AIRangeResult {
  final double batteryPercent;
  final double batteryCapacityKwh;
  final double availableEnergyKwh;
  final List<SpeedScenario> speedScenarios;
  final double optimalRangeKm;
  final double realisticRangeKm;
  final String aiInsight;
  final String recommendation;
  final List<ChargerSuggestion> nearbyChargers;
  final bool needsCharge;
  final double? criticalDistanceKm;

  AIRangeResult({
    required this.batteryPercent,
    required this.batteryCapacityKwh,
    required this.availableEnergyKwh,
    required this.speedScenarios,
    required this.optimalRangeKm,
    required this.realisticRangeKm,
    required this.aiInsight,
    required this.recommendation,
    required this.nearbyChargers,
    required this.needsCharge,
    this.criticalDistanceKm,
  });
}

/// Smart Range AI Service
class RangeAIService extends ChangeNotifier {
  static final RangeAIService _instance = RangeAIService._internal();
  factory RangeAIService() => _instance;
  RangeAIService._internal();

  // Default EV specs (can be customized)
  double _batteryCapacityKwh = 60.0; // 60 kWh battery
  
  AIRangeResult? _lastResult;
  bool _isAnalyzing = false;
  String _statusMessage = '';

  AIRangeResult? get lastResult => _lastResult;
  bool get isAnalyzing => _isAnalyzing;
  String get statusMessage => _statusMessage;

  /// Analyze range based on battery percentage
  Future<AIRangeResult> analyzeRange(double batteryPercent) async {
    _isAnalyzing = true;
    _statusMessage = 'Analyzing battery level...';
    notifyListeners();

    await Future.delayed(const Duration(milliseconds: 300));

    // Calculate available energy
    final availableEnergy = _batteryCapacityKwh * (batteryPercent / 100);

    _statusMessage = 'Computing speed scenarios...';
    notifyListeners();
    await Future.delayed(const Duration(milliseconds: 200));

    // Speed-based efficiency (km/kWh) - realistic values
    // Lower speed = better efficiency due to less air resistance
    final scenarios = _calculateSpeedScenarios(availableEnergy);

    _statusMessage = 'Finding nearby chargers...';
    notifyListeners();
    await Future.delayed(const Duration(milliseconds: 200));

    // Get nearby charger suggestions
    final chargers = _getNearbyChargers();

    // Calculate optimal and realistic ranges
    final optimalRange = availableEnergy * 7.5; // Best case: 7.5 km/kWh
    final realisticRange = availableEnergy * 5.5; // Mixed driving: 5.5 km/kWh

    // Generate AI insight
    final insight = _generateInsight(batteryPercent, realisticRange, scenarios);
    final recommendation = _generateRecommendation(batteryPercent, realisticRange, chargers);

    // Check if charging is needed
    final needsCharge = batteryPercent < 20;
    final criticalDistance = needsCharge ? realisticRange * 0.15 : null; // 15% of range as critical buffer

    _lastResult = AIRangeResult(
      batteryPercent: batteryPercent,
      batteryCapacityKwh: _batteryCapacityKwh,
      availableEnergyKwh: availableEnergy,
      speedScenarios: scenarios,
      optimalRangeKm: optimalRange,
      realisticRangeKm: realisticRange,
      aiInsight: insight,
      recommendation: recommendation,
      nearbyChargers: chargers,
      needsCharge: needsCharge,
      criticalDistanceKm: criticalDistance,
    );

    _statusMessage = 'Analysis complete';
    _isAnalyzing = false;
    notifyListeners();

    return _lastResult!;
  }

  List<SpeedScenario> _calculateSpeedScenarios(double availableEnergy) {
    // Realistic efficiency values based on speed
    // Data based on typical EV performance curves
    return [
      SpeedScenario(
        label: 'Slow Traffic',
        speedRange: '20-30 km/h',
        efficiencyKmPerKwh: 8.0,
        rangeKm: availableEnergy * 8.0,
        description: 'Stop-and-go traffic, regenerative braking helps',
        icon: IconLabel.slow,
      ),
      SpeedScenario(
        label: 'City Driving',
        speedRange: '30-50 km/h',
        efficiencyKmPerKwh: 7.0,
        rangeKm: availableEnergy * 7.0,
        description: 'Urban roads, moderate acceleration',
        icon: IconLabel.city,
      ),
      SpeedScenario(
        label: 'Suburban',
        speedRange: '50-70 km/h',
        efficiencyKmPerKwh: 6.0,
        rangeKm: availableEnergy * 6.0,
        description: 'Smooth cruising, optimal efficiency zone',
        icon: IconLabel.city,
      ),
      SpeedScenario(
        label: 'Highway',
        speedRange: '80-100 km/h',
        efficiencyKmPerKwh: 5.0,
        rangeKm: availableEnergy * 5.0,
        description: 'Higher air resistance, steady speed',
        icon: IconLabel.highway,
      ),
      SpeedScenario(
        label: 'Fast Highway',
        speedRange: '100-120 km/h',
        efficiencyKmPerKwh: 4.2,
        rangeKm: availableEnergy * 4.2,
        description: 'Increased drag, faster battery drain',
        icon: IconLabel.fast,
      ),
      SpeedScenario(
        label: 'High Speed',
        speedRange: '120+ km/h',
        efficiencyKmPerKwh: 3.5,
        rangeKm: availableEnergy * 3.5,
        description: 'Maximum drain, use for short distances',
        icon: IconLabel.fast,
      ),
    ];
  }

  List<ChargerSuggestion> _getNearbyChargers() {
    // Mock nearby chargers - would integrate with P2P service in production
    return [
      ChargerSuggestion(
        name: 'Aelyx Station - MG Road',
        distanceKm: 2.3,
        type: 'DC Fast',
        pricePerKwh: 0.05,
      ),
      ChargerSuggestion(
        name: 'P2P - Rahul\'s Home Charger',
        distanceKm: 1.8,
        type: 'L2',
        isP2P: true,
        pricePerKwh: 0.05,
      ),
      ChargerSuggestion(
        name: 'EV Zone - Commercial Street',
        distanceKm: 4.5,
        type: 'DC Fast',
        pricePerKwh: 0.08,
      ),
      ChargerSuggestion(
        name: 'P2P - Priya\'s Level 2',
        distanceKm: 3.2,
        type: 'L2',
        isP2P: true,
        pricePerKwh: 0.05,
      ),
      ChargerSuggestion(
        name: 'Mall Parking Charger',
        distanceKm: 5.8,
        type: 'L1',
        pricePerKwh: 0.04,
      ),
    ];
  }

  String _generateInsight(double battery, double range, List<SpeedScenario> scenarios) {
    final cityScenario = scenarios.firstWhere((s) => s.label == 'City Driving');
    final highwayScenario = scenarios.firstWhere((s) => s.label == 'Highway');

    if (battery >= 80) {
      return 'Excellent charge! At city speeds (${cityScenario.speedRange}), you can travel ~${cityScenario.rangeKm.toInt()} km. Highway driving (${highwayScenario.speedRange}) gives you ~${highwayScenario.rangeKm.toInt()} km.';
    } else if (battery >= 50) {
      return 'Good charge level. City driving gives ~${cityScenario.rangeKm.toInt()} km, highway ~${highwayScenario.rangeKm.toInt()} km. Consider charging before long trips.';
    } else if (battery >= 30) {
      return 'Moderate charge. You have ~${cityScenario.rangeKm.toInt()} km for city, ~${highwayScenario.rangeKm.toInt()} km highway. Plan your charging stops.';
    } else if (battery >= 15) {
      return 'Low battery warning! Only ~${cityScenario.rangeKm.toInt()} km city range. Find a charger within ${(range * 0.7).toInt()} km to be safe.';
    } else {
      return 'Critical battery! Immediately find a charger. Maximum safe distance: ${(range * 0.5).toInt()} km. Reduce speed to extend range.';
    }
  }

  String _generateRecommendation(double battery, double range, List<ChargerSuggestion> chargers) {
    if (battery >= 80) {
      return 'You\'re all set for most trips!';
    } else if (battery >= 50) {
      return 'Good for medium-distance travel';
    } else if (battery >= 30) {
      final nearest = chargers.reduce((a, b) => a.distanceKm < b.distanceKm ? a : b);
      return 'Consider stopping at ${nearest.name} (${nearest.distanceKm} km away)';
    } else if (battery >= 15) {
      final nearest = chargers.reduce((a, b) => a.distanceKm < b.distanceKm ? a : b);
      return 'Charge soon! Nearest: ${nearest.name} at ${nearest.distanceKm} km';
    } else {
      final nearest = chargers.reduce((a, b) => a.distanceKm < b.distanceKm ? a : b);
      return 'URGENT: Head to ${nearest.name} now (${nearest.distanceKm} km)';
    }
  }

  void setBatteryCapacity(double capacityKwh) {
    _batteryCapacityKwh = capacityKwh;
  }
}
