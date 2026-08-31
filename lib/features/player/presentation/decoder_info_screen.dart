import 'package:flutter/material.dart';

import '../../../app/di.dart';
import '../domain/entities/decoder_capability.dart';
import '../domain/repositories/decoder_repository.dart';

/// Human-readable labels for the video MIME types users actually care about.
const Map<String, String> _mimeLabels = {
  'video/avc': 'H.264',
  'video/hevc': 'H.265/HEVC',
  'video/av01': 'AV1',
  'video/x-vnd.on2.vp9': 'VP9',
  'video/x-vnd.on2.vp8': 'VP8',
  'video/mp4v-es': 'MPEG-4',
  'video/3gpp': 'H.263',
  'video/dolby-vision': 'Dolby Vision',
};

const List<String> _orderedMimes = [
  'video/avc',
  'video/hevc',
  'video/av01',
  'video/x-vnd.on2.vp9',
  'video/x-vnd.on2.vp8',
  'video/mp4v-es',
  'video/3gpp',
  'video/dolby-vision',
];

/// Tells the user, in plain language, which formats their phone can play
/// smoothly. Sourced from the device's MediaCodec list (see [MainActivity]).
class DecoderInfoScreen extends StatelessWidget {
  const DecoderInfoScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Кодеки устройства')),
      body: FutureBuilder<List<DecoderCapability>>(
        future: sl<DecoderRepository>().listDecoders(),
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text('Ошибка: ${snap.error}',
                    style: const TextStyle(color: Colors.redAccent)),
              ),
            );
          }
          final decoders = snap.data ?? const [];
          return _Body(decoders: decoders);
        },
      ),
    );
  }
}

class _Body extends StatelessWidget {
  final List<DecoderCapability> decoders;

  const _Body({required this.decoders});

  @override
  Widget build(BuildContext context) {
    final hw = <String>{};
    final sw = <String>{};
    for (final d in decoders) {
      for (final m in d.mimeTypes) {
        if (!_mimeLabels.containsKey(m)) continue;
        if (d.isHardware) {
          hw.add(m);
        } else {
          sw.add(m);
        }
      }
    }

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Text(
          'Зелёное — воспроизводится плавно (аппаратный декодер). '
          'Жёлтое — только софтверно (медленно, 4K AV1 не потянет). '
          'Серое — формат не поддерживается этим телефоном.',
          style: TextStyle(color: Colors.white70),
        ),
        const SizedBox(height: 12),
        _SummaryCard(
          title: 'Плавно (аппаратно)',
          color: Colors.green,
          mimes: _orderedMimes.where((m) => hw.contains(m)).toList(),
        ),
        _SummaryCard(
          title: 'Только софтверно (медленно)',
          color: Colors.amber,
          mimes: _orderedMimes.where((m) => !hw.contains(m) && sw.contains(m)).toList(),
        ),
        _SummaryCard(
          title: 'Не поддерживается',
          color: Colors.grey,
          mimes: _orderedMimes.where((m) => !hw.contains(m) && !sw.contains(m)).toList(),
        ),
        const SizedBox(height: 12),
        const Text('Все декодеры:', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        ...decoders.map((d) => _DecoderTile(d: d)),
      ],
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final String title;
  final Color color;
  final List<String> mimes;

  const _SummaryCard({
    required this.title,
    required this.color,
    required this.mimes,
  });

  @override
  Widget build(BuildContext context) {
    final chips = mimes.isEmpty
        ? [const Chip(label: Text('—'))]
        : mimes
            .map((m) => Chip(
                  label: Text(_mimeLabels[m] ?? m),
                  backgroundColor: color.withOpacity(0.25),
                ))
            .toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: TextStyle(color: color, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, children: chips),
          ],
        ),
      ),
    );
  }
}

class _DecoderTile extends StatelessWidget {
  final DecoderCapability d;

  const _DecoderTile({required this.d});

  @override
  Widget build(BuildContext context) {
    final badge = d.isHardware
        ? const Chip(label: Text('HW', style: TextStyle(color: Colors.green)))
        : const Chip(label: Text('SW', style: TextStyle(color: Colors.amber)));
    return ListTile(
      title: Text(d.name),
      trailing: badge,
      subtitle: Text(d.mimeTypes.join(', ')),
    );
  }
}
