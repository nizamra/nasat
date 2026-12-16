#!/bin/sh
set +x
set -eu
umask 077
IFS= read -r password
password=${password%"$(printf '\r')"}
case "$password" in ''|*[!a-f0-9]*) exit 11 ;; esac
[ "${#password}" = 40 ]
name=book-factory
target="local/$name"
mc admin info local >/dev/null
if mc admin user info local "$name" >/dev/null 2>&1; then exit 12; fi
if mc admin policy info local "$name" >/dev/null 2>&1; then exit 13; fi
if ! mc stat "$target" >/dev/null 2>&1; then mc mb "$target" >/dev/null; fi
case "$(mc anonymous get "$target")" in *private*|*disabled*) ;; *) exit 14 ;; esac
case "$(mc version info "$target")" in *enabled*|*Enabled*) ;; *) mc version enable "$target" >/dev/null ;; esac
echo private-bucket-ready
mc admin policy create local "$name" /dev/stdin >/dev/null <<'POLICY'
{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Action":["s3:GetBucketLocation","s3:ListBucket"],"Resource":["arn:aws:s3:::book-factory"]},{"Effect":"Allow","Action":["s3:GetObject","s3:PutObject"],"Resource":["arn:aws:s3:::book-factory/*"]}]}
POLICY
echo policy-ready
mc admin user add local "$name" "$password" >/dev/null 2>&1
mc admin policy attach local "$name" --user "$name" >/dev/null
echo storage-principal-ready
