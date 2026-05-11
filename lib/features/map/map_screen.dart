import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import '../../shared/widgets/aelyx_widgets.dart';

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  bool _showDetails = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          // Background Map (Simulated)
          Container(
            color: const Color(0xFF0F0F0F),
            child: CustomPaint(
              painter: GridMapPainter(),
              child: Container(),
            ),
          ),
          
          // Map Pins
          Positioned(
            top: 300,
            left: 150,
            child: GestureDetector(
              onTap: () => setState(() => _showDetails = true),
              child: _buildMapPin(true), // Active Pin
            ),
          ),
          Positioned(
            top: 200,
            right: 80,
            child: _buildMapPin(false), // Inactive Pin
          ),

          // Top Header (HUD)
          Positioned(
            top: 60,
            left: 24,
            right: 24,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _buildCircularButton(Icons.grid_view),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.8),
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
                  ),
                  child: const Text('SECTOR 7 HUD', style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 2.0)),
                ),
                _buildCircularButton(Icons.search),
              ],
            ),
          ),

          // Station Detail Card
          if (_showDetails)
            Positioned(
              bottom: 100, // Above navbar
              left: 16,
              right: 16,
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: AppColors.surface, // Dark card
                  borderRadius: BorderRadius.circular(32),
                  border: Border.all(color: AppColors.surfaceLight),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.5),
                      blurRadius: 20,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'FAST CHARGING HUB',
                              style: TextStyle(
                                color: AppColors.primary,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 1.5,
                              ),
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'AELYX PRIME - SECTOR 7',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceLight,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.favorite_border, color: AppColors.textSecondary, size: 20),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Icon(Icons.circle, color: AppColors.success, size: 8),
                        const SizedBox(width: 8),
                        Text(
                          'Available • 1.2 miles away',
                          style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    
                    // Grid Stats
                    Row(
                      children: [
                        Expanded(child: _buildStatBox('PORT AVAILABILITY', '4', '/ 6 Free')),
                        const SizedBox(width: 16),
                        Expanded(child: _buildStatBox('MAX SPEED', '150', 'kW DC')),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(child: _buildStatBox('PRICING', '\$0.32', '/ kWh')),
                        const SizedBox(width: 16),
                        Expanded(child: _buildStatBox('DISTANCE', '8', 'min drive')),
                      ],
                    ),
                    
                    const SizedBox(height: 24),
                    
                    // Action Button
                    AelyxButton(
                      text: 'START CHARGING SESSION',
                      onPressed: () {},
                      icon: Icons.flash_on,
                    ),
                  ],
                ),
              ),
            ),
            
            // Zoom Controls
            if (!_showDetails)
            Positioned(
              bottom: 120,
              right: 24,
              child: _buildCircularButton(Icons.add),
            ),
        ],
      ),
    );
  }

  Widget _buildMapPin(bool isActive) {
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        color: AppColors.surface,
        shape: BoxShape.circle,
        border: Border.all(color: isActive ? AppColors.primary : AppColors.textSecondary, width: 2),
        boxShadow: isActive ? [
          BoxShadow(
             color: AppColors.primary.withValues(alpha: 0.5),
             blurRadius: 10,
             spreadRadius: 2,
          )
        ] : [],
      ),
      child: Center(
        child: Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: isActive ? AppColors.primary : AppColors.textSecondary,
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }

  Widget _buildCircularButton(IconData icon) {
    return Container(
      width: 50,
      height: 50,
      decoration: BoxDecoration(
        color: Colors.black, // Dark hud button
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.surfaceLight),
      ),
      child: Icon(icon, color: Colors.white, size: 20),
    );
  }

  Widget _buildStatBox(String label, String value, String suffix) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceLight.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.surfaceLight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 8, color: AppColors.textSecondary, letterSpacing: 1.0)),
          const SizedBox(height: 8),
          Row(
            textBaseline: TextBaseline.alphabetic,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            children: [
              Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white)),
              const SizedBox(width: 4),
              Text(suffix, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            ],
          ),
          const SizedBox(height: 8),
          // Progress Bar
          Container(
            height: 4,
            width: 40,
            decoration: BoxDecoration(
              color: AppColors.surfaceLight,
              borderRadius: BorderRadius.circular(2),
            ),
            child: Row(
               children: [
                 Container(
                   width: 25,
                   decoration: BoxDecoration(
                     color: AppColors.primary,
                     borderRadius: BorderRadius.circular(2),
                   ),
                 ),
               ],
            ),
          ),
        ],
      ),
    );
  }
}

class GridMapPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.05)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    // Draw concentric circles
    final center = Offset(size.width / 2, size.height / 2);
    for (double i = 100; i < size.height; i += 100) {
      canvas.drawCircle(center, i, paint);
    }
    
    // Draw grid lines
    for (double i = 0; i < size.width; i += 50) {
      canvas.drawLine(Offset(i, 0), Offset(i, size.height), paint);
    }
    for (double i = 0; i < size.height; i += 50) {
      canvas.drawLine(Offset(0, i), Offset(size.width, i), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
