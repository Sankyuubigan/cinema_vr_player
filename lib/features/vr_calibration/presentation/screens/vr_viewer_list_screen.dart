import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../app/di.dart';
import '../../data/datasources/vr_builtin_presets.dart';
import '../../domain/entities/vr_calibration_settings.dart';
import '../../domain/entities/vr_viewer_profile.dart';
import '../cubit/vr_calibration_cubit.dart';
import '../widgets/vr_calibration_dialogs.dart';
import 'viewer_settings_screen.dart';

/// Screen 1 (mirrors Sites in VR "VR - Virtual Reality"):
/// Tile grid with Viewer Settings, Custom, Saved profiles, QR import,
/// all 35 built-in headsets, QR export, and Help.
class VrViewerListScreen extends StatelessWidget {
  const VrViewerListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final cubit = sl<VrCalibrationCubit>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('VR — Выбор шлема'),
        actions: [
          IconButton(
            icon: const Icon(Icons.tune),
            tooltip: 'Настройки активных очков',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ViewerSettingsScreen()),
            ),
          ),
        ],
      ),
      body: BlocBuilder<VrCalibrationCubit, VrCalibrationState>(
        bloc: cubit,
        builder: (context, state) {
          final active = state.activeProfile;
          final items = <_ViewerGridItem>[
            _ViewerGridItem(
              title: 'Настройки очков',
              subtitle: '${active.name} • '
                  '${active.lensSeparationMm.toStringAsFixed(0)}мм / '
                  '${active.fovDeg.round()}°',
              icon: Icons.settings,
              accentColor: Colors.amber,
              isHighlighted: true,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const ViewerSettingsScreen()),
              ),
            ),
            _ViewerGridItem(
              title: 'Свой профиль',
              subtitle: state.customDraftProfile.name,
              icon: Icons.build_circle_outlined,
              isSelected: active.id == state.customDraftProfile.id,
              onTap: () {
                cubit.selectCustomDraft();
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const ViewerSettingsScreen(),
                  ),
                );
              },
            ),
            for (final saved in state.savedCustomProfiles)
              _ViewerGridItem(
                title: saved.name,
                subtitle: '${saved.lensSeparationMm.toStringAsFixed(1)}мм • '
                    '${saved.fovDeg.round()}°',
                icon: Icons.vrpano_outlined,
                isSelected: active.id == saved.id,
                onTap: () => _selectPreset(context, cubit, saved),
                onDelete: () => _confirmDelete(context, cubit, saved),
              ),
            _ViewerGridItem(
              title: 'Импорт QR / URI',
              subtitle: 'Cardboard cfg?p=...',
              icon: Icons.qr_code_scanner,
              accentColor: Colors.cyanAccent,
              onTap: () => showDialog<void>(
                context: context,
                builder: (_) => ImportCardboardUriDialog(cubit: cubit),
              ),
            ),
            for (final imported in state.importedQrProfiles)
              _ViewerGridItem(
                title: imported.name,
                subtitle: '${imported.vendor} • '
                    '${imported.lensSeparationMm.toStringAsFixed(1)}мм',
                icon: Icons.qr_code,
                isSelected: active.id == imported.id,
                onTap: () => _selectPreset(context, cubit, imported),
                onDelete: () => _confirmDelete(context, cubit, imported),
              ),
            for (final preset in VrBuiltinPresets.all)
              _ViewerGridItem(
                title: preset.name,
                subtitle: preset.vendor,
                icon: _iconForPreset(preset.id),
                isSelected: active.id == preset.id,
                onTap: () => _selectPreset(context, cubit, preset),
              ),
            _ViewerGridItem(
              title: 'Создать QR-ссылку',
              subtitle: 'Экспорт профиля',
              icon: Icons.qr_code_2,
              onTap: () => showDialog<void>(
                context: context,
                builder: (_) => ExportCardboardUriDialog(cubit: cubit),
              ),
            ),
            _ViewerGridItem(
              title: 'Справка',
              subtitle: 'Как убрать двоение',
              icon: Icons.info_outline,
              onTap: () => showDialog<void>(
                context: context,
                builder: (_) => const VrCalibrationHelpDialog(),
              ),
            ),
          ];

          return Column(
            children: [
              _ActiveBanner(state: state),
              Expanded(
                child: GridView.builder(
                  padding: const EdgeInsets.all(12),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 185,
                    childAspectRatio: 1.18,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                  ),
                  itemCount: items.length,
                  itemBuilder: (_, index) => _ViewerTileCard(item: items[index]),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _selectPreset(
    BuildContext context,
    VrCalibrationCubit cubit,
    VrViewerProfile profile,
  ) async {
    if (profile.id == 'gearvr' || profile.id == 'gearvr2016') {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(profile.name),
          content: const Text(
            'Не подключайте телефон к USB-разъёму Gear VR — закрепите '
            'его под/поверх зажима, чтобы не запускалась оболочка Oculus.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Выбрать'),
            ),
          ],
        ),
      );
      if (proceed != true || !context.mounted) return;
    }

    cubit.selectProfile(profile);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 2),
        content: Text('Выбран профиль «${profile.name}»'),
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    VrCalibrationCubit cubit,
    VrViewerProfile profile,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить профиль?'),
        content: Text('Удалить «${profile.name}»?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить', style: TextStyle(color: Colors.redAccent)),
          ),
        ],
      ),
    );
    if (ok == true) {
      cubit.deleteProfile(profile);
    }
  }

  static IconData _iconForPreset(String id) {
    if (id.contains('daydream')) return Icons.vrpano;
    if (id.contains('cardboard')) return Icons.card_membership;
    if (id.contains('gear')) return Icons.remove_red_eye_outlined;
    return Icons.visibility;
  }
}

class _ActiveBanner extends StatelessWidget {
  final VrCalibrationState state;

  const _ActiveBanner({required this.state});

  @override
  Widget build(BuildContext context) {
    final p = state.activeProfile;
    return Container(
      width: double.infinity,
      color: Colors.white10,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(
        children: [
          const Icon(Icons.check_circle, color: Colors.amber, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Активный шлем: ${p.name} (${p.vendor}) — '
              'линзы ${p.lensSeparationMm.toStringAsFixed(1)} мм, '
              'экран-линзы ${p.screenToLensMm.toStringAsFixed(1)} мм, '
              'FOV ${p.fovDeg.round()}°',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13),
            ),
          ),
          TextButton.icon(
            icon: const Icon(Icons.tune, size: 16),
            label: const Text('Калибровать'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ViewerSettingsScreen()),
            ),
          ),
        ],
      ),
    );
  }
}

class _ViewerGridItem {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color? accentColor;
  final bool isSelected;
  final bool isHighlighted;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  const _ViewerGridItem({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
    this.accentColor,
    this.isSelected = false,
    this.isHighlighted = false,
    this.onDelete,
  });
}

class _ViewerTileCard extends StatelessWidget {
  final _ViewerGridItem item;

  const _ViewerTileCard({required this.item});

  @override
  Widget build(BuildContext context) {
    final borderColor = item.isSelected
        ? Colors.amber
        : item.isHighlighted
            ? Colors.amber.withOpacity(0.6)
            : Colors.white12;

    return Material(
      color: item.isSelected
          ? Colors.amber.withOpacity(0.14)
          : Colors.white.withOpacity(0.05),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: item.onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: borderColor,
              width: item.isSelected ? 2 : 1,
            ),
          ),
          padding: const EdgeInsets.all(10),
          child: Stack(
            children: [
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    item.icon,
                    size: 32,
                    color: item.isSelected
                        ? Colors.amber
                        : (item.accentColor ?? Colors.white70),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    item.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white54,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
              if (item.isSelected)
                const Positioned(
                  top: 0,
                  right: 0,
                  child: Icon(Icons.check_circle, color: Colors.amber, size: 16),
                ),
              if (item.onDelete != null)
                Positioned(
                  top: -6,
                  left: -6,
                  child: IconButton(
                    icon: const Icon(Icons.delete_outline, size: 18),
                    color: Colors.redAccent,
                    tooltip: 'Удалить',
                    onPressed: item.onDelete,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}