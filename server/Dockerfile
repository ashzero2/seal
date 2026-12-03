# syntax=docker/dockerfile:1

FROM golang:1.26-alpine AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
# Pure-Go SQLite driver: CGO is off, so the result is a single static binary.
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/shuind ./cmd/shuind
# distroless has no shell: create the data dir here so the volume is writable by the non-root user.
RUN mkdir /out/data

FROM gcr.io/distroless/static-debian12:nonroot
COPY --from=build /out/shuind /shuind
COPY --from=build --chown=65532:65532 /out/data /data
ENV SHUIN_ADDR=:8080 \
    SHUIN_DB=/data/shuin.db
VOLUME /data
EXPOSE 8080
USER nonroot:nonroot
ENTRYPOINT ["/shuind"]
