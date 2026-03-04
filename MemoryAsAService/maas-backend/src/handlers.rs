use axum::{
    extract::{Path, State},
    http::StatusCode,
    response::Json,
};
use lazy_static::lazy_static;
use prometheus::{register_counter, register_gauge, Encoder, TextEncoder};
use std::sync::Arc;
use std::time::SystemTime;
use uuid::Uuid;

use crate::{
    models::{
        AllocateRequest, AllocationInfo, AppError, DeallocateResponse, HealthResponse, MemoryStats,
    },
    state::{AppState, MemoryAllocation},
};

// ── Prometheus metrics ────────────────────────────────────────────────────────
lazy_static! {
    pub static ref REQUEST_COUNTER: prometheus::Counter =
        register_counter!("request_count", "Total number of requests").unwrap();

    pub static ref ALLOCATION_GAUGE: prometheus::Gauge =
        register_gauge!("active_allocations", "Number of active allocations").unwrap();

    pub static ref ALLOCATION_SIZE_GAUGE: prometheus::Gauge =
        register_gauge!("allocation_size_bytes", "Total allocated memory in bytes").unwrap();
}

// ── GET /health ───────────────────────────────────────────────────────────────
pub async fn health_check() -> Json<HealthResponse> {
    REQUEST_COUNTER.inc();
    Json(HealthResponse {
        status: "healthy".to_string(),
        service: "memory-as-a-service".to_string(),
        timestamp: SystemTime::now()
            .duration_since(SystemTime::UNIX_EPOCH)
            .unwrap()
            .as_secs(),
    })
}

// ── GET /metrics ──────────────────────────────────────────────────────────────
pub async fn metrics_handler() -> String {
    let encoder = TextEncoder::new();
    let mut buffer = vec![];
    encoder.encode(&prometheus::gather(), &mut buffer).unwrap();
    String::from_utf8(buffer).unwrap()
}

// ── GET /stats ────────────────────────────────────────────────────────────────
pub async fn stats_handler(State(state): State<AppState>) -> Json<MemoryStats> {
    Json(state.get_stats())
}

// ── POST /allocate ────────────────────────────────────────────────────────────
pub async fn allocate_handler(
    State(state): State<AppState>,
    Json(payload): Json<AllocateRequest>,
) -> Result<(StatusCode, Json<AllocationInfo>), AppError> {
    REQUEST_COUNTER.inc();

    if payload.size_bytes == 0 {
        return Err(AppError(
            StatusCode::BAD_REQUEST,
            "size_bytes must be greater than 0".to_string(),
        ));
    }

    // Guard: reject unreasonably large single allocations (> 512 MB)
    if payload.size_bytes > 512 * 1024 * 1024 {
        return Err(AppError(
            StatusCode::BAD_REQUEST,
            "size_bytes exceeds maximum allowed (512 MB)".to_string(),
        ));
    }

    let data = vec![0u8; payload.size_bytes];
    let id = Uuid::new_v4();
    let now = SystemTime::now();

    let allocation = MemoryAllocation {
        id,
        size_bytes: payload.size_bytes,
        label: payload.label.clone(),
        data: Arc::new(data),
        created_at: now,
    };

    let info = AllocationInfo {
        id,
        size_bytes: payload.size_bytes,
        size_mb: payload.size_bytes as f64 / 1_048_576.0,
        label: payload.label.clone(),
        age_seconds: 0,
    };

    {
        let mut allocations = state.allocations.lock().unwrap();
        allocations.insert(id, allocation);
        ALLOCATION_GAUGE.set(allocations.len() as f64);
        ALLOCATION_SIZE_GAUGE.set(
            allocations.values().map(|a| a.size_bytes as f64).sum(),
        );
    }

    Ok((StatusCode::CREATED, Json(info)))
}

// ── DELETE /allocate/:id ──────────────────────────────────────────────────────
pub async fn deallocate_handler(
    State(state): State<AppState>,
    Path(id): Path<Uuid>,
) -> Result<Json<DeallocateResponse>, AppError> {
    REQUEST_COUNTER.inc();

    let mut allocations = state.allocations.lock().unwrap();

    if let Some(removed) = allocations.remove(&id) {
        ALLOCATION_GAUGE.set(allocations.len() as f64);
        ALLOCATION_SIZE_GAUGE.set(
            allocations.values().map(|a| a.size_bytes as f64).sum(),
        );
        drop(removed); // explicit drop = deallocation logged

        Ok(Json(DeallocateResponse {
            status: "deallocated".to_string(),
            id,
        }))
    } else {
        Err(AppError(
            StatusCode::NOT_FOUND,
            format!("Allocation {} not found", id),
        ))
    }
}
