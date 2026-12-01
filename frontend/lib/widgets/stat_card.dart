import 'package:flutter/material.dart';
import '../theme/glass.dart';

/// Stat tile: icon on top, the value below it, then the label.
///
/// Every card uses the same value size, so "97" and "₹18,54,000" line up
/// instead of long amounts being shrunk to fit beside the icon. The value
/// only scales down as a last resort on a card too narrow to hold it.
class StatCard extends StatelessWidget {
  final String label;
  final String value;
  final String? trend;
  final bool trendUp; // Determines trend text color (green for true, red/grey for false)
  final IconData icon;
  final Color iconColor;
  final Color iconBackground;

  const StatCard({
    super.key,
    required this.label,
    required this.value,
    this.trend,
    this.trendUp = true,
    required this.icon,
    required this.iconColor,
    required this.iconBackground,
  });

  static const double _valueSize = 22;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16.0),
      decoration: AppGlass.decoration(context, radius: 16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Icon
          Container(
            padding: const EdgeInsets.all(9.0),
            decoration: BoxDecoration(
              color: iconBackground,
              borderRadius: BorderRadius.circular(12.0),
            ),
            child: Icon(icon, color: iconColor, size: 24),
          ),
          const SizedBox(height: 14),

          // Value — same size on every card
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              softWrap: false,
              style: const TextStyle(
                fontSize: _valueSize,
                height: 1.2,
                fontWeight: FontWeight.bold,
                color: Colors.black87,
              ),
            ),
          ),

          if (trend != null) ...[
            const SizedBox(height: 2),
            Text(
              trend!,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: trendUp ? Colors.green.shade700 : Colors.red.shade700,
              ),
            ),
          ],
          const SizedBox(height: 4),

          // Label
          Text(
            label,
            style: TextStyle(
              fontSize: 14,
              color: Colors.grey.shade600,
              fontWeight: FontWeight.w500,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
