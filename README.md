# CBWS auth

GitHub Action to authenticate to CBWS from a workflow, without storing a service account key.

It uses workload identity federation: the job's GitHub OIDC token is exchanged for a CBWS token,
which is then used to impersonate a service account.

The action writes a credentials file and sets `CBWS_CREDENTIALS`, so the `cbws` CLI and other tools
built on the CBWS SDK pick it up automatically. Tokens are refreshed as needed, so long jobs keep
working. For tools that don't use the SDK, the action can also output a plain access token.

## Usage

```yaml
jobs:
  build:
    runs-on: ubuntu-latest
    permissions:
      contents: read
      id-token: write # needed for the GitHub OIDC token
    steps:
      - uses: actions/checkout@v7

      - uses: Marlinc/cbws-auth-action@v0
        with:
          workload-identity-provider: projects/my-project/workloadIdentityPools/github/providers/my-repo
          service-account: ci@my-project.iam-sa.cbws.xyz
          project: my-project
          install-cli: true

      - run: cbws compute machines list
```

### Getting an access token

For tools that want a plain bearer token, set `create-access-token: true`:

```yaml
      - uses: Marlinc/cbws-auth-action@v0
        id: auth
        with:
          workload-identity-provider: ${{ vars.CBWS_PROVIDER }}
          service-account: ${{ vars.CBWS_SERVICE_ACCOUNT }}
          create-access-token: true

      - run: curl -H "Authorization: Bearer ${{ steps.auth.outputs.access-token }}" ...
```

The token is masked in the logs. It is not refreshed, so prefer the credentials file where you can.

## Inputs

| Input | Required | Description |
|---|---|---|
| `workload-identity-provider` | yes | `projects/<project>/workloadIdentityPools/<pool>/providers/<provider>` |
| `service-account` | yes | Email (`name@project.iam-sa.cbws.xyz`) or `projects/<project>/serviceAccounts/<email>` |
| `project` | | Exported as `CBWS_PROJECT`. |
| `audience` | | Audience of the GitHub OIDC token. Defaults to the provider name. |
| `create-access-token` | | Output an access token. Default `false`. |
| `install-cli` | | Put the `cbws` CLI on the `PATH`. Default `false`. |
| `cli-image` | | CLI container image used for the two options above. |
| `token-url`, `iam-endpoint` | | Override the API endpoints. |

`create-access-token` and `install-cli` use the `cbws` CLI container image and need Docker, so they
only work on Linux x64 runners.

## Treat the credentials file as a secret

The credentials file contains the job's GitHub OIDC request token. While that token is valid, anyone
who has the file can request new GitHub identity tokens for the workflow, and exchange them for CBWS
access.

- The action writes the file to `RUNNER_TEMP` with mode `0600`. The runner empties `RUNNER_TEMP` at
  the start and at the end of each job, also on self-hosted runners.
- Don't upload the file or `RUNNER_TEMP` as an artifact, and don't add it to a cache.
- Don't copy the file to a location outside `RUNNER_TEMP`, such as the workspace or a Docker image.
- On self-hosted runners, don't share the runner user with untrusted workloads.

## Outputs

| Output | Description |
|---|---|
| `credentials-file` | Path of the credentials file (also in `CBWS_CREDENTIALS`). |
| `access-token` | Access token, if `create-access-token` is `true`. |

## Setting up CBWS

You need a workload identity pool with an OIDC provider for GitHub:

- **Issuer:** `https://token.actions.githubusercontent.com`
- **Allowed audience:** the provider's own name (the default), unless you pass `audience`
- **Attribute mapping:** at least `subject=assertion.sub`, for example also
  `attribute.repository=assertion.repository`
- **Attribute condition:** restrict which workflows may authenticate, for example
  `assertion.repository == 'my-org/my-repo'`. Without a condition, any GitHub repository could use the
  provider.
- **JWKS:** GitHub's signing keys from
  `https://token.actions.githubusercontent.com/.well-known/jwks`, if the provider needs them supplied.

Then grant the workflow's identity the right to impersonate the service account. The identity is
the token's `sub` claim, which differs per trigger (push to a branch, pull request, environment,
...), so each trigger needs its own grant. Newer repositories include the owner and repository IDs
in the `sub`, and older repositories don't, so always match the actual claim. If impersonation is
denied, the error shows the exact identity that was checked. See [docs/setup.md](docs/setup.md) for
a worked example and a step that prints the `sub`.

## Versioning

`v0` follows the latest `v0.x.y` release. For full control, pin to a commit SHA:

```yaml
      - uses: Marlinc/cbws-auth-action@<sha> # v0.1.0
```

## License

[Mozilla Public License 2.0](LICENSE)
