import 'package:flutter/services.dart';

import '../../../../core/errors/failures.dart';
import '../../domain/entities/decoder_capability.dart';
import '../../domain/repositories/decoder_repository.dart';

/// Android implementation: talks to [MainActivity]'s `MediaCodecList` channel.
class DecoderCapabilitiesNative implements DecoderRepository {
  static const _channel = MethodChannel('com.vrplayer/decoders');

  @override
  Future<List<DecoderCapability>> listDecoders() async {
    try {
      final result = await _channel.invokeMethod<List<dynamic>>('list');
      if (result == null) return const [];
      return result.map((e) {
        final map = e as Map<dynamic, dynamic>;
        return DecoderCapability(
          name: map['name'] as String,
          mimeTypes: (map['mimeTypes'] as List<dynamic>).cast<String>(),
          isHardware: map['isHardware'] as bool,
        );
      }).toList();
    } on PlatformException catch (e) {
      // Honest failure (§2.2): surface it instead of returning an empty list.
      throw Failure('Не удалось получить список декодеров: ${e.message}');
    }
  }
}
