import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../../services/p2p_service.dart';
import '../../core/theme/app_colors.dart';
import '../../shared/widgets/aelyx_widgets.dart';

/// Renter Home Screen - Dashboard for charger owners
class RenterHomeScreen extends StatefulWidget {
  const RenterHomeScreen({super.key});

  @override
  State<RenterHomeScreen> createState() => _RenterHomeScreenState();
}

class _RenterHomeScreenState extends State<RenterHomeScreen> {
  final P2PService _p2pService = P2PService();
  bool _isAvailable = true;
  bool _isSetupComplete = false;

  // Setup form fields
  final _addressController = TextEditingController();
  final _brandController = TextEditingController();
  ChargerType _selectedChargerType = ChargerType.level2;
  final _notesController = TextEditingController();
  
  // Location picker
  LatLng? _selectedLocation;
  bool _showMapPicker = false;
  
  // Available time fields
  TimeOfDay _startTime = const TimeOfDay(hour: 8, minute: 0);
  TimeOfDay _endTime = const TimeOfDay(hour: 22, minute: 0);

  // Live session data from ESP32
  double _currentKwh = 0;
  double _currentEarnings = 0;
  bool _sessionActive = false;
  int _sessionMinutes = 0;

  @override
  void initState() {
    super.initState();
    _isSetupComplete = _p2pService.myStation != null;
  }

  @override
  void dispose() {
    _addressController.dispose();
    _brandController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  void _setupStation() {
    if (_addressController.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select your location')),
      );
      return;
    }
    
    if (_brandController.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter your charger brand')),
      );
      return;
    }

    _p2pService.setupRenterStation(
      address: _addressController.text,
      chargerType: _selectedChargerType,
      pricePerKwh: 0.05, // Fixed price
      notes: '${_brandController.text} | ${_formatTime(_startTime)} - ${_formatTime(_endTime)}${_notesController.text.isNotEmpty ? ' | ${_notesController.text}' : ''}',
    );

    setState(() => _isSetupComplete = true);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Charger listed successfully!'),
        backgroundColor: AppColors.success,
      ),
    );
  }

  void _toggleAvailability() {
    setState(() => _isAvailable = !_isAvailable);
    _p2pService.setStationAvailability(_isAvailable);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: _showMapPicker ? _buildMapPicker() : (_isSetupComplete ? _buildDashboard() : _buildSetupForm()),
      ),
    );
  }
  
  // ─── Time formatting helper ────────────────────────────────────────────────
  String _formatTime(TimeOfDay time) {
    final hour = time.hourOfPeriod == 0 ? 12 : time.hourOfPeriod;
    final minute = time.minute.toString().padLeft(2, '0');
    final period = time.period == DayPeriod.am ? 'AM' : 'PM';
    return '$hour:$minute $period';
  }
  
  Future<void> _selectTime(bool isStartTime) async {
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: isStartTime ? _startTime : _endTime,
      builder: (context, child) {
        return Theme(
          data: ThemeData.dark().copyWith(
            colorScheme: const ColorScheme.dark(
              primary: Color(0xFF8247E5),
              surface: Color(0xFF1A1A2E),
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null) {
      setState(() {
        if (isStartTime) {
          _startTime = picked;
        } else {
          _endTime = picked;
        }
      });
    }
  }
  
  // ─── Map Picker ─────────────────────────────────────────────────────────────
  Widget _buildMapPicker() {
    return Stack(
      children: [
        GoogleMap(
          initialCameraPosition: CameraPosition(
            target: _selectedLocation ?? const LatLng(12.9716, 77.5946), // Default: Bangalore
            zoom: 15,
          ),
          onTap: (latLng) {
            setState(() => _selectedLocation = latLng);
          },
          markers: _selectedLocation != null ? {
            Marker(
              markerId: const MarkerId('selected'),
              position: _selectedLocation!,
              icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueViolet),
            ),
          } : {},
          mapType: MapType.normal,
          myLocationEnabled: true,
          myLocationButtonEnabled: true,
          zoomControlsEnabled: false,
        ),
        // Header
        Positioned(
          top: 16,
          left: 16,
          right: 16,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface.withOpacity(0.95),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                GestureDetector(
                  onTap: () => setState(() => _showMapPicker = false),
                  child: const Icon(Icons.arrow_back, color: Colors.white),
                ),
                const SizedBox(width: 16),
                const Expanded(
                  child: Text(
                    'Tap to select your charger location',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
        ),
        // Confirm button
        if (_selectedLocation != null)
          Positioned(
            bottom: 32,
            left: 24,
            right: 24,
            child: ElevatedButton(
              onPressed: () {
                setState(() {
                  _addressController.text = 'Lat: ${_selectedLocation!.latitude.toStringAsFixed(4)}, Lng: ${_selectedLocation!.longitude.toStringAsFixed(4)}';
                  _showMapPicker = false;
                });
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF8247E5),
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Text('CONFIRM LOCATION', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
      ],
    );
  }

  // ─── Setup Form ────────────────────────────────────────────────────────────
  Widget _buildSetupForm() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            children: [
              GestureDetector(
                onTap: () => Navigator.pushReplacementNamed(context, '/user-type'),
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.arrow_back, color: Colors.white, size: 20),
                ),
              ),
              const SizedBox(width: 16),
              const Text(
                'Setup Your Charger',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
            ],
          ),
          const SizedBox(height: 32),

          // Instructions
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFF8247E5).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF8247E5).withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                const Icon(Icons.info_outline, color: Color(0xFF8247E5)),
                const SizedBox(width: 16),
                const Expanded(
                  child: Text(
                    'List your home charger to start earning POL when EV drivers use it.',
                    style: TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 32),

          // Address
          _buildLabel('Your Location'),
          const SizedBox(height: 8),
          GestureDetector(
            onTap: () => setState(() => _showMapPicker = true),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.surfaceLight),
              ),
              child: Row(
                children: [
                  const Icon(Icons.location_on, color: AppColors.textSecondary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _addressController.text.isEmpty 
                          ? 'Tap to select location on map' 
                          : _addressController.text,
                      style: TextStyle(
                        color: _addressController.text.isEmpty 
                            ? AppColors.textSecondary 
                            : Colors.white,
                      ),
                    ),
                  ),
                  const Icon(Icons.map, color: Color(0xFF8247E5)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),

          // Charger Type (L1 and L2 only)
          _buildLabel('Charger Type'),
          const SizedBox(height: 12),
          Row(
            children: [ChargerType.level1, ChargerType.level2].map((type) {
              final isSelected = type == _selectedChargerType;
              return Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _selectedChargerType = type),
                  child: Container(
                    margin: EdgeInsets.only(right: type == ChargerType.level1 ? 12 : 0),
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    decoration: BoxDecoration(
                      color: isSelected ? const Color(0xFF8247E5).withValues(alpha: 0.2) : AppColors.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isSelected ? const Color(0xFF8247E5) : AppColors.surfaceLight,
                        width: isSelected ? 2 : 1,
                      ),
                    ),
                    child: Column(
                      children: [
                        Icon(
                          type == ChargerType.level1 ? Icons.battery_charging_full : Icons.ev_station,
                          color: isSelected ? const Color(0xFF8247E5) : AppColors.textSecondary,
                          size: 24,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          type == ChargerType.level1 ? 'Level 1' : 'Level 2',
                          style: TextStyle(
                            color: isSelected ? Colors.white : AppColors.textSecondary,
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                        Text(
                          type == ChargerType.level1 ? '1.4 kW' : '7.2 kW',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 24),
          
          // Charger Brand
          _buildLabel('Charger Brand'),
          const SizedBox(height: 8),
          TextField(
            controller: _brandController,
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              hintText: 'e.g., Tesla, ChargePoint, JuiceBox...',
              hintStyle: TextStyle(color: AppColors.textSecondary),
              filled: true,
              fillColor: AppColors.surface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: AppColors.surfaceLight),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: AppColors.surfaceLight),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Color(0xFF8247E5)),
              ),
              prefixIcon: const Icon(Icons.electrical_services, color: AppColors.textSecondary),
            ),
          ),
          const SizedBox(height: 24),
          
          // Fixed Price Display
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF8247E5).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFF8247E5).withValues(alpha: 0.3)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.currency_bitcoin, color: Color(0xFF8247E5)),
                const SizedBox(width: 8),
                const Text(
                  '0.050 POL/kWh',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '(Fixed Rate)',
                  style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          
          // Available Times
          _buildLabel('Available Time'),
          const SizedBox(height: 12),
          Row(
            children: [
              // Start Time
              Expanded(
                child: GestureDetector(
                  onTap: () => _selectTime(true),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.surfaceLight),
                    ),
                    child: Column(
                      children: [
                        Text(
                          'Start Time',
                          style: TextStyle(color: AppColors.textSecondary, fontSize: 10),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.access_time, color: Color(0xFF8247E5), size: 18),
                            const SizedBox(width: 6),
                            Text(
                              _formatTime(_startTime),
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              // End Time
              Expanded(
                child: GestureDetector(
                  onTap: () => _selectTime(false),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.surfaceLight),
                    ),
                    child: Column(
                      children: [
                        Text(
                          'End Time',
                          style: TextStyle(color: AppColors.textSecondary, fontSize: 10),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.access_time, color: Color(0xFF8247E5), size: 18),
                            const SizedBox(width: 6),
                            Text(
                              _formatTime(_endTime),
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),

          // Notes (optional)
          _buildLabel('Notes (optional)'),
          const SizedBox(height: 8),
          TextField(
            controller: _notesController,
            style: const TextStyle(color: Colors.white),
            maxLines: 2,
            decoration: InputDecoration(
              hintText: 'e.g., covered parking, EV only...',
              hintStyle: TextStyle(color: AppColors.textSecondary),
              filled: true,
              fillColor: AppColors.surface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: AppColors.surfaceLight),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: AppColors.surfaceLight),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Color(0xFF8247E5)),
              ),
            ),
          ),
          const SizedBox(height: 40),

          // Submit Button
          AelyxButton(
            text: 'LIST MY CHARGER',
            onPressed: _setupStation,
            icon: Icons.check_circle,
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _buildLabel(String text) {
    return Text(
      text,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 14,
        fontWeight: FontWeight.w600,
      ),
    );
  }

  // ─── Dashboard (after setup) ───────────────────────────────────────────────
  Widget _buildDashboard() {
    final station = _p2pService.myStation!;
    
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Renter Dashboard',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Manage your charger',
                    style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
                  ),
                ],
              ),
              // Switch to Driver mode
              GestureDetector(
                onTap: () => Navigator.pushReplacementNamed(context, '/user-type'),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.surfaceLight),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.swap_horiz, color: AppColors.textSecondary, size: 16),
                      const SizedBox(width: 8),
                      Text('Switch', style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),

          // Availability Toggle
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: _isAvailable 
                  ? AppColors.success.withValues(alpha: 0.15)
                  : AppColors.error.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: _isAvailable 
                    ? AppColors.success.withValues(alpha: 0.3)
                    : AppColors.error.withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _isAvailable ? AppColors.success : AppColors.error,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _isAvailable ? 'Your charger is LIVE' : 'Your charger is OFFLINE',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _isAvailable 
                            ? 'Drivers can find and book your charger'
                            : 'Turn on to start accepting bookings',
                        style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: _isAvailable,
                  onChanged: (_) => _toggleAvailability(),
                  activeColor: AppColors.success,
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // Earnings Summary
          Row(
            children: [
              Expanded(child: _buildStatCard(
                'Total Earnings',
                '${_p2pService.totalEarnings.toStringAsFixed(4)} POL',
                Icons.account_balance_wallet,
                const Color(0xFF8247E5),
              )),
              const SizedBox(width: 16),
              Expanded(child: _buildStatCard(
                'Sessions',
                '${_p2pService.totalSessionsHosted}',
                Icons.ev_station,
                AppColors.primary,
              )),
            ],
          ),
          const SizedBox(height: 24),

          // Current Session (if active)
          if (_sessionActive) ...[
            const Text(
              'ACTIVE SESSION',
              style: TextStyle(
                color: AppColors.success,
                fontSize: 12,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.5,
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.success.withValues(alpha: 0.3)),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _buildSessionStat('Energy', '${_currentKwh.toStringAsFixed(2)} kWh'),
                      _buildSessionStat('Duration', '$_sessionMinutes min'),
                      _buildSessionStat('Earning', '${_currentEarnings.toStringAsFixed(4)} POL'),
                    ],
                  ),
                  const SizedBox(height: 24),
                  LinearProgressIndicator(
                    value: null, // Indeterminate
                    backgroundColor: AppColors.surfaceLight,
                    valueColor: AlwaysStoppedAnimation(AppColors.success),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
          ],

          // Station Info
          const Text(
            'YOUR STATION',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.5,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.surfaceLight),
            ),
            child: Column(
              children: [
                _buildInfoRow(Icons.location_on, 'Address', station.address),
                const SizedBox(height: 16),
                _buildInfoRow(Icons.ev_station, 'Charger Type', station.chargerTypeLabel),
                const SizedBox(height: 16),
                _buildInfoRow(Icons.attach_money, 'Price', '${station.pricePerKwh} POL/kWh'),
                if (station.notes != null) ...[
                  const SizedBox(height: 16),
                  _buildInfoRow(Icons.notes, 'Notes', station.notes!),
                ],
              ],
            ),
          ),
          const SizedBox(height: 24),

          // Edit Station Button
          OutlinedButton.icon(
            onPressed: () => setState(() => _isSetupComplete = false),
            icon: const Icon(Icons.edit),
            label: const Text('Edit Station Details'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.textSecondary,
              side: BorderSide(color: AppColors.surfaceLight),
              padding: const EdgeInsets.symmetric(vertical: 16),
              minimumSize: const Size(double.infinity, 50),
            ),
          ),
          const SizedBox(height: 32),

          // Demo: Simulate a session
          if (!_sessionActive)
            AelyxButton(
              text: 'SIMULATE DRIVER SESSION',
              onPressed: _simulateSession,
              icon: Icons.play_arrow,
            ),
        ],
      ),
    );
  }

  Widget _buildStatCard(String label, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.surfaceLight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 24),
          const SizedBox(height: 16),
          Text(
            label,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSessionStat(String label, String value) {
    return Column(
      children: [
        Text(label, style: TextStyle(color: AppColors.textSecondary, fontSize: 10)),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }

  Widget _buildInfoRow(IconData icon, String label, String value) {
    return Row(
      children: [
        Icon(icon, color: AppColors.textSecondary, size: 20),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(color: AppColors.textSecondary, fontSize: 10)),
              Text(value, style: const TextStyle(color: Colors.white, fontSize: 14)),
            ],
          ),
        ),
      ],
    );
  }

  // Demo simulation
  void _simulateSession() async {
    setState(() {
      _sessionActive = true;
      _currentKwh = 0;
      _currentEarnings = 0;
      _sessionMinutes = 0;
    });

    final pricePerKwh = _p2pService.myStation?.pricePerKwh ?? 0.05;
    final kwPerMinute = (_p2pService.myStation?.estimatedKwPerHour ?? 7.2) / 60;

    // Simulate 5 minutes of charging
    for (int i = 0; i < 5; i++) {
      await Future.delayed(const Duration(seconds: 2)); // 2 sec = 1 simulated minute
      if (!mounted) return;

      setState(() {
        _sessionMinutes++;
        _currentKwh += kwPerMinute;
        _currentEarnings = _currentKwh * pricePerKwh;
      });
    }

    // End session
    _p2pService.recordEarnings(_currentEarnings, _currentKwh);

    setState(() => _sessionActive = false);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Session complete! Earned ${_currentEarnings.toStringAsFixed(4)} POL'),
          backgroundColor: AppColors.success,
        ),
      );
    }
  }
}
