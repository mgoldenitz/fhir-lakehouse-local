-- Python gate: "negative ages at observation"
SELECT * FROM {{ ref('fact_lab_observations') }} WHERE age_at_obs < 0
