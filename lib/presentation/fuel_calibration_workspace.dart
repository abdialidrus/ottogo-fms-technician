import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../domain/fuel_calibration.dart';
import '../domain/work_session.dart' show CalibrationPoint;
import 'adaptive_layout.dart';
import 'calibration_chart.dart';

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
    final c=draft.original.calibration;
    final editable=enabled && c.active && c.vehicle.active;
    final existingEdits={for(final e in draft.edits) if(e.existingPointId!=null)e.existingPointId!:e};
    final additions=draft.edits.where((e)=>e.existingPointId==null).toList();
    final warnings=fuelDraftWarnings(draft);
    final chartPoints=[
      for(final p in draft.original.points) if(p.active)
        CalibrationPoint(volume:existingEdits[p.id]?.measurement.liters ?? p.liters,
          reading:(existingEdits[p.id]?.measurement.mv ?? p.mv).toDouble()),
      for(final e in additions) CalibrationPoint(volume:e.measurement.liters,reading:e.measurement.mv.toDouble()),
    ];
    final editor=Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text('Titik pengukuran',style:Theme.of(context).textTheme.titleLarge),
      const Text('Titik backend tidak dapat dihapus. Batalkan hanya perubahan lokal.'),
      if(draft.original.points.isEmpty && additions.isEmpty) const Text('Belum ada titik pada snapshot.'),
      for(final p in draft.original.points) _PointCard(
        label:p.active?(existingEdits.containsKey(p.id)?'Koreksi lokal':'Titik backend'):'Titik nonaktif',
        mv:existingEdits[p.id]?.measurement.mv ?? p.mv,
        liters:existingEdits[p.id]?.measurement.liters ?? p.liters,
        onEdit:editable && p.active?()=>_edit(context,point:p,prior:existingEdits[p.id]):null,
        onDiscard:editable && existingEdits.containsKey(p.id)?
          ()=>_discard(existingEdits[p.id]!.localId):null),
      for(final e in additions) _PointCard(label:'Titik baru lokal',mv:e.measurement.mv,
        liters:e.measurement.liters,onEdit:editable?()=>_edit(context,prior:e):null,
        onDiscard:editable?()=>_discard(e.localId):null),
      const SizedBox(height:8),
      FilledButton.icon(onPressed:editable?()=>_edit(context):null,
        icon:const Icon(Icons.add),label:const Text('Tambah titik lokal')),
    ]);
    final chart=Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text('Grafik pengukuran',style:Theme.of(context).textTheme.titleLarge),
      const Text('Titik aktif dan draft; tanpa interpolasi.'),
      CalibrationChart(points:chartPoints,readingUnit:'mV'),
      for(final warning in warnings) Padding(padding:const EdgeInsets.only(top:8),child:Text(warning)),
    ]);
    return AdaptiveContent(child:ListView(padding:const EdgeInsets.all(16),children:[
      Text('Kalibrasi bahan bakar',style:Theme.of(context).textTheme.headlineSmall),
      Text(c.vehicle.plateNumber ?? c.vehicleId),
      if(c.vehicle.name!=null) Text(c.vehicle.name!),
      Text('Kapasitas master: ${c.tankCapacityL} L'),
      Text('Perubahan lokal: ${draft.additions.length} baru, ${draft.corrections.length} koreksi'),
      const Text('Editor lokal — belum tersimpan permanen atau dikirim ke backend. Kelengkapan snapshot belum terverifikasi.'),
      if(!c.active || !c.vehicle.active) const Text('Kalibrasi atau kendaraan nonaktif; hanya baca.'),
      if(!enabled) const Text('Operasi sedang berlangsung; perubahan sementara dinonaktifkan.'),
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

class _PointCard extends StatelessWidget {
  const _PointCard({required this.label,required this.mv,required this.liters,this.onEdit,this.onDiscard});
  final String label;
  final num mv;
  final double liters;
  final VoidCallback? onEdit,onDiscard;
  @override
  Widget build(BuildContext context)=>Card(child:Padding(padding:const EdgeInsets.all(12),
    child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text(label,style:Theme.of(context).textTheme.labelLarge),
      Text('$mv mV · $liters L'),
      if(onEdit!=null || onDiscard!=null) Wrap(spacing:8,runSpacing:4,children:[
        if(onEdit!=null) TextButton(onPressed:onEdit,style:TextButton.styleFrom(minimumSize:const Size(48,48)),
          child:const Text('Edit')),
        if(onDiscard!=null) TextButton(onPressed:onDiscard,style:TextButton.styleFrom(minimumSize:const Size(48,48)),
          child:const Text('Batalkan draft')),
      ]),
    ])));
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
  String? _validate(String? s)=>_parse(s)==null?'Masukkan angka yang valid.':null;
  @override
  Widget build(BuildContext context)=>AlertDialog(
    title:Text(widget.initial==null?'Tambah titik':'Koreksi titik'),
    scrollable:true,
    content:Form(key:_form,child:Column(mainAxisSize:MainAxisSize.min,children:[
      TextFormField(controller:_mv,validator:_validate,keyboardType:const TextInputType.numberWithOptions(decimal:true,signed:true),
        decoration:const InputDecoration(labelText:'Sensor (mV)')),
      TextFormField(controller:_liters,validator:_validate,keyboardType:const TextInputType.numberWithOptions(decimal:true,signed:true),
        decoration:const InputDecoration(labelText:'Volume (L)')),
      const Text('Periksa nilai pengukuran pada review. Aturan rentang backend belum dikonfirmasi.'),
    ])),
    actions:[
      TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Batal')),
      FilledButton(onPressed:(){
        if(_form.currentState!.validate()) Navigator.pop(context,FuelPointMeasurement(
          mv:_parse(_mv.text)!,liters:_parse(_liters.text)!.toDouble()));
      },child:const Text('Catat lokal')),
    ]);
}
