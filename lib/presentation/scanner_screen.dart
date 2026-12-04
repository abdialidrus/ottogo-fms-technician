import '../l10n/generated/app_localizations.dart';
import '../core/design_system/components/app_message.dart';
import '../core/design_system/theme/app_semantic_colors.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../features/scanner/domain/scan_resolution.dart';
import 'adaptive_layout.dart';

class ScannerScreen extends StatefulWidget {
  const ScannerScreen({super.key});
  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen> {
  bool _returning = false;
  bool _manualOpen = false;
  CaptureDisposition? _warning;
  final _controller = MobileScannerController();
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _return(String value) {
    final id = normalizeScanInput(value);
    if (_returning || !mounted || id == null ||
        ModalRoute.of(context)?.isCurrent != true) return;
    _returning = true;
    Navigator.of(context).pop(id);
  }

  Future<void> _manual() async {
    if (_manualOpen || _returning) return;
    _manualOpen = true;
    try {
      final value = await showDialog<String>(context: context,
        builder: (_) => const _ManualIdentifierDialog());
      if (value != null) _return(value);
    } finally {
      _manualOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    return Scaffold(
    appBar: AppBar(title: Text(strings.scanDevice),
      actions: [IconButton(onPressed: () async {
        try { await _controller.toggleTorch(); } catch (_) {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(AppLocalizations.of(this.context).torchUnavailable)));
        }
      }, tooltip: strings.torch, icon: const Icon(Icons.flashlight_on))]),
    body: SafeArea(child: AdaptiveContent(maxWidth: TechnicianLayout.cameraMaxWidth,
      child: LayoutBuilder(builder: (context, bounds) => Column(children: [
      Expanded(child: MobileScanner(controller: _controller, onDetect: (capture) {
        if (_manualOpen || _returning) return;
        final result = resolveCapture(capture.barcodes.map((b) => b.rawValue));
        if (result.disposition == CaptureDisposition.single) {
          _return(result.identifier!);
        } else if (mounted && result.disposition != CaptureDisposition.empty &&
            _warning != result.disposition) {
          setState(() => _warning = result.disposition);
        }
      }, errorBuilder: (context, error) => Center(child: SingleChildScrollView(child: Padding(
        padding: const EdgeInsets.all(24), child: AppMessage(message: strings.cameraUnavailable,
          tone: AppTone.warning, icon: Icons.videocam_off_outlined)))))),
      ConstrainedBox(constraints: BoxConstraints(maxHeight: bounds.maxHeight * .45),
        child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(strings.scannerNotice),
          if (_warning == CaptureDisposition.ambiguous)
            AppMessage(message: strings.multipleBarcodes, tone: AppTone.warning, icon: Icons.warning_amber),
          if (_warning == CaptureDisposition.invalid)
            AppMessage(message: strings.invalidScanInput, tone: AppTone.warning, icon: Icons.warning_amber),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: _manual, child: Text(strings.manualInput)),
        ]))),
    ])))),
    );
  }
}

class _ManualIdentifierDialog extends StatefulWidget {
  const _ManualIdentifierDialog();
  @override
  State<_ManualIdentifierDialog> createState() => _ManualIdentifierDialogState();
}
class _ManualIdentifierDialogState extends State<_ManualIdentifierDialog> {
  final _text = TextEditingController();
  @override
  void dispose() { _text.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    return AlertDialog(
    scrollable: true,
    title: Text(strings.deviceIdentity),
    content: TextField(controller: _text, autofocus: true,
      onChanged: (_) => setState(() {}),
      maxLength: 256,
      decoration: InputDecoration(labelText: strings.externalIdBarcode)),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(strings.cancel)),
      FilledButton(onPressed: normalizeScanInput(_text.text) == null ? null : () =>
        Navigator.of(context).pop(normalizeScanInput(_text.text)), child: Text(strings.useIdentifier)),
    ]);
  }
}
