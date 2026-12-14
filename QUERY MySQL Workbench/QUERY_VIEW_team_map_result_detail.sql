CREATE OR REPLACE VIEW `v_ml_team_map_training` AS
SELECT e.tournament_name, e.stage_name, e.match_type_name,
       g.match_id, g.match_name, m.map_name, t.team_name,
       ot.team_name AS opponent_team_name,
       GROUP_CONCAT(a.agent_name ORDER BY b.agent_slot SEPARATOR '|') AS agent_composition,
       f.is_winner AS target_won
FROM fact_team_map_result f
JOIN dim_event e ON e.event_key=f.event_key
JOIN dim_game g ON g.game_key=f.game_key
JOIN dim_map m ON m.map_key=f.map_key
JOIN dim_team t ON t.team_key=f.team_key
JOIN dim_team ot ON ot.team_key=f.opponent_team_key
LEFT JOIN bridge_team_map_agent b ON b.game_key=f.game_key AND b.team_key=f.team_key
LEFT JOIN dim_agent a ON a.agent_key=b.agent_key
GROUP BY f.team_map_fact_key, e.tournament_name,e.stage_name,e.match_type_name,
         g.match_id,g.match_name,m.map_name,t.team_name,ot.team_name,f.is_winner;