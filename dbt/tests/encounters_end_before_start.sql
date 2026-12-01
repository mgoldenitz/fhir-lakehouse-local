-- Python gate: "encounters that end before they start"
SELECT * FROM {{ ref('fact_encounters') }} WHERE end_ts < start_ts
