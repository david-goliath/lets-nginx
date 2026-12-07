FROM nginx:1.30.2-alpine3.23 AS geoip2-build
ARG GEOIP2_VERSION=3.4
RUN apk add --no-cache build-base pcre2-dev zlib-dev openssl-dev libmaxminddb-dev curl
WORKDIR /src
RUN curl -fsSL https://nginx.org/download/nginx-${NGINX_VERSION}.tar.gz | tar xz && \
    curl -fsSL https://github.com/leev/ngx_http_geoip2_module/archive/refs/tags/${GEOIP2_VERSION}.tar.gz | tar xz && \
    cd nginx-${NGINX_VERSION} && \
    ./configure --with-compat --add-dynamic-module=../ngx_http_geoip2_module-${GEOIP2_VERSION} && \
    make modules && \
    cp objs/ngx_http_geoip2_module.so /src/

FROM nginx:1.30.2-alpine3.23
LABEL maintainer="Tarik Benammar <tarik@benammar.com>"

# bash is needed for arrays in entrypoint.sh
RUN apk add --no-cache \
        bash \
        certbot \
        libmaxminddb \
        openssl \
        ca-certificates \
        fail2ban \
        curl

COPY --from=geoip2-build /src/ngx_http_geoip2_module.so /usr/lib/nginx/modules/

# Create GeoIP directory
#Download GeoLite2 databases (corrected URLs)
RUN mkdir -p /usr/share/GeoIP && \
	curl -L -o /usr/share/GeoIP/GeoLite2-Country.mmdb https://git.io/GeoLite2-Country.mmdb && \
   	curl -L -o /usr/share/GeoIP/GeoLite2-City.mmdb https://git.io/GeoLite2-City.mmdb

# Load the GeoIP2 module
RUN echo "load_module modules/ngx_http_geoip2_module.so;" > /etc/nginx/modules.conf

# GeoIP2 configuration
COPY <<'EOF' /etc/nginx/conf.d/geoip2.conf
geoip2 /usr/share/GeoIP/GeoLite2-Country.mmdb {
    auto_reload 5m;
    $geoip2_country_code country iso_code;
    $geoip2_country_name country names en;
}

geoip2 /usr/share/GeoIP/GeoLite2-City.mmdb {
    auto_reload 5m;
    $geoip2_city_name city names en;
    $geoip2_city_country_code country iso_code;
}
EOF

# Cleanup
RUN rm -rf /var/cache/apk/*

# Prepare nginx logs
RUN rm -f /var/log/nginx/* && \
    touch /var/log/nginx/access.log && \
    touch /var/log/nginx/error.log

# Fail2ban setup
RUN rm -f /etc/fail2ban/jail.d/* && \
    rm -rf /etc/fail2ban/filter.d/*
COPY fail2ban/jail.local /etc/fail2ban/jail.d/
COPY fail2ban/filter.d/* /etc/fail2ban/filter.d/
RUN mkdir -p /var/run/fail2ban

# Webroot for Let's Encrypt
RUN mkdir -p /etc/letsencrypt/webrootauth

COPY entrypoint.sh /opt/entrypoint.sh
ADD templates /templates

EXPOSE 80 443
ENTRYPOINT ["/opt/entrypoint.sh"]
