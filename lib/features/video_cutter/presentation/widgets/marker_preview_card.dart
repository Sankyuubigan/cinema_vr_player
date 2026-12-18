import 'dart:typed_data';

import 'package:flutter/material.dart';

class MarkerPreviewCard extends StatelessWidget {
  final String badge;
  final String title;
  final Color accentColor;
  final String timestampText;
  final int keyframeNumber;
  final int totalKeyframes;
  final Uint8List? thumbnailBytes;
  final bool loadingThumbnail;
  final bool isActive;
  final bool canStepBack;
  final bool canStepForward;
  final VoidCallback onSelect;
  final VoidCallback onStepBack;
  final VoidCallback onStepForward;
  final VoidCallback onSetFromPlayer;

  const MarkerPreviewCard({
    super.key,
    required this.badge,
    required this.title,
    required this.accentColor,
    required this.timestampText,
    required this.keyframeNumber,
    required this.totalKeyframes,
    required this.thumbnailBytes,
    required this.loadingThumbnail,
    required this.isActive,
    required this.canStepBack,
    required this.canStepForward,
    required this.onSelect,
    required this.onStepBack,
    required this.onStepForward,
    required this.onSetFromPlayer,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onSelect,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: isActive
              ? accentColor.withOpacity(0.11)
              : Colors.white.withOpacity(0.05),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isActive ? accentColor : Colors.white12,
            width: isActive ? 1.8 : 1.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: accentColor,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    badge,
                    style: const TextStyle(
                      color: Colors.black,
                      fontWeight: FontWeight.w900,
                      fontSize: 12,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        '$timestampText • ключ $keyframeNumber/$totalKeyframes',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: accentColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  height: 26,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 7),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      side: BorderSide(color: accentColor.withOpacity(0.7)),
                      foregroundColor: Colors.white,
                      textStyle: const TextStyle(fontSize: 10.5),
                    ),
                    onPressed: onSetFromPlayer,
                    child: const Text('Сюда'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: ColoredBox(
                  color: Colors.black,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (thumbnailBytes != null)
                        Image.memory(
                          thumbnailBytes!,
                          fit: BoxFit.contain,
                          gaplessPlayback: true,
                        )
                      else
                        const Center(
                          child: Icon(
                            Icons.image_outlined,
                            color: Colors.white24,
                            size: 28,
                          ),
                        ),
                      if (loadingThumbnail)
                        const Positioned(
                          right: 6,
                          top: 6,
                          child: SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: _StepButton(
                    icon: Icons.chevron_left,
                    label: 'Ключ',
                    iconAfter: false,
                    enabled: canStepBack,
                    onPressed: onStepBack,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _StepButton(
                    icon: Icons.chevron_right,
                    label: 'Ключ',
                    iconAfter: true,
                    enabled: canStepForward,
                    onPressed: onStepForward,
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

class _StepButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool iconAfter;
  final bool enabled;
  final VoidCallback onPressed;

  const _StepButton({
    required this.icon,
    required this.label,
    required this.iconAfter,
    required this.enabled,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 28,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          side: BorderSide(
            color: enabled ? Colors.white24 : Colors.white10,
          ),
          foregroundColor: enabled ? Colors.white : Colors.white30,
        ),
        onPressed: enabled ? onPressed : null,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: iconAfter
              ? [
                  Text(label, style: const TextStyle(fontSize: 11)),
                  Icon(icon, size: 16),
                ]
              : [
                  Icon(icon, size: 16),
                  Text(label, style: const TextStyle(fontSize: 11)),
                ],
        ),
      ),
    );
  }
}