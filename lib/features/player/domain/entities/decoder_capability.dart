/// A single video/audio decoder exposed by the device's MediaCodec list.
class DecoderCapability {
  final String name;
  final List<String> mimeTypes;

  /// True when the decoder is hardware-backed (MediaCodec silicon). False means
  /// a software decoder (e.g. dav1d) — real-time 4K/AV1 will stutter on it.
  final bool isHardware;

  const DecoderCapability({
    required this.name,
    required this.mimeTypes,
    required this.isHardware,
  });
}
