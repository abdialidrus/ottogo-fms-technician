# Batch 03 — Vehicle Management (final scope)

User-approved eight endpoints; source is Dev (Full) Swagger screenshots and examples supplied 2026-12-04, no live verification. No vehicle creation, general edit, deletion, reactivation or summary endpoint.

| Method/path | Success shape | Documented errors |
| --- | --- | --- |
| GET /api/vehicles | data[], pagination.total/limit/page | 400 |
| GET /api/vehicles/{id} | root vehicle | 400,404 |
| GET /api/vehicles/by-plate/{plate_number} | root vehicle | 400,404 |
| GET /api/vehicles/{id}/meter | root meter (vehicleId) | 400,401,403,404 |
| PUT /api/vehicles/{id}/meter | root meter | 400,401,403,404 |
| POST /api/vehicles/{id}/hourmeter/calibrate | root vehicleId,plateNumber,hourMeter,calibratedAt | 400,401,403,500 |
| POST /api/vehicles/{id}/odometer/calibrate | root vehicleId,plateNumber,odometerKm,odometerBaseKm,hourMeterBase,deviceDistanceBaseKm,odometerSource,calibratedAt,odometerAnchorAt | 400,401,403,500 |
| GET /api/vehicles/{id}/adjustment-logs | data[],total | 400,404 |

All protected. List query: search, sort_by (created_at,updated_at,plate_number,vehicle_number,name,vin,vehicle_type,active,current_odometer_km), sort_dir asc/desc, page 1-based, limit default 20, plate_number, active, organizationId (encoded; Super Admin/Technician only), groupId; legacy offset omitted. No incremental filter. Scope access still unverified. By-plate no org query; check returned scope and plate. Local normalized matching is provisional and returns all matches. Vehicle list/detail/by-plate examples have same fields. Preserve nested type/model, group IDs, minimal device/sensor/config and sync status. Ignore driver PII, raw commands, arbitrary metadata and raw payloads; SIM and full GPS model deferred to device contract. Alias dates must agree if both present. Strict scope/identity; nullable variants need actual schema. No N+1 initial inventory fetch.

Meter GET/PUT response same shape; PUT example sends hourMeter,odometerBaseKm,hourMeterBase,currentOdometerKm,odometerSource; records vehicle_adjustment_logs. Required field set and partial semantics unverified. HM POST only hourMeter; negative documented invalid. ODO POST only odometerKm; nonnegative client validation provisional. No measuredAt or anchor input documented. Never infer base/anchor calculations or device execution. Do not replay stale absolute readings or auto-retry timeout/500. No mutation HTTP methods registered or implemented yet; only request/result models. A local MeterObservation is not a dispatchable operation.

Adjustment logs: id,editedByEmail,old/new OdometerKm,HourMeter,OdometerBaseKm,DeviceDistanceBaseKm,createdAt. No page/limit query documented; total may exceed returned count; invalid if total below count. No request correlation ID, reason or calibration type; not proof of a particular operation. Editor email for authorized transient history only; no persistent audit cache yet.

Read adapter source only, not wired. Meter and logs lack organization fields, so check detail first; server must authorize each request; non-atomic scope checks cannot guarantee no server-side reassignment race. No real encrypted vehicle storage yet. Demo vehicle list/detail/picker read-only, seeded synthetic baseline if none exist; existing records retained, device editing unchanged. Manual work identifier remains unverified local documentation, not creation. No test/build/live requests.

VehicleInventoryRepository reuses the bounded master download coordinator with requested page size 20, explicit workspace and organization/group checks on every page, one atomic-store replace contract and local exact plate matching. No real or synthetic vehicle snapshot store implementation yet; test uses memory fake. Post-commit scope check does not roll back a committed write; production must coordinate session generation with storage. No live verification.

Checkpoint 035: guarded read/staging path authored, narrowly encoded plate spaces supported; no persistence or mutation dispatch. See VEHICLE_GPS_MIGRATION.md. NOT TESTED.

Checkpoint 036: local calibration and full meter-update proposal use cases preserve baseline, expected device and measurement time; review does not authorize dispatch. No persistence or mutation. See ASSIGNMENT_METER_MIGRATION.md.
