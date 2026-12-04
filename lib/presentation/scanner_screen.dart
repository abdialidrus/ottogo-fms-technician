import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

class ScannerScreen extends StatefulWidget {
  const ScannerScreen({super.key});
  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen> {
  bool _returning = false;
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
    final controller = TextEditingController();
    final value = await showDialog<String>(context: context, builder: (dialogContext) =>
      AlertDialog(title: const Text('Identitas perangkat'),
        content: TextField(controller: controller, autofocus: true,
          decoration: const InputDecoration(labelText: 'External ID / barcode')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const Text('Gunakan')),
        ]));
    // The dialog may still animate after its result resolves.
    WidgetsBinding.instance.addPostFrameCallback((_) => controller.dispose());
    if (value != null) _return(value);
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
    body: Column(children: [
      Expanded(child: MobileScanner(controller: _controller, onDetect: (capture) {
        for (final barcode in capture.barcodes) {
          final value = barcode.rawValue;
          if (value != null && value.trim().isNotEmpty) { _return(value); break; }
        }
      }, errorBuilder: (context, error) => const Center(child: Padding(
        padding: EdgeInsets.all(24), child: Text('Kamera tidak tersedia. Gunakan input manual.'))))),
      SafeArea(top: false, child: Padding(padding: const EdgeInsets.all(16), child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Gunakan label sintetis untuk demonstrasi. Hasil scan hanya mengisi identitas, bukan verifikasi perangkat.'),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: _manual, child: const Text('Input manual')),
        ]))),
    ]),
  );
}
