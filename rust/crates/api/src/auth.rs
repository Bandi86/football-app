use axum::http::HeaderMap;

use crate::error::AppError;

#[derive(Debug, Clone, Copy)]
pub enum Scope {
    Read,
    Ops,
}

/// A hitelesített token szerepe: az írások auditjában ez az actor, soha nem a
/// kliens által küldött érték.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Principal {
    Read,
    Ops,
}

impl Principal {
    pub fn actor(self) -> &'static str {
        match self {
            Principal::Read => "read",
            Principal::Ops => "ops",
        }
    }
}

pub fn authorize(
    headers: &HeaderMap,
    scope: Scope,
    read_token: &str,
    ops_token: &str,
) -> Result<Principal, AppError> {
    let value = headers
        .get(axum::http::header::AUTHORIZATION)
        .and_then(|v| v.to_str().ok())
        .ok_or_else(AppError::unauthorized)?;
    let token = value
        .strip_prefix("Bearer ")
        .ok_or_else(AppError::unauthorized)?;

    let principal = if token == ops_token {
        Some(Principal::Ops)
    } else if token == read_token {
        Some(Principal::Read)
    } else {
        None
    };

    match (principal, scope) {
        (Some(Principal::Ops), _) => Ok(Principal::Ops),
        (Some(Principal::Read), Scope::Read) => Ok(Principal::Read),
        _ => Err(AppError::unauthorized()),
    }
}
