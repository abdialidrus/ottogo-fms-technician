import '../../../domain/work_session.dart';
import 'document_models.dart';

/// Route-local reference to a completed synthetic work revision. No actual
/// work/document mapping, durable association or authorization is implied.
final class DemoInstallationContext {
  DemoInstallationContext.fromCompleted(WorkSession work)
    : workId = work.id, revision = work.revision, unit = work.unit,
      device = work.device, completedAt = work.updatedAt {
    if (work.kind != WorkKind.installation ||
        work.state != WorkState.completedLocally ||
        work.id.trim().isEmpty || work.revision < 1) {
      throw ArgumentError('Completed demo installation required.');
    }
  }
  final String workId, unit, device;
  final int revision;
  final DateTime completedAt;
  @override
  String toString() => 'DemoInstallationContext(redacted)';
}

/// Explicit document selection for one in-memory review, retaining the exact
/// document snapshot. Never infers unit-row correspondence from labels.
final class DemoInstallationReview {
  DemoInstallationReview({required this.installation, required this.detail}) {
    if (!detail.bast.id.startsWith('DEMO-BAST-') ||
        detail.bast.readOnly || detail.bast.handedOver ||
        detail.technicalFap == null) {
      throw ArgumentError('Invalid demo document selection.');
    }
  }
  final DemoInstallationContext installation;
  final BastDetail detail;
  String get documentId => detail.bast.id;
  String get documentRevision => detail.bast.revision;
  @override
  String toString() => 'DemoInstallationReview(redacted)';
}
