# Keycloak MFA proof of concept

This POC runs Keycloak beside the existing application without replacing the current tenant JWT or local MFA implementation.

## Start

1. Copy `.env.example` to `.env` and set PostgreSQL values plus `KEYCLOAK_ADMIN_PASSWORD`.
2. Start the services:

   ```bash
   docker compose up --build
   ```

3. Open `http://localhost:5173/login`.
4. Enter tenant subdomain `acme`.
5. Choose **Sign in with Keycloak MFA**.

Keycloak imports the `hospitality` realm automatically. Create a Keycloak user in the `hospitality` realm. Assign the `CONFIGURE_TOTP` required action or require it in the browser flow, and complete enrollment.

For the POC only, `Keycloak:AllowEmailFallback=true` permits account matching by email. This is disabled by default and must not be enabled in production.

## Expected flow

1. React creates a PKCE state/verifier pair and redirects to Keycloak.
2. Keycloak authenticates the user and requests MFA.
3. React exchanges the authorization code for a Keycloak access token.
4. The .NET API validates the Keycloak JWT using realm metadata and requires an MFA level or MFA authentication method.
5. The API resolves `dbans6396@gmail.com` inside tenant `acme` and issues the application's normal tenant JWT.

The existing local TOTP credential is not challenged again for this POC path.

## Local admin

- Keycloak console: `http://localhost:8180/admin`
- Realm: `hospitality`
- Public client: `hospitality-app`

## Security boundaries

- This POC is for local development only.
- - Use strong secrets and HTTPS for a real deployment.
- Production must provision a stable `sub` -> `oauth_accounts` mapping before login.
- Existing Keycloak users must be provisioned or synchronized to `UserAccount` rows before they can receive a tenant JWT.

## Production setup

Use `docker-compose.keycloak-prod.yml` only with the production environment file. It runs Keycloak with PostgreSQL persistence and no development hostname or in-memory configuration.

```bash
cp .env.production.example .env.production
# Fill every secret and public HTTPS hostname.
docker compose --env-file .env.production \
  -f docker-compose.keycloak-prod.yml up -d
```

Place an HTTPS reverse proxy in front of `127.0.0.1:8180`. Configure:

- `KEYCLOAK_PUBLIC_URL=https://auth.example.com`
- `HOSPITALITY_PUBLIC_URL=https://app.example.com`
- `HOSPITALITY_API_URL=https://api.example.com`
- Keycloak `valid redirect URIs` for `HOSPITALITY_PUBLIC_URL/auth/callback/keycloak`
- Keycloak `web origins` for `HOSPITALITY_PUBLIC_URL`
- Backend `Keycloak:Issuer` and `Keycloak:Authority` for `KEYCLOAK_PUBLIC_URL/realms/hospitality`
- Backend `Keycloak:AllowEmailFallback=false`
- Backend `Keycloak:RequireMfa=true`

Keycloak users must be linked to local accounts using the stable `sub` claim:

```sql
INSERT INTO oauth_accounts (
  id, tenant_id, user_id, provider, provider_user_id, email, linked_at
) VALUES (
  gen_random_uuid(),
  '<tenant-uuid>',
  '<user-account-uuid>',
  'Keycloak',
  '<keycloak-sub-uuid>',
  '<verified-email>',
  NOW()
) ON CONFLICT (tenant_id, provider, provider_user_id)
DO UPDATE SET user_id = EXCLUDED.user_id,
              email = EXCLUDED.email,
              last_login_at = EXCLUDED.last_login_at;
```

The stable mapping must be created before enabling login for that user. Email values may change and must never be used as the login identity.

### Recovery and operations

- Store Keycloak admin credentials in the deployment secret manager.
- Run `scripts/keycloak-backup.sh` before upgrades and on a scheduled backup interval.
- Back up the application PostgreSQL database as well.
- Enable Keycloak brute-force protection and realm audit events.
- Use TOTP recovery codes or an administrative realm reset for lost devices; require administrator verification before resetting MFA.
- Revoke or disable a linked Keycloak account immediately when the local account is deactivated.
- Test login, logout, MFA enrollment, lost-device recovery, token expiry, account disablement, and reverse-proxy hostname behavior before rollout.
