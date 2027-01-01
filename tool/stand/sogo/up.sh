#!/bin/bash
# Собрать и запустить стенд с чистыми ящиками. Узел — mail.corp.test
# (127.0.0.2, обычные порты); сертификат УЦ стенда — в $STAND_CA.
set -e
cd "$(dirname "$0")"
export STAND_CA=${STAND_CA:-/tmp/ogneliss_stand_ca.pem}
grep -q ' mail\.corp\.test$' /etc/hosts || echo '127.0.0.2 mail.corp.test' >> /etc/hosts
docker build -q --network host --build-arg http_proxy="$HTTP_PROXY" --build-arg https_proxy="$HTTPS_PROXY" -t ogneliss-stand-sogo . >/dev/null
docker rm -f ogneliss-stand >/dev/null 2>&1 || true
ports=(); for p in 143 443 465 587 993 4190; do ports+=(-p "127.0.0.2:$p:$p"); done
docker run -d --name ogneliss-stand "${ports[@]}" ogneliss-stand-sogo >/dev/null
docker cp -q ogneliss-stand:/stand/tls/ca.pem "$STAND_CA"
for _ in $(seq 1 40); do
  docker exec ogneliss-stand sh -c 'ss -ltn | grep -q :20000 && ss -ltn | grep -q :993' && break
  sleep 1
done
# Календарь человека появляется после первого входа: без него приглашение
# положить некуда.
for u in a b d g room; do
  ok=$(curl -s -o /dev/null -w '%{http_code}' --noproxy '*' --cacert "$STAND_CA" -u "$u@corp.test:stand-$u" -X PROPFIND \
    -H 'Depth: 1' "https://mail.corp.test/SOGo/dav/$u@corp.test/Calendar/")
  [ "$ok" = 207 ] || { echo "вход $u: $ok"; docker logs --tail 30 ogneliss-stand; exit 1; }
done
# Папка «Archive» у d — 10 000 писем (I04).
docker exec ogneliss-stand mkdir -p /var/vmail/corp.test/d
docker exec ogneliss-stand perl -e '
  my $d = "/var/vmail/corp.test/d/.Archive"; mkdir $d; mkdir "$d/$_" for qw(cur new tmp);
  for my $i (1..10000) {
    open my $f, ">", "$d/cur/" . (1700000000 + $i * 60) . ".M$i.stand:2," . ($i % 3 ? "S" : "") or die;
    printf $f "From: a\@corp.test\r\nTo: d\@corp.test\r\nSubject: Letter %d\r\nMessage-ID: <big%d\@corp.test>\r\n" .
      "Date: Tue, 14 Nov 2023 22:13:20 +0000\r\nContent-Type: text/plain; charset=utf-8\r\n\r\nText %d\r\n", $i, $i, $i;
    close $f;
  }'
docker exec ogneliss-stand chown -R vmail:vmail /var/vmail/corp.test
echo "стенд готов"
