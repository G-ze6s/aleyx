import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';

class StationCard extends StatelessWidget {
  final String name;
  final String address;
  final String distance;
  final bool isAvailable;
  final String price;

  const StationCard({
    super.key,
    required this.name,
    required this.address,
    required this.distance,
    required this.isAvailable,
    required this.price,
    this.onTap,
  });

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
      width: 250,
      margin: const EdgeInsets.only(right: 16),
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
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: isAvailable ? AppColors.success.withValues(alpha: 0.2) : AppColors.error.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  isAvailable ? 'Available' : 'Occupied',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: isAvailable ? AppColors.success : AppColors.error,
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ),
              Icon(Icons.bookmark_border, color: AppColors.textSecondary),
            ],
          ),
          const Spacer(),
          Text(
            name,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 4),
          Text(
            address,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                   Icon(Icons.location_on, size: 16, color: AppColors.primary),
                   const SizedBox(width: 4),
                   Text(
                     distance,
                     style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                   ),
                ],
              ),
              Text(
                price,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
              ),
            ],
          ),
        ],
      ),
      ),
    );
  }
}

class NearbyStationsList extends StatelessWidget {
  const NearbyStationsList({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Nearby Chargers',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              TextButton(
                onPressed: () {},
                child: Text('See All', style: TextStyle(color: AppColors.primary)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 180,
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            scrollDirection: Axis.horizontal,
            children: [
              StationCard(
                name: 'Aelyx Supercharger',
                address: '123 Electric Ave, Innovation City',
                distance: '0.8 mi',
                isAvailable: true,
                price: '\$0.35/kWh',
                onTap: () => Navigator.pushNamed(context, '/details/1'),
              ),
              StationCard(
                name: 'Downtown EV Hub',
                address: '456 Battery St, Central',
                distance: '1.2 mi',
                isAvailable: false,
                price: '\$0.40/kWh',
              ),
              StationCard(
                name: 'Green Energy Spot',
                address: '789 Solar Rd, Suburbia',
                distance: '2.5 mi',
                isAvailable: true,
                price: '\$0.30/kWh',
              ),
            ],
          ),
        ),
      ],
    );
  }
}
