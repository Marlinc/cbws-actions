#!/usr/bin/env bash
# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.

# Writes an external_account credentials file that reads its subject token
# from the GitHub OIDC endpoint, and exports it as CBWS_CREDENTIALS.
set -euo pipefail

fail() {
  echo "::error title=cbws auth::$1"
  exit 1
}

if [[ -z "${ACTIONS_ID_TOKEN_REQUEST_URL:-}" || -z "${ACTIONS_ID_TOKEN_REQUEST_TOKEN:-}" ]]; then
  fail "no GitHub OIDC token available, add 'permissions: id-token: write' to the job"
fi

[[ "$PROVIDER" =~ ^projects/[^/]+/workloadIdentityPools/[^/]+/providers/[^/]+$ ]] ||
  fail "workload-identity-provider must look like projects/<project>/workloadIdentityPools/<pool>/providers/<provider>"

# Accept a bare email and turn it into the full name.
if [[ "$SERVICE_ACCOUNT" =~ ^projects/[^/]+/serviceAccounts/[^/]+$ ]]; then
  sa_name="$SERVICE_ACCOUNT"
elif [[ "$SERVICE_ACCOUNT" =~ ^[^@/]+@([^.]+)\.iam-sa\.cbws\.xyz$ ]]; then
  sa_name="projects/${BASH_REMATCH[1]}/serviceAccounts/${SERVICE_ACCOUNT}"
else
  fail "service-account must be an email like name@project.iam-sa.cbws.xyz or projects/<project>/serviceAccounts/<email>"
fi

audience="${AUDIENCE:-$PROVIDER}"
token_request_url="${ACTIONS_ID_TOKEN_REQUEST_URL}&audience=$(jq -rn --arg a "$audience" '$a | @uri')"

dir="${RUNNER_TEMP:?}"
file="$(mktemp "${dir}/cbws-credentials-XXXXXXXX.json")"
chmod 600 "$file"

jq -n \
  --arg audience "$PROVIDER" \
  --arg sa "$sa_name" \
  --arg url "$token_request_url" \
  --arg auth "bearer ${ACTIONS_ID_TOKEN_REQUEST_TOKEN}" \
  --arg token_url "${TOKEN_URL:-}" \
  --arg iam_endpoint "${IAM_ENDPOINT:-}" \
  '{
    type: "external_account",
    audience: $audience,
    subject_token_type: "urn:ietf:params:oauth:token-type:jwt",
    service_account_impersonation: $sa,
    credential_source: {
      url: $url,
      headers: {Authorization: $auth},
      format: {type: "json", subject_token_field_name: "value"}
    }
  }
  + (if $token_url != "" then {token_url: $token_url} else {} end)
  + (if $iam_endpoint != "" then {iam_endpoint: $iam_endpoint} else {} end)' >"$file"

echo "CBWS_CREDENTIALS=$file" >>"$GITHUB_ENV"
if [[ -n "${PROJECT:-}" ]]; then
  echo "CBWS_PROJECT=$PROJECT" >>"$GITHUB_ENV"
fi
echo "file=$file" >>"$GITHUB_OUTPUT"

echo "Wrote CBWS credentials for ${sa_name} to ${file}"
