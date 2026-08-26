-- Recent events — last 24 hours of agent activity
SELECT ts, event, agent, model
FROM agents.agent_events
WHERE ts > current_timestamp - INTERVAL '24' HOUR
ORDER BY ts DESC
LIMIT 20;
