# Batch 02 — Organization & Master Data

Source: user-supplied Dev (Full) Swagger screenshots and JSON examples, 2026-12-04. No live requests made. Six approved GET operations only.

| Path | Success shape | Sort fields | Filters |
| --- | --- | --- | --- |
| /api/organizations | message, data[], pagination | created_at,name,code,active | search,page,limit,sort_by,sort_dir, legacy offset |
| /api/organizations/{id} | message,data object | — | required string id |
| /api/vehicle-models | data[],pagination | created_at,brand,model,tank_capacity_l,active | search,page,limit,sort_by,sort_dir,active |
| /api/vehicle-types | message,data[],pagination | created_at,code,name,active | search,page,limit,sort_by,sort_dir,active |
| /api/data-sources | data[],total | created_at,name,code,type | search,page,limit,sort_by,sort_dir, legacy offset |
| /api/data-sources/{id} | root object | — | required string id |

All protected. List errors: organizations and data sources 400 with success:false/message; model/type 400 and 401; detail errors not shown. Default sorting created_at desc; data-source default page 1, limit 10; model/type screenshots show 50/1; organization page explicitly 1-based. No legacy offset sent. No create/update/delete or incremental download endpoints in scope.

Organization: id,name,code,logo,active,autoRequestEnabled,deactivationReason; nested users ignored entirely. Model: id,brand,model,tankCapacityL,defaultLowPercent,defaultReserveL,active,createdAt. Type: id,code,name,marker,active,createdAt. Data source: id,name,code,type,createdAt; no invented active flag or type enum. Required IDs/labels and active flags strict; nullable metadata treated conservatively until actual schema verified. Numeric parse failure is not converted to zero. Tank capacity is a reference, not an authoritative per-vehicle measurement.

Pagination: nested metadata validated; root total derives requested page/limit only. Swagger placeholder zero page/limit and nonempty data with total zero are not valid runtime pages. Sequential full download, no active filter (retain historical references), limits 50/50/50/10 provisional. Reject duplicate IDs, changing totals/limits, short non-final pages and inconsistent counts; bounded to 200 pages and 10,000 records per dataset. A stable total and unique IDs do not prove server-side point-in-time consistency. Root-total endpoint must honor requested limit; fail closed if not. No automatic retries; auth/network/rate-limit errors surface to caller. Future production scheduling must respect rate limits.

Repository stages all datasets in memory; one store replacement after all succeeded. Synthetic SQLite snapshot adapter uses explicit origin/account/scope composite key and allow-listed serialized fields, no nested users. This is partitioning, not authorization or encryption. It is not registered in the app and must never receive real data. No operational or auth preview changes; production cache requires validated account/site scope, authorization generation/session locking, encryption and recovery policy. Session changes during commit require explicit isolation/coordination before real use. No real offline picker yet.

Remaining: exact nullable/required schema, real page limit behavior, ordering stability, organization scope and permission keys, fuel defaults semantics, rate-limit handling and server consistency. All authored code and tests NOT TESTED.

Checkpoint 034: feature-first guarded adapter and typed staging repository authored for all six GET endpoints; original parsers and bounded traversal reused. New path does not persist or register real data; atomic operational publication deferred to encrypted storage/session coordinator. See MASTER_DATA_MIGRATION.md. NOT TESTED.
