import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../app/di.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/utils/listenables.dart';
import '../../../media_library/presentation/cubit/vr_browser_cubit.dart';
import '../../../vr_calibration/domain/entities/vr_calibration_settings.dart';
import '../../../vr_calibration/domain/entities/vr_viewer_profile.dart';
import '../../../vr_calibration/presentation/cubit/vr_calibration_cubit.dart';
import '../../domain/repositories/player_repository.dart';
import '../cinema/gyroscope_controller.dart';
import '../cubit/player_cubit.dart';
import '../cubit/player_state.dart';
import '../widgets/look_transform.dart';
import '../widgets/player_loading_overlay.dart';
import '../widgets/video_surface.dart';
import 'gaze_menu.dart';
import 'gaze_target.dart';
import 'vr_browser_panel.dart';
import 'vr_delete_confirm_panel.dart';

/// Split-screen (side-by-side) VR view for cardboard-style headsets.
/// Supports in-VR folder/file browsing, video switching, and gaze HUD controls.
class VrView extends StatefulWidget {
  final PlayerRepository repository;
  final PlayerCubit cubit;
  final VrBrowserCubit browserCubit;
  final GyroscopeController gyro;

  const VrView({
    super.key,
    required this.repository,
    required this.cubit,
    required this.browserCubit,
    required this.gyro,
  });

  @override
  State<VrView> createState() => _VrViewState();
}

class _VrViewState extends State<VrView> {
  final ValueNotifier<double> _zoom = ValueNotifier(AppConstants.vrDefaultZoom);
  final ValueNotifier<VrGazeFocusState> _gazeState =
      ValueNotifier(const VrGazeFocusState());
  final ValueNotifier<int?> _recenterSecondsLeft = ValueNotifier<int?>(null);
  late final Timer _timer;
  Timer? _recenterTimer;

  VrOpticsGeometry? _geometry;
  String? _focusedId;
  String? _lockedId;
  String? _focusedLabel;
  bool _focusedRepeatable = false;
  int _focusedDwellMs = AppConstants.gazeDwellMs;
  double? _seekFraction;
  double? _seekAnchorFraction;
  double? _lockedSeekFraction;
  double _progress = 0.0;
  DateTime? _focusStart;

  @override
  void initState() {
    super.initState();
    widget.gyro.recenter();
    _timer = Timer.periodic(const Duration(milliseconds: 50), _tick);
  }

  void _cancelRecenterCountdown() {
    _recenterTimer?.cancel();
    _recenterTimer = null;
    if (_recenterSecondsLeft.value != null) {
      _recenterSecondsLeft.value = null;
    }
  }

  void _recenterNow() {
    _cancelRecenterCountdown();
    _focusedId = null;
    _lockedId = null;
    _focusedLabel = null;
    _focusedRepeatable = false;
    _focusedDwellMs = AppConstants.gazeDwellMs;
    _seekFraction = null;
    _seekAnchorFraction = null;
    _lockedSeekFraction = null;
    _focusStart = null;
    _progress = 0.0;
    _gazeState.value = const VrGazeFocusState();
    widget.gyro.recenter();
  }

  void _startRecenterCountdown() {
    if (_recenterTimer != null) return;
    _recenterSecondsLeft.value = AppConstants.vrRecenterDelaySeconds;
    _recenterTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final next = (_recenterSecondsLeft.value ?? 1) - 1;
      if (next <= 0) {
        _recenterNow();
      } else {
        _recenterSecondsLeft.value = next;
      }
    });
  }

  void _exitVrMode() {
    _cancelRecenterCountdown();
    if (widget.cubit.state.filePath == null) {
      Navigator.of(context).pop();
    } else {
      widget.cubit.toggleViewMode();
    }
  }

  bool _isReticleOnVideo(VrOpticsGeometry geo, Offset look, double zoom) {
    final cosYaw = math.cos(look.dx);
    if (cosYaw.abs() < 1e-4) return false;
    final hitX = -AppConstants.panoramaDepth * math.tan(look.dx);
    final hitY =
        AppConstants.panoramaDepth * math.tan(look.dy) / cosYaw -
            geo.worldVideoY;
    return hitX.abs() <= (geo.worldVideoW * zoom) / 2 &&
        hitY.abs() <= (geo.worldVideoH * zoom) / 2;
  }

  double _confirmWidth(VrOpticsGeometry geo) =>
      (geo.worldBrowserW * 0.88).clamp(220.0, 440.0);

  double _confirmHeight(VrOpticsGeometry geo) =>
      (geo.worldBrowserH * 0.70).clamp(135.0, 220.0);

  String _fmtDuration(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final sec = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '${d.inHours > 0 ? '${d.inHours}:' : ''}$m:$sec';
  }

  bool _isRepeatableMenuAction(GazeAction action) {
    return action == GazeAction.seekBackward ||
        action == GazeAction.seekForward ||
        action == GazeAction.volumeDown ||
        action == GazeAction.volumeUp ||
        action == GazeAction.zoomOut ||
        action == GazeAction.zoomIn;
  }

  void _tick(Timer _) {
    final geo = _geometry;
    if (!mounted || geo == null) return;

    final playerState = widget.cubit.state;
    if (playerState.isDeletingVideo || playerState.isSwitchingVideo) {
      if (_focusedId != null || _gazeState.value.hasFocus) {
        _focusedId = null;
        _focusedLabel = null;
        _seekFraction = null;
        _seekAnchorFraction = null;
        _focusStart = null;
        _progress = 0.0;
        _gazeState.value = const VrGazeFocusState();
      }
      return;
    }

    final isBrowserOpen =
        playerState.vrBrowserOpen || playerState.filePath == null;
    final look = widget.gyro.look.value;

    String? hitId;
    String? hitLabel;
    bool hitRepeatable = false;
    int hitDwellMs = AppConstants.gazeDwellMs;
    double? hitSeekFraction;

    if (playerState.deleteConfirmOpen) {
      // Exclusive hit-test on the delete confirmation dialog.
      final confirmW = _confirmWidth(geo);
      final confirmH = _confirmHeight(geo);
      final confirmMatrix = worldPlaneTransform(
        yaw: look.dx,
        pitch: look.dy,
        yOffset: geo.worldVideoY,
        planeScale: _zoom.value,
      );
      final localCentered = intersectPlaneLocal(confirmMatrix);
      if (localCentered != null) {
        final panelPt = Offset(
          localCentered.dx + confirmW / 2,
          localCentered.dy + confirmH / 2,
        );
        if (panelPt.dx >= 0 &&
            panelPt.dx <= confirmW &&
            panelPt.dy >= 0 &&
            panelPt.dy <= confirmH) {
          for (final t
              in VrDeleteConfirmPanel.activeTargets(confirmW, confirmH)) {
            if (t.rect.contains(panelPt)) {
              hitId = 'confirm_delete:${t.id}';
              hitLabel = t.label;
              hitDwellMs = t.id == 'confirm'
                  ? AppConstants.gazeDeleteConfirmDwellMs
                  : AppConstants.gazeDwellMs;
              break;
            }
          }
        }
      }
    } else {
      // 1. Hit-test VR folder/file browser panel when visible.
      if (isBrowserOpen) {
        final browserMatrix = worldPlaneTransform(
          yaw: look.dx,
          pitch: look.dy,
          yOffset: geo.worldVideoY,
          planeScale: _zoom.value,
        );
        final localCentered = intersectPlaneLocal(browserMatrix);
        if (localCentered != null) {
          final panelPt = Offset(
            localCentered.dx + geo.worldBrowserW / 2,
            localCentered.dy + geo.worldBrowserH / 2,
          );
          if (panelPt.dx >= 0 &&
              panelPt.dx <= geo.worldBrowserW &&
              panelPt.dy >= 0 &&
              panelPt.dy <= geo.worldBrowserH) {
            final browserTargets = VrBrowserPanel.activeTargets(
              geo.worldBrowserW,
              geo.worldBrowserH,
              widget.browserCubit.state,
              playerState.filePath != null,
            );
            for (final t in browserTargets) {
              if (t.rect.contains(panelPt)) {
                hitId = 'browser:${t.id}';
                hitLabel = t.label;
                hitRepeatable = t.repeatable;
                break;
              }
            }
          }
        }
      }

      // 2. Hit-test bottom GazeMenu seekbar & buttons if nothing on browser hit.
      if (hitId == null) {
        final cyclopeanMenuMatrix = worldPlaneTransform(
          yaw: look.dx,
          pitch: look.dy,
          yOffset: geo.menuWorldY(_zoom.value, isBrowserOpen: isBrowserOpen),
        );

        if (playerState.filePath != null &&
            playerState.status.duration.inMilliseconds > 0) {
          final menuCentered = intersectPlaneLocal(cyclopeanMenuMatrix);
          if (menuCentered != null) {
            final menuPt = Offset(
              menuCentered.dx + geo.worldMenuW / 2,
              menuCentered.dy + geo.worldMenuH / 2,
            );
            final seekRect =
                GazeMenu.seekBarRect(geo.worldMenuW, geo.worldMenuH);
            if (seekRect.inflate(4.0).contains(menuPt)) {
              final frac = ((menuPt.dx - seekRect.left) / seekRect.width)
                  .clamp(0.0, 1.0);
              hitId = 'seekbar';
              hitSeekFraction = frac;
              final targetDur = Duration(
                milliseconds:
                    (playerState.status.duration.inMilliseconds * frac).round(),
              );
              hitLabel = 'Перемотка → ${_fmtDuration(targetDur)}';
              hitDwellMs = AppConstants.gazeSeekDwellMs;
            }
          }
        }

        if (hitId == null) {
          int bestMenuIdx = -1;
          double bestDist =
              (GazeMenu.buttonSize(geo.worldMenuW, geo.worldMenuH) * 0.65)
                  .clamp(18.0, AppConstants.gazeHitRadius);
          for (int i = 0; i < GazeMenu.targets.length; i++) {
            if (!GazeMenu.isTargetEnabled(
                GazeMenu.targets[i].action, playerState)) {
              continue;
            }
            final local =
                GazeMenu.buttonLocalCenter(i, geo.worldMenuW, geo.worldMenuH);
            final projected =
                projectPlanePoint(cyclopeanMenuMatrix, local.dx, local.dy);
            if (projected == null) continue;
            final d = projected.distance;
            if (d <= bestDist) {
              bestDist = d;
              bestMenuIdx = i;
            }
          }
          if (bestMenuIdx >= 0) {
            hitId = 'menu:$bestMenuIdx';
            hitLabel = GazeMenu.targets[bestMenuIdx].label;
            hitRepeatable =
                _isRepeatableMenuAction(GazeMenu.targets[bestMenuIdx].action);
          }
        }
      }
    }

    if (_lockedId == 'seekbar') {
      if (hitId != 'seekbar' ||
          hitSeekFraction == null ||
          _lockedSeekFraction == null ||
          (hitSeekFraction - _lockedSeekFraction!).abs() > 0.055) {
        _lockedId = null;
        _lockedSeekFraction = null;
      }
    } else if (hitId != _lockedId) {
      _lockedId = null;
    }

    final String? focusedNow = (hitId == _lockedId) ? null : hitId;

    if (focusedNow != _focusedId) {
      _focusedId = focusedNow;
      _focusedLabel = focusedNow != null ? hitLabel : null;
      _focusedRepeatable = focusedNow != null && hitRepeatable;
      _focusedDwellMs = hitDwellMs;
      _seekFraction = focusedNow == 'seekbar' ? hitSeekFraction : null;
      _seekAnchorFraction = focusedNow == 'seekbar' ? hitSeekFraction : null;
      _focusStart = focusedNow != null ? DateTime.now() : null;
      _progress = 0.0;
    } else if (focusedNow == 'seekbar' && hitSeekFraction != null) {
      _seekFraction = hitSeekFraction;
      _focusedLabel = hitLabel;
      if (_seekAnchorFraction == null ||
          (hitSeekFraction - _seekAnchorFraction!).abs() > 0.045) {
        _seekAnchorFraction = hitSeekFraction;
        _focusStart = DateTime.now();
        _progress = 0.0;
      }
    }

    if (_focusedId != null && _focusStart != null) {
      final elapsed = DateTime.now().difference(_focusStart!).inMilliseconds;
      _progress = (elapsed / _focusedDwellMs).clamp(0.0, 1.0);
      if (_progress >= 1.0) {
        final triggeredId = _focusedId!;
        if (triggeredId == 'seekbar') {
          final seekFrac = _seekFraction ?? _seekAnchorFraction ?? 0.0;
          _lockedId = 'seekbar';
          _lockedSeekFraction = _seekAnchorFraction ?? seekFrac;
          _focusedId = null;
          _focusedLabel = null;
          _focusedRepeatable = false;
          _seekFraction = null;
          _seekAnchorFraction = null;
          _focusStart = null;
          _progress = 0.0;
          _fireSeekFraction(seekFrac);
        } else {
          final repeatable = _focusedRepeatable;
          if (repeatable) {
            _focusStart = DateTime.now();
            _progress = 0.0;
          } else {
            _lockedId = triggeredId;
            _focusedId = null;
            _focusedLabel = null;
            _focusedRepeatable = false;
            _focusStart = null;
            _progress = 0.0;
          }
          _fireTargetId(triggeredId);
        }
      }
    }

    final nextState = _buildFocusState();
    if (_gazeState.value != nextState) {
      _gazeState.value = nextState;
    }
  }

  VrGazeFocusState _buildFocusState() {
    final id = _focusedId;
    if (id == null) return const VrGazeFocusState();
    if (id == 'seekbar') {
      return VrGazeFocusState(
        seekFraction: _seekFraction,
        hintLabel: _focusedLabel,
        progress: _progress,
      );
    }
    if (id.startsWith('menu:')) {
      final idx = int.tryParse(id.substring(5)) ?? -1;
      return VrGazeFocusState(
        menuIndex: idx,
        hintLabel: _focusedLabel,
        progress: _progress,
      );
    }
    if (id.startsWith('browser:')) {
      return VrGazeFocusState(
        browserTargetId: id.substring(8),
        hintLabel: _focusedLabel,
        progress: _progress,
      );
    }
    if (id.startsWith('confirm_delete:')) {
      return VrGazeFocusState(
        deleteConfirmTargetId: id.substring(15),
        hintLabel: _focusedLabel,
        progress: _progress,
      );
    }
    return const VrGazeFocusState();
  }

  void _onTapScreen() {
    if (_focusedId == 'seekbar') {
      final seekFrac = _seekFraction ?? _seekAnchorFraction ?? 0.0;
      _lockedId = 'seekbar';
      _lockedSeekFraction = seekFrac;
      _focusedId = null;
      _focusedLabel = null;
      _seekFraction = null;
      _seekAnchorFraction = null;
      _focusStart = null;
      _progress = 0.0;
      _gazeState.value = _buildFocusState();
      _fireSeekFraction(seekFrac);
      return;
    }
    if (_focusedId != null) {
      final triggered = _focusedId!;
      if (!_focusedRepeatable) {
        _lockedId = triggered;
        _focusedId = null;
        _focusedLabel = null;
        _focusStart = null;
        _progress = 0.0;
      } else {
        _focusStart = DateTime.now();
        _progress = 0.0;
      }
      _gazeState.value = _buildFocusState();
      _fireTargetId(triggered);
    } else {
      _recenterNow();
    }
  }

  void _fireSeekFraction(double fraction) {
    final durMs = widget.cubit.state.status.duration.inMilliseconds;
    if (durMs <= 0) return;
    final target =
        Duration(milliseconds: (durMs * fraction.clamp(0.0, 1.0)).round());
    widget.cubit.seek(target);
  }

  Future<void> _handleDeleteConfirmed() async {
    final deleted = await widget.cubit.confirmDeleteCurrentVideo();
    if (deleted && mounted) {
      await widget.browserCubit.refresh();
    }
  }

  void _fireTargetId(String id) {
    if (id.startsWith('menu:')) {
      final idx = int.tryParse(id.substring(5));
      if (idx != null && idx >= 0 && idx < GazeMenu.targets.length) {
        _fireMenuAction(GazeMenu.targets[idx].action);
      }
      return;
    }
    if (id.startsWith('browser:')) {
      _fireBrowserAction(id.substring(8));
      return;
    }
    if (id.startsWith('confirm_delete:')) {
      final actionId = id.substring(15);
      if (actionId == 'cancel') {
        widget.cubit.cancelDeleteCurrentVideo();
      } else if (actionId == 'confirm') {
        unawaited(_handleDeleteConfirmed());
      }
    }
  }

  void _fireBrowserAction(String targetId) {
    final browser = widget.browserCubit;
    switch (targetId) {
      case 'nav_back':
        browser.navigateUp();
      case 'nav_refresh':
        browser.refresh();
      case 'nav_close':
        if (widget.cubit.state.filePath != null) {
          widget.cubit.closeVrBrowser();
        } else {
          _exitVrMode();
        }
      case 'page_prev':
        browser.prevPage();
      case 'page_next':
        browser.nextPage();
      default:
        if (targetId.startsWith('item_')) {
          final idx = int.tryParse(targetId.substring(5));
          final items = browser.state.pageItems;
          if (idx == null || idx < 0 || idx >= items.length) return;
          final item = items[idx];
          switch (item.type) {
            case VrBrowserItemType.requestPermission:
              browser.requestAccess();
            case VrBrowserItemType.recentRoot:
              browser.openRecent();
            case VrBrowserItemType.deviceFolder:
              if (item.folder != null) browser.openDeviceFolder(item.folder!);
            case VrBrowserItemType.safFolder:
              if (item.folder != null) browser.openSafFolder(item.folder!);
            case VrBrowserItemType.video:
              if (item.video != null) {
                widget.cubit.openFromLibrary(
                  item.video!,
                  playlist: browser.state.currentVideos,
                  folderTitle: browser.state.currentTitle,
                );
              }
          }
        }
    }
  }

  void _fireMenuAction(GazeAction action) {
    final cubit = widget.cubit;
    final vol = cubit.state.status.volume;
    switch (action) {
      case GazeAction.prevVideo:
        cubit.playPrevious();
      case GazeAction.seekBackward:
        cubit.seekBy(const Duration(seconds: -AppConstants.seekStepSeconds));
      case GazeAction.playPause:
        cubit.togglePlay();
      case GazeAction.seekForward:
        cubit.seekBy(const Duration(seconds: AppConstants.seekStepSeconds));
      case GazeAction.nextVideo:
        cubit.playNext();
      case GazeAction.toggleBrowser:
        cubit.toggleVrBrowser();
      case GazeAction.volumeUp:
        cubit.setVolume((vol + AppConstants.volumeStep).clamp(0.0, 1.0));
      case GazeAction.volumeDown:
        cubit.setVolume((vol - AppConstants.volumeStep).clamp(0.0, 1.0));
      case GazeAction.zoomIn:
        _zoom.value = (_zoom.value + AppConstants.vrZoomStep)
            .clamp(AppConstants.vrMinZoom, AppConstants.vrMaxZoom);
      case GazeAction.zoomOut:
        _zoom.value = (_zoom.value - AppConstants.vrZoomStep)
            .clamp(AppConstants.vrMinZoom, AppConstants.vrMaxZoom);
      case GazeAction.recenter:
        _startRecenterCountdown();
      case GazeAction.exit:
        _exitVrMode();
      case GazeAction.deleteVideo:
        cubit.requestDeleteCurrentVideo();
    }
  }

  @override
  void dispose() {
    _timer.cancel();
    _recenterTimer?.cancel();
    _zoom.dispose();
    _gazeState.dispose();
    _recenterSecondsLeft.dispose();
    super.dispose();
  }

  Widget _buildEye(
    VrOpticsGeometry geo,
    PlayerState playerState,
    double aspectRatio,
    bool isLeft,
    VrViewerProfile profile,
  ) {
    final size = geo.viewportSize;
    final eyeW = size.width / 2;
    final eyeH = size.height;
    final lensOffsetX = isLeft ? geo.lensOffsetX : -geo.lensOffsetX;
    final lensOffsetY = geo.lensOffsetY;
    final convergenceShift =
        isLeft ? geo.convergenceShift : -geo.convergenceShift;
    final isBrowserOpen =
        playerState.vrBrowserOpen || playerState.filePath == null;
    final hasVideo = playerState.filePath != null;
    final showBrowser = isBrowserOpen && !playerState.deleteConfirmOpen;
    final showDeleteConfirm = playerState.deleteConfirmOpen;

    final videoChild = hasVideo
        ? RepaintBoundary(
            child: SizedBox(
              width: geo.worldVideoW,
              height: geo.worldVideoH,
              child: VideoSurface(
                widget.repository.textureId,
                aspectRatio: aspectRatio,
              ),
            ),
          )
        : const SizedBox.shrink();

    final browserChild = showBrowser
        ? RepaintBoundary(
            child: VrBrowserPanel(
              browserCubit: widget.browserCubit,
              gazeListenable: _gazeState,
              playingUri: playerState.currentUri,
              hasVideo: hasVideo,
              width: geo.worldBrowserW,
              height: geo.worldBrowserH,
            ),
          )
        : const SizedBox.shrink();

    final deleteConfirmChild = showDeleteConfirm
        ? RepaintBoundary(
            child: VrDeleteConfirmPanel(
              videoTitle: playerState.currentTitle ?? 'Текущее видео',
              gazeListenable: _gazeState,
              width: _confirmWidth(geo),
              height: _confirmHeight(geo),
            ),
          )
        : const SizedBox.shrink();

    final menuChild = RepaintBoundary(
      child: GazeMenu(
        cubit: widget.cubit,
        gazeListenable: _gazeState,
        width: geo.worldMenuW,
        height: geo.worldMenuH,
      ),
    );

    return Positioned(
      left: isLeft ? 0 : eyeW,
      top: 0,
      width: eyeW,
      height: eyeH,
      child: ClipRect(
        child: Stack(
          children: [
            Transform.translate(
              offset: Offset(lensOffsetX, lensOffsetY),
              child: Stack(
                children: [
                  // 1. Virtual cinema screen (kept mounted even while browsing).
                  if (hasVideo)
                    Center(
                      child: OverflowBox(
                        minWidth: 0,
                        maxWidth: double.infinity,
                        minHeight: 0,
                        maxHeight: double.infinity,
                        child: ValueListenableBuilder2<Offset, double>(
                          firstListenable: widget.gyro.look,
                          secondListenable: _zoom,
                          child: videoChild,
                          builder: (context, look, zoom, child) {
                            return Transform(
                              alignment: Alignment.center,
                              transform: worldPlaneTransform(
                                yaw: look.dx,
                                pitch: look.dy,
                                yOffset: geo.worldVideoY,
                                planeScale: zoom,
                                ipdShift: convergenceShift,
                              ),
                              child: child,
                            );
                          },
                        ),
                      ),
                    ),
                  // 2. Main VR file/folder browser panel.
                  if (showBrowser)
                    Center(
                      child: OverflowBox(
                        minWidth: 0,
                        maxWidth: double.infinity,
                        minHeight: 0,
                        maxHeight: double.infinity,
                        child: ValueListenableBuilder2<Offset, double>(
                          firstListenable: widget.gyro.look,
                          secondListenable: _zoom,
                          child: browserChild,
                          builder: (context, look, zoom, child) {
                            return Transform(
                              alignment: Alignment.center,
                              transform: worldPlaneTransform(
                                yaw: look.dx,
                                pitch: look.dy,
                                yOffset: geo.worldVideoY,
                                planeScale: zoom,
                                ipdShift: convergenceShift,
                              ),
                              child: child,
                            );
                          },
                        ),
                      ),
                    ),
                  // 2b. Stereo delete confirmation panel.
                  if (showDeleteConfirm)
                    Center(
                      child: OverflowBox(
                        minWidth: 0,
                        maxWidth: double.infinity,
                        minHeight: 0,
                        maxHeight: double.infinity,
                        child: ValueListenableBuilder2<Offset, double>(
                          firstListenable: widget.gyro.look,
                          secondListenable: _zoom,
                          child: deleteConfirmChild,
                          builder: (context, look, zoom, child) {
                            return Transform(
                              alignment: Alignment.center,
                              transform: worldPlaneTransform(
                                yaw: look.dx,
                                pitch: look.dy,
                                yOffset: geo.worldVideoY,
                                planeScale: zoom,
                                ipdShift: convergenceShift,
                              ),
                              child: child,
                            );
                          },
                        ),
                      ),
                    ),
                  // 3. Virtual gaze console anchored below video or browser.
                  Center(
                    child: OverflowBox(
                      minWidth: 0,
                      maxWidth: double.infinity,
                      minHeight: 0,
                      maxHeight: double.infinity,
                      child: ValueListenableBuilder2<Offset, double>(
                        firstListenable: widget.gyro.look,
                        secondListenable: _zoom,
                        child: menuChild,
                        builder: (context, look, zoom, child) {
                          return Transform(
                            alignment: Alignment.center,
                            transform: worldPlaneTransform(
                              yaw: look.dx,
                              pitch: look.dy,
                              yOffset: geo.menuWorldY(
                                zoom,
                                isBrowserOpen: isBrowserOpen,
                              ),
                            ),
                            child: child,
                          );
                        },
                      ),
                    ),
                  ),
                  // 4. Center gaze reticle (always visible while browsing).
                  Center(
                    child: ValueListenableBuilder2<Offset, double>(
                      firstListenable: widget.gyro.look,
                      secondListenable: _zoom,
                      builder: (context, look, zoom, _) {
                        final onVideo = !isBrowserOpen &&
                            !showDeleteConfirm &&
                            _isReticleOnVideo(geo, look, zoom);
                        return ValueListenableBuilder<VrGazeFocusState>(
                          valueListenable: _gazeState,
                          builder: (context, gaze, _) {
                            final visible = isBrowserOpen ||
                                showDeleteConfirm ||
                                !onVideo ||
                                gaze.hasFocus;
                            return AnimatedOpacity(
                              opacity: visible ? 1.0 : 0.0,
                              duration: const Duration(milliseconds: 120),
                              child: _Reticle(active: gaze.hasFocus),
                            );
                          },
                        );
                      },
                    ),
                  ),
                  // 5. Delayed recenter countdown so the user can aim their head.
                  Center(
                    child: ValueListenableBuilder<int?>(
                      valueListenable: _recenterSecondsLeft,
                      builder: (context, secondsLeft, _) {
                        if (secondsLeft == null) return const SizedBox.shrink();
                        return IgnorePointer(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withOpacity(0.82),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: Colors.amberAccent,
                                width: 1.5,
                              ),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Colors.amberAccent,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Центровка: $secondsLeft',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  // 6. Honest opening/buffering/error indicator per eye.
                  PlayerLoadingOverlay(
                    cubit: widget.cubit,
                    compact: true,
                  ),
                ],
              ),
            ),
            if (profile.showVignette)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _LensVignettePainter(
                      center: Offset(
                        eyeW / 2 + lensOffsetX,
                        eyeH / 2 + lensOffsetY,
                      ),
                      radius: geo.apertureRadiusDp,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final calCubit = sl<VrCalibrationCubit>();
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: _onTapScreen,
      onLongPress: _exitVrMode,
      child: ColoredBox(
        color: Colors.black,
        child: BlocBuilder<VrCalibrationCubit, VrCalibrationState>(
          bloc: calCubit,
          builder: (context, calState) {
            final profile = calState.activeProfile;
            final metrics = calState.screenMetrics.resolveForContext(size, dpr);
            return BlocBuilder<PlayerCubit, PlayerState>(
              bloc: widget.cubit,
              builder: (context, playerState) {
                final w = playerState.status.width;
                final h = playerState.status.height;
                final aspectRatio =
                    (w != null && h != null && w > 0 && h > 0) ? w / h : 16 / 9;

                final geo = VrOpticsGeometry.compute(
                  size,
                  aspectRatio,
                  profile,
                  metrics,
                );
                _geometry = geo;
                return Stack(
                  children: [
                    _buildEye(geo, playerState, aspectRatio, true, profile),
                    _buildEye(geo, playerState, aspectRatio, false, profile),
                    if (profile.showCenterDivider)
                      Positioned(
                        left: size.width / 2 - 1,
                        top: 0,
                        width: 2,
                        height: size.height,
                        child: const ColoredBox(color: Colors.white24),
                      ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _Reticle extends StatelessWidget {
  final bool active;

  const _Reticle({required this.active});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: SizedBox(
        width: 24,
        height: 24,
        child: CustomPaint(
          painter: _ReticlePainter(active: active),
        ),
      ),
    );
  }
}

class _ReticlePainter extends CustomPainter {
  final bool active;

  _ReticlePainter({required this.active});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = active ? Colors.amberAccent : Colors.white70
      ..style = PaintingStyle.stroke
      ..strokeWidth = active ? 2.5 : 1.8;
    final c = size.center(Offset.zero);
    canvas.drawCircle(c, active ? 9 : 7, paint);
    canvas.drawLine(Offset(c.dx - 11, c.dy), Offset(c.dx + 11, c.dy), paint);
    canvas.drawLine(Offset(c.dx, c.dy - 11), Offset(c.dx, c.dy + 11), paint);
  }

  @override
  bool shouldRepaint(covariant _ReticlePainter oldDelegate) =>
      oldDelegate.active != active;
}

class _LensVignettePainter extends CustomPainter {
  final Offset center;
  final double radius;

  const _LensVignettePainter({required this.center, required this.radius});

  @override
  void paint(Canvas canvas, Size size) {
    final outerRadius = math.max(size.width, size.height);
    final innerStop = (radius * 0.86 / outerRadius).clamp(0.1, 0.95);
    final edgeStop = (radius * 1.05 / outerRadius).clamp(innerStop + 0.02, 1.0);
    final paint = Paint()
      ..shader = RadialGradient(
        colors: const [
          Colors.transparent,
          Colors.transparent,
          Colors.black87,
          Colors.black,
        ],
        stops: [0.0, innerStop, edgeStop, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: outerRadius));
    canvas.drawRect(Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(covariant _LensVignettePainter oldDelegate) =>
      oldDelegate.center != center || oldDelegate.radius != radius;
}