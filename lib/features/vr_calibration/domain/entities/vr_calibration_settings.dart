import 'dart:math' as math;
import 'dart:ui';

import '../../../../core/constants/app_constants.dart';
import 'vr_viewer_profile.dart';

/// Physical screen dimensions and effective DPI (either from Android
/// DisplayMetrics or user ruler/card calibration).
class ScreenMetrics {
  final int widthPx;
  final int heightPx;
  final double xdpi;
  final double ydpi;
  final double devicePixelRatio;
  final double? calibratedPpi;

  const ScreenMetrics({
    this.widthPx = 1920,
    this.heightPx = 1080,
    this.xdpi = 400.0,
    this.ydpi = 400.0,
    this.devicePixelRatio = 2.5,
    this.calibratedPpi,
  });

  double get hardwarePpi {
    final validX = xdpi >= 80.0 && xdpi <= 1200.0;
    final validY = ydpi >= 80.0 && ydpi <= 1200.0;
    if (validX && validY) return (xdpi + ydpi) * 0.5;
    if (validX) return xdpi;
    if (validY) return ydpi;
    return (devicePixelRatio > 0 ? devicePixelRatio : 2.5) * 160.0;
  }

  double get effectivePpi =>
      (calibratedPpi != null && calibratedPpi! >= 80.0)
          ? calibratedPpi!
          : hardwarePpi;

  double get diagonalPx =>
      math.sqrt(widthPx.toDouble() * widthPx + heightPx.toDouble() * heightPx);

  double get screenSizeInches =>
      effectivePpi > 0 ? diagonalPx / effectivePpi : 6.0;

  double get pxPerMm => effectivePpi / 25.4;

  double get dpPerMm =>
      devicePixelRatio > 0 ? pxPerMm / devicePixelRatio : pxPerMm / 2.5;

  ScreenMetrics resolveForContext(Size logicalSize, double dpr) {
    final effectiveDpr =
        dpr > 0 ? dpr : (devicePixelRatio > 0 ? devicePixelRatio : 2.5);
    final wPx =
        widthPx > 0 ? widthPx : (logicalSize.width * effectiveDpr).round();
    final hPx =
        heightPx > 0 ? heightPx : (logicalSize.height * effectiveDpr).round();
    return ScreenMetrics(
      widthPx: wPx,
      heightPx: hPx,
      xdpi: xdpi,
      ydpi: ydpi,
      devicePixelRatio: effectiveDpr,
      calibratedPpi: calibratedPpi,
    );
  }

  ScreenMetrics copyWith({
    int? widthPx,
    int? heightPx,
    double? xdpi,
    double? ydpi,
    double? devicePixelRatio,
    double? calibratedPpi,
    bool clearCalibratedPpi = false,
  }) {
    return ScreenMetrics(
      widthPx: widthPx ?? this.widthPx,
      heightPx: heightPx ?? this.heightPx,
      xdpi: xdpi ?? this.xdpi,
      ydpi: ydpi ?? this.ydpi,
      devicePixelRatio: devicePixelRatio ?? this.devicePixelRatio,
      calibratedPpi:
          clearCalibratedPpi ? null : (calibratedPpi ?? this.calibratedPpi),
    );
  }

  Map<String, dynamic> toJson() => {
        'calibratedPpi': calibratedPpi,
      };
}

class VrCalibrationState {
  final VrViewerProfile activeProfile;
  final VrViewerProfile customDraftProfile;
  final List<VrViewerProfile> savedCustomProfiles;
  final List<VrViewerProfile> importedQrProfiles;
  final ScreenMetrics screenMetrics;
  final bool loaded;

  const VrCalibrationState({
    required this.activeProfile,
    required this.customDraftProfile,
    this.savedCustomProfiles = const [],
    this.importedQrProfiles = const [],
    this.screenMetrics = const ScreenMetrics(),
    this.loaded = false,
  });

  VrCalibrationState copyWith({
    VrViewerProfile? activeProfile,
    VrViewerProfile? customDraftProfile,
    List<VrViewerProfile>? savedCustomProfiles,
    List<VrViewerProfile>? importedQrProfiles,
    ScreenMetrics? screenMetrics,
    bool? loaded,
  }) {
    return VrCalibrationState(
      activeProfile: activeProfile ?? this.activeProfile,
      customDraftProfile: customDraftProfile ?? this.customDraftProfile,
      savedCustomProfiles: savedCustomProfiles ?? this.savedCustomProfiles,
      importedQrProfiles: importedQrProfiles ?? this.importedQrProfiles,
      screenMetrics: screenMetrics ?? this.screenMetrics,
      loaded: loaded ?? this.loaded,
    );
  }
}

/// Shared VR split-screen geometry derived from physical screen metrics and
/// the calibrated headset profile.
class VrOpticsGeometry {
  final Size viewportSize;
  final double dpPerMm;
  final double lensOffsetX;
  final double lensOffsetY;
  final double convergenceShift;
  final double apertureRadiusDp;
  final double worldVideoW;
  final double worldVideoH;
  final double worldBrowserW;
  final double worldBrowserH;
  final double worldVideoY;
  final double worldMenuW;
  final double worldMenuH;
  final double worldGap;

  const VrOpticsGeometry({
    required this.viewportSize,
    required this.dpPerMm,
    required this.lensOffsetX,
    required this.lensOffsetY,
    required this.convergenceShift,
    required this.apertureRadiusDp,
    required this.worldVideoW,
    required this.worldVideoH,
    required this.worldBrowserW,
    required this.worldBrowserH,
    required this.worldVideoY,
    required this.worldMenuW,
    required this.worldMenuH,
    required this.worldGap,
  });

  /// Keeps the gaze console anchored right below the zoomed video or browser.
  double menuWorldY(double zoom, {bool isBrowserOpen = false}) {
    final stageH = isBrowserOpen ? worldBrowserH : worldVideoH;
    return worldVideoY + (stageH * zoom) / 2 + worldGap + worldMenuH / 2;
  }

  factory VrOpticsGeometry.compute(
    Size size,
    double aspectRatio,
    VrViewerProfile profile,
    ScreenMetrics metrics,
  ) {
    final eyeW = size.width / 2;
    final eyeH = size.height;
    final ar = aspectRatio > 0 ? aspectRatio : 16 / 9;
    final dpPerMm = metrics.dpPerMm.clamp(1.0, 25.0);

    // Physical lens optical center shift relative to half-screen center.
    final targetLensSepDp =
        (profile.lensSeparationMm * dpPerMm).clamp(eyeW * 0.45, size.width * 0.90);
    final rawOffsetX = (eyeW - targetLensSepDp) * 0.5;
    final lensOffsetX = rawOffsetX.clamp(-eyeW * 0.25, eyeW * 0.25);

    double rawOffsetY = 0.0;
    if (profile.verticalAlignment == VrVerticalAlignment.bottom) {
      rawOffsetY = eyeH * 0.5 - profile.verticalCenterMm * dpPerMm;
    } else if (profile.verticalAlignment == VrVerticalAlignment.top) {
      rawOffsetY = -(eyeH * 0.5 - profile.verticalCenterMm * dpPerMm);
    }
    final lensOffsetY = rawOffsetY.clamp(-eyeH * 0.28, eyeH * 0.28);

    double convergenceShift = 0.0;
    if (profile.eyeSeparationMm != null && profile.eyeSeparationMm! > 0) {
      convergenceShift =
          (profile.eyeSeparationMm! * 0.025 * dpPerMm).clamp(0.0, 14.0);
    }

    // Half-FOV tangent scaled by screen-to-lens distance (Cardboard geometry).
    final lensRadiusMm =
        profile.screenToLensMm * math.tan((profile.fovDeg * math.pi) / 360.0);
    final lensRadiusDp = lensRadiusMm * dpPerMm;

    double maxClearHalfW =
        math.max(eyeW * 0.25, eyeW * 0.5 - lensOffsetX.abs() - 6.0);
    double maxClearHalfH =
        math.max(eyeH * 0.25, eyeH * 0.5 - lensOffsetY.abs() - 6.0);
    if (profile.viewWidthMaxMm > profile.lensSeparationMm) {
      final maxEyeHalfW =
          0.5 * (profile.viewWidthMaxMm - profile.lensSeparationMm) * dpPerMm;
      if (maxEyeHalfW > eyeW * 0.20) {
        maxClearHalfW = math.min(maxClearHalfW, maxEyeHalfW);
      }
    }
    if (profile.viewHeightMaxMm > 10.0) {
      final maxEyeHalfH = 0.5 * profile.viewHeightMaxMm * dpPerMm;
      if (maxEyeHalfH > eyeH * 0.20) {
        maxClearHalfH = math.min(maxClearHalfH, maxEyeHalfH);
      }
    }
    final apertureRadiusDp =
        math.min(lensRadiusDp, math.min(maxClearHalfW, maxClearHalfH * 1.15));

    final barrelScale = 1.0 / (1.0 + 0.10 * profile.innerDistortion.clamp(0.0, 1.0));
    final maxScreenW =
        math.min(maxClearHalfW * 1.88, apertureRadiusDp * 1.72) * barrelScale;
    final maxScreenH = math.min(eyeH * 0.50, apertureRadiusDp * 1.05);

    double screenVideoW = maxScreenW;
    double screenVideoH = screenVideoW / ar;
    if (screenVideoH > maxScreenH) {
      screenVideoH = maxScreenH;
      screenVideoW = screenVideoH * ar;
    }

    double screenBrowserW = maxScreenW;
    double screenBrowserH = screenBrowserW / (16 / 10);
    final maxBrowserH = maxScreenH * 1.05;
    if (screenBrowserH > maxBrowserH) {
      screenBrowserH = maxBrowserH;
      screenBrowserW = screenBrowserH * (16 / 10);
    }

    const depth = AppConstants.panoramaDepth;
    const persp = AppConstants.perspective;
    const w0 = 1.0 + depth * persp;

    final screenVideoY = -math.min(eyeH * 0.12, maxClearHalfH * 0.22);
    final screenMenuW = math.min(maxClearHalfW * 1.90, 340.0).clamp(160.0, 360.0);
    final screenMenuH = (eyeH * 0.28).clamp(84.0, 114.0);
    final screenGap = (eyeH * 0.03).clamp(8.0, 14.0);

    return VrOpticsGeometry(
      viewportSize: size,
      dpPerMm: dpPerMm,
      lensOffsetX: lensOffsetX,
      lensOffsetY: lensOffsetY,
      convergenceShift: convergenceShift,
      apertureRadiusDp: apertureRadiusDp,
      worldVideoW: screenVideoW * w0,
      worldVideoH: screenVideoH * w0,
      worldBrowserW: screenBrowserW * w0,
      worldBrowserH: screenBrowserH * w0,
      worldVideoY: screenVideoY * w0,
      worldMenuW: screenMenuW * w0,
      worldMenuH: screenMenuH * w0,
      worldGap: screenGap * w0,
    );
  }
}