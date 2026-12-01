import 'dart:typed_data';
import 'package:image/image.dart' as img;

/// Cuts and normalizes any uploaded worker profile/ID photo into a uniform
/// 4:5 portrait ratio (480x600 px JPEG) suitable for PAN-sized ID cards.
class WorkerPhotoCropService {
  static const double idPhotoAspectRatio = 0.80; // 4:5 portrait ratio
  static const int targetWidth = 480;
  static const int targetHeight = 600;

  /// Center-crops [sourceBytes] (preserving upper-center head framing on tall images)
  /// to the uniform [idPhotoAspectRatio] (4:5) and resizes to 480x600 JPEG.
  ///
  /// If [sourceBytes] cannot be decoded cleanly, returns [sourceBytes] unchanged.
  static Uint8List cropToIdCardRatio(Uint8List sourceBytes) {
    if (sourceBytes.isEmpty) return sourceBytes;
    try {
      final decoded = img.decodeImage(sourceBytes);
      if (decoded == null || decoded.width <= 0 || decoded.height <= 0) {
        return sourceBytes;
      }

      final oriented = img.bakeOrientation(decoded);
      final srcW = oriented.width;
      final srcH = oriented.height;
      final srcRatio = srcW / srcH;

      int cropX = 0;
      int cropY = 0;
      int cropW = srcW;
      int cropH = srcH;

      if ((srcRatio - idPhotoAspectRatio).abs() > 0.005) {
        if (srcRatio > idPhotoAspectRatio) {
          // Wider than 4:5 -> trim sides symmetrically
          cropH = srcH;
          cropW = (srcH * idPhotoAspectRatio).round().clamp(1, srcW);
          cropX = ((srcW - cropW) / 2).round().clamp(0, srcW - cropW);
          cropY = 0;
        } else {
          // Taller than 4:5 -> trim top/bottom with upper-center portrait bias
          cropW = srcW;
          cropH = (srcW / idPhotoAspectRatio).round().clamp(1, srcH);
          cropX = 0;
          cropY = ((srcH - cropH) * 0.25).round().clamp(0, srcH - cropH);
        }
      }

      final cropped = img.copyCrop(
        oriented,
        x: cropX,
        y: cropY,
        width: cropW,
        height: cropH,
      );

      final resized = (cropped.width != targetWidth || cropped.height != targetHeight)
          ? img.copyResize(
              cropped,
              width: targetWidth,
              height: targetHeight,
              interpolation: img.Interpolation.linear,
            )
          : cropped;

      return Uint8List.fromList(img.encodeJpg(resized, quality: 88));
    } catch (_) {
      return sourceBytes;
    }
  }
}
