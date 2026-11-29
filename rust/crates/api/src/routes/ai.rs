//! S9: helyi AI kérdés a tokenes API-n keresztül.
//!
//! A kliens nem hívja közvetlenül a Magnitude/SearXNG végpontokat —
//! csak ezt a `127.0.0.1` végpontot, ops tokennel. A válasz minden
//! állításhoz forrás-URL-eket hordoz; a modell és a lépésszám is
//! visszakerül, hogy a felhasználó lássa: helyi, ellenőrizhető forrás.

use axum::{Json, extract::State, http::HeaderMap};
use football_ai::{AiAgent, AiConfig};
use serde::{Deserialize, Serialize};
use utoipa::ToSchema;

use crate::{
    AppState,
    auth::{Scope, authorize},
    error::AppError,
};

const MAX_QUESTION_LEN: usize = 500;

#[derive(Debug, Deserialize, ToSchema)]
pub struct AiAskRequest {
    pub question: String,
}

#[derive(Debug, Serialize, ToSchema)]
pub struct AiSource {
    pub title: String,
    pub url: String,
}

#[derive(Debug, Serialize, ToSchema)]
pub struct AiAskResponse {
    pub answer: String,
    pub sources: Vec<AiSource>,
    pub model: String,
    pub steps: usize,
}

#[utoipa::path(
    post,
    path = "/v1/ai/ask",
    tag = "ai",
    request_body = AiAskRequest,
    responses(
        (status = 200, description = "Helyi AI válasz forrásokkal", body = AiAskResponse),
        (status = 400, description = "Üres vagy túl hosszú kérdés", body = crate::error::ApiError),
        (status = 401, description = "Hiányzó vagy érvénytelen token", body = crate::error::ApiError),
        (status = 503, description = "A helyi AI szolgáltatás nem elérhető", body = crate::error::ApiError),
    ),
    security(("bearer" = [])),
)]
pub async fn ask(
    State(state): State<AppState>,
    headers: HeaderMap,
    Json(request): Json<AiAskRequest>,
) -> Result<Json<AiAskResponse>, AppError> {
    authorize(&headers, Scope::Ops, &state.read_token, &state.ops_token)?;
    let question = request.question.trim();
    if question.is_empty() {
        return Err(AppError::bad_request("A kérdés nem lehet üres."));
    }
    if question.chars().count() > MAX_QUESTION_LEN {
        return Err(AppError::bad_request(format!(
            "A kérdés legfeljebb {MAX_QUESTION_LEN} karakter lehet."
        )));
    }
    let config = AiConfig::from_env().map_err(|e| AppError::service_unavailable(e.to_string()))?;
    let model = config.model.clone();
    let agent = AiAgent::new(&config).map_err(|e| AppError::service_unavailable(e.to_string()))?;
    let answer = agent
        .ask(question)
        .await
        .map_err(|e| AppError::service_unavailable(e.to_string()))?;
    Ok(Json(AiAskResponse {
        answer: answer.answer,
        sources: answer
            .sources
            .into_iter()
            .map(|s| AiSource {
                title: s.title,
                url: s.url,
            })
            .collect(),
        model,
        steps: answer.steps.len(),
    }))
}
