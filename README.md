# homebrew-tap

Homebrew formulae for Techfolk tools.

```sh
brew install techfolk-as/tap/brightfolk
```

The brightfolk source is private. Its release workflow commits each binary to
`binaries/`, tags the commit `brightfolk-<build>`, and points the formula at it.

## Techbox

Techbox's source is private, so it is not distributed as a formula. Staff
install it with their own Google identity from the private Techfolk bucket:

```sh
curl -fsSL https://raw.githubusercontent.com/Techfolk-AS/homebrew-tap/main/dist/install.sh | sh
```

Prerequisites: macOS, the [Google Cloud CLI](https://cloud.google.com/sdk/docs/install)
signed in as your techfolk.no account, Node.js 22.19+ and Docker Desktop or
Colima for the first launch. The installer verifies the download against the
release manifest, installs under `~/.local/share/techbox`, and links
`~/.local/bin/techbox`. Rerun the same command to upgrade; close open Techbox
sessions first.

`dist/install.sh` contains nothing sensitive: the source tarball itself only
serves to techfolk.no Google accounts via bucket IAM.
