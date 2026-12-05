FROM alpine:3.25 AS builder

RUN apk update
RUN apk add curl-dev musl-dev curl

WORKDIR /c3-bin
RUN curl -L -O https://github.com/c3lang/c3c/releases/download/v0.8.6/c3-linux-static.tar.gz
RUN test "$(sha256sum c3-linux-static.tar.gz)" = "64aa41273bf49a28b052cf7ea0597bb8a303035162a0ecb287921336f4e827d5  c3-linux-static.tar.gz" || exit 1

RUN tar -xzvf c3-linux-static.tar.gz

WORKDIR /bot
COPY . .
RUN /c3-bin/c3/c3c build

FROM alpine:3.25

RUN apk update
RUN apk add libcurl

WORKDIR /bot
COPY --from=builder /bot/build/ny-countdown-bot ./

ENTRYPOINT /bot/ny-countdown-bot
