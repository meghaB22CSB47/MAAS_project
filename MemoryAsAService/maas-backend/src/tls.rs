use axum_server::tls_rustls::RustlsConfig;

pub async fn load_tls_config(
    cert_path: &str,
    key_path: &str,
) -> RustlsConfig {
    RustlsConfig::from_pem_file(cert_path, key_path)
        .await
        .expect("Failed to load TLS certificate or key")
}