// Self-Aware AI Distance Estimation Service
// Analyzes OBD-II data and trip history for intelligent range prediction

import 'dart:math';
import 'package:flutter/foundation.dart';
import 'obd_service.dart';

/// AI Confidence level for predictions
enum AIConfidence { low, medium, high, veryHigh }

/// Range estimation result with AI insights
class RangeEstimation {
  final double minRangeKm;
  final double maxRangeKm;
  final double predictedRangeKm;
  final AIConfidence confidence;
  final String aiInsight;
  final List<String> factors;
  final double efficiencyScore;
  final String drivingRecommendation;
  final Map<String, double> scenarioRanges;

  RangeEstimation({
    required this.minRangeKm,
    required this.maxRangeKm,
    required this.predictedRangeKm,
    required this.confidence,
    required this.aiInsight,
    required this.factors,
    required this.efficiencyScore,
    required this.drivingRecommendation,
    required this.scenarioRanges,
  });

  String get rangeDisplay => '${minRangeKm.toInt()}-${maxRangeKm.toInt()} km';
  String get preciseDisplay => '${predictedRangeKm.toInt()} km';
}

/// AI Analysis result for vehicle condition
class VehicleAnalysis {
  final double overallHealth;
  final double batteryCondition;
  final double efficiencyRating;
  final String conditionSummary;
  final List<AIInsight> insights;
  final List<String> recommendations;
  final Map<String, dynamic> metrics;

  VehicleAnalysis({
    required this.overallHealth,
    required this.batteryCondition,
    required this.efficiencyRating,
    required this.conditionSummary,
    required this.insights,
    required this.recommendations,
    required this.metrics,
  });
}

/// Individual AI insight
class AIInsight {
  final String category;
  final String title;
  final String description;
  final double score;
  final String trend; // "improving", "stable", "declining"
  final IconType iconType;

  AIInsight({
    required this.category,
    required this.title,
    required this.description,
    required this.score,
    required this.trend,
    required this.iconType,
  });
}

enum IconType { battery, speed, temp, efficiency, range, warning, tip }

/// Self-Aware AI Service for Distance Estimation
class DistanceAIService extends ChangeNotifier {
  static final DistanceAIService _instance = DistanceAIService._internal();
  factory DistanceAIService() => _instance;
  DistanceAIService._internal();

  final OBDService _obd = OBDService();
  final Random _random = Random();

  RangeEstimation? _lastEstimation;
  VehicleAnalysis? _lastAnalysis;
  bool _isAnalyzing = false;
  String _aiThought = '';

  RangeEstimation? get lastEstimation => _lastEstimation;
  VehicleAnalysis? get lastAnalysis => _lastAnalysis;
  bool get isAnalyzing => _isAnalyzing;
  String get aiThought => _aiThought;

  /// Initialize AI with OBD connection
  Future<void> initialize() async {
    if (!_obd.isConnected) {
      await _obd.connect();
    }
    await analyzeVehicle();
  }

  /// Estimate range for given battery SOC
  Future<RangeEstimation> estimateRange(double currentSoc) async {
    _isAnalyzing = true;
    _aiThought = 'Analyzing battery state...';
    notifyListeners();

    await Future.delayed(const Duration(milliseconds: 300));

    // Get vehicle data
    final params = _obd.currentParams;
    final trips = _obd.tripHistory;
    final batteryCapacity = _obd.batteryCapacityKwh;

    // Calculate available energy
    final availableEnergy = batteryCapacity * (currentSoc / 100);

    // Step 1: Analyze consumption patterns
    _aiThought = 'Learning from your ${trips.length} trips...';
    notifyListeners();
    await Future.delayed(const Duration(milliseconds: 200));

    final avgEfficiency = _obd.getAverageEfficiency(); // km/kWh
    final ecoEfficiency = _getEfficiencyForStyle('eco', trips);
    final normalEfficiency = _getEfficiencyForStyle('normal', trips);
    final sportyEfficiency = _getEfficiencyForStyle('sporty', trips);

    // Step 2: Consider environmental factors
    _aiThought = 'Evaluating environmental conditions...';
    notifyListeners();
    await Future.delayed(const Duration(milliseconds: 200));

    double tempFactor = _calculateTempFactor(params.ambientTemp);
    double hvacFactor = params.hvacPower > 0 ? 0.92 : 1.0;
    double batteryHealthFactor = params.batteryHealth / 100;

    // Step 3: Calculate range scenarios
    _aiThought = 'Computing range scenarios...';
    notifyListeners();
    await Future.delayed(const Duration(milliseconds: 200));

    final baseRange = availableEnergy * avgEfficiency;
    final adjustedRange = baseRange * tempFactor * hvacFactor * batteryHealthFactor;

    // Calculate min/max with safety margins
    final minRange = adjustedRange * 0.85; // Conservative
    final maxRange = adjustedRange * 1.15; // Optimistic
    final predictedRange = adjustedRange;

    // Scenario ranges
    final scenarios = {
      'highway': availableEnergy * normalEfficiency * 0.85 * tempFactor,
      'city': availableEnergy * normalEfficiency * 1.10 * tempFactor,
      'eco_mode': availableEnergy * ecoEfficiency * tempFactor,
      'sport_mode': availableEnergy * sportyEfficiency * tempFactor,
      'with_hvac': adjustedRange * 0.88,
      'optimal': availableEnergy * ecoEfficiency * 1.05,
    };

    // Determine factors and insights
    List<String> factors = [];
    if (tempFactor < 0.95) factors.add('Cold weather reducing range');
    if (tempFactor > 1.02) factors.add('Ideal temperature conditions');
    if (hvacFactor < 1.0) factors.add('HVAC drawing ${params.hvacPower.toStringAsFixed(1)} kW');
    if (batteryHealthFactor < 0.95) factors.add('Battery aging affecting capacity');
    if (trips.isNotEmpty) factors.add('Based on ${trips.length} trip analysis');

    // Generate AI insight
    final insight = _generateAIInsight(currentSoc, predictedRange, trips, params);

    // Driving recommendation
    final recommendation = _generateRecommendation(currentSoc, predictedRange, params);

    // Confidence based on data quality
    final confidence = _calculateConfidence(trips.length, params.isConnected);

    // Efficiency score
    final efficiencyScore = _calculateEfficiencyScore(trips);

    _lastEstimation = RangeEstimation(
      minRangeKm: minRange,
      maxRangeKm: maxRange,
      predictedRangeKm: predictedRange,
      confidence: confidence,
      aiInsight: insight,
      factors: factors,
      efficiencyScore: efficiencyScore,
      drivingRecommendation: recommendation,
      scenarioRanges: scenarios,
    );

    _aiThought = 'Analysis complete';
    _isAnalyzing = false;
    notifyListeners();

    return _lastEstimation!;
  }

  /// Analyze overall vehicle condition
  Future<VehicleAnalysis> analyzeVehicle() async {
    _isAnalyzing = true;
    _aiThought = 'Performing vehicle diagnostics...';
    notifyListeners();

    await Future.delayed(const Duration(milliseconds: 500));

    final params = _obd.currentParams;
    final trips = _obd.tripHistory;

    // Calculate metrics
    final batteryHealth = params.batteryHealth;
    final avgConsumption = _obd.getAverageConsumption();
    final efficiency = _obd.getAverageEfficiency();

    // Overall health score
    final overallHealth = (batteryHealth * 0.4 + 
                           params.efficiencyScore * 0.3 + 
                           _calculateTripHealthScore(trips) * 0.3);

    // Generate insights
    List<AIInsight> insights = [];

    // Battery insight
    insights.add(AIInsight(
      category: 'battery',
      title: 'Battery Health',
      description: batteryHealth >= 95 
          ? 'Excellent condition, minimal degradation detected'
          : batteryHealth >= 85 
              ? 'Good health, normal wear for mileage'
              : 'Consider battery inspection at next service',
      score: batteryHealth,
      trend: batteryHealth >= 90 ? 'stable' : 'declining',
      iconType: IconType.battery,
    ));

    // Efficiency insight
    final effScore = params.efficiencyScore;
    insights.add(AIInsight(
      category: 'efficiency',
      title: 'Driving Efficiency',
      description: effScore >= 85 
          ? 'Your driving style maximizes range'
          : effScore >= 70 
              ? 'Room for improvement in efficiency'
              : 'Consider eco driving techniques',
      score: effScore,
      trend: _getEfficiencyTrend(trips),
      iconType: IconType.efficiency,
    ));

    // Range consistency
    final rangeVariation = _calculateRangeVariation(trips);
    insights.add(AIInsight(
      category: 'range',
      title: 'Range Consistency',
      description: rangeVariation < 15 
          ? 'Predictable range based on your patterns'
          : 'Range varies based on driving conditions',
      score: 100 - rangeVariation,
      trend: 'stable',
      iconType: IconType.range,
    ));

    // Temperature handling
    insights.add(AIInsight(
      category: 'thermal',
      title: 'Thermal Management',
      description: params.batteryTemp < 35 && params.batteryTemp > 15
          ? 'Battery operating in optimal temperature range'
          : 'Temperature affecting battery performance',
      score: _getThermalScore(params.batteryTemp),
      trend: 'stable',
      iconType: IconType.temp,
    ));

    // Recommendations
    List<String> recommendations = [];
    if (avgConsumption > 16) {
      recommendations.add('Enable Eco mode for 8-12% more range');
    }
    if (params.hvacPower > 1.5) {
      recommendations.add('Pre-condition while plugged in to save battery');
    }
    if (batteryHealth < 90) {
      recommendations.add('Avoid frequent DC fast charging');
    }
    if (efficiency < 6.0) {
      recommendations.add('Reduce highway speeds for better efficiency');
    }
    if (recommendations.isEmpty) {
      recommendations.add('Your driving habits are optimized for maximum range!');
    }

    // Condition summary
    String summary;
    if (overallHealth >= 90) {
      summary = 'Excellent condition - Your EV is performing optimally';
    } else if (overallHealth >= 75) {
      summary = 'Good condition - Minor optimizations possible';
    } else if (overallHealth >= 60) {
      summary = 'Fair condition - Review efficiency recommendations';
    } else {
      summary = 'Needs attention - Schedule a diagnostic check';
    }

    _lastAnalysis = VehicleAnalysis(
      overallHealth: overallHealth,
      batteryCondition: batteryHealth,
      efficiencyRating: efficiency,
      conditionSummary: summary,
      insights: insights,
      recommendations: recommendations,
      metrics: {
        'avg_consumption': avgConsumption,
        'efficiency_km_kwh': efficiency,
        'total_trips': trips.length,
        'battery_temp': params.batteryTemp,
        'odometer': params.odometer,
      },
    );

    _aiThought = 'Vehicle analysis complete';
    _isAnalyzing = false;
    notifyListeners();

    return _lastAnalysis!;
  }

  // Helper methods

  double _getEfficiencyForStyle(String style, List<TripRecord> trips) {
    final styleTips = trips.where((t) => t.drivingStyle == style).toList();
    if (styleTips.isEmpty) {
      // Default values
      switch (style) {
        case 'eco': return 7.5;
        case 'normal': return 6.5;
        case 'sporty': return 5.0;
        default: return 6.0;
      }
    }
    
    double totalKm = 0;
    double totalKwh = 0;
    for (var trip in styleTips) {
      totalKm += trip.distanceKm;
      totalKwh += trip.energyUsedKwh;
    }
    return totalKwh > 0 ? totalKm / totalKwh : 6.0;
  }

  double _calculateTempFactor(double temp) {
    // Optimal range: 20-25°C
    if (temp >= 20 && temp <= 25) return 1.05;
    if (temp >= 15 && temp < 20) return 1.0;
    if (temp > 25 && temp <= 30) return 1.0;
    if (temp >= 10 && temp < 15) return 0.95;
    if (temp > 30 && temp <= 35) return 0.95;
    if (temp >= 5 && temp < 10) return 0.88;
    if (temp > 35 && temp <= 40) return 0.90;
    if (temp < 5) return 0.75;
    return 0.85;
  }

  AIConfidence _calculateConfidence(int tripCount, bool isConnected) {
    if (!isConnected) return AIConfidence.low;
    if (tripCount >= 10) return AIConfidence.veryHigh;
    if (tripCount >= 5) return AIConfidence.high;
    if (tripCount >= 2) return AIConfidence.medium;
    return AIConfidence.low;
  }

  double _calculateEfficiencyScore(List<TripRecord> trips) {
    if (trips.isEmpty) return 75.0;
    
    final avgConsumption = trips.map((t) => t.avgConsumption).reduce((a, b) => a + b) / trips.length;
    
    if (avgConsumption < 12) return 100;
    if (avgConsumption < 14) return 90;
    if (avgConsumption < 16) return 80;
    if (avgConsumption < 18) return 70;
    if (avgConsumption < 20) return 60;
    return 50;
  }

  String _generateAIInsight(double soc, double range, List<TripRecord> trips, OBDParameters params) {
    if (trips.isEmpty) {
      return 'Connect more trips for personalized predictions.';
    }

    final avgTripDist = trips.map((t) => t.distanceKm).reduce((a, b) => a + b) / trips.length;
    final tripsLeft = (range / avgTripDist).floor();

    if (soc > 80) {
      return 'Fully charged! Based on your driving patterns, you can complete ~$tripsLeft of your typical trips.';
    } else if (soc > 50) {
      return 'Good charge level. Your average trip is ${avgTripDist.toInt()} km - you have range for ~$tripsLeft trips.';
    } else if (soc > 20) {
      return 'Consider charging soon. With ${range.toInt()} km range, plan your next charging stop.';
    } else {
      return 'Low battery! Find a charger within ${range.toInt()} km. Eco mode recommended.';
    }
  }

  String _generateRecommendation(double soc, double range, OBDParameters params) {
    if (soc > 80) {
      return 'Optimal for long trips';
    } else if (soc > 50) {
      if (params.hvacPower > 1.0) {
        return 'Reduce HVAC for +${(range * 0.08).toInt()} km';
      }
      return 'Enable Eco mode for +${(range * 0.12).toInt()} km';
    } else if (soc > 20) {
      return 'Limit highway speeds to extend range';
    } else {
      return 'Find nearest charger immediately';
    }
  }

  double _calculateTripHealthScore(List<TripRecord> trips) {
    if (trips.isEmpty) return 80;
    
    // Check for efficient trips
    final ecoTrips = trips.where((t) => t.drivingStyle == 'eco').length;
    final ecoRatio = ecoTrips / trips.length;
    
    return 60 + (ecoRatio * 40);
  }

  String _getEfficiencyTrend(List<TripRecord> trips) {
    if (trips.length < 3) return 'stable';
    
    // Compare recent vs older trips
    final recent = trips.take(3).map((t) => t.avgConsumption).reduce((a, b) => a + b) / 3;
    final older = trips.skip(3).take(3).map((t) => t.avgConsumption).reduce((a, b) => a + b) / min(3, trips.length - 3);
    
    if (recent < older - 1) return 'improving';
    if (recent > older + 1) return 'declining';
    return 'stable';
  }

  double _calculateRangeVariation(List<TripRecord> trips) {
    if (trips.length < 2) return 10;
    
    final efficiencies = trips.map((t) => t.efficiencyKmPerKwh).toList();
    final avg = efficiencies.reduce((a, b) => a + b) / efficiencies.length;
    
    final variance = efficiencies.map((e) => pow(e - avg, 2)).reduce((a, b) => a + b) / efficiencies.length;
    final stdDev = sqrt(variance);
    
    return (stdDev / avg * 100).clamp(5, 50);
  }

  double _getThermalScore(double temp) {
    if (temp >= 20 && temp <= 30) return 100;
    if (temp >= 15 && temp < 20) return 90;
    if (temp > 30 && temp <= 35) return 85;
    if (temp >= 10 && temp < 15) return 80;
    if (temp > 35 && temp <= 40) return 70;
    return 60;
  }
}
