# 061B — Guarded read-only workspace composition

Source authored, NOT TESTED. Auth Preview, configured locked application, demo and candidate storage unchanged. No actual requests or new endpoint contracts.

OperationalReadWorkspace privately owns one repository graph for the exact WorkspaceTicket and ProfileEntitlementFacts owner. Origin/owner/ticket validated; scope key is a JSON tuple of environment/organization/group/epoch, not a new grant. Existing OperationalEntitlementPolicy remains deny-all, including explicit permitsRead. No synthetic decision or preview selection authorizes a read. No startup/DI registration.

| Entry | Required operation |
| --- | --- |
| Selected organization detail | masterRead |
| Vehicle stage/detail/by plate | vehicleRead |
| GPS stage/detail | gpsRead |
| Meter and adjustment logs | vehicleRead + meterRead |
| Fuel list/snapshot | vehicleRead + fuelRead |
| Assignment history | vehicleRead + assignmentHistoryRead + trusted mapping (currently always false) |

Master organization list/global dataset scope unverified; full master bundle not exposed. GPS completeness remains unverified. Numeric history mapping intentionally denied. One staged operation at a time, operation-specific vehicle preflight guards, optional permanent cancellation forwarded into Dio GET. Check current scope before/after and require synchronous publication check. No cache, public raw repository/token, mutation, retry or offline fallback. Revoke/drain do not close shared transport or invalidate foreign ticket. Fault policy applied conservatively: suspend/invalidate revokes local owner; affected operation blocks, including prerequisite vehicle read when attribution uncertain. Future accepted session owner must own immediate revoke, actual fault propagation, credential and resource close. No operational coordinator consumes this seam.

M10.2/M10.3 and data-specific gates remain open. Need actual permission/group semantics, accepted encrypted storage/native migration, trusted session ownership, staging authorization, actual SDK/dependencies/codegen/compilation. Only then register narrowly approved operations; no preview token bridge or manufactured epoch. One focused deny-before-token regression declaration, not run. No dependency change, testing, build, analyzer or codegen.
