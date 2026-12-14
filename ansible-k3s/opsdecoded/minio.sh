#!/bin/sh
# Use only the admin alias already configured inside Nasat's MinIO sidecar.
set +x
set -eu
umask 077
# Map failures to fixed stage codes. Never expose command output to the play recap.
stage=40
trap 'rc=$?; case "$rc" in 0|137) exit "$rc" ;; *) exit "$stage" ;; esac' EXIT
IFS= read -r api
IFS= read -r renderer
IFS= read -r publisher
mc admin info local >/dev/null
stage=41
for kind in assets renders previews archives; do
    target="local/opsdecoded-$kind"
    if ! mc stat "$target" >/dev/null 2>&1; then
        mc mb "$target"
        echo "created $target"
    fi
    access=$(mc anonymous get "$target")
    case "$access" in
        *private*|*disabled*) ;;
        *) echo 'Unexpected bucket access policy' >&2; exit 1 ;;
    esac
    version=$(mc version info "$target")
    case "$version" in
        *enabled*|*Enabled*) ;;
        *) mc version enable "$target"; echo 'created bucket versioning' ;;
    esac
done
for role in api renderer publisher; do
    stage=42
    IFS= read -r policy
    name="opsdecoded-$role"
    case "$role" in
        api) key="$api" ;;
        renderer) key="$renderer" ;;
        publisher) key="$publisher" ;;
    esac
    if info=$(mc admin user info local "$name" --json 2>&1); then
        :
    else
        rc=$?
        case "$info" in
            *'"Code":"XMinioAdminNoSuchUser"'*) ;;
            *) exit "$rc" ;;
        esac
        mc admin user add local "$name" "$key" >/dev/null
        echo "created $name"
    fi
    stage=43
    if info=$(mc admin policy info local "$name" --json 2>&1); then
        :
    else
        rc=$?
        case "$info" in
            *'"Code":"XMinioAdminNoSuchPolicy"'*) ;;
            *) exit "$rc" ;;
        esac
        printf '%s\n' "$policy" | mc admin policy create local "$name" /dev/stdin
        echo "created policy $name"
    fi
    stage=44
    info=$(mc admin user info local "$name")
    case "$info" in
        *"PolicyName: $name"*) ;;
        *) mc admin policy attach local "$name" --user "$name"
           echo "created attachment $name" ;;
    esac
done
