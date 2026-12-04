# Batch 05 — Vehicle Device Assignment
Approved scope (2026-12-04); supplied Swagger and actual history example. No live API calls.

| Method/path | Request | Success | Errors documented |
| --- | --- | --- | --- |
| POST /api/vehicles/{id}/attach-device | deviceId (encoded string) | root message,vehicleId,deviceId,odometerSync | 400,404,409 |
| POST /api/vehicles/{id}/detach-device | no documented body | root message,vehicleId,deviceId | 400,404 |
| POST /api/vehicles/{id}/sync-odometer | no documented body | root message,vehicleId,odometerKm,odometerSync | 400,404 |
| GET /api/vehicles/{id}/device-history | encoded vehicle ID only | message,data[] | 400,401,403,500 |

All protected. No global history endpoint in scope. Attach response has queued example; no guarantee of auto-sync or atomic replacement. Sync sends SMS via 1GLOBAL using ICCID in devices.sim_number. Backend owns transport; never embed provider credentials or send SMS from app. Shared minimal sync summary retains status, request/history references, vehicle/device targets and timestamps, not raw command/payload/IMEI/provider secrets. Acknowledged/queued does not prove physical execution. Unknown status retained verbatim; do not infer success from completedAt. Attach null sync tolerated provisionally without claiming success; target identity required when sync present.

Actual history example uses PascalCase: ID,VehicleID,DeviceID,OrganizationID integers; Active,DeviceActive,IsPlugAndPlay bool; AssignedAt offset timestamp, UnassignedAt null observed; VehiclePlateNumber,VehicleNumber,VehicleName,VehicleType,OrganizationName,DeviceExternalID,DeviceSimNumber,DeviceModel,DeviceProtocol,DataSourceName,DataSourceCode strings. No actor, reason, total or operation correlation. Numeric IDs must never be used as encoded IDs. No trusted mapping is currently available: adapter requires explicit backend-backed mapping and current scoped vehicle read, checks each row against numeric vehicle/org. Historical cross-org rows rejected provisionally. This is not atomic authorization; backend must enforce scope. No inference from name, plate or first history row. Empty response not proof of completeness. Inconsistent interval flagged rather than silently repaired. Nullability outside observed sample provisional. Only synthetic fixtures committed; no actual customer identifiers or ICCID.

Local assignment intents attach/detach/replace/sync capture workspace, expected/new device and time. Detach and sync target current device by vehicle ID only; preflight cannot eliminate race. Do not auto-detach/replace, replay after timeout, resend SMS or auto-sync after attach/calibration. 409 requires review. No mutation transport, no real persistent queue, no operational auth wiring. Need atomic expected-device precondition or confirmed concurrency policy, idempotency/reconciliation, command status lookup, role/scope, trusted ID mapping, historical retention, calibration/telemetry impact, encrypted store. UI must follow ADAPTIVE_UI.md (portrait phone/tablet, accessible, no feature divergence). Test sources only, no execution.

Standalone AssignmentHistoryView uses shared adaptive layout, local-time labels, record status separate from master status, and no SIM identifier display. Not wired to live data. Synthetic contract tests and six portrait widget cases authored, not executed. No verified history resolver, mutation transport, or encrypted assignment persistence.

Scope update (Checkpoint 018): no device-configuration step or mutation in the technician installation workflow. Continue to verification and applicable meter/fuel calibration activities, subject to confirmed contracts and authorization. Existing assignment gates remain unchanged.

Checkpoint 036: guarded history adapter and typed local assignment intent/review authored. Trusted numeric/encoded mapping still unavailable; no operational registration or write dispatch. See ASSIGNMENT_METER_MIGRATION.md.
