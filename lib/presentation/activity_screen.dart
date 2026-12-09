import '../l10n/generated/app_localizations.dart';
import '../l10n/app_formats.dart';
import '../core/design_system/components/app_empty_state.dart';
import '../core/design_system/components/app_status_badge.dart';
import '../core/design_system/theme/app_semantic_colors.dart';
import 'package:flutter/material.dart';
import '../domain/work_session.dart';
import '../features/work_sessions/presentation/work_kind_presentation.dart';

class ActivityScreen extends StatefulWidget {
  const ActivityScreen({super.key, required this.sessions, required this.busy, required this.onOpen, this.initialState});
  final WorkState? initialState;
  final List<WorkSession> sessions;
  final bool busy;
  final Future<void> Function(WorkSession) onOpen;

  @override
  State<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends State<ActivityScreen> {
  final _search = TextEditingController();
  WorkKind? _kind;
  WorkState? _state;
  bool _newestFirst = true;

  @override
  void initState() {
    super.initState();
    _state = widget.initialState;
  }

  @override
  void dispose() { _search.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context);
    final query = _search.text.trim().toLowerCase();
    final records = widget.sessions.where((s) =>
      (_kind == null || s.kind == _kind) &&
      (_state == null || s.state == _state) &&
      (query.isEmpty || s.unit.toLowerCase().contains(query) ||
        s.device.toLowerCase().contains(query) ||
        (s.vehicleReference?.site.toLowerCase().contains(query) ?? false) ||
        (s.deviceReference?.site.toLowerCase().contains(query) ?? false))).toList()
      ..sort((a, b) {
        final order = a.updatedAt.compareTo(b.updatedAt);
        return order == 0 ? a.id.compareTo(b.id) : _newestFirst ? -order : order;
      });
    return ListView.builder(padding: const EdgeInsets.all(16), itemCount: records.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(controller: _search, onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: strings.activitySearch, prefixIcon: const Icon(Icons.search))),
            const SizedBox(height: 12),
            DropdownButtonFormField<WorkKind>(key: ValueKey((WorkKind, _kind)), initialValue: _kind,
              isExpanded: true, itemHeight: null, hint: Text(strings.allWorkKinds),
              decoration: InputDecoration(labelText: strings.workKind),
              items: WorkKind.values.map((k) => DropdownMenuItem(value: k, child: Text(kindLabel(k, strings: strings)))).toList(),
              onChanged: (v) => setState(() => _kind = v)),
            const SizedBox(height: 12),
            DropdownButtonFormField<WorkState>(key: ValueKey((WorkState, _state)), initialValue: _state,
              isExpanded: true, itemHeight: null, hint: Text(strings.allLocalStates),
              decoration: InputDecoration(labelText: strings.workStatus),
              items: [
                DropdownMenuItem(value: WorkState.draft, child: Text(strings.draft)),
                DropdownMenuItem(value: WorkState.completedLocally, child: Text(strings.completedLocally)),
              ], onChanged: (v) => setState(() => _state = v)),
            Align(alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(icon: const Icon(Icons.sort),
                onPressed: () => setState(() => _newestFirst = !_newestFirst),
                label: Text(_newestFirst ? strings.workNewestFirst : strings.workOldestFirst))),
            TextButton(onPressed: () => setState(() { _search.clear(); _kind = null; _state = null; _newestFirst = true; }),
              child: Text(strings.resetFilter)),
            Text(strings.activityCount(AppFormats.count(records.length, locale))),
            if (records.isEmpty) AppEmptyState(title: widget.sessions.isEmpty ? strings.activityEmpty : strings.noMatchingResults,
              message: widget.sessions.isEmpty ? strings.createLocalSession : strings.resetFilter,
              icon: Icons.inbox_outlined),
          ]);
        }
        final s = records[index - 1];
        return Card(child: ListTile(
          leading: Icon(kindIcon(s.kind)),
          title: Text(strings.workTileTitle(kindLabel(s.kind, strings: strings), s.unit.isEmpty ? strings.noUnit : s.unit)),
          subtitle: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.device.isEmpty ? strings.noGps : s.device),
            AppStatusBadge(label: s.state == WorkState.draft ? strings.localDraft : strings.completedSeeSync,
              tone: AppTone.info, icon: s.state == WorkState.draft ? Icons.edit_outlined : Icons.save_outlined),
            Text(strings.updatedUtc(AppFormats.dateTime(s.updatedAt.toUtc(), locale))),
          ]),
          trailing: const Icon(Icons.chevron_right),
          onTap: widget.busy ? null : () => widget.onOpen(s),
        ));
      });
  }
}
