import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../media_library/presentation/cubit/vr_browser_cubit.dart';
import 'gaze_menu.dart';

class VrBrowserTarget {
  final String id;
  final String label;
  final Rect rect;
  final bool repeatable;

  const VrBrowserTarget({
    required this.id,
    required this.label,
    required this.rect,
    this.repeatable = false,
  });
}

class VrBrowserLayout {
  final Rect headerRect;
  final Rect titleRect;
  final Rect backRect;
  final Rect refreshRect;
  final Rect closeRect;
  final List<Rect> rowRects;
  final Rect listAreaRect;
  final Rect prevPageRect;
  final Rect pageInfoRect;
  final Rect nextPageRect;

  const VrBrowserLayout({
    required this.headerRect,
    required this.titleRect,
    required this.backRect,
    required this.refreshRect,
    required this.closeRect,
    required this.rowRects,
    required this.listAreaRect,
    required this.prevPageRect,
    required this.pageInfoRect,
    required this.nextPageRect,
  });

  factory VrBrowserLayout.compute(double width, double height) {
    const double padX = 12.0;
    const double padY = 8.0;
    const double gap = 6.0;
    const double btnGap = 5.0;
    const double rowGap = 4.0;

    final double innerW = (width - padX * 2).clamp(120.0, width);
    final double headerH = (height * 0.16).clamp(30.0, 42.0);
    final double footerH = (height * 0.15).clamp(28.0, 38.0);
    final double btnW = (headerH * 1.85).clamp(54.0, 76.0);

    final headerRect = Rect.fromLTWH(padX, padY, innerW, headerH);
    final closeRect =
        Rect.fromLTWH(headerRect.right - btnW, padY, btnW, headerH);
    final refreshRect = Rect.fromLTWH(
      closeRect.left - btnGap - btnW,
      padY,
      btnW,
      headerH,
    );
    final backRect = Rect.fromLTWH(
      refreshRect.left - btnGap - btnW,
      padY,
      btnW,
      headerH,
    );
    final titleRect = Rect.fromLTWH(
      padX,
      padY,
      (backRect.left - padX - btnGap).clamp(40.0, innerW),
      headerH,
    );

    final double listTop = padY + headerH + gap;
    final double footerTop = height - padY - footerH;
    final double listH = (footerTop - gap - listTop).clamp(60.0, height);
    final listAreaRect = Rect.fromLTWH(padX, listTop, innerW, listH);

    final int count = AppConstants.vrBrowserPageSize;
    final double rowH = ((listH - rowGap * (count - 1)) / count).clamp(16.0, 64.0);
    final rowRects = List<Rect>.generate(
      count,
      (i) => Rect.fromLTWH(
        padX,
        listTop + i * (rowH + rowGap),
        innerW,
        rowH,
      ),
    );

    final double pageBtnW = (innerW * 0.30).clamp(68.0, 125.0);
    final prevPageRect = Rect.fromLTWH(padX, footerTop, pageBtnW, footerH);
    final nextPageRect =
        Rect.fromLTWH(headerRect.right - pageBtnW, footerTop, pageBtnW, footerH);
    final pageInfoRect = Rect.fromLTWH(
      prevPageRect.right + btnGap,
      footerTop,
      (nextPageRect.left - prevPageRect.right - btnGap * 2).clamp(40.0, innerW),
      footerH,
    );

    return VrBrowserLayout(
      headerRect: headerRect,
      titleRect: titleRect,
      backRect: backRect,
      refreshRect: refreshRect,
      closeRect: closeRect,
      rowRects: rowRects,
      listAreaRect: listAreaRect,
      prevPageRect: prevPageRect,
      pageInfoRect: pageInfoRect,
      nextPageRect: nextPageRect,
    );
  }
}

/// Interactive VR file & folder explorer displayed on the main virtual stage.
class VrBrowserPanel extends StatelessWidget {
  final VrBrowserCubit browserCubit;
  final ValueListenable<VrGazeFocusState> gazeListenable;
  final String? playingUri;
  final bool hasVideo;
  final double width;
  final double height;

  const VrBrowserPanel({
    super.key,
    required this.browserCubit,
    required this.gazeListenable,
    required this.playingUri,
    required this.hasVideo,
    required this.width,
    required this.height,
  });

  static List<VrBrowserTarget> activeTargets(
    double width,
    double height,
    VrBrowserState state,
    bool hasVideo,
  ) {
    final layout = VrBrowserLayout.compute(width, height);
    final list = <VrBrowserTarget>[
      if (state.canGoBack)
        VrBrowserTarget(
          id: 'nav_back',
          label: 'Назад в папку выше',
          rect: layout.backRect,
        ),
      VrBrowserTarget(
        id: 'nav_refresh',
        label: 'Обновить список',
        rect: layout.refreshRect,
      ),
      VrBrowserTarget(
        id: 'nav_close',
        label: hasVideo ? 'Вернуться к видео' : 'Выйти из VR',
        rect: layout.closeRect,
      ),
    ];

    final pageItems = state.pageItems;
    for (int i = 0; i < pageItems.length && i < layout.rowRects.length; i++) {
      list.add(
        VrBrowserTarget(
          id: 'item_$i',
          label: pageItems[i].title,
          rect: layout.rowRects[i],
        ),
      );
    }

    if (state.safePage > 0) {
      list.add(
        VrBrowserTarget(
          id: 'page_prev',
          label: 'Предыдущая страница',
          rect: layout.prevPageRect,
          repeatable: true,
        ),
      );
    }
    if (state.safePage + 1 < state.totalPages) {
      list.add(
        VrBrowserTarget(
          id: 'page_next',
          label: 'Следующая страница',
          rect: layout.nextPageRect,
          repeatable: true,
        ),
      );
    }

    return list;
  }

  @override
  Widget build(BuildContext context) {
    final layout = VrBrowserLayout.compute(width, height);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: const Color(0xEE101622),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white24, width: 1.5),
      ),
      child: ValueListenableBuilder<VrGazeFocusState>(
        valueListenable: gazeListenable,
        builder: (context, gaze, _) {
          return BlocBuilder<VrBrowserCubit, VrBrowserState>(
            bloc: browserCubit,
            builder: (context, state) {
              final pageItems = state.pageItems;
              return Stack(
                children: [
                  Positioned.fromRect(
                    rect: layout.titleRect,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Row(
                        children: [
                          Icon(
                            state.isRoot ? Icons.home_outlined : Icons.folder_open,
                            color: Colors.amberAccent,
                            size: 16,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              state.currentTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  _headerButton(
                    rect: layout.backRect,
                    id: 'nav_back',
                    icon: Icons.arrow_back,
                    label: 'Назад',
                    enabled: state.canGoBack,
                    gaze: gaze,
                  ),
                  _headerButton(
                    rect: layout.refreshRect,
                    id: 'nav_refresh',
                    icon: Icons.refresh,
                    label: 'Обнов.',
                    enabled: true,
                    gaze: gaze,
                  ),
                  _headerButton(
                    rect: layout.closeRect,
                    id: 'nav_close',
                    icon: hasVideo ? Icons.play_circle_outline : Icons.exit_to_app,
                    label: hasVideo ? 'К видео' : 'Выход',
                    enabled: true,
                    gaze: gaze,
                    highlightColor: hasVideo ? Colors.cyanAccent : null,
                  ),
                  if (state.loading)
                    Positioned.fromRect(
                      rect: layout.listAreaRect,
                      child: const Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircularProgressIndicator(color: Colors.amberAccent),
                            SizedBox(height: 10),
                            Text(
                              'Загрузка папок и видео…',
                              style: TextStyle(color: Colors.white70, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    )
                  else if (state.errorMessage != null && pageItems.isEmpty)
                    Positioned.fromRect(
                      rect: layout.listAreaRect,
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Text(
                            state.errorMessage!,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.amberAccent, fontSize: 12),
                          ),
                        ),
                      ),
                    )
                  else if (pageItems.isEmpty)
                    Positioned.fromRect(
                      rect: layout.listAreaRect,
                      child: const Center(
                        child: Text(
                          'В этой папке пока нет видеофайлов',
                          style: TextStyle(color: Colors.white60, fontSize: 13),
                        ),
                      ),
                    )
                  else
                    for (int i = 0; i < pageItems.length && i < layout.rowRects.length; i++)
                      _itemCard(
                        rect: layout.rowRects[i],
                        id: 'item_$i',
                        item: pageItems[i],
                        gaze: gaze,
                      ),
                  _footerButton(
                    rect: layout.prevPageRect,
                    id: 'page_prev',
                    icon: Icons.chevron_left,
                    label: 'Пред.',
                    iconRight: false,
                    enabled: state.safePage > 0,
                    gaze: gaze,
                  ),
                  Positioned.fromRect(
                    rect: layout.pageInfoRect,
                    child: Center(
                      child: Text(
                        'Стр. ${state.safePage + 1} / ${state.totalPages}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  _footerButton(
                    rect: layout.nextPageRect,
                    id: 'page_next',
                    icon: Icons.chevron_right,
                    label: 'След.',
                    iconRight: true,
                    enabled: state.safePage + 1 < state.totalPages,
                    gaze: gaze,
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _headerButton({
    required Rect rect,
    required String id,
    required IconData icon,
    required String label,
    required bool enabled,
    required VrGazeFocusState gaze,
    Color? highlightColor,
  }) {
    final focused = enabled && gaze.browserTargetId == id;
    final progress = focused ? gaze.progress : 0.0;
    return Positioned.fromRect(
      rect: rect,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.35,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Stack(
            children: [
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: focused
                        ? Colors.amber.withOpacity(0.32)
                        : Colors.white10,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: focused
                          ? Colors.amberAccent
                          : (highlightColor ?? Colors.white24),
                    ),
                  ),
                ),
              ),
              if (focused && progress > 0)
                Positioned.fill(
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: progress,
                    child: ColoredBox(color: Colors.amber.withOpacity(0.45)),
                  ),
                ),
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        icon,
                        size: 13,
                        color: focused
                            ? Colors.white
                            : (highlightColor ?? Colors.white),
                      ),
                      const SizedBox(width: 3),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _itemCard({
    required Rect rect,
    required String id,
    required VrBrowserItem item,
    required VrGazeFocusState gaze,
  }) {
    final focused = gaze.browserTargetId == id;
    final progress = focused ? gaze.progress : 0.0;
    final isCurrentlyPlaying =
        item.video != null && playingUri != null && item.video!.uri == playingUri;

    final IconData icon;
    final Color iconColor;
    switch (item.type) {
      case VrBrowserItemType.requestPermission:
        icon = Icons.lock_open;
        iconColor = Colors.greenAccent;
      case VrBrowserItemType.recentRoot:
        icon = Icons.history;
        iconColor = Colors.lightBlueAccent;
      case VrBrowserItemType.deviceFolder:
      case VrBrowserItemType.safFolder:
        icon = Icons.folder;
        iconColor = Colors.amberAccent;
      case VrBrowserItemType.video:
        icon = isCurrentlyPlaying
            ? Icons.play_circle_filled
            : Icons.movie_outlined;
        iconColor =
            isCurrentlyPlaying ? Colors.greenAccent : Colors.cyanAccent;
    }

    return Positioned.fromRect(
      rect: rect,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: focused
                      ? Colors.amber.withOpacity(0.24)
                      : (isCurrentlyPlaying
                          ? Colors.greenAccent.withOpacity(0.12)
                          : Colors.white.withOpacity(0.06)),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: focused
                        ? Colors.amberAccent
                        : (isCurrentlyPlaying
                            ? Colors.greenAccent
                            : Colors.white12),
                    width: focused || isCurrentlyPlaying ? 1.5 : 1.0,
                  ),
                ),
              ),
            ),
            if (focused && progress > 0)
              Positioned.fill(
                child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: progress,
                  child: ColoredBox(color: Colors.amber.withOpacity(0.32)),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  Icon(icon, size: (rect.height * 0.54).clamp(16.0, 22.0), color: iconColor),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: (rect.height * 0.36).clamp(11.0, 13.5),
                        fontWeight: isCurrentlyPlaying
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                  if (item.subtitle.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: rect.width * 0.35),
                      child: Text(
                        item.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 10.5,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _footerButton({
    required Rect rect,
    required String id,
    required IconData icon,
    required String label,
    required bool iconRight,
    required bool enabled,
    required VrGazeFocusState gaze,
  }) {
    final focused = enabled && gaze.browserTargetId == id;
    final progress = focused ? gaze.progress : 0.0;
    return Positioned.fromRect(
      rect: rect,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.30,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Stack(
            children: [
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: focused
                        ? Colors.amber.withOpacity(0.28)
                        : Colors.white10,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: focused ? Colors.amberAccent : Colors.white24,
                    ),
                  ),
                ),
              ),
              if (focused && progress > 0)
                Positioned.fill(
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: progress,
                    child: ColoredBox(color: Colors.amber.withOpacity(0.45)),
                  ),
                ),
              Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: iconRight
                      ? [
                          Text(
                            label,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(icon, size: 15, color: Colors.white),
                        ]
                      : [
                          Icon(icon, size: 15, color: Colors.white),
                          const SizedBox(width: 2),
                          Text(
                            label,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}