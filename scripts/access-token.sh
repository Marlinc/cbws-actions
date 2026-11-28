#!/usr/bin/env bash
# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.

# Gets an access token for the service account with the cbws CLI image.
set -euo pipefail

file="${CBWS_CREDENTIALS:?credentials step did not run}"

token="$(docker run --rm \
  --user "$(id -u):$(id -g)" \
  -e HOME=/tmp \
  -e CBWS_CREDENTIALS=/credentials.json \
  -v "${file}:/credentials.json:ro" \
  "$CLI_IMAGE" --oauth-cache-token=false accounts access-token)"

if [[ -z "$token" ]]; then
  echo "::error title=cbws auth::cbws accounts access-token returned no token"
  exit 1
fi

echo "::add-mask::${token}"
echo "access-token=${token}" >>"$GITHUB_OUTPUT"
