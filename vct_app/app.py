from pathlib import Path
import json
import joblib
import pandas as pd
from fastapi import FastAPI, HTTPException
from fastapi.responses import HTMLResponse
from pydantic import BaseModel
from sklearn.feature_extraction.text import TfidfVectorizer
from sklearn.metrics.pairwise import cosine_similarity

app = FastAPI(title="VCT Intelligence API")

BASE_DIR = Path(__file__).resolve().parent
HTML_PATH = BASE_DIR / "html site.html"
DATA_PATH = BASE_DIR / "data" / "v_ml_team_map_training.csv"
MODEL_PATH = BASE_DIR / "vct_lab6_output" / "team_map_winner_model.joblib"
FEATURES_PATH = BASE_DIR / "vct_lab6_output" / "model_features.json"

KB_PATH = BASE_DIR / "vct_lab6_output" / "knowledge_base.jsonl"

# Завантаження бази знань та побудова TF-IDF індексу для RAG
kb_records = []
kb_texts = []
tfidf_vectorizer = None
kb_matrix = None

if KB_PATH.exists():
    with open(KB_PATH, "r", encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            item = json.loads(line)
            kb_records.append(item)
            # Об'єднуємо текстове представлення запису для пошуку
            text = item.get("text") or item.get("content") or json.dumps(item, ensure_ascii=False)
            kb_texts.append(str(text))

    if kb_texts:
        tfidf_vectorizer = TfidfVectorizer(ngram_range=(1, 2), max_features=5000)
        kb_matrix = tfidf_vectorizer.fit_transform(kb_texts)


# 1. Завантаження моделі та метаданих один раз при старті сервера
model = joblib.load(MODEL_PATH)
# with open(FEATURES_PATH, "r", encoding="utf-8") as f:
#     features_info = json.load(f)

# NUMERIC_FEATURES = features_info.get("numeric_features", [])
# CATEGORICAL_FEATURES = features_info.get("categorical_features", [])
# FEATURE_COLS = NUMERIC_FEATURES + CATEGORICAL_FEATURES
# 1. Завантаження даних з CSV
df = pd.read_csv(DATA_PATH)

# 2. Завантаження списку ознак (підтримує і list, і dict)
with open(FEATURES_PATH, "r", encoding="utf-8") as f:
    features_info = json.load(f)

if isinstance(features_info, list):
    FEATURE_COLS = features_info
    NUMERIC_FEATURES = [c for c in FEATURE_COLS if c in df.columns and pd.api.types.is_numeric_dtype(df[c])]
    CATEGORICAL_FEATURES = [c for c in FEATURE_COLS if c in df.columns and not pd.api.types.is_numeric_dtype(df[c])]
else:
    NUMERIC_FEATURES = features_info.get("numeric_features", [])
    CATEGORICAL_FEATURES = features_info.get("categorical_features", [])
    FEATURE_COLS = NUMERIC_FEATURES + CATEGORICAL_FEATURES

# 2. Завантаження даних з CSV (альтернатива — з PostgreSQL, див. Крок 5)
# df = pd.read_csv(DATA_PATH)


@app.get("/", response_class=HTMLResponse)
def read_home():
    """Віддає головну сторінку сайту."""
    if not HTML_PATH.exists():
        raise HTTPException(status_code=404, detail="HTML-файл не знайдено")
    return HTML_PATH.read_text(encoding="utf-8")


@app.get("/api/summary")
def get_summary():
    """Загальна статистика для карток на дашборді."""
    return {
        "records": int(len(df)),
        "teams": int(df["team_name"].nunique()) if "team_name" in df.columns else 0,
        "maps": int(df["map_name"].nunique()) if "map_name" in df.columns else 0,
    }


@app.get("/api/options")
def get_options():
    """Повертає унікальні значення для випадаючих списків у формі прогнозу."""
    options = {}
    for col in CATEGORICAL_FEATURES:
        if col in df.columns:
            options[col] = sorted(df[col].dropna().astype(str).unique().tolist())
    return {
        "categorical_features": options,
        "numeric_features": NUMERIC_FEATURES,
    }


class PredictRequest(BaseModel):
    features: dict


@app.post("/api/predict")
def predict_winner(req: PredictRequest):
    """Прогнозує ймовірність перемоги команди на карті."""
    try:
        X = pd.DataFrame([req.features]).reindex(columns=FEATURE_COLS)
        pred_class = int(model.predict(X)[0])
        win_prob = float(model.predict_proba(X)[0][1])
        return {
            "prediction": pred_class,
            "label": "Перемога" if pred_class == 1 else "Поразка",
            "win_probability_pct": round(win_prob * 100, 1),
        }
    except Exception as e:
        raise HTTPException(status_code=400, detail=str(e))



class RagRequest(BaseModel):
    query: str
    top_k: int = 3


@app.post("/api/rag")
def rag_recommend(req: RagRequest):
    """RAG-компонент: пошук релевантних фактів у knowledge_base.jsonl та формування рекомендації."""
    if not kb_texts or tfidf_vectorizer is None or kb_matrix is None:
        return {
            "query": req.query,
            "sources": [],
            "recommendation": "Базу знань (knowledge_base.jsonl) не знайдено або вона порожня."
        }

    # 1. Retrieval (пошук найближчих фактів через TF-IDF + cosine similarity)
    query_vec = tfidf_vectorizer.transform([req.query])
    scores = cosine_similarity(query_vec, kb_matrix).flatten()
    top_indices = scores.argsort()[::-1][: max(1, min(req.top_k, 5))]

    sources = []
    for idx in top_indices:
        score = float(scores[idx])
        if score <= 0:
            continue
        sources.append({
            "score": round(score, 3),
            "text": kb_texts[idx]
        })

    # 2. Augmented Generation (формування рекомендації на основі знайденого контексту)
    if not sources:
        recommendation = (
            f"За запитом «{req.query}» точних збігів у базі знань не знайдено. "
            "Спробуйте вказати назву команди, карти або агента (наприклад: «Ascent Fnatic»)."
        )
    else:
        facts_summary = " ".join([f"[{i+1}] {s['text']}" for i, s in enumerate(sources)])
        recommendation = (
            f"На основі {len(sources)} релевантних записів бази знань для запиту «{req.query}» "
            f"виявлено наступні факти: {facts_summary} "
            "Рекомендація: врахуйте ці історичні показники під час вибору стратегії та піку агентів."
        )

    return {
        "query": req.query,
        "sources": sources,
        "recommendation": recommendation
    }