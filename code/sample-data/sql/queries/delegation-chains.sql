-- Delegation chains — which parent agents delegate to which targets most often
SELECT parent, target, COUNT(*) AS delegation_count
FROM agents.agent_events
WHERE event = 'delegate'
GROUP BY parent, target
ORDER BY delegation_count DESC;
