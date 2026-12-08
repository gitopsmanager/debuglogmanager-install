# DebugLogManager permissions, as plain JSON

For reviewing what DebugLogManager can do without reading CloudFormation.
Values in angle brackets differ per install (`<tools-account-id>`,
`<external-id>`, `<allowed regions: ...>`).

| File | What it is |
|---|---|
| `DebugLogManager-vm.json` | The VM's role, in the tools account. Besides assuming the two roles below, it reads and writes only its own state bucket and certificate secret, checks the AWS Marketplace licence, reads which versions AWS Marketplace lists (to say a newer one exists), and moves only its own web interface to itself at first boot. It can't update its own stack: an admin does. Three statements left from an earlier in-app update (start an instance, terminate only its own, pass its own role) do nothing now and go in a later version. |
| `CheckRole.json` | The install check's role (a Lambda function in the install stack, run only by CloudFormation): reads the subnet, the web interface and whether the tools account is a StackSets delegated administrator, and writes its own logs. |
| `DebugLogManager-reader.json` | The read-only role in every account in scope. |
| `DebugLogManager-worker.json` | The role that turns logging on and off in every account in scope, shown with **every source allowed**: the most it can ever do. At install nothing is allowed and its trust is closed. |
| `DebugLogManager-flowlogs-delivery.json`, `DebugLogManager-apigateway-cloudwatch.json` | Service roles the worker hands to VPC/Transit Gateway flow logs and API Gateway. |
| `example-scp-protect-roles.json` | Optional. Lets only StackSets change the reader and worker roles and the worker's policies, so nobody with IAM rights in a member account can widen them. Attach it to the OUs in scope. It leaves the VM role alone, so the tools account's admins can still install, update and uninstall. |

The role files are generated from the templates by `tools/export_policies.py`
and never edited by hand; the example SCP is written by hand. People need no
AWS permissions to use DebugLogManager: they sign in with Entra.
