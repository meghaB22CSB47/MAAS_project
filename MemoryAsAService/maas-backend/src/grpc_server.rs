use crate::handlers::{ALLOCATION_GAUGE, ALLOCATION_SIZE_GAUGE, REQUEST_COUNTER};
use crate::models::AllocationInfo;
use crate::state::{AppState, MemoryAllocation};
use std::sync::Arc;
use std::time::SystemTime;
use tonic::{Request, Response, Status};
use uuid::Uuid;

// Generated protobuf code (from proto/maas.proto via build.rs)
pub mod maas_proto {
    tonic::include_proto!("maas");
}

use maas_proto::memory_service_server::MemoryService;
use maas_proto::{
    AllocateRequest as GrpcAllocateRequest, AllocateResponse as GrpcAllocateResponse,
    AllocationRecord as GrpcAllocationRecord, DeallocateRequest, DeallocateResponse,
    HealthRequest, HealthResponse, StatsRequest, StatsResponse,
};

pub struct GrpcMemoryService {
    pub state: Arc<AppState>,
}

#[tonic::async_trait]
impl MemoryService for GrpcMemoryService {
    // ── Allocate ──────────────────────────────────────────────────────────────
    async fn allocate(
        &self,
        request: Request<GrpcAllocateRequest>,
    ) -> Result<Response<GrpcAllocateResponse>, Status> {
        let req = request.into_inner();
        REQUEST_COUNTER.inc();

        if req.size_bytes == 0 {
            return Err(Status::invalid_argument("size_bytes must be > 0"));
        }
        if req.size_bytes > 512 * 1024 * 1024 {
            return Err(Status::invalid_argument("size_bytes exceeds 512 MB limit"));
        }

        let id = Uuid::new_v4();
        let now = SystemTime::now();
        let timestamp = now
            .duration_since(SystemTime::UNIX_EPOCH)
            .unwrap()
            .as_secs() as i64;

        let allocation = MemoryAllocation {
            id,
            size_bytes: req.size_bytes as usize,
            label: Some(req.label.clone()),
            data: Arc::new(vec![0u8; req.size_bytes as usize]),
            created_at: now,
        };

        {
            let mut store = self.state.allocations.lock().unwrap();
            store.insert(id, allocation);
            ALLOCATION_GAUGE.set(store.len() as f64);
            ALLOCATION_SIZE_GAUGE.set(store.values().map(|a| a.size_bytes as f64).sum());
        }

        Ok(Response::new(GrpcAllocateResponse {
            id: id.to_string(),
            size_bytes: req.size_bytes,
            label: req.label,
            timestamp,
        }))
    }

    // ── Deallocate ────────────────────────────────────────────────────────────
    async fn deallocate(
        &self,
        request: Request<DeallocateRequest>,
    ) -> Result<Response<DeallocateResponse>, Status> {
        REQUEST_COUNTER.inc();
        let id_str = request.into_inner().id;
        let id = Uuid::parse_str(&id_str)
            .map_err(|_| Status::invalid_argument("Invalid UUID format"))?;

        let mut store = self.state.allocations.lock().unwrap();
        if let Some(removed) = store.remove(&id) {
            ALLOCATION_GAUGE.set(store.len() as f64);
            ALLOCATION_SIZE_GAUGE.set(store.values().map(|a| a.size_bytes as f64).sum());
            drop(removed);
            Ok(Response::new(DeallocateResponse {
                status: "deallocated".to_string(),
                id: id_str,
            }))
        } else {
            Err(Status::not_found(format!("Allocation {} not found", id_str)))
        }
    }

    // ── GetStats ──────────────────────────────────────────────────────────────
    async fn get_stats(
        &self,
        _request: Request<StatsRequest>,
    ) -> Result<Response<StatsResponse>, Status> {
        let store = self.state.allocations.lock().unwrap();
        let now = SystemTime::now();

        let records: Vec<GrpcAllocationRecord> = store
            .values()
            .map(|a| GrpcAllocationRecord {
                id: a.id.to_string(),
                size_bytes: a.size_bytes as u64,
                label: a.label.clone().unwrap_or_default(),
                timestamp: now
                    .duration_since(a.created_at)
                    .unwrap_or_default()
                    .as_secs() as i64,
            })
            .collect();

        let total: u64 = records.iter().map(|r| r.size_bytes).sum();

        Ok(Response::new(StatsResponse {
            active_allocations: records.len() as u64,
            total_allocated_bytes: total,
            allocations: records,
        }))
    }

    // ── HealthCheck ───────────────────────────────────────────────────────────
    async fn health_check(
        &self,
        _request: Request<HealthRequest>,
    ) -> Result<Response<HealthResponse>, Status> {
        Ok(Response::new(HealthResponse {
            status: "healthy".to_string(),
            service: "memory-as-a-service".to_string(),
            timestamp: SystemTime::now()
                .duration_since(SystemTime::UNIX_EPOCH)
                .unwrap()
                .as_secs() as i64,
        }))
    }
}
