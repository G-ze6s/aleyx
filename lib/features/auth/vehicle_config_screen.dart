
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/backend_service.dart';

class VehicleConfigScreen extends StatefulWidget {
  const VehicleConfigScreen({super.key});

  @override
  State<VehicleConfigScreen> createState() => _VehicleConfigScreenState();
}

class _VehicleConfigScreenState extends State<VehicleConfigScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  String _selectedModel = 'Aelyx Model S (Plaid)';
  bool _isLoading = false;

  // Hardcoded as requested
  final String _walletAddress = '0xb7df390D78204E346F57F55D7B29ef762BbbA8D7';

  final List<String> _evModels = [
    'Aelyx Model S (Plaid)',
    'Aelyx Model 3 (Performance)',
    'Aelyx Cybertruck',
    'Porsche Taycan Turbo S',
    'Lucid Air Sapphire',
  ];

  Future<void> _handleCreateAccount() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    final backend = context.read<BackendService>();
    final success = await backend.registerUser(
      fullName: _nameController.text.trim(),
      email: _emailController.text.trim(),
      evModel: _selectedModel,
      walletAddress: _walletAddress,
    );

    if (mounted) {
      setState(() => _isLoading = false);
      if (success) {
        // Navigate to Home
        Navigator.pushReplacementNamed(context, '/home');
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Registration Failed. Check connection.'),
            backgroundColor: Color(0xFFE93B3B),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF050505), // Deep dark background
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white24),
            ),
            child: const Icon(Icons.arrow_back, size: 18),
          ),
          onPressed: () => Navigator.of(context).pop(), 
        ),
        title: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: const BoxDecoration(
                color: Color(0xFFE93B3B), 
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(color: Color(0xFFE93B3B), blurRadius: 6),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Text(
              'AELYX FLEET',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                letterSpacing: 2,
                color: Colors.white,
              ),
            ),
          ],
        ),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Red Line & Step Info
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const Text(
                    'STEP 02 / 03',
                    style: TextStyle(
                      color: Color(0xFFE93B3B),
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.5,
                    ),
                  ),
                  const Text(
                    'VEHICLE CONFIGURATION',
                    style: TextStyle(
                      color: Colors.white38,
                      fontSize: 10,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                height: 2,
                width: 140, // Partial underline
                color: const Color(0xFFE93B3B),
              ),
              const SizedBox(height: 48),

              // Title
              const Text(
                'Configure Your\nAelyx Interface.',
                style: TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                  height: 1.2,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Select your EV model to synchronize the neural drive system.',
                style: TextStyle(
                  fontSize: 14,
                  color: Colors.white54,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 40),

              // Full Name
              _buildLabel('FULL NAME'),
              _buildTextField(
                controller: _nameController,
                hint: 'Enter your name',
                icon: Icons.person,
              ),
              const SizedBox(height: 24),

              // EV Model
              _buildLabel('EV MODEL'),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: const Color(0xFF141414),
                  borderRadius: BorderRadius.circular(30),
                  border: Border.all(color: Colors.white12),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _selectedModel,
                    isExpanded: true,
                    dropdownColor: const Color(0xFF1A1A1A),
                    icon: const Icon(Icons.keyboard_arrow_down, color: Colors.white54),
                    style: const TextStyle(color: Colors.white),
                    items: _evModels.map((model) {
                      return DropdownMenuItem(
                        value: model,
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(6),
                              decoration: const BoxDecoration(
                                color: Color(0xFF2A1A1A),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.directions_car, size: 16, color: Color(0xFFE93B3B)),
                            ),
                            const SizedBox(width: 12),
                            Text(model),
                          ],
                        ),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) setState(() => _selectedModel = val);
                    },
                  ),
                ),
              ),
              const SizedBox(height: 24),

              // Neural ID (Email)
              _buildLabel('NEURAL ID (EMAIL)'),
              _buildTextField(
                controller: _emailController,
                hint: 'id@aelyx-neural.net',
                icon: Icons.alternate_email,
                keyboardType: TextInputType.emailAddress,
              ),
              const SizedBox(height: 40),

              // Bottom Card (Image Placeholder + Status)
              Container(
                height: 120,
                width: double.infinity,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  gradient: const LinearGradient(
                    colors: [Color(0xFF141414), Color(0xFF0A0A0A)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  border: Border.all(color: Colors.white10),
                ),
                alignment: Alignment.bottomLeft,
                padding: const EdgeInsets.all(16),
                child: const Row(
                  children: [
                     Icon(Icons.circle, size: 8, color: Colors.green),
                     SizedBox(width: 8),
                     Text(
                       'ENCRYPTED_CONNECTION_ACTIVE',
                       style: TextStyle(
                         color: Colors.white38,
                         fontSize: 10,
                         fontFamily: 'monospace',
                         letterSpacing: 1,
                       ),
                     )
                  ],
                ),
              ),

              const SizedBox(height: 24),

              // Create Account Button
              SizedBox(
                width: double.infinity,
                height: 56,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(30),
                    gradient: const LinearGradient(
                      colors: [Color(0xFFE93B3B), Color(0xFFA00000)],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFFE93B3B).withValues(alpha: 0.5),
                        blurRadius: 20,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: ElevatedButton(
                    onPressed: _isLoading ? null : _handleCreateAccount,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.transparent,
                      shadowColor: Colors.transparent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(30),
                      ),
                    ),
                    child: _isLoading
                        ? const CircularProgressIndicator(color: Colors.white)
                        : const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                'Create Account',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                              SizedBox(width: 8),
                              Icon(Icons.arrow_forward, color: Colors.white),
                            ],
                          ),
                  ),
                ),
              ),
              
              const SizedBox(height: 24),
              
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLabel(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, left: 4),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white38,
          fontSize: 10,
          fontWeight: FontWeight.bold,
          letterSpacing: 1.5,
        ),
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    TextInputType keyboardType = TextInputType.text,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF141414),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: Colors.white12),
      ),
      child: TextFormField(
        controller: controller,
        keyboardType: keyboardType,
        style: const TextStyle(color: Colors.white),
        validator: (val) => val == null || val.isEmpty ? 'Required' : null,
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: const TextStyle(color: Colors.white24),
          prefixIcon: Icon(icon, color: Colors.white38, size: 20),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        ),
      ),
    );
  }
}
