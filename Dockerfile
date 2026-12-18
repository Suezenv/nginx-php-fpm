FROM php:7.4.33-fpm-alpine3.16

# PHP 7.4 is EOL: rebuild it from Remi Collet's security backports (php-7.4.33 + fixes from 8.2.x,
# see NEWS in that branch), pinned on a commit. The suffix makes php -v tell a patched build apart.
# To update: new PHP_SRC_COMMIT, new PHP_VERSION_SUFFIX, new line in docs/versioning.md.
ARG PHP_SRC_REPO=https://github.com/remicollet/php-src-security.git
ARG PHP_SRC_COMMIT=acc72f72a44ad321bab38f37d4bd80c369db1b08
ARG PHP_VERSION_SUFFIX=-sec20261217

RUN set -eux; \
    apk add --no-cache --virtual .php-rebuild-deps \
        git \
        $PHPIZE_DEPS \
        linux-headers \
        bison \
        re2c \
        autoconf \
        bzip2-dev \
        curl-dev \
        libedit-dev \
        libxml2-dev \
        oniguruma-dev \
        libsodium-dev \
        argon2-dev \
        openssl-dev \
        sqlite-dev \
        zlib-dev; \
    docker-php-source extract; \
    rm -rf /usr/src/php; \
    git init -q /usr/src/php; \
    cd /usr/src/php; \
    git fetch --depth=1 "$PHP_SRC_REPO" "$PHP_SRC_COMMIT"; \
    git checkout -q FETCH_HEAD; \
    sed -i "s/^AC_INIT(\[PHP\],\[7\.4\.33\],/AC_INIT([PHP],[7.4.33${PHP_VERSION_SUFFIX}],/" configure.ac; \
    grep -q "7\.4\.33${PHP_VERSION_SUFFIX}" configure.ac; \
    export CFLAGS="$PHP_CFLAGS" \
           CPPFLAGS="$PHP_CPPFLAGS" \
           LDFLAGS="$PHP_LDFLAGS"; \
    ./buildconf --force; \
    ./configure \
        --with-config-file-path="$PHP_INI_DIR" \
        --with-config-file-scan-dir="$PHP_INI_DIR/conf.d" \
        --enable-option-checking=fatal \
        --with-mhash \
        --with-pic \
        --enable-ftp \
        --enable-mbstring \
        --enable-mysqlnd \
        --with-password-argon2 \
        --with-sodium=shared \
        --with-pdo-sqlite \
        --with-sqlite3 \
        --with-curl \
        --with-openssl \
        --with-zlib \
        --disable-phpdbg \
        --with-pear \
        --disable-cgi \
        --enable-fpm \
        --with-fpm-user=www-data \
        --with-fpm-group=www-data; \
    make -j"$(getconf _NPROCESSORS_ONLN)"; \
    make install; \
    docker-php-source delete; \
    apk del .php-rebuild-deps; \
    php -v; \
    php-fpm -v


LABEL maintainer="Ric Harvey <ric@ngd.io>"

ENV fpm_docker_conf=/usr/local/etc/php-fpm.d/zz-docker.conf
ENV php_conf=/usr/local/etc/php-fpm.conf
ENV fpm_conf=/usr/local/etc/php-fpm.d/www.conf
ENV php_vars=/usr/local/etc/php/conf.d/docker-vars.ini

ENV NGINX_VERSION=1.16.1
ENV LUA_MODULE_VERSION=0.10.14
ENV DEVEL_KIT_MODULE_VERSION=0.3.0
ENV GEOIP2_MODULE_VERSION=3.2
ENV LUAJIT_LIB=/usr/lib
ENV LUAJIT_INC=/usr/include/luajit-2.1

# libiconv pour resolver #166
ENV LD_PRELOAD=/usr/lib/preloadable_libiconv.so
RUN apk add --no-cache --repository http://dl-3.alpinelinux.org/alpine/edge/community gnu-libiconv

# ----------------------------
# NGINX + modules from source
# ----------------------------
RUN set -eux; \
  GPG_KEYS=B0F4253373F8F6F510D42178520A9993A1C052F8; \
  CONFIG="\
    --prefix=/etc/nginx \
    --sbin-path=/usr/sbin/nginx \
    --modules-path=/usr/lib/nginx/modules \
    --conf-path=/etc/nginx/nginx.conf \
    --error-log-path=/var/log/nginx/error.log \
    --http-log-path=/var/log/nginx/access.log \
    --pid-path=/var/run/nginx.pid \
    --lock-path=/var/run/nginx.lock \
    --http-client-body-temp-path=/var/cache/nginx/client_temp \
    --http-proxy-temp-path=/var/cache/nginx/proxy_temp \
    --http-fastcgi-temp-path=/var/cache/nginx/fastcgi_temp \
    --http-uwsgi-temp-path=/var/cache/nginx/uwsgi_temp \
    --http-scgi-temp-path=/var/cache/nginx/scgi_temp \
    --user=nginx \
    --group=nginx \
    --with-http_ssl_module \
    --with-http_realip_module \
    --with-http_addition_module \
    --with-http_sub_module \
    --with-http_dav_module \
    --with-http_flv_module \
    --with-http_mp4_module \
    --with-http_gunzip_module \
    --with-http_gzip_static_module \
    --with-http_random_index_module \
    --with-http_secure_link_module \
    --with-http_stub_status_module \
    --with-http_auth_request_module \
    --with-http_xslt_module=dynamic \
    --with-http_image_filter_module=dynamic \
    --with-http_perl_module=dynamic \
    --with-threads \
    --with-stream \
    --with-stream_ssl_module \
    --with-stream_ssl_preread_module \
    --with-stream_realip_module \
    --with-http_slice_module \
    --with-mail \
    --with-mail_ssl_module \
    --with-compat \
    --with-file-aio \
    --with-http_v2_module \
    --add-module=/usr/src/ngx_devel_kit-$DEVEL_KIT_MODULE_VERSION \
    --add-module=/usr/src/lua-nginx-module-$LUA_MODULE_VERSION \
  "; \
  addgroup -S nginx; \
  adduser -D -S -h /var/cache/nginx -s /sbin/nologin -G nginx nginx; \
  apk add --no-cache --virtual .build-nginx-deps \
    autoconf \
    gcc \
    libc-dev \
    make \
    libressl-dev \
    pcre-dev \
    zlib-dev \
    linux-headers \
    curl \
    gnupg \
    libxslt-dev \
    gd-dev \
    libmaxminddb-dev \
    perl-dev \
    luajit-dev; \
  curl -fSL --retry 5 --retry-delay 3 http://nginx.org/download/nginx-$NGINX_VERSION.tar.gz -o nginx.tar.gz; \
  curl -fSL --retry 5 --retry-delay 3 http://nginx.org/download/nginx-$NGINX_VERSION.tar.gz.asc -o nginx.tar.gz.asc; \
  curl -fSL --retry 5 --retry-delay 3 https://github.com/simpl/ngx_devel_kit/archive/v$DEVEL_KIT_MODULE_VERSION.tar.gz -o ndk.tar.gz; \
  curl -fSL --retry 5 --retry-delay 3 https://github.com/openresty/lua-nginx-module/archive/v$LUA_MODULE_VERSION.tar.gz -o lua.tar.gz; \
  export GNUPGHOME="$(mktemp -d)"; \
  ( \
    gpg --keyserver hkp://keyserver.ubuntu.com:80 --keyserver-options timeout=10 --recv-keys "$GPG_KEYS" || \
    gpg --keyserver hkp://keys.openpgp.org:80 --keyserver-options timeout=10 --recv-keys "$GPG_KEYS" || \
    gpg --keyserver hkp://pgp.mit.edu:80 --keyserver-options timeout=10 --recv-keys "$GPG_KEYS" \
  ); \
  gpg --batch --verify nginx.tar.gz.asc nginx.tar.gz || true; \
  rm -rf "$GNUPGHOME" nginx.tar.gz.asc; \
  mkdir -p /usr/src; \
  tar -zxC /usr/src -f nginx.tar.gz; \
  tar -zxC /usr/src -f ndk.tar.gz; \
  tar -zxC /usr/src -f lua.tar.gz; \
  rm nginx.tar.gz ndk.tar.gz lua.tar.gz; \
  cd /usr/src/nginx-$NGINX_VERSION; \
  ./configure $CONFIG --with-debug; \
  make -j"$(getconf _NPROCESSORS_ONLN)"; \
  mv objs/nginx objs/nginx-debug; \
  mv objs/ngx_http_xslt_filter_module.so objs/ngx_http_xslt_filter_module-debug.so; \
  mv objs/ngx_http_image_filter_module.so objs/ngx_http_image_filter_module-debug.so; \
  mv objs/ngx_http_perl_module.so objs/ngx_http_perl_module-debug.so; \
  ./configure $CONFIG; \
  make -j"$(getconf _NPROCESSORS_ONLN)"; \
  make install; \
  rm -rf /etc/nginx/html; \
  mkdir -p /etc/nginx/conf.d; \
  mkdir -p /usr/share/nginx/html; \
  install -m644 html/index.html /usr/share/nginx/html/; \
  install -m644 html/50x.html /usr/share/nginx/html/; \
  install -m755 objs/nginx-debug /usr/sbin/nginx-debug; \
  install -m755 objs/ngx_http_xslt_filter_module-debug.so /usr/lib/nginx/modules/; \
  install -m755 objs/ngx_http_image_filter_module-debug.so /usr/lib/nginx/modules/; \
  install -m755 objs/ngx_http_perl_module-debug.so /usr/lib/nginx/modules/; \
  ln -s ../../usr/lib/nginx/modules /etc/nginx/modules; \
  strip /usr/sbin/nginx*; \
  strip /usr/lib/nginx/modules/*.so; \
  rm -rf /usr/src/nginx-$NGINX_VERSION; \
  apk add --no-cache --virtual .gettext gettext; \
  mv /usr/bin/envsubst /tmp/envsubst; \
  runDeps="$( \
    scanelf --needed --nobanner /usr/sbin/nginx /usr/lib/nginx/modules/*.so /tmp/envsubst \
      | awk '{ gsub(/,/, "\nso:", $2); print "so:" $2 }' \
      | sort -u \
      | xargs -r apk info --installed \
      | sort -u \
  )"; \
  apk add --no-cache --virtual .nginx-rundeps $runDeps; \
  apk del .build-nginx-deps .gettext; \
  mv /tmp/envsubst /usr/local/bin/envsubst; \
  ln -sf /dev/stdout /var/log/nginx/access.log; \
  ln -sf /dev/stderr /var/log/nginx/error.log

# ----------------------------
# PHP extensions + outils
# ----------------------------
RUN set -eux; \
  apk update && apk upgrade; \
  apk add --no-cache \
    bash \
    openssh-client \
    wget \
    supervisor \
    curl \
    libcurl \
    libzip-dev \
    bzip2-dev \
    imap-dev \
    openssl-dev \
    git \
    python3 \
    py3-pip \
    augeas-dev \
    libressl-dev \
    ca-certificates \
    dialog \
    libmcrypt-dev \
    libpng-dev \
    icu-dev \
    libpq \
    libxslt-dev \
    libffi-dev \
    freetype-dev \
    sqlite-dev \
    libjpeg-turbo-dev \
    postgresql-dev; \
  apk add --no-cache --virtual .build-php-ext-deps \
    autoconf \
    make \
    gcc \
    musl-dev \
    linux-headers \
    python3-dev; \
  docker-php-ext-configure gd --with-freetype --with-jpeg; \
  docker-php-ext-install \
    pdo_mysql \
    pdo_sqlite \
    pgsql \
    pdo_pgsql \
    mysqli \
    gd \
    exif \
    intl \
    xsl \
    json \
    soap \
    dom \
    zip \
    opcache; 
    
RUN set -eux; \
  pecl install xdebug-3.1.6; \
  pecl install redis-5.3.7; \
  docker-php-ext-enable xdebug redis; \
  docker-php-source delete; \
  apk del .build-php-ext-deps; \
  mkdir -p /etc/nginx /var/www/app /run/nginx /var/log/supervisor; \
  php -r "copy('https://getcomposer.org/installer', 'composer-setup.php');"; \
  php composer-setup.php --quiet --install-dir=/usr/bin --filename=composer; \
  rm composer-setup.php

# ----------------------------
# Certbot (Alpine 3.16, même version)
# ----------------------------
RUN set -eux; \
  apk add --no-cache --repository http://dl-cdn.alpinelinux.org/alpine/v3.16/community certbot; \
  mkdir -p /etc/letsencrypt/webrootauth

ADD conf/supervisord.conf /etc/supervisord.conf

# NGINX config
RUN rm -Rf /etc/nginx/nginx.conf
ADD conf/nginx.conf /etc/nginx/nginx.conf

RUN mkdir -p /etc/nginx/sites-available \
             /etc/nginx/sites-enabled \
             /etc/nginx/ssl \
             /var/www/html \
             /var/www/errors; \
    rm -Rf /var/www/*

ADD conf/nginx-site.conf /etc/nginx/sites-available/default.conf
ADD conf/nginx-site-ssl.conf /etc/nginx/sites-available/default-ssl.conf
RUN ln -s /etc/nginx/sites-available/default.conf /etc/nginx/sites-enabled/default.conf

# PHP-FPM config
RUN echo "cgi.fix_pathinfo=0" > ${php_vars} && \
    echo "upload_max_filesize = 100M"  >> ${php_vars} && \
    echo "post_max_size = 100M"  >> ${php_vars} && \
    echo "variables_order = \"EGPCS\""  >> ${php_vars} && \
    echo "memory_limit = 128M"  >> ${php_vars} && \
    { \
        echo '[global]'; \
        echo 'daemonize = no'; \
        echo; \
        echo '[www]'; \
        echo 'listen = /var/run/php-fpm.sock'; \
        echo 'catch_workers_output = yes'; \
        echo 'pm.max_children = 4'; \
        echo 'pm.start_servers = 3'; \
        echo 'pm.min_spare_servers = 2'; \
        echo 'pm.max_spare_servers = 4'; \
        echo 'pm.max_requests = 200'; \
        echo 'user = nginx'; \
        echo 'group = nginx'; \
        echo 'listen.mode = 0666'; \
        echo 'listen.owner = nginx'; \
        echo 'listen.group = nginx'; \
        echo 'clear_env = no'; \
        echo 'access.log = /dev/null'; \
        echo 'php_admin_value[error_log] = /proc/self/fd/2'; \
        echo 'decorate_workers_output = no'; \
    } | tee ${fpm_docker_conf}

# Scripts
ADD scripts/start.sh /start.sh
ADD scripts/pull /usr/bin/pull
ADD scripts/push /usr/bin/push
ADD scripts/letsencrypt-setup /usr/bin/letsencrypt-setup
ADD scripts/letsencrypt-renew /usr/bin/letsencrypt-renew
RUN chmod 755 /usr/bin/pull /usr/bin/push /usr/bin/letsencrypt-setup /usr/bin/letsencrypt-renew /start.sh

# Code
ADD src/ /var/www/html/
ADD errors/ /var/www/errors

EXPOSE 443 80

WORKDIR "/var/www/html"
CMD ["/start.sh"]
