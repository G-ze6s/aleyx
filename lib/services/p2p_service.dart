/// P2P Charging Network Service
/// Manages renter stations, user sessions, and P2P charging flow
library;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// User type enum
enum UserType {
  driver,  // EV driver looking for chargers
  renter,  // Home charger owner renting out
}

/// Charger type enum
enum ChargerType {
  level1, // 120V, 1.4kW - slow
  level2, // 240V, 7.2kW - standard home
  dcFast, // DC, 50kW+ - commercial
}

/// Station type for map markers
enum StationType {
  commercial,  // Official charging stations
  p2p,         // Peer-to-peer home chargers
  amenity,     // Nearby amenities
}

/// Amenity types (7 as requested)
enum AmenityType {
  cafe,         // Coffee shop
  restaurant,   // Food
  restroom,     // Toilets
  wifi,         // Free WiFi
  shopping,     // Mall/stores
  parking,      // Parking lot
  atm,          // ATM/Bank
}

/// P2P Renter Station Model
class RenterStation {
  final String id;
  final String ownerId;
  final String ownerName;
  final String address;
  final double latitude;
  final double longitude;
  final ChargerType chargerType;
  final double pricePerKwh;  // POL per kWh
  final bool isAvailable;
  final double rating;
  final int totalSessions;
  final String? notes;
  final List<String> amenities; // Nearby amenities

  RenterStation({
    required this.id,
    required this.ownerId,
    required this.ownerName,
    required this.address,
    required this.latitude,
    required this.longitude,
    required this.chargerType,
    required this.pricePerKwh,
    this.isAvailable = true,
    this.rating = 5.0,
    this.totalSessions = 0,
    this.notes,
    this.amenities = const [],
  });

  String get chargerTypeLabel {
    switch (chargerType) {
      case ChargerType.level1:
        return 'Level 1 (1.4 kW)';
      case ChargerType.level2:
        return 'Level 2 (7.2 kW)';
      case ChargerType.dcFast:
        return 'DC Fast (50 kW)';
    }
  }

  double get estimatedKwPerHour {
    switch (chargerType) {
      case ChargerType.level1:
        return 1.4;
      case ChargerType.level2:
        return 7.2;
      case ChargerType.dcFast:
        return 50.0;
    }
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'owner_id': ownerId,
    'owner_name': ownerName,
    'address': address,
    'latitude': latitude,
    'longitude': longitude,
    'charger_type': chargerType.name,
    'price_per_kwh': pricePerKwh,
    'is_available': isAvailable,
    'rating': rating,
    'total_sessions': totalSessions,
    'notes': notes,
    'amenities': amenities,
  };

  factory RenterStation.fromJson(Map<String, dynamic> json) => RenterStation(
    id: json['id'] ?? '',
    ownerId: json['owner_id'] ?? '',
    ownerName: json['owner_name'] ?? 'Unknown',
    address: json['address'] ?? '',
    latitude: (json['latitude'] ?? 0).toDouble(),
    longitude: (json['longitude'] ?? 0).toDouble(),
    chargerType: ChargerType.values.firstWhere(
      (e) => e.name == json['charger_type'],
      orElse: () => ChargerType.level2,
    ),
    pricePerKwh: (json['price_per_kwh'] ?? 0.05).toDouble(),
    isAvailable: json['is_available'] ?? true,
    rating: (json['rating'] ?? 5.0).toDouble(),
    totalSessions: json['total_sessions'] ?? 0,
    notes: json['notes'],
    amenities: List<String>.from(json['amenities'] ?? []),
  );
}

/// Commercial Charging Station Model
class ChargingStation {
  final String id;
  final String name;
  final String address;
  final double latitude;
  final double longitude;
  final int availablePorts;
  final int totalPorts;
  final double maxPowerKw;
  final double pricePerKwh;
  final bool isOperational;
  final double distanceMiles;

  ChargingStation({
    required this.id,
    required this.name,
    required this.address,
    required this.latitude,
    required this.longitude,
    required this.availablePorts,
    required this.totalPorts,
    required this.maxPowerKw,
    required this.pricePerKwh,
    this.isOperational = true,
    this.distanceMiles = 0,
  });
}

/// Amenity Model
class Amenity {
  final String id;
  final String name;
  final AmenityType type;
  final double latitude;
  final double longitude;
  final double distanceMeters;

  Amenity({
    required this.id,
    required this.name,
    required this.type,
    required this.latitude,
    required this.longitude,
    this.distanceMeters = 0,
  });

  IconData get icon {
    switch (type) {
      case AmenityType.cafe:
        return Icons.coffee;
      case AmenityType.restaurant:
        return Icons.restaurant;
      case AmenityType.restroom:
        return Icons.wc;
      case AmenityType.wifi:
        return Icons.wifi;
      case AmenityType.shopping:
        return Icons.shopping_bag;
      case AmenityType.parking:
        return Icons.local_parking;
      case AmenityType.atm:
        return Icons.atm;
    }
  }
}

/// P2P Service - Manages the peer-to-peer charging network
class P2PService extends ChangeNotifier {
  static final P2PService _instance = P2PService._internal();
  factory P2PService() => _instance;
  P2PService._internal();

  // Current user type
  UserType _userType = UserType.driver;
  UserType get userType => _userType;

  // Renter's own station (if they are a renter)
  RenterStation? _myStation;
  RenterStation? get myStation => _myStation;

  // Nearby P2P stations (for drivers)
  List<RenterStation> _nearbyP2PStations = [];
  List<RenterStation> get nearbyP2PStations => _nearbyP2PStations;

  // Commercial stations
  List<ChargingStation> _commercialStations = [];
  List<ChargingStation> get commercialStations => _commercialStations;

  // Nearby amenities
  List<Amenity> _amenities = [];
  List<Amenity> get amenities => _amenities;

  // Renter earnings
  double _totalEarnings = 0;
  double get totalEarnings => _totalEarnings;

  int _totalSessionsHosted = 0;
  int get totalSessionsHosted => _totalSessionsHosted;

  /// Set user type (driver or renter)
  void setUserType(UserType type) {
    _userType = type;
    notifyListeners();
    debugPrint('👤 User type set to: ${type.name}');
  }

  /// Initialize with mock data for demo (3 nearby renters in small streets)
  void initializeMockData() {
    // 3 P2P Renters nearby (in small streets as requested)
    _nearbyP2PStations = [
      RenterStation(
        id: 'p2p_001',
        ownerId: 'owner_001',
        ownerName: 'Rahul M.',
        address: '12 Gandhi Lane, Sector 7',
        latitude: 12.9725,
        longitude: 77.5945,
        chargerType: ChargerType.level2,
        pricePerKwh: 0.04,
        rating: 4.8,
        totalSessions: 23,
        notes: 'Covered parking, available 8AM-10PM',
        amenities: ['cafe', 'wifi'],
      ),
      RenterStation(
        id: 'p2p_002',
        ownerId: 'owner_002',
        ownerName: 'Priya S.',
        address: '45 Nehru Street, Sector 5',
        latitude: 12.9710,
        longitude: 77.5960,
        chargerType: ChargerType.level2,
        pricePerKwh: 0.035,
        rating: 4.9,
        totalSessions: 47,
        notes: 'Pet friendly, restroom available',
        amenities: ['restroom', 'parking'],
      ),
      RenterStation(
        id: 'p2p_003',
        ownerId: 'owner_003',
        ownerName: 'Amit K.',
        address: '78 Tagore Road, Sector 3',
        latitude: 12.9690,
        longitude: 77.5920,
        chargerType: ChargerType.level1,
        pricePerKwh: 0.025,
        rating: 4.5,
        totalSessions: 12,
        notes: 'Slow charging, best for overnight',
        amenities: ['wifi'],
      ),
    ];

    // Commercial stations
    _commercialStations = [
      ChargingStation(
        id: 'cs_001',
        name: 'AELYX Prime Hub',
        address: 'Sector 7 Main Road',
        latitude: 12.9740,
        longitude: 77.5950,
        availablePorts: 4,
        totalPorts: 6,
        maxPowerKw: 150,
        pricePerKwh: 0.065,
        distanceMiles: 0.3,
      ),
      ChargingStation(
        id: 'cs_002',
        name: 'EV Power Station',
        address: 'MG Road Junction',
        latitude: 12.9760,
        longitude: 77.5980,
        availablePorts: 2,
        totalPorts: 4,
        maxPowerKw: 50,
        pricePerKwh: 0.055,
        distanceMiles: 0.8,
      ),
      ChargingStation(
        id: 'cs_003',
        name: 'Green Charge Point',
        address: 'Tech Park Area',
        latitude: 12.9680,
        longitude: 77.5900,
        availablePorts: 6,
        totalPorts: 8,
        maxPowerKw: 100,
        pricePerKwh: 0.06,
        distanceMiles: 1.2,
      ),
    ];

    // 7 Amenity types nearby
    _amenities = [
      Amenity(id: 'am_1', name: 'Coffee Day', type: AmenityType.cafe, latitude: 12.9728, longitude: 77.5948, distanceMeters: 50),
      Amenity(id: 'am_2', name: 'Biryani House', type: AmenityType.restaurant, latitude: 12.9730, longitude: 77.5952, distanceMeters: 80),
      Amenity(id: 'am_3', name: 'Public Restroom', type: AmenityType.restroom, latitude: 12.9722, longitude: 77.5942, distanceMeters: 30),
      Amenity(id: 'am_4', name: 'Free WiFi Zone', type: AmenityType.wifi, latitude: 12.9726, longitude: 77.5949, distanceMeters: 20),
      Amenity(id: 'am_5', name: 'City Mall', type: AmenityType.shopping, latitude: 12.9735, longitude: 77.5960, distanceMeters: 150),
      Amenity(id: 'am_6', name: 'Multi-Level Parking', type: AmenityType.parking, latitude: 12.9720, longitude: 77.5940, distanceMeters: 40),
      Amenity(id: 'am_7', name: 'SBI ATM', type: AmenityType.atm, latitude: 12.9732, longitude: 77.5955, distanceMeters: 100),
    ];

    notifyListeners();
    debugPrint('📍 Initialized mock data: ${_nearbyP2PStations.length} P2P, ${_commercialStations.length} commercial, ${_amenities.length} amenities');
  }

  /// Renter: Set up their charging station
  void setupRenterStation({
    required String address,
    required ChargerType chargerType,
    required double pricePerKwh,
    String? notes,
  }) {
    _myStation = RenterStation(
      id: 'my_station_${DateTime.now().millisecondsSinceEpoch}',
      ownerId: 'current_user',
      ownerName: 'You',
      address: address,
      latitude: 12.9725, // Would come from GPS in production
      longitude: 77.5945,
      chargerType: chargerType,
      pricePerKwh: pricePerKwh,
      notes: notes,
    );

    notifyListeners();
    debugPrint('🏠 Renter station setup: ${_myStation!.address}');
  }

  /// Renter: Update station availability
  void setStationAvailability(bool available) {
    if (_myStation != null) {
      _myStation = RenterStation(
        id: _myStation!.id,
        ownerId: _myStation!.ownerId,
        ownerName: _myStation!.ownerName,
        address: _myStation!.address,
        latitude: _myStation!.latitude,
        longitude: _myStation!.longitude,
        chargerType: _myStation!.chargerType,
        pricePerKwh: _myStation!.pricePerKwh,
        isAvailable: available,
        rating: _myStation!.rating,
        totalSessions: _myStation!.totalSessions,
        notes: _myStation!.notes,
      );
      notifyListeners();
    }
  }

  /// Renter: Record earnings from a session
  void recordEarnings(double polAmount, double kwh) {
    _totalEarnings += polAmount;
    _totalSessionsHosted++;
    notifyListeners();
    debugPrint('💰 Recorded earnings: $polAmount POL for $kwh kWh');
  }

  /// Get filtered stations by type
  List<dynamic> getStationsByType(StationType type) {
    switch (type) {
      case StationType.commercial:
        return _commercialStations;
      case StationType.p2p:
        return _nearbyP2PStations;
      case StationType.amenity:
        return _amenities;
    }
  }
}
