mod grpc_server;
mod handlers;
mod models;
mod state;
mod tls;

use axum::{
    routing::{delete, get, post},
    Router,
};
use grpc_server::{
    maas_proto::memory_service_server::MemoryServiceServer, GrpcMemoryService,
};
use state::AppState;
use std::net::SocketAddr;
use std::sync::Arc;
use tonic::transport::Server as TonicServer;

#[tokio::main]
async fn main() {
    tracing_subscriber::fmt::init();

    let shared_state = AppState::new();

    // ───── gRPC Server ─────
    let grpc_state = Arc::new(shared_state.clone());
    let grpc_addr: SocketAddr = "127.0.0.1:50051".parse().unwrap();

    tokio::spawn(async move {
        println!("gRPC listening on {}", grpc_addr);
        TonicServer::builder()
            .add_service(MemoryServiceServer::new(GrpcMemoryService {
                state: grpc_state,
            }))
            .serve(grpc_addr)
            .await
            .expect("gRPC server failed");
    });

    // ───── REST Server ─────
    let app = Router::new()
        .route("/health", get(handlers::health_check))
        .route("/metrics", get(handlers::metrics_handler))
        .route("/stats", get(handlers::stats_handler))
        .route("/allocate", post(handlers::allocate_handler))
        .route("/allocate/:id", delete(handlers::deallocate_handler))
        .with_state(shared_state.clone());

    let use_tls = std::env::var("MAAS_TLS_ENABLED").unwrap_or_default() == "true";
    let http_addr: SocketAddr = "127.0.0.1:4000".parse().unwrap();

    if use_tls {
        let cert = std::env::var("MAAS_TLS_CERT").unwrap_or("certs/server.crt".into());
        let key = std::env::var("MAAS_TLS_KEY").unwrap_or("certs/server.key".into());
        let tls_config = tls::load_tls_config(&cert, &key).await;

        println!("REST listening on https://{} (TLS)", http_addr);

        axum_server::bind_rustls(http_addr, tls_config)
            .serve(app.into_make_service())
            .await
            .unwrap();
    } else {
        println!("REST listening on http://{}", http_addr);

        axum::Server::bind(&http_addr)
            .serve(app.into_make_service())
            .await
            .unwrap();
    }
}