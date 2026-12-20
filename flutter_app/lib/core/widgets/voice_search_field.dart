import 'package:flutter/material.dart';
import '../services/voice_service.dart';
import '../theme/app_colors.dart';

class VoiceSearchField extends StatefulWidget {
  final TextEditingController controller;
  final String hintText;
  final String language;
  final ValueChanged<String>? onChanged;

  const VoiceSearchField({
    super.key,
    required this.controller,
    required this.hintText,
    this.language = 'hi',
    this.onChanged,
  });

  @override
  State<VoiceSearchField> createState() => _VoiceSearchFieldState();
}

class _VoiceSearchFieldState extends State<VoiceSearchField> {
  bool _listening = false;

  Future<void> _toggleVoice() async {
    if (_listening) {
      await VoiceService.stopListening();
      setState(() => _listening = false);
      return;
    }
    setState(() => _listening = true);
    await VoiceService.listenOnce(
      language: widget.language,
      onResult: (text) {
        widget.controller.text = text;
        widget.onChanged?.call(text);
        if (mounted) setState(() => _listening = false);
      },
      onError: (_) {
        if (mounted) setState(() => _listening = false);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: widget.controller,
      onChanged: widget.onChanged,
      style: const TextStyle(fontSize: 16),
      decoration: InputDecoration(
        hintText: widget.hintText,
        prefixIcon: const Icon(Icons.search, color: AppColors.textSecondary),
        suffixIcon: IconButton(
          tooltip: 'Voice Search',
          onPressed: _toggleVoice,
          icon: Icon(
            _listening ? Icons.mic : Icons.mic_none,
            color: _listening ? AppColors.danger : AppColors.primary,
          ),
        ),
      ),
    );
  }
}
