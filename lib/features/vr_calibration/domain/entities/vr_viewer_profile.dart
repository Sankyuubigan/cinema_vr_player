import 'vr_calibration_settings.dart';

enum VrVerticalAlignment { bottom, center, top }

enum VrButtonType { none, magnet, touch, indirectTouch }

enum VrViewerCategory { builtin, custom, savedCustom, importedQr }

enum VrCalibrationParam {
  screenSize,
  lensSeparation,
  eyeSeparation,
  verticalCenter,
  screenToLens,
  innerDistortion,
  outerDistortion,
  chromaticAberration,
  fieldOfView,
}

/// Calibration profile for a VR headset/viewer.
class VrViewerProfile {
  final String id;
  final String name;
  final String vendor;
  final String iconKey;
  final VrViewerCategory category;
  final bool isApproximatePreset;

  /// Distance between left & right lens optical centers in mm.
  final double lensSeparationMm;

  /// Optional user eye IPD convergence offset in mm (`null` = infinity / off).
  final double? eyeSeparationMm;

  /// Vertical tray alignment and distance from tray edge to lens axis in mm.
  final VrVerticalAlignment verticalAlignment;
  final double verticalCenterMm;

  /// Physical distance from phone screen to lenses in mm.
  final double screenToLensMm;

  /// Radial barrel/pincushion distortion coefficients (k1 inner, k2 outer, k3 edge).
  final double innerDistortion;
  final double outerDistortion;
  final double edgeDistortion;

  /// Chromatic aberration radial scale multipliers (1.0 = no offset).
  final double chromaBlue;
  final double chromaRed;

  /// Per-eye horizontal field of view in degrees.
  final double fovDeg;

  /// Physical housing viewport limits (`VIEWER_VIEW_WIDTH_MAX` / `HEIGHT_MAX`
  /// in mm; `0.0` = uncapped).
  final double viewWidthMaxMm;
  final double viewHeightMaxMm;

  final bool hasMagnet;
  final VrButtonType primaryButton;
  final bool showCenterDivider;
  final bool showVignette;

  const VrViewerProfile({
    required this.id,
    required this.name,
    required this.vendor,
    this.iconKey = 'other-vr',
    this.category = VrViewerCategory.custom,
    this.isApproximatePreset = false,
    this.lensSeparationMm = 63.0,
    this.eyeSeparationMm,
    this.verticalAlignment = VrVerticalAlignment.center,
    this.verticalCenterMm = 35.0,
    this.screenToLensMm = 42.0,
    this.innerDistortion = 0.34,
    this.outerDistortion = 0.55,
    this.edgeDistortion = 0.0,
    this.chromaBlue = 1.01,
    this.chromaRed = 0.995,
    this.fovDeg = 95.0,
    this.viewWidthMaxMm = 0.0,
    this.viewHeightMaxMm = 0.0,
    this.hasMagnet = false,
    this.primaryButton = VrButtonType.touch,
    this.showCenterDivider = true,
    this.showVignette = true,
  });

  VrViewerProfile copyWith({
    String? id,
    String? name,
    String? vendor,
    String? iconKey,
    VrViewerCategory? category,
    bool? isApproximatePreset,
    double? lensSeparationMm,
    double? eyeSeparationMm,
    bool clearEyeSeparation = false,
    VrVerticalAlignment? verticalAlignment,
    double? verticalCenterMm,
    double? screenToLensMm,
    double? innerDistortion,
    double? outerDistortion,
    double? edgeDistortion,
    double? chromaBlue,
    double? chromaRed,
    double? fovDeg,
    double? viewWidthMaxMm,
    double? viewHeightMaxMm,
    bool? hasMagnet,
    VrButtonType? primaryButton,
    bool? showCenterDivider,
    bool? showVignette,
  }) {
    return VrViewerProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      vendor: vendor ?? this.vendor,
      iconKey: iconKey ?? this.iconKey,
      category: category ?? this.category,
      isApproximatePreset: isApproximatePreset ?? this.isApproximatePreset,
      lensSeparationMm: lensSeparationMm ?? this.lensSeparationMm,
      eyeSeparationMm: clearEyeSeparation
          ? null
          : (eyeSeparationMm ?? this.eyeSeparationMm),
      verticalAlignment: verticalAlignment ?? this.verticalAlignment,
      verticalCenterMm: verticalCenterMm ?? this.verticalCenterMm,
      screenToLensMm: screenToLensMm ?? this.screenToLensMm,
      innerDistortion: innerDistortion ?? this.innerDistortion,
      outerDistortion: outerDistortion ?? this.outerDistortion,
      edgeDistortion: edgeDistortion ?? this.edgeDistortion,
      chromaBlue: chromaBlue ?? this.chromaBlue,
      chromaRed: chromaRed ?? this.chromaRed,
      fovDeg: fovDeg ?? this.fovDeg,
      viewWidthMaxMm: viewWidthMaxMm ?? this.viewWidthMaxMm,
      viewHeightMaxMm: viewHeightMaxMm ?? this.viewHeightMaxMm,
      hasMagnet: hasMagnet ?? this.hasMagnet,
      primaryButton: primaryButton ?? this.primaryButton,
      showCenterDivider: showCenterDivider ?? this.showCenterDivider,
      showVignette: showVignette ?? this.showVignette,
    );
  }

  String formattedValue(VrCalibrationParam param, ScreenMetrics metrics) {
    switch (param) {
      case VrCalibrationParam.screenSize:
        return '${metrics.screenSizeInches.toStringAsFixed(2)}"';
      case VrCalibrationParam.lensSeparation:
        return '${lensSeparationMm.toStringAsFixed(1)} мм';
      case VrCalibrationParam.eyeSeparation:
        if (eyeSeparationMm == null || eyeSeparationMm! <= 0) {
          return '--- мм';
        }
        return '${eyeSeparationMm!.toStringAsFixed(1)} мм';
      case VrCalibrationParam.verticalCenter:
        if (verticalAlignment == VrVerticalAlignment.center) {
          return '--- мм';
        }
        return '${verticalCenterMm.toStringAsFixed(1)} мм';
      case VrCalibrationParam.screenToLens:
        return '${screenToLensMm.toStringAsFixed(1)} мм';
      case VrCalibrationParam.innerDistortion:
        return innerDistortion.toStringAsFixed(2);
      case VrCalibrationParam.outerDistortion:
        return outerDistortion.toStringAsFixed(2);
      case VrCalibrationParam.chromaticAberration:
        final pct = (chromaBlue - 1.0) * 100.0;
        return '${pct.toStringAsFixed(1)} %';
      case VrCalibrationParam.fieldOfView:
        return '${fovDeg.round()}°';
    }
  }

  static String paramTitle(VrCalibrationParam param) => switch (param) {
        VrCalibrationParam.screenSize => 'Размер экрана',
        VrCalibrationParam.lensSeparation => 'Межлинзовое расст.',
        VrCalibrationParam.eyeSeparation => 'Схождение глаз (IPD)',
        VrCalibrationParam.verticalCenter => 'Вертикальный центр',
        VrCalibrationParam.screenToLens => 'Экран – линзы',
        VrCalibrationParam.innerDistortion => 'Внутр. дисторсия',
        VrCalibrationParam.outerDistortion => 'Внешн. дисторсия',
        VrCalibrationParam.chromaticAberration => 'Хром. аберрация',
        VrCalibrationParam.fieldOfView => 'Угол обзора (FOV)',
      };

  static String paramHint(VrCalibrationParam param) => switch (param) {
        VrCalibrationParam.screenSize =>
          'Физическая диагональ/DPI дисплея — задаёт масштаб всех миллиметров',
        VrCalibrationParam.lensSeparation =>
          'Сведите кольца левого и правого глаза в один чёткий круг (убирает двоение)',
        VrCalibrationParam.eyeSeparation =>
          'Стерео-схождение экрана (выключено = фокус в бесконечность)',
        VrCalibrationParam.verticalCenter =>
          'Сместите линию по высоте к центру ваших линз в шлеме',
        VrCalibrationParam.screenToLens =>
          'Подгоните масштаб градусных колец под расстояние от экрана до линз',
        VrCalibrationParam.innerDistortion =>
          'Выровняйте внутренние линии сетки через линзы шлема',
        VrCalibrationParam.outerDistortion =>
          'Выровняйте внешние края сетки через линзы шлема',
        VrCalibrationParam.chromaticAberration =>
          'Уберите цветную окантовку по краям белых квадратов',
        VrCalibrationParam.fieldOfView =>
          'Совместите яркое кольцо с краем видимой области через линзы',
      };

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'vendor': vendor,
        'iconKey': iconKey,
        'category': category.name,
        'isApproximatePreset': isApproximatePreset,
        'lensSeparationMm': lensSeparationMm,
        'eyeSeparationMm': eyeSeparationMm,
        'verticalAlignment': verticalAlignment.name,
        'verticalCenterMm': verticalCenterMm,
        'screenToLensMm': screenToLensMm,
        'innerDistortion': innerDistortion,
        'outerDistortion': outerDistortion,
        'edgeDistortion': edgeDistortion,
        'chromaBlue': chromaBlue,
        'chromaRed': chromaRed,
        'fovDeg': fovDeg,
        'viewWidthMaxMm': viewWidthMaxMm,
        'viewHeightMaxMm': viewHeightMaxMm,
        'hasMagnet': hasMagnet,
        'primaryButton': primaryButton.name,
        'showCenterDivider': showCenterDivider,
        'showVignette': showVignette,
      };

  factory VrViewerProfile.fromJson(Map<String, dynamic> json) {
    final catName = json['category'] as String? ?? 'custom';
    final alignName = json['verticalAlignment'] as String? ?? 'center';
    final btnName = json['primaryButton'] as String? ?? 'touch';

    return VrViewerProfile(
      id: json['id'] as String? ?? 'custom',
      name: json['name'] as String? ?? 'Custom',
      vendor: json['vendor'] as String? ?? 'Custom',
      iconKey: json['iconKey'] as String? ?? 'other-vr',
      category: VrViewerCategory.values.firstWhere(
        (e) => e.name == catName,
        orElse: () => VrViewerCategory.custom,
      ),
      isApproximatePreset: json['isApproximatePreset'] as bool? ?? false,
      lensSeparationMm:
          ((json['lensSeparationMm'] as num?)?.toDouble() ?? 63.0)
              .clamp(40.0, 85.0),
      eyeSeparationMm: (json['eyeSeparationMm'] as num?)?.toDouble(),
      verticalAlignment: VrVerticalAlignment.values.firstWhere(
        (e) => e.name == alignName,
        orElse: () => VrVerticalAlignment.center,
      ),
      verticalCenterMm:
          ((json['verticalCenterMm'] as num?)?.toDouble() ?? 35.0)
              .clamp(10.0, 65.0),
      screenToLensMm: ((json['screenToLensMm'] as num?)?.toDouble() ?? 42.0)
          .clamp(25.0, 90.0),
      innerDistortion: ((json['innerDistortion'] as num?)?.toDouble() ?? 0.34)
          .clamp(-0.5, 1.5),
      outerDistortion: ((json['outerDistortion'] as num?)?.toDouble() ?? 0.55)
          .clamp(-0.5, 2.0),
      edgeDistortion: ((json['edgeDistortion'] as num?)?.toDouble() ?? 0.0)
          .clamp(-6.0, 6.0),
      chromaBlue:
          ((json['chromaBlue'] as num?)?.toDouble() ?? 1.01).clamp(0.92, 1.08),
      chromaRed:
          ((json['chromaRed'] as num?)?.toDouble() ?? 0.995).clamp(0.92, 1.08),
      fovDeg:
          ((json['fovDeg'] as num?)?.toDouble() ?? 95.0).clamp(45.0, 140.0),
      viewWidthMaxMm:
          ((json['viewWidthMaxMm'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 220.0),
      viewHeightMaxMm:
          ((json['viewHeightMaxMm'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 160.0),
      hasMagnet: json['hasMagnet'] as bool? ?? false,
      primaryButton: VrButtonType.values.firstWhere(
        (e) => e.name == btnName,
        orElse: () => VrButtonType.touch,
      ),
      showCenterDivider: json['showCenterDivider'] as bool? ?? true,
      showVignette: json['showVignette'] as bool? ?? true,
    );
  }
}