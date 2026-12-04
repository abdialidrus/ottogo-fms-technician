# Batch 07 — Fuel Calibration
User-approved scope (2026-12-04). Swagger examples supplied in chat; no live requests.

| Method/path | Request | Success |
| --- | --- | --- |
| GET /api/fuel-calibrations | page (1), limit (50), vehicleId; legacy offset omitted | 200 data[], pagination(total,limit,page) |
| GET /api/fuel-calibrations/{id} | calibration ID | 200 data object |
| GET /api/fuel-calibrations/{id}/points | calibration ID | 200 data[] |
| POST /api/fuel-calibrations/{id}/points | points:[{mv,liters}] | 201 message,data[] |
| PUT /api/fuel-calibrations/{id}/points/{pointId} | mv,liters | 200 message,data object |

All protected. No error schemas shown. No create/update/delete calibration master, copy, delete point, active flag mutation, or device configuration. No speculative search/sort/group query. Read list per selected vehicle and scoped vehicle detail; check returned IDs and organization, group via vehicle detail, session guard before/after awaits. Backend remains responsible for authorization. Nested point previews not assumed complete; dedicated points endpoint used for observed snapshot, no pagination/completeness/revision contract. Strict page traversal only detects observable drift. No operational registration.

Shared master shape id,vehicleId,vehicle(id,organizationId,plateNumber,name,active),tankCapacityL,active,createdAt,points. Shared point shape id,calibrationId,mv,liters,active,createdAt. String IDs, num mV (decimal support unverified), finite numeric liters/capacity, timestamp with offset, separate active states. Reject mismatched/duplicate IDs. Nullability outside examples unconfirmed. Capacity from calibration master; no editing master. No interpolation claims. Inactive points not used for draft editing or chart. Numeric bounds, duplicate mV and changing curve direction are advisory local warnings, not backend rules. No forced rounding or automatic point correction.

POST array suggests bulk append; maximum size, atomicity, partial success, duplicate handling, idempotency unknown. PUT example request 1250/13 differs from response 1200/12.5; not a real transaction trace and not proof of normalization. Always compare actual values and identity; a mismatched result is unresolved, not synchronized. Acknowledgement matching only if exact unique measurements, new IDs and equal counts; not proof of request attribution. Never blindly replay after timeout. Current shared auth Dio accepts 200 only; any future POST transport must explicitly accept 201 for this endpoint, without changing auth success policy globally.

Immutable draft keeps original snapshot; local IDs separate from backend IDs, corrections target active existing points, discard only local edits. Compare master and all points against latest read for advisory conflict review; no version/ETag or atomic compare-and-set contract, no execution branch. New points and corrections do not imply backend acknowledgement. Store interface only: encrypted operational persistence, session revocation, draft recovery, permission mapping, mutation dispatch and reconciliation remain pending. Existing manual demo measurements remain separate; never upload demo data. Phone/tablet portrait adaptive UI required. No actual customer identifiers in fixtures. No tests/analyzer/build/API execution on GitHub.

Checkpoint 020: controlled standalone editor supports adding/correcting/discarding local changes, including decimal comma input. It is not wired to a durable store or production route. Existing shared scatter chart uses volume on x and mV on y, no interpolation; two-pane editor/chart at inner width >=760 and text scale <=1.5, otherwise stacked. Test sources cover six contract/domain cases and eight portrait widget cases (320/390/768/1024 widths, 1x/2x); not executed. Existing demo work editor remains separate, including legacy local configuration documentation wording; reconcile during operational UI integration.

Checkpoint 037: guarded read adapter and typed staging/use cases, in-memory draft Cubit and standalone panel authored. Existing POST 201/PUT 200 contracts retained but not dispatched; dedicated points completeness unverified. No operational route, durable draft or real storage. See FUEL_CALIBRATION_MIGRATION.md. NOT TESTED.
