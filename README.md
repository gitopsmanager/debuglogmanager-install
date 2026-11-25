# DebugLogManager install

What DebugLogManager installs in your AWS accounts and your Entra tenant,
published so you can read exactly what gets created before installing.
DebugLogManager itself is sold on AWS Marketplace; these are its footprint.
debuglogmanager.com has an installer page that fills in every command below
with your values (in your browser; nothing is sent anywhere).

## What's here

| File | Where it goes | What it creates |
|---|---|---|
| [`entra/New-DlmEntraApp.ps1`](entra/) | your Entra tenant (Azure Cloud Shell) | The SAML enterprise app people sign in with, its four app roles (Admin, Operator, OperatorElevated, User) given to your groups, and its signing certificate. Prints the metadata URL. Portal steps in [`entra/README.md`](entra/README.md). |
| [`templates/install.yaml`](templates/install.yaml) | the tools account (from AWS Marketplace) | The VM (no SSH key, IMDSv2 only) and its role `DebugLogManager-vm`; a **web interface with a fixed private IP** that takes HTTPS on 443 only from your load balancer and outlives the VM; the audit bucket (Object Lock, Governance, 1 year); and the two StackSets below. The Update button updates this stack as the VM role, which can only replace its own VM. Generated from `templates/src/install.src.yaml` by `tools/build_install.py`. |
| [`templates/reader.yaml`](templates/reader.yaml) | every account in scope (StackSet) | `DebugLogManager-reader`: read-only. Lists resources and their current logging settings. |
| [`templates/worker.yaml`](templates/worker.yaml) | every account in scope, one region (StackSet) | `DebugLogManager-worker`: turns logging on and off, only for the sources and regions you allow. Inert at install. |
| [`templates/access.yaml`](templates/access.yaml) or [`terraform/access/`](terraform/access/) | the load balancer's account | Either a target group and a host rule on **your** HTTPS listener, or a new internal load balancer for DebugLogManager. |

Every role's permissions are also in [`policies/`](policies/) as plain JSON,
generated from these templates by `tools/export_policies.py`.

## Install

1. **Entra app** (an Entra application administrator): run
   [`entra/New-DlmEntraApp.ps1`](entra/) in Azure Cloud Shell, or follow the
   portal steps. It needs only the hostname you'll use, such as
   `dlm.example.com`, and prints the **metadata URL**.
2. **Management account, once:** let the tools account manage StackSets for
   the organization (skip what's already done):
   ```
   aws organizations enable-aws-service-access --service-principal member.org.stacksets.cloudformation.amazonaws.com
   aws organizations register-delegated-administrator --service-principal member.org.stacksets.cloudformation.amazonaws.com --account-id <tools-account-id>
   ```
3. **Tools account:** subscribe on AWS Marketplace and launch the install
   stack: the hostname and metadata URL from step 1; a subnet with outbound
   internet; who may reach DebugLogManager (your load balancer's security
   group, or its subnets' CIDRs); optionally the fixed IP; the OUs
   DebugLogManager may debug in (or the root), accounts to leave out and the
   regions to offer. Its outputs give the **TargetIp**.
4. **The load balancer's account:** launch `templates/access.yaml` (or apply
   `terraform/access`) with the hostname and TargetIp.
   - **Your load balancer:** give its HTTPS listener ARN and a free rule
   priority. Its certificate must cover the hostname (a wildcard usually
   does; otherwise add one with `ExtraCertificateArn`).
   - **A new one:** leave the listener empty and give two private subnets in
   different zones and an ACM certificate for the hostname. Optionally, the
   CIDRs that may reach it (default `0.0.0.0/0`: anything routed into the VPC,
   since it's internal).

   If TargetIp is in another VPC (peering or Transit Gateway), set
   `DlmOutsideThisVpc=true` and make sure the load balancer's subnets route to
   it. The target group's health shows whether it gets there.
5. **DNS** (if no wildcard covers the name): point the hostname at the load
   balancer. For a new one, the access stack's outputs give the command for
   Active Directory DNS (a CNAME) and for a Route 53 private hosted zone (an
   Alias A record). Pick the one where your DNS lives.
6. **Sign in** at `https://<hostname>` with Microsoft.

OU names in the Allowed sources tree show as OU IDs: DebugLogManager has no
access to your management account.

An admin with access to the tools account can still open a shell on the VM
from the console (Session Manager), for support. Nobody signs in to
DebugLogManager that way.

Uninstalling:

1. In DebugLogManager, **Install → Prepare to uninstall**. It turns off any
   logging still on and deletes its log buckets and log groups now (they are
   otherwise deleted 7 days after turn-off, which can't happen once it's gone).
2. Delete the access stack (or `terraform destroy`), then the install stack
   (it removes the StackSets and their roles in every account).
3. Remove the DNS record, if you added one, and the DebugLogManager
   enterprise app in Entra.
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
