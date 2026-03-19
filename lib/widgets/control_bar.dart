import 'package:flutter/material.dart';
import '../models/display_info.dart';
import 'display_selector.dart';

class ControlBar extends StatelessWidget {
  final List<DisplayInfo> displays;
  final int? selectedBId;
  final bool isMac;
  final bool isSynced;
  final ValueChanged<int> onSelectB;
  final VoidCallback onSyncToggle;

  const ControlBar({
    super.key,
    required this.displays,
    required this.selectedBId,
    required this.isMac,
    required this.isSynced,
    required this.onSelectB,
    required this.onSyncToggle,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
        height: 44,
        padding: EdgeInsets.only(
          left: isMac ? 80 : 12,
          right: 12,
        ),
        decoration: BoxDecoration(
          color: const Color(0xFF1A1A1A),
          border: Border(
            bottom: BorderSide(
              color: Colors.white.withValues(alpha: 0.1),
            ),
          ),
        ),
        child: Row(
          children: [
            const Text(
              'Presenter Mirror',
              style: TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 16),
            DisplaySelector(
              displays: displays,
              selectedBId: selectedBId,
              onSelectB: onSelectB,
            ),
            const Spacer(),
            _SyncButton(
              isSynced: isSynced,
              onToggle: onSyncToggle,
            ),
          ],
        ),
    );
  }
}

class _SyncButton extends StatelessWidget {
  final bool isSynced;
  final VoidCallback onToggle;

  const _SyncButton({
    required this.isSynced,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 28,
      child: TextButton(
        onPressed: onToggle,
        style: TextButton.styleFrom(
          backgroundColor: isSynced
              ? const Color(0xFF22C55E).withValues(alpha: 0.2)
              : Colors.white.withValues(alpha: 0.1),
          foregroundColor: isSynced
              ? const Color(0xFF22C55E)
              : Colors.white70,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(6),
            side: BorderSide(
              color: isSynced
                  ? const Color(0xFF22C55E).withValues(alpha: 0.5)
                  : Colors.white.withValues(alpha: 0.2),
            ),
          ),
        ),
        child: Text(
          isSynced ? 'Sync ON' : 'Sync OFF',
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}
