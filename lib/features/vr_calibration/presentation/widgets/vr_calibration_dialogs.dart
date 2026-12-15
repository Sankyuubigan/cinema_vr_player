import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/utils/logger.dart';
import '../../domain/entities/vr_calibration_settings.dart';
import '../../domain/entities/vr_viewer_profile.dart';
import '../cubit/vr_calibration_cubit.dart';

enum _ScreenCalUnit { cm5, inch2, card856, diagonal }

/// Mirrors Sites in VR `_l_` full-screen Screen Size dialog: lets the user
/// calibrate real physical DPI using a graduated cm/inch ruler, a 1:1 bank
/// card (85.6 mm), or direct diagonal input.
class ScreenSizeDialog extends StatefulWidget {
  final VrCalibrationCubit cubit;
  final ScreenMetrics metrics;

  const ScreenSizeDialog({
    super.key,
    required this.cubit,
    required this.metrics,
  });

  @override
  State<ScreenSizeDialog> createState() => _ScreenSizeDialogState();
}

class _ScreenSizeDialogState extends State<ScreenSizeDialog> {
  _ScreenCalUnit _unit = _ScreenCalUnit.card856;
  late double _dpPerMm;
  late double _diagonalInches;

  @override
  void initState() {
    super.initState();
    _dpPerMm = widget.metrics.dpPerMm.clamp(2.5, 14.0);
    _diagonalInches = widget.metrics.screenSizeInches.clamp(4.0, 9.0);
  }

  double _currentPpi() {
    if (_unit == _ScreenCalUnit.diagonal) {
      return widget.metrics.diagonalPx / _diagonalInches;
    }
    return _dpPerMm * widget.metrics.devicePixelRatio * 25.4;
  }

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.sizeOf(context).width;
    final ppi = _currentPpi();
    final inches = widget.metrics.diagonalPx / ppi;
    final activeDpPerMm =
        (ppi / 25.4) / widget.metrics.devicePixelRatio;
    final maxBarWidth = (screenW - 32).clamp(160.0, 920.0);

    return Dialog.fullscreen(
      backgroundColor: const Color(0xFF14181F),
      child: SafeArea(
        child: Column(
          children: [
            if (_unit == _ScreenCalUnit.cm5 || _unit == _ScreenCalUnit.inch2)
              SizedBox(
                width: double.infinity,
                height: 58,
                child: CustomPaint(
                  painter: _RulerScalePainter(
                    dpPerMm: activeDpPerMm,
                    isInches: _unit == _ScreenCalUnit.inch2,
                  ),
                ),
              ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Размер экрана: ${inches.toStringAsFixed(2)}" '
                            '(${ppi.round()} PPI • '
                            '${widget.metrics.widthPx}×${widget.metrics.heightPx})',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: Colors.amberAccent,
                            ),
                          ),
                        ),
                        Wrap(
                          spacing: 6,
                          children: [
                            ChoiceChip(
                              label: const Text('Карта (85.6 мм)'),
                              selected: _unit == _ScreenCalUnit.card856,
                              onSelected: (_) => setState(() {
                                _dpPerMm = activeDpPerMm.clamp(2.5, 14.0);
                                _unit = _ScreenCalUnit.card856;
                              }),
                            ),
                            ChoiceChip(
                              label: const Text('Линейка СМ'),
                              selected: _unit == _ScreenCalUnit.cm5,
                              onSelected: (_) => setState(() {
                                _dpPerMm = activeDpPerMm.clamp(2.5, 14.0);
                                _unit = _ScreenCalUnit.cm5;
                              }),
                            ),
                            ChoiceChip(
                              label: const Text('Дюймы'),
                              selected: _unit == _ScreenCalUnit.inch2,
                              onSelected: (_) => setState(() {
                                _dpPerMm = activeDpPerMm.clamp(2.5, 14.0);
                                _unit = _ScreenCalUnit.inch2;
                              }),
                            ),
                            ChoiceChip(
                              label: const Text('Диагональ (")'),
                              selected: _unit == _ScreenCalUnit.diagonal,
                              onSelected: (_) => setState(() {
                                _diagonalInches =
                                    (widget.metrics.diagonalPx / ppi)
                                        .clamp(4.0, 9.0);
                                _unit = _ScreenCalUnit.diagonal;
                              }),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (_unit == _ScreenCalUnit.card856) ...[
                      const Text(
                        'Приложите банковскую карту по ширине к рамке и подгоните 1:1:',
                        style: TextStyle(fontSize: 12, color: Colors.white70),
                      ),
                      const SizedBox(height: 6),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (_, constraints) {
                            final cardW = (85.6 * activeDpPerMm)
                                .clamp(120.0, maxBarWidth);
                            final idealH = cardW * (54.0 / 85.6);
                            final cardH = idealH > constraints.maxHeight
                                ? constraints.maxHeight.clamp(48.0, idealH)
                                : idealH;
                            final radius = 3.18 * (cardW / 85.6);
                            return Center(
                              child: Container(
                                width: cardW,
                                height: cardH,
                                decoration: BoxDecoration(
                                  color: Colors.white12,
                                  borderRadius: BorderRadius.circular(radius),
                                  border: Border.all(
                                    color: Colors.amberAccent,
                                    width: 2.5,
                                  ),
                                ),
                                child: Center(
                                  child: Text(
                                    '← 85.6 мм (${inches.toStringAsFixed(2)}") →',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: Colors.amberAccent,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ] else if (_unit != _ScreenCalUnit.diagonal) ...[
                      const Spacer(),
                      Text(
                        _unit == _ScreenCalUnit.cm5
                            ? 'Приложите сантиметровую линейку к верхней шкале и подгоните шаг делений.'
                            : 'Приложите дюймовую линейку к верхней шкале и подгоните шаг делений.',
                        style: const TextStyle(
                          fontSize: 13,
                          color: Colors.white70,
                        ),
                      ),
                      const Spacer(),
                    ] else ...[
                      const Spacer(),
                      Text(
                        'Диагональ: ${_diagonalInches.toStringAsFixed(2)}"',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const Spacer(),
                    ],
                    if (_unit != _ScreenCalUnit.diagonal)
                      Row(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.remove_circle_outline),
                            onPressed: () => setState(
                              () => _dpPerMm = (_dpPerMm - 0.05).clamp(2.5, 14.0),
                            ),
                          ),
                          Expanded(
                            child: Slider(
                              value: _dpPerMm.clamp(2.5, 14.0),
                              min: 2.5,
                              max: 14.0,
                              onChanged: (v) => setState(() => _dpPerMm = v),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.add_circle_outline),
                            onPressed: () => setState(
                              () => _dpPerMm = (_dpPerMm + 0.05).clamp(2.5, 14.0),
                            ),
                          ),
                        ],
                      )
                    else
                      Slider(
                        value: _diagonalInches,
                        min: 4.0,
                        max: 9.0,
                        divisions: 100,
                        onChanged: (v) => setState(() => _diagonalInches = v),
                      ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () {
                            widget.cubit.setCalibratedPpi(null);
                            Navigator.pop(context);
                          },
                          child: const Text('Авто (сброс)'),
                        ),
                        const SizedBox(width: 8),
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Отмена'),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: () {
                            widget.cubit.setCalibratedPpi(_currentPpi());
                            Navigator.pop(context);
                          },
                          child: const Text('Сохранить'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RulerScalePainter extends CustomPainter {
  final double dpPerMm;
  final bool isInches;

  const _RulerScalePainter({
    required this.dpPerMm,
    required this.isInches,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFFEAEAEA),
    );
    final tickPaint = Paint()
      ..color = Colors.black87
      ..strokeWidth = 1.2;

    const startX = 16.0;
    if (!isInches) {
      final maxMm = ((size.width - startX * 2) / dpPerMm).floor();
      for (int mm = 0; mm <= maxMm; mm++) {
        final x = startX + mm * dpPerMm;
        final isCm = mm % 10 == 0;
        final isHalf = mm % 5 == 0;
        final h = isCm ? 28.0 : (isHalf ? 20.0 : 12.0);
        canvas.drawLine(Offset(x, 0), Offset(x, h), tickPaint);
        if (isCm) {
          final tp = TextPainter(
            text: TextSpan(
              text: '${mm ~/ 10}',
              style: const TextStyle(
                color: Colors.black,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          tp.paint(canvas, Offset(x - tp.width / 2, 32));
        }
      }
    } else {
      final stepDp = (25.4 / 8.0) * dpPerMm;
      final maxEighths = ((size.width - startX * 2) / stepDp).floor();
      for (int e = 0; e <= maxEighths; e++) {
        final x = startX + e * stepDp;
        final isInch = e % 8 == 0;
        final isHalf = e % 4 == 0;
        final isQuarter = e % 2 == 0;
        final h = isInch ? 30.0 : (isHalf ? 22.0 : (isQuarter ? 16.0 : 11.0));
        canvas.drawLine(Offset(x, 0), Offset(x, h), tickPaint);
        if (isInch) {
          final tp = TextPainter(
            text: TextSpan(
              text: '${e ~/ 8}"',
              style: const TextStyle(
                color: Colors.black,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          tp.paint(canvas, Offset(x - tp.width / 2, 33));
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _RulerScalePainter oldDelegate) =>
      oldDelegate.dpPerMm != dpPerMm || oldDelegate.isInches != isInches;
}

class ImportCardboardUriDialog extends StatefulWidget {
  final VrCalibrationCubit cubit;

  const ImportCardboardUriDialog({super.key, required this.cubit});

  @override
  State<ImportCardboardUriDialog> createState() =>
      _ImportCardboardUriDialogState();
}

class _ImportCardboardUriDialogState extends State<ImportCardboardUriDialog> {
  final TextEditingController _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    try {
      final imported = widget.cubit.importCardboardUri(_controller.text);
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Импортирован профиль «${imported.name}» '
            '(${imported.lensSeparationMm.toStringAsFixed(1)} мм, '
            'FOV ${imported.fovDeg.round()}°)',
          ),
        ),
      );
    } catch (e) {
      AppLogger.w('Cardboard URI import failed: $e');
      setState(() => _error = 'Ошибка разбора URI: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Импорт Google Cardboard QR / URI'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Вставьте ссылку вида http://google.com/cardboard/cfg?p=... '
              'или сам параметр p из QR-кода шлема:',
              style: TextStyle(fontSize: 12, color: Colors.white70),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _controller,
              maxLines: 3,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                hintText: 'http://google.com/cardboard/cfg?p=...',
                errorText: _error,
              ),
            ),
            const SizedBox(height: 6),
            TextButton.icon(
              icon: const Icon(Icons.paste, size: 16),
              label: const Text('Вставить из буфера'),
              onPressed: () async {
                final data = await Clipboard.getData('text/plain');
                if (data?.text != null) {
                  setState(() {
                    _controller.text = data!.text!;
                    _error = null;
                  });
                }
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
        ElevatedButton(
          onPressed: _submit,
          child: const Text('Импортировать'),
        ),
      ],
    );
  }
}

class ExportCardboardUriDialog extends StatelessWidget {
  final VrCalibrationCubit cubit;

  const ExportCardboardUriDialog({super.key, required this.cubit});

  @override
  Widget build(BuildContext context) {
    final profile = cubit.state.activeProfile;
    final uri = cubit.generateCardboardUri(profile);
    return AlertDialog(
      title: Text('Cardboard URI — ${profile.name}'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectableText(
              uri,
              style: const TextStyle(fontSize: 12, color: Colors.amberAccent),
            ),
            const SizedBox(height: 10),
            Text(
              'Линзы: ${profile.lensSeparationMm.toStringAsFixed(1)} мм • '
              'Экран-линзы: ${profile.screenToLensMm.toStringAsFixed(1)} мм • '
              'FOV: ${profile.fovDeg.round()}° • '
              'k1=${profile.innerDistortion.toStringAsFixed(2)}, '
              'k2=${profile.outerDistortion.toStringAsFixed(2)}',
              style: const TextStyle(fontSize: 12, color: Colors.white70),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: uri));
            Navigator.pop(context);
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Ссылка скопирована в буфер')),
            );
          },
          child: const Text('Копировать'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Закрыть'),
        ),
      ],
    );
  }
}

class RenameSaveProfileDialog extends StatefulWidget {
  final VrCalibrationCubit cubit;

  const RenameSaveProfileDialog({super.key, required this.cubit});

  @override
  State<RenameSaveProfileDialog> createState() =>
      _RenameSaveProfileDialogState();
}

class _RenameSaveProfileDialogState extends State<RenameSaveProfileDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _vendorCtrl;

  @override
  void initState() {
    super.initState();
    final p = widget.cubit.state.activeProfile;
    _nameCtrl = TextEditingController(text: p.name);
    _vendorCtrl = TextEditingController(text: p.vendor);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _vendorCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isBuiltin =
        widget.cubit.state.activeProfile.category == VrViewerCategory.builtin;
    return AlertDialog(
      title: const Text('Профиль очков'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(labelText: 'Название шлема'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _vendorCtrl,
              decoration: const InputDecoration(labelText: 'Производитель'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
        if (!isBuiltin)
          TextButton(
            onPressed: () {
              widget.cubit.renameActiveProfile(_nameCtrl.text, _vendorCtrl.text);
              Navigator.pop(context);
            },
            child: const Text('Переименовать'),
          ),
        ElevatedButton(
          onPressed: () {
            widget.cubit.saveAsNewCustomProfile(
              _nameCtrl.text,
              _vendorCtrl.text,
            );
            Navigator.pop(context);
          },
          child: const Text('Сохранить как новый'),
        ),
      ],
    );
  }
}

class VrCalibrationHelpDialog extends StatelessWidget {
  const VrCalibrationHelpDialog({super.key});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Как откалибровать VR-шлем'),
      content: const SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Text(
            '1. Размер экрана — приложите банковскую карту или линейку к '
            'экрану. От этого зависит точный расчёт миллиметров.\n\n'
            '2. Межлинзовое расстояние — вставьте телефон в очки и двигайте '
            'ползунок, пока левое и правое кольца не сольются в одно без '
            'двоения и напряжения глаз.\n\n'
            '3. Вертикальный центр — выровняйте горизонтальную полосу строго '
            'по центру ваших линз.\n\n'
            '4. Угол обзора (FOV) и Экран–линзы — подгоните видимое яркое '
            'кольцо по границе обзора линз.\n\n'
            '5. Тест-комната — проверьте схождение и осмотр головой с '
            'гироскопом прямо в очках перед запуском фильма.',
            style: TextStyle(fontSize: 13, height: 1.4),
          ),
        ),
      ),
      actions: [
        ElevatedButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Понятно'),
        ),
      ],
    );
  }
}