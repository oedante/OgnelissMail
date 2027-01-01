#!/bin/bash
# Проверки приложения на запущенном стенде (up.sh). Аргументы — flutter test.
cd "$(dirname "$0")/../../.."
export STAND_CA=${STAND_CA:-/tmp/ogneliss_stand_ca.pem}
exec env -u http_proxy -u https_proxy -u HTTP_PROXY -u HTTPS_PROXY -u ALL_PROXY -u all_proxy \
  flutter test --no-pub test/stand/sogo_stand_test.dart "$@"
