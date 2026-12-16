-- 1) ML: один рядок = одна команда на одній карті матчу.
-- Рахунок та is_winner не використовуються як вхідні ознаки; is_winner є цільовою міткою.
CREATE OR REPLACE VIEW `v_ml_team_map_training` AS
SELECT e.tournament_name, e.stage_name, e.match_type_name,
       g.match_id, g.match_name, m.map_name, t.team_name,
       ot.team_name AS opponent_team_name,
    COALESCE(GROUP_CONCAT(a.agent_name ORDER BY b.agent_slot SEPARATOR '|'), 'Unknown') AS agent_composition,
    f.is_winner AS target_won
FROM fact_team_map_result f
JOIN dim_event e ON e.event_key = f.event_key
JOIN dim_game g ON g.game_key = f.game_key
JOIN dim_map m ON m.map_key = f.map_key
JOIN dim_team t ON t.team_key = f.team_key
JOIN dim_team ot ON ot.team_key = f.opponent_team_key
LEFT JOIN bridge_team_map_agent b ON b.game_key = f.game_key AND b.team_key = f.team_key AND b.map_key = f.map_key
LEFT JOIN dim_agent a ON a.agent_key = b.agent_key
GROUP BY e.tournament_name, e.stage_name, e.match_type_name,
         g.match_id, g.match_name, m.map_name, t.team_name, ot.team_name,
         f.is_winner, f.team_map_fact_key;

-- 2) RAG: агрегати команд.
CREATE OR REPLACE VIEW `v_rag_team_summary` AS
SELECT e.tournament_name, e.stage_name, t.team_name,
       COUNT(*) AS maps_played,
       SUM(f.is_winner) AS maps_won,
       ROUND(100.0 * AVG(f.is_winner), 2) AS win_rate_pct,
       ROUND(AVG(f.team_score), 2) AS avg_rounds_won,
       ROUND(AVG(f.opponent_score), 2) AS avg_rounds_lost,
       ROUND(AVG(f.duration_seconds), 0) AS avg_map_duration_seconds
FROM fact_team_map_result f
JOIN dim_event e ON e.event_key=f.event_key
JOIN dim_team t ON t.team_key=f.team_key
GROUP BY e.tournament_name, e.stage_name, t.team_name;

-- 3) RAG: статистика карт. Залишаємо рівень агрегації окремою ознакою.
CREATE OR REPLACE VIEW `v_rag_map_summary` AS
SELECT e.tournament_name, e.stage_name, m.map_name,
       ag.aggregation_level, s.total_maps_played,
       s.attacker_win_pct, s.defender_win_pct
FROM fact_map_side_stats s
JOIN dim_event e ON e.event_key=s.event_key
JOIN dim_map m ON m.map_key=s.map_key
JOIN dim_aggregation_level ag ON ag.aggregation_key=s.aggregation_key;

-- 4) RAG: результативність агентів у командних складах.
-- Одна команда-карта має до п'яти агентів; кожен агент отримує відповідний результат цієї карти.
CREATE OR REPLACE VIEW `v_rag_agent_summary` AS
SELECT e.tournament_name, e.stage_name, m.map_name, a.agent_name,
       COUNT(*) AS team_map_picks,
       SUM(f.is_winner) AS team_map_wins,
       ROUND(100.0 * AVG(f.is_winner), 2) AS team_map_win_rate_pct
FROM bridge_team_map_agent b
JOIN fact_team_map_result f
  ON f.game_key=b.game_key AND f.team_key=b.team_key AND f.map_key=b.map_key
JOIN dim_event e ON e.event_key=f.event_key
JOIN dim_map m ON m.map_key=f.map_key
JOIN dim_agent a ON a.agent_key=b.agent_key
GROUP BY e.tournament_name, e.stage_name, m.map_name, a.agent_name;

-- 5) RAG: гравці. Side='both' використовується для уникнення подвійного рахунку attack/defend.
CREATE OR REPLACE VIEW `v_rag_player_summary` AS
SELECT e.tournament_name, e.stage_name, p.player_name, t.team_name,
       a.agent_name, m.map_name,
       COUNT(*) AS player_map_records,
       ROUND(AVG(f.rating), 3) AS avg_rating,
       ROUND(AVG(f.average_combat_score), 2) AS avg_acs,
       ROUND(AVG(f.kast_pct), 2) AS avg_kast_pct,
       ROUND(AVG(f.adr), 2) AS avg_adr,
       SUM(f.kills) AS total_kills,
       SUM(f.deaths) AS total_deaths
FROM fact_player_map_performance f
JOIN dim_event e ON e.event_key=f.event_key
JOIN dim_player p ON p.player_key=f.player_key
JOIN dim_team t ON t.team_key=f.team_key
JOIN dim_agent a ON a.agent_key=f.agent_key
JOIN dim_map m ON m.map_key=f.map_key
JOIN dim_side s ON s.side_key=f.side_key
WHERE s.side_name='both'
GROUP BY e.tournament_name, e.stage_name, p.player_name, t.team_name, a.agent_name, m.map_name;

-- Контроль: після запуску перевіряє кількість рядків.
SELECT 'v_ml_team_map_training' AS view_name, COUNT(*) AS rows_count FROM v_ml_team_map_training
UNION ALL SELECT 'v_rag_team_summary', COUNT(*) FROM v_rag_team_summary
UNION ALL SELECT 'v_rag_map_summary', COUNT(*) FROM v_rag_map_summary
UNION ALL SELECT 'v_rag_agent_summary', COUNT(*) FROM v_rag_agent_summary
UNION ALL SELECT 'v_rag_player_summary', COUNT(*) FROM v_rag_player_summary;
