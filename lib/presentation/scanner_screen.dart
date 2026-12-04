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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Scan perangkat'),
      actions: [IconButton(onPressed: () async {
        try { await _controller.toggleTorch(); } catch (_) {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Lampu kamera tidak tersedia.')));
        }
      }, tooltip: 'Lampu kamera', icon: const Icon(Icons.flashlight_on))]),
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
      }, errorBuilder: (context, error) => const Center(child: Padding(
        padding: EdgeInsets.all(24), child: Text('Kamera tidak tersedia. Gunakan input manual.'))))),
      ConstrainedBox(constraints: BoxConstraints(maxHeight: bounds.maxHeight * .45),
        child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Gunakan label sintetis untuk demonstrasi. Hasil scan hanya mengisi identitas, bukan verifikasi perangkat.'),
          if (_warning == CaptureDisposition.ambiguous)
            const Text('Beberapa barcode terbaca. Arahkan kamera ke satu label saja.'),
          if (_warning == CaptureDisposition.invalid)
            const Text('Identifier tidak valid. Scan ulang atau gunakan input manual.'),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: _manual, child: const Text('Input manual')),
        ]))),
    ])))),
  );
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
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Identitas perangkat'),
    content: TextField(controller: _text, autofocus: true,
      onChanged: (_) => setState(() {}),
      maxLength: 256,
      decoration: const InputDecoration(labelText: 'External ID / barcode')),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Batal')),
      FilledButton(onPressed: normalizeScanInput(_text.text) == null ? null : () =>
        Navigator.of(context).pop(normalizeScanInput(_text.text)), child: const Text('Gunakan')),
    ]);
}
