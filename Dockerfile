

FROM nginx:1.31.9-alpine


COPY html/ /usr/share/nginx/html/


COPY nginx/default.conf /etc/nginx/conf.d/default.conf


EXPOSE 80

