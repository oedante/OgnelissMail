#!/bin/bash
service postgresql start; service memcached start
mkdir -p /run/sogo /var/log/sogo; chown sogo:sogo /run/sogo /var/log/sogo
su -s /bin/sh sogo -c '/usr/sbin/sogod -WOUseWatchDog YES -WONoDetach NO -WOPidFile /run/sogo/sogo.pid -WOLogFile /var/log/sogo/sogo.log'
touch /var/log/dovecot.log /var/log/postfix.log
nginx; dovecot; postfix start
echo ready; exec tail -F /var/log/dovecot.log /var/log/postfix.log /var/log/sogo/sogo.log
