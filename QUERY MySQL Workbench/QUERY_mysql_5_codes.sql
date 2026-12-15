-- 1. Top 20 players by average ACS.
SELECT e.tournament_name,p.player_name,t.team_name,ROUND(AVG(f.average_combat_score),1) AS avg_acs,
       SUM(f.kills) AS total_kills,SUM(f.deaths) AS total_deaths,
       ROUND(SUM(f.kills)/NULLIF(SUM(f.deaths),0),2) AS kd_ratio
FROM fact_player_map_performance f
JOIN dim_event e ON e.event_key=f.event_key
JOIN dim_player p ON p.player_key=f.player_key
JOIN dim_team t ON t.team_key=f.team_key
JOIN dim_side s ON s.side_key=f.side_key
WHERE s.side_name='both'
GROUP BY e.tournament_name,p.player_name,t.team_name
ORDER BY avg_acs DESC LIMIT 20;

-- 2. Team map win rate by tournament.
SELECT e.tournament_name,t.team_name,COUNT(*) AS maps_played,
       SUM(f.is_winner) AS maps_won,ROUND(100*AVG(f.is_winner),2) AS win_rate_pct
FROM fact_team_map_result f
JOIN dim_event e ON e.event_key=f.event_key
JOIN dim_team t ON t.team_key=f.team_key
GROUP BY e.tournament_name,t.team_name
HAVING COUNT(*)>=3
ORDER BY win_rate_pct DESC,maps_played DESC;

-- 3. Most picked agents on each map, based on observed team lineups.
WITH team_map_lineups AS (SELECT DISTINCT game_key,map_key,team_key FROM bridge_team_map_agent),
lineup_counts AS (SELECT map_key,COUNT(*) AS available_lineups FROM team_map_lineups GROUP BY map_key),
agent_picks AS (SELECT map_key,agent_key,COUNT(*) AS pick_count FROM bridge_team_map_agent GROUP BY map_key,agent_key)
SELECT m.map_name,a.agent_name,p.pick_count,lc.available_lineups,
       ROUND(100*p.pick_count/NULLIF(lc.available_lineups,0),2) AS pick_rate_pct
FROM agent_picks p JOIN dim_map m ON m.map_key=p.map_key
JOIN dim_agent a ON a.agent_key=p.agent_key JOIN lineup_counts lc ON lc.map_key=p.map_key
ORDER BY m.map_name,pick_rate_pct DESC,a.agent_name;

-- 4. Attacker/defender balance, only Tournament aggregation level.
SELECT e.tournament_name,m.map_name,f.total_maps_played,f.attacker_win_pct,f.defender_win_pct,
       ROUND(f.attacker_win_pct-f.defender_win_pct,2) AS side_gap_pct
FROM fact_map_side_stats f JOIN dim_event e ON e.event_key=f.event_key
JOIN dim_map m ON m.map_key=f.map_key
JOIN dim_aggregation_level al ON al.aggregation_key=f.aggregation_key
WHERE al.aggregation_level='Tournament'
ORDER BY e.tournament_name,side_gap_pct DESC;

-- 5. Win rate by five-agent composition (minimum five team-map samples).
WITH lineups AS (
 SELECT b.game_key,b.map_key,b.team_key,
        GROUP_CONCAT(a.agent_name ORDER BY a.agent_name SEPARATOR ', ') AS composition,COUNT(*) AS agents_count
 FROM bridge_team_map_agent b JOIN dim_agent a ON a.agent_key=b.agent_key
 GROUP BY b.game_key,b.map_key,b.team_key
)
SELECT m.map_name,l.composition,COUNT(*) AS maps_played,SUM(f.is_winner) AS maps_won,
       ROUND(100*AVG(f.is_winner),2) AS win_rate_pct
FROM lineups l JOIN fact_team_map_result f ON f.game_key=l.game_key AND f.team_key=l.team_key
JOIN dim_map m ON m.map_key=l.map_key
WHERE l.agents_count=5
GROUP BY m.map_name,l.composition HAVING COUNT(*)>=5
ORDER BY win_rate_pct DESC,maps_played DESC;