#!/usr/bin/env bash
# nix-codesign: give Nix-installed macOS apps and launchd programs a stable
# code-signing identity, so privacy permissions (Accessibility, Screen
# Recording, Input Monitoring, ...) survive rebuilds.
#
# Nix builds are ad-hoc signed: their designated requirement is the binary's
# cdhash, so every rebuild that changes a wrapper or binary looks like a new
# app to TCC. Re-signing the installed copies with a local self-signed
# certificate makes the requirement `identifier X and certificate leaf = H"..."`,
# which stays the same across rebuilds and upgrades.
#
# Usage (normally called from nix-darwin activation, as root):
#   nix-codesign ensure-identity
#   nix-codesign sign-apps DIR [OWNER]       re-sign ad-hoc/unsigned *.app in DIR
#   nix-codesign sign-program SRC DEST ID    copy SRC to DEST and sign it as ID
#   nix-codesign prune-programs DIR NAME...  delete programs in DIR not named
#
# Environment: NIX_CODESIGN_STATE_DIR (default /var/db/nix-codesign),
#              NIX_CODESIGN_IDENTITY (certificate common name, default nix-codesign).
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

state_dir=${NIX_CODESIGN_STATE_DIR:-/var/db/nix-codesign}
identity=${NIX_CODESIGN_IDENTITY:-nix-codesign}
keychain=$state_dir/codesign.keychain-db
password_file=$state_dir/keychain-password
cert_file=$state_dir/certificate.pem

log() { printf 'nix-codesign: %s\n' "$*" >&2; }

# SHA-1 of the signing certificate; passing it to codesign avoids any
# ambiguity with identically named certificates in other keychains.
cert_hash() {
  openssl x509 -in "$cert_file" -noout -fingerprint -sha1 | sed 's/.*=//; s/://g'
}

unlock() {
  security unlock-keychain -p "$(cat "$password_file")" "$keychain"
}

ensure_identity() {
  if [[ -f $keychain && -f $password_file && -f $cert_file ]]; then
    unlock
    return
  fi
  log "creating code-signing identity '$identity' in $keychain"
  local tmp
  tmp=$(mktemp -d)
  # shellcheck disable=SC2064
  trap "rm -rf '$tmp'" RETURN
  (umask 077 && mkdir -p "$state_dir" && openssl rand -hex 32 >"$password_file")
  rm -f "$keychain"

  cat >"$tmp/req.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $identity
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
EOF
  # 100 years: the certificate hash is the identity TCC remembers, so it
  # must never need rotating.
  openssl req -x509 -newkey rsa:2048 -nodes -days 36500 -config "$tmp/req.cnf" \
    -keyout "$tmp/key.pem" -out "$tmp/cert.pem" 2>/dev/null
  local p12pw
  p12pw=$(openssl rand -hex 16)
  openssl pkcs12 -export -inkey "$tmp/key.pem" -in "$tmp/cert.pem" \
    -name "$identity" -out "$tmp/id.p12" -passout "pass:$p12pw"

  local pw
  pw=$(cat "$password_file")
  security create-keychain -p "$pw" "$keychain"
  security set-keychain-settings "$keychain" # never auto-lock
  security unlock-keychain -p "$pw" "$keychain"
  security import "$tmp/id.p12" -k "$keychain" -P "$p12pw" -T /usr/bin/codesign >/dev/null
  # Let codesign use the key without a GUI prompt.
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$pw" "$keychain" >/dev/null
  cp "$tmp/cert.pem" "$cert_file"
  chmod 644 "$cert_file"
}

# True when CODE is ad-hoc signed, unsigned, or already signed by us
# (anything signed by a real developer is left alone).
wants_signature() {
  local info
  info=$(codesign -dvv "$1" 2>&1 || true)
  [[ $info == *"Signature=adhoc"* || $info == *"not signed at all"* || $info == *"Authority=$identity"* ]]
}

sign() {
  codesign --force --sign "$(cert_hash)" --keychain "$keychain" \
    --preserve-metadata=entitlements "$@"
}

# Sign a bundle. --deep first: it re-signs nested frameworks, plugins and
# helpers too, so the whole bundle has one signer. That matters: AMFI kills
# an app at launch ("Launch Constraint Violation") when its main executable
# carries our certificate while nested code (e.g. Ghostty's Sparkle
# framework) is still signed by another developer.
sign_bundle() {
  local app=$1 helper bundle_id main
  sign --deep "$app" && return 0

  # --deep fails on some Nix-built bundles (e.g. a framework whose binary was
  # replaced by a wrapper). Re-signing only part of a bundle is safe only if
  # none of the nested code belongs to a real developer.
  if has_developer_signed_nested_code "$app"; then
    echo "cannot deep-sign and nested code is developer-signed; leaving ad-hoc" >&2
    return 1
  fi

  main=$(plutil -extract CFBundleExecutable raw "$app/Contents/Info.plist" 2>/dev/null || true)
  bundle_id=$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist" 2>/dev/null || true)
  bundle_id=${bundle_id:-${app##*/}}
  for helper in "$app"/Contents/MacOS/* "$app"/Contents/MacOS/.*; do
    [[ -f $helper && ! -L $helper && ${helper##*/} != "$main" ]] || continue
    sign --identifier "$bundle_id.${helper##*/}" "$helper" || return 1
  done
  sign "$app" && return 0

  # Nested code codesign refuses to seal: sign just the executables, which is
  # the shape Nix's own ad-hoc signatures already have.
  echo "bundle seal failed; signing executables only" >&2
  for helper in "$app"/Contents/MacOS/* "$app"/Contents/MacOS/.*; do
    [[ -f $helper && ! -L $helper && $(file -b "$helper") == Mach-O* ]] || continue
    if [[ ${helper##*/} == "$main" ]]; then
      sign --identifier "$bundle_id" "$helper" || return 1
    else
      sign --identifier "$bundle_id.${helper##*/}" "$helper" || return 1
    fi
  done
}

# True if any nested bundle or library in APP is signed with a certificate
# other than ours (i.e. by a real developer).
has_developer_signed_nested_code() {
  local item info
  while IFS= read -r -d '' item; do
    info=$(codesign -dvv "$item" 2>&1 || true)
    if [[ $info == *"Authority="* && $info != *"Authority=$identity"* ]]; then
      return 0
    fi
  done < <(find "$1/Contents" -mindepth 2 \( -name '*.framework' -o -name '*.app' -o -name '*.xpc' \
    -o -name '*.appex' -o -name '*.plugin' -o -name '*.bundle' -o -name '*.dylib' \) -print0)
  return 1
}

# LaunchServices caches each app's code identity. nix-darwin's rsync keeps
# the store's 1970 mtimes, so LaunchServices never notices the re-signed
# bundle and launches it against the stale (ad-hoc) record, which AMFI
# rejects as a launch constraint violation. Re-register explicitly, in the
# user's LaunchServices database (it is per user).
register_app() {
  local lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
  if [[ $EUID -eq 0 && -n ${NIX_CODESIGN_USER:-} ]]; then
    launchctl asuser "$(id -u "$NIX_CODESIGN_USER")" sudo -u "$NIX_CODESIGN_USER" "$lsregister" -f "$1"
  else
    "$lsregister" -f "$1"
  fi
}

sign_apps() {
  local dir=$1 owner=${2:-}
  [[ -d $dir ]] || return 0
  local app err
  for app in "$dir"/*.app; do
    [[ -d $app && ! -L $app ]] || continue
    wants_signature "$app" || continue
    chmod -R u+w "$app"
    if err=$(sign_bundle "$app" 2>&1); then
      if [[ $err == *"executables only"* ]]; then
        log "signed ${app##*/} (executables only; bundle has nested code codesign cannot seal)"
      else
        log "signed ${app##*/}"
      fi
    else
      log "warning: could not sign $app: ${err##*$'\n'}"
    fi
    # Leave permissions the way the installer expects on its next run:
    # nix-darwin copies apps read-only (rsync --chmod=-w, as root), while
    # home-manager copies them writable (--chmod=+w) as the user and its
    # rsync fails on read-only directories.
    if [[ -n $owner ]]; then
      chown -R "$owner" "$app"
    else
      chmod -R a-w "$app"
    fi
    register_app "$app" || log "warning: could not re-register ${app##*/} with LaunchServices"
  done
}

sign_program() {
  local src=$1 dest=$2 id=$3
  local stamp=$dest.source
  src=$(readlink -f "$src")
  if [[ -x $dest && -f $stamp && $(cat "$stamp") == "$src" &&
    $(codesign -dvv "$dest" 2>&1) == *"Authority=$identity"* ]]; then
    return 0
  fi
  mkdir -p "$(dirname "$dest")"
  local tmp=$dest.tmp.$$
  cp -f "$src" "$tmp"
  chmod 755 "$tmp"
  if sign --identifier "$id" "$tmp"; then
    chmod 555 "$tmp"
    mv -f "$tmp" "$dest"
    printf '%s\n' "$src" >"$stamp"
    log "signed program $dest ($id)"
  else
    rm -f "$tmp"
    log "warning: could not sign $src"
  fi
}

prune_programs() {
  local dir=$1
  shift
  [[ -d $dir ]] || return 0
  local f name keep
  for f in "$dir"/*; do
    [[ -e $f ]] || continue
    name=${f##*/}
    name=${name%.source}
    keep=0
    for k in "$@"; do [[ $name == "$k" ]] && keep=1; done
    if [[ $keep == 0 ]]; then
      rm -f "$f"
      log "removed stale program $f"
    fi
  done
}

cmd=${1:-}
shift || true
case $cmd in
ensure-identity) ensure_identity ;;
sign-apps) sign_apps "$@" ;;
sign-program) sign_program "$@" ;;
prune-programs) prune_programs "$@" ;;
cert-hash) cert_hash ;;
*)
  echo "usage: nix-codesign {ensure-identity|sign-apps|sign-program|prune-programs|cert-hash}" >&2
  exit 2
  ;;
esac
