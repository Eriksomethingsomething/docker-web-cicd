

FROM nginx:1.31.9-alpine

RUN apk upgrade --no-cache


COPY html/ /usr/share/nginx/html/


COPY nginx/default.conf /etc/nginx/conf.d/default.conf


EXPOSE 80

