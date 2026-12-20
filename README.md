## Project Setup (Recommended)

To prepare your environment for development, simply run:

```shell
make setup
```
This will automatically:
- Install the Root CA certificate for HTTPS (MacOS or Linux)
- Add all required DNS entries from the project's hosts file to your `/etc/hosts`

You will be prompted for your administrator password (sudo) if necessary.

<details>
<summary>Manual Setup (Advanced)</summary>

## Manual Setup (Advanced)

If you need to run steps individually, use the following commands:

### Add DNS lookup to /etc/hosts
```shell
make apply-hosts
```
Checks each entry in the project's `hosts` file and adds only those missing to `/etc/hosts`.

### Install Root CA
```shell
make install-root-ca
```
Installs the Root CA certificate for HTTPS. For MacOS, uses the `security` command. For Linux, copies the certificate and runs `update-ca-certificates`. For other systems, follow manual instructions.
</details>

## Adding CA cert into Chrome on Linux
Chrome on Linux doesn't get the CA certificate from the OS global repository.
To add it manually follow the following instructions:

1. Go to Chrome Settings/Privacy and Security
2. Click Security and scroll down to "Manage Certificates"
3. In Local Certificates, click Custom and next to Trusted Certificates click Import
4. Import `/traefik/certs/ca/rootCA.crt`

## Run docker compose

The compose runs only synapse and element by default, so you can run rocket.chat via localhost development mode:
```shell
docker compose up
```

By passing the profile flag you can spin up a rocket.chat container included
```shell
docker compose --profile rc1 up
```

By passing the profile `all` it will spin up 2 rocket.chat instances and a second synapse `hs2`
```shell
docker compose --profile all up
```

### Profiles
- rc1 -> Spins up traefik, element, hs1 and rc1
- rc2 -> Spins up traefik, element, hs1 and rc2
- hs2 -> Spins up traefik, element, hs1 and hs2
- all -> Spins up traefik, element, hs1, hs2, rc1 and rc2

Multiples profiles can be passed like
```shell
docker compose --profile rc1 --profile hs2 up
```

### Rocket.Chat initial users
Rocket.Chat will spin up with an administrator user configured with username `admin` and password `admin`

### Synapse initial users
Synapse will spin up with an administrator user configured with username `admin` and password `admin`

### .env file
It's possible to copy the `.env.example` to `.env` and include the certificates and matrix signing key to
configure the services on startup.

## Accessing Element

Go to https://element

## Running Rocket.Chat locally

While [use system CA](https://github.com/nodejs/node/issues/58990) for MacOS is not supported on NodeJS, it's
necessary to manually point it to the extra certificate.

Run `make setup` or `make export-ca-cert` to add the CA path to the NodeJS Env Var.

Or manually export the Env Var from this repository and use the same shell to run meteor:
```shell
export NODE_EXTRA_CA_CERTS="$(PWD)/traefik/certs/ca/rootCA.crt"
```

Then it's possible to access it via `https://rc.host` which points to the host's machine port 3000

## Generating new certificates

On MacOS use [mkcert](https://github.com/FiloSottile/mkcert)

```shell
brew install mkcert
mkcert -install
cd traefik/certs
mkcert newdomain
```

## Cleaning up all data from containers

```shell
make clean-all
```

Or use `make` to see other commands
## MatrixRTC calls

Calls between Rocket.Chat servers and Element over Matrix, each server with its own LiveKit SFU: a
user publishes on their own server's SFU and subscribes to the others'. Rocket.Chat's side of it is
documented in the Rocket.Chat repository under `docs/features/video-conference-federation/`.

| Service       | Reached at                                                     | Role                                                                      |
| ------------- | -------------------------------------------------------------- | ------------------------------------------------------------------------- |
| `rc1`, `rc2`  | https://rc1, https://rc2                                       | Rocket.Chat built from a checkout with MatrixRTC (`RC_IMAGE`)             |
| `livekit-rc1` | `ws://localhost:7980`, `7981/tcp`, `7982/udp`                  | rc1's SFU                                                                 |
| `livekit-rc2` | `ws://localhost:7990`, `7991/tcp`, `7992/udp`                  | rc2's SFU                                                                 |
| `hs1`         | https://hs1                                                    | Synapse with MatrixRTC turned on (`hs1/homeserver.yaml`)                  |
| `livekit-hs1` | `ws://localhost:7880`, `7881/tcp`, `7882/udp`                  | hs1's SFU                                                                 |
| `lk-jwt-hs1`  | https://hs1/livekit/jwt                                        | LiveKit tokens for hs1's users and federated ones, for an OpenID token    |
| `element`     | https://element                                                | Element Web v1.12.38 on hs1, with Element Call 0.30.2 embedded            |

LiveKit advertises `127.0.0.1` in its ICE candidates, so calls work from browsers on this machine
only; that is also why each SFU's container ports equal its host ports.

### First run

Besides the setup above (hosts, CA, `.env` with both licences and signing keys), you need
`meteor`, `yarn`, `jq` and `curl`, and a Rocket.Chat checkout with `yarn install` done.

```shell
# .env: where the checkout is, the image to build and run, and TEST_MODE for the seeds and the check
echo 'ROCKETCHAT_DIR=/path/to/Rocket.Chat' >> .env
echo 'RC_IMAGE=rocketchat/rocket.chat:matrixrtc-poc' >> .env
echo 'RC_TEST_MODE=api' >> .env

make matrixrtc-build   # about 8 minutes: workspace packages, Vite client, meteor build, docker build
make matrixrtc-up      # starts everything and waits until each service answers
make matrixrtc-seed    # alice@rc1, carol@rc2, elena@hs1, and federated rooms between them
```

After changing Rocket.Chat code, rebuild and recreate rc1 and rc2 (data is kept):

```shell
./matrixrtc/build-image.sh --no-packages   # when nothing under packages/ or ee/packages/ changed
./matrixrtc/up.sh --recreate
```

`build-image.sh` builds a Linux image from a macOS checkout: it swaps the macOS binaries that
sharp, esbuild and `@napi-rs/pinyin` put in the bundle for the linux-musl ones
(`fix-bundle-natives.js`) and leaves out `@rocket.chat/message-parser-napi`.

Without `RC_IMAGE`, rc1 and rc2 run the released image named in `docker-compose.yml`, as before:
the MatrixRTC settings are then simply unknown to them.

`seed.sh` sets `VideoConf_LiveKit_Api_Url`, the address the server uses for LiveKit's server API,
to `http://livekit-rc1:7980` on rc1 and `http://livekit-rc2:7990` on rc2. Left empty, the server
uses the client-facing `ws://localhost:79x0`, which inside its container is the container itself,
so closing the call's LiveKit room when a federated call ends fails. The setting comes with
Rocket.Chat #42724; the seed skips it, with a note, on a server without it.

| User    | Where           | Password            |
| ------- | --------------- | ------------------- |
| `alice` | https://rc1     | `Alice-MatrixRTC-1` |
| `carol` | https://rc2     | `Carol-MatrixRTC-2` |
| `elena` | https://element | `Elena-MatrixRTC-3` |
| `admin` | everywhere      | `admin`             |

Use one browser profile per user. On Element, a new browser is asked to confirm its identity:
choose "Can't confirm?" and reset it, which keeps the rooms.

### Call modes

Rocket.Chat's `Federation_Service_MatrixRTC_Mode` defaults to `compatibility`; `matrix_2_0` sends
`m.rtc.member` sticky events, which Element Call 0.27 and later read. Both Rocket.Chat servers and
Element Call must use the same mode. The media check sets all three; by hand, change it in each
server's admin (Federation) and in Element Call's settings.

### Media check

`matrixrtc/media-check` drives real calls in Chrome with its fake camera and microphone, one browser
context per user. It checks from WebRTC statistics that every participant receives the others'
audio and video, that turning a microphone or camera off and on shows on the other side, and that
leaving ends the call on each server. It writes `report.json` and screenshots under
`matrixrtc/media-check/results/`, and exits non-zero when a check fails. It needs Node 22.18 or
later and installs its own Playwright on first run.

```shell
make matrixrtc-check                                  # rc1-rc2 and rc1-hs1, in both modes
make matrixrtc-check MODE=matrix_2_0 SCENARIO=rc1-rc2
./matrixrtc/media-check/run.sh --scenario rc1-hs1 --start-from element   # Element places the call
./matrixrtc/media-check/run.sh --help
```

| Scenario      | Participants                                  |
| ------------- | --------------------------------------------- |
| `rc1-rc2`     | alice@rc1 and carol@rc2                       |
| `rc1-hs1`     | alice@rc1 and elena@hs1 on Element            |
| `three-way`   | alice@rc1, carol@rc2 and elena@hs1            |
| `hs1-control` | two Element users on hs1, without Rocket.Chat |

`hs1-control` tells a problem in the environment from one in Rocket.Chat. On macOS, run the check
from a terminal app that may use the microphone (System Settings > Privacy & Security > Microphone):
Chrome waits for that permission before opening its fake devices.

The scenarios below check what Rocket.Chat #42724 adds, so they run only when named, against an
image with it; `--mode` applies to them as to the others.

| Scenario            | Checks                                                                                                                                                       |
| ------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `sfu-room`          | after an rc1–rc2 call, each server's LiveKit room is gone within 5 s of its conference ending (read from each SFU's room list, with the compose file's keys) |
| `decline-rc2`       | carol@rc2 declines alice@rc1's call: both servers record it, alice sees "Declined", carol never joins, and the call ends once alice hangs up                 |
| `decline-element`   | the same with elena@hs1 declining in Element                                                                                                                 |
| `long-call`         | an rc1–rc2 call held past the 10-minute federated token (`--hold-minutes`, 12 by default): media at every minute, then media and mute both ways              |
| `add-participants`  | adding a non-member of `#matrixrtc-interop` to a call in it is refused (`error-videoconf-federation-non-member`), a mixed request too, a member is added     |
| `add-people-button` | the call's people panel has no "Add people" in a federated DM or `#matrixrtc-interop`, and has it in a private group of rc1 only                             |

`add-participants` and `add-people-button` create, the first time, `dave-outsider` on rc1 (with a
random password) and the private group `local-only-add-people`.

```shell
./matrixrtc/media-check/run.sh --scenario decline-rc2 --scenario sfu-room
./matrixrtc/media-check/run.sh --scenario long-call --hold-minutes 2   # the code path, not the expiry
```

### Known limitations

- A server that joins a room while a call is going on may not see the Synapse members already in it
  until they refresh their membership.
- A failed check can leave a call open that later runs then see. Reset with `make matrixrtc-down`,
  `make clean-all` and `make matrixrtc-up matrixrtc-seed`.
- rc1 and rc2 resolve names with a resolver that fails at once (`dns: 127.0.0.1`): on Docker
  Desktop a CNAME lookup of a peer otherwise takes 10 seconds, longer than the federation SDK's
  5-second reachability check.
