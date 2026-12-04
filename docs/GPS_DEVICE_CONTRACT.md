# Batch 04 — GPS Device Management

Source: supplied Dev (Full) Swagger screenshots and JSON examples, 2026-12-04. No live requests. Approved read-only scope: GET /api/devices, GET /api/devices/{id}, GET /api/devices/unassigned. No create/edit/delete.

| Path | Query/path | Response | Errors shown |
| --- | --- | --- | --- |
| /api/devices | search, sort_by, sort_dir, limit (10), page (1), legacy offset, groupId | data[] only | 400 |
| /api/devices/{id} | required string id | root full device | none shown |
| /api/devices/unassigned | none | data[] lightweight summary | none shown |

List sort fields: created_at,updated_at,external_id,sim_number,model,protocol,active,is_plug_and_play; default created_at desc. No active or organizationId filter documented. Do not send offset or invented queries. Full device fields: id,dataSourceId,externalId,simNumber,model,protocol,isPlugAndPlay,keterangan,sensors,config,active,groups,metadata,createdAt/created_at,updatedAt/updated_at,editedBy/edited_by. Shared sensor/config parser extracted from vehicle contract without changing vehicle DTO semantics. Full device retains group IDs, organization IDs, active flags, name/code. Optional fields provisional; groups required for full response. Unassigned fields: id,externalId,simNumber,model,metaData,protocol,active. Ignore metadata/metaData; summary must not overwrite full device. SIM remains string; externalId not assumed IMEI. No raw payload persisted.

Provisional restrictive scope requires explicit organization + active matching group; groupId sent for list only. Scope must be granted by authenticated backend, not inferred by membership alone. Ungrouped/central inventory intentionally excluded pending rules. Unassigned endpoint has no scope fields or filters; only intersection with previously validated full-device IDs exposed; not evidence of current eligibility, does not include other central stock. Returned candidate records never replace full device. Absence from unassigned does not imply assigned; conflicts between vehicle linkage and unassigned evidence represented explicitly.

Data-only pagination lacks total/limit/page response. Stage sequential pages until empty, including after short page, reject repeated IDs, wrong scope, count > requested limit and bounded page/record budget (200 pages/10000 records by default). Empty page is provisional termination, NOT completeness proof. Candidate always marked unverified, no snapshot store/publication/real UI wiring until actual pagination and scope confirmed. No automatic retries, production request pacing pending. No real API execution. Demo inventory both kinds read-only; seed synthetic GPS only if absent, preserve previous records, scan/picker unchanged. No actual assignment. No tests/build/analyzer/CI executed.

Remaining: runtime pagination, ordering stability, caps, scope of unassigned/central stock, actual technician permission mapping, externalId semantics, nullable variants, encrypted persistence, session generation coordination, rate limiting. Next Batch 05 Vehicle Device Assignment.

Batch 05 sync-odometer documentation clarifies devices.sim_number is ICCID for 1GLOBAL SMS targeting; retain string, do not format as phone number. Other providers/identifier semantics remain unverified.

Scope update (Checkpoint 018): config and sensors are read-only API context. Device Configuration, Data Acquisition Configuration and Teltonika parameter editing are excluded; no corresponding write endpoints or UI should be introduced.

Checkpoint 035: guarded read and typed candidate staging authored; completenessVerified remains false, unassigned intersection retained. No store/operational registration. See VEHICLE_GPS_MIGRATION.md. NOT TESTED.
