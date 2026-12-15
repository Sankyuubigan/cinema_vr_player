import 'dart:convert';
import 'dart:typed_data';

import '../entities/vr_viewer_profile.dart';

/// Encodes and decodes Google Cardboard viewer URIs
/// (`http://google.com/cardboard/cfg?p=<base64url>`) backed by DeviceParams
/// protobuf payloads.
class CardboardUriCodec {
  static const String baseUrl = 'http://google.com/cardboard/cfg?p=';

  static String encodeUri(VrViewerProfile profile) {
    final out = BytesBuilder(copy: false);

    // 1: vendor (string, tag 10)
    _writeTag(out, 1, 2);
    _writeString(out, profile.vendor.isEmpty ? 'Custom' : profile.vendor);

    // 2: model (string, tag 18)
    _writeTag(out, 2, 2);
    _writeString(out, profile.name.isEmpty ? 'VR Viewer' : profile.name);

    // 3: screen_to_lens_distance in meters (fixed32 float, tag 29)
    _writeTag(out, 3, 5);
    _writeFloat32(out, profile.screenToLensMm / 1000.0);

    // 4: inter_lens_distance in meters (fixed32 float, tag 37)
    _writeTag(out, 4, 5);
    _writeFloat32(out, profile.lensSeparationMm / 1000.0);

    // 5: left_eye_field_of_view_angles packed 4x float (tag 42)
    final halfFov = (profile.fovDeg * 0.5).clamp(20.0, 75.0);
    _writeTag(out, 5, 2);
    _writeVarint(out, 16);
    for (int i = 0; i < 4; i++) {
      _writeFloat32(out, halfFov);
    }

    // 11: vertical_alignment (enum varint, tag 88)
    _writeTag(out, 11, 0);
    _writeVarint(out, profile.verticalAlignment.index);

    // 6: tray_to_lens_distance in meters (fixed32 float, tag 53)
    _writeTag(out, 6, 5);
    _writeFloat32(out, profile.verticalCenterMm / 1000.0);

    // 7: distortion_coefficients packed [k1, k2(, k3)] (tag 58)
    final hasK3 = profile.edgeDistortion.abs() > 1e-4;
    _writeTag(out, 7, 2);
    _writeVarint(out, hasK3 ? 12 : 8);
    _writeFloat32(out, profile.innerDistortion);
    _writeFloat32(out, profile.outerDistortion);
    if (hasK3) {
      _writeFloat32(out, profile.edgeDistortion);
    }

    // 10: has_magnet (bool varint, tag 80)
    _writeTag(out, 10, 0);
    _writeVarint(out, profile.hasMagnet ? 1 : 0);

    // 12: primary_button (enum varint, tag 96)
    _writeTag(out, 12, 0);
    _writeVarint(out, profile.primaryButton.index);

    final token = base64Url.encode(out.toBytes()).replaceAll('=', '');
    return '$baseUrl$token';
  }

  static VrViewerProfile decodeUri(String rawInput) {
    final token = _extractPayloadToken(rawInput);
    if (token.isEmpty) {
      throw const FormatException('Пустая строка Cardboard QR/URI.');
    }

    final normalized = token.replaceAll('+', '-').replaceAll('/', '_');
    final padLen = (4 - (normalized.length % 4)) % 4;
    final Uint8List bytes;
    try {
      bytes = base64Url.decode(normalized + '=' * padLen);
    } catch (e) {
      throw FormatException('Некорректный base64url формат: $e');
    }

    String vendor = 'Cardboard QR';
    String model = 'Imported Viewer';
    double screenToLensMm = 42.0;
    double lensSepMm = 63.0;
    double fovDeg = 95.0;
    double trayToLensMm = 35.0;
    VrVerticalAlignment alignment = VrVerticalAlignment.bottom;
    double k1 = 0.34;
    double k2 = 0.55;
    double k3 = 0.0;
    bool hasMagnet = false;
    VrButtonType buttonType = VrButtonType.touch;

    final fovAngles = <double>[];
    final distCoefs = <double>[];

    int offset = 0;
    while (offset < bytes.length) {
      final tagRes = _readVarint(bytes, offset);
      final tag = tagRes.value;
      offset = tagRes.nextOffset;
      final field = tag >> 3;
      final wireType = tag & 0x7;

      // Stop gracefully if proprietary non-standard wire types (e.g. type 7) appear.
      if (wireType != 0 && wireType != 1 && wireType != 2 && wireType != 5) {
        break;
      }

      switch (field) {
        case 1: // vendor
          if (wireType != 2) throw const FormatException('Invalid vendor field');
          final s = _readString(bytes, offset);
          vendor = s.value;
          offset = s.nextOffset;
        case 2: // model
          if (wireType != 2) throw const FormatException('Invalid model field');
          final s = _readString(bytes, offset);
          model = s.value;
          offset = s.nextOffset;
        case 3: // screen_to_lens_distance (m)
          if (wireType != 5) throw const FormatException('Invalid STL field');
          screenToLensMm = (_readFloat32(bytes, offset) * 1000.0).clamp(25.0, 90.0);
          offset += 4;
        case 4: // inter_lens_distance (m)
          if (wireType != 5) throw const FormatException('Invalid ILD field');
          lensSepMm = (_readFloat32(bytes, offset) * 1000.0).clamp(40.0, 85.0);
          offset += 4;
        case 5: // left_eye_field_of_view_angles
          if (wireType == 2) {
            final lenRes = _readVarint(bytes, offset);
            final end = lenRes.nextOffset + lenRes.value;
            offset = lenRes.nextOffset;
            while (offset + 4 <= end && offset + 4 <= bytes.length) {
              fovAngles.add(_readFloat32(bytes, offset));
              offset += 4;
            }
            offset = end.clamp(0, bytes.length);
          } else if (wireType == 5) {
            fovAngles.add(_readFloat32(bytes, offset));
            offset += 4;
          } else {
            offset = _skipField(bytes, offset, wireType);
          }
        case 6: // tray_to_lens_distance (m)
          if (wireType != 5) throw const FormatException('Invalid tray field');
          trayToLensMm = (_readFloat32(bytes, offset) * 1000.0).clamp(10.0, 65.0);
          offset += 4;
        case 7: // distortion_coefficients
          if (wireType == 2) {
            final lenRes = _readVarint(bytes, offset);
            final end = lenRes.nextOffset + lenRes.value;
            offset = lenRes.nextOffset;
            while (offset + 4 <= end && offset + 4 <= bytes.length) {
              distCoefs.add(_readFloat32(bytes, offset));
              offset += 4;
            }
            offset = end.clamp(0, bytes.length);
          } else if (wireType == 5) {
            distCoefs.add(_readFloat32(bytes, offset));
            offset += 4;
          } else {
            offset = _skipField(bytes, offset, wireType);
          }
        case 10: // has_magnet
          if (wireType == 0) {
            final v = _readVarint(bytes, offset);
            hasMagnet = v.value != 0;
            offset = v.nextOffset;
          } else {
            offset = _skipField(bytes, offset, wireType);
          }
        case 11: // vertical_alignment
          if (wireType == 0) {
            final v = _readVarint(bytes, offset);
            if (v.value >= 0 && v.value < VrVerticalAlignment.values.length) {
              alignment = VrVerticalAlignment.values[v.value];
            }
            offset = v.nextOffset;
          } else {
            offset = _skipField(bytes, offset, wireType);
          }
        case 12: // primary_button
          if (wireType == 0) {
            final v = _readVarint(bytes, offset);
            if (v.value >= 0 && v.value < VrButtonType.values.length) {
              buttonType = VrButtonType.values[v.value];
            }
            offset = v.nextOffset;
          } else {
            offset = _skipField(bytes, offset, wireType);
          }
        default:
          offset = _skipField(bytes, offset, wireType);
      }
    }

    if (fovAngles.length >= 2) {
      fovDeg = (fovAngles[0] + fovAngles[1]).clamp(45.0, 140.0);
    } else if (fovAngles.length == 1) {
      fovDeg = (fovAngles[0] * 2.0).clamp(45.0, 140.0);
    }
    if (distCoefs.isNotEmpty) {
      k1 = distCoefs[0].clamp(-0.5, 1.5);
    }
    if (distCoefs.length >= 2) {
      k2 = distCoefs[1].clamp(-0.5, 2.0);
    }
    if (distCoefs.length >= 3) {
      k3 = distCoefs[2].clamp(-6.0, 6.0);
    }

    final cleanName = model.trim().isEmpty ? 'QR Viewer' : model.trim();
    final cleanVendor = vendor.trim().isEmpty ? 'Cardboard QR' : vendor.trim();
    final id = 'qr_${DateTime.now().millisecondsSinceEpoch}';

    return VrViewerProfile(
      id: id,
      name: cleanName,
      vendor: cleanVendor,
      iconKey: 'qrcode',
      category: VrViewerCategory.importedQr,
      lensSeparationMm: lensSepMm,
      verticalAlignment: alignment,
      verticalCenterMm: trayToLensMm,
      screenToLensMm: screenToLensMm,
      innerDistortion: k1,
      outerDistortion: k2,
      edgeDistortion: k3,
      fovDeg: fovDeg,
      hasMagnet: hasMagnet,
      primaryButton: buttonType,
    );
  }

  static String _extractPayloadToken(String rawInput) {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) return '';
    final uri = Uri.tryParse(trimmed);
    if (uri != null && uri.queryParameters.containsKey('p')) {
      return (uri.queryParameters['p'] ?? '').trim();
    }
    final idx = trimmed.indexOf('p=');
    if (idx >= 0) {
      final after = trimmed.substring(idx + 2);
      final amp = after.indexOf('&');
      return (amp >= 0 ? after.substring(0, amp) : after).trim();
    }
    return trimmed;
  }

  static void _writeTag(BytesBuilder out, int field, int wireType) {
    _writeVarint(out, (field << 3) | wireType);
  }

  static void _writeVarint(BytesBuilder out, int value) {
    int v = value;
    while (v >= 0x80) {
      out.addByte((v & 0x7F) | 0x80);
      v >>= 7;
    }
    out.addByte(v);
  }

  static void _writeString(BytesBuilder out, String value) {
    final encoded = utf8.encode(value);
    _writeVarint(out, encoded.length);
    out.add(encoded);
  }

  static void _writeFloat32(BytesBuilder out, double value) {
    final bd = ByteData(4)..setFloat32(0, value, Endian.little);
    out.add(bd.buffer.asUint8List());
  }

  static ({int value, int nextOffset}) _readVarint(Uint8List bytes, int start) {
    int result = 0;
    int shift = 0;
    int pos = start;
    while (pos < bytes.length) {
      final b = bytes[pos++];
      result |= (b & 0x7F) << shift;
      if ((b & 0x80) == 0) {
        return (value: result, nextOffset: pos);
      }
      shift += 7;
      if (shift > 35) throw const FormatException('Protobuf varint overflow');
    }
    throw const FormatException('Unexpected end of protobuf varint');
  }

  static ({String value, int nextOffset}) _readString(Uint8List bytes, int start) {
    final lenRes = _readVarint(bytes, start);
    final end = lenRes.nextOffset + lenRes.value;
    if (end > bytes.length) {
      throw const FormatException('Unexpected end of protobuf string');
    }
    return (
      value: utf8.decode(bytes.sublist(lenRes.nextOffset, end), allowMalformed: true),
      nextOffset: end,
    );
  }

  static double _readFloat32(Uint8List bytes, int start) {
    if (start + 4 > bytes.length) {
      throw const FormatException('Unexpected end of protobuf float32');
    }
    return ByteData.sublistView(bytes, start, start + 4)
        .getFloat32(0, Endian.little);
  }

  static int _skipField(Uint8List bytes, int start, int wireType) {
    switch (wireType) {
      case 0:
        return _readVarint(bytes, start).nextOffset;
      case 1:
        return (start + 8).clamp(0, bytes.length);
      case 2:
        final lenRes = _readVarint(bytes, start);
        return (lenRes.nextOffset + lenRes.value).clamp(0, bytes.length);
      case 5:
        return (start + 4).clamp(0, bytes.length);
      default:
        return bytes.length;
    }
  }
}