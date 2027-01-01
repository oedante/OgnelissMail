#!/bin/bash
# Один раз при сборке: пользователи, сертификаты, настройки служб.
set -e
groupadd -g 5000 vmail; useradd -u 5000 -g vmail -d /var/vmail -m vmail

# Удостоверяющий центр стенда и сертификат mail.corp.test.
mkdir -p /stand/tls && cd /stand/tls
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj "/CN=Stand CA" -keyout ca.key -out ca.pem \
  -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign,cRLSign"
openssl req -newkey rsa:2048 -nodes -subj "/CN=mail.corp.test" -keyout srv.key -out srv.csr
printf 'subjectAltName=DNS:mail.corp.test,DNS:localhost,IP:127.0.0.1\nextendedKeyUsage=serverAuth\n' > srv.ext
openssl x509 -req -in srv.csr -CA ca.pem -CAkey ca.key -CAcreateserial -days 800 -extfile srv.ext -out srv.pem

# Люди стенда: a и b — сотрудники, d — делегат, g — общий ящик, room — переговорная.
: > /etc/dovecot/stand.users
for u in a b d g room; do echo "$u@corp.test:{PLAIN}stand-$u::::::" >> /etc/dovecot/stand.users; done
chown root:dovecot /etc/dovecot/stand.users; chmod 640 /etc/dovecot/stand.users
cp /stand/dovecot.conf /etc/dovecot/dovecot.conf
touch /etc/dovecot/stand-shared.db; mkdir -p /var/lib/dovecot/shared; chown -R vmail:vmail /var/lib/dovecot/shared

bash /stand/postfix.sh
mkdir -p /etc/sogo; cp /stand/sogo.conf /etc/sogo/sogo.conf; chown root:sogo /etc/sogo/sogo.conf; chmod 640 /etc/sogo/sogo.conf
cp /stand/nginx.conf /etc/nginx/sites-available/default

service postgresql start
su postgres -c "psql -qc \"CREATE ROLE sogo LOGIN PASSWORD 'sogo'\" -c 'CREATE DATABASE sogo OWNER sogo'"
PGPASSWORD=sogo psql -q -h 127.0.0.1 -U sogo sogo <<'SQL'
CREATE TABLE users (c_uid varchar(64) PRIMARY KEY, c_name varchar(64), c_password varchar(64), c_cn varchar(128),
  mail varchar(128), kind varchar(16), multiplebookings int);
INSERT INTO users VALUES
  ('a@corp.test','a@corp.test','stand-a','Анна Первая','a@corp.test',NULL,NULL),
  ('b@corp.test','b@corp.test','stand-b','Борис Второй','b@corp.test',NULL,NULL),
  ('d@corp.test','d@corp.test','stand-d','Дарья Делегат','d@corp.test',NULL,NULL),
  ('g@corp.test','g@corp.test','stand-g','Общий ящик','g@corp.test',NULL,NULL),
  ('room@corp.test','room@corp.test','stand-room','Переговорная','room@corp.test','location',1);
SQL
service postgresql stop
