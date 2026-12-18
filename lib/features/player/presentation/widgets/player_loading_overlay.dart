import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../cubit/player_cubit.dart';
import '../cubit/player_state.dart';

/// Honest progress and error overlay shown while opening/buffering a video
/// or when playback fails. Works in both normal cinema and compact VR eye views.
class PlayerLoadingOverlay extends StatelessWidget {
  final PlayerCubit cubit;
  final bool compact;
  final bool showBackButton;

  const PlayerLoadingOverlay({
    super.key,
    required this.cubit,
    this.compact = false,
    this.showBackButton = false,
  });

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<PlayerCubit, PlayerState>(
      bloc: cubit,
      builder: (context, state) {
        if (state.filePath == null &&
            !state.isSwitchingVideo &&
            !state.isDeletingVideo) {
          return const SizedBox.shrink();
        }
        if (state.vrBrowserOpen &&
            !state.isSwitchingVideo &&
            !state.isDeletingVideo) {
          return const SizedBox.shrink();
        }

        final s = state.status;
        if (s.error != null &&
            !state.isSwitchingVideo &&
            !state.isDeletingVideo) {
          final box = Center(
            child: Container(
              constraints: BoxConstraints(maxWidth: compact ? 260 : 380),
              margin: const EdgeInsets.all(16),
              padding: EdgeInsets.all(compact ? 12 : 16),
              decoration: BoxDecoration(
                color: Colors.black87,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.redAccent),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.error_outline,
                    color: Colors.redAccent,
                    size: compact ? 24 : 32,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Ошибка воспроизведения',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: compact ? 13 : 15,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    s.error!,
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: compact ? 11 : 13,
                    ),
                    maxLines: compact ? 3 : 5,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                  ),
                  if (showBackButton) ...[
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      icon: const Icon(Icons.arrow_back),
                      label: const Text('Назад'),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ],
              ),
            ),
          );
          return compact ? IgnorePointer(child: box) : box;
        }

        final showLoading = state.isDeletingVideo ||
            state.isSwitchingVideo ||
            s.isOpening ||
            s.isBuffering ||
            !s.hasFirstFrame;
        if (!showLoading) return const SizedBox.shrink();

        final label = state.isDeletingVideo
            ? 'Удаление файла…'
            : (state.isSwitchingVideo
                ? 'Переключение видео…'
                : (s.isOpening || !s.hasFirstFrame
                    ? (s.openingStage ?? 'Открытие видео…')
                    : 'Буферизация…'));

        return IgnorePointer(
          child: Center(
            child: Container(
              constraints: BoxConstraints(maxWidth: compact ? 220 : 300),
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 14 : 20,
                vertical: compact ? 12 : 16,
              ),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.75),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white24),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: compact ? 24 : 32,
                    height: compact ? 24 : 32,
                    child: const CircularProgressIndicator(strokeWidth: 3),
                  ),
                  SizedBox(height: compact ? 8 : 12),
                  Text(
                    label,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: compact ? 12 : 14,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: compact ? 8 : 10),
                  SizedBox(
                    width: compact ? 140 : 200,
                    child: const LinearProgressIndicator(minHeight: 3),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}