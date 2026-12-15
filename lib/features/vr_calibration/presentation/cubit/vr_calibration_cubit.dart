import 'dart:async';
import 'dart:ui';

import 'package:bloc/bloc.dart';

import '../../data/datasources/vr_builtin_presets.dart';
import '../../domain/entities/vr_calibration_settings.dart';
import '../../domain/entities/vr_viewer_profile.dart';
import '../../domain/repositories/vr_calibration_repository.dart';
import '../../domain/services/cardboard_uri_codec.dart';

class VrCalibrationCubit extends Cubit<VrCalibrationState> {
  final VrCalibrationRepository _repository;
  Timer? _saveDebounce;

  VrCalibrationCubit(this._repository)
      : super(
          VrCalibrationState(
            activeProfile: VrBuiltinPresets.defaultPreset,
            customDraftProfile: const VrViewerProfile(
              id: 'custom',
              name: 'Свой профиль',
              vendor: 'Custom',
              category: VrViewerCategory.custom,
            ),
          ),
        );

  Future<void> init() async {
    final metrics = await _repository.fetchScreenMetrics();
    final loaded = await _repository.loadState(metrics);
    if (loaded != null) {
      emit(loaded);
    } else {
      emit(state.copyWith(screenMetrics: metrics, loaded: true));
    }
  }

  void ensureDisplaySize(Size logicalSize, double dpr) {
    final resolved = state.screenMetrics.resolveForContext(logicalSize, dpr);
    if (resolved.widthPx != state.screenMetrics.widthPx ||
        resolved.heightPx != state.screenMetrics.heightPx ||
        (resolved.devicePixelRatio - state.screenMetrics.devicePixelRatio).abs() >
            0.01) {
      emit(state.copyWith(screenMetrics: resolved));
    }
  }

  void selectProfile(VrViewerProfile profile) {
    if (profile.category == VrViewerCategory.savedCustom) {
      final list = _moveToFront(state.savedCustomProfiles, profile.id);
      emit(state.copyWith(activeProfile: profile, savedCustomProfiles: list));
    } else if (profile.category == VrViewerCategory.importedQr) {
      final list = _moveToFront(state.importedQrProfiles, profile.id);
      emit(state.copyWith(activeProfile: profile, importedQrProfiles: list));
    } else if (profile.category == VrViewerCategory.custom) {
      emit(state.copyWith(activeProfile: state.customDraftProfile));
    } else {
      emit(state.copyWith(activeProfile: profile));
    }
    _persistNow();
  }

  void selectCustomDraft() {
    emit(state.copyWith(activeProfile: state.customDraftProfile));
    _persistNow();
  }

  void deleteProfile(VrViewerProfile profile) {
    if (profile.category == VrViewerCategory.savedCustom) {
      final nextList =
          state.savedCustomProfiles.where((p) => p.id != profile.id).toList();
      final nextActive = state.activeProfile.id == profile.id
          ? (nextList.isNotEmpty
              ? nextList.first
              : VrBuiltinPresets.defaultPreset)
          : state.activeProfile;
      emit(
        state.copyWith(
          savedCustomProfiles: nextList,
          activeProfile: nextActive,
        ),
      );
      _persistNow();
    } else if (profile.category == VrViewerCategory.importedQr) {
      final nextList =
          state.importedQrProfiles.where((p) => p.id != profile.id).toList();
      final nextActive = state.activeProfile.id == profile.id
          ? (nextList.isNotEmpty
              ? nextList.first
              : VrBuiltinPresets.defaultPreset)
          : state.activeProfile;
      emit(
        state.copyWith(
          importedQrProfiles: nextList,
          activeProfile: nextActive,
        ),
      );
      _persistNow();
    }
  }

  VrViewerProfile importCardboardUri(String rawUri) {
    final parsed = CardboardUriCodec.decodeUri(rawUri);
    final deduped = state.importedQrProfiles
        .where((p) => !(p.name == parsed.name && p.vendor == parsed.vendor))
        .toList();
    deduped.insert(0, parsed);
    emit(
      state.copyWith(
        importedQrProfiles: deduped,
        activeProfile: parsed,
      ),
    );
    _persistNow();
    return parsed;
  }

  String generateCardboardUri([VrViewerProfile? target]) {
    return CardboardUriCodec.encodeUri(target ?? state.activeProfile);
  }

  /// Updates the active profile parameters. When editing a built-in preset,
  /// automatically forks it into the editable `customDraftProfile` so presets
  /// stay intact.
  void updateActiveParams(
    VrViewerProfile Function(VrViewerProfile current) transform, {
    bool immediateSave = false,
  }) {
    final current = state.activeProfile;
    if (current.category == VrViewerCategory.builtin) {
      final forked = transform(
        current.copyWith(
          id: 'custom',
          name: 'Свой (${current.name})',
          vendor: 'Custom',
          iconKey: 'other-vr',
          category: VrViewerCategory.custom,
          isApproximatePreset: false,
        ),
      );
      emit(
        state.copyWith(
          activeProfile: forked,
          customDraftProfile: forked,
        ),
      );
    } else {
      final updated = transform(current);
      if (updated.category == VrViewerCategory.custom) {
        emit(
          state.copyWith(
            activeProfile: updated,
            customDraftProfile: updated,
          ),
        );
      } else if (updated.category == VrViewerCategory.savedCustom) {
        final nextList = state.savedCustomProfiles
            .map((p) => p.id == updated.id ? updated : p)
            .toList();
        emit(
          state.copyWith(
            activeProfile: updated,
            savedCustomProfiles: nextList,
          ),
        );
      } else {
        final nextList = state.importedQrProfiles
            .map((p) => p.id == updated.id ? updated : p)
            .toList();
        emit(
          state.copyWith(
            activeProfile: updated,
            importedQrProfiles: nextList,
          ),
        );
      }
    }

    if (immediateSave) {
      _persistNow();
    } else {
      _schedulePersist();
    }
  }

  void saveAsNewCustomProfile(String name, String vendor) {
    final cleanName = name.trim().isEmpty ? 'Мой шлем' : name.trim();
    final cleanVendor = vendor.trim().isEmpty ? 'Custom' : vendor.trim();
    final created = state.activeProfile.copyWith(
      id: 'saved_${DateTime.now().millisecondsSinceEpoch}',
      name: cleanName,
      vendor: cleanVendor,
      iconKey: 'other-vr',
      category: VrViewerCategory.savedCustom,
      isApproximatePreset: false,
    );
    final nextList = [created, ...state.savedCustomProfiles];
    emit(
      state.copyWith(
        savedCustomProfiles: nextList,
        activeProfile: created,
      ),
    );
    _persistNow();
  }

  void renameActiveProfile(String name, String vendor) {
    final cleanName = name.trim();
    final cleanVendor = vendor.trim();
    if (cleanName.isEmpty) return;

    final current = state.activeProfile;
    if (current.category == VrViewerCategory.builtin) {
      saveAsNewCustomProfile(cleanName, cleanVendor);
      return;
    }

    updateActiveParams(
      (p) => p.copyWith(
        name: cleanName,
        vendor: cleanVendor.isEmpty ? p.vendor : cleanVendor,
      ),
      immediateSave: true,
    );
  }

  void setCalibratedPpi(double? ppi) {
    final nextMetrics = state.screenMetrics.copyWith(
      calibratedPpi: ppi,
      clearCalibratedPpi: ppi == null,
    );
    emit(state.copyWith(screenMetrics: nextMetrics));
    _persistNow();
  }

  void resetActiveProfile() {
    final current = state.activeProfile;
    if (current.category == VrViewerCategory.builtin) {
      final preset = VrBuiltinPresets.byId(current.id) ?? current;
      emit(state.copyWith(activeProfile: preset));
    } else if (current.category == VrViewerCategory.custom) {
      const fresh = VrViewerProfile(
        id: 'custom',
        name: 'Свой профиль',
        vendor: 'Custom',
        category: VrViewerCategory.custom,
      );
      emit(state.copyWith(activeProfile: fresh, customDraftProfile: fresh));
    } else {
      updateActiveParams(
        (p) => p.copyWith(
          lensSeparationMm: 63.0,
          clearEyeSeparation: true,
          verticalAlignment: VrVerticalAlignment.center,
          verticalCenterMm: 35.0,
          screenToLensMm: 42.0,
          innerDistortion: 0.34,
          outerDistortion: 0.55,
          edgeDistortion: 0.0,
          chromaBlue: 1.01,
          chromaRed: 0.995,
          fovDeg: 95.0,
          viewWidthMaxMm: 0.0,
          viewHeightMaxMm: 0.0,
          showCenterDivider: true,
          showVignette: true,
        ),
        immediateSave: true,
      );
      return;
    }
    _persistNow();
  }

  void flushPendingSave() {
    if (_saveDebounce?.isActive == true) {
      _persistNow();
    }
  }

  void _schedulePersist() {
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 300), () {
      _repository.saveState(state);
    });
  }

  void _persistNow() {
    _saveDebounce?.cancel();
    _saveDebounce = null;
    _repository.saveState(state);
  }

  List<VrViewerProfile> _moveToFront(
    List<VrViewerProfile> list,
    String id,
  ) {
    final idx = list.indexWhere((e) => e.id == id);
    if (idx <= 0) return list;
    final copy = List<VrViewerProfile>.of(list);
    final item = copy.removeAt(idx);
    copy.insert(0, item);
    return copy;
  }

  @override
  Future<void> close() async {
    _saveDebounce?.cancel();
    await super.close();
  }
}