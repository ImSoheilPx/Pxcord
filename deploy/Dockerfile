FROM rust:1-bookworm AS build
WORKDIR /src
COPY Cargo.toml Cargo.lock ./
COPY crates/crypto ./crates/crypto
COPY crates/server ./crates/server
RUN cargo build --locked --release -p pxcord-server

FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates && rm -rf /var/lib/apt/lists/*
COPY --from=build /src/target/release/pxcord-server /usr/local/bin/pxcord-server
ENV PXCORD_WEB_DIR=/srv/web/current
EXPOSE 8080
CMD ["pxcord-server"]
