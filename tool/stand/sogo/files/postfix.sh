#!/bin/bash
set -e
postconf -e "myhostname=mail.corp.test" "mydestination=" "inet_interfaces=all" "inet_protocols=ipv4" \
  "virtual_mailbox_domains=corp.test" "virtual_mailbox_maps=static:ok" \
  "virtual_transport=lmtp:unix:private/dovecot-lmtp" \
  "relayhost=" "default_transport=discard:stand" "relay_transport=discard:stand" \
  "smtpd_tls_cert_file=/stand/tls/srv.pem" "smtpd_tls_key_file=/stand/tls/srv.key" \
  "smtpd_sasl_type=dovecot" "smtpd_sasl_path=private/auth" "smtpd_tls_auth_only=yes" \
  "smtpd_sender_login_maps=regexp:/etc/postfix/senders" "maillog_file=/var/log/postfix.log" \
  "message_size_limit=26214400" "smtpd_relay_restrictions=permit_sasl_authenticated,reject" "compatibility_level=3.6"
# Каждый шлёт только от себя; d — ещё и от общего ящика g.
printf '/^g@corp\\.test$/ g@corp.test d@corp.test\n/^(.+)$/ ${1}\n' > /etc/postfix/senders
opts=(-o smtpd_sasl_auth_enable=yes -o smtpd_client_restrictions=permit_sasl_authenticated,reject
      -o smtpd_sender_restrictions=reject_sender_login_mismatch)
postconf -M "submission/inet=submission inet n - n - - smtpd -o smtpd_tls_security_level=encrypt ${opts[*]}"
postconf -M "smtps/inet=smtps inet n - n - - smtpd -o smtpd_tls_wrappermode=yes ${opts[*]}"
# SOGo шлёт приглашения сам, изнутри стенда.
postconf -M "2525/inet=127.0.0.1:2525 inet n - n - - smtpd -o smtpd_relay_restrictions=permit_mynetworks,reject"
