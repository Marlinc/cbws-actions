#!/usr/bin/env bash
# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.

# Copies the cbws binary out of the CLI image and puts it on the PATH.
set -euo pipefail

bin_dir="${RUNNER_TEMP:?}/cbws-cli"
mkdir -p "$bin_dir"

container="$(docker create "$CLI_IMAGE")"
trap 'docker rm -f "$container" >/dev/null' EXIT
docker cp "${container}:/usr/bin/cbws" "${bin_dir}/cbws"
chmod +x "${bin_dir}/cbws"

echo "$bin_dir" >>"$GITHUB_PATH"
"${bin_dir}/cbws" --version
