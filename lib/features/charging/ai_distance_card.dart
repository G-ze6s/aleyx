// AI Distance Estimation Widget
// Self-aware AI visualization for range prediction

import 'dart:math';
import 'package:flutter/material.dart';
import '../../services/obd_service.dart';
import '../../services/distance_ai_service.dart';

class AIDistanceEstimationCard extends StatefulWidget {
  final double currentSoc;                // Battery SOC %
  final double energyDeliveredKwh;        // From charging session
  final bool isCharging;

  const AIDistanceEstimationCard({
    super.key,
    required this.currentSoc,
    required this.energyDeliveredKwh,
    this.isCharging = false,
  });

  @override
  State<AIDistanceEstimationCard> createState() => _AIDistanceEstimationCardState();
}

class _AIDistanceEstimationCardState extends State<AIDistanceEstimationCard>
    with TickerProviderStateMixin {
  final DistanceAIService _aiService = DistanceAIService();
  final OBDService _obdService = OBDService();
  
  RangeEstimation? _estimation;
  bool _isLoading = true;
  bool _isExpanded = false;
  
  late AnimationController _pulseController;
  late AnimationController _waveController;
  late Animation<double> _pulseAnimation;
  late Animation<double> _waveAnimation;

  @override
  void initState() {
    super.initState();
    
    _pulseController = AnimationController(
      duration: const Duration(milliseconds: 1500),
      vsync: this,
    )..repeat(reverse: true);
    
    _waveController = AnimationController(
      duration: const Duration(milliseconds: 2000),
      vsync: this,
    )..repeat();

    _pulseAnimation = Tween<double>(begin: 0.8, end: 1.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
    
    _waveAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(_waveController);

    _initializeAndEstimate();
  }

  Future<void> _initializeAndEstimate() async {
    await _aiService.initialize();
    await _estimateRange();
  }

  Future<void> _estimateRange() async {
    setState(() => _isLoading = true);
    
    _obdService.updateSocFromCharging(widget.currentSoc);
    _estimation = await _aiService.estimateRange(widget.currentSoc);
    
    setState(() => _isLoading = false);
  }

  @override
  void didUpdateWidget(AIDistanceEstimationCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((widget.currentSoc - oldWidget.currentSoc).abs() > 1 ||
        (widget.energyDeliveredKwh - oldWidget.energyDeliveredKwh).abs() > 0.5) {
      _estimateRange();
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _waveController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      margin: const EdgeInsets.only(top: 12),
      child: GestureDetector(
        onTap: () => setState(() => _isExpanded = !_isExpanded),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: const LinearGradient(
              colors: [Color(0xFF0A1628), Color(0xFF0D2137)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            border: Border.all(
              color: const Color(0xFF00D4FF).withOpacity(0.3),
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF00D4FF).withOpacity(0.1),
                blurRadius: 20,
                spreadRadius: 0,
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: Stack(
              children: [
                // Neural network background
                Positioned.fill(
                  child: CustomPaint(
                    painter: NeuralNetworkPainter(
                      animation: _waveAnimation.value,
                      color: const Color(0xFF00D4FF),
                    ),
                  ),
                ),
                
                // Content
                Column(
                  children: [
                    // Main estimation display
                    _buildMainEstimation(),
                    
                    // Expanded details
                    AnimatedCrossFade(
                      firstChild: const SizedBox.shrink(),
                      secondChild: _buildExpandedDetails(),
                      crossFadeState: _isExpanded 
                          ? CrossFadeState.showSecond 
                          : CrossFadeState.showFirst,
                      duration: const Duration(milliseconds: 300),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMainEstimation() {
    return AnimatedBuilder(
      animation: _waveController,
      builder: (context, child) {
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              // AI Brain Icon with pulse
              AnimatedBuilder(
                animation: _pulseAnimation,
                builder: (context, child) {
                  return Transform.scale(
                    scale: _pulseAnimation.value,
                    child: Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            const Color(0xFF00D4FF).withOpacity(0.2),
                            const Color(0xFF00FFB2).withOpacity(0.1),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: const Color(0xFF00D4FF).withOpacity(0.5),
                          width: 1.5,
                        ),
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          // Rotating ring
                          Transform.rotate(
                            angle: _waveAnimation.value * 2 * pi,
                            child: Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: const Color(0xFF00D4FF).withOpacity(0.3),
                                  width: 2,
                                ),
                              ),
                            ),
                          ),
                          // AI Icon
                          const Icon(
                            Icons.psychology,
                            color: Color(0xFF00D4FF),
                            size: 28,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              
              const SizedBox(width: 16),
              
              // Estimation text
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFF00D4FF).withOpacity(0.15),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: _isLoading 
                                      ? Colors.amber 
                                      : const Color(0xFF00FFB2),
                                  shape: BoxShape.circle,
                                  boxShadow: [
                                    BoxShadow(
                                      color: (_isLoading 
                                          ? Colors.amber 
                                          : const Color(0xFF00FFB2))
                                          .withOpacity(0.5),
                                      blurRadius: 4,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                _isLoading ? 'ANALYZING' : 'AI ESTIMATION',
                                style: const TextStyle(
                                  color: Color(0xFF00D4FF),
                                  fontSize: 9,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 1.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Spacer(),
                        if (_estimation != null)
                          _buildConfidenceBadge(_estimation!.confidence),
                      ],
                    ),
                    const SizedBox(height: 8),
                    // Range display
                    if (_isLoading)
                      _buildLoadingShimmer()
                    else if (_estimation != null)
                      _buildRangeDisplay(_estimation!),
                  ],
                ),
              ),
              
              // Expand indicator
              Icon(
                _isExpanded ? Icons.expand_less : Icons.expand_more,
                color: Colors.white38,
                size: 24,
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildRangeDisplay(RangeEstimation est) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            // Min range
            Text(
              '${est.minRangeKm.toInt()}',
              style: const TextStyle(
                color: Colors.white60,
                fontSize: 20,
                fontWeight: FontWeight.w500,
              ),
            ),
            const Text(
              ' - ',
              style: TextStyle(
                color: Colors.white38,
                fontSize: 16,
              ),
            ),
            // Max range (highlighted)
            ShaderMask(
              shaderCallback: (bounds) => const LinearGradient(
                colors: [Color(0xFF00D4FF), Color(0xFF00FFB2)],
              ).createShader(bounds),
              child: Text(
                '${est.maxRangeKm.toInt()}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(width: 4),
            const Padding(
              padding: EdgeInsets.only(bottom: 4),
              child: Text(
                'km',
                style: TextStyle(
                  color: Colors.white54,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          est.drivingRecommendation,
          style: const TextStyle(
            color: Colors.white38,
            fontSize: 11,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  Widget _buildConfidenceBadge(AIConfidence confidence) {
    Color color;
    String text;
    
    switch (confidence) {
      case AIConfidence.veryHigh:
        color = const Color(0xFF00FFB2);
        text = 'HIGH';
        break;
      case AIConfidence.high:
        color = const Color(0xFF00D4FF);
        text = 'GOOD';
        break;
      case AIConfidence.medium:
        color = Colors.amber;
        text = 'MED';
        break;
      case AIConfidence.low:
        color = Colors.orange;
        text = 'LOW';
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withOpacity(0.15),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 8,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  Widget _buildLoadingShimmer() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 160,
          height: 28,
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.1),
            borderRadius: BorderRadius.circular(6),
          ),
        ),
        const SizedBox(height: 6),
        Container(
          width: 120,
          height: 12,
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.05),
            borderRadius: BorderRadius.circular(4),
          ),
        ),
      ],
    );
  }

  Widget _buildExpandedDetails() {
    if (_estimation == null) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Divider
          Container(
            height: 1,
            margin: const EdgeInsets.only(bottom: 16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Colors.transparent,
                  const Color(0xFF00D4FF).withOpacity(0.3),
                  Colors.transparent,
                ],
              ),
            ),
          ),

          // Scenario ranges
          const Text(
            'RANGE SCENARIOS',
            style: TextStyle(
              color: Colors.white54,
              fontSize: 10,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.5,
            ),
          ),
          const SizedBox(height: 12),
          _buildScenarioGrid(),

          const SizedBox(height: 16),

          // AI Insight
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF00D4FF).withOpacity(0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: const Color(0xFF00D4FF).withOpacity(0.2),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.tips_and_updates,
                  color: Color(0xFF00FFB2),
                  size: 20,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    _estimation!.aiInsight,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 12,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Factors
          if (_estimation!.factors.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _estimation!.factors.map((factor) {
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.05),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.info_outline,
                        color: Colors.white38,
                        size: 12,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        factor,
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildScenarioGrid() {
    final scenarios = _estimation!.scenarioRanges;
    
    final scenarioData = [
      {'key': 'city', 'icon': Icons.location_city, 'label': 'City'},
      {'key': 'highway', 'icon': Icons.speed, 'label': 'Highway'},
      {'key': 'eco_mode', 'icon': Icons.eco, 'label': 'Eco'},
      {'key': 'optimal', 'icon': Icons.star, 'label': 'Optimal'},
    ];

    return Row(
      children: scenarioData.map((data) {
        final range = scenarios[data['key']] ?? 0.0;
        final isOptimal = data['key'] == 'optimal';
        
        return Expanded(
          child: Container(
            margin: EdgeInsets.only(
              right: data != scenarioData.last ? 8 : 0,
            ),
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
            decoration: BoxDecoration(
              color: isOptimal 
                  ? const Color(0xFF00FFB2).withOpacity(0.1)
                  : Colors.white.withOpacity(0.05),
              borderRadius: BorderRadius.circular(12),
              border: isOptimal 
                  ? Border.all(color: const Color(0xFF00FFB2).withOpacity(0.3))
                  : null,
            ),
            child: Column(
              children: [
                Icon(
                  data['icon'] as IconData,
                  color: isOptimal 
                      ? const Color(0xFF00FFB2) 
                      : Colors.white54,
                  size: 20,
                ),
                const SizedBox(height: 6),
                Text(
                  '${range.toInt()}',
                  style: TextStyle(
                    color: isOptimal 
                        ? const Color(0xFF00FFB2) 
                        : Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  'km',
                  style: TextStyle(
                    color: isOptimal 
                        ? const Color(0xFF00FFB2).withOpacity(0.7) 
                        : Colors.white38,
                    fontSize: 10,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  data['label'] as String,
                  style: const TextStyle(
                    color: Colors.white38,
                    fontSize: 9,
                  ),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}

/// Neural network background painter
class NeuralNetworkPainter extends CustomPainter {
  final double animation;
  final Color color;

  NeuralNetworkPainter({required this.animation, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withOpacity(0.05)
      ..strokeWidth = 0.5
      ..style = PaintingStyle.stroke;

    final nodePaint = Paint()
      ..color = color.withOpacity(0.1)
      ..style = PaintingStyle.fill;

    // Generate neural network nodes
    final nodes = <Offset>[];
    final random = Random(42);
    
    for (int i = 0; i < 15; i++) {
      nodes.add(Offset(
        random.nextDouble() * size.width,
        random.nextDouble() * size.height,
      ));
    }

    // Draw connections
    for (int i = 0; i < nodes.length; i++) {
      for (int j = i + 1; j < nodes.length; j++) {
        final dist = (nodes[i] - nodes[j]).distance;
        if (dist < size.width * 0.4) {
          final opacity = (1 - dist / (size.width * 0.4)) * 0.1;
          paint.color = color.withOpacity(opacity);
          
          // Animated offset
          final offset = sin(animation * 2 * pi + i) * 3;
          canvas.drawLine(
            nodes[i] + Offset(offset, offset),
            nodes[j] + Offset(-offset, -offset),
            paint,
          );
        }
      }
    }

    // Draw nodes
    for (final node in nodes) {
      final offset = sin(animation * 2 * pi) * 2;
      canvas.drawCircle(
        node + Offset(offset, offset),
        2,
        nodePaint,
      );
    }
  }

  @override
  bool shouldRepaint(NeuralNetworkPainter oldDelegate) =>
      animation != oldDelegate.animation;
}
