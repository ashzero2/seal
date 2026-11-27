# syntax=docker/dockerfile:1

FROM golang:1.26-alpine AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
# Pure-Go SQLite driver: CGO is off, so the result is a single static binary.
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/seald ./cmd/seald
# distroless has no shell: create the data dir here so the volume is writable by the non-root user.
RUN mkdir /out/data

FROM gcr.io/distroless/static-debian12:nonroot
COPY --from=build /out/seald /seald
COPY --from=build --chown=65532:65532 /out/data /data
ENV SEAL_ADDR=:8080 \
    SEAL_DB=/data/seal.db
VOLUME /data
EXPOSE 8080
USER nonroot:nonroot
ENTRYPOINT ["/seald"]
