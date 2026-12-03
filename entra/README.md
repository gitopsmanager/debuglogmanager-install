# The DebugLogManager Entra app

People sign in to DebugLogManager with Microsoft Entra ID, through a SAML
enterprise application in your tenant. What someone may do comes from the app
role their group has. Do this first: the install stack needs the app's
metadata URL.

You need an Application Administrator, Cloud Application Administrator or
Global Administrator, and four groups (they can be existing ones):

| App role | Give it to | Can do |
|---|---|---|
| `Admin` | a few admins | Everything: allowed sources, OU settings, turn on and off, share, delete logs early |
| `Operator` | the operators | Turn logging on and off, search, download and share, in OUs that don't need elevation |
| `OperatorElevated` | an "elevated" group, empty most of the time | As Operator, in every OU, including those that need elevation |
| `User` | a broad group (optional) | Read the logs shared with them |

Someone with several roles gets the strongest. Sign-ins with `Admin` or
`OperatorElevated` last an hour; the others a working day.

**Elevation.** With Entra ID P2, make operators *eligible* for the elevated
group with Privileged Identity Management (PIM): they activate it for a few
hours with a reason (and an approval, if you want), then sign in to
DebugLogManager again. Without P2, an admin adds the operator to the group for
the job and removes them afterwards. Assigning groups to an app needs Entra
ID P1 or P2.

## With the script (Azure Cloud Shell)

Open Azure Cloud Shell in PowerShell mode, upload `New-DlmEntraApp.ps1` (or
paste it), then:

```powershell
./New-DlmEntraApp.ps1 -Hostname dlm.example.com `
  -AdminGroup "DLM Admins" -OperatorGroup "DLM Operators" -ElevatedGroup "DLM Elevated" `
  -UserGroup "All Engineers" -NotifyEmail cloud-team@example.com
```

It prints the `IdpMetadataUrl` for the install stack. Running it again
updates the same app and changes nothing that's already right. It also runs
on your own machine with PowerShell 7 and the Azure CLI (`az login` first).

## In the portal

Entra admin center → **Enterprise applications** → **New application** →
**Create your own application** → name it `DebugLogManager`, "Integrate any
other application you don't find in the gallery (Non-gallery)".

1. **Single sign-on** → **SAML** → Basic SAML Configuration:
   - Identifier (Entity ID): `https://dlm.example.com/saml`
   - Reply URL (Assertion Consumer Service URL): `https://dlm.example.com/saml/acs`
2. **Attributes & Claims**: leave the `name` claim
   (`…/identity/claims/name`) as `user.userprincipalname`: DebugLogManager
   reads who signed in from it. **Add a group claim**: "Groups assigned to the
   application", and for cloud-only groups tick "Emit group name for cloud-only
   groups".
3. **SAML Certificates**: set the **notification email** to a team mailbox
   (Entra emails it before the certificate expires), and copy the **App
   Federation Metadata Url**: that's the install stack's `IdpMetadataUrl`.
4. **App registrations** → DebugLogManager → **App roles**: create four, each
   for Users/Groups, with the values `Admin`, `Operator`, `OperatorElevated`
   and `User`.
5. **Enterprise applications** → DebugLogManager → **Properties**:
   **Assignment required** = Yes. Then **Users and groups**: add each group
   with its role.

## When the signing certificate expires

Entra emails the notification address about 60, 30 and 7 days before; admins
also see a banner in DebugLogManager from 30 days. In **SAML Certificates**,
create a new certificate and make it active. DebugLogManager reads the
metadata URL every hour, and again at once if a sign-in's signature doesn't
match, so nothing changes on its side.
