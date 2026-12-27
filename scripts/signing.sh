# To be read by the build scripts: sign_app <app>.
# macOS remembers its camera, mic and Screen Recording switches by who signed the app. An app with no fixed key is another app
# after every build, so its switches look on and count for nothing (ARI-1195). This makes one key for this Mac, once, in a
# keychain of its own. It isn't an Apple account, it is trusted for nothing, and your own keychains and settings stay as they are.
# SIGN_IDENTITY signs with something else: "-" for no key, or a name from your keychain.
SIGN_FOLDER="${SIGN_FOLDER:-$HOME/Library/Application Support/OpenCam Signing}"

# Prints the key's number.
signing_key() {
  local chain="$SIGN_FOLDER/signing.keychain-db" secret="$SIGN_FOLDER/password" id
  if [ ! -f "$chain" ]; then
    local work made=0
    work=$(mktemp -d) || return 1
    (
      set -e
      umask 077
      mkdir -p "$SIGN_FOLDER"
      chmod 700 "$SIGN_FOLDER"
      /usr/bin/openssl rand -hex 24 > "$secret"
      printf '%s\n' '[req]' 'distinguished_name=dn' 'x509_extensions=v3' 'prompt=no' '[dn]' 'CN=OpenCam on this Mac' '[v3]' \
        'basicConstraints=critical,CA:false' 'keyUsage=critical,digitalSignature' 'extendedKeyUsage=critical,codeSigning' > "$work/c.cnf"
      /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -config "$work/c.cnf" -keyout "$work/k.pem" -out "$work/c.pem"
      /usr/bin/openssl pkcs12 -export -inkey "$work/k.pem" -in "$work/c.pem" -out "$work/k.p12" -passout "file:$secret"
      # Made beside it and moved, so a build that was stopped halfway never leaves half a key.
      security create-keychain -p "$(cat "$secret")" "$work/new.keychain-db"
      security import "$work/k.p12" -k "$work/new.keychain-db" -P "$(cat "$secret")" -T /usr/bin/codesign
      security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$(cat "$secret")" "$work/new.keychain-db"
      mv "$work/new.keychain-db" "$chain"
    ) >"$work/log" 2>&1 && made=1
    [ $made = 1 ] || tail -3 "$work/log" >&2
    rm -rf "$work"
    [ $made = 1 ] || return 1
  fi
  security unlock-keychain -p "$(cat "$secret")" "$chain" >&2 || return 1
  id=$(security find-identity -p codesigning "$chain" | awk '$2 ~ /^[0-9A-F]{40}$/ { print $2; exit }')
  [ -n "$id" ] && echo "$id"
}

sign_app() {
  local id
  if [ -n "${SIGN_IDENTITY:-}" ]; then codesign --force --deep -s "$SIGN_IDENTITY" "$1"; return; fi
  if id=$(signing_key); then
    codesign --force --deep --keychain "$SIGN_FOLDER/signing.keychain-db" -s "$id" "$1"
  else
    echo "This Mac's signing key could not be made, so macOS will ask for the camera, mic and screen again." >&2
    codesign --force --deep -s - "$1"
  fi
}
