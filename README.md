# CBWS GitHub Actions

GitHub Actions for working with CBWS from a workflow.

| Action | Description |
|---|---|
| [`auth`](#auth) | Authenticate to CBWS with GitHub OIDC, without storing a service account key. |

## auth

Uses workload identity federation: the job's GitHub OIDC token is exchanged for a CBWS token, which
is then used to impersonate a service account. No long-lived keys are stored in GitHub.

The action writes a credentials file and sets `CBWS_CREDENTIALS`, so anything built on the CBWS SDK
picks it up automatically, such as the `cbws` CLI and the
[Packer plugin](https://github.com/Marlinc/packer-plugin-cbws). Tokens are refreshed as needed, so
long jobs keep working.

```yaml
jobs:
  build:
    runs-on: ubuntu-latest
    permissions:
      contents: read
      id-token: write # needed for the GitHub OIDC token
    steps:
      - uses: actions/checkout@v7

      - uses: Marlinc/cbws-actions/auth@v0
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
      - uses: Marlinc/cbws-actions/auth@v0
        id: auth
        with:
          workload-identity-provider: ${{ vars.CBWS_PROVIDER }}
          service-account: ${{ vars.CBWS_SERVICE_ACCOUNT }}
          create-access-token: true

      - run: curl -H "Authorization: Bearer ${{ steps.auth.outputs.access-token }}" ...
```

The token is masked in the logs. It is not refreshed, so prefer the credentials file where you can.

### Inputs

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

`create-access-token` and `install-cli` use the `cbws` CLI container image and need Docker, so
they only work on Linux runners.

### Outputs

| Output | Description |
|---|---|
| `credentials-file` | Path of the credentials file (also in `CBWS_CREDENTIALS`). |
| `access-token` | Access token, if `create-access-token` is `true`. |

### Setting up CBWS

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

Then allow the pool's identities to impersonate the service account.

## License

[Mozilla Public License 2.0](LICENSE)
