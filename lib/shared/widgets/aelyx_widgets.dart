import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';

class AelyxInput extends StatelessWidget {
  final String label;
  final String hint;
  final IconData? prefixIcon;
  final bool obscureText;

  const AelyxInput({
    super.key,
    required this.label,
    required this.hint,
    this.prefixIcon,
    this.obscureText = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: AppColors.textSecondary,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.5,
              ),
        ),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(30), // Rounded pill shape
            border: Border.all(color: AppColors.surfaceLight),
          ),
          child: TextField(
            obscureText: obscureText,
            style: const TextStyle(color: AppColors.textPrimary),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: const TextStyle(color: AppColors.textTertiary),
              prefixIcon: prefixIcon != null ? Icon(prefixIcon, color: AppColors.textSecondary) : null,
              contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              border: InputBorder.none,
            ),
          ),
        ),
      ],
    );
  }
}

class AelyxButton extends StatelessWidget {
  final String text;
  final VoidCallback onPressed;
  final bool isGhost;
  final IconData? icon;

  const AelyxButton({
    super.key,
    required this.text,
    required this.onPressed,
    this.isGhost = false,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    if (isGhost) {
      return TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(foregroundColor: AppColors.textSecondary),
        child: Text(text),
      );
    }
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30), // Pill shape
        gradient: AppColors.primaryGradient, // Gradient fill
        boxShadow: const [
          BoxShadow(
            color: Color(0x66E93B3B),
            blurRadius: 20,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.transparent,
          shadowColor: Colors.transparent,
          padding: const EdgeInsets.symmetric(vertical: 20),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              text.toUpperCase(),
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 16,
                letterSpacing: 1.2,
              ),
            ),
            if (icon != null) ...[
              const SizedBox(width: 8),
              Icon(icon, color: Colors.white, size: 20),
            ],
          ],
        ),
      ),
    );
  }
}
