use serde::{Deserialize, Serialize};
use uuid::Uuid;
use axum::{
    response::{IntoResponse, Response},
    http::StatusCode,
};

#[derive(Debug, Deserialize)]
pub struct AllocateRequest {
    pub size_bytes: usize,
    pub label: Option<String>,
}

#[derive(Debug, Serialize, Clone)]
pub struct AllocationInfo {
    pub id: Uuid,
    pub size_bytes: usize,
    pub size_mb: f64,
    pub label: Option<String>,
    pub age_seconds: u64,
}

#[derive(Debug, Serialize)]
pub struct MemoryStats {
    pub total_allocated_bytes: usize,
    pub total_allocated_mb: f64,
    pub active_allocations: usize,
    pub allocations: Vec<AllocationInfo>,
}

#[derive(Debug, Serialize)]
pub struct HealthResponse {
    pub status: String,
    pub service: String,
    pub timestamp: u64,
}

#[derive(Debug, Serialize)]
pub struct DeallocateResponse {
    pub status: String,
    pub id: Uuid,
}

pub struct AppError(pub StatusCode, pub String);

impl IntoResponse for AppError {
    fn into_response(self) -> Response {
        (
            self.0,
            axum::Json(serde_json::json!({ "error": self.1 })),
        )
            .into_response()
    }
}
