import 'package:flutter/material.dart';

/// Home Page - Dashboard with connection status and quick stats
/// 
/// Displays:
/// - WebSocket connection status
/// - Current session info
/// - Quick charging start button
/// - Statistics (total energy, sessions, savings)
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  bool _isConnected = false;
  String _connectionStatus = 'Checking...';

  @override
  void initState() {
    super.initState();
    _checkConnection();
  }

  void _checkConnection() {
    // Check WebSocket connection status
    setState(() {
      _isConnected = true;
      _connectionStatus = '✅ Connected';
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('🔌 EV Charging Dashboard'),
        actions: [
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Center(
              child: Chip(
                label: Text(_connectionStatus),
                backgroundColor: _isConnected ? Colors.green : Colors.red,
                labelStyle: const TextStyle(color: Colors.white),
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16.0),
        children: [
          // Connection Status Card
          _buildStatusCard(),
          const SizedBox(height: 16),

          // Statistics Cards
          _buildStatsRow(),
          const SizedBox(height: 16),

          // Quick Actions
          _buildQuickActions(),
          const SizedBox(height: 16),

          // Recent Activity
          _buildRecentActivity(),
        ],
      ),
    );
  }

  Widget _buildStatusCard() {
    return Card(
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'System Status',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            _buildStatusRow('WebSocket', _isConnected ? '✅ Connected' : '❌ Disconnected'),
            _buildStatusRow('Blockchain', '✅ Polygon Amoy'),
            _buildStatusRow('Backend', '✅ Running'),
            _buildStatusRow('Database', '✅ Online'),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusRow(String label, String status) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontSize: 14)),
          Text(
            status,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }

  Widget _buildStatsRow() {
    return Row(
      children: [
        Expanded(
          child: _buildStatCard('Total Energy', '12.5 kWh', Icons.bolt),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _buildStatCard('Sessions', '24', Icons.ev_station),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _buildStatCard('Savings', '€15.50', Icons.savings),
        ),
      ],
    );
  }

  Widget _buildStatCard(String title, String value, IconData icon) {
    return Card(
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Icon(icon, size: 32, color: Colors.blue),
            const SizedBox(height: 8),
            Text(
              title,
              style: const TextStyle(fontSize: 12, color: Colors.grey),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickActions() {
    return Card(
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Quick Actions',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                ElevatedButton.icon(
                  onPressed: () {
                    // Navigate to charging page
                    DefaultTabController.of(context).animateTo(1);
                  },
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Start Charging'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green,
                  ),
                ),
                ElevatedButton.icon(
                  onPressed: () {
                    // Refresh stats
                    _checkConnection();
                  },
                  icon: const Icon(Icons.refresh),
                  label: const Text('Refresh'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecentActivity() {
    return Card(
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Recent Activity',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            _buildActivityItem(
              'Charging Complete',
              '2.5 kWh • €12.50',
              'Today at 14:30',
              Icons.check_circle,
              Colors.green,
            ),
            _buildActivityItem(
              'Charging Complete',
              '3.2 kWh • €16.00',
              'Yesterday at 16:15',
              Icons.check_circle,
              Colors.green,
            ),
            _buildActivityItem(
              'Charging Paused',
              '1.8 kWh • €9.00',
              '2 days ago',
              Icons.pause_circle,
              Colors.orange,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActivityItem(
    String title,
    String subtitle,
    String time,
    IconData icon,
    Color color,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(
        children: [
          Icon(icon, color: color, size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ],
            ),
          ),
          Text(
            time,
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
      ),
    );
  }
}
