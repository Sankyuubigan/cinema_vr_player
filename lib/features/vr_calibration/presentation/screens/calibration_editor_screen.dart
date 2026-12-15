import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../app/di.dart';
import '../../domain/entities/vr_calibration_settings.dart';
import '../../domain/entities/vr_viewer_profile.dart';
import '../cubit/vr_calibration_cubit.dart';
import '../widgets/calibration_pattern_painter.dart';

/// Interactive split-screen calibration editor matching Sites in VR's Stage3D
/// calibration workflow. Changes update the headset profile in real time.
class CalibrationEditorScreen extends StatefulWidget {
  final VrCalibrationParam initialParam;

  const CalibrationEditorScreen({
    super.key,
    required this.initialParam,
  });

  @override
  State<CalibrationEditorScreen> createState() =>
      _CalibrationEditorScreenState();
}

class _CalibrationEditorScreenState extends State<CalibrationEditorScreen> {
  late final VrCalibrationCubit _cubit;
  late VrCalibrationParam _param;
  bool _panelExpanded = true;

  @override
  void initState() {
    super.initState();
    _cubit = sl<VrCalibrationCubit>();
    _param = widget.initialParam;
  }

  @override
  void dispose() {
    _cubit.flushPendingSave();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);

    return Scaffold(
      backgroundColor: Colors.black,
      body: BlocBuilder<VrCalibrationCubit, VrCalibrationState>(
        bloc: _cubit,
        builder: (context, state) {
          final profile = state.activeProfile;
          final metrics = state.screenMetrics.resolveForContext(size, dpr);
          final geometry = VrOpticsGeometry.compute(
            size,
            16 / 9,
            profile,
            metrics,
          );
          final spec = _specForParam(_param, profile);

          return Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _panelExpanded = !_panelExpanded),
                  child: CustomPaint(
                    painter: CalibrationPatternPainter(
                      param: _param,
                      profile: profile,
                      geometry: geometry,
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 8,
                left: 12,
                child: SafeArea(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black87,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: IconButton(
                      icon: const Icon(Icons.arrow_back, color: Colors.white),
                      tooltip: 'Назад',
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ),
                ),
              ),
              if (_panelExpanded)
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 10,
                  child: SafeArea(
                    top: false,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.86),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${VrViewerProfile.paramTitle(_param)}: '
                                  '${profile.formattedValue(_param, metrics)}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                    color: Colors.amberAccent,
                                  ),
                                ),
                              ),
                              if (_param == VrCalibrationParam.verticalCenter)
                                _AlignmentToggle(
                                  alignment: profile.verticalAlignment,
                                  onChanged: (a) => _cubit.updateActiveParams(
                                    (p) => p.copyWith(verticalAlignment: a),
                                    immediateSave: true,
                                  ),
                                ),
                              if (_param == VrCalibrationParam.eyeSeparation)
                                TextButton(
                                  onPressed: () => _cubit.updateActiveParams(
                                    (p) => p.eyeSeparationMm == null
                                        ? p.copyWith(eyeSeparationMm: 63.0)
                                        : p.copyWith(clearEyeSeparation: true),
                                    immediateSave: true,
                                  ),
                                  child: Text(
                                    profile.eyeSeparationMm == null
                                        ? 'Включить IPD'
                                        : 'Отключить (---)',
                                  ),
                                ),
                              TextButton(
                                onPressed: () {
                                  _cubit.flushPendingSave();
                                  Navigator.of(context).pop();
                                },
                                child: const Text('Готово'),
                              ),
                            ],
                          ),
                          Text(
                            VrViewerProfile.paramHint(_param),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              color: Colors.white70,
                            ),
                          ),
                          Row(
                            children: [
                              IconButton(
                                icon: const Icon(Icons.remove_circle_outline),
                                onPressed: () => _applyValue(
                                  (spec.value - spec.step)
                                      .clamp(spec.min, spec.max),
                                  immediate: true,
                                ),
                              ),
                              Expanded(
                                child: Slider(
                                  value: spec.value.clamp(spec.min, spec.max),
                                  min: spec.min,
                                  max: spec.max,
                                  onChanged: (v) => _applyValue(v),
                                  onChangeEnd: (v) =>
                                      _applyValue(v, immediate: true),
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.add_circle_outline),
                                onPressed: () => _applyValue(
                                  (spec.value + spec.step)
                                      .clamp(spec.min, spec.max),
                                  immediate: true,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  void _applyValue(double v, {bool immediate = false}) {
    _cubit.updateActiveParams((p) {
      switch (_param) {
        case VrCalibrationParam.lensSeparation:
          return p.copyWith(lensSeparationMm: v);
        case VrCalibrationParam.eyeSeparation:
          return p.copyWith(eyeSeparationMm: v);
        case VrCalibrationParam.verticalCenter:
          final nextAlign = p.verticalAlignment == VrVerticalAlignment.center
              ? VrVerticalAlignment.bottom
              : p.verticalAlignment;
          return p.copyWith(
            verticalAlignment: nextAlign,
            verticalCenterMm: v,
          );
        case VrCalibrationParam.screenToLens:
          return p.copyWith(screenToLensMm: v);
        case VrCalibrationParam.innerDistortion:
          return p.copyWith(innerDistortion: v);
        case VrCalibrationParam.outerDistortion:
          return p.copyWith(outerDistortion: v);
        case VrCalibrationParam.chromaticAberration:
          final blue = v;
          final red = (1.0 - 0.5 * (blue - 1.0)).clamp(0.92, 1.08);
          return p.copyWith(chromaBlue: blue, chromaRed: red);
        case VrCalibrationParam.fieldOfView:
          return p.copyWith(fovDeg: v);
        case VrCalibrationParam.screenSize:
          return p;
      }
    }, immediateSave: immediate);
  }

  _SliderSpec _specForParam(VrCalibrationParam param, VrViewerProfile p) {
    return switch (param) {
      VrCalibrationParam.lensSeparation => _SliderSpec(
          value: p.lensSeparationMm,
          min: 45.0,
          max: 80.0,
          step: 0.5,
        ),
      VrCalibrationParam.eyeSeparation => _SliderSpec(
          value: p.eyeSeparationMm ?? 63.0,
          min: 50.0,
          max: 78.0,
          step: 0.5,
        ),
      VrCalibrationParam.verticalCenter => _SliderSpec(
          value: p.verticalCenterMm,
          min: 18.0,
          max: 55.0,
          step: 0.5,
        ),
      VrCalibrationParam.screenToLens => _SliderSpec(
          value: p.screenToLensMm,
          min: 30.0,
          max: 85.0,
          step: 0.5,
        ),
      VrCalibrationParam.innerDistortion => _SliderSpec(
          value: p.innerDistortion,
          min: 0.0,
          max: 1.0,
          step: 0.02,
        ),
      VrCalibrationParam.outerDistortion => _SliderSpec(
          value: p.outerDistortion,
          min: -0.5,
          max: 1.6,
          step: 0.02,
        ),
      VrCalibrationParam.chromaticAberration => _SliderSpec(
          value: p.chromaBlue,
          min: 0.96,
          max: 1.05,
          step: 0.002,
        ),
      VrCalibrationParam.fieldOfView => _SliderSpec(
          value: p.fovDeg,
          min: 45.0,
          max: 130.0,
          step: 1.0,
        ),
      VrCalibrationParam.screenSize => const _SliderSpec(
          value: 6.0,
          min: 4.0,
          max: 8.5,
          step: 0.1,
        ),
    };
  }
}

class _SliderSpec {
  final double value;
  final double min;
  final double max;
  final double step;

  const _SliderSpec({
    required this.value,
    required this.min,
    required this.max,
    required this.step,
  });
}

class _AlignmentToggle extends StatelessWidget {
  final VrVerticalAlignment alignment;
  final ValueChanged<VrVerticalAlignment> onChanged;

  const _AlignmentToggle({required this.alignment, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<VrVerticalAlignment>(
      segments: const [
        ButtonSegment(value: VrVerticalAlignment.bottom, label: Text('Низ')),
        ButtonSegment(value: VrVerticalAlignment.center, label: Text('Центр')),
        ButtonSegment(value: VrVerticalAlignment.top, label: Text('Верх')),
      ],
      selected: {alignment},
      onSelectionChanged: (s) => onChanged(s.first),
      showSelectedIcon: false,
      style: const ButtonStyle(
        visualDensity: VisualDensity.compact,
        textStyle: WidgetStatePropertyAll(TextStyle(fontSize: 11)),
      ),
    );
  }
}