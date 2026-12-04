# Auth contract — Batch 01

Source: user-provided Dev (Full) Swagger screenshots and complete example for GET /api/auth/me, 2026-12-04. Documentation reviewed, not a live API test. Examples are not proof of all required/nullable fields or allowed enums.

- POST /api/auth/login-mobile: JSON email/password; HTTP 200 root token/user. User fields: id, email, fullName, userType, orgRole, active, isFirstLogin, createdAt, organization. 403 account_inactive; 429 rate_limit_exceeded with retryAfterSeconds and integer Retry-After. 401 login response not documented; generic credential failure handling is defensive. Security scheme on login lock icon unconfirmed.
- GET /api/auth/me: 200 root data object (no token), 401 unauthorized. data contains identity, organizationId, organization, organizationLogo, orgRole, active, isFirstLogin, deactivationMessage, features[], modules[], groups[]. Module key, active and granted are used for a conservative UI capability check; duplicate keys deny until semantics confirmed. Groups do not establish authorization. The example's organization.id placeholder differs from organizationId; no organization scope enforcement inferred.
- POST /api/auth/logout: 200 root message; no documented parameters/body. Server token revocation behavior unverified.
- Excluded per product scope: change-password, SSO, integration tokens, mobile installation/session/refresh. isFirstLogin retained; no activation bypass.

Implementation: explicit opt-in online auth preview, HTTPS origin supplied externally, no secret in repo, no network logs/redirects/retry, no account DB opened. Login -> profile ID validation -> secure vault -> in-memory profile. Startup clears prior preview token and requires fresh login; no offline authorization or token restoration. Refresh is explicit; unauthorized/inactive/forbidden/malformed profile invalidates session. Logout closes local session even on remote failure. Failed secure deletion is reported; token is never restored by this preview. No persisted permission snapshot yet. No operational actions, mutation dispatch or real fleet data until isolated encrypted storage, auth policy and permission mapping are ready.

Remaining: login security scheme, actual technician identity/permission values, JWT expiry and revocation, first-login behavior, offline authorization duration, nullable variants and response schema, real staging verification. Dependency resolution, native secure-storage configuration and tests deferred to local maintainer.

Checkpoint 032: preview now uses AuthBloc and typed legacy repository bridge. Existing transport, endpoint examples and session checks remain unchanged. Guarded ApiClient migration pending ESA-08.2B; no offline restore or operational access. See AUTHENTICATION_MIGRATION.md.

Checkpoint 033: guarded ApiClient now supplies the explicit debug auth preview; endpoint-specific error mapping retains inactive and valid 429 max/floor, with conservative block on present invalid/excessive delay. Existing session checks and vault namespace retained. No production authorization or offline restoration; actual MIME/token and permission semantics unverified.
