-- Model usage summary — which models are used most, by how many agents
SELECT model,
       COUNT(*) AS event_count,
       COUNT(DISTINCT agent) AS unique_agents
FROM agents.agent_events
GROUP BY model
ORDER BY event_count DESC;
