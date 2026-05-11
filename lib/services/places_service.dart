import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';

/// Service for fetching nearby places using Google Places API
class PlacesService {
  static const String _apiKey = 'AIzaSyDwxFKvbczS420eG23wPCYegBs_K10vwg4';
  static const String _baseUrl = 'https://maps.googleapis.com/maps/api/place';

  /// Fetches nearby EV charging stations
  static Future<List<NearbyPlace>> fetchEVChargingStations({
    required double latitude,
    required double longitude,
    int radius = 5000, // 5km default
  }) async {
    return _fetchNearbyPlaces(
      latitude: latitude,
      longitude: longitude,
      radius: radius,
      type: 'electric_vehicle_charging_station',
      keyword: 'EV charging',
    );
  }

  /// Fetches nearby hotels
  static Future<List<NearbyPlace>> fetchHotels({
    required double latitude,
    required double longitude,
    int radius = 1000, // 1km default for hotels
  }) async {
    return _fetchNearbyPlaces(
      latitude: latitude,
      longitude: longitude,
      radius: radius,
      type: 'lodging',
      keyword: 'hotel',
    );
  }

  /// Fetches nearby entertainment places (restaurants, cafes, shopping, etc.)
  static Future<List<NearbyPlace>> fetchEntertainmentPlaces({
    required double latitude,
    required double longitude,
    int radius = 1700, // 1.7km default for entertainment (15% reduction)
  }) async {
    final List<NearbyPlace> allPlaces = [];

    // Fetch multiple types of entertainment
    final types = ['restaurant', 'cafe', 'shopping_mall', 'movie_theater'];
    
    for (final type in types) {
      try {
        final places = await _fetchNearbyPlaces(
          latitude: latitude,
          longitude: longitude,
          radius: radius,
          type: type,
        );
        allPlaces.addAll(places);
      } catch (e) {
        debugPrint('Error fetching $type: $e');
      }
    }

    // Remove duplicates and sort by distance
    final uniquePlaces = <String, NearbyPlace>{};
    for (final place in allPlaces) {
      uniquePlaces[place.placeId] = place;
    }

    final result = uniquePlaces.values.toList();
    result.sort((a, b) => (a.distance ?? 0).compareTo(b.distance ?? 0));
    
    return result;
  }

  /// Generic method to fetch nearby places
  static Future<List<NearbyPlace>> _fetchNearbyPlaces({
    required double latitude,
    required double longitude,
    required int radius,
    required String type,
    String? keyword,
  }) async {
    final url = Uri.parse(
      '$_baseUrl/nearbysearch/json?'
      'location=$latitude,$longitude'
      '&radius=$radius'
      '&type=$type'
      '${keyword != null ? '&keyword=$keyword' : ''}'
      '&key=$_apiKey',
    );

    try {
      final response = await http.get(url);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final results = data['results'] as List<dynamic>? ?? [];

        return results.map((json) {
          final location = json['geometry']?['location'];
          final lat = location?['lat']?.toDouble() ?? 0.0;
          final lng = location?['lng']?.toDouble() ?? 0.0;
          
          // Calculate distance
          final distance = _calculateDistance(latitude, longitude, lat, lng);

          return NearbyPlace(
            placeId: json['place_id'] ?? '',
            name: json['name'] ?? 'Unknown',
            address: json['vicinity'] ?? '',
            latitude: lat,
            longitude: lng,
            rating: (json['rating'] ?? 0.0).toDouble(),
            totalRatings: json['user_ratings_total'] ?? 0,
            isOpen: json['opening_hours']?['open_now'] ?? false,
            types: List<String>.from(json['types'] ?? []),
            photoReference: json['photos']?[0]?['photo_reference'],
            distance: distance,
            placeType: _getPlaceType(json['types'] ?? []),
          );
        }).toList();
      } else {
        debugPrint('Places API error: ${response.statusCode}');
        return [];
      }
    } catch (e) {
      debugPrint('Error fetching places: $e');
      return [];
    }
  }

  /// Calculate distance between two points in meters
  static double _calculateDistance(
    double lat1, double lon1,
    double lat2, double lon2,
  ) {
    const double earthRadius = 6371000; // meters
    final dLat = _toRadians(lat2 - lat1);
    final dLon = _toRadians(lon2 - lon1);
    final a = 
        _sin(dLat / 2) * _sin(dLat / 2) +
        _cos(_toRadians(lat1)) * _cos(_toRadians(lat2)) *
        _sin(dLon / 2) * _sin(dLon / 2);
    final c = 2 * _atan2(_sqrt(a), _sqrt(1 - a));
    return earthRadius * c;
  }

  static double _toRadians(double deg) => deg * 3.141592653589793 / 180;
  static double _sin(double x) => _taylorSin(x);
  static double _cos(double x) => _taylorCos(x);
  static double _sqrt(double x) => _newtonSqrt(x);
  static double _atan2(double y, double x) => _approximateAtan2(y, x);

  // Taylor series approximation for sin
  static double _taylorSin(double x) {
    // Normalize x to [-pi, pi]
    const pi = 3.141592653589793;
    while (x > pi) {
      x -= 2 * pi;
    }
    while (x < -pi) {
      x += 2 * pi;
    }
    
    double result = x;
    double term = x;
    for (int i = 1; i <= 10; i++) {
      term *= -x * x / ((2 * i) * (2 * i + 1));
      result += term;
    }
    return result;
  }

  // Taylor series approximation for cos
  static double _taylorCos(double x) {
    const pi = 3.141592653589793;
    while (x > pi) {
      x -= 2 * pi;
    }
    while (x < -pi) {
      x += 2 * pi;
    }
    
    double result = 1;
    double term = 1;
    for (int i = 1; i <= 10; i++) {
      term *= -x * x / ((2 * i - 1) * (2 * i));
      result += term;
    }
    return result;
  }

  // Newton's method for sqrt
  static double _newtonSqrt(double x) {
    if (x <= 0) return 0;
    double guess = x / 2;
    for (int i = 0; i < 20; i++) {
      guess = (guess + x / guess) / 2;
    }
    return guess;
  }

  // Approximation for atan2
  static double _approximateAtan2(double y, double x) {
    const pi = 3.141592653589793;
    if (x == 0) {
      if (y > 0) return pi / 2;
      if (y < 0) return -pi / 2;
      return 0;
    }
    double atan = _approximateAtan(y / x);
    if (x < 0) {
      if (y >= 0) return atan + pi;
      return atan - pi;
    }
    return atan;
  }

  static double _approximateAtan(double x) {
    // Use polynomial approximation
    if (x > 1) return 3.141592653589793 / 2 - _approximateAtan(1 / x);
    if (x < -1) return -3.141592653589793 / 2 - _approximateAtan(1 / x);
    
    // Polynomial approximation for |x| <= 1
    return x - (x * x * x) / 3 + (x * x * x * x * x) / 5;
  }

  /// Get a photo URL for a place
  static String getPhotoUrl(String photoReference, {int maxWidth = 400}) {
    return '$_baseUrl/photo?maxwidth=$maxWidth&photo_reference=$photoReference&key=$_apiKey';
  }

  /// Determine the place type category
  static PlaceType _getPlaceType(List<dynamic> types) {
    if (types.contains('electric_vehicle_charging_station') ||
        types.contains('car_charging_station')) {
      return PlaceType.evCharging;
    } else if (types.contains('lodging') || types.contains('hotel')) {
      return PlaceType.hotel;
    } else if (types.contains('restaurant') || types.contains('food')) {
      return PlaceType.restaurant;
    } else if (types.contains('cafe')) {
      return PlaceType.cafe;
    } else if (types.contains('shopping_mall') || types.contains('store')) {
      return PlaceType.shopping;
    } else if (types.contains('movie_theater')) {
      return PlaceType.entertainment;
    }
    return PlaceType.other;
  }
}

/// Enum for place types
enum PlaceType {
  evCharging,
  hotel,
  restaurant,
  cafe,
  shopping,
  entertainment,
  other,
}

/// Model for nearby places
class NearbyPlace {
  final String placeId;
  final String name;
  final String address;
  final double latitude;
  final double longitude;
  final double rating;
  final int totalRatings;
  final bool isOpen;
  final List<String> types;
  final String? photoReference;
  final double? distance;
  final PlaceType placeType;

  const NearbyPlace({
    required this.placeId,
    required this.name,
    required this.address,
    required this.latitude,
    required this.longitude,
    required this.rating,
    required this.totalRatings,
    required this.isOpen,
    required this.types,
    this.photoReference,
    this.distance,
    required this.placeType,
  });

  /// Get formatted distance string
  String get distanceText {
    if (distance == null) return '';
    if (distance! < 1000) {
      return '${distance!.toStringAsFixed(0)} m';
    }
    return '${(distance! / 1000).toStringAsFixed(1)} km';
  }

  /// Get icon for place type
  String get typeIcon {
    switch (placeType) {
      case PlaceType.evCharging:
        return '⚡';
      case PlaceType.hotel:
        return '🏨';
      case PlaceType.restaurant:
        return '🍽️';
      case PlaceType.cafe:
        return '☕';
      case PlaceType.shopping:
        return '🛍️';
      case PlaceType.entertainment:
        return '🎬';
      case PlaceType.other:
        return '📍';
    }
  }

  /// Get type display name
  String get typeDisplayName {
    switch (placeType) {
      case PlaceType.evCharging:
        return 'EV Charging';
      case PlaceType.hotel:
        return 'Hotel';
      case PlaceType.restaurant:
        return 'Restaurant';
      case PlaceType.cafe:
        return 'Cafe';
      case PlaceType.shopping:
        return 'Shopping';
      case PlaceType.entertainment:
        return 'Entertainment';
      case PlaceType.other:
        return 'Place';
    }
  }
}
