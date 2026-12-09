import 'package:flutter/material.dart';

import '../../../domain/vehicle.dart';
import '../../../l10n/field_labels.dart';
import '../../../l10n/generated/app_localizations.dart';

/// Explicit full-field proposal. Missing observed values are never invented.
final class DemoMeterUpdateDialog extends StatefulWidget {
  const DemoMeterUpdateDialog({required this.vehicle, super.key});
  final Vehicle vehicle;
  @override
  State<DemoMeterUpdateDialog> createState() => _DemoMeterUpdateDialogState();
}

class _DemoMeterUpdateDialogState extends State<DemoMeterUpdateDialog> {
  final _form = GlobalKey<FormState>();
  final _fields = List.generate(4, (_) => TextEditingController());
  final _source = TextEditingController();

  double? _parse(String? raw) {
    final value = double.tryParse((raw ?? '').trim().replaceAll(',', '.'));
    return value != null && value.isFinite && value >= 0 ? value : null;
  }

  @override
  void dispose() {
    for (final field in _fields) {
      field.dispose();
    }
    _source.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final meter = widget.vehicle.meter;
    final language = Localizations.localeOf(context).languageCode;
    final labels = [s.demoHourmeter, s.demoOdometerBase, s.demoHourmeterBase, s.demoOdometer];
    final baseline = [meter.hourMeter, meter.odometerBaseKm, meter.hourMeterBase,
      meter.currentOdometerKm];
    return AlertDialog(scrollable: true, title: Text(s.demoMeterUpdate),
      content: Form(key: _form, child: Column(mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.vehicle.plateNumber ?? widget.vehicle.id),
          Text(s.demoMeterUpdateNotice),
          const SizedBox(height: 12),
          for (var i = 0; i < labels.length; i++) ...[
            TextFormField(controller: _fields[i],
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: labels[i],
                helperText: '${s.demoBaseline}: ${baseline[i] == null ? '—' : measurementLabel(baseline[i]!, language)}'),
              validator: (raw) => _parse(raw) == null ? s.fuelInvalidNumber : null),
            const SizedBox(height: 12),
          ],
          TextFormField(controller: _source, maxLength: 64,
            decoration: InputDecoration(labelText: s.demoOdometerSource,
              helperText: '${s.demoBaseline}: ${meter.odometerSource ?? '—'}'),
            validator: (raw) => (raw ?? '').trim().isEmpty ? s.demoMeterSourceRequired : null),
        ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.cancel)),
        FilledButton(onPressed: () {
          if (!_form.currentState!.validate()) return;
          Navigator.pop(context, MeterUpdateRequest(
            hourMeter: _parse(_fields[0].text)!,
            odometerBaseKm: _parse(_fields[1].text)!,
            hourMeterBase: _parse(_fields[2].text)!,
            currentOdometerKm: _parse(_fields[3].text)!,
            odometerSource: _source.text.trim()));
        }, child: Text(s.demoRecordIntent)),
      ]);
  }
}
