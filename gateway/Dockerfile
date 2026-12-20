FROM alpine:3.20

RUN apk add --no-cache socat

LABEL edu.docker-network-lab="true"

EXPOSE 8080

ENTRYPOINT ["socat"]
CMD ["TCP-LISTEN:8080,fork,reuseaddr", "TCP:back-server:80"]
