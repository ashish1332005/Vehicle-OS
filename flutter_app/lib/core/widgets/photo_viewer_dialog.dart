import 'package:flutter/material.dart';
import '../constants/api_config.dart';

/// Reliable, First-Click-Working Full-Screen Photo Viewer Dialog.
/// Fixes the Flutter Dialog 0x0 intrinsic collapse bug where uncached network images
/// appeared blank on the first tap and only displayed on the second tap.
Future<void> showFullPhotoDialog(
  BuildContext context,
  String rawUrl, {
  String title = 'बिल / फोटो',
}) async {
  final trimmed = rawUrl.trim();
  if (trimmed.isEmpty) return;
  final url = (trimmed.startsWith('http://') || trimmed.startsWith('https://'))
      ? trimmed
      : '${ApiConfig.baseUrl}$trimmed';

  await showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) {
      int reloadKey = 0;
      final size = MediaQuery.of(ctx).size;
      return StatefulBuilder(
        builder: (ctx, setD) => Dialog(
          backgroundColor: Colors.black,
          insetPadding: const EdgeInsets.all(12),
          child: SizedBox(
            width: size.width * 0.94,
            height: size.height * 0.78,
            child: Column(
              children: [
                Container(
                  color: Colors.black87,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15),
                        ),
                      ),
                      IconButton(
                        tooltip: 'रिफ्रेश',
                        icon: const Icon(Icons.refresh, color: Colors.white70),
                        onPressed: () => setD(() => reloadKey++),
                      ),
                      IconButton(
                        tooltip: 'बंद करें',
                        icon: const Icon(Icons.close, color: Colors.white, size: 26),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: InteractiveViewer(
                    minScale: 0.8,
                    maxScale: 4.5,
                    child: Center(
                      child: Image.network(
                        reloadKey == 0 ? url : '$url${url.contains('?') ? '&' : '?'}r=$reloadKey',
                        fit: BoxFit.contain,
                        gaplessPlayback: true,
                        loadingBuilder: (_, child, progress) {
                          if (progress == null) return child;
                          final pct = progress.expectedTotalBytes != null
                              ? progress.cumulativeBytesLoaded / progress.expectedTotalBytes!
                              : null;
                          return Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                CircularProgressIndicator(value: pct, color: Colors.amber),
                                const SizedBox(height: 12),
                                const Text('फ़ोटो लोड हो रही है...', style: TextStyle(color: Colors.white70, fontSize: 13)),
                              ],
                            ),
                          );
                        },
                        errorBuilder: (_, __, ___) => Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.broken_image_outlined, color: Colors.white54, size: 54),
                              const SizedBox(height: 10),
                              const Text('फ़ोटो लोड नहीं हुई', style: TextStyle(color: Colors.white70)),
                              const SizedBox(height: 10),
                              ElevatedButton.icon(
                                icon: const Icon(Icons.refresh, size: 18),
                                label: const Text('फिर से लोड करें'),
                                onPressed: () => setD(() => reloadKey++),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
