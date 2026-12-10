import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../domain/fuel_calibration.dart';
import '../domain/work_session.dart' show CalibrationPoint;
import 'adaptive_layout.dart';
import 'calibration_chart.dart';
import '../l10n/generated/app_localizations.dart';
import '../l10n/field_labels.dart';
import '../l10n/app_formats.dart';
import '../core/design_system/components/app_message.dart';
import '../core/design_system/components/app_section_header.dart';
import '../core/design_system/theme/app_semantic_colors.dart';

/// Standalone controlled editor. The caller owns draft lifetime, authorization
/// and persistence. No API calls or claim of durable storage.
class FuelCalibrationWorkspace extends StatelessWidget {
  const FuelCalibrationWorkspace({super.key,required this.draft,required this.onChanged,
    this.enabled=true,this.onEditRequested,this.onDiscardRequested,this.header});
  final FuelCalibrationDraft draft;
  final ValueChanged<FuelCalibrationDraft> onChanged;
  final bool enabled;
  final Widget? header;
  final ValueChanged<FuelPointDraft>? onEditRequested;
  final ValueChanged<String>? onDiscardRequested;

  void _discard(String id) {
    final callback=onDiscardRequested;
    if(callback!=null) { callback(id); } else { onChanged(draft.discardLocal(id)); }
  }

  Future<void> _edit(BuildContext context,{FuelCalibrationPoint? point,FuelPointDraft? prior}) async {
    final measurement=prior?.measurement ??
      (point==null?null:FuelPointMeasurement(mv:point.mv,liters:point.liters));
    final result=await showDialog<FuelPointMeasurement>(context:context,
      builder:(_)=>_MeasurementDialog(initial:measurement));
    if(!context.mounted || result==null) return;
    final edit=FuelPointDraft(localId:prior?.localId ?? const Uuid().v4(),
      existingPointId:point?.id ?? prior?.existingPointId,measurement:result);
    final callback=onEditRequested;
    if(callback!=null) { callback(edit); } else { onChanged(draft.upsert(edit)); }
  }

  @override
  Widget build(BuildContext context) {
    final strings=AppLocalizations.of(context);
    final locale=Localizations.localeOf(context);
    final c=draft.original.calibration;
    final editable=enabled && c.active && c.vehicle.active;
    final existingEdits={for(final e in draft.edits) if(e.existingPointId!=null)e.existingPointId!:e};
    final additions=draft.edits.where((e)=>e.existingPointId==null).toList();
    final warnings=fuelDraftWarningCodes(draft);
    final chartPoints=[
      for(final p in draft.original.points) if(p.active)
        CalibrationPoint(volume:existingEdits[p.id]?.measurement.liters ?? p.liters,
          reading:(existingEdits[p.id]?.measurement.mv ?? p.mv).toDouble()),
      for(final e in additions) CalibrationPoint(volume:e.measurement.liters,reading:e.measurement.mv.toDouble()),
    ];
    final editor=Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      AppSectionHeader(title:strings.fuelPoints),
      Text(strings.fuelNoDelete),
      if(draft.original.points.isEmpty && additions.isEmpty) Text(strings.fuelEmpty),
      for(final p in draft.original.points) _PointCard(
        label:p.active?(existingEdits.containsKey(p.id)?strings.fuelCorrection:strings.fuelBackendPoint):strings.fuelInactivePoint,
        mv:existingEdits[p.id]?.measurement.mv ?? p.mv,
        liters:existingEdits[p.id]?.measurement.liters ?? p.liters,
        original:existingEdits.containsKey(p.id)?FuelPointMeasurement(mv:p.mv,liters:p.liters):null,
        onEdit:editable && p.active?()=>_edit(context,point:p,prior:existingEdits[p.id]):null,
        onDiscard:editable && existingEdits.containsKey(p.id)?
          ()=>_discard(existingEdits[p.id]!.localId):null),
      for(final e in additions) _PointCard(label:strings.fuelNewPoint,mv:e.measurement.mv,
        liters:e.measurement.liters,onEdit:editable?()=>_edit(context,prior:e):null,
        onDiscard:editable?()=>_discard(e.localId):null),
      const SizedBox(height:8),
      FilledButton.icon(onPressed:editable?()=>_edit(context):null,
        icon:const Icon(Icons.add),label:Text(strings.fuelAddLocal)),
    ]);
    final chart=Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      AppSectionHeader(title:strings.fuelChart),
      Text(strings.fuelChartNotice),
      _FuelComparisonChart(original:[for(final p in draft.original.points) if(p.active)
        CalibrationPoint(volume:p.liters,reading:p.mv.toDouble())], proposed:chartPoints),
      for(final warning in warnings) Padding(padding:const EdgeInsets.only(top:8),child:AppMessage(message:fuelWarningLabel(warning, strings),tone:AppTone.warning,icon:Icons.warning_amber)),
    ]);
    return AdaptiveContent(child:ListView(padding:const EdgeInsets.all(16),children:[
      AppSectionHeader(title:strings.fuelHeading),
      Text(c.vehicle.plateNumber ?? c.vehicleId),
      if(c.vehicle.name!=null) Text(c.vehicle.name!),
      Text(strings.fuelCapacity(measurementLabel(c.tankCapacityL,locale.languageCode))),
      Text(strings.fuelChanges(AppFormats.count(draft.additions.length,locale),AppFormats.count(draft.corrections.length,locale))),
      Text(strings.fuelLocalNotice),
      if(!c.active || !c.vehicle.active) Text(strings.fuelInactive),
      if(!enabled) Text(strings.fuelBusy),
      if(header!=null) header!,
      const SizedBox(height:16),
      LayoutBuilder(builder:(context,constraints){
        final wide=constraints.maxWidth>=760 && MediaQuery.textScalerOf(context).scale(16)/16<=1.5;
        return wide?Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Expanded(child:editor),const SizedBox(width:24),Expanded(child:chart),
        ]):Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          chart,const SizedBox(height:24),editor,
        ]);
      }),
    ]));
  }
}

/// Select observed or proposed points; no curve interpolation.
class _FuelComparisonChart extends StatefulWidget {
  const _FuelComparisonChart({required this.original, required this.proposed});
  final List<CalibrationPoint> original, proposed;
  @override
  State<_FuelComparisonChart> createState() => _FuelComparisonChartState();
}
class _FuelComparisonChartState extends State<_FuelComparisonChart> {
  bool _original = false;
  int? _selected;
  @override
  void didUpdateWidget(covariant _FuelComparisonChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    _selected = null;
  }
  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final language = Localizations.localeOf(context).languageCode;
    final points = _original ? widget.original : widget.proposed;
    final selected = _selected != null && _selected! < points.length ? points[_selected!] : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 8, children: [
        ChoiceChip(label: Text(s.fuelOriginalValues), selected: _original,
          onSelected: (_) => setState(() { _original = true; _selected = null; })),
        ChoiceChip(label: Text(s.fuelProposedValues), selected: !_original,
          onSelected: (_) => setState(() { _original = false; _selected = null; })),
      ]),
      CalibrationChart(points: points, readingUnit: 'mV',
        axisPoints: [...widget.original, ...widget.proposed], selectedPoint: selected),
      if (points.isNotEmpty)
        DropdownButton<int>(isExpanded: true, value: _selected,
          hint: Text(s.fuelInspectPoint),
          items: [for (var i = 0; i < points.length; i++)
            DropdownMenuItem(value: i, child: Text(s.fuelPointValues(
              measurementLabel(points[i].reading, language),
              measurementLabel(points[i].volume, language)),
              overflow: TextOverflow.ellipsis))],
          onChanged: (value) => setState(() => _selected = value)),
      if (selected != null)
        Text(s.fuelPointValues(measurementLabel(selected.reading, language),
          measurementLabel(selected.volume, language))),
    ]);
  }
}

class _PointCard extends StatelessWidget {
  const _PointCard({required this.label,required this.mv,required this.liters,this.original,this.onEdit,this.onDiscard});
  final FuelPointMeasurement? original;
  final String label;
  final num mv;
  final double liters;
  final VoidCallback? onEdit,onDiscard;
  @override
  Widget build(BuildContext context){
    final strings=AppLocalizations.of(context);
    final language=Localizations.localeOf(context).languageCode;
    return Card(child:Padding(padding:const EdgeInsets.all(12),
    child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text(label,style:Theme.of(context).textTheme.labelLarge),
      if(original case final before?) ...[
        Text(strings.fuelOriginalValues),
        Text(strings.fuelPointValues(measurementLabel(before.mv,language),measurementLabel(before.liters,language))),
        Text(strings.fuelProposedValues),
      ],
      Text(strings.fuelPointValues(measurementLabel(mv,language),measurementLabel(liters,language))),
      if(onEdit!=null || onDiscard!=null) Wrap(spacing:8,runSpacing:4,children:[
        if(onEdit!=null) TextButton(onPressed:onEdit,style:TextButton.styleFrom(minimumSize:const Size(48,48)),
          child:Text(strings.fuelEdit)),
        if(onDiscard!=null) TextButton(onPressed:onDiscard,style:TextButton.styleFrom(minimumSize:const Size(48,48)),
          child:Text(strings.fuelDiscard)),
      ]),
    ])));
  }
}

class _MeasurementDialog extends StatefulWidget {
  const _MeasurementDialog({this.initial});
  final FuelPointMeasurement? initial;
  @override
  State<_MeasurementDialog> createState()=>_MeasurementDialogState();
}
class _MeasurementDialogState extends State<_MeasurementDialog> {
  final _form=GlobalKey<FormState>();
  late final TextEditingController _mv,_liters;
  @override
  void initState(){
    super.initState();
    _mv=TextEditingController(text:widget.initial?.mv.toString() ?? '');
    _liters=TextEditingController(text:widget.initial?.liters.toString() ?? '');
  }
  @override
  void dispose(){_mv.dispose();_liters.dispose();super.dispose();}
  num? _parse(String? raw){
    final s=raw?.trim().replaceAll(',','.') ?? '';
    if(!RegExp(r'^[+-]?(?:\d+(?:\.\d*)?|\.\d+)$').hasMatch(s)) return null;
    final v=num.tryParse(s);
    return v!=null && v.isFinite?v:null;
  }
  String? _validate(String? s)=>_parse(s)==null?AppLocalizations.of(context).fuelInvalidNumber:null;
  @override
  Widget build(BuildContext context){
    final strings=AppLocalizations.of(context);
    return AlertDialog(
    title:Text(widget.initial==null?strings.workAddPoint:strings.fuelCorrectPoint),
    scrollable:true,
    content:Form(key:_form,child:Column(mainAxisSize:MainAxisSize.min,children:[
      TextFormField(controller:_mv,validator:_validate,keyboardType:const TextInputType.numberWithOptions(decimal:true,signed:true),
        decoration:InputDecoration(labelText:strings.fuelSensorMv)),
      TextFormField(controller:_liters,validator:_validate,keyboardType:const TextInputType.numberWithOptions(decimal:true,signed:true),
        decoration:InputDecoration(labelText:strings.fuelLiters)),
      Text(strings.fuelReviewNotice),
    ])),
    actions:[
      TextButton(onPressed:()=>Navigator.pop(context),child:Text(strings.cancel)),
      FilledButton(onPressed:(){
        if(_form.currentState!.validate()) Navigator.pop(context,FuelPointMeasurement(
          mv:_parse(_mv.text)!,liters:_parse(_liters.text)!.toDouble()));
      },child:Text(strings.fuelRecordLocal)),
    ]);
  }
}
