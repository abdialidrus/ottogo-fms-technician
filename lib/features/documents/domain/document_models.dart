/// Application-owned read models. No wire schema, commercial fields, real
/// signature bytes, verification token or mutation capability is inferred.
enum BastStatus { draft, finalDocument }

enum BastCategory { active, completed, review }

enum SignerRole { client, technician, additional }

enum SignerObservation { missing, recorded }

enum TechnicalField { unit, engine, chassis, meter }

final class TechnicalFap {
  TechnicalFap({
    required this.id, required this.number, required this.revision,
    required this.client, required this.site, required this.service,
    required Iterable<String> unitLabels,
  }) : unitLabels = List.unmodifiable(unitLabels);
  final String id;
  final String number;
  final String revision;
  final String client;
  final String site;
  final String service;
  final List<String> unitLabels;
}

final class BastVehicle {
  BastVehicle({
    required this.id, required this.model,
    required Map<TechnicalField, String?> values,
    required Iterable<TechnicalField> fillCandidates,
  }) : values = Map.unmodifiable(values),
       fillCandidates = Set.unmodifiable(fillCandidates) {
    if (id.trim().isEmpty || !TechnicalField.values.every(values.containsKey) ||
        this.fillCandidates.any((field) => values[field] != null)) {
      throw ArgumentError('Invalid technical row or fill candidate.');
    }
  }
  final String id;
  final String model;
  /// Null means absent in this provisional model; zero/blank rules are not
  /// inferred. Meter is display-only until its type/unit contract is known.
  final Map<TechnicalField, String?> values;
  final Set<TechnicalField> fillCandidates;
}

final class SignerSlot {
  const SignerSlot({required this.id, required this.role,
    required this.requiredForReview, required this.observation});
  final String id;
  final SignerRole role;
  final bool requiredForReview;
  final SignerObservation observation;
}

final class BastSummary {
  const BastSummary({
    required this.id, required this.number, required this.client,
    required this.site, required this.status, required this.handedOver,
    required this.requiredSignaturesRecorded, required this.unitCount,
  });
  final String id;
  final String number;
  final String client;
  final String site;
  final BastStatus status;
  final bool handedOver;
  final bool requiredSignaturesRecorded;
  final int unitCount;

  /// This is a presentation classification, not an authoritative server state.
  BastCategory get category => switch (status) {
    BastStatus.draft => BastCategory.active,
    BastStatus.finalDocument when handedOver && requiredSignaturesRecorded =>
      BastCategory.completed,
    BastStatus.finalDocument => BastCategory.review,
  };
}

final class BastSnapshot {
  BastSnapshot({
    required this.id, required this.number, required this.revision,
    required this.client, required this.site, required this.service,
    required this.status, required this.handedOver, required this.pairLocked,
    required Iterable<BastVehicle> vehicles, required Iterable<SignerSlot> signers,
  }) : vehicles = List.unmodifiable(vehicles), signers = List.unmodifiable(signers) {
    if (id.trim().isEmpty || revision.trim().isEmpty ||
        this.vehicles.isEmpty || this.signers.isEmpty ||
        this.vehicles.map((v) => v.id).toSet().length != this.vehicles.length ||
        this.signers.map((s) => s.id).toSet().length != this.signers.length ||
        this.signers.any((s) => s.id.trim().isEmpty) ||
        !this.signers.any((s) => s.role == SignerRole.client && s.requiredForReview) ||
        !this.signers.any((s) => s.role == SignerRole.technician && s.requiredForReview)) {
      throw ArgumentError('Invalid document snapshot identity or slots.');
    }
  }

  final String id;
  final String number;
  final String revision;
  final String client;
  final String site;
  final String service;
  final BastStatus status;
  final bool handedOver;
  final bool pairLocked;
  final List<BastVehicle> vehicles;
  final List<SignerSlot> signers;

  bool get readOnly => status == BastStatus.finalDocument || pairLocked;
  bool get requiredSignaturesRecorded => signers.where((s) => s.requiredForReview)
      .every((s) => s.observation == SignerObservation.recorded);
  BastSummary get summary => BastSummary(
    id: id, number: number, client: client, site: site, status: status,
    handedOver: handedOver, requiredSignaturesRecorded: requiredSignaturesRecorded,
    unitCount: vehicles.length,
  );
}

enum RelatedFapAvailability { available, unavailable }

final class BastDetail {
  const BastDetail({required this.bast, this.technicalFap});
  final BastSnapshot bast;
  final TechnicalFap? technicalFap;
  RelatedFapAvailability get fapAvailability => technicalFap == null
      ? RelatedFapAvailability.unavailable : RelatedFapAvailability.available;
}
