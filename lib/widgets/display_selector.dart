import 'package:flutter/material.dart';
import '../models/display_info.dart';

class DisplaySelector extends StatelessWidget {
  final List<DisplayInfo> displays;
  final int? selectedBId;
  final ValueChanged<int> onSelectB;

  const DisplaySelector({
    super.key,
    required this.displays,
    required this.selectedBId,
    required this.onSelectB,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          value: selectedBId,
          hint: const Text(
            'Select Display',
            style: TextStyle(color: Colors.white70, fontSize: 12),
          ),
          dropdownColor: const Color(0xFF2D2D2D),
          iconEnabledColor: Colors.white70,
          iconSize: 16,
          isDense: true,
          style: const TextStyle(color: Colors.white, fontSize: 12),
          items: displays.map((d) {
            final suffix = d.isPrimary ? ' (Primary)' : '';
            return DropdownMenuItem<int>(
              value: d.id,
              child: Text(
                '${d.label}$suffix',
                style: const TextStyle(fontSize: 12),
              ),
            );
          }).toList(),
          onChanged: (id) {
            if (id != null) onSelectB(id);
          },
        ),
      ),
    );
  }
}
