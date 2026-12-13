# ApexBooks sync server: one small static binary, run as a non-root user.
FROM golang:1.26-alpine AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/apexbooks-server .

FROM gcr.io/distroless/static-debian12:nonroot
COPY --from=build /out/apexbooks-server /apexbooks-server
ENV ADDR=:8080
EXPOSE 8080
USER nonroot:nonroot
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 CMD ["/apexbooks-server", "healthcheck"]
ENTRYPOINT ["/apexbooks-server"]
