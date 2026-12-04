import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'adaptive_layout.dart';

class ScannerScreen extends StatefulWidget {
  const ScannerScreen({super.key});
  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen> {
  bool _returning = false;
  bool _manualOpen = false;
  final _controller = MobileScannerController();
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _return(String value) {
    if (_returning || value.trim().isEmpty || !mounted) return;
    _returning = true;
    Navigator.of(context).pop(value.trim());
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
        for (final barcode in capture.barcodes) {
          final value = barcode.rawValue;
          if (value != null && value.trim().isNotEmpty) { _return(value); break; }
        }
      }, errorBuilder: (context, error) => const Center(child: Padding(
        padding: EdgeInsets.all(24), child: Text('Kamera tidak tersedia. Gunakan input manual.'))))),
      ConstrainedBox(constraints: BoxConstraints(maxHeight: bounds.maxHeight * .45),
        child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Gunakan label sintetis untuk demonstrasi. Hasil scan hanya mengisi identitas, bukan verifikasi perangkat.'),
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
      decoration: const InputDecoration(labelText: 'External ID / barcode')),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Batal')),
      FilledButton(onPressed: _text.text.trim().isEmpty ? null : () =>
        Navigator.of(context).pop(_text.text.trim()), child: const Text('Gunakan')),
    ]);
}
