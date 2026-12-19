# DATE NEAR — Global Foundation

DATE NEAR is an adults-only (18+) discovery and connection app. This branch contains the first global-ready foundation while keeping the live `main` branch unchanged.

## Included in this branch
- Email registration and login through Supabase Auth.
- Adult-only birth-date validation.
- Editable member profile (display name, bio, city and country).
- Opt-in browser geolocation; exact coordinates are stored in a private table and are not returned in discovery results.
- Nearby profile discovery (up to 50 km by default; distance is rounded).
- Like actions and automatic mutual-match creation.
- Match list and private text messaging.
- Row-level security policies for member-owned data and match conversations.

## Backend setup required
The frontend uses the Supabase project configured in `index.html`. Before testing profile, location, discovery, likes, matches or chat, open that project's Supabase Dashboard → SQL Editor and run the complete file `supabase/schema.sql` once.

The schema creates the required tables, RLS policies, trigger and RPC functions. Do not paste the SQL into a different Supabase project. Confirm that the project URL in `index.html` is the intended DATE NEAR project first.

## Test safely
1. Deploy this branch only to a preview environment, not the production `main` branch.
2. Run the SQL migration in the intended Supabase project.
3. Register two test accounts, both 18+, and confirm their emails if required.
4. Complete both profiles and opt in to location on each device.
5. Test mutual likes and private messages.
6. Verify access controls before inviting real members.

## Important limitations
This is a foundation, not a production launch. It does not yet include photo uploads, reporting/blocking workflows, moderation dashboard, identity verification, video calls, subscriptions/payments, or a formal privacy/terms flow. Do not collect sensitive identity documents or promote public launch until those safeguards are implemented and reviewed.

Never share a member's exact coordinates, email, birth date, password, or private messages with other members.
