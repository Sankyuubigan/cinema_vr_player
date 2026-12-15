import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../app/di.dart';
import '../../domain/entities/vr_calibration_settings.dart';
import '../../domain/entities/vr_viewer_profile.dart';
import '../cubit/vr_calibration_cubit.dart';
import '../widgets/vr_calibration_dialogs.dart';
import 'calibration_editor_screen.dart';
import 'vr_test_room_screen.dart';
import 'vr_viewer_list_screen.dart';

/// Screen 2 (mirrors Sites in VR "Viewer Settings — <Device>"):
/// Shows all calibration parameter tiles, Test Room, Rename/Save, QR Export,
/// and Help.
class ViewerSettingsScreen extends StatelessWidget {
  const ViewerSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final cubit = sl<VrCalibrationCubit>();
    return BlocBuilder<VrCalibrationCubit, VrCalibrationState>(
      bloc: cubit,
      builder: (context, state) {
        final dpr = MediaQuery.devicePixelRatioOf(context);
        final size = MediaQuery.sizeOf(context);
        final metrics = state.screenMetrics.resolveForContext(size, dpr);
        final profile = state.activeProfile;

        final tiles = <_SettingTileData>[
          _SettingTileData(
            title: VrViewerProfile.paramTitle(VrCalibrationParam.screenSize),
            valueText: profile.formattedValue(
              VrCalibrationParam.screenSize,
              metrics,
            ),
            icon: Icons.screenshot,
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) => ScreenSizeDialog(cubit: cubit, metrics: metrics),
            ),
          ),
          _SettingTileData(
            title:
                VrViewerProfile.paramTitle(VrCalibrationParam.lensSeparation),
            valueText: profile.formattedValue(
              VrCalibrationParam.lensSeparation,
              metrics,
            ),
            icon: Icons.hdr_weak,
            accent: Colors.amber,
            onTap: () => _openEditor(context, VrCalibrationParam.lensSeparation),
          ),
          _SettingTileData(
            title:
                VrViewerProfile.paramTitle(VrCalibrationParam.verticalCenter),
            valueText: profile.formattedValue(
              VrCalibrationParam.verticalCenter,
              metrics,
            ),
            icon: Icons.vertical_align_center,
            onTap: () => _openEditor(context, VrCalibrationParam.verticalCenter),
          ),
          _SettingTileData(
            title: VrViewerProfile.paramTitle(VrCalibrationParam.screenToLens),
            valueText: profile.formattedValue(
              VrCalibrationParam.screenToLens,
              metrics,
            ),
            icon: Icons.straighten,
            onTap: () => _openEditor(context, VrCalibrationParam.screenToLens),
          ),
          _SettingTileData(
            title:
                VrViewerProfile.paramTitle(VrCalibrationParam.innerDistortion),
            valueText: profile.formattedValue(
              VrCalibrationParam.innerDistortion,
              metrics,
            ),
            icon: Icons.grid_on,
            onTap: () =>
                _openEditor(context, VrCalibrationParam.innerDistortion),
          ),
          _SettingTileData(
            title:
                VrViewerProfile.paramTitle(VrCalibrationParam.outerDistortion),
            valueText: profile.formattedValue(
              VrCalibrationParam.outerDistortion,
              metrics,
            ),
            icon: Icons.grid_4x4,
            onTap: () =>
                _openEditor(context, VrCalibrationParam.outerDistortion),
          ),
          _SettingTileData(
            title: VrViewerProfile.paramTitle(
              VrCalibrationParam.chromaticAberration,
            ),
            valueText: profile.formattedValue(
              VrCalibrationParam.chromaticAberration,
              metrics,
            ),
            icon: Icons.palette_outlined,
            onTap: () => _openEditor(
              context,
              VrCalibrationParam.chromaticAberration,
            ),
          ),
          _SettingTileData(
            title: VrViewerProfile.paramTitle(VrCalibrationParam.fieldOfView),
            valueText: profile.formattedValue(
              VrCalibrationParam.fieldOfView,
              metrics,
            ),
            icon: Icons.panorama_wide_angle,
            onTap: () => _openEditor(context, VrCalibrationParam.fieldOfView),
          ),
          _SettingTileData(
            title: VrViewerProfile.paramTitle(VrCalibrationParam.eyeSeparation),
            valueText: profile.formattedValue(
              VrCalibrationParam.eyeSeparation,
              metrics,
            ),
            icon: Icons.visibility_outlined,
            onTap: () => _openEditor(context, VrCalibrationParam.eyeSeparation),
          ),
          _SettingTileData(
            title: 'Тест-комната',
            valueText: 'VR проверка',
            icon: Icons.view_in_ar,
            accent: Colors.greenAccent,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const VrTestRoomScreen()),
            ),
          ),
          _SettingTileData(
            title: 'Переименовать / Сохр.',
            valueText: profile.category == VrViewerCategory.builtin
                ? 'Сохранить копию'
                : profile.name,
            icon: Icons.edit_outlined,
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) => RenameSaveProfileDialog(cubit: cubit),
            ),
          ),
          _SettingTileData(
            title: 'Создать QR-ссылку',
            valueText: 'Cardboard URI',
            icon: Icons.qr_code_2,
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) => ExportCardboardUriDialog(cubit: cubit),
            ),
          ),
          _SettingTileData(
            title: 'Справка',
            valueText: 'Гид по настройке',
            icon: Icons.help_outline,
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) => const VrCalibrationHelpDialog(),
            ),
          ),
        ];

        return Scaffold(
          appBar: AppBar(
            title: Text('Настройки очков — ${profile.name}'),
            actions: [
              IconButton(
                icon: const Icon(Icons.view_module),
                tooltip: 'Выбрать другой шлем',
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const VrViewerListScreen()),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.restore),
                tooltip: 'Сбросить профиль',
                onPressed: () {
                  cubit.resetActiveProfile();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Параметры шлема сброшены по умолчанию'),
                    ),
                  );
                },
              ),
            ],
          ),
          body: Column(
            children: [
              _TopOptionsRow(cubit: cubit, profile: profile),
              Expanded(
                child: GridView.builder(
                  padding: const EdgeInsets.all(12),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 185,
                    childAspectRatio: 1.25,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                  ),
                  itemCount: tiles.length,
                  itemBuilder: (_, index) => _SettingTileCard(data: tiles[index]),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _openEditor(BuildContext context, VrCalibrationParam param) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CalibrationEditorScreen(initialParam: param),
      ),
    );
  }
}

class _TopOptionsRow extends StatelessWidget {
  final VrCalibrationCubit cubit;
  final VrViewerProfile profile;

  const _TopOptionsRow({required this.cubit, required this.profile});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: Colors.white10,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Wrap(
        spacing: 12,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          FilterChip(
            label: const Text('Линия центра'),
            selected: profile.showCenterDivider,
            onSelected: (v) => cubit.updateActiveParams(
              (p) => p.copyWith(showCenterDivider: v),
              immediateSave: true,
            ),
          ),
          FilterChip(
            label: const Text('Виньетка линз'),
            selected: profile.showVignette,
            onSelected: (v) => cubit.updateActiveParams(
              (p) => p.copyWith(showVignette: v),
              immediateSave: true,
            ),
          ),
          const Text(
            'Совет: чтобы убрать двоение, настройте «Размер экрана» и «Межлинзовое расст.»',
            style: TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _SettingTileData {
  final String title;
  final String valueText;
  final IconData icon;
  final Color? accent;
  final VoidCallback onTap;

  const _SettingTileData({
    required this.title,
    required this.valueText,
    required this.icon,
    required this.onTap,
    this.accent,
  });
}

class _SettingTileCard extends StatelessWidget {
  final _SettingTileData data;

  const _SettingTileCard({required this.data});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withOpacity(0.06),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: data.onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white12),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(data.icon, size: 28, color: data.accent ?? Colors.white70),
              const SizedBox(height: 6),
              Text(
                data.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                data.valueText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: data.accent ?? Colors.amberAccent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}