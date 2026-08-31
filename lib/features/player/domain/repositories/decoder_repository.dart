import '../entities/decoder_capability.dart';

/// Port (Clean Architecture, §2.8) for reading the device's decoder support.
/// The UI asks "what can my phone play smoothly?" without knowing about Android.
abstract class DecoderRepository {
  Future<List<DecoderCapability>> listDecoders();
}
