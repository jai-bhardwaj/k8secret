#!/usr/bin/env bash
# Prove that older versions update to this checkout, and end with one app.
#
#   ./macos/scripts/update-lab.sh <version to pretend> <old source>...
#   ./macos/scripts/update-lab.sh 0.7.4 /tmp/src-0.7.1 /tmp/src-0.7.2 /tmp/src-0.7.3
#
# An old source is a folder holding that version's macos/, for example from
#   git archive v0.7.1 macos | tar -x -C /tmp/src-0.7.1
#
# Builds the real apps under a test identifier, with one test file added, and
# lets each old one update itself from a server on 127.0.0.1 that forwards like
# GitHub does after the project was renamed. Then runs
# release/install.sh the same way. Nothing is installed: all of it happens in a
# temporary folder, with a made-up kubeconfig. Windows open for a few seconds.
# ROUNDS=5 repeats the updates; KEEP_LAB=1 keeps the folder.

set -euo pipefail

NEW_VERSION="${1:?Usage: ./update-lab.sh <version> <old source>...}"
shift
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
LAB="$(cd "$(mktemp -d /tmp/update-lab.XXXXXX)" && pwd -P)"
ID="test.update-lab.p$$"
PASS=0
FAILED=0
SERVER=""

# shellcheck disable=SC2317  # invoked by the EXIT trap, not called directly
cleanup() {
    [[ -z "$SERVER" ]] || kill "$SERVER" 2>/dev/null || true
    defaults delete "$ID" >/dev/null 2>&1 || true
    rm -rf "${HOME:?}/Library/Caches/$ID" "$HOME/Library/HTTPStorages/$ID" \
        "$HOME/Library/Saved Application State/$ID.savedState"
    if [[ -n "${KEEP_LAB:-}" ]]; then echo "Kept $LAB"; else rm -rf "$LAB"; fi
}
trap cleanup EXIT

check() { # <what> <command...>
    local what="$1"; shift
    if "$@"; then PASS=$((PASS + 1)); echo "  ok    $what"
    else FAILED=$((FAILED + 1)); echo "  FAIL  $what"; fi
}
plist() { /usr/libexec/PlistBuddy -c "Print :$2" "$1/Contents/Info.plist" 2>/dev/null; }
is() { [[ "$1" == "$2" ]]; }
apps() { find "$1" -maxdepth 1 -name '*.app*' -exec basename {} \; | sort | tr '\n' ' '; }
name_of() { sed -n 's/.*static let appName = "\(.*\)".*/\1/p' "$1/macos/Sources/K8Secret/AppConstants.swift"; }
version_of() { sed -n 's/.*static let version = "\(.*\)".*/\1/p' "$1/macos/Sources/K8Secret/AppConstants.swift"; }

printf 'apiVersion: v1\nkind: Config\ncurrent-context: made-up\nclusters:\n- name: made-up\n  cluster: {server: "https://127.0.0.1:1"}\ncontexts:\n- name: made-up\n  context: {cluster: made-up, user: nobody}\nusers:\n- name: nobody\n  user: {token: made-up}\n' > "$LAB/kubeconfig"
export KUBECONFIG="$LAB/kubeconfig"

mkdir -p "$LAB/www"
/usr/bin/python3 -I - "$LAB" <<'PY' &
# GitHub after the project was renamed: the raw file answers under both names, a
# download under the old name is forwarded to the new one, and that one to
# GitHub's storage host.
import functools, http.server, re, sys
lab = sys.argv[1]
class Handler(http.server.SimpleHTTPRequestHandler):
    def do_GET(self):
        path = self.path
        with open(lab + "/requests.log", "a") as f: f.write(path + "\n")
        # curl goes through a wrapper and needs a local address; the app does not.
        curl = self.headers.get("User-Agent", "").startswith("curl")
        base = "http://127.0.0.1:%d/" % self.server.server_port if curl else "https://"
        old = re.match(r"/github\.com/jai-bhardwaj/k8secret/(.*)", path)
        new = re.match(r"/github\.com/jai-bhardwaj/lanternhex/releases/download/(.*)", path)
        if old: return self.forward(301, base + "github.com/jai-bhardwaj/lanternhex/" + old[1])
        if new: return self.forward(302, base + "release-assets.githubusercontent.com/" + new[1])
        self.path = path.replace("/jai-bhardwaj/k8secret/", "/jai-bhardwaj/lanternhex/")
        super().do_GET()
    def forward(self, code, to):
        self.send_response(code); self.send_header("Location", to)
        self.send_header("Content-Length", "0"); self.end_headers()
server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Handler, directory=lab + "/www"))
sys.stderr = open(lab + "/server.log", "w")
open(lab + "/port", "w").write(str(server.server_port))
server.serve_forever()
PY
SERVER=$!
until [[ -s "$LAB/port" ]]; do sleep 0.2; done
PORT="$(cat "$LAB/port")"

# Build <source> into <folder>/<name>.app, the way publish.sh puts it together.
build() { # <source> <version or ""> <output folder>
    local src out="$3" app name version
    src="$LAB/src-$(basename "$out")"
    mkdir -p "$src" "$out"
    rsync -a --exclude .build --exclude dmg "$1/macos" "$src/"
    [[ -z "$2" ]] || sed -i '' "s/static let version = \".*\"/static let version = \"$2\"/" "$src/macos/Sources/K8Secret/AppConstants.swift"
    cp "$ROOT/macos/scripts/update-lab/UpdateLab.swift" "$src/macos/Sources/K8Secret/"
    # The first line of the app's init, before it opens anything.
    perl -0pi -e 's/(struct K8SecretApp: App \{.*?\n    init\(\) \{\n)/$1        UpdateLab.start()\n/s' "$src/macos/Sources/K8Secret/K8SecretApp.swift"
    grep -q 'UpdateLab.start()' "$src/macos/Sources/K8Secret/K8SecretApp.swift"
    (cd "$src/macos" && swift build -c release --product K8Secret > "$LAB/build.log" 2>&1) \
        || { tail -30 "$LAB/build.log"; exit 1; }
    name="$(name_of "$src")"; version="$(version_of "$src")"
    app="$out/$name.app"
    mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
    sed -e "s/__VERSION__/$version/g" -e "s/__NAME__/$name/g" "$src/macos/release/Info.plist.template" > "$app/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $ID" -c "Add :LSEnvironment dict" \
        -c "Add :LSEnvironment:KUBECONFIG string $KUBECONFIG" -c "Add :LSEnvironment:UPDATE_LAB_DIR string $LAB" \
        -c "Add :LSEnvironment:UPDATE_LAB_ID string $ID" -c "Add :LSEnvironment:UPDATE_LAB_PORT string $PORT" \
        "$app/Contents/Info.plist"
    cp "$src/macos/.build/release/K8Secret" "$app/Contents/MacOS/k8secret"
    cp "$src/macos/release/AppIcon.icns" "$app/Contents/Resources/"
    codesign --force --sign - "$app" 2>/dev/null
}

# Put <app> on the fake GitHub as the latest release.
serve() { # <app> <with name: yes/no>
    local name version dmg stage sha
    name="$(basename "$1" .app)"; version="$(plist "$1" CFBundleShortVersionString)"
    dmg="$LAB/www/release-assets.githubusercontent.com/v$version/$name-$version.dmg"
    stage="$(mktemp -d "$LAB/stage.XXXXXX")"
    mkdir -p "$(dirname "$dmg")" "$LAB/www/raw.githubusercontent.com/jai-bhardwaj/lanternhex/main/release"
    cp -R "$1" "$stage/"
    ln -s /Applications "$stage/Applications"
    hdiutil create -volname "$name" -fs HFS+ -srcfolder "$stage" -ov -format UDZO "$dmg" >/dev/null
    sha="$(shasum -a 256 "$dmg" | awk '{print $1}')"
    {
        echo '{'
        [[ "$2" == no ]] || echo "  \"name\": \"$name\","
        printf '  "version": "%s",\n  "url": "https://github.com/jai-bhardwaj/k8secret/releases/download/v%s/%s",\n' "$version" "$version" "$(basename "$dmg")"
        printf '  "notes": "Test",\n  "minOS": "14.0",\n  "date": "2026-12-26",\n  "sha256": "%s"\n}\n' "$sha"
    } > "$LAB/www/raw.githubusercontent.com/jai-bhardwaj/lanternhex/main/release/latest.json"
}

NEW_NAME="$(name_of "$ROOT")"
echo "Building $NEW_NAME $NEW_VERSION..."
build "$ROOT" "$NEW_VERSION" "$LAB/new"
NEW_APP="$LAB/new/$NEW_NAME.app"

# The name of the app before 0.7.3. A copy that updated itself since keeps it as
# its file name, so newer versions are tried under both.
OLD_NAME=K8Secret
OLD_APPS=()
LAST_BEFORE_RENAME=""
for OLD in "$@"; do
    V="$(version_of "$OLD")"
    echo "Building the old $V..."
    build "$OLD" "" "$LAB/old-$V"
    OLD_APPS+=("$LAB/old-$V/$(name_of "$OLD").app")
    if [[ "$(name_of "$OLD")" == "$OLD_NAME" ]]; then
        LAST_BEFORE_RENAME="$LAB/old-$V/$OLD_NAME.app"
    else
        mkdir "$LAB/old-$V-renamed"
        cp -R "$LAB/old-$V/$(name_of "$OLD").app" "$LAB/old-$V-renamed/$OLD_NAME.app"
        OLD_APPS+=("$LAB/old-$V-renamed/$OLD_NAME.app")
    fi
done

for ROUND in $(seq "${ROUNDS:-1}"); do for OLD_APP in "${OLD_APPS[@]}"; do
    V="$(plist "$OLD_APP" CFBundleShortVersionString)"
    FILE="$(basename "$OLD_APP")"
    echo "$V in $FILE updates itself (round $ROUND):"
    serve "$NEW_APP" yes
    HOMEDIR="$LAB/Applications-$(basename "$(dirname "$OLD_APP")")"
    rm -rf "$HOMEDIR"
    mkdir "$HOMEDIR"
    cp -R "$OLD_APP" "$HOMEDIR/"
    defaults write "$ID" K8Secret.lastContext "kept-from-$V"
    rm -f "$LAB/app.log" "$LAB/requests.log"
    open -g "$HOMEDIR/$FILE"
    for _ in $(seq 90); do
        grep -qE '(up-to-date|failed|refused [^ ]* |no-manifest)' "$LAB/app.log" 2>/dev/null && break
        sleep 1
    done
    sleep 2
    sed 's/^/        | /' "$LAB/app.log"
    check "$V accepts the release" grep -q "^$V accepted $NEW_VERSION" "$LAB/app.log"
    check "one app is left, $FILE" is "$(apps "$HOMEDIR")" "$FILE "
    check "it is version $NEW_VERSION" is "$(plist "$HOMEDIR/$FILE" CFBundleShortVersionString)" "$NEW_VERSION"
    check "it calls itself $NEW_NAME" is "$(plist "$HOMEDIR/$FILE" CFBundleName)" "$NEW_NAME"
    check "its signature is valid" codesign --verify --strict "$HOMEDIR/$FILE"
    check "it started again with the old settings" grep -q "^$NEW_VERSION started name=$NEW_NAME file=$FILE setting=kept-from-$V" "$LAB/app.log"
    check "it runs, and sees no further update" grep -q "^$NEW_VERSION up-to-date windows=[1-9]" "$LAB/app.log"
    check "About shows the trademark notice" grep -q "^$NEW_VERSION about .*registered trademark of The Linux Foundation.*$NEW_NAME is an independent product" "$LAB/app.log"
    # Versions before 0.7.3 ask under the old name and must be forwarded; newer ones must not depend on it.
    PROJECT="$(plist "$OLD_APP" CFBundleName | tr '[:upper:]' '[:lower:]')"
    check "$V asked the address of its time, $PROJECT" is "$(sed -n 1p "$LAB/requests.log")" "/raw.githubusercontent.com/jai-bhardwaj/$PROJECT/main/release/latest.json"
    check "its download was forwarded twice" is "$(grep '\.dmg' "$LAB/requests.log" | cut -d/ -f2-4 | tr '\n' ' ')" \
        "github.com/jai-bhardwaj/k8secret github.com/jai-bhardwaj/lanternhex release-assets.githubusercontent.com/v$NEW_VERSION/$NEW_NAME-$NEW_VERSION.dmg "
    check "$NEW_VERSION asks the new address" is "$(tail -1 "$LAB/requests.log")" "/raw.githubusercontent.com/jai-bhardwaj/lanternhex/main/release/latest.json"
    check "no process is left" is "$(pgrep -f "$HOMEDIR" || true)" ""
done; done

# --- install.sh, with its folder and names pointed at the lab ----------------
mkdir "$LAB/bin"
cat > "$LAB/bin/curl" <<CURL
#!/bin/bash
for a in "\$@"; do set -- "\$@" "\${a/#https:\/\//http://127.0.0.1:$PORT/}"; shift; done
exec /usr/bin/curl "\$@"
CURL
chmod +x "$LAB/bin/curl"
install_into() {
    sed -e "s|^INSTALL_DIR=.*|INSTALL_DIR=\"$1\"|" -e "s|^BUNDLE_ID=.*|BUNDLE_ID=\"$ID\"|" \
        -e "s|^PROCESS_NAME=.*|PROCESS_NAME=\"no-such-process-$$\"|" "$ROOT/release/install.sh" > "$LAB/install.sh"
    ! grep -q '"/Applications"' "$LAB/install.sh" || return 1
    PATH="$LAB/bin:$PATH" bash "$LAB/install.sh" > "$LAB/install.log" 2>&1 || { cat "$LAB/install.log"; return 1; }
}

echo "install.sh:"
D="$LAB/i-clean"; mkdir "$D"
serve "$NEW_APP" yes
check "installs on a clean Mac" install_into "$D"
check "one app, $NEW_NAME.app" is "$(apps "$D")" "$NEW_NAME.app "
for OLD_APP in "${OLD_APPS[@]}"; do
    V="$(basename "$(dirname "$OLD_APP")")"; V="${V#old-}"
    D="$LAB/i-over-$V"; mkdir "$D"
    cp -R "$OLD_APP" "$D/"
    check "installs over $V" install_into "$D"
    check "one app, $NEW_NAME.app" is "$(apps "$D")" "$NEW_NAME.app "
    D="$LAB/i-again-$V"; mkdir "$D"
    cp -R "$LAB/Applications-old-$V/." "$D/"
    check "installs over a $V that updated itself" install_into "$D"
    check "one app, $NEW_NAME.app" is "$(apps "$D")" "$NEW_NAME.app "
done
D="$LAB/i-foreign"; mkdir -p "$D/K8Secret.app/Contents"
printf '<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>org.example.other</string></dict></plist>' > "$D/K8Secret.app/Contents/Info.plist"
check "installs beside somebody else's K8Secret.app" install_into "$D"
check "and leaves that one alone" is "$(apps "$D")" "K8Secret.app $NEW_NAME.app "
if [[ -n "$LAST_BEFORE_RENAME" ]]; then
    D="$LAB/i-before"; mkdir "$D"
    serve "$LAST_BEFORE_RENAME" no
    check "a release that names no app is still installed" install_into "$D"
    check "one app, $OLD_NAME.app" is "$(apps "$D")" "$OLD_NAME.app "
fi

echo
echo "$PASS passed, $FAILED failed"
[[ "$FAILED" -eq 0 ]]
