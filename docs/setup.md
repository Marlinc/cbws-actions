# Setting up CBWS for the e2e tests

Notes on how the workload identity pool, the GitHub provider and the service account used by this
repository's e2e workflow (`.github/workflows/e2e.yml`) are set up.

All commands use the `cbws` CLI. The `sts` commands are only available in builds of the CLI that
include them.

The examples use bash. In zsh, `$var:r...` is a history modifier (`:r` strips an "extension"), so
`repo:$REPO:ref:...` silently turns into something else. Use `${REPO}` or run the snippets in bash.

## Overview

```
GitHub job (OIDC token)
  -> STS: projects/playground/workloadIdentityPools/ci/providers/github
       checks issuer, audience, JWKS and the attribute condition
  -> federated identity: sts.cbws.cloud/projects/<project-uuid>/workloadIdentityPools/ci/subject/<sub>
  -> IAM: impersonate a service account that granted this subject
       services/iam.cbws.xyz/roles/service-account-token-generate
```

Two things about the federated identity that aren't obvious:

- **The project is its UUID, not its name.** For `playground` that is
  `b225dfe6-1eb9-11ea-939b-9c81b2f6bed2`. A binding with `projects/playground/...` is accepted but
  never matches. Look the UUID up with `cbws projects get <project> -f json`.
- **GitHub's `sub` contains the owner and repository IDs**, as `<owner>@<owner-id>/<repo>@<repo-id>`.
  Get them with `curl -s https://api.github.com/repos/<owner>/<repo> | jq '.owner.id, .id'`.

The `sub` depends on how the workflow was triggered:

| Trigger | `sub` |
|---|---|
| push to / manual run on `main` | `repo:<owner>@<owner-id>/<repo>@<repo-id>:ref:refs/heads/main` |
| pull request | `repo:<owner>@<owner-id>/<repo>@<repo-id>:pull_request` |
| job with an environment | `repo:<owner>@<owner-id>/<repo>@<repo-id>:environment:<name>` |
| tag | `repo:<owner>@<owner-id>/<repo>@<repo-id>:ref:refs/tags/<tag>` |

For this repository the prefix is `repo:Marlinc@1240253/cbws-actions@1475428862`.

IAM bindings are per subject. There is no "whole repository" member, so every trigger a workflow
needs has to be granted separately. When a binding doesn't match, the `PermissionDenied` error shows
the exact identity IAM checked, which is the quickest way to see what to grant.

## Pool and provider

Done once per project.

```bash
PROJECT=playground

cbws -p "$PROJECT" sts workload-identity-pools create ci --display-name 'CI pipelines'

curl -s https://token.actions.githubusercontent.com/.well-known/jwks > github-jwks.json

cbws -p "$PROJECT" sts workload-identity-pools providers create github --pool ci \
  --issuer-uri https://token.actions.githubusercontent.com \
  --attribute-mapping subject=assertion.sub \
  --attribute-mapping display_name=assertion.repository \
  --attribute-mapping attribute.repository=assertion.repository \
  --attribute-mapping attribute.ref=assertion.ref \
  --attribute-mapping attribute.workflow=assertion.workflow \
  --attribute-condition 'assertion.repository_owner == "Marlinc"' \
  --jwks-file github-jwks.json
```

- **Audience:** without `--allowed-audiences`, the token's `aud` must be the provider name. The auth
  action requests exactly that.
- **Attribute condition:** always set one. Without it, any GitHub repository can get a federated
  identity from this provider. It can't impersonate anything that wasn't granted to its subject, but
  there is no reason to accept those tokens at all.

### Keeping the JWKS current

The provider doesn't fetch keys from GitHub. When GitHub rotates its signing keys, logins fail with
`invalid_grant` until the JWKS is updated. Compare and update:

```bash
diff <(cbws -p "$PROJECT" sts workload-identity-pools providers get github --pool ci -f json \
         | jq -r '.jwksJson | fromjson | .keys[].kid' | sort) \
     <(curl -s https://token.actions.githubusercontent.com/.well-known/jwks | jq -r '.keys[].kid' | sort)

curl -s https://token.actions.githubusercontent.com/.well-known/jwks |
  cbws -p "$PROJECT" sts workload-identity-pools providers update github --pool ci --jwks-file -
```

## Service account

The e2e workflow impersonates `cbws-actions-e2e@playground.iam-sa.cbws.xyz`. It has no roles on the
project: the tests only check that the login works (`cbws who-am-i` and an access token), so it
doesn't need access to anything.

```bash
PROJECT=playground
PROJECT_UUID=b225dfe6-1eb9-11ea-939b-9c81b2f6bed2
SA=cbws-actions-e2e
REPO="Marlinc@1240253/cbws-actions@1475428862"
SUBJECT_PREFIX="projects/${PROJECT_UUID}/workloadIdentityPools/ci/subject"

cbws -p "$PROJECT" iam service-accounts create "$SA"

for sub in "repo:${REPO}:ref:refs/heads/main" "repo:${REPO}:pull_request"; do
  cbws -p "$PROJECT" iam service-accounts add-member "$SA" federated "${SUBJECT_PREFIX}/${sub}"
done
```

`add-member` on a service account grants `services/iam.cbws.xyz/roles/service-account-token-generate`
by default, which allows minting tokens for that one account only.

The two subjects cover pushes to `main`, manual runs on `main` and pull requests from this repository.
Pull requests from forks don't get an OIDC token, so the e2e job skips them.

If a future test needs access to something, grant a role on the project. `projects add-member`
defaults to `roles/owner`, so always pass `--role`:

```bash
cbws -p "$PROJECT" projects add-member serviceAccount "${SA}@${PROJECT}.iam-sa.cbws.xyz" --role <role>
```

## Checking

```bash
cbws -p playground sts workload-identity-pools providers get github --pool ci
cbws -p playground iam service-accounts get-iam-policy cbws-actions-e2e
```

Removing a subject:

```bash
cbws -p playground iam service-accounts remove-member cbws-actions-e2e federated \
  "projects/b225dfe6-1eb9-11ea-939b-9c81b2f6bed2/workloadIdentityPools/ci/subject/repo:Marlinc@1240253/cbws-actions@1475428862:pull_request"
```

## GitHub repository variables

Set under Settings → Secrets and variables → Actions → Variables:

| Variable | Value |
|---|---|
| `CBWS_PROVIDER` | `projects/playground/workloadIdentityPools/ci/providers/github` |
| `CBWS_SERVICE_ACCOUNT` | `cbws-actions-e2e@playground.iam-sa.cbws.xyz` |

The job needs `permissions: id-token: write`.

## Troubleshooting

| Error | Likely cause |
|---|---|
| `invalid_grant` | Token rejected: wrong audience, expired, or a signing key missing from the JWKS. |
| `unauthorized_client` | The attribute condition refused the token. |
| `PermissionDenied` on impersonation | The workflow's `sub` isn't granted on the service account. Check the trigger table. |
