import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import '../../services/p2p_service.dart';
import '../../shared/widgets/aelyx_widgets.dart';

/// Enhanced Map Screen with Commercial, P2P, and Amenity markers
class EnhancedMapScreen extends StatefulWidget {
  const EnhancedMapScreen({super.key});

  @override
  State<EnhancedMapScreen> createState() => _EnhancedMapScreenState();
}

class _EnhancedMapScreenState extends State<EnhancedMapScreen> {
  final P2PService _p2pService = P2PService();
  
  // Filter toggles
  bool _showCommercial = true;
  bool _showP2P = true;
  bool _showAmenities = true;
  
  // Selected station for details
  dynamic _selectedStation;
  StationType? _selectedType;

  @override
  void initState() {
    super.initState();
    _p2pService.initializeMockData();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: [
          // Map Background
          Container(
            color: const Color(0xFF0F0F0F),
            child: CustomPaint(
              painter: _MapGridPainter(),
              child: Container(),
            ),
          ),

          // Station Markers
          ..._buildCommercialMarkers(),
          ..._buildP2PMarkers(),
          ..._buildAmenityMarkers(),

          // Top Header
          Positioned(
            top: 60,
            left: 16,
            right: 16,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _buildBackButton(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.8),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
                  ),
                  child: const Text(
                    'NEARBY CHARGERS',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      letterSpacing: 2.0,
                      fontSize: 12,
                    ),
                  ),
                ),
                _buildSearchButton(),
              ],
            ),
          ),

          // Filter Pills
          Positioned(
            top: 120,
            left: 16,
            right: 16,
            child: Row(
              children: [
                _buildFilterPill(
                  'Commercial',
                  _showCommercial,
                  AppColors.primary,
                  () => setState(() => _showCommercial = !_showCommercial),
                ),
                const SizedBox(width: 8),
                _buildFilterPill(
                  'P2P',
                  _showP2P,
                  const Color(0xFF8247E5),
                  () => setState(() => _showP2P = !_showP2P),
                ),
                const SizedBox(width: 8),
                _buildFilterPill(
                  'Amenities',
                  _showAmenities,
                  AppColors.success,
                  () => setState(() => _showAmenities = !_showAmenities),
                ),
              ],
            ),
          ),

          // Legend
          Positioned(
            bottom: _selectedStation != null ? 340 : 120,
            left: 16,
            child: _buildLegend(),
          ),

          // Station Detail Card
          if (_selectedStation != null)
            Positioned(
              bottom: 100,
              left: 16,
              right: 16,
              child: _buildDetailCard(),
            ),
        ],
      ),
    );
  }

  // ─── Commercial Station Markers ────────────────────────────────────────────
  List<Widget> _buildCommercialMarkers() {
    if (!_showCommercial) return [];
    
    // Positions for demo (would be calculated from lat/lng in production)
    final positions = [
      const Offset(200, 280),
      const Offset(300, 180),
      const Offset(120, 400),
    ];

    return _p2pService.commercialStations.asMap().entries.map((entry) {
      final station = entry.value;
      final pos = positions[entry.key % positions.length];
      
      return Positioned(
        left: pos.dx,
        top: pos.dy,
        child: GestureDetector(
          onTap: () => _selectStation(station, StationType.commercial),
          child: _buildMarker(
            icon: Icons.ev_station,
            color: AppColors.primary,
            isSelected: _selectedStation == station,
            available: station.availablePorts > 0,
          ),
        ),
      );
    }).toList();
  }

  // ─── P2P Station Markers ───────────────────────────────────────────────────
  List<Widget> _buildP2PMarkers() {
    if (!_showP2P) return [];
    
    // 3 nearby renters in small streets
    final positions = [
      const Offset(150, 350),  // Near main area
      const Offset(250, 450),  // Small street
      const Offset(80, 500),   // Another street
    ];

    return _p2pService.nearbyP2PStations.asMap().entries.map((entry) {
      final station = entry.value;
      final pos = positions[entry.key % positions.length];
      
      return Positioned(
        left: pos.dx,
        top: pos.dy,
        child: GestureDetector(
          onTap: () => _selectStation(station, StationType.p2p),
          child: _buildMarker(
            icon: Icons.home,
            color: const Color(0xFF8247E5),
            isSelected: _selectedStation == station,
            available: station.isAvailable,
            isP2P: true,
          ),
        ),
      );
    }).toList();
  }

  // ─── Amenity Markers ───────────────────────────────────────────────────────
  List<Widget> _buildAmenityMarkers() {
    if (!_showAmenities) return [];
    
    // Spread amenities around the map
    final positions = [
      const Offset(220, 250),
      const Offset(320, 320),
      const Offset(180, 380),
      const Offset(280, 200),
      const Offset(350, 400),
      const Offset(100, 320),
      const Offset(260, 520),
    ];

    return _p2pService.amenities.asMap().entries.map((entry) {
      final amenity = entry.value;
      final pos = positions[entry.key % positions.length];
      
      return Positioned(
        left: pos.dx,
        top: pos.dy,
        child: GestureDetector(
          onTap: () => _selectStation(amenity, StationType.amenity),
          child: _buildAmenityMarker(amenity),
        ),
      );
    }).toList();
  }

  void _selectStation(dynamic station, StationType type) {
    setState(() {
      if (_selectedStation == station) {
        _selectedStation = null;
        _selectedType = null;
      } else {
        _selectedStation = station;
        _selectedType = type;
      }
    });
  }

  // ─── Marker Widgets ────────────────────────────────────────────────────────
  Widget _buildMarker({
    required IconData icon,
    required Color color,
    required bool isSelected,
    required bool available,
    bool isP2P = false,
  }) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: isSelected ? 48 : 36,
      height: isSelected ? 48 : 36,
      decoration: BoxDecoration(
        color: available ? color : AppColors.textSecondary,
        shape: BoxShape.circle,
        border: Border.all(
          color: isSelected ? Colors.white : Colors.white.withValues(alpha: 0.3),
          width: isSelected ? 3 : 2,
        ),
        boxShadow: [
          BoxShadow(
            color: (available ? color : Colors.grey).withValues(alpha: 0.5),
            blurRadius: isSelected ? 15 : 8,
            spreadRadius: isSelected ? 3 : 1,
          ),
        ],
      ),
      child: Icon(
        icon,
        color: Colors.white,
        size: isSelected ? 24 : 18,
      ),
    );
  }

  Widget _buildAmenityMarker(Amenity amenity) {
    final isSelected = _selectedStation == amenity;
    
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: isSelected ? 36 : 28,
      height: isSelected ? 36 : 28,
      decoration: BoxDecoration(
        color: AppColors.success.withValues(alpha: 0.8),
        shape: BoxShape.circle,
        border: Border.all(
          color: isSelected ? Colors.white : Colors.white.withValues(alpha: 0.3),
          width: isSelected ? 2 : 1,
        ),
      ),
      child: Icon(
        amenity.icon,
        color: Colors.white,
        size: isSelected ? 18 : 14,
      ),
    );
  }

  // ─── UI Components ─────────────────────────────────────────────────────────
  Widget _buildBackButton() {
    return GestureDetector(
      onTap: () => Navigator.pop(context),
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.8),
          shape: BoxShape.circle,
          border: Border.all(color: AppColors.surfaceLight),
        ),
        child: const Icon(Icons.arrow_back, color: Colors.white, size: 20),
      ),
    );
  }

  Widget _buildSearchButton() {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.8),
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.surfaceLight),
      ),
      child: const Icon(Icons.search, color: Colors.white, size: 20),
    );
  }

  Widget _buildFilterPill(String label, bool isActive, Color color, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: isActive ? color.withValues(alpha: 0.2) : AppColors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isActive ? color : AppColors.surfaceLight,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isActive ? color : AppColors.textSecondary,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                color: isActive ? color : AppColors.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLegend() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.surfaceLight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildLegendItem(AppColors.primary, 'Commercial'),
          const SizedBox(height: 6),
          _buildLegendItem(const Color(0xFF8247E5), 'P2P Home'),
          const SizedBox(height: 6),
          _buildLegendItem(AppColors.success, 'Amenity'),
        ],
      ),
    );
  }

  Widget _buildLegendItem(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color,
          ),
        ),
        const SizedBox(width: 8),
        Text(
          label,
          style: TextStyle(
            color: AppColors.textSecondary,
            fontSize: 10,
          ),
        ),
      ],
    );
  }

  // ─── Detail Card ───────────────────────────────────────────────────────────
  Widget _buildDetailCard() {
    if (_selectedType == StationType.commercial) {
      return _buildCommercialCard(_selectedStation as ChargingStation);
    } else if (_selectedType == StationType.p2p) {
      return _buildP2PCard(_selectedStation as RenterStation);
    } else if (_selectedType == StationType.amenity) {
      return _buildAmenityCard(_selectedStation as Amenity);
    }
    return const SizedBox();
  }

  Widget _buildCommercialCard(ChargingStation station) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.5),
            blurRadius: 20,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.ev_station, color: AppColors.primary),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      station.name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      station.address,
                      style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close, color: AppColors.textSecondary),
                onPressed: () => setState(() => _selectedStation = null),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              _buildStat('${station.availablePorts}/${station.totalPorts}', 'Ports'),
              _buildStat('${station.maxPowerKw} kW', 'Speed'),
              _buildStat('${station.pricePerKwh} POL', '/kWh'),
              _buildStat('${station.distanceMiles} mi', 'Away'),
            ],
          ),
          const SizedBox(height: 20),
          AelyxButton(
            text: 'START CHARGING',
            onPressed: () => Navigator.pushNamed(context, '/home'),
            icon: Icons.flash_on,
          ),
        ],
      ),
    );
  }

  Widget _buildP2PCard(RenterStation station) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFF8247E5).withValues(alpha: 0.3)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.5),
            blurRadius: 20,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF8247E5).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.home, color: Color(0xFF8247E5)),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          station.ownerName,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFF8247E5).withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text(
                            'P2P',
                            style: TextStyle(
                              color: Color(0xFF8247E5),
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      station.address,
                      style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close, color: AppColors.textSecondary),
                onPressed: () => setState(() => _selectedStation = null),
              ),
            ],
          ),
          const SizedBox(height: 16),
          
          // Rating & sessions
          Row(
            children: [
              const Icon(Icons.star, color: Colors.amber, size: 16),
              Text(
                ' ${station.rating}',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
              ),
              Text(
                ' (${station.totalSessions} sessions)',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 16),
          
          Row(
            children: [
              _buildStat(station.chargerTypeLabel.split(' ')[0], 'Type'),
              _buildStat('${station.pricePerKwh} POL', '/kWh'),
              _buildStat(station.isAvailable ? 'Yes' : 'No', 'Available'),
            ],
          ),
          
          if (station.notes != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.surfaceLight,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  const Icon(Icons.info_outline, color: AppColors.textSecondary, size: 16),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      station.notes!,
                      style: TextStyle(color: AppColors.textSecondary, fontSize: 11),
                    ),
                  ),
                ],
              ),
            ),
          ],
          
          const SizedBox(height: 20),
          AelyxButton(
            text: 'BOOK P2P CHARGER',
            onPressed: () => Navigator.pushNamed(context, '/home'),
            icon: Icons.calendar_today,
          ),
        ],
      ),
    );
  }

  Widget _buildAmenityCard(Amenity amenity) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.success.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.success.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(amenity.icon, color: AppColors.success),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  amenity.name,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${amenity.distanceMeters.toInt()}m away',
                  style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close, color: AppColors.textSecondary),
            onPressed: () => setState(() => _selectedStation = null),
          ),
        ],
      ),
    );
  }

  Widget _buildStat(String value, String label) {
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 10),
          ),
        ],
      ),
    );
  }
}

// ─── Map Grid Painter ────────────────────────────────────────────────────────
class _MapGridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.05)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    // Concentric circles
    final center = Offset(size.width / 2, size.height / 2);
    for (double i = 100; i < size.height; i += 100) {
      canvas.drawCircle(center, i, paint);
    }

    // Grid lines
    for (double i = 0; i < size.width; i += 50) {
      canvas.drawLine(Offset(i, 0), Offset(i, size.height), paint);
    }
    for (double i = 0; i < size.height; i += 50) {
      canvas.drawLine(Offset(0, i), Offset(size.width, i), paint);
    }

    // Simulated "streets" (darker lines for small streets where P2P chargers are)
    final streetPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.08)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;

    // Main roads
    canvas.drawLine(Offset(0, size.height * 0.4), Offset(size.width, size.height * 0.4), streetPaint);
    canvas.drawLine(Offset(size.width * 0.3, 0), Offset(size.width * 0.3, size.height), streetPaint);

    // Small streets (where P2P chargers are)
    final smallStreetPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.04)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;

    canvas.drawLine(Offset(size.width * 0.1, size.height * 0.5), Offset(size.width * 0.5, size.height * 0.5), smallStreetPaint);
    canvas.drawLine(Offset(size.width * 0.2, size.height * 0.6), Offset(size.width * 0.6, size.height * 0.6), smallStreetPaint);
    canvas.drawLine(Offset(size.width * 0.15, size.height * 0.7), Offset(size.width * 0.4, size.height * 0.7), smallStreetPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
