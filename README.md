# Creative Coaching Classes – Version 5.0 (Supabase-ready frontend)

## Included
- Responsive frontend for Class 10, 11 and 12.
- Student registration and email/password login integration.
- Admin email/password login with database role check.
- Supabase schema starter for profiles and fee records with Row Level Security.
- Existing demo modules remain available for preview.

## Important: backend setup is required
This ZIP is a Supabase-ready source scaffold, not a deployed/connected live database. You must create and configure your own Supabase project.

### Setup
1. Create a Supabase project.
2. In Supabase SQL Editor, run `schema.sql`.
3. Open Project Settings -> API and copy the Project URL and anon/public key.
4. Put those values in `supabase-config.js` (copy from `supabase-config.example.js`).
5. In Supabase Authentication settings, configure the allowed site URL and email confirmation settings.
6. Serve this folder from localhost or HTTPS. Do not open as `file://`.
7. Register the owner account using the app's Student Registration form.
8. In Supabase SQL Editor, find that account's UUID in Authentication -> Users, then run:
   `update public.profiles set role='admin' where id='<OWNER_AUTH_USER_UUID>';`
9. Log in using the same account through Admin Login.

## Security notes
- Browser code must contain only the Supabase Project URL and anon/public key.
- NEVER put service_role key, database password, or secret API key in frontend files.
- RLS policies in `schema.sql` are a starter and should be reviewed by a qualified developer before real student data is stored.
- Do not grant admin role from the public registration form.
- For production, add server-side validation, audit logs, backups, rate limits, and a proper payment-provider integration with signed webhooks.
- Existing demo PIN `1234` and demo login are preview-only and must be removed/disabled before public launch.
- The current QR payment flow does not automatically confirm UPI transfers. Never mark payments paid based only on screenshots or user-entered UTRs.

## Run locally
`python -m http.server 8000`
Then open `http://localhost:8000`.
