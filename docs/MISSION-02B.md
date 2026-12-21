# Mission 02-B — Web identity test, not the final application login

The user manually created three confirmed Supabase Auth test users in the dedicated AW Distribution development project. After the user confirmed the role assignment, a single checked SQL transaction inserted their profiles and assigned one driver to CAM-01 and the other to CAM-02. No passwords or actual emails have been read into or committed to this repository. Do not run the user provisioning on any other project; it is done interactively after identity verification.

## Test page

- `/connexion` on the **web** application. A link on the fictitious dashboard opens it. Responsive, French and Arabic.
- This temporary page accepts the email of the manually provisioned test Auth account, with password checked by Supabase Auth. The final username-resolution/login flow remains a server-side task.
- Supabase JS pinned at 2.121.0. Configure `NEXT_PUBLIC_SUPABASE_URL` and `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY` on the correct Vercel project. Only HTTPS Supabase project URLs and modern publishable keys accepted. Configuration is required at Next.js build time. No secret/service-role credentials in the client.
- Session storage per browser tab, verify user with Auth, fetch profile and RLS-scoped trucks, locations and assignments. Check disabled/unassigned profiles; refuse unexpected driver scope. Logout, recheck on focus or 30 seconds when visible. Display last verification time (not a claim of real-time revocation).
- The legacy dashboard and native Android app remain independent mock demos. This route does not load customer data, costs, prices, cash, or stock quantities. No writes, no invoices, no new operational data.

## Verification

- Three confirmed user profiles, one admin and one open assignment per truck, verified on dedicated Supabase DB.
- Read-only SQL test under simulated authenticated JWT contexts for the three **enrolled** users: admin sees two trucks and three locations; driver 1 sees only CAM-01 and its location; driver 2 sees only CAM-02 and its location; both see only their own profile/assignment. Direct client UPDATE grant absent. This is not a real HTTP login test.
- Typecheck of all three workspaces and four shared unit tests passed; Next.js production build passed.
- Headless mobile browser at 390 px against a **mocked Supabase Auth/Data API**: wrong password, admin view, both driver scopes, reload/session retention, logout, denied disabled account, unexpected cross-truck result denied, RTL, no horizontal overflow or page exceptions. Mock credentials and fake URL used only for the local test, not the repository or deployed service.
- No actual test passwords supplied to the assistant. A real sign-in must be performed by the user to verify the hosted deployment and Data API transport. Check user-scoped reads, sign-out, reload and disabled account again at that stage.

## Remaining before any real use

Verify actual login/refresh/logout in the deployed app and production-ready username resolution/account management. Disable unsolicited public signup in the Auth settings for the private-account model; ensure no email is sent to unverified/placeholder test addresses. Confirm password recovery and secure revocation, review session management, and close test-only accounts before commercial use. Keep stock/financial mutations server-side with separate tests. The project is a demo, not a production service.
