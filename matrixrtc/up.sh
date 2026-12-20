#!/usr/bin/env bash
# Starts what MatrixRTC calls need (rc1 and rc2 with their SFUs, hs1 with its SFU and lk-jwt-service,
# Element, traefik) and waits until each answers.
#
# Usage: ./matrixrtc/up.sh [--recreate]          (or: make matrixrtc-up)
#   --recreate  recreate rc1 and rc2 on the current image (after ./matrixrtc/build-image.sh) and drop
#               the untagged images of earlier builds

set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

RECREATE=false
while [[ $# -gt 0 ]]; do
	case "$1" in
		--recreate) RECREATE=true; shift ;;
		-h|--help) sed -n '2,7p' "$0"; exit 0 ;;
		*) echo "Unknown option: $1" >&2; exit 1 ;;
	esac
done

CA_CERT=traefik/certs/ca/rootCA.crt
env_value() { [[ -f .env ]] && grep -E "^$1=" .env | tail -1 | cut -d= -f2- || true; }
# The image compose runs: the shell's RC_IMAGE wins over .env, as in docker compose itself.
IMAGE="${RC_IMAGE:-$(env_value RC_IMAGE)}"
if [[ -z "$IMAGE" ]]; then
	echo "RC_IMAGE is not set in .env; set it to the image ./matrixrtc/build-image.sh built" >&2
	exit 1
fi
if ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
	echo "Image $IMAGE not found; build it first with ./matrixrtc/build-image.sh" >&2
	exit 1
fi
if [[ "${RC_TEST_MODE:-$(env_value RC_TEST_MODE)}" != api ]]; then
	echo "WARNING: RC_TEST_MODE is not api; the seeds and the media check need it (see README.md)" >&2
fi

PROFILES=(--profile rc1 --profile rc2)
docker compose "${PROFILES[@]}" up -d
if [[ "$RECREATE" == true ]]; then
	docker compose "${PROFILES[@]}" up -d --force-recreate --no-deps rc1 rc2
	# Earlier builds of build-image.sh, now untagged and unused (the label is set by that script).
	docker image prune -f --filter label=org.rocket.chat.matrixrtc.git-head >/dev/null
fi

wait_for() {
	local name="$1" url="$2" limit="${3:-300}" start=$SECONDS
	printf 'waiting for %-11s %s ' "$name" "$url"
	until curl -fsS --max-time 5 --cacert "$CA_CERT" "$url" >/dev/null 2>&1; do
		if (( SECONDS - start > limit )); then
			echo "TIMEOUT after ${limit}s"
			return 1
		fi
		printf '.'
		sleep 3
	done
	echo " up ($((SECONDS - start))s)"
}

wait_for livekit-rc1 http://localhost:7980 60
wait_for livekit-rc2 http://localhost:7990 60
wait_for livekit-hs1 http://localhost:7880 60
wait_for rc1 https://rc1/api/info
wait_for rc2 https://rc2/api/info
wait_for hs1 https://hs1/_matrix/client/versions 120
wait_for lk-jwt-hs1 https://hs1/livekit/jwt/healthz 60
wait_for element https://element 60

# Federation and the LiveKit provider are enterprise modules: without a valid licence the server
# answers its federation API with 403 and never registers the LiveKit settings.
for h in rc1 rc2; do
	code="$(curl -s --max-time 10 -o /dev/null -w '%{http_code}' --cacert "$CA_CERT" "https://$h/_matrix/federation/v1/version" || true)"
	if [[ "$code" == 200 ]]; then
		echo "federation on $h: enabled"
	else
		echo "WARNING: federation on $h answers HTTP $code; check the licence: docker compose logs rc1 | grep License" >&2
	fi
done

cat <<INFO

  rc1       https://rc1           (LiveKit ws://localhost:7980)
  rc2       https://rc2           (LiveKit ws://localhost:7990)
  hs1       https://hs1           (LiveKit ws://localhost:7880, tokens https://hs1/livekit/jwt)
  element   https://element
  admin     admin / admin on every server
  seed      ./matrixrtc/seed.sh          alice@rc1, carol@rc2 and a federated DM between them
            ./matrixrtc/seed-interop.sh  elena@hs1, a DM with alice@rc1 and a room with all three
  check     ./matrixrtc/media-check/run.sh --mode compatibility|matrix_2_0 --scenario ...
INFO
