/// M10.2C contracts only: no platform storage or authorization wiring.
final class StoreId {
  StoreId(String value) : _value = value {
    if (value.length != 32 ||
        !RegExp(r'^[0-9a-f]{32}$').hasMatch(value)) {
      throw ArgumentError('Invalid opaque store identifier.');
    }
  }

  final String _value;
  String get value => _value;

  @override
  bool operator ==(Object other) => other is StoreId && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => 'StoreId(redacted)';
}

/// Passphrase encoding only, not proof of entropy. Not serializable by
/// default; explicit extraction is for the secure vault and cipher boundary.
final class StoreSecret {
  StoreSecret(String encoded) : _encoded = encoded {
    if (encoded.length != 64 ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(encoded)) {
      throw ArgumentError('Invalid store secret encoding.');
    }
  }

  final String _encoded;
  String get forStorageBoundary => _encoded;

  bool matches(StoreSecret other) => _encoded == other._encoded;

  @override
  String toString() => 'StoreSecret(redacted)';
}

enum CatalogPhase { provisioning, verifiedClosed }

final class StoreRecord {
  const StoreRecord(this.id, this.phase);
  final StoreId id;
  final CatalogPhase phase;
}

enum KeyAvailability { missing, locked, unavailable, present }

final class KeyObservation {
  const KeyObservation.missing()
    : availability = KeyAvailability.missing, secret = null;
  const KeyObservation.locked()
    : availability = KeyAvailability.locked, secret = null;
  const KeyObservation.unavailable()
    : availability = KeyAvailability.unavailable, secret = null;
  const KeyObservation.present(StoreSecret value)
    : availability = KeyAvailability.present, secret = value;

  final KeyAvailability availability;
  final StoreSecret? secret;

  @override
  String toString() => 'KeyObservation(${availability.name})';
}

enum StoreBlock {
  busy,
  alreadyReserved,
  missingCatalog,
  interruptedProvisioning,
  catalogMismatch,
  artifactConflict,
  missingArtifact,
  missingKey,
  keyLocked,
  keyUnavailable,
  keyReadbackMismatch,
  verificationFailed,
  boundaryUnavailable,
}

enum StoreArtifact { absent, existingCandidate, unsafeOrAmbiguous }

/// This result contains no connection, key, path or permission. A quarantine
/// disposition is a decision to block; it never moves or deletes a file.
sealed class StoreCheck {
  const StoreCheck();
}

final class StoreVerifiedClosed extends StoreCheck {
  const StoreVerifiedClosed();
}

final class StoreBlocked extends StoreCheck {
  const StoreBlocked(this.reason);
  final StoreBlock reason;

  bool get quarantineRecommended => switch (reason) {
    StoreBlock.interruptedProvisioning ||
    StoreBlock.catalogMismatch ||
    StoreBlock.artifactConflict ||
    StoreBlock.missingArtifact ||
    StoreBlock.missingKey ||
    StoreBlock.keyReadbackMismatch ||
    StoreBlock.verificationFailed => true,
    _ => false,
  };
}
