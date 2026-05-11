import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/theme/app_colors.dart';
import '../../services/places_service.dart';
import '../../services/p2p_service.dart';

/// Screen showing nearby EV charging stations and entertainment places on a map
class NearbyPlacesScreen extends StatefulWidget {
  final bool showEntertainment;
  final int? initialTabIndex; // Optional: specify which tab to open (0=EV, 1=Rented, 2=Nearby)
  
  const NearbyPlacesScreen({
    super.key,
    this.showEntertainment = false, // false = EV stations, true = entertainment
    this.initialTabIndex, // If provided, overrides showEntertainment
  });

  @override
  State<NearbyPlacesScreen> createState() => _NearbyPlacesScreenState();
}

class _NearbyPlacesScreenState extends State<NearbyPlacesScreen>
    with SingleTickerProviderStateMixin {
  GoogleMapController? _mapController;
  Position? _currentPosition;
  bool _isLoading = true;
  String? _errorMessage;
  
  List<NearbyPlace> _evStations = [];
  List<RenterStation> _rentedStations = []; // P2P rented stations
  List<NearbyPlace> _entertainmentPlaces = [];
  Set<Marker> _markers = {};
  NearbyPlace? _selectedPlace;
  
  BitmapDescriptor? _smallRedMarker;
  BitmapDescriptor? _smallBlueMarker;
  BitmapDescriptor? _smallPurpleMarker; // P2P stations
  
  // Filter state for Rented Stations
  String? _filterBrand;
  ChargerType? _filterChargerType;
  final bool _showFilters = false;
  
  // Static rented charger locations
  static final List<RenterStation> _staticRentedStations = [
    RenterStation(
      id: 'p2p_001',
      ownerId: 'owner_001',
      ownerName: 'Rahul M.',
      address: '12 Gandhi Lane, Sector 7',
      latitude: 12.9725,
      longitude: 77.5945,
      chargerType: ChargerType.level2,
      pricePerKwh: 0.05,
      rating: 4.8,
      totalSessions: 23,
      notes: 'Tesla - Covered parking, available 8AM-10PM',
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
      pricePerKwh: 0.05,
      rating: 4.9,
      totalSessions: 47,
      notes: 'ChargePoint - Pet friendly, restroom available',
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
      pricePerKwh: 0.05,
      rating: 4.5,
      totalSessions: 12,
      notes: 'Wallbox - Slow charging, best for overnight',
      amenities: ['wifi'],
    ),
    RenterStation(
      id: 'p2p_004',
      ownerId: 'owner_004',
      ownerName: 'Sneha R.',
      address: '23 Park Avenue, Sector 9',
      latitude: 12.9750,
      longitude: 77.5990,
      chargerType: ChargerType.level2,
      pricePerKwh: 0.05,
      rating: 4.7,
      totalSessions: 35,
      notes: 'JuiceBox - 24/7 available',
      amenities: ['parking', 'wifi'],
    ),
    RenterStation(
      id: 'p2p_005',
      ownerId: 'owner_005',
      ownerName: 'Vikram P.',
      address: '56 Lake Road, Sector 2',
      latitude: 12.9665,
      longitude: 77.5880,
      chargerType: ChargerType.level1,
      pricePerKwh: 0.05,
      rating: 4.6,
      totalSessions: 18,
      notes: 'Grizzl-E - Home charging station',
      amenities: ['restroom'],
    ),
  ];
  
  late TabController _tabController;
  int _currentTabIndex = 0; // 0 = EV, 1 = Rented Stations, 2 = Nearby

  // Dark map style for cyberpunk look
  static const String _darkMapStyle = '''
[
  {"elementType": "geometry", "stylers": [{"color": "#1d1d1d"}]},
  {"elementType": "labels.text.fill", "stylers": [{"color": "#757575"}]},
  {"elementType": "labels.text.stroke", "stylers": [{"color": "#212121"}]},
  {"featureType": "administrative", "elementType": "geometry", "stylers": [{"color": "#757575"}]},
  {"featureType": "poi", "elementType": "labels.text.fill", "stylers": [{"color": "#757575"}]},
  {"featureType": "poi.park", "elementType": "geometry", "stylers": [{"color": "#181818"}]},
  {"featureType": "poi.park", "elementType": "labels.text.fill", "stylers": [{"color": "#616161"}]},
  {"featureType": "road", "elementType": "geometry.fill", "stylers": [{"color": "#2c2c2c"}]},
  {"featureType": "road", "elementType": "labels.text.fill", "stylers": [{"color": "#8a8a8a"}]},
  {"featureType": "road.arterial", "elementType": "geometry", "stylers": [{"color": "#373737"}]},
  {"featureType": "road.highway", "elementType": "geometry", "stylers": [{"color": "#3c3c3c"}]},
  {"featureType": "road.highway.controlled_access", "elementType": "geometry", "stylers": [{"color": "#4e4e4e"}]},
  {"featureType": "road.local", "elementType": "labels.text.fill", "stylers": [{"color": "#616161"}]},
  {"featureType": "transit", "elementType": "labels.text.fill", "stylers": [{"color": "#757575"}]},
  {"featureType": "water", "elementType": "geometry", "stylers": [{"color": "#000000"}]},
  {"featureType": "water", "elementType": "labels.text.fill", "stylers": [{"color": "#3d3d3d"}]}
]
''';

  @override
  void initState() {
    super.initState();
    // Determine initial tab: use initialTabIndex if provided, else showEntertainment
    if (widget.initialTabIndex != null) {
      _currentTabIndex = widget.initialTabIndex!.clamp(0, 2);
    } else {
      _currentTabIndex = widget.showEntertainment ? 2 : 0;
    }
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: _currentTabIndex,
    );
    _tabController.addListener(_onTabChanged);
    _createCustomMarkers();
    _initializeLocation();
  }

  Future<void> _createCustomMarkers() async {
    _smallRedMarker = await _createSmallDotMarker(AppColors.primary);
    _smallBlueMarker = await _createSmallDotMarker(Colors.blue);
    _smallPurpleMarker = await _createSmallDotMarker(Colors.purpleAccent);
  }

  Future<BitmapDescriptor> _createSmallDotMarker(Color color) async {
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final Canvas canvas = Canvas(recorder);
    const double size = 24;
    
    // Draw outer circle (border)
    final Paint borderPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;
    canvas.drawCircle(const Offset(size / 2, size / 2), size / 2, borderPaint);
    
    // Draw inner circle (fill)
    final Paint fillPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    canvas.drawCircle(const Offset(size / 2, size / 2), size / 2 - 2, fillPaint);
    
    final ui.Image image = await recorder.endRecording().toImage(size.toInt(), size.toInt());
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    
    return BitmapDescriptor.bytes(data!.buffer.asUint8List());
  }

  @override
  void dispose() {
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    _mapController?.dispose();
    super.dispose();
  }

  void _onTabChanged() {
    if (_tabController.indexIsChanging) return;
    setState(() {
      _currentTabIndex = _tabController.index;
      _selectedPlace = null;
      _updateMarkers();
    });
  }

  Future<void> _initializeLocation() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      // Check location permissions
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        setState(() {
          _errorMessage = 'Location services are disabled. Please enable them.';
          _isLoading = false;
        });
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          setState(() {
            _errorMessage = 'Location permission denied';
            _isLoading = false;
          });
          return;
        }
      }

      if (permission == LocationPermission.deniedForever) {
        setState(() {
          _errorMessage = 'Location permissions permanently denied. Please enable in settings.';
          _isLoading = false;
        });
        return;
      }

      // Get current position
      _currentPosition = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );

      // Fetch nearby places
      await _fetchNearbyPlaces();

      setState(() {
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _errorMessage = 'Error getting location: $e';
        _isLoading = false;
      });
    }
  }

  Future<void> _fetchNearbyPlaces() async {
    if (_currentPosition == null) return;

    try {
      // Fetch EV stations (5km)
      _evStations = await PlacesService.fetchEVChargingStations(
        latitude: _currentPosition!.latitude,
        longitude: _currentPosition!.longitude,
      );
      _evStations.sort((a, b) => b.rating.compareTo(a.rating));

      // Use static rented P2P stations
      _rentedStations = _staticRentedStations;

      // Fetch entertainment places (2km)
      _entertainmentPlaces = await PlacesService.fetchEntertainmentPlaces(
        latitude: _currentPosition!.latitude,
        longitude: _currentPosition!.longitude,
      );
      _entertainmentPlaces.sort((a, b) => b.rating.compareTo(a.rating));

      _updateMarkers();
    } catch (e) {
      debugPrint('Error fetching places: $e');
    }
  }

  void _updateMarkers() {
    final Set<Marker> markers = {};

    // Add current location marker (small blue dot)
    if (_currentPosition != null) {
      markers.add(
        Marker(
          markerId: const MarkerId('current_location'),
          position: LatLng(_currentPosition!.latitude, _currentPosition!.longitude),
          icon: _smallBlueMarker ?? BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
          anchor: const Offset(0.5, 0.5),
        ),
      );
    }

    // Tab 0: EV Stations (red) + P2P (purple)
    if (_currentTabIndex == 0) {
      for (final place in _evStations) {
        markers.add(
          Marker(
            markerId: MarkerId(place.placeId),
            position: LatLng(place.latitude, place.longitude),
            icon: _smallRedMarker ?? BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
            anchor: const Offset(0.5, 0.5),
            onTap: () => _onMarkerTapped(place),
          ),
        );
      }
      // Also add P2P stations
      for (final p2pStation in _rentedStations) {
        if (p2pStation.isAvailable) {
          markers.add(
            Marker(
              markerId: MarkerId('p2p_${p2pStation.id}'),
              position: LatLng(p2pStation.latitude, p2pStation.longitude),
              icon: _smallPurpleMarker ?? BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueViolet),
              anchor: const Offset(0.5, 0.5),
              onTap: () => _onP2PMarkerTapped(p2pStation),
            ),
          );
        }
      }
    }
    // Tab 1: Rented Stations only (purple) with filters
    else if (_currentTabIndex == 1) {
      final filteredStations = _getFilteredRentedStations();
      for (final station in filteredStations) {
        markers.add(
          Marker(
            markerId: MarkerId('rented_${station.id}'),
            position: LatLng(station.latitude, station.longitude),
            icon: _smallPurpleMarker ?? BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueViolet),
            anchor: const Offset(0.5, 0.5),
            onTap: () => _onP2PMarkerTapped(station),
          ),
        );
      }
    }
    // Tab 2: Nearby places (red)
    else {
      for (final place in _entertainmentPlaces) {
        markers.add(
          Marker(
            markerId: MarkerId(place.placeId),
            position: LatLng(place.latitude, place.longitude),
            icon: _smallRedMarker ?? BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
            anchor: const Offset(0.5, 0.5),
            onTap: () => _onMarkerTapped(place),
          ),
        );
      }
    }

    setState(() {
      _markers = markers;
    });
  }
  
  List<RenterStation> _getFilteredRentedStations() {
    return _rentedStations.where((station) {
      // Filter by charger type
      if (_filterChargerType != null && station.chargerType != _filterChargerType) {
        return false;
      }
      // Filter by brand (check notes field which contains brand)
      if (_filterBrand != null && _filterBrand!.isNotEmpty) {
        final notes = station.notes?.toLowerCase() ?? '';
        if (!notes.contains(_filterBrand!.toLowerCase())) {
          return false;
        }
      }
      return station.isAvailable;
    }).toList();
  }

  void _onP2PMarkerTapped(RenterStation station) {
    // Show P2P station details in a bottom sheet
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border.all(color: Colors.purpleAccent.withOpacity(0.3)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.purpleAccent.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.home_work, color: Colors.purpleAccent, size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.purpleAccent.withOpacity(0.2),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text('P2P', style: TextStyle(
                              color: Colors.purpleAccent,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            )),
                          ),
                          const SizedBox(width: 8),
                          Text(station.ownerName, style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          )),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(station.address, style: TextStyle(
                        color: Colors.white.withOpacity(0.6),
                        fontSize: 12,
                      )),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                _buildP2PInfoChip(Icons.electric_bolt, station.chargerTypeLabel),
                const SizedBox(width: 8),
                _buildP2PInfoChip(Icons.monetization_on, '${station.pricePerKwh} POL/kWh'),
                const SizedBox(width: 8),
                _buildP2PInfoChip(Icons.star, station.rating.toStringAsFixed(1)),
              ],
            ),
            if (station.notes != null && station.notes!.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(station.notes!, style: TextStyle(
                color: Colors.white.withOpacity(0.5),
                fontSize: 12,
                fontStyle: FontStyle.italic,
              )),
            ],
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () {
                  Navigator.pop(context);
                  Navigator.pushNamed(context, '/p2p-map');
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.purpleAccent,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text('Book This Charger', style: TextStyle(
                  fontWeight: FontWeight.bold,
                )),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildP2PInfoChip(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.05),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white54, size: 14),
          const SizedBox(width: 4),
          Text(label, style: const TextStyle(
            color: Colors.white70,
            fontSize: 11,
          )),
        ],
      ),
    );
  }

  void _onMarkerTapped(NearbyPlace place) {
    setState(() {
      _selectedPlace = place;
    });
    
    _mapController?.animateCamera(
      CameraUpdate.newLatLngZoom(
        LatLng(place.latitude, place.longitude),
        16,
      ),
    );
  }

  void _centerOnUser() {
    if (_currentPosition != null && _mapController != null) {
      _mapController!.animateCamera(
        CameraUpdate.newLatLngZoom(
          LatLng(_currentPosition!.latitude, _currentPosition!.longitude),
          17,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: [
          // Map or Loading/Error state
          if (_isLoading)
            _buildLoadingState()
          else if (_errorMessage != null)
            _buildErrorState()
          else
            _buildMap(),

          // Tab Bar (moved to top, no header)
          if (!_isLoading && _errorMessage == null)
            Positioned(
              top: MediaQuery.of(context).padding.top + 16,
              left: 16,
              right: 16,
              child: _buildTabBar(),
            ),

          // Place detail card
          if (_selectedPlace != null)
            Positioned(
              bottom: 24,
              left: 16,
              right: 16,
              child: _buildPlaceCard(_selectedPlace!),
            ),

          // Places list (scrollable at bottom)
          if (!_isLoading && _errorMessage == null && _selectedPlace == null)
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: _buildPlacesList(),
            ),

          // FAB to center on user
          if (!_isLoading && _errorMessage == null)
            Positioned(
              bottom: 220, // Consistent bottom position for all tabs
              right: 16,
              child: FloatingActionButton(
                mini: true,
                backgroundColor: AppColors.primary,
                onPressed: _centerOnUser,
                child: const Icon(Icons.my_location, color: Colors.white),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTabBar() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.surfaceLight),
      ),
      child: TabBar(
        controller: _tabController,
        indicator: BoxDecoration(
          color: AppColors.primary,
          borderRadius: BorderRadius.circular(12),
        ),
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: Colors.transparent,
        labelColor: Colors.white,
        unselectedLabelColor: AppColors.textSecondary,
        labelStyle: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.bold,
        ),
        tabs: [
          Tab(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text('⚡'),
                const SizedBox(width: 4),
                Text('EV (${_evStations.length})'),
              ],
            ),
          ),
          Tab(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text('🔌'),
                const SizedBox(width: 4),
                Text('Rented (${_getFilteredRentedStations().length})'),
              ],
            ),
          ),
          Tab(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text('📍'),
                const SizedBox(width: 4),
                Text('Nearby (${_entertainmentPlaces.length})'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMap() {
    return GoogleMap(
      initialCameraPosition: CameraPosition(
        target: _currentPosition != null
            ? LatLng(_currentPosition!.latitude, _currentPosition!.longitude)
            : const LatLng(0, 0),
        zoom: 17,
      ),
      markers: _markers,
      myLocationEnabled: false,
      myLocationButtonEnabled: false,
      zoomControlsEnabled: false,
      mapToolbarEnabled: false,
      onMapCreated: (controller) {
        _mapController = controller;
        controller.setMapStyle(_darkMapStyle);
      },
      onTap: (_) {
        setState(() {
          _selectedPlace = null;
        });
      },
    );
  }

  Widget _buildLoadingState() {
    return Container(
      color: AppColors.background,
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 60,
              height: 60,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
              ),
            ),
            const SizedBox(height: 24),
            const Text(
              'Finding your location...',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 16,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorState() {
    return Container(
      color: AppColors.background,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.location_off,
                color: AppColors.error,
                size: 64,
              ),
              const SizedBox(height: 24),
              Text(
                _errorMessage ?? 'Unknown error',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: _initializeLocation,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPlacesList() {
    // Tab 1 (Rented Stations) has its own list
    if (_currentTabIndex == 1) {
      return _buildRentedStationsList();
    }
    
    List<NearbyPlace> places;
    String emptyMessage;
    switch (_currentTabIndex) {
      case 0:
        places = _evStations;
        emptyMessage = 'No EV charging stations found nearby';
        break;
      case 2:
      default:
        places = _entertainmentPlaces;
        emptyMessage = 'No nearby places found';
        break;
    }
    
    if (places.isEmpty) {
      return Container(
        height: _currentTabIndex == 0 ? 280 : 200, // EV tab has more space
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [
              AppColors.background,
              AppColors.background.withOpacity(0.8),
              Colors.transparent,
            ],
          ),
        ),
        child: Center(
          child: Text(
            emptyMessage,
            style: const TextStyle(color: AppColors.textSecondary),
          ),
        ),
      );
    }

    return Container(
      height: 200, // Same height for all tabs
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [
            AppColors.background,
            AppColors.background.withOpacity(0.95),
            Colors.transparent,
          ],
        ),
      ),
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 40, 16, 24),
        itemCount: places.length,
        itemBuilder: (context, index) {
          final place = places[index];
          return _buildPlaceListItem(place);
        },
      ),
    );
  }

  Widget _buildPlaceListItem(NearbyPlace place) {
    return GestureDetector(
      onTap: () => _onMarkerTapped(place),
      child: Container(
        width: 200,
        margin: const EdgeInsets.only(right: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.surfaceLight),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(place.typeIcon, style: const TextStyle(fontSize: 20)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    place.typeDisplayName,
                    style: TextStyle(
                      color: AppColors.primary,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1,
                    ),
                  ),
                ),
                if (place.isOpen)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.success.withOpacity(0.2),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      'OPEN',
                      style: TextStyle(
                        color: AppColors.success,
                        fontSize: 8,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              place.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.bold,
              ),
            ),
            const Spacer(),
            Row(
              children: [
                Icon(Icons.star, color: Colors.amber, size: 14),
                const SizedBox(width: 4),
                Text(
                  '${place.rating.toStringAsFixed(1)} (${place.totalRatings})',
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 11,
                  ),
                ),
                const Spacer(),
                Text(
                  place.distanceText,
                  style: TextStyle(
                    color: AppColors.primary,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
  
  // ─── Rented Stations List with Filters ─────────────────────────────────────
  Widget _buildRentedStationsList() {
    final filteredStations = _getFilteredRentedStations();
    
    return Column(
      children: [
        // Filter bar
        _buildFilterBar(),
        // Stations list
        Expanded(
          child: filteredStations.isEmpty
              ? Center(
                  child: Text(
                    'No rented stations match your filters',
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                )
              : Container(
                  height: 180,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [
                        AppColors.background,
                        AppColors.background.withOpacity(0.95),
                        Colors.transparent,
                      ],
                    ),
                  ),
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
                    itemCount: filteredStations.length,
                    itemBuilder: (context, index) {
                      final station = filteredStations[index];
                      return _buildRentedStationCard(station);
                    },
                  ),
                ),
        ),
      ],
    );
  }
  
  Widget _buildFilterBar() {
    return Container(
      height: 50,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          // Brand filter
          Expanded(
            child: GestureDetector(
              onTap: () => _showBrandFilterDialog(),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: _filterBrand != null ? const Color(0xFF8247E5).withOpacity(0.2) : AppColors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: _filterBrand != null ? const Color(0xFF8247E5) : AppColors.surfaceLight,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.electrical_services, size: 16, color: _filterBrand != null ? const Color(0xFF8247E5) : AppColors.textSecondary),
                    const SizedBox(width: 6),
                    Text(
                      _filterBrand ?? 'Any Brand',
                      style: TextStyle(
                        color: _filterBrand != null ? Colors.white : AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          // Charger type filter
          Expanded(
            child: GestureDetector(
              onTap: () => _showChargerTypeFilterDialog(),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: _filterChargerType != null ? const Color(0xFF8247E5).withOpacity(0.2) : AppColors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: _filterChargerType != null ? const Color(0xFF8247E5) : AppColors.surfaceLight,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.ev_station, size: 16, color: _filterChargerType != null ? const Color(0xFF8247E5) : AppColors.textSecondary),
                    const SizedBox(width: 6),
                    Text(
                      _filterChargerType == null ? 'L1 / L2' :
                      _filterChargerType == ChargerType.level1 ? 'L1' : 'L2',
                      style: TextStyle(
                        color: _filterChargerType != null ? Colors.white : AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          // Clear filters
          if (_filterBrand != null || _filterChargerType != null)
            GestureDetector(
              onTap: () {
                setState(() {
                  _filterBrand = null;
                  _filterChargerType = null;
                });
                _updateMarkers();
              },
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.red.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.clear, size: 16, color: Colors.red),
              ),
            ),
        ],
      ),
    );
  }
  
  void _showBrandFilterDialog() {
    final brands = ['Tesla', 'ChargePoint', 'JuiceBox', 'Wallbox', 'Grizzl-E', 'ClipperCreek'];
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => Container(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Select Brand', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: brands.map((brand) => GestureDetector(
                onTap: () {
                  setState(() => _filterBrand = brand);
                  _updateMarkers();
                  Navigator.pop(context);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(
                    color: _filterBrand == brand ? const Color(0xFF8247E5) : AppColors.surfaceLight,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(brand, style: const TextStyle(color: Colors.white)),
                ),
              )).toList(),
            ),
            const SizedBox(height: 16),
            GestureDetector(
              onTap: () {
                setState(() => _filterBrand = null);
                _updateMarkers();
                Navigator.pop(context);
              },
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  border: Border.all(color: AppColors.surfaceLight),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Center(child: Text('Clear Brand Filter', style: TextStyle(color: AppColors.textSecondary))),
              ),
            ),
          ],
        ),
      ),
    );
  }
  
  void _showChargerTypeFilterDialog() {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => Container(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Select Charger Type', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    onTap: () {
                      setState(() => _filterChargerType = ChargerType.level1);
                      _updateMarkers();
                      Navigator.pop(context);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      decoration: BoxDecoration(
                        color: _filterChargerType == ChargerType.level1 ? const Color(0xFF8247E5) : AppColors.surfaceLight,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        children: [
                          const Icon(Icons.battery_charging_full, color: Colors.white),
                          const SizedBox(height: 8),
                          const Text('Level 1', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                          Text('1.4 kW', style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: GestureDetector(
                    onTap: () {
                      setState(() => _filterChargerType = ChargerType.level2);
                      _updateMarkers();
                      Navigator.pop(context);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      decoration: BoxDecoration(
                        color: _filterChargerType == ChargerType.level2 ? const Color(0xFF8247E5) : AppColors.surfaceLight,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        children: [
                          const Icon(Icons.ev_station, color: Colors.white),
                          const SizedBox(height: 8),
                          const Text('Level 2', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                          Text('7.2 kW', style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            GestureDetector(
              onTap: () {
                setState(() => _filterChargerType = null);
                _updateMarkers();
                Navigator.pop(context);
              },
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  border: Border.all(color: AppColors.surfaceLight),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Center(child: Text('Show All Types', style: TextStyle(color: AppColors.textSecondary))),
              ),
            ),
          ],
        ),
      ),
    );
  }
  
  Widget _buildRentedStationCard(RenterStation station) {
    final notes = station.notes ?? '';
    final parts = notes.split(' | ');
    final brand = parts.isNotEmpty ? parts[0] : 'Unknown';
    final availableTime = parts.length > 1 ? parts[1] : '';
    
    return GestureDetector(
      onTap: () => _onP2PMarkerTapped(station),
      child: Container(
        width: 200,
        margin: const EdgeInsets.only(right: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.purpleAccent.withOpacity(0.3)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.purpleAccent.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.home, color: Colors.purpleAccent, size: 16),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    brand,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  station.chargerType == ChargerType.level1 ? Icons.battery_charging_full : Icons.ev_station,
                  size: 14,
                  color: const Color(0xFF8247E5),
                ),
                const SizedBox(width: 4),
                Text(
                  station.chargerType == ChargerType.level1 ? 'Level 1 (1.4kW)' : 'Level 2 (7.2kW)',
                  style: TextStyle(color: AppColors.textSecondary, fontSize: 11),
                ),
              ],
            ),
            if (availableTime.isNotEmpty) ...[
              const SizedBox(height: 4),
              Row(
                children: [
                  const Icon(Icons.access_time, size: 14, color: Color(0xFF8247E5)),
                  const SizedBox(width: 4),
                  Text(
                    availableTime,
                    style: TextStyle(color: AppColors.textSecondary, fontSize: 11),
                  ),
                ],
              ),
            ],
            const Spacer(),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const Icon(Icons.star, size: 14, color: Colors.amber),
                    const SizedBox(width: 2),
                    Text('${station.rating}', style: const TextStyle(color: Colors.white, fontSize: 11)),
                  ],
                ),
                Text(
                  '${station.pricePerKwh.toStringAsFixed(3)} POL/kWh',
                  style: const TextStyle(color: Color(0xFF8247E5), fontWeight: FontWeight.bold, fontSize: 11),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPlaceCard(NearbyPlace place) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.surfaceLight),
      ),
      child: Row(
        children: [
          // Icon
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppColors.primary.withOpacity(0.15),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Center(
              child: Text(place.typeIcon, style: const TextStyle(fontSize: 16)),
            ),
          ),
          const SizedBox(width: 10),
          // Info
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  place.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Icon(Icons.star, color: Colors.amber, size: 11),
                    const SizedBox(width: 3),
                    Text(
                      place.rating.toStringAsFixed(1),
                      style: const TextStyle(color: AppColors.textSecondary, fontSize: 10),
                    ),
                    const SizedBox(width: 6),
                    if (place.isOpen)
                      Container(
                        width: 5,
                        height: 5,
                        decoration: const BoxDecoration(
                          color: AppColors.success,
                          shape: BoxShape.circle,
                        ),
                      ),
                    if (place.isOpen)
                      const SizedBox(width: 3),
                    if (place.isOpen)
                      const Text(
                        'Open',
                        style: TextStyle(color: AppColors.success, fontSize: 10),
                      ),
                    const Spacer(),
                    Text(
                      place.distanceText,
                      style: TextStyle(
                        color: AppColors.primary,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          // Directions button
          GestureDetector(
            onTap: () => _openDirections(place),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: AppColors.primary,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.directions,
                color: Colors.white,
                size: 14,
              ),
            ),
          ),
          const SizedBox(width: 6),
          // Close button
          GestureDetector(
            onTap: () => setState(() => _selectedPlace = null),
            child: Icon(
              Icons.close,
              color: AppColors.textSecondary,
              size: 16,
            ),
          ),
        ],
      ),
    );
  }

  void _openDirections(NearbyPlace place) async {
    final url = 'https://www.google.com/maps/dir/?api=1&destination=${place.latitude},${place.longitude}&destination_place_id=${place.placeId}';
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }
}
