#!/bin/bash
set -euo pipefail
version="${1:?version required}"
build="${2:?build required}"
if [[ "$build" =~ ^[1-9][0-9]{0,3}$ && "$version" =~ ^0\.([1-9][0-9]{0,2})\.([1-9][0-9]{0,3})$ ]] \
  && (( BASH_REMATCH[1] >= 5 )) && [[ "${BASH_REMATCH[2]}" == "$build" ]]; then
  exit 0
fi
echo "버전은 0.M.N(M은 5 이상), 빌드 번호는 N이어야 합니다: $version / $build" >&2
exit 1
