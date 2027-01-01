# Стенд «корпоративная почта на SOGo»: SOGo + Dovecot + Postfix + свой УЦ.
# Из тех же частей собран RuPost, но это не RuPost: README.md рядом.
FROM ubuntu:22.04
ARG http_proxy
ARG https_proxy
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
      dovecot-imapd dovecot-lmtpd dovecot-managesieved dovecot-sieve postfix \
      sogo postgresql memcached nginx openssl ca-certificates procps tzdata
COPY files/ /stand/
RUN bash /stand/build.sh
EXPOSE 993 143 465 587 443 4190
CMD ["bash", "/stand/run.sh"]
