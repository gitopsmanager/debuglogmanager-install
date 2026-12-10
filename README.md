# DebugLogManager install

What DebugLogManager installs in your AWS accounts and your Entra tenant,
published so you can read exactly what gets created before installing.
DebugLogManager itself is sold on AWS Marketplace; these are its footprint.
The **Set up on AWS** page on debuglogmanager.com fills in every command below
with your values (in your browser; nothing you type is sent anywhere).

## What's here

| File | Where it goes | What it creates |
|---|---|---|
| [`entra/New-DlmEntraApp.ps1`](entra/) | your Entra tenant (Azure Cloud Shell) | The SAML enterprise app people sign in with, its four app roles (Admin, Operator, OperatorElevated, User) given to your groups, and its signing certificate. Prints the metadata URL. Portal steps in [`entra/README.md`](entra/README.md). |
| [`templates/install.yaml`](templates/install.yaml) | the tools account (from AWS Marketplace) | A **check** that runs first (below); the VM (no SSH key, IMDSv2 only) and its role `DebugLogManager-vm`; a **web interface with a fixed private IP** that takes HTTPS on 443 only from the networks you choose and outlives the VM; the secret for your company's certificate; the audit bucket (Object Lock, Governance, 1 year); and the two StackSets below. A new version is installed by updating this stack to that version's template (see Update, below); the VM can't update its own stack. Generated from `templates/src/install.src.yaml` by `tools/build_install.py`. |
| [`templates/reader.yaml`](templates/reader.yaml) | every account in scope (StackSet) | `DebugLogManager-reader`: read-only. Lists resources and their current logging settings. |
| [`templates/worker.yaml`](templates/worker.yaml) | every account in scope, one region (StackSet) | `DebugLogManager-worker`: turns logging on and off, only for the sources and regions you allow. Inert at install. |

Every role's permissions are also in [`policies/`](policies/) as plain JSON,
generated from these templates by `tools/export_policies.py`.

### The check

A small Lambda function in the install stack, its Python code inline in
`install.yaml` (`policies/CheckRole.json`). It reads, and may make one thing:
AWS License Manager's own service-linked role. CloudFormation calls it only
when the stack is created, when `SubnetId`, `WebStaticIp`, `Hostname` or the
CIDRs change, and when it's deleted, with it.

- **Create:** stops the install, before anything else is made, if the tools
  account isn't a StackSets delegated administrator, with the commands to fix
  it. Then, if the account has never used AWS License Manager, it makes that
  service's role (`AWSServiceRoleForAWSLicenseManagerRole`), which the account
  needs before DebugLogManager can read the licence AWS Marketplace issued.
  That is its only write permission, limited to that one role; the role is
  the account's and stays when DebugLogManager is uninstalled.
- **Update:** stops an update that would change `SubnetId` or `WebStaticIp`,
  since either would move DebugLogManager's IP and break its DNS record.
- **Both:** checks the CIDRs (1 to 6), finds the subnet's VPC, and splits the
  hostname into name and zone for the DNS lines in the outputs.

## Install

Before you start: the tools account must be a **StackSets delegated
administrator** for your organization (once, from the management account;
skip what's already done):

```
aws organizations enable-aws-service-access --service-principal member.org.stacksets.cloudformation.amazonaws.com
aws organizations register-delegated-administrator --service-principal member.org.stacksets.cloudformation.amazonaws.com --account-id <tools-account-id>
```

You also need a subnet in the tools account with outbound internet, and a
certificate for the address from your company's CA (a PFX and its password,
or PEM files).

1. **Entra** (an Entra application administrator): run
   [`entra/New-DlmEntraApp.ps1`](entra/) in Azure Cloud Shell, or follow the
   portal steps. It needs the hostname you'll use, such as
   `debuglogmanager.example.com`, and the groups for each role, and prints
   the **metadata URL**.
2. **CloudFormation** (tools account): subscribe on AWS Marketplace and
   launch the install stack with the hostname, the metadata URL, the subnet,
   who may reach DebugLogManager (`WebSourceCidrs`, for example your private
   ranges), the OUs it may debug in (or the root), accounts to leave out and
   the regions to offer. About 6 minutes. Its outputs give `WebIp`, the DNS
   lines, `FirstVisitFingerprint` and `CertificateSecret`. The template is
   over CloudFormation's 51,200-byte limit for `--template-body`, so from the
   CLI upload it to S3 first (`--template-url`, or `aws cloudformation deploy
   --s3-bucket`).
3. **DNS** (your DNS admin): one A record for the hostname to `WebIp`:
   `DnsForActiveDirectory` on your DNS server, or `DnsForRoute53` for a
   Route 53 private hosted zone. The IP never changes, so this is done once.
4. **Certificate** (a DebugLogManager admin): open `https://<hostname>`. The
   browser warns, since DebugLogManager still serves its own temporary
   certificate: check its SHA-256 fingerprint matches `FirstVisitFingerprint`,
   continue, and sign in with Microsoft. Upload your certificate on the
   Install page (PFX with its password, or PEM files). Or store it in
   `CertificateSecret` from AWS CloudShell before the first visit:
   `{"pfx": <base64>, "password": "..."}` or
   `{"certificate": <PEM>, "privateKey": <PEM>, "chain": <PEM>}`.
   DebugLogManager uses it at once and picks up a change to the secret within
   a minute.

Optional: if your company requires its own load balancer in front, point an
IP target group at `WebIp` (HTTPS 443, health check `/health`), set
`WebSourceCidrs` to its subnets and `TrustedProxyCidrs` to the same, so the
audit shows people's own IPs.

OU names in the Allowed sources tree show as OU IDs: DebugLogManager has no
access to your management account.

An admin with access to the tools account can still open a shell on the VM
from the console (Session Manager), for support. Nobody signs in to
DebugLogManager that way.

## Update

Each version on AWS Marketplace is an image and an install template together,
so updating means updating the install stack to the new version's template.
DebugLogManager's Install page says when a newer version exists and links to
the **Update to a new version** section of the Set up on AWS page, which
gives one command for the tools account. It keeps every setting, the IP, the
certificate and the audit; DebugLogManager is away for about 5 minutes while
its VM is replaced. Whoever installed it can run it: the update is done with
that person's permissions, not the VM's.

## Uninstall


1. In DebugLogManager, **Install → Prepare to uninstall**. It turns off any
   logging still on and deletes its log buckets and log groups now (they are
   otherwise deleted 7 days after turn-off, which can't happen once it's gone).
2. Delete the install stack. It removes the StackSets and their roles in
   every account, the VM, the check and the certificate secret.
3. Delete the DebugLogManager enterprise app in Entra. Leave the groups: they
   may be used for other things. Remove the DNS record.
4. The audit bucket is kept, because its entries are locked; empty and delete
   it when you no longer need the audit.

Skipped step 1? Whatever is left is tagged `dlm:managed=true`. Its logs expire
within 7 days and an empty bucket costs nothing; to remove them, in each
account and region:

```bash
aws resourcegroupstaggingapi get-resources --tag-filters Key=dlm:managed,Values=true   --query "ResourceTagMappingList[].ResourceARN" --output text
```

## How the roles are protected

- Both roles trust only DebugLogManager's own role in your tools account, and
  only with your install's ExternalId.
- Every assume carries a source identity: the name of the person who asked
  (or `debuglogmanager` for its own background work), so each account's
  CloudTrail shows who did what.
- The worker role is **inert** until an admin allows something: no
  permissions, and its trust policy denies DebugLogManager.
- Each worker parameter is one permission: a source's region list (`none` =
  not allowed), the global sources, and two switches for log group retention
  and delete. Each regional permission is limited with `aws:RequestedRegion`.
- What DebugLogManager creates is named `dlm-…` (buckets, trails) or
  `/debuglogmanager/…` (log groups) and tagged `dlm:managed=true`; where AWS
  allows it, the worker can only change or delete those.
- Some settings are plain resource attributes that IAM can't limit to what
  DebugLogManager created (ALB access log attributes, S3 bucket logging,
  Lambda logging configuration). There, DebugLogManager's own check is what
  stops it touching logging it didn't turn on: it refuses any resource that
  already logs somewhere else, and puts back exactly what it found.
- Control Tower's log groups are never changed (an explicit deny).

## Sources

All twenty: VPC and Transit Gateway flow logs, Network Firewall, Route 53
Resolver query logs, ALB and NLB access logs, CloudFront, WAF (regional and
CloudFront), API Gateway access and execution logs, Route 53 public zone
query logs, CloudTrail data events (to S3), S3 server access logs, Lambda
debug level, RDS log exports (instances), EKS control plane, Step Functions,
ElastiCache and OpenSearch.

## What else DebugLogManager may leave in an account

- `DebugLogManager-log-delivery`, a CloudWatch Logs resource policy (one per
  region) that lets AWS services write to DebugLogManager's own log groups.
- API Gateway's account-level CloudWatch role, set to
  `DebugLogManager-apigateway-cloudwatch` **only if the account had none**.
  It's never replaced, and stays after logging is turned off (other APIs may
  start using it).
- Route 53 Resolver's service-linked role, which AWS creates the first time a
  query log config is made.
- Step Functions: AWS checks the state machine's own role for the log
  delivery permissions; if it lacks them, turning logging on fails with a
  message saying so.

## If your SCPs protect CloudTrail

A common guardrail SCP denies `cloudtrail:PutEventSelectors`, `StopLogging`,
`DeleteTrail` and `UpdateTrail` on every trail. CloudTrail data events need
those on DebugLogManager's own trails (named `dlm-…`). Either exempt
`arn:aws:iam::*:role/DebugLogManager-*` from that statement, limit the
statement to your own trails, or don't allow the CloudTrail data events
source.

## Recommended: protect the roles with an SCP

[`policies/example-scp-protect-roles.json`](policies/example-scp-protect-roles.json)
denies changing the reader and worker roles (and the worker's policies) to
everyone except the StackSets execution role (`stacksets-exec-*`), so an
inert worker can only be opened the way DebugLogManager shows. Attach it to
the OUs in scope. It leaves `DebugLogManager-vm` alone, so the tools
account's admins can still install, update and uninstall.

Tested: with it attached, an administrator's direct edits to the worker role
and its policies are denied, and allowing a source through the worker
StackSet still works.

## Licence

Copyright GitOps Manager, S.L. All rights reserved. This repository is public
so you can read what DebugLogManager installs; it is not open source. Using
these files needs a DebugLogManager subscription and is under its contract on
AWS Marketplace. A subscriber may change them for their own installation.
Issues are welcome; pull requests are not accepted. See [LICENSE](LICENSE).
