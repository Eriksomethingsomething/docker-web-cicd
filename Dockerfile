FROM nginx:1.31.9-alpine

RUN apk upgrade --no-cache

RUN sed -i -e '/^user /d' -e 's,^pid .*;,pid /tmp/nginx.pid;,' /etc/nginx/nginx.conf \
    && chown -R nginx:nginx /var/cache/nginx

COPY html/ /usr/share/nginx/html/

COPY nginx/default.conf /etc/nginx/conf.d/default.conf

USER nginx

EXPOSE 80

