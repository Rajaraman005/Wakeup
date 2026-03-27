import 'package:flutter/material.dart';

enum TransportMode { train, bus, car, bike }

class TransportSelector extends StatefulWidget {
  const TransportSelector({
    super.key,
    required this.selectedMode,
    required this.onChanged,
  });

  final TransportMode selectedMode;
  final ValueChanged<TransportMode> onChanged;

  @override
  State<TransportSelector> createState() => _TransportSelectorState();
}

class _TransportSelectorState extends State<TransportSelector> {
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: Colors.black, width: 1.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildSegment(TransportMode.train, 'Train'),
          _buildSegment(TransportMode.bus, 'Bus'),
          _buildSegment(TransportMode.car, 'Car'),
          _buildSegment(TransportMode.bike, 'Bike'),
        ],
      ),
    );
  }

  Widget _buildSegment(TransportMode mode, String label) {
    final isSelected = widget.selectedMode == mode;

    return GestureDetector(
      onTap: () => widget.onChanged(mode),
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? Colors.black : Colors.transparent,
          borderRadius: BorderRadius.circular(30),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? Colors.white : Colors.black,
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
            fontSize: 13,
          ),
        ),
      ),
    );
  }
}
