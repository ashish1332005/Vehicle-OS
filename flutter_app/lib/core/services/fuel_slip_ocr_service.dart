import 'dart:io';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

class FuelSlipOcrResult {
  final double? amount;
  final double? litres;
  final double? rate;
  final String? billNo;
  final String rawText;

  const FuelSlipOcrResult({
    this.amount,
    this.litres,
    this.rate,
    this.billNo,
    this.rawText = '',
  });

  bool get hasAnyData => amount != null || litres != null || billNo != null;
}

/// Offline Google ML Kit OCR parser for IndianOil / HPCL / BPCL / Nayara thermal diesel slips.
class FuelSlipOcrService {
  FuelSlipOcrService._();

  static final RegExp _billNoRx = RegExp(
    r'(?:bill|receipt|inv(?:oice)?|slip|txn)\s*(?:no\.?|num|#)?\s*[:=\-]?\s*([A-Z0-9][A-Z0-9\-\/]{2,20})',
    caseSensitive: false,
  );

  static final RegExp _amountRx = RegExp(
    r'(?:sale|amount|amt|total|net\s*amt|payable)\s*[:=\-]?\s*(?:rs\.?|inr|₹)?\s*([0-9]{2,7}(?:\.[0-9]{1,2})?)',
    caseSensitive: false,
  );

  static final RegExp _litresRx = RegExp(
    r'(?:volume|vol|qty|quantity|litres?|ltrs?)\s*[:=\-]?\s*([0-9]{1,5}(?:\.[0-9]{1,3})?)\s*(?:l|ltr|ltrs|lit)?',
    caseSensitive: false,
  );

  static final RegExp _litresFallbackRx = RegExp(
    r'([0-9]{1,4}\.[0-9]{1,3})\s*l\b',
    caseSensitive: false,
  );

  static final RegExp _rateRx = RegExp(
    r'(?:rate|price|rs\s*\/\s*l)\s*[:=\-]?\s*(?:rs\.?|inr|₹)?\s*([0-9]{2,3}(?:\.[0-9]{1,2})?)',
    caseSensitive: false,
  );

  static Future<FuelSlipOcrResult> scanFile(File file) async {
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final inputImage = InputImage.fromFilePath(file.path);
      final recognized = await recognizer.processImage(inputImage);
      return parseReceiptText(recognized.text);
    } catch (_) {
      return const FuelSlipOcrResult();
    } finally {
      try {
        await recognizer.close();
      } catch (_) {}
    }
  }

  static FuelSlipOcrResult parseReceiptText(String rawText) {
    final text = rawText.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

    final billNoMatch = _billNoRx.firstMatch(text);
    final billNo = billNoMatch?.group(1)?.trim();

    double? amount;
    final amountMatch = _amountRx.firstMatch(text);
    if (amountMatch != null) {
      amount = double.tryParse(amountMatch.group(1) ?? '');
    }

    double? litres;
    final litresMatch = _litresRx.firstMatch(text) ?? _litresFallbackRx.firstMatch(text);
    if (litresMatch != null) {
      litres = double.tryParse(litresMatch.group(1) ?? '');
    }

    double? rate;
    final rateMatch = _rateRx.firstMatch(text);
    if (rateMatch != null) {
      rate = double.tryParse(rateMatch.group(1) ?? '');
    }

    // Cross-fill missing value when 2 of 3 fields are recognized
    if (amount == null && litres != null && rate != null) {
      amount = double.parse((litres * rate).toStringAsFixed(2));
    } else if (litres == null && amount != null && rate != null && rate > 50 && rate < 150) {
      litres = double.parse((amount / rate).toStringAsFixed(2));
    } else if (rate == null && amount != null && litres != null && litres > 0) {
      rate = double.parse((amount / litres).toStringAsFixed(2));
    }

    return FuelSlipOcrResult(
      amount: amount,
      litres: litres,
      rate: rate,
      billNo: billNo,
      rawText: text,
    );
  }
}
