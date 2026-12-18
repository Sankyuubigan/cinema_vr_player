import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'gaze_menu.dart';

class VrDeleteConfirmTarget {
  final String id;
  final String label;
  final Rect rect;

  const VrDeleteConfirmTarget({
    required this.id,
    required this.label,
    required this.rect,
  });
}

class VrDeleteConfirmLayout {
  final Rect cancelRect;
  final Rect confirmRect;

  const VrDeleteConfirmLayout({
    required this.cancelRect,
    required this.confirmRect,
  });

  factory VrDeleteConfirmLayout.compute(double width, double height) {
    const double padX = 16.0;
    const double padBottom = 14.0;
    const double gap = 14.0;
    final double btnH = (height * 0.28).clamp(34.0, 46.0);
    final double btnW = ((width - padX * 2 - gap) / 2).clamp(70.0, 220.0);
    final double top = (height - padBottom - btnH).clamp(height * 0.55, height);
    return VrDeleteConfirmLayout(
      cancelRect: Rect.fromLTWH(padX, top, btnW, btnH),
      confirmRect: Rect.fromLTWH(width - padX - btnW, top, btnW, btnH),
    );
  }
}

/// Stereo VR confirmation dialog rendered in 3D space so the user can safely
/// confirm or cancel deleting the current video without removing the headset.
class VrDeleteConfirmPanel extends StatelessWidget {
  final String videoTitle;
  final ValueListenable<VrGazeFocusState> gazeListenable;
  final double width;
  final double height;

  const VrDeleteConfirmPanel({
    super.key,
    required this.videoTitle,
    required this.gazeListenable,
    required this.width,
    required this.height,
  });

  static List<VrDeleteConfirmTarget> activeTargets(double width, double height) {
    final layout = VrDeleteConfirmLayout.compute(width, height);
    return [
      VrDeleteConfirmTarget(
        id: 'cancel',
        label: 'Отмена',
        rect: layout.cancelRect,
      ),
      VrDeleteConfirmTarget(
        id: 'confirm',
        label: 'Подтвердить удаление',
        rect: layout.confirmRect,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final layout = VrDeleteConfirmLayout.compute(width, height);
    final textBottomPad = height - layout.cancelRect.top + 8.0;

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: const Color(0xF21A1014),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.redAccent.withOpacity(0.8), width: 1.8),
      ),
      child: ValueListenableBuilder<VrGazeFocusState>(
        valueListenable: gazeListenable,
        builder: (context, gaze, _) {
          return Stack(
            children: [
              Positioned(
                left: 16,
                right: 16,
                top: 12,
                bottom: textBottomPad,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          color: Colors.redAccent,
                          size: 22,
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Удалить видеофайл?',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      videoTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.amberAccent,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Файл будет удалён с устройства. Удерживайте взгляд на кнопке.',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              _buildActionButton(
                rect: layout.cancelRect,
                id: 'cancel',
                icon: Icons.close,
                label: 'Отмена',
                accentColor: Colors.cyanAccent,
                gaze: gaze,
              ),
              _buildActionButton(
                rect: layout.confirmRect,
                id: 'confirm',
                icon: Icons.delete_forever,
                label: 'Удалить',
                accentColor: Colors.redAccent,
                gaze: gaze,
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildActionButton({
    required Rect rect,
    required String id,
    required IconData icon,
    required String label,
    required Color accentColor,
    required VrGazeFocusState gaze,
  }) {
    final focused = gaze.deleteConfirmTargetId == id;
    final progress = focused ? gaze.progress : 0.0;

    return Positioned.fromRect(
      rect: rect,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: focused
                      ? accentColor.withOpacity(0.28)
                      : accentColor.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: focused ? accentColor : accentColor.withOpacity(0.6),
                    width: focused ? 2.0 : 1.2,
                  ),
                ),
              ),
            ),
            if (focused && progress > 0)
              Positioned.fill(
                child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: progress.clamp(0.0, 1.0),
                  child: ColoredBox(color: accentColor.withOpacity(0.45)),
                ),
              ),
            Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 17, color: Colors.white),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}