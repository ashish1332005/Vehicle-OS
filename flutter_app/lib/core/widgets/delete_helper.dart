import 'package:flutter/material.dart';
import '../services/api_client.dart';
import '../theme/app_colors.dart';
import 'confirm_dialog.dart';

/// Soft-deletes a record by moving it into the Trash Backup collection,
/// then shows an instant Snackbar with an UNDO button.
Future<bool> deleteWithBackup(
  BuildContext context, {
  required String apiPath,
  required String entityType,
  required String originalId,
  required String label,
  Future<void> Function()? onSuccess,
}) async {
  final ok = await showConfirmDialog(
    context,
    title: 'डिलीट बैकअप में भेजें?',
    message: '"$label" को हटाकर डिलीट बैकअप (ट्रैश) में सेव किया जाएगा।\nआप बाद में कभी भी वापस ला (Restore) सकते हैं।',
    confirmText: 'डिलीट करें',
    cancelText: 'रद्द',
    confirmColor: AppColors.danger,
  );
  if (!ok) return false;

  try {
    await ApiClient.delete(apiPath);
    if (onSuccess != null) await onSuccess();
    if (context.mounted) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 6),
          backgroundColor: AppColors.darkNavy,
          content: Text('"$label" डिलीट बैकअप में सेव हो गया'),
          action: SnackBarAction(
            label: 'वापस लाएं',
            textColor: AppColors.primary,
            onPressed: () async {
              try {
                await ApiClient.post('/trash/restore-by-original', body: {
                  'entityType': entityType,
                  'originalId': originalId,
                });
                if (onSuccess != null) await onSuccess();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('डेटा वापस आ गया!'),
                      backgroundColor: AppColors.success,
                    ),
                  );
                }
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(e.toString()), backgroundColor: AppColors.danger),
                  );
                }
              }
            },
          ),
        ),
      );
    }
    return true;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: AppColors.danger),
      );
    }
    return false;
  }
}
